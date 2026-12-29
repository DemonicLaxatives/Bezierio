-- Unit tests of connecting tracks (build/turns.lua, build/connections.lua) on track laid by
-- hand, without the game: the search for a turn's track, which turns each kind of meeting
-- gets, and on random track that every one is there, joined up, or marked.
-- Usage: lua5.4 tests/unit/connections.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local track_helpers = dofile(helpers.repo .. "/tests/unit/track_helpers.lua")
local existing_track = require("scripts.build.existing_track")
local graph = require("scripts.build.rail_graph")
local rails = require("scripts.build.rails")
local data = require("scripts.build.rail_data")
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

-- The same piece up on elevated track, and a planned piece's ends
do
    local ground = graph.piece("curved-rail-a", 2, 10, 20) --[[@as GraphPiece]]
    local up = graph.flipped(ground) --[[@as GraphPiece]]
    check("on the other level", up.up and up.ends[1].up and up.ends[2].up and up.x == 10 and up.shape == ground.shape, true)
    check("... and back", helpers.canonical_table(graph.flipped(up)), helpers.canonical_table(ground))
    check("... a ramp has none", graph.flipped(graph.piece("rail-ramp", 4, 8, 1) --[[@as GraphPiece]]), nil)
    for _, way in ipairs({ "up", "down" }) do
        local kind = data.ramps[way][4]
        local from, goal = graph.ends_of({ name = "rail-ramp", ground_name = "rail-ramp", x = kind.x, y = 1, direction = kind.direction,
            from = { x = 0, y = 1, direction = 4 }, goal = { x = 16, y = 1, direction = 4 } })
        check("a ramp " .. way, tostring(from.up or false) .. " " .. tostring(goal.up or false), way == "up" and "false true" or "true false")
    end
end

-- Which way long track runs: worked out bit by bit as the map is read, it's followed once
do
    local directions = require("scripts.build.travel")
    local things = {}
    for x = 1, 2399, 2 do things[#things + 1] = { "straight-rail", x, 1, 4 } end
    local function map() return graph.new(existing_track.new(track_helpers.surface(things), { valid = true })) end
    local g, read = map(), map()
    for x = 201, 2201, 32 do graph.load(read, x, 1) end
    local state = graph.onward(g, { x = 1200, y = 1, direction = 4 })[1]
    local function work(t)
        local before, longest, known = g.work, 0, false
        while not known do
            local at = g.work
            known = directions.known(t, state)
            longest = math.max(longest, g.work - at)
        end
        return g.work - before, longest
    end
    local bits, longest = work(directions.new(g, {}))
    local whole, longest_read = work(directions.new(g, {}))
    check("long track: a bit at a time", longest < 1500, true)
    check("... read before too", longest_read < 1500, true)
    check("... and followed once", bits - read.work < 1.5 * whole, true)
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
        track.pieces[k] = { name = piece.name, ground_name = piece.name, x = piece.x, y = piece.y, direction = piece.direction, up = piece.up, from = from, goal = goal }
    end
    return track
end

local function yes() return true end
local function solve(g, tracks, fits, budget, stand)
    local job, longest = connections.new(g, tracks), 0
    for _ = 1, 1e7 do
        local done, used = connections.step(job, budget or math.huge, fits or yes, stand)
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

--- The same whatever order the turns are in.
local function pieces_of(job)
    local out = {}
    for _, turn in ipairs(job.turns) do
        for _, p in ipairs(turn.pieces) do out[#out + 1] = string.format("%s@%g,%g/%d", p.name, p.x, p.y, p.direction) end
    end
    table.sort(out)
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
            local id = graph.add(g, p.ground_name, p.direction, p.x, p.y, p.up) --[[@as integer]]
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

-- Up on elevated track
do
    local g = graph.new()
    local new, old = through(g, 1, 1, 4, 40, 1, true), through(g, 1, 1, 8, 40, nil, true)
    signal(g, old[3])
    signal(g, old[#old - 3])
    local job = solve(g, { connecting(g, new) })
    check("elevated over elevated", joins(g, job, { new = new, old = old }), "new>old old>new")
    local up = 0
    for _, turn in ipairs(job.turns) do
        for _, p in ipairs(turn.pieces) do up = up + (p.up and p.name == "elevated-" .. p.ground_name and 0 or 1) end
    end
    check("... all of it up there", up, 0)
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

-- A big pole anywhere by the crossing: both turns go round it
do
    local lost, long = {}, 0
    for x = -16, 16, 2 do
        for y = -16, 16, 2 do
            local function off_pole(piece)
                for _, c in ipairs(data.cells[piece.name .. "/" .. piece.direction]) do
                    local tx, ty = math.floor(piece.x + c[1]), math.floor(piece.y + c[2])
                    if tx >= x and tx <= x + 1 and ty >= y and ty <= y + 1 then return false end
                end
                return true
            end
            local g, new, old = cross(8, true)
            local job, longest = solve(g, { connecting(g, new) }, off_pole, 1000)
            long = math.max(long, longest)
            if joins(g, job, { new = new, old = old }) ~= "new>old old>new" then lost[#lost + 1] = x .. "," .. y end
        end
    end
    check("poles that cost a turn", table.concat(lost, " "), "")
    check("... in short steps: " .. long, long <= 1500, true)
end

-- The signal that says which way the old track runs is far away
do
    for _, back in ipairs({ false, true }) do
        local g = graph.new()
        local new, old = through(g, 1, 1, 4, 40, 1), through(g, 1, 1, 8, 400)
        signal(g, old[back and #old - 60 or 60])
        local job = solve(g, { connecting(g, new) })
        check("a signal 680 tiles " .. (back and "on" or "back"), joins(g, job, { new = new, old = old }), "new>old old>new")
    end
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

-- Between levels, over ramps -----------------------------------------------------------

--- What's wrong with the turns between levels: each changes level once, over a ramp, and
--- the ramps keep off all other track.
local function ramp_faults(g, job)
    local under, out = {}, {}
    local function put(name, piece, what)
        for _, c in ipairs(data.cells[name .. "/" .. piece.direction]) do
            local key = math.floor(piece.x + c[1]) .. "," .. math.floor(piece.y + c[2])
            under[key] = under[key] or {}
            table.insert(under[key], what)
        end
    end
    for _, p in ipairs(g.pieces) do if not p.gone then put(p.name, p, { id = p }) end end
    for i, turn in ipairs(job.turns) do
        local ramp
        for k, p in ipairs(turn.pieces) do
            put(p.ground_name, p, { turn = i, k = k })
            if p.ground_name == "rail-ramp" then
                if ramp then out[#out + 1] = "two ramps" end
                ramp = k
            end
        end
        if ramp then
            for k, p in ipairs(turn.pieces) do
                if k ~= ramp and p.up == nil then out[#out + 1] = "no level" end
                if k ~= ramp and p.up ~= turn.pieces[k < ramp and 1 or #turn.pieces].up then out[#out + 1] = "level" end
            end
            if turn.pieces[1].up == turn.pieces[#turn.pieces].up or ramp == 1 or ramp == #turn.pieces then out[#out + 1] = "no change of level" end
        end
    end
    --- Which piece of a turn this ramp is.
    local function has(turn, ramp)
        for k, p in ipairs(turn.pieces) do if p.ground_name == "rail-ramp" and p.x == ramp.x and p.y == ramp.y then return k end end
        return nil
    end
    for i, turn in ipairs(job.turns) do
        for _, p in ipairs(turn.pieces) do
            for _, c in ipairs(p.ground_name == "rail-ramp" and data.cells["rail-ramp/" .. p.direction] or {}) do
                for _, what in ipairs(under[math.floor(p.x + c[1]) .. "," .. math.floor(p.y + c[2])]) do
                    if what.id and not (what.id.name == "rail-ramp" and what.id.x == p.x and what.id.y == p.y) or what.turn and math.abs(what.k - (has(job.turns[what.turn], p) or -9)) > 1 then
                        out[#out + 1] = string.format("turn %d's ramp by %s", i, what.id and "a track" or "turn " .. what.turn)
                        break
                    end
                end
            end
        end
    end
    return table.concat(out, ", ")
end
--- What's wrong with what carries the turns between levels: every piece up there is within
--- reach of one of its supports or a ramp's top, and the supports stand on nothing else.
local function support_faults(g, job)
    local taken, out = {}, {}
    local function cells_of(name, piece) return data.cells[name .. "/" .. piece.direction] end
    local function key(x, y) return math.floor(x) .. "," .. math.floor(y) end
    for _, p in ipairs(g.pieces) do
        for _, c in ipairs(not p.gone and not p.up and cells_of(p.name, p) or {}) do taken[key(p.x + c[1], p.y + c[2])] = "track" end
    end
    for _, turn in ipairs(job.turns) do
        for _, p in ipairs(turn.pieces) do
            for _, c in ipairs(not p.up and cells_of(p.ground_name, p) or {}) do taken[key(p.x + c[1], p.y + c[2])] = "a turn" end
        end
    end
    local function far(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
    for t, supports in pairs(job.supports) do
        for _, at in ipairs(supports) do
            for _, c in ipairs(rails.support_cells(at.direction)) do
                local tile = key(at.x + c[1], at.y + c[2])
                if taken[tile] then
                    out[#out + 1] = string.format("track %d's support at %g,%g on %s", t, at.x, at.y, taken[tile])
                    break
                end
                taken[tile] = at.x .. " " .. at.y
            end
        end
    end
    for i, turn in ipairs(job.turns) do
        -- (its own, and those of the track it goes off from, on this side of where it does)
        local supports, first, last = { table.unpack(turn.supports or {}) }, turn.pieces[1].from, turn.pieces[#turn.pieces].goal
        local off, sign = turn.pieces[1].up and first or last, turn.pieces[1].up and 1 or -1
        local ux, uy = rails.unit(off.direction)
        -- (new tracks may run on the same rails there: either's support carries them)
        local own = {}
        for _, id in ipairs(job.tracks[turn.track].ids) do for _, e in ipairs(g.pieces[id].ends) do own[place_key(e)] = true end end
        for t, all in pairs(job.supports) do
            for _, at in ipairs(all) do
                if (t == turn.track or own[place_key(at)]) and ((at.x - off.x) * ux + (at.y - off.y) * uy) * sign <= 0 then supports[#supports + 1] = at end
            end
        end
        for _, at in ipairs(turn.supports or {}) do
            for _, c in ipairs(rails.support_cells(at.direction)) do
                local tile = key(at.x + c[1], at.y + c[2])
                if taken[tile] and taken[tile] ~= at.x .. " " .. at.y then
                    out[#out + 1] = string.format("turn %d's support at %g,%g on %s", i, at.x, at.y, taken[tile])
                    break
                end
                taken[tile] = at.x .. " " .. at.y
            end
        end
        for _, p in ipairs(turn.pieces) do
            local held = not p.up
            for _, at in ipairs(supports) do held = held or far(at, p.from) <= 10 and far(at, p.goal) <= 10 end
            for _, ramp in ipairs(turn.pieces) do
                if ramp.ground_name == "rail-ramp" then
                    local from, goal = graph.ends_of(ramp)
                    local top = from.up and from or goal
                    held = held or far(top, p.from) <= 8 and far(top, p.goal) <= 8
                end
            end
            if not held then out[#out + 1] = string.format("turn %d: nothing carries %g,%g", i, p.x, p.y) end
        end
    end
    return table.concat(out, ", ")
end
local function ramp_count(job)
    local n, seen = 0, {}
    for _, turn in ipairs(job.turns) do
        for _, p in ipairs(turn.pieces) do
            local key = p.x .. "," .. p.y
            if p.ground_name == "rail-ramp" and not seen[key] then n, seen[key] = n + 1, true end
        end
    end
    return n
end
--- A new elevated track facing `d` (`up` false: on the ground), over an old one facing
--- `old_d` on the other level.
local function over(d, old_d, old_one_way, up)
    local g = graph.new()
    local new = through(g, 1, 1, d, 60, 1, up ~= false)
    local old = through(g, 1, 1, old_d, 60, nil, up == false)
    if old_one_way then
        signal(g, old[3])
        signal(g, old[#old - 3])
    end
    return g, new, old
end
local EACH = { on = false, levels = "each" }
local function each(opts)
    local out = { on = false, levels = "each" }
    for k, v in pairs(opts or {}) do out[k] = v end
    return out
end

for _, up in ipairs({ true, false }) do
    local what = up and "elevated over ground: " or "ground under elevated: "
    local g, new, old = over(4, 8, true, up)
    local job = solve(g, { connecting(g, new, EACH) })
    check(what .. "one-way, one-way", joins(g, job, { new = new, old = old }) .. " " .. #job.unconnected, "new>old old>new 0")
    check("... a ramp each", ramp_count(job), 2)
    check("... that fit", ramp_faults(g, job), "")
    check("... carried", support_faults(g, job), "")
    local whole = text(job)
    g, new, old = over(4, 8, true, up)
    local sliced, longest = solve(g, { connecting(g, new, EACH) }, nil, 1)
    check("... in small steps", text(sliced), whole)
    check("... short ones: " .. longest, longest <= 1000, true)

    g, new, old = over(4, 8, false, up)
    job = solve(g, { connecting(g, new, EACH) })
    check(what .. "one-way, two-way", joins(g, job, { new = new, old = old }) .. " " .. travels(job), "new>old new>old old>new old>new 1111")
    check("... ramps that fit", ramp_faults(g, job), "")
    g, new, old = over(4, 8, false, up)
    job = solve(g, { connecting(g, new, each({ travel = 0 })) })
    check(what .. "two-way, two-way", joins(g, job, { new = new, old = old }) .. " " .. travels(job), "new>old new>old new>old new>old 0000")

    g, new, old = over(4, 8, true, up)
    job = solve(g, { connecting(g, new, EACH) }, function() return false end)
    check(what .. "nothing fits", #job.turns .. " " .. #job.unconnected, "0 1")
    g, new, old = over(4, 8, true, up)
    job = solve(g, { connecting(g, new) })
    check(what .. "turned off", #job.turns + #job.unconnected, 0)
end
do
    local g, new = cross(8, true)
    local job = solve(g, { connecting(g, new, EACH) })
    check("only between levels, on the same one", #job.turns + #job.unconnected, 0)
end

for d = 5, 11 do
    local g, new, old = over(4, d, true)
    local job = solve(g, { connecting(g, new, EACH) })
    check("over track facing " .. d, joins(g, job, { new = new, old = old }), d < 11 and "new>old old>new" or "")
    check("... marked", #job.unconnected, d < 11 and 0 or 1)
    check("... ramps", ramp_faults(g, job) .. support_faults(g, job), "")
end
-- Supports: where they don't fit there's no turn, and ones that stand already are used
do
    local g, new, old = over(4, 8, true)
    local job = solve(g, { connecting(g, new, EACH) }, nil, nil, function() return false end)
    check("no room for supports", #job.turns .. " " .. #job.unconnected, "0 1")
    -- (existing track up there, with supports every 20 tiles)
    local function count(job)
        local n = 0
        for _, turn in ipairs(job.turns) do n = n + #turn.supports end
        return n
    end
    local function every_4(at) return at.x == 1 and at.y % 4 == 0 and "there" or true end
    g, new, old = over(4, 8, true, false)
    local alone = count(solve(g, { connecting(g, new, EACH) }))
    g, new, old = over(4, 8, true, false)
    job = solve(g, { connecting(g, new, EACH) }, nil, nil, every_4)
    check("carried by the track they leave", joins(g, job, { new = new, old = old }) .. " " .. tostring(count(job) < alone), "new>old old>new true")
end
-- (one of another new track in the same place, facing another way, carries nothing of this one)
for _, d in ipairs({ 9, 15 }) do
    local g = graph.new()
    local new = through(g, 1, 1, 4, 60, 2, true)
    through(g, 1, 1, 8, 60)
    local other = through(g, -12, 1, d, 60, 1, true)
    local job = solve(g, { connecting(g, other, { on = false }), connecting(g, new, EACH) })
    check("carried by its own supports only, " .. d, #job.turns .. " " .. support_faults(g, job), "4 ")
end
do
    local g, new = over(6, 5, true)
    local job = solve(g, { connecting(g, new, EACH) })
    check("two slanted tracks", #job.turns .. " " .. #job.unconnected, "0 1")
end

--- A double line facing `d` and back, over one southwards and northwards, `gap` apart, on
--- the other level; their middle at (1, 1).
local function double_over(d, gap)
    local g = graph.new()
    local x, y = rails.unit(d)
    -- (as far apart across it as `gap`, at least)
    local tracks = {
        on = through(g, 1 - y * gap / 2, 1 + x * gap / 2, d, 60, 1, true), back = through(g, 1 + y * gap / 2, 1 - x * gap / 2, (d + 8) % 16, 60, 2, true),
        south = through(g, 1 - gap / 2, 1, 8, 60), north = through(g, 1 + gap / 2, 1, 0, 60),
    }
    for _, states in ipairs({ tracks.south, tracks.north }) do
        signal(g, states[3])
        signal(g, states[#states - 3])
    end
    return g, tracks, function(levels) return { connecting(g, tracks.on, { on = false, levels = levels }), connecting(g, tracks.back, { on = false, levels = levels }) } end
end
local ALL = "back>north back>south north>back north>on on>north on>south south>back south>on"
for _, d in ipairs({ 4, 6 }) do
    for _, gap in ipairs({ 4, 6, 8 }) do
        local label = string.format("double over double facing %d, %d apart", d, gap)
        local g, tracks, new = double_over(d, gap)
        new = new("each")
        local job = solve(g, new)
        check(label, joins(g, job, tracks) .. " " .. #job.unconnected, ALL .. " 0")
        check("... ramps", ramp_count(job) .. ramp_faults(g, job), "8")
        check("... carried", support_faults(g, job), "")
        local after = built(g, job, new)
        for _, track in ipairs(new) do
            for k, p in ipairs(track.pieces) do
                local id = graph.add(after, p.ground_name, p.direction, p.x, p.y, p.up) --[[@as integer]]
                local piece = after.pieces[id]
                track.ids[k], piece.track = id, track == new[1] and 1 or 2
                piece.forward = piece.ends[1].x == p.goal.x and piece.ends[1].y == p.goal.y and piece.ends[1].direction == p.goal.direction and 1 or 2
            end
        end
        local count = #after.pieces
        local again = solve(after, new)
        check("... built twice", pieces_of(again), pieces_of(job))
        check("... each piece's level known", ramp_faults(graph.new(), again), "")
        check("... with nothing new", #after.pieces, count)
    end
end

-- Shared ramps: one down and one up for a whole junction
local SHARED = { on = false, levels = "shared" }
for _, d in ipairs({ 4, 6 }) do
    for _, gap in ipairs({ 4, 6, 8 }) do
        local label = string.format("shared, double over double facing %d, %d apart", d, gap)
        local g, tracks, new = double_over(d, gap)
        new = new("shared")
        local job = solve(g, new)
        check(label, joins(g, job, tracks) .. " " .. #job.unconnected, ALL .. " 0")
        check("... two ramps", ramp_count(job) .. ramp_faults(g, job) .. support_faults(g, job), "2")
        if gap == 4 then
            local g_again, _, small = double_over(d, gap)
            local sliced, longest = solve(g_again, small("shared"), nil, 1)
            check("... in small steps", text(sliced), text(job))
            check("... short ones: " .. longest, longest <= 3000, true)
        end
        local after = built(g, job, new)
        local function plan_again(on)
            for _, track in ipairs(new) do
                for k, p in ipairs(track.pieces) do
                    local id = graph.add(on, p.ground_name, p.direction, p.x, p.y, p.up) --[[@as integer]]
                    local piece = on.pieces[id]
                    track.ids[k], piece.track = id, track == new[1] and 1 or 2
                    piece.forward = piece.ends[1].x == p.goal.x and piece.ends[1].y == p.goal.y and piece.ends[1].direction == p.goal.direction and 1 or 2
                end
            end
            return solve(on, new)
        end
        check("... built twice", pieces_of(plan_again(after)), pieces_of(job))
        -- (without the way from a ramp to one of the tracks: its turns get a ramp of their own)
        after = built(g, job, new)
        local pieces, others, ramp = job.turns[1].pieces, {}, 0
        for _, other in ipairs(job.turns) do
            local same = place_key(other.pieces[#other.pieces].goal) == place_key(pieces[#pieces].goal)
            for _, p in ipairs(same and {} or other.pieces) do others[place_key(p) .. p.name] = true end
        end
        for k, p in ipairs(pieces) do
            if ramp > 0 and not others[place_key(p) .. p.name] then
                local id = graph.parts(graph.between(after, graph.ends_of(p)) --[[@as integer]])
                after.pieces[id].there = nil
                graph.remove(after, id)
            end
            if p.ground_name == "rail-ramp" then ramp = k end
        end
        local again = plan_again(after)
        check("... the way to one of them gone", joins(g, again, tracks) .. " " .. #again.unconnected, ALL .. " 0")
        check("... a ramp more for those that lack it", ramp_count(again), 3)
    end
end
do
    local g, new, old = over(4, 8, true)
    local one = pieces_of((solve(g, { connecting(g, new, EACH) })))
    g, new, old = over(4, 8, true)
    local job = solve(g, { connecting(g, new, SHARED) })
    check("shared, one-way over one-way", joins(g, job, { new = new, old = old }) .. " " .. ramp_count(job) .. " " .. #job.unconnected, "new>old old>new 2 0")
    check("... like a ramp each, or shorter", #pieces_of(job) <= #one * 1.2, true)

    g, new, old = over(4, 8)
    job = solve(g, { connecting(g, new, { on = false, levels = "shared", travel = 0 }) })
    check("shared, two-way over two-way", joins(g, job, { new = new, old = old }) .. " " .. travels(job),
        "new>old new>old new>old new>old old>new old>new old>new old>new 11111111")
    check("... two ramps", ramp_count(job) .. ramp_faults(g, job) .. #job.unconnected, "20")

    -- (two junctions: their middles 60 tiles apart)
    g = graph.new()
    new = through(g, 31, 1, 4, 80, 1, true)
    for _, at in ipairs({ { -1, 8 }, { 3, 0 }, { 59, 8 }, { 63, 0 } }) do signal(g, through(g, at[1], 1, at[2], 60)[3]) end
    job = solve(g, { connecting(g, new, SHARED) })
    check("shared, two double lines", #job.turns .. " " .. ramp_count(job) .. " " .. #job.unconnected, "8 4 0")

    -- (no room beside one of the old tracks: the others still share)
    local tracks
    g, tracks, new = double_over(4, 4)
    job = solve(g, new("shared"), function(piece)
        for _, e in ipairs({ piece.from, piece.goal }) do if piece.up == false and e.x == 3 and e.direction % 8 == 0 then return false end end
        return true
    end)
    check("shared, one of them out of reach", joins(g, job, tracks) .. " " .. ramp_count(job), "back>south on>south south>back south>on 2")
    check("... marked", #job.unconnected > 0, true)

    -- (just the first line's)
    g, tracks, new = double_over(4, 8)
    new = new("shared")
    new[2].levels = "each"
    job = solve(g, new)
    check("shared beside a ramp each", joins(g, job, tracks) .. " " .. ramp_count(job) .. " " .. #job.unconnected, ALL .. " 6 0")

    -- (ends between the tracks of a double line)
    g = graph.new()
    new = lay(g, -96, 1, 4, "s50", 1, true)
    local south, north = through(g, 1, 1, 8, 60), through(g, 9, 1, 0, 60)
    signal(g, south[3])
    signal(g, north[3])
    tracks = { connecting(g, new, SHARED) }
    job = solve(g, tracks)
    check("shared, at an end", joins(g, job, { new = new, south = south, north = north }) .. " " .. ramp_count(job) .. " " .. #job.unconnected, "new>north new>south 1 0")
end
-- Many tracks side by side: a junction for every 24 tiles
do
    local g = graph.new()
    local new = through(g, 47, 1, 4, 90, 1, true)
    for i = 0, 23 do signal(g, through(g, 1 + i * 4, 1, i % 2 * 8, 70)[3]) end
    local job, longest = solve(g, { connecting(g, new, SHARED) }, nil, 1000)
    check("shared, 24 tracks: " .. #job.turns .. " turns, the others marked", #job.turns >= 18 and (#job.turns == 48 or #job.unconnected > 0), true)
    check("... ramps", ramp_faults(g, job) .. support_faults(g, job), "")
    local over = {}
    for _, turn in ipairs(job.turns) do
        for _, p in ipairs(turn.pieces) do
            if p.ground_name == "rail-ramp" then
                local e = turn.pieces[1].up and turn.pieces[#turn.pieces].goal or turn.pieces[1].from
                local key = p.x .. "," .. p.y
                over[key] = over[key] or { e.x, e.x }
                over[key] = { math.min(over[key][1], e.x), math.max(over[key][2], e.x) }
            end
        end
    end
    local widest = 0
    for _, span in pairs(over) do widest = math.max(widest, span[2] - span[1]) end
    check("... at most 24 tiles of them share: " .. widest, widest <= 24, true)
    check("... in short steps: " .. longest, longest <= 3000, true)
end

-- Tight ones: turns that find no place at first are tried again before the others
do
    local made, most, long = 0, 0, 0
    for _, case in ipairs({ { 6, 6 }, { 6, 12 }, { 3, 10 }, { 2, 6 }, { 2, 12 }, { 5, 4 } }) do
        local g, _, new = double_over(case[1], case[2])
        local job, longest = solve(g, new("each"), nil, 1000)
        made, most, long = made + #job.turns, most + 8, math.max(long, longest)
        check(string.format("tight, facing %d, %d apart", case[1], case[2]), ramp_faults(g, job) .. support_faults(g, job), "")
        check("... the rest marked", #job.turns == 8 or #job.unconnected > 0, true)
    end
    check("tight ones: " .. made .. " of " .. most, made >= most - 1, true)
    check("... in short steps: " .. long, long <= 2000, true)
end

-- On both levels at once: a new elevated track over one on the ground and one up there
do
    local g = graph.new()
    local tracks = { new = through(g, 1, 1, 4, 90, 1, true), low = through(g, -39, 1, 8, 60), high = through(g, 41, 1, 8, 60, nil, true) }
    signal(g, tracks.low[3])
    signal(g, tracks.high[3])
    local job = solve(g, { connecting(g, tracks.new, { levels = "each" }) })
    check("over track of both levels", joins(g, job, tracks) .. " " .. #job.unconnected, "high>new low>new new>high new>low 0")
    check("... ramps", ramp_count(job) .. ramp_faults(g, job), "2")
end

-- A track that ends 30 tiles after the crossing
do
    local g = graph.new()
    local new, old = lay(g, -120, 1, 4, "s75", 1, true), through(g, 1, 1, 8, 60)
    signal(g, old[3])
    local job = solve(g, { connecting(g, new, EACH) })
    check("near its end", joins(g, job, { new = new, old = old }) .. " " .. #job.unconnected, "new>old old>new 0")
    check("... ramps", ramp_faults(g, job), "")
end

-- A line between two others with ramps in it is track to connect to, unless it's as short as
-- a turn between levels: one ramp, up to 70 tiles on each side
for _, t in ipairs({ { 40, "u", "2 0" }, { 30, "us20d", "2 0" }, { 10, "us20d", "1 1" }, { 10, "u", "0 0" }, { 40, "s20", "2 0" } }) do
    local g, half, middle, want = graph.new(), table.unpack(t)
    local up = middle == "u" or nil
    local link, on = lay(g, 1, 0, 8, "l4s" .. half)
    local at = graph.joint(g, link[4 + half // 2])
    _, on = lay(g, on.x, on.y, on.direction, middle)
    _, on = lay(g, on.x, on.y, on.direction, "s" .. half .. "r4", nil, up)
    local one, other = lay(g, 1, -160, 8, "s160"), lay(g, on.x, on.y - 160, 8, "s160", nil, up)
    for _, states in ipairs({ one, other }) do
        signal(g, states[5])
        signal(g, states[#states - 5])
    end
    local x = math.floor(at.x) + (at.x + 1) % 2
    local job = solve(g, { connecting(g, lay(g, x, math.floor(at.y / 2) * 2 - 100, 8, "s100", 1), {}) })
    check(string.format("over a line with %s in it, %d tiles before and after: turns, marks", middle, 2 * half), #job.turns .. " " .. #job.unconnected, want)
end

-- Track that ends as far away as turns would join it: none goes to its last rail end
for _, d in ipairs({ 4, 6 }) do
    for _, levels in ipairs({ "each", "shared" }) do
        for rest = 10, 22, 4 do
            local g = graph.new()
            local new = through(g, 1, 1, d, 60, 1, true)
            local old = lay(g, 1, -28, 8, "s" .. 14 + rest)
            local job, ends = solve(g, { connecting(g, new, { on = false, levels = levels, travel = 0 }) }), 0
            for _, turn in ipairs(job.turns) do
                for _, e in ipairs({ turn.pieces[1].from, turn.pieces[#turn.pieces].goal }) do
                    if e.x == 1 and (e.y == -28 or e.y == graph.joint(g, old[#old]).y) then ends = ends + 1 end
                end
            end
            check(string.format("%s, track facing %d, the other ends %d tiles after it: turns to its end", levels, d, 2 * rest), ends .. " of " .. (job.turns[1] and "some" or "none"), "0 of some")
        end
    end
end

-- A new elevated line past a junction between levels, over some of its turns: to its tracks only
do
    local g, _, new = double_over(4, 4)
    new = new("each")
    local after = built(g, solve(g, new), new)
    local tracks = { line = through(after, 1, 31, 4, 60, 1, true), south = through(after, -1, 1, 8, 60), north = through(after, 3, 1, 0, 60) }
    local job = solve(after, { connecting(after, tracks.line, EACH) })
    check("past a junction between levels: only with its tracks", joins(after, job, tracks) .. " " .. #job.unconnected, "line>north line>south north>line south>line 0")
end

-- Where a track ends ------------------------------------------------------------------

--- A new track eastwards along y = 1 from x1 to x2 (even), and one southwards at x = 1.
local function ending(x1, x2, one_way)
    local g = graph.new()
    local new, old = lay(g, x1, 1, 4, "s" .. (x2 - x1) / 2, 1), through(g, 1, 1, 8, 40)
    if one_way then signal(g, old[3]) end
    return g, new, old
end
local function cut(job, t)
    local c = job.cuts[t or 1]
    return c and c.first .. "-" .. c.last or "none"
end
--- Lay what's left of the tracks, and the turns: the graph as the signals stage gets it.
--- @return table tracks  # for crossings
local function join(g, job, tracks)
    local ways = {}
    local function add(pieces, t)
        for _, p in ipairs(pieces) do
            local piece = g.pieces[graph.add(g, p.ground_name, p.direction, p.x, p.y, p.up)]
            if not piece.track then
                piece.track, piece.forward = t, piece.ends[1].x == p.goal.x and piece.ends[1].y == p.goal.y and piece.ends[1].direction == p.goal.direction and 1 or 2
            end
        end
    end
    for _, track in ipairs(tracks) do
        for _, id in ipairs(track.ids) do
            g.pieces[id].track = nil
            if not g.pieces[id].there and not g.pieces[id].gone then graph.remove(g, id) end
        end
    end
    for t, track in ipairs(tracks) do
        local c, tail, kept = job.cuts[t] or { first = 1, last = #track.ids }, job.tails[t] or {}, {}
        for k = c.first, c.last do kept[#kept + 1] = track.pieces[k] end
        for _, pieces in ipairs({ tail.start or {}, kept, tail.stop or {} }) do add(pieces, t) end
        ways[t] = { travel = track.travel }
    end
    for _, turn in ipairs(job.turns) do
        ways[#ways + 1] = { travel = turn.travel }
        add(turn.pieces, #ways)
    end
    graph.forget_crossings(g)
    return ways
end

--- What's wrong when the tracks are planned again over what stands after the build: a piece
--- that isn't there. (Not a turn more that's all there: it may only exist with the others.)
--- `exactly`: the turns have to be the same too.
local function changed(g, job, tracks, exactly)
    local after, new, faults = graph.new(), {}, {}
    for _, p in ipairs(g.pieces) do
        if not p.gone then after.pieces[graph.add(after, p.name, p.direction, p.x, p.y, p.up)].there = true end
    end
    for _, s in pairs(g.signals) do graph.add_signal(after, s) end
    for t, track in ipairs(tracks) do
        new[t] = { on = track.on, levels = track.levels, travel = track.travel, closed = track.closed, pieces = track.pieces, ids = {} }
        for k, p in ipairs(track.pieces) do
            local id = graph.add(after, p.ground_name, p.direction, p.x, p.y, p.up) --[[@as integer]]
            local piece = after.pieces[id]
            new[t].ids[k] = id
            if not piece.track then
                piece.track, piece.forward = t, piece.ends[1].x == p.goal.x and piece.ends[1].y == p.goal.y and piece.ends[1].direction == p.goal.direction and 1 or 2
            end
        end
    end
    local second = solve(after, new)
    --- Pieces the second build would add.
    local function added(pieces)
        local n = 0
        for _, p in ipairs(pieces) do
            local state = graph.between(after, graph.ends_of(p))
            if not (state and after.pieces[(graph.parts(state))].there) then n = n + 1 end
        end
        return n
    end
    for t, track in ipairs(tracks) do
        local c, kept = second.cuts[t] or { first = 1, last = #track.ids }, {}
        for k = c.first, c.last do kept[#kept + 1] = track.pieces[k] end
        local n = added(kept)
        if n > 0 then faults[#faults + 1] = string.format("%d new pieces of track %d (cut %s for %s)", n, t, cut(second, t), cut(job, t)) end
        for _, tail in pairs(second.tails[t] or {}) do
            if added(tail) > 0 then faults[#faults + 1] = "a new tail" end
        end
    end
    for i, turn in ipairs(second.turns) do
        local n = added(turn.pieces)
        if n > 0 then faults[#faults + 1] = string.format("turn %d has %d new pieces", i, n) end
    end
    if exactly and text(second) ~= text(job) then faults[#faults + 1] = "other turns" end
    if #second.unconnected > #job.unconnected then faults[#faults + 1] = #second.unconnected .. " marks for " .. #job.unconnected end
    return table.concat(faults, "; ")
end
local function again(label, g, job, tracks)
    track_helpers.apply(g, track_helpers.solve_crossings(g, join(g, job, tracks)))
    check(label .. ", built twice", changed(g, job, tracks, true), "")
end

-- Across several straight tracks: built twice, nothing is new
for _, n in ipairs({ 1, 2, 3, 5 }) do
    for _, gap in ipairs({ 4, 6, 10, 28 }) do
        for _, d in ipairs({ 8, 6 }) do
            for travel = 0, 1 do
                local g = graph.new()
                for i = 1, n do
                    local old = through(g, 1 + (i - 1) * gap, 1, i % 2 == 0 and (d + 8) % 16 or d, 40)
                    if travel == 1 then signal(g, old[3]) end
                end
                for _, piece in ipairs(g.pieces) do piece.there = true end
                local tracks = { connecting(g, lay(g, -100, 1, 4, "s140", 1), { travel = travel }), connecting(g, lay(g, 180, 7, 12, "s140", 2), { travel = travel }) }
                local label = string.format("%d tracks, %d apart, facing %d, travel %d", n, gap, d, travel)
                local job = solve(g, tracks)
                check(label .. ": all turns", #job.unconnected, 0)
                track_helpers.apply(g, track_helpers.solve_crossings(g, join(g, job, tracks)))
                check(label .. ", built twice", changed(g, job, tracks), "")
            end
        end
    end
end

do
    local g, new, old = ending(-80, -6)
    local tracks = { connecting(g, new) }
    local job = solve(g, tracks)
    check("ends before a track", joins(g, job, { new = new, old = old }), "new>old new>old")
    -- (90 degrees takes 14 tiles: at x = -13 the nearest rail ends are -14 and -12)
    local last = job.cuts[1] and g.pieces[tracks[1].ids[job.cuts[1].last]]
    check("... cut where the last one leaves", last and last.x <= -13 and last.x >= -15, true)
    local before = text(job)
    again("ends before a track", g, job, tracks)

    g, new, old = ending(-80, 8)
    tracks = { connecting(g, new) }
    job = solve(g, tracks)
    check("ends past a track", text(job), before)
    last = job.cuts[1] and g.pieces[tracks[1].ids[job.cuts[1].last]]
    check("... cut at the same place", last and last.x <= -13 and last.x >= -15, true)
    again("ends past a track", g, job, tracks)

    g, new, old = ending(8, 80)
    tracks = { connecting(g, new) }
    job = solve(g, tracks)
    check("starts by a track", joins(g, job, { new = new, old = old }), "old>new old>new")
    check("... cut at the start", job.cuts[1] and job.cuts[1].first > 1 and job.cuts[1].last == #new, true)
    again("starts by a track", g, job, tracks)

    g, new, old = ending(-80, -6)
    tracks = { connecting(g, new, { travel = 0 }) }
    job = solve(g, tracks)
    check("used both ways", joins(g, job, { new = new, old = old }), "new>old new>old")
    check("... so are the turns", travels(job), "00")
    again("used both ways", g, job, tracks)

    g, new, old = ending(-80, -6, true)
    tracks = { connecting(g, new) }
    job = solve(g, tracks)
    check("ends at one-way track", joins(g, job, { new = new, old = old }), "new>old")
    again("ends at one-way track", g, job, tracks)

    g, new, old = ending(-80, -6, true)
    job = solve(g, { connecting(g, new, { travel = -1 }) })
    check("... going back", joins(g, job, { new = new, old = old }), "old>new")

    -- (past a double line: the turn onto the second track leaves before the first one)
    for _, gap in ipairs({ 4, 8 }) do
        for past = 0, 12, 2 do
            for _, back in ipairs({ false, true }) do
                local x1, x2 = -80, 1 + gap + past - 1
                if back then x1, x2 = 2 - x2, 82 end
                g = graph.new()
                new = lay(g, x1, 1, 4, "s" .. (x2 - x1) / 2, 1)
                local far = back and 1 - gap or 1 + gap
                local near_one, far_one = through(g, 1, 1, back and 0 or 8, 40), through(g, far, 1, back and 8 or 0, 40)
                signal(g, near_one[3])
                signal(g, far_one[3])
                tracks = { connecting(g, new) }
                job = solve(g, tracks)
                local label = string.format("a double line %d apart, %s %d past it", gap, back and "starts" or "ends", past)
                check(label, joins(g, job, { new = new, near = near_one, far = far_one }) .. " " .. #job.unconnected,
                    back and "far>new near>new 0" or "new>far new>near 0")
                again(label, g, job, tracks)
            end
        end
    end

    -- (slanted: turns leave long before the first track, which is at the end all the same)
    for _, d in ipairs({ 2, 3, 5, 6 }) do
        for past = 6, 14, 2 do
            g = graph.new()
            local near_one, far_one = through(g, 1, 1, 8, 40), through(g, 5, 1, 0, 40)
            signal(g, near_one[3])
            signal(g, far_one[3])
            new = through(g, 1, 1, d, 30, 1)
            local kept = {}
            for _, state in ipairs(new) do
                if graph.joint(g, state).x <= past then kept[#kept + 1] = state else graph.remove(g, (graph.parts(state))) end
            end
            tracks = { connecting(g, kept) }
            job = solve(g, tracks)
            local label = string.format("facing %d, ends %d past a double line", d, past)
            local marks = #job.unconnected
            check(label, (joins(g, job, { new = kept, near = near_one, far = far_one }):gsub("new>far new>near", "both")) .. " " .. marks, "both 0")
            again(label, g, job, tracks)
        end
    end

    -- (before a double line: the second track is further than one alone may be)
    for _, gap in ipairs({ 4, 8 }) do
        for short = 2, 10, 2 do
            for _, back in ipairs({ false, true }) do
                g = graph.new()
                new = lay(g, back and short + 2 or -80, 1, 4, "s" .. (80 - short) / 2, 1)
                local near_one, far_one = through(g, 1, 1, back and 0 or 8, 40), through(g, back and 1 - gap or 1 + gap, 1, back and 8 or 0, 40)
                signal(g, near_one[3])
                signal(g, far_one[3])
                tracks = { connecting(g, new) }
                job = solve(g, tracks)
                local label = string.format("a double line %d apart, %s %d before it", gap, back and "starts" or "ends", short)
                check(label, joins(g, job, { new = new, near = near_one, far = far_one }) .. " " .. #job.unconnected,
                    back and "far>new near>new 0" or "new>far new>near 0")
                again(label, g, job, tracks)
            end
        end
    end

    g, new, old = ending(-80, -14)
    job = solve(g, { connecting(g, new) })
    check("ends too far away", #job.turns .. cut(job) .. #job.unconnected, "0none0")
    g, new, old = ending(-80, 16)
    job = solve(g, { connecting(g, new) })
    check("ends well past it: a crossing", joins(g, job, { new = new, old = old }):find("old>new") ~= nil and cut(job), "none")

    g, new, old = ending(-80, -6)
    job = solve(g, { connecting(g, new) }, function() return false end)
    check("nothing fits at the end", #job.turns .. cut(job) .. #job.unconnected, "0none1")
end
do
    -- between the tracks of a double line
    local g = graph.new()
    local new, south, north = lay(g, -80, 1, 4, "s42", 1), through(g, 1, 1, 8, 40), through(g, 9, 1, 0, 40)
    signal(g, south[3])
    signal(g, north[3])
    local tracks = { connecting(g, new) }
    local job = solve(g, tracks)
    check("ends in a double line", joins(g, job, { new = new, south = south, north = north }), "new>north new>south")
    again("ends in a double line", g, job, tracks)
end
do
    -- a siding: beside a track, joined at both ends
    local g = graph.new()
    local new, old = lay(g, -40, 5, 4, "s40", 1), through(g, 1, 1, 4, 80)
    signal(g, old[3])
    local tracks = { connecting(g, new) }
    local job = solve(g, tracks)
    check("a siding", joins(g, job, { new = new, old = old }), "new>old old>new")
    local ways = {}
    for i, turn in ipairs(job.turns) do ways[i] = way(turn.pieces) end
    table.sort(ways)
    check("... the short way", table.concat(ways, " "), "lsr rsl")
    again("a siding", g, job, tracks)
end
do
    -- its last pieces on the other track's own
    local g = graph.new()
    local old = through(g, 1, 1, 4, 40)
    for _, piece in ipairs(g.pieces) do piece.there = true end
    local new, goal = lay(g, -40, 5, 4, "s10lsrs3", 1)
    check("onto a track", goal.y, 1)
    local tracks = { connecting(g, new) }
    local job = solve(g, tracks)
    check("ends along a track", #job.turns + #job.unconnected, 0)
    check("... cut where they join", cut(job), "1-13")
    again("ends along a track", g, job, tracks)
    check("... nothing of the other's", #old, 80)
end
do
    -- a loose end 3 tiles away
    local function loose(x, y, d)
        local g = graph.new()
        local new, old = lay(g, -60, 1, 4, "s30", 1), lay(g, x, y, d, "s40")
        return g, new, old
    end
    local g, new, old = loose(2, 3, 4)
    local tracks = { connecting(g, new) }
    local job = solve(g, tracks)
    local tail = job.tails[1] and job.tails[1].stop
    check("a loose end: no turns", #job.turns + #job.unconnected, 0)
    check("... joined", tail and #tail > 0 and place_key(tail[#tail].goal), "2,3/4")
    check("... from where it's cut", tail and tail[1] and place_key(tail[1].from), job.cuts[1] and place_key(tracks[1].pieces[job.cuts[1].last].goal))
    again("a loose end", g, job, tracks)

    -- (crossing a track just before it, on pieces the way there takes the place of: marked)
    for _, x in ipairs({ -7, -5, -3, -1 }) do
        g, new, old = loose(2, 3, 4)
        through(g, x, 1, 8, 40)
        tracks = { connecting(g, new) }
        job = solve(g, tracks)
        check("a track " .. -x .. " before a loose end", #job.turns + #job.unconnected > 0, true)
        again("a track " .. -x .. " before a loose end", g, job, tracks)
    end

    -- (at the start: in the order trains go)
    g = graph.new()
    new, old = lay(g, 0, 1, 4, "s30", 1), lay(g, -82, 3, 4, "s40")
    tracks = { connecting(g, new) }
    job = solve(g, tracks)
    tail = job.tails[1] and job.tails[1].start
    check("a loose end at the start", tail and #tail > 0 and place_key(tail[1].from), "-2,3/4")
    check("... on to the track", tail and tail[1] and place_key(tail[#tail].goal), job.cuts[1] and place_key(tracks[1].pieces[job.cuts[1].first].from))
    again("a loose end at the start", g, job, tracks)

    g, new, old = loose(0, 1, 4)
    job = solve(g, { connecting(g, new) })
    check("right on a loose end", #job.turns .. cut(job) .. #job.unconnected, "0none0")
    g, new, old = loose(8, 1, 4)
    job = solve(g, { connecting(g, new) })
    check("a loose end too far away", #job.turns .. cut(job) .. #job.unconnected, "0none0")
end
do
    -- no ends: a loop, and elevated track down a ramp
    local g = graph.new()
    local new = lay(g, 0, 1, 4, "s10rrrrs20rrrrs20rrrrs20rrrrs10", 1)
    lay(g, 1, -5, 0, "s20")
    local job = solve(g, { connecting(g, new, { closed = true }) })
    check("a closed loop has no ends", #job.turns .. cut(job), "0none")
    if data.ramps then
        g = graph.new()
        new = lay(g, 60, 1, 12, "s20u", 1)
        lay(g, 1, -39, 8, "s40")
        job = solve(g, { connecting(g, new) })
        check("a ramp at the end", #job.turns .. cut(job), "0none")
    end
end

-- ... at track on the other level
do
    --- A new track eastwards along y = 1 that ends at x2 (its ramp's foot, with one), up on
    --- elevated track or (`up` false) below it, and one southwards at x = 1.
    local function ending_over(x2, up, opts)
        opts = opts or {}
        local g, length = graph.new(), opts.ramp and 16 or 0
        local new = lay(g, x2 - length - 100, 1, 4, "s50" .. (opts.ramp and "d" or ""), 1, up or nil)
        local old = through(g, 1, 1, 8, 60, nil, not up or nil)
        if opts.one_way then signal(g, old[3]) end
        return g, new, old, { connecting(g, new, each(opts.track)) }
    end
    for _, up in ipairs({ true, false }) do
        local what = up and "elevated track " or "ground track "
        for _, x2 in ipairs({ -6, 6 }) do
            local label = what .. (x2 < 0 and "ends before one on the other level" or "ends past it")
            local g, new, old, tracks = ending_over(x2, up)
            local job = solve(g, tracks)
            check(label, joins(g, job, { new = new, old = old }) .. " " .. #job.unconnected, "new>old new>old 0")
            check("... ramps", ramp_count(job) .. ramp_faults(g, job) .. support_faults(g, job), "2")
            local k = job.cuts[1] and job.cuts[1].last
            local leaves = -math.huge
            for _, turn in ipairs(job.turns) do leaves = math.max(leaves, turn.pieces[1].from.x) end
            check("... cut where the last one leaves", k and tracks[1].pieces[k].goal.x, leaves)
            g, new, old, tracks = ending_over(x2, up)
            check("... in small steps", text((solve(g, tracks, nil, 1))), text(job))
            again(label, g, solve(g, tracks), tracks)
        end
    end

    -- (starts by it)
    local g = graph.new()
    local new, old = lay(g, 8, 1, 4, "s50", 1, true), through(g, 1, 1, 8, 60)
    local tracks = { connecting(g, new, EACH) }
    local job = solve(g, tracks)
    check("elevated track starts by one on the ground", joins(g, job, { new = new, old = old }) .. " " .. #job.unconnected, "old>new old>new 0")
    check("... cut at the start", job.cuts[1] and job.cuts[1].first > 1 and job.cuts[1].last == #new, true)
    again("elevated track starts by one on the ground", g, job, tracks)

    -- (down its own ramp before it)
    g, new, old, tracks = ending_over(-6, true, { ramp = true })
    job = solve(g, tracks)
    check("down its own ramp before it", joins(g, job, { new = new, old = old }) .. " " .. #job.unconnected, "new>old new>old 0")
    check("... that isn't needed now", job.cuts[1] and job.cuts[1].last < #new - 1, true)
    check("... ramps", ramp_count(job), 2)
    again("down its own ramp before it", g, job, tracks)
    g, new, old, tracks = ending_over(-6, true, { ramp = true })
    job = solve(g, tracks, function() return false end)
    check("... it stays if nothing else fits", #job.turns .. cut(job) .. #job.unconnected, "0none1")

    g, new, old, tracks = ending_over(-14, true)
    job = solve(g, tracks)
    check("ends too far from one on the other level", #job.turns .. cut(job) .. #job.unconnected, "0none0")

    -- (one on each level)
    g = graph.new()
    new = lay(g, -106, 1, 4, "s50", 1, true)
    local low, high = through(g, 5, 1, 8, 60), through(g, -1, 1, 8, 60, nil, true)
    signal(g, low[3])
    signal(g, high[3])
    tracks = { connecting(g, new, each({ on = true })) }
    job = solve(g, tracks)
    check("ends at track on both levels", joins(g, job, { new = new, low = low, high = high }) .. " " .. #job.unconnected, "new>high new>low 0")
    local leaves = -math.huge
    for _, turn in ipairs(job.turns) do leaves = math.max(leaves, turn.pieces[1].from.x) end
    check("... cut after the last", job.cuts[1] and tracks[1].pieces[job.cuts[1].last].goal.x, leaves)
    again("ends at track on both levels", g, job, tracks)

    -- (between the tracks of a double line)
    g = graph.new()
    new = lay(g, -96, 1, 4, "s50", 1, true)
    local south, north = through(g, 1, 1, 8, 60), through(g, 9, 1, 0, 60)
    signal(g, south[3])
    signal(g, north[3])
    tracks = { connecting(g, new, EACH) }
    job = solve(g, tracks)
    check("ends in a double line on the other level", joins(g, job, { new = new, south = south, north = north }) .. " " .. #job.unconnected, "new>north new>south 0")
    again("ends in a double line on the other level", g, job, tracks)
end

-- On random track ---------------------------------------------------------------------

--- What's missing: crossings of what's left of the tracks where trains can't turn, with
--- no mark near.
--- `level`: tracks on the other one.
local function missing(g, job, tracks, level)
    local faults, leg_length = {}, level and 65 or 45
    local function crossed(id)
        local flipped = level and graph.flipped(g.pieces[id])
        return not level and graph.crossings(g, id) or flipped and graph.crossed_by(g, flipped) or {}
    end
    local function marked(x, y, far)
        for _, m in ipairs(job.unconnected) do if (m.x - x) ^ 2 + (m.y - y) ^ 2 < (far or 24) ^ 2 then return true end end
        return false
    end
    --- The joints trains get to (or come from) in 45 (65) tiles of track that isn't a turn.
    local function reach(state, step, tiles)
        local out, stack = {}, { { state, leg_length - (tiles or leg_length) } }
        while stack[1] do
            local at, far = table.unpack(table.remove(stack))
            local e = graph.joint(g, step == graph.after and at or graph.back(at))
            if not out[place_key(e)] then
                out[place_key(e)] = true
                for _, other in ipairs(far < leg_length and step(g, at) or {}) do stack[#stack + 1] = { other, far + g.pieces[(graph.parts(other))].length } end
            end
        end
        return out
    end
    -- (every crossing is part of a meeting, unless it's a turn's, or belongs to an end)
    local met = {}
    for _, meeting in ipairs(job.meetings) do
        for _, pair in ipairs(meeting.pairs) do met[meeting.track .. "/" .. pair.k .. "/" .. pair.id] = true end
    end
    for t, track in ipairs(tracks) do
        local c = job.cuts[t] or { first = 1, last = #track.ids }
        local inner = job.inner[t] or c
        for k = math.max(c.first, inner.first), math.min(c.last, inner.last) do
            local piece = g.pieces[track.ids[k]]
            for _, other in ipairs(crossed(track.ids[k])) do
                local shares = false
                for _, e in ipairs(piece.ends) do
                    for _, f in ipairs(g.pieces[other].ends) do shares = shares or place_key(e) == place_key(f) end
                end
                if not g.pieces[other].track and not shares and not job.skips[other] and not job.built[other] and not met[t .. "/" .. k .. "/" .. other] then
                    faults[#faults + 1] = string.format("crossing at %g,%g left out", piece.x, piece.y)
                end
            end
        end
    end
    -- (... also on the pieces cut off: a turn to that track, or a mark, one for each track it crosses there)
    for t, track in ipairs(tracks) do
        local c = job.cuts[t] or { first = 1, last = #track.ids }
        for k, id in ipairs(track.ids) do
            local piece = g.pieces[id]
            for _, other in ipairs((k < c.first or k > c.last) and crossed(id) or {}) do
                local shares, joined_there = false, false
                for _, e in ipairs(piece.ends) do
                    for _, f in ipairs(g.pieces[other].ends) do shares = shares or place_key(e) == place_key(f) end
                end
                if not g.pieces[other].track and not shares and not job.skips[other] and not job.built[other] and not marked(piece.x, piece.y, level and 40) then
                    local near = {}
                    for side = 1, 2 do for key in pairs(reach(graph.state(other, side), graph.after, leg_length + 2 * connections.END)) do near[key] = true end end
                    for _, turn in ipairs(job.turns) do
                        local x, y = place_key(turn.pieces[1].from), place_key(turn.pieces[#turn.pieces].goal)
                        joined_there = joined_there or turn.track == t and (near[x] or near[y])
                    end
                    if not joined_there then faults[#faults + 1] = string.format("crossing at %g,%g cut off", piece.x, piece.y) end
                end
            end
        end
    end
    for _, meeting in ipairs(job.meetings) do
        local t, pair = meeting.track, meeting.pairs[math.ceil(#meeting.pairs / 2)]
        local track = tracks[t]
        local piece, goal = g.pieces[track.ids[pair.k]], track.pieces[pair.k].goal
        local e = piece.ends[1]
        local forward = e.x == goal.x and e.y == goal.y and e.direction == goal.direction and 1 or 2
        for side = 1, marked(piece.x, piece.y) and 0 or 2 do
            local old = graph.state(pair.id, side)
            for _, way in ipairs(job.travel.runs[old] and { 1, -1 } or {}) do
                local new = graph.state(track.ids[pair.k], way > 0 and forward or 3 - forward)
                for _, states in ipairs(track.travel * way >= 0 and { { new, old }, { old, new } } or {}) do
                    local angle = math.abs(step_of(graph.joint(g, states[1]).direction, graph.joint(g, states[2]).direction))
                    local from, to, found = reach(states[1], graph.before), reach(states[2], graph.after), false
                    -- (turns that share a ramp have legs from the middle of their junction)
                    if track.levels == "shared" then
                        for key in pairs(reach(states[1], graph.after, connections.SPAN)) do from[key] = true end
                        for key in pairs(reach(states[2], graph.before, connections.SPAN)) do to[key] = true end
                    end
                    for _, turn in ipairs(job.turns) do
                        local a, b = place_key(turn.pieces[1].from), place_key(turn.pieces[#turn.pieces].goal)
                        found = found or (turn.track == t or level) and (from[a] and to[b] or turn.travel == 0 and from[b] and to[a])
                    end
                    -- (bends on the legs can make it too sharp, or not; and where track ends, no train comes or goes)
                    if not found and angle <= 5 and graph.before(g, states[1])[1] and graph.after(g, states[2])[1] then
                        faults[#faults + 1] = string.format("no turn at %g,%g from %d to %d", piece.x, piece.y, graph.joint(g, states[1]).direction, graph.joint(g, states[2]).direction)
                    end
                end
            end
        end
    end
    return faults
end

local r, made, tails, planned, again_new = helpers.rng(20261230), 0, 0, 0, 0
for case = 1, tonumber(arg[1]) or 400 do
    local g, tracks = graph.new(), {}
    track_helpers.random_existing(g, r)
    for _, piece in ipairs(g.pieces) do piece.there = true end
    for t = 1, r.int(1, 2) do
        local states = lay(g, -60 + r.int(0, 5) * 2, 1 + r.int(-6, 6) * 2, 4, track_helpers.random_moves(r, r.int(25, 60)), t)
        tracks[t] = connecting(g, states, { travel = r.int(-1, 1) })
    end
    -- (track that begins on the one before it: the pieces they share are the first one's)
    if helpers.take() then
        local faults = {}
        local function fault(...) faults[#faults + 1] = string.format(...) end
        local other_g, other_tracks = table.unpack(helpers.deepcopy({ g, tracks }))
        local sliced, longest = solve(other_g, other_tracks, nil, 1)
        planned = planned + 1
        local job = solve(g, tracks)
        if text(sliced) ~= text(job) then fault("other turns in slices") end
        for t in ipairs(tracks) do if cut(sliced, t) ~= cut(job, t) then fault("cut elsewhere in slices") end end
        if longest > 3000 then fault("a step of %d units", longest) end
        made = made + #job.turns
        for _ in pairs(job.tails) do tails = tails + 1 end
        local on_new = {}
        for t, track in ipairs(tracks) do
            on_new[t] = {}
            for _, id in ipairs(track.ids) do for _, e in ipairs(g.pieces[id].ends) do on_new[t][place_key(e)] = true end end
        end
        for i, turn in ipairs(job.turns) do
            local first, last = turn.pieces[1], turn.pieces[#turn.pieces]
            local net = 0
            for _, p in ipairs(turn.pieces) do net = net + step_of(p.from.direction, p.goal.direction) end
            if not joined({ pieces = turn.pieces, from = first.from, to = last.goal }) then fault("turn %d is broken", i) end
            if math.abs(net) > 6 then fault("turn %d turns %d", i, net) end
            local mine = on_new[turn.track]
            if not mine[place_key(first.from)] and not mine[place_key(last.goal)] then fault("turn %d isn't on its track", i) end
        end
        for _, what in ipairs(missing(g, job, tracks)) do faults[#faults + 1] = what end
        local ways = join(g, job, tracks)
        local wrong = track_helpers.check_rules(g, track_helpers.solve_crossings(g, ways), ways)
        if wrong ~= "" then fault("signals: %s", wrong) end
        -- (where bending tracks run over each other's rails close together, a turn that was
        -- built can't always be told from track: few, and only here)
        if changed(g, job, tracks) ~= "" then again_new = again_new + 1 end
        check("random track " .. case, table.concat(faults, "; "), "")
    else
        cases = cases + 1
    end
end
if not helpers.sharded then check("random tracks connect: " .. made .. " turns, " .. tails .. " tails", made > 1000 and tails > 2, true) end
check("new pieces when built twice: " .. again_new .. " of " .. planned, again_new <= 2 + planned * 0.04, true)

-- ... with one kind up on elevated track: a turn between levels is whole, over a ramp that
-- nothing else is on, and every one is there or marked
do
    local r, made, marks, planned, again_new = helpers.rng(20270104), 0, 0, 0, 0
    for case = 1, tonumber(arg[1]) or 400 do
        local g, tracks, up, levels = graph.new(), {}, r.int(0, 1) == 1, r.int(0, 1) == 1 and "each" or "shared"
        track_helpers.random_existing(g, r, not up or nil)
        for _, piece in ipairs(g.pieces) do piece.there = true end
        for t = 1, r.int(1, 2) do
            local states = lay(g, -60 + r.int(0, 5) * 2, 1 + r.int(-6, 6) * 2, 4, track_helpers.random_moves(r, r.int(25, 60)), t, up or nil)
            tracks[t] = connecting(g, states, { on = false, levels = levels, travel = r.int(-1, 1) })
        end
        if helpers.take() then
            local faults = {}
            local function fault(...) faults[#faults + 1] = string.format(...) end
            local other_g, other_tracks = table.unpack(helpers.deepcopy({ g, tracks }))
            local sliced, longest = solve(other_g, other_tracks, nil, 1)
            planned = planned + 1
            local job = solve(g, tracks)
            if text(sliced) ~= text(job) then fault("other turns in slices") end
            for t in ipairs(tracks) do if cut(sliced, t) ~= cut(job, t) then fault("cut elsewhere in slices") end end
            if longest > 3500 then fault("a step of %.0f units", longest) end
            made, marks = made + #job.turns, marks + #job.unconnected
            for i, turn in ipairs(job.turns) do
                if not joined({ pieces = turn.pieces, from = turn.pieces[1].from, to = turn.pieces[#turn.pieces].goal }) then fault("turn %d is broken", i) end
                for _, p in ipairs(turn.pieces) do if graph.between(g, graph.ends_of(p)) then fault("turn %d runs along track", i) end end
            end
            for _, wrong in ipairs({ ramp_faults(g, job), support_faults(g, job) }) do if wrong ~= "" then faults[#faults + 1] = wrong end end
            for _, what in ipairs(missing(g, job, tracks, true)) do faults[#faults + 1] = what end
            local ways = join(g, job, tracks)
            local wrong = track_helpers.check_rules(g, track_helpers.solve_crossings(g, ways), ways)
            if wrong ~= "" then fault("signals: %s", wrong) end
            if changed(g, job, tracks) ~= "" then again_new = again_new + 1 end
            check(string.format("random track between levels %d (%s, %s)", case, levels, up and "up" or "down"), table.concat(faults, "; "), "")
        else
            cases = cases + 1
        end
    end
    if not helpers.sharded then check("random tracks connect between levels: " .. made .. " turns, " .. marks .. " marks", made > 1000, true) end
    check("... new pieces when built twice: " .. again_new .. " of " .. planned, again_new <= 2 + planned * 0.03, true)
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

    -- (laid a track or a turn at a time, not all in one step)
    do
        local things = {}
        for _, x in ipairs({ -39, 1, 41 }) do for _, thing in ipairs(track_helpers.line(x)) do things[#things + 1] = thing end end
        local planner, c = require("scripts.build.planner"), require("scripts.curve.curve").new()
        for _, p in ipairs(points) do require("scripts.curve.curve").append(c, p) end
        local job = planner.new_job(c, { [0] = track_helpers.layer() }, nil, track_helpers.surface(things), { valid = true })
        local most, before = 0, 0
        repeat
            local at = job.stage
            local done = planner.step(job, 1)
            if at == "connect" then most = math.max(most, #job.plan.entities - before) end
            before = #job.plan.entities
        until done
        check("laid bit by bit: " .. most, most > 0 and most <= 82, true)
    end

    -- (ends at a track: nothing of it goes on past the last turn; and on to a loose end)
    local function ends_at(x, things, budget)
        return helpers.plan({ { x = -80, y = 1 }, { x = x, y = 1 } }, { [0] = track_helpers.layer() }, budget, nil, nil, track_helpers.surface(things))
    end
    local function rail_ends(plan)
        local at = {}
        for _, e in ipairs(plan.entities) do
            for _, p in ipairs(e.track and { e.track.from, e.track.to } or {}) do
                local key = string.format("%g,%g", p.x, p.y)
                at[key] = (at[key] or 0) + 1
            end
        end
        return at
    end
    local ended = ends_at(-6, track_helpers.line(1, true))
    check("ends at a track: two turns", count(ended, "curved-rail-a") + count(ended, "curved-rail-b"), 8)
    local past = 0
    for _, e in ipairs(ended.entities) do
        if e.name == "straight-rail" and e.position.x > -13 then past = past + 1 end
    end
    check("... and nothing past them", past, 0)
    check("... no warnings", #ended.warnings, 0)
    check("... all signalled", ended.unsignalled, 0)
    check("... in slices", same(ends_at(-6, track_helpers.line(1, true), 1), ended), true)
    local loose = {}
    for x = 3, 61, 2 do loose[#loose + 1] = { "straight-rail", x, 3, 4 } end
    local led = ends_at(0, loose)
    local at = rail_ends(led)
    check("led to a loose end", at["2,3"], 1)
    local dangling = 0
    for _, n in pairs(at) do if n == 1 then dangling = dangling + 1 end end
    check("... one track", dangling, 2)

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

-- A turn that changes level: 14 pieces up on supports, a ramp down, two on the ground
do
    local step, planner, cell_key = connections.step, require("scripts.build.planner"), require("scripts.build.plan.common").cell_key
    local down, pieces = data.ramps.down[4], {}
    local function straight(x, up)
        pieces[#pieces + 1] = { name = up and "elevated-straight-rail" or "straight-rail", ground_name = "straight-rail", x = x + 1, y = 41, direction = 4, up = up,
            from = { x = x, y = 41, direction = 4 }, goal = { x = x + 2, y = 41, direction = 4 } }
    end
    for x = -24, 2, 2 do straight(x, true) end
    pieces[#pieces + 1] = { name = "rail-ramp", ground_name = "rail-ramp", x = 4 + down.x, y = 41, direction = down.direction,
        from = { x = 4, y = 41, direction = 4 }, goal = { x = 20, y = 41, direction = 4 } }
    for x = 20, 22, 2 do straight(x, false) end
    connections.step = function(work)
        work.turns = { { pieces = helpers.deepcopy(pieces), travel = 1, track = 1 } }
        return true, 1
    end
    local c = require("scripts.curve.curve").new()
    for _, x in ipairs({ -80, 80 }) do require("scripts.curve.curve").append(c, { x = x, y = 1 }) end
    local layer = track_helpers.layer({ can_elevate = true, support_name = "rail-support", support_item = "rail-support", ramp_item = "rail-ramp" })
    local job = planner.new_job(c, { [0] = layer }, nil, track_helpers.surface(track_helpers.line(1)), { valid = true })
    local taken, tracks
    while not planner.step(job, 1) do
        if job.stage == "signals" and not taken then taken, tracks = helpers.deepcopy(job.occupied), job.tracks end
    end
    connections.step = step
    local names, supports, off = {}, 0, 0
    for _, e in ipairs(job.plan.entities) do
        if e.track and e.position.y > 30 then names[e.name] = (names[e.name] or 0) + 1 end
        if e.name == "rail-support" then
            supports = supports + 1
            if e.position.y ~= 41 or e.position.x < -24 or e.position.x > 4 then off = off + 1 end
        end
    end
    check("changes level: its pieces", helpers.canonical_table(names), "{elevated-straight-rail=14,rail-ramp=1,straight-rail=2}")
    check("... supports, under what's up there", supports > 0 and off, 0)
    check("... no warnings", #job.plan.warnings, 0)
    check("... one ramp to pay for", job.plan.extra_counts[0]["rail-ramp"], 1)
    local ground = {}
    for _, x in ipairs({ -23, 12, 22 }) do ground[#ground + 1] = tostring(taken[cell_key(x, 41)]) end
    check("... the ground it takes", table.concat(ground, " "), "nil rail rail")
    local g = graph.new()
    for _, p in ipairs(tracks[2].pieces) do graph.add(g, p.ground_name, p.direction, p.x, p.y, p.up) end
    local at, n = graph.onward(g, { x = -24, y = 41, direction = 4, up = true })[1], 0
    while at do at, n = graph.after(g, at)[1], n + 1 end
    check("... one track in the graph", n, 17)
end

-- Without a map (exports): elevated track that connects is planned as on an empty one, also
-- where it crosses itself
for _, points in ipairs({
    { { x = -80, y = 1 }, { x = 80, y = 1 } },
    { { x = -100, y = 1 }, { x = 60, y = 1 }, { x = 100, y = -50 }, { x = 40, y = -90 }, { x = 1, y = -40 }, { x = 1, y = 100 } },
}) do
    local function plan_with(fields, surface)
        local layer = track_helpers.layer({ connect_track = false, elevated = true, ramps = false, can_elevate = true, support_name = "rail-support",
            support_item = "rail-support", ramp_item = "rail-ramp" })
        for k, v in pairs(fields) do layer[k] = v end
        return helpers.plan(points, { [0] = layer }, nil, nil, nil, surface)
    end
    for _, fields in ipairs({ { connect_track = true }, { connect_levels = "each" }, { connect_levels = "shared" } }) do
        local fine, plan = pcall(plan_with, fields)
        check(#points .. " points without a map, " .. next(fields), fine and #plan.entities or plan, #plan_with(fields, track_helpers.surface({})).entities)
    end
end

-- Connected on both levels: the supports of turns up there get their room before any ramp
do
    local warned = 0
    for dx = 6, 60, 6 do
        for phase = 0, 18, 6 do
            if helpers.take() then
                local things = track_helpers.line(1, true)
                for _, s in ipairs(track_helpers.line(1 + dx, true)) do
                    s[1] = "elevated-" .. s[1]
                    things[#things + 1] = s
                end
                for y = -90 + phase, 90, 20 do things[#things + 1] = { "rail-support", 1 + dx, y, 0 } end
                for _, levels in ipairs({ "each", "shared" }) do
                    local plan = helpers.plan({ { x = -120, y = 1 }, { x = 160, y = 1 } }, { [0] = track_helpers.layer({ elevated = true, ramps = false, can_elevate = true,
                        support_name = "rail-support", support_item = "rail-support", ramp_item = "rail-ramp", connect_levels = levels }) },
                        nil, nil, nil, track_helpers.surface(things))
                    warned = warned + #plan.warnings
                end
            end
        end
    end
    check("on both levels: warnings of track that nothing carries", warned, 0)
end

-- Over track on the ground, up on elevated track: a ramp for each turn
do
    local points = { { x = -120, y = 1 }, { x = 120, y = 1 } }
    local FIELDS = { connect_track = false, elevated = true, ramps = false, can_elevate = true, support_name = "rail-support", support_item = "rail-support",
        ramp_item = "rail-ramp", connect_levels = "each" }
    local old = track_helpers.line(1)
    local function plan_with(fields, budget)
        local layer = track_helpers.layer(FIELDS)
        for k, v in pairs(fields) do layer[k] = v end
        return helpers.plan(points, { [0] = layer }, budget, nil, nil, track_helpers.surface(old))
    end
    local function count(plan, name)
        local n = 0
        for _, e in ipairs(plan.entities) do if e.name == name then n = n + 1 end end
        return n
    end
    local function same(a, b) return helpers.canonical(a) == helpers.canonical(b) end
    local off, on = plan_with({ connect_levels = "off" }), plan_with({})
    check("between levels: two ramps", count(off, "rail-ramp") .. " " .. count(on, "rail-ramp"), "0 2")
    check("... to pay for", on.extra_counts[0]["rail-ramp"], 2)
    check("... curves of both levels", count(on, "elevated-curved-rail-a") > 0 and count(on, "curved-rail-a") > 0, true)
    check("... carried", count(on, "rail-support") > count(off, "rail-support") and #on.warnings, 0)
    check("... signalled, and all there", on.unsignalled .. " " .. on.unconnected, "0 0")
    check("... in slices", same(plan_with({}, 1), on) and same(plan_with({}, 50), on), true)
    check("... nil is off", same(plan_with({ connect_levels = false }), off), true)
    -- (a preset from a game with the mod)
    check("... off without Elevated Rails", same(plan_with({ can_elevate = false }), plan_with({ can_elevate = false, connect_levels = "off" })), true)
    -- (new ground track doesn't see to it that there's anything on the other level)
    check("... ground track over ground track", same(plan_with({ elevated = false }), plan_with({ elevated = false, connect_levels = "off" })), true)
    -- (what the plan depends on)
    check("... without Signal crossings", plan_with({ signal_crossings = false }).unconnected, 0)
    -- (turns that share a ramp: each thing once)
    old = track_helpers.line(1, true)
    local shared, once, twice = plan_with({ connect_levels = "shared" }), {}, {}
    for _, e in ipairs(shared.entities) do
        local key = string.format("%s %g,%g/%d", e.name, e.position.x, e.position.y, (e.direction or 0) % (e.name == "rail-support" and 8 or 16))
        if once[key] then twice[#twice + 1] = key end
        once[key] = true
    end
    check("shared ramps: two", count(shared, "rail-ramp") .. " " .. shared.extra_counts[0]["rail-ramp"] .. " " .. shared.unconnected, "2 2 0")
    check("... nothing twice", table.concat(twice, ", "), "")
    check("... supports to pay for", shared.extra_counts[0]["rail-support"], count(shared, "rail-support"))
    check("... carried and signalled", #shared.warnings + shared.unsignalled, 0)
    check("... in slices", same(plan_with({ connect_levels = "shared" }, 1), shared), true)
    -- (the map along the whole track isn't read at once)
    local planner, curve_lib, many, longest = require("scripts.build.planner"), require("scripts.curve.curve"), {}, 0
    local c = curve_lib.new()
    curve_lib.append(c, { x = -500, y = 1 })
    curve_lib.append(c, { x = 500, y = 1 })
    for x = -459, 461, 40 do for _, thing in ipairs(track_helpers.line(x)) do many[#many + 1] = thing end end
    local job = planner.new_job(c, { [0] = track_helpers.layer(FIELDS) }, nil, track_helpers.surface(many), { valid = true })
    repeat
        local connecting = job.stage == "connect"
        local _, used = planner.step(job, 200)
        if connecting then longest = math.max(longest, used) end
    until job.stage == "signals"
    check("a long line: short steps", longest < 1700 or longest, true)
    -- (the game may drop the ghost of a signal when the support below it is built)
    local ramps, signals, over = 0, 0, {}
    for x = -7, 9, 4 do
        old = track_helpers.line(x)
        for _, thing in ipairs(old) do thing[1] = "elevated-" .. thing[1] end
        for y = -110, 110, 20 do old[#old + 1] = { "rail-support", x, y, 0 } end
        local plan, stands = plan_with({ elevated = false }), {}
        for _, thing in ipairs(old) do
            for _, c in ipairs(thing[1] == "rail-support" and rails.support_cells(0) or {}) do stands[thing[2] + c[1] .. "," .. thing[3] + c[2]] = true end
        end
        ramps = ramps + count(plan, "rail-ramp")
        for _, e in ipairs(plan.entities) do
            for _, c in ipairs(e.name == "rail-support" and rails.support_cells(e.direction) or {}) do stands[e.position.x + c[1] .. "," .. e.position.y + c[2]] = true end
        end
        for _, e in ipairs(plan.entities) do
            if e.rail_layer == "elevated" then
                signals = signals + 1
                if stands[math.floor(e.position.x) .. "," .. math.floor(e.position.y)] then over[#over + 1] = e.position.x .. "," .. e.position.y end
            end
        end
    end
    check("under elevated track: turns, signals up there", ramps > 5 and signals > 5, true)
    check("... none over a support", table.concat(over, " "), "")
end

-- Poles along the track keep off what's there ------------------------------------------

do
    local rails = require("scripts.build.rails")
    local on_track, on_signals, gone, changes, reads, gaps = 0, 0, 0, 0, 0, 0
    for case = 0, 59 do
        -- (a double line across; its signals are where poles may come, and some of them go)
        local x, things = 1 + case * 2, {}
        for i, there in ipairs({ x, x + 8 }) do
            for y = -199, 199, 2 do things[#things + 1] = { "straight-rail", there, y, 0 } end
            for y = -60, 60, 6 do things[#things + 1] = { "rail-signal", i == 2 and there + 1.5 or there - 1.5, y + 0.5, i == 2 and 8 or 0 } end
        end
        local function plan_on(all, budget)
            return helpers.plan({ { x = -90, y = 1 }, { x = 210, y = 1 + case % 7 * 8 } }, {
                [-1] = track_helpers.layer({ idx = -1, direction_of_travel = -1, connect_track = case % 2 == 0 }),
                [0] = { idx = 0, type = "electric-pole", name = "big-electric-pole", quality = "normal", size = 2, offset = 0, spacing = 30, wire_distance = 32,
                    supply = 2, smart = case % 3 == 0 },
                [1] = track_helpers.layer({ idx = 1, connect_track = case % 2 == 0 }),
            }, budget, nil, 2, track_helpers.surface(all))
        end
        local plan = plan_on(things)
        local tiles = {}
        for _, t in ipairs(things) do
            for _, c in ipairs(t[1] == "straight-rail" and rails.cells(t[1], t[4]) or { { 0, 0 } }) do
                tiles[math.floor(t[2] + c[1]) .. "," .. math.floor(t[3] + c[2])] = t[1]
            end
        end
        for _, at in ipairs(plan.removed_at) do
            tiles[math.floor(at.x) .. "," .. math.floor(at.y)] = nil
            gone = gone + 1
        end
        gaps = gaps + plan.gaps
        local poles = {}
        for _, e in ipairs(plan.entities) do
            if e.size == 2 and e.layer == 0 then
                poles[#poles + 1] = string.format("%g,%g", e.position.x, e.position.y)
                local on = {}
                for dx = -1, 0 do for dy = -1, 0 do on[tiles[(e.position.x + dx) .. "," .. (e.position.y + dy)] or 0] = true end end
                if on["straight-rail"] then on_track = on_track + 1 end
                if on["rail-signal"] then on_signals = on_signals + 1 end
            end
        end
        poles = table.concat(poles, " ")
        for _, budget in ipairs({ 1, 200 }) do
            local sliced, of = plan_on(things, budget), {}
            for _, e in ipairs(sliced.entities) do if e.size == 2 and e.layer == 0 then of[#of + 1] = string.format("%g,%g", e.position.x, e.position.y) end end
            if table.concat(of, " ") ~= poles then changes = changes + 1 end
        end
        local read = {}
        for _, c in ipairs(plan.track_read.chunks) do read[c.x .. "," .. c.y] = true end
        if plan.track_read.hash ~= existing_track.hash(track_helpers.surface(things), {}, plan.track_read.chunks) then reads = reads + 1 end
        for _, e in ipairs(plan.entities) do
            if e.layer == 0 and not read[math.floor(e.position.x / 32) .. "," .. math.floor(e.position.y / 32)] then reads = reads + 1 end
        end
    end
    check("poles on track that's there", on_track, 0)
    check("poles on signals that stay", on_signals, 0)
    check("... some signals go", gone > 0, true)
    check("... the same in slices", changes, 0)
    check("... the track around them is what the plan depends on", reads, 0)
    check("... no gaps in the line", gaps, 0)
end

print(string.format("%d/%d checks passed", cases - failures, cases))
os.exit(failures == 0 and 0 or 1)
