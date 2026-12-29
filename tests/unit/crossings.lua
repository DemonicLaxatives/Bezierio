-- Unit tests of signalling crossings (build/crossings.lua) on track laid by hand
-- (build/rail_graph.lua), without the game: what each kind of crossing gets, and on
-- random track the rules themselves, checked by walking it.
-- Usage: lua5.4 tests/unit/crossings.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local graph = require("scripts.build.rail_graph")
local crossings = require("scripts.build.crossings")
local data = require("scripts.build.rail_data")

local cases, failures = 0, 0
local function check(label, got, want)
    cases = cases + 1
    if got ~= want then
        failures = failures + 1
        print(string.format("FAIL %s: got %s, want %s", label, tostring(got), tostring(want)))
    end
end

local TRAIN = 42

--- Lay pieces from a rail end facing `d`: "s" straight on, "l" and "r" a step left and
--- right, "u" a ramp up; "s10" is ten of them.
--- @return integer[] states, table goal
local function lay(g, x, y, d, moves, track, up)
    local states, at = {}, { x = x, y = y, direction = d }
    for move, count in moves:gmatch("(%a)(%d*)") do
        for _ = 1, tonumber(count) or 1 do
            local piece
            if move == "u" then
                piece = data.ramps.up[at.direction]
            else
                local want = (at.direction + ({ s = 0, l = -1, r = 1 })[move]) % 16
                local _, entry = next(data.ends[at.direction])
                for _, ext in ipairs(entry.extensions) do if ext.goal.direction == want then piece = ext end end
            end
            local id = graph.add(g, piece.name, piece.direction, at.x + piece.x, at.y + piece.y, up)
            local goal = { x = at.x + piece.goal.x, y = at.y + piece.goal.y, direction = piece.goal.direction }
            local ends = g.pieces[id].ends
            local side = (ends[1].x == goal.x and ends[1].y == goal.y and ends[1].direction == goal.direction) and 1 or 2
            assert(ends[side].x == goal.x and ends[side].y == goal.y and ends[side].direction == goal.direction, "piece ends")
            if track then g.pieces[id].track, g.pieces[id].forward = track, side end
            states[#states + 1] = graph.state(id, side)
            at = goal
            if move == "u" then up = true end
        end
    end
    return states, at
end

local function yes() return true end

--- A signal at the joint a state leads to.
local function signal(g, state, chain, wired)
    local s = graph.place(g, graph.joint(g, state), false, yes) --[[@as GraphSignal]]
    s.chain, s.wired = chain or false, wired or false
    graph.add_signal(g, s)
    return s
end

local function solve(g, tracks, free, budget)
    for _, t in ipairs(tracks) do
        t.layer, t.on, t.travel, t.train = t.layer or 0, t.on ~= false, t.travel or 1, t.train or TRAIN
    end
    local job = crossings.new(g, tracks)
    for _ = 1, 1e6 do if crossings.step(job, budget or math.huge, free or yes) then return job end end
    error("did not finish")
end

local function at(s) return string.format("%g,%g/%d%s", s.x, s.y, s.direction, s.up and "^" or "") end
--- The signals as a line of text: C chain, N normal, with their places.
local function list(signals)
    local out = {}
    for _, s in ipairs(signals) do out[#out + 1] = (s.chain and "C" or "N") .. at(s.spot) end
    table.sort(out)
    return table.concat(out, " ")
end
local function places(removals)
    local out = {}
    for _, s in ipairs(removals) do out[#out + 1] = at(s.spot) end
    table.sort(out)
    return table.concat(out, " ")
end

--- Two tracks crossing at (1, 1): the planned one eastwards, one there southwards.
local function cross(opts)
    opts = opts or {}
    local g = graph.new()
    local new = lay(g, -40, 1, 4, "s60", 1)
    local old = lay(g, 1, -40, 8, "s60", nil, opts.up)
    return g, new, old
end

-- One-way across track with no signals (both ways)
do
    local g = cross()
    local job = solve(g, { {} })
    -- (the planned: chain before, normal after; the one there: a pair of chains each side)
    check("one-way over two-way", list(job.signals), "C-0.5,-0.5/0 C-0.5,2.5/12 C-0.5,4.5/0 C2.5,-0.5/8 C2.5,4.5/8 N2.5,2.5/12")
    check("no removals", places(job.removals), "")
    check("nothing unsignalled", #job.unsignalled, 0)
end

-- Nothing crosses, another level, crossings off
do
    local g = graph.new()
    lay(g, -40, 1, 4, "s60", 1)
    lay(g, -40, 5, 4, "s60")
    check("beside each other", #solve(g, { {} }).signals, 0)
    check("under elevated track", #solve((cross({ up = true })), { {} }).signals, 0)
    check("turned off", #solve((cross()), { { on = false } }).signals, 0)
end

-- The other's signals make it one-way; those by the crossing are used again
do
    local g, _, old = cross()
    signal(g, old[10])
    signal(g, old[50])
    check("one-way over one-way", list(solve(g, { {} }).signals), "C-0.5,-0.5/0 C-0.5,2.5/12 N-0.5,3.5/0 N2.5,2.5/12")
    signal(g, old[20]) -- (just before the crossing)
    signal(g, old[22], true) -- (just after it)
    local job = solve(g, { {} })
    check("signals there already", list(job.signals), "C-0.5,-0.5/0 C-0.5,2.5/12 C-0.5,3.5/0 N2.5,2.5/12")
    check("... all kept", places(job.removals), "")
end

-- Travel backwards and both ways
do
    local g, _, old = cross()
    signal(g, old[10])
    check("backwards", list(solve(g, { { travel = -1 } }).signals), "C-0.5,-2.5/0 C2.5,-0.5/4 N-0.5,-0.5/4 N-0.5,2.5/0")
    g, _, old = cross()
    signal(g, old[10])
    check("both ways", list(solve(g, { { travel = 0 } }).signals):gsub("[^CN]", ""), "CCCCCN")
end

-- Needless signals go: just before the entry, and within a train's length after the exit
do
    local g, _, old = cross()
    signal(g, old[2])
    local before = signal(g, old[17])
    local after = signal(g, old[30])
    signal(g, old[50])
    local job = solve(g, { {} })
    check("needless ones removed", places(job.removals), at(before) .. " " .. at(after))
    check("... so the exit is a normal signal", list(job.signals), "C-0.5,-0.5/0 C-0.5,2.5/12 N-0.5,3.5/0 N2.5,2.5/12")
    check("... each says what stands in for it", #job.removals[1].instead + #job.removals[2].instead, 2)
    after.wired = true
    job = solve(g, { {} })
    check("wired: stays", places(job.removals), at(before))
    check("... and the exit is a chain signal", list(job.signals), "C-0.5,-0.5/0 C-0.5,2.5/12 C-0.5,3.5/0 N2.5,2.5/12")
end

-- One standing where the new track goes: it goes first, its twin too
do
    local g = graph.new()
    local old = lay(g, 1, -40, 8, "s60")
    signal(g, old[20])
    signal(g, graph.back(old[21]))
    lay(g, -40, 1, 4, "s60", 1)
    local job = solve(g, { {} })
    check("in the way: both of the pair", #job.removals, 2)
    check("... before the track", job.removals[1].first and job.removals[2].first, true)
    check("... and the track stays two-way", list(job.signals), "C-0.5,-0.5/0 C-0.5,2.5/12 C-0.5,4.5/0 C2.5,-0.5/8 C2.5,4.5/8 N2.5,2.5/12")
end

-- One guarding another crossing stays
do
    local g, _, old = cross()
    lay(g, -40, 27, 4, "s60")
    signal(g, old[2])
    local guard = signal(g, old[32]) -- (just before the other crossing)
    local job = solve(g, { {} })
    check("another crossing's signal stays", places(job.removals), "")
    check("... the exit is a chain signal", list(job.signals), "C-0.5,-0.5/0 C-0.5,2.5/12 C-0.5,3.5/0 N2.5,2.5/12")
    check("... and it's as it was", guard.chain, false)
end

-- A pair goes or stays together
do
    local g, _, old = cross()
    local a = signal(g, old[30])
    local b = signal(g, graph.back(old[31]))
    check("a pair is at one joint", at(a) .. " " .. at(b), "-0.5,19.5/0 2.5,20.5/8")
    local removals = solve(g, { {} }).removals
    check("two-way: both go", #removals, 2)
    for i, one in ipairs(removals) do
        check("... only once both new ones stand (" .. i .. ")", places({ { spot = one.instead[1] }, { spot = one.instead[2] or one.instead[1] } }), "-0.5,4.5/0 2.5,4.5/8")
    end
    b.wired = true
    check("... or neither", #solve(g, { {} }).removals, 0)
end

-- Double track over double track: a chain signal between where one fits
do
    local g = graph.new()
    lay(g, -40, 1, 4, "s60", 1)
    lay(g, -40, 7, 4, "s60", 2)
    local down, up = lay(g, 1, -40, 8, "s60"), lay(g, 7, 48, 0, "s60")
    signal(g, down[5])
    signal(g, up[5])
    local job = solve(g, { {}, { travel = -1 } })
    -- (each of the four tracks: chain, chain between, normal)
    check("double over double", list(job.signals):gsub("[^CN]", ""), ("C"):rep(8) .. ("N"):rep(4))
end

-- A track crossing itself: a loop round and over
do
    local g = graph.new()
    lay(g, 1, 40, 0, "s20" .. ("l"):rep(12) .. "s30", 1)
    local signals = list(solve(g, { {} }).signals)
    check("over itself", signals:gsub("[^CN]", ""), "CCNN")
end

-- A switch before the crossing with no room between: chain signals on every way in
do
    local g = graph.new()
    lay(g, -40, 1, 4, "s60", 1)
    local main = lay(g, 1, -40, 8, "s60")
    local branch = lay(g, 1, 40, 0, "s16r4")
    signal(g, main[2])
    assert(#branch > 0)
    local job = solve(g, { {} })
    check("a switch by it: all of it signalled", #job.unsignalled, 0)
end

-- No room anywhere: marked
do
    local g = graph.new()
    lay(g, -160, 1, 4, "s160", 1)
    lay(g, 1, -160, 8, "s160")
    local job = solve(g, { {} }, function() return false end)
    check("no room: no signals", #job.signals, 0)
    check("... one mark", #job.unsignalled, 1)
    -- (the track ends before the search gives up: a train standing there has no signal before it)
    g = graph.new()
    lay(g, -40, 1, 4, "s60", 1)
    lay(g, 1, -48, 8, "s50")
    local function own_only(_, foreign) return not foreign end
    check("no room up to the end of the track: a mark", #solve(g, { {} }, own_only).unsignalled, 1)
    g = graph.new()
    lay(g, -40, 1, 4, "s60", 1)
    lay(g, 1, -10, 8, "s12")
    check("... not where no train fits", #solve(g, { {} }, own_only).unsignalled, 0)
    g = cross({ up = true })
    graph.add_legacy(g, { x = 21, y = 1 })
    graph.add_legacy(g, { x = 21, y = 1 }) -- (chunks are read with a margin)
    graph.add_legacy(g, { x = 1, y = 31 })
    check("old rails: a mark", #solve(g, { {} }).unsignalled, 1)
end

-- A yard: tracks side by side with no signals and no room for any. It's marked, and
-- however long the way to the ends is, no step takes much longer than it may.
do
    for _, n in ipairs({ 2, 12 }) do
        local g = graph.new()
        lay(g, -200, 1, 4, "s200", 1)
        for i = 0, n - 1 do lay(g, 1 + 2 * i, -200, 8, "s200") end
        local job, longest = crossings.new(g, { { on = true, travel = 1, train = TRAIN } }), 0
        for _ = 1, 1e6 do
            local done, used = crossings.step(job, 1, yes)
            longest = math.max(longest, used)
            if done then break end
        end
        check("a yard of " .. n .. ": done", job.stage, "done")
        check("... marked", #job.unsignalled >= 1, true)
        check("... no long steps: " .. longest, longest < 3000, true)
        check("... little work: " .. g.work, g.work < 50000 * n, true)
    end
    -- (looking for what crosses a piece costs what there is to look at)
    local function cost(n)
        local g = graph.new()
        local id = graph.parts(lay(g, 1, 1, 8, "s1")[1])
        for i = 1, n do lay(g, 1 + 2 * (i % 5), 3 + 2 * math.floor(i / 5), 4, "s1") end
        local before = g.work
        graph.crossings(g, id)
        return g.work - before
    end
    check("more rails nearby cost more", cost(20) > cost(0), true)
end

-- Through the planner: signals every so many wagons keep out of the way of a crossing's
do
    local function layer(fields)
        local l = {
            idx = 0, type = "straight-rail", name = "rail", quality = "normal", size = 2, offset = 0, priority = 1, direction_of_travel = 1,
            signal_spacing = 1, signal_name = "rail-signal", signal_item = "rail-signal", chain_signal_name = "rail-chain-signal", chain_signal_item = "rail-chain-signal",
        }
        for k, v in pairs(fields or {}) do l[k] = v end
        return { [0] = l }
    end
    -- (a loop that crosses its own start, with room for a train on it)
    local loop = { { x = -80, y = 1 }, { x = 60, y = 1 }, { x = 120, y = -50 }, { x = 60, y = -110 }, { x = 1, y = -50 }, { x = 1, y = 80 } }
    local function signals(plan)
        local c, n = {}, {}
        for _, e in ipairs(plan.entities) do
            if e.name == "rail-chain-signal" then c[#c + 1] = e elseif e.name == "rail-signal" then n[#n + 1] = e end
        end
        return c, n
    end
    local plan = helpers.plan(loop, layer())
    local chains, normal = signals(plan)
    check("over itself: two chain signals", #chains, 2)
    check("... and the others", #normal > 20, true)
    check("... counted", plan.extra_counts[0]["rail-chain-signal"] .. " " .. plan.extra_counts[0]["rail-signal"], #chains .. " " .. #normal)
    local near = 0
    for _, c in ipairs(chains) do
        for _, n in ipairs(normal) do
            if (n.position.x - c.position.x) ^ 2 + (n.position.y - c.position.y) ^ 2 < 5 ^ 2 then near = near + 1 end
        end
    end
    check("... none needless right by them", near <= 2, true)
    local sliced = helpers.plan(loop, layer(), 7)
    local same = #sliced.entities == #plan.entities
    for i, e in ipairs(plan.entities) do
        local o = sliced.entities[i] or { position = {} }
        if o.name ~= e.name or o.position.x ~= e.position.x or o.position.y ~= e.position.y then same = false end
    end
    check("... the same in slices", same, true)
    check("without spacing: only the crossing's", #select(1, signals(helpers.plan(loop, layer({ signal_spacing = 0 })))) + #select(2, signals(helpers.plan(loop, layer({ signal_spacing = 0 })))), 4)
    check("turned off: none", #(signals(helpers.plan(loop, layer({ signal_crossings = false })))), 0)
    -- (a closed loop, its ends joined not far after or before the place it crosses itself:
    -- after a normal signal there's room for a train there too)
    for _, start in ipairs({ -25, -15, 9, 19, 29, 39 }) do
        for _, travel in ipairs({ 1, -1 }) do
            local around = helpers.plan({ { x = start, y = 1 }, { x = 120, y = 1 }, { x = 120, y = -100 }, { x = 1, y = -100 }, { x = 1, y = 100 }, { x = -100, y = 100 }, { x = -100, y = 1 } },
                layer({ signal_spacing = 2, direction_of_travel = travel }), nil, true)
            local joints, length, found = {}, 0, {}
            for _, e in ipairs(around.entities) do
                if e.track then
                    local x, y = e.track.to.x - e.track.from.x, e.track.to.y - e.track.from.y
                    local far = math.sqrt(x ^ 2 + y ^ 2)
                    length = length + far
                    joints[#joints + 1] = { x = e.track.to.x, y = e.track.to.y, along = length, tx = travel * x / far, ty = travel * y / far }
                end
            end
            for _, e in ipairs(around.entities) do
                if e.name:find("signal") then
                    local best, along = math.huge, 0
                    -- (the nearest one of track going its way: a signal at 0 is for trains southwards)
                    local a = e.direction * math.pi / 8
                    for _, j in ipairs(joints) do
                        local d = (j.x - e.position.x) ^ 2 + (j.y - e.position.y) ^ 2
                        if d < best and j.ty * math.cos(a) - j.tx * math.sin(a) > 0.7 then best, along = d, j.along end
                    end
                    found[#found + 1] = { along = travel * along, chain = e.name == "rail-chain-signal" }
                end
            end
            table.sort(found, function(a, b) return a.along < b.along end)
            local exits, shortest = 0, math.huge
            for i, one in ipairs(found) do
                local before, after = found[i - 1] or found[#found], found[i + 1] or found[1]
                if before.chain and not one.chain then
                    exits, shortest = exits + 1, math.min(shortest, (after.along - one.along) % length)
                end
            end
            -- (a signal's joint is known to a few tiles)
            check("loop from " .. start .. ", travel " .. travel .. ": room after the crossing", exits > 0 and shortest > TRAIN - 5, true)
        end
    end
    -- (every joint's pair is whole on track used both ways)
    local both = signals(helpers.plan(loop, layer({ direction_of_travel = 0 })))
    check("both ways: pairs of chain signals", #both > 4 and #both % 2 == 0, true)
end

-- Reading the map: a force merged into another meanwhile, and changes that even out
do
    local existing_track = require("scripts.build.existing_track")
    local gone = { surface = { valid = true }, force = { valid = false }, read = {}, chunks = {}, hash = 0, found = false }
    local spot = { x = 0.5, y = 0.5, direction = 0, chain = false, wired = false }
    check("a force that's gone: nothing to ask", existing_track.fits(gone, "rail-signal", spot), true)

    defines = { rail_layer = { ground = 0, elevated = 1 } }
    --- A surface with these on it: {type, x, y, direction}.
    local function surface_with(things)
        local list = {}
        for i, s in ipairs(things) do
            list[i] = {
                type = s[1], position = { x = s[2], y = s[3] }, direction = s[4] or 0, rail_layer = 0,
                to_be_upgraded = function() return false end, get_wire_connectors = function() return {} end,
            }
        end
        return {
            valid = true,
            find_entities_filtered = function(filter)
                local out, a, b = {}, filter.area[1], filter.area[2]
                for _, e in ipairs(list) do
                    local p = e.position
                    for _, kind in ipairs(p.x >= a[1] and p.x <= b[1] and p.y >= a[2] and p.y <= b[2] and filter.type or {}) do
                        if e.type == kind then out[#out + 1] = e end
                    end
                end
                return out
            end,
        }
    end
    local function hash(...) return existing_track.hash(surface_with({ ... }), {}, { { x = 0, y = 0 } }) end
    local n, c, s = "rail-signal", "rail-chain-signal", "straight-rail"
    check("the same in any order", hash({ n, 1.5, 2.5 }, { s, 5, 7 }) == hash({ s, 5, 7 }, { n, 1.5, 2.5 }), true)
    check("two signals changing kinds", hash({ n, 1.5, 2.5 }, { c, 9.5, 2.5 }) ~= hash({ c, 1.5, 2.5 }, { n, 9.5, 2.5 }), true)
    check("two rails moving apart", hash({ s, 5, 7 }, { s, 5, 11 }) ~= hash({ s, 5, 5 }, { s, 5, 13 }), true)
    check("two turning opposite ways", hash({ s, 5, 7, 2 }, { s, 5, 11, 2 }) ~= hash({ s, 5, 7, 0 }, { s, 5, 11, 4 }), true)

    -- (long tracks on the map are read a few chunks a step, and the plan is the same)
    local things = {}
    for i = 0, 3 do
        for y = -599, 599, 2 do things[#things + 1] = { s, 1 + 6 * i, y } end
        things[#things + 1] = { n, -0.5 + 6 * i, -150.5 }
    end
    local surface, plans = surface_with(things), {}
    for i, budget in ipairs({ math.huge, 1 }) do
        local g = graph.new(existing_track.new(surface, { valid = true }))
        lay(g, -40, 1, 4, "s60", 1)
        local job, most = crossings.new(g, { { on = true, travel = 1, train = TRAIN } }), 0
        for _ = 1, 1e6 do
            local before = #g.world.chunks
            local done = crossings.step(job, budget, yes)
            most = math.max(most, #g.world.chunks - before)
            if done then break end
        end
        plans[i] = list(job.signals) .. places(job.removals)
        if budget == 1 then check("chunks read in a step: " .. most, most <= 4, true) end
        check("... all read in the end", #g.world.chunks > 10, true)
    end
    check("... the same plan", plans[2], plans[1])
    check("... with signals", #plans[1] > 50, true)
    defines = nil
end

-- The rules, on random track --------------------------------------------------------

--- What stands after a build: what's there, less the removed, with the new ones.
local function apply(g, job)
    for _, r in ipairs(job.removals) do g.signals[graph.key(r.spot)] = nil end
    for _, s in ipairs(job.signals) do
        local there = g.signals[graph.key(s.spot)]
        g.signals[graph.key(s.spot)] = { x = s.spot.x, y = s.spot.y, direction = s.spot.direction, up = s.spot.up, chain = s.chain, wired = there and there.wired or false }
    end
    local signals = g.signals
    g.signals, g.signal_tiles = {}, {}
    for _, s in pairs(signals) do graph.add_signal(g, s) end
    for _, p in ipairs(g.pieces) do p.crosses = nil end
end

--- Every signal first met from a state, going one way: {signal, distance from the start,
--- the state before it}.
local function first_signals(g, runs, state, step)
    local found, seen, stack = {}, { [state] = true }, { { state, 0 } }
    while stack[1] do
        local s, far = table.unpack(table.remove(stack))
        for _, other in ipairs(step(g, s)) do
            local lead = step == graph.after and s or other
            local met = graph.signal(g, graph.joint(g, lead))
            if runs[other] == false then
                -- (no train goes there)
            elseif met then
                found[#found + 1] = { met, far, lead }
            elseif not seen[other] then
                seen[other] = true
                stack[#stack + 1] = { other, far + g.pieces[(graph.parts(other))].length }
            end
        end
    end
    return found
end

--- What stands in for a removed signal, each once.
local function spots_of(removal)
    local out, seen = {}, {}
    for _, spot in ipairs(removal.instead) do
        if not seen[spot] then out[#out + 1] = { spot = spot } end
        seen[spot] = true
    end
    return out
end

local function random_moves(r, n)
    local out = {}
    while n > 0 do
        local k = math.min(n, r.int(1, 8))
        local move = ({ "s", "s", "l", "r" })[r.int(1, 4)]
        out[#out + 1] = move .. (move == "s" and k or math.min(k, 4))
        n = n - k
    end
    return table.concat(out)
end

local r = helpers.rng(20261227)
local crossed, made, removed, unsettled = 0, 0, 0, 0
for case = 1, 500 do
    local g = graph.new()
    local tracks = {}
    -- (what's there first: signals of it can be where the planned track goes)
    for _ = 1, r.int(1, 3) do
        local one_way, gap = r.int(0, 2) > 0, r.int(3, 25)
        local states = lay(g, 1 + r.int(-15, 15) * 2, -60, 8, random_moves(r, 60))
        for i, state in ipairs(states) do
            if i % gap == 0 and i < #states and graph.place(g, graph.joint(g, state), false, yes) then
                local wired, chain = r.int(1, 8) == 1, r.int(1, 4) == 1
                if one_way then
                    signal(g, state, chain, wired)
                else
                    local one, other = graph.place(g, graph.joint(g, state), true, yes)
                    if one and other then
                        one.chain, one.wired, other.chain = chain, wired, chain
                        graph.add_signal(g, one)
                        graph.add_signal(g, other)
                    end
                end
            end
        end
    end
    for t = 1, r.int(1, 2) do
        tracks[t] = { travel = r.int(-1, 1) }
        lay(g, -60 + r.int(0, 5) * 2, 1 + r.int(-6, 6) * 2, 4, random_moves(r, 60), t)
    end
    if helpers.take() then
        local faults = {}
        local function fault(what, ...) faults[#faults + 1] = string.format(what, ...) end
        local sliced = solve(helpers.deepcopy(g), helpers.deepcopy(tracks), nil, 1)
        local before = {}
        for key in pairs(g.signals) do before[key] = true end
        local job = solve(g, tracks)
        if list(sliced.signals) .. places(sliced.removals) ~= list(job.signals) .. places(job.removals) then fault("not the same in slices") end
        made, removed = made + #job.signals, removed + #job.removals
        for _, s in ipairs(job.signals) do
            local there = g.signals[graph.key(s.spot)]
            if there and there.chain and not s.chain then fault("chain signal %s made normal", at(s.spot)) end
        end
        for _, s in ipairs(job.removals) do
            if s.spot.wired then fault("wired %s removed", at(s.spot)) end
            -- (both of a pair wait for the same new ones)
            local twin = graph.twin(g, s.spot)
            for _, other in ipairs(job.removals) do
                if other.spot == twin and places(spots_of(s)) ~= places(spots_of(other)) then fault("%s and its twin removed for different ones", at(s.spot)) end
            end
        end
        local runs = job.runs
        apply(g, job)
        for _, c in ipairs(job.chosen) do
            local id, side = graph.parts(c.state)
            -- (one there before, with no room beside it, has none)
            if c.paired and not c.dropped and not graph.signal(g, graph.turned(c.at)) and runs[graph.state(id, 3 - side)]
                and #job.unsignalled == 0 and not before[graph.key(job.spots[graph.key(c.at)])] then
                fault("half a pair at %s", at(job.spots[graph.key(c.at)]))
            end
        end
        for i, p in ipairs(g.pieces) do
            for _, under in ipairs(p.track and graph.under(g, i) or {}) do
                if not under.wired and not (graph.twin(g, under) or {}).wired then fault("%s stands in the way", at(under)) end
            end
        end
        for _, id in ipairs(#job.unsignalled == 0 and job.list or {}) do
            crossed = crossed + 1
            for side = 1, 2 do
                local state = graph.state(id, side)
                for _, met in ipairs(runs[state] and first_signals(g, runs, state, graph.before) or {}) do
                    if not met[1].chain then fault("normal signal %s before a crossing", at(met[1])) end
                end
                for _, met in ipairs(runs[state] and first_signals(g, runs, state, graph.after) or {}) do
                    for _, other in ipairs(not met[1].chain and graph.after(g, met[3]) or {}) do
                        for _, next_one in ipairs(runs[other] ~= false and first_signals(g, runs, other, graph.after) or {}) do
                            local far = next_one[2] + g.pieces[(graph.parts(other))].length
                            if far < TRAIN then fault("no train fits after %s", at(met[1])) end
                        end
                    end
                end
            end
        end
        local again = solve(g, tracks)
        -- (a signal that goes last, once its stand-ins are up, can leave a better place
        -- free for the next build: not checked either)
        local freed, better, changes = {}, false, {}
        for _, s in ipairs(job.removals) do freed[math.floor(s.spot.x) .. "," .. math.floor(s.spot.y)] = true end
        for _, s in ipairs(again.signals) do
            local there = g.signals[graph.key(s.spot)]
            if not there or there.chain ~= s.chain then
                changes[#changes + 1] = at(s.spot)
                if freed[math.floor(s.spot.x) .. "," .. math.floor(s.spot.y)] then better = true end
            end
        end
        for _, s in ipairs(again.removals) do changes[#changes + 1] = at(s.spot) .. " goes" end
        -- (nor where tracks that join have signals that contradict, till the new ones
        -- settle which way trains go)
        local settled = false
        for state, way in pairs(again.runs) do if runs[state] ~= nil and runs[state] ~= way then settled = true end end
        if settled then unsettled = unsettled + 1 end
        if changes[1] and not better and not settled then fault("again: %s", table.concat(changes, ", ")) end
        check("random track " .. case, table.concat(faults, "; "), "")
    else
        cases = cases + 1
    end
end
if not helpers.sharded then check("random track crosses", crossed > 500 and made > 1000 and removed > 50 and unsettled < 50, true) end

print(string.format("%d/%d checks passed", cases - failures, cases))
os.exit(failures == 0 and 0 or 1)
