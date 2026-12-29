--- Presets: named layer stacks, in folders (tree.lua; controller.preset_nodes, by
--- id). Each player edits the selected one live: controller.presets is the flat list
--- of them, in the tree's order, and ui.preset_index the selected one's place in it.
--- Everything that changes the tree updates both (sync).
---
--- A preset can be hidden from the main window's drop-down (`hidden`, the preset
--- manager's eye), and a folder with all that's in it. The selected one stays
--- selected (a drawing uses it) and is listed until another is. At least one preset
--- is always shown: what would hide the last shown one can't be hidden, and a delete
--- or move that leaves none shown shows the selected one. Export data leaves
--- `hidden` out (it's about the list, not the preset), so imports are shown.
---
--- What a player adds (new, copied, imported) doesn't go in the folder of built-in
--- presets, but in the root (tree.lua, closed): only dragging puts it in there.
---
--- A preset can follow the rails (`follow_rails`, with its own `smoothing`): all its
--- layers are laid out from one track (build/plan/guide.lua). Presets from before
--- that, and their export strings, have neither field: they don't.
---
--- A preset can have a `description`, shown in its tooltips. nil: it never had one;
--- "": the player cleared it, so describe_builtin leaves it alone.
---
--- Export strings hold the layers as plain data: per layer the item, quality,
--- offset and the type's own settings (not derived values like size or wire reach,
--- which come from the prototypes when importing). Import rebuilds every layer the
--- way picking the item in the GUI does, so missing items, unknown qualities and
--- out-of-range values are handled the same way.
local registry = require("scripts.layers.registry")
local builtin_presets = require("scripts.builtin_presets")
local export_string = require("scripts.export_string")
local tree_lib = require("scripts.tree")

local lib = {}

lib.FORMAT = "bezierio-preset"
lib.VERSION = 1
--- Several presets, in their folders: {nodes = {a preset's data | {name, children}}}.
lib.TREE_FORMAT = "bezierio-presets"
lib.TREE_VERSION = 1
--- Folders in folders an import may have.
lib.MAX_DEPTH = 100
--- A player's own presets, at most: those in the built-in folder don't count (lib.room).
lib.MAX_PRESETS = 200
--- Layers further out than this are dropped on import.
lib.MAX_LAYER = 50
--- A description's length, in bytes.
lib.MAX_DESCRIPTION = 500

--- The Smoothing of presets that follow the rails: the rail layer's own setting's range.
lib.SMOOTHING = { min = 0, max = 6, default = 2 }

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

--- @param text any
--- @return string|nil  # nil: not a text
function lib.clean_description(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if #text <= lib.MAX_DESCRIPTION then return text end
    local cut = lib.MAX_DESCRIPTION
    -- (not in the middle of a UTF-8 character)
    while cut > 0 and text:byte(cut + 1) >= 128 and text:byte(cut + 1) < 192 do cut = cut - 1 end
    return text:sub(1, cut)
end

--- @param layers table<integer, Layer>
--- @return table<integer, Layer>
local function copy_layers(layers)
    return deep_copy(layers)
end

lib.unique_name = tree_lib.unique_name
lib.ROOT = tree_lib.ROOT

--- The operations of the presets' tree.
local tree = tree_lib.of { nodes = "preset_nodes", next = "next_preset_node", mark = "preset_node", closed = "builtin_folder", new_folder = function() return {} end }
lib.each, lib.count, lib.mark, lib.rename = tree.each, tree.count, tree.mark, tree.rename
lib.toggle_collapsed, lib.new_folder = tree.toggle_collapsed, tree.new_folder

--- How many more presets fit under the limit (negative: over it). The built-in
--- folder's are left out: updates add to it, which mustn't use up a player's places.
--- @param controller Controller
--- @return integer
function lib.room(controller)
    local folder = controller.builtin_folder
    return lib.MAX_PRESETS - #controller.presets + (folder and tree.count(controller, folder) or 0)
end

--- Whether a preset is shown in the drop-down: neither it nor a folder it's in is hidden.
--- @param controller Controller
--- @param node PresetNode|nil
--- @return boolean
function lib.shown(controller, node)
    while node do
        if node.hidden then return false end
        node = tree.parent(controller, node)
    end
    return true
end

--- Indices of the shown presets (the main window's drop-down), in order.
--- @param controller Controller
--- @return integer[]
function lib.visible(controller)
    local out = {}
    for i, preset in ipairs(controller.presets) do
        if lib.shown(controller, preset) then out[#out + 1] = i end
    end
    return out
end

--- Indices of the presets in the drop-down: the shown ones, and the selected one
--- though it's hidden.
--- @param controller Controller
--- @return integer[]
function lib.listed(controller)
    local out = {}
    for i, preset in ipairs(controller.presets) do
        if i == controller.ui.preset_index or lib.shown(controller, preset) then out[#out + 1] = i end
    end
    return out
end

--- What the planner needs to know besides the layers (planner.new_job's `follow`).
--- @param preset Preset
--- @return integer|nil
function lib.follow(preset)
    return preset.follow_rails and (preset.smoothing or lib.SMOOTHING.default) or nil
end

--- Whether a preset has a rail layer, for others to follow.
--- @param preset Preset
--- @return boolean
function lib.has_rails(preset)
    for _, layer in pairs(preset.layers) do
        if registry.type_of(layer).placement == "rail" then return true end
    end
    return false
end

--- @param controller Controller
--- @return Preset
function lib.selected(controller)
    return controller.presets[controller.ui.preset_index]
end

--- The tree changed: make the flat list anew, and select `selected` in it. With no
--- preset shown any more, that one is.
--- @param controller Controller
--- @param selected Preset|nil  # default: the selected one, still
local function sync(controller, selected)
    local list, ui = controller.presets, controller.ui
    selected = selected or lib.selected(controller)
    for i = #list, 1, -1 do list[i] = nil end
    tree.each(controller, function(preset)
        list[#list + 1] = preset
        if preset == selected then ui.preset_index = #list end
    end)
    if #lib.visible(controller) == 0 then
        local node = selected --[[@as PresetNode|nil]]
        while node do
            node.hidden = nil
            node = tree.parent(controller, node)
        end
    end
end

--- Put a new controller's presets (controller.presets) in a tree, side by side.
--- @param controller Controller
function lib.init(controller)
    tree.init(controller)
    for _, preset in ipairs(controller.presets) do tree.insert(controller, preset, controller.preset_nodes[lib.ROOT]) end
end

--- Add a preset, in the marked folder; the selection stays.
--- @param controller Controller
--- @param preset Preset
function lib.add(controller, preset)
    preset.name = lib.unique_name(controller.presets, preset.name)
    tree.insert(controller, preset, tree.folder(controller))
    sync(controller)
end

--- Add a new preset with an empty layer 0, in the marked folder, and select it. It
--- follows the rails, once it has any.
--- @param controller Controller
--- @return boolean added  # false when the list is full
function lib.new(controller)
    if lib.room(controller) <= 0 then return false end
    local preset = { name = "Preset", layers = { [0] = registry.new_empty(0) }, follow_rails = true }
    lib.add(controller, preset)
    sync(controller, preset)
    lib.mark(controller, preset.id)
    return true
end

--- Whether a preset or folder may be hidden: not hidden now, and others are still shown then.
--- @param controller Controller
--- @param id integer
--- @return boolean
function lib.can_hide(controller, id)
    local nodes = controller.preset_nodes
    if not nodes[id] or nodes[id].hidden or id == lib.ROOT then return false end
    -- (the preset manager asks for every row: stop at the first one found)
    local function shown_elsewhere(node)
        if node.id == id or node.hidden then return false end
        if not node.children then return true end
        for _, child in ipairs(node.children) do
            if shown_elsewhere(nodes[child]) then return true end
        end
        return false
    end
    return shown_elsewhere(nodes[lib.ROOT])
end

--- Hide a preset or a folder from the drop-down, or show it again.
--- @param controller Controller
--- @param id integer
--- @param hidden boolean
--- @return boolean changed
function lib.set_hidden(controller, id, hidden)
    local node = controller.preset_nodes[id]
    if not node or (node.hidden == true) == hidden then return false end
    if hidden and not lib.can_hide(controller, id) then return false end
    node.hidden = hidden or nil
    return true
end

--- Move a preset or folder into a folder, or beside another one (tree.place); the
--- selection stays on its preset.
--- @param controller Controller
--- @param id integer
--- @param to integer
--- @param into boolean|nil
--- @return boolean moved
function lib.place(controller, id, to, into)
    if not tree.place(controller, id, to, into) then return false end
    sync(controller)
    return true
end

--- Add a copy of a preset, or of a folder with all that's in it, right after it
--- (shown); the selection stays.
--- @param controller Controller
--- @param id integer
--- @return integer|nil id  # nil when they don't fit in the list
function lib.copy(controller, id)
    if tree.count(controller, id) > lib.room(controller) then return nil end
    local copy = tree.copy(controller, id, function(preset)
        return { name = lib.unique_name(controller.presets, preset.name), description = preset.description, layers = copy_layers(preset.layers),
            follow_rails = preset.follow_rails, smoothing = preset.smoothing }
    end)
    if not copy then return nil end
    controller.preset_nodes[copy].hidden = nil
    sync(controller)
    return copy
end

--- Add a copy of the selected preset right after it, and select it.
--- @param controller Controller
--- @return boolean added  # false when the list is full
function lib.duplicate(controller)
    local copy = lib.copy(controller, lib.selected(controller).id)
    if not copy then return false end
    sync(controller, controller.preset_nodes[copy] --[[@as Preset]])
    lib.mark(controller, copy)
    return true
end

--- Delete a preset, or a folder with all that's in it. With the selected one gone,
--- the one before it is selected, or the nearest shown one. The last preset can't
--- be deleted.
--- @param controller Controller
--- @param id integer
--- @return boolean deleted
function lib.delete(controller, id)
    local list, selected = controller.presets, lib.selected(controller)
    if tree.count(controller, id) >= #list or not tree.delete(controller, id) then return false end
    local nodes, left, start = controller.preset_nodes, {}, 0
    for i, preset in ipairs(list) do
        if nodes[preset.id] then
            left[#left + 1] = preset
            if i < controller.ui.preset_index then start = #left end
        end
    end
    if not nodes[selected.id] then
        start = math.max(1, start)
        selected = left[start]
        for step = 0, #left do
            -- (the ones before it first)
            local at = step < start and start - step or step + 1
            if left[at] and lib.shown(controller, left[at]) then
                selected = left[at]
                break
            end
        end
    end
    sync(controller, selected)
    return true
end

--- Select a shown preset, and mark its row.
--- @param controller Controller
--- @param index integer
--- @return boolean switched
function lib.select(controller, index)
    local preset = controller.presets[index]
    if not preset or index == controller.ui.preset_index or not lib.shown(controller, preset) then return false end
    controller.ui.preset_index = index
    lib.mark(controller, preset.id)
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
    return { format = lib.FORMAT, version = lib.VERSION, name = preset.name, description = preset.description, layers = layers,
        follow_rails = preset.follow_rails, smoothing = preset.smoothing }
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
    local name = tree_lib.clean_name(type(data.name) == "string" and data.name or "")
    local smoothing = int(data.smoothing)
    return { name = name ~= "" and name or "Imported", description = lib.clean_description(data.description), layers = layers,
        follow_rails = data.follow_rails == true or nil,
        smoothing = smoothing and math.max(lib.SMOOTHING.min, math.min(lib.SMOOTHING.max, smoothing)) }, missing
end

--- Export data of a node: a preset's own, or a folder's with everything in it (the
--- root: all that's in it).
--- @param controller Controller
--- @param id integer
--- @return table
function lib.tree_to_data(controller, id)
    local function data_of(node)
        if not node.children then return lib.to_data(node) end
        local children = {}
        for i, child in ipairs(node.children) do children[i] = data_of(controller.preset_nodes[child]) end
        return { name = node.name, children = children }
    end
    local data = data_of(controller.preset_nodes[id])
    if not data.children then return data end
    return { format = lib.TREE_FORMAT, version = lib.TREE_VERSION, nodes = id == lib.ROOT and data.children or { data } }
end

--- @class PresetImport
--- @field imported integer   # how many presets were added
--- @field missing string[]   # items they use that this game doesn't have
--- @field error string|nil   # an error key suffix: the first refusal
--- @field full boolean|nil   # some left out: the preset limit

--- Add the presets in export data (one, or several in folders) to the marked folder.
--- The last one added is selected, the first row added marked. Those that can't be
--- read, or don't fit in the list, are left out.
--- @param controller Controller
--- @param data any
--- @param make_layer LayerMaker
--- @return PresetImport
function lib.import_data(controller, data, make_layer)
    local result = { imported = 0, missing = {} }
    if type(data) == "table" and data.format == lib.TREE_FORMAT and type(data.nodes) == "table" then
        if data.version ~= lib.TREE_VERSION then
            result.error = "preset-unknown-version"
            return result
        end
        data = data.nodes
    else
        data = { data or false }
    end
    local names, seen, room, last = {}, {}, lib.room(controller), nil
    for i, preset in ipairs(controller.presets) do names[i] = preset end
    --- @return table|nil node
    local function node_of(entry, depth)
        if type(entry) == "table" and type(entry.children) == "table" and depth <= lib.MAX_DEPTH then
            local children = {}
            for _, child in ipairs(entry.children) do children[#children + 1] = node_of(child, depth + 1) end
            if entry.children[1] and not children[1] then return nil end -- (nothing in it could be read)
            local name = tree_lib.clean_name(type(entry.name) == "string" and entry.name or "")
            return { name = name ~= "" and name or "Imported", children = children }
        end
        if result.imported >= room then
            result.full = true
            return nil
        end
        local preset, missing = lib.from_data(entry, make_layer)
        if not preset then
            result.error = result.error or ("preset-" .. missing)
            return nil
        end
        for _, item in ipairs(missing --[[@as string[] ]]) do
            if not seen[item] then seen[item], result.missing[#result.missing + 1] = true, item end
        end
        preset.name = lib.unique_name(names, preset.name)
        names[#names + 1], last = preset, preset
        result.imported = result.imported + 1
        return preset
    end
    local folder, first = tree.folder(controller), nil
    for _, entry in ipairs(data) do
        local node = node_of(entry, 1)
        if node then
            if node.children then node.name = tree.free_name(controller, folder, node.name) end
            local id = tree.insert(controller, node, folder)
            first = first or id
        end
    end
    if first then
        sync(controller, last)
        lib.mark(controller, first)
    elseif not result.full then
        result.error = result.error or "preset-not-a-preset"
    end
    return result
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
function lib.make_layer(idx, item, quality)
    local prototype = prototypes.item[item]
    if not prototype or not (prototype.place_result or prototype.place_as_tile_result) then return nil end
    if not prototypes.quality[quality] then quality = "normal" end
    local ok, layer = pcall(registry.new_layer, idx, item, quality)
    if not ok or registry.type_of(layer).hidden then return nil end
    return layer
end

--- The built-in presets (scripts/builtin_presets.lua), as presets; ones that
--- can't be read are left out.
--- @param list table[]|nil  # default: those outside the release showcase
--- @return Preset[]
function lib.builtin(list)
    local out = {}
    for _, entry in ipairs(list or builtin_presets) do
        local data = deep_copy(entry) -- (from_data writes to it)
        data.format, data.version = lib.FORMAT, lib.VERSION
        local preset = lib.from_data(data, lib.make_layer)
        if preset then out[#out + 1] = preset end
    end
    return out
end

--- Add the built-in presets, in a folder of their own; the selection stays.
--- @param controller Controller
function lib.add_builtin(controller)
    local root = controller.preset_nodes[lib.ROOT]
    local folder = { name = tree.free_name(controller, root, "Built-in"), children = {} }
    controller.builtin_folder = tree.insert(controller, folder, root)
    for _, preset in ipairs(lib.builtin()) do
        preset.name = lib.unique_name(controller.presets, preset.name)
        tree.insert(controller, preset, folder)
        sync(controller)
    end
end

--- A folder in another one by its name, made if there's none.
--- @param controller Controller
--- @param parent PresetNode
--- @param name string
--- @return PresetNode
local function folder_in(controller, parent, name)
    for _, id in ipairs(parent.children) do
        local node = controller.preset_nodes[id]
        if node.children and node.name == name then return node end
    end
    return controller.preset_nodes[tree.insert(controller, { name = name, children = {} }, parent)]
end

--- Add the presets showing what each release brought, those not given before, in the
--- folder of built-in presets (not once that's deleted); the selection stays.
--- @param controller Controller
function lib.give_showcase(controller)
    local builtin = controller.preset_nodes[controller.builtin_folder]
    if not builtin then return end
    controller.showcase_given = controller.showcase_given or {}
    for _, release in ipairs(builtin_presets.showcase) do
        if not controller.showcase_given[release.version] then
            controller.showcase_given[release.version] = true
            local folder = folder_in(controller, folder_in(controller, builtin, "release showcase"), release.version)
            for _, preset in ipairs(lib.builtin(release.presets)) do
                preset.name = lib.unique_name(controller.presets, preset.name)
                tree.insert(controller, preset, folder)
                sync(controller)
            end
        end
    end
end

--- Give the built-in presets a player got before there were descriptions theirs: those
--- still in the built-in folder under their name (or numbered, as add_builtin does).
--- @param controller Controller
function lib.describe_builtin(controller)
    local folder = controller.builtin_folder
    if not controller.preset_nodes[folder] then return end
    local descriptions = {}
    local function read(list)
        for _, preset in ipairs(lib.builtin(list)) do descriptions[preset.name] = preset.description end
    end
    read()
    for _, release in ipairs(builtin_presets.showcase) do read(release.presets) end
    tree.each(controller, function(preset)
        if preset.description == nil then
            preset.description = descriptions[preset.name] or descriptions[preset.name:gsub(" %d+$", "")]
        end
    end, folder)
end

--- Add the presets of an export string (encoded, or plain JSON).
--- @param controller Controller
--- @param text string
--- @return PresetImport
function lib.import(controller, text)
    return lib.import_data(controller, export_string.decode(text), lib.make_layer)
end

return lib
