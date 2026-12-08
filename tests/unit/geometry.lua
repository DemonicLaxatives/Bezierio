---@diagnostic disable: undefined-global
-- geometry.grid_distance_near (the shortcut the rasterize stage tries first) must give
-- exactly grid_distance's answer wherever it applies. Every cell the planner classifies
-- through it is checked against the full search, on random curves (open and closed,
-- some coming back near themselves) and shapes.
--   lua5.4 tests/unit/geometry.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local geometry = require("scripts.build.geometry")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

local near, full = geometry.grid_distance_near, geometry.grid_distance
local case, applied, fell_back, differ = "", 0, 0, 0
geometry.grid_distance_near = function(frames, index, c, h, reach)
    local u, j = near(frames, index, c, h, reach)
    if u == false then
        fell_back = fell_back + 1
        return u, j
    end
    applied = applied + 1
    local fu, fj = full(frames, index, c)
    if fu ~= u or fj ~= j then
        differ = differ + 1
        if differ <= 10 then
            print(string.format("FAIL: %s: cell (%g, %g): shortcut %s at %s, search %s at %s",
                case, c.x, c.y, tostring(u), tostring(j), tostring(fu), tostring(fj)))
        end
    end
    return u, j
end

local r = helpers.rng(20261209)
for i = 1, 60 do
    local points = helpers.random_points(r, r.int(10, 80))
    local closed = #points >= 3 and r.int(0, 1) == 1
    local layers = helpers.random_layers(r)
    case = "random " .. i
    local before = differ
    helpers.plan(points, layers, nil, closed)
    check(differ == before, case .. ": the shortcut agrees with the search")
end
-- straight: every cell takes the shortcut; a spiral passes near itself
case = "straight"
local before_applied = applied
helpers.plan({ { x = 0.3, y = 0.2 }, { x = 60.3, y = 25.7 } }, { [0] = { idx = 0, type = "wall", name = "wall", quality = "normal", radius = 3, checkerboard = 0, size = 1, offset = 0, priority = 100 } })
check(applied > before_applied, "straight: the shortcut applies")
case = "spiral"
local spiral = {}
for k = 0, 24 do
    local a, rad = k * 0.7, 4 + k * 1.2
    spiral[#spiral + 1] = { x = math.floor(rad * math.cos(a) * 100) / 100, y = math.floor(rad * math.sin(a) * 100) / 100 }
end
local before_fell = fell_back
helpers.plan(spiral, { [0] = { idx = 0, type = "wall", name = "wall", quality = "normal", radius = 3, checkerboard = 0, size = 1, offset = 0, priority = 100 } })
check(fell_back > before_fell, "spiral: the full search still runs where the curve passes near itself")
for _, kind in ipairs({ "circle", "ellipse", "arc" }) do
    case = kind
    helpers.plan_curve(helpers.shape_curve(kind, { { x = 0.5, y = 0.5 }, { x = 0.5, y = -24.5 }, { x = 10, y = 3 } }), helpers.random_layers(r))
end
check(differ == 0, "the shortcut agrees with the search on every cell")
check(applied > 0 and fell_back > 0, "both the shortcut and the search ran")

print(string.format("(cells: %d by the shortcut, %d by the search)", applied, fell_back))
print(string.format("%d/%d geometry checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
