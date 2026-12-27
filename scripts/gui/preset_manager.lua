--- The preset manager window (tree_window.lua), opened from the preset bar: every
--- preset in its folders, each row with an eye that hides it from the main window's
--- drop-down (a folder's: everything in it). A click marks a row, and selects a
--- shown preset; the buttons below act on the marked row. Its actions are the
--- preset group's (gui/preset_control.lua), which refreshes it with the preset bar.
--- Locked with the main window while a layer's settings are open (window.lock_main).
---
--- Element names (the rest: tree_window.lua): preset_manager_table, per node
--- preset_manager_row_<id>, preset_manager_visible_<id>; preset_manager_new,
--- _new_folder, _up, _down, _rename, _copy, _delete, _export, _import (strings:
--- string_window.lua); preset_book_export, preset_book_import (preset_book.lua).
local drawings = require("scripts.drawings")
local presets = require("scripts.presets")
local tree_window = require("scripts.gui.tree_window")

local win = tree_window.of {
    name = "bezierio_preset_window", window = "preset_manager", prefix = "preset_manager", group = "preset",
    nodes = "preset_nodes", mark = "preset_node", rename = "manager_rename", delete = "manager_delete",
    max_height = 420, side = -1,
    selected = function(controller) return presets.selected(controller).id end,
    describe = function(player, node)
        if node.id == presets.ROOT then return { caption = { "label.preset-root" }, tooltip = { "tooltip.preset-root" } } end
        local controller = storage.controllers[player.index]
        local shown = presets.shown(controller, node)
        if node.children then return { tooltip = { "tooltip.preset-folder" }, grey = not shown } end
        local selected = node == presets.selected(controller)
        return {
            tooltip = { "tooltip.preset-manager-" .. (selected and "selected" or shown and "select" or "hidden") },
            grey = not shown,
        }
    end,
    toggles = { {
        name = "visible",
        sprite = "bezierio-eye",
        show = function(controller, node)
            if node.id == presets.ROOT then return nil, "" end
            local can = node.hidden or presets.can_hide(controller, node.id)
            return not node.hidden, { not can and "tooltip.preset-hide-last" or node.children and "tooltip.preset-folder-visible"
                or node.hidden and "tooltip.preset-show" or "tooltip.preset-hide" }, can
        end,
    } },
    buttons = {
        { name = "new", sprite = "utility/add", tooltip = { "tooltip.preset-new" }, action = "new" },
        { name = "new_folder", sprite = "bezierio-new-folder", tooltip = { "tooltip.drawing-new-folder" }, action = "new_folder" },
        {},
        { name = "up", sprite = "utility/hint_arrow_up", tooltip = { "tooltip.drawing-up" }, action = "move", tags = { delta = -1 } },
        { name = "down", sprite = "utility/hint_arrow_down", tooltip = { "tooltip.drawing-down" }, action = "move", tags = { delta = 1 } },
        { name = "rename", sprite = "utility/rename_icon", tooltip = { "tooltip.drawing-rename" }, action = "manager_toggle_rename", toggle = true },
        { name = "copy", sprite = "utility/copy", action = "manager_copy" },
        { name = "delete", sprite = "utility/trash", action = "manager_delete" },
        { fill = true },
        { name = "export", sprite = "utility/export", tooltip = { "tooltip.drawing-export" }, action = "manager_toggle_export", toggle = true },
        { name = "import", sprite = "utility/import", tooltip = { "tooltip.preset-manager-import" }, action = "toggle_import", toggle = true },
    },
    usable = function(controller, node)
        local id, movable = node.id --[[@as integer]], node.id ~= presets.ROOT
        local count, left = presets.count(controller, id), presets.MAX_PRESETS - #controller.presets
        local kept = movable and drawings.keeps_preset(controller, id)
        return {
            preset_manager_new = left > 0,
            preset_manager_up = movable, preset_manager_down = movable, preset_manager_rename = movable,
            preset_manager_copy = movable and count <= left, preset_manager_delete = movable and not kept,
            preset_manager_export = count > 0, preset_book_export = count > 0,
        }, {
            preset_manager_copy = { count > left and "tooltip.preset-copy-full" or "tooltip.preset-manager-copy" },
            preset_manager_delete = { kept and "tooltip.preset-delete-" .. kept .. (node.children and "-folder" or "") or "tooltip.drawing-delete" },
        }
    end,
    question = function(controller, id) return { "label.preset-delete-confirm", presets.count(controller, id) } end,
}

--- @class PresetManager: TreeWindowLib
local lib = setmetatable({}, { __index = win })

--- @param player LuaPlayer
function lib.open(player)
    win.open(player, { "titles.preset-manager" }, { { "tooltip.preset-book-export-row" }, { "tooltip.preset-book-import" } })
end

return lib
