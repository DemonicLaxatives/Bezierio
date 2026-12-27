--- A manager window: a tree of folders (tree.lua) as rows, a click marking one, with
--- the toggles of each, and below them buttons that act on the marked row. The
--- drawing manager and the preset manager are each one of these (tree_window.of).
---
--- The list is rebuilt when the tree changes (refresh); marking and selecting only
--- change the rows concerned (sync), so that long lists stay quick.
---
--- Element names, with the window's prefix P: <window>_table, <window>_list,
--- <window>_close, <window>_button (the main window's); per node P_row_<id> with
--- P_grip_<id> (not the root), P_arrow_<id> (folders) and P_label_<id> (or P_name_<id> while renaming), and
--- P_<toggle>_<id>; P_<button> below the list; <group>_book_export, _import;
--- P_delete_confirm (the question). Tags: the window's group, with the actions
--- toggle_manager, mark, grab (and drop: row_grip.lua), fold, rename_row, export_book, import_book, the toggles'
--- names and the buttons' actions.
local ROOT = require("scripts.tree").ROOT
local state = require("scripts.state")
local window = require("scripts.gui.window")
local row_grip = require("scripts.gui.row_grip")

local lib = {}

--- The lists' width, and how far each level is set in.
lib.WIDTH = 420
lib.INDENT = 14

local GREY = { 0.55, 0.55, 0.55 }

--- @class TreeRow  # what a node's row says
--- @field tooltip LocalisedString
--- @field caption LocalisedString|nil  # (nil: its name)
--- @field note LocalisedString|nil     # beside the name
--- @field grey boolean|nil

--- @class TreeToggle
--- @field name string  # its action, too
--- @field sprite string
--- @field show fun(controller: Controller, node: table): boolean|nil, LocalisedString, boolean|nil  # on (nil: this row has none), tooltip, enabled (nil: yes)

--- @class TreeButton  # nil fields: a gap (stretched: `fill`)
--- @field name string|nil
--- @field sprite string|nil
--- @field tooltip LocalisedString|nil
--- @field action string|nil
--- @field tags table|nil
--- @field toggle boolean|nil
--- @field fill boolean|nil

--- @class TreeWindow
--- @field name string       # the frame's
--- @field window string     # element name prefixes: the window's own parts
--- @field prefix string     # ... rows and buttons
--- @field group string      # tags.group of its elements
--- @field nodes string      # where the controller keeps the nodes
--- @field mark string       # ui[mark]: the marked row
--- @field rename string     # ui[rename]: the row showing a name field
--- @field delete string     # ui[delete]: the folder whose delete asks for a second click
--- @field max_height integer
--- @field side -1|1         # where it opens: left or right of the main window
--- @field selected fun(controller: Controller): integer|nil  # the selected leaf (bold)
--- @field describe fun(player: LuaPlayer, node: table): TreeRow
--- @field toggles TreeToggle[]
--- @field buttons TreeButton[]
--- @field usable fun(controller: Controller, node: table): table<string, boolean>, table<string, LocalisedString>|nil  # by element name: the buttons that aren't always usable, and tooltips that change
--- @field question fun(controller: Controller, id: integer): LocalisedString

--- @param spec TreeWindow
function lib.of(spec)
    --- @class TreeWindowLib
    local win = { NAME = spec.name }
    local P = spec.prefix .. "_"
    --- Whether it's locked while a layer's settings are open.
    local locked = false
    for _, name in ipairs(window.LOCKED) do locked = locked or name == spec.name end

    --- @param player LuaPlayer
    --- @return LuaGuiElement|nil
    function win.get(player)
        return player.gui.screen[spec.name]
    end

    --- @param parent LuaGuiElement
    --- @param name string
    --- @param sprite string
    --- @param tooltip LocalisedString|nil
    --- @param tags table
    --- @param extra table|nil
    --- @return LuaGuiElement
    local function tool(parent, name, sprite, tooltip, tags, extra)
        tags.group = spec.group
        local params = { type = "sprite-button", name = name, sprite = sprite, tooltip = tooltip, tags = tags, style = "tool_button" }
        for k, v in pairs(extra or {}) do params[k] = v end
        local button = parent.add(params)
        button.style.size = 24
        button.style.padding = 0
        return button
    end

    --- Show on a node's row whether it's marked and selected.
    --- @param grid LuaGuiElement
    --- @param controller Controller
    --- @param id integer
    --- @return LuaGuiElement|nil label
    local function show_row(grid, controller, id)
        local row = grid[P .. "row_" .. id]
        local label = row and row[P .. "label_" .. id]
        if not label then return nil end
        label.toggled = id == (controller.ui[spec.mark] or ROOT)
        label.style.font = id == spec.selected(controller) and "default-bold" or "default-listbox"
        return label
    end

    --- @param grid LuaGuiElement
    --- @param player LuaPlayer
    --- @param controller Controller
    --- @param node table
    --- @param depth integer
    local function add_rows(grid, player, controller, node, depth)
        local id, nodes = node.id --[[@as integer]], controller[spec.nodes]
        --- The tags of a part of the row: other rows can be dropped on it.
        local function tags(own, into) return row_grip.target(own, spec.group, id, into) end
        if id == ROOT then
            grid.add { type = "empty-widget" }
        else
            row_grip.add(grid, P .. "grip_" .. id, spec.group, id, node.children and "row-grip-folder" or "row-grip")
        end
        local row = grid.add { type = "flow", name = P .. "row_" .. id, direction = "horizontal" }
        row.style.vertical_align = "center"
        row.style.horizontal_spacing = 0
        row.style.horizontally_stretchable = true
        row.style.left_padding = depth * lib.INDENT
        if node.children and id ~= ROOT then
            local arrow = tool(row, P .. "arrow_" .. id, node.collapsed and "utility/hint_arrow_right" or "utility/hint_arrow_down",
                { "tooltip.drawing-fold" }, tags { action = "fold", id = id }, { style = "frame_action_button", raise_hover_events = true })
            arrow.style.size = 20
        elseif id ~= ROOT then
            row.style.left_padding = depth * lib.INDENT + 20
        end
        local says = spec.describe(player, node)
        if controller.ui[spec.rename] == id then
            local field = row.add { type = "textfield", name = P .. "name_" .. id, text = node.name,
                tooltip = { "tooltip.drawing-name" }, tags = tags({ group = spec.group, action = "rename_row", id = id }, node.children ~= nil),
                raise_hover_events = true }
            field.style.horizontally_stretchable = true
            field.style.maximal_width = 1000
            field.focus()
            field.select_all()
        else
            local label = row.add { type = "button", name = P .. "label_" .. id, style = "list_box_item",
                caption = says.caption or node.name, tooltip = says.tooltip, tags = tags({ group = spec.group, action = "mark", id = id }, node.children ~= nil),
                raise_hover_events = true }
            label.style.horizontally_stretchable = true
            label.style.horizontally_squashable = true
            if says.grey then label.style.font_color = GREY end
            show_row(grid, controller, id)
        end
        local info = grid.add { type = "label", caption = says.note or "", tooltip = says.tooltip, tags = tags {}, raise_hover_events = true }
        info.style.font_color = GREY
        info.style.maximal_width = 110
        for _, toggle in ipairs(spec.toggles) do
            local on, tooltip, enabled = toggle.show(controller, node)
            if on == nil then
                grid.add { type = "empty-widget" }
            else
                tool(grid, P .. toggle.name .. "_" .. id, toggle.sprite, tooltip, tags { action = toggle.name, id = id },
                    { auto_toggle = true, toggled = on, enabled = enabled ~= false, raise_hover_events = true })
            end
        end
        if node.collapsed then return end
        for _, child in ipairs(node.children or {}) do add_rows(grid, player, controller, nodes[child], depth + 1) end
    end

    --- The buttons below the list: usable on the marked row or not; the question
    --- before a folder with something in it is deleted.
    --- @param player LuaPlayer
    --- @param controller Controller
    local function show_buttons(player, controller)
        local ui = controller.ui
        local usable, tooltips = spec.usable(controller, controller[spec.nodes][ui[spec.mark] or ROOT])
        for name, on in pairs(usable) do
            local button = window.find(player, name)
            if button then
                -- (locked: they stay greyed out, as window.lock_main left them)
                if not (ui.editing and locked) then button.enabled = on end
                if tooltips and tooltips[name] then button.tooltip = tooltips[name] end
            end
        end
        local rename = window.find(player, P .. "rename")
        if rename then rename.toggled = ui[spec.rename] ~= nil end
        local question = window.find(player, P .. "delete_confirm")
        if not question then return end
        question.visible = ui[spec.delete] ~= nil
        if ui[spec.delete] then question.caption = spec.question(controller, ui[spec.delete]) end
    end

    --- Rebuild the list (the tree changed); nothing while the window is closed.
    --- shortcut: all rows at once, 30-80 ms with 1,000 of them showing (bench-drawings); add and remove single rows if players keep that many unfolded.
    --- @param player LuaPlayer
    function win.refresh(player)
        local frame = win.get(player)
        local pane = frame and window.find(player, spec.window .. "_list")
        if not (frame and pane) then return end
        local controller = state.get(player.index)
        local grid = pane[spec.window .. "_table"]
        if grid then
            grid.clear()
        else
            grid = pane.add { type = "table", name = spec.window .. "_table", column_count = 3 + #spec.toggles, style = "bezierio_striped_table" }
            grid.style.vertical_align = "center"
            grid.style.horizontally_stretchable = true
            grid.style.horizontal_spacing = 4
        end
        add_rows(grid, player, controller, controller[spec.nodes][ROOT], 0)
        frame.tags = { node = controller.ui[spec.mark] or ROOT, selected = spec.selected(controller) --[[@as integer]] }
        show_buttons(player, controller)
        -- (the rows are new: grey them out too)
        if locked and controller.ui.editing then window.lock_main(player, controller.ui) end
    end

    --- Another row is marked or selected: show it, rebuilding the list only if the row
    --- isn't in it (its folder was closed).
    --- @param player LuaPlayer
    function win.sync(player)
        local frame = win.get(player)
        local pane = frame and window.find(player, spec.window .. "_list")
        local grid = pane and pane[spec.window .. "_table"]
        if not (frame and pane and grid) then return end
        local controller = state.get(player.index)
        local before, node, selected = frame.tags, controller.ui[spec.mark] or ROOT, spec.selected(controller)
        if not grid[P .. "row_" .. node] then
            win.refresh(player)
        else
            for _, id in pairs({ before.node, before.selected, selected }) do show_row(grid, controller, id --[[@as integer]]) end
            show_row(grid, controller, node)
            frame.tags = { node = node, selected = selected --[[@as integer]] }
            show_buttons(player, controller)
        end
        local row = grid[P .. "row_" .. node]
        if row then pane.scroll_to_element(row) end
    end

    --- A node's toggles changed elsewhere (the main window, a widget).
    --- @param player LuaPlayer
    --- @param id integer
    function win.sync_toggles(player, id)
        local grid = window.find(player, spec.window .. "_table")
        local controller = state.get(player.index)
        local node = controller[spec.nodes][id]
        if not (grid and node) then return end
        for _, toggle in ipairs(spec.toggles) do
            local button = grid[P .. toggle.name .. "_" .. id]
            if button then button.toggled = toggle.show(controller, node) == true end
        end
    end

    --- @param player LuaPlayer
    --- @param title LocalisedString
    --- @param book_tooltips LocalisedString[]  # of the book export and import buttons under the others
    function win.open(player, title, book_tooltips)
        if win.get(player) then return end
        local frame = player.gui.screen.add { type = "frame", name = spec.name, direction = "vertical" }
        local title_bar = frame.add { type = "flow", direction = "horizontal" }
        title_bar.style.horizontal_spacing = 6
        title_bar.add { type = "label", style = "frame_title", caption = title, ignored_by_interaction = true }
        local dragger = title_bar.add { type = "empty-widget", style = "draggable_space_header" }
        dragger.style.horizontally_stretchable = true
        dragger.style.height = 24
        dragger.style.minimal_width = 16
        dragger.drag_target = frame
        title_bar.add {
            type = "sprite-button", name = spec.window .. "_close", style = "frame_action_button", sprite = "utility/close",
            tooltip = { "tooltip.close-window" }, tags = { group = spec.group, action = "toggle_manager" }, mouse_button_filter = { "left" },
        }

        local content = frame.add { type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding" }
        local pane = content.add {
            type = "scroll-pane", name = spec.window .. "_list", horizontal_scroll_policy = "never", vertical_scroll_policy = "auto",
        }
        pane.style.width = lib.WIDTH
        pane.style.maximal_height = spec.max_height

        local question = content.add { type = "label", name = P .. "delete_confirm", visible = false }
        question.style.single_line = false
        question.style.maximal_width = lib.WIDTH
        question.style.font_color = { r = 1, g = 0.3, b = 0.3 }

        local bottom = content.add { type = "flow", direction = "horizontal" }
        bottom.style.top_margin = 8
        for _, button in ipairs(spec.buttons) do
            if button.name then
                local tags = { action = button.action }
                for k, v in pairs(button.tags or {}) do tags[k] = v end
                tool(bottom, P .. button.name, button.sprite --[[@as string]], button.tooltip, tags, { auto_toggle = button.toggle == true })
            else
                local gap = bottom.add { type = "empty-widget" }
                if button.fill then gap.style.horizontally_stretchable = true else gap.style.width = 8 end
            end
        end

        local row = content.add { type = "flow", direction = "horizontal" }
        row.style.top_margin = 4
        for i, io in ipairs({ "export", "import" }) do
            local button = row.add {
                type = "button", name = spec.group .. "_book_" .. io, caption = { "button." .. spec.group .. "-book-" .. io },
                tooltip = book_tooltips[i], tags = { group = spec.group, action = io .. "_book" },
            }
            button.style.horizontally_stretchable = true
        end

        local main, step = window.get(player), (lib.WIDTH + 40) * player.display_scale
        local x = main and main.location.x + spec.side * step or 0
        if main and x > 0 and x + step <= player.display_resolution.width then
            frame.location = { x = x, y = main.location.y }
        else
            frame.force_auto_center()
        end
        win.refresh(player)
        local button = window.find(player, spec.window .. "_button")
        if button then button.toggled = true end
    end

    --- @param player LuaPlayer
    function win.close_window(player)
        local frame = win.get(player)
        if frame then frame.destroy() end
        local ui = state.ui(player.index)
        ui[spec.rename], ui[spec.delete] = nil, nil
        local button = window.find(player, spec.window .. "_button")
        if button then button.toggled = false end
    end

    return win
end

return lib
