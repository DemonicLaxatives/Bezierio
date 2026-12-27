--- The drawing manager window (tree_window.lua), opened from the curve section: every
--- drawing in its folders, each row with its Draw and Preview toggles (a folder's
--- hide everything in it). A click marks a row, and selects a drawing on the
--- player's surface; the buttons below act on the marked row. Its actions are the
--- drawing group's (gui/drawing_control.lua).
---
--- Element names (the rest: tree_window.lua): drawing_manager_table, per node
--- drawing_row_<id>, drawing_draw_<id>, drawing_preview_<id>; drawing_new,
--- drawing_new_folder, drawing_up, drawing_down, drawing_move (mover.lua),
--- drawing_rename, drawing_copy, drawing_delete, drawing_export, drawing_import
--- (strings: string_window.lua), drawing_book_export, drawing_book_import
--- (preset_book.lua).
local drawings = require("scripts.drawings")
local state = require("scripts.state")
local tree_window = require("scripts.gui.tree_window")

--- What the player calls a surface.
--- @param surface LuaSurface
--- @return LocalisedString
local function surface_name(surface)
    if surface.planet then return surface.planet.prototype.localised_name end
    return surface.platform and surface.platform.name or surface.name
end

--- @param player LuaPlayer
--- @param node DrawingNode
--- @return TreeRow
local function describe(player, node)
    if node.id == drawings.ROOT then return { caption = { "label.drawing-root" }, tooltip = { "tooltip.drawing-root" } } end
    if node.children then return { tooltip = { "tooltip.drawing-folder" } } end
    local d = node --[[@as Drawing]]
    local kind = { "bezierio-curve-kind." .. d.curve.kind }
    if not (d.surface and d.surface.valid) then
        return { note = { "label.drawing-no-surface" }, tooltip = { "tooltip.drawing-no-surface", kind, d.preset.name }, grey = true }
    end
    -- (one that can't be selected from here)
    if d.surface ~= player.surface then
        local name = surface_name(d.surface)
        return { note = name, tooltip = { "tooltip.drawing-elsewhere", kind, d.preset.name, name }, grey = true }
    end
    return { note = kind, tooltip = { "tooltip.drawing-row", kind, d.preset.name } }
end

local win = tree_window.of {
    name = "bezierio_drawing_window", window = "drawing_manager", prefix = "drawing", group = "drawing",
    nodes = "nodes", mark = "node", rename = "drawing_rename", delete = "drawing_delete",
    max_height = 560, side = 1, -- (right of the main window, where the preset manager isn't)
    selected = function(controller) return controller.ui.drawing end,
    describe = describe,
    toggles = {
        { name = "draw", sprite = "item/bezierio-pointer", show = function(_, node) return node.draw, { "tooltip.drawing-draw" } end },
        { name = "preview", sprite = "bezierio-eye", show = function(_, node) return node.preview, { "tooltip.drawing-preview" } end },
    },
    buttons = {
        { name = "new", sprite = "utility/add", tooltip = { "tooltip.drawing-new" }, action = "new" },
        { name = "new_folder", sprite = "bezierio-new-folder", tooltip = { "tooltip.drawing-new-folder" }, action = "new_folder" },
        {},
        { name = "up", sprite = "utility/hint_arrow_up", tooltip = { "tooltip.drawing-up" }, action = "move", tags = { delta = -1 } },
        { name = "down", sprite = "utility/hint_arrow_down", tooltip = { "tooltip.drawing-down" }, action = "move", tags = { delta = 1 } },
        { name = "move", sprite = "utility/move_tag", tooltip = { "tooltip.drawing-move" }, action = "toggle_move", toggle = true },
        { name = "rename", sprite = "utility/rename_icon", tooltip = { "tooltip.drawing-rename" }, action = "toggle_rename", toggle = true },
        { name = "copy", sprite = "utility/copy", tooltip = { "tooltip.drawing-copy" }, action = "copy" },
        { name = "delete", sprite = "utility/trash", tooltip = { "tooltip.drawing-delete" }, action = "delete" },
        { fill = true },
        { name = "export", sprite = "utility/export", tooltip = { "tooltip.drawing-export" }, action = "toggle_export", toggle = true },
        { name = "import", sprite = "utility/import", tooltip = { "tooltip.drawing-import" }, action = "toggle_import", toggle = true },
    },
    usable = function(controller, node)
        local movable = node.id ~= drawings.ROOT
        local any = movable or #node.children > 0
        return {
            drawing_up = movable, drawing_down = movable, drawing_rename = movable, drawing_copy = movable, drawing_delete = movable,
            drawing_export = any, drawing_book_export = any, drawing_move = any,
        }
    end,
    question = function(controller, id) return { "label.drawing-delete-confirm", drawings.count(controller, id) } end,
}

--- @class DrawingManager: TreeWindowLib
local lib = setmetatable({}, { __index = win })

--- @param player LuaPlayer
function lib.open(player)
    win.open(player, { "titles.drawing-manager" }, { { "tooltip.drawing-book-export" }, { "tooltip.drawing-book-import" } })
end

--- @param player LuaPlayer
function lib.close_window(player)
    win.close_window(player)
    -- (as mover.stop, which can't be required here: a drag of the handle may be under way)
    local ui = state.ui(player.index)
    ui.mover = nil
    if ui.grab and ui.grab.id then ui.grab = nil end
end

return lib
