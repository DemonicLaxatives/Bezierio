---@diagnostic disable: undefined-global
-- Definition tabs (scripts/curve/tabs.lua, definitions.lua): each tab's own values,
-- built step by step, kept when they make no shape, translated between tabs.
--   lua5.4 tests/unit/tabs.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local curve_lib = require("scripts.curve.curve")
local shapes = require("scripts.curve.shapes")
local definitions = require("scripts.curve.definitions")
local tabs = require("scripts.curve.tabs")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end
local function near(a, b, eps) return a ~= nil and math.abs(a - b) <= (eps or 1e-6) end

--- An empty curve of a kind.
local function kind(k)
    local c = curve_lib.new()
    c.kind = k
    return c
end
--- A curve of a kind with these handles (as a save from before the tabs).
local function shape(k, handles)
    local c = kind(k)
    for _, h in ipairs(handles) do curve_lib.append(c, h) end
    return c
end
local function opts(c) return curve_lib.options(c) end
local function same_shape(k, h1, h2, o, eps)
    local a, b = shapes.describe(k, h1, o), shapes.describe(k, h2, o)
    if not (a and b) then return false end
    for i = 0, 8 do
        local p, q = shapes.point(a, i / 8), shapes.point(b, i / 8)
        if math.abs(p.x - q.x) > eps or math.abs(p.y - q.y) > eps then return false end
    end
    return true
end

-- Ellipse, Foci: built in three clicks -------------------------------------------
do
    local c = kind("ellipse")
    tabs.switch(c, "foci", true)
    check(tabs.active(c).name == "foci" and tabs.next_step(c) == 1 and select(2, tabs.status(c)) == "missing", "empty foci: asks for focus 1")
    tabs.click(c, 1, { x = -16, y = 0 })
    tabs.click(c, 2, { x = 16, y = 0 })
    check(#c.handles.ellipse == 0 and tabs.next_step(c) == 3, "two foci: no shape yet, asks for the semi-major")
    tabs.click(c, 3, { x = 0, y = 12 }) -- (|PF1| + |PF2|) / 2 = 20
    local d = shapes.describe("ellipse", c.handles.ellipse)
    check(d and near(d.a, 20, 0.01) and near(d.b, 12, 0.01), "three clicks: 20 x 12")
    -- too far apart: kept as typed, a reason, no handles
    check(tabs.set(c, "focus-2", { x = 50, y = 0 }) and #c.handles.ellipse == 0, "foci apart: no shape")
    check(select(2, tabs.status(c)) == "foci-apart" and tabs.values(c)["semi-major"] == 20 and tabs.values(c)["focus-2"].x == 50, "foci apart: the values kept, the reason given")
    tabs.set(c, "focus-2", { x = 16, y = 0 })
    check(#c.handles.ellipse == 3, "back: drawn again")
    -- a valid shape is translated to the next tab
    tabs.switch(c, "axes", true)
    check(near(tabs.values(c)["semi-axis-a"], 20, 0.01) and near(tabs.values(c)["semi-axis-b"], 12, 0.01), "to axes: translated")
    -- from an invalid tab nothing is translated: the other keeps its own values
    tabs.unset(c, 1)
    check(#c.handles.ellipse == 0 and tabs.next_step(c) == 1, "centre unset: no shape, asks for it")
    tabs.switch(c, "foci", true)
    check(tabs.values(c)["focus-2"].x == 16 and #c.handles.ellipse == 3, "from an invalid tab: foci keep their own, and draw")
end

-- Carry off: each tab keeps its own ----------------------------------------------
do
    local p = shape("ellipse", { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 0, y = 12 } })
    tabs.switch(p, "foci", false)
    check(#p.handles.ellipse == 0, "carry off: the empty foci tab is the shape")
    tabs.switch(p, "axes", false)
    check(tabs.active(p).name == "axes" and #p.handles.ellipse == 3 and near(tabs.values(p)["semi-axis-a"], 20), "carry off: axes keeps its own")
end

-- A through click no value fits is ignored ---------------------------------------
do
    local e = kind("ellipse")
    tabs.switch(e, "eccentricity", true)
    tabs.click(e, 1, { x = 0, y = 0 })
    tabs.click(e, 2, { x = 10, y = 0 })
    check(not tabs.click(e, 3, { x = 15, y = 0 }) and tabs.next_step(e) == 3, "outside the semi-major: ignored")
    check(tabs.click(e, 3, { x = 0, y = 6 }) and near(tabs.values(e).eccentricity, 0.8, 1e-6), "through (0, 6) of a = 10: e 0.8")
end

-- Circle: the radius click is also the start --------------------------------------
do
    local k = kind("circle")
    tabs.switch(k, "radius", true)
    check(not tabs.click(k, 2, { x = 0, y = 0 }), "the radius can't be clicked before the centre")
    tabs.click(k, 1, { x = 1, y = 1 })
    tabs.click(k, 2, { x = 1, y = -9 })
    check(k.handles.circle[2].x == 1 and k.handles.circle[2].y == -9, "circle: the radius click is the start")
    check(near(tabs.markers(k)[2].at.y, -9) and tabs.markers(k)[2].from.y == 1 and tabs.markers(k)[1].at.x == 1, "markers: the centre, the radius from it")
    check(tabs.near(k, { x = 1.2, y = -8.9 }, 1) == 2, "near the radius marker")
    tabs.set(k, "radius", 4)
    check(k.handles.circle[2].y == -3, "radius 4: the start keeps its direction")
    tabs.translate(k, 10, 0)
    check(tabs.values(k).center.x == 11 and k.handles.circle[1].x == 11, "translated")
    tabs.clear(k)
    check(tabs.next_step(k) == 1 and #k.handles.circle == 0, "cleared")
end

-- The other kinds --------------------------------------------------------------
do
    -- arc, Chord: three clicks are an arc through them; its side is the direction
    local a = kind("arc")
    tabs.switch(a, "chord", true)
    tabs.click(a, 1, { x = 0, y = -10 })
    tabs.click(a, 2, { x = 10, y = 0 })
    local r2 = math.sqrt(50)
    tabs.click(a, 3, { x = r2, y = -r2 })
    check(near(tabs.values(a).bulge, 10 - r2, 0.01) and not opts(a).counterclockwise and #a.handles.arc == 3, "through the quarter's middle: clockwise")
    tabs.click(a, 3, { x = -r2, y = r2 })
    check(tabs.values(a).bulge < 0 and opts(a).counterclockwise, "the other side: counter-clockwise")
    check(not tabs.click(a, 3, { x = 5, y = -5 }), "on the chord: no arc, ignored")
    tabs.set_option(a, "counterclockwise", false)
    check(tabs.values(a).bulge > 0 and not opts(a).counterclockwise, "unticked: the bulge flips")
    tabs.set(a, "bulge", -3)
    check(opts(a).counterclockwise, "a negative bulge typed: ticked")
    tabs.set(a, "chord-end", { x = 0, y = -10 })
    check(#a.handles.arc == 0 and select(2, tabs.status(a)) == "chord-short", "the ends together: no arc, why")
    -- arc, Angles: centre, the start, the end's direction
    local g = kind("arc")
    tabs.switch(g, "angles", true)
    tabs.click(g, 1, { x = 0, y = 0 }); tabs.click(g, 2, { x = 0, y = -10 }); tabs.click(g, 3, { x = 5, y = 0 })
    check(near(tabs.values(g).sweep, 90, 0.01) and near(tabs.values(g).radius, 10), "angles: a quarter from north")
    -- rectangle, Corners: tilt turns about the middle, the size kept
    local r = kind("rectangle")
    tabs.switch(r, "corners", true)
    tabs.click(r, 1, { x = -10, y = -4 }); tabs.click(r, 2, { x = 10, y = 4 })
    tabs.set(r, "tilt", 30)
    local d = shapes.describe("rectangle", r.handles.rectangle)
    check(d and near(d.width, 20, 0.05) and near(d.height, 8, 0.05) and near(d.cx, 0, 0.01) and near(math.deg(d.rot), 30, 0.1), "tilt 30: the same size and centre")
    -- rectangle, Size: centre, then a corner
    local z = kind("rectangle")
    tabs.switch(z, "size", true)
    tabs.click(z, 1, { x = 0, y = 0 }); tabs.click(z, 2, { x = 10, y = -4 })
    check(tabs.values(z).width == 20 and tabs.values(z).height == 8 and z.handles.rectangle[2].y == -4, "size: 20 x 8, the corner where clicked")
    -- polygon: two clicks make a hexagon; an inradius typed sets the circumradius
    local p = kind("polygon")
    tabs.switch(p, "regular", true)
    tabs.click(p, 1, { x = 0, y = 0 }); tabs.click(p, 2, { x = 0, y = -10 })
    check(tabs.values(p).sides == 6 and near(tabs.values(p).rotation, -90, 0.1) and near(tabs.values(p).inradius, 10 * math.cos(math.pi / 6), 0.01), "a hexagon, first vertex north")
    tabs.set(p, "inradius", 10)
    check(near(tabs.values(p).circumradius, 10 / math.cos(math.pi / 6), 0.02), "the inradius sets the circumradius")
    -- spiral, Radii: three clicks, 3 turns; an outer radius inside: why
    local s = kind("spiral")
    tabs.switch(s, "radii", true)
    tabs.click(s, 1, { x = 0, y = 0 }); tabs.click(s, 2, { x = 2, y = 0 }); tabs.click(s, 3, { x = 30, y = 0 })
    check(#s.handles.spiral == 4 and tabs.values(s).turns == 3 and near(tabs.values(s)["outer-radius"], 30), "radii: 2 to 30, 3 turns")
    tabs.set(s, "outer-radius", 1)
    check(#s.handles.spiral == 0 and select(2, tabs.status(s)) == "outer-inside", "the outer radius inside the inner: why")
    -- spiral, Turns: the end click picks the turns
    local t = kind("spiral")
    tabs.switch(t, "turns", true)
    tabs.click(t, 1, { x = 0, y = 0 }); tabs.click(t, 2, { x = 4, y = 0 }); tabs.click(t, 3, { x = 8, y = 0 }); tabs.click(t, 4, { x = 0, y = 5 })
    check(#t.handles.spiral == 4 and near(tabs.values(t).turns, 0.25, 0.01), "turns: a quarter turn to the end")
    -- wave, Ends: the amplitude signed by the side
    local w = kind("wave")
    tabs.switch(w, "ends", true)
    tabs.click(w, 1, { x = 0, y = 0 }); tabs.click(w, 2, { x = 40, y = 0 }); tabs.click(w, 3, { x = 5, y = -4 })
    check(near(tabs.values(w).amplitude, -4, 0.01) and tabs.values(w)["half-waves"] == 4 and #w.handles.wave == 3, "amplitude -4 (left of the line), 4 half waves")
    tabs.set(w, "wave-end", { x = 0.5, y = 0 })
    check(select(2, tabs.status(w)) == "wave-short", "too short: why")
    -- wave, Heading: the second click is the heading and length
    local h = kind("wave")
    tabs.switch(h, "heading", true)
    tabs.click(h, 1, { x = 0, y = 0 }); tabs.click(h, 2, { x = 0, y = 20 })
    check(near(tabs.values(h).heading, 90) and near(tabs.values(h).length, 20) and tabs.next_step(h) == 3, "heading south, length 20, asks for the amplitude")
end

-- The curve: export, import, move, clear ------------------------------------------
do
    local c = kind("ellipse")
    tabs.switch(c, "foci", true)
    tabs.click(c, 1, { x = 3, y = 4 })
    local back = curve_lib.from_data(curve_lib.to_data(c))
    check(back and tabs.active(back) and tabs.active(back).name == "foci" and tabs.values(back)["focus-1"].x == 3 and tabs.next_step(back) == 2, "half-entered foci exported and imported")
    local bad = curve_lib.to_data(c)
    bad.definitions.ellipse.tab = "nope"
    check(tabs.active(curve_lib.from_data(bad)).name == "axes", "unknown tab: the kind's first")
    bad = curve_lib.to_data(c)
    bad.definitions.ellipse.values.foci["focus-1"] = "x"
    check(tabs.values(curve_lib.from_data(bad))["focus-1"] == nil, "a bad value dropped")
    local old = curve_lib.to_data(shape("ellipse", { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 0, y = 12 } }))
    old.definitions = nil
    local o = curve_lib.from_data(old)
    check(o and tabs.active(o).name == "axes" and #o.handles.ellipse == 3 and near(tabs.values(o)["semi-axis-a"], 20), "an older string: the first tab, from its handles")
    -- move: half entered, no centre: nothing moves; a whole shape moves its values
    curve_lib.move_to(c, { x = 100, y = 100 })
    check(tabs.values(c)["focus-1"].x == 3, "half-entered: move does nothing")
    tabs.click(c, 2, { x = 13, y = 4 }); tabs.click(c, 3, { x = 8, y = 10 })
    local before = tabs.values(c)["focus-1"].x
    curve_lib.move_to(c, { x = 108, y = 4 })
    check(near(tabs.values(c)["focus-1"].x, before + 100, 0.01) and near(c.handles.ellipse[1].x, 108, 0.01), "a whole shape: its values moved")
    -- clear empties the tab, the curve's options go through the tab
    curve_lib.clear(c)
    check(tabs.next_step(c) == 1 and #c.handles.ellipse == 0 and tabs.active(c).name == "foci", "cleared: the tab empty, still the tab")
    local a = kind("arc")
    tabs.switch(a, "chord", true)
    tabs.click(a, 1, { x = 0, y = -10 }); tabs.click(a, 2, { x = 10, y = 0 }); tabs.click(a, 3, { x = 7, y = -7 })
    curve_lib.set_option(a, "counterclockwise", true)
    check(tabs.values(a).bulge < 0, "set_option goes through the tab")
end

-- A shape from before the tabs; clear; the crest; imported hidden values bounded ----
do
    -- the kind's first tab, filled from its handles; cleared, it stays empty
    local c = shape("ellipse", { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 0, y = 12 } })
    check(tabs.active(c).name == "axes" and near(tabs.values(c)["semi-axis-b"], 12) and tabs.next_step(c) == nil, "an old shape: its first tab, from the handles")
    curve_lib.clear(c)
    check(tabs.next_step(c) == 1 and #c.handles.ellipse == 0, "cleared: empty, not filled again from the handles")
    -- the wave's crest: the amplitude, and the half waves from how far along it is
    local w = kind("wave")
    tabs.click(w, 1, { x = 0, y = 0 }); tabs.click(w, 2, { x = 40, y = 0 }); tabs.click(w, 3, { x = 10, y = 4 })
    check(near(tabs.values(w).amplitude, 4) and tabs.values(w)["half-waves"] == 2, "the crest a quarter of 20 along: 2 half waves")
    -- a crafted string: hidden values bounded, the handles finite
    local a = shape("ellipse", { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 0, y = 12 } })
    tabs.switch(a, "axes", true)
    local data = curve_lib.to_data(a)
    data.definitions.ellipse.values.axes.side = 1e306
    local back = curve_lib.from_data(data)
    local h = back and back.handles.ellipse[3]
    check(h and math.abs(h.y) < 1e7 and tabs.values(back).side == 1, "an imported side bounded to 1")
    local k = shape("circle", { { x = 0, y = 0 }, { x = 0, y = -10 } })
    tabs.switch(k, "radius", true)
    data = curve_lib.to_data(k)
    data.definitions.circle.values.radius.start = 1e300
    back = curve_lib.from_data(data)
    check(back and math.abs(tabs.values(back).start) <= 360, "an imported start angle bounded")
end

-- Every definition: a shape from its handles translated to it keeps the shape --------
do
    local start = {
        circle = { { x = 0, y = 0 }, { x = 0, y = -10 } },
        ellipse = { { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 0, y = 12 } },
        arc = { { x = 0, y = 0 }, { x = 0, y = -10 }, { x = 10, y = 0 } },
        rectangle = { { x = 0, y = 0 }, { x = 10, y = 4 }, { x = 10, y = 0 } },
        polygon = { { x = 0, y = 0 }, { x = 0, y = -10 }, { x = 8.66, y = -5 }, { x = 4.33, y = -7.5 } },
        spiral = { { x = 0, y = 0 }, { x = 4, y = 0 }, { x = 8, y = 0 }, { x = 0, y = 5 } },
        wave = { { x = 0, y = 0 }, { x = 40, y = 0 }, { x = 5, y = 4 } },
    }
    for k, list in pairs(definitions.DEFINITIONS) do
        for _, def in ipairs(list) do
            if def.steps then
                local c = shape(k, start[k])
                local before = helpers.deepcopy(c.handles[k])
                tabs.switch(c, def.name, true)
                check(tabs.next_step(c) == nil and same_shape(k, before, c.handles[k], opts(c), 0.05), k .. "/" .. def.name .. ": translated, the same shape")
                tabs.switch(c, list[1].name, true)
                check(same_shape(k, before, c.handles[k], opts(c), 0.05), k .. "/" .. def.name .. ": and back")
            end
        end
    end
end

-- Options: checked, kept only when not the default, in export strings
do
    local defs = definitions
    -- options: checked, kept only when not the default, in export strings
    check(select(1, defs.check_option("spiral", "spiral-type", "nonsense")) == false and select(2, defs.check_option("catmull_rom", "alpha", 0.5)) == nil
        and select(2, defs.check_option("catmull_rom", "alpha", 7)) == 1, "options checked, clamped, defaults not kept")
    local spline = curve_lib.new()
    for _, p in ipairs({ { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 11, y = 1 }, { x = 30, y = 20 } }) do curve_lib.append(spline, p) end
    local centripetal = curve_lib.samples(spline, 0.25)
    check(curve_lib.set_option(spline, "alpha", 0) and not curve_lib.set_option(spline, "alpha", "x"), "alpha set; a string refused")
    local uniform = curve_lib.samples(spline, 0.25)
    check(#uniform ~= #centripetal, "a uniform spline runs differently")
    local data = curve_lib.to_data(spline)
    check(data.options.catmull_rom.alpha == 0, "alpha in the export data")
    local back = curve_lib.from_data(data)
    check(back and curve_lib.options(back).alpha == 0, "and imported")
    data.options.catmull_rom.alpha = "x"
    check(curve_lib.options(curve_lib.from_data(data)).alpha == 0.5, "a bad value imported as the default")
    curve_lib.set_option(spline, "alpha", 0.5)
    check(spline.options == nil and curve_lib.to_data(spline).options == nil, "back to the default: nothing kept")
end

print(string.format("%d/%d tab checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
