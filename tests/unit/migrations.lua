---@diagnostic disable: undefined-global, lowercase-global
-- Storage migrations: runs the files in migrations/ the way the game does (each
-- file once, in lexicographic file name order, then on_configuration_changed) on
-- hand-made storage, outside Factorio.
--   lua5.4 tests/unit/migrations.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local state = require("scripts.state")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

-- The parts of the game API that migrations and state.lua use.
local cleared, destroyed = 0, 0
script = { mod_name = "Bezierio" }
rendering = { clear = function() cleared = cleared + 1 end }
local screen = {}
game = { players = { { index = 1, gui = { screen = screen } } } }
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

check(table.concat(FILES, " ") == "0.2.0.lua 0.2.4.lua", "the shipped migrations: " .. table.concat(FILES, " "))

-- When a release changes the storage layout (schema N -> N+1), add its file to
-- migrations/ (named after that release) and a case here:
--   storage = <data as schema N wrote it>
--   load_save()
--   check(storage.schema_version == state.SCHEMA_VERSION and <the converted data>, "N -> N+1: ...")
-- and the same in tests/bezierio-migration-fixture (a real save, tests/migrate-save.sh).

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

-- New game: on_init, then the game runs every migration file. Nothing may change.
storage = {}
state.init()
storage.controllers[4] = state.new_controller()
storage.controllers[4].curve.points = { { x = 1, y = 1 }, { x = 2, y = 2 } }
storage.controllers[4].ui.selected_point = 2
local before = helpers.canonical_table(storage)
for _, name in ipairs(FILES) do dofile(helpers.repo .. "/migrations/" .. name) end
check(helpers.canonical_table(storage) == before, "migrations do nothing on current data")
check(storage.schema_version == state.SCHEMA_VERSION, "fresh storage at the current version")

-- Current data keeps its contents through a configuration change
state.on_configuration_changed()
check(storage.controllers[4].curve.points[2].x == 2 and storage.controllers[4].ui.selected_point == 2, "current data kept")
storage.controllers[4].curve.kind = "polygon"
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
