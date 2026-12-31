-- Unit tests of signalling crossings (build/crossings.lua) on track laid by hand
-- (build/rail_graph.lua), without the game: what each kind of crossing gets, and on
-- random track the rules themselves, checked by walking it.
-- Usage: lua5.4 tests/unit/crossings.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local graph = require("scripts.build.rail_graph")
local crossings = require("scripts.build.crossings")
local track_helpers = dofile(helpers.repo .. "/tests/unit/track_helpers.lua")
local lay, signal, solve = track_helpers.lay, track_helpers.signal, track_helpers.solve_crossings
local at, list, places, TRAIN = track_helpers.at, track_helpers.list, track_helpers.places, track_helpers.TRAIN

local cases, failures = 0, 0
local function check(label, got, want)
    cases = cases + 1
    if got ~= want then
        failures = failures + 1
        print(string.format("FAIL %s: got %s, want %s", label, tostring(got), tostring(want)))
    end
end



local function yes() return true end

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

-- Two crossings on a two-way track, no train fits between: one pair there, not two
do
    local function pairs_between(gap)
        local g = graph.new()
        lay(g, -40, 1, 4, "s60", 1)
        lay(g, -40, 1 + gap, 4, "s60", 2)
        lay(g, 1, -60, 8, "s80")
        local n = 0
        for _, s in ipairs(solve(g, { {}, {} }).signals) do if s.twin and s.spot.y > 1 and s.spot.y < 1 + gap then n = n + 1 end end
        return n / 2
    end
    check("two crossings near each other: one pair between", pairs_between(20), 1)
    check("... room for a train: two", pairs_between(60), 2)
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

    local function hash(...) return existing_track.hash(track_helpers.surface({ ... }), {}, { { x = 0, y = 0 } }) end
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
    local surface, plans = track_helpers.surface(things), {}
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
end

-- The rules, on random track --------------------------------------------------------

local r = helpers.rng(20261227)
local crossed, made, removed, unsettled = 0, 0, 0, 0
for case = 1, 500 do
    local g = graph.new()
    local tracks = {}
    -- (what's there first: signals of it can be where the planned track goes)
    track_helpers.random_existing(g, r)
    for t = 1, r.int(1, 2) do
        tracks[t] = { travel = r.int(-1, 1) }
        lay(g, -60 + r.int(0, 5) * 2, 1 + r.int(-6, 6) * 2, 4, track_helpers.random_moves(r, 60), t)
    end
    if helpers.take() then
        local faults = {}
        local function fault(what, ...) faults[#faults + 1] = string.format(what, ...) end
        local sliced = solve(helpers.deepcopy(g), helpers.deepcopy(tracks), nil, 1)
        local job = solve(g, tracks)
        if list(sliced.signals) .. places(sliced.removals) ~= list(job.signals) .. places(job.removals) then fault("not the same in slices") end
        made, removed = made + #job.signals, removed + #job.removals
        local counts
        faults[#faults + 1], counts = track_helpers.check_rules(g, job, tracks)
        crossed, unsettled = crossed + counts.crossed, unsettled + counts.unsettled
        check("random track " .. case, table.concat(faults, "; "), "")
    else
        cases = cases + 1
    end
end
if not helpers.sharded then check("random track crosses", crossed > 500 and made > 1000 and removed > 50 and unsettled < 50, true) end

print(string.format("%d/%d checks passed", cases - failures, cases))
os.exit(failures == 0 and 0 or 1)
