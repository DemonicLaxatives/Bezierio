---@diagnostic disable: missing-fields -- (the handlers get stand-ins for their GUI events)
--- Key bindings for the window's buttons, unbound by default (prototypes/custom_input.lua):
--- Draw / Preview, closed loop, reverse, clear, the three builds, the next / previous
--- preset. Each runs its button's handler, so it works with the window closed; an
--- open window's toggles follow.
local state = require("scripts.state")
local curve_lib = require("scripts.curve.curve")
local presets = require("scripts.presets")
local window = require("scripts.gui.window")
local control = require("scripts.gui.control")
local curve_control = require("scripts.gui.curve_control")
local preset_control = require("scripts.gui.preset_control")

local lib = {}

--- Run a toggle button's handler as if clicked: the button (a stand-in, the window
--- closed) toggled to `on` first.
--- @param player_index integer
--- @param name string  # the button's element name
--- @param handler fun(e: table)
--- @param on boolean
local function click_toggle(player_index, name, handler, on)
    local player = game.get_player(player_index)
    local element = player and window.find(player, name) or {}
    element.toggled = on
    handler({ player_index = player_index, element = element })
end

--- @param e EventData.CustomInputEvent
function lib.on_toggle_draw(e)
    click_toggle(e.player_index, "draw_curve", control.draw_curve, not state.ui(e.player_index).draw_curve)
end

--- @param e EventData.CustomInputEvent
function lib.on_toggle_preview(e)
    click_toggle(e.player_index, "preview_build", control.preview_build, not state.ui(e.player_index).preview_build)
end

--- Only where the window has the toggle: the spline and Freehand.
--- @param e EventData.CustomInputEvent
function lib.on_toggle_closed(e)
    local curve = state.curve(e.player_index)
    if not curve_lib.is_spline(curve) then return end
    click_toggle(e.player_index, "closed_loop", curve_control.closed, not curve_lib.loops(curve))
end

--- @param e EventData.CustomInputEvent
function lib.on_reverse(e)
    click_toggle(e.player_index, "reverse_points", curve_control.reverse, false) -- (the handler sets it)
end

--- Select the shown preset `step` places on, wrapping around.
--- @param e EventData.CustomInputEvent
--- @param step integer
local function step_preset(e, step)
    local controller = state.get(e.player_index)
    local shown = presets.visible(controller)
    local at = 1
    for k, index in ipairs(shown) do
        if index == controller.ui.preset_index then at = k end
    end
    preset_control.switch({ player_index = e.player_index, element = { selected_index = (at - 1 + step) % #shown + 1 } })
end

--- @param e EventData.CustomInputEvent
function lib.on_next_preset(e) step_preset(e, 1) end

--- @param e EventData.CustomInputEvent
function lib.on_previous_preset(e) step_preset(e, -1) end

script.on_event("bezierio-toggle-draw", lib.on_toggle_draw)
script.on_event("bezierio-toggle-preview", lib.on_toggle_preview)
script.on_event("bezierio-toggle-closed", lib.on_toggle_closed)
script.on_event("bezierio-reverse", lib.on_reverse)
script.on_event("bezierio-clear-points", curve_control.clear)
script.on_event("bezierio-normal-build", control.normal_build)
script.on_event("bezierio-force-build", control.build)
script.on_event("bezierio-super-force-build", control.super_build)
script.on_event("bezierio-next-preset", lib.on_next_preset)
script.on_event("bezierio-previous-preset", lib.on_previous_preset)

return lib
