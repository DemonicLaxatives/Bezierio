---@diagnostic disable: undefined-global
-- Editing control points (scripts/curve/curve.lua): insert, reverse, and where a
-- shift-click inserts a point.
--   lua5.4 tests/unit/curve_edit.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local curve_lib = require("scripts.curve.curve")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

local function make(points, closed)
    local c = curve_lib.new()
    for _, p in ipairs(points) do curve_lib.append(c, p) end
    c.closed = closed or false
    return c
end

local function xs(c)
    local out = {}
    for i, p in ipairs(c.points) do out[i] = string.format("%g,%g", p.x, p.y) end
    return table.concat(out, " ")
end

-- insert / reverse
local c = make({ { x = 0, y = 0 }, { x = 10, y = 0 } })
check(curve_lib.insert(c, 2, { x = 5.004, y = 1 }) == 2 and xs(c) == "0,0 5,1 10,0", "insert in the middle, rounded")
check(curve_lib.insert(c, 99, { x = 20, y = 0 }) == 4, "insert past the end appends")
check(curve_lib.insert(c, 0, { x = -10, y = 0 }) == 1 and c.points[1].x == -10, "insert before the start")
-- Reverse: the points stay put, the curve runs the other way
local before = xs(c)
curve_lib.reverse(c)
check(xs(c) == before and curve_lib.is_reversed(c), "reverse keeps the points")
local forward = curve_lib.samples(make({ { x = 0, y = 0 }, { x = 10, y = 5 }, { x = 20, y = 0 } }), 0.25)
local rc = make({ { x = 0, y = 0 }, { x = 10, y = 5 }, { x = 20, y = 0 } })
curve_lib.reverse(rc)
local backward = curve_lib.samples(rc, 0.25)
local same = #forward == #backward
for i = 1, #forward do
    local f, b = forward[i], backward[#backward + 1 - i]
    if not b or math.abs(f.x - b.x) > 1e-9 or math.abs(f.y - b.y) > 1e-9 then same = false end
end
check(same, "an open curve is sampled exactly backwards")
local loop = make({ { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 10, y = 10 }, { x = 0, y = 10 } }, true)
curve_lib.reverse(loop)
local ls = curve_lib.samples(loop, 0.25)
check(ls[1].x == 0 and ls[1].y == 0 and ls[#ls].x == 0 and ls[#ls].y == 0, "a reversed loop still starts and ends at P1")
check(ls[3].y > 0 and math.abs(ls[3].x) < 1, "and heads for P4 first")
curve_lib.reverse(loop)
check(not curve_lib.is_reversed(loop), "reverse twice: back to forwards")

-- insertion_index on an open line P1 (0,0) - P2 (10,0) - P3 (20,0)
local line = make({ { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 20, y = 0 } })
check(curve_lib.insertion_index(line, { x = 5, y = 1 }) == 2, "between P1 and P2")
check(curve_lib.insertion_index(line, { x = 15, y = -1 }) == 3, "between P2 and P3")
check(curve_lib.insertion_index(line, { x = -3, y = 0.5 }) == 1, "before the start")
check(curve_lib.insertion_index(line, { x = 25, y = 0 }) == 4, "after the end")
check(curve_lib.insertion_index(line, { x = 0.5, y = 3 }) == 2, "beside P1, not before it")

-- The nearest stretch of curve, not the nearest chord: an S-bend
local bend = make({ { x = 0, y = 0 }, { x = 10, y = 10 }, { x = 20, y = 0 }, { x = 30, y = 10 } })
check(curve_lib.insertion_index(bend, { x = 15, y = 5 }) == 3, "middle of the S")

-- A closed square: the closing stretch from P4 back to P1 appends
local square = make({ { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 10, y = 10 }, { x = 0, y = 10 } }, true)
check(curve_lib.insertion_index(square, { x = 5, y = 11 }) == 4, "loop: between P3 and P4")
check(curve_lib.insertion_index(square, { x = -1, y = 5 }) == 5, "loop: between P4 and P1")
check(curve_lib.insertion_index(square, { x = 5, y = -1 }) == 2, "loop: between P1 and P2")

-- Duplicate points: insert after the whole run
local dup = make({ { x = 0, y = 0 }, { x = 0, y = 0 }, { x = 10, y = 0 } })
check(curve_lib.insertion_index(dup, { x = 5, y = 0.5 }) == 3, "after a run of duplicates")

-- Too few points: append
check(curve_lib.insertion_index(make({ { x = 1, y = 1 } }), { x = 5, y = 5 }) == 2, "one point: append")
check(curve_lib.insertion_index(make({}), { x = 5, y = 5 }) == 1, "no points: append")

-- Inserting where the curve already passes keeps it drawable and in order
local r = helpers.rng(7)
for _ = 1, 50 do
    local pts = helpers.random_points(r)
    local closed = #pts >= 3 and r.int(0, 1) == 1
    local cv = make(pts, closed)
    local samples = curve_lib.samples(cv, 0.25)
    if #samples > 2 then
        local target = samples[r.int(2, #samples - 1)]
        local idx = curve_lib.insertion_index(cv, target)
        check(idx >= 1 and idx <= #cv.points + 1, "index in range")
        curve_lib.insert(cv, idx, target)
        check(curve_lib.is_drawable(cv), "still drawable")
    end
end

-- A "closed" spline needs 3 distinct points (a double click repeats one)
do
    local c = curve_lib.new()
    for _, p in ipairs({ { x = 0, y = 0 }, { x = 0, y = 0 }, { x = 10, y = 0 } }) do curve_lib.append(c, p) end
    c.closed = true
    check(not curve_lib.is_closed(c), "two distinct points: not a loop")
    curve_lib.append(c, { x = 5, y = 8 })
    check(curve_lib.is_closed(c), "three distinct points: a loop")
end

-- Moves, turns and scales: the old samples, moved by lib.similarity, lie on the
-- curve sampled again (what jobs.lua relies on to move the drawn curve)
do
    local function nearest(p, list)
        local best = math.huge
        for _, q in ipairs(list) do best = math.min(best, (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2) end
        return math.sqrt(best)
    end
    local function moved(handles, f)
        local out = {}
        for i, h in ipairs(handles) do out[i] = f(h) end
        return out
    end
    local exact = function(h) return { x = -2 * h.y + 3, y = 2 * h.x - 5 } end -- a quarter turn, twice the size
    local c30, s30 = math.cos(math.rad(30)), math.sin(math.rad(30))
    local rounded = function(h) return { x = 1.3 * (c30 * h.x - s30 * h.y) + 7.25, y = 1.3 * (s30 * h.x + c30 * h.y) } end
    for _, case in ipairs({
        { "circle", { { x = 0.5, y = 0.5 }, { x = 12.5, y = 0.5 } } },
        { "ellipse", { { x = 0, y = 0 }, { x = 15, y = 4 }, { x = -2, y = 7 } } },
        { "arc", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 0, y = -10 } } },
        { "rectangle", { { x = 0.5, y = 0.5 }, { x = 20.5, y = 12.5 }, { x = 16.5, y = 8.5 } } },
        { "rectangle, tilted", { { x = 0.5, y = 0.5 }, { x = 20.5, y = 12.5 }, { x = 16.5, y = 8.5 }, { x = 10.5, y = 3.5 } } },
        { "polygon", { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 10, y = 17 }, { x = 14, y = 0 } } },
        { "spiral", { { x = 0, y = 0 }, { x = 4, y = 0 }, { x = 14, y = 0 }, { x = 0, y = 30 } } },
        { "wave", { { x = 0, y = 0 }, { x = 60, y = 0 }, { x = 7.5, y = 6 } } },
        { "catmull_rom", { { x = 0, y = 0 }, { x = 10, y = 5 }, { x = 20, y = -3 }, { x = 25, y = 10 } } },
    }) do
        local kind, handles = case[1]:match("^[%w_]+"), case[2]
        local old = helpers.shape_curve(kind, handles)
        local from, samples = curve_lib.snapshot(old), curve_lib.samples(old, 0.25)
        for name, f in pairs({ exact = exact, rounded = rounded }) do
                local new = helpers.shape_curve(kind, moved(handles, f))
            local t = curve_lib.similarity(from, new)
            -- (a rectangle without a tilt keeps to the map's axes: its handles turned don't turn it)
            if case[1] == "rectangle" then
                check(t == nil, "an untilted rectangle, " .. name .. ": no turn")
                new = helpers.shape_curve(kind, moved(handles, function(h) return { x = 1.5 * h.x + 2, y = 1.5 * h.y - 3 } end))
                t = curve_lib.similarity(from, new)
            end
            check(t ~= nil, kind .. ", " .. name .. ": a move, turn and scale")
            if t then
                local fresh, worst = curve_lib.samples(new, 0.25), 0
                for _, p in ipairs(samples) do worst = math.max(worst, nearest(curve_lib.apply(t, p), fresh)) end
                check(worst < 0.2, kind .. ", " .. name .. ": moved samples on the curve (" .. string.format("%.3f", worst) .. " off)")
            end
        end
        -- anything else is no move
        local bent = moved(handles, function(h) return h end)
        bent[2] = { x = bent[2].x + 1, y = bent[2].y }
        -- (any two points are a move, turn and scale of any other two: not for a circle)
        if #handles > 2 then
            check(curve_lib.similarity(from, helpers.shape_curve(kind, bent)) == nil, kind .. ": a handle moved alone")
        end
        check(curve_lib.similarity(from, helpers.shape_curve(kind, handles, true)) == nil, kind .. ": reversed")
    end
    local spiral = helpers.shape_curve("spiral", { { x = 0, y = 0 }, { x = 4, y = 0 }, { x = 14, y = 0 }, { x = 0, y = 30 } })
    local from = curve_lib.snapshot(spiral)
    curve_lib.set_option(spiral, "counterclockwise", true)
    check(curve_lib.similarity(from, spiral) == nil, "an option changed")
    local loop = make({ { x = 0, y = 0 }, { x = 10, y = 5 }, { x = 20, y = -3 } })
    from = curve_lib.snapshot(loop)
    loop.closed = true
    check(curve_lib.similarity(from, loop) == nil, "a spline closed")
    curve_lib.translate(loop, 3.5, -2)
    from = curve_lib.snapshot(loop)
    curve_lib.translate(loop, 10, 0.25)
    local t = curve_lib.similarity(from, loop)
    check(t and t.a == 1 and t.b == 0 and math.abs(t.x - 10) < 1e-9 and math.abs(t.y - 0.25) < 1e-9, "the move tool: a move")
    -- between: undo one, do the other
    local f, g, p = { a = 0.8, b = 0.6, x = 3, y = -1 }, { a = -1.5, b = 0.2, x = 7, y = 4 }, { x = 2.5, y = -9 }
    local q, r = curve_lib.apply(curve_lib.between(f, g), curve_lib.apply(f, p)), curve_lib.apply(g, p)
    check(math.abs(q.x - r.x) < 1e-9 and math.abs(q.y - r.y) < 1e-9, "between")
end

-- Freehand: a stroke, simplified, in a list of its own
do
    local c = make({ { x = 1, y = 1 }, { x = 2, y = 2 } }, true)
    c.kind = "freehand"
    local stroke = {}
    for i = 0, 20 do stroke[#stroke + 1] = { x = i, y = (i % 2) * 0.2 } end -- a wobbly line
    for i = 1, 20 do stroke[#stroke + 1] = { x = 20, y = i + 0.004 } end    -- then a corner
    curve_lib.set_stroke(c, stroke)
    local pts = curve_lib.active(c)
    check(#pts == 3 and pts[2].x == 20 and pts[2].y == 0 and pts[3].y == 20, "stroke: the corners kept, rounded")
    check(#c.points == 2 and c.points[2].x == 2, "stroke: the spline's points untouched")
    check(not curve_lib.is_closed(c) and curve_lib.is_drawable(c), "freehand: drawn, open by default")
    c.closed = true
    check(not curve_lib.is_closed(c), "freehand: the spline's closed flag isn't its own")
    check(curve_lib.set_option(c, "closed", true) and curve_lib.is_closed(c), "freehand: closed by its own option")
    local looped = curve_lib.from_data(curve_lib.to_data(c))
    check(looped and curve_lib.is_closed(looped) and not looped.closed, "freehand: closed in export and import")
    c.kind = "catmull_rom"
    check(c.options.freehand.closed and not curve_lib.loops(curve_lib.new()), "freehand's option stays its own")
    c.kind, c.closed = "freehand", false
    curve_lib.set_option(c, "closed", false)
    check(#curve_lib.samples(c, 0.5) > 40, "freehand: sampled as a spline")
    curve_lib.set_stroke(c, { { x = 5, y = 5 } })
    check(#curve_lib.active(c) == 1, "a new stroke replaces the last")
    curve_lib.set_stroke(c, stroke)
    curve_lib.set_stroke(c, { { x = 20, y = 20 }, { x = 25, y = 20 } }, true)
    pts = curve_lib.active(c)
    check(#pts == 4 and pts[3].y == 20 and pts[4].x == 25, "append: after the last, a repeated end point dropped")
    curve_lib.set_stroke(c, stroke)
    local copy = curve_lib.from_data(curve_lib.to_data(c))
    check(copy and copy.kind == "freehand" and #curve_lib.active(copy) == 3 and #copy.points == 0, "freehand: export and import")
end

print(string.format("%d/%d curve edit checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
