--- Catmull-Rom spline: passes through every control point, and each point only
--- bends the curve between its neighbours. Alpha sets the knot spacing: 0 uniform,
--- 0.5 centripetal (the default: never forms cusps or self-loops within a
--- segment), 1 chordal.
local vect = require("scripts.vector_math")

local lib = {}

lib.ALPHA = 0.5

--- @class CatmullRomSegment
--- @field p Vector[]   # 4 points: before, start, end, after
--- @field t number[]   # 4 knots

--- @param p0 Vector
--- @param p1 Vector
--- @param p2 Vector
--- @param p3 Vector
--- @param alpha number
--- @return CatmullRomSegment
local function segment(p0, p1, p2, p3, alpha)
    local t0 = 0
    local t1 = t0 + vect.distance(p0, p1) ^ alpha
    local t2 = t1 + vect.distance(p1, p2) ^ alpha
    local t3 = t2 + vect.distance(p2, p3) ^ alpha
    return { p = { p0, p1, p2, p3 }, t = { t0, t1, t2, t3 } }
end

--- Point on a segment, s in [0, 1] from its start to its end (Barry-Goldman).
--- @param seg CatmullRomSegment
--- @param s number
--- @return Vector
function lib.evaluate(seg, s)
    local x, y = lib.evaluate_xy(seg, s)
    return { x = x, y = y }
end

--- lib.evaluate as two numbers (no tables: the sampler calls it for every sample).
--- @param seg CatmullRomSegment
--- @param s number
--- @return number x, number y
function lib.evaluate_xy(seg, s)
    local p, k = seg.p, seg.t
    local k1, k2, k3, k4 = k[1], k[2], k[3], k[4]
    local t = k2 + s * (k3 - k2)
    -- each step interpolates between two points for t in [ta, tb]: weights (tb - t) / span and (t - ta) / span
    local w1, w2 = (k2 - t) / (k2 - k1), (t - k1) / (k2 - k1)
    local a1x, a1y = w1 * p[1].x + w2 * p[2].x, w1 * p[1].y + w2 * p[2].y
    w1, w2 = (k3 - t) / (k3 - k2), (t - k2) / (k3 - k2)
    local a2x, a2y = w1 * p[2].x + w2 * p[3].x, w1 * p[2].y + w2 * p[3].y
    w1, w2 = (k4 - t) / (k4 - k3), (t - k3) / (k4 - k3)
    local a3x, a3y = w1 * p[3].x + w2 * p[4].x, w1 * p[3].y + w2 * p[4].y
    w1, w2 = (k3 - t) / (k3 - k1), (t - k1) / (k3 - k1)
    local b1x, b1y = w1 * a1x + w2 * a2x, w1 * a1y + w2 * a2y
    w1, w2 = (k4 - t) / (k4 - k2), (t - k2) / (k4 - k2)
    local b2x, b2y = w1 * a2x + w2 * a3x, w1 * a2y + w2 * a3y
    w1, w2 = (k3 - t) / (k3 - k2), (t - k2) / (k3 - k2)
    return w1 * b1x + w2 * b2x, w1 * b1y + w2 * b2y
end

--- Segments through the points. Open curves get reflected end neighbours so the
--- curve starts at the first point and ends at the last; closed curves wrap.
--- @param points Vector[]  # at least 2, no consecutive duplicates
--- @param closed boolean
--- @param alpha number|nil  # (default lib.ALPHA)
--- @return CatmullRomSegment[]
function lib.segments(points, closed, alpha)
    alpha = alpha or lib.ALPHA
    local n = #points
    local segs = {}
    if closed then
        for i = 1, n do
            local p0 = points[(i - 2) % n + 1]
            local p1 = points[i]
            local p2 = points[i % n + 1]
            local p3 = points[(i + 1) % n + 1]
            segs[i] = segment(p0, p1, p2, p3, alpha)
        end
    else
        for i = 1, n - 1 do
            local p1, p2 = points[i], points[i + 1]
            local p0 = points[i - 1] or vect.sub(vect.scale(2, p1), p2)
            local p3 = points[i + 2] or vect.sub(vect.scale(2, p2), p1)
            segs[i] = segment(p0, p1, p2, p3, alpha)
        end
    end
    return segs
end

--- Append samples (plus `origin`) for s in (s_start, s_end] so that no step is
--- longer than max_step; (ax, ay) and (bx, by) are the points at s_start and s_end.
local function sample_range(seg, s_start, ax, ay, s_end, bx, by, max_step, origin, out)
    local dx, dy = ax - bx, ay - by
    if math.sqrt(dx * dx + dy * dy) <= max_step then
        out[#out + 1] = { x = bx + origin.x, y = by + origin.y }
    else
        local s_mid = 0.5 * (s_start + s_end)
        local mx, my = lib.evaluate_xy(seg, s_mid)
        sample_range(seg, s_start, ax, ay, s_mid, mx, my, max_step, origin, out)
        sample_range(seg, s_mid, mx, my, s_end, bx, by, max_step, origin, out)
    end
end

--- Pieces each segment is split into before adaptive subdivision, so a segment
--- that bulges between close endpoints is still sampled.
local PIECES = 4

--- Longest piece (tiles, end to end): a long segment gets twice the pieces, and
--- again, until its pieces are this short. A piece is sampled in one go, so this
--- bounds the work per call; halving pieces gives the same samples as the
--- subdivision would (only segments longer than PIECES * MAX_PIECE are affected).
local MAX_PIECE = 64

--- Pieces for a segment: PIECES, doubled until they are at most MAX_PIECE long.
--- @param seg CatmullRomSegment
--- @return integer
local function pieces_of(seg)
    local n, length = PIECES, vect.distance(seg.p[2], seg.p[3])
    while length / n > MAX_PIECE do n = n * 2 end
    return n
end

--- @class CatmullRomSampler
--- @field origin Vector          # math is done relative to the first point for precision
--- @field segments CatmullRomSegment[]
--- @field max_step number
--- @field seg integer           # segment being sampled
--- @field piece integer         # next piece of it (-1: the start point not emitted yet)
--- @field pieces integer        # pieces of that segment
--- @field done boolean

--- @param points Vector[]
--- @param max_step number
--- @param closed boolean
--- @param alpha number|nil
--- @return CatmullRomSampler
function lib.new_sampler(points, max_step, closed, alpha)
    local origin = { x = points[1].x, y = points[1].y }
    local relative = {}
    for i, p in ipairs(points) do relative[i] = vect.sub(p, origin) end
    return {
        origin = origin,
        segments = lib.segments(relative, closed, alpha),
        max_step = max_step,
        seg = 1,
        piece = -1,
        done = false,
    }
end

--- Emit samples (world coordinates) into `out`.
--- @param sampler CatmullRomSampler
--- @param out Vector[]
--- @param budget number  # max samples to emit (a piece is never split)
--- @return number used
function lib.step(sampler, out, budget)
    local used = 0
    local segments = sampler.segments
    if sampler.piece < 0 then
        table.insert(out, vect.add(lib.evaluate(segments[1], 0), sampler.origin))
        sampler.piece, sampler.pieces = 0, pieces_of(segments[1])
        used = used + 1
    end
    while segments[sampler.seg] and used < budget do
        local seg, k, n = segments[sampler.seg], sampler.piece, sampler.pieces
        local before = #out
        local ax, ay = lib.evaluate_xy(seg, k / n)
        local bx, by = lib.evaluate_xy(seg, (k + 1) / n)
        sample_range(seg, k / n, ax, ay, (k + 1) / n, bx, by, sampler.max_step, sampler.origin, out)
        used = used + #out - before
        if k + 1 < n then
            sampler.piece = k + 1
        else
            sampler.seg, sampler.piece = sampler.seg + 1, 0
            if segments[sampler.seg] then sampler.pieces = pieces_of(segments[sampler.seg]) end
        end
    end
    sampler.done = segments[sampler.seg] == nil
    return used
end

return lib
