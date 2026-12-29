--- Routes GUI events to handlers by element tags: lib[tags.group][tags.action](event).
local debug    = require("scripts.debug")
local state    = require("scripts.state")
local window   = require("scripts.gui.window")
local row_grip = require("scripts.gui.row_grip")

local lib      = {}

lib["main"]    = require("scripts.gui.layout")
lib["control"] = require("scripts.gui.control")
lib["curve"]   = require("scripts.gui.curve_control")
lib["layer"]   = require("scripts.gui.layer_control")
lib["view"]    = require("scripts.gui.view_settings")
lib["preset"]  = require("scripts.gui.preset_control")
lib["drawing"] = require("scripts.gui.drawing_control")
lib["strings"] = require("scripts.gui.string_window")

local layer_view = require("scripts.gui.layer_view")

--- Which element types each event is routed for. Every element raises on_gui_click,
--- but e.g. a click on a choose-elem-button must not run its "value changed" action
--- (that rebuilt the row and destroyed the picker before it could open).
lib.routed_types = {
    [defines.events.on_gui_click] = {["button"] = true, ["sprite-button"] = true, ["label"] = true, ["empty-widget"] = true}, -- (empty: row grips)
    [defines.events.on_gui_elem_changed] = {["choose-elem-button"] = true},
    [defines.events.on_gui_confirmed] = {["textfield"] = true},
    [defines.events.on_gui_text_changed] = {["text-box"] = true}, -- (they have no on_gui_confirmed)
    [defines.events.on_gui_value_changed] = {["slider"] = true},
    [defines.events.on_gui_checked_state_changed] = {["checkbox"] = true},
    [defines.events.on_gui_selection_state_changed] = {["drop-down"] = true},
    [defines.events.on_gui_selected_tab_changed] = {["tabbed-pane"] = true},
}

--- @param e {name: defines.events, element: LuaGuiElement, player_index: integer, button: defines.mouse_button_type|nil}
function lib.handle_event(e)
    -- (a rebuild after migrations closes the windows: do it before looking at them)
    state.ensure_rebuilt()
    local element = e.element
    if not (element and element.valid) then return end
    if element.get_mod() ~= script.mod_name then return end
    local controller = storage.controllers and storage.controllers[e.player_index]
    if controller then
        -- A left click on an item picker opens the game's selection popup, which E
        -- closes: until something else happens in our windows (picking an item
        -- included), E isn't OK (on_confirm_gui).
        local opens = e.name == defines.events.on_gui_click and element.type == "choose-elem-button" and not element.locked
            and (e.button == nil or e.button == defines.mouse_button_type.left)
        controller.ui.picking = opens or nil
        if e.name == defines.events.on_gui_click then controller.ui.row_drag = nil end
    end
    local routed = lib.routed_types[e.name]
    if not (routed and routed[element.type]) then return end
    -- Buttons act on the left mouse button only (a right-click on a delete button
    -- shouldn't delete).
    if e.name == defines.events.on_gui_click and e.button and e.button ~= defines.mouse_button_type.left then return end

    local group_tag = element.tags.group
    if not group_tag then return end -- passive element (labels, frames, ...)

    -- While a layer's settings are open the main window and the preset manager
    -- are locked: their events do nothing (the window still takes the click, so
    -- it doesn't reach the world).
    if controller and controller.ui.editing then
        local root = element
        while root.parent and root.parent.parent do root = root.parent end
        for _, name in ipairs(window.LOCKED) do
            if root.name == name then return end
        end
    end

    local group = lib[group_tag]
    if not group then
        debug.print("No group declared: " .. tostring(group_tag))
        return
    end

    local action_tag = element.tags.action
    local action = action_tag and group[action_tag]
    if not action then
        debug.print("No action declared: " .. tostring(group_tag) .. "." .. tostring(action_tag))
        return
    end

    action(e)
end

--- A row dragged by its grip (row_grip.lua): follow it, and drop it.
--- @param e EventData.on_gui_hover|EventData.on_gui_leave
function lib.handle_hover(e)
    local controller = storage.controllers and storage.controllers[e.player_index]
    local drag = controller and controller.ui.row_drag
    if not (drag and e.element and e.element.valid) then return end
    if e.name == defines.events.on_gui_hover then return row_grip.hover(drag, e.element) end
    if not row_grip.leave(drag, e.element) then return end
    controller.ui.row_drag = nil
    local player = game.get_player(e.player_index)
    if player and drag.over and drag.over.id ~= drag.id then
        lib[drag.group].drop(player, drag.id, drag.over.id, drag.over.into)
    end
end

script.on_event(defines.events.on_gui_hover, lib.handle_hover)
script.on_event(defines.events.on_gui_leave, lib.handle_hover)
script.on_event(defines.events.on_gui_click, lib.handle_event)
script.on_event(defines.events.on_gui_elem_changed, lib.handle_event)
script.on_event(defines.events.on_gui_confirmed, lib.handle_event)
script.on_event(defines.events.on_gui_text_changed, lib.handle_event)
script.on_event(defines.events.on_gui_value_changed, lib.handle_event)
script.on_event(defines.events.on_gui_checked_state_changed, lib.handle_event)
script.on_event(defines.events.on_gui_selection_state_changed, lib.handle_event)
script.on_event(defines.events.on_gui_selected_tab_changed, lib.handle_event)

script.on_event(defines.events.on_gui_closed,
    --- @param e EventData.on_gui_closed
    function(e)
        if not (e.element and e.element.valid) then return end
        local controller = storage.controllers and storage.controllers[e.player_index]
        if e.element.name == "bezierio_window" then
            -- (pinning, or opening a layer's settings or the import / export
            -- window, lets go of the window as the opened GUI, which raises this too)
            if controller and (controller.ui.pinned or controller.ui.editing) then return end
            local player = game.get_player(e.player_index)
            if player and player.gui.screen.bezierio_string_window then return end
            lib["main"]["close"](e)
        else
            -- Esc, or another GUI opening (the layer window: as Cancel)
            local handler = (e.element.name == "bezierio_layer_window" and lib["layer"]["cancel"])
                or (e.element.name == "bezierio_string_window" and lib["strings"]["close"])
            if not handler then return end
            window.in_closed_event = true
            local ok, err = pcall(handler, e)
            window.in_closed_event = false
            if not ok then error(err, 0) end
        end
    end)

--- The game's Confirm key (E by default, `bezierio-confirm-gui`): OK in the layer
--- settings window, when that's the GUI the player has open (not, say, a chest
--- opened over it). The mod hears the key before the game, which then closes what
--- was open: the window is gone by then, so that's not taken as Cancel. With an
--- item picker's popup open, E is the game's: it closes the popup. (The API tells
--- nothing about that popup: `ui.picking` is set by the click that opened it, and
--- cleared by whatever happens next in our windows. A popup closed with Esc or a
--- click outside leaves it set, so the next E only clears it.)
--- @param e EventData.CustomInputEvent
function lib.on_confirm_gui(e)
    local player = game.get_player(e.player_index)
    local frame = player and player.gui.screen[layer_view.WINDOW]
    if not (frame and frame.valid and player.opened == frame) then return end
    local ui = state.ui(player.index)
    if ui.picking then
        ui.picking = nil
        return
    end
    window.in_key_event = true
    local ok, err = pcall(layer_view.accept, player)
    window.in_key_event = false
    if not ok then error(err, 0) end
end
script.on_event("bezierio-confirm-gui", lib.on_confirm_gui)

--- The layer settings pickers offer what the force has unlocked: follow research
--- (and anything else that resets what it has) while the window is open.
--- @param force LuaForce|nil
local function refresh_force(force)
    if not (force and force.valid) then return end
    for _, player in pairs(force.players) do layer_view.refresh_item_filters(player) end
end
script.on_event(defines.events.on_research_finished, function(e) refresh_force(e.research.force) end)
script.on_event(defines.events.on_research_reversed, function(e) refresh_force(e.research.force) end)
script.on_event(defines.events.on_technology_effects_reset, function(e) refresh_force(e.force) end)
script.on_event(defines.events.on_force_reset, function(e) refresh_force(e.force) end)

return lib
