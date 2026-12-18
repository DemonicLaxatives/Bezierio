--- The drawing manager window, opened from the curve section: every drawing in its
--- folders, each row with its Draw and Preview toggles (a folder's hide everything
--- in it). A click marks a row, and selects a drawing on the player's surface; the
--- buttons below act on the marked row. Its actions are the drawing group's
--- (gui/drawing_control.lua).
---
--- The list is rebuilt when the tree changes (lib.refresh); selecting and toggling
--- only change the rows concerned (lib.sync), so that long lists stay quick.
---
--- Element names: drawing_manager_table, per node drawing_row_<id> with
--- drawing_arrow_<id> (folders) and drawing_label_<id> (or drawing_name_<id> while
--- renaming), drawing_draw_<id>, drawing_preview_<id>; drawing_new,
--- drawing_new_folder, drawing_up, drawing_down, drawing_rename, drawing_copy,
--- drawing_delete, drawing_export, drawing_import (strings: string_window.lua),
--- drawing_book_export, drawing_book_import (preset_book.lua),
--- drawing_delete_confirm (the question).
local drawings = require("scripts.drawings")
local state = require("scripts.state")
local window = require("scripts.gui.window")

local lib = {}

lib.NAME = "bezierio_drawing_window"
--- The list's width, its height before it scrolls, and how far each level is set in.
lib.WIDTH = 420
lib.MAX_HEIGHT = 560
lib.INDENT = 14

local GREY = { 0.55, 0.55, 0.55 }

--- @param player LuaPlayer
--- @return LuaGuiElement|nil
function lib.get(player)
    return player.gui.screen[lib.NAME]
end

--- @param parent LuaGuiElement
--- @param name string
--- @param sprite string
--- @param tooltip LocalisedString
--- @param tags table
--- @param extra table|nil
--- @return LuaGuiElement
local function tool(parent, name, sprite, tooltip, tags, extra)
    tags.group = "drawing"
    local params = { type = "sprite-button", name = name, sprite = sprite, tooltip = tooltip, tags = tags, style = "tool_button" }
    for k, v in pairs(extra or {}) do params[k] = v end
    local button = parent.add(params)
    button.style.size = 24
    button.style.padding = 0
    return button
end

--- What the player calls a surface.
--- @param surface LuaSurface
--- @return LocalisedString
local function surface_name(surface)
    if surface.planet then return surface.planet.prototype.localised_name end
    return surface.platform and surface.platform.name or surface.name
end

--- What a row says beside the name, and its tooltip.
--- @param node DrawingNode
--- @param player LuaPlayer
--- @return LocalisedString note, LocalisedString tooltip
local function describe(node, player)
    if node.id == drawings.ROOT then return "", { "tooltip.drawing-root" } end
    if node.children then return "", { "tooltip.drawing-folder" } end
    local d = node --[[@as Drawing]]
    local kind = { "bezierio-curve-kind." .. d.curve.kind }
    if not (d.surface and d.surface.valid) then
        return { "label.drawing-no-surface" }, { "tooltip.drawing-no-surface", kind, d.preset.name }
    end
    local name = surface_name(d.surface)
    if d.surface ~= player.surface then return name, { "tooltip.drawing-elsewhere", kind, d.preset.name, name } end
    return kind, { "tooltip.drawing-row", kind, d.preset.name }
end

--- Show on a node's row whether it's marked and selected.
--- @param grid LuaGuiElement
--- @param ui InterfaceState
--- @param id integer
--- @return LuaGuiElement|nil label
local function show_row(grid, ui, id)
    local row = grid["drawing_row_" .. id]
    local label = row and row["drawing_label_" .. id]
    if not label then return nil end
    label.toggled = id == (ui.node or drawings.ROOT)
    label.style.font = id == ui.drawing and "default-bold" or "default-listbox"
    return label
end

--- @param grid LuaGuiElement
--- @param player LuaPlayer
--- @param controller Controller
--- @param node DrawingNode
--- @param depth integer
local function add_rows(grid, player, controller, node, depth)
    local id, ui = node.id --[[@as integer]], controller.ui
    local row = grid.add { type = "flow", name = "drawing_row_" .. id, direction = "horizontal" }
    row.style.vertical_align = "center"
    row.style.horizontal_spacing = 0
    row.style.horizontally_stretchable = true
    row.style.left_padding = depth * lib.INDENT
    if node.children and id ~= drawings.ROOT then
        local arrow = tool(row, "drawing_arrow_" .. id, node.collapsed and "utility/hint_arrow_right" or "utility/hint_arrow_down",
            { "tooltip.drawing-fold" }, { action = "fold", id = id }, { style = "frame_action_button" })
        arrow.style.size = 20
    elseif id ~= drawings.ROOT then
        row.style.left_padding = depth * lib.INDENT + 20
    end
    local note, tooltip = describe(node, player)
    if ui.drawing_rename == id then
        local field = row.add { type = "textfield", name = "drawing_name_" .. id, text = node.name,
            tooltip = { "tooltip.drawing-name" }, tags = { group = "drawing", action = "rename", id = id } }
        field.style.horizontally_stretchable = true
        field.style.maximal_width = 1000
        field.focus()
        field.select_all()
    else
        local label = row.add { type = "button", name = "drawing_label_" .. id, style = "list_box_item",
            caption = id == drawings.ROOT and { "label.drawing-root" } or node.name, tooltip = tooltip,
            tags = { group = "drawing", action = "mark", id = id } }
        label.style.horizontally_stretchable = true
        label.style.horizontally_squashable = true
        -- (one that can't be selected from here)
        if not node.children and (node --[[@as Drawing]]).surface ~= player.surface then label.style.font_color = GREY end
        show_row(grid, ui, id)
    end
    local info = grid.add { type = "label", caption = note, tooltip = tooltip }
    info.style.font_color = GREY
    info.style.maximal_width = 110
    tool(grid, "drawing_draw_" .. id, "item/bezierio-pointer", { "tooltip.drawing-draw" }, { action = "draw", id = id },
        { auto_toggle = true, toggled = node.draw })
    tool(grid, "drawing_preview_" .. id, "bezierio-eye", { "tooltip.drawing-preview" }, { action = "preview", id = id },
        { auto_toggle = true, toggled = node.preview })
    if node.collapsed then return end
    for _, child in ipairs(node.children or {}) do add_rows(grid, player, controller, controller.nodes[child], depth + 1) end
end

--- The buttons below the list: usable on the marked row or not; the question
--- before a folder with drawings in it is deleted.
--- @param player LuaPlayer
--- @param controller Controller
local function show_buttons(player, controller)
    local ui = controller.ui
    local node = controller.nodes[ui.node or drawings.ROOT]
    local movable = node ~= nil and node.id ~= drawings.ROOT
    for _, name in ipairs({ "up", "down", "rename", "copy", "delete" }) do
        local button = window.find(player, "drawing_" .. name)
        if button then button.enabled = movable end
    end
    for _, name in ipairs({ "drawing_export", "drawing_book_export" }) do
        local button = window.find(player, name)
        if button then button.enabled = movable or #controller.nodes[drawings.ROOT].children > 0 end
    end
    local rename = window.find(player, "drawing_rename")
    if rename then rename.toggled = ui.drawing_rename ~= nil end
    local question = window.find(player, "drawing_delete_confirm")
    if not question then return end
    question.visible = ui.drawing_delete ~= nil
    if ui.drawing_delete then question.caption = { "label.drawing-delete-confirm", drawings.count(controller, ui.drawing_delete) } end
end

--- Rebuild the list (the tree changed); nothing while the window is closed.
--- shortcut: all rows at once, 30-80 ms with 1,000 of them showing (bench-drawings); add and remove single rows if players keep that many unfolded.
--- @param player LuaPlayer
function lib.refresh(player)
    local frame = lib.get(player)
    local pane = frame and window.find(player, "drawing_manager_list")
    if not (frame and pane) then return end
    local controller = state.get(player.index)
    local grid = pane.drawing_manager_table
    if grid then
        grid.clear()
    else
        grid = pane.add { type = "table", name = "drawing_manager_table", column_count = 4, style = "bezierio_striped_table" }
        grid.style.vertical_align = "center"
        grid.style.horizontally_stretchable = true
        grid.style.horizontal_spacing = 4
    end
    add_rows(grid, player, controller, controller.nodes[drawings.ROOT], 0)
    frame.tags = { node = controller.ui.node or drawings.ROOT, drawing = controller.ui.drawing }
    show_buttons(player, controller)
end

--- Another row is marked or selected: show it, rebuilding the list only if the row
--- isn't in it (its folder was closed).
--- @param player LuaPlayer
function lib.sync(player)
    local frame = lib.get(player)
    local pane = frame and window.find(player, "drawing_manager_list")
    local grid = pane and pane.drawing_manager_table
    if not (frame and pane and grid) then return end
    local controller = state.get(player.index)
    local ui, before = controller.ui, frame.tags
    local node = ui.node or drawings.ROOT
    if not grid["drawing_row_" .. node] then
        lib.refresh(player)
    else
        for _, id in pairs({ before.node, before.drawing, ui.drawing }) do show_row(grid, ui, id --[[@as integer]]) end
        show_row(grid, ui, node)
        frame.tags = { node = node, drawing = ui.drawing }
        show_buttons(player, controller)
    end
    local row = grid["drawing_row_" .. node]
    if row then pane.scroll_to_element(row) end
end

--- A node's Draw or Preview changed elsewhere (the main window, a widget).
--- @param player LuaPlayer
--- @param id integer
function lib.sync_toggles(player, id)
    local grid = window.find(player, "drawing_manager_table")
    local node = state.get(player.index).nodes[id]
    if not (grid and node) then return end
    for _, key in ipairs({ "draw", "preview" }) do
        local button = grid["drawing_" .. key .. "_" .. id]
        if button then button.toggled = node[key] end
    end
end

--- @param player LuaPlayer
function lib.open(player)
    if lib.get(player) then return end
    local frame = player.gui.screen.add { type = "frame", name = lib.NAME, direction = "vertical" }
    local title_bar = frame.add { type = "flow", direction = "horizontal" }
    title_bar.style.horizontal_spacing = 6
    title_bar.add { type = "label", style = "frame_title", caption = { "titles.drawing-manager" }, ignored_by_interaction = true }
    local dragger = title_bar.add { type = "empty-widget", style = "draggable_space_header" }
    dragger.style.horizontally_stretchable = true
    dragger.style.height = 24
    dragger.style.minimal_width = 16
    dragger.drag_target = frame
    title_bar.add {
        type = "sprite-button", name = "drawing_manager_close", style = "frame_action_button", sprite = "utility/close",
        tooltip = { "tooltip.close-window" }, tags = { group = "drawing", action = "toggle_manager" }, mouse_button_filter = { "left" },
    }

    local content = frame.add { type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding" }
    local pane = content.add {
        type = "scroll-pane", name = "drawing_manager_list", horizontal_scroll_policy = "never", vertical_scroll_policy = "auto",
    }
    pane.style.width = lib.WIDTH
    pane.style.maximal_height = lib.MAX_HEIGHT

    local question = content.add { type = "label", name = "drawing_delete_confirm", visible = false }
    question.style.single_line = false
    question.style.maximal_width = lib.WIDTH
    question.style.font_color = { r = 1, g = 0.3, b = 0.3 }

    local bottom = content.add { type = "flow", direction = "horizontal" }
    bottom.style.top_margin = 8
    tool(bottom, "drawing_new", "utility/add", { "tooltip.drawing-new" }, { action = "new" })
    tool(bottom, "drawing_new_folder", "bezierio-new-folder", { "tooltip.drawing-new-folder" }, { action = "new_folder" })
    bottom.add({ type = "empty-widget" }).style.width = 8
    tool(bottom, "drawing_up", "utility/hint_arrow_up", { "tooltip.drawing-up" }, { action = "move", delta = -1 })
    tool(bottom, "drawing_down", "utility/hint_arrow_down", { "tooltip.drawing-down" }, { action = "move", delta = 1 })
    tool(bottom, "drawing_rename", "utility/rename_icon", { "tooltip.drawing-rename" }, { action = "toggle_rename" }, { auto_toggle = true })
    tool(bottom, "drawing_copy", "utility/copy", { "tooltip.drawing-copy" }, { action = "copy" })
    tool(bottom, "drawing_delete", "utility/trash", { "tooltip.drawing-delete" }, { action = "delete" })
    bottom.add({ type = "empty-widget" }).style.horizontally_stretchable = true
    tool(bottom, "drawing_export", "utility/export", { "tooltip.drawing-export" }, { action = "toggle_export" }, { auto_toggle = true })
    tool(bottom, "drawing_import", "utility/import", { "tooltip.drawing-import" }, { action = "toggle_import" }, { auto_toggle = true })

    local books = content.add { type = "flow", direction = "horizontal" }
    books.style.top_margin = 4
    for _, io in ipairs({ "export", "import" }) do
        local button = books.add {
            type = "button", name = "drawing_book_" .. io, caption = { "button.drawing-book-" .. io },
            tooltip = { "tooltip.drawing-book-" .. io }, tags = { group = "drawing", action = io .. "_book" },
        }
        button.style.horizontally_stretchable = true
    end

    -- (to the right of the main window, where the preset manager isn't)
    local main, scale = window.get(player), player.display_scale
    local step = (lib.WIDTH + 40) * scale
    if main and main.location.x + 2 * step <= player.display_resolution.width then
        frame.location = { x = main.location.x + step, y = main.location.y }
    else
        frame.force_auto_center()
    end
    lib.refresh(player)
    local button = window.find(player, "drawing_manager_button")
    if button then button.toggled = true end
end

--- @param player LuaPlayer
function lib.close_window(player)
    local frame = lib.get(player)
    if frame then frame.destroy() end
    local ui = state.ui(player.index)
    ui.drawing_rename, ui.drawing_delete = nil, nil
    local button = window.find(player, "drawing_manager_button")
    if button then button.toggled = false end
end

return lib
