--- All rendering: the drawings' curves and build previews, and the selected one's
--- control points. The points and the curves go on the map too (draw.render_modes),
--- larger by view.map_scale. Everything is drawn on the drawing's own surface.
---
--- Drawing follows the planner job (see jobs.lua): curve segments are drawn as
--- samples appear and the preview fills in as placements are found, a budgeted
--- amount per tick.
local vect = require("scripts.vector_math")
local state = require("scripts.state")
local drawings = require("scripts.drawings")
local palette = require("scripts.palette")
local curve_lib = require("scripts.curve.curve")
local tabs = require("scripts.curve.tabs")
local cell_key = require("scripts.build.plan.common").cell_key

local lib = {}

--- Don't flood the renderer: at most this many objects in a player's previews
--- together. Straight runs of neighbouring cells share one rectangle, so it takes
--- huge builds, or hundreds of drawings, to reach it.
lib.MAX_PREVIEW_OBJECTS = 50000

--- Curve segments are at least this long (samples are denser than needed for drawing).
lib.CURVE_SEGMENT = 0.5
--- ... and go on while the curve runs (nearly) straight, up to this long, as long as
--- it stays within this many tiles of them: many drawings have mostly straight curves.
lib.STRAIGHT_SEGMENT, lib.STRAIGHT_TOLERANCE = 8, 0.02

--- How a pencil stroke's trail looks, while drawing and kept on show after.
lib.TRAIL = { color = { 1, 0.5, 0 }, width = 2 }

--- Work units per render object, for budgeting.
--- (measured: draw_line ~2.5 µs, setting a line's ends ~0.4 µs, moving a sample ~0.2 µs;
--- lengthen: a drawn rectangle by a cell)
lib.COST = { line = 2, rectangle = 2, destroy = 1, circle = 2, cell = 0.5, arrow = 2, move_line = 0.4, move_point = 0.1, lengthen = 0.5 }

local GAME_AND_MAP = { "game", "chart" }
local GAME_ONLY = { "game" }

--- Where the curve and the warning marks are drawn (ScriptRenderMode: there is no
--- mode for both, so each is drawn once per mode, and costs that many times as
--- much): the game world, and the map too unless the player turned that off.
--- @param player_index integer
--- @return ScriptRenderMode[]
function lib.render_modes(player_index)
    return state.setting(player_index, "draw_on_map") and GAME_AND_MAP or GAME_ONLY
end

--- The sizes a render object's parameters may have: larger on the map by the
--- player's map scale (view.map_scale), so the curve stays visible zoomed out.
local MAP_SCALED = { "width", "radius", "scale", "dash_length", "gap_length" }

--- @param view ViewSettings
--- @return number
function lib.map_scale(view)
    return view.map_scale or palette.VIEW_DEFAULTS.map_scale -- (a save from before the setting)
end

--- Draw one object once per render mode, its sizes scaled on the map.
--- @param modes ScriptRenderMode[]   # draw.render_modes
--- @param map_scale number
--- @param sprites LuaRenderObject[]  # where the objects go
--- @param draw_fn fun(params: table): LuaRenderObject  # rendering.draw_line, draw_circle, ...
--- @param params table               # left as it was given
function lib.draw_each_mode(modes, map_scale, sprites, draw_fn, params)
    for _, mode in ipairs(modes) do
        params.render_mode = mode
        if mode == "chart" and map_scale ~= 1 then
            local saved = {}
            for _, key in ipairs(MAP_SCALED) do
                local size = params[key]
                if size then saved[key], params[key] = size, size * map_scale end
            end
            table.insert(sprites, draw_fn(params))
            for key, size in pairs(saved) do params[key] = size end
        else
            table.insert(sprites, draw_fn(params))
        end
    end
    params.render_mode = nil
end

--- Directed entities (belts, turrets facing a way) share an arrow per straight run
--- of at most this many cells.
lib.ARROW_RUN = 8

--- Retire render objects: a whole cache goes into the trash as it is (no walk
--- over it here) and is destroyed a budgeted number per tick by `lib.step_trash`,
--- so clearing a big preview doesn't cost one long tick. They stay visible until
--- then.
--- @param player LuaPlayer
--- @param key string      # a SpriteCache key, or with an id, a DrawingSprites key
--- @param id integer|nil  # a drawing's
function lib.delete_sprites(player, key, id)
    local sprites = state.sprites(player.index)
    local holder = (id and sprites.drawings[id] or not id and sprites) --[[@as table]]
    local cache = holder and holder[key]
    if not cache then return end
    if #cache > 0 then
        sprites.trash = sprites.trash or {}
        table.insert(sprites.trash, cache)
    end
    holder[key] = {}
end

--- Retire everything drawn for a drawing (it was deleted).
--- @param player LuaPlayer
--- @param id integer
function lib.forget(player, id)
    lib.delete_sprites(player, "curve", id)
    lib.delete_sprites(player, "preview", id)
    state.sprites(player.index).drawings[id] = nil
end

--- The trash may take at most this share of a tick's budget, so the next drawing
--- and planning go on while an old preview is cleared.
lib.TRASH_SHARE = 0.5

--- Destroy retired render objects, up to the budget.
--- @param player_index integer
--- @param budget number
--- @return number used
function lib.step_trash(player_index, budget)
    local sprites = storage.sprites[player_index]
    local trash = sprites and sprites.trash
    if not trash then return 0 end
    local used = 0
    while #trash > 0 and used < budget do
        local chunk = trash[#trash]
        if type(chunk) ~= "table" then -- (a single object: saves from before chunks)
            trash[#trash] = nil
            if chunk.valid then chunk.destroy() end
            used = used + lib.COST.destroy
        else
            while #chunk > 0 and used < budget do
                local obj = chunk[#chunk]
                chunk[#chunk] = nil
                if obj.valid then obj.destroy() end
                used = used + lib.COST.destroy
            end
            if #chunk == 0 then trash[#trash] = nil end
        end
    end
    return used
end

--- @param player LuaPlayer
--- @param surface LuaSurface
local function base_params(player, surface)
    return { surface = surface, players = { player.index }, visible = true }
end

--- The strokes drawn with the pencil, while the freehand points are still the
--- ones they made (any other change to the points drops them from view).
--- @param ui InterfaceState
--- @param curve Curve
--- @return Vector[][]|nil strokes
function lib.live_trail(ui, curve)
    local trail = ui.trail
    if not trail or curve.kind ~= "freehand" then return nil end
    local points, kept = curve_lib.active(curve), trail.for_points
    local same = #points == #kept
    for i, p in ipairs(points) do
        same = same and p.x == kept[i].x and p.y == kept[i].y
    end
    -- (the points changed: the strokes are done with)
    if not same then ui.trail = nil end
    return same and trail.strokes or nil
end

--- Point markers: a spline's control points and the dashed lines joining them in
--- order, or a shape's steps, each with a dashed line from the point it's
--- measured from. The point selected for the pointer is highlighted; in move mode,
--- so is the centre the move puts where you click.
--- @param player LuaPlayer
--- @param controller Controller
--- @param d Drawing
local function draw_control_points(player, controller, d)
    local curve, view = d.curve, controller.view
    local surface = d.surface --[[@as LuaSurface]]
    local selected = controller.ui.selected_point
    local point_color = palette.named(view.point_color)
    local selected_color = palette.named(view.selected_color)
    local sprites = state.sprites(player.index).control_points
    local modes, map_scale = lib.render_modes(player.index), lib.map_scale(view)
    --- @param draw_fn fun(params: table): LuaRenderObject
    --- @param params table
    local function add(draw_fn, params) lib.draw_each_mode(modes, map_scale, sprites, draw_fn, params) end

    local circle = base_params(player, surface)
    circle.radius = 0.5
    circle.width = 10
    circle.filled = false

    local label = base_params(player, surface)
    label.color = { r = 1, g = 1, b = 1, a = 1 }
    label.scale = 3

    local line = base_params(player, surface)
    line.color = palette.named(view.order_color)
    line.width = 2
    line.dash_length = 0.5
    line.gap_length = 0.25

    local def = tabs.active(curve)
    if def then
        for i, m in pairs(tabs.markers(curve)) do
            if m.from then
                line.from, line.to = m.from, m.at
                add(rendering.draw_line, line)
            end
            circle.target, label.target = m.at, m.at
            circle.color = (i == selected) and selected_color or point_color
            add(rendering.draw_circle, circle)
            label.text = { "bezierio-param-short." .. def.steps[i].name }
            add(rendering.draw_text, label)
        end
    else
        local strokes = state.setting(player.index, "keep_stroke") and lib.live_trail(controller.ui, curve)
        if strokes then
            local trail = base_params(player, surface)
            trail.color, trail.width = lib.TRAIL.color, lib.TRAIL.width
            for _, stroke in ipairs(strokes) do
                for i = 2, #stroke do
                    trail.from, trail.to = stroke[i - 1], stroke[i]
                    add(rendering.draw_line, trail)
                end
            end
        end
        local points = curve_lib.active(curve)
        local count = #points
        for i, point in ipairs(points) do
            circle.target, label.target = point, point
            circle.color = (i == selected) and selected_color or point_color
            add(rendering.draw_circle, circle)
            label.text = "P" .. i
            add(rendering.draw_text, label)
        end
        for i = 1, count - 1 do
            line.from, line.to = points[i], points[i + 1]
            add(rendering.draw_line, line)
        end
        if curve_lib.loops(curve) and count >= 3 then
            line.from, line.to = points[count], points[1]
            add(rendering.draw_line, line)
        end
    end

    local center = controller.ui.pointer_mode == "move" and curve_lib.center(curve)
    if center then
        local marker = base_params(player, surface)
        marker.target = center
        marker.radius = 0.8
        marker.filled = true
        marker.color = palette.named(view.selected_color, 0.6)
        add(rendering.draw_circle, marker)
    end
end

--- Start over: clear a drawing's curve and preview.
--- @param player LuaPlayer
--- @param d Drawing
function lib.reset(player, d)
    lib.delete_sprites(player, "curve", d.id)
    lib.delete_sprites(player, "preview", d.id)
    d.work.draw = drawings.new_progress()
end

--- Take a drawing's curve or preview off; the other one stays.
--- @param player LuaPlayer
--- @param d Drawing
--- @param key "draw"|"preview"
local function hide(player, d, key)
    lib.delete_sprites(player, key == "draw" and "curve" or "preview", d.id)
    local progress, fresh = d.work.draw, drawings.new_progress()
    local prefix = key == "draw" and "curve_" or "preview_"
    for field in pairs(progress) do
        if field:sub(1, #prefix) == prefix then progress[field] = fresh[field] end
    end
    if key == "preview" then progress.tile_runs, progress.entity_runs = nil, nil end
end

--- A Draw or Preview toggle changed (a drawing's, or a folder's with those in it),
--- or a node moved to another folder: hide what's no longer shown, and draw (in the
--- tick loop) what is.
--- @param player LuaPlayer
--- @param controller Controller
--- @param id integer|nil  # the node (nil: the draft, nothing drawn yet)
function lib.sync_shown(player, controller, id)
    if not id then return end
    drawings.each(controller, function(d)
        local sprites = state.sprites(player.index).drawings[d.id]
        for key, cache in pairs({ draw = "curve", preview = "preview" }) do
            if not drawings.shown(controller, d, key) and sprites and #sprites[cache] > 0 then hide(player, d, key) end
        end
        state.enqueue(controller, d)
    end, id)
    controller.redraw_points = true
end

--- Redraw the selected drawing's point markers.
--- @param player LuaPlayer
--- @param controller Controller
function lib.redraw_points(player, controller)
    lib.delete_sprites(player, "control_points")
    local d = state.drawing(player.index)
    if d.surface and d.surface.valid and drawings.shown(controller, d, "draw") then draw_control_points(player, controller, d) end
end

--- Whether a curve has left the line from sample a to sample c (b: the one before c)
--- by more than the tolerance: on a bend of chord L that turns by t from its
--- chord to its end, it's about L*t/4 off in the middle.
--- @param a Vector
--- @param b Vector
--- @param c Vector
--- @return boolean
local function bends(a, b, c)
    local x, y = c.x - b.x, c.y - b.y
    local off = math.abs((c.x - a.x) * y - (c.y - a.y) * x)
    return off > 4 * lib.STRAIGHT_TOLERANCE * math.sqrt(x * x + y * y)
end

--- @param player LuaPlayer
--- @param view ViewSettings
--- @param d Drawing
--- @param points Vector[]
--- @param sampling_done boolean
--- @param budget number
--- @return number used
local function step_curve(player, view, d, points, sampling_done, budget)
    local used, progress = 0, d.work.draw
    local sprites = state.drawing_sprites(player.index, d.id).curve
    local line = base_params(player, d.surface)
    line.color = palette.named(view.curve_color)
    line.width = view.curve_width
    local modes = lib.render_modes(player.index)
    local cost = lib.COST.line * #modes
    --- @param i integer
    --- @param j integer
    local function draw_segment(i, j)
        line.from, line.to = points[i], points[j]
        local first = #sprites + 1
        lib.draw_each_mode(modes, lib.map_scale(view), sprites, rendering.draw_line, line)
        -- (which samples each line joins, so that a move can put it on them again)
        for k = first, #sprites do progress.curve_from[k], progress.curve_to[k] = i, j end
        used = used + cost
    end
    while progress.curve_cursor <= #points and used < budget do
        local i = progress.curve_cursor
        local last = progress.curve_last
        local length = last and vect.distance(points[last], points[i])
        if not last then
            progress.curve_last = i
        elseif length >= lib.STRAIGHT_SEGMENT or length >= lib.CURVE_SEGMENT and bends(points[last], points[i - 1], points[i]) then
            draw_segment(last, i)
            progress.curve_last = i
        end
        progress.curve_cursor = i + 1
    end
    if sampling_done and progress.curve_cursor > #points and not progress.curve_finished then
        local last, p = progress.curve_last, points[#points]
        if last and p and (points[last].x ~= p.x or points[last].y ~= p.y) then draw_segment(last, #points) end
        progress.curve_finished = true
    end
    return used
end

--- Move a planner job's samples by job.move (a slider's move, turn or scale; see
--- jobs.lua), then put the drawn curve's lines back on them, up to the budget.
--- @param player LuaPlayer
--- @param d Drawing
--- @param job PlannerJob  # its plan, the samples its curve was drawn from
--- @param budget number
--- @return number used
function lib.step_move(player, d, job, budget)
    local progress = d.work.draw
    local move, points, used = job.move --[[@as CurveMove]], job.points, 0
    local by = move.by
    while move.point <= #points and used < budget do
        points[move.point] = curve_lib.apply(by, points[move.point])
        move.point = move.point + 1
        used = used + lib.COST.move_point
    end
    local lines = state.drawing_sprites(player.index, d.id).curve
    while move.point > #points and move.line <= #lines and used < budget do
        local line = lines[move.line]
        -- (from the samples, not the lines' own ends: those are rounded to 1/256, and would drift)
        if line.valid then
            line.from, line.to = points[progress.curve_from[move.line]], points[progress.curve_to[move.line]]
        end
        move.line = move.line + 1
        used = used + lib.COST.move_line
    end
    if move.point > #points and move.line > #lines then job.move = nil end
    return used
end

--- @param entity PlannedEntity
local function entity_cell(entity)
    return math.floor(entity.position.x), math.floor(entity.position.y)
end

--- The last index of the straight run of neighbouring cells that starts at
--- list[i]: same layer, 1x1, each cell next to the previous one in the same
--- direction. Path layers list their cells in order along the line, so such
--- runs are common there.
--- @param list (PlannedTile|PlannedEntity)[]
--- @param i integer
--- @param cell fun(item: any): integer, integer
--- @param last integer|nil  # don't go past this index
--- @return integer
local function run_end(list, i, cell, last)
    local first = list[i]
    if (first.size and first.size ~= 1) or first.w then return i end
    local limit = first.direction and lib.ARROW_RUN or math.huge
    local px, py = cell(first)
    local dx, dy
    local j = i + 1
    while list[j] and j <= (last or math.huge) do
        local item = list[j]
        if item.layer ~= first.layer or (item.size and item.size ~= 1) or item.w
            or item.direction ~= first.direction or item.name ~= first.name or j - i >= limit then
            break
        end
        local x, y = cell(item)
        local sx, sy = x - px, y - py
        if math.abs(sx) + math.abs(sy) ~= 1 then break end
        if dx == nil then
            dx, dy = sx, sy
        elseif sx ~= dx or sy ~= dy then
            break
        end
        px, py = x, y
        j = j + 1
    end
    return j - 1
end

--- Corners of the rectangle covering cells list[i..j] (a straight run).
--- @return Vector, Vector
local function run_box(list, i, j, cell)
    local x1, y1 = cell(list[i])
    local x2, y2 = cell(list[j])
    return { x = math.min(x1, x2) + 0.05, y = math.min(y1, y2) + 0.05 },
        { x = math.max(x1, x2) + 0.95, y = math.max(y1, y2) + 0.95 }
end

--- @class PreviewRun  # a drawn straight run of 1x1 cells without a direction
--- @field obj LuaRenderObject
--- @field x1 integer  # its cells: x1..x2, y1..y2 (one row or one column)
--- @field y1 integer
--- @field x2 integer
--- @field y2 integer
--- @field layer integer
--- @field name string

local SIDES = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }

--- Lengthen a drawn run by cell (x, y), next to one of its ends and in line with
--- it (same layer and name): moving a corner of its rectangle costs a fifth of
--- drawing another. The plan doesn't list a row's cells one after another (each
--- probe across the curve finds a cell or two not seen before), so this is what
--- joins them. `runs` holds each run under the cells at its ends.
--- @param runs table<integer, PreviewRun>
--- @param x integer
--- @param y integer
--- @param layer integer
--- @param name string
--- @return boolean lengthened
local function lengthen(runs, x, y, layer, name)
    for _, d in ipairs(SIDES) do
        local dx, dy = d[1], d[2]
        local key = cell_key(x + dx, y + dy)
        local run = runs[key]
        if run and run.layer == layer and run.name == name and run.obj.valid then
            local single = run.x1 == run.x2 and run.y1 == run.y2
            local row, column = run.y1 == y and run.y2 == y, run.x1 == x and run.x2 == x
            local lengthened = true
            if row and dx == -1 and run.x2 == x - 1 then
                run.x2 = x
            elseif row and dx == 1 and run.x1 == x + 1 then
                run.x1 = x
            elseif column and dy == -1 and run.y2 == y - 1 then
                run.y2 = y
            elseif column and dy == 1 and run.y1 == y + 1 then
                run.y1 = y
            else
                lengthened = false
            end
            if lengthened then
                if dx + dy < 0 then
                    run.obj.right_bottom = { x = x + 0.95, y = y + 0.95 }
                else
                    run.obj.left_top = { x = x + 0.05, y = y + 0.05 }
                end
                if not single then runs[key] = nil end
                runs[cell_key(x, y)] = run
                return true
            end
        end
    end
    return false
end

--- An arrow (a filled triangle) at `center` pointing in `direction` (0..15).
--- @param player LuaPlayer
--- @param surface LuaSurface
--- @param sprites LuaRenderObject[]
--- @param center Vector
--- @param direction integer
--- @param scale number
--- @param alpha number
local function draw_arrow(player, surface, sprites, center, direction, scale, alpha)
    local a = direction / 16 * 2 * math.pi
    local d = { x = math.sin(a), y = -math.cos(a) }
    local p = { x = -d.y, y = d.x }
    local tip = { x = center.x + d.x * 0.35 * scale, y = center.y + d.y * 0.35 * scale }
    local back = { x = center.x - d.x * 0.25 * scale, y = center.y - d.y * 0.25 * scale }
    local params = base_params(player, surface)
    params.color = { r = 0, g = 0, b = 0, a = alpha }
    params.vertices = {
        tip,
        { x = back.x + p.x * 0.25 * scale, y = back.y + p.y * 0.25 * scale },
        { x = back.x - p.x * 0.25 * scale, y = back.y - p.y * 0.25 * scale },
    }
    params.draw_on_ground = true
    table.insert(sprites, rendering.draw_polygon(params))
end

--- How many of the plan's entities are there to stay: a smart pole line still
--- being refined (`plan.draft_from` on) may yet move or drop its poles.
--- @param plan BuildPlan
--- @return integer
local function settled_entities(plan)
    return plan.draft_from and plan.draft_from - 1 or #plan.entities
end

--- @param player LuaPlayer
--- @param view ViewSettings
--- @param d Drawing
--- @param plan BuildPlan
--- @param budget number
--- @return number used
local function step_preview(player, view, d, plan, budget)
    local used, progress, surface = 0, d.work.draw, d.surface --[[@as LuaSurface]]
    local hidden = {} -- layers not drawn
    for idx, layer in pairs(d.preset.layers) do
        if layer.preview == false then hidden[idx] = true end
    end
    local sprites = state.drawing_sprites(player.index, d.id).preview
    local entity_alpha = view.preview_opacity / 100
    local tile_alpha = entity_alpha / 2
    local rect = base_params(player, surface)
    rect.filled = true
    rect.draw_on_ground = true
    local arrow -- an entity's direction, drawn on top of its rectangle
    local runs, run -- a 1x1 cell's new rectangle starts a run (see lengthen)

    while used < budget and progress.preview_count < progress.preview_max do
        if progress.preview_tiles < #plan.tiles then
            local tile = plan.tiles[progress.preview_tiles + 1]
            progress.preview_tiles = progress.preview_tiles + 1
            used = used + lib.COST.cell
            if hidden[tile.layer] then goto continue end
            progress.tile_runs = progress.tile_runs or {}
            if lengthen(progress.tile_runs, tile.x, tile.y, tile.layer, tile.name) then
                used = used + lib.COST.lengthen
                goto continue
            end
            rect.color = palette.layer_color(tile.layer, tile_alpha)
            rect.left_top = { x = tile.x + 0.05, y = tile.y + 0.05 }
            rect.right_bottom = { x = tile.x + 0.95, y = tile.y + 0.95 }
            runs, run = progress.tile_runs, { x1 = tile.x, y1 = tile.y, x2 = tile.x, y2 = tile.y, layer = tile.layer, name = tile.name }
        elseif plan.done and (progress.preview_warnings or 0) < #plan.warnings then
            -- Tight bends: drawn once the plan is complete (the list grows while planning).
            progress.preview_warnings = (progress.preview_warnings or 0) + 1
            local circle = base_params(player, surface)
            circle.color = palette.named(view.warning_color, 0.8)
            circle.radius = 0.6
            circle.width = 3
            circle.filled = false
            circle.target = plan.warnings[progress.preview_warnings]
            table.insert(sprites, rendering.draw_circle(circle))
            progress.preview_count = progress.preview_count + 1
            used = used + lib.COST.circle
            goto continue
        elseif progress.preview_entities < settled_entities(plan) then
            local i = progress.preview_entities + 1
            local entity = plan.entities[i]
            rect.color = palette.layer_color(entity.layer, entity_alpha)
            arrow = nil
            if entity.size == 1 and not entity.w and not entity.direction then
                progress.preview_entities = i
                used = used + lib.COST.cell
                if hidden[entity.layer] then goto continue end
                local x, y = entity_cell(entity)
                progress.entity_runs = progress.entity_runs or {}
                if lengthen(progress.entity_runs, x, y, entity.layer, entity.name) then
                    used = used + lib.COST.lengthen
                    goto continue
                end
                rect.left_top = { x = x + 0.05, y = y + 0.05 }
                rect.right_bottom = { x = x + 0.95, y = y + 0.95 }
                runs, run = progress.entity_runs, { x1 = x, y1 = y, x2 = x, y2 = y, layer = entity.layer, name = entity.name }
            elseif entity.size == 1 and not entity.w then
                local j = run_end(plan.entities, i, entity_cell, settled_entities(plan))
                rect.left_top, rect.right_bottom = run_box(plan.entities, i, j, entity_cell)
                progress.preview_entities = j
                used = used + (j - i + 1) * lib.COST.cell
                if hidden[entity.layer] then goto continue end
                if entity.direction and entity.arrow ~= false then
                    local a, b = plan.entities[i].position, plan.entities[j].position
                    arrow = { center = { x = (a.x + b.x) / 2, y = (a.y + b.y) / 2 }, direction = entity.direction, scale = 1 }
                end
            elseif hidden[entity.layer] then
                progress.preview_entities = i
                used = used + lib.COST.cell
                goto continue
            elseif entity.track then
                -- Rails: a line along the piece.
                local line = base_params(player, surface)
                line.color = palette.layer_color(entity.layer, math.min(1, entity_alpha + 0.3))
                line.width = 6
                line.from, line.to = entity.track.from, entity.track.to
                table.insert(sprites, rendering.draw_line(line))
                progress.preview_entities = i
                progress.preview_count = progress.preview_count + 1
                used = used + lib.COST.line
                goto continue
            else
                local hw, hh = (entity.w or entity.size) / 2 - 0.05, (entity.h or entity.size) / 2 - 0.05
                rect.left_top = vect.sub(entity.position, { x = hw, y = hh })
                rect.right_bottom = vect.add(entity.position, { x = hw, y = hh })
                progress.preview_entities = i
                if entity.direction and entity.arrow ~= false then
                    arrow = { center = entity.position, direction = entity.direction, scale = math.min(entity.w or entity.size, entity.h or entity.size) }
                end
            end
        else
            break
        end
        table.insert(sprites, rendering.draw_rectangle(rect))
        if run then
            run.obj = sprites[#sprites]
            runs[cell_key(run.x1, run.y1)] = run
            runs, run = nil, nil
        end
        if arrow then
            draw_arrow(player, surface, sprites, arrow.center, arrow.direction, arrow.scale, math.min(1, entity_alpha + 0.4))
            progress.preview_count = progress.preview_count + 1
            used = used + lib.COST.arrow
            arrow = nil
        end
        progress.preview_count = progress.preview_count + 1
        used = used + lib.COST.rectangle
        ::continue::
    end
    if plan.done and (progress.preview_count >= progress.preview_max
        or (progress.preview_tiles >= #plan.tiles and progress.preview_entities >= #plan.entities
            and (progress.preview_warnings or 0) >= #plan.warnings)) then
        progress.preview_finished = true
        -- (the runs are only for lengthening: not kept in the save once all is drawn)
        progress.tile_runs, progress.entity_runs = nil, nil
    end
    return used
end

--- Whether everything a drawing shows is drawn (or the preview's cap was reached).
--- @param controller Controller
--- @param d Drawing
--- @return boolean
function lib.finished(controller, d)
    local progress = d.work.draw
    return (progress.curve_finished or not drawings.shown(controller, d, "draw"))
        and (progress.preview_finished or not drawings.shown(controller, d, "preview")) == true
end

--- How many objects a drawing's preview may have: what the other previews leave.
--- shortcut: set when its preview starts, so one cut short doesn't grow when others are hidden; redraw it then if players run into it.
--- @param controller Controller
--- @param d Drawing
--- @return integer
local function preview_room(controller, d)
    local room = lib.MAX_PREVIEW_OBJECTS
    drawings.each(controller, function(other)
        if other ~= d then room = room - other.work.draw.preview_count end
    end)
    return math.max(0, room)
end

--- Draw whatever the planner has produced since last time.
--- @param player LuaPlayer
--- @param controller Controller
--- @param d Drawing
--- @param budget number
--- @return number used
function lib.step(player, controller, d, budget)
    local job, progress, used = d.work.plan, d.work.draw, 0
    if not job then return 0 end
    if not progress.curve_finished and drawings.shown(controller, d, "draw") then
        used = step_curve(player, controller.view, d, job.points, job.stage ~= "sample", budget)
    end
    if not progress.preview_finished and drawings.shown(controller, d, "preview") then
        progress.preview_max = progress.preview_max or preview_room(controller, d)
        used = used + step_preview(player, controller.view, d, job.plan, budget - used)
    end
    return used
end

return lib
