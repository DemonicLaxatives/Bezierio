---@diagnostic disable: undefined-global
-- The spaced and scattered layer types: turret facing and footprints, ammo, lamp
-- colours, radar spacing, land mine density and wires.
--   lua5.4 tests/unit/layer_types.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local common = require("scripts.layers.common")
local registry = require("scripts.layers.registry")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

-- Directions: north 0, east 4, south 8, west 12 (map y points down)
check(common.direction({ x = 0, y = -1 }, 4) == 0 and common.direction({ x = 1, y = 0 }, 4) == 4
    and common.direction({ x = 0, y = 1 }, 4) == 8 and common.direction({ x = -1, y = 0 }, 4) == 12, "4 directions")
check(common.direction({ x = 1, y = -1 }, 8) == 2 and common.direction({ x = -1, y = 1 }, 8) == 10, "8 directions: diagonals")
check(common.direction({ x = 1, y = -0.9 }, 4) == 4 and common.direction({ x = 0.9, y = -1 }, 4) == 0, "nearest of 4")

local wall0 = { idx = 0, type = "wall", name = "wall", quality = "normal", radius = 1, checkerboard = 0, size = 1, offset = 0 }
local line = { { x = 0.5, y = 0.5 }, { x = 60.5, y = 0.5 } } -- runs east: layer 1's side is south

local function turret(idx, extra)
    local t = { idx = idx, type = "turret", name = "flamer", quality = "normal", size = 3, offset = 0, spacing = 6,
        turn_limited = true, directions = 4, tile_w = 2, tile_h = 3, facing = "outward", ammo_inventory = nil }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

local function of_layer(plan, idx)
    local out = {}
    for _, e in ipairs(plan.entities) do if e.layer == idx then table.insert(out, e) end end
    return out
end

local plan = helpers.plan(line, { [0] = wall0, [1] = turret(1), [-1] = turret(-1), [2] = turret(2, { facing = "inward" }) })
local south, north = of_layer(plan, 1), of_layer(plan, -1)
check(#south > 5 and #north > 5, "turrets on both sides")
local ok = true
for _, e in ipairs(south) do if e.direction ~= 8 then ok = false end end
check(ok, "layer 1 (south side) faces south")
ok = true
for _, e in ipairs(north) do if e.direction ~= 0 then ok = false end end
check(ok, "layer -1 faces north")
ok = true
for _, e in ipairs(of_layer(plan, 2)) do if e.direction ~= 0 then ok = false end end
check(ok, "inward faces the curve")
-- 2x3 facing south: 2 wide (whole-number x centre), 3 tall (half y centre)
ok = true
for _, e in ipairs(south) do
    if e.position.x ~= math.floor(e.position.x) or e.position.y == math.floor(e.position.y) then ok = false end
end
check(ok, "2x3 turret on its own grid")
-- facing east on a north-south line: 3 wide, 2 tall
local vplan = helpers.plan({ { x = 0.5, y = 0.5 }, { x = 0.5, y = 60.5 } }, { [0] = wall0, [-1] = turret(-1) })
ok = #of_layer(vplan, -1) > 5
for _, e in ipairs(of_layer(vplan, -1)) do
    if e.direction ~= 4 or e.position.x == math.floor(e.position.x) or e.position.y ~= math.floor(e.position.y) then ok = false end
end
check(ok, "rotated: 3 wide, 2 tall, facing east")
-- 8 directions: on a diagonal line, a 2x3 turret faces diagonally and stays on
-- the 3x3 square's grid (its diagonal footprint is that square minus corners)
local dplan = helpers.plan({ { x = 0.5, y = 0.5 }, { x = 60.5, y = 60.5 } }, { [0] = wall0, [1] = turret(1, { directions = 8 }) })
ok = #of_layer(dplan, 1) > 5
for _, e in ipairs(of_layer(dplan, 1)) do
    -- running south-east, layer 1's side is south-west
    if e.direction ~= 10 or e.position.x == math.floor(e.position.x) or e.position.y == math.floor(e.position.y) then ok = false end
end
check(ok, "diagonal: facing south-west, centred on the 3x3 grid")

-- turrets that turn all the way have no direction
local free = helpers.plan(line, { [0] = wall0, [1] = turret(1, { turn_limited = false, tile_w = 3, tile_h = 3 }) })
check(of_layer(free, 1)[1] and of_layer(free, 1)[1].direction == nil, "no direction for full-turn turrets")
-- the planner's own cells never overlap, even with the footprint shifted
local cells, overlap = {}, false
for _, e in ipairs(plan.entities) do
    local w, h = e.size, e.size
    if e.layer ~= 0 then w, h = (e.direction == 4 or e.direction == 12) and 3 or 2, (e.direction == 4 or e.direction == 12) and 2 or 3 end
    local x0, y0 = math.floor(e.position.x - w / 2 + 0.5), math.floor(e.position.y - h / 2 + 0.5)
    for dx = 0, w - 1 do for dy = 0, h - 1 do
        local k = (x0 + dx) .. "," .. (y0 + dy)
        if cells[k] then overlap = true end
        cells[k] = true
    end end
end
check(not overlap, "real footprints don't overlap")

-- Ammo
local gun = { idx = 1, type = "turret", name = "gun", quality = "normal", size = 2, offset = 0, spacing = 4,
    ammo_inventory = "turret_ammo", ammo = "magazine", ammo_count = 25 }
local ammo_plan = helpers.plan(line, { [0] = wall0, [1] = gun })
local first = of_layer(ammo_plan, 1)[1]
check(first and first.ammo and first.ammo.name == "magazine" and first.ammo.count == 25 and first.ammo.inventory == "turret_ammo", "ammo requested")

-- Lamps
local function lamps(color, extra)
    local layer = { idx = 1, type = "lamp", name = "lamp", quality = "normal", size = 1, offset = 0, spacing = 4, color = color }
    for k, v in pairs(extra or {}) do layer[k] = v end
    return helpers.plan(line, { [0] = wall0, [1] = layer })
end
local lamp_def = registry.types["lamp"]
local white = of_layer(lamps("rgb"), 1)[1]
check(white.color and white.color.r == 1 and white.color.g == 1 and white.color.b == 1, "RGB unset: white (255 each)")
check(white.always_on == nil, "not always on unless asked")
local red = of_layer(lamps("rgb", { color_red = 255, color_green = 51, color_blue = 0 }), 1)[1].color
check(red and red.r == 1 and red.g == 0.2 and red.b == 0, "one colour, from 0..255")
local lit = of_layer(lamps("rgb", { always_on = true }), 1)
check(#lit > 0 and lit[1].always_on == true and lit[#lit].always_on == true, "always on")
check(of_layer(lamps("cyclic", { cycle_length = 24, always_on = true }), 1)[1].always_on == true, "always on with a colormap")

-- Cyclic colormaps: the rainbow repeats every cycle length, from the phase on
local rainbow_layer = { cyclic_colormap = "rainbow", cycle_length = 24 }
local rainbow = of_layer(lamps("cyclic", rainbow_layer), 1)
local distinct = {}
for _, e in ipairs(rainbow) do distinct[string.format("%.2f,%.2f,%.2f", e.color.r, e.color.g, e.color.b)] = true end
local n = 0
for _ in pairs(distinct) do n = n + 1 end
check(n >= 6, "rainbow: colours change along the curve (" .. n .. ")")
check(rainbow[1].color.r == 1 and rainbow[1].color.g == 0 and rainbow[7].color.r == 1 and rainbow[7].color.g == 0, "rainbow repeats every 24 tiles (6 lamps)")
--- @param a Color
--- @param b Color
local function same(a, b) return math.abs(a.r - b.r) < 1e-9 and math.abs(a.g - b.g) < 1e-9 and math.abs(a.b - b.b) < 1e-9 end
local phased = of_layer(lamps("cyclic", { cyclic_colormap = "rainbow", cycle_length = 24, cycle_phase = 50 }), 1)
check(phased[1].color.r == 0 and phased[1].color.g == 1 and phased[1].color.b == 1, "phase 50: the first lamp cyan")
check(same(phased[4].color, rainbow[1].color) and same(phased[1].color, rainbow[4].color), "phase 50: half a cycle (3 lamps) along")
-- Every cyclic map closes up: the end of a cycle is its start, and nearby colours are near
for _, name in ipairs(lamp_def.CYCLIC) do
    local a, b = lamp_def.cyclic(name, 0), lamp_def.cyclic(name, 1 - 1e-9)
    local function step(c, d) return math.max(math.abs(c.r - d.r), math.abs(c.g - d.g), math.abs(c.b - d.b)) end
    local inside = 0
    for i = 0, 98 do inside = math.max(inside, step(lamp_def.cyclic(name, i / 100), lamp_def.cyclic(name, (i + 1) / 100))) end
    local seam = step(lamp_def.cyclic(name, 0.99), lamp_def.cyclic(name, 1))
    check(step(a, b) < 0.01 and seam <= inside + 1e-9 and inside < 0.2,
        "cyclic " .. name .. ": no seam (step there " .. string.format("%.3f", seam) .. ", largest elsewhere " .. string.format("%.3f", inside) .. ")")
end
-- (there and back: halfway is the sequential map's end)
local viridis_end = lamp_def.stretched("viridis", 1)
check(same(lamp_def.cyclic("viridis", 0.5), viridis_end) and same(lamp_def.cyclic("viridis", 0), lamp_def.stretched("viridis", 0)), "cyclic viridis: there and back")

-- Stretched colormaps: once over the whole curve, not repeating
local stretched_plan = of_layer(lamps("stretched", { stretched_colormap = "plasma", cycle_length = 8 }), 1)
check(#stretched_plan > 10, "stretched: lamps (" .. #stretched_plan .. ")")
local stretch_ok = true
for i, e in ipairs(stretched_plan) do
    -- (a straight 60-tile line: lamp i aimed at (i - 1) * 4 tiles)
    if not same(e.color, lamp_def.stretched("plasma", math.min(1, (i - 1) * 4 / 60))) then stretch_ok = false end
end
check(stretch_ok, "stretched: each lamp's colour from how far along the curve it is")
check(same(stretched_plan[1].color, lamp_def.stretched("plasma", 0)), "stretched: the first lamp at the map's start")
local last = stretched_plan[#stretched_plan].color
check(same(last, lamp_def.stretched("plasma", 1)) or #stretched_plan * 4 > 56, "stretched: the last lamp near the map's end")
check(not same(stretched_plan[1].color, stretched_plan[#stretched_plan].color), "stretched: no repeat (cycle length ignored)")
-- Every stretched map runs from its start to its end without jumps
for _, name in ipairs(lamp_def.STRETCHED) do
    local jump = 0
    for i = 0, 99 do
        local c, d = lamp_def.stretched(name, i / 100), lamp_def.stretched(name, (i + 1) / 100)
        jump = math.max(jump, math.abs(c.r - d.r), math.abs(c.g - d.g), math.abs(c.b - d.b))
    end
    check(jump < 0.1, "stretched " .. name .. ": smooth (largest step " .. string.format("%.3f", jump) .. ")")
end
-- A side layer on a bend: along still runs 0 to (nearly) 1
local bend = { { x = 0.5, y = 0.5 }, { x = 30.5, y = 0.5 }, { x = 30.5, y = 30.5 } }
local bent = of_layer(helpers.plan(bend, { [0] = wall0, [1] = { idx = 1, type = "lamp", name = "lamp", quality = "normal",
    size = 1, offset = 0, spacing = 4, color = "stretched", stretched_colormap = "viridis" } }), 1)
local bent_last = bent[#bent].color
local function dist(a, b) return math.abs(a.r - b.r) + math.abs(a.g - b.g) + math.abs(a.b - b.b) end
check(dist(bent_last, lamp_def.stretched("viridis", 1)) < dist(bent_last, lamp_def.stretched("viridis", 0.8)), "stretched on a bend: the last lamp near the end")

-- The colour preview: the RGB colour, the first lamps of a cycle, or the whole stretched map
local preview_field
for _, f in ipairs(lamp_def.fields) do if f.name == "color_preview" then preview_field = f end end
local one = preview_field.colors({ color = "rgb", color_red = 255, color_green = 51, color_blue = 0 })
check(#one == 1 and one[1].r == 1 and one[1].g == 0.2 and one[1].b == 0, "preview: the RGB colour")
local white_preview = preview_field.colors({ color = "rgb" })
check(#white_preview == 1 and white_preview[1].r == 1 and white_preview[1].g == 1 and white_preview[1].b == 1, "preview: white when unset")
--- Whether the preview shows the planned lamps' colours, in order.
local function preview_matches(layer, planned)
    local strip = preview_field.colors(layer)
    if #strip ~= lamp_def.PREVIEW_SEGMENTS then return false end
    for i = 1, math.min(#strip, #planned) do
        if not same(strip[i], planned[i].color) then return false end
    end
    return true
end
check(preview_matches({ color = "cyclic", cyclic_colormap = "rainbow", cycle_length = 24, spacing = 4 }, rainbow), "preview: the planned lamps' colours")
check(preview_matches({ color = "cyclic", cyclic_colormap = "rainbow", cycle_length = 24, spacing = 4, cycle_phase = 50 }, phased), "preview: with the phase")
local twilight_plan = of_layer(lamps("cyclic", { cyclic_colormap = "twilight", cycle_length = 40 }), 1)
check(preview_matches({ color = "cyclic", cyclic_colormap = "twilight", cycle_length = 40, spacing = 4 }, twilight_plan), "preview: another cyclic map")
local long_strip = preview_field.colors({ color = "cyclic", cyclic_colormap = "rainbow", cycle_length = 512, spacing = 4 })
check(#long_strip == lamp_def.PREVIEW_SEGMENTS and long_strip[#long_strip].r > 0.9 and long_strip[#long_strip].b == 0, "preview: a long cycle shows only its start (red to yellow over 92 tiles)")
local stretched_strip = preview_field.colors({ color = "stretched", stretched_colormap = "plasma" })
check(#stretched_strip == lamp_def.PREVIEW_SEGMENTS and same(stretched_strip[1], lamp_def.stretched("plasma", 0))
    and same(stretched_strip[#stretched_strip], lamp_def.stretched("plasma", 1)), "preview: the whole stretched map, start to end")

-- Ammo requests spread over the stacks, at most a stack each (scripts/build/insert_plan.lua)
do
    local saved_prototypes, saved_defines = prototypes, defines
    prototypes = {
        item = { shell = { stack_size = 10 }, ["artillery-shell"] = { stack_size = 1 } },
        entity = { gun = { type = "ammo-turret" }, artillery = { type = "artillery-turret", ammo_stack_limit = 15 } },
    }
    defines = { inventory = { turret_ammo = 9, artillery_turret_ammo = 8 } }
    local insert_plan = require("scripts.build.insert_plan")
    local function places(plans)
        local out = {}
        for _, at in ipairs(plans[1] and plans[1].items.in_inventory or {}) do out[#out + 1] = at.stack .. ":" .. at.count end
        return table.concat(out, " ")
    end
    check(places(insert_plan.ammo("gun", { name = "shell", quality = "normal", count = 25, inventory = "turret_ammo" })) == "0:10 1:10 2:5", "25 shells in stacks of 10")
    check(insert_plan.stack_size("artillery", "artillery-shell") == 15 and insert_plan.stack_size("gun", "shell") == 10, "artillery: its ammo_stack_limit, not the shell's stack of 1")
    check(places(insert_plan.ammo("artillery", { name = "artillery-shell", quality = "normal", count = 15, inventory = "artillery_turret_ammo" })) == "0:15", "15 artillery shells in its one slot")
    check(places(insert_plan.spread("shell", "normal", 9, 12, 10, { 0, 4, 10 })) == "1:4 2:8", "topping up: only where there's room")
    check(places(insert_plan.spread("shell", "normal", 9, 30, 10, { 3 })) == "0:3", "no more than fits")
    check(#insert_plan.spread("shell", "normal", 9, 0, 10) == 0, "nothing: no plan")
    prototypes, defines = saved_prototypes, saved_defines
end

-- Pump spacing stops at the pipeline extent, less the pump
local pipe_def = registry.types["pipe"]
local spacing_field
for _, f in ipairs(pipe_def.fields) do if f.name == "pump_spacing" then spacing_field = f end end
check(spacing_field.max({ pipeline_extent = 320 }) == 318 and spacing_field.max({ pipeline_extent = 100 }) == 98
    and spacing_field.default({ pipeline_extent = 100 }) == 98, "pump spacing from the pipeline extent")

-- Radar spacing follows the reveal range
local radar_def = registry.types["radar"]
local radar = { size = 3, reveal_chunks = 3 }
check(radar_def.fields[1].max(radar) == 224 and radar_def.fields[1].default(radar) == 192, "radar spacing from its range")

-- Lightning attractors: spacing up to twice the attraction range, the range by default
local rod_def = registry.types["lightning-attractor"]
local rod, collector, no_range = { size = 1, attraction_range = 15 }, { size = 2, attraction_range = 25 }, { size = 2 }
check(rod_def.fields[1].max(rod) == 30 and rod_def.fields[1].default(rod) == 15
    and rod_def.fields[1].max(collector) == 50 and rod_def.fields[1].default(collector) == 25, "lightning attractor spacing from its range")
check(rod_def.fields[1].max(no_range) == 2 and rod_def.fields[1].default(no_range) == 2,
    "no range: spacing is the size")
local rods = helpers.plan({ { x = 0.5, y = 0.5 }, { x = 100.5, y = 0.5 } },
    { [0] = wall0, [1] = { idx = 1, type = "lightning-attractor", name = "rod", quality = "normal", size = 1, offset = 0, spacing = 15, attraction_range = 15 } })
local rod_xs = {}
for _, e in ipairs(of_layer(rods, 1)) do rod_xs[#rod_xs + 1] = e.position.x end
table.sort(rod_xs)
local even = #rod_xs >= 6
for i = 2, #rod_xs do even = even and math.abs(rod_xs[i] - rod_xs[i - 1] - 15) <= 1 end
check(even, "rods every 15 tiles along the curve: " .. table.concat(rod_xs, " "))

-- Land mines: about `density` percent of the band, the same cells every time,
-- wired into trees within reach
local mine = { idx = 1, type = "land-mine", name = "mine", quality = "normal", size = 1, offset = 0, radius = 6, density = 15,
    red_wire = true, circuit_distance = 9 }
local long = { { x = 0.5, y = 0.5 }, { x = 300.5, y = 0.5 } }
local mines = helpers.plan(long, { [0] = wall0, [1] = mine })
local placed = of_layer(mines, 1)
local fraction = #placed / (6 * 300)
check(fraction > 0.12 and fraction < 0.18, string.format("density about 15%% (%.3f)", fraction))
check(helpers.canonical(helpers.plan(long, { [0] = wall0, [1] = mine })) == helpers.canonical(mines), "the same cells every time")
local too_far = 0
for _, link in ipairs(mines.links) do
    local a, b = mines.entities[link.a].position, mines.entities[link.b].position
    if math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) > 9 then too_far = too_far + 1 end
end
check(too_far == 0 and #mines.links >= #placed - 5, "wires within reach, almost one tree (" .. #mines.links .. " links, " .. #placed .. " mines)")
mine.red_wire = false
check(#helpers.plan(long, { [0] = wall0, [1] = mine }).links == 0, "no wires unless asked")
-- grid pattern: every 4 tiles in both directions, wider band
local grid = { idx = 1, type = "land-mine", name = "mine", quality = "normal", size = 1, offset = 0, radius = 20, pattern = "grid", mine_spacing = 4 }
local gplaced = of_layer(helpers.plan(long, { [0] = wall0, [1] = grid }), 1)
local on_grid = #gplaced > 0
for _, e in ipairs(gplaced) do
    if math.floor(e.position.x) % 4 ~= 0 or math.floor(e.position.y) % 4 ~= 0 then on_grid = false end
end
check(on_grid and #gplaced >= 20 * 300 / 16 * 0.9, "grid: every 4 tiles over a 20-wide band (" .. #gplaced .. ")")
-- density 100 fills the band
mine.density = 100
check(#of_layer(helpers.plan(long, { [0] = wall0, [1] = mine }), 1) >= 6 * 299, "density 100 fills the band")

-- Side wall layers join side by side, also off to the side of a bend (where a
-- band's cells used to meet only at a corner): a circle, two wall layers each side.
local function wall(idx, offset) return { idx = idx, type = "wall", name = "wall", quality = "normal", radius = 1, checkerboard = 0, size = 1, offset = offset } end
local circle = helpers.shape_curve("circle", { { x = 0.5, y = 0.5 }, { x = 0.5, y = -29.5 } })
local walled = helpers.plan_curve(circle, { [0] = wall(0, 0), [1] = wall(1, 2), [2] = wall(2, 2), [-1] = wall(-1, 2), [-2] = wall(-2, 2) })
local corner_only = 0
local by_layer = {}
for _, e in ipairs(walled.entities) do
    by_layer[e.layer] = by_layer[e.layer] or {}
    by_layer[e.layer][math.floor(e.position.x) .. "," .. math.floor(e.position.y)] = { math.floor(e.position.x), math.floor(e.position.y) }
end
for _, cells in pairs(by_layer) do
    for _, c in pairs(cells) do
        for _, d in ipairs({ { 1, 1 }, { 1, -1 } }) do
            if cells[(c[1] + d[1]) .. "," .. (c[2] + d[2])] and not cells[(c[1] + d[1]) .. "," .. c[2]] and not cells[c[1] .. "," .. (c[2] + d[2])] then
                corner_only = corner_only + 1
            end
        end
    end
end
check(corner_only == 0, "side wall layers around a circle join side by side: " .. corner_only .. " corner-only joins")

-- A layer that isn't placed builds nothing, and the layers outside it stay put.
local function walls(place)
    local l1 = wall(1, 1); l1.place = place
    return { [0] = wall(0, 0), [1] = l1, [2] = wall(2, 1) }
end
local placed, unplaced = helpers.plan(line, walls(nil)), helpers.plan(line, walls(false))
local function cells(plan, idx)
    local out = {}
    for _, e in ipairs(of_layer(plan, idx)) do out[#out + 1] = e.position.x .. "," .. e.position.y end
    table.sort(out)
    return table.concat(out, " ")
end
check(#of_layer(placed, 1) > 50 and #of_layer(unplaced, 1) == 0, "not placed: nothing on layer 1")
check(cells(unplaced, 2) == cells(placed, 2) and cells(unplaced, 0) == cells(placed, 0), "layers 0 and 2 where they were")
check((unplaced.counts[1] or 0) == 0, "and nothing counted for it")

-- Turrets carry their targeting priorities (not artillery: can_prioritise unset)
local prio = turret(1, { can_prioritise = true, priority_targets = { "small-biter", "big-worm-turret" }, ignore_unprioritised = true })
local pplan = helpers.plan(line, { [0] = wall0, [1] = prio })
local all = #of_layer(pplan, 1) > 3
for _, e in ipairs(of_layer(pplan, 1)) do
    if not (e.priority_targets and e.priority_targets[2] == "big-worm-turret" and e.ignore_unprioritised) then all = false end
end
check(all, "turrets carry the priority list")
local art = helpers.plan(line, { [0] = wall0, [1] = turret(1, { priority_targets = { "small-biter" } }) })
check(of_layer(art, 1)[1] and of_layer(art, 1)[1].priority_targets == nil, "no list where the turret can't have one")

-- Non-square entities that aren't turrets (a modded 2x3 lamp) sit on their own grid
local wide = helpers.plan({ { x = 0.5, y = 0.5 }, { x = 30.5, y = 9.5 } }, {
    [0] = { idx = 0, type = "wall", name = "wall", quality = "normal", radius = 1, checkerboard = 0, size = 1, offset = 0 },
    [1] = { idx = 1, type = "lamp", name = "big-lamp", quality = "normal", size = 3, tile_w = 2, tile_h = 3, offset = 0, spacing = 6 },
})
local fitted, wides = 0, 0
for _, e in ipairs(wide.entities) do
    if e.name == "big-lamp" then
        wides = wides + 1
        if e.position.x == math.floor(e.position.x) and e.position.y ~= math.floor(e.position.y) then fitted = fitted + 1 end
    end
end
check(wides > 3 and fitted == wides, "2x3 lamps: whole-number x, half y (" .. fitted .. "/" .. wides .. ")")

print(string.format("%d/%d layer type checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
