-- Track laid by hand for the unit tests of crossings and connections: pieces and signals in
-- a rail graph, and a surface to read them from. Load after helpers.lua.
local graph = require("scripts.build.rail_graph")
local data = require("scripts.build.rail_data")
local crossings = require("scripts.build.crossings")

local lib = {}

--- Lay pieces from a rail end facing `d`: "s" straight on, "l" and "r" a step left and
--- right, "u" a ramp up; "s10" is ten of them.
--- @return integer[] states, table goal
function lib.lay(g, x, y, d, moves, track, up)
    local states, at = {}, { x = x, y = y, direction = d }
    for move, count in moves:gmatch("(%a)(%d*)") do
        for _ = 1, tonumber(count) or 1 do
            local piece
            if move == "u" then
                piece = data.ramps.up[at.direction]
            elseif move == "d" then
                piece, up = data.ramps.down[at.direction], nil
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

--- A signal at the joint a state leads to.
function lib.signal(g, state, chain, wired)
    local s = graph.place(g, graph.joint(g, state), false, function() return true end) --[[@as GraphSignal]]
    s.chain, s.wired = chain or false, wired or false
    graph.add_signal(g, s)
    return s
end

-- (what existing_track.lua uses of the game's constants)
defines = { rail_layer = { ground = 0, elevated = 1 }, build_check_type = { manual_ghost = 0, blueprint_ghost = 1 } }

--- A surface with these on it: {type, x, y, direction, elevated (signals)}.
function lib.surface(things)
    local list = {}
    for i, s in ipairs(things) do
        list[i] = {
            type = s[1], position = { x = s[2], y = s[3] }, direction = s[4] or 0, rail_layer = s[5] and 1 or 0,
            to_be_upgraded = function() return false end, get_wire_connectors = function() return {} end,
        }
    end
    return {
        valid = true,
        can_place_entity = function() return true end,
        find_entities_filtered = function(filter)
            local out, at, r = {}, filter.position, filter.radius
            local a, b = (filter.area or { { at[1] - r, at[2] - r } })[1], (filter.area or { [2] = { at[1] + r, at[2] + r } })[2]
            for _, e in ipairs(filter.ghost_name and {} or list) do
                local p = e.position
                for _, kind in ipairs(p.x >= a[1] and p.x <= b[1] and p.y >= a[2] and p.y <= b[2] and (filter.type or { filter.name }) or {}) do
                    if e.type == kind then out[#out + 1] = e end
                end
            end
            return out
        end,
    }
end

--- A train's length (tiles) in these tests.
lib.TRAIN = 42
local TRAIN = lib.TRAIN

local function yes() return true end

function lib.solve_crossings(g, tracks, free, budget)
    for _, t in ipairs(tracks) do
        t.layer, t.on, t.travel, t.train = t.layer or 0, t.on ~= false, t.travel or 1, t.train or TRAIN
    end
    local job = crossings.new(g, tracks)
    for _ = 1, 1e6 do if crossings.step(job, budget or math.huge, free or yes) then return job end end
    error("did not finish")
end

local function at(s) return string.format("%g,%g/%d%s", s.x, s.y, s.direction, s.up and "^" or "") end
lib.at = at
--- The signals as a line of text: C chain, N normal, with their places.
function lib.list(signals)
    local out = {}
    for _, s in ipairs(signals) do out[#out + 1] = (s.chain and "C" or "N") .. at(s.spot) end
    table.sort(out)
    return table.concat(out, " ")
end
function lib.places(removals)
    local out = {}
    for _, s in ipairs(removals) do out[#out + 1] = at(s.spot) end
    table.sort(out)
    return table.concat(out, " ")
end

--- What stands after a build: what's there, less the removed, with the new ones.
function lib.apply(g, job)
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

function lib.random_moves(r, n)
    local out = {}
    while n > 0 do
        local k = math.min(n, r.int(1, 8))
        local move = ({ "s", "s", "l", "r" })[r.int(1, 4)]
        out[#out + 1] = move .. (move == "s" and k or math.min(k, 4))
        n = n - k
    end
    return table.concat(out)
end

--- One to three tracks to lay others across, from north to south, with some signals.
function lib.random_existing(g, r, up)
    for _ = 1, r.int(1, 3) do
        local one_way, gap = r.int(0, 2) > 0, r.int(3, 25)
        local states = lib.lay(g, 1 + r.int(-15, 15) * 2, -60, 8, lib.random_moves(r, 60), nil, up)
        for i, state in ipairs(states) do
            if i % gap == 0 and i < #states and graph.place(g, graph.joint(g, state), false, yes) then
                local wired, chain = r.int(1, 8) == 1, r.int(1, 4) == 1
                if one_way then
                    lib.signal(g, state, chain, wired)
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
end

--- The new signals that do nothing (the game says "Cannot divide segments" on them: both
--- sides are in one block, joined by another way without a signal, or by a crossing), and
--- those next to a chain signal on plain track with no room for a train between.
--- @param before table<integer, true>  # the keys of the signals that were there
--- @return string[]
function lib.needless(g, job, before)
    local up, out, new = {}, {}, {}
    for _, s in ipairs(job.signals) do new[graph.key(s.spot)] = not before[graph.key(s.spot)] or nil end
    local function root(i)
        while up[i] do i = up[i] end
        return i
    end
    local function join(a, b)
        a, b = root(a), root(b)
        if a ~= b then up[a] = b end
    end
    local function each_state(what)
        for id, p in ipairs(g.pieces) do
            for side = 1, p.gone and 0 or 2 do what(id, graph.state(id, side), graph.joint(g, graph.state(id, side))) end
        end
    end
    each_state(function(id, state, e)
        for _, other in ipairs(graph.crossings(g, id)) do join(id, other) end
        if graph.signal(g, e) or graph.signal(g, graph.turned(e)) then return end
        for _, other in ipairs(graph.after(g, state)) do join(id, (graph.parts(other))) end
    end)
    each_state(function(id, state, e)
        local signal = graph.signal(g, e)
        if not signal then return end
        local others, far = graph.after(g, state), 0
        if new[graph.key(signal)] and others[1] and root(id) == root((graph.parts(others[1]))) then out[#out + 1] = at(signal) .. " divides nothing" end
        while signal.chain and #others == 1 and #graph.before(g, others[1]) == 1 do
            local piece = graph.parts(others[1])
            far = far + g.pieces[piece].length
            if graph.crossings(g, piece)[1] or far >= TRAIN then break end
            local next_one = graph.signal(g, graph.joint(g, others[1]))
            if next_one then
                if next_one.chain and new[graph.key(signal)] and new[graph.key(next_one)] then out[#out + 1] = at(signal) .. " right before " .. at(next_one) end
                break
            end
            others = graph.after(g, others[1])
        end
    end)
    return out
end

--- Check a crossings job by the rules, and against what stands after building it (in `g`
--- from then on).
--- @return string faults, {crossed: integer, unsettled: integer}
function lib.check_rules(g, job, tracks)
    local faults, before, counts = {}, {}, { crossed = 0, unsettled = 0 }
    local function fault(what, ...) faults[#faults + 1] = string.format(what, ...) end
    for key in pairs(g.signals) do before[key] = true end
    for _, s in ipairs(job.signals) do
        local there = g.signals[graph.key(s.spot)]
        if there and there.chain and not s.chain then fault("chain signal %s made normal", at(s.spot)) end
    end
    for _, s in ipairs(job.removals) do
        if s.spot.wired then fault("wired %s removed", at(s.spot)) end
        -- (both of a pair wait for the same new ones)
        local twin = graph.twin(g, s.spot)
        for _, other in ipairs(job.removals) do
            if other.spot == twin and lib.places(spots_of(s)) ~= lib.places(spots_of(other)) then fault("%s and its twin removed for different ones", at(s.spot)) end
        end
    end
    local runs = job.runs
    lib.apply(g, job)
    for _, what in ipairs(lib.needless(g, job, before)) do faults[#faults + 1] = what end
    for _, c in ipairs(job.chosen) do
        local id, side = graph.parts(c.state)
        -- (one there before, with no room beside it, has none)
        if c.paired and not c.dropped and not graph.signal(g, graph.turned(c.at)) and runs[graph.state(id, 3 - side)]
            and #job.unsignalled == 0 and not before[graph.key(job.spots[graph.key(c.at)])] then
            fault("half a pair at %s", at(job.spots[graph.key(c.at)]))
        end
    end
    for i, p in ipairs(g.pieces) do
        for _, under in ipairs(p.track and graph.under(g, p) or {}) do
            if not under.wired and not (graph.twin(g, under) or {}).wired then fault("%s stands in the way", at(under)) end
        end
    end
    for _, id in ipairs(#job.unsignalled == 0 and job.list or {}) do
        counts.crossed = counts.crossed + 1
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
    local again = lib.solve_crossings(g, tracks)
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
    if settled then counts.unsettled = 1 end
    if changes[1] and not better and not settled then fault("again: %s", table.concat(changes, ", ")) end
    return table.concat(faults, "; "), counts
end

--- A rail layer that connects, with these fields too.
function lib.layer(fields)
    local layer = {
        idx = 0, type = "straight-rail", name = "rail", quality = "normal", size = 2, offset = 0, priority = 1, direction_of_travel = 1,
        signal_spacing = 1, signal_name = "rail-signal", signal_item = "rail-signal", chain_signal_name = "rail-chain-signal", chain_signal_item = "rail-chain-signal",
        connect_track = true,
    }
    for k, v in pairs(fields or {}) do layer[k] = v end
    return layer
end

--- A straight track from north to south on the map at x, one way (or both).
function lib.line(x, both)
    local things = {}
    for y = -99, 99, 2 do things[#things + 1] = { "straight-rail", x, y } end
    if not both then
        for _, y in ipairs({ -60.5, 61.5 }) do things[#things + 1] = { "rail-signal", x - 1.5, y } end
    end
    return things
end

return lib
