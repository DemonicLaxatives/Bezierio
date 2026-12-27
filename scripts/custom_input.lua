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
--- In move mode (the move button, or the icon beside the curve), left click moves
--- the curve's centre there and right click leaves move mode. A pencil drag from the
--- icon, or from the handle that moves a folder, moves what it belongs to (mover.lua).
---
--- Another drawing's curve under a left click is selected, when the click isn't on
--- an own point, isn't where the picked point goes, and isn't the next step of a
--- shape begun; shift + click never selects. A click on the widgets beside the
--- drawing (widgets.lua) comes before all of that. A right click with nothing to unpick
--- or remove lets go of the drawing: the next click starts a new one.
---
--- The pencil, a selection tool, is the pointer while the map setting allows it
--- (bezierio-pencil) and the player hasn't chosen the pointer (curve_control.tool).
--- Its clicks are the pointer's; a drag (alt-select too) that starts on a point,
--- or a definition tab's marker, moves it along with the cursor (the curve follows
--- once the drag pauses), Esc puts it back. Freehand always has the pencil: drag
--- to draw, the stroke replaces the drawing (simplified, curve.set_stroke); an
--- alt-select drag (shift by default) adds it to the end of the drawing instead.
--- There its clicks only select another drawing or let go of this one (and count in
--- move mode). A drag starting where a press selected a drawing does nothing. The
--- engine sends the drag's cursor
--- positions "best effort" (they may be dropped); the release always comes.
local vect = require("scripts.vector_math")
local curve_lib = require("scripts.curve.curve")
local tabs = require("scripts.curve.tabs")
local curve_control = require("scripts.gui.curve_control")
local state = require("scripts.state")
local draw = require("scripts.draw")
local drawings = require("scripts.drawings")
local drawing_control = require("scripts.gui.drawing_control")
local mover = require("scripts.mover")
local widgets = require("scripts.widgets")
local undo = require("scripts.build.undo")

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
    return player
end

--- Whether the pencil draws strokes now (Freehand): its clicks don't touch the points.
--- @param player LuaPlayer
--- @return boolean
local function sketches(player)
    return curve_control.holds_pencil(player) and state.curve(player.index).kind == "freehand"
        and state.ui(player.index).pointer_mode ~= "move"
end

--- Drop the stroke being drawn (ui.stroke) and its trail.
--- @param ui table
--- @return Vector[]|nil points
local function end_stroke(ui)
    local stroke = ui.stroke
    ui.stroke = nil
    if not stroke then return nil end
    for _, line in ipairs(stroke.lines) do if line.valid then line.destroy() end end
    return stroke.points
end

--- A press is used up (ui.consumed): a drag from there, the mouse moved a little
--- while clicking, must not draw a stroke over the drawing, or move its points.
--- @param player LuaPlayer
--- @param position Vector
local function consume(player, position)
    local ui = state.ui(player.index)
    end_stroke(ui) -- (its drag came before the press)
    ui.consumed = { x = position.x, y = position.y }
end

--- A new press: on the widgets, it presses the one under it; with the handle that
--- moves a folder held, it says where to.
--- @param player LuaPlayer
--- @param position Vector
--- @return boolean used_up
local function press_widget(player, position)
    local ui = state.ui(player.index)
    ui.consumed, ui.grab = nil, nil
    if not (widgets.click(player, position, true) or mover.place(player, position)) then return false end
    consume(player, position)
    return true
end

--- Select the other drawing whose curve is under a click.
--- @param player LuaPlayer
--- @param position Vector
--- @return boolean selected
local function pick_drawing(player, position)
    local d = drawings.hit(state.get(player.index), player.surface, position, lib.PICK_RADIUS)
    if not d then return false end
    consume(player, position)
    drawing_control.select(player, d.id)
    return true
end

--- Left click, not on a widget.
--- @param player LuaPlayer
--- @param position Vector
--- @return boolean done  # it did something
local function click(player, position)
    local ui, curve = state.ui(player.index), state.curve(player.index)
    if sketches(player) then return pick_drawing(player, position) end
    if ui.pointer_mode == "move" then
        mover.move_to(player, position)
        return true
    end
    if tabs.active(curve) then
        -- A definition's tab: the step picked is set (and stays picked), else the
        -- next one to set; a marker under the cursor picks its step, unless a
        -- step waits to be set (it may need a click right beside a marker).
        local near = tabs.near(curve, position, lib.PICK_RADIUS)
        if near and near ~= ui.selected_point and (ui.selected_point or not tabs.next_step(curve)) then
            curve_control.select_point(player, near)
            return true
        end
        local step = ui.selected_point or tabs.next_step(curve)
        -- (a shape begun asks for its next step first; one not begun doesn't)
        if not ui.selected_point and not (step and ui.drawing) and pick_drawing(player, position) then return true end
        if not (step and tabs.click(curve, step, position)) then return false end
        state.request_point_redraw(player.index)
        curve_control.points_changed(player)
        return true
    end
    local near = curve_lib.point_near(curve, position, lib.PICK_RADIUS)
    if near then
        if near ~= ui.selected_point then curve_control.select_point(player, near) end
    elseif ui.selected_point and curve_lib.active(curve)[ui.selected_point] then
        curve_lib.set_point(curve, ui.selected_point, position)
        curve_control.points_changed(player)
    elseif not pick_drawing(player, position) then
        curve_lib.append(curve, position)
        curve_control.points_changed(player)
    end
    return true
end

--- @param e EventData.CustomInputEvent
function lib.on_pointer(e)
    local player = pointer_player(e)
    if not player then return end
    local position = e.cursor_position --[[@as Vector]]
    if press_widget(player, position) then return end
    if click(player, position) then curve_control.place_widgets(player, position) end
end

--- @param e EventData.CustomInputEvent
function lib.on_pointer_insert(e)
    local player = pointer_player(e)
    if not player then return end

    local curve = state.curve(player.index)
    local position = e.cursor_position --[[@as Vector]]
    if press_widget(player, position) or sketches(player) then return end
    if state.ui(player.index).pointer_mode == "move" or not curve_lib.is_spline(curve) then
        lib.on_pointer(e)
        return
    end
    local idx = curve_lib.insert(curve, curve_lib.insertion_index(curve, position), position)
    state.ui(player.index).selected_point = idx
    state.request_point_redraw(player.index)
    curve_control.points_changed(player)
    curve_control.place_widgets(player, position)
end

--- @param e EventData.CustomInputEvent
function lib.on_pointer_remove(e)
    local player = pointer_player(e)
    if not player or widgets.click(player, e.cursor_position --[[@as Vector]]) then return end

    local ui = state.ui(player.index)
    if ui.pointer_mode == "move" then
        curve_control.set_move_mode(player, false)
        return
    end
    if ui.mover then
        if ui.mover.held then ui.mover.held = nil else drawing_control.stop_moving(player) end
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
        if not near then return drawing_control.select(player, nil) end
        tabs.unset(curve, near)
        state.request_point_redraw(player.index)
        curve_control.points_changed(player)
        return
    end
    local near = not sketches(player) and curve_lib.point_near(curve, e.cursor_position --[[@as Vector]], lib.PICK_RADIUS)
    if near then curve_control.remove_point(player, near) else drawing_control.select(player, nil) end
end

--- @param e EventData.CustomInputEvent
--- @param step integer  # +1 next, -1 previous
local function cycle(e, step)
    local player = pointer_player(e)
    if not player or sketches(player) then return end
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

--- The player's ui (ui.stroke: the stroke being drawn; ui.drag: the point being
--- dragged), if this is a pencil drag (select or alt-select) outside move mode,
--- the map setting allows the pencil, it is in hand (not put away since) and the
--- press it started with wasn't used up (pick_drawing).
--- @param e EventData.on_player_start_selected_area|EventData.on_player_change_selected_area|EventData.on_player_selected_area
--- @return table|nil ui
local function pencil_ui(e)
    if e.item ~= curve_control.PENCIL or not curve_control.pencil_allowed() then return nil end
    local mode = e.selection_mode
    if mode ~= defines.selection_mode.select and mode ~= defines.selection_mode.alt_select then return nil end
    local player = game.get_player(e.player_index)
    if not (player and curve_control.holds_pencil(player)) then return nil end
    local ui = state.ui(e.player_index)
    if ui.pointer_mode == "move" then return nil end
    if ui.consumed and vect.distance(ui.consumed, e.position --[[@as Vector]]) <= lib.PICK_RADIUS then return nil end
    return ui
end

--- Whether a pencil drag moves a whole curve or a folder; if so, move it along.
--- @param e EventData.on_player_start_selected_area|EventData.on_player_change_selected_area|EventData.on_player_selected_area
--- @param released boolean
--- @return boolean
local function moves(e, released)
    local player = game.get_player(e.player_index)
    return player ~= nil and e.item == curve_control.PENCIL
        and mover.drag(player, e.position --[[@as Vector]], e.cursor_position --[[@as Vector]], released)
end

--- Whether a stroke or drag (ui.stroke, ui.drag) is the one this event belongs
--- to: the same start. The drag events come "best effort": one may be missing
--- (a start, a cancel) or come late, so each is matched to its drag by where it started.
--- @param t {start: Vector}|nil
--- @param e {position: MapPosition}
--- @return boolean
local function same_drag(t, e)
    local start = t and t.start -- (nil too: a stroke saved by 0.3.0, before strokes had one)
    return start ~= nil and start.x == e.position.x and start.y == e.position.y
end

--- The stroke this event belongs to: the one under way, or (another drag's
--- left over, or none: its start lost) a new one from where this drag started.
--- @param e EventData.on_player_start_selected_area|EventData.on_player_change_selected_area|EventData.on_player_selected_area
--- @param ui table
--- @return table stroke
local function stroke_of(e, ui)
    if same_drag(ui.stroke, e) then return ui.stroke end
    end_stroke(ui)
    local start = { x = e.position.x, y = e.position.y }
    ui.stroke = { start = start, points = { start }, lines = {} }
    return ui.stroke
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

--- Whether the pencil draws (Freehand) rather than drags points.
--- @param e {player_index: integer}
local function drawing(e)
    return state.curve(e.player_index).kind == "freehand"
end

--- Put a point (in a definition's tab: set a step) at `position`.
--- @param curve Curve
--- @param idx integer
--- @param position Vector
local function place(curve, idx, position)
    if tabs.active(curve) then
        tabs.click(curve, idx, position)
    else
        curve_lib.set_point(curve, idx, position)
    end
end

--- Move the point (or tab marker) the drag started on to the cursor; only the
--- markers are redrawn, the curve is planned again once the drag pauses
--- (jobs.SETTLE_TICKS). The drag begins at its first move (or the release, its
--- moves dropped), not its start: by then the press (on_pointer, the same click)
--- has selected, moved or added the point under it.
--- @param e EventData.on_player_change_selected_area|EventData.on_player_selected_area
--- @param ui table
local function drag_to(e, ui)
    local curve, start, p = state.curve(e.player_index), e.position, e.cursor_position
    -- (not this drag's: another's, its release or cancel lost)
    local drag = same_drag(ui.drag, e) and ui.drag or nil
    if not drag then
        if p.x == start.x and p.y == start.y then return end -- (a click)
        local def = tabs.active(curve)
        local idx = def and tabs.near(curve, start, lib.PICK_RADIUS) or (not def and curve_lib.point_near(curve, start, lib.PICK_RADIUS))
        if not idx then return end
        local from = def and tabs.markers(curve)[idx].at or curve_lib.active(curve)[idx]
        drag = { idx = idx, from = { x = from.x, y = from.y }, start = { x = start.x, y = start.y } }
    end
    ui.drag = drag
    place(curve, drag.idx, p)
    state.request_point_redraw(e.player_index)
    state.changed(e.player_index)
end

--- @param e EventData.on_player_start_selected_area
function lib.on_stroke_start(e)
    local ui = pencil_ui(e)
    -- (the same start again, late: the stroke keeps what it has)
    if not (ui and drawing(e)) or same_drag(ui.stroke, e) then return end
    extend(e, stroke_of(e, ui))
end

--- @param e EventData.on_player_change_selected_area
function lib.on_stroke_change(e)
    if moves(e, false) then return end
    local ui = pencil_ui(e)
    if not ui then return end
    if not drawing(e) then return drag_to(e, ui) end
    extend(e, stroke_of(e, ui))
end

--- Released: a dragged point stays where it is let go. Freehand: the stroke (or,
--- its drag events lost, the line from where it started) becomes the drawing, or
--- with alt-select is added to its end. A click draws nothing.
--- @param e EventData.on_player_selected_area
function lib.on_stroke_end(e)
    if moves(e, true) then return end
    local ui = pencil_ui(e)
    local player = game.get_player(e.player_index)
    if not (ui and player) then return end
    if not drawing(e) then
        drag_to(e, ui)
        if ui.drag then
            ui.drag = nil
            curve_control.points_changed(player)
            curve_control.place_widgets(player, e.cursor_position --[[@as Vector]])
        end
        return
    end
    extend(e, stroke_of(e, ui))
    local points = end_stroke(ui) --[[@as Vector[] ]]
    if #points < 2 then return end
    local d, append = state.drawing(player.index), e.selection_mode == defines.selection_mode.alt_select
    local curve, strokes = d.curve, append and draw.live_trail(d) or {}
    -- (kept thinned to the curve's segment length: the trail is redrawn whole, in one tick)
    local thin = { points[1] }
    for i = 2, #points do
        if i == #points or vect.distance(thin[#thin], points[i]) >= draw.CURVE_SEGMENT then thin[#thin + 1] = points[i] end
    end
    strokes[#strokes + 1] = thin
    curve_lib.set_stroke(curve, points, append)
    local for_points = {}
    for i, p in ipairs(curve_lib.active(curve)) do for_points[i] = { x = p.x, y = p.y } end
    d.trail = { strokes = strokes, for_points = for_points }
    ui.selected_point = nil
    state.request_point_redraw(player.index)
    curve_control.points_changed(player)
    curve_control.place_widgets(player)
end

--- Cancelled (Esc): the stroke is dropped, a dragged point goes back; only this
--- drag's (a late cancel leaves the next drag alone). Not checked for the pencil
--- in hand: putting it away cancels.
--- @param e EventData.on_player_cancel_selected_area
function lib.on_stroke_cancel(e)
    if e.item ~= curve_control.PENCIL then return end
    local ui, player = state.ui(e.player_index), game.get_player(e.player_index)
    if same_drag(ui.stroke, e) then end_stroke(ui) end
    if player then mover.cancel(player, e.position --[[@as Vector]]) end
    local drag = ui.drag
    if not (same_drag(drag, e) and player) then return end
    ui.drag = nil
    -- shortcut: a tab's marker derived from its values (a radius) comes back only to
    -- within rounding; keep the tab's values in ui.drag if that ever matters.
    place(state.curve(e.player_index), drag.idx, drag.from)
    state.request_point_redraw(e.player_index)
    curve_control.points_changed(player)
end

--- The map setting allowing the pencil changed: every player's tool and Freehand
--- follow. A stroke or drag under way ends here (off, no event would end it: its
--- cancel may be lost, and the trail would stay). The previews' limit changed:
--- they are drawn again. Spread undo changed: its events are needed, or not.
--- @param e EventData.on_runtime_mod_setting_changed
function lib.on_setting_changed(e)
    if e.setting == "bezierio-preview-limit" then -- (previews may have more room, or too much)
        for _, player in pairs(game.players) do state.request_redraw(player.index) end
    end
    if e.setting == "bezierio-spread-undo" then undo.listen() end
    if e.setting ~= "bezierio-pencil" then return end
    for _, player in pairs(game.players) do
        local ui = state.ui(player.index)
        end_stroke(ui)
        ui.drag, ui.grab = nil, nil
        if ui.mover then ui.mover.by = nil end
        curve_control.sync_pencil(player)
    end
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
script.on_event(defines.events.on_runtime_mod_setting_changed, lib.on_setting_changed)

return lib
