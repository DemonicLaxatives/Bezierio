--- Other ways to define a shape than placing its handles: the curve section's
--- tabs, each a tool of its own (curve/tabs.lua keeps each tab's values and
--- derives the handles from the active one). What handles can't say is an option
--- (OPTIONS), stored per kind in curve.options and shown under every tab.
---
--- A definition (see the Definition class below) has:
---   params        the rows, in order: widget "point" (x and y boxes) or "slider"
---                 (a slider over [min, max], step `step`, and a box taking
---                 anything in [lo, hi]); `start`: a setting, set from the start
---   steps         in order: `sets` (the params a step sets), `ref` (the point it
---                 is measured from), `click(v, p, o)` (the values a click sets;
---                 nil: ignored; none: a point step sets the point), `marker`
---                 (the handle it lands on, or a function of the values)
---   hidden        values the steps imply but don't show, with their fallbacks
---   to_handles(v, o)   the handles, or nil and a bezierio-no-shape reason (and
---                      options the shape sets: the Chord tab's direction)
---   from_handles(h, o) every value, from handles that make a shape
---   changed, on_option  optional: fix up the values after one changed / an option
--- `o`: the kind's options (defaults filled in).
--- Angles in degrees, clockwise on screen (the map's y axis points down).
--- Plain functions on data (no game API).
local shapes = require("scripts.curve.shapes")

local lib = {}

local TAU = 2 * math.pi

-- Helpers -----------------------------------------------------------------------

--- @param deg number
--- @return number  # the same direction, in (-180, 180]
local function angle(deg)
    local d = deg % 360
    if d > 180 then d = d - 360 end
    return d
end

local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
local function polar(c, r, phi) return { x = c.x + r * math.cos(phi), y = c.y + r * math.sin(phi) } end
local function mid(a, b) return { x = (a.x + b.x) / 2, y = (a.y + b.y) / 2 } end
--- @return number  # the direction from a to b, degrees in (-180, 180]
local function direction(a, b) return angle(math.deg(math.atan2(b.y - a.y, b.x - a.x))) end
--- @return number, number  # p along and across the direction `rot` from c
local function frame(c, rot, p)
    local dx, dy = p.x - c.x, p.y - c.y
    local ux, uy = math.cos(rot), math.sin(rot)
    return dx * ux + dy * uy, dy * ux - dx * uy
end

-- Params ------------------------------------------------------------------------

local function point(name, handle) return { name = name, widget = "point", handle = handle } end
local CENTER = point("center", 1)
local function length(name, min, max, lo)
    return { name = name, widget = "slider", min = min, max = max, step = 0.5, lo = lo, hi = 10000 }
end
local function angle_param(name) return { name = name, widget = "slider", min = -180, max = 180, step = 1, lo = -360, hi = 360 } end
local TILT = { name = "tilt", widget = "slider", min = -180, max = 180, step = 1, lo = -360, hi = 360, start = 0 }
local ECCENTRICITY = { name = "eccentricity", widget = "slider", min = 0, max = 0.99, step = 0.01, lo = 0, hi = 0.99 }
local CORNER_RADIUS = { name = "corner-radius", widget = "slider", min = 0, max = 50, step = 0.5, lo = 0, hi = 10000, start = 0 }

-- Ellipse -----------------------------------------------------------------------

--- An ellipse's handles as numbers: centre, axis handle angle (radians), its
--- radius a, the other radius b, and the side of the axis the width handle is on.
--- @param h Vector[]
local function read_ellipse(h)
    local c = h[1]
    local rot = math.atan2(h[2].y - c.y, h[2].x - c.x)
    local off = (h[3].x - c.x) * -math.sin(rot) + (h[3].y - c.y) * math.cos(rot)
    return c, rot, dist(h[2], c), math.abs(off), off < 0 and -1 or 1
end

--- @return Vector[]
local function ellipse_handles(c, rot, a, b, side)
    local ux, uy = math.cos(rot), math.sin(rot)
    return { { x = c.x, y = c.y }, { x = c.x + a * ux, y = c.y + a * uy }, { x = c.x - side * b * uy, y = c.y + side * b * ux } }
end

--- The ellipse by its major axis: radii, the major axis' direction, and whether
--- the width handle holds it (`swapped`).
local function read_major(h)
    local c, rot, a, b, side = read_ellipse(h)
    local swapped = b > a
    return {
        c = c, major = math.max(a, b), minor = math.min(a, b), side = side, swapped = swapped,
        rot = swapped and rot + side * math.pi / 2 or rot,
    }
end

--- Handles for an ellipse by its major axis; the handle that held it keeps it.
local function major_handles(c, rot_major, major, minor, side, swapped)
    if swapped then return ellipse_handles(c, rot_major - side * math.pi / 2, minor, major, side) end
    return ellipse_handles(c, rot_major, major, minor, side)
end

-- Arc ---------------------------------------------------------------------------

local function arc_handles(c, r, from, span)
    return { { x = c.x, y = c.y }, polar(c, r, from), polar(c, r, from + span) }
end

-- Rectangle ---------------------------------------------------------------------

--- The point `a` along the tilt and `b` across it from the centre.
local function rect_at(c, rot, a, b)
    local ux, uy = math.cos(rot), math.sin(rot)
    return { x = c.x + a * ux - b * uy, y = c.y + a * uy + b * ux }
end

--- A rectangle's values, and which quarter its corner handle is in (qa, qb).
local function read_rectangle(h)
    local d = shapes.describe("rectangle", h) --[[@as ShapeDescription]]
    local c, ux, uy = { x = d.cx, y = d.cy }, math.cos(d.rot), math.sin(d.rot)
    local rx, ry = h[2].x - c.x, h[2].y - c.y
    local qa, qb = rx * ux + ry * uy < 0 and -1 or 1, ry * ux - rx * uy < 0 and -1 or 1
    local hw, hh = d.width / 2, d.height / 2
    return {
        center = c, width = d.width, height = d.height, ["corner-radius"] = d.rounding, tilt = angle(math.deg(d.rot)), rot = d.rot,
        qa = qa, qb = qb, ["corner-1"] = rect_at(c, d.rot, -qa * hw, -qb * hh), ["corner-2"] = rect_at(c, d.rot, qa * hw, qb * hh),
    }
end

--- Centre, corner (in quarter qa, qb), rounding handle (inside from the middle of
--- a longer side, so that side is the nearest), tilt handle (past the right side).
local function rect_handles(c, rot, hw, hh, r, qa, qb)
    if hw < shapes.MIN_RADIUS or hh < shapes.MIN_RADIUS then return nil end
    r = math.max(0, math.min(r, hw, hh))
    local rounding = hw <= hh and rect_at(c, rot, hw - r, 0) or rect_at(c, rot, 0, hh - r)
    return { { x = c.x, y = c.y }, rect_at(c, rot, qa * hw, qb * hh), rounding, rect_at(c, rot, hw + 2, 0) }
end

-- Polygon -----------------------------------------------------------------------

--- Centre, first vertex at angle `from`, the next one (turn: 1 clockwise, -1 not),
--- the rounding handle inside from the middle of the first side.
local function polygon_handles(c, radius, from, sides, turn, r)
    local inradius = radius * math.cos(math.pi / sides)
    r = math.max(0, math.min(r, inradius))
    return {
        { x = c.x, y = c.y }, polar(c, radius, from), polar(c, radius, from + turn * TAU / sides),
        polar(c, inradius - r, from + math.pi / sides),
    }
end

--- The polygon's three sizes from the one `name` changed (or its sides).
local function sizes(v, name)
    local n = v.sides and math.floor(v.sides + 0.5)
    if not n then return end
    local r = v.circumradius
    if name == "inradius" and v.inradius then
        r = v.inradius / math.cos(math.pi / n)
    elseif name == "side-length" and v["side-length"] then
        r = v["side-length"] / (2 * math.sin(math.pi / n))
    end
    if not r then return end
    v.circumradius, v.inradius, v["side-length"] = r, r * math.cos(math.pi / n), 2 * r * math.sin(math.pi / n)
end

-- Spiral ------------------------------------------------------------------------

--- Centre, start, gap handle (outwards from the start), end (on the spiral).
local function spiral_handles(c, r0, pitch, turns, from, o)
    local r_end
    if o["spiral-type"] == "logarithmic" then
        r0 = math.max(r0, shapes.MIN_RADIUS)
        r_end = r0 * ((r0 + pitch) / r0) ^ turns
    else
        r_end = r0 + pitch * turns
    end
    local dir = o.counterclockwise and -1 or 1
    return { { x = c.x, y = c.y }, polar(c, r0, from), polar(c, r0 + pitch, from), polar(c, r_end, from + dir * turns * TAU) }
end

local function read_spiral(h, o)
    local d = shapes.describe("spiral", h, o) --[[@as ShapeDescription]]
    return {
        center = h[1], ["inner-radius"] = d.r0, gap = d.pitch, turns = d.total / TAU, ["outer-radius"] = d.r_max,
        ["start-angle"] = angle(math.deg(d.from)),
    }
end
local INNER = length("inner-radius", 0, 50, 0)
local TURNS = { name = "turns", widget = "slider", min = 0.25, max = 20, step = 0.25, lo = 0.05, hi = shapes.MAX_TURNS }
local RADII_TURNS = { name = "turns", widget = "slider", min = 0.25, max = 20, step = 0.25, lo = 0.05, hi = shapes.MAX_TURNS, start = 3 }
local START_ANGLE = { name = "start-angle", widget = "slider", min = -180, max = 180, step = 1, lo = -360, hi = 360, start = 0 }
--- The spiral's start: the click's distance is the inner radius, its direction the start angle.
local SPIRAL_START = {
    name = "spiral-start", sets = { "inner-radius" }, ref = "center", marker = 2,
    click = function(v, p) return { ["inner-radius"] = dist(v.center, p), ["start-angle"] = direction(v.center, p) } end,
}

-- Wave --------------------------------------------------------------------------

--- Start, end, and the first crest a quarter wave along, `amplitude` to the right.
local function wave_handles(p, heading, l, halves, amplitude)
    halves = math.max(1, math.min(math.floor(halves + 0.5), math.floor(2 * l)))
    local ux, uy = math.cos(heading), math.sin(heading)
    local along = l / (2 * halves)
    return {
        { x = p.x, y = p.y }, { x = p.x + l * ux, y = p.y + l * uy },
        { x = p.x + along * ux - amplitude * uy, y = p.y + along * uy + amplitude * ux },
    }
end

local function read_wave(h)
    local d = shapes.describe("wave", h) --[[@as ShapeDescription]]
    return {
        ["wave-start"] = { x = d.x0, y = d.y0 }, ["wave-end"] = { x = d.x0 + d.length * d.ux, y = d.y0 + d.length * d.uy },
        heading = angle(math.deg(math.atan2(d.uy, d.ux))), length = d.length,
        ["half-waves"] = math.floor(2 * d.length / d.wavelength + 0.5), amplitude = d.amplitude,
    }
end
local HALF_WAVES = { name = "half-waves", widget = "slider", min = 1, max = 40, step = 1, lo = 1, hi = 1000, start = 4 }
--- What a click on the first crest gives: the amplitude (its distance from the
--- line, positive to its right) and, from how far along it is (a quarter wave),
--- the half waves that fit the length.
local function crest_at(p, heading, length, click)
    local along, across = frame(p, heading, click)
    local out = { amplitude = across }
    if along > 0 then out["half-waves"] = math.max(1, math.floor(length / (2 * along) + 0.5)) end
    return out
end
local AMPLITUDE = { name = "amplitude", widget = "slider", min = -20, max = 20, step = 0.5, lo = -10000, hi = 10000 }

-- Definitions -------------------------------------------------------------------

--- @class Definition
--- @field name string
--- @field kind string|nil  # (filled in below from the table it is in)
--- @field params table[]
--- @field steps table[]
--- @field hidden table<string, any>|nil
--- @field to_handles fun(v: table, o: table): Vector[]|nil, any
--- @field from_handles fun(h: Vector[], o: table): table
--- @field changed fun(v: table, name: string, old: any, o: table)|nil
--- @field on_option fun(v: table, name: string, value: any)|nil

--- @type table<string, Definition[]>
lib.DEFINITIONS = {
    circle = {
        {
            name = "radius",
            params = { CENTER, length("radius", 1, 100, 0.5) },
            hidden = { start = -90 },
            steps = {
                { name = "center", sets = { "center" } },
                {
                    -- (the click is also where the circle starts)
                    name = "radius", sets = { "radius" }, ref = "center", marker = 2,
                    click = function(v, p) return { radius = dist(v.center, p), start = direction(v.center, p) } end,
                },
            },
            to_handles = function(v)
                return { v.center, polar(v.center, v.radius, math.rad(v.start)) }
            end,
            from_handles = function(h)
                return { center = h[1], radius = dist(h[1], h[2]), start = direction(h[1], h[2]) }
            end,
        },
    },
    ellipse = {
        {
            -- a along the axis handle, b across it, the axis handle's direction
            name = "axes",
            params = { CENTER, length("semi-axis-a", 1, 100, 0.5), length("semi-axis-b", 1, 100, 0.5), TILT },
            hidden = { side = 1 },
            steps = {
                { name = "center", sets = { "center" } },
                {
                    name = "semi-axis-a", sets = { "semi-axis-a" }, ref = "center", marker = 2,
                    click = function(v, p) return { ["semi-axis-a"] = dist(v.center, p), tilt = direction(v.center, p) } end,
                },
                {
                    -- (the click's distance from the A axis, on its side)
                    name = "semi-axis-b", sets = { "semi-axis-b" }, ref = "center", marker = 3,
                    click = function(v, p)
                        local _, across = frame(v.center, math.rad(v.tilt), p)
                        return { ["semi-axis-b"] = math.abs(across), side = across < 0 and -1 or 1 }
                    end,
                },
            },
            to_handles = function(v)
                return ellipse_handles(v.center, math.rad(v.tilt), v["semi-axis-a"], v["semi-axis-b"], v.side)
            end,
            from_handles = function(h)
                local c, rot, a, b, side = read_ellipse(h)
                return { center = c, ["semi-axis-a"] = a, ["semi-axis-b"] = b, tilt = angle(math.deg(rot)), side = side }
            end,
        },
        {
            -- the semi-major axis, the eccentricity, the major axis' direction
            name = "eccentricity",
            params = { CENTER, length("semi-major", 1, 100, 0.5), ECCENTRICITY, TILT },
            hidden = { side = 1, swapped = false },
            steps = {
                { name = "center", sets = { "center" } },
                {
                    name = "semi-major", sets = { "semi-major" }, ref = "center",
                    marker = function(v) return v.swapped and 3 or 2 end,
                    click = function(v, p) return { ["semi-major"] = dist(v.center, p), tilt = direction(v.center, p), swapped = false } end,
                },
                {
                    -- (the ellipse through the click: none outside the major axis' reach)
                    name = "eccentricity", sets = { "eccentricity" }, ref = "center",
                    marker = function(v) return v.swapped and 2 or 3 end,
                    click = function(v, p)
                        local a = v["semi-major"]
                        if not a then return nil end
                        local along, across = frame(v.center, math.rad(v.tilt), p)
                        if math.abs(along) >= a then return nil end
                        local b = math.abs(across) / math.sqrt(1 - (along / a) ^ 2)
                        if b > a then return nil end
                        local e = math.sqrt(1 - (b / a) ^ 2)
                        if e > ECCENTRICITY.hi then return nil end
                        return { eccentricity = e, side = across < 0 and -1 or 1, swapped = false }
                    end,
                },
            },
            to_handles = function(v)
                local major = v["semi-major"]
                return major_handles(v.center, math.rad(v.tilt), major, major * math.sqrt(1 - v.eccentricity ^ 2), v.side, v.swapped)
            end,
            from_handles = function(h)
                local m = read_major(h)
                return {
                    center = m.c, ["semi-major"] = m.major, eccentricity = math.sqrt(math.max(0, 1 - (m.minor / m.major) ^ 2)),
                    tilt = angle(math.deg(m.rot)), side = m.side, swapped = m.swapped,
                }
            end,
        },
        {
            -- the two focal points and the semi-major axis (the centre between the foci)
            name = "foci",
            params = { point("focus-1"), point("focus-2"), length("semi-major", 1, 100, 0.5) },
            hidden = { side = 1, swapped = false },
            steps = {
                { name = "focus-1", sets = { "focus-1" } },
                { name = "focus-2", sets = { "focus-2" } },
                {
                    -- (the ellipse through the click: half its distances to the foci)
                    name = "semi-major", sets = { "semi-major" }, ref = "focus-1",
                    marker = function(v) return v.swapped and 3 or 2 end,
                    click = function(v, p)
                        if not v["focus-2"] then return nil end
                        return { ["semi-major"] = (dist(p, v["focus-1"]) + dist(p, v["focus-2"])) / 2 }
                    end,
                },
            },
            to_handles = function(v)
                local f1, f2, major = v["focus-1"], v["focus-2"], v["semi-major"]
                local f = dist(f1, f2) / 2
                if major <= f then return nil, "foci-apart" end
                local rot = f > 1e-6 and math.atan2(f2.y - f1.y, f2.x - f1.x) or 0
                return major_handles(mid(f1, f2), rot, major, math.sqrt(major * major - f * f), v.side, v.swapped)
            end,
            from_handles = function(h)
                local m = read_major(h)
                local f = math.sqrt(math.max(0, m.major ^ 2 - m.minor ^ 2))
                return {
                    ["focus-1"] = polar(m.c, -f, m.rot), ["focus-2"] = polar(m.c, f, m.rot), ["semi-major"] = m.major,
                    side = m.side, swapped = m.swapped,
                }
            end,
        },
    },
    arc = {
        {
            name = "angles",
            params = {
                CENTER, length("radius", 1, 100, 0.5), { name = "start-angle", widget = "slider", min = -180, max = 180, step = 1, lo = -360, hi = 360, start = -90 },
                { name = "sweep", widget = "slider", min = 1, max = 359, step = 1, lo = 0.1, hi = 359.9 },
            },
            steps = {
                { name = "center", sets = { "center" } },
                {
                    -- (the click is the start)
                    name = "radius", sets = { "radius" }, ref = "center", marker = 2,
                    click = function(v, p) return { radius = dist(v.center, p), ["start-angle"] = direction(v.center, p) } end,
                },
                {
                    -- (the click's direction is the end, the arc's way round)
                    name = "sweep", sets = { "sweep" }, ref = "center", marker = 3,
                    click = function(v, p, o)
                        local sweep = ((o.counterclockwise and -1 or 1) * (direction(v.center, p) - v["start-angle"])) % 360
                        if sweep < 0.1 then return nil end
                        return { sweep = sweep }
                    end,
                },
            },
            to_handles = function(v, o)
                return arc_handles(v.center, v.radius, math.rad(v["start-angle"]), (o.counterclockwise and -1 or 1) * math.rad(v.sweep))
            end,
            from_handles = function(h, o)
                local d = shapes.describe("arc", h, o) --[[@as ShapeDescription]]
                return { center = h[1], radius = d.a, ["start-angle"] = angle(math.deg(d.from)), sweep = math.deg(d.span) }
            end,
        },
        {
            -- from a start to an end, bulging `bulge` to the left of the chord
            -- (clockwise), or to its right (negative: counter-clockwise)
            name = "chord",
            params = { point("chord-start"), point("chord-end"), { name = "bulge", widget = "slider", min = -50, max = 50, step = 0.5, lo = -10000, hi = 10000 } },
            steps = {
                { name = "chord-start", sets = { "chord-start" } },
                { name = "chord-end", sets = { "chord-end" } },
                {
                    -- (the arc through start, click and end; none on the chord's line)
                    name = "bulge", sets = { "bulge" }, ref = "chord-start",
                    click = function(v, p)
                        local s, e = v["chord-start"], v["chord-end"]
                        if not e then return nil end
                        local l = dist(s, e)
                        if l < 0.1 then return nil end
                        local m = mid(s, e)
                        local along, across = frame(m, math.atan2(e.y - s.y, e.x - s.x), p)
                        -- (the left of the chord on screen is minus `across`)
                        local h = -across
                        if math.abs(h) < 1e-6 then return nil end
                        local k = (along * along + h * h - l * l / 4) / (2 * h)
                        local r = math.sqrt(l * l / 4 + k * k)
                        return { bulge = h > 0 and k + r or k - r }
                    end,
                },
            },
            to_handles = function(v)
                local s, e, bulge = v["chord-start"], v["chord-end"], v.bulge
                local l = dist(s, e)
                if l < 0.1 then return nil, "chord-short" end
                if math.abs(bulge) < 1e-6 then return nil, "none" end
                local half, side = l / 2, bulge < 0 and -1 or 1
                local r = (half * half + bulge * bulge) / (2 * math.abs(bulge))
                -- (the centre on the chord's bisector, r from the arc's middle; left
                -- of the chord on screen: (uy, -ux))
                local m, k = mid(s, e), (bulge - side * r) / l
                return { { x = m.x + k * (e.y - s.y), y = m.y - k * (e.x - s.x) }, s, e }, { counterclockwise = bulge < 0 }
            end,
            from_handles = function(h, o)
                local d = shapes.describe("arc", h, o) --[[@as ShapeDescription]]
                local s, e, top = shapes.point(d, 0), shapes.point(d, 1), shapes.point(d, 0.5)
                local m, l = mid(s, e), dist(s, e)
                local bulge = l > 1e-6 and ((top.x - m.x) * (e.y - s.y) - (top.y - m.y) * (e.x - s.x)) / l or dist(top, m)
                return { ["chord-start"] = s, ["chord-end"] = e, bulge = bulge }
            end,
            -- (the direction is the bulge's sign: ticking it flips the bulge)
            on_option = function(v, name, value)
                if name == "counterclockwise" and v.bulge and (v.bulge < 0) ~= value then v.bulge = -v.bulge end
            end,
        },
    },
    rectangle = {
        {
            name = "size",
            params = { CENTER, length("width", 1, 200, 1), length("height", 1, 200, 1), TILT, CORNER_RADIUS },
            hidden = { qa = 1, qb = 1 },
            steps = {
                { name = "center", sets = { "center" } },
                {
                    -- (the click is the corner, along and across the tilt)
                    name = "corner", sets = { "width", "height" }, ref = "center", marker = 2,
                    click = function(v, p)
                        local along, across = frame(v.center, math.rad(v.tilt), p)
                        return {
                            width = 2 * math.abs(along), height = 2 * math.abs(across),
                            qa = along < 0 and -1 or 1, qb = across < 0 and -1 or 1,
                        }
                    end,
                },
            },
            to_handles = function(v)
                return rect_handles(v.center, math.rad(v.tilt), v.width / 2, v.height / 2, v["corner-radius"], v.qa, v.qb)
            end,
            from_handles = function(h)
                local r = read_rectangle(h)
                return { center = r.center, width = r.width, height = r.height, tilt = r.tilt, ["corner-radius"] = r["corner-radius"], qa = r.qa, qb = r.qb }
            end,
        },
        {
            -- two opposite corners, the rectangle spanned by them along the tilt
            name = "corners",
            params = { point("corner-1"), point("corner-2"), TILT, CORNER_RADIUS },
            steps = {
                { name = "corner-1", sets = { "corner-1" } },
                { name = "corner-2", sets = { "corner-2" } },
            },
            to_handles = function(v)
                local a, b, rot = v["corner-1"], v["corner-2"], math.rad(v.tilt)
                local along, across = frame(a, rot, b)
                return rect_handles(mid(a, b), rot, math.abs(along) / 2, math.abs(across) / 2, v["corner-radius"], along < 0 and -1 or 1, across < 0 and -1 or 1)
            end,
            from_handles = function(h)
                local r = read_rectangle(h)
                return { ["corner-1"] = r["corner-1"], ["corner-2"] = r["corner-2"], tilt = r.tilt, ["corner-radius"] = r["corner-radius"] }
            end,
            -- (the tilt turns the corners about their middle: the same size)
            changed = function(v, name, old)
                local a, b = v["corner-1"], v["corner-2"]
                if name ~= "tilt" or not (a and b and old) then return end
                local m, turn = mid(a, b), math.rad(v.tilt - old)
                local function turned(q)
                    local dx, dy = q.x - m.x, q.y - m.y
                    return { x = m.x + dx * math.cos(turn) - dy * math.sin(turn), y = m.y + dx * math.sin(turn) + dy * math.cos(turn) }
                end
                v["corner-1"], v["corner-2"] = turned(a), turned(b)
            end,
        },
    },
    polygon = {
        {
            -- the size three ways: to a vertex, to a side, a side's length
            name = "regular",
            params = {
                CENTER, { name = "sides", widget = "slider", min = 3, max = shapes.MAX_SIDES, step = 1, lo = 3, hi = shapes.MAX_SIDES, start = 6 },
                length("circumradius", 1, 100, 0.5), length("inradius", 1, 100, 0.5), length("side-length", 1, 100, 0.5),
                { name = "rotation", widget = "slider", min = -180, max = 180, step = 1, lo = -360, hi = 360, start = -90 }, CORNER_RADIUS,
            },
            hidden = { turn = 1 },
            steps = {
                { name = "center", sets = { "center" } },
                {
                    -- (the click is the first vertex: the size and the rotation)
                    name = "vertex", sets = { "circumradius" }, ref = "center", marker = 2,
                    click = function(v, p) return { circumradius = dist(v.center, p), rotation = direction(v.center, p) } end,
                },
            },
            to_handles = function(v)
                return polygon_handles(v.center, v.circumradius, math.rad(v.rotation), math.floor(v.sides + 0.5), v.turn, v["corner-radius"])
            end,
            from_handles = function(h)
                local d = shapes.describe("polygon", h) --[[@as ShapeDescription]]
                local v = { center = h[1], sides = d.sides, circumradius = d.radius, rotation = angle(math.deg(d.from)), ["corner-radius"] = d.rounding, turn = d.turn }
                sizes(v, "circumradius")
                return v
            end,
            -- (one size, three ways: the others follow the one changed)
            changed = function(v, name) sizes(v, name) end,
        },
    },
    spiral = {
        {
            name = "turns",
            params = { CENTER, INNER, length("gap", 0.5, 20, 0.5), TURNS, START_ANGLE },
            steps = {
                { name = "center", sets = { "center" } },
                SPIRAL_START,
                {
                    -- (the click's distance outwards from the start)
                    name = "gap", sets = { "gap" }, ref = "center", marker = 3,
                    click = function(v, p)
                        if not v["inner-radius"] then return nil end
                        local gap = dist(v.center, p) - v["inner-radius"]
                        if gap <= 0 then return nil end
                        return { gap = gap }
                    end,
                },
                {
                    -- (where it ends: the turn picked by the click's radius, as the end handle)
                    name = "end", sets = { "turns" }, ref = "center", marker = 4,
                    click = function(v, p, o)
                        if not (v["inner-radius"] and v.gap) then return nil end
                        local h = spiral_handles(v.center, v["inner-radius"], v.gap, 1, math.rad(v["start-angle"]), o)
                        h[4] = p
                        local d = shapes.describe("spiral", h, o)
                        return d and { turns = d.total / TAU } or nil
                    end,
                },
            },
            to_handles = function(v, o)
                return spiral_handles(v.center, v["inner-radius"], v.gap, v.turns, math.rad(v["start-angle"]), o)
            end,
            from_handles = read_spiral,
        },
        {
            -- from an inner to an outer radius in so many turns (the gap follows)
            name = "radii",
            params = { CENTER, INNER, length("outer-radius", 1, 200, 0.5), RADII_TURNS, START_ANGLE },
            steps = {
                { name = "center", sets = { "center" } },
                SPIRAL_START,
                {
                    name = "outer-radius", sets = { "outer-radius" }, ref = "center", marker = 4,
                    click = function(v, p) return { ["outer-radius"] = dist(v.center, p) } end,
                },
            },
            to_handles = function(v, o)
                local r0, r1, turns = v["inner-radius"], v["outer-radius"], v.turns
                if r1 <= r0 then return nil, "outer-inside" end
                local pitch
                if o["spiral-type"] == "logarithmic" then
                    if r0 < shapes.MIN_RADIUS then return nil, "none" end
                    pitch = r0 * ((r1 / r0) ^ (1 / turns) - 1)
                else
                    pitch = (r1 - r0) / turns
                end
                return spiral_handles(v.center, r0, pitch, turns, math.rad(v["start-angle"]), o)
            end,
            from_handles = read_spiral,
        },
    },
    wave = {
        {
            name = "ends",
            params = { point("wave-start"), point("wave-end"), HALF_WAVES, AMPLITUDE },
            steps = {
                { name = "wave-start", sets = { "wave-start" } },
                { name = "wave-end", sets = { "wave-end" } },
                {
                    name = "amplitude", sets = { "amplitude" }, ref = "wave-start", marker = 3,
                    click = function(v, p)
                        local s, q = v["wave-start"], v["wave-end"]
                        if not q then return nil end
                        return crest_at(s, math.atan2(q.y - s.y, q.x - s.x), dist(s, q), p)
                    end,
                },
            },
            to_handles = function(v)
                local p, q = v["wave-start"], v["wave-end"]
                local l = dist(p, q)
                if l < 1 then return nil, "wave-short" end
                return wave_handles(p, math.atan2(q.y - p.y, q.x - p.x), l, v["half-waves"], v.amplitude)
            end,
            from_handles = read_wave,
        },
        {
            -- from the start, a heading and a length (moving the start moves it all)
            name = "heading",
            params = { point("wave-start"), angle_param("heading"), length("length", 1, 200, 1), HALF_WAVES, AMPLITUDE },
            steps = {
                { name = "wave-start", sets = { "wave-start" } },
                {
                    -- (the click is the end: the heading and the length)
                    name = "heading", sets = { "heading", "length" }, ref = "wave-start", marker = 2,
                    click = function(v, p) return { heading = direction(v["wave-start"], p), length = dist(v["wave-start"], p) } end,
                },
                {
                    name = "amplitude", sets = { "amplitude" }, ref = "wave-start", marker = 3,
                    click = function(v, p)
                        if not v.heading then return nil end
                        return crest_at(v["wave-start"], math.rad(v.heading), v.length, p)
                    end,
                },
            },
            to_handles = function(v)
                if v.length < 1 then return nil, "wave-short" end
                return wave_handles(v["wave-start"], math.rad(v.heading), v.length, v["half-waves"], v.amplitude)
            end,
            from_handles = read_wave,
        },
    },
}
for kind, defs in pairs(lib.DEFINITIONS) do
    for _, def in ipairs(defs) do def.kind = kind end
end

-- Options -----------------------------------------------------------------------

--- What the handles don't hold, per kind (curve.options[kind][name]; missing:
--- the default). widget: "slider" (as a param's), "checkbox", "choice" (a
--- drop-down of `choices`, locale bezierio-option-choice.<choice>).
lib.OPTIONS = {
    catmull_rom = { { name = "alpha", widget = "slider", min = 0, max = 1, step = 0.05, lo = 0, hi = 1, default = 0.5 } },
    arc = { { name = "counterclockwise", widget = "checkbox", default = false } },
    spiral = {
        { name = "spiral-type", widget = "choice", choices = { "archimedean", "logarithmic" }, default = "archimedean" },
        { name = "counterclockwise", widget = "checkbox", default = false },
    },
    -- (header: the closed loop button in the curve section's header, not a row under the tab)
    freehand = { { name = "closed", widget = "checkbox", default = false, header = true } },
}

--- A kind's options with the defaults filled in.
--- @param kind string
--- @param stored table|nil  # curve.options[kind]
--- @return table
function lib.options(kind, stored)
    local out = {}
    for _, option in ipairs(lib.OPTIONS[kind] or {}) do
        local value = stored and stored[option.name]
        if value == nil then value = option.default end
        out[option.name] = value
    end
    return out
end

--- A value for an option, checked (an import, a GUI event): whether it's
--- acceptable, and the value to keep (nil: the default).
--- @param kind string
--- @param name string
--- @param value any
--- @return boolean ok, any value
function lib.check_option(kind, name, value)
    for _, option in ipairs(lib.OPTIONS[kind] or {}) do
        if option.name == name then
            if option.widget == "slider" then
                if type(value) ~= "number" or value ~= value then return false end
                value = math.max(option.lo, math.min(option.hi, value))
            elseif option.widget == "checkbox" then
                if type(value) ~= "boolean" then return false end
            else
                local known = false
                for _, choice in ipairs(option.choices) do known = known or choice == value end
                if not known then return false end
            end
            if value == option.default then return true, nil end
            return true, value
        end
    end
    return false
end

-- Tabs ------------------------------------------------------------------------

--- The tabs of a kind: its definitions (none: the spline).
--- @param kind string
--- @return string[]
function lib.tabs(kind)
    local out = {}
    for _, d in ipairs(lib.DEFINITIONS[kind] or {}) do out[#out + 1] = d.name end
    return out
end

--- @param kind string
--- @param name string|nil
--- @return table|nil
function lib.get(kind, name)
    for _, d in ipairs(lib.DEFINITIONS[kind] or {}) do
        if d.name == name then return d end
    end
    return nil
end

return lib
