-- Unit tests of finding a ramp between tracks on different levels (build/ramps.lua), without
-- the game: which ramp and curves two or more straight tracks get.
-- Usage: lua5.4 tests/unit/ramps.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local rails = require("scripts.build.rails")
local data = require("scripts.build.rail_data")
local ramps = require("scripts.build.ramps")

local cases, failures = 0, 0
local function check(label, got, want)
    cases = cases + 1
    if got ~= want then
        failures = failures + 1
        print(string.format("FAIL %s: got %s, want %s", label, tostring(got), tostring(want)))
    end
end

local function straight(d)
    for _, ext in ipairs(rails.extensions(d)) do if ext.goal.direction == d then return ext end end
end

--- The rail ends of a straight track through (about) a place, facing `d`, up to 60 tiles
--- before it or after it.
local function leg(x, y, d, before, up)
    local ux, uy = rails.unit(d)
    local at, far, out = rails.start({ x = x - 0.01, y = y - 0.01 }, ux, uy), 0, {}
    local goal, sign = straight(d).goal, before and -1 or 1
    while far <= 60 do
        out[#out + 1] = { x = at.x, y = at.y, direction = d, far = far, up = up or nil }
        at, far = { x = at.x + sign * goal.x, y = at.y + sign * goal.y }, far + math.sqrt(goal.x ^ 2 + goal.y ^ 2)
    end
    return out
end

local function tile(x, y) return math.floor(x) .. "," .. math.floor(y) end
--- The tiles under tracks: {x, y, direction}.
local function under(tracks)
    local out = {}
    for _, t in ipairs(tracks) do
        local at, ext = leg(t[1], t[2], t[3], true)[1], straight(t[3])
        for i = -60, 60 do
            for _, c in ipairs(rails.cells(ext.name, ext.direction)) do
                out[tile(at.x + i * ext.goal.x + ext.x + c[1], at.y + i * ext.goal.y + ext.y + c[2])] = true
            end
        end
    end
    return out
end

--- What asks for a ramp off the tracks, and takes the curves that `takes` does.
local function off(tracks, takes)
    local tiles, asked = under(tracks), { n = 0 }
    return function(ramp, curves)
        asked.n = asked.n + 1
        for _, c in ipairs(rails.cells(ramp.name, ramp.direction)) do
            if tiles[tile(ramp.x + c[1], ramp.y + c[2])] then return {}, 1 end
        end
        local out = {}
        for i, curve in ipairs(curves) do out[i] = not takes or takes(curve) end
        return out, 1
    end, asked
end

local function run(group, ask, budget)
    local search, over = ramps.new(group), 0
    for _ = 1, 1e6 do
        local done, used = ramps.step(search, budget or math.huge, ask)
        over = math.max(over, used - (budget or math.huge))
        if done then return search.found, over end
    end
    error("did not finish")
end

--- Tracks {x, y, direction} that trains come from and go to, as a group.
local function group(sources, sinks, down, long, want)
    local g = { down = down, long = long, want = want, sources = {}, sinks = {} }
    for i, t in ipairs(sources) do g.sources[i] = leg(t[1], t[2], t[3], true, down) end
    for i, t in ipairs(sinks) do g.sinks[i] = leg(t[1], t[2], t[3], false, not down) end
    return g
end

local function step_of(from, to) return (to - from + 8) % 16 - 8 end
--- The way pieces go: s straight on, l left, r right.
local function way(pieces, backwards)
    local out = {}
    for i, p in ipairs(pieces) do
        local step = step_of(p.from.direction, p.goal.direction) * (backwards and -1 or 1)
        out[i] = step == 0 and "s" or step > 0 and "r" or "l"
    end
    return table.concat(out)
end

--- What's wrong with a ramp and its curves: they join up, on the right levels.
local function faults(g, found)
    local out = {}
    local function same(a, b, what) if a.x ~= b.x or a.y ~= b.y or a.direction ~= b.direction then out[#out + 1] = what end end
    if found.ramp.name ~= "rail-ramp" or found.ramp.up ~= nil then out[#out + 1] = "ramp" end
    local kind = data.ramps[g.down and "down" or "up"][found.ramp.from.direction]
    if found.ramp.direction ~= kind.direction then out[#out + 1] = "ramp's direction" end
    same({ x = found.ramp.from.x + kind.goal.x, y = found.ramp.from.y + kind.goal.y, direction = kind.goal.direction }, found.ramp.goal, "ramp's ends")
    for _, curve in ipairs(found.curves) do
        local at = curve.source and curve.leg or found.ramp.goal
        local up = (curve.source ~= nil) == g.down
        for _, p in ipairs(curve.pieces) do
            same(at, p.from, "gap")
            local fits = false
            for _, ext in ipairs(rails.extensions(p.from.direction)) do
                fits = fits or ext.name == p.ground_name and ext.direction == p.direction and p.from.x + ext.x == p.x and p.from.y + ext.y == p.y
                    and p.from.x + ext.goal.x == p.goal.x and p.from.y + ext.goal.y == p.goal.y
            end
            -- (backwards: a piece may be listed by its other direction, the same half a turn round)
            for _, ext in ipairs(fits and {} or rails.extensions((p.goal.direction + 8) % 16)) do
                fits = fits or ext.name == p.ground_name and ext.direction == p.direction and p.goal.x + ext.x == p.x and p.goal.y + ext.y == p.y
                    and p.goal.x + ext.goal.x == p.from.x and p.goal.y + ext.goal.y == p.from.y
            end
            if not fits then out[#out + 1] = "not a piece" end
            if p.up ~= up or p.name ~= (up and "elevated-" or "") .. p.ground_name then out[#out + 1] = "level" end
            at = p.goal
        end
        same(at, curve.source and found.ramp.from or curve.leg, "end")
        if not curve.pieces[1] then out[#out + 1] = "no curve" end
    end
    return table.concat(out, ", ")
end

-- One track over another ----------------------------------------------------------------

-- {from heading, to heading, cost, moves before the ramp, its heading, moves after as walked back from the end}
-- (no moves: others are just as short)
local ONE = {
    { 4, 5, 85 }, { 4, 6, 85, "lsr", 4, "ll" }, { 4, 7, 94, "lsr", 4, "lll" }, { 4, 8, 107 },
    { 4, 9, 124 }, { 4, 10, 145, "lllrrr", 4, "llllll" }, { 4, 0, 109 },
    { 6, 8, 83, "rr", 8, "lsr" }, { 6, 10, 89 }, { 6, 0, 145, "llllll", 0, "rrrlll" },
    { 5, 8, 94, "rrr", 8, "lsr" }, { 5, 1, 91, "lllll", 0, "ssl" }, { 6, 5 }, { 4, 11 },
}
for _, t in ipairs(ONE) do
    local label, tracks = t[1] .. " to " .. t[2], { { 0, 0, t[1] }, { 0, 0, t[2] } }
    for _, down in ipairs({ true, false }) do
        local g = group({ tracks[1] }, { tracks[2] }, down, ramps.EACH, step_of(t[1], t[2]))
        local found = run(g, (off(tracks)))
        local name = label .. (down and " down" or " up")
        check(name .. ": cost", found and math.floor(found.cost + 0.5), t[3])
        if found then
            check(name .. ": joined", faults(g, found), "")
            if t[4] then
                local from, to = found.curves[1], found.curves[2]
                check(name .. ": the way", way(from.pieces) .. " " .. found.ramp.from.direction .. " " .. way(to.pieces, true), t[4] .. " " .. t[5] .. " " .. t[6])
            end
        end
    end
end

-- A track that bends: how much there is to turn depends on where it's left
do
    local g = group({ { 0, 0, 4 } }, { { 0, 0, 8 } }, true, ramps.EACH, 4)
    local first = g.sources[1][1]
    local at, bent, far = { x = first.x, y = first.y, direction = 12 }, {}, 0
    for _, move in ipairs({ 1, 1, 0, 0, 0, 0, 0, 0 }) do
        for _, ext in ipairs(rails.extensions(at.direction)) do
            if ext.goal.direction == (at.direction + move) % 16 then
                far = far + math.sqrt(ext.goal.x ^ 2 + ext.goal.y ^ 2)
                at = { x = at.x + ext.goal.x, y = at.y + ext.goal.y, direction = ext.goal.direction }
                bent[#bent + 1] = { x = at.x, y = at.y, direction = (at.direction + 8) % 16, far = far, up = true }
                break
            end
        end
    end
    table.insert(bent, 1, first)
    g.sources[1] = bent
    -- (only from past the bend)
    local function past(...)
        local fit, used = off({ { 0, 0, 8 } })(...)
        local curves = select(2, ...)
        if curves[1].leg.direction ~= 6 then return {}, used end
        return fit, used
    end
    local found = run(g, past)
    check("from past a bend", found and faults(g, found), "")
    -- (4 steps less the 2 of the bend)
    g.sources[1] = { table.unpack(bent, 3) }
    g.want = 2
    local alone = run(g, past)
    check("... as without it", found and alone and found.cost, alone and alone.cost)
end

-- A double line over a double line, sharing it ------------------------------------------

do
    local from, to = { { 0, 1, 12 }, { 0, 5, 4 } }, { { 1, 0, 8 }, { 5, 0, 0 } }
    local all = { from[1], from[2], to[1], to[2] }
    local g = group(from, to, true, ramps.SHARED)
    local found = run(g, (off(all)))
    check("shared: every track", found and #found.curves, 4)
    check("shared: joined", found and faults(g, found), "")
    local some = run(g, (off(all, function(curve) return curve.sink ~= 2 end)))
    local lanes = {}
    for i, curve in ipairs(some and some.curves or {}) do lanes[i] = curve.source and "from" .. curve.source or "to" .. curve.sink end
    check("shared: without one", table.concat(lanes, " "), "from1 from2 to1")

    local ask, asked = off(all)
    check("no room at all", run(g, function(...) ask(...) return {}, 1 end), nil)
    check("... given up at some point", asked.n > 1 and asked.n <= ramps.ASK, true)

    local sliced, over = run(g, (off(all)), 1)
    check("in slices: the same", helpers.canonical_table(sliced), helpers.canonical_table(found))
    check("... short ones: " .. over, over <= 200, true)

    -- (its places are the same whatever else is built: they're kept for the next time)
    local first = ramps.new(g)
    local _, work = ramps.step(first, math.huge, (off(all)))
    local second = ramps.new(g, first.places)
    local _, less = ramps.step(second, math.huge, (off(all)))
    check("with the places known: the same", helpers.canonical_table(second.found), helpers.canonical_table(found))
    check("... for little work", less < work / 50, true)
    check("... that are few", #first.places <= ramps.ASK * 5, true)
end

-- The shapes ----------------------------------------------------------------------------

for d = 0, 11 do
    local one, other, same, last = ramps.shapes(d), ramps.shapes(d + 4), true, 0
    for i, s in ipairs(one) do
        local t = other[i]
        same = same and t and t.x == -s.y and t.y == s.x and t.d == (s.d + 4) % 16 and t.net == s.net and t.moves == s.moves and s.cost >= last
        last = s.cost
    end
    check("shapes from " .. d .. ": a quarter turn on", same and #one == #other and #one > 100, true)
end

print(string.format("%d/%d cases passed", cases - failures, cases))
os.exit(failures == 0 and 0 or 1)
