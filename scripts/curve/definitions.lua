--- Other ways to define a curve than placing its handles: tabs of the curve section
--- with sliders and boxes. The handles stay the shape's data: each tab reads its
--- values from them and solves for them when a value changes, so the tabs always
--- agree, and a shape can be started from either. What handles can't say is an
--- option (OPTIONS), stored per kind in curve.options and shown in every tab.
---
--- A definition has `params`, in order:
---   widget "point":  x and y boxes; `handle`: a handle's own (moved as the
---                    pointer moves it), else a point the definition derives
---   widget "slider": a number, with a slider over [min, max] (step `step`) and a
---                    box taking anything in [lo, hi]
--- `read(h, o)` gives the values from handles that make a shape; `write(h, v, old,
--- o, name)` the handles for values `v` (nil: no shape fits), `old` being what read
--- gave before `name` changed, and options to change with them (the arc's bulge
--- sets its direction). `o`: the kind's options (defaults filled in).
--- A tab's point params are its control points: the pointer selects and moves them
--- (edit_points), as it does the handles in the Points tab.
--- A shape started in a definition's tab (its first handle placed there) gets its
--- other handles from START.
--- Angles in degrees, clockwise on screen (the map's y axis points down).
--- Plain functions on data (no game API).
local shapes = require("scripts.curve.shapes")

local lib = {}

local TAU = 2 * math.pi

-- Helpers -----------------------------------------------------------------------

--- @param deg number
--- @return number  # the same direction of an axis (180° symmetric), in (-90, 90]
local function axis_angle(deg)
    local d = deg % 180
    if d > 90 then d = d - 180 end
    return d
end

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

-- Params ------------------------------------------------------------------------

local function point(name, handle) return { name = name, widget = "point", handle = handle } end
local CENTER = point("center", 1)
local function length(name, min, max, lo)
    return { name = name, widget = "slider", min = min, max = max, step = 0.5, lo = lo, hi = 10000 }
end
local function angle_param(name) return { name = name, widget = "slider", min = -180, max = 180, step = 1, lo = -360, hi = 360 } end
local TILT = { name = "tilt", widget = "slider", min = -90, max = 90, step = 1, lo = -360, hi = 360 }
local CORNER_RADIUS = { name = "corner-radius", widget = "slider", min = 0, max = 50, step = 0.5, lo = 0, hi = 10000 }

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
        width = d.width, height = d.height, ["corner-radius"] = d.rounding, tilt = axis_angle(math.deg(d.rot)), rot = d.rot,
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
        ["inner-radius"] = d.r0, gap = d.pitch, turns = d.total / TAU, ["outer-radius"] = d.r_max,
        ["start-angle"] = angle(math.deg(d.from)),
    }
end
local INNER = length("inner-radius", 0, 50, 0)
local TURNS = { name = "turns", widget = "slider", min = 0.25, max = 20, step = 0.25, lo = 0.05, hi = shapes.MAX_TURNS }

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
local HALF_WAVES = { name = "half-waves", widget = "slider", min = 1, max = 40, step = 1, lo = 1, hi = 1000 }
local AMPLITUDE = { name = "amplitude", widget = "slider", min = -20, max = 20, step = 0.5, lo = -10000, hi = 10000 }

-- Starting shapes ----------------------------------------------------------------

--- The shape a definition's tab starts from, around the first handle placed.
--- @type table<string, fun(p: Vector, o: table): Vector[]>
lib.START = {
    circle = function(c) return { { x = c.x, y = c.y }, { x = c.x, y = c.y - 10 } } end,
    ellipse = function(c) return ellipse_handles(c, 0, 10, 6, 1) end,
    arc = function(c, o) return arc_handles(c, 10, -math.pi / 2, (o.counterclockwise and -1 or 1) * math.pi / 2) end,
    rectangle = function(c) return rect_handles(c, 0, 10, 6, 0, 1, 1) --[[@as Vector[] ]] end,
    polygon = function(c) return polygon_handles(c, 10, -math.pi / 2, 6, 1, 0) end,
    spiral = function(c, o) return spiral_handles(c, 2, 4, 3, 0, o) end,
    wave = function(p) return wave_handles(p, 0, 40, 4, 4) end,
}

-- Definitions -------------------------------------------------------------------

--- @type table<string, {name: string, kind: string, params: table[], read: function, write: function}[]>
lib.DEFINITIONS = {
    circle = {
        {
            name = "radius",
            params = { CENTER, length("radius", 1, 100, 0.5) },
            read = function(h) return { radius = dist(h[1], h[2]) } end,
            write = function(h, v)
                -- (the start keeps its direction)
                local c = h[1]
                return { { x = c.x, y = c.y }, polar(c, v.radius, math.atan2(h[2].y - c.y, h[2].x - c.x)) }
            end,
        },
    },
    ellipse = {
        {
            -- a along the axis handle, b across it, the tilt of the axis handle
            name = "axes",
            params = { CENTER, length("semi-axis-a", 1, 100, 0.5), length("semi-axis-b", 1, 100, 0.5), TILT },
            read = function(h)
                local _, rot, a, b, side = read_ellipse(h)
                return { ["semi-axis-a"] = a, ["semi-axis-b"] = b, tilt = axis_angle(math.deg(rot)), rot = rot, side = side }
            end,
            write = function(h, v, old)
                -- (turned from where the axis handle is: the start doesn't jump half a turn)
                local rot = old.rot + math.rad(v.tilt - old.tilt)
                return ellipse_handles(h[1], rot, v["semi-axis-a"], v["semi-axis-b"], old.side)
            end,
        },
        {
            -- the semi-major axis, the eccentricity, the tilt of the major axis
            name = "eccentricity",
            params = { CENTER, length("semi-major", 1, 100, 0.5), { name = "eccentricity", widget = "slider", min = 0, max = 0.99, step = 0.01, lo = 0, hi = 0.99 }, TILT },
            read = function(h)
                local m = read_major(h)
                return {
                    ["semi-major"] = m.major, eccentricity = math.sqrt(1 - (m.minor / m.major) ^ 2),
                    tilt = axis_angle(math.deg(m.rot)), rot = m.rot, side = m.side, swapped = m.swapped,
                }
            end,
            write = function(h, v, old)
                local major = v["semi-major"]
                return major_handles(h[1], old.rot + math.rad(v.tilt - old.tilt), major, major * math.sqrt(1 - v.eccentricity ^ 2), old.side, old.swapped)
            end,
        },
        {
            -- the two focal points and the semi-major axis (the centre between the foci)
            name = "foci",
            params = { point("focus-1"), point("focus-2"), length("semi-major", 1, 100, 0.5) },
            read = function(h)
                local m = read_major(h)
                local f = math.sqrt(math.max(0, m.major ^ 2 - m.minor ^ 2))
                return {
                    ["focus-1"] = polar(m.c, -f, m.rot), ["focus-2"] = polar(m.c, f, m.rot), ["semi-major"] = m.major,
                    rot = m.rot, side = m.side, swapped = m.swapped,
                }
            end,
            write = function(_, v, old)
                local f1, f2 = v["focus-1"], v["focus-2"]
                local f = dist(f1, f2) / 2
                local rot = f > 1e-6 and math.atan2(f2.y - f1.y, f2.x - f1.x) or old.rot
                -- (the foci stay inside: the minor radius at least the least radius)
                local major = math.max(v["semi-major"], math.sqrt(f * f + shapes.MIN_RADIUS ^ 2))
                return major_handles(mid(f1, f2), rot, major, math.sqrt(major * major - f * f), old.side, old.swapped)
            end,
        },
    },
    arc = {
        {
            name = "angles",
            params = {
                CENTER, length("radius", 1, 100, 0.5), angle_param("start-angle"),
                { name = "sweep", widget = "slider", min = 1, max = 359, step = 1, lo = 0.1, hi = 359.9 },
            },
            read = function(h, o)
                local d = shapes.describe("arc", h, o) --[[@as ShapeDescription]]
                return { radius = d.a, ["start-angle"] = angle(math.deg(d.from)), sweep = math.deg(d.span) }
            end,
            write = function(h, v, _, o)
                return arc_handles(h[1], v.radius, math.rad(v["start-angle"]), (o.counterclockwise and -1 or 1) * math.rad(v.sweep))
            end,
        },
        {
            -- from a start to an end, bulging `bulge` to the left of the chord
            -- (clockwise), or to its right (negative: counter-clockwise)
            name = "chord",
            params = { point("chord-start"), point("chord-end"), { name = "bulge", widget = "slider", min = -50, max = 50, step = 0.5, lo = -10000, hi = 10000 } },
            read = function(h, o)
                local d = shapes.describe("arc", h, o) --[[@as ShapeDescription]]
                local s, e, top = shapes.point(d, 0), shapes.point(d, 1), shapes.point(d, 0.5)
                local m, l = mid(s, e), dist(s, e)
                local bulge = l > 1e-6 and ((top.x - m.x) * (e.y - s.y) - (top.y - m.y) * (e.x - s.x)) / l or dist(top, m)
                return { ["chord-start"] = s, ["chord-end"] = e, bulge = bulge }
            end,
            write = function(_, v, old)
                local s, e = v["chord-start"], v["chord-end"]
                local l = dist(s, e)
                if l < 0.1 then return nil end
                local half, bulge = l / 2, v.bulge
                -- (no bulge is no arc: the least one, on the side it was)
                if math.abs(bulge) < 0.05 then bulge = old.bulge < 0 and -0.05 or 0.05 end
                local side = bulge < 0 and -1 or 1
                local r = (half * half + bulge * bulge) / (2 * math.abs(bulge))
                -- (the centre on the chord's bisector, r from the arc's middle; left
                -- of the chord on screen: (uy, -ux))
                local m, k = mid(s, e), (bulge - side * r) / l
                return { { x = m.x + k * (e.y - s.y), y = m.y - k * (e.x - s.x) }, { x = s.x, y = s.y }, { x = e.x, y = e.y } },
                    { counterclockwise = bulge < 0 }
            end,
        },
    },
    rectangle = {
        {
            name = "size",
            params = { CENTER, length("width", 1, 200, 1), length("height", 1, 200, 1), TILT, CORNER_RADIUS },
            read = read_rectangle,
            write = function(h, v, old)
                return rect_handles(h[1], old.rot + math.rad(v.tilt - old.tilt), v.width / 2, v.height / 2, v["corner-radius"], old.qa, old.qb)
            end,
        },
        {
            -- two opposite corners, the rectangle spanned by them along the tilt
            name = "corners",
            params = { point("corner-1"), point("corner-2"), TILT, CORNER_RADIUS },
            read = read_rectangle,
            write = function(_, v, old, _, name)
                local a, b = v["corner-1"], v["corner-2"]
                local rot = old.rot + math.rad(v.tilt - old.tilt)
                if name ~= "corner-1" and name ~= "corner-2" then
                    -- (the tilt turns it about its centre, the same size)
                    return rect_handles(mid(a, b), rot, old.width / 2, old.height / 2, v["corner-radius"], old.qa, old.qb)
                end
                local ux, uy = math.cos(rot), math.sin(rot)
                local hx, hy = (b.x - a.x) / 2, (b.y - a.y) / 2
                local along, across = hx * ux + hy * uy, hy * ux - hx * uy
                return rect_handles(mid(a, b), rot, math.abs(along), math.abs(across), v["corner-radius"], along < 0 and -1 or 1, across < 0 and -1 or 1)
            end,
        },
    },
    polygon = {
        {
            -- the size three ways: to a vertex, to a side, a side's length
            name = "regular",
            params = {
                CENTER, { name = "sides", widget = "slider", min = 3, max = shapes.MAX_SIDES, step = 1, lo = 3, hi = shapes.MAX_SIDES },
                length("circumradius", 1, 100, 0.5), length("inradius", 1, 100, 0.5), length("side-length", 1, 100, 0.5),
                angle_param("rotation"), CORNER_RADIUS,
            },
            read = function(h)
                local d = shapes.describe("polygon", h) --[[@as ShapeDescription]]
                return {
                    sides = d.sides, circumradius = d.radius, inradius = d.radius * math.cos(math.pi / d.sides),
                    ["side-length"] = 2 * d.radius * math.sin(math.pi / d.sides), rotation = angle(math.deg(d.from)),
                    ["corner-radius"] = d.rounding, turn = d.turn,
                }
            end,
            write = function(h, v, old, _, name)
                local n = math.floor(v.sides + 0.5)
                local radius = v.circumradius
                if name == "inradius" then
                    radius = v.inradius / math.cos(math.pi / n)
                elseif name == "side-length" then
                    radius = v["side-length"] / (2 * math.sin(math.pi / n))
                end
                return polygon_handles(h[1], math.max(radius, shapes.MIN_RADIUS), math.rad(v.rotation), n, old.turn, v["corner-radius"])
            end,
        },
    },
    spiral = {
        {
            name = "turns",
            params = { CENTER, INNER, length("gap", 0.5, 20, 0.5), TURNS, angle_param("start-angle") },
            read = read_spiral,
            write = function(h, v, _, o)
                return spiral_handles(h[1], v["inner-radius"], v.gap, v.turns, math.rad(v["start-angle"]), o)
            end,
        },
        {
            -- from an inner to an outer radius in so many turns (the gap follows)
            name = "radii",
            params = { CENTER, INNER, length("outer-radius", 1, 200, 0.5), TURNS, angle_param("start-angle") },
            read = read_spiral,
            write = function(h, v, _, o)
                local r0, turns = v["inner-radius"], v.turns
                local pitch
                if o["spiral-type"] == "logarithmic" then
                    r0 = math.max(r0, shapes.MIN_RADIUS)
                    pitch = r0 * ((math.max(v["outer-radius"], r0) / r0) ^ (1 / turns) - 1)
                else
                    pitch = (v["outer-radius"] - r0) / turns
                end
                return spiral_handles(h[1], r0, math.max(pitch, shapes.MIN_RADIUS), turns, math.rad(v["start-angle"]), o)
            end,
        },
    },
    wave = {
        {
            name = "ends",
            params = { point("wave-start"), point("wave-end"), HALF_WAVES, AMPLITUDE },
            read = read_wave,
            write = function(_, v)
                local p, q = v["wave-start"], v["wave-end"]
                local l = dist(p, q)
                if l < 1 then return nil end
                return wave_handles(p, math.atan2(q.y - p.y, q.x - p.x), l, v["half-waves"], v.amplitude)
            end,
        },
        {
            -- from the start, a heading and a length (moving the start moves it all)
            name = "heading",
            params = { point("wave-start"), angle_param("heading"), length("length", 1, 200, 1), HALF_WAVES, AMPLITUDE },
            read = read_wave,
            write = function(_, v)
                return wave_handles(v["wave-start"], math.rad(v.heading), v.length, v["half-waves"], v.amplitude)
            end,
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

-- Tabs and solving ---------------------------------------------------------------

--- The tabs of a kind: "points" (the handles) first, then its definitions.
--- @param kind string
--- @return string[]
function lib.tabs(kind)
    local out = { "points" }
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

--- @param def table
--- @param name string
--- @return table|nil
function lib.param(def, name)
    for _, p in ipairs(def.params) do
        if p.name == name then return p end
    end
    return nil
end

--- Whether the handles make a shape (so the tab's values can be changed).
--- @param def table
--- @param h Vector[]
--- @param o table
--- @return boolean
function lib.valid(def, h, o)
    return shapes.describe(def.kind, h, o) ~= nil
end

--- The values the handles give; while they make no shape, those of the shape the
--- tab would start from (shown greyed out).
--- @param def table
--- @param h Vector[]
--- @param o table  # the kind's options
--- @return table
function lib.values(def, h, o)
    if lib.valid(def, h, o) then return def.read(h, o) end
    return def.read(lib.START[def.kind](h[1] or { x = 0, y = 0 }, o), o)
end

--- The handles with one value changed (nil when the handles make no shape, or
--- none fits), and options to change with them. A number is clamped to the
--- param's [lo, hi]; a point is {x, y}.
--- @param def table
--- @param h Vector[]
--- @param o table
--- @param name string
--- @param value number|Vector
--- @return Vector[]|nil handles, table|nil options
function lib.solve(def, h, o, name, value)
    local param = lib.param(def, name)
    if not (param and lib.valid(def, h, o)) then return nil end
    if param.widget == "point" then
        if type(value) ~= "table" or not (math.abs(value.x) < 1e7 and math.abs(value.y) < 1e7) then return nil end
        value = { x = value.x, y = value.y }
    else
        if type(value) ~= "number" or value ~= value then return nil end
        value = math.max(param.lo, math.min(param.hi, value))
    end
    local old = def.read(h, o)
    local v = {}
    for k, x in pairs(old) do v[k] = x end
    v[name] = value
    return def.write(h, v, old, o, name)
end

--- The definition chosen for a kind (ui.definitions; nil: the Points tab).
--- @param kind string
--- @param chosen table<string, string>|nil
--- @return table|nil
function lib.chosen(kind, chosen)
    return lib.get(kind, chosen and chosen[kind])
end

--- A tab's control points: its point params in order, where they are (`at` nil:
--- a handle not placed, or a derived point while there is no shape).
--- @param def table
--- @param h Vector[]
--- @param o table
--- @return {param: table, at: Vector|nil}[]
function lib.edit_points(def, h, o)
    local values = lib.valid(def, h, o) and def.read(h, o)
    local out = {}
    for _, param in ipairs(def.params) do
        if param.widget == "point" then
            out[#out + 1] = { param = param, at = param.handle and h[param.handle] or (values and values[param.name]) or nil }
        end
    end
    return out
end

return lib
