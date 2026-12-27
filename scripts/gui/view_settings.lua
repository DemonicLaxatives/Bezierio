--- The settings window (group = "view"), opened with the gear in the main window's
--- title bar: how this player's curve, points and preview are drawn (and whether
--- on the map too, each its own checkbox, whether Freehand's strokes stay on show), and the
--- player's other settings (how long unpowered / unfed marks stay, how many undo items a build may take, whether
--- blueprints carry their curve and preset, whether switching definition tabs carries the shape, whether whole curves move on the grid, whether the pointer button gives the plain pointer instead of the pencil).
local palette = require("scripts.palette")
local state = require("scripts.state")
local window = require("scripts.gui.window")
local debug = require("scripts.debug")
local curve_control = require("scripts.gui.curve_control")
local undo = require("scripts.build.undo")

local lib = {}

lib.NAME = "bezierio_settings_window"

--- How many cover tiles the player can put in order.
lib.COVER_SLOTS = 4

--- Locale keys use dashes where setting names use underscores.
--- @param name string
local function locale_key(name)
    return (string.gsub(name, "_", "-"))
end

--- @return LocalisedString[]
local function color_items()
    local items = {}
    for i, entry in ipairs(palette.NAMED) do
        items[i] = { "", "[img=bezierio-color-" .. entry.name .. "] ", { "bezierio-color." .. entry.name } }
    end
    return items
end

--- @param pane LuaGuiElement
--- @param player_index integer
local function fill(pane, player_index)
    pane.clear()
    local view = state.view(player_index)
    pane.add { type = "label", caption = { "label.settings-view" }, style = "caption_label" }
    local grid = pane.add { type = "table", name = "view_table", column_count = 2, style = "bezierio_striped_table" }
    grid.style.vertical_align = "center"
    grid.style.horizontally_stretchable = true
    local items = color_items()
    for _, name in ipairs(palette.VIEW_COLORS) do
        local label = grid.add { type = "label", caption = { "view-setting." .. locale_key(name) } }
        label.style.horizontally_stretchable = true
        local dropdown = grid.add {
            type = "drop-down",
            name = "view_" .. name,
            items = items,
            selected_index = palette.named_index(view[name]) or 1,
            tags = { group = "view", action = "set_color", setting = name },
        }
        dropdown.style.width = 150
    end
    for _, number in ipairs(palette.VIEW_NUMBERS) do
        grid.add { type = "label", caption = { "view-setting." .. locale_key(number.name) } }
        local flow = grid.add { type = "flow", direction = "horizontal" }
        flow.style.vertical_align = "center"
        local slider = flow.add {
            type = "slider",
            name = "view_" .. number.name,
            minimum_value = number.min,
            maximum_value = number.max,
            value_step = number.step,
            discrete_values = true,
            value = view[number.name] or palette.VIEW_DEFAULTS[number.name], -- (a save from before it)
            tags = { group = "view", action = "set_number", setting = number.name },
        }
        slider.style.width = 110
        local value = flow.add { type = "label", name = "view_" .. number.name .. "_value", caption = tostring(view[number.name] or palette.VIEW_DEFAULTS[number.name]) }
        value.style.width = 30
    end
    grid.add { type = "label", caption = { "label.setting-draw-on-map" }, tooltip = { "tooltip.setting-draw-on-map" } }
    grid.add {
        type = "checkbox",
        name = "setting_draw_on_map",
        state = state.setting(player_index, "draw_on_map") == true,
        tooltip = { "tooltip.setting-draw-on-map" },
        tags = { group = "view", action = "set_draw_on_map" },
    }
    grid.add { type = "label", caption = { "label.setting-preview-on-map" }, tooltip = { "tooltip.setting-preview-on-map" } }
    grid.add {
        type = "checkbox",
        name = "setting_preview_on_map",
        state = state.setting(player_index, "preview_on_map") == true,
        tooltip = { "tooltip.setting-preview-on-map" },
        tags = { group = "view", action = "set_preview_on_map" },
    }
    grid.add { type = "label", caption = { "label.setting-keep-stroke" }, tooltip = { "tooltip.setting-keep-stroke" } }
    grid.add {
        type = "checkbox",
        name = "setting_keep_stroke",
        state = state.setting(player_index, "keep_stroke") == true,
        tooltip = { "tooltip.setting-keep-stroke" },
        tags = { group = "view", action = "set_keep_stroke" },
    }

    pane.add { type = "line" }
    pane.add { type = "label", caption = { "label.settings-builds" }, style = "caption_label" }
    local builds = pane.add { type = "table", name = "settings_table", column_count = 2, style = "bezierio_striped_table" }
    builds.style.vertical_align = "center"
    builds.style.horizontally_stretchable = true
    local seconds_label = builds.add { type = "label", caption = { "label.setting-highlight-seconds" }, tooltip = { "tooltip.setting-highlight-seconds" } }
    seconds_label.style.horizontally_stretchable = true
    local seconds = builds.add {
        type = "textfield",
        name = "setting_highlight_seconds",
        text = tostring(state.setting(player_index, "highlight_seconds")),
        numeric = true,
        allow_decimal = false,
        allow_negative = false,
        tooltip = { "tooltip.setting-highlight-seconds" },
        tags = { group = "view", action = "set_seconds" },
    }
    seconds.style.width = 60
    builds.add { type = "label", caption = { "label.setting-undo-items" }, tooltip = { "tooltip.setting-undo-items" } }
    builds.add {
        type = "textfield",
        name = "setting_undo_items",
        text = tostring(state.setting(player_index, "undo_items")),
        numeric = true,
        allow_decimal = false,
        allow_negative = false,
        tooltip = { "tooltip.setting-undo-items" },
        tags = { group = "view", action = "set_undo_items" },
    }.style.width = 60
    builds.add { type = "label", caption = { "label.setting-blueprint-source" }, tooltip = { "tooltip.setting-blueprint-source" } }
    builds.add {
        type = "checkbox",
        name = "setting_blueprint_source",
        state = state.setting(player_index, "blueprint_source") == true,
        tooltip = { "tooltip.setting-blueprint-source" },
        tags = { group = "view", action = "set_blueprint_source" },
    }
    builds.add { type = "label", caption = { "label.setting-carry-shape" }, tooltip = { "tooltip.setting-carry-shape" } }
    builds.add {
        type = "checkbox",
        name = "setting_carry_shape",
        state = state.setting(player_index, "carry_shape") == true,
        tooltip = { "tooltip.setting-carry-shape" },
        tags = { group = "view", action = "set_carry_shape" },
    }
    builds.add { type = "label", caption = { "label.setting-move-on-grid" }, tooltip = { "tooltip.setting-move-on-grid" } }
    builds.add {
        type = "checkbox",
        name = "setting_move_on_grid",
        state = state.setting(player_index, "move_on_grid") == true,
        tooltip = { "tooltip.setting-move-on-grid" },
        tags = { group = "view", action = "set_move_on_grid" },
    }
    builds.add { type = "label", caption = { "label.setting-use-pointer" }, tooltip = { "tooltip.setting-use-pointer" } }
    builds.add {
        type = "checkbox",
        name = "setting_use_pointer",
        state = state.setting(player_index, "use_pointer") == true,
        tooltip = { "tooltip.setting-use-pointer" },
        tags = { group = "view", action = "set_use_pointer" },
    }

    -- Development only: ghosts in the map editor and cheat mode too, to test ghost builds.
    if debug.debug then
        builds.add { type = "label", caption = { "label.setting-ghosts-only" }, tooltip = { "tooltip.setting-ghosts-only" } }
        builds.add {
            type = "checkbox",
            name = "setting_ghosts_only",
            state = state.setting(player_index, "ghosts_only") == true,
            tooltip = { "tooltip.setting-ghosts-only" },
            tags = { group = "view", action = "set_ghosts_only" },
        }
    end

    local cover_label = builds.add { type = "label", caption = { "label.setting-cover-tiles" }, tooltip = { "tooltip.setting-cover-tiles" } }
    cover_label.style.horizontally_stretchable = true
    local covers = builds.add { type = "flow", name = "setting_cover_tiles", direction = "horizontal" }
    covers.style.horizontal_spacing = 2
    local chosen = state.setting(player_index, "cover_tiles") or {}
    for k = 1, lib.COVER_SLOTS do
        covers.add {
            type = "choose-elem-button",
            name = "setting_cover_" .. k,
            elem_type = "item",
            item = chosen[k] and prototypes.item[chosen[k]] and chosen[k] or nil, -- (a mod may have removed it)
            elem_filters = { { filter = "place-as-tile" } },
            tooltip = { "tooltip.setting-cover-tiles" },
            tags = { group = "view", action = "set_cover" },
            style = "slot_button",
        }.style.size = 32
    end

    pane.add { type = "line" }
    pane.add {
        type = "button",
        name = "view_reset",
        caption = { "button.view-reset" },
        tooltip = { "tooltip.settings-reset" },
        tags = { group = "view", action = "reset" },
    }
end

--- @param player LuaPlayer
--- @return LuaGuiElement|nil
function lib.get(player)
    return player.gui.screen[lib.NAME]
end

--- Open the window beside the main one.
--- @param player LuaPlayer
function lib.open(player)
    if lib.get(player) then return end
    local frame = player.gui.screen.add { type = "frame", name = lib.NAME, direction = "vertical" }
    local title_bar = frame.add { type = "flow", direction = "horizontal" }
    title_bar.style.horizontal_spacing = 6
    title_bar.add { type = "label", style = "frame_title", caption = { "titles.settings" }, ignored_by_interaction = true }
    local dragger = title_bar.add { type = "empty-widget", style = "draggable_space_header" }
    dragger.style.horizontally_stretchable = true
    dragger.style.height = 24
    dragger.style.minimal_width = 16
    dragger.drag_target = frame
    title_bar.add {
        type = "sprite-button",
        name = "settings_close_button",
        style = "frame_action_button",
        sprite = "utility/close",
        tooltip = { "tooltip.close-window" },
        tags = { group = "view", action = "close" },
        mouse_button_filter = { "left" },
    }
    local pane = frame.add { type = "frame", name = "view_settings", direction = "vertical", style = "inside_shallow_frame_with_padding" }
    pane.style.minimal_width = 320 -- (wider when its rows need it: the cover tile slots)
    fill(pane, player.index)

    local main = window.get(player)
    if main then
        local width = (state.ui(player.index).narrow and 230 or 456) * player.display_scale
        frame.location = { x = main.location.x + width, y = main.location.y }
    else
        frame.force_auto_center()
    end
    local button = window.find(player, "settings_button")
    if button then button.toggled = true end
end

--- @param player LuaPlayer
function lib.close_window(player)
    local frame = lib.get(player)
    if frame then frame.destroy() end
    local button = window.find(player, "settings_button")
    if button then button.toggled = false end
end

--- The gear in the main window's title bar.
--- @param e EventData.on_gui_click
lib["toggle"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    if lib.get(player) then lib.close_window(player) else lib.open(player) end
end

--- @param e EventData.on_gui_click
lib["close"] = function(e)
    local player = game.get_player(e.player_index)
    if player then lib.close_window(player) end
end

--- @param e EventData.on_gui_selection_state_changed
lib["set_color"] = function(e)
    local setting = e.element.tags.setting --[[@as string]]
    local entry = palette.NAMED[e.element.selected_index]
    local view = state.view(e.player_index)
    if not entry or palette.VIEW_DEFAULTS[setting] == nil then return end
    view[setting] = entry.name
    state.request_redraw(e.player_index)
end

--- @param e EventData.on_gui_value_changed
lib["set_number"] = function(e)
    local setting = e.element.tags.setting --[[@as string]]
    if type(palette.VIEW_DEFAULTS[setting]) ~= "number" then return end
    local value = math.floor(e.element.slider_value + 0.5)
    state.view(e.player_index)[setting] = value
    local player = game.get_player(e.player_index)
    local label = player and window.find(player, "view_" .. setting .. "_value")
    if label then label.caption = tostring(value) end
    state.request_redraw(e.player_index)
end

--- Marks after a build stay this many seconds (0: until hidden), at most an hour.
--- @param e EventData.on_gui_confirmed
lib["set_seconds"] = function(e)
    local value = math.floor(tonumber(e.element.text) or 0)
    value = math.max(0, math.min(3600, value))
    state.set_setting(e.player_index, "highlight_seconds", value)
    e.element.text = tostring(value)
end

--- How many undo items a build may be split into (1: never split).
--- @param e EventData.on_gui_confirmed
lib["set_undo_items"] = function(e)
    local value = math.floor(tonumber(e.element.text) or state.SETTING_DEFAULTS.undo_items)
    value = math.max(1, math.min(undo.MAX_ITEMS, value))
    state.set_setting(e.player_index, "undo_items", value)
    e.element.text = tostring(value)
end

--- The cover tiles in order: any tile item (landfill, foundation, concrete, ...:
--- build/cover.lua tries each where it can go); empty slots close up.
--- @param e EventData.on_gui_elem_changed
lib["set_cover"] = function(e)
    local player = game.get_player(e.player_index)
    local row = player and window.find(player, "setting_cover_tiles")
    if not row then return end
    local list = {}
    for k = 1, lib.COVER_SLOTS do
        local button = row["setting_cover_" .. k]
        local name = button and button.elem_value --[[@as string|nil]]
        local item = name and prototypes.item[name]
        local r = item and item.place_as_tile_result
        if r then
            local seen = false
            for _, other in ipairs(list) do seen = seen or other == name end
            if not seen then list[#list + 1] = name end
        end
    end
    for k = 1, lib.COVER_SLOTS do row["setting_cover_" .. k].elem_value = list[k] end
    state.set_setting(e.player_index, "cover_tiles", #list > 0 and list or nil)
end

--- @param e EventData.on_gui_checked_state_changed
lib["set_blueprint_source"] = function(e)
    state.set_setting(e.player_index, "blueprint_source", e.element.state)
end

--- Switching the curve section's definition tabs carries the shape over (curve/tabs.lua).
--- @param e EventData.on_gui_checked_state_changed
lib["set_carry_shape"] = function(e)
    state.set_setting(e.player_index, "carry_shape", e.element.state)
end

--- The plain pointer instead of the pencil (curve_control.tool): the tool in hand swaps.
--- @param e EventData.on_gui_checked_state_changed
lib["set_use_pointer"] = function(e)
    state.set_setting(e.player_index, "use_pointer", e.element.state)
    local player = game.get_player(e.player_index)
    if player then curve_control.sync_tool(player) end
end

--- Whole curves move by whole tiles (mover.lua).
--- @param e EventData.on_gui_checked_state_changed
lib["set_move_on_grid"] = function(e)
    state.set_setting(e.player_index, "move_on_grid", e.element.state)
end

--- Debug mode: build ghosts even where builds are instant (map editor, cheat mode).
--- @param e EventData.on_gui_checked_state_changed
lib["set_ghosts_only"] = function(e)
    state.set_setting(e.player_index, "ghosts_only", e.element.state)
end

--- The curve and the warning marks on the map too (the curve is redrawn; marks
--- already shown stay as they are).
--- @param e EventData.on_gui_checked_state_changed
lib["set_draw_on_map"] = function(e)
    state.set_setting(e.player_index, "draw_on_map", e.element.state)
    state.request_redraw(e.player_index)
end

--- The build previews on the map too (they are redrawn).
--- @param e EventData.on_gui_checked_state_changed
lib["set_preview_on_map"] = function(e)
    state.set_setting(e.player_index, "preview_on_map", e.element.state)
    state.request_redraw(e.player_index)
end

--- Freehand: the strokes drawn stay on show beside the curve (draw.live_trail).
--- @param e EventData.on_gui_checked_state_changed
lib["set_keep_stroke"] = function(e)
    state.set_setting(e.player_index, "keep_stroke", e.element.state)
    state.request_point_redraw(e.player_index)
end

--- Everything back to its default.
--- @param e EventData.on_gui_click
lib["reset"] = function(e)
    local controller = state.get(e.player_index)
    controller.view = state.default_view()
    controller.settings = nil
    local player = game.get_player(e.player_index)
    local pane = player and window.find(player, "view_settings")
    if pane then fill(pane, e.player_index) end
    if player then curve_control.sync_tool(player) end -- (use_pointer)
    state.request_redraw(e.player_index)
end

return lib
