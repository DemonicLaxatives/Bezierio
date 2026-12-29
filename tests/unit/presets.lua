---@diagnostic disable: undefined-global
-- Presets (scripts/presets.lua): the list and its folders, and the export data round trip.
--   lua5.4 tests/unit/presets.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local presets = require("scripts.presets")
local registry = require("scripts.layers.registry")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

local function wall(idx) return { idx = idx, type = "wall", name = "stone-wall", placed_by = "stone-wall", quality = "normal", size = 1, offset = 0, checkerboard = 0, radius = 1 } end
local function pole(idx) return { idx = idx, type = "electric-pole", name = "small-electric-pole", placed_by = "small-electric-pole", quality = "rare", size = 1, offset = 0, wire_distance = 7, reach = 2, spacing = 6, red_wire = false, green_wire = false } end

local function lamp(idx) return { idx = idx, type = "lamp", name = "small-lamp", placed_by = "small-lamp", quality = "normal", size = 1, offset = 0, spacing = 4,
    color = "rgb", color_red = 255, color_green = 255, color_blue = 255, cyclic_colormap = "rainbow", cycle_length = 64, cycle_phase = 0,
    stretched_colormap = "viridis", always_on = false } end

--- What the GUI picker makes for an item (registry.new_layer without prototypes).
local KNOWN = { ["stone-wall"] = wall, ["small-electric-pole"] = pole, ["small-lamp"] = lamp }
local function make_layer(idx, item, quality)
    local maker = KNOWN[item]
    if not maker then return nil end
    local layer = maker(idx)
    layer.quality = quality
    return layer
end

local function list(...)
    local ctl = { ui = { preset_index = 1 }, presets = {} }
    for i, name in ipairs({ ... }) do ctl.presets[i] = { name = name, layers = { [0] = wall(0) } } end
    presets.init(ctl)
    return ctl
end
local function names(ctl)
    local out = {}
    for i, p in ipairs(ctl.presets) do out[i] = p.name .. (p.hidden and "*" or "") end
    return table.concat(out, ",")
end
--- The node of a preset or folder by name.
local function id(ctl, name)
    for i, node in pairs(ctl.preset_nodes) do
        if node.name == name and i ~= presets.ROOT then return i end
    end
    error("no " .. name)
end
--- The tree in one line: Name, Folder[...]
local function outline(ctl, at)
    local out = {}
    for i, child in ipairs(ctl.preset_nodes[at or presets.ROOT].children) do
        local node = ctl.preset_nodes[child]
        check(node.id == child and node.parent == (at or presets.ROOT), "ids and parents fit: " .. node.name)
        out[i] = node.name .. (node.hidden and "*" or "") .. (node.children and "[" .. outline(ctl, child) .. "]" or "")
    end
    return table.concat(out, ",")
end

-- What a player adds stays out of the folder of built-in presets, and folders in it
do
    local c = list("Mine", "Wall", "Rail")
    local root = c.preset_nodes[presets.ROOT]
    c.builtin_folder = presets.new_folder(c)
    presets.rename(c, c.builtin_folder, "Built-in")
    presets.place(c, id(c, "Wall"), c.builtin_folder, true)
    c.ui.preset_node = root.id
    local inner = presets.new_folder(c)
    presets.rename(c, inner, "Inner")
    presets.place(c, inner, c.builtin_folder, true)
    presets.place(c, id(c, "Rail"), inner, true)
    local builtin = "Mine,Built-in[Wall,Inner[Rail]]"
    check(outline(c) == builtin, "dragged in: " .. outline(c))
    presets.select(c, 2)
    check(presets.new(c) and outline(c) == builtin .. ",Preset", "a new one, a built-in one marked: " .. outline(c))
    presets.select(c, 3)
    check(presets.duplicate(c) and outline(c) == builtin .. ",Preset,Rail 2" and presets.selected(c).name == "Rail 2", "a copy: " .. outline(c))
    presets.mark(c, c.builtin_folder)
    presets.new_folder(c)
    check(outline(c) == builtin .. ",Preset,Rail 2,Folder[]", "a folder: " .. outline(c))
    presets.mark(c, inner)
    presets.import_data(c, { format = "bezierio-preset", version = 1, name = "Got", layers = {} }, make_layer)
    check(outline(c) == builtin .. ",Preset,Rail 2,Folder[],Got", "an import: " .. outline(c))
    presets.copy(c, inner)
    check(outline(c) == builtin .. ",Preset,Rail 2,Folder[],Got,Inner[Rail 3]", "a folder's copy: " .. outline(c))
end

-- duplicate / rename / select / delete
local c = list("Default")
check(presets.duplicate(c) and #c.presets == 2 and c.ui.preset_index == 2 and c.presets[2].name == "Default 2", "copy selected, named uniquely")
c.presets[2].layers[0].radius = 5
check(c.presets[1].layers[0].radius == 1, "copy is independent")
local second = c.presets[2].id
check(presets.rename(c, second, "  Walls\n ") and c.presets[2].name == "Walls", "rename trims")
check(not presets.rename(c, second, "   ") and c.presets[2].name == "Walls", "empty name refused")
check(presets.rename(c, second, string.rep("x", 100)) and #c.presets[2].name == 40, "long name cut")
check(presets.select(c, 1) and c.ui.preset_index == 1 and c.ui.preset_node == c.presets[1].id and not presets.select(c, 7), "select: its row marked")
check(presets.delete(c, c.presets[1].id) and #c.presets == 1 and c.ui.preset_index == 1, "delete the first, the next becomes selected")
check(not presets.delete(c, c.presets[1].id), "the last preset stays")
c = list("Default")
for _ = 1, presets.MAX_PRESETS + 3 do presets.duplicate(c) end
check(#c.presets == presets.MAX_PRESETS and not presets.new(c), "list capped")

-- The built-in folder's presets don't count towards the limit
do
    local one = { format = "bezierio-preset", version = 1, name = "Got", layers = {} }
    c.builtin_folder = presets.new_folder(c)
    presets.place(c, c.presets[1].id, c.builtin_folder, true)
    presets.place(c, c.presets[1].id, c.builtin_folder, true)
    check(presets.room(c) == 2, "two built-in: room for two more, not " .. presets.room(c))
    check(presets.copy(c, c.builtin_folder) and presets.room(c) == 0, "a copy of them counts")
    check(not presets.new(c) and not presets.copy(c, c.presets[1].id) and presets.import_data(c, one, make_layer).full, "then it's full")
    check(presets.delete(c, c.preset_nodes[c.builtin_folder].children[1]) and presets.room(c) == 0, "a built-in one deleted: no room gained")
    check(presets.delete(c, c.presets[#c.presets].id) and presets.room(c) == 1, "another deleted: room for one")
    local two = { format = "bezierio-presets", version = 1, nodes = { one, one } }
    local got = presets.import_data(c, two, make_layer)
    check(got.imported == 1 and got.full and presets.room(c) == 0, "an import fills what's left")
    presets.delete(c, c.builtin_folder)
    check(presets.room(c) == 0 and not presets.new(c), "the built-in folder deleted: no room gained")
end

-- the preset manager: reorder, copy in place, hide, delete
c = list("A", "B", "C", "D")
c.ui.preset_index = 2
check(presets.place(c, id(c, "B"), id(c, "C")) and names(c) == "A,C,B,D" and c.ui.preset_index == 3, "move down: the selection goes along")
check(presets.place(c, id(c, "C"), id(c, "A")) and names(c) == "C,A,B,D" and c.ui.preset_index == 3, "moving another past it keeps the selected one")
check(not presets.place(c, id(c, "D"), presets.ROOT) and names(c) == "C,A,B,D", "the last one, to the end: nothing changes")
check(presets.copy(c, id(c, "C")) and names(c) == "C,C 2,A,B,D" and c.ui.preset_index == 4, "copy goes right after, the selection stays on its preset")
c.presets[2].layers[0].radius = 7
check(c.presets[1].layers[0].radius == 1, "the copy is independent")

c = list("A", "B", "C")
check(presets.set_hidden(c, id(c, "B"), true) and names(c) == "A,B*,C" and c.ui.preset_index == 1, "hide another")
check(not presets.set_hidden(c, id(c, "B"), true) and not presets.set_hidden(c, id(c, "A"), false), "nothing to change")
check(table.concat(presets.visible(c), ",") == "1,3" and table.concat(presets.listed(c), ",") == "1,3", "visible indices")
check(not presets.select(c, 2) and c.ui.preset_index == 1, "a hidden preset can't be selected")
check(presets.set_hidden(c, id(c, "A"), true) and c.ui.preset_index == 1 and names(c) == "A*,B*,C", "hide the selected: it stays selected (its drawing uses it)")
check(table.concat(presets.visible(c), ",") == "3" and table.concat(presets.listed(c), ",") == "1,3", "... and listed")
check(not presets.can_hide(c, id(c, "C")) and not presets.set_hidden(c, id(c, "C"), true) and names(c) == "A*,B*,C", "the last shown one can't be hidden")
check(presets.set_hidden(c, id(c, "B"), false) and names(c) == "A*,B,C", "shown again")
check(presets.select(c, 3) and table.concat(presets.listed(c), ",") == "2,3", "another selected: a hidden one isn't listed any more")
check(presets.copy(c, id(c, "A")) and names(c) == "A*,A 2,B,C" and c.ui.preset_index == 4, "a copy of a hidden preset is shown")

c = list("A", "B", "C", "D")
c.presets[3].hidden, c.ui.preset_index = true, 4
check(presets.delete(c, id(c, "A")) and names(c) == "B,C*,D" and c.ui.preset_index == 3, "delete before the selected one")
check(presets.delete(c, id(c, "D")) and names(c) == "B,C*" and c.ui.preset_index == 1, "delete the selected: the one before it is hidden, the nearest shown one")
c = list("A", "B", "C")
c.presets[1].hidden, c.presets[2].hidden, c.ui.preset_index = true, true, 3
check(presets.delete(c, id(c, "C")) and names(c) == "A*,B" and c.ui.preset_index == 2, "delete the only shown one: the one before it is shown and selected")
check(presets.delete(c, id(c, "A")) and names(c) == "B" and not presets.delete(c, id(c, "B")), "the last preset stays")

-- folders
c = list("A", "B", "C")
local f = presets.new_folder(c)
check(outline(c) == "A,B,C,Folder[]" and c.ui.preset_node == f, "a folder, marked")
check(presets.new(c) and outline(c) == "A,B,C,Folder[Preset]" and c.ui.preset_index == 4, "a new preset goes in it, selected")
presets.place(c, id(c, "C"), id(c, "Preset")) -- (from above: after it)
presets.place(c, id(c, "C"), id(c, "Preset"))
check(outline(c) == "A,B,Folder[C,Preset]" and names(c) == "A,B,C,Preset" and c.ui.preset_index == 4, "moved into it")
presets.place(c, f, id(c, "B"))
check(outline(c) == "A,Folder[C,Preset],B" and names(c) == "A,C,Preset,B" and c.ui.preset_index == 3, "the list keeps the tree's order, the selection its preset")
check(presets.set_hidden(c, f, true) and table.concat(presets.visible(c), ",") == "1,4" and table.concat(presets.listed(c), ",") == "1,3,4", "a hidden folder hides what's in it, not the selected one")
check(not presets.select(c, 2) and not presets.shown(c, c.presets[2]) and not c.presets[2].hidden, "... which keeps its own eye")
presets.set_hidden(c, id(c, "A"), true)
check(not presets.can_hide(c, id(c, "B")), "the last one shown outside it can't be hidden")
presets.place(c, id(c, "B"), f, true)
check(outline(c) == "A*,Folder[C,Preset,B]" and #presets.visible(c) == 3, "moved into the hidden folder: one must stay shown, so the folder is")
local copy = presets.copy(c, f)
check(outline(c) == "A*,Folder[C,Preset,B],Folder 2[C 2,Preset 2,B 2]" and copy == id(c, "Folder 2"), "a folder copied, names of its own: " .. outline(c))
c.ui.preset_index = 3
check(presets.delete(c, f) and outline(c) == "A*,Folder 2[C 2,Preset 2,B 2]" and names(c):sub(1, 6) == "A*,C 2" and c.ui.preset_index == 2, "a folder deleted with the selected one: the nearest shown")
check(presets.delete(c, copy) and names(c) == "A" and c.ui.preset_index == 1, "the hidden one left is shown")
f = presets.new_folder(c)
presets.place(c, id(c, "A"), f, true)
check(outline(c) == "Folder[A]" and not presets.delete(c, f), "a folder with all there is can't be deleted")

-- a folder as export data, and back
c = list("A", "B")
f = presets.new_folder(c)
presets.rename(c, f, "Walls")
presets.place(c, id(c, "B"), f, true)
presets.new_folder(c)
presets.new(c)
c.ui.preset_node = presets.ROOT
local all, folder = presets.tree_to_data(c, presets.ROOT), presets.tree_to_data(c, f)
check(outline(c) == "A,Walls[B,Folder[Preset]]" and #all.nodes == 2 and #folder.nodes == 1 and folder.nodes[1].name == "Walls", "export data: " .. outline(c))
check(presets.tree_to_data(c, id(c, "B")).format == "bezierio-preset", "one preset: as it always was")
local result = presets.import_data(c, helpers.deepcopy(folder), make_layer)
check(outline(c) == "A,Walls[B,Folder[Preset]],Walls 2[B 2,Folder[Preset 2]]" and result.imported == 2 and not result.error
    and presets.selected(c).name == "Preset 2" and c.preset_nodes[c.ui.preset_node].name == "Walls 2", "a folder back, the last one selected: " .. outline(c))
c = list("A")
result = presets.import_data(c, helpers.deepcopy(all), make_layer)
check(outline(c) == "A,A 2,Walls[B,Folder[Preset]]" and result.imported == 3, "all of them: " .. outline(c))
c.ui.preset_node = id(c, "Walls")
result = presets.import_data(c, presets.to_data(c.presets[1]), make_layer)
check(outline(c) == "A,A 2,Walls[B,Folder[Preset],A 3]" and result.imported == 1, "a single preset, into the marked folder")
-- broken, or too many
result = presets.import_data(c, { format = "bezierio-presets", version = 1, nodes = { 5, { name = "X", children = { { hello = 1 } } }, presets.to_data(c.presets[1]) } }, make_layer)
check(result.imported == 1 and result.error == "preset-not-a-preset", "what can't be read is left out")
local before = outline(c)
check(presets.import_data(c, { format = "bezierio-presets", version = 2, nodes = {} }, make_layer).error == "preset-unknown-version", "newer version refused")
check(presets.import_data(c, nil, make_layer).error == "preset-not-a-preset" and presets.import_data(c, false, make_layer).error, "nothing decoded")
check(outline(c) == before, "nothing added then")
while presets.duplicate(c) do end
result = presets.import_data(c, helpers.deepcopy(all), make_layer)
check(result.full and result.imported == 0 and #c.presets == presets.MAX_PRESETS, "a full list stays as it is")
presets.delete(c, c.presets[1].id)
result = presets.import_data(c, helpers.deepcopy(all), make_layer)
check(result.full and result.imported == 1, "as many as fit")

local exported = presets.to_data({ name = "X", hidden = true, layers = { [0] = wall(0) } })
check(exported.hidden == nil, "hidden isn't exported")

-- export data round trip
local preset = { name = "Defence", layers = { [0] = wall(0), [1] = pole(1), [-1] = registry.new_empty(-1) } }
preset.layers[0].radius, preset.layers[0].checkerboard = 3, -2
preset.layers[1].spacing, preset.layers[1].offset, preset.layers[1].red_wire = 5, 2, true
preset.layers[-1].offset = 1
local data = presets.to_data(preset)
check(data.format == "bezierio-preset" and data.version == 1 and #data.layers == 3 and data.layers[1].idx == -1, "export data")
check(data.layers[3].wire_distance == nil and data.layers[3].size == nil, "derived values not exported")
local back, missing = presets.from_data(helpers.deepcopy(data), make_layer)
check(back and #missing == 0, "imported")
check(helpers.canonical_table(back.layers) == helpers.canonical_table(preset.layers), "round trip keeps every layer")
check(back.name == "Defence", "name kept")

-- Following the rails: new presets do; copied, exported and imported along
do
    local controller = list("Old")
    check(presets.follow(controller.presets[1]) == nil, "a preset from before the setting doesn't follow the rails")
    presets.new(controller)
    local new = presets.selected(controller)
    check(new.follow_rails == true and presets.follow(new) == presets.SMOOTHING.default and not presets.has_rails(new), "a new one does, smoothing by default")
    new.smoothing = 5
    presets.duplicate(controller)
    check(presets.selected(controller) ~= new and presets.follow(presets.selected(controller)) == 5, "copied")
    local got = presets.from_data(presets.to_data(new), make_layer)
    check(got and presets.follow(got) == 5, "exported and imported")
    check(back.follow_rails == nil and data.follow_rails == nil and data.smoothing == nil, "a string without it: doesn't")
    for given, want in pairs({ [99] = 6, [-3] = 0, [4.0] = 4, [2.5] = false, x = false }) do
        got = presets.from_data({ format = "bezierio-preset", version = 1, layers = {}, follow_rails = true, smoothing = given }, make_layer)
        check(presets.follow(got) == (want or presets.SMOOTHING.default), "smoothing " .. tostring(given) .. " imported as " .. tostring(presets.follow(got)))
    end
    check(presets.from_data({ format = "bezierio-preset", version = 1, layers = {}, follow_rails = "yes" }, make_layer).follow_rails == nil, "anything but true: doesn't")
end

-- Descriptions: copied, exported and imported along; the built-in presets' filled in
do
    local controller = list("Old")
    check(data.description == nil and presets.from_data(data, make_layer).description == nil, "a preset without one: none in its string")
    controller.presets[1].description = "What it's for"
    presets.duplicate(controller)
    check(presets.selected(controller).description == "What it's for", "description copied")
    local got = presets.from_data(presets.to_data(controller.presets[1]), make_layer)
    check(got and got.description == "What it's for", "description exported and imported")
    check(presets.clean_description("  a\nb \n") == "a\nb" and presets.clean_description("  ") == "" and presets.clean_description(5) == nil, "trimmed, line breaks kept, only texts")
    check(#presets.clean_description(("x"):rep(600)) == 500 and presets.clean_description("x" .. ("é"):rep(300)) == "x" .. ("é"):rep(249), "cut at 500 bytes, between characters")

    local c = list("railway", "Mine")
    c.builtin_folder = presets.new_folder(c)
    local inner = presets.new_folder(c)
    presets.place(c, inner, c.builtin_folder, true)
    for i, name in ipairs({ "railway 2", "wall", "own", "changed" }) do
        presets.new(c)
        presets.rename(c, presets.selected(c).id, name)
        presets.place(c, presets.selected(c).id, i == 1 and inner or c.builtin_folder, true)
    end
    c.preset_nodes[id(c, "wall")].description, c.preset_nodes[id(c, "changed")].description = "", "Changed"
    local builtin = presets.builtin
    presets.builtin = function(strings)
        return strings and {} or { { name = "railway", description = "R" }, { name = "wall", description = "W" }, { name = "changed", description = "C" } }
    end
    presets.describe_builtin(c)
    local function of(name) return c.preset_nodes[id(c, name)].description end
    check(of("railway 2") == "R" and of("railway") == nil, "filled in for the built-in one, numbered, not a player's own")
    check(of("wall") == "" and of("changed") == "Changed" and of("own") == nil, "not where cleared or written, nor for others in the folder")
    presets.delete(c, c.builtin_folder)
    presets.describe_builtin(c)
    presets.builtin = builtin
end

-- JSON gives floats and may drop or garble things
local float = helpers.deepcopy(data)
for _, entry in ipairs(float.layers) do entry.idx = entry.idx + 0.0; entry.offset = (entry.offset or 0) + 0.0 end
back = presets.from_data(float, make_layer)
check(back and back.layers[1] and back.layers[1].offset == 2 and math.type(back.layers[1].offset) == "integer", "float numbers accepted")

local odd = { format = "bezierio-preset", version = 1, name = 5, layers = {
    { idx = 0, item = "stone-wall", quality = "normal", radius = 99, checkerboard = "x" },
    { idx = 3, item = "gone-wall" },
    { idx = 0, item = "small-electric-pole" },    -- duplicate idx: ignored
    { idx = 1.5 }, { idx = 900 }, "junk",
} }
back, missing = presets.from_data(odd, make_layer)
check(back.layers[0].type == "wall" and back.layers[0].radius == 10 and back.layers[0].checkerboard == 0, "values clamped, wrong types ignored")
check(#missing == 1 and missing[1] == "gone-wall" and back.layers[3].type == "empty", "missing item -> empty layer, reported")
check(back.layers[1] and back.layers[2] and back.layers[1].type == "empty", "gaps filled with empty layers")
check(back.layers[900] == nil, "far layers dropped")
check(back.name == "Imported", "bad name replaced")

back = presets.from_data({ format = "bezierio-preset", version = 1, layers = { { idx = 2, item = "stone-wall" } } }, make_layer)
check(back.layers[0] and back.layers[0].type == "empty", "layer 0 always exists")

-- Strings from before red and green wire were separate
local old = presets.from_data({ format = "bezierio-preset", version = 1, layers = { { idx = 0, item = "small-electric-pole", connect_with_circuit_wires = true } } }, make_layer)
check(old.layers[0].red_wire == true and old.layers[0].green_wire == true, "old circuit wire setting becomes red and green")

-- Strings from before 0.2.4: lamps' named colours as RGB, the rainbow as the cyclic colormap
local lamps = presets.from_data({ format = "bezierio-preset", version = 1, layers = {
    { idx = 0, item = "small-lamp", color = "red" },
    { idx = 1, item = "small-lamp", color = "rainbow", rainbow_length = 40 },
    { idx = 2, item = "small-lamp", color = "default" },
    { idx = 3, item = "small-lamp", color = "stretched", stretched_colormap = "plasma" },
} }, make_layer)
local function rgb(l) return string.format("%s %d,%d,%d", l.color, l.color_red, l.color_green, l.color_blue) end
check(lamps and rgb(lamps.layers[0]) == "rgb 255,26,26", "old red: RGB " .. (lamps and rgb(lamps.layers[0]) or "?"))
check(lamps and lamps.layers[1].color == "cyclic" and lamps.layers[1].cyclic_colormap == "rainbow" and lamps.layers[1].cycle_length == 40,
    "old rainbow: the cyclic Rainbow, same length")
check(lamps and rgb(lamps.layers[2]) == "rgb 255,255,255", "old default: white")
check(lamps and lamps.layers[3].color == "stretched" and lamps.layers[3].stretched_colormap == "plasma", "current settings left alone")

local _, err = presets.from_data({ hello = 1 }, make_layer)
check(err == "not-a-preset", "not a preset")
_, err = presets.from_data({ format = "bezierio-preset", version = 2, layers = {} }, make_layer)
check(err == "unknown-version", "newer version refused")
_, err = presets.from_data(nil, make_layer)
check(err == "not-a-preset", "nothing decoded")

print(string.format("%d/%d preset checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
