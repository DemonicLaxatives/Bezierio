--- The curve panel (group = "curve"): pointer button, curve kind (spline or one of
--- the shapes), closed-loop toggle, reverse, move, clear, and the list of the
--- active kind's points.
local curve_lib = require("scripts.curve.curve")
local shapes = require("scripts.curve.shapes")
local definitions = require("scripts.curve.definitions")
local state = require("scripts.state")
local window = require("scripts.gui.window")
local string_window = require("scripts.gui.string_window")
local export_string = require("scripts.export_string")

local lib = {}

lib.POINTER = "bezierio-pointer"

--- @param player LuaPlayer
--- @return boolean
function lib.holds_pointer(player)
    local cursor = player.cursor_stack
    return cursor ~= nil and cursor.valid_for_read and cursor.name == lib.POINTER
end

--- A point's short name in the list and on the map: P1, P2, ... for a spline;
--- C, R, ... for a shape's handles.
--- @param curve Curve
--- @param i integer
--- @return string|LocalisedString caption, LocalisedString tooltip
function lib.point_name(curve, i)
    local names = shapes.HANDLES[curve.kind]
    if not names then return "P" .. i, { "tooltip.select-point" } end
    local name = names[i] or "?"
    return { "bezierio-handle-short." .. name }, { "", { "bezierio-handle." .. name }, "\n", { "tooltip.select-point" } }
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
    local names = shapes.HANDLES[curve.kind]
    if names and #list < #names then
        -- What to click next (an optional handle: may be)
        local key = #list < curve_lib.required(curve) and "label.next-handle" or "label.next-handle-optional"
        local next_label = pane.add { type = "label", name = "no_points", caption = { key, { "bezierio-handle." .. names[#list + 1] } } }
        next_label.style.single_line = false
    elseif #list == 0 then
        local none = pane.add { type = "label", name = "no_points", caption = { "label.no-points" } }
        none.style.single_line = false
    end
    if #list == 0 then return end
    if ui.narrow then
        -- Chips: select a point for the pointer; the coordinates are in the wide window.
        local chips = pane.add { type = "table", name = "cp_table", column_count = lib.CHIP_COLUMNS, style = "bezierio_striped_chips" }
        chips.style.horizontally_stretchable = true
        for i in ipairs(list) do
            local caption, tooltip = lib.point_name(curve, i)
            chips.add {
                type = "button",
                name = "cp_label_" .. i,
                caption = caption,
                tooltip = tooltip,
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
        local caption, tooltip = lib.point_name(curve, i)
        local select = cp_table.add {
            type = "button",
            name = "cp_label_" .. i,
            caption = caption,
            tooltip = tooltip,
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
    -- What the handles make (some handles are only partly used; the drawing
    -- shows how).
    local shape = curve_lib.shape(curve)
    if shape then
        local function f(x) return string.format("%.1f", x) end
        local caption
        if curve.kind == "ellipse" then
            caption = { "label.shape-info-ellipse", f(shape.a), f(shape.b) }
        elseif curve.kind == "arc" then
            caption = { "label.shape-info-arc", f(shape.a), string.format("%.0f", math.deg(shape.span)) }
        elseif curve.kind == "rectangle" then
            caption = { "label.shape-info-rectangle", f(shape.width), f(shape.height), f(shape.rounding) }
        elseif curve.kind == "polygon" then
            caption = { "label.shape-info-polygon", tostring(shape.sides), f(shape.radius), f(shape.rounding) }
        elseif curve.kind == "spiral" then
            caption = { "label.shape-info-spiral", f(shape.total / (2 * math.pi)), f(shape.pitch) }
        elseif curve.kind == "wave" then
            caption = { "label.shape-info-wave", f(shape.wavelength), f(math.abs(shape.amplitude)) }
        else
            caption = { "label.shape-info-circle", f(shape.a) }
        end
        local info = pane.add { type = "label", name = "shape_info", caption = caption }
        info.style.single_line = false
    end
end

--- The tab chosen for a kind: "points" or one of its definitions.
--- @param ui InterfaceState
--- @param kind string
--- @return string
local function chosen_tab(ui, kind)
    local name = ui.definitions and ui.definitions[kind]
    return definitions.get(kind, name) and name or "points"
end

--- The active kind's definition (nil: the points tab).
--- @param player_index integer
--- @return table|nil
local function chosen_definition(player_index)
    return definitions.chosen(state.curve(player_index).kind, state.ui(player_index).definitions)
end
lib.chosen_definition = chosen_definition

--- The points the pointer edits: the handles in the Points tab, a definition's
--- point params in its tab (definitions.edit_points; `at` nil: not there now).
--- @param player_index integer
--- @return {param: table|nil, at: Vector|nil}[]
function lib.edit_points(player_index)
    local curve = state.curve(player_index)
    local list = curve_lib.active(curve)
    local def = chosen_definition(player_index)
    if def then return definitions.edit_points(def, list, curve_lib.options(curve)) end
    local out = {}
    for i, p in ipairs(list) do out[i] = { at = p } end
    return out
end

--- The edit point nearest `position`, if within `radius`.
--- @param player_index integer
--- @param position Vector
--- @param radius number
--- @return integer|nil
function lib.point_near(player_index, position, radius)
    local best, best_d = nil, radius
    for i, p in ipairs(lib.edit_points(player_index)) do
        local d = p.at and math.sqrt((p.at.x - position.x) ^ 2 + (p.at.y - position.y) ^ 2)
        if d and d <= best_d then best, best_d = i, d end
    end
    return best
end

--- Apply options a definition changed with its handles (the arc's bulge: its
--- direction), and show them.
--- @param player LuaPlayer
--- @param options table|nil
local function apply_options(player, options)
    if not options then return end
    local curve = state.curve(player.index)
    for name, value in pairs(options) do curve_lib.set_option(curve, name, value) end
    local values = curve_lib.options(curve)
    for _, option in ipairs(definitions.OPTIONS[curve.kind] or {}) do
        local element = window.find(player, "option_" .. option.name)
        if element and option.widget == "checkbox" then element.state = values[option.name] end
    end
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

--- A label and its row of controls.
--- @return LuaGuiElement row
local function add_row(grid, caption, tooltip)
    grid.add { type = "label", caption = caption, tooltip = tooltip }
    local row = grid.add { type = "flow", direction = "horizontal" }
    row.style.horizontally_stretchable = true
    row.style.vertical_align = "center"
    return row
end

--- A slider and its number box: <prefix>_slider, <prefix>_value.
local function add_slider(row, prefix, param, value, tags, enabled, narrow)
    local slider = row.add {
        type = "slider",
        name = prefix .. "_slider",
        tags = tags,
        minimum_value = math.min(param.min, value),
        maximum_value = math.max(param.max, value),
        value = value,
        value_step = param.step,
        discrete_values = true,
        enabled = enabled,
    }
    slider.style.minimal_width = 40
    slider.style.horizontally_stretchable = true
    local box = row.add {
        type = "textfield",
        name = prefix .. "_value",
        tags = tags,
        text = number_text(value, decimals(param)),
        numeric = true,
        allow_decimal = true,
        allow_negative = param.lo < 0,
        enabled = enabled,
    }
    box.style.width = narrow and 44 or 70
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
    local list = definitions.OPTIONS[curve.kind]
    if not list then return end
    local values = curve_lib.options(curve)
    local grid = add_grid(parent, "option_table")
    grid.style.top_margin = 4
    for _, option in ipairs(list) do
        local tags = { group = "curve", action = "set_option", option = option.name }
        local caption, tooltip = { "bezierio-option." .. option.name }, { "bezierio-option-description." .. option.name }
        local value = values[option.name]
        if option.widget == "checkbox" then
            -- (its caption beside it, in the controls' column: fits the narrow window)
            grid.add { type = "empty-widget" }
            grid.add { type = "checkbox", name = "option_" .. option.name, state = value, caption = caption, tooltip = tooltip, tags = tags }
        elseif option.widget == "slider" then
            add_slider(add_row(grid, caption, tooltip), "option_" .. option.name, option, value, tags, true, state.ui(player_index).narrow)
        else
            local row = add_row(grid, caption, tooltip)
            local items, index = {}, 1
            for i, choice in ipairs(option.choices) do
                items[i] = { "bezierio-option-choice." .. choice }
                if choice == value then index = i end
            end
            row.add { type = "drop-down", name = "option_" .. option.name, items = items, selected_index = index, tags = tags }
        end
    end
end

--- Names of a point param's boxes: a handle's param_<x|y>_<handle>, a derived
--- point's param_<name>_<x|y>.
local function point_box(param, axis)
    if param.handle then return "param_" .. axis .. "_" .. param.handle end
    return "param_" .. param.name .. "_" .. axis
end

--- A definition's controls: a row per value, from the active kind's handles;
--- greyed out (showing the shape the tab would start from) while the handles
--- make no shape. Names: param_<name>_slider, param_<name>_value; points: point_box.
--- @param parent LuaGuiElement
--- @param player_index integer
--- @param def table
local function fill_definition(parent, player_index, def)
    local curve = state.curve(player_index)
    local list = curve_lib.active(curve)
    local o = curve_lib.options(curve)
    local valid = definitions.valid(def, list, o)
    local narrow = state.ui(player_index).narrow
    if not valid then
        -- (a handle missing: which; all there: they make no shape)
        local names, required = shapes.HANDLES[curve.kind], curve_lib.required(curve) --[[@as integer]]
        local caption = #list < required and { "label.next-handle", { "bezierio-handle." .. names[#list + 1] } } or { "label.no-shape" }
        local hint = parent.add { type = "label", name = "no_points", caption = caption }
        hint.style.single_line = false
    end
    local values = definitions.values(def, list, o)
    local grid = add_grid(parent, "param_table")
    local point_count = 0
    for _, param in ipairs(def.params) do
        local row = add_row(grid, { "bezierio-param." .. param.name }, { "bezierio-param-description." .. param.name })
        if param.widget == "point" then
            -- (a control point of the tab: its chip selects it for the pointer)
            point_count = point_count + 1
            local chip = row.add {
                type = "button",
                name = "param_select_" .. point_count,
                caption = { "bezierio-param-short." .. param.name },
                tooltip = { "", { "bezierio-param-description." .. param.name }, "\n", { "tooltip.select-point" } },
                tags = { group = "curve", action = "select", idx = point_count },
                toggled = state.ui(player_index).selected_point == point_count,
                style = "tool_button",
            }
            chip.style.width = 32
            chip.style.height = 24
            chip.style.padding = 0
            -- (a handle's own boxes are open while it is placed; a derived point's
            -- while there is a shape)
            local at = param.handle and list[param.handle] or (not param.handle and valid and values[param.name])
            for _, axis in ipairs({ "x", "y" }) do
                local box = row.add {
                    type = "textfield",
                    name = point_box(param, axis),
                    tags = param.handle and { group = "curve", action = "update_cp", idx = param.handle, axis = axis }
                        or { group = "curve", action = "set_param", param = param.name, axis = axis },
                    text = at and number_text(at[axis], 2) or "",
                    numeric = true,
                    allow_decimal = true,
                    allow_negative = true,
                    -- (a centre can be typed in to start the shape)
                    enabled = param.handle == 1 or at ~= nil,
                }
                box.style.minimal_width = 40
                box.style.maximal_width = 1000
                box.style.horizontally_stretchable = true
            end
        else
            local tags = { group = "curve", action = "set_param", param = param.name }
            add_slider(row, "param_" .. param.name, param, values[param.name], tags, valid, narrow)
        end
    end
end

--- Show the definition's values as the handles are now (a value changed),
--- leaving `source` (the slider being dragged) alone.
--- @param player LuaPlayer
--- @param source LuaGuiElement|nil
local function sync_definition(player, source)
    local def = chosen_definition(player.index)
    if not def then return end
    local curve = state.curve(player.index)
    local list = curve_lib.active(curve)
    local values = definitions.values(def, list, curve_lib.options(curve))
    for _, param in ipairs(def.params) do
        if param.widget == "point" then
            local at = param.handle and list[param.handle] or values[param.name]
            for _, axis in ipairs({ "x", "y" }) do
                local box = window.find(player, point_box(param, axis))
                if box and at then box.text = number_text(at[axis], 2) end
            end
        else
            show_slider(player, "param_" .. param.name, param, values[param.name], source)
        end
    end
end

--- The chosen tab's contents (the other tabs are left empty).
--- @param area LuaGuiElement  # definition_area
--- @param player_index integer
local function fill_tab(area, player_index)
    local curve = state.curve(player_index)
    local chosen = chosen_tab(state.ui(player_index), curve.kind)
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
    title.add { type = "label", caption = { "label.section-curve" }, style = "caption_label" }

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
        sprite = "item/" .. lib.POINTER,
        tooltip = { "tooltip.pointer-button" },
        tags = { group = "curve", action = "pointer" },
        auto_toggle = true,
        toggled = lib.holds_pointer(player),
        style = "tool_button",
    }
    local kinds, kind_index = {}, 1
    for i, kind in ipairs(curve_lib.KINDS) do
        kinds[i] = { "bezierio-curve-kind." .. kind }
        if kind == curve.kind then kind_index = i end
    end
    local kind_box = header.add {
        type = "drop-down",
        name = "curve_kind",
        items = kinds,
        selected_index = kind_index,
        tooltip = { "tooltip.curve-kind" },
        tags = { group = "curve", action = "kind" },
    }
    kind_box.style.width = narrow and 92 or 110
    header.add {
        type = "sprite-button",
        name = "closed_loop",
        sprite = "utility/refresh",
        tooltip = { "tooltip.closed-loop" },
        auto_toggle = true,
        toggled = curve.closed == true,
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
        tooltip = { "button.clear-all" },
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
    local curve = controller.curve
    local ok, err = curve_lib.apply_data(curve, export_string.decode(text))
    if not ok then
        player.print({ "bezierio-message.curve-" .. (err or "not-a-curve") })
        return false
    end
    controller.ui.selected_point = nil
    string_window.close_window(player)
    local kind = window.find(player, "curve_kind")
    if kind then
        for i, k in ipairs(curve_lib.KINDS) do if k == curve.kind then kind.selected_index = i end end
    end
    local closed = window.find(player, "closed_loop")
    if closed then
        closed.toggled = curve.closed == true
        closed.visible = curve_lib.is_spline(curve)
    end
    local reverse = window.find(player, "reverse_points")
    if reverse then reverse.toggled = curve_lib.is_reversed(curve) end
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

--- A shape started in a definition's tab (its first handle just placed) gets its
--- other handles from the tab's starting shape (definitions.START). Only then: a
--- shape missing a handle otherwise (one was deleted) stays without a shape.
--- @param player_index integer
function lib.started(player_index)
    local def = chosen_definition(player_index)
    local curve = state.curve(player_index)
    if not def or #curve_lib.active(curve) ~= 1 then return end
    curve_lib.set_points(curve, definitions.START[curve.kind](curve_lib.active(curve)[1], curve_lib.options(curve)))
end

--- The curve changed: plan again and show the new point list.
--- @param player LuaPlayer
function lib.points_changed(player)
    state.changed(player.index)
    lib.refresh_points(player)
end

--- A tab of the curve section: the points or another definition. Remembered for
--- each kind.
--- @param e EventData.on_gui_selected_tab_changed
lib["definition"] = function(e)
    local player = game.get_player(e.player_index)
    local curve = state.curve(e.player_index)
    local name = definitions.tabs(curve.kind)[e.element.selected_tab_index]
    if not (player and name) or e.element.tags.kind ~= curve.kind then return end
    local ui = state.ui(e.player_index)
    ui.definitions = ui.definitions or {}
    ui.definitions[curve.kind] = name ~= "points" and name or nil
    if next(ui.definitions) == nil then ui.definitions = nil end
    -- (another tab, other control points)
    ui.selected_point = nil
    state.request_point_redraw(e.player_index)
    lib.refresh_points(player)
end

--- A definition's slider or number box: solve for the handles.
--- @param e EventData.on_gui_value_changed|EventData.on_gui_confirmed
lib["set_param"] = function(e)
    local player = game.get_player(e.player_index)
    local def = chosen_definition(e.player_index)
    if not (player and def) then return end
    local element = e.element
    local curve = state.curve(e.player_index)
    local name = element.tags.param --[[@as string]]
    local list, o = curve_lib.active(curve), curve_lib.options(curve)
    --- @type number|Vector|nil
    local value = element.type == "slider" and element.slider_value or tonumber(element.text)
    local axis = element.tags.axis
    if value and axis and definitions.valid(def, list, o) then
        -- (a derived point: the other coordinate as it is)
        local at = definitions.values(def, list, o)[name]
        local p = { x = at.x, y = at.y }
        p[axis] = tonumber(element.text)
        value = p
    end
    local handles, options = nil, nil
    if value then handles, options = definitions.solve(def, list, o, name, value) end
    if handles then
        curve_lib.set_points(curve, handles)
        apply_options(player, options)
        state.changed(e.player_index)
    end
    -- (a box is set to what was taken; a dragged slider is left alone)
    sync_definition(player, element.type == "slider" and element or nil)
end

--- @param e EventData.on_gui_click
lib["pointer"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local cursor = player.cursor_stack
    if e.element.toggled then
        -- Put away what's in hand first (never overwrite it); no room: no pointer.
        if cursor and (lib.holds_pointer(player) or player.clear_cursor()) then
            cursor.set_stack { name = lib.POINTER, count = 1 }
        else
            e.element.toggled = false
        end
    elseif cursor and lib.holds_pointer(player) then
        cursor.clear()
    end
end

--- @param e EventData.on_gui_click
lib["closed"] = function(e)
    state.curve(e.player_index).closed = e.element.toggled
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
    local closed = window.find(player, "closed_loop")
    if closed then closed.visible = curve_lib.is_spline(curve) end
    local reverse = window.find(player, "reverse_points")
    if reverse then reverse.toggled = curve_lib.is_reversed(curve) end
    state.request_point_redraw(e.player_index)
    lib.points_changed(player)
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
        cursor.set_stack { name = lib.POINTER, count = 1 }
        lib.sync_pointer_button(player)
    end
end

--- Select a point (nil deselects): the pointer then moves it. Only the point
--- markers are redrawn.
--- @param player LuaPlayer
--- @param idx integer|nil
function lib.select_point(player, idx)
    local ui = state.ui(player.index)
    local points = lib.edit_points(player.index)
    if idx and not (points[idx] and points[idx].at) then idx = nil end
    ui.selected_point = idx
    state.request_point_redraw(player.index)
    -- (the point list's buttons, or a tab's chips)
    local prefix = chosen_definition(player.index) and "param_select_" or "cp_label_"
    for i in ipairs(points) do
        local button = window.find(player, prefix .. i)
        if button then button.toggled = i == idx end
    end
    local pane = window.find(player, "cp_table")
    local button = idx and window.find(player, "cp_label_" .. idx)
    if pane and button then pane.parent.scroll_to_element(button) end
end

--- Move a control point (lib.edit_points) to `position`: a handle (a shape's
--- centre moves it all), or a tab's derived point, the handles solved for it.
--- @param player LuaPlayer
--- @param idx integer
--- @param position Vector
function lib.move_point(player, idx, position)
    local curve = state.curve(player.index)
    local point = lib.edit_points(player.index)[idx]
    if not (point and point.at) then return end
    local def = chosen_definition(player.index)
    if not def or point.param.handle then
        curve_lib.set_point(curve, def and point.param.handle or idx, position)
    else
        local handles, options = definitions.solve(def, curve_lib.active(curve), curve_lib.options(curve), point.param.name, position)
        if not handles then return end
        curve_lib.set_points(curve, handles)
        apply_options(player, options)
    end
    lib.points_changed(player)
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
    if not old and idx == 1 and #list == 0 and tonumber(element.text) then
        -- (a definition's centre boxes before there is a centre: placed, the other
        -- coordinate where the player stands)
        local point = { x = player.position.x, y = player.position.y }
        point[axis] = tonumber(element.text)
        curve_lib.append(curve, point)
        lib.started(player.index)
        lib.points_changed(player)
        return
    end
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
    -- A shape's centre moves the other handles too.
    if idx == 1 and curve_lib.moves_whole(curve) then
        lib.points_changed(player)
    else
        state.changed(e.player_index)
    end
end

return lib
