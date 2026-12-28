--- What the planner's stages share: costs, the sample step, cell keys, extra
--- item counts, distances from the line everything is laid out from, and grid helpers.
local geometry = require("scripts.build.geometry")

local lib = {}

--- Max distance between curve samples, in tiles.
lib.SAMPLE_STEP = 0.25

--- Spacing of the extra probes past the ends of an open curve, in tiles.
lib.END_PROBE_STEP = 0.2

--- Work units per operation, for budgeting: in proportion to the time each takes
--- (measured outside the game, Lua 5.4, on the bench scenario's curve), so that a
--- unit is about the same time whatever the work (see jobs.DEFAULT_BUDGET).
lib.COST = {
    sample = 0.35,  -- one curve sample
    frame = 0.5,    -- one pass over one sample (tangent / fill / normal + index / bend)
    sweep = 0.05,   -- one probe across the curve
    cell = 11,      -- classifying and placing one cell (geometry.grid_distance: searches the index)
    near = 2,       -- ... when the shortcut applies (geometry.grid_distance_near)
    square = 6,    -- geometry.square_distance
    nearest = 6,    -- geometry.nearest_frame
    join = 0.5,     -- the joins stage: looking at one cell's corners
    place = 4,      -- trying one spaced entity position
}

--- A cell's key in the planner's tables (a number: cheaper than a string to
--- make and look up). Unique while |y| < 2^23, far beyond the map's edge.
--- @param x integer
--- @param y integer
--- @return integer
function lib.cell_key(x, y)
    return x * 16777216 + y
end

--- The point at distance u from the line at frame f, and the work it took.
--- @param job PlannerJob
--- @param f CurveFrame
--- @param u number
--- @return Vector, number used
function lib.offset_point(job, f, u)
    if job.follow and u ~= 0 then return geometry.square_offset_point(job.frames, job.index, f, u), lib.COST.square end
    return geometry.offset_point(f, u), 0
end

--- The line at distance u along the curve, a sample per tile, for fitting track.
--- @param job PlannerJob
--- @param u number
--- @return RailLine, number used
function lib.line_at(job, u)
    local line = { xs = {}, ys = {}, tx = {}, ty = {}, n = 0 }
    local frames = job.frames
    local step = math.max(1, math.floor(1 / lib.SAMPLE_STEP))
    local i, used = 1, 0
    while i <= #frames do
        local f = frames[i]
        local p, took = lib.offset_point(job, f, u)
        used = used + took
        line.n = line.n + 1
        line.xs[line.n], line.ys[line.n] = p.x, p.y
        line.tx[line.n], line.ty[line.n] = f.t.x, f.t.y
        if i < #frames and i + step > #frames then i = #frames else i = i + step end
    end
    return line, used
end

--- Tight-bend warnings nearer to each other than this (tiles) are the same bend's: about
--- the radius of the tightest track.
local SAME_BEND = 13

--- Warn about a bend, once, however many layers have trouble there.
--- @param plan BuildPlan
--- @param at Vector
function lib.warn_bend(plan, at)
    for _, w in ipairs(plan.warnings) do
        if geometry.dist2(w, at) < SAME_BEND * SAME_BEND then return end
    end
    table.insert(plan.warnings, { x = at.x, y = at.y })
end

--- Item counts beyond the layer's own item (undergrounds, pumps), for the totals.
--- @param plan BuildPlan
--- @param idx integer
--- @param item string|nil
function lib.count_extra(plan, idx, item)
    if not item then return end
    plan.extra_counts[idx] = plan.extra_counts[idx] or {}
    plan.extra_counts[idx][item] = (plan.extra_counts[idx][item] or 0) + 1
end

--- @param x integer
--- @param y integer
--- @param checkerboard integer|nil
--- @return boolean
function lib.checkerboard_keep(x, y, checkerboard)
    if not checkerboard or checkerboard == 0 then return true end
    local size = math.abs(checkerboard)
    local parity = (math.floor(x / size) + math.floor(y / size)) % 2
    return (parity == 0) == (checkerboard > 0)
end

--- Two nearest grid-aligned centres for an entity of `size` along one axis.
function lib.snap_candidates(x, size)
    local a
    if size % 2 == 1 then
        a = math.floor(x) + 0.5
    else
        a = math.floor(x + 0.5)
    end
    local b = a + ((x >= a) and 1 or -1)
    return a, b
end

--- @param center Vector
--- @param size integer
--- @return integer, integer  # left-top cell
function lib.footprint_origin(center, size)
    return math.floor(center.x - size / 2 + 0.5), math.floor(center.y - size / 2 + 0.5)
end

return lib
