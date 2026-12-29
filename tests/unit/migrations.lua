---@diagnostic disable: undefined-global, lowercase-global
-- Storage migrations: runs the files in migrations/ the way the game does (each
-- file once, in lexicographic file name order, then on_configuration_changed) on
-- hand-made storage, outside Factorio.
--   lua5.4 tests/unit/migrations.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local state = require("scripts.state")
local registry = require("scripts.layers.registry")
state.with_builtin_presets = false -- (on in their own part)

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

-- The parts of the game API that migrations and state.lua use.
local cleared, destroyed = 0, 0
script = { mod_name = "Bezierio", active_mods = {} }
rendering = { clear = function() cleared = cleared + 1 end }
local screen = {}
local NAUVIS = { valid = true, name = "nauvis" }
game = { tick = 0, players = { { index = 1, gui = { screen = screen }, surface = NAUVIS } }, surfaces = { NAUVIS } }
game.get_player = function(i) return game.players[i] end
-- (a destroyed window is gone from the screen, as in the game)
screen.bezierio_window = { destroy = function() destroyed = destroyed + 1; screen.bezierio_window = nil end }
prototypes = {
    entity = {
        ["stone-wall"] = { type = "wall", tile_width = 1, tile_height = 1 },
        ["small-electric-pole"] = {
            type = "electric-pole", tile_width = 1, tile_height = 1,
            get_max_wire_distance = function() return 7.5 end,
            get_supply_area_distance = function() return 2.5 end,
        },
        ["laser-turret"] = { type = "electric-turret", tile_width = 2, tile_height = 2, electric_energy_source_prototype = {} },
        ["gate"] = { type = "gate", name = "gate", tile_width = 1, tile_height = 1 },
        ["small-lamp"] = { type = "lamp", tile_width = 1, tile_height = 1, electric_energy_source_prototype = {} },
    },
    get_entity_filtered = function() return {} end,
    tile = {},
    get_item_filtered = function() return { ["stone-wall"] = true } end,
}

--- migrations/*.lua in the game's order.
local function migration_files()
    local files = {}
    local list = io.popen('ls "' .. helpers.repo .. '/migrations"')
    for name in list:lines() do
        if name:match("%.lua$") then table.insert(files, name) end
    end
    list:close()
    table.sort(files) -- byte-wise, as the game does
    return files
end
local FILES = migration_files()

--- Load a save: apply every migration file; the next tick or event finishes the
--- upgrade (the game doesn't raise on_configuration_changed for migrations alone).
local function load_save()
    for _, name in ipairs(FILES) do dofile(helpers.repo .. "/migrations/" .. name) end
    state.ensure_rebuilt()
    check(storage.rebuild_needed == nil, "rebuilt once")
end

check(table.concat(FILES, " ") == "0.2.0.lua 0.2.4.lua 0.4.0.lua 0.4.0b.lua", "the shipped migrations: " .. table.concat(FILES, " "))

-- When a release changes the storage layout (schema N -> N+1), add its file to
-- migrations/ (named after that release) and a case here:
--   storage = <data as schema N wrote it>
--   load_save()
--   check(storage.schema_version == state.SCHEMA_VERSION and <the converted data>, "N -> N+1: ...")
-- and the same in tests/bezierio-migration-fixture (a real save, tests/migrate-save.sh).

--- A new controller as schemas up to 11 had it: presets in a list, no folders.
local function flat_presets(c)
    for _, preset in ipairs(c.presets) do preset.id, preset.parent = nil, nil end
    c.preset_nodes, c.next_preset_node = nil, nil
    return c
end

--- A new controller as schemas up to 10 had it: one curve, its toggles in ui.
local function single_curve(c)
    c.curve, c.revision, c.redraw = c.draft.curve, 1, true
    c.ui.draw_curve, c.ui.preview_build = false, false
    c.nodes, c.next_node, c.queue, c.draft = nil, nil, nil, nil
    return flat_presets(c)
end

-- 0.1.x data (no schema version, old shape) is discarded
cleared, destroyed = 0, 0
screen.bezierio_window = { destroy = function() destroyed = destroyed + 1; screen.bezierio_window = nil end }
storage = { controllers = { [1] = { foo = 1 } }, curve_projectors = { 1, 2 } }
load_save()
check(storage.schema_version == state.SCHEMA_VERSION and next(storage.controllers) == nil, "0.1 data discarded")
check(storage.curve_projectors == nil, "0.1 tables removed")
check(cleared > 0 and destroyed == 1, "0.1 drawings and window removed")

-- 9 -> 10: lamp layers' named colours become RGB (0..255), "default" white; the
-- rainbow becomes the cyclic colormap "rainbow", its length the cycle length
do
    local function lamp(idx, color)
        return { idx = idx, type = "lamp", name = "small-lamp", placed_by = "small-lamp", quality = "normal", size = 1,
            offset = 0, spacing = 6, color = color, rainbow_length = 40 }
    end
    storage = {}
    state.init()
    storage.controllers[1] = state.new_controller()
    storage.controllers[1].presets = { {
        name = "lamps",
        layers = { [0] = lamp(0, "red"), [1] = lamp(1, "default"), [-1] = lamp(-1, "rainbow"), [2] = lamp(2, "sky") },
    } }
    storage.controllers[1].ui.preset_index = 1
    storage.controllers[1].ui.editing = { idx = 2, backup = lamp(2, "crimson") }
    single_curve(storage.controllers[1])
    storage.schema_version = 9
    load_save()
    local layers = storage.controllers[1].presets[1].layers
    local function rgb(layer) return string.format("%s %s,%s,%s", layer.color, layer.color_red, layer.color_green, layer.color_blue) end
    check(storage.schema_version == state.SCHEMA_VERSION, "9 -> 10: at the current version")
    check(rgb(layers[0]) == "rgb 255,26,26", "9 -> 10: red as RGB: " .. rgb(layers[0]))
    check(rgb(layers[1]) == "rgb 255,255,255", "9 -> 10: the lamp's own colour as white: " .. rgb(layers[1]))
    check(rgb(layers[2]) == "rgb 89,179,255", "9 -> 10: sky blue as RGB: " .. rgb(layers[2]))
    check(layers[-1].type == "lamp" and layers[-1].color == "cyclic" and layers[-1].cyclic_colormap == "rainbow"
        and layers[-1].cycle_length == 40 and layers[-1].cycle_phase == 0, "9 -> 10: the rainbow as a cyclic colormap")
    check(layers[-1].rainbow_length == nil and layers[0].rainbow_length == nil, "9 -> 10: rainbow_length gone")
    check(layers[0].spacing == 6 and layers[0].always_on ~= true, "9 -> 10: the rest kept, not always on")
end

-- 10 -> 11: the one curve becomes a drawing with the toggles, preset and surface it had
do
    storage = {}
    state.init()
    for i = 1, 4 do
        local c = state.new_controller()
        c.presets[2] = { name = "Second", layers = { [0] = c.presets[1].layers[0] } }
        c.ui.preset_index = 2
        storage.controllers[i] = single_curve(c)
    end
    local c = storage.controllers
    c[1].curve.points = { { x = 1, y = 1 }, { x = 5, y = 1 } }
    c[1].ui.draw_curve, c[1].ui.preview_build, c[1].ui.selected_point = true, true, 2
    local trail = { strokes = {}, for_points = {} }
    c[1].ui.trail = trail
    -- (the spline has points, the type shown doesn't: still a drawing, or they'd be lost)
    c[2].curve.points, c[2].curve.kind = { { x = 1, y = 1 } }, "circle"
    -- (a shape just begun: only its tab has the point)
    c[4].curve.kind = "circle"
    c[4].curve.definitions = { circle = { values = { radius = { center = { x = 3, y = 3 } } } } }
    storage.schema_version = 10
    load_save()
    local d = c[1].nodes[2]
    check(storage.schema_version == state.SCHEMA_VERSION, "10 -> 11: at the current version")
    check(c[1].ui.drawing == 2 and c[1].nodes[1].children[1] == 2 and d.parent == 1 and c[1].next_node == 3, "10 -> 11: one drawing in the root, selected")
    check(#d.curve.points == 2 and d.draw and d.preview and d.surface == NAUVIS and c[1].ui.selected_point == 2, "10 -> 11: its curve, toggles, surface and picked point")
    check(d.trail == trail and c[1].ui.trail == nil, "10 -> 11: the strokes drawn are the drawing's")
    check(d.preset == c[1].presets[2], "10 -> 11: it uses the preset that was selected")
    check(c[1].curve == nil and c[1].revision == nil and c[1].ui.draw_curve == nil and c[1].draft == nil, "10 -> 11: the old fields gone")
    check(d.work.plan == nil and d.queued and c[1].queue[1] == 2, "10 -> 11: planned and drawn again")
    check(c[2].nodes[2] and not c[2].nodes[2].draw and #c[2].nodes[2].curve.points == 1, "10 -> 11: another type's points kept, Draw still off")
    check(c[3].ui.drawing == nil and #c[3].nodes[1].children == 0 and c[3].draft.draw and state.drawing(3) == c[3].draft, "10 -> 11: an empty curve is the next drawing")
    check(c[4].nodes[2] ~= nil, "10 -> 11: a shape just begun is a drawing")
end

-- 11 -> 12: the presets go in a tree, side by side, in their order
do
    storage = {}
    state.init()
    local c = state.new_controller()
    c.presets[2] = { name = "Hidden", hidden = true, layers = { [0] = c.presets[1].layers[0] } }
    c.presets[3] = { name = "Third", layers = { [0] = c.presets[1].layers[0] } }
    c.ui.preset_index, c.ui.manager_rename = 2, 3
    storage.controllers[1] = flat_presets(c)
    storage.schema_version = 11
    load_save()
    check(storage.schema_version == state.SCHEMA_VERSION, "11 -> 12: at the current version")
    local root = c.preset_nodes[1]
    check(#root.children == 3 and c.next_preset_node == 5 and #c.presets == 3, "11 -> 12: three presets in the root folder")
    for i, id in ipairs(root.children) do
        check(c.preset_nodes[id] == c.presets[i] and c.presets[i].id == id and c.presets[i].parent == 1, "11 -> 12: preset " .. i .. " in its place")
    end
    check(c.ui.preset_index == 2 and c.presets[2].hidden and c.ui.manager_rename == nil, "11 -> 12: the selected one hidden, still selected")
    require("scripts.presets").new(c)
    check(#c.presets == 4 and c.preset_nodes[5] == c.presets[4], "11 -> 12: and another added")
end

-- The built-in presets, in a folder: all a new player gets; beside their own for a
-- player from before it, once
do
    local presets = require("scripts.presets")
    local builtin = presets.builtin
    -- (reading the real ones needs the game: tests/run.sh layers, tests/migrate-save.sh)
    presets.builtin = function(list)
        if list then return { { name = "shown", layers = { [0] = registry.new_empty(0) } } } end
        return { { name = "wall", layers = { [0] = registry.new_empty(0) } }, { name = "rail", layers = { [0] = registry.new_empty(0) } } }
    end
    local function outline(c, id)
        local out = {}
        for i, child in ipairs(c.preset_nodes[id or 1].children) do
            local node = c.preset_nodes[child]
            out[i] = node.name .. (node.children and "[" .. outline(c, child) .. "]" or "")
        end
        return table.concat(out, ",")
    end
    storage = {}
    state.init()
    local old = state.new_controller()
    old.presets[2] = { name = "wall", layers = { [0] = registry.new_empty(0) } }
    old.ui.preset_index = 2
    storage.controllers[1] = flat_presets(old)
    storage.schema_version = 11
    state.with_builtin_presets = true
    load_save()
    check(outline(old) == "Default,wall,Built-in[wall 2,rail,release showcase[v0.5.0[shown]]]" and old.ui.preset_index == 2 and #old.presets == 5, "built-in presets beside a player's own: " .. outline(old))
    state.on_configuration_changed()
    check(outline(old) == "Default,wall,Built-in[wall 2,rail,release showcase[v0.5.0[shown]]]", "given once: " .. outline(old))
    -- a player who has the folder from before there was a showcase, or from before a release
    local builtin_folder = old.preset_nodes[old.builtin_folder]
    presets.delete(old, builtin_folder.children[3])
    state.on_configuration_changed()
    check(outline(old) == "Default,wall,Built-in[wall 2,rail]", "the showcase deleted, it stays deleted: " .. outline(old))
    old.showcase_given = nil
    state.on_configuration_changed()
    check(outline(old) == "Default,wall,Built-in[wall 2,rail,release showcase[v0.5.0[shown]]]" and old.ui.preset_index == 2, "a release not shown yet: added, the selection stays: " .. outline(old))
    presets.delete(old, old.builtin_folder)
    state.on_configuration_changed()
    check(outline(old) == "Default,wall", "deleted, they stay deleted: " .. outline(old))
    old.showcase_given = nil
    state.on_configuration_changed()
    check(outline(old) == "Default,wall", "nor do later releases bring the folder back: " .. outline(old))

    local new = state.new_controller()
    check(outline(new) == "Built-in[wall,rail,release showcase[v0.5.0[shown]]]" and new.draft.preset == new.presets[1] and new.presets[1].name == "wall", "a new player: just the folder: " .. outline(new))
    presets.builtin = function() return {} end
    new = state.new_controller()
    check(#new.presets == 1 and new.draft.preset.name == "Default", "none could be read: a preset all the same")
    presets.builtin, state.with_builtin_presets = builtin, false
end

-- New game: on_init, then the game runs every migration file. Nothing may change.
storage = {}
state.init()
storage.controllers[4] = state.new_controller()
game.players[4] = { index = 4, gui = { screen = {} }, surface = NAUVIS }
state.curve(4).points = { { x = 1, y = 1 }, { x = 2, y = 2 } }
state.changed(4)
storage.controllers[4].ui.selected_point = 2
local before = helpers.canonical_table(storage)
for _, name in ipairs(FILES) do dofile(helpers.repo .. "/migrations/" .. name) end
check(helpers.canonical_table(storage) == before, "migrations do nothing on current data")
check(storage.schema_version == state.SCHEMA_VERSION, "fresh storage at the current version")

-- Current data keeps its contents through a configuration change
state.on_configuration_changed()
check(state.curve(4).points[2].x == 2 and storage.controllers[4].ui.selected_point == 2, "current data kept")
state.curve(4).kind = "polygon"
state.on_configuration_changed()
check(storage.controllers[4].ui.selected_point == nil, "a shape's selection (a handle number before 0.2.7) dropped")

-- Saves from before the release (0.2 development builds, older schemas): reset.
storage = { schema_version = 5, controllers = { [1] = { x = 1 } }, sprites = {} }
load_save()
state.on_configuration_changed()
check(next(storage.controllers) == nil and storage.schema_version == state.SCHEMA_VERSION, "pre-release dev data reset")

-- Data from a newer version is discarded rather than misread. (Going back to an
-- older mod version changes the mod version, so the game raises on_configuration_changed.)
storage = { schema_version = state.SCHEMA_VERSION + 1, controllers = { [1] = { x = 1 } }, sprites = {} }
for _, name in ipairs(FILES) do dofile(helpers.repo .. "/migrations/" .. name) end
state.on_configuration_changed()
check(next(storage.controllers) == nil and storage.schema_version == state.SCHEMA_VERSION, "newer data discarded")

print(string.format("%d/%d migration checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
