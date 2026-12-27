--- Moving whole curves: the selected drawing's (the move icon beside it, the
--- window's move mode), or every drawing in a folder at once (the drawing manager's
--- Move button puts a handle in the middle of them: ui.mover). widgets.lua draws the
--- icon and the handle; custom_input.lua passes on the pencil's drags.
---
--- A press on either grabs it (ui.grab). Dragged with the pencil, the selected curve
--- follows the cursor; a folder's outline does, and its drawings on release. Without
--- a drag (the plain pointer has none), the next click says where the middle goes.
---
--- Moves are by whole tiles, two with rails (the move_on_grid setting; off: by
--- hundredths of a tile), so that the plans can be moved along: state.moved.
local vect = require("scripts.vector_math")
local curve_lib = require("scripts.curve.curve")
local drawings = require("scripts.drawings")
local state = require("scripts.state")
local curve_control = require("scripts.gui.curve_control")

local lib = {}

--- How far a drag may start from the press it belongs to, in tiles.
lib.PRESS_RADIUS = 1

--- @class Grab  # ui.grab
--- @field press Vector
--- @field id integer|nil     # the folder (or drawing) whose handle it is; nil: the selected drawing's icon
--- @field start Vector|nil   # where its drag started, once it moves
--- @field step number|nil    # ... the grid it moves on
--- @field by Vector          # ... how far it has moved

--- @class Mover  # ui.mover
--- @field id integer         # the folder or drawing it moves
--- @field box {x1: number, y1: number, x2: number, y2: number}|nil  # round its drawings here (nil: not known, state.lua's bump)
--- @field by Vector|nil      # dragged this far
--- @field held true|nil      # the next click says where the middle goes

--- The drawings under a node that a move takes along: those on the player's surface.
--- @param player LuaPlayer
--- @param id integer
--- @param fn fun(d: Drawing)
local function each_here(player, id, fn)
    drawings.each(state.get(player.index), function(d)
        if d.surface == player.surface then fn(d) end
    end, id)
end

--- The grid moves of a node go by, in tiles.
--- @param player LuaPlayer
--- @param id integer
--- @return number
local function grid(player, id)
    if not state.setting(player.index, "move_on_grid") then return 0.01 end
    local step = 1
    each_here(player, id, function(d)
        for _, layer in pairs(d.preset.layers) do
            if layer.type == "straight-rail" then step = 2 end
        end
    end)
    return step
end

--- @param step number
--- @param from Vector
--- @param to Vector
--- @return Vector
local function offset(step, from, to)
    return { x = math.floor((to.x - from.x) / step + 0.5) * step, y = math.floor((to.y - from.y) / step + 0.5) * step }
end

--- Move every drawing under a node (hidden ones too) that's on the player's surface.
--- @param player LuaPlayer
--- @param id integer
--- @param x number
--- @param y number
local function move(player, id, x, y)
    if x == 0 and y == 0 then return end
    local controller = state.get(player.index)
    local ui = controller.ui
    each_here(player, id, function(d)
        state.moved(controller, d, x, y, drawings.translate(d, x, y))
        if d.id ~= ui.drawing then return end
        state.request_point_redraw(player.index)
        local at = ui.widget
        if at then ui.widget = { x = at.x + x, y = at.y + y, vertical = at.vertical } end
    end)
end

--- Move the selected drawing so that its centre lands on a position, or on the grid
--- beside it.
--- @param player LuaPlayer
--- @param position Vector
function lib.move_to(player, position)
    local id, center = state.ui(player.index).drawing, curve_lib.center(state.curve(player.index))
    if not (id and center) then return end
    local by = offset(grid(player, id), center, position)
    move(player, id, by.x, by.y)
    curve_control.refresh_points(player)
end

--- The box round the drawings the handle moves; nil: none on this surface.
--- @param player LuaPlayer
--- @return {x1: number, y1: number, x2: number, y2: number}|nil
function lib.box(player)
    local mover = state.ui(player.index).mover
    if not mover then return nil end
    if mover.box then return mover.box end
    local corners = {}
    each_here(player, mover.id, function(d)
        if not d.box and curve_lib.is_drawable(d.curve) then d.box = drawings.box_of(curve_lib.samples(d.curve, drawings.HIT_STEP)) end
        local box = d.box or drawings.box_of(curve_lib.active(d.curve))
        if box then
            corners[#corners + 1], corners[#corners + 2] = { x = box.x1, y = box.y1 }, { x = box.x2, y = box.y2 }
        end
    end)
    mover.box = drawings.box_of(corners)
    return mover.box
end

--- @param box {x1: number, y1: number, x2: number, y2: number}
--- @return Vector
function lib.middle(box)
    return { x = (box.x1 + box.x2) / 2, y = (box.y1 + box.y2) / 2 }
end

--- Show the handle for a node's drawings.
--- @param player LuaPlayer
--- @param id integer
function lib.start(player, id)
    local ui = state.ui(player.index)
    ui.mover, ui.grab = { id = id }, nil
    curve_control.take_pointer(player)
end

--- Take the handle away.
--- @param player LuaPlayer
function lib.stop(player)
    local ui = state.ui(player.index)
    ui.mover = nil
    if ui.grab and ui.grab.id then ui.grab = nil end
end

--- The icon or the handle was pressed. Pressed again without a drag: let go of.
--- @param player LuaPlayer
--- @param position Vector
--- @param id integer|nil  # the handle's node (nil: the icon)
function lib.grab(player, position, id)
    local ui = state.ui(player.index)
    ui.grab = { press = { x = position.x, y = position.y }, id = id, by = { x = 0, y = 0 } }
    if id then
        ui.mover.held = not ui.mover.held or nil
    else
        curve_control.set_move_mode(player, ui.pointer_mode ~= "move")
    end
end

--- A click while the handle is held: the middle goes there.
--- @param player LuaPlayer
--- @param position Vector
--- @return boolean done
function lib.place(player, position)
    local mover, box = state.ui(player.index).mover, lib.box(player)
    if not (mover and mover.held and box) then return false end
    mover.held = nil
    local by = offset(grid(player, mover.id), lib.middle(box), position)
    move(player, mover.id, by.x, by.y)
    curve_control.refresh_points(player)
    return true
end

--- A pencil drag's event: moves what its press grabbed.
--- @param player LuaPlayer
--- @param start Vector     # where the drag started
--- @param cursor Vector
--- @param released boolean
--- @return boolean taken   # false: not this drag's
function lib.drag(player, start, cursor, released)
    local ui = state.ui(player.index)
    local grab = ui.grab
    if not grab or vect.distance(grab.start or grab.press, start) > (grab.start and 0 or lib.PRESS_RADIUS) then return false end
    local id = grab.id or ui.drawing
    if not id or not grab.start and cursor.x == start.x and cursor.y == start.y then
        if released then ui.grab = nil end
        return true -- (a click)
    end
    if not grab.start then
        grab.start, grab.step = { x = start.x, y = start.y }, grid(player, id)
        if grab.id then ui.mover.held = nil else curve_control.set_move_mode(player, false) end
    end
    local by = offset(grab.step, start, cursor)
    if grab.id then
        ui.mover.by = by
        if released then
            ui.mover.by = nil
            move(player, id, by.x, by.y)
        end
    else
        move(player, id, by.x - grab.by.x, by.y - grab.by.y)
    end
    grab.by = by
    if released then
        ui.grab = nil
        curve_control.refresh_points(player)
    end
    return true
end

--- A drag cancelled (Esc): everything back where it was.
--- @param player LuaPlayer
--- @param start Vector
function lib.cancel(player, start)
    local ui = state.ui(player.index)
    local grab = ui.grab
    if not (grab and grab.start and vect.distance(grab.start, start) == 0) then return end
    ui.grab = nil
    if grab.id then
        ui.mover.by = nil
    elseif ui.drawing then
        move(player, ui.drawing, -grab.by.x, -grab.by.y)
        curve_control.refresh_points(player)
    end
end

return lib
