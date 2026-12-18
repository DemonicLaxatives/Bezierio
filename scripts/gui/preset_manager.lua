--- The preset manager window, opened from the preset bar: every preset in a list,
--- to select (click a name), reorder, hide from the main window's drop-down,
--- rename, copy and delete, plus a new preset and the presets to a blueprint book
--- and back (preset_book.lua). Its actions are the preset group's
--- (gui/preset_control.lua), which refreshes it with the preset bar. Locked with
--- the main window while a layer's settings are open (window.lock_main).
---
--- Element names: preset_manager_table, per row i preset_manager_label_<i> (or
--- preset_manager_name_<i> while renaming), preset_manager_up_<i>, _down_<i>,
--- _visible_<i>, _rename_<i>, _copy_<i>, _delete_<i>; preset_manager_new,
--- preset_book_export, preset_book_import.
local drawings = require("scripts.drawings")
local presets = require("scripts.presets")
local state = require("scripts.state")
local window = require("scripts.gui.window")

local lib = {}

lib.NAME = "bezierio_preset_window"
--- The list's width, and its height before it scrolls.
lib.WIDTH = 420
lib.MAX_HEIGHT = 420

--- @param player LuaPlayer
--- @return LuaGuiElement|nil
function lib.get(player)
    return player.gui.screen[lib.NAME]
end

--- @param parent LuaGuiElement
--- @param name string
--- @param sprite string
--- @param tooltip LocalisedString
--- @param action string
--- @param idx integer|nil
--- @param extra table|nil
local function tool(parent, name, sprite, tooltip, action, idx, extra)
    local params = {
        type = "sprite-button",
        name = name,
        sprite = sprite,
        tooltip = tooltip,
        tags = { group = "preset", action = action, idx = idx },
        style = "tool_button",
    }
    for k, v in pairs(extra or {}) do params[k] = v end
    local button = parent.add(params)
    button.style.size = 24
    button.style.padding = 0
    return button
end

--- @param pane LuaGuiElement
--- @param player LuaPlayer
local function fill_list(pane, player)
    pane.clear()
    local controller = state.get(player.index)
    local ui = controller.ui
    local list = controller.presets
    local full = #list >= presets.MAX_PRESETS
    local used = drawings.used_presets(controller)
    local grid = pane.add { type = "table", name = "preset_manager_table", column_count = 7, style = "bezierio_striped_table" }
    grid.style.vertical_align = "center"
    grid.style.horizontally_stretchable = true
    for i, preset in ipairs(list) do
        local selected = i == ui.preset_index
        local name
        if ui.manager_rename == i then
            name = grid.add {
                type = "textfield",
                name = "preset_manager_name_" .. i,
                text = preset.name,
                tooltip = { "tooltip.preset-name" },
                tags = { group = "preset", action = "manager_rename", idx = i },
            }
            name.focus()
            name.select_all()
        else
            local tooltip = selected and { "tooltip.preset-manager-selected" }
                or preset.hidden and { "tooltip.preset-manager-hidden" }
                or { "tooltip.preset-manager-select" }
            name = grid.add {
                type = "label",
                name = "preset_manager_label_" .. i,
                caption = preset.name,
                style = selected and "caption_label" or "label",
                tooltip = tooltip,
                -- (a label with an action is clickable: the shown ones but the selected)
                tags = (not selected and not preset.hidden) and { group = "preset", action = "manager_select", idx = i } or {},
            }
            if preset.hidden then name.style.font_color = { 0.55, 0.55, 0.55 } end
        end
        name.style.horizontally_stretchable = true
        name.style.minimal_width = 160
        name.style.maximal_width = 220

        tool(grid, "preset_manager_up_" .. i, "utility/hint_arrow_up", { "tooltip.preset-move-up" }, "manager_move", i,
            { enabled = i > 1, tags = { group = "preset", action = "manager_move", idx = i, delta = -1 } })
        tool(grid, "preset_manager_down_" .. i, "utility/hint_arrow_down", { "tooltip.preset-move-down" }, "manager_move", i,
            { enabled = i < #list, tags = { group = "preset", action = "manager_move", idx = i, delta = 1 } })
        local can_toggle = preset.hidden or presets.can_hide(controller, i)
        tool(grid, "preset_manager_visible_" .. i, "bezierio-eye",
            { preset.hidden and "tooltip.preset-show" or can_toggle and "tooltip.preset-hide" or "tooltip.preset-hide-last" },
            "manager_visible", i, { auto_toggle = true, toggled = not preset.hidden, enabled = can_toggle == true })
        tool(grid, "preset_manager_rename_" .. i, "utility/rename_icon", { "tooltip.preset-rename" }, "manager_toggle_rename", i,
            { auto_toggle = true, toggled = ui.manager_rename == i })
        tool(grid, "preset_manager_copy_" .. i, "utility/copy", { full and "tooltip.preset-copy-full" or "tooltip.preset-copy" },
            "manager_copy", i, { enabled = not full })
        local kept = drawings.keeps_preset(controller, i, used)
        tool(grid, "preset_manager_delete_" .. i, "utility/trash", { "tooltip.preset-delete" .. (kept and "-" .. kept or "") },
            "manager_delete", i, { enabled = kept == nil })
    end
end

--- Rebuild the list and the buttons below it (open or not: nothing when closed).
--- @param player LuaPlayer
function lib.refresh(player)
    local frame = lib.get(player)
    if not frame then return end
    local pane = window.find_in(frame, "preset_manager_list")
    if pane then fill_list(pane, player) end
    local ui = state.ui(player.index)
    if ui.editing then
        -- (the list is new: grey it out too; the New button stays as lock_main left it)
        window.lock_main(player, ui)
        return
    end
    local new = window.find_in(frame, "preset_manager_new")
    if new then new.enabled = #state.get(player.index).presets < presets.MAX_PRESETS end
end

--- @param player LuaPlayer
function lib.open(player)
    if lib.get(player) then return end
    local frame = player.gui.screen.add { type = "frame", name = lib.NAME, direction = "vertical" }
    local title_bar = frame.add { type = "flow", direction = "horizontal" }
    title_bar.style.horizontal_spacing = 6
    title_bar.add { type = "label", style = "frame_title", caption = { "titles.preset-manager" }, ignored_by_interaction = true }
    local dragger = title_bar.add { type = "empty-widget", style = "draggable_space_header" }
    dragger.style.horizontally_stretchable = true
    dragger.style.height = 24
    dragger.style.minimal_width = 16
    dragger.drag_target = frame
    title_bar.add {
        type = "sprite-button",
        name = "preset_manager_close",
        style = "frame_action_button",
        sprite = "utility/close",
        tooltip = { "tooltip.close-window" },
        tags = { group = "preset", action = "toggle_manager" },
        mouse_button_filter = { "left" },
    }

    local content = frame.add { type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding" }
    local pane = content.add {
        type = "scroll-pane",
        name = "preset_manager_list",
        horizontal_scroll_policy = "never",
        vertical_scroll_policy = "auto",
    }
    pane.style.width = lib.WIDTH
    pane.style.maximal_height = lib.MAX_HEIGHT

    local bottom = content.add { type = "flow", direction = "horizontal" }
    bottom.style.top_margin = 8
    bottom.style.vertical_align = "center"
    tool(bottom, "preset_manager_new", "utility/add", { "tooltip.preset-new" }, "new")
    local filler = bottom.add { type = "empty-widget" }
    filler.style.horizontally_stretchable = true
    bottom.add {
        type = "button",
        name = "preset_book_export",
        caption = { "button.preset-book-export" },
        tooltip = { "tooltip.preset-book-export" },
        tags = { group = "preset", action = "export_book" },
    }
    bottom.add {
        type = "button",
        name = "preset_book_import",
        caption = { "button.preset-book-import" },
        tooltip = { "tooltip.preset-book-import" },
        tags = { group = "preset", action = "import_book" },
    }

    local main = window.get(player)
    if main and main.location.x > (lib.WIDTH + 40) * player.display_scale then
        frame.location = { x = main.location.x - (lib.WIDTH + 40) * player.display_scale, y = main.location.y }
    else
        frame.force_auto_center()
    end
    lib.refresh(player)
    local button = window.find(player, "preset_manager_button")
    if button then button.toggled = true end
end

--- @param player LuaPlayer
function lib.close_window(player)
    local frame = lib.get(player)
    if frame then frame.destroy() end
    state.ui(player.index).manager_rename = nil
    local button = window.find(player, "preset_manager_button")
    if button then button.toggled = false end
end

return lib
