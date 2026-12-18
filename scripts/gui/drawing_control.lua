--- Selecting a drawing (the window, the pointer and the builds then act on it) and
--- letting go of it; the Draw and Preview toggles of any drawing or folder.
local drawings = require("scripts.drawings")
local draw = require("scripts.draw")
local highlight = require("scripts.highlight")
local state = require("scripts.state")
local window = require("scripts.gui.window")
local curve_control = require("scripts.gui.curve_control")
local layer_view = require("scripts.gui.layer_view")
local preset_control = require("scripts.gui.preset_control")
local string_window = require("scripts.gui.string_window")

local lib = {}

--- Show the selected drawing's Draw and Preview on the main window's buttons.
--- @param player LuaPlayer
local function sync_toggles(player)
    local d = state.drawing(player.index)
    for name, on in pairs({ draw_curve = d.draw, preview_build = d.preview }) do
        local button = window.find(player, name)
        if button then button.toggled = on end
    end
end

--- Select a drawing, or let go of the selected one (nil): the pointer then starts
--- a new drawing (the draft), with the same preset, curve type and Preview toggle.
--- Layer edits under way are kept, as with OK.
--- @param player LuaPlayer
--- @param id integer|nil
function lib.select(player, id)
    local controller, last = state.get(player.index), state.drawing(player.index)
    local ui = controller.ui
    if id == last.id then return end
    layer_view.accept(player)
    -- (an export of the last one, or a preset's that may not be this one's)
    string_window.close_window(player)
    -- (its plan can go once it's drawn: jobs.lua)
    if last.id then state.enqueue(controller, last) end
    ui.drawing = id
    if id then
        controller.draft = nil
        drawings.mark(controller, id)
        local d = controller.nodes[id] --[[@as Drawing]]
        for i, preset in ipairs(controller.presets) do
            if preset == d.preset then ui.preset_index = i end
        end
    else
        controller.draft = drawings.new(last.preset, last)
    end
    ui.selected_point, ui.pointer_mode, ui.drag = nil, nil, nil
    ui.selected_layer, ui.preset_mode = 0, nil
    highlight.hide_all(player, controller)
    -- (the revisions are the last drawing's: show this one's totals and marks)
    controller.work.totals_revision, controller.work.marks_revision = controller.work.totals_revision and -1, nil
    state.request_point_redraw(player.index)
    curve_control.refresh(player)
    preset_control.refresh(player)
    layer_view.refresh(player)
    sync_toggles(player)
end

--- Turn Draw or Preview on or off for a drawing or folder (nil: the draft).
--- @param player LuaPlayer
--- @param id integer|nil
--- @param key "draw"|"preview"
--- @param on boolean
function lib.set_shown(player, id, key, on)
    local controller = state.get(player.index)
    local node = id and controller.nodes[id] or controller.draft
    if not node then return end
    node[key] = on
    draw.sync_shown(player, controller, id)
    sync_toggles(player)
end

--- A drawing stays on its surface: on another one, let go of it. (A running build
--- continues where it started.)
script.on_event(defines.events.on_player_changed_surface,
    --- @param e EventData.on_player_changed_surface
    function(e)
        local player = game.get_player(e.player_index)
        local d = player and state.drawing(e.player_index)
        if player and d and d.id and d.surface ~= player.surface then lib.select(player, nil) end
    end)

return lib
