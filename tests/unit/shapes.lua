---@diagnostic disable: undefined-global
-- Shapes from handles (scripts/curve/shapes.lua, curve.lua): what the handles mean,
-- exact sampling, direction, and editing shapes with the curve functions.
--   lua5.4 tests/unit/shapes.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local curve_lib = require("scripts.curve.curve")
local shapes = require("scripts.curve.shapes")
local con

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end

--- A curve of a shape kind with these handles.
local function shape(kind, handles, reversed)
    local c = curve_lib.new()
    c.kind = kind
    for _, h in ipairs(handles) do curve_lib.append(c, h) end
    if reversed then curve_lib.reverse(c) end
    return c
end

-- Circle: centre + a point on it. Every sample is on the circle; closed; starts at
-- the radius handle; steps no longer than asked.
local c = shape("circle", { { x = 10.5, y = -3 }, { x = 10.5, y = -28 } })
check(curve_lib.is_drawable(c) and curve_lib.is_closed(c), "circle drawable and closed")
local s = curve_lib.samples(c, 0.25)
local worst, longest = 0, 0
for i, p in ipairs(s) do
    worst = math.max(worst, math.abs(math.sqrt((p.x - 10.5) ^ 2 + (p.y + 3) ^ 2) - 25))
    if i > 1 then longest = math.max(longest, math.sqrt((p.x - s[i - 1].x) ^ 2 + (p.y - s[i - 1].y) ^ 2)) end
end
check(worst < 1e-9, "samples exactly on the circle: " .. worst)
check(longest <= 0.25 + 1e-9, "steps short enough: " .. longest)
check(near(s[1].x, 10.5) and near(s[1].y, -28), "starts at the radius handle")
check(s[#s].x == s[1].x and s[#s].y == s[1].y, "loop ends exactly where it starts")
-- clockwise on screen: from north, the next samples go east (x grows)
check(s[5].x > s[1].x, "runs clockwise")
local r = curve_lib.samples(shape("circle", { { x = 10.5, y = -3 }, { x = 10.5, y = -28 } }, true), 0.25)
check(r[5].x < r[1].x, "reversed runs the other way")

-- Ellipse: centre, axis end (radius + rotation), width point (other radius)
local e = shape("ellipse", { { x = 0, y = 0 }, { x = 30, y = 30 }, { x = -5, y = 5 } })
local d = curve_lib.shape(e)
check(d and near(d.a, math.sqrt(1800)) and near(d.b, math.sqrt(50)) and near(d.rot, math.pi / 4), "ellipse radii and rotation")
local on = true
for _, p in ipairs(curve_lib.samples(e, 0.25)) do
    -- in the rotated frame: (u/a)^2 + (v/b)^2 = 1
    local u = (p.x + p.y) / math.sqrt(2)
    local v = (p.y - p.x) / math.sqrt(2)
    if not near((u / d.a) ^ 2 + (v / d.b) ^ 2, 1, 1e-9) then on = false end
end
check(on, "samples exactly on the rotated ellipse")
check(curve_lib.is_closed(e), "ellipse is closed")
check(not curve_lib.is_drawable(shape("ellipse", { { x = 0, y = 0 }, { x = 30, y = 30 }, { x = 30.1, y = 30.1 } })), "flat ellipse not drawn")

-- Arc: centre, start (radius), end (direction only); clockwise from start to end
local a = shape("arc", { { x = 0, y = 0 }, { x = 0, y = -20 }, { x = 50, y = 0 } })
check(curve_lib.is_drawable(a) and not curve_lib.is_closed(a), "arc drawable, open")
s = curve_lib.samples(a, 0.25)
check(near(s[1].x, 0) and near(s[1].y, -20) and near(s[#s].x, 20) and near(s[#s].y, 0), "north to east, the end at the start's radius")
local all_ne = true
for _, p in ipairs(s) do if p.x < -1e-9 or p.y > 1e-9 then all_ne = false end end
check(all_ne, "the short way round, clockwise")
local long = curve_lib.samples(shape("arc", { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 0, y = -5 } }), 0.25)
check(#long > 2.9 * #s and #long < 3.1 * #s, "east to north clockwise is three quarters")
s = curve_lib.samples(shape("arc", { { x = 0, y = 0 }, { x = 0, y = -20 }, { x = 50, y = 0 } }, true), 0.25)
check(near(s[1].x, 20) and near(s[#s].y, -20), "reversed arc runs from the end back to the start")

-- Distance from p to the segment a-b.
local function to_segment(p, a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    local t = math.max(0, math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy)))
    return math.sqrt((p.x - a.x - t * dx) ^ 2 + (p.y - a.y - t * dy) ^ 2)
end
local function steps_ok(samples, max)
    local longest = 0
    for i = 2, #samples do
        longest = math.max(longest, math.sqrt((samples[i].x - samples[i - 1].x) ^ 2 + (samples[i].y - samples[i - 1].y) ^ 2))
    end
    return longest <= max + 1e-9, longest
end
local function has(samples, x, y)
    for _, p in ipairs(samples) do if near(p.x, x, 1e-9) and near(p.y, y, 1e-9) then return true end end
    return false
end

-- Rectangle: centre, corner, rounding (distance from the nearest side)
local rect = shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = -6 }, { x = 4, y = 6 } })
d = curve_lib.shape(rect)
check(d and d.width == 20 and d.height == 12 and d.rounding == 0 and curve_lib.is_closed(rect), "rectangle 20 x 12, square corners (rounding handle on a side)")
s = curve_lib.samples(rect, 0.25)
local on_edge = true
for _, p in ipairs(s) do
    if not (near(math.abs(p.x), 10, 1e-9) and math.abs(p.y) <= 6 + 1e-9 or near(math.abs(p.y), 6, 1e-9) and math.abs(p.x) <= 10 + 1e-9) then on_edge = false end
end
check(on_edge, "samples on the rectangle's sides")
check(has(s, 10, -6) and has(s, 10, 6) and has(s, -10, 6) and has(s, -10, -6), "a sample exactly on every corner")
check(near(s[1].x, 0) and near(s[1].y, -6) and s[5].x > 0 and s[#s].x == s[1].x and s[#s].y == s[1].y, "from the top middle, clockwise, back to the start")
local ok, longest = steps_ok(s, 0.25)
check(ok, "rectangle steps short enough: " .. longest)
check(near(#s, 64 / 0.25 + 1, 8), "about one sample per quarter tile of perimeter: " .. #s)
d = curve_lib.shape(shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 7, y = 3 } }))
check(near(d.rounding, 3) and near(d.length, 2 * (14 + 6) + 2 * math.pi * 3), "rounding 3 tiles in from the corner: radius 3")
s = curve_lib.samples(shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 7, y = 3 } }), 0.25)
local rounded_ok = true
for _, p in ipairs(s) do
    local qx, qy = math.abs(p.x), math.abs(p.y)
    if qx > 7 + 1e-9 and qy > 3 + 1e-9 and not near(math.sqrt((qx - 7) ^ 2 + (qy - 3) ^ 2), 3, 1e-9) then rounded_ok = false end
end
check(rounded_ok, "rounded corners are quarter circles")
d = curve_lib.shape(shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 1, y = 0 } }))
check(near(d.rounding, 6), "rounding at most half the short side (a stadium)")
check(not curve_lib.is_drawable(shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = 0.2 }, { x = 1, y = 0 } })), "flat rectangle not drawn")
con = shapes.construction("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = -8, y = 2 } })
check(near(con.used[1].at.x, -10) and near(con.used[1].at.y, 2) and con.loose[3], "construction: the rounding handle projected straight onto the nearest side, no line from the centre")
d = curve_lib.shape(shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = -8, y = 2 } }))
check(near(d.rounding, 2), "the projection is as long as the corner radius")
-- outside: onto the side it is beside, or that side's extension past a corner
con = shapes.construction("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 25, y = 0 } })
check(near(con.used[1].at.x, 10) and near(con.used[1].at.y, 0), "outside beside the right side: onto it, not onto the top side's line")
check(near(curve_lib.shape(shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 25, y = 0 } })).rounding, 6), "(15 out: at most the half height)")
con = shapes.construction("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 14, y = 8 } })
check(near(con.used[1].at.x, 14) and near(con.used[1].at.y, 6), "outside past a corner: onto the nearer side's extension")
check(near(curve_lib.shape(shape("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 14, y = 8 } })).rounding, 2), "(2 from the bottom side's line)")
local ext = con.extensions[1]
check(ext and near(ext.from.x, 8) and near(ext.from.y, 6) and near(ext.to.x, 14) and near(ext.to.y, 6),
    "past the corner: the bottom side extended from where its straight part ends (radius 2) to the foot")
con = shapes.construction("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = -8, y = 2 } })
check(#con.extensions == 0, "a foot on the straight part needs no extension")
con = shapes.construction("rectangle", { { x = 0, y = 0 }, { x = 10, y = 6 }, { x = 9.5, y = -12 } })
ext = con.extensions[1]
-- (the top side's segment is nearest: foot (9.5, -6), radius 6, the top's straight part from -4 to 4)
check(ext and near(ext.to.x, 9.5) and near(ext.to.y, -6) and near(ext.from.x, 4) and near(ext.from.y, -6), "a foot in a rounded corner: extended from the straight part's end")

-- Polygon: centre, vertex, next vertex (its angle snapped to 360 / n)
local hex = shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 5, y = 8 }, { x = 10, y = 0 } })
d = curve_lib.shape(hex)
check(d and d.sides == 6 and near(d.radius, 10) and curve_lib.is_closed(hex), "about 58 degrees: a hexagon")
s = curve_lib.samples(hex, 0.25)
local vertices = {}
for k = 0, 5 do vertices[k + 1] = { x = 10 * math.cos(k * math.pi / 3), y = 10 * math.sin(k * math.pi / 3) } end
local all_on, all_corners = true, true
for _, p in ipairs(s) do
    local best = math.huge
    for k = 1, 6 do best = math.min(best, to_segment(p, vertices[k], vertices[k % 6 + 1])) end
    if best > 1e-9 then all_on = false end
end
for _, v in ipairs(vertices) do if not has(s, v.x, v.y) then all_corners = false end end
check(all_on and all_corners, "samples on the sides, one on every vertex")
check(near(s[1].x, 10) and s[5].y > 0, "from the vertex, clockwise (on screen: y grows)")
check(curve_lib.shape(shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 10, y = -10 }, { x = 10, y = 0 } })).sides == 8, "45 degrees, counter-clockwise: an octagon")
check(curve_lib.shape(shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 0, y = -10 }, { x = 10, y = 0 } })).sides == 4, "90 degrees either way: a square")
check(curve_lib.shape(shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = -10, y = 1 }, { x = 10, y = 0 } })).sides == 3, "too wide an angle: still a triangle")
check(curve_lib.shape(shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 100, y = 0.01 }, { x = 10, y = 0 } })).sides == shapes.MAX_SIDES, "tiny angle: at most MAX_SIDES")
con = shapes.construction("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 5, y = -8 }, { x = 10, y = 0 } })
-- the next-vertex handle (5, -8) onto the line through the snapped vertex at -60 degrees, perpendicular
local ux, uy = 0.5, -math.sin(math.pi / 3)
local f = 5 * ux - 8 * uy
at = con.used[1].at
check(near(at.x, f * ux) and near(at.y, f * uy) and near((5 - at.x) * ux + (-8 - at.y) * uy, 0, 1e-9),
    "construction: the next-vertex handle projected perpendicularly onto the snapped vertex's line")
local spoke = con.spokes[3]
check(near(spoke.from.x, 0) and near(spoke.from.y, 0) and near(spoke.to.x, 10 * ux) and near(spoke.to.y, 10 * uy),
    "the line runs from the centre to the vertex (the foot lies on it)")
con = shapes.construction("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 8, y = -16 }, { x = 10, y = 0 } })
check(near(con.spokes[3].to.x, con.used[1].at.x) and con.used[1].at.x > 5, "a handle beyond the vertex: the line reaches its foot")
-- rounded: the corners are arcs, the outline turns smoothly, and it starts in the middle of the first corner
local apothem = 10 * math.cos(math.pi / 6)
local round_hex = shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 5, y = 8 }, { x = apothem - 2, y = 0 } })
d = curve_lib.shape(round_hex)
-- (apothem - 2 along the vertex's direction: its distance from the two sides at the vertex)
local expect = (10 - 6.66) * math.cos(math.pi / 6) -- (handles are rounded to 0.01)
check(near(d.rounding, expect, 1e-6), "polygon corner radius from the rounding handle: " .. d.rounding)
s = curve_lib.samples(round_hex, 0.25)
local inner = (apothem - d.rounding) / math.cos(math.pi / 6)
check(near(s[1].x, inner + d.rounding) and near(s[1].y, 0), "starts in the middle of the first corner")
local worst_turn, far = 0, 0
for i = 2, #s - 1 do
    local ax, ay, bx, by = s[i].x - s[i - 1].x, s[i].y - s[i - 1].y, s[i + 1].x - s[i].x, s[i + 1].y - s[i].y
    local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
    if la > 1e-9 and lb > 1e-9 then worst_turn = math.max(worst_turn, math.acos(math.max(-1, math.min(1, (ax * bx + ay * by) / (la * lb))))) end
    far = math.max(far, math.sqrt(s[i].x ^ 2 + s[i].y ^ 2))
end
check(worst_turn < 0.25 / d.rounding + 1e-6, "no sharp corner: at most a step's worth of arc per step (" .. string.format("%.3f", worst_turn) .. ")")
check(near(far, inner + d.rounding, 0.01) and far < 10, "the corners cut inside the vertices")
local any_side = true
for _, p in ipairs(s) do
    if math.sqrt(p.x ^ 2 + p.y ^ 2) < apothem - 1e-9 then any_side = false end
end
check(any_side, "never inside the sides")
d = curve_lib.shape(shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 5, y = 8 }, { x = 0, y = 0 } }))
check(near(d.rounding, apothem) and near(d.length, 2 * math.pi * apothem, 1e-6), "rounding at most the inradius: a circle")
con = shapes.construction("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 5, y = 8 }, { x = 6, y = 6 } })
local foot = con.used[2].at
-- side from (10, 0) to (5, 8.66): its outward normal, the foot on it, the handle straight out from it
local sx, sy = 5 - 10, 10 * math.sin(math.pi / 3)
check(con.used[2].handle == 4 and con.loose[4] and near(((foot.x - 10) * sy - (foot.y) * sx), 0, 1e-9)
    and near((6 - foot.x) * sx + (6 - foot.y) * sy, 0, 1e-9), "construction: the rounding handle's foot on the side, perpendicular")
-- beside a rounded vertex, outside: the side's line from its tangent point (r tan 30 from the vertex) to the foot
con = shapes.construction("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 5, y = 8 }, { x = 11, y = -1 } })
d = curve_lib.shape(shape("polygon", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 5, y = 8 }, { x = 11, y = -1 } }))
ext = con.extensions[1]
local tangent = d.rounding * math.tan(math.pi / 6)
check(ext and near(math.sqrt((ext.from.x - 10) ^ 2 + ext.from.y ^ 2), tangent, 1e-9) and near(ext.to.x, d.foot.x) and near(ext.to.y, d.foot.y),
    "polygon: the side extended from where the rounding starts to the foot")

-- Spiral: centre, start, gap (distance from the start), end (its angle, nearest turn)
local sp = shape("spiral", { { x = 0, y = 0 }, { x = 2, y = 0 }, { x = 5, y = 0 }, { x = 0, y = 12 } })
d = curve_lib.shape(sp)
-- r = 2 + 3 * turns; at the end's angle (a quarter turn on) r = 2.75, 5.75, 8.75, 11.75: three turns more
check(d and near(d.pitch, 3) and near(d.total, 2 * math.pi * 3.25) and not curve_lib.is_closed(sp), "spiral: 3.25 turns, 3 apart")
s = curve_lib.samples(sp, 0.25)
check(near(s[1].x, 2) and near(s[1].y, 0) and near(s[#s].x, 0, 1e-9) and near(s[#s].y, 11.75), "from the start to the end handle's angle")
local grows = true
for i = 2, #s do if math.sqrt(s[i].x ^ 2 + s[i].y ^ 2) < math.sqrt(s[i - 1].x ^ 2 + s[i - 1].y ^ 2) then grows = false end end
check(grows and s[5].y > 0, "outwards, clockwise")
ok, longest = steps_ok(s, 0.25)
check(ok, "spiral steps short enough: " .. longest)
check(near(curve_lib.shape(shape("spiral", { { x = 0, y = 0 }, { x = 2, y = 0 }, { x = 5, y = 0 }, { x = 0, y = 1 } })).total, math.pi / 2), "end inside the first turn: a quarter turn")
check(not curve_lib.is_drawable(shape("spiral", { { x = 0, y = 0 }, { x = 2, y = 0 }, { x = 2.2, y = 0 }, { x = 0, y = 9 } })), "no gap: not drawn")
con = shapes.construction("spiral", { { x = 0, y = 0 }, { x = 2, y = 0 }, { x = 5, y = 4 }, { x = 0, y = 12 } })
check(near(con.used[1].at.x, 7) and near(con.used[1].at.y, 0) and near(con.used[2].at.y, 2 + 5 * 2.25), "construction: one turn out from the start, and the end")
local rs = curve_lib.samples(shape("spiral", { { x = 0, y = 0 }, { x = 2, y = 0 }, { x = 5, y = 0 }, { x = 0, y = 12 } }, true), 0.25)
check(near(rs[1].y, 11.75) and near(rs[#rs].x, 2), "reversed spiral runs inwards")

-- Wave: start, end, crest; whole half waves, so it ends on the end
local wv = shape("wave", { { x = 0, y = 0 }, { x = 40, y = 0 }, { x = 4.6, y = 3 } })
d = curve_lib.shape(wv)
-- a quarter wave of 4.6: 40 / 9.2 = 4.3 half waves -> 4, a wavelength of 20
check(d and near(d.wavelength, 20) and near(d.amplitude, 3) and not curve_lib.is_closed(wv), "wave: wavelength snapped to 20, amplitude 3")
s = curve_lib.samples(wv, 0.25)
local on_sine = true
for _, p in ipairs(s) do if not near(p.y, 3 * math.sin(2 * math.pi * p.x / 20), 1e-9) then on_sine = false end end
check(on_sine and near(s[1].x, 0) and near(s[#s].x, 40) and near(s[#s].y, 0, 1e-9), "on the sine, from the start to the end")
ok, longest = steps_ok(s, 0.25)
check(ok, "wave steps short enough: " .. longest)
d = curve_lib.shape(shape("wave", { { x = 0, y = 0 }, { x = 0, y = 30 }, { x = -2, y = 5 } }))
check(near(d.amplitude, 2) and near(d.wavelength, 20), "a crest to the right of the direction of travel has a positive amplitude")
check(not curve_lib.is_drawable(shape("wave", { { x = 0, y = 0 }, { x = 40, y = 0 }, { x = -3, y = 3 } })), "crest behind the start: not drawn")
con = shapes.construction("wave", { { x = 0, y = 0 }, { x = 40, y = 0 }, { x = 4.6, y = 3 } })
check(near(con.used[1].at.x, 5) and near(con.used[1].at.y, 3), "construction: the first crest a quarter wave along")
-- the wave's start moves alone (it is no centre); a move shifts the middle
local mw = shape("wave", { { x = 0, y = 0 }, { x = 40, y = 0 }, { x = 4.6, y = 3 } })
curve_lib.set_point(mw, 1, { x = 2, y = 0 })
check(curve_lib.active(mw)[2].x == 40, "moving the wave's start leaves the end")
curve_lib.move_to(mw, { x = 0, y = 0 })
local cw = curve_lib.center(mw)
check(near(cw.x, 0) and near(cw.y, 0) and near(curve_lib.active(mw)[1].x, -19), "a wave moves by the middle of its handles")
local wex = curve_lib.from_data(curve_lib.to_data(wv))
check(wex and wex.kind == "wave" and #wex.handles.wave == 3, "wave handles kept in a curve string")

-- Construction: what the drawing shows about how the handles are used
con = shapes.construction("ellipse", { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 7, y = -4 } })
local at = con.used[1].at
check(con.used[1].handle == 3 and near(at.x, 0) and near(at.y, -4), "ellipse width handle projected onto the perpendicular axis")
check(#con.axes == 2 and near(con.axes[1].from.x, -10) and near(con.axes[1].to.x, 10)
    and near(math.abs(con.axes[2].from.y), 4) and near(con.axes[2].from.x, 0), "both axes, through the centre")
con = shapes.construction("arc", { { x = 0, y = 0 }, { x = 0, y = -20 }, { x = 3, y = 4 } })
at = con.used[1].at
check(near(at.x, 12) and near(at.y, 16), "arc end at the start's radius, in the end handle's direction")
check(#shapes.construction("circle", { { x = 0, y = 0 }, { x = 5, y = 0 } }).used == 0, "a circle uses its handles as they are")
check(shapes.construction("arc", { { x = 0, y = 0 } }) == nil, "nothing for an incomplete shape")

-- Incomplete or too small
check(not curve_lib.is_drawable(shape("circle", { { x = 0, y = 0 } })), "circle needs two handles")
check(not curve_lib.is_drawable(shape("circle", { { x = 0, y = 0 }, { x = 0.2, y = 0 } })), "tiny circle not drawn")
check(not curve_lib.is_drawable(shape("arc", { { x = 0, y = 0 }, { x = 5, y = 0 }, { x = 9, y = 0 } })), "zero-length arc not drawn")

-- Editing: handles are capped, the centre moves the whole shape, kinds keep their points
local k = curve_lib.new()
curve_lib.append(k, { x = 1, y = 1 }); curve_lib.append(k, { x = 2, y = 2 }); curve_lib.append(k, { x = 3, y = 1 })
k.kind = "circle"
check(#curve_lib.active(k) == 0, "circle starts with no handles")
check(curve_lib.append(k, { x = 0, y = 0 }) == 1 and curve_lib.append(k, { x = 10, y = 0 }) == 2, "two handles")
check(curve_lib.append(k, { x = 5, y = 5 }) == nil and #curve_lib.active(k) == 2, "a third is refused")
curve_lib.set_point(k, 1, { x = 3, y = 4 })
local h = curve_lib.active(k)
check(h[1].x == 3 and h[1].y == 4 and h[2].x == 13 and h[2].y == 4, "moving the centre moves the shape")
curve_lib.set_point(k, 2, { x = 3, y = 14 })
check(h[1].x == 3 and h[2].y == 14, "the radius handle moves alone")
curve_lib.reverse(k)
check(curve_lib.is_reversed(k) and h[1].x == 3, "reverse flips the direction, not the handles")
k.kind = "catmull_rom"
check(#curve_lib.active(k) == 3 and k.points[3].x == 3, "the spline's points are untouched")
check(not curve_lib.is_reversed(k), "each kind has its own direction")
check(curve_lib.insert(shape("arc", { { x = 0, y = 0 } }), 1, { x = 5, y = 5 }) == 2, "insert on a shape appends")

-- Move: the centre goes where you click
curve_lib.move_to(k, { x = 10, y = 10 })
local center = curve_lib.center(k)
-- points (1,1) (2,2) (3,1): the middle of their bounding box is (2, 1.5)
check(center.x == 10 and center.y == 10 and k.points[1].x == 9 and k.points[1].y == 9.5, "spline moved by its middle")
k.kind = "circle"
curve_lib.move_to(k, { x = -5, y = 0 })
check(h[1].x == -5 and h[1].y == 0 and h[2].x == -5 and h[2].y == 10, "circle moved by its centre")
curve_lib.clear(k)
check(#curve_lib.active(k) == 0 and #k.points == 3, "clear empties only the active kind")

-- Export / import: only the active kind (its points, closed, direction); import
-- writes that kind, switches to it, and leaves the other kinds' points alone
local ex = curve_lib.new()
curve_lib.append(ex, { x = 1, y = 2 }); curve_lib.append(ex, { x = 3.333, y = 4 }); curve_lib.append(ex, { x = 5, y = -6 })
ex.closed = true
curve_lib.reverse(ex)
local spline_data = curve_lib.to_data(ex)
ex.kind = "arc"
curve_lib.append(ex, { x = 0, y = 0 }); curve_lib.append(ex, { x = 10, y = 0 }); curve_lib.append(ex, { x = 0, y = 10 })
local arc_data = curve_lib.to_data(ex)
check(spline_data.kind == "catmull_rom" and #spline_data.points == 3 and spline_data.closed == true and spline_data.handles == nil
    and spline_data.reversed.catmull_rom == true, "spline export: its points, closed and direction only")
check(arc_data.kind == "arc" and arc_data.points == nil and arc_data.closed == nil and arc_data.reversed == nil
    and #arc_data.handles.arc == 3 and next(arc_data.handles, next(arc_data.handles)) == nil, "shape export: its handles only")
local back = curve_lib.from_data(spline_data)
check(back and back.kind == "catmull_rom" and back.closed and #back.points == 3 and back.points[2].x == 3.33
    and back.reversed.catmull_rom == true, "spline points, closed and direction kept")
back = curve_lib.from_data(arc_data)
check(back and back.kind == "arc" and #back.handles.arc == 3 and back.handles.arc[3].y == 10 and #back.points == 0, "shape handles kept")
check(back and #curve_lib.samples(back, 0.25) == #curve_lib.samples(ex, 0.25), "samples the same")

local into = curve_lib.new()
curve_lib.append(into, { x = 7, y = 7 }); curve_lib.append(into, { x = 8, y = 8 })
into.kind = "circle"
curve_lib.append(into, { x = 0, y = 0 }); curve_lib.append(into, { x = 3, y = 0 })
into.reversed.arc = true
check(curve_lib.apply_data(into, arc_data) and into.kind == "arc" and #into.handles.arc == 3 and into.reversed.arc == nil,
    "import switches to the string's kind, with its handles and direction")
check(#into.points == 2 and #into.handles.circle == 2 and not into.closed, "other kinds' points (and closed) untouched by a shape")
check(curve_lib.apply_data(into, spline_data) and into.kind == "catmull_rom" and #into.points == 3 and into.closed
    and #into.handles.arc == 3 and #into.handles.circle == 2, "a spline import: its points and closed, shapes untouched")
-- a string from before (every kind's points): only its active kind is taken
local old = { format = "bezierio-curve", version = 1, kind = "circle", closed = true, points = { { x = 1, y = 1 } },
    handles = { circle = { { x = 0, y = 0 }, { x = 4, y = 0 } }, arc = {} }, reversed = { catmull_rom = true, circle = true } }
check(curve_lib.apply_data(into, old) and into.kind == "circle" and #into.handles.circle == 2 and into.handles.circle[2].x == 4
    and into.reversed.circle == true and #into.points == 3 and #into.handles.arc == 3, "an old string: only its active kind imported")
check(not curve_lib.apply_data(into, { format = "bezierio-curve", version = 9, kind = "arc" }) and into.kind == "circle"
    and #into.handles.arc == 3, "a refused string changes nothing")
local junk = curve_lib.from_data({ format = "bezierio-curve", version = 1, kind = "lemniscate", points = { { x = 1, y = 1 }, { x = "a" }, "x", { x = 1e9, y = 0 }, { x = 2, y = 2 } },
    handles = { circle = { { x = 0, y = 0 }, { x = 5, y = 0 }, { x = 9, y = 9 } } } })
check(junk and junk.kind == "catmull_rom" and #junk.points == 2, "bad points dropped, unknown kind: the spline")
local cut = curve_lib.from_data({ format = "bezierio-curve", version = 1, kind = "circle",
    handles = { circle = { { x = 0, y = 0 }, { x = 5, y = 0 }, { x = 9, y = 9 } } } })
check(cut and #cut.handles.circle == 2, "extra handles cut")
check(curve_lib.from_data({ format = "bezierio-preset" }) == nil and select(2, curve_lib.from_data({ format = "bezierio-curve", version = 9 })) == "unknown-version", "wrong strings refused")

-- Closed loops: no spaced entity right next to the first one at the seam
local lamp = { idx = 0, type = "lamp", name = "small-lamp", quality = "normal", size = 1, offset = 0, priority = 30, spacing = 6 }
for _, r in ipairs({ 10.4, 10.52, 10.6, 15.3, 20.9 }) do
    local plan = helpers.plan_curve(helpers.shape_curve("circle", { { x = 0, y = 0 }, { x = r, y = 0 } }), { [0] = lamp })
    local e, closest = plan.entities, math.huge
    for i = 1, #e do
        for j = i + 1, #e do
            local a, b = e[i].position, e[j].position
            closest = math.min(closest, math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2))
        end
    end
    check(closest >= 3, "lamps every 6 round a circle of radius " .. r .. ": at least 3 apart (" .. string.format("%.2f", closest) .. ")")
end

-- The new shapes plan: a wall round each, and lamps along it
local wall = { idx = 0, type = "wall", name = "stone-wall", quality = "normal", radius = 1, checkerboard = 0, size = 1, offset = 0, priority = 100 }
local lamps = { idx = 1, type = "lamp", name = "small-lamp", quality = "normal", size = 1, offset = 3, priority = 30, spacing = 6 }
for _, case in ipairs({
    { "rectangle", { { x = 0.5, y = 0.5 }, { x = 20.5, y = 12.5 }, { x = 16.5, y = 8.5 } } },
    { "polygon", { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 10, y = 17 }, { x = 14, y = 0 } } },
    { "spiral", { { x = 0, y = 0 }, { x = 4, y = 0 }, { x = 14, y = 0 }, { x = 0, y = 30 } } },
    { "wave", { { x = 0, y = 0 }, { x = 60, y = 0 }, { x = 7.5, y = 6 } } },
}) do
    local plan = helpers.plan_curve(helpers.shape_curve(case[1], case[2]), { [0] = wall, [1] = lamps })
    local counts = {}
    for _, e in ipairs(plan.entities) do counts[e.name] = (counts[e.name] or 0) + 1 end
    check((counts["stone-wall"] or 0) > 40 and (counts["small-lamp"] or 0) > 5,
        case[1] .. " plans walls and lamps: " .. (counts["stone-wall"] or 0) .. ", " .. (counts["small-lamp"] or 0))
end

-- A tight spiral: walls are placed in order along it, never on the next turn while
-- the sweep is still on this one (the preview draws them as they come)
do
    local planner = require("scripts.build.planner")
    local geometry = require("scripts.build.geometry")
    local raster = require("scripts.build.plan.raster")
    local checker = { idx = 0, type = "wall", name = "stone-wall", quality = "normal", radius = 2, checkerboard = 1, size = 1, offset = 0, priority = 100 }
    local job = planner.new_job(helpers.shape_curve("spiral", { { x = 0.5, y = 0.5 }, { x = 4.5, y = 0.5 }, { x = 8.5, y = 0.5 }, { x = 0.5, y = 30.5 } }), { [0] = checker })
    local seen, worst, during = 0, -math.huge, 0
    repeat
        local done = planner.step(job, 50)
        if job.frames and job.index and job.stage == "rasterize" then
            for i = seen + 1, #job.plan.entities do
                local _, j = geometry.grid_distance(job.frames, job.index, job.plan.entities[i].position)
                worst = math.max(worst, j - job.cursor)
                during = during + 1
            end
        end
        seen = #job.plan.entities
    until done
    -- (a frame's probes reach the cells of a few frames on)
    check(during > 100 and worst <= raster.AHEAD + 4, "tight spiral: walls placed along the curve, at most " .. worst .. " frames ahead of the sweep")
    check(job.waiting == nil or next(job.waiting) == nil, "no cell left waiting")
end

print(string.format("%d/%d shape checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
