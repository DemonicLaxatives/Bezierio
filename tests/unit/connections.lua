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
local connections = require("scripts.build.connections")
local crossings = require("scripts.build.crossings")

local lay, signal = track_helpers.lay, track_helpers.signal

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

-- Turns where tracks cross ------------------------------------------------------------

--- Track through (about) a place, `n` straight pieces each way.
local function through(g, x, y, d, n, track, up)
    local at = leg(x, y, d, true)[1]
    local to = leg(at.x, at.y, d, false)[2]
    return (lay(g, at.x - n * (to.x - at.x), at.y - n * (to.y - at.y), d, "s" .. 2 * n, track, up))
end

--- A track to connect, from the states it was laid as.
local function connecting(g, states, opts)
    local track = { on = true, travel = 1, ids = {}, pieces = {} }
    for k, v in pairs(opts or {}) do track[k] = v end
    for k, state in ipairs(states) do
        local piece, from, goal = g.pieces[(graph.parts(state))], graph.turned(graph.joint(g, graph.back(state))), graph.joint(g, state)
        track.ids[k] = (graph.parts(state))
        track.pieces[k] = { name = piece.name, ground_name = piece.name, x = piece.x, y = piece.y, direction = piece.direction, from = from, goal = goal }
    end
    return track
end

local function yes() return true end
local function solve(g, tracks, fits, budget)
    local job, longest = connections.new(g, tracks), 0
    for _ = 1, 1e7 do
        local done, used = connections.step(job, budget or math.huge, fits or yes)
        longest = math.max(longest, used)
        if done then return job, longest end
    end
    error("did not finish")
end

local function place_key(e) return string.format("%g,%g/%d", e.x, e.y, e.direction % 8) end
--- Which of the tracks (name -> states) each turn leaves and joins, as text; or that it isn't one track.
local function joins(g, job, tracks)
    local at, out = {}, {}
    for name, states in pairs(tracks) do
        for _, state in ipairs(states) do
            at[place_key(graph.joint(g, state))] = name
            at[place_key(graph.joint(g, graph.back(state)))] = name
        end
    end
    for i, turn in ipairs(job.turns) do
        local first, last = turn.pieces[1], turn.pieces[#turn.pieces]
        local whole = joined({ pieces = turn.pieces, from = first.from, to = last.goal })
        out[i] = whole and string.format("%s>%s", at[place_key(first.from)], at[place_key(last.goal)]) or "broken"
    end
    table.sort(out)
    return table.concat(out, " ")
end
local function travels(job)
    local out = {}
    for i, turn in ipairs(job.turns) do out[i] = turn.travel end
    return table.concat(out)
end
--- The turns' pieces as text, in order.
local function text(job)
    local out = {}
    for i, turn in ipairs(job.turns) do
        for _, p in ipairs(turn.pieces) do out[#out + 1] = string.format("%d:%s@%g,%g/%d", i, p.name, p.x, p.y, p.direction) end
    end
    return table.concat(out, " ")
end

--- What stands after a build, as a new graph: all of it there, with the crossings' signals
--- (`tracks` and the turns signalled).
local function built(g, job, tracks)
    local ways, after = {}, graph.new()
    for i, t in ipairs(tracks) do ways[i] = { layer = 0, on = true, travel = t.travel, train = 42 } end
    for _, turn in ipairs(job.turns) do
        ways[#ways + 1] = { layer = 0, on = true, travel = turn.travel, train = 42 }
        for _, p in ipairs(turn.pieces) do
            local id = graph.add(g, p.ground_name, p.direction, p.x, p.y, turn.up) --[[@as integer]]
            local piece = g.pieces[id]
            if not piece.track then
                local e = piece.ends[1]
                piece.track, piece.forward = #ways, e.x == p.goal.x and e.y == p.goal.y and 1 or 2
            end
        end
    end
    graph.forget_crossings(g)
    local signals = crossings.new(g, ways)
    while not crossings.step(signals, math.huge, yes) do end
    for _, r in ipairs(signals.removals) do g.signals[graph.key(r.spot)] = nil end
    for _, s in ipairs(signals.signals) do
        g.signals[graph.key(s.spot)] = { x = s.spot.x, y = s.spot.y, direction = s.spot.direction, up = s.spot.up, chain = s.chain, wired = false }
    end
    for _, p in ipairs(g.pieces) do
        if not p.gone then after.pieces[graph.add(after, p.name, p.direction, p.x, p.y, p.up)].there = true end
    end
    for _, s in pairs(g.signals) do graph.add_signal(after, s) end
    return after
end

--- Two tracks that cross at (1, 1): a new one eastwards, one there facing `d`.
local function cross(d, old_one_way, up)
    local g = graph.new()
    local new = through(g, 1, 1, 4, 40, 1)
    local old = through(g, 1, 1, d or 8, 40, nil, up)
    if old_one_way then
        signal(g, old[3])
        signal(g, old[#old - 3])
    end
    return g, new, old
end

do
    local g, new, old = cross(8, true)
    local job = solve(g, { connecting(g, new) })
    check("one-way over one-way", joins(g, job, { new = new, old = old }), "new>old old>new")
    check("... one way each", travels(job), "11")
    check("... nothing left out", #job.unconnected, 0)

    g, new, old = cross(8)
    job = solve(g, { connecting(g, new) })
    check("one-way over two-way", joins(g, job, { new = new, old = old }), "new>old new>old old>new old>new")
    check("... one way each", travels(job), "1111")

    g, new, old = cross(8, true)
    job = solve(g, { connecting(g, new, { travel = 0 }) })
    check("two-way over one-way", joins(g, job, { new = new, old = old }), "new>old new>old old>new old>new")

    g, new, old = cross(8)
    job = solve(g, { connecting(g, new, { travel = 0 }) })
    check("two-way over two-way", joins(g, job, { new = new, old = old }), "new>old new>old new>old new>old")
    check("... used both ways", travels(job), "0000")

    g, new, old = cross(8, true)
    job = solve(g, { connecting(g, new, { travel = -1 }) })
    check("backwards", joins(g, job, { new = new, old = old }), "new>old old>new")
    local first = job.turns[1].pieces[1].from
    check("... leaves it going back", first.direction, 12)
end

for d = 5, 11 do
    local g, new, old = cross(d, true)
    local job = solve(g, { connecting(g, new) })
    check("across track facing " .. d, joins(g, job, { new = new, old = old }), d < 11 and "new>old old>new" or "")
    check("... marked", #job.unconnected, d < 11 and 0 or 1)
end

--- A double line eastwards and westwards, over one southwards and northwards, `gap` tiles apart.
local function double(gap)
    local g = graph.new()
    local tracks = { east = through(g, 1, 1 + gap, 4, 40, 1), west = through(g, 1, 1, 12, 40, 2) }
    tracks.south, tracks.north = through(g, 1, 1, 8, 40), through(g, 1 + gap, 1, 0, 40)
    for _, states in ipairs({ tracks.south, tracks.north }) do
        signal(g, states[3])
        signal(g, states[#states - 3])
    end
    return g, tracks, { connecting(g, tracks.east), connecting(g, tracks.west) }
end
do
    local g = graph.new()
    local tracks = { a = through(g, 1, 1, 4, 40, 1), b = through(g, 1, 7, 12, 40, 2), old = through(g, 1, 1, 8, 40) }
    signal(g, tracks.old[3])
    local job = solve(g, { connecting(g, tracks.a), connecting(g, tracks.b) })
    check("two over one", joins(g, job, tracks), "a>old b>old old>a old>b")
end
for _, gap in ipairs({ 4, 6, 8 }) do
    local g, tracks, new = double(gap)
    local job = solve(g, new)
    check("double over double, " .. gap, joins(g, job, tracks),
        "east>north east>south north>east north>west south>east south>west west>north west>south")
    check("... nothing left out", #job.unconnected, 0)
end

-- Nothing to connect
do
    local g, new = cross(8, false, true)
    local job = solve(g, { connecting(g, new) })
    check("under elevated track", #job.turns + #job.unconnected, 0)
    g, new = cross(8)
    job = solve(g, { connecting(g, new, { on = false }) })
    check("turned off", #job.turns + #job.unconnected, 0)
    g = graph.new()
    job = solve(g, { connecting(g, through(g, 1, 1, 4, 40, 1)), connecting(g, through(g, 1, 1, 8, 40, 2)) })
    check("new tracks with each other", #job.turns + #job.unconnected, 0)
end

-- Pieces that don't fit
do
    local g, new = cross(8, true)
    local job = solve(g, { connecting(g, new) }, function() return false end)
    check("nothing fits", #job.turns, 0)
    check("... marked once", #job.unconnected, 1)
    local mark = job.unconnected[1] or { x = 99, y = 99 }
    check("... where they cross", math.abs(mark.x - 1) <= 2 and math.abs(mark.y - 1) <= 2, true)

    local first
    local function no_first(piece)
        first = first or piece
        return not (piece.x == first.x and piece.y == first.y and piece.name == first.name and piece.direction == first.direction)
    end
    local old
    g, new, old = cross(8, true)
    job = solve(g, { connecting(g, new) }, no_first)
    check("one piece doesn't fit", joins(g, job, { new = new, old = old }), "new>old old>new")
    check("... it's gone round", text(job):find(string.format("%s@%g,%g/%d", first.name, first.x, first.y, first.direction), 1, true), nil)
end

-- A switch on the old track 10 tiles past the crossing: onto the track that goes straight on
do
    local g, new, old = cross(8, true)
    local branch = lay(g, 1, 12, 8, "rrrrs20")
    local job = solve(g, { connecting(g, new) })
    check("near a switch", joins(g, job, { new = new, branch = branch, old = old }), "new>old old>new")
end

-- Along a track that's there, on the same pieces
do
    local g = graph.new()
    local old = through(g, 1, 1, 4, 40)
    local new = lay(g, -20, 1, 4, "s20", 1)
    check("on the same pieces", graph.parts(new[1]) == graph.parts(old[32]) or #g.pieces == #old, true)
    local job = solve(g, { connecting(g, new) })
    check("along a track", #job.turns + #job.unconnected, 0)
end

-- A closed loop, crossed 6 tiles after its first piece
do
    local g = graph.new()
    -- (4 straights with 90 degree bends between, back to the middle of the first)
    local new, goal = lay(g, 0, 1, 4, "s10rrrrs20rrrrs20rrrrs20rrrrs10", 1)
    check("a loop", string.format("%g,%g/%d", goal.x, goal.y, goal.direction), "0,1/4")
    local old = lay(g, 7, -40, 8, "s35")
    signal(g, old[2])
    local job = solve(g, { connecting(g, new, { closed = true }) })
    check("a closed loop near its seam", joins(g, job, { new = new, old = old }), "new>old old>new")
end

-- A new line through a junction: only with its tracks, not with its turns
do
    local g, tracks, new = double(4)
    local after = built(g, solve(g, new), new)
    -- (its states are the ones laid there before: the pieces are the same)
    local again = { east = through(after, 1, 5, 4, 40), west = through(after, 1, 1, 12, 40), line = through(after, -9, 1, 8, 40, 1) }
    local job = solve(after, { connecting(after, again.line) })
    check("through a junction", joins(after, job, again), "east>line line>east line>west west>line")
    check("... all of it", #tracks.east, #again.east)
end

-- Built, and planned again: the same turns
for _, gap in ipairs({ 4, 6, 8 }) do
    local g, _, new = double(gap)
    local job = solve(g, new)
    local after = built(g, job, new)
    local count = #after.pieces
    local again = solve(after, { connecting(after, through(after, 1, 1 + gap, 4, 40, 1)), connecting(after, through(after, 1, 1, 12, 40, 2)) })
    check("built twice, " .. gap, text(again), text(job))
    check("... with nothing new", #after.pieces, count)
end

-- In small steps: the same, and none much longer than asked
do
    local g, _, new = double(6)
    local job = solve(g, new)
    g, _, new = double(6)
    local sliced, longest = solve(g, new, nil, 1)
    check("in small steps", text(sliced), text(job))
    check("... short ones: " .. longest, longest <= 1000, true)
end

-- Whole plans -------------------------------------------------------------------------

do
    local points = { { x = -80, y = 1 }, { x = 80, y = 1 } }
    local function plan_with(fields, things, budget)
        return helpers.plan(points, { [0] = track_helpers.layer(fields) }, budget, nil, nil, things and track_helpers.surface(things))
    end
    local function count(plan, name)
        local n = 0
        for _, e in ipairs(plan.entities) do if e.name == name then n = n + 1 end end
        return n
    end
    local function same(a, b) return helpers.canonical(a) == helpers.canonical(b) end

    local old = track_helpers.line(1)
    local off, on = plan_with({ connect_track = false }, old), plan_with({}, old)
    check("two turns of four pieces", count(on, "curved-rail-a") + count(on, "curved-rail-b"), 8)
    check("... none turned off", count(off, "curved-rail-a") + count(off, "curved-rail-b"), 0)
    check("... counted", on.counts[0] - off.counts[0], 8)
    check("... all signalled", on.unsignalled, 0)
    local others, near, chains = 0, 0, 0
    for _, e in ipairs(on.entities) do
        if e.layer ~= 0 then others = others + 1 end
        if math.abs(e.position.x) < 13 and math.abs(e.position.y) < 13 then -- (at 13.5: the exits)
            near = near + (e.name == "rail-signal" and 1 or 0)
            chains = chains + (e.name == "rail-chain-signal" and 1 or 0)
        end
    end
    check("... of the same layer", others, 0)
    check("... only chain signals inside", near .. " " .. (chains > 2 and "some" or chains), "0 some")
    check("without Signal crossings", count(plan_with({ signal_crossings = false }, old), "curved-rail-a"), 4)
    check("in slices", same(plan_with({}, old, 1), on) and same(plan_with({}, old, 50), on), true)

    -- (no track: as if it was off)
    check("without a surface", same(plan_with({}), plan_with({ connect_track = false })), true)
    local far = track_helpers.line(301)
    check("track far away", same(plan_with({}, far), plan_with({ connect_track = false }, far)), true)
    check("... without Signal crossings", same(plan_with({ signal_crossings = false }, far), plan_with({ signal_crossings = false, connect_track = false }, far)), true)

    -- (turns share their first pieces, and each is built once)
    local two = track_helpers.line(1, true)
    local seen, twice = {}, 0
    for _, e in ipairs(plan_with({}, two).entities) do
        local key = string.format("%s@%g,%g/%d", e.name, e.position.x, e.position.y, (e.direction or 0) % (e.name == "straight-rail" and 8 or 16))
        if seen[key] then twice = twice + 1 end
        seen[key] = true
    end
    check("each piece once", twice, 0)
end

print(string.format("%d/%d checks passed", cases - failures, cases))
os.exit(failures == 0 and 0 or 1)
