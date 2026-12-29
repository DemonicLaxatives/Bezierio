--- Runs the heavy work (planning, drawing, building) a budgeted amount per tick.
---
--- GUI and input handlers never do this work themselves: they change data and call
--- state.changed / layers_changed / request_redraw / request_build. Each tick, for
--- each player:
---   0. destroy retired render objects
---   1. step drawings (step_drawing): the selected one, the one the next build waits
---      for, then those queued (controller.queue), one after another until the
---      budget runs out. For each:
---      a. it was only moved, by whole tiles -> move its finished plan and its
---         drawing along (draw.step_shift)
---         its curve or layers changed (revision) -> with only the curve shown and it
---         moved, turned or scaled, move its samples and drawing (draw.step_move);
---         otherwise once edits have paused for a moment, drop the plan and redraw
---         from scratch; only the view changed -> redraw
---      b. draw what the planner has produced so far (capped share of the budget)
---      c. advance the planner: up to the curve samples if only the curve is shown,
---         the whole plan if the preview is on or a build is waiting for it
---   2. undo or redo one more item of a build being undone (build/undo.lua); with
---      none, start the next waiting build once its plan is done, and advance a running one
---   3. update the window's status and totals lines and the widgets (the selected
---      drawing's)
---
--- The selected drawing keeps its plan (for the totals, the marks and moving it).
--- The others drop theirs once everything they show is drawn (release), so that any
--- number of drawings costs only their curves and render objects. Selected again,
--- a drawing is planned again but not redrawn: the plan comes out the same, so its
--- drawing progress still fits.
---
--- Rail layers that connect or signal crossings make a plan depend on the track on the map
--- (build/existing_track.lua). Such a plan isn't moved along near other track, and is
--- made again, once, when that track changed before a build; a drawing selected
--- again is redrawn if it changed.
---
--- All job state lives in storage.controllers[i] as plain data, so it survives
--- save/load and runs identically on every multiplayer peer. The map editor starts
--- with ticks paused; nothing here runs until it is unpaused.
local state = require("scripts.state")
local drawings = require("scripts.drawings")
local draw = require("scripts.draw")
local planner = require("scripts.build.planner")
local executor = require("scripts.build.executor")
local existing_track = require("scripts.build.existing_track")
local undo = require("scripts.build.undo")
local blueprint = require("scripts.build.blueprint")
local curve_lib = require("scripts.curve.curve")
local export_string = require("scripts.export_string")
local window = require("scripts.gui.window")
local highlight = require("scripts.highlight")
local presets = require("scripts.presets")
local preset_book = require("scripts.preset_book")
local widgets = require("scripts.widgets")

local lib = {}

--- Work units per player per tick when the setting can't be read. Measured with
--- tests/bezierio-test/scenarios/bench: one unit is ~2-3 µs whatever the work, so
--- 1000 units is ~2.5-3 ms per tick (planning, drawing and building alike).
lib.DEFAULT_BUDGET = 1000

--- Share of the budget drawing may use, so the preview keeps up with the planner.
lib.DRAW_SHARE = 0.3

--- Ticks to wait after the last curve/layer edit before planning again, so that
--- dragging a slider doesn't restart the plan on every step.
lib.SETTLE_TICKS = 10

--- @return number
function lib.budget()
    local setting = settings.global["bezierio-work-budget"]
    return setting and setting.value --[[@as number]] or lib.DEFAULT_BUDGET
end

--- @param controller Controller
--- @param d Drawing
--- @return boolean
local function build_waiting(controller, d)
    for _, waiting in ipairs(controller.work.builds) do
        if waiting.id == d.id then return true end
    end
    return false
end

--- @param controller Controller
--- @param d Drawing
--- @return "plan"|"samples"|nil  # how far the planner needs to get
local function plan_needed(controller, d)
    if drawings.shown(controller, d, "preview") or build_waiting(controller, d) then return "plan" end
    if drawings.shown(controller, d, "draw") then return "samples" end
    return nil
end

--- The curve alone is shown and was only moved, turned or uniformly scaled (a
--- slider, the move tool): move its samples and the drawn curve with it, rather
--- than wait for edits to pause, sample it again and draw it again. False when
--- that doesn't apply; the curve is then planned again as usual.
--- @param controller Controller
--- @param d Drawing
--- @return boolean
local function start_move(controller, d)
    local job, curve = d.work.plan, d.curve
    if plan_needed(controller, d) ~= "samples" or not (job and job.source and job.stage == "tangents")
        or not d.work.draw.curve_finished or not curve_lib.is_drawable(curve) then
        return false
    end
    -- (moved without its plan, it may be sampled a little differently now: rounding. Its lines don't fit the samples then)
    if d.work.draw.curve_samples ~= #job.points then return false end
    local to = curve_lib.similarity(job.source, curve)
    if not to then return false end
    -- (`to` is from the curve as sampled, each time, so the handles' rounding doesn't add up)
    local from = job.moved or { a = 1, b = 0, x = 0, y = 0 }
    -- (set even when nothing moved, a layer change: the job is dropped when a plan is needed)
    job.moved = to
    if not (to.a == from.a and to.b == from.b and to.x == from.x and to.y == from.y) then
        job.move = { by = curve_lib.between(from, to), point = 1, line = 1 }
    end
    return true
end

--- What runs a build job: the executor (ghosts / instant), or the blueprint writer.
--- @param job BuildJob|BlueprintJob
local function runner(job)
    return job.kind == "blueprint" and blueprint or executor
end

--- @param player LuaPlayer
--- @param controller Controller
--- @param job BuildJob|BlueprintJob
local function report_build(player, controller, job)
    if job.aborted then return end
    if job.kind == "blueprint" then
        if job.error then
            player.print({ "bezierio-message." .. job.error })
        elseif job.result then
            player.print({ "bezierio-message.blueprint-done", tostring(job.result.entities), tostring(job.result.tiles) })
        end
        return
    end
    local result, plan = job.result, job.plan
    local message = job.output == "instant" and "bezierio-message.build-result-instant"
        or "bezierio-message.build-result"
    player.print({ message, tostring(result.placed), tostring(result.existing), tostring(result.blocked + plan.skipped) })
    if (result.updated or 0) > 0 then
        player.print({ "bezierio-message.build-updated", tostring(result.updated) })
    end
    if (result.covered or 0) > 0 then
        player.print({ "bezierio-message.covered", tostring(result.covered) })
    end
    if plan.gaps > 0 then
        player.print({ "bezierio-message.pole-gaps", tostring(plan.gaps) })
    end
    if plan.unpowered > 0 then
        player.print({ "bezierio-message.unpowered", tostring(plan.unpowered) })
    end
    if (plan.unfed or 0) > 0 then
        player.print({ "bezierio-message.unfed", tostring(plan.unfed) })
    end
    if (plan.broken or 0) > 0 then
        player.print({ "bezierio-message.broken", tostring(plan.broken) })
    end
    if (result.removed or 0) > 0 then
        player.print({ "bezierio-message.signals-removed", tostring(result.removed) })
    end
    if (plan.unsignalled or 0) > 0 then
        player.print({ "bezierio-message.unsignalled", tostring(plan.unsignalled) })
    end
    if (plan.unconnected or 0) > 0 then
        player.print({ "bezierio-message.unconnected", tostring(plan.unconnected) })
    end
    -- Mark them on the map (fading after the player's highlight setting), unless
    -- the player turned them off.
    local kinds = highlight.wanted(controller, plan)
    if #kinds > 0 then highlight.show(player, controller, plan, kinds, job.surface) end
end

--- What the blueprint carries to load the curve and preset back (as import
--- strings), unless the player turned that off.
--- @param player LuaPlayer
--- @param d Drawing
--- @return BlueprintSource|nil
local function blueprint_source(player, d)
    if not state.setting(player.index, "blueprint_source") then return nil end
    return {
        curve = export_string.encode(curve_lib.to_data(d.curve)),
        preset = presets.export(d.preset),
    }
end

--- What's happening right now: with the selected drawing, or the one the next build
--- waits for; else with a blueprint book being made.
--- @param controller Controller
--- @param selected Drawing
--- @return LocalisedString, string, number|nil  # caption, a key to detect changes, and progress (0..1) while planning, building or exporting a book
local function status_of(controller, selected)
    local work = controller.work
    local waiting = work.builds[1]
    local pending = waiting and waiting.mode
    local d = (waiting and controller.nodes[waiting.id] or selected) --[[@as Drawing]]
    -- the queued command, after what's happening
    local function with_queue(caption, word)
        if not pending then return caption end
        return { "", caption, " · ", { word, { "label.command-" .. pending } } }
    end
    if work.build then
        local pct = math.floor(runner(work.build).progress(work.build) * 100)
        local running = work.build.kind == "blueprint" and "blueprint" or work.build.mode
        local caption = { "", { "label.status-building", tostring(pct) }, " (", { "label.command-" .. running }, ")" }
        return with_queue(caption, "label.status-next"), "b" .. pct .. running .. (pending or ""), pct / 100
    end
    local plan_job, needed = d.work.plan, plan_needed(controller, d)
    if needed == "plan" and plan_job and not plan_job.plan.done then
        local pct = math.floor(planner.progress(plan_job) * 100)
        return with_queue({ "label.status-planning", tostring(pct) }, "label.status-then"), "p" .. pct .. (pending or ""), pct / 100
    end
    if d.work.revision ~= d.revision and needed and curve_lib.is_drawable(d.curve) then
        return with_queue({ "label.status-planning", "0" }, "label.status-then"), "p0" .. (pending or ""), 0
    end
    if work.book then
        local pct = math.floor(preset_book.progress(work.book) * 100)
        return { "label.status-exporting", tostring(pct) }, "e" .. pct, pct / 100
    end
    if drawings.shown(controller, selected, "preview") and selected.work.draw.preview_partial then
        return { "label.status-preview-partial" }, "cap"
    end
    return "", ""
end

--- The item for a layer, as rich text.
--- @param layer Layer
--- @return string
local function item_text(layer)
    local quality = layer.quality or "normal"
    if quality == "normal" then return string.format("[item=%s]", layer.placed_by) end
    return string.format("[item=%s,quality=%s]", layer.placed_by, quality)
end

--- What the build needs: items summed over layers (by item and quality), and the
--- same per layer for the tooltip.
--- @param controller Controller
--- @param plan BuildPlan
--- @return string, LocalisedString  # caption, tooltip
local function items_of(controller, plan)
    local layers = state.layers_of(controller)
    local keys = {}
    for idx in pairs(plan.counts) do table.insert(keys, idx) end
    table.sort(keys, function(a, b) return a > b end)

    local totals, order, rows = {}, {}, { "", { "label.totals-per-layer" } }
    for _, idx in ipairs(keys) do
        local layer = layers[idx]
        if layer and layer.placed_by then
            local item, count = item_text(layer), plan.counts[idx]
            if not totals[item] then table.insert(order, item) end
            totals[item] = (totals[item] or 0) + count
            -- Undergrounds, pumps.
            for extra, n in pairs(plan.extra_counts and plan.extra_counts[idx] or {}) do
                local text = string.format("[item=%s]", extra)
                if not totals[text] then table.insert(order, text) end
                totals[text] = (totals[text] or 0) + n
            end
            -- Ammo the turrets request.
            if layer.ammo and layer.ammo_inventory then
                local ammo = string.format("[item=%s]", layer.ammo)
                if not totals[ammo] then table.insert(order, ammo) end
                totals[ammo] = (totals[ammo] or 0) + count * (layer.ammo_count or 0)
            end
            -- A LocalisedString takes at most 20 parameters.
            if #rows <= 20 then
                table.insert(rows, { "label.totals-layer", tostring(idx), item, tostring(count) })
            end
        end
    end
    local parts = {}
    for _, item in ipairs(order) do table.insert(parts, string.format("%s×%d", item, totals[item])) end
    return table.concat(parts, " "), rows
end

--- The summary pane while planning, building or exporting: the progress and a bar, in place
--- of the summary.
--- @param player LuaPlayer
--- @param caption LocalisedString
--- @param fraction number
local function show_progress(player, caption, fraction)
    local pane = window.find(player, "totals")
    if not pane then return end
    pane.visible = true
    for _, child in pairs(pane.children) do
        child.visible = child.name == "totals_head" or child.name == "totals_progress"
    end
    local length = window.find(player, "totals_length")
    if length then length.caption, length.tooltip = caption, "" end
    local bar = window.find(player, "totals_progress")
    if bar then bar.value = fraction end
    -- Cancel: only with a build running or queued.
    local work = state.get(player.index).work
    local cancel = window.find(player, "build_cancel")
    if cancel then cancel.visible = work.build ~= nil or work.builds[1] ~= nil end
end

--- @param player LuaPlayer
--- @param controller Controller
--- @param plan BuildPlan|nil  # nil clears the totals
local function show_totals(player, controller, plan)
    local length = window.find(player, "totals_length")
    local items = window.find(player, "totals_items")
    local bends = window.find(player, "totals_bends")
    local gaps = window.find(player, "totals_gaps")
    local unpowered = window.find(player, "totals_unpowered")
    local unfed = window.find(player, "totals_unfed")
    local broken = window.find(player, "totals_broken")
    local unsignalled = window.find(player, "totals_unsignalled")
    local unconnected = window.find(player, "totals_unconnected")
    local removed = window.find(player, "totals_removed")
    if not (length and items and bends and gaps and unpowered and unfed and broken and unsignalled and unconnected and removed) then return end
    local pane = window.find(player, "totals")
    if pane then pane.visible = plan ~= nil end
    -- (back from showing progress: the summary's rows, the item list only wide)
    local narrow = controller.ui.narrow == true
    for _, name in ipairs({ "totals_line_items", "totals_items" }) do
        local element = window.find(player, name)
        if element then element.visible = not narrow end
    end
    local bar, warning_row = window.find(player, "totals_progress"), window.find(player, "totals_warnings")
    if bar then bar.visible = false end
    local cancel = window.find(player, "build_cancel")
    if cancel then cancel.visible = false end
    if warning_row then warning_row.visible = true end
    if not plan then
        length.caption, items.caption, items.tooltip, length.tooltip = "", "", "", ""
        for _, label in ipairs({ bends, gaps, unpowered, unfed, broken, unsignalled, unconnected, removed }) do label.visible = false end
        return
    end
    length.caption = { "label.totals", string.format("%.0f", plan.length) }
    items.caption, items.tooltip = items_of(controller, plan)
    -- (the narrow window hides the item list: it's in the length's tooltip)
    length.tooltip = { "", items.caption, "\n", items.tooltip }
    bends.caption = { "label.totals-bends", tostring(#plan.warnings) }
    bends.visible = #plan.warnings > 0
    gaps.caption = { "label.totals-gaps", tostring(plan.gaps) }
    gaps.visible = plan.gaps > 0
    unpowered.caption = { "label.totals-unpowered", tostring(plan.unpowered) }
    unpowered.visible = plan.unpowered > 0
    unfed.caption = { "label.totals-unfed", tostring(plan.unfed or 0) }
    unfed.visible = (plan.unfed or 0) > 0
    broken.caption = { "label.totals-broken", tostring(plan.broken or 0) }
    broken.visible = (plan.broken or 0) > 0
    unsignalled.caption = { "label.totals-unsignalled", tostring(plan.unsignalled or 0) }
    unsignalled.visible = (plan.unsignalled or 0) > 0
    unconnected.caption = { "label.totals-unconnected", tostring(plan.unconnected or 0) }
    unconnected.visible = (plan.unconnected or 0) > 0
    removed.caption = { "label.totals-removed", tostring(plan.removed or 0) }
    removed.visible = (plan.removed or 0) > 0
    -- (a line above the warnings, when there are any)
    local line = window.find(player, "totals_line_warnings")
    if line then
        line.visible = false
        for _, label in ipairs({ bends, gaps, unpowered, unfed, broken, unsignalled, unconnected, removed }) do
            if label.visible then line.visible = true end
        end
    end
end

--- Whether a drawing was changed a moment ago.
--- @param d Drawing
--- @return boolean
local function recent(d)
    return game.tick - (d.changed_tick or -lib.SETTLE_TICKS) < lib.SETTLE_TICKS
end

--- @param player LuaPlayer
--- @param controller Controller
--- @param d Drawing  # the selected one
local function update_window(player, controller, d)
    if not window.get(player) then return end
    local work = controller.work
    local caption, key, fraction = status_of(controller, d)
    if key ~= work.status then
        work.status = key
        local label = window.find(player, "status")
        if label then
            -- (progress goes into the summary pane instead)
            label.caption = fraction and "" or caption
            label.visible = fraction == nil and key ~= ""
        end
        if fraction then show_progress(player, caption, fraction) end
    end
    if fraction then
        -- (-1: no revision's totals are shown, so the summary comes back when done)
        work.totals_revision = -1
        return
    end
    -- Totals and warnings for any finished plan: the preview's, or the one a build
    -- just used (with the preview off).
    local plan_job, revision = d.work.plan, d.work.revision
    if plan_job and plan_job.plan.done and d.id then
        if work.totals_revision ~= revision then
            work.totals_revision = revision
            show_totals(player, controller, plan_job.plan)
        end
        -- The warnings' marks come with them, once per plan (not again when the
        -- window is rebuilt; a build that just ended has shown its own already).
        -- They wait for edits to pause: a curve being dragged takes its plan along.
        if work.marks_revision ~= revision and not recent(d) and not d.work.shift then
            work.marks_revision = revision
            local kinds = {}
            for _, kind in ipairs(highlight.wanted(controller, plan_job.plan)) do
                if not highlight.showing(player, controller, kind) then kinds[#kinds + 1] = kind end
            end
            if #kinds > 0 then highlight.show(player, controller, plan_job.plan, kinds, player.surface) end
        end
    elseif work.totals_revision then
        work.totals_revision = nil
        show_totals(player, controller, nil)
    end
end

--- Whether a drawing is waiting for edits to pause.
--- @param d Drawing
--- @return boolean
local function settling(d)
    return d.work.revision ~= d.revision and recent(d)
end

--- Nothing left to plan or draw for a drawing.
--- @param controller Controller
--- @param d Drawing
--- @return boolean
local function settled(controller, d)
    if d.redraw or d.work.shift or d.work.revision ~= d.revision or build_waiting(controller, d) then return false end
    if d.work.plan and d.work.plan.move then return false end
    return not curve_lib.is_drawable(d.curve) or draw.finished(controller, d)
end

--- How far (tiles) around a curve other track may matter to its plan.
local TRACK_NEAR = 48

--- Whether track on the map may matter to a drawing's plan, where it is or `by` further.
--- @param player LuaPlayer
--- @param d Drawing
--- @param by Vector
--- @return boolean
local function near_track(player, d, by)
    local reads = false
    for _, layer in pairs(d.preset.layers) do reads = reads or planner.reads_track(layer) end
    if not reads then return false end
    local job = d.work.plan
    local read = job and job.plan.track_read
    if read and read.found then return true end
    local box = job and drawings.box_of(job.points) or d.box
    if not box then return true end
    for _, to in ipairs({ { x = 0, y = 0 }, by }) do
        local area = {
            left_top = { x = box.x1 + to.x - TRACK_NEAR, y = box.y1 + to.y - TRACK_NEAR },
            right_bottom = { x = box.x2 + to.x + TRACK_NEAR, y = box.y2 + to.y + TRACK_NEAR },
        }
        if existing_track.any(d.surface --[[@as LuaSurface]], player.force --[[@as LuaForce]], area) then return true end
    end
    return false
end

--- Whether a drawing that was only moved has its plan and picture moved along
--- ("now"), or once its plan is finished ("later"). No: it's planned again.
--- @param player LuaPlayer
--- @param controller Controller
--- @param d Drawing
--- @return "now"|"later"|nil
local function can_shift(player, controller, d)
    local job, by, build = d.work.plan, d.shift, controller.work.build
    if not by or d.redraw or not planner.can_shift(job and job.layers or d.preset.layers, by.x, by.y) then return nil end
    if near_track(player, d, by) then return nil end
    if not job then return "now" end
    if not job.plan.done then return plan_needed(controller, d) == "plan" and not job.moved and "later" or nil end
    -- (not under a build that's placing it)
    return not (build and build.plan == job.plan) and "now" or nil
end

--- Plan and draw a drawing, up to about `budget` units of work.
--- @param player LuaPlayer
--- @param controller Controller
--- @param d Drawing
--- @param selected boolean
--- @param budget number
--- @return number used
local function step_drawing(player, controller, d, selected, budget)
    -- (the draft has no surface yet; a drawing whose surface was deleted isn't shown or built)
    if not (d.surface and d.surface.valid) then return 0 end
    local work, left = d.work, budget
    local needed = plan_needed(controller, d)

    -- Moved by whole tiles: the plan and the picture move along, nothing is planned.
    local shift = not work.shift and can_shift(player, controller, d)
    if shift == "now" then
        draw.start_shift(player, d)
        if selected then
            highlight.hide_all(player, controller)
            local shown = controller.work
            if shown.totals_revision == work.revision then shown.totals_revision = d.revision end
        end
        work.revision, d.shift = d.revision, nil
    end
    if work.shift then
        left = left - draw.step_shift(player, d, left)
        if work.shift then return budget - left end
    end

    -- Moved samples only draw the curve: a plan is made from fresh ones. (A view
    -- change redraws from the samples, so not while they're half moved either.)
    local moving = work.plan and work.plan.move
    if work.plan and ((work.plan.moved and needed == "plan") or (moving and d.redraw)) then
        work.plan, moving = nil, nil
        d.redraw = true
    end
    -- (a move under way finishes first; the next one, or the replan, waits for it)
    if work.revision ~= d.revision and not moving and shift ~= "later" then
        if start_move(controller, d) then
            work.revision, d.shift = d.revision, nil
        elseif not settling(d) then
            work.revision, d.shift = d.revision, nil
            work.plan = nil
            d.redraw = true
            -- The totals and warnings go with the plan, and so do the marks.
            if selected then highlight.hide_all(player, controller) end
        end
    end
    if d.redraw then
        d.redraw = nil
        draw.reset(player, d)
        if not work.plan then work.track_hash = nil end
        if selected then controller.redraw_points = true end
    end

    local up_to_date = work.revision == d.revision or shift == "later"
    -- (an unselected one that's drawn already needs no plan)
    if up_to_date and needed and not work.plan and (selected or not settled(controller, d)) and curve_lib.is_drawable(d.curve) then
        state.refresh_layers(d.preset.layers)
        work.plan = planner.new_job(d.curve, d.preset.layers, presets.follow(d.preset), d.surface, player.force --[[@as LuaForce]])
    end

    local plan_job = work.plan
    if plan_job and plan_job.move and left > 0 then
        left = left - draw.step_move(player, d, plan_job, left)
    end
    if plan_job and up_to_date and left > 0 then
        left = left - draw.step(player, controller, d, left * lib.DRAW_SHARE)
        if needed and left > 0 then
            local _, plan_used = planner.step(plan_job, left, needed == "samples" and "tangents" or nil)
            left = left - plan_used
            -- (planned again for a drawing drawn before, with other track there now: the picture doesn't fit)
            local read = plan_job.plan.done and plan_job.plan.track_read
            if read and read.hash ~= work.track_hash then
                if work.track_hash then d.redraw = true end
                work.track_hash = read.hash
            end
        end
    end
    return budget - left
end

--- Everything an unselected drawing shows is drawn: drop its plan, keep the box
--- round its curve (for clicks on it: drawings.hit).
--- @param d Drawing
local function release(d)
    if d.work.plan then
        d.box = drawings.box_of(d.work.plan.points) or d.box
        d.work.plan = nil
    end
end

--- Step the queued drawings, in order, until the budget runs out.
--- @param player LuaPlayer
--- @param controller Controller
--- @param selected Drawing
--- @param budget number
--- @return number used
local function step_queue(player, controller, selected, budget)
    local queue, left, i = controller.queue, budget, 1
    while queue[i] and left > 0 do
        local d = controller.nodes[queue[i]] --[[@as Drawing|nil]]
        local gone = not d or not (d.surface and d.surface.valid)
        if d and d ~= selected and not gone and (not settling(d) or d.shift or d.work.shift) then
            left = left - step_drawing(player, controller, d, false, left)
        end
        local done = gone or d == selected or settled(controller, d --[[@as Drawing]])
        if done and d and d ~= selected and d.work.plan and d.work.plan.moved then
            -- (its lines were put on moved samples, and the next plan's would be others: draw it afresh)
            d.work.plan, d.redraw, done = nil, true, false
        end
        if done then
            table.remove(queue, i)
            if d then d.queued = nil end
            if d and d ~= selected then release(d) end
        else
            i = i + 1
        end
    end
    return budget - left
end

--- Whether the track a plan looked at has changed since.
--- shortcut: reads all of it at once (about 0.1 ms a map chunk), spread it over ticks if builds along curves thousands of tiles long stutter
--- @param player LuaPlayer
--- @param d Drawing
--- @param plan BuildPlan
--- @return boolean
local function track_changed(player, d, plan)
    local read = plan.track_read
    return read ~= nil and existing_track.hash(d.surface --[[@as LuaSurface]], player.force --[[@as LuaForce]], read.chunks) ~= read.hash
end

--- Start the next waiting build once its plan is done (the others wait for it, and
--- it for a build already running).
--- @param player LuaPlayer
--- @param controller Controller
local function start_build(player, controller)
    local work, waiting = controller.work, controller.work.builds[1]
    if not waiting or work.build then return end
    local d = controller.nodes[waiting.id] --[[@as Drawing|nil]]
    if not (d and d.surface and d.surface.valid) then -- (deleted meanwhile)
        table.remove(work.builds, 1)
        return
    end
    if d.work.revision ~= d.revision or d.work.shift then return end
    local plan_job = d.work.plan
    if not curve_lib.is_drawable(d.curve) then
        player.print({ "bezierio-message.need-two-points" })
        table.remove(work.builds, 1)
    elseif plan_job and plan_job.plan.done and not waiting.replanned and track_changed(player, d, plan_job.plan) then
        waiting.replanned = true
        d.work.plan, d.redraw = nil, true
        work.marks_revision = nil
        if d == state.drawing(player.index) then highlight.hide_all(player, controller) end
    elseif plan_job and plan_job.plan.done then
        for _, idx in ipairs(plan_job.plan.unsupported) do
            player.print({ "bezierio-message.unsupported-layer", tostring(idx) })
        end
        if waiting.mode == "blueprint" then
            work.build = blueprint.new_job(player, plan_job.plan, "Bézierio: " .. d.preset.name, blueprint_source(player, d))
        else
            work.build = executor.new_job(player, plan_job.plan, waiting.mode --[[@as BezierioBuildMode]],
                state.setting(player.index, "cover_tiles"), d.surface --[[@as LuaSurface]])
        end
        table.remove(work.builds, 1)
        -- (an unselected drawing's plan is only the job's now)
        state.enqueue(controller, d)
    end
end

--- Advance one player's jobs.
--- @param player LuaPlayer
--- @param controller Controller
function lib.update(player, controller)
    local work = controller.work
    local budget = lib.budget()
    if controller.ui.reopen_main then window.focus_main(player, controller.ui) end

    budget = budget - draw.step_trash(player.index, budget * draw.TRASH_SHARE)

    local selected = state.drawing(player.index)
    budget = budget - step_drawing(player, controller, selected, true, budget)
    if controller.redraw_points then
        controller.redraw_points = nil
        draw.redraw_points(player, controller)
        if work.widget then work.widget.raised = nil end -- (the points were just drawn over them)
    end
    local waiting = work.builds[1] and controller.nodes[work.builds[1].id] --[[@as Drawing|nil]]
    if waiting and waiting ~= selected and budget > 0 then
        budget = budget - step_drawing(player, controller, waiting, false, budget)
    end
    if budget > 0 then budget = budget - step_queue(player, controller, selected, budget) end

    undo.notice(player, work)
    -- (builds wait for an undo under way: what they place would land on top of what's left to undo)
    if work.undo then undo.step(player, work) else start_build(player, controller) end

    local build = not work.undo and work.build
    if build and budget > 0 then
        local done, used = runner(build).step(build, budget)
        budget = budget - (used or 0)
        if done then
            report_build(player, controller, build)
            work.build = nil
        end
    end
    undo.remember(player, work)

    if work.highlight and budget > 0 then
        budget = budget - highlight.step(player, controller, budget)
    end

    local book = work.book
    if book and budget > 0 then
        local done, used = preset_book.step(book, budget)
        budget = budget - used
        if done then
            work.book = nil
            preset_book.finish(player, book)
        end
    end

    update_window(player, controller, selected)
    widgets.update(player, controller)
end

--- Nothing left to do for this player (used by tests to wait for results).
--- @param player_index integer
--- @param controller Controller
--- @return boolean
function lib.is_idle(player_index, controller)
    local work, d = controller.work, state.drawing(player_index)
    if controller.redraw_points or work.builds[1] or work.build or work.undo or work.book or highlight.pending(controller) then return false end
    local sprites = storage.sprites and storage.sprites[player_index]
    if sprites and sprites.trash and #sprites.trash > 0 then return false end
    if controller.queue[1] then return false end
    if not (d.surface and d.surface.valid) then return true end
    if not settled(controller, d) or recent(d) then return false end
    local needed, plan_job = plan_needed(controller, d), d.work.plan
    if not needed or not curve_lib.is_drawable(d.curve) then return true end
    if not plan_job or plan_job.move then return false end
    return not (needed == "plan" and not plan_job.plan.done) and not (needed == "samples" and plan_job.stage == "sample")
end

script.on_event(defines.events.on_tick, function()
    state.ensure_rebuilt()
    for player_index, controller in pairs(storage.controllers) do
        local player = game.get_player(player_index)
        if player and player.valid then
            lib.update(player, controller)
        end
    end
end)

return lib
