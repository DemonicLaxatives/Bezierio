--- The curve panel (group = "curve"): the selected drawing's name and the drawing
--- manager's button, pointer button, curve kind (spline or one of the shapes),
--- closed-loop toggle, reverse, move, clear, and the spline's point list or the
--- shape's definition tabs.
local vect = require("scripts.vector_math")
local curve_lib = require("scripts.curve.curve")
local definitions = require("scripts.curve.definitions")
local tabs = require("scripts.curve.tabs")
local state = require("scripts.state")
local window = require("scripts.gui.window")
local string_window = require("scripts.gui.string_window")
local drawing_manager = require("scripts.gui.drawing_manager")
local export_string = require("scripts.export_string")
local tooltip_of = require("scripts.gui.tooltip").of

local lib = {}

lib.POINTER = "bezierio-pointer"
--- The pointer while the map setting allows it: a selection tool, its clicks the
--- pointer's, drag a point to move it; in Freehand, drag to draw (custom_input.lua).
lib.PENCIL = "bezierio-pencil"

--- Whether the host allows the pencil (map setting): its drag events are "best effort".
--- @return boolean
function lib.pencil_allowed()
    return settings.global["bezierio-pencil"].value == true
end

--- The tool the pointer button gives: the pencil if the map setting allows it,
--- unless the player chose the pointer (Freehand needs the pencil).
--- @param player LuaPlayer
--- @return string
local function tool(player)
    if not lib.pencil_allowed() then return lib.POINTER end
    if state.curve(player.index).kind == "freehand" or not state.setting(player.index, "use_pointer") then return lib.PENCIL end
    return lib.POINTER
end

--- The pointer, or the pencil.
--- @param player LuaPlayer
--- @return boolean
function lib.holds_pointer(player)
    local cursor = player.cursor_stack
    return cursor ~= nil and cursor.valid_for_read and (cursor.name == lib.POINTER or cursor.name == lib.PENCIL)
end

--- @param player LuaPlayer
--- @return boolean
function lib.holds_pencil(player)
    local cursor = player.cursor_stack
    return cursor ~= nil and cursor.valid_for_read and cursor.name == lib.PENCIL
end

--- Swap the pointer in hand for the pencil, or back, to suit the curve's kind
--- (and the pointer button's icon with it).
--- @param player LuaPlayer
function lib.sync_tool(player)
    local name = tool(player)
    local button = window.find(player, "pointer_button")
    if button then button.sprite = "item/" .. name end
    if lib.holds_pointer(player) and player.cursor_stack.name ~= name then
        player.cursor_stack.set_stack { name = name, count = 1 }
    end
end

--- Put the widgets (widgets.lua) by a position on the selected drawing, or by the
--- end of its curve.
--- @param player LuaPlayer
--- @param position Vector|nil
function lib.place_widgets(player, position)
    local curve, ui = state.curve(player.index), state.ui(player.index)
    local samples = curve_lib.is_drawable(curve) and curve_lib.samples(curve, 2) or {}
    ui.widget = nil
    if not samples[2] then return end
    local at = position or samples[#samples]
    local near, near_d = 1, math.huge
    for i, p in ipairs(samples) do
        local d = vect.distance(p, at)
        if d < near_d then near, near_d = i, d end
    end
    local a, b = samples[math.max(near - 1, 1)], samples[math.min(near + 1, #samples)]
    ui.widget = { x = at.x, y = at.y, vertical = math.abs(b.y - a.y) > math.abs(b.x - a.x) }
end

--- The kind drop-down's items: Freehand (the last kind, so the others keep their
--- index, which is KINDS') only while the map setting allows the pencil, or for a
--- drawing that is freehand already.
--- @param curve Curve
--- @return LocalisedString[]
local function kind_items(curve)
    local items = {}
    for i, kind in ipairs(curve_lib.KINDS) do
        if kind ~= "freehand" or lib.pencil_allowed() or curve.kind == kind then items[i] = { "bezierio-curve-kind." .. kind } end
    end
    return items
end

--- @param curve Curve
--- @return integer
local function kind_index(curve)
    for i, kind in ipairs(curve_lib.KINDS) do
        if kind == curve.kind then return i end
    end
    return 1
end

--- Show the curve's kind: the drop-down (its items too, Freehand comes and goes
--- with the map setting), the closed loop and reverse toggles.
--- @param player LuaPlayer
local function show_kind(player)
    local curve = state.curve(player.index)
    local box = window.find(player, "curve_kind")
    if box then
        box.items = kind_items(curve)
        box.selected_index = kind_index(curve)
    end
    local closed = window.find(player, "closed_loop")
    if closed then
        closed.toggled = curve_lib.loops(curve)
        closed.visible = curve_lib.is_spline(curve)
    end
    local reverse = window.find(player, "reverse_points")
    if reverse then reverse.toggled = curve_lib.is_reversed(curve) end
end

--- Show the selected drawing's name (none: the next one, not named yet).
--- @param player LuaPlayer
function lib.show_name(player)
    local label = window.find(player, "drawing_name")
    if not label then return end
    local d = state.drawing(player.index)
    label.caption = d.id and d.name or { "label.drawing-none" }
    label.style.font_color = d.id and { 1, 1, 1 } or { 0.55, 0.55, 0.55 }
end

--- Show the selected drawing's curve (another one was selected).
--- @param player LuaPlayer
function lib.refresh(player)
    lib.show_name(player)
    show_kind(player)
    local move = window.find(player, "move_curve")
    if move then move.toggled = state.ui(player.index).pointer_mode == "move" end
    lib.sync_tool(player)
    lib.refresh_points(player)
end

--- Freehand while the map setting doesn't allow the pencil: the curve goes to the
--- spline (with its own points; the drawing is kept for when it's allowed again).
--- @param curve Curve
--- @return boolean switched
local function keep_allowed(curve)
    if curve.kind ~= "freehand" or lib.pencil_allowed() then return false end
    curve.kind = "catmull_rom"
    return true
end

--- Points shown as chips before the list scrolls (narrow window): 4 rows of 4.
lib.CHIP_COLUMNS = 4
lib.CHIP_ROWS = 4

--- @param pane LuaGuiElement
--- @param player_index integer
local function fill_point_list(pane, player_index)
    pane.clear()
    local curve = state.curve(player_index)
    local list = curve_lib.active(curve)
    local ui = state.ui(player_index)
    local selected = ui.selected_point
    if #list == 0 then
        local none = pane.add { type = "label", name = "no_points", caption = { "label.no-points" } }
        none.style.single_line = false
        return
    end
    if ui.narrow then
        -- Chips: select a point for the pointer; the coordinates are in the wide window.
        local chips = pane.add { type = "table", name = "cp_table", column_count = lib.CHIP_COLUMNS, style = "bezierio_striped_chips" }
        chips.style.horizontally_stretchable = true
        for i in ipairs(list) do
            chips.add {
                type = "button",
                name = "cp_label_" .. i,
                caption = "P" .. i,
                tooltip = { "tooltip.select-point" },
                tags = { group = "curve", action = "select", idx = i },
                toggled = i == selected,
                style = "bezierio_point_chip",
            }
        end
        return
    end
    local cp_table = pane.add { type = "table", name = "cp_table", column_count = 4, style = "bezierio_striped_table" }
    cp_table.style.vertical_align = "center"
    cp_table.style.horizontally_stretchable = true
    for i, point in ipairs(list) do
        local select = cp_table.add {
            type = "button",
            name = "cp_label_" .. i,
            caption = "P" .. i,
            tooltip = { "tooltip.select-point" },
            tags = { group = "curve", action = "select", idx = i },
            toggled = i == selected,
            style = "tool_button",
        }
        select.style.width = 40
        select.style.height = 24
        select.style.padding = 0
        for _, axis in pairs({ "x", "y" }) do
            local box = cp_table.add {
                type = "textfield",
                name = "cp_" .. axis .. "_" .. i,
                tags = { group = "curve", action = "update_cp", idx = i, axis = axis },
                text = tostring(point[axis]),
                numeric = true,
                allow_decimal = true,
                allow_negative = true,
            }
            box.style.minimal_width = 60
            box.style.maximal_width = 1000
            box.style.horizontally_stretchable = true
        end
        local delete = cp_table.add {
            type = "sprite-button",
            name = "cp_delete_" .. i,
            sprite = "utility/close",
            tooltip = { "tooltip.delete-point" },
            tags = { group = "curve", action = "delete", idx = i },
            style = "tool_button",
        }
        delete.style.size = 24
    end
end

--- The active kind's tab: one of its definitions (curve/tabs.lua), "points" for
--- the spline.
--- @param curve Curve
--- @return string
local function chosen_tab(curve)
    local def = tabs.active(curve)
    return def and def.name or "points"
end

--- A number for a box: at most `decimals` decimals, no trailing zeros.
--- @param x number
--- @param decimals integer
--- @return string
local function number_text(x, decimals)
    local text = string.format("%." .. decimals .. "f", x)
    if decimals > 0 then text = text:gsub("0+$", ""):gsub("%.$", "") end
    if text == "-0" then text = "0" end
    return text
end

--- Decimals a box shows.
local function decimals(param)
    return param.step < 1 and 2 or 1
end

--- A two-column table: labels, and a row of controls stretching to the edge.
--- @param parent LuaGuiElement
--- @param name string
--- @return LuaGuiElement
local function add_grid(parent, name)
    local grid = parent.add { type = "table", name = name, column_count = 2 }
    grid.style.vertical_align = "center"
    grid.style.horizontal_spacing = 8
    grid.style.horizontally_stretchable = true
    return grid
end

--- The narrow window's widths (its section content is about 184 px): a label
--- wraps at NARROW_LABEL (one word like "Eccentricity" fits), so that a label, a
--- step button and a slider and its box (or two point boxes) fit.
local NARROW_LABEL = 74
local NARROW_HINT = 176

--- A label and its row of controls.
--- @return LuaGuiElement row
local function add_row(grid, caption, tooltip, narrow)
    local label = grid.add { type = "label", caption = caption, tooltip = tooltip }
    if narrow then
        label.style.single_line = false
        label.style.maximal_width = NARROW_LABEL
    end
    local row = grid.add { type = "flow", direction = "horizontal" }
    row.style.horizontally_stretchable = true
    row.style.vertical_align = "center"
    return row
end

--- A slider and its number box: <prefix>_slider, <prefix>_value. A value not set
--- yet: the box empty (it can be typed in), the slider off.
local function add_slider(row, prefix, param, value, tags, narrow)
    local slider = row.add {
        type = "slider",
        name = prefix .. "_slider",
        tags = tags,
        minimum_value = math.min(param.min, value or param.min),
        maximum_value = math.max(param.max, value or param.min),
        value = value or param.min,
        value_step = param.step,
        discrete_values = true,
        enabled = value ~= nil,
    }
    slider.style.minimal_width = narrow and 28 or 40
    slider.style.horizontally_stretchable = true
    local box = row.add {
        type = "textfield",
        name = prefix .. "_value",
        tags = tags,
        text = value and number_text(value, decimals(param)) or "",
        numeric = true,
        allow_decimal = true,
        allow_negative = param.lo < 0,
    }
    box.style.width = narrow and 40 or 70
end

--- Show a slider's value (a slider being dragged is left alone).
local function show_slider(player, prefix, param, value, source)
    local slider = window.find(player, prefix .. "_slider")
    if slider and slider ~= source then
        local min, max = slider.get_slider_minimum(), slider.get_slider_maximum()
        if value > max or value < min then slider.set_slider_minimum_maximum(math.min(min, value), math.max(max, value)) end
        slider.slider_value = value
    end
    local box = window.find(player, prefix .. "_value")
    if box then box.text = number_text(value, decimals(param)) end
end

--- The active kind's options (definitions.OPTIONS), under every tab. Names:
--- option_<name> (checkbox, drop-down), option_<name>_slider / _value.
--- @param parent LuaGuiElement
--- @param player_index integer
local function add_options(parent, player_index)
    local curve = state.curve(player_index)
    local list = {}
    for _, option in ipairs(definitions.OPTIONS[curve.kind] or {}) do
        if not option.header then list[#list + 1] = option end
    end
    if not list[1] then return end
    local values = curve_lib.options(curve)
    local narrow = state.ui(player_index).narrow
    local grid = add_grid(parent, "option_table")
    grid.style.top_margin = 4
    for _, option in ipairs(list) do
        local tags = { group = "curve", action = "set_option", option = option.name }
        local caption, tooltip = { "bezierio-option." .. option.name }, tooltip_of("bezierio-option-description", option.name)
        local value = values[option.name]
        if option.widget == "checkbox" then
            -- (its caption beside it, in the controls' column: fits the narrow window)
            grid.add { type = "empty-widget" }
            grid.add { type = "checkbox", name = "option_" .. option.name, state = value, caption = caption, tooltip = tooltip, tags = tags }
        elseif option.widget == "slider" then
            add_slider(add_row(grid, caption, tooltip, narrow), "option_" .. option.name, option, value, tags, narrow)
        else
            local row = add_row(grid, caption, tooltip, narrow)
            local items, index = {}, 1
            for i, choice in ipairs(option.choices) do
                items[i] = { "bezierio-option-choice." .. choice }
                if choice == value then index = i end
            end
            row.add { type = "drop-down", name = "option_" .. option.name, items = items, selected_index = index, tags = tags }
        end
    end
end

--- What a definition's tab asks for: its next step, or why its values make no
--- shape (nil: there is a shape).
--- @param def table
--- @param curve Curve
--- @return LocalisedString|nil
local function hint(def, curve)
    local next_step = tabs.next_step(curve)
    if next_step then return { "bezierio-step." .. def.name .. "-" .. def.steps[next_step].name } end
    local _, reason = tabs.status(curve)
    return reason and { "bezierio-no-shape." .. reason } or nil
end

--- Whether a step can be picked for the pointer: the point it's measured from is set.
--- @param step table
--- @param v table
--- @return boolean
local function ready(step, v)
    return not step.ref or v[step.ref] ~= nil
end

--- A definition's tab: what it asks for, then a row per value, each step's first
--- row starting with its button (step_select_<i>: picks it for the pointer).
--- Values not set yet are empty. Names: param_<name>_x / _y (points),
--- param_<name>_slider / _value, definition_hint.
--- @param parent LuaGuiElement
--- @param player_index integer
--- @param def table
local function fill_definition(parent, player_index, def)
    local curve = state.curve(player_index)
    local v = tabs.values(curve)
    local ui = state.ui(player_index)
    local caption = hint(def, curve)
    local label = parent.add { type = "label", name = "definition_hint", caption = caption or "", visible = caption ~= nil }
    label.style.single_line = false
    -- (a set width: else the tab is sized for one line, and a wrapped hint pushes its last row out)
    if ui.narrow then label.style.maximal_width = NARROW_HINT end
    local picked = ui.selected_point or tabs.next_step(curve)
    local first = {}
    for i, step in ipairs(def.steps) do first[step.sets[1]] = i end
    local grid = add_grid(parent, "param_table")
    for _, param in ipairs(def.params) do
        local row = add_row(grid, { "bezierio-param." .. param.name }, tooltip_of("bezierio-param-description", param.name), ui.narrow)
        local i = first[param.name]
        if i then
            local step = def.steps[i]
            local button = row.add {
                type = "button",
                name = "step_select_" .. i,
                caption = { "bezierio-param-short." .. step.name },
                tooltip = { "", { "bezierio-step." .. def.name .. "-" .. step.name }, "\n", { "tooltip.select-point" } },
                tags = { group = "curve", action = "select", idx = i },
                toggled = picked == i,
                enabled = ready(step, v),
                style = "tool_button",
            }
            button.style.width = ui.narrow and 24 or 32
            button.style.height = 24
            button.style.padding = 0
        end
        local tags = { group = "curve", action = "set_param", param = param.name }
        if param.widget == "point" then
            local at = v[param.name]
            for _, axis in ipairs({ "x", "y" }) do
                local box = row.add {
                    type = "textfield",
                    name = "param_" .. param.name .. "_" .. axis,
                    tags = { group = "curve", action = "set_param", param = param.name, axis = axis },
                    text = at and number_text(at[axis], 2) or "",
                    numeric = true,
                    allow_decimal = true,
                    allow_negative = true,
                }
                box.style.minimal_width = ui.narrow and 34 or 40
                box.style.maximal_width = 1000
                box.style.horizontally_stretchable = true
            end
        else
            add_slider(row, "param_" .. param.name, param, v[param.name], tags, ui.narrow)
        end
    end
end

--- Show the tab's values while a slider is dragged (rebuilding would take the
--- slider away): the other values, the hint and the buttons, in place.
--- @param player LuaPlayer
--- @param source LuaGuiElement  # the slider being dragged
local function sync_definition(player, source)
    local curve = state.curve(player.index)
    local def = tabs.active(curve)
    if not def then return end
    local v = tabs.values(curve)
    for _, param in ipairs(def.params) do
        local value = v[param.name]
        if param.widget == "point" then
            for _, axis in ipairs({ "x", "y" }) do
                local box = window.find(player, "param_" .. param.name .. "_" .. axis)
                if box then box.text = value and number_text(value[axis], 2) or "" end
            end
        elseif value ~= nil then
            show_slider(player, "param_" .. param.name, param, value, source)
        end
    end
    local caption = hint(def, curve)
    local label = window.find(player, "definition_hint")
    if label then
        label.caption = caption or ""
        label.visible = caption ~= nil
    end
    -- (an option the values set: the arc's direction from its bulge)
    local options = curve_lib.options(curve)
    for _, option in ipairs(definitions.OPTIONS[curve.kind] or {}) do
        local box = option.widget == "checkbox" and window.find(player, "option_" .. option.name)
        if box then box.state = options[option.name] end
    end
end

--- The chosen tab's contents (the other tabs are left empty).
--- @param area LuaGuiElement  # definition_area
--- @param player_index integer
local function fill_tab(area, player_index)
    local curve = state.curve(player_index)
    local chosen = chosen_tab(curve)
    local tabs = area.definition_tabs
    local parent = area
    if tabs then
        for i, name in ipairs(definitions.tabs(curve.kind)) do
            local content = tabs["definition_" .. name]
            content.clear()
            if name == chosen then
                tabs.selected_tab_index = i
                parent = content
            end
        end
    else
        area.clear()
    end
    local def = definitions.get(curve.kind, chosen)
    if def then
        fill_definition(parent, player_index, def)
    else
        -- The list in its own sunken pane.
        local narrow = state.ui(player_index).narrow
        local sunken = parent.add { type = "frame", name = "points_frame", direction = "vertical", style = "inside_deep_frame" }
        sunken.style.horizontally_stretchable = true
        sunken.style.top_margin = tabs and 0 or 8
        local pane = sunken.add {
            type = "scroll-pane",
            name = "points_pane",
            horizontal_scroll_policy = "never",
            vertical_scroll_policy = "auto",
        }
        -- (narrow: about four rows of chips)
        pane.style.maximal_height = narrow and (lib.CHIP_ROWS * 28) or 300
        pane.style.horizontally_stretchable = true
        fill_point_list(pane, player_index)
    end
    add_options(parent, player_index)
    local player = game.get_player(player_index)
    local ui = state.ui(player_index)
    if player and ui.editing then window.lock_main(player, ui) end
end

--- The active kind's tabs (none for a kind without other definitions), and the
--- chosen one's contents.
--- @param area LuaGuiElement  # definition_area
--- @param player_index integer
local function fill_area(area, player_index)
    local kind = state.curve(player_index).kind
    local tabs = area.definition_tabs
    if tabs and tabs.tags.kind == kind then return fill_tab(area, player_index) end
    area.clear()
    local names = definitions.tabs(kind)
    if #names > 1 then
        tabs = area.add { type = "tabbed-pane", name = "definition_tabs", tags = { group = "curve", action = "definition", kind = kind } }
        tabs.style.top_margin = 8
        tabs.style.horizontally_stretchable = true
        local narrow = state.ui(player_index).narrow
        for _, name in ipairs(names) do
            local tab = tabs.add { type = "tab", name = "definition_tab_" .. name, caption = { "bezierio-definition." .. name } }
            if narrow then
                -- (four tabs fit the narrow window)
                tab.style.minimal_width = 0
                tab.style.left_padding = 3
                tab.style.right_padding = 3
            end
            local content = tabs.add { type = "flow", name = "definition_" .. name, direction = "vertical" }
            tabs.add_tab(tab, content)
        end
    end
    fill_tab(area, player_index)
end

--- @param parent LuaGuiElement
--- @param player LuaPlayer
--- @return LuaGuiElement frame  # header "curve_header", then the point list
function lib.add(parent, player)
    local curve = state.curve(player.index)
    local narrow = state.ui(player.index).narrow
    local frame = parent.add { type = "frame", name = "curve_frame", direction = "vertical", style = "inside_shallow_frame_with_padding" }
    frame.style.horizontally_stretchable = true

    local title = frame.add { type = "flow", name = "curve_title", direction = "horizontal" }
    title.style.vertical_align = "center"
    title.style.horizontally_stretchable = true
    title.style.bottom_margin = narrow and 0 or 4
    title.style.horizontal_spacing = 8
    title.add { type = "label", caption = { "label.section-curve" }, style = "caption_label" }
    local name = title.add { type = "label", name = "drawing_name", tooltip = { "tooltip.drawing-selected" } }
    name.style.horizontally_stretchable = true
    name.style.horizontally_squashable = true
    if not narrow then
        title.add {
            type = "sprite-button",
            name = "drawing_manager_button",
            sprite = "utility/list_view",
            tooltip = { "tooltip.drawing-manager" },
            tags = { group = "drawing", action = "toggle_manager" },
            auto_toggle = true,
            toggled = drawing_manager.get(player) ~= nil,
            style = "tool_button",
        }
    end

    -- Tools: one row, or two in the narrow window (curve export / import only wide).
    local header = frame.add { type = "flow", name = "curve_header", direction = "horizontal" }
    header.style.vertical_align = "center"
    header.style.horizontal_spacing = 8
    local second = header
    if narrow then
        second = frame.add { type = "flow", name = "curve_tools", direction = "horizontal" }
        second.style.horizontal_spacing = 8
        second.style.top_margin = 4
    end
    header.add {
        type = "sprite-button",
        name = "pointer_button",
        sprite = "item/" .. tool(player),
        tooltip = { "tooltip.pointer-button" },
        tags = { group = "curve", action = "pointer" },
        auto_toggle = true,
        toggled = lib.holds_pointer(player),
        style = "tool_button",
    }
    local kind_box = header.add {
        type = "drop-down",
        name = "curve_kind",
        items = kind_items(curve),
        selected_index = kind_index(curve),
        tags = { group = "curve", action = "kind" },
    }
    -- (narrow: the closed loop toggle goes on the second row, so names like "Circular arc" fit)
    kind_box.style.width = narrow and 144 or 110
    second.add {
        type = "sprite-button",
        name = "closed_loop",
        sprite = "utility/refresh",
        tooltip = { "tooltip.closed-loop" },
        auto_toggle = true,
        toggled = curve_lib.loops(curve),
        visible = curve_lib.is_spline(curve),
        tags = { group = "curve", action = "closed" },
        style = "tool_button",
    }
    second.add {
        type = "sprite-button",
        name = "reverse_points",
        tags = { group = "curve", action = "reverse" },
        tooltip = { "tooltip.reverse-points" },
        sprite = "bezierio-reverse",
        toggled = curve_lib.is_reversed(curve),
        style = "tool_button",
    }
    second.add {
        type = "sprite-button",
        name = "move_curve",
        tags = { group = "curve", action = "move_mode" },
        tooltip = { "tooltip.move-curve" },
        sprite = "utility/move_tag",
        auto_toggle = true,
        toggled = state.ui(player.index).pointer_mode == "move",
        style = "tool_button",
    }
    second.add {
        type = "sprite-button",
        name = "control_points_clear",
        tags = { group = "curve", action = "clear" },
        tooltip = { "tooltip.clear-all" },
        sprite = "utility/trash",
        style = "tool_button",
    }
    if not narrow then
        for _, io in ipairs({ "export", "import" }) do
            header.add {
                type = "sprite-button",
                name = "curve_" .. io,
                tags = { group = "curve", action = "toggle_" .. io },
                tooltip = { "tooltip.curve-" .. io },
                sprite = "utility/" .. io,
                auto_toggle = true,
                style = "tool_button",
            }
        end
    end

    -- The points (and the kind's other definitions, as tabs).
    local area = frame.add { type = "flow", name = "definition_area", direction = "vertical" }
    area.style.horizontally_stretchable = true
    fill_area(area, player.index)
    lib.show_name(player)
    return frame
end

--- The curve's string to copy, in the import / export window (or close it).
--- @param e EventData.on_gui_click
lib["toggle_export"] = function(e)
    local player = game.get_player(e.player_index)
    if player then string_window.toggle(player, "curve", "export") end
end

--- A box to paste a curve string into, in the import / export window.
--- @param e EventData.on_gui_click
lib["toggle_import"] = function(e)
    local player = game.get_player(e.player_index)
    if player then string_window.toggle(player, "curve", "import") end
end

--- Load a curve from an export string (encoded, or plain JSON): the string's
--- kind gets its points and becomes the active one; the other kinds keep theirs.
--- @param player LuaPlayer
--- @param text string
--- @return boolean ok  # (otherwise the player was told why)
function lib.load(player, text)
    local controller = state.get(player.index)
    local curve = state.curve(player.index)
    local ok, err = curve_lib.apply_data(curve, export_string.decode(text))
    if not ok then
        player.print({ "bezierio-message.curve-" .. (err or "not-a-curve") })
        return false
    end
    keep_allowed(curve)
    controller.ui.selected_point = nil
    string_window.close_window(player)
    show_kind(player)
    lib.place_widgets(player)
    state.request_point_redraw(player.index)
    lib.points_changed(player)
    return true
end

--- The pasted curve.
--- @param e EventData.on_gui_click
lib["import"] = function(e)
    local player = game.get_player(e.player_index)
    local box = player and window.find(player, "curve_import_text")
    if not (player and box) then return end
    lib.load(player, box.text)
end

--- Rebuild the point list, or the chosen definition's controls (after points were
--- added, moved or removed, or the kind changed).
--- @param player LuaPlayer
function lib.refresh_points(player)
    local area = window.find(player, "definition_area")
    if area then fill_area(area, player.index) end
end

--- Keep the pointer button in sync with the cursor.
--- @param player LuaPlayer
function lib.sync_pointer_button(player)
    local button = window.find(player, "pointer_button")
    if button then button.toggled = lib.holds_pointer(player) end
end

--- The curve changed: plan again. A new drawing, joined to the tree by its first
--- point, is shown in the window and the drawing manager.
--- @param player LuaPlayer
local function changed(player)
    if not state.changed(player.index) then return end
    lib.show_name(player)
    drawing_manager.refresh(player)
    drawing_manager.sync(player)
end

--- The curve changed: plan again and show the new point list.
--- @param player LuaPlayer
function lib.points_changed(player)
    lib.sync_tool(player) -- (the kind may have changed: a pick, an import)
    changed(player)
    lib.refresh_points(player)
end

--- A tab of the curve section: one of the shape's definitions, kept for each
--- kind with the curve. With the player's carry_shape setting, a tab switched to
--- while there is a shape is filled from it.
--- @param e EventData.on_gui_selected_tab_changed
lib["definition"] = function(e)
    local player = game.get_player(e.player_index)
    local curve = state.curve(e.player_index)
    local name = definitions.tabs(curve.kind)[e.element.selected_tab_index]
    if not (player and name) or e.element.tags.kind ~= curve.kind or name == chosen_tab(curve) then return end
    tabs.switch(curve, name, state.setting(e.player_index, "carry_shape") == true)
    -- (another tab, other control points)
    state.ui(e.player_index).selected_point = nil
    state.request_point_redraw(e.player_index)
    lib.points_changed(player)
end

--- The step a param is set by (nil: a setting).
--- @param def table
--- @param name string
--- @return integer|nil
local function step_of(def, name)
    for i, step in ipairs(def.steps) do
        for _, n in ipairs(step.sets) do
            if n == name then return i end
        end
    end
    return nil
end

--- A definition's slider or number box. An emptied box unsets its step; a point
--- box typed before the point is set takes the other coordinate from where the
--- player stands.
--- @param e EventData.on_gui_value_changed|EventData.on_gui_confirmed
lib["set_param"] = function(e)
    local player = game.get_player(e.player_index)
    local curve = state.curve(e.player_index)
    local def = tabs.active(curve)
    if not (player and def) then return end
    local element = e.element
    local name = element.tags.param --[[@as string]]
    local axis = element.tags.axis --[[@as string|nil]]
    local slider = element.type == "slider" and element or nil
    if slider then
        tabs.set(curve, name, slider.slider_value)
    elseif element.text == "" then
        local i = step_of(def, name)
        if i then tabs.unset(curve, i) end
    elseif axis then
        local at = tabs.values(curve)[name] or player.position
        local p = { x = at.x, y = at.y }
        p[axis] = tonumber(element.text)
        tabs.set(curve, name, p)
    else
        tabs.set(curve, name, tonumber(element.text))
    end
    state.request_point_redraw(e.player_index)
    changed(player)
    if slider then
        sync_definition(player, slider)
    else
        -- (a box shows what was taken; values set or unset change the rows)
        lib.refresh_points(player)
    end
end

--- @param e EventData.on_gui_click
lib["pointer"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local cursor = player.cursor_stack
    if e.element.toggled then
        -- Put away what's in hand first (never overwrite it); no room: no pointer.
        if cursor and (lib.holds_pointer(player) or player.clear_cursor()) then
            cursor.set_stack { name = tool(player), count = 1 }
        else
            e.element.toggled = false
        end
    elseif cursor and lib.holds_pointer(player) then
        cursor.clear()
    end
end

--- The spline's closed flag, or freehand's (its closed option).
--- @param e EventData.on_gui_click
lib["closed"] = function(e)
    local curve = state.curve(e.player_index)
    if curve.kind == "freehand" then
        curve_lib.set_option(curve, "closed", e.element.toggled)
    else
        curve.closed = e.element.toggled
    end
    state.changed(e.player_index)
end

--- @param e EventData.on_gui_click
lib["clear"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    curve_lib.clear(state.curve(e.player_index))
    state.ui(e.player_index).selected_point = nil
    lib.points_changed(player)
end

--- Reverse the direction of travel. The points (and the selection) stay as they are.
--- @param e EventData.on_gui_click
lib["reverse"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local curve = state.curve(e.player_index)
    curve_lib.reverse(curve)
    e.element.toggled = curve_lib.is_reversed(curve)
    lib.points_changed(player)
end

--- Switch between the spline and the shapes; each keeps its own points.
--- @param e EventData.on_gui_selection_state_changed
lib["kind"] = function(e)
    local player = game.get_player(e.player_index)
    local kind = curve_lib.KINDS[e.element.selected_index]
    if not (player and kind) then return end
    local curve = state.curve(e.player_index)
    if curve.kind == kind then return end
    curve.kind = kind
    state.ui(e.player_index).selected_point = nil
    show_kind(player)
    lib.place_widgets(player)
    state.request_point_redraw(e.player_index)
    lib.points_changed(player)
    drawing_manager.refresh(player) -- (its row says the kind)
end

--- The map setting allowing the pencil changed: Freehand leaves (the curve goes to
--- the spline) or comes back to the drop-down, and the tool in hand follows.
--- @param player LuaPlayer
function lib.sync_pencil(player)
    if keep_allowed(state.curve(player.index)) then
        state.ui(player.index).selected_point = nil
        state.request_point_redraw(player.index)
        lib.points_changed(player)
    end
    show_kind(player)
    lib.sync_tool(player)
end

--- One of the active kind's options (definitions.OPTIONS): the shape changes with it.
--- @param e EventData.on_gui_value_changed|EventData.on_gui_confirmed|EventData.on_gui_checked_state_changed|EventData.on_gui_selection_state_changed
lib["set_option"] = function(e)
    local player = game.get_player(e.player_index)
    local name = e.element.tags.option --[[@as string]]
    local option
    for _, o in ipairs(definitions.OPTIONS[state.curve(e.player_index).kind] or {}) do
        if o.name == name then option = o end
    end
    if not (player and option) then return end
    local element, value = e.element, nil
    if element.type == "slider" then
        value = element.slider_value
    elseif element.type == "textfield" then
        value = tonumber(element.text)
    elseif element.type == "checkbox" then
        value = element.state
    else
        value = option.choices[element.selected_index]
    end
    local curve = state.curve(e.player_index)
    if value ~= nil and curve_lib.set_option(curve, name, value) then state.changed(e.player_index) end
    if option.widget == "slider" then
        -- (a slider being dragged is left alone; nothing else shows it)
        show_slider(player, "option_" .. name, option, curve_lib.options(curve)[name], element.type == "slider" and element or nil)
    else
        -- (the shape changed: the tab's values with it)
        lib.refresh_points(player)
    end
end

--- Move mode: the next clicks with the pointer move the curve's centre there.
--- Takes the pointer if the hand is empty.
--- @param e EventData.on_gui_click
lib["move_mode"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    lib.set_move_mode(player, e.element.toggled)
    if e.element.toggled then lib.take_pointer(player) end
end

--- @param player LuaPlayer
--- @param on boolean
function lib.set_move_mode(player, on)
    state.ui(player.index).pointer_mode = on and "move" or nil
    local button = window.find(player, "move_curve")
    if button then button.toggled = on end
    state.request_point_redraw(player.index)
end

--- Put the pointer in the cursor if the hand is empty.
--- @param player LuaPlayer
function lib.take_pointer(player)
    local cursor = player.cursor_stack
    if cursor and not cursor.valid_for_read and player.clear_cursor() then
        cursor.set_stack { name = tool(player), count = 1 }
        lib.sync_pointer_button(player)
    end
end

--- Select a point (nil deselects): the pointer then moves it. In a definition's
--- tab, a step: the pointer then sets it (one measured from a point not set yet
--- can't be picked). Only the point markers are redrawn.
--- @param player LuaPlayer
--- @param idx integer|nil
function lib.select_point(player, idx)
    local ui = state.ui(player.index)
    local curve = state.curve(player.index)
    local def = tabs.active(curve)
    local count
    if def then
        local step = idx and def.steps[idx]
        if idx and not (step and ready(step, tabs.values(curve))) then idx = nil end
        count = #def.steps
    else
        if idx and not curve_lib.active(curve)[idx] then idx = nil end
        count = #curve_lib.active(curve)
    end
    ui.selected_point = idx
    state.request_point_redraw(player.index)
    -- (the point list's buttons, or the steps': with none picked, the next step's)
    local prefix = def and "step_select_" or "cp_label_"
    local shown = idx or (def and tabs.next_step(curve))
    for i = 1, count do
        local button = window.find(player, prefix .. i)
        if button then button.toggled = i == shown end
    end
    local pane = window.find(player, "cp_table")
    local button = idx and window.find(player, "cp_label_" .. idx)
    if pane and button then pane.parent.scroll_to_element(button) end
end

--- A point button in the list: select it (and take the pointer if the hand is
--- empty), or deselect it if it is already selected.
--- @param e EventData.on_gui_click
lib["select"] = function(e)
    local player = game.get_player(e.player_index)
    local idx = tonumber(e.element.tags.idx)
    if not player or not idx then return end
    if state.ui(e.player_index).selected_point == idx then
        lib.select_point(player, nil)
        return
    end
    lib.select_point(player, idx)
    lib.take_pointer(player)
end

--- @param e EventData.on_gui_click
lib["delete"] = function(e)
    local player = game.get_player(e.player_index)
    local idx = tonumber(e.element.tags.idx)
    if not player or not idx then return end
    lib.remove_point(player, idx)
end

--- Remove a point, keeping the selected point selected.
--- @param player LuaPlayer
--- @param idx integer
function lib.remove_point(player, idx)
    local ui = state.ui(player.index)
    curve_lib.remove(state.curve(player.index), idx)
    if ui.selected_point == idx then
        ui.selected_point = nil
    elseif ui.selected_point and ui.selected_point > idx then
        ui.selected_point = ui.selected_point - 1
    end
    lib.points_changed(player)
end

--- @param e EventData.on_gui_confirmed
lib["update_cp"] = function(e)
    local player = game.get_player(e.player_index)
    local element = e.element
    local axis = element.tags.axis --[[@as string]]
    local idx = tonumber(element.tags.idx)
    if not player or not (axis == "x" or axis == "y") or not idx then return end

    local curve = state.curve(e.player_index)
    local list = curve_lib.active(curve)
    local old = list[idx]
    if not old then return end
    local value = tonumber(element.text)
    if not value then
        element.text = tostring(old[axis])
        return
    end
    local point = { x = old.x, y = old.y }
    point[axis] = value
    curve_lib.set_point(curve, idx, point)
    element.text = tostring(list[idx][axis])
    state.changed(e.player_index)
end

return lib
