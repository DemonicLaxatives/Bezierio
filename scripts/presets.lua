--- Presets: named layer stacks. Each player has a list and edits the selected one
--- live (controller.presets[ui.preset_index]).
---
--- A preset can be hidden from the main window's drop-down (`hidden`, the preset
--- manager's eye). The selected preset is never hidden, and at least one preset
--- is always shown: hiding the selected one selects the nearest shown one, the
--- last shown one can't be hidden, and a delete that leaves none shown shows the
--- one it selects. Export data leaves `hidden` out (it's about the list, not the
--- preset), so imports are shown.
---
--- Export strings hold the layers as plain data: per layer the item, quality,
--- offset and the type's own settings (not derived values like size or wire reach,
--- which come from the prototypes when importing). Import rebuilds every layer the
--- way picking the item in the GUI does, so missing items, unknown qualities and
--- out-of-range values are handled the same way.
local registry = require("scripts.layers.registry")
local builtin_strings = require("scripts.builtin_presets")
local export_string = require("scripts.export_string")

local lib = {}

lib.FORMAT = "bezierio-preset"
lib.VERSION = 1
lib.MAX_PRESETS = 50
lib.MAX_NAME = 40
--- Layers further out than this are dropped on import.
lib.MAX_LAYER = 50

--- An integer, or nil (JSON numbers arrive as floats; Factorio's Lua has no
--- math.tointeger).
--- @param v any
--- @return integer|nil
local function int(v)
    if type(v) == "number" and v == math.floor(v) and v == v then return math.floor(v) end
    return nil
end

--- @generic T
--- @param value T
--- @return T
local function deep_copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = deep_copy(v) end
    return out
end

--- @param layers table<integer, Layer>
--- @return table<integer, Layer>
local function copy_layers(layers)
    return deep_copy(layers)
end

--- @param name string
--- @return string
function lib.clean_name(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[\r\n]", " ")
    if #name > lib.MAX_NAME then name = name:sub(1, lib.MAX_NAME) end
    return name
end

--- A name not used by any preset yet: `base`, else `base 2`, `base 3`, ...
--- @param presets Preset[]
--- @param base string
--- @return string
function lib.unique_name(presets, base)
    local used = {}
    for _, preset in ipairs(presets) do used[preset.name] = true end
    if not used[base] then return base end
    local n = 2
    while used[base .. " " .. n] do n = n + 1 end
    return base .. " " .. n
end

--- Add a new preset with an empty layer 0 and select it.
--- @param controller Controller
--- @return boolean added  # false when the list is full
function lib.new(controller)
    local presets = controller.presets
    if #presets >= lib.MAX_PRESETS then return false end
    table.insert(presets, { name = lib.unique_name(presets, "Preset"), layers = { [0] = registry.new_empty(0) } })
    controller.ui.preset_index = #presets
    return true
end

--- Indices of the shown presets (the main window's drop-down), in order.
--- @param controller Controller
--- @return integer[]
function lib.visible(controller)
    local out = {}
    for i, preset in ipairs(controller.presets) do
        if not preset.hidden then out[#out + 1] = i end
    end
    return out
end

--- The shown preset nearest `index`: itself, else the ones before it, else after.
--- @param presets Preset[]
--- @param index integer
--- @return integer|nil
local function nearest_visible(presets, index)
    for i = index, 1, -1 do
        if presets[i] and not presets[i].hidden then return i end
    end
    for i = index + 1, #presets do
        if not presets[i].hidden then return i end
    end
    return nil
end

--- Whether a preset may be hidden: shown now, and not the last shown one.
--- @param controller Controller
--- @param index integer
--- @return boolean
function lib.can_hide(controller, index)
    local preset = controller.presets[index]
    return preset ~= nil and not preset.hidden and #lib.visible(controller) > 1
end

--- Hide a preset from the drop-down, or show it again. Hiding the selected one
--- selects the nearest shown one.
--- @param controller Controller
--- @param index integer
--- @param hidden boolean
--- @return boolean changed, boolean switched  # switched: another preset is selected
function lib.set_hidden(controller, index, hidden)
    local presets = controller.presets
    local preset = presets[index]
    if not preset then return false, false end
    if not hidden then
        if not preset.hidden then return false, false end
        preset.hidden = nil
        return true, false
    end
    if not lib.can_hide(controller, index) then return false, false end
    preset.hidden = true
    if controller.ui.preset_index ~= index then return true, false end
    controller.ui.preset_index = nearest_visible(presets, index) --[[@as integer]]
    return true, true
end

--- Move a preset up (-1) or down (1) the list; the selection stays with it.
--- @param controller Controller
--- @param index integer
--- @param delta integer
--- @return boolean moved
function lib.move(controller, index, delta)
    local presets = controller.presets
    local to = index + delta
    if not presets[index] or not presets[to] then return false end
    presets[index], presets[to] = presets[to], presets[index]
    local ui = controller.ui
    if ui.preset_index == index then
        ui.preset_index = to
    elseif ui.preset_index == to then
        ui.preset_index = index
    end
    return true
end

--- Add a copy of a preset right after it (shown); the selection stays.
--- @param controller Controller
--- @param index integer
--- @return boolean added  # false when the list is full
function lib.copy(controller, index)
    local presets = controller.presets
    local source = presets[index]
    if not source or #presets >= lib.MAX_PRESETS then return false end
    table.insert(presets, index + 1, { name = lib.unique_name(presets, source.name), layers = copy_layers(source.layers) })
    if controller.ui.preset_index > index then controller.ui.preset_index = controller.ui.preset_index + 1 end
    return true
end

--- Add a copy of the selected preset and select it.
--- @param controller Controller
--- @return boolean added  # false when the list is full
function lib.duplicate(controller)
    local presets = controller.presets
    if #presets >= lib.MAX_PRESETS then return false end
    local current = presets[controller.ui.preset_index]
    table.insert(presets, { name = lib.unique_name(presets, current.name), layers = copy_layers(current.layers) })
    controller.ui.preset_index = #presets
    return true
end

--- @param controller Controller
--- @param name string
--- @param index integer|nil  # default: the selected one
--- @return boolean renamed  # false for an empty name
function lib.rename(controller, name, index)
    name = lib.clean_name(name)
    local preset = controller.presets[index or controller.ui.preset_index]
    if name == "" or not preset then return false end
    preset.name = name
    return true
end

--- Delete a preset (default: the selected one). Deleting the selected one selects
--- the one before it, or the nearest shown one; if none is shown, that one is
--- shown again. The last preset can't be deleted.
--- @param controller Controller
--- @param index integer|nil
--- @return boolean deleted
function lib.delete(controller, index)
    local presets = controller.presets
    local selected = controller.ui.preset_index
    index = index or selected
    if #presets <= 1 or not presets[index] then return false end
    table.remove(presets, index)
    if index < selected then
        controller.ui.preset_index = selected - 1
    elseif index == selected then
        local start = math.max(1, math.min(index - 1, #presets))
        local shown = nearest_visible(presets, start)
        if not shown then
            shown = start
            presets[shown].hidden = nil
        end
        controller.ui.preset_index = shown
    end
    return true
end

--- Select a shown preset.
--- @param controller Controller
--- @param index integer
--- @return boolean switched
function lib.select(controller, index)
    local preset = controller.presets[index]
    if not preset or preset.hidden or index == controller.ui.preset_index then return false end
    controller.ui.preset_index = index
    return true
end

--- Plain data for an export string.
--- @param preset Preset
--- @return table
function lib.to_data(preset)
    local layers = {}
    for idx, layer in pairs(preset.layers) do
        local entry = { idx = idx, offset = layer.offset }
        if layer.placed_by then
            entry.item = layer.placed_by
            entry.quality = layer.quality
            if layer.place == false then entry.place = false end
            for _, field in ipairs(registry.type_of(layer).fields) do
                entry[field.name] = layer[field.name]
            end
        end
        table.insert(layers, entry)
    end
    table.sort(layers, function(a, b) return a.idx < b.idx end)
    return { format = lib.FORMAT, version = lib.VERSION, name = preset.name, layers = layers }
end

--- @alias LayerMaker fun(idx: integer, item: string, quality: string): Layer|nil  # nil if the item can't be used

--- A preset from export data. Layers whose item is missing become empty layers
--- (listed in `missing`); gaps in the layer numbers are filled with empty layers.
--- @param data any
--- @param make_layer LayerMaker
--- @return Preset|nil preset, string[]|string missing_or_error
function lib.from_data(data, make_layer)
    if type(data) ~= "table" or data.format ~= lib.FORMAT or type(data.layers) ~= "table" then
        return nil, "not-a-preset"
    end
    if data.version ~= lib.VERSION then return nil, "unknown-version" end

    local layers, missing = {}, {}
    for _, entry in ipairs(data.layers) do
        local idx = type(entry) == "table" and int(entry.idx)
        if idx and math.abs(idx) <= lib.MAX_LAYER and not layers[idx] then
            -- Strings from before red and green wire were separate settings.
            if entry.connect_with_circuit_wires ~= nil and entry.red_wire == nil then
                entry.red_wire, entry.green_wire = entry.connect_with_circuit_wires, entry.connect_with_circuit_wires
            end
            -- Settings in an older form (lamp colours before 0.2.4), whichever type takes them.
            for _, name in ipairs(registry.type_names()) do
                local upgrade = registry.types[name].upgrade
                if upgrade then upgrade(entry) end
            end
            local layer
            if type(entry.item) == "string" then
                layer = make_layer(idx, entry.item, type(entry.quality) == "string" and entry.quality or "normal")
                if not layer then table.insert(missing, entry.item) end
            end
            layer = layer or registry.new_empty(idx)
            entry.offset = int(entry.offset) or 0
            registry.carry_over(layer, entry)
            layers[idx] = layer
        end
    end
    local low, high = 0, 0
    for idx in pairs(layers) do
        low, high = math.min(low, idx), math.max(high, idx)
    end
    for idx = low, high do
        if not layers[idx] then layers[idx] = registry.new_empty(idx) end
    end
    local name = lib.clean_name(type(data.name) == "string" and data.name or "")
    return { name = name ~= "" and name or "Imported", layers = layers }, missing
end

-- Game-only parts (they use `helpers` and `prototypes`). --------------------------

--- @param preset Preset
--- @param raw boolean|nil  # plain JSON instead of the encoded string
--- @return string
function lib.export(preset, raw)
    return export_string.encode(lib.to_data(preset), raw)
end

--- A layer for an item as the GUI picker makes it, or nil if the item is gone or
--- doesn't place anything Bézierio can build.
--- @type LayerMaker
local function make_layer(idx, item, quality)
    local prototype = prototypes.item[item]
    if not prototype or not (prototype.place_result or prototype.place_as_tile_result) then return nil end
    if not prototypes.quality[quality] then quality = "normal" end
    local ok, layer = pcall(registry.new_layer, idx, item, quality)
    if not ok or registry.type_of(layer).hidden then return nil end
    return layer
end

--- The built-in presets (scripts/builtin_presets.lua), as presets; ones that
--- can't be read are left out.
--- @return Preset[]
function lib.builtin()
    local out = {}
    for _, text in ipairs(builtin_strings) do
        local json = helpers.decode_string(text)
        local preset = json and lib.from_data(helpers.json_to_table(json), make_layer)
        if preset then out[#out + 1] = preset end
    end
    return out
end

--- Add a preset from an export string (encoded, or plain JSON) and select it.
--- @param controller Controller
--- @param text string
--- @return boolean ok, string[]|string missing_or_error  # error: a locale key suffix
function lib.import(controller, text)
    if #controller.presets >= lib.MAX_PRESETS then return false, "too-many" end
    local preset, missing = lib.from_data(export_string.decode(text), make_layer)
    if not preset then return false, missing end
    preset.name = lib.unique_name(controller.presets, preset.name)
    table.insert(controller.presets, preset)
    controller.ui.preset_index = #controller.presets
    return true, missing
end

return lib
