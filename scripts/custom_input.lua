--- The curve pointer in the world. It edits the active kind's points: the spline's
--- control points, or a shape's handles.
---
--- Left click: on a point, select it; with a point selected, move it there (it
--- stays selected); otherwise add a point at the end (shapes: until they have all
--- their handles). Shift + left click: add a spline point into the nearest stretch
--- of curve (and select it). Right click: with a point selected, deselect it;
--- otherwise remove the point under the cursor. Alt + mouse wheel: select the
--- next / previous point.
---
--- In a definition's tab (curve/tabs.lua) it sets the tab's steps instead: left
--- click on a marker picks its step (unless a step waits to be set and none is
--- picked), else sets the step picked (it stays picked), else the next one not
--- set; right click unpicks, else unsets the step under the cursor.
---
--- In move mode (the move button), left click moves the curve's centre there and
--- right click leaves move mode.
---
--- Freehand: the pointer is the pencil, a selection tool. Drag to draw: the
--- stroke replaces the drawing (simplified, curve.set_stroke); an alt-select drag
--- (shift by default) adds it to the end of the drawing instead. Its clicks only
--- count in move mode. The engine sends the drag's cursor positions "best
--- effort" (they may be dropped); the release always comes.
local vect = require("scripts.vector_math")
local curve_lib = require("scripts.curve.curve")
local tabs = require("scripts.curve.tabs")
local curve_control = require("scripts.gui.curve_control")
local state = require("scripts.state")
local draw = require("scripts.draw")

local lib = {}

--- How close (in tiles) a click must be to a point to select or remove it.
lib.PICK_RADIUS = 1

--- Clicks on any GUI are not meant as world positions. Check both: `element` is
--- not reported for every part of a widget (e.g. slider clicks), `in_gui` is.
--- @param e EventData.CustomInputEvent
local function on_gui(e)
    return e.in_gui or e.element ~= nil
end

--- The player, if this input is a world action with the pointer in hand.
--- @param e EventData.CustomInputEvent
--- @return LuaPlayer|nil
local function pointer_player(e)
    local player = game.get_player(e.player_index)
    if not player or on_gui(e) or not curve_control.holds_pointer(player) then return nil end
    if curve_control.holds_pencil(player) and state.ui(player.index).pointer_mode ~= "move" then return nil end
    return player
end

--- @param e EventData.CustomInputEvent
function lib.on_pointer(e)
    local player = pointer_player(e)
    if not player then return end

    local ui, curve = state.ui(player.index), state.curve(player.index)
    local position = e.cursor_position --[[@as Vector]]
    if ui.pointer_mode == "move" then
        curve_lib.move_to(curve, position)
        state.request_point_redraw(player.index)
        curve_control.points_changed(player)
        return
    end
    if tabs.active(curve) then
        -- A definition's tab: the step picked is set (and stays picked), else the
        -- next one to set; a marker under the cursor picks its step, unless a
        -- step waits to be set (it may need a click right beside a marker).
        local near = tabs.near(curve, position, lib.PICK_RADIUS)
        if near and near ~= ui.selected_point and (ui.selected_point or not tabs.next_step(curve)) then
            curve_control.select_point(player, near)
            return
        end
        local step = ui.selected_point or tabs.next_step(curve)
        if not (step and tabs.click(curve, step, position)) then return end
        state.request_point_redraw(player.index)
        curve_control.points_changed(player)
        return
    end
    local near = curve_lib.point_near(curve, position, lib.PICK_RADIUS)
    if near then
        if near ~= ui.selected_point then curve_control.select_point(player, near) end
    elseif ui.selected_point and curve_lib.active(curve)[ui.selected_point] then
        curve_lib.set_point(curve, ui.selected_point, position)
        curve_control.points_changed(player)
    else
        if not curve_lib.append(curve, position) then return end
        curve_control.points_changed(player)
    end
end

--- @param e EventData.CustomInputEvent
function lib.on_pointer_insert(e)
    local player = pointer_player(e)
    if not player then return end

    local curve = state.curve(player.index)
    local position = e.cursor_position --[[@as Vector]]
    if state.ui(player.index).pointer_mode == "move" or not curve_lib.is_spline(curve) then
        lib.on_pointer(e)
        return
    end
    local idx = curve_lib.insert(curve, curve_lib.insertion_index(curve, position), position)
    state.ui(player.index).selected_point = idx
    state.request_redraw(player.index)
    curve_control.points_changed(player)
end

--- @param e EventData.CustomInputEvent
function lib.on_pointer_remove(e)
    local player = pointer_player(e)
    if not player then return end

    local ui = state.ui(player.index)
    if ui.pointer_mode == "move" then
        curve_control.set_move_mode(player, false)
        return
    end
    if ui.selected_point then
        curve_control.select_point(player, nil)
        return
    end
    local curve = state.curve(player.index)
    if tabs.active(curve) then
        -- (a definition's tab: the step under the cursor is unset, asked for again)
        local near = tabs.near(curve, e.cursor_position --[[@as Vector]], lib.PICK_RADIUS)
        if near then
            tabs.unset(curve, near)
            state.request_point_redraw(player.index)
            curve_control.points_changed(player)
        end
        return
    end
    local near = curve_lib.point_near(curve, e.cursor_position --[[@as Vector]], lib.PICK_RADIUS)
    if near then curve_control.remove_point(player, near) end
end

--- @param e EventData.CustomInputEvent
--- @param step integer  # +1 next, -1 previous
local function cycle(e, step)
    local player = pointer_player(e)
    if not player then return end
    local selected = state.ui(player.index).selected_point
    local curve = state.curve(player.index)
    local def = tabs.active(curve)
    local count = def and #def.steps or #curve_lib.active(curve)
    if not selected or count == 0 then return end
    curve_control.select_point(player, (selected - 1 + step) % count + 1)
end

--- @param e EventData.CustomInputEvent
function lib.on_select_next(e) cycle(e, 1) end

--- @param e EventData.CustomInputEvent
function lib.on_select_previous(e) cycle(e, -1) end

--- Keep the pointer button in sync (and the tool in hand to the kind: the take
--- pointer key spawns the pointer). The selection stays when the pointer is put away.
--- @param e EventData.on_player_cursor_stack_changed
function lib.on_cursor_changed(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    curve_control.sync_tool(player)
    curve_control.sync_pointer_button(player)
end

-- The pencil --------------------------------------------------------------------

--- The stroke being drawn (ui.stroke: its points and trail lines), if this is a
--- pencil drag (select or alt-select) outside move mode.
--- @param e EventData.on_player_start_selected_area|EventData.on_player_change_selected_area|EventData.on_player_selected_area
--- @return table|nil ui
local function pencil_ui(e)
    if e.item ~= curve_control.PENCIL then return nil end
    local mode = e.selection_mode
    if mode ~= defines.selection_mode.select and mode ~= defines.selection_mode.alt_select then return nil end
    local ui = state.ui(e.player_index)
    if ui.pointer_mode == "move" then return nil end
    return ui
end

--- Drop the stroke and its trail.
--- @param ui table
--- @return Vector[]|nil points
local function end_stroke(ui)
    local stroke = ui.stroke
    ui.stroke = nil
    if not stroke then return nil end
    for _, line in ipairs(stroke.lines) do if line.valid then line.destroy() end end
    return stroke.points
end

--- Add a cursor position to the stroke and draw the trail up to it (in the world,
--- and on the map unless the player turned map drawing off).
--- @param e EventData.on_player_start_selected_area|EventData.on_player_change_selected_area|EventData.on_player_selected_area
--- @param stroke table
local function extend(e, stroke)
    local last, p = stroke.points[#stroke.points], e.cursor_position
    if p.x == last.x and p.y == last.y then return end
    stroke.points[#stroke.points + 1] = { x = p.x, y = p.y }
    -- (on the map too, as the curve is)
    draw.draw_each_mode(draw.render_modes(e.player_index), draw.map_scale(state.view(e.player_index)), stroke.lines,
        rendering.draw_line, { color = draw.TRAIL.color, width = draw.TRAIL.width, from = last, to = p, surface = e.surface, players = { e.player_index } })
end

--- @param e EventData.on_player_start_selected_area
function lib.on_stroke_start(e)
    local ui = pencil_ui(e)
    if not ui then return end
    end_stroke(ui)
    ui.stroke = { points = { { x = e.position.x, y = e.position.y } }, lines = {} }
    extend(e, ui.stroke)
end

--- @param e EventData.on_player_change_selected_area
function lib.on_stroke_change(e)
    local stroke = pencil_ui(e) and state.ui(e.player_index).stroke
    if stroke then extend(e, stroke) end
end

--- Released: the stroke (or, its drag events dropped, the line from where it
--- started) becomes the drawing, or with alt-select is added to its end. A click
--- draws nothing.
--- @param e EventData.on_player_selected_area
function lib.on_stroke_end(e)
    local ui = pencil_ui(e)
    local player = game.get_player(e.player_index)
    if not (ui and player) then return end
    local stroke = ui.stroke or { points = { { x = e.position.x, y = e.position.y } }, lines = {} }
    extend(e, stroke)
    ui.stroke = stroke
    local points = end_stroke(ui) --[[@as Vector[] ]]
    if #points < 2 then return end
    local curve, append = state.curve(player.index), e.selection_mode == defines.selection_mode.alt_select
    local strokes = append and draw.live_trail(ui, curve) or {}
    -- (kept thinned to the curve's segment length: the trail is redrawn whole, in one tick)
    local thin = { points[1] }
    for i = 2, #points do
        if i == #points or vect.distance(thin[#thin], points[i]) >= draw.CURVE_SEGMENT then thin[#thin + 1] = points[i] end
    end
    strokes[#strokes + 1] = thin
    curve_lib.set_stroke(curve, points, append)
    local for_points = {}
    for i, p in ipairs(curve_lib.active(curve)) do for_points[i] = { x = p.x, y = p.y } end
    ui.trail = { strokes = strokes, for_points = for_points }
    ui.selected_point = nil
    state.request_point_redraw(player.index)
    curve_control.points_changed(player)
end

--- @param e EventData.on_player_cancel_selected_area
function lib.on_stroke_cancel(e)
    if e.item == curve_control.PENCIL then end_stroke(state.ui(e.player_index)) end
end

script.on_event("bezierio-pointer", lib.on_pointer)
script.on_event("bezierio-pointer-insert", lib.on_pointer_insert)
script.on_event("bezierio-pointer-remove", lib.on_pointer_remove)
script.on_event("bezierio-select-next", lib.on_select_next)
script.on_event("bezierio-select-previous", lib.on_select_previous)
script.on_event(defines.events.on_player_cursor_stack_changed, lib.on_cursor_changed)
script.on_event(defines.events.on_player_start_selected_area, lib.on_stroke_start)
script.on_event(defines.events.on_player_change_selected_area, lib.on_stroke_change)
script.on_event(defines.events.on_player_selected_area, lib.on_stroke_end)
script.on_event(defines.events.on_player_alt_selected_area, lib.on_stroke_end) -- (an alt-select drag's release)
script.on_event(defines.events.on_player_cancel_selected_area, lib.on_stroke_cancel)

return lib
