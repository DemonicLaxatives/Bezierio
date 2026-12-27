--- All rendering: the drawings' curves and build previews, and the selected one's
--- control points. The points and the curves go on the map too (draw.render_modes),
--- larger by view.map_scale, and so do the previews (the preview_on_map setting).
--- Everything is drawn on the drawing's own surface.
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
local planner = require("scripts.build.planner")
local cell_key = require("scripts.build.plan.common").cell_key

local lib = {}

--- Don't flood the renderer: at most this many objects in a player's previews
--- together, the map's copies included (the map setting bezierio-preview-limit).
--- Neighbouring cells share rectangles, so it takes huge builds, or hundreds of
--- drawings, to reach it.
--- @return integer
function lib.preview_limit()
    local setting = settings.global["bezierio-preview-limit"]
    return setting and setting.value --[[@as integer]] or 100000
end

--- Curve segments are at least this long (samples are denser than needed for drawing).
lib.CURVE_SEGMENT = 0.5
--- ... and go on while the curve runs (nearly) straight, up to this long, as long as
--- it stays within this many tiles of them: many drawings have mostly straight curves.
lib.STRAIGHT_SEGMENT, lib.STRAIGHT_TOLERANCE = 8, 0.02

--- How a pencil stroke's trail looks, while drawing and kept on show after.
lib.TRAIL = { color = { 1, 0.5, 0 }, width = 2 }

--- Work units per render object, for budgeting.
--- (measured: draw_line ~2.5 µs, setting a line's ends ~0.4 µs, moving a sample ~0.2 µs;
--- lengthen: a drawn rectangle by a cell; shift: reading where an object is, and moving it)
lib.COST = { line = 2, rectangle = 2, destroy = 1, circle = 2, cell = 0.5, arrow = 2, move_line = 0.4, move_point = 0.1, lengthen = 0.5, shift = 1 }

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

--- Belts have an arrow every this many cells along their line.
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
    if key == "preview" then progress.tile_runs, progress.entity_runs, progress.blocks = nil, nil, nil end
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

--- @class DrawingShift: PlanShift
--- @field cache "curve"|"preview"|nil  # the render objects it's at, once the plan is moved
--- @field object integer|nil           # ... and the last one moved

--- Start moving a drawing's plan and picture along with its curve. A preview half
--- drawn is drawn again, from the moved plan.
--- @param player LuaPlayer
--- @param d Drawing
function lib.start_shift(player, d)
    if d.work.draw.preview_runs then hide(player, d, "preview") end
    d.work.shift = { x = d.shift.x, y = d.shift.y }
end

--- @param object LuaRenderObject
--- @param x integer
--- @param y integer
local function shift_object(object, x, y)
    local function moved(target)
        local p = target.position
        return { x = p.x + x, y = p.y + y }
    end
    local type = object.type
    if type == "rectangle" then
        object.set_corners(moved(object.left_top), moved(object.right_bottom))
    elseif type == "line" then
        object.from, object.to = moved(object.from), moved(object.to)
    elseif type == "polygon" then
        local vertices = {}
        for i, v in ipairs(object.vertices) do vertices[i] = moved(v) end
        object.vertices = vertices
    else
        object.target = moved(object.target)
    end
end

--- Move a drawing's plan (if it still has one) and render objects by work.shift, up
--- to the budget.
--- @param player LuaPlayer
--- @param d Drawing
--- @param budget number
--- @return number used
function lib.step_shift(player, d, budget)
    local move, used = d.work.shift --[[@as DrawingShift]], 0
    if not move.cache then
        local done = true
        if d.work.plan then done, used = planner.shift(d.work.plan, move, budget) end
        if not done then return used end
        move.cache, move.object = "curve", 0
    end
    local sprites = state.drawing_sprites(player.index, d.id)
    while move.cache and used < budget do
        move.object = move.object + 1
        local object = sprites[move.cache][move.object]
        if object then
            if object.valid then shift_object(object, move.x, move.y) end
            used = used + lib.COST.shift
        else
            move.cache, move.object = move.cache == "curve" and "preview" or nil, 0
        end
    end
    if not move.cache then d.work.shift = nil end
    return used
end

--- @param entity PlannedEntity
local function entity_cell(entity)
    return math.floor(entity.position.x), math.floor(entity.position.y)
end

--- @class PreviewRun  # a drawn rectangle of 1x1 cells
--- @field obj LuaRenderObject
--- @field x1 integer  # its cells: x1..x2, y1..y2 (one row or one column, until lib.step joins them to blocks)
--- @field y1 integer
--- @field x2 integer
--- @field y2 integer
--- @field layer integer
--- @field name string
--- @field tile true|nil  # tiles (fainter), not entities
--- @field gone true|nil  # joined to another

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

--- Join a drawn rectangle with the one right of it or below it, if together they
--- make a rectangle of the same layer and name. The older object stays: the arrows
--- on either were drawn after it, so it doesn't cover them.
--- @param blocks table<integer, PreviewRun>  # a layer's, by their top left cell
--- @param run PreviewRun
--- @return boolean joined
local function join(blocks, run)
    local other = blocks[cell_key(run.x2 + 1, run.y1)]
    if not (other and other.y2 == run.y2 and other.name == run.name) then
        other = blocks[cell_key(run.x1, run.y2 + 1)]
        if not (other and other.x2 == run.x2 and other.name == run.name) then return false end
    end
    if not (other.obj.valid and run.obj.valid) then return false end
    blocks[cell_key(other.x1, other.y1)] = nil
    other.gone = true
    run.x2, run.y2 = other.x2, other.y2
    local spare = other.obj
    if spare.id < run.obj.id then
        spare, run.obj = run.obj, spare
        run.obj.left_top = { x = run.x1 + 0.05, y = run.y1 + 0.05 }
    end
    run.obj.right_bottom = { x = run.x2 + 0.95, y = run.y2 + 0.95 }
    spare.destroy() -- (its place in the list stays: a few invalid objects)
    return true
end

--- Draw what's planned so far: a rectangle per run of cells (lengthen) or bigger
--- entity, belts' arrows, the bends' warnings. Once the plan is all drawn (or the
--- limit reached), neighbouring runs are joined to blocks, and those copied to the
--- map: progress.preview_phase.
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
    local on_map = state.setting(player.index, "preview_on_map") == true
    local modes, map_scale = on_map and GAME_AND_MAP or GAME_ONLY, lib.map_scale(view)
    local entity_alpha = view.preview_opacity / 100
    local tile_alpha = entity_alpha / 2
    local rect = base_params(player, surface)
    rect.filled = true
    rect.draw_on_ground = true
    progress.preview_runs = progress.preview_runs or {}
    local runs = progress.preview_runs

    --- One cell: lengthens the run next to it, or starts one.
    --- @param ends "tile_runs"|"entity_runs"
    local function draw_cell(ends, x, y, layer, name)
        progress[ends] = progress[ends] or {}
        if lengthen(progress[ends], x, y, layer, name) then
            used = used + lib.COST.lengthen
            return
        end
        local tile = ends == "tile_runs" or nil
        rect.color = palette.layer_color(layer, tile and tile_alpha or entity_alpha)
        rect.left_top, rect.right_bottom = { x = x + 0.05, y = y + 0.05 }, { x = x + 0.95, y = y + 0.95 }
        local obj = rendering.draw_rectangle(rect)
        sprites[#sprites + 1] = obj
        local run = { obj = obj, x1 = x, y1 = y, x2 = x, y2 = y, layer = layer, name = name, tile = tile }
        progress[ends][cell_key(x, y)] = run
        runs[#runs + 1] = run
        progress.preview_count = progress.preview_count + 1
        used = used + lib.COST.rectangle
    end
    --- Something that isn't in a run: on the map at once.
    local function draw_single(draw_fn, params, cost)
        lib.draw_each_mode(modes, map_scale, sprites, draw_fn, params)
        progress.preview_count = progress.preview_count + 1
        used = used + cost * #modes
    end
    local function arrow(center, direction, scale)
        draw_arrow(player, surface, sprites, center, direction, scale, math.min(1, entity_alpha + 0.4))
        progress.preview_count = progress.preview_count + 1
        used = used + lib.COST.arrow
    end

    while not progress.preview_phase and used < budget do
        local capped = progress.preview_count >= progress.preview_max
        if not capped and progress.preview_tiles < #plan.tiles then
            local tile = plan.tiles[progress.preview_tiles + 1]
            progress.preview_tiles = progress.preview_tiles + 1
            used = used + lib.COST.cell
            if not hidden[tile.layer] then draw_cell("tile_runs", tile.x, tile.y, tile.layer, tile.name) end
        elseif not capped and plan.done and (progress.preview_warnings or 0) < #plan.warnings then
            -- Tight bends: drawn once the plan is complete (the list grows while planning).
            progress.preview_warnings = (progress.preview_warnings or 0) + 1
            local circle = base_params(player, surface)
            circle.color = palette.named(view.warning_color, 0.8)
            circle.radius = 0.6
            circle.width = 3
            circle.filled = false
            circle.target = plan.warnings[progress.preview_warnings]
            draw_single(rendering.draw_circle, circle, lib.COST.circle)
        elseif not capped and progress.preview_entities < settled_entities(plan) then
            local i = progress.preview_entities + 1
            local entity = plan.entities[i]
            progress.preview_entities = i
            used = used + lib.COST.cell
            if hidden[entity.layer] then goto continue end
            local directed = entity.direction and entity.arrow ~= false
            if entity.size == 1 and not entity.w then
                local x, y = entity_cell(entity)
                draw_cell("entity_runs", x, y, entity.layer, entity.name)
                if directed then
                    -- (a path layer lists its cells in order along the line)
                    local last, near = plan.entities[i - 1], false
                    if last and last.layer == entity.layer and last.name == entity.name then
                        near = math.abs(last.position.x - entity.position.x) + math.abs(last.position.y - entity.position.y) == 1
                    end
                    progress.preview_arrow = near and ((progress.preview_arrow or 0) + 1) % lib.ARROW_RUN or 0
                    if progress.preview_arrow == 0 then arrow(entity.position, entity.direction, 1) end
                end
            elseif entity.track then
                -- Rails: a line along the piece.
                local line = base_params(player, surface)
                line.color = palette.layer_color(entity.layer, math.min(1, entity_alpha + 0.3))
                line.width = 6
                line.from, line.to = entity.track.from, entity.track.to
                draw_single(rendering.draw_line, line, lib.COST.line)
            else
                local w, h = entity.w or entity.size, entity.h or entity.size
                local half = { x = w / 2 - 0.05, y = h / 2 - 0.05 }
                rect.color = palette.layer_color(entity.layer, entity_alpha)
                rect.left_top, rect.right_bottom = vect.sub(entity.position, half), vect.add(entity.position, half)
                draw_single(rendering.draw_rectangle, rect, lib.COST.rectangle)
                if directed then arrow(entity.position, entity.direction, math.min(w, h)) end
            end
        elseif plan.done then
            progress.preview_partial = progress.preview_tiles < #plan.tiles or progress.preview_entities < #plan.entities
                or (progress.preview_warnings or 0) < #plan.warnings or nil
            progress.preview_phase, progress.preview_cursor = "index", 1
            progress.tile_runs, progress.entity_runs, progress.blocks = nil, nil, {}
        else
            break
        end
        ::continue::
    end

    while progress.preview_phase and used < budget do
        local run, phase = runs[progress.preview_cursor], progress.preview_phase
        if not run then
            progress.preview_cursor = 1
            progress.preview_phase = phase == "index" and "join" or phase == "join" and on_map and "map" or nil
            if not progress.preview_phase then
                progress.preview_finished = true
                -- (the runs are only for drawing: not kept in the save)
                progress.preview_runs, progress.preview_cursor, progress.preview_arrow, progress.blocks = nil, nil, nil, nil
            end
        else
            local blocks = progress.blocks[run.layer] or {}
            progress.blocks[run.layer] = blocks
            if phase == "join" and not run.gone and join(blocks, run) then
                progress.preview_count = progress.preview_count - 1
                used = used + lib.COST.destroy + lib.COST.lengthen
            else
                if phase == "index" then
                    blocks[cell_key(run.x1, run.y1)] = run
                elseif phase == "map" and not run.gone then
                    rect.color = palette.layer_color(run.layer, run.tile and tile_alpha or entity_alpha)
                    rect.left_top, rect.right_bottom = { x = run.x1 + 0.05, y = run.y1 + 0.05 }, { x = run.x2 + 0.95, y = run.y2 + 0.95 }
                    rect.render_mode = "chart"
                    sprites[#sprites + 1] = rendering.draw_rectangle(rect)
                    used = used + lib.COST.rectangle
                end
                used = used + lib.COST.cell
                progress.preview_cursor = progress.preview_cursor + 1
            end
        end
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

--- How many objects a drawing's preview may have in the world: what the other
--- previews leave (on the map there are as many at most).
--- shortcut: set when its preview starts, so one cut short doesn't grow when others are hidden; redraw it then if players run into it.
--- @param player LuaPlayer
--- @param controller Controller
--- @param d Drawing
--- @return integer
local function preview_room(player, controller, d)
    local room = lib.preview_limit() / (state.setting(player.index, "preview_on_map") and 2 or 1)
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
        progress.preview_max = progress.preview_max or preview_room(player, controller, d)
        used = used + step_preview(player, controller.view, d, job.plan, budget - used)
    end
    return used
end

return lib
