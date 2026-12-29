-- Unit tests of connecting tracks (build/turns.lua, build/connections.lua) on track laid by
-- hand, without the game: the search for a turn's track, which turns each kind of meeting
-- gets, and on random track that every one is there, joined up, or marked.
-- Usage: lua5.4 tests/unit/connections.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local track_helpers = dofile(helpers.repo .. "/tests/unit/track_helpers.lua")
local existing_track = require("scripts.build.existing_track")
local graph = require("scripts.build.rail_graph")
local rails = require("scripts.build.rails")
local turns = require("scripts.build.turns")

local lay = track_helpers.lay

local cases, failures = 0, 0
local function check(label, got, want)
    cases = cases + 1
    if got ~= want then
        failures = failures + 1
        print(string.format("FAIL %s: got %s, want %s", label, tostring(got), tostring(want)))
    end
end

-- The search for one turn --------------------------------------------------------------

local function step_of(from, to) return (to - from + 8) % 16 - 8 end

--- The rail ends of a straight track facing `d`, from the one nearest to (x, y) up to 40
--- tiles on, or (before) back; each with how far it is.
local function leg(x, y, d, before)
    local ux, uy = rails.unit(d)
    -- (of two just as near, the one up and to the left)
    local at, far, out = rails.start({ x = x - 0.01, y = y - 0.01 }, ux, uy), 0, {}
    -- (a straight piece leads the same way whichever end it's looked at from)
    local _, entry = next(require("scripts.build.rail_data").ends[d])
    local straight
    for _, ext in ipairs(entry.extensions) do if ext.goal.direction == d then straight = ext.goal end end
    local sign, length = before and -1 or 1, math.sqrt(straight.x ^ 2 + straight.y ^ 2)
    while far <= 40 do
        out[#out + 1] = { x = at.x, y = at.y, direction = d, far = far }
        at, far = { x = at.x + sign * straight.x, y = at.y + sign * straight.y }, far + length
    end
    return out
end

--- The way pieces go: s straight on, l left, r right.
local function way(pieces)
    local out = {}
    for i, p in ipairs(pieces) do
        local step = step_of(p.from.direction, p.goal.direction)
        out[i] = step == 0 and "s" or step > 0 and "r" or "l"
    end
    return table.concat(out)
end

local function finish(search, budget)
    local longest = 0
    for _ = 1, 1e6 do
        local done, used = turns.step(search, budget or math.huge)
        longest = math.max(longest, used)
        if done then return search.found, search.tried, longest end
    end
    error("did not finish")
end

local MIDDLE = { x = 0, y = 0 }
local function new_search(d1, d2, p2) return turns.new(leg(0, 0, d1, true), leg(p2[1], p2[2], d2, false), MIDDLE) end

--- Whether pieces are one track from one rail end to another.
local function joined(found)
    local at = found.from
    for _, p in ipairs(found.pieces) do
        if p.from.x ~= at.x or p.from.y ~= at.y or p.from.direction ~= at.direction then return false end
        at = p.goal
    end
    return at.x == found.to.x and at.y == found.to.y and at.direction == found.to.direction
end

-- {name, way in, way out, second leg through, the way it goes, leaves at, joins at, most ends tried}
local TURNS = {
    { "90 right", 4, 8, { 0, 0 }, "rrrr", 14, 12, 400 },
    { "90 left", 4, 0, { 0, 0 }, "llll", 14, 14, 400 },
    { "45", 4, 6, { 0, 0 }, "rr", 6, 6, 100 },
    { "diagonals", 2, 6, { 0, 0 }, "rrsrr", 14, 14, 500 },
    { "135", 4, 10, { 0, 0 }, "rrrrrr", 32, 31, 3000 },
    { "T, 12 tiles short", 4, 8, { 12, 0 }, "rrrr", 2, 12, 300 },
    { "siding, 4 tiles beside", 4, 4, { 0, 4 }, "rsl", nil, nil, 400 },
}
for _, t in ipairs(TURNS) do
    local search = new_search(t[2], t[3], t[4])
    local found, tried = finish(search)
    check(t[1], found and way(found.pieces), t[5])
    if found then
        if t[6] then check(t[1] .. ": compact", string.format("%.0f %.0f", found.from.far, found.to.far), t[6] .. " " .. t[7]) end
        check(t[1] .. ": one track", joined(found), true)
        check(t[1] .. ": quick: " .. tried, tried <= t[8], true)
        local sliced, _, longest = finish(new_search(t[2], t[3], t[4]), 1)
        check(t[1] .. ": the same in slices", sliced and way(sliced.pieces) .. sliced.from.far .. sliced.to.far, way(found.pieces) .. found.from.far .. found.to.far)
        check(t[1] .. ": short steps", longest <= 11, true)
        -- another way without one of its pieces
        local gone = found.pieces[2]
        turns.ban(search, gone)
        local other, again = finish(search), false
        for _, p in ipairs(other and other.pieces or {}) do
            if p.name == gone.name and p.x == gone.x and p.y == gone.y and p.direction == gone.direction then again = true end
        end
        check(t[1] .. ": without a piece", other ~= nil and joined(other) and not again, true)
    end
end
-- Far from the map's middle, with the game's numbers (doubles: 53 bits), it's the same search.
do
    local far = { x = 900000.0, y = 900000.0 }
    local function moved(ends)
        for _, e in ipairs(ends) do e.x, e.y = e.x + far.x, e.y + far.y end
        return ends
    end
    local _, near = finish(new_search(4, 4, { 0, 12 }))
    local _, tried = finish(turns.new(moved(leg(0, 0, 4, true)), moved(leg(0, 12, 4, false)), far))
    check("far out: as many ends tried", tried, near)
end
check("157.5 is too sharp", new_search(4, 11, { 0, 0 }), nil)

-- Taking pieces out, and which ones are on the map -------------------------------------

do
    local g = graph.new()
    local new = lay(g, -40, 1, 4, "s60", 1)
    lay(g, 1, -40, 8, "s60")
    local id = graph.parts(new[21]) -- (crosses the other at (1, 1))
    local other = graph.crossings(g, id)[1]
    check("crosses", graph.crossings(g, other)[1], id)
    graph.remove(g, id)
    check("removed: crossed no more", #graph.crossings(g, other), 0)
    check("... and leads nowhere", #graph.after(g, new[20]), 0)
    check("... it's gone", g.pieces[id].gone and g.pieces[id].track == nil, true)
    check("... and can be laid again", select(2, pcall(lay, g, 0, 1, 4, "s", 1))[1] ~= new[21], true)
    check("... crossed as before the new one", #graph.crossings(g, other), 0)
    graph.forget_crossings(g)
    check("... till asked again", #graph.crossings(g, other), 1)
end
do
    -- (0,1) to (20,1) is on the map; planned are (10,1) to (30,1), before that's read
    local things = {}
    for x = 1, 19, 2 do things[#things + 1] = { "straight-rail", x, 1, 4 } end
    local g = graph.new(existing_track.new(track_helpers.surface(things), { valid = true }))
    local new = lay(g, 10, 1, 4, "s10", 1)
    graph.crossings(g, (graph.parts(new[1])))
    local function there(state) return g.pieces[(graph.parts(state))].there or false end
    check("planned where one is already", there(new[1]), true)
    check("only planned", there(new[8]), false)
    local before = graph.before(g, new[1])[1]
    check("read from the map", there(before), true)
    check("one that's there can't be taken out", pcall(graph.remove, g, (graph.parts(new[1]))), false)
end

print(string.format("%d/%d checks passed", cases - failures, cases))
os.exit(failures == 0 and 0 or 1)
