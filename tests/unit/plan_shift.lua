---@diagnostic disable: undefined-global
-- A finished plan moved with its curve (planner.shift) is the plan made at the new
-- place, wherever planner.can_shift allows it.
--   lua5.4 tests/unit/plan_shift.lua [cases]
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local curve_lib = require("scripts.curve.curve")
local planner = require("scripts.build.planner")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

local function wall(idx, more)
    local layer = { idx = idx, type = "wall", name = "wall", quality = "normal", radius = 2, checkerboard = 0, size = 1, offset = 0 }
    for k, v in pairs(more or {}) do layer[k] = v end
    return layer
end
local function mine(more)
    local layer = { idx = 0, type = "land-mine", name = "mine", quality = "normal", size = 1, offset = 0, radius = 3, density = 20 }
    for k, v in pairs(more or {}) do layer[k] = v end
    return layer
end
local rail = { idx = 0, type = "straight-rail", name = "straight-rail", quality = "normal", size = 2, offset = 0 }

-- When it's allowed ---------------------------------------------------------------
check(planner.can_shift({ [0] = wall(0) }, 3, -7), "whole tiles")
check(not planner.can_shift({ [0] = wall(0) }, 3.5, 0), "not fractions")
check(planner.can_shift({ [0] = rail }, 4, -2) and not planner.can_shift({ [0] = rail }, 4, 1), "rails: the 2x2 grid")
local checks_of = { [0] = wall(0, { checkerboard = -3 }) }
check(planner.can_shift(checks_of, 6, -12) and not planner.can_shift(checks_of, 3, 0), "a checkerboard: onto itself")
check(planner.can_shift({ [0] = mine({ pattern = "grid", mine_spacing = 5 }) }, 5, 10) and not planner.can_shift({ [0] = mine({ pattern = "grid" }) }, 4, 0), "a grid of mines")
check(not planner.can_shift({ [0] = mine() }, 2, 0) and planner.can_shift({ [0] = mine() }, 0, 0), "scattered mines: never")

-- The same plan ---------------------------------------------------------------------
--- Everything a plan holds, its placements in any order.
local function text(plan)
    local out = { helpers.canonical(plan) }
    for _, name in ipairs({ "warnings", "unpowered_at", "unfed_at", "broken_at" }) do
        local list = {}
        for i, m in ipairs(plan[name]) do list[i] = string.format("%.3f,%.3f", m.x, m.y) end
        table.sort(list)
        out[#out + 1] = name .. " " .. table.concat(list, " ")
    end
    return table.concat(out, "\n")
end
local function finished(curve, layers, follow)
    local job = planner.new_job(curve, helpers.deepcopy(layers), follow)
    planner.step(job, math.huge)
    return job
end

local r = helpers.rng(20261227)
for i = 1, tonumber(arg[1]) or 60 do
    local points, layers = helpers.random_points(r), helpers.random_layers(r)
    local x, y = 12 * r.int(-10, 10), 12 * r.int(-10, 10) -- (a multiple of every period here)
    local curve = curve_lib.new()
    for _, p in ipairs(points) do curve_lib.append(curve, p) end
    local job = finished(curve, layers)
    curve_lib.translate(curve, x, y)
    local move, steps, done = { x = x, y = y }, 0, false
    while not done do done, steps = planner.shift(job, move, 50), steps + 1 end
    local fresh = finished(curve, layers)
    check(planner.can_shift(layers, x, y) and text(job.plan) == text(fresh.plan), "case " .. i .. ": moved by " .. x .. ", " .. y .. " as planned there")
    check(steps > 1 or #job.points + #job.plan.tiles + #job.plan.entities < 1000, "case " .. i .. ": spread over steps")
    local a, b = job.points[#job.points], fresh.points[#fresh.points]
    check(#job.points == #fresh.points and math.abs(a.x - b.x) + math.abs(a.y - b.y) < 1e-6, "case " .. i .. ": the samples too")
end

-- Track, tracks following the rails between walls, belts, pipes and smart poles, by the least each allows.
local function track(idx, offset)
    return { idx = idx, type = "straight-rail", name = "straight-rail", quality = "normal", size = 2, offset = offset, direction_of_travel = 1, signal_spacing = 3,
        signal_name = "rail-signal", signal_item = "rail-signal", support_name = "rail-support", support_item = "rail-support", ramp_item = "rail-ramp", rail_costs = {} }
end
local stacks = {
    { x = 2, y = -6, { [0] = track(0, 0) } },
    { x = 2, y = -6, follow = 2, { -- (on gentle curves: on tight ones the track gets lost, and isn't followed)
        [-2] = wall(-2), [-1] = track(-1, 1), [0] = track(0, 0), [1] = wall(1), [2] = track(2, 3) } },
    { x = 1, y = -3, {
        [0] = { idx = 0, type = "belt", name = "belt", quality = "normal", size = 1, offset = 0, lines = 4, line_gap = 0, flow = "forward", undergrounds = true, underground_name = "ug", underground_distance = 5 },
        [1] = { idx = 1, type = "electric-pole", name = "pole", quality = "normal", size = 1, offset = 0, spacing = 3, wire_distance = 9, reach = 2.5, smart = true },
        [2] = { idx = 2, type = "electric-turret", name = "turret", quality = "normal", size = 2, offset = 1, spacing = 7, needs_power = true },
        [-1] = { idx = -1, type = "pipe", name = "pipe", quality = "normal", size = 1, offset = 0, lines = 1, line_gap = 1, undergrounds = true, underground_name = "ptg", underground_distance = 10 },
    } },
}
for n, stack in ipairs(stacks) do
    for i = 1, 6 do
        local curve = curve_lib.new()
        local points = helpers.random_points(r)
        if stack.follow then
            local at = r.range(-90, 90)
            points = {}
            for k = 1, 5 do points[k] = { x = at + 50 * k, y = r.range(-15, 15) } end
        end
        for _, p in ipairs(points) do curve_lib.append(curve, p) end
        local job = finished(curve, stack[1], stack.follow)
        local move = { x = stack.x, y = stack.y }
        curve_lib.translate(curve, move.x, move.y)
        planner.shift(job, move, math.huge)
        check(planner.can_shift(stack[1], move.x, move.y) and text(job.plan) == text(finished(curve, stack[1], stack.follow).plan), "stack " .. n .. ", curve " .. i)
    end
end

print(string.format("%d/%d plan shift checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
