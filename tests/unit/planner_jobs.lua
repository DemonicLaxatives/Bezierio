---@diagnostic disable: undefined-global
-- The planner is a resumable job: running it in small slices must give exactly the
-- same plan as running it in one go.
--   lua5.4 tests/unit/planner_jobs.lua [cases]
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")

local cases = tonumber(arg[1]) or 40
local r = helpers.rng(777)
local budgets = { 1, 7, 50, 1000 }
local failures = 0
for i = 1, cases do
    local points, layers = helpers.random_points(r), helpers.random_layers(r)
    if not helpers.take() then goto continue end -- (inputs drawn above: the same cases however it's split)
    local expected = helpers.canonical(helpers.plan(points, layers))
    for _, budget in ipairs(budgets) do
        local plan, steps = helpers.plan(points, layers, budget)
        if helpers.canonical(plan) ~= expected then
            failures = failures + 1
            print(string.format("FAIL case %d: budget %d (%d steps) gives a different plan", i, budget, steps))
        elseif budget == 1 and steps < 10 then
            failures = failures + 1
            print(string.format("FAIL case %d: budget 1 finished in only %d steps, so work isn't split", i, steps))
        end
    end
    ::continue::
end
-- The newer placements too: smart poles (with refining), turrets, lamps, wired mines.
local special = {
    [0] = { idx = 0, type = "wall", name = "wall", quality = "normal", radius = 1, checkerboard = 0, size = 1, offset = 0 },
    [1] = { idx = 1, type = "electric-pole", name = "pole", quality = "normal", size = 1, offset = 0, spacing = 3, wire_distance = 9, reach = 2.5, smart = true },
    [2] = { idx = 2, type = "electric-turret", name = "turret", quality = "normal", size = 2, offset = 1, spacing = 7, needs_power = true },
    [-1] = { idx = -1, type = "land-mine", name = "mine", quality = "normal", size = 1, offset = 0, radius = 3, density = 20, red_wire = true, circuit_distance = 9 },
    [-2] = { idx = -2, type = "lamp", name = "lamp", quality = "normal", size = 1, offset = 0, spacing = 5, color = "cyclic", cyclic_colormap = "rainbow", cycle_length = 30 },
    [3] = { idx = 3, type = "belt", name = "belt", quality = "normal", size = 1, offset = 0, lines = 2, line_gap = 0, flow = "forward", undergrounds = true, underground_name = "ug", underground_distance = 5 },
    [-3] = { idx = -3, type = "pipe", name = "pipe", quality = "normal", size = 1, offset = 0, lines = 2, line_gap = 1, undergrounds = true, underground_name = "ptg", underground_distance = 10, pumps = true, pump_name = "pump", pump_spacing = 25 },
}
local extra = 0
for i = 1, 8 do
    local points = helpers.random_points(r)
    extra = extra + #budgets
    if helpers.take() then
        local expected = helpers.canonical(helpers.plan(points, special))
        for _, budget in ipairs(budgets) do
            if helpers.canonical(helpers.plan(points, special, budget)) ~= expected then
                failures = failures + 1
                print(string.format("FAIL special case %d: budget %d gives a different plan", i, budget))
            end
        end
    end
end
cases = cases + extra / #budgets

-- A rail layer that connects to track on the map.
local track_helpers = dofile(helpers.repo .. "/tests/unit/track_helpers.lua")
for i, smoothing in ipairs({ 0, 2, 2, 2 }) do
    local points, things = helpers.random_points(r), track_helpers.line(1, i == 1)
    for _, rail in ipairs(track_helpers.line(31)) do things[#things + 1] = rail end
    cases = cases + 1
    if helpers.take() then
        local layers, surface = { [0] = track_helpers.layer({ smoothing = smoothing }) }, track_helpers.surface(things)
        -- (over ramps, from elevated track)
        if i > 2 then
            for field, value in pairs({ connect_levels = i == 3 and "each" or "shared", elevated = true, can_elevate = true, support_name = "rail-support", support_item = "rail-support", ramp_item = "rail-ramp" }) do layers[0][field] = value end
        end
        local expected = helpers.canonical(helpers.plan(points, layers, nil, nil, nil, surface))
        for _, budget in ipairs(budgets) do
            if helpers.canonical(helpers.plan(points, layers, budget, nil, nil, surface)) ~= expected then
                failures = failures + 1
                print(string.format("FAIL connecting case %d: budget %d gives a different plan", i, budget))
            end
        end
    end
end

-- A long belt and pipe line is split over many steps, not routed or built in one
-- (corners are joined a segment, and pieces made a part, at a time: up to about
-- twice the budget here).
if helpers.take() then
    local planner = require("scripts.build.planner")
    local curve = require("scripts.curve.curve")
    local c = curve.new()
    for _, p in ipairs({ { x = 0, y = 0 }, { x = 1000, y = 250 }, { x = 2000, y = 0 } }) do curve.append(c, p) end
    local belt, pipe = {}, {}
    for k, v in pairs(special[3]) do belt[k] = v end
    for k, v in pairs(special[-3]) do pipe[k] = v end
    belt.idx, pipe.idx = 0, -1
    local job = planner.new_job(c, { [0] = belt, [-1] = pipe })
    local worst, steps = 0, 0
    repeat
        local stage = job.stage
        local done, used = planner.step(job, 1000)
        if stage == "paths" then worst, steps = math.max(worst, used), steps + 1 end
    until done
    if worst > 2000 or steps < 20 then
        failures = failures + 1
        print(string.format("FAIL paths stage not split: worst step %.0f units over %d steps", worst, steps))
    end
end

-- A finished job keeps only what's read afterwards (it stays in the save).
local finished_points = helpers.random_points(r) -- (drawn here, so the cases after it are the same however it's split)
if helpers.take() then
    local planner = require("scripts.build.planner")
    local curve = require("scripts.curve.curve")
    local c = curve.new()
    for _, p in ipairs(finished_points) do curve.append(c, p) end
    local job = planner.new_job(c, special)
    while not planner.step(job, 50) do end
    for field in pairs(job) do
        if not planner.KEEP_WHEN_DONE[field] then
            failures = failures + 1
            print("FAIL finished job keeps " .. field)
        end
    end
    if not (job.plan.done and #job.points > 0) then
        failures = failures + 1
        print("FAIL finished job lost its plan or points")
    end
end
-- What the preview draws while planning (the entities before `plan.draft_from`)
-- is final: a smart pole line's poles wait until refining has moved or dropped them.
-- (one piece of work: its cases are drawn last, nothing after depends on them)
if helpers.take() then
    local planner = require("scripts.build.planner")
    local curve = require("scripts.curve.curve")
    local held, changed = 0, 0
    for _ = 1, 6 do
        local c = curve.new()
        for _, p in ipairs(helpers.random_points(r)) do curve.append(c, p) end
        local job = planner.new_job(c, special)
        local seen = {}
        repeat
            local done = planner.step(job, 50)
            local plan = job.plan
            if plan.draft_from then held = held + 1 end
            for idx = 1, plan.draft_from and plan.draft_from - 1 or #plan.entities do
                local e = plan.entities[idx]
                seen[idx] = seen[idx] or (e.name .. "@" .. e.position.x .. "," .. e.position.y)
            end
        until done
        for idx, key in pairs(seen) do
            local e = job.plan.entities[idx]
            if not e or key ~= e.name .. "@" .. e.position.x .. "," .. e.position.y then changed = changed + 1 end
        end
    end
    if held == 0 or changed > 0 then
        failures = failures + 1
        print(string.format("FAIL preview-ready entities changed later: %d (held back in %d steps)", changed, held))
    end
end

print(string.format("%d/%d sliced plans match", cases * #budgets - failures, cases * #budgets))
os.exit(failures == 0 and 0 or 1)
