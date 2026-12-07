--- Exact shapes defined by handles placed with the pointer:
---   circle     centre, a point on the circle
---   ellipse    centre, the end of one axis (sets its radius and the rotation), a
---              point whose distance from that axis sets the other radius
---   arc        centre, start (sets the radius), end (only its direction counts);
---              the arc runs clockwise on screen from start to end (or
---              counter-clockwise with the option)
---   rectangle  centre, a corner (sets the width and height, measured along the
---              tilt), a rounding handle whose distance from the nearest side sets
---              the corner radius (on a side: square), and optionally a tilt handle
---              (only its direction counts; none: axis-aligned)
---   polygon    centre, a vertex (sets the radius), the next vertex (only its
---              angle counts: snapped to 360° / n for n sides), a rounding handle
---              as the rectangle's
---   spiral     centre, start, a gap handle (its distance from the start sets the
---              gap between turns; logarithmic: the first turn's, the next ones
---              growing in proportion), end (its angle, on the turn nearest it);
---              clockwise, or counter-clockwise with the option
---   wave       start, end, a crest (its distance from the line sets the
---              amplitude; the wavelength is snapped so that the wave ends on the end)
--- Shapes are sampled directly (not through control points), so they are exact.
--- Options (`o`, curve/definitions.lua OPTIONS, defaults filled in) hold what the
--- handles don't: the arc's and the spiral's direction, the spiral's type.
--- Plain functions on data (no game API).
local lib = {}

--- Handles each shape needs, by name.
lib.HANDLES = {
    circle = { "center", "radius" },
    ellipse = { "center", "axis", "width" },
    arc = { "center", "start", "end" },
    rectangle = { "center", "corner", "rounding", "tilt" },
    polygon = { "center", "vertex", "next-vertex", "rounding" },
    spiral = { "center", "spiral-start", "gap", "spiral-end" },
    wave = { "wave-start", "wave-end", "crest" },
}

--- Handles a shape needs to be drawn, where the last ones are optional (else all).
lib.REQUIRED = { rectangle = 3 }

--- @param kind string
--- @return integer|nil
function lib.required(kind)
    local names = lib.HANDLES[kind]
    return names and (lib.REQUIRED[kind] or #names)
end

--- Shapes smaller than this (tiles) aren't drawn.
lib.MIN_RADIUS = 0.5
--- Most sides a polygon gets (a smaller angle between the vertex handles: this many).
lib.MAX_SIDES = 64
--- Most turns a spiral makes.
lib.MAX_TURNS = 200

local TAU = 2 * math.pi

--- @class ShapeDescription
--- @field form "ellipse"|"path"|"spiral"|"wave"
--- @field closed boolean
--- @field speed number      # at least the distance travelled per unit of t, anywhere
--- @field breaks number[]|nil  # t values (ascending, inside (0, 1)) to sample exactly: corners
--- ellipse (circle, ellipse, arc):
--- @field cx number
--- @field cy number
--- @field a number        # radius along the rotated x axis
--- @field b number        # radius along the rotated y axis
--- @field rot number      # rotation of the axes (radians); rectangle: its tilt
--- @field from number     # parameter angle where travel starts (radians)
--- @field span number     # parameter angle travelled (radians, > 0; counter-clockwise when dir is -1)
--- path (rectangle, polygon): lines and clockwise arcs, travelled at unit speed
--- @field segments table[]  # {x, y, dx, dy, len} or {cx, cy, r, a0, len}
--- @field length number
--- @field width number|nil    # rectangle: full width and height
--- @field height number|nil
--- @field rounding number|nil # corner radius (rectangle, polygon)
--- @field radius number|nil   # polygon: circumradius
--- @field sides integer|nil   # polygon
--- @field turn integer|nil    # polygon: 1 when the next-vertex handle is clockwise, else -1
--- spiral: radius r0 + pitch * angle / 2pi (or logarithmic), from angle `from` (cx, cy as above)
--- @field r0 number|nil
--- @field pitch number|nil
--- @field total number|nil    # angle travelled (radians)
--- @field dir integer|nil      # arc, spiral: 1 clockwise, -1 counter-clockwise
--- @field growth number|nil   # logarithmic: radius r0 * exp(growth * angle) (else r0 + pitch * angle / 2pi)
--- @field r_max number|nil    # radius at the end
--- @field corner Vector|nil   # rectangle: the corner the corner handle stands for
--- wave: x along the line from (x0, y0) in direction (ux, uy), y = amplitude * sin(2pi x / wavelength) to its right
--- @field x0 number|nil
--- @field y0 number|nil
--- @field ux number|nil
--- @field uy number|nil
--- @field amplitude number|nil
--- @field wavelength number|nil

--- @param v Vector
--- @return number
local function len(v) return math.sqrt(v.x * v.x + v.y * v.y) end

--- A path through lines and clockwise arcs, as a description (unit speed, corners
--- as breaks). Zero-length pieces are left out.
--- @param segments table[]
--- @param closed boolean
--- @return ShapeDescription
local function path(segments, closed)
    local kept, total = {}, 0
    for _, s in ipairs(segments) do
        if s.len > 1e-9 then
            kept[#kept + 1] = s
            total = total + s.len
        end
    end
    local breaks, at = {}, 0
    for i = 1, #kept - 1 do
        at = at + kept[i].len
        breaks[i] = at / total
    end
    return { form = "path", segments = kept, length = total, closed = closed, speed = total, breaks = breaks }
end

--- @param x number
--- @param y number
--- @param x2 number
--- @param y2 number
local function line(x, y, x2, y2)
    local dx, dy = x2 - x, y2 - y
    local l = math.sqrt(dx * dx + dy * dy)
    return { x = x, y = y, dx = l > 0 and dx / l or 0, dy = l > 0 and dy / l or 0, len = l }
end

--- The rounding handle `p`: its distance from the nearest side's line (inside or
--- out). The nearest side is the one whose segment is nearest; on ties (past a
--- corner), the nearer line.
--- @param vertices Vector[]  # a convex polygon, clockwise on screen
--- @param p Vector
--- @return number
local function nearest_side(vertices, p)
    local best_segment, best = math.huge, math.huge
    for k = 1, #vertices do
        local a, b = vertices[k], vertices[k % #vertices + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local l = math.sqrt(dx * dx + dy * dy)
        if l > 0 then
            local ux, uy = dx / l, dy / l
            local nx, ny = uy, -ux -- outward
            local rx, ry = p.x - a.x, p.y - a.y
            local out = rx * nx + ry * ny
            local along = math.max(0, math.min(l, rx * ux + ry * uy))
            local segment = math.sqrt((rx - along * ux) ^ 2 + (ry - along * uy) ^ 2)
            if segment < best_segment - 1e-9 or (segment < best_segment + 1e-9 and math.abs(out) < best) then
                best_segment, best = segment, math.abs(out)
            end
        end
    end
    return best
end

--- A convex polygon (clockwise on screen) with its corners rounded to radius r: its
--- sides pulled in by r, joined by arcs round the pulled-in corners. The seam is
--- in the middle of the last side (`at = "side"`), or of the first corner.
--- @param vertices Vector[]
--- @param r number  # at most the polygon's inradius
--- @param at "side"|"corner"
--- @return ShapeDescription
local function rounded_polygon(vertices, r, at)
    local n = #vertices
    local normals = {}
    for k = 1, n do
        local a, b = vertices[k], vertices[k % n + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local l = math.sqrt(dx * dx + dy * dy)
        normals[k] = { x = dy / l, y = -dx / l }
    end
    -- corner k: the arc from the normal of side k - 1 to that of side k
    local pieces = {}
    for k = 1, n do
        local n1, n2 = normals[(k - 2) % n + 1], normals[k]
        local v = vertices[k]
        local f = r / (1 + n1.x * n2.x + n1.y * n2.y)
        local cx, cy = v.x - f * (n1.x + n2.x), v.y - f * (n1.y + n2.y)
        if r == 0 then cx, cy = v.x, v.y end
        local a0 = math.atan2(n1.y, n1.x)
        local turn = (math.atan2(n2.y, n2.x) - a0) % TAU
        pieces[#pieces + 1] = { cx = cx, cy = cy, r = r, a0 = a0, turn = turn, len = r * turn }
    end
    -- side k: from corner k's arc to corner k + 1's
    local segments = {}
    for k = 1, n do
        local c1, c2, nk = pieces[k], pieces[k % n + 1], normals[k]
        local x1, y1, x2, y2 = c1.cx + r * nk.x, c1.cy + r * nk.y, c2.cx + r * nk.x, c2.cy + r * nk.y
        segments[2 * k - 1] = pieces[k]
        segments[2 * k] = line(x1, y1, x2, y2)
    end
    -- split the piece the seam is in, and start from its second half
    local split = at == "side" and #segments or 1
    local piece = segments[split]
    local first, second
    if piece.r then
        local half = piece.turn / 2
        first = { cx = piece.cx, cy = piece.cy, r = r, a0 = piece.a0, len = r * half }
        second = { cx = piece.cx, cy = piece.cy, r = r, a0 = piece.a0 + half, len = r * half }
    else
        local mx, my = piece.x + piece.dx * piece.len / 2, piece.y + piece.dy * piece.len / 2
        first = { x = piece.x, y = piece.y, dx = piece.dx, dy = piece.dy, len = piece.len / 2 }
        second = { x = mx, y = my, dx = piece.dx, dy = piece.dy, len = piece.len / 2 }
    end
    local ordered = { second }
    for i = 1, #segments - 1 do ordered[#ordered + 1] = segments[(split + i - 1) % #segments + 1] end
    ordered[#ordered + 1] = first
    return path(ordered, true)
end

local describe = {}

--- @param h Vector[]
function describe.circle(h)
    local c = h[1]
    local dx, dy = h[2].x - c.x, h[2].y - c.y
    local r = math.sqrt(dx * dx + dy * dy)
    if r < lib.MIN_RADIUS then return nil end
    return { form = "ellipse", cx = c.x, cy = c.y, a = r, b = r, rot = 0, from = math.atan2(dy, dx), span = TAU, closed = true, speed = TAU * r }
end

--- @param h Vector[]
function describe.ellipse(h)
    local c = h[1]
    local dx, dy = h[2].x - c.x, h[2].y - c.y
    local r = math.sqrt(dx * dx + dy * dy)
    if r < lib.MIN_RADIUS then return nil end
    local ux, uy = dx / r, dy / r
    local b = math.abs(ux * (h[3].y - c.y) - uy * (h[3].x - c.x))
    if b < lib.MIN_RADIUS then return nil end
    return { form = "ellipse", cx = c.x, cy = c.y, a = r, b = b, rot = math.atan2(dy, dx), from = 0, span = TAU, closed = true, speed = TAU * math.max(r, b) }
end

--- @param h Vector[]
--- @param o table
function describe.arc(h, o)
    local c = h[1]
    local dx, dy = h[2].x - c.x, h[2].y - c.y
    local r = math.sqrt(dx * dx + dy * dy)
    if r < lib.MIN_RADIUS then return nil end
    local start = math.atan2(dy, dx)
    local ex, ey = h[3].x - c.x, h[3].y - c.y
    if ex == 0 and ey == 0 then return nil end
    local dir = o.counterclockwise and -1 or 1
    local span = (dir * (math.atan2(ey, ex) - start)) % TAU
    if span < 1e-6 then return nil end
    return { form = "ellipse", cx = c.x, cy = c.y, a = r, b = r, rot = 0, from = start, span = span, dir = dir, closed = false, speed = span * r }
end

--- From the middle of the top side (before the tilt), clockwise.
--- @param h Vector[]
function describe.rectangle(h)
    local c = h[1]
    local rot = 0
    if h[4] and (h[4].x ~= c.x or h[4].y ~= c.y) then rot = math.atan2(h[4].y - c.y, h[4].x - c.x) end
    local ux, uy = math.cos(rot), math.sin(rot)
    local rx, ry = h[2].x - c.x, h[2].y - c.y
    local hw, hh = math.abs(rx * ux + ry * uy), math.abs(ry * ux - rx * uy)
    if hw < lib.MIN_RADIUS or hh < lib.MIN_RADIUS then return nil end
    -- (a point a along the tilt and b across it; untilted: exactly x + a, y + b)
    local function at(a, b) return { x = c.x + a * ux - b * uy, y = c.y + a * uy + b * ux } end
    local vertices = { at(hw, -hh), at(hw, hh), at(-hw, hh), at(-hw, -hh) }
    local r = math.min(nearest_side(vertices, h[3]), hw, hh)
    local d = rounded_polygon(vertices, r, "side")
    d.width, d.height, d.rounding = 2 * hw, 2 * hh, r
    d.cx, d.cy, d.rot = c.x, c.y, rot
    return d
end

--- From the vertex handle, clockwise.
--- @param h Vector[]
function describe.polygon(h)
    local c = h[1]
    local dx, dy = h[2].x - c.x, h[2].y - c.y
    local r = math.sqrt(dx * dx + dy * dy)
    if r < lib.MIN_RADIUS then return nil end
    local ex, ey = h[3].x - c.x, h[3].y - c.y
    if ex == 0 and ey == 0 then return nil end
    local start = math.atan2(dy, dx)
    local diff = (math.atan2(ey, ex) - start + math.pi) % TAU - math.pi -- in [-pi, pi)
    if math.abs(diff) < 1e-6 then return nil end
    local sides = math.max(3, math.min(lib.MAX_SIDES, math.floor(TAU / math.abs(diff) + 0.5)))
    local vertices = { { x = h[2].x, y = h[2].y } }
    for k = 1, sides - 1 do
        vertices[k + 1] = { x = c.x + r * math.cos(start + TAU * k / sides), y = c.y + r * math.sin(start + TAU * k / sides) }
    end
    local rounding = math.min(nearest_side(vertices, h[4]), r * math.cos(math.pi / sides))
    local d = rounded_polygon(vertices, rounding, "corner")
    d.cx, d.cy, d.from, d.radius, d.sides, d.turn = c.x, c.y, start, r, sides, diff > 0 and 1 or -1
    d.rounding = rounding
    return d
end

--- Outwards from the start, clockwise (or counter-clockwise). Archimedean: the
--- radius grows by the gap each turn; logarithmic: by the same factor each turn,
--- the first turn's gap being the gap handle's.
--- @param h Vector[]
--- @param o table
function describe.spiral(h, o)
    local c, s = h[1], h[2]
    local r0 = len({ x = s.x - c.x, y = s.y - c.y })
    local pitch = len({ x = h[3].x - s.x, y = h[3].y - s.y })
    if pitch < lib.MIN_RADIUS then return nil end
    local log = o["spiral-type"] == "logarithmic"
    if log and r0 < lib.MIN_RADIUS then return nil end
    local dir = o.counterclockwise and -1 or 1
    local start = r0 > 0 and math.atan2(s.y - c.y, s.x - c.x) or 0
    local ex, ey = h[4].x - c.x, h[4].y - c.y
    local re = math.sqrt(ex * ex + ey * ey)
    local delta = re > 0 and (dir * (math.atan2(ey, ex) - start)) % TAU or 0
    -- the turn that passes nearest the end handle (never before the start)
    local growth = log and math.log((r0 + pitch) / r0) / TAU or nil
    local nearest
    if growth then
        nearest = re > 0 and (math.log(re / r0) / growth - delta) / TAU or 0
    else
        nearest = (re - r0) / pitch - delta / TAU
    end
    local turns = math.max(0, math.min(lib.MAX_TURNS, math.floor(nearest + 0.5)))
    local total = delta + TAU * turns
    if total < 1e-6 then return nil end
    local d = { form = "spiral", cx = c.x, cy = c.y, r0 = r0, pitch = pitch, from = start, total = total, closed = false, dir = dir, growth = growth }
    if growth then
        d.r_max = r0 * math.exp(growth * total)
        d.speed = total * d.r_max * math.sqrt(1 + growth * growth)
    else
        d.r_max = r0 + pitch * total / TAU
        d.speed = total * math.sqrt(d.r_max * d.r_max + (pitch / TAU) ^ 2)
    end
    return d
end

--- From the start to the end in whole half waves.
--- @param h Vector[]
function describe.wave(h)
    local p, q = h[1], h[2]
    local dx, dy = q.x - p.x, q.y - p.y
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 2 * lib.MIN_RADIUS then return nil end
    local ux, uy = dx / l, dy / l
    local rx, ry = h[3].x - p.x, h[3].y - p.y
    local along = rx * ux + ry * uy
    local amplitude = ux * ry - uy * rx -- (to the right on screen: positive)
    if along < lib.MIN_RADIUS / 2 then return nil end
    -- the crest is a quarter wave from the start; whole half waves fit in
    local halves = math.max(1, math.floor(l / (2 * along) + 0.5))
    local wavelength = 2 * l / halves
    return {
        form = "wave", x0 = p.x, y0 = p.y, ux = ux, uy = uy, length = l, amplitude = amplitude, wavelength = wavelength,
        closed = false, speed = l * math.sqrt(1 + (TAU * amplitude / wavelength) ^ 2),
    }
end

--- The shape the handles describe, or nil when they're incomplete or too small.
--- Angles grow clockwise on screen (the map's y axis points down).
--- @param kind string  # a key of HANDLES
--- @param h Vector[]
--- @param o table|nil  # the kind's options (defaults filled in)
--- @return ShapeDescription|nil
function lib.describe(kind, h, o)
    local required = lib.required(kind)
    if not required or #h < required then return nil end
    return describe[kind](h, o or {})
end

--- Whether moving the first handle moves the whole shape (it is the centre).
--- @param kind string
--- @return boolean
function lib.moves_whole(kind)
    local names = lib.HANDLES[kind]
    return names ~= nil and names[1] == "center"
end

--- Point at parameter t in [0, 1] along the shape.
--- @param d ShapeDescription
--- @param t number
--- @return Vector
function lib.point(d, t)
    if d.form == "path" then
        local s = t * d.length
        local segs = d.segments
        for i, seg in ipairs(segs) do
            if s <= seg.len or i == #segs then
                s = math.min(math.max(s, 0), seg.len)
                if seg.r then
                    local phi = seg.a0 + s / seg.r
                    return { x = seg.cx + seg.r * math.cos(phi), y = seg.cy + seg.r * math.sin(phi) }
                end
                return { x = seg.x + s * seg.dx, y = seg.y + s * seg.dy }
            end
            s = s - seg.len
        end
    elseif d.form == "spiral" then
        local theta = t * d.total
        local r = d.growth and d.r0 * math.exp(d.growth * theta) or d.r0 + d.pitch * theta / TAU
        local phi = d.from + (d.dir or 1) * theta
        return { x = d.cx + r * math.cos(phi), y = d.cy + r * math.sin(phi) }
    elseif d.form == "wave" then
        local x = t * d.length
        local y = d.amplitude * math.sin(TAU * x / d.wavelength)
        return { x = d.x0 + x * d.ux - y * d.uy, y = d.y0 + x * d.uy + y * d.ux }
    end
    local phi = d.from + (d.dir or 1) * t * d.span
    local x, y = d.a * math.cos(phi), d.b * math.sin(phi)
    local cos_r, sin_r = math.cos(d.rot), math.sin(d.rot)
    return { x = d.cx + x * cos_r - y * sin_r, y = d.cy + x * sin_r + y * cos_r }
end

--- @class ShapeSampler
--- @field kind "shape"
--- @field shape ShapeDescription
--- @field reversed boolean
--- @field cuts number[]   # t at the start of each piece, and 1 (mirrored when reversed)
--- @field steps integer[] # steps in each piece
--- @field piece integer
--- @field k integer       # step within the piece
--- @field done boolean

--- A resumable sampler with no step longer than max_step, and a sample exactly on
--- every corner. Closed shapes end on exactly their first sample, as the planner
--- expects of loops.
--- @param d ShapeDescription
--- @param max_step number
--- @param reversed boolean  # travel the other way
--- @return ShapeSampler
function lib.new_sampler(d, max_step, reversed)
    reversed = reversed == true
    local cuts = { 0 }
    local breaks = d.breaks or {}
    for i = 1, #breaks do cuts[#cuts + 1] = reversed and 1 - breaks[#breaks + 1 - i] or breaks[i] end
    cuts[#cuts + 1] = 1
    local steps = {}
    for j = 1, #cuts - 1 do
        steps[j] = math.max(1, math.ceil((cuts[j + 1] - cuts[j]) * d.speed / max_step))
    end
    if #steps == 1 then steps[1] = math.max(4, steps[1]) end
    return { kind = "shape", shape = d, reversed = reversed, cuts = cuts, steps = steps, piece = 1, k = 0, done = false }
end

--- Append up to `budget` samples to `out`.
--- @param s ShapeSampler
--- @param out Vector[]
--- @param budget number
--- @return number used
function lib.step(s, out, budget)
    local used = 0
    local last = #s.steps
    while not s.done and used < budget do
        local j, n = s.piece, s.steps[s.piece]
        local final = j == last and s.k == n
        if s.shape.closed and final then
            out[#out + 1] = { x = out[1].x, y = out[1].y }
        else
            local t = s.cuts[j] + (s.cuts[j + 1] - s.cuts[j]) * s.k / n
            if final then t = 1 end
            if s.reversed then t = 1 - t end
            out[#out + 1] = lib.point(s.shape, t)
        end
        used = used + 1
        if final then
            s.done = true
        else
            s.k = s.k + 1
            if s.k == n and j < last then s.piece, s.k = j + 1, 0 end
        end
    end
    return used
end

return lib
