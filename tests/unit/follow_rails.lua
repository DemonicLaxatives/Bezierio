---@diagnostic disable: undefined-global
-- Follow the rails (planner.new_job's `follow`): every layer laid out from one
-- smoothed track along the curve. The pieces it's made of (geometry.square_distance,
-- rails.parallel, the straight-run rule), and whole plans: parallel tracks exactly
-- their distance apart, no layer running into them.
--   lua5.4 tests/unit/follow_rails.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local rails = require("scripts.build.rails")
local data = require("scripts.build.rail_data")
local geometry = require("scripts.build.geometry")
local curve_lib = require("scripts.curve.curve")
local planner = require("scripts.build.planner")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

--- Random calm curves: `turn` radians at most between legs of `leg` tiles.
local function calm(seed, count, turn, leg)
    local r, out = helpers.rng(seed), {}
    for it = 1, count do
        local pts, x, y, ang = {}, 0, 0, r.range(0, 6.28)
        for i = 1, 5 do pts[i] = { x = x, y = y }; ang = ang + r.range(-turn, turn); x, y = x + leg * math.cos(ang), y + leg * math.sin(ang) end
        out[it] = pts
    end
    return out
end

local function curve_of(points, closed)
    local c = curve_lib.new()
    for _, p in ipairs(points) do curve_lib.append(c, p) end
    c.closed = closed or false
    return c
end

--- Samples as frames with an index, and as a line to fit.
local function frames_of(points)
    local frames, index = {}, {}
    for i, p in ipairs(points) do frames[i] = { p = p, t = geometry.raw_tangent(points, i) } end
    for i, f in ipairs(frames) do geometry.finish_frame(f); geometry.index_add(index, frames, i) end
    return frames, index
end
local function line_of(points)
    local line = { xs = {}, ys = {}, tx = {}, ty = {}, n = 0 }
    for i = 1, #points, 4 do
        local t = geometry.raw_tangent(points, i)
        line.n = line.n + 1
        line.xs[line.n], line.ys[line.n], line.tx[line.n], line.ty[line.n] = points[i].x, points[i].y, t.x, t.y
    end
    return line
end
local function fit_of(points, opts, closed)
    local line = line_of(points)
    rails.round_line(line)
    local fit = rails.new_fit(line, opts)
    while not fit.done do rails.step(fit, line, closed or false) end
    return fit
end

-- square_distance: on a straight, grid_distance's answer; on bends, the larger of
-- the offsets in x and y to the nearest point (brute force)
do
    local r, differ, cells = helpers.rng(99), 0, 0
    for _ = 1, 12 do
        local a = r.range(0, 6.28)
        local pts = curve_lib.samples(curve_of({ { x = r.range(-9, 9), y = r.range(-9, 9) }, { x = 60 * math.cos(a), y = 60 * math.sin(a) } }), 0.25)
        local frames, index = frames_of(pts)
        for _ = 1, 150 do
            local f = frames[r.int(80, #frames - 80)]
            local c = { x = math.floor(f.p.x + r.range(-9, 9)) + 0.5, y = math.floor(f.p.y + r.range(-9, 9)) + 0.5 }
            cells = cells + 1
            if math.abs(geometry.square_distance(frames, index, c) - geometry.grid_distance(frames, index, c)) > 0.002 then differ = differ + 1 end
        end
    end
    check(differ == 0, "square distance on straights is the grid distance: " .. differ .. " of " .. cells .. " cells differ")
    differ = 0
    for _, points in ipairs(calm(5, 4, 1.0, 40)) do
        local pts = curve_lib.samples(curve_of(points), 0.25)
        local frames, index = frames_of(pts)
        for _ = 1, 150 do
            local f = frames[r.int(100, #frames - 100)]
            local c = { x = math.floor(f.p.x + r.range(-12, 12)) + 0.5, y = math.floor(f.p.y + r.range(-12, 12)) + 0.5 }
            local best = math.huge
            for i = 1, #pts - 1 do
                for k = 0, 9 do
                    local x, y = pts[i].x + (pts[i + 1].x - pts[i].x) * k / 10, pts[i].y + (pts[i + 1].y - pts[i].y) * k / 10
                    best = math.min(best, math.max(math.abs(c.x - x), math.abs(c.y - y)))
                end
            end
            if math.abs(math.abs(geometry.square_distance(frames, index, c)) - best) > 0.03 then differ = differ + 1 end
        end
    end
    check(differ == 0, "square distance on bends: " .. differ .. " cells differ from brute force")
    local frames, index = frames_of(curve_lib.samples(curve_of({ { x = 0, y = 0.5 }, { x = 20, y = 0.5 } }), 0.25))
    check(geometry.square_distance(frames, index, { x = 10.5, y = 3.5 }) == 3 and geometry.square_distance(frames, index, { x = 10.5, y = -2.5 }) == -3,
        "to the right of the way it runs is positive")
    check(geometry.square_distance(frames, index, { x = 21.5, y = 2.5 }) == nil and geometry.square_distance(frames, index, { x = -1.5, y = 2.5 }) == nil, "nothing past the ends")
end

--- Joints that don't meet, or ends off the rail grid.
local function broken(pieces, closed)
    local bad = 0
    for k, p in ipairs(pieces) do
        local q = pieces[k + 1] or (closed and pieces[1])
        if q and (p.goal.x ~= q.from.x or p.goal.y ~= q.from.y or p.goal.direction ~= q.from.direction) then bad = bad + 1 end
        local px, py = next(data.ends[p.from.direction]):match("(%d),(%d)")
        if p.from.x % 2 ~= tonumber(px) or p.from.y % 2 ~= tonumber(py) then bad = bad + 1 end
    end
    return bad
end

-- rails.parallel, and the straight-run rule that makes it possible
do
    local bad, impossible, without, total = 0, 0, 0, 0
    for _, points in ipairs(calm(97531, 20, 0.7, 60)) do
        local pts = curve_lib.samples(curve_of(points), 0.25)
        for _, d in ipairs({ 2, 8 }) do
            local ruled = fit_of(pts, { smoothing = 2, need = { [1] = d, [-1] = d } })
            for _, side in ipairs({ d, -d }) do
                total = total + 1
                local fit = rails.parallel(ruled, side, {})
                if fit then bad = bad + broken(fit.pieces) else impossible = impossible + 1 end
            end
        end
    end
    for _, points in ipairs(calm(97531, 10, 1.3, 45)) do
        local _, short = rails.parallel(fit_of(curve_lib.samples(curve_of(points), 0.25), { smoothing = 2 }), 8, {})
        if short then without = without + 1; if #short == 0 then bad = bad + 1 end end
    end
    check(bad == 0, "parallel tracks: every piece joined, on the rail grid (" .. bad .. " not)")
    check(impossible == 0, "with the rule every parallel track can be laid (" .. impossible .. " of " .. total .. " can't)")
    check(without > 0, "without it some can't, and say where (" .. without .. ")")
    local same = rails.parallel(fit_of(curve_lib.samples(curve_of(calm(1, 1, 0.7, 60)[1]), 0.25), {}), 0, {})
    check(same and broken(same.pieces) == 0, "distance 0: the track itself")
end

-- Loops: they close, and so do the tracks beside them
for _, radius in ipairs({ 40, 60, 120 }) do
    local pts = curve_lib.samples(helpers.shape_curve("circle", { { x = 0.5, y = 0.5 }, { x = 0.5, y = 0.5 - radius } }), 0.25)
    local fit = fit_of(pts, { smoothing = 2, need = { [1] = 8, [-1] = 8 } }, true)
    check(fit.closed, "circle r=" .. radius .. " with the rule: closes")
    for _, d in ipairs({ -8, 8 }) do
        local side = rails.parallel(fit, d, {})
        check(side and broken(side.pieces, true) == 0, "circle r=" .. radius .. ", " .. d .. " beside it: a loop too")
    end
end

-- Ramps: kept on elevated tracks that have them, straight track on the others
do
    local pts = curve_lib.samples(curve_of({ { x = 0.5, y = 0.5 }, { x = 60.5, y = 0.5 }, { x = 130.5, y = 40.5 }, { x = 200.5, y = 40.5 } }), 0.25)
    local fit = fit_of(pts, { smoothing = 2, elevated = true, ramps = true, need = { [1] = 6, [-1] = 6 } })
    local function count(f, name) local n = 0 for _, p in ipairs(f.pieces) do if p.name == name then n = n + 1 end end return n end
    local up = rails.parallel(fit, 6, { elevated = true, ramps = true })
    local ground = rails.parallel(fit, -6, {})
    check(up and count(up, "rail-ramp") == 2 and count(up, "straight-rail") == 0 and broken(up.pieces) == 0, "elevated beside elevated: its own two ramps")
    check(ground and count(ground, "rail-ramp") == 0 and count(ground, "elevated-straight-rail") == 0 and broken(ground.pieces) == 0, "ground track beside elevated: no ramps")
end

-- Whole plans ---------------------------------------------------------------------

local function rail(idx, extra)
    local l = { idx = idx, type = "straight-rail", name = "straight-rail", quality = "normal", size = 2, offset = 0, direction_of_travel = 1,
        signal_spacing = 0, signal_name = "rail-signal", signal_item = "rail-signal", support_name = "rail-support", support_item = "rail-support",
        ramp_item = "rail-ramp", can_elevate = true, rail_costs = {}, smoothing = 0 }
    for k, v in pairs(extra or {}) do l[k] = v end
    return l
end
local function wall(idx, radius) return { idx = idx, type = "wall", name = "wall", quality = "normal", radius = radius or 1, checkerboard = 0, size = 1, offset = 0, priority = 100 } end

--- Rail tiles outside their layer's own band.
local function spilled(points, layers, follow, closed)
    local job = planner.new_job(curve_of(points, closed), helpers.deepcopy(layers), follow)
    planner.step(job, math.huge, "rasterize")
    local distance, bands, out, cells = follow and geometry.square_distance or geometry.grid_distance, {}, 0, 0
    for _, band in ipairs(job.bands) do bands[band.layer.idx] = band end
    for _, e in ipairs(job.plan.entities) do
        if e.track then
            for _, c in ipairs(rails.cells(e.name, e.direction)) do
                local u = distance(job.frames, job.index, { x = math.floor(e.position.x + c[1]) + 0.5, y = math.floor(e.position.y + c[2]) + 0.5 })
                cells = cells + 1
                if u and (u < bands[e.layer].lo or u >= bands[e.layer].hi) then out = out + 1 end
            end
        end
    end
    return out, cells, #job.plan.warnings, job
end

do
    local stack = { [-3] = wall(-3), [-2] = rail(-2), [-1] = wall(-1), [0] = wall(0, 2), [1] = rail(1), [2] = wall(2, 2), [3] = rail(3), [4] = wall(4) }
    local before, after, cells, warned = 0, 0, 0, 0
    for _, points in ipairs(calm(2468, 12, 0.6, 60)) do
        before = before + spilled(points, stack)
        local out, all, warnings = spilled(points, stack, 2)
        after, cells, warned = after + out, cells + all, warned + warnings
    end
    print(string.format("(rail tiles outside their band: %d of %d, %d laid out from the curve; %d warnings)", after, cells, before, warned))
    check(after == 0 and before > 100, "three tracks between walls: no rail tile outside its band (" .. after .. ")")
end

-- Bands: whole tiles, tracks an even number from the middle, moved outward by one at most
do
    for _, width in ipairs({ 1, 2, 3 }) do
        local layers = { [-1] = rail(-1), [0] = wall(0), [1] = wall(1, width), [2] = rail(2, { offset = 1 }), [3] = wall(3) }
        local plain, ok = {}, true
        for _, band in ipairs(planner.bands(layers)) do plain[band.layer.idx] = band end
        for _, band in ipairs(planner.bands(layers, true)) do
            local moved = math.abs(band.lo) - math.abs(plain[band.layer.idx].lo)
            if band.lo % 1 ~= 0 or band.hi - band.lo ~= plain[band.layer.idx].hi - plain[band.layer.idx].lo or moved < -0.5 or moved > 1.5 then ok = false end
            if band.layer.type == "straight-rail" and (band.lo + band.hi) / 2 % 2 ~= 0 then ok = false end
        end
        check(ok, "bands beside a wall " .. width .. " wide: tracks an even distance out")
    end
end

--- How many separate lines a layer's walls make (joined side by side).
local function pieces_of(plan, idx)
    local cells, pieces = {}, 0
    for _, e in ipairs(plan.entities) do
        if e.layer == idx then cells[math.floor(e.position.x) .. "," .. math.floor(e.position.y)] = { math.floor(e.position.x), math.floor(e.position.y) } end
    end
    while next(cells) do
        local key, c = next(cells)
        pieces = pieces + 1
        local todo = { c }
        cells[key] = nil
        while todo[1] do
            local at = table.remove(todo)
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local k = at[1] + d[1] .. "," .. at[2] + d[2]
                if cells[k] then todo[#todo + 1] = cells[k]; cells[k] = nil end
            end
        end
    end
    return pieces
end

-- Walls beside the tracks have no holes: each is one line; tracks keep their distance
do
    local stack = { [-3] = wall(-3), [-2] = rail(-2), [-1] = wall(-1), [0] = wall(0, 2), [1] = rail(1), [2] = wall(2, 2), [3] = rail(3), [4] = wall(4) }
    local cut, curves = 0, calm(1357, 8, 0.7, 50)
    for _, points in ipairs(curves) do
        local plan = helpers.plan(points, stack, nil, false, 2)
        for _, idx in ipairs({ -3, -1, 0, 2, 4 }) do
            if pieces_of(plan, idx) ~= 1 then cut = cut + 1 end
        end
    end
    check(cut == 0, "walls between and beside tracks: each one unbroken line (" .. cut .. " of " .. 5 * #curves .. " not)")
end

-- A corner tighter than the walls inside it: the track cuts it, with a warning, and the walls stay whole
do
    local corner = { { x = -60.5, y = 0.5 }, { x = -2, y = 0.5 }, { x = 0.5, y = 2 }, { x = 0.5, y = 60.5 } }
    for _, out in ipairs({ 0, 6, 18 }) do
        local left, right = wall(-1), wall(1)
        left.offset, right.offset = out, out
        local plan = helpers.plan(corner, { [-1] = left, [0] = rail(0), [1] = right }, nil, false, 2)
        check(#plan.warnings == 1 and pieces_of(plan, -1) == 1 and pieces_of(plan, 1) == 1, "a tight corner, walls " .. out .. " out: whole, and one warning")
    end
end

-- A bend too tight for the track inside it: that one is fitted on its own, with a warning
do
    local far = { idx = 1, type = "empty", size = 30, offset = 0 }
    local hook = { { x = 0, y = 0 }, { x = 60, y = 0 }, { x = 75, y = 15 }, { x = 75, y = 75 } }
    local plan = helpers.plan(hook, { [0] = rail(0), [1] = far, [2] = rail(2) }, nil, false, 2)
    local last, joined = {}, true
    for _, e in ipairs(plan.entities) do
        if e.track then
            local before = last[e.layer]
            if before and (before.x ~= e.track.from.x or before.y ~= e.track.from.y) then joined = false end
            last[e.layer] = e.track.to
        end
    end
    check(joined and last[0] and last[2], "a bend too tight for the inner track: both tracks still whole")
    check(#plan.warnings > 0, "... and a warning there")
end

-- One bend, one warning, however many tracks have no room in it
do
    local hook = { { x = 0, y = 0 }, { x = 60, y = 0 }, { x = 75, y = 15 }, { x = 75, y = 75 } }
    local layers = { [0] = rail(0), [1] = { idx = 1, type = "empty", size = 30, offset = 0 } }
    for k = 2, 5 do
        layers[k] = rail(k, { offset = 2 })
        local count = #helpers.plan(hook, layers, nil, false, 2).warnings
        check(count == 1, "a bend too tight for " .. k - 1 .. " tracks: one warning, not " .. count)
    end
end

--- The furthest a plan's walls are from the curve as drawn, in tiles.
local function stray(plan, points, closed)
    local job, worst = planner.new_job(curve_of(points, closed), { [0] = wall(0) }), 0
    planner.step(job, math.huge)
    local frames, index = frames_of(job.points)
    for _, e in ipairs(plan.entities) do
        if e.name == "wall" then worst = math.max(worst, select(2, geometry.nearest_frame(frames, index, e.position))) end
    end
    return math.sqrt(worst)
end

-- Bends far too tight for track: everything swings wide with it. Track that can't get round
-- a loop at all: nothing goes after it.
do
    local walled = { [-1] = wall(-1), [0] = rail(0, { smoothing = 6 }), [1] = wall(1) }
    local hairpin = { { x = 0, y = 0 }, { x = 80, y = 0 }, { x = 90, y = 8 }, { x = 80, y = 16 }, { x = 0, y = 16 } }
    local circle = {}
    for k = 0, 7 do circle[k + 1] = { x = 12 * math.cos(k * math.pi / 4), y = 12 * math.sin(k * math.pi / 4) } end
    for name, points in pairs({ hairpin = hairpin, circle = circle }) do
        local plan = helpers.plan(points, walled, nil, name == "circle", 2)
        local away = stray(plan, points, name == "circle")
        check(away > 5 and away < 20 and #plan.warnings > 0, "a " .. name .. " too tight for rails: walls go along with the track (" .. math.floor(away) .. " tiles off), with warnings")
    end
    local folded = { { x = 27.26, y = 58.13 }, { x = -30.26, y = -7.28 }, { x = 16.6, y = 33.25 } }
    local plan = helpers.plan(folded, walled, nil, true, 2)
    local away = stray(plan, folded, true)
    check(away < 5 and #plan.warnings > 0, "track lost on a loop: walls stay by the curve (" .. math.floor(away) .. " tiles off), with warnings")
    walled[0].smoothing = 2
    check(helpers.canonical(plan) == helpers.canonical(helpers.plan(folded, walled, nil, true)), "... laid out from the curve, with the preset's smoothing")
end

-- Track that leaves the curve as drawn says so, also where sharp corners were rounded for it
do
    local walled = { [-1] = wall(-1), [0] = rail(0), [1] = wall(1) }
    local wave = {}
    for i = 0, 16 do wave[i + 1] = { x = math.floor((i + 1) / 2) * 50, y = math.floor(i / 2) % 2 * 50 } end
    check(#helpers.plan(wave, walled, nil, false, 2).warnings >= 6, "corners cut on a square wave: warnings")
    check(#helpers.plan({ { x = 0, y = 0 }, { x = 50, y = 0 }, { x = 51, y = 1 }, { x = 51, y = 50 } }, walled, nil, false, 2).warnings == 1, "a right angle cut: one warning")
    local silent, r = 0, helpers.rng(77)
    for _ = 1, 60 do
        local points = helpers.random_points(r)
        if helpers.take() then
            local plan = helpers.plan(points, walled, nil, false, 2)
            if stray(plan, points) > 8 and #plan.warnings == 0 then silent = silent + 1 end
        end
    end
    check(silent == 0, "random curves: walls far from the curve without a warning (" .. silent .. ")")
    local calm_warnings = 0
    for _, points in ipairs(calm(2468, 30, 0.6, 60)) do
        if helpers.take() then calm_warnings = calm_warnings + #helpers.plan(points, walled, nil, false, 2).warnings end
    end
    check(calm_warnings == 0, "calm curves: no warnings (" .. calm_warnings .. ")")
end

-- A track not placed counts like any other, and without tracks nothing changes
do
    local points = calm(8, 1, 0.7, 50)[1]
    local function walls(plan) local out = {} for _, e in ipairs(plan.entities) do if e.name == "wall" then out[#out + 1] = e.position.x .. "," .. e.position.y end end return table.concat(out, " ") end
    local on = helpers.plan(points, { [0] = wall(0), [1] = rail(1), [2] = wall(2) }, nil, false, 2)
    local off = helpers.plan(points, { [0] = wall(0), [1] = rail(1, { place = false }), [2] = wall(2) }, nil, false, 2)
    check(walls(on) == walls(off) and #off.entities < #on.entities, "a track not placed: the walls stay where they were")
    local no_rails = { [0] = wall(0, 2), [1] = wall(1) }
    check(helpers.canonical(helpers.plan(points, no_rails, nil, false, 2)) == helpers.canonical(helpers.plan(points, no_rails)), "no rail layer: laid out from the curve")
    local dot = helpers.plan({ { x = 0, y = 0 }, { x = 0.4, y = 0 } }, { [0] = wall(0), [1] = rail(1) }, nil, false, 2)
    check(#dot.entities > 0, "a curve shorter than a piece of track: still planned")
end

-- Random curves and stacks: nothing overlaps, and the same plan however it's sliced
do
    local r = helpers.rng(31337)
    local overlaps, sliced = 0, 0
    for it = 1, 40 do
        local points, layers = helpers.random_points(r), helpers.random_layers(r)
        layers[1] = layers[1] or rail(1)
        layers[-1] = rail(-1, { offset = r.int(0, 3), elevated = it % 5 == 0, ramps = true, signal_spacing = 2 })
        local closed = #points >= 3 and it % 2 == 0
        local mine = helpers.take()
        local plan = mine and helpers.plan(points, layers, nil, closed, it % 7) or { entities = {} }
        local taken = {}
        for _, e in ipairs(plan.entities) do
            local cells = {}
            if e.track then
                if not e.name:find("^elevated") then for _, c in ipairs(rails.cells(e.name, e.direction)) do cells[#cells + 1] = { math.floor(e.position.x + c[1]), math.floor(e.position.y + c[2]) } end end
            elseif e.name == "rail-support" then
                for _, c in ipairs(rails.support_cells(e.direction)) do cells[#cells + 1] = { e.position.x + c[1], e.position.y + c[2] } end
            elseif e.name ~= "rail-signal" then
                for dx = 0, e.size - 1 do for dy = 0, e.size - 1 do cells[#cells + 1] = { math.floor(e.position.x - e.size / 2 + 0.5) + dx, math.floor(e.position.y - e.size / 2 + 0.5) + dy } end end
            end
            for _, c in ipairs(cells) do
                local key = math.floor(c[1]) .. "," .. math.floor(c[2])
                if taken[key] and not (taken[key] == "track" and e.track) then overlaps = overlaps + 1 end
                taken[key] = e.track and "track" or "other"
            end
        end
        if mine and it % 4 == 0 and helpers.canonical(helpers.plan(points, layers, 37, closed, it % 7)) ~= helpers.canonical(plan) then sliced = sliced + 1 end
    end
    check(overlaps == 0, "random stacks: nothing overlaps (" .. overlaps .. ")")
    check(sliced == 0, "random stacks: the same plan done a little at a time (" .. sliced .. " differ)")
end

print(string.format("%d/%d follow the rails checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
