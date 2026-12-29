---@diagnostic disable: missing-fields
--- Test hooks. Only registered when the `bezierio-test` mod is active, so normal
--- games never expose them.
---
--- Scripts cannot click GUI elements or fire custom inputs, so the test scenarios
--- call these instead. They imitate what the engine does before raising the event
--- (e.g. flipping an auto_toggle button) and then run the real handler.
if not script.active_mods["bezierio-test"] then return end

local interactions = require("scripts.gui.interactions")
local window = require("scripts.gui.window")
local custom_input = require("scripts.custom_input")
local state = require("scripts.state")
local planner = require("scripts.build.planner")
local jobs = require("scripts.jobs")
local layer_view = require("scripts.gui.layer_view")
local presets = require("scripts.presets")
local rails = require("scripts.build.rails")
local widgets = require("scripts.widgets")
local undo = require("scripts.build.undo")

-- (the scenarios count presets: test players start with "Default" only; the
-- migration fixture checks that an old save's players get the built-in ones)
state.with_builtin_presets = script.active_mods["bezierio-migration-fixture"] ~= nil

--- @param player_index integer
--- @param path string[]|LuaGuiElement  # element names, starting from player.gui
--- @return LuaGuiElement
local function find(player_index, path)
    if type(path) == "string" then -- an element name in the main window
        local player = game.get_player(player_index) --[[@as LuaPlayer]]
        local element = window.find(player, path)
        if not element and not state.ui(player_index).editing and window.get(player) then
            -- (a layer setting, after the hooks pressed OK: open the selected layer's
            -- settings again, as the player would)
            layer_view.open_settings(player, state.ui(player_index).selected_layer)
            element = window.find(player, path)
            if not element then layer_view.accept(player) end
        end
        if not element then error("No GUI element named " .. path) end
        return element
    end
    if type(path) ~= "table" then return path end -- already an element
    local element = game.get_player(player_index).gui
    for _, name in ipairs(path) do
        element = element[name]
        if not element then error("No GUI element at " .. table.concat(path, "/")) end
    end
    return element --[[@as LuaGuiElement]]
end

--- The main window is locked while a layer's settings are open (its events are
--- ignored). A player would press OK first; so do the test hooks, unless `raw`.
--- @param player_index integer
--- @param element LuaGuiElement
local function as_player(player_index, element)
    local root = element
    while root.parent and root.parent.parent do root = root.parent end
    local player = game.get_player(player_index)
    if player and root.name == "bezierio_window" and state.ui(player_index).editing then
        layer_view.accept(player)
    end
    return element
end

local function event(name, player_index, element, extra)
    local e = { name = defines.events[name], player_index = player_index, element = element, tick = game.tick }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end

remote.add_interface("bezierio-dev", {
    --- The game's Confirm key (E), as its custom input raises it.
    confirm_gui = function(player_index)
        interactions.on_confirm_gui({ input_name = "bezierio-confirm-gui", player_index = player_index, tick = game.tick, cursor_position = { x = 0, y = 0 } } --[[@as EventData.CustomInputEvent]])
    end,
    --- A click exactly as the player makes it, locks included.
    click_raw = function(player_index, path)
        local element = find(player_index, path)
        if not element.enabled then return end -- (the engine doesn't let the player use it)
        if element.auto_toggle then element.toggled = not element.toggled end
        interactions.handle_event(event("on_gui_click", player_index, element, {
            button = defines.mouse_button_type.left, alt = false, control = false, shift = false,
        }))
    end,
    click = function(player_index, path, button)
        local element = as_player(player_index, find(player_index, path))
        if element.type == "button" or element.type == "sprite-button" then
            if element.auto_toggle then element.toggled = not element.toggled end
        end
        interactions.handle_event(event("on_gui_click", player_index, element, {
            button = button or defines.mouse_button_type.left, alt = false, control = false, shift = false,
        }))
    end,
    --- A row's grip pressed, and let go over another element (nil: over none), with the
    --- hover events the game raises then (gui/row_grip.lua). clicked: let go of at once,
    --- the mouse moved over the element only after.
    drag = function(player_index, grip, target, clicked)
        local element = find(player_index, grip)
        interactions.handle_event(event("on_gui_click", player_index, element, {
            button = defines.mouse_button_type.left, alt = false, control = false, shift = false,
        }))
        interactions.handle_hover(event("on_gui_leave", player_index, element))
        local over = target and find(player_index, target)
        if over then interactions.handle_hover(event("on_gui_hover", player_index, over)) end
        interactions.handle_hover(event("on_gui_leave", player_index, clicked and over or element))
    end,
    set_value = function(player_index, path, value)
        local element = as_player(player_index, find(player_index, path))
        element.slider_value = value
        interactions.handle_event(event("on_gui_value_changed", player_index, element))
    end,
    set_text = function(player_index, path, text)
        local element = as_player(player_index, find(player_index, path))
        element.text = text
        interactions.handle_event(event("on_gui_confirmed", player_index, element, { text = text }))
    end,
    --- Text typed in a text box, which has no Enter.
    type_text = function(player_index, path, text)
        local element = as_player(player_index, find(player_index, path))
        element.text = text
        interactions.handle_event(event("on_gui_text_changed", player_index, element, { text = text }))
    end,
    set_elem = function(player_index, path, value)
        local element = as_player(player_index, find(player_index, path))
        element.elem_value = value
        interactions.handle_event(event("on_gui_elem_changed", player_index, element))
    end,
    set_checked = function(player_index, path, checked)
        local element = as_player(player_index, find(player_index, path))
        element.state = checked
        interactions.handle_event(event("on_gui_checked_state_changed", player_index, element))
    end,
    --- A drop-down choice as the player makes it, locks included (nothing on a
    --- disabled one).
    --- The tiles a rail piece needs under it on water (build/rails.lua).
    rail_cover = function(name, direction)
        return rails.cover_cells(name, direction)
    end,
    --- Add the built-in presets to this player's: in their folder, as players get
    --- them, or side by side in the marked one.
    add_builtin_presets = function(player_index, in_folder)
        if in_folder then
            presets.add_builtin(state.get(player_index))
            presets.give_showcase(state.get(player_index))
        else
            for _, preset in ipairs(presets.builtin()) do presets.add(state.get(player_index), preset) end
        end
        local player = game.get_player(player_index)
        if player then interactions["preset"].refresh(player) end
    end,
    select_raw = function(player_index, path, index)
        local element = find(player_index, path)
        if not element.enabled then return end -- (the engine doesn't let the player use it)
        element.selected_index = index
        interactions.handle_event(event("on_gui_selection_state_changed", player_index, element))
    end,
    select = function(player_index, path, index)
        local element = as_player(player_index, find(player_index, path))
        element.selected_index = index
        interactions.handle_event(event("on_gui_selection_state_changed", player_index, element))
    end,
    --- A tab chosen as the player does it, locks included.
    select_tab = function(player_index, path, index)
        local element = as_player(player_index, find(player_index, path))
        element.selected_tab_index = index
        interactions.handle_event(event("on_gui_selected_tab_changed", player_index, element))
    end,
    --- over: nil = world click; a path/element = click on that element;
    --- true = over a GUI without an element reported (as for slider clicks)
    pointer = function(player_index, position, over)
        local element = (over and over ~= true) and find(player_index, over) or nil
        custom_input.on_pointer({
            player_index = player_index, cursor_position = position,
            input_name = "bezierio-pointer", in_gui = over ~= nil, element = element,
        })
    end,
    pointer_insert = function(player_index, position)
        custom_input.on_pointer_insert({
            player_index = player_index, cursor_position = position,
            input_name = "bezierio-pointer-insert", in_gui = false,
        })
    end,
    pointer_remove = function(player_index, position)
        custom_input.on_pointer_remove({
            player_index = player_index, cursor_position = position,
            input_name = "bezierio-pointer-remove", in_gui = false,
        })
    end,
    --- A pencil drag through `points` (start, changes, release), as the engine
    --- raises it. dropped: no start or change events (best effort, lost);
    --- "start": only the start lost. alt: an alt-select drag (adds to the
    --- drawing). cancelled: Esc instead of the release; "lost": neither comes
    --- (the cancel lost).
    stroke = function(player_index, points, dropped, alt, cancelled)
        local player = game.get_player(player_index) --[[@as LuaPlayer]]
        local function e(p)
            return { player_index = player_index, item = "bezierio-pencil",
                selection_mode = alt and defines.selection_mode.alt_select or defines.selection_mode.select,
                position = points[1], cursor_position = p, surface = player.surface, tick = game.tick }
        end
        if not dropped then custom_input.on_stroke_start(e(points[1])) end
        if dropped ~= true then
            for i = 2, #points - 1 do custom_input.on_stroke_change(e(points[i])) end
        end
        if cancelled == "lost" then return end
        if cancelled then return custom_input.on_stroke_cancel(e(points[#points])) end
        -- (the release through the handler registered for it: alt-select has its own event)
        script.get_event_handler(alt and defines.events.on_player_alt_selected_area or defines.events.on_player_selected_area)(e(points[#points]))
    end,
    --- step: 1 = next point (alt + wheel down), -1 = previous
    --- A key binding pressed (its registered handler), not over a GUI.
    input = function(player_index, name)
        script.get_event_handler(name)({ player_index = player_index, input_name = name, in_gui = false })
    end,
    select_step = function(player_index, step)
        local e = { player_index = player_index, in_gui = false }
        if step > 0 then custom_input.on_select_next(e) else custom_input.on_select_previous(e) end
    end,
    --- Where a widget (widgets.lua) is in the world; nil: not shown.
    widget = function(player_index, name)
        return widgets.position(game.get_player(player_index) --[[@as LuaPlayer]], name)
    end,
    --- The player's controller, with the selected drawing's (or the draft's) curve,
    --- toggles, revision and work where the scenarios look for them.
    controller = function(player_index)
        local d, view = state.drawing(player_index), {}
        for k, v in pairs(state.get(player_index)) do view[k] = v end
        view.curve, view.revision = d.curve, d.revision
        view.ui = { draw_curve = d.draw, preview_build = d.preview }
        for k, v in pairs(state.ui(player_index)) do view.ui[k] = v end
        local waiting = state.get(player_index).work.builds[1]
        view.work = { plan = d.work.plan, draw = d.work.draw, pending_build = waiting and waiting.mode }
        for k, v in pairs(state.get(player_index).work) do view.work[k] = v end
        return view
    end,
    --- The plan for the current curve and layers, computed in one go.
    plan = function(player_index)
        return planner.plan(state.curve(player_index), state.layers(player_index), presets.follow(presets.selected(state.get(player_index))),
            state.drawing(player_index).surface, game.get_player(player_index).force --[[@as LuaForce]])
    end,
    --- True when this player's planning, drawing and building have caught up.
    idle = function(player_index)
        return jobs.is_idle(player_index, state.get(player_index))
    end,
    item_filter = function()
        return state.item_filter()
    end,
    --- Replace Bézierio's storage (migration test fixture).
    set_storage = function(data)
        for key in pairs(storage) do storage[key] = nil end
        for key, value in pairs(data) do storage[key] = value end
    end,
    storage = function()
        return storage
    end,
    schema_version = function()
        return state.SCHEMA_VERSION
    end,
    --- The work budget map setting (the mod's own, so it may change it).
    set_budget = function(value)
        settings.global["bezierio-work-budget"] = { value = value }
    end,
    --- The spread undo map setting, and the smallest undo item builds are split into.
    set_spread_undo = function(value, min_actions)
        settings.global["bezierio-spread-undo"] = { value = value }
        custom_input.on_setting_changed({ setting = "bezierio-spread-undo", setting_type = "runtime-global" })
        undo.MIN_ACTIONS = min_actions or undo.MIN_ACTIONS
    end,
    --- The pencil map setting (the handler is called too, in case the game raises
    --- no event for a script's change; it does no harm twice).
    set_pencil = function(value)
        settings.global["bezierio-pencil"] = { value = value }
        custom_input.on_setting_changed({ setting = "bezierio-pencil", setting_type = "runtime-global" })
    end,
    --- A per-player setting (as the settings window sets it).
    set_setting = function(player_index, name, value)
        state.set_setting(player_index, name, value)
    end,
    render_count = function()
        return #rendering.get_all_objects(script.mod_name)
    end,
})
