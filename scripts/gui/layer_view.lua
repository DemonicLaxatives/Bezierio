--- The layer list (one compact row per layer) and the layer settings window,
--- whose controls come from the layer type (see scripts/layers/).
---
--- The settings window opens from a layer's item or its settings button, and for a
--- new layer. While it is open the main window is locked; edits apply as they are
--- made (the preview follows), OK keeps them, Cancel (or Esc) puts the layer back
--- as it was (a new layer goes away).
local registry = require("scripts.layers.registry")
local state = require("scripts.state")
local palette = require("scripts.palette")
local presets = require("scripts.presets")
local window = require("scripts.gui.window")
local row_grip = require("scripts.gui.row_grip")
local unlocks = require("scripts.unlocks")
local tooltip_of = require("scripts.gui.tooltip").of

local lib = {}

--- Locale keys use dashes where field names use underscores.
--- @param field_name string
local function locale_key(field_name)
    return (string.gsub(field_name, "_", "-"))
end

-- Detail pane -------------------------------------------------------------------

--- A captioned slider with a number box (or a word label) showing its value.
--- Names: <field>_frame, <field>_value (number box / label), <field>_slider.
--- @param flow LuaGuiElement
--- @param layer Layer
--- @param field LayerField
function lib.add_slider_field(flow, layer, field)
    local name = field.name
    local min, max = registry.field_range(layer, name)
    local value = layer[name]
    local tags = { group = "layer", action = "set_value", field = name, idx = layer.idx }
    local key = locale_key(name)

    local frame = flow.add { type = "flow", name = name .. "_frame", direction = "horizontal" }
    frame.style.vertical_align = "center"
    frame.style.horizontal_spacing = 8
    local label = frame.add {
        type = "label",
        caption = { "slider-caption." .. key },
        tooltip = tooltip_of("tooltip", key),
    }
    label.style.width = 110

    -- Only one value possible (artillery: one shell fits): no slider to move (the
    -- game refuses a slider whose minimum isn't below its maximum), just the value.
    if not (min and max and min < max) then
        local fixed = frame.add { type = "label", name = name .. "_value", caption = field.labels and field.labels[value] or tostring(value) }
        fixed.style.width = 80
        return frame
    end

    local slider = frame.add {
        type = "slider",
        name = name .. "_slider",
        tags = tags,
        minimum_value = min,
        maximum_value = max,
        value = value,
        value_step = 1,
        discrete_values = true,
    }
    slider.style.width = 120
    local by = field.disabled_by and layer[field.disabled_by] == true and field.disabled_by
    if not by and field.disabled_by_preset and presets.selected(state.get(flow.gui.player.index))[field.disabled_by_preset] == true then
        by = field.disabled_by_preset
    end
    if by then
        slider.enabled = false
        label.tooltip = { "tooltip.disabled-by-" .. locale_key(by) }
    end

    if field.labels then
        local indicator = frame.add { type = "label", name = name .. "_value", caption = field.labels[value] }
        indicator.style.width = 80
    else
        local indicator = frame.add {
            type = "textfield",
            name = name .. "_value",
            tags = tags,
            text = tostring(value),
            numeric = true,
            allow_decimal = false,
            allow_negative = min < 0,
            enabled = not by,
        }
        indicator.style.width = 40
    end
    return frame
end

--- Push a (validated) value back into a slider and its indicator.
--- @param player LuaPlayer
--- @param layer Layer
--- @param field_name string
function lib.sync_value(player, layer, field_name)
    local value = layer[field_name]
    local slider = window.find(player, field_name .. "_slider")
    if slider then slider.slider_value = value end
    local indicator = window.find(player, field_name .. "_value")
    if not indicator then return end
    local field = registry.field(layer, field_name)
    if field and field.labels then
        indicator.caption = field.labels[value]
    elseif indicator.type == "label" then
        indicator.caption = tostring(value) -- (a fixed value, no slider)
    else
        indicator.text = tostring(value)
    end
end

--- @param flow LuaGuiElement
--- @param layer Layer
--- @param field LayerField
local function add_checkbox_field(flow, layer, field)
    flow.add {
        type = "checkbox",
        name = field.name,
        caption = { "checkbox." .. locale_key(field.name) },
        tooltip = tooltip_of("tooltip", locale_key(field.name)),
        state = layer[field.name] == true,
        tags = { group = "layer", action = "set_flag", field = field.name, idx = layer.idx },
    }
end

--- A captioned drop-down. Name: <field> (the drop-down).
--- @param flow LuaGuiElement
--- @param layer Layer
--- @param field LayerField
local function add_choice_field(flow, layer, field)
    local key = locale_key(field.name)
    local frame = flow.add { type = "flow", name = field.name .. "_frame", direction = "horizontal" }
    frame.style.vertical_align = "center"
    frame.style.horizontal_spacing = 8
    local label = frame.add { type = "label", caption = { "slider-caption." .. key }, tooltip = tooltip_of("tooltip", key) }
    label.style.width = 110
    local items, selected = {}, 1
    for i, option in ipairs(field.options) do
        items[i] = { field.label_prefix .. "." .. option }
        if option == layer[field.name] then selected = i end
    end
    frame.add {
        type = "drop-down",
        name = field.name,
        items = items,
        selected_index = selected,
        tooltip = tooltip_of("tooltip", key),
        tags = { group = "layer", action = "set_choice", field = field.name, idx = layer.idx },
    }
end

--- Width of a swatch row's colours: a slider and its number box.
local SWATCH_WIDTH = 168

--- Fill a swatch with its colours: flat bars side by side, sharing the width.
--- @param bars LuaGuiElement  # the swatch's flow
--- @param layer Layer
--- @param field LayerField
local function fill_swatch(bars, layer, field)
    local colors = field.colors and field.colors(layer) or {}
    if #bars.children ~= #colors then
        bars.clear()
        local width = math.floor(SWATCH_WIDTH / math.max(1, #colors))
        for _ = 1, #colors do
            local bar = bars.add { type = "progressbar", style = "bezierio_swatch", value = 1, ignored_by_interaction = true }
            bar.style.width = width
        end
    end
    for i, color in ipairs(colors) do bars.children[i].style.color = color end
end

--- A captioned row of colours (display only). Names: <field>_frame, <field> (the bars' flow).
--- @param flow LuaGuiElement
--- @param layer Layer
--- @param field LayerField
local function add_swatch_field(flow, layer, field)
    local key = locale_key(field.name)
    local frame = flow.add { type = "flow", name = field.name .. "_frame", direction = "horizontal" }
    frame.style.vertical_align = "center"
    frame.style.horizontal_spacing = 8
    local label = frame.add { type = "label", caption = { "slider-caption." .. key }, tooltip = tooltip_of("tooltip", key) }
    label.style.width = 110
    local bars = frame.add { type = "flow", name = field.name, direction = "horizontal", tooltip = tooltip_of("tooltip", key) }
    bars.style.horizontal_spacing = 0
    fill_swatch(bars, layer, field)
end

--- Show a layer's swatches as its settings are now (a slider moved).
--- @param player LuaPlayer
--- @param layer Layer
function lib.sync_swatches(player, layer)
    for _, field in ipairs(registry.type_of(layer).fields) do
        if field.widget == "swatch" then
            local bars = window.find(player, field.name)
            if bars and bars.valid then fill_swatch(bars, layer, field) end
        end
    end
end

--- What a turret's priority list may hold: enemies and asteroids. (Types a game
--- doesn't have are left out of the filter, since the picker refuses them.)
--- @return table
local function target_filters()
    local types = {}
    for _, t in ipairs(registry.TARGET_TYPES) do
        local ok, found = pcall(prototypes.get_entity_filtered, { { filter = "type", type = t } })
        if ok and found and #found > 0 then types[#types + 1] = t end
    end
    return { { filter = "type", type = types } }
end

--- A list of entity pickers (turret targeting priorities), in order, with an empty
--- one after the last to add another. Names: <field>_<i>.
--- @param flow LuaGuiElement
--- @param layer Layer
--- @param field LayerField
local function add_targets_field(flow, layer, field)
    local key = locale_key(field.name)
    local frame = flow.add { type = "flow", name = field.name .. "_frame", direction = "horizontal" }
    frame.style.vertical_align = "center"
    frame.style.horizontal_spacing = 8
    local label = frame.add { type = "label", caption = { "slider-caption." .. key }, tooltip = tooltip_of("tooltip", key) }
    label.style.width = 110
    local slots = frame.add { type = "table", name = field.name .. "_slots", column_count = 5 }
    slots.style.horizontal_spacing = 4
    slots.style.vertical_spacing = 4
    local list = layer[field.name] or {}
    local filters = target_filters()
    for i = 1, math.min(#list + 1, registry.MAX_TARGETS) do
        local picker = slots.add {
            type = "choose-elem-button",
            name = field.name .. "_" .. i,
            elem_type = "entity",
            elem_filters = filters,
            -- (picked: that entity's own tooltip)
            tooltip = not list[i] and tooltip_of("tooltip", key) or nil,
            tags = { group = "layer", action = "set_target", field = field.name, idx = layer.idx, index = i },
        }
        picker.elem_value = list[i]
        if list[i] then picker.elem_tooltip = { type = "entity", name = list[i] } end
    end
end

--- What an item field's picker offers: the items matching its filters that the
--- layer can use (turret ammo: only what that turret fires).
--- @param layer Layer
--- @param field LayerField
--- @return string[]
local function item_names(layer, field)
    local names = unlocks.names(field.item_filters)
    if not field.valid then return names end
    local usable = {}
    for _, name in ipairs(names) do
        if field.valid(layer, name) then usable[#usable + 1] = name end
    end
    return usable
end

--- A captioned item picker (e.g. ammo), offering what the force has unlocked and
--- the layer can use (a choice it can't use is still refused, layer_control.set_item).
--- Name: <field> (the picker).
--- @param flow LuaGuiElement
--- @param layer Layer
--- @param field LayerField
local function add_item_field(flow, layer, field)
    local key = locale_key(field.name)
    local frame = flow.add { type = "flow", name = field.name .. "_frame", direction = "horizontal" }
    frame.style.vertical_align = "center"
    frame.style.horizontal_spacing = 8
    local label = frame.add { type = "label", caption = { "slider-caption." .. key }, tooltip = tooltip_of("tooltip", key) }
    label.style.width = 110
    local picker = frame.add {
        type = "choose-elem-button",
        name = field.name,
        elem_type = "item",
        elem_filters = unlocks.filter(flow.gui.player.force --[[@as LuaForce]], item_names(layer, field), layer[field.name]),
        tags = { group = "layer", action = "set_item", field = field.name, idx = layer.idx },
    }
    picker.elem_value = layer[field.name]
    -- (the picked item's own tooltip, as the game shows it elsewhere)
    if layer[field.name] then picker.elem_tooltip = { type = "item", name = layer[field.name] } end
end

--- A bordered section of the settings window, to hold rows.
--- @param detail LuaGuiElement
--- @return LuaGuiElement
local function add_section(detail)
    return detail.add { type = "frame", direction = "vertical", style = "bezierio_layer_section" }
end

--- The settings window's rows in bordered sections: the item (and the offset),
--- then the type's fields in their order, a new section wherever they go from
--- values to checkboxes or back.
--- @param detail LuaGuiElement
--- @param layer Layer
local function fill_detail(detail, layer)
    detail.clear()
    local top = add_section(detail)
    local header = top.add { type = "flow", name = "layer_detail_header", direction = "horizontal" }
    header.style.vertical_align = "center"
    header.style.horizontal_spacing = 8
    -- (the window's title says which layer)
    local label = header.add { type = "label", caption = { "slider-caption.layer-item" } }
    label.style.width = 110

    local picker = header.add {
        type = "choose-elem-button",
        name = "layer_type",
        tags = { group = "layer", action = "type", idx = layer.idx },
        elem_type = "item-with-quality",
        elem_filters = unlocks.filter(detail.gui.player.force --[[@as LuaForce]], state.layer_items(), layer.placed_by),
    }
    if layer.placed_by then
        -- (the item's own tooltip, as the game shows it elsewhere)
        picker.elem_value = { name = layer.placed_by, quality = layer.quality or "normal" }
        picker.elem_tooltip = { type = "item-with-quality", name = layer.placed_by, quality = layer.quality or "normal" }
    else
        header.add { type = "label", caption = { "label.no-layer-item" } }
    end

    if layer.idx ~= 0 then
        lib.add_slider_field(top, layer, registry.offset_field)
    end
    local section, section_checkboxes
    for _, field in ipairs(registry.type_of(layer).fields) do
        if not (field.visible_if and not field.visible_if(layer)) then
            -- (hidden: not relevant for this entity, e.g. facing for turrets that turn all the way)
            local checkbox = field.widget == "checkbox"
            if not section or section_checkboxes ~= checkbox then
                section, section_checkboxes = add_section(detail), checkbox
            end
            if field.widget == "slider" then
                lib.add_slider_field(section, layer, field)
            elseif checkbox then
                add_checkbox_field(section, layer, field)
            elseif field.widget == "choice" then
                add_choice_field(section, layer, field)
            elseif field.widget == "item" then
                add_item_field(section, layer, field)
            elseif field.widget == "targets" then
                add_targets_field(section, layer, field)
            elseif field.widget == "swatch" then
                add_swatch_field(section, layer, field)
            end
        end
    end
end

-- Layer list --------------------------------------------------------------------

--- Height of the layer list before it scrolls (about eight rows).
lib.LIST_HEIGHT = 340

--- One layer: a row of cells in the layer table: its grip, placed / shown in the
--- preview toggles, the item, the layer number and its settings. Wide: also delete.
--- Any of them is a place to drop another row.
--- @param list LuaGuiElement  # the table
--- @param layer Layer
--- @param selected boolean
--- @param narrow boolean
local function add_row(list, layer, selected, narrow)
    local k = layer.idx
    row_grip.add(list, "layer_grip_" .. k, "layer", k, "row-grip")
    local place = list.add {
        type = "sprite-button",
        name = "layer_place_" .. k,
        sprite = "bezierio-build",
        tooltip = { "tooltip.place" },
        auto_toggle = true,
        toggled = layer.place ~= false,
        enabled = layer.placed_by ~= nil,
        tags = row_grip.target({ group = "layer", action = "toggle_place", idx = k }, "layer", k),
        raise_hover_events = true,
        style = "tool_button",
    }
    place.style.size = 24
    local eye = list.add {
        type = "sprite-button",
        name = "layer_preview_" .. k,
        sprite = "bezierio-eye",
        tooltip = { "tooltip.layer-preview" },
        auto_toggle = true,
        toggled = layer.preview ~= false,
        tags = row_grip.target({ group = "layer", action = "toggle_preview", idx = k }, "layer", k),
        raise_hover_events = true,
        style = "tool_button",
    }
    eye.style.size = 24
    local select = list.add {
        type = "sprite-button",
        name = "layer_select_" .. k,
        sprite = layer.placed_by and ("item/" .. layer.placed_by) or nil,
        tags = row_grip.target({ group = "layer", action = "select", idx = k }, "layer", k),
        raise_hover_events = true,
        tooltip = { "tooltip.layer-settings" },
        toggled = selected,
        style = "slot_button",
    }
    if layer.placed_by and layer.quality and layer.quality ~= "normal" then select.quality = layer.quality end
    -- What doesn't fit the row goes in its tooltip: not placed, under entities.
    local notes = {}
    if layer.place == false then notes[#notes + 1] = { "tooltip.layer-not-placed" } end
    if registry.is_underlay(layer) then notes[#notes + 1] = { "", { "checkbox.under" }, ": ", { "tooltip.under" } } end
    local tooltip = notes[1]
    if notes[2] then tooltip = { "", notes[1], "\n", notes[2] } end
    local label = list.add {
        type = "label",
        name = "layer_label_" .. k,
        caption = narrow and ("L" .. k) or { "label.layer-row", tostring(k), tostring(registry.thickness(layer)) },
        tooltip = tooltip,
        tags = row_grip.target({}, "layer", k),
        raise_hover_events = true,
    }
    -- (a layer that isn't placed: greyed, its tooltip says why)
    if layer.place == false then
        label.style.font_color = { r = 0.5, g = 0.5, b = 0.5 }
    else
        label.style.font_color = palette.layer_color(k)
    end
    label.style.horizontally_stretchable = true
    local settings = list.add {
        type = "sprite-button",
        name = "layer_settings_" .. k,
        sprite = "utility/list_view",
        tooltip = { "tooltip.layer-settings" },
        tags = row_grip.target({ group = "layer", action = "select", idx = k }, "layer", k),
        raise_hover_events = true,
        style = "tool_button",
    }
    settings.style.size = 24
    if narrow then return end

    local delete = list.add {
        type = "sprite-button",
        name = "layer_delete_" .. k,
        sprite = "utility/trash",
        tooltip = { "tooltip." .. (k == 0 and "delete-layer-0" or "delete-layer") },
        tags = row_grip.target({ group = "layer", action = "delete", idx = k }, "layer", k),
        raise_hover_events = true,
        style = "tool_button",
        enabled = k ~= 0,
    }
    delete.style.size = 24
end

--- @param parent LuaGuiElement
--- @param direction integer  # 1: above the outermost + layer, -1: below the outermost - layer
local function add_bar(parent, direction)
    local bar = parent.add {
        type = "button",
        name = direction == 1 and "add_layer_above" or "add_layer_below",
        tags = { group = "layer", action = "new_layer", direction = direction },
        caption = "+",
        tooltip = { "tooltip.add-layer" },
        style = "bezierio_add_bar",
    }
    -- (apart from the preset bar's buttons above)
    if direction == 1 then bar.style.top_margin = 8 end
end

--- The settings of the whole preset, above its layers: whether they follow the rails,
--- and that track's Smoothing.
--- @param column LuaGuiElement
--- @param preset Preset
local function add_follow_row(column, preset)
    local row = column.add { type = "flow", name = "follow_frame", direction = "horizontal" }
    row.style.vertical_align = "center"
    row.style.horizontal_spacing = 8
    row.style.top_margin = 4
    row.add {
        type = "checkbox",
        name = "follow_rails",
        caption = { "checkbox.follow-rails" },
        tooltip = { "tooltip.follow-rails" },
        state = preset.follow_rails == true,
        tags = { group = "preset", action = "follow" },
    }
    local filler = row.add { type = "empty-widget" }
    filler.style.horizontally_stretchable = true
    row.add { type = "label", caption = { "slider-caption.smoothing" }, tooltip = { "tooltip.smoothing" } }
    local range, value = presets.SMOOTHING, preset.smoothing or presets.SMOOTHING.default
    local slider = row.add {
        type = "slider",
        name = "follow_smoothing_slider",
        tags = { group = "preset", action = "follow_smoothing" },
        minimum_value = range.min,
        maximum_value = range.max,
        value = value,
        value_step = 1,
        discrete_values = true,
        enabled = preset.follow_rails == true,
    }
    slider.style.width = 90
    local box = row.add {
        type = "textfield",
        name = "follow_smoothing_value",
        tags = { group = "preset", action = "follow_smoothing" },
        text = tostring(value),
        numeric = true,
        allow_decimal = false,
        allow_negative = false,
        enabled = preset.follow_rails == true,
    }
    box.style.width = 40
end

--- (Re)build the layer list, highest layer on top, then the detail pane (wide
--- window only). A preset with rails has its own settings above it (wide window only).
--- @param column LuaGuiElement
--- @param player_index integer
function lib.fill(column, player_index)
    column.clear()
    local layers = state.layers(player_index)
    local ui = state.ui(player_index)
    local narrow = ui.narrow == true
    if not layers[ui.selected_layer] then ui.selected_layer = 0 end

    local preset = presets.selected(state.get(player_index))
    if not narrow and presets.has_rails(preset) then add_follow_row(column, preset) end
    add_bar(column, 1)
    -- The list in its own sunken pane.
    local sunken = column.add { type = "frame", name = "layer_list_frame", direction = "vertical", style = "inside_deep_frame" }
    sunken.style.horizontally_stretchable = true
    local rows = sunken.add {
        type = "scroll-pane",
        name = "layer_rows",
        horizontal_scroll_policy = "never",
        vertical_scroll_policy = "auto",
    }
    rows.style.maximal_height = lib.LIST_HEIGHT
    rows.style.horizontally_stretchable = true
    local list = rows.add {
        type = "table",
        name = "layer_table",
        column_count = narrow and 6 or 7,
        style = "bezierio_striped_table",
    }
    list.style.vertical_align = "center"
    list.style.horizontally_stretchable = true
    if narrow then -- (a row just fits beside the scroll bar)
        list.style.horizontal_spacing = 0
        list.style.left_cell_padding, list.style.right_cell_padding = 1, 1
    end
    local min_layer, max_layer = 0, 0
    for k in pairs(layers) do
        max_layer = math.max(max_layer, k)
        min_layer = math.min(min_layer, k)
    end
    for k = max_layer, min_layer, -1 do
        if layers[k] then add_row(list, layers[k], k == ui.selected_layer, narrow) end
    end
    add_bar(column, -1)
    local selected = list["layer_select_" .. ui.selected_layer]
    if selected then rows.scroll_to_element(selected) end
    -- (rebuilt while a layer's settings are open: grey the new rows out too)
    local player = game.get_player(player_index)
    if player and ui.editing then window.lock_main(player, ui) end
end

--- @param parent LuaGuiElement
--- @param player_index integer
function lib.add(parent, player_index)
    local column = parent.add { type = "flow", name = "layers_column", direction = "vertical" }
    column.style.vertical_spacing = 4
    lib.fill(column, player_index)
end

--- Select a layer, only changing the rows concerned.
--- @param player LuaPlayer
--- @param idx integer
function lib.select(player, idx)
    local ui = state.ui(player.index)
    local before = window.find(player, "layer_select_" .. ui.selected_layer)
    if before then before.toggled = false end
    ui.selected_layer = idx
    local now = window.find(player, "layer_select_" .. idx)
    if now then now.toggled = true end
end

--- The layer list and, if open, the settings window (the layer may have become
--- another type).
--- @param player LuaPlayer
function lib.refresh(player)
    local column = window.find(player, "layers_column")
    if column then lib.fill(column, player.index) end
    local editing = state.ui(player.index).editing
    local detail = window.find(player, "layer_detail")
    local layer = editing and state.layers(player.index)[editing.idx]
    if detail and layer then fill_detail(detail, layer) end
end

--- Offer what the force has unlocked now (research finished or was undone while
--- the settings window was open). The pickers' filters change in place, so a
--- chooser the player has open stays open.
--- @param player LuaPlayer
function lib.refresh_item_filters(player)
    local controller = storage.controllers and storage.controllers[player.index]
    local editing = controller and controller.ui.editing
    local layer = editing and state.layers(player.index)[editing.idx]
    local detail = layer and window.find(player, "layer_detail")
    if not (layer and detail) then return end
    local force = player.force --[[@as LuaForce]]
    local header = window.find_in(detail, "layer_detail_header")
    if header and header.layer_type then
        header.layer_type.elem_filters = unlocks.filter(force, state.layer_items(), layer.placed_by)
    end
    for _, field in ipairs(registry.type_of(layer).fields) do
        local frame = field.widget == "item" and window.find_in(detail, field.name .. "_frame")
        local picker = frame and frame[field.name]
        if picker then
            picker.elem_filters = unlocks.filter(force, item_names(layer, field), layer[field.name])
        end
    end
end

-- Layer settings window -----------------------------------------------------------

lib.WINDOW = "bezierio_layer_window"

--- @param value any
--- @return any
local function deep_copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = deep_copy(v) end
    return out
end


--- Close the settings window, keeping the edits.
--- @param player LuaPlayer
function lib.accept(player)
    local ui = state.ui(player.index)
    local frame = player.gui.screen[lib.WINDOW]
    if not (ui.editing or frame) then return end
    window.unlock_main(player, ui.editing and ui.editing.locked)
    ui.editing = nil
    if frame then frame.destroy() end
    window.focus_main(player, ui)
end

--- Close the settings window, putting the layer back as it was.
--- @param player LuaPlayer
function lib.cancel(player)
    local ui = state.ui(player.index)
    local editing = ui.editing
    if not editing then return lib.accept(player) end -- (nothing to put back: just close)
    if not editing.new and editing.revision == state.drawing(player.index).revision then
        return lib.accept(player) -- (nothing changed: no need to plan again)
    end
    local layers = state.layers(player.index)
    if editing.new then
        layers[editing.idx] = nil
        if ui.selected_layer == editing.idx then ui.selected_layer = 0 end
    elseif editing.backup then
        layers[editing.idx] = editing.backup
    end
    lib.accept(player)
    state.layers_changed(player.index)
    lib.refresh(player)
end

--- Open the settings window for a layer (another one open is accepted first).
--- @param player LuaPlayer
--- @param idx integer
--- @param new boolean|nil  # the layer was just added (Cancel removes it)
function lib.open_settings(player, idx, new)
    local ui = state.ui(player.index)
    local layer = state.layers(player.index)[idx]
    if not layer then return end
    if ui.editing then lib.accept(player) end
    ui.selected_layer = idx
    ui.editing = {
        idx = idx, backup = (not new) and deep_copy(layer) or nil, new = new or nil,
        revision = state.drawing(player.index).revision,
    }

    local frame = player.gui.screen.add { type = "frame", name = lib.WINDOW, direction = "vertical" }
    local title_bar = frame.add { type = "flow", direction = "horizontal" }
    title_bar.style.horizontal_spacing = 6
    local title = title_bar.add { type = "label", style = "frame_title", caption = { "titles.layer-settings", tostring(idx) }, ignored_by_interaction = true }
    title.style.font_color = palette.layer_color(idx)
    local dragger = title_bar.add { type = "empty-widget", style = "draggable_space_header" }
    dragger.style.horizontally_stretchable = true
    dragger.style.height = 24
    dragger.style.minimal_width = 16
    dragger.drag_target = frame

    local detail = frame.add { type = "frame", name = "layer_detail", direction = "vertical", style = "bezierio_layer_detail" }
    detail.style.minimal_width = 360
    fill_detail(detail, layer)

    local buttons = frame.add { type = "flow", name = "layer_dialog_buttons", direction = "horizontal", style = "dialog_buttons_horizontal_flow" }
    buttons.add {
        type = "button",
        name = "layer_cancel",
        caption = { "button.layer-cancel" },
        style = "back_button",
        tags = { group = "layer", action = "cancel" },
    }
    local filler = buttons.add { type = "empty-widget", style = "draggable_space" }
    filler.style.horizontally_stretchable = true
    filler.style.height = 32
    filler.drag_target = frame
    buttons.add {
        type = "button",
        name = "layer_ok",
        caption = { "button.layer-ok" },
        style = "confirm_button",
        tags = { group = "layer", action = "ok" },
    }
    frame.force_auto_center()
    player.opened = frame
    lib.refresh(player)
    window.lock_main(player, ui)
end

return lib
