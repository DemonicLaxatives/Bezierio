--- The row of icons beside the selected drawing, clicked with the pointer: Move,
--- Draw, Preview, the three builds, Blueprint. Each runs its button's handler; Move
--- can be dragged too (mover.lua). And the handle that moves a folder's drawings
--- (ui.mover): the same icon in the middle of them, with an outline.
---
--- It's shown while the player holds the pointer and the curve can be drawn, by
--- ui.widget (curve_control.place_widgets: the last click on the drawing), across
--- the way the curve runs there, so that it isn't under the next click along it. It
--- keeps its size on screen: lib.update, each tick, puts it in place again when the
--- player's zoom changed.
---
--- The icons are texts with an image in them, not sprites: the game draws lines and
--- rectangles (curves, previews) over every sprite, but texts in the order they were
--- made. Once the drawing is redrawn, the widgets are brought in front of it.
local state = require("scripts.state")
local draw = require("scripts.draw")
local curve_lib = require("scripts.curve.curve")
local curve_control = require("scripts.gui.curve_control")
local mover = require("scripts.mover")
local drawing_control = require("scripts.gui.drawing_control")
local control = require("scripts.gui.control")

local lib = {}

--- Sizes in pixels on screen, at 100% interface scale: an icon's cell, the space
--- round the cells, and from the point to the row.
lib.CELL, lib.SPACE, lib.GAP = 28, 4, 30
--- ... but at least this far from the point in tiles: past its marker's circle.
lib.MIN_GAP = 0.8
--- A text of scale 1 has an image about this many pixels high.
local IMAGE = 20

local MOVE = "utility/move_tag"
--- (the dark panel, a button and a pressed button, as in the game's windows)
local PANEL, IDLE, ACTIVE = { 0.15, 0.15, 0.15, 0.85 }, { 0.56, 0.56, 0.56 }, { 0.95, 0.74, 0.4 }

--- @param key "draw"|"preview"
--- @return fun(player: LuaPlayer)
local function toggle(key)
    return function(player)
        local d = state.drawing(player.index)
        drawing_control.set_shown(player, d.id, key, not d[key])
    end
end

--- @param action string  # gui/control.lua's
--- @return fun(player: LuaPlayer)
local function press(action)
    return function(player) control[action]({ player_index = player.index }) end
end

--- The widgets, left to right. `key`: a toggle, drawn pressed while it's on.
--- @type {name: string, image: string, key: "draw"|"preview"|nil, run: fun(player: LuaPlayer, position: Vector)}[]
lib.LIST = {
    { name = "move", image = MOVE, run = function(player, position) mover.grab(player, position) end },
    { name = "draw", image = "item/bezierio-pointer", key = "draw", run = toggle("draw") },
    { name = "preview", image = "bezierio-eye", key = "preview", run = toggle("preview") },
    { name = "normal", image = "bezierio-build", run = press("normal_build") },
    { name = "forced", image = "bezierio-force-build", run = press("build") },
    { name = "superforced", image = "bezierio-super-force-build", run = press("super_build") },
    { name = "blueprint", image = "item/blueprint", run = press("blueprint") },
}

--- @class WidgetState  # controller.work.widget
--- @field key string          # what they were drawn for
--- @field at table            # ui.widget then (another one since: these are about to go)
--- @field zoom number|nil     # ... and placed for (nil: not shown)
--- @field raised boolean|nil  # in front of the finished drawing

--- @alias WidgetBox {x1: number, y1: number, x2: number, y2: number}

--- Where the panel and the cells are in the world at a zoom.
--- @param player LuaPlayer
--- @param at {x: number, y: number, vertical: boolean}  # ui.widget
--- @param zoom number
--- @return WidgetBox panel, WidgetBox[] cells
local function boxes(player, at, zoom)
    local px = player.display_scale / (32 * zoom)
    local cell, space, gap = lib.CELL * px, lib.SPACE * px, math.max(lib.GAP * px, lib.MIN_GAP)
    local w, h = #lib.LIST * (cell + space) + space, cell + 2 * space
    -- (left of a curve going up or down: a point's name is at its right)
    local x = at.vertical and at.x - gap - w or at.x - w / 2
    local y = at.vertical and at.y - h / 2 or at.y - gap - h
    local cells = {}
    for i = 1, #lib.LIST do
        local left = x + space + (i - 1) * (cell + space)
        cells[i] = { x1 = left, y1 = y + space, x2 = left + cell, y2 = y + space + cell }
    end
    return { x1 = x, y1 = y, x2 = x + w, y2 = y + h }, cells
end

--- Put the drawn widgets (in `show`'s order) where they belong at the player's zoom.
--- @param player LuaPlayer
--- @param controller Controller
--- @param now WidgetState
local function place(player, controller, now)
    now.zoom = player.zoom
    local panel, cells = boxes(player, now.at, now.zoom)
    local objects, i = state.sprites(player.index).widget, 0
    local function corners(box)
        i = i + 1
        if objects[i].valid then objects[i].set_corners({ box.x1, box.y1 }, { box.x2, box.y2 }) end
    end
    while objects[i + 1] do
        corners(panel)
        for _, cell in ipairs(cells) do
            corners(cell)
            i = i + 1
            if objects[i].valid then objects[i].target = { (cell.x1 + cell.x2) / 2, (cell.y1 + cell.y2) / 2 } end
        end
    end
end

--- @param player LuaPlayer
--- @param image string
--- @param at Vector|number[]
--- @param mode ScriptRenderMode
--- @return LuaRenderObject
local function icon(player, image, at, mode)
    return rendering.draw_text {
        text = "[img=" .. image .. "]", use_rich_text = true, color = { 1, 1, 1 },
        scale = lib.CELL * 0.8 / IMAGE * player.display_scale, scale_with_zoom = true,
        alignment = "center", vertical_alignment = "middle", target = at,
        surface = player.surface, players = { player.index }, render_mode = mode,
    }
end

--- @param player LuaPlayer
--- @param controller Controller
--- @param d Drawing
--- @param now WidgetState
local function show(player, controller, d, now)
    local objects = {}
    state.sprites(player.index).widget = objects
    local nowhere = { 0, 0 } -- (placed below)
    for _, mode in ipairs(draw.render_modes(player.index)) do
        local function rectangle(color)
            objects[#objects + 1] = rendering.draw_rectangle {
                color = color, filled = true, left_top = nowhere, right_bottom = nowhere,
                surface = d.surface --[[@as LuaSurface]], players = { player.index }, render_mode = mode,
            }
        end
        rectangle(PANEL)
        for _, widget in ipairs(lib.LIST) do
            local on = widget.key and d[widget.key] or widget.image == MOVE and controller.ui.pointer_mode == "move"
            rectangle(on and ACTIVE or IDLE)
            objects[#objects + 1] = icon(player, widget.image, nowhere, mode)
        end
    end
    place(player, controller, now)
end

--- @param player LuaPlayer
--- @param controller Controller
local function clear(player, controller)
    controller.work.widget = nil
    local sprites = state.sprites(player.index)
    for _, object in ipairs(sprites.widget or {}) do if object.valid then object.destroy() end end
    sprites.widget = nil
end

-- The handle that moves a folder ---------------------------------------------------

--- Where the handle is: its middle and half its width in tiles; nil: not shown.
--- @param player LuaPlayer
--- @return Vector|nil middle, number half
local function handle(player)
    local by, box = (state.ui(player.index).mover or {}).by, mover.box(player)
    if not (box and curve_control.holds_pointer(player)) then return nil, 0 end
    local at = mover.middle(box)
    return { x = at.x + (by and by.x or 0), y = at.y + (by and by.y or 0) }, lib.CELL * player.display_scale / (64 * player.zoom)
end

--- Show the handle, the outline of what it moves, and how far it was dragged. Drawn
--- again whenever any of that (or the zoom) changes.
--- @param player LuaPlayer
--- @param controller Controller
local function update_handle(player, controller)
    local sprites, mine = state.sprites(player.index), controller.ui.mover
    if not mine and not sprites.mover then return end
    local at, half = handle(player)
    local box, by = mine and mine.box, mine and mine.by
    local key = at and table.concat({ at.x, at.y, half, box.x1, box.y1, box.x2, box.y2, tostring(mine.held), tostring(by ~= nil),
        #draw.render_modes(player.index) }, " ")
    if key == controller.work.mover then return end
    controller.work.mover = key
    for _, object in ipairs(sprites.mover or {}) do if object.valid then object.destroy() end end
    sprites.mover = nil
    if not at then return end
    local objects, x, y = {}, by and by.x or 0, by and by.y or 0
    sprites.mover = objects
    for _, mode in ipairs(draw.render_modes(player.index)) do
        local common = { surface = player.surface, players = { player.index }, render_mode = mode }
        local function add(draw_fn, params)
            for k, v in pairs(common) do params[k] = v end
            objects[#objects + 1] = draw_fn(params)
        end
        add(rendering.draw_rectangle, { color = ACTIVE, width = 2, filled = false,
            left_top = { box.x1 + x, box.y1 + y }, right_bottom = { box.x2 + x, box.y2 + y } })
        add(rendering.draw_rectangle, { color = (by or mine.held) and ACTIVE or IDLE, filled = true,
            left_top = { at.x - half, at.y - half }, right_bottom = { at.x + half, at.y + half } })
        objects[#objects + 1] = icon(player, MOVE, at, mode)
        if by then
            add(rendering.draw_text, { text = string.format("%+g, %+g", by.x, by.y), color = { 1, 1, 1 }, scale = 1.5 * player.display_scale,
                scale_with_zoom = true, alignment = "center", target = { at.x, at.y + 1.2 * half } })
        end
    end
end

--- Show, move or hide the widgets (each tick: jobs.lua).
--- @param player LuaPlayer
--- @param controller Controller
function lib.update(player, controller)
    update_handle(player, controller)
    local work, at, d = controller.work, controller.ui.widget, state.drawing(player.index)
    if not (at and d.id and curve_control.holds_pointer(player) and d.surface == player.surface) then
        if work.widget then clear(player, controller) end
        return
    end
    local key = table.concat({ d.id, d.revision, at.x, at.y, tostring(at.vertical), tostring(d.draw), tostring(d.preview),
        tostring(controller.ui.pointer_mode),
        player.display_scale, #draw.render_modes(player.index) }, " ")
    local now = work.widget
    if not now or now.key ~= key then
        clear(player, controller)
        now = { key = key, at = at }
        work.widget = now
        if curve_lib.is_drawable(d.curve) then show(player, controller, d, now) end
    elseif now.zoom and now.zoom ~= player.zoom then
        place(player, controller, now)
    end
    if now.raised or not now.zoom or controller.queue[1] or d.work.revision ~= d.revision or not draw.finished(controller, d) then return end
    for _, object in ipairs(state.sprites(player.index).widget) do if object.valid then object.bring_to_front() end end
    now.raised = true
end

--- A click: whether it's on the widgets, where nothing else should take it.
--- @param player LuaPlayer
--- @param position Vector
--- @param run boolean|nil  # press the one under it
--- @return boolean
function lib.click(player, position, run)
    local controller = state.get(player.index)
    local at, half = handle(player)
    if at and math.abs(position.x - at.x) <= half and math.abs(position.y - at.y) <= half then
        if run then mover.grab(player, position, controller.ui.mover.id) end
        return true
    end
    local now = controller.work.widget
    if not (now and now.zoom and now.at == controller.ui.widget) then return false end
    local function inside(box)
        return position.x >= box.x1 and position.x <= box.x2 and position.y >= box.y1 and position.y <= box.y2
    end
    local panel, cells = boxes(player, now.at, now.zoom)
    if not inside(panel) then return false end
    for i, cell in ipairs(cells) do
        if run and inside(cell) then
            lib.LIST[i].run(player, position)
            break
        end
    end
    return true
end

--- The middle of a widget, for the tests; nil while they aren't shown.
--- @param player LuaPlayer
--- @param name string
--- @return Vector|nil
function lib.position(player, name)
    if name == "handle" then return (handle(player)) end
    local now = state.get(player.index).work.widget
    if not (now and now.zoom) then return nil end
    local _, cells = boxes(player, now.at, now.zoom)
    for i, widget in ipairs(lib.LIST) do
        if widget.name == name then return { x = (cells[i].x1 + cells[i].x2) / 2, y = (cells[i].y1 + cells[i].y2) / 2 } end
    end
    return nil
end

return lib
