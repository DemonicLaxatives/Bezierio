--- Geometry of a sampled curve, measured on the tile grid.
---
--- Every sample gets a frame: position `p`, unit tangent `t`, unit normal `n` (to the
--- right of the direction of travel P1 -> Pn in Factorio's y-down world) and
--- `w = |n.x| + |n.y|`.
---
--- Distances across the curve are in "grid units": u = d / w, the width of one grid
--- cell projected onto the normal. A band one unit wide is then a 4-connected
--- staircase on diagonals (no corner-only joins between walls).
local vect = require("scripts.vector_math")
local abs, sqrt, floor = math.abs, math.sqrt, math.floor

local lib = {}

--- @class CurveFrame
--- @field p Vector  # position
--- @field t Vector  # unit tangent
--- @field n Vector  # unit normal
--- @field w number  # |n.x| + |n.y|
--- @field s number   # for grid_distance_near (lib.reach_frame, with the normal)
--- @field tt number
--- @field q number

--- Quantization of u: on rational slopes (45° especially) cell centres land exactly on
--- band edges, and sampling noise (~1e-5) would otherwise push both cells of a
--- staircase step out of the band, breaking 4-connectivity.
local U_QUANTUM = 1024

--- Bucket size of the spatial index, in tiles.
local BUCKET = 4

--- Max |along-tangent offset| for a frame to count as a foot point of a position
--- (samples are at most 0.25 apart).
local FOOT_TOLERANCE = 0.3

--- More than samples are apart (0.25 at most), for square_distance's search.
local STEP = 0.26

--- grid_distance looks at foot points up to SCAN_RADIUS * nearest distance + SCAN_SLACK away.
local SCAN_RADIUS, SCAN_SLACK = 1.415, 0.05

--- grid_distance_near applies where the stretch of curve around the cell turns by at
--- most this much (radians) ...
local NEAR_TURN = math.pi / 2
--- ... and bends gently enough: bend (per tile) * distance stays below this (< 1, the
--- margin for rounding).
local NEAR_BEND = 0.9

--- @param a Vector
--- @param b Vector
--- @return number
function lib.dist2(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return dx * dx + dy * dy
end

--- Unit tangent at sample i from its neighbours (zero vector for repeated points).
--- On a closed loop the first and last samples are the same point, so their
--- neighbours wrap around.
--- @param points Vector[]
--- @param i integer
--- @param closed boolean|nil
--- @return Vector
function lib.raw_tangent(points, i, closed)
    local count = #points
    local a, b
    if closed and count > 2 then
        a = points[i - 1] or points[count - 1]
        b = points[i + 1] or points[2]
    else
        a = points[math.max(1, i - 1)]
        b = points[math.min(count, i + 1)]
    end
    return vect.normalize(vect.sub(b, a))
end

--- @param t Vector
--- @return boolean
function lib.is_zero(t)
    return t.x == 0 and t.y == 0
end

--- Fill in normal and grid width once the frame's tangent is final.
--- @param frame CurveFrame
function lib.finish_frame(frame)
    frame.n = vect.perpendicular(frame.t)
    frame.w = math.abs(frame.n.x) + math.abs(frame.n.y)
end

--- @alias FrameIndex table<integer, table<integer, integer[]>>  # bucket x -> bucket y -> frame indices

--- Add frame j to a spatial index.
--- @param index FrameIndex
--- @param frames CurveFrame[]
--- @param j integer
function lib.index_add(index, frames, j)
    local p = frames[j].p
    local bx, by = math.floor(p.x / BUCKET), math.floor(p.y / BUCKET)
    local column = index[bx]
    if not column then column = {}; index[bx] = column end
    local list = column[by]
    if not list then list = {}; column[by] = list end
    list[#list + 1] = j
end

--- Index of the frame nearest to `c` (exact): search rings of buckets outward until
--- no unsearched bucket can hold anything closer.
--- @param frames CurveFrame[]
--- @param index FrameIndex
--- @param c Vector
--- @return integer index, number squared_distance
function lib.nearest_frame(frames, index, c)
    local x, y = c.x, c.y
    local cx, cy = math.floor(x / BUCKET), math.floor(y / BUCKET)
    local best, best_d = 1, math.huge
    local r = 0
    while true do
        for bx = cx - r, cx + r do
            local column = index[bx]
            if column then
                local edge = (bx == cx - r) or (bx == cx + r)
                local step = edge and 1 or 2 * r
                for by = cy - r, cy + r, step do
                    local list = column[by]
                    if list then
                        for k = 1, #list do
                            local j = list[k]
                            local p = frames[j].p
                            local dx, dy = x - p.x, y - p.y
                            local d = dx * dx + dy * dy
                            if d < best_d or (d == best_d and j < best) then best, best_d = j, d end
                        end
                    end
                end
            end
        end
        -- Everything in rings beyond r is at least r * BUCKET away.
        if best_d <= (r * BUCKET) ^ 2 or r > 4096 then return best, best_d end
        r = r + 1
    end
end

--- Signed grid-unit distance of `c` measured from frame j, or nil when `c` isn't
--- beside the curve at that frame: more than half a cell ahead of or behind it
--- along the tangent. That cuts off the ends of open curves, and the spurs that
--- would otherwise stick out past hairpin tips and cusps (where the nearest point
--- is the tip, but the cell lies beyond it). On smooth stretches the nearest
--- sample is always within ~0.125 tiles along the tangent, so it never applies.
--- The searches below inline it for foot points: within FOOT_TOLERANCE along, a
--- cell is always beside the frame (|t.x| + |t.y| >= 1), so u is never nil there.
--- @param f CurveFrame
--- @param x number
--- @param y number
--- @return number|nil u, number along
local function frame_u(f, x, y)
    local rx, ry, t = x - f.p.x, y - f.p.y, f.t
    local along = rx * t.x + ry * t.y
    local along_u = along / (abs(t.x) + abs(t.y))
    if along_u < -0.5 or along_u >= 0.5 then return nil, along end
    return (rx * f.n.x + ry * f.n.y) / f.w, along
end

--- Signed grid-unit distance of a position from the curve, or nil when it lies
--- beyond the ends of the curve.
---
--- Normally measured from the nearest point. Where the curve passes near itself,
--- another branch can be (slightly) farther in plain distance but closer in grid
--- units; the position then belongs to that branch, otherwise lines would get gaps
--- at junctions. Only foot points within sqrt(2) * nearest distance can win.
--- @param frames CurveFrame[]
--- @param index FrameIndex
--- @param c Vector
--- @return number|nil u, integer|nil j  # j: the sample it belongs to
function lib.grid_distance(frames, index, c)
    local j0, d0 = lib.nearest_frame(frames, index, c)
    local x, y = c.x, c.y
    local best_u = frame_u(frames[j0], x, y)
    local best_j = j0

    local radius = math.sqrt(d0) * SCAN_RADIUS + SCAN_SLACK
    local radius2 = radius * radius
    for bx = math.floor((x - radius) / BUCKET), math.floor((x + radius) / BUCKET) do
        local column = index[bx]
        if column then
            for by = math.floor((y - radius) / BUCKET), math.floor((y + radius) / BUCKET) do
                local list = column[by]
                if list then
                    for k = 1, #list do
                        local j = list[k]
                        local f = frames[j]
                        local p = f.p
                        local dx, dy = x - p.x, y - p.y
                        if j ~= j0 and dx * dx + dy * dy <= radius2 then
                            local t = f.t
                            local along = dx * t.x + dy * t.y
                            if along <= FOOT_TOLERANCE and along >= -FOOT_TOLERANCE then
                                local n = f.n
                                local u = (dx * n.x + dy * n.y) / f.w
                                -- nearer, or as near and earlier (on straight stretches neighbours tie to the last bit)
                                if best_u == nil or abs(u) < abs(best_u) or (abs(u) == abs(best_u) and j < best_j) then
                                    best_u, best_j = u, j
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if not best_u then return nil end
    return math.floor(best_u * U_QUANTUM + 0.5) / U_QUANTUM, best_j
end

--- Signed distance of a position from a line of frames, as the larger of its offsets in
--- x and y to the nearest point (as the crow flies on a square: Chebyshev). Nil beyond
--- the ends of an open one.
---
--- On a straight it's grid_distance: the distance across, in grid cells. Around a bend
--- they differ, and this is the one tracks laid beside each other keep: a track shifted
--- by D in both x and y (rails.parallel) is exactly D away all along, so bands measured
--- like this never run into it.
---
--- The nearest point is searched on the straight lines between samples; where a whole
--- stretch is as near (it runs along x or y), the point nearest as usual counts. Any
--- sample bounds how far to look: the closer `h` is, the less there is to search.
--- @param frames CurveFrame[]
--- @param index FrameIndex
--- @param c Vector
--- @param h Vector|nil  # the position of a sample near c (default: the nearest one's)
--- @return number|nil u, integer|nil j  # j: the sample it belongs to
function lib.square_distance(frames, index, c, h)
    local x, y, n = c.x, c.y, #frames
    h = h or frames[lib.nearest_frame(frames, index, c)].p
    local first, last = frames[1].p, frames[n].p
    local open = lib.dist2(first, last) > 1e-6
    if open then
        -- Past an end: the end is the nearest sample, and c isn't beside it.
        local dh = lib.dist2(c, h)
        for _, j in ipairs({ 1, n }) do
            if lib.dist2(c, frames[j].p) <= dh and not frame_u(frames[j], x, y) and lib.nearest_frame(frames, index, c) == j then return nil end
        end
    end
    local best, best_e, best_j, best_t, best_side = math.max(abs(x - h.x), abs(y - h.y)) + 1e-3, math.huge, nil, 0, 0
    -- (lines are found by their first sample: up to a sample step further away)
    local reach = best + STEP
    for bx = floor((x - reach) / BUCKET), floor((x + reach) / BUCKET) do
        local column = index[bx]
        for by = floor((y - reach) / BUCKET), column and floor((y + reach) / BUCKET) or -math.huge do
            local list = column[by]
            local k, count = 1, list and #list or 0
            while k <= count do
                local j = list[k]
                local a = frames[j].p
                local rx, ry = x - a.x, y - a.y
                local ax, ay = abs(rx), abs(ry)
                local over = (ax > ay and ax or ay) - best - STEP
                k = k + 1
                if over > 0 then
                    -- (the next samples can't be nearer than this either: a step each)
                    local skip = floor(over / STEP)
                    if skip > 0 and list[k + skip - 1] == j + skip then k = k + skip end
                elseif j < n then
                    local b = frames[j + 1].p
                    local dx, dy = b.x - a.x, b.y - a.y
                    local len2 = dx * dx + dy * dy
                    -- The offsets fall and rise along the line: the least is where they
                    -- are equal, or at an end, or anywhere in between (the foot point).
                    for way = 1, len2 > 0 and 3 or 0 do
                        local t
                        if way == 1 then t = (rx * dx + ry * dy) / len2
                        elseif way == 2 then t = dx ~= dy and (rx - ry) / (dx - dy) or 0
                        else t = dx ~= -dy and (rx + ry) / (dx + dy) or 1 end
                        t = t < 0 and 0 or (t > 1 and 1 or t)
                        local ex, ey = rx - t * dx, ry - t * dy
                        local d, e = abs(ex), ex * ex + ey * ey
                        if abs(ey) > d then d = abs(ey) end
                        if d < best - 1e-6 or (d < best + 1e-6 and (e < best_e - 1e-9 or (e < best_e + 1e-9 and j < best_j))) then
                            best, best_e, best_j, best_t, best_side = d, e, j, t, dx * ey - dy * ex
                        end
                    end
                end
            end
        end
    end
    if not best_j then return nil end
    if open and ((best_j == 1 and best_t == 0) or (best_j == n - 1 and best_t == 1)) then
        -- (beside the end, the nearest point past it: as if the line ran on straight)
        best_j, best_t = best_j == 1 and best_t == 0 and 1 or n, 0
        local f = frames[best_j]
        best_side = ((x - f.p.x) * f.n.x + (y - f.p.y) * f.n.y) / f.w
        best = abs(best_side)
    end
    return math.floor((best_side < 0 and -best or best) * U_QUANTUM + 0.5) / U_QUANTUM, best_t < 0.5 and best_j or best_j + 1
end

-- The shortcut ---------------------------------------------------------------------
-- Nearly every cell lies beside a single stretch of the curve. There the distance to
-- the cell, frame by frame, falls to one minimum and rises again, and the cell's
-- offset along the frames' tangents only falls, as long as the stretch bends gently
-- compared with how far the cell is (bend * distance < 1: the cell isn't past the
-- centre of a bend). Then the nearest frame is found by walking from the frame that
-- probed the cell, and the foot points are the frames around it: grid_distance's
-- answer, without searching the index.

--- Fill in what the shortcut needs as frame k gets its tangent (frames before it
--- have theirs):
---   s   length of the line through the samples, up to frame k
---   tt  how much that line turns (radians) from frame 1 up to frame k
---   q   how sharply the curve bends from frame k to the next, per tile: past the
---       next frame's advance, both the change of tangent and the change of
---       direction of the line through the samples (math.huge at repeated points)
--- @param frames CurveFrame[]
--- @param k integer
function lib.reach_frame(frames, k)
    local f = frames[k]
    f.s, f.tt, f.q = 0, 0, 0
    if k == 1 then return end
    local a = frames[k - 1]
    local dx, dy = f.p.x - a.p.x, f.p.y - a.p.y
    local len = math.sqrt(dx * dx + dy * dy)
    f.s, f.tt = a.s + len, a.tt
    -- Tangents: (c - p) . t falls from frame k - 1 to k when |c - p| * q < 1.
    local adv = dx * f.t.x + dy * f.t.y
    local tx, ty = f.t.x - a.t.x, f.t.y - a.t.y
    local turn = math.sqrt(tx * tx + ty * ty)
    if len == 0 then
        a.q = math.huge
    elseif turn > 0 then
        a.q = adv > 0 and turn / adv or math.huge
    end
    if k < 3 or len == 0 then return end
    -- The line through the samples: the squared distance falls from sample k - 2 to
    -- k - 1 while (c - m) . u > 0 (m: the midpoint between them, u: their direction),
    -- and that falls over the next pair when |c - m| * q < 1 (as above).
    local b = frames[k - 2]
    local ex, ey = a.p.x - b.p.x, a.p.y - b.p.y
    local elen = math.sqrt(ex * ex + ey * ey)
    if elen == 0 then return end -- (b.q is math.huge already)
    local ux, uy, vx, vy = ex / elen, ey / elen, dx / len, dy / len
    local madv = ((f.p.x - b.p.x) * vx + (f.p.y - b.p.y) * vy) / 2
    local wx, wy = vx - ux, vy - uy
    local cturn = math.sqrt(wx * wx + wy * wy)
    if cturn > 0 then b.q = math.max(b.q, madv > 0 and cturn / madv or math.huge) end
    a.tt = a.tt + math.acos(math.max(-1, math.min(1, ux * vx + uy * vy)))
    f.tt = a.tt
end

--- @class ReachLevel  # the frames within `level` buckets of a bucket, when they are one stretch
--- @field a integer   # first frame
--- @field b integer   # last frame
--- @field k number    # sharpest bend (frames' q) from a to b - 1

--- @class ReachBucket
--- @field r integer          # rings of buckets counted so far
--- @field lo integer         # lowest frame index within them
--- @field hi integer         # highest
--- @field count integer      # frames within them
--- @field klo integer|nil    # frames whose q is in k
--- @field khi integer|nil
--- @field k number
--- @field levels table<integer, ReachLevel|false>  # by rings: false when not one stretch

--- @alias Reach table<integer, table<integer, ReachBucket>>  # bucket x -> bucket y -> what the shortcut knows around it

--- The frames within `rings` buckets of bucket (bx, by), when they are one stretch of
--- the curve (consecutive indices), else false. Counted ring by ring and kept in
--- `reach`, so each bucket's rings are counted once.
--- @param frames CurveFrame[]
--- @param index FrameIndex
--- @param reach Reach
--- @return ReachLevel|false
local function reach_level(frames, index, reach, bx, by, rings)
    local column = reach[bx]
    if not column then column = {}; reach[bx] = column end
    local st = column[by]
    if not st then
        st = { r = -1, lo = math.huge, hi = -math.huge, count = 0, k = 0, levels = {} }
        column[by] = st
    end
    while st.r < rings do
        local r = st.r + 1
        local lo, hi, count = st.lo, st.hi, st.count
        for ix = bx - r, bx + r do
            local col = index[ix]
            if col then
                local step = (ix == bx - r or ix == bx + r) and 1 or 2 * r
                for iy = by - r, by + r, step do
                    local list = col[iy]
                    if list then
                        count = count + #list
                        if list[1] < lo then lo = list[1] end
                        if list[#list] > hi then hi = list[#list] end
                    end
                end
            end
        end
        st.r, st.lo, st.hi, st.count = r, lo, hi, count
        if hi - lo + 1 == count then
            -- (the sharpest bend over frames lo .. hi - 1, adding only frames not counted yet)
            local k, last = st.k, hi - 1
            if not st.klo then
                for i = lo, last do if frames[i].q > k then k = frames[i].q end end
            else
                for i = lo, st.klo - 1 do if frames[i].q > k then k = frames[i].q end end
                for i = st.khi + 1, last do if frames[i].q > k then k = frames[i].q end end
            end
            st.k, st.klo, st.khi = k, lo, last
            st.levels[r] = { a = lo, b = hi, k = k }
        else
            st.levels[r] = false
        end
    end
    return st.levels[rings]
end

--- grid_distance(frames, index, c) for a cell probed from frame h, when the shortcut
--- applies (see above); false when it doesn't.
---
--- Why it gives the same answer: every frame grid_distance looks at is within
--- reach = |c - p_h| * (1 + SCAN_RADIUS) + SCAN_SLACK of p_h, so within the buckets
--- searched; those frames are one stretch, turning by at most `turn`, so any of them
--- within reach is at most reach / cos(turn / 2) along the line through the samples
--- from h, and at most |c - p_h| plus that from c; the stretch's sharpest bend times
--- that is below 1, so the distance and offset fall and rise as said above.
--- @param frames CurveFrame[]
--- @param index FrameIndex
--- @param c Vector
--- @param h integer       # the frame that probed c
--- @param reach Reach     # kept between calls (plain data)
--- @return number|nil|false u, integer|nil j
function lib.grid_distance_near(frames, index, c, h, reach)
    local x, y = c.x, c.y
    local ph = frames[h].p
    local dx, dy = x - ph.x, y - ph.y
    local dh = math.sqrt(dx * dx + dy * dy)
    local around = dh * (1 + SCAN_RADIUS) + SCAN_SLACK
    local level = reach_level(frames, index, reach, math.floor(ph.x / BUCKET), math.floor(ph.y / BUCKET),
        math.floor(around / BUCKET) + 1)
    if not level then return false end
    local turn = level.b > level.a and frames[level.b - 1].tt - frames[level.a].tt or 0
    if turn > NEAR_TURN then return false end
    if level.k * (dh + around / math.cos(turn / 2) + 0.25) >= NEAR_BEND then return false end

    -- The nearest frame (the first, of equally near ones): downhill from h.
    local n = #frames
    local j0, d0 = h, dx * dx + dy * dy
    while j0 < n do
        local p = frames[j0 + 1].p
        local ex, ey = x - p.x, y - p.y
        local d = ex * ex + ey * ey
        if d > d0 then break end
        j0, d0 = j0 + 1, d
    end
    while j0 > 1 do
        local p = frames[j0 - 1].p
        local ex, ey = x - p.x, y - p.y
        local d = ex * ex + ey * ey
        if d > d0 then break end
        j0, d0 = j0 - 1, d
    end

    -- Foot points around it, out to the scan radius or to where the offset along
    -- the tangent is past FOOT_TOLERANCE (it only falls with j).
    local best_u, best_j = frame_u(frames[j0], x, y), j0
    local radius = sqrt(d0) * SCAN_RADIUS + SCAN_SLACK
    local radius2 = radius * radius
    for dir = -1, 1, 2 do
        local j = j0 + dir
        while j >= 1 and j <= n do
            local f = frames[j]
            local p = f.p
            local ex, ey = x - p.x, y - p.y
            if ex * ex + ey * ey > radius2 then break end
            local t = f.t
            local along = ex * t.x + ey * t.y
            if along * dir < -FOOT_TOLERANCE then break end
            if along <= FOOT_TOLERANCE and along >= -FOOT_TOLERANCE then
                local nn = f.n
                local u = (ex * nn.x + ey * nn.y) / f.w
                if best_u == nil or abs(u) < abs(best_u) or (abs(u) == abs(best_u) and j < best_j) then
                    best_u, best_j = u, j
                end
            end
            j = j + dir
        end
    end
    if not best_u then return nil end
    return math.floor(best_u * U_QUANTUM + 0.5) / U_QUANTUM, best_j
end

--- The point at grid distance u from frame f (on the normal through it).
--- @param f CurveFrame
--- @param u number
--- @return Vector
function lib.offset_point(f, u)
    local k = u * f.w
    return { x = f.p.x + k * f.n.x, y = f.p.y + k * f.n.y }
end

--- The point at square distance u from the line, near the normal through frame f:
--- offset_point's, put right around bends (one correction is close enough).
--- @param frames CurveFrame[]
--- @param index FrameIndex
--- @param f CurveFrame
--- @param u number
--- @return Vector
function lib.square_offset_point(frames, index, f, u)
    local p = lib.offset_point(f, u)
    local there = u ~= 0 and lib.square_distance(frames, index, p, f.p)
    if not there then return p end
    return lib.offset_point(f, u + math.max(-abs(u) / 2, math.min(abs(u) / 2, u - there)))
end

return lib
