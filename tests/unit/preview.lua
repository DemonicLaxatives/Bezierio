---@diagnostic disable: undefined-global
-- The build preview's render objects (scripts/draw.lua): they cover exactly the
-- planned cells, few enough of them, in the world and on the map, within the limit.
--   lua5.4 tests/unit/preview.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")

-- As much of the game as drawing needs.
defines = setmetatable({}, { __index = function(_, _) return setmetatable({}, { __index = function() return 0 end }) end })
script = { on_event = function() end, mod_name = "Bezierio", active_mods = {} }
settings = { global = {} }
local objects, order = {}, 0
local function drawer(kind)
    return function(p)
        order = order + 1
        local o = { kind = kind, valid = true, id = order, render_mode = p.render_mode, vertices = p.vertices, target = p.target and { position = p.target },
            left_top = p.left_top, right_bottom = p.right_bottom, from = p.from, to = p.to }
        o.destroy = function() o.valid = false end
        objects[#objects + 1] = o
        return o
    end
end
rendering = { draw_rectangle = drawer("rectangle"), draw_polygon = drawer("arrow"), draw_line = drawer("line"), draw_circle = drawer("circle") }

local state = require("scripts.state")
local drawings = require("scripts.drawings")
local draw = require("scripts.draw")
local curve_lib = require("scripts.curve.curve")
local planner = require("scripts.build.planner")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

local function band(idx, type, radius, more)
    local layer = { idx = idx, type = type, name = type, quality = "normal", radius = radius, checkerboard = 0, size = 1, offset = 0 }
    for k, v in pairs(more or {}) do layer[k] = v end
    return layer
end
local function belt(idx, lines)
    return { idx = idx, type = "belt", name = "belt", quality = "normal", size = 1, offset = 0, lines = lines, line_gap = 0, flow = "forward" }
end

--- Plan and draw a drawing's preview, `budget` at a time; count its objects and
--- compare the cells under them with the plan's.
--- @return table count  # world, map, arrows; progress; ok: the cells fit
local function preview(points, layers, budget, limit)
    settings.global["bezierio-preview-limit"] = { value = limit or 100000 }
    storage = { controllers = {}, sprites = {}, schema_version = state.SCHEMA_VERSION }
    state.with_builtin_presets = false
    objects = {}
    local controller = state.get(1)
    local d = drawings.new({ name = "", layers = layers })
    for _, p in ipairs(points) do curve_lib.append(d.curve, p) end
    d.id, d.parent, d.draw, d.preview, d.surface = 2, 1, false, true, { valid = true }
    controller.nodes[2], controller.nodes[1].children = d, { 2 }
    d.work.plan = planner.new_job(d.curve, helpers.deepcopy(layers))
    planner.step(d.work.plan, math.huge)
    local n = 0
    while not d.work.draw.preview_finished and n < 1e5 do
        draw.step({ index = 1 }, controller, d, budget or 100)
        n = n + 1
    end
    local plan, count = d.work.plan.plan, { game = 0, chart = 0, arrows = 0, ok = true, progress = d.work.draw }
    -- (a cell may hold a tile and an entity: how often each is covered)
    local want, covered = {}, { game = {}, chart = {} }
    local function cover(cells, x1, y1, x2, y2)
        for x = math.floor(x1), math.floor(x2) do
            for y = math.floor(y1), math.floor(y2) do
                local key = x .. "," .. y
                cells[key] = (cells[key] or 0) + 1
            end
        end
    end
    for _, t in ipairs(plan.tiles) do cover(want, t.x, t.y, t.x, t.y) end
    for _, e in ipairs(plan.entities) do
        local half = e.size / 2 - 0.05
        cover(want, e.position.x - half, e.position.y - half, e.position.x + half, e.position.y + half)
    end
    for _, o in ipairs(objects) do
        if o.valid then
            local mode = o.render_mode or "game"
            count[mode] = count[mode] + 1
            if o.kind == "arrow" then count.arrows = count.arrows + 1 end
            if o.kind == "rectangle" then cover(covered[mode], o.left_top.x, o.left_top.y, o.right_bottom.x, o.right_bottom.y) end
        end
    end
    want = helpers.canonical_table(want)
    count.ok = helpers.canonical_table(covered.game) == want and helpers.canonical_table(covered.chart) == want
    return count
end

local straight = { { x = 0, y = 0.5 }, { x = 200, y = 0.5 } }
local arc = { { x = -100, y = 0 }, { x = 0, y = -90 }, { x = 100, y = 0 } }
local diagonal = { { x = 0, y = 0 }, { x = 150, y = 150 } }

local c = preview(straight, { [0] = band(0, "wall", 6), [1] = band(1, "tile", 3), [-1] = band(-1, "wall", 2) })
check(c.ok and c.game <= 9 and c.chart == c.game, "straight bands are a few blocks, not stripes: " .. c.game)
c = preview(straight, { [0] = belt(0, 4) })
check(c.ok and c.arrows >= 100 and c.arrows <= 110 and c.game - c.arrows <= 4 and c.chart == c.game - c.arrows, "straight belts: an arrow every 8, none on the map: " .. c.game .. ", " .. c.chart)
for name, points in pairs({ arc = arc, diagonal = diagonal }) do
    c = preview(points, { [0] = belt(0, 4) })
    local belts = c.progress.preview_entities
    check(c.ok and c.game < belts / 2, name .. ": fewer than half as many objects as belts: " .. c.game .. " for " .. belts)
    c = preview(points, { [0] = band(0, "wall", 6), [1] = band(1, "tile", 4, { checkerboard = 2 }) }, 7)
    check(c.ok, name .. ": walls and a checkerboard, in small steps")
end
local r = helpers.rng(5)
for i = 1, 20 do
    local layers = helpers.random_layers(r)
    for _, layer in pairs(layers) do if layer.type == "straight-rail" then layer.type, layer.radius, layer.size = "wall", 1, 1 end end
    c = preview(helpers.random_points(r), layers, 200)
    check(c.ok and c.progress.preview_runs == nil and not c.progress.preview_partial, "random " .. i .. ": covers the plan, nothing kept for it after")
end

c = preview(arc, { [0] = belt(0, 4) }, 100, 200)
check(c.progress.preview_partial and c.game <= 100 and c.game + c.chart <= 200, "the limit counts the map's too: " .. c.game .. " + " .. c.chart)

-- No room at all, then some: Preview off and on again draws it.
c = preview(straight, { [0] = band(0, "wall", 1) }, 100, 0)
check(c.progress.preview_partial and c.game == 0, "no room: nothing drawn")
do
    settings.global["bezierio-preview-limit"].value = 100000
    local controller = state.get(1)
    local d = controller.nodes[2]
    for _, on in ipairs({ false, true }) do
        d.preview = on
        draw.sync_shown({ index = 1 }, controller, 2)
    end
    draw.step({ index = 1 }, controller, d, math.huge)
    check(d.work.draw.preview_finished and not d.work.draw.preview_partial and d.work.draw.preview_count > 0, "Preview off and on: drawn in the room there is now")
end
storage = nil

print(string.format("%d/%d preview checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
