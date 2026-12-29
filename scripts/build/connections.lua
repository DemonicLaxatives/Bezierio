--- Connections between planned track and the track that's there: turns to and from each
--- one it crosses, every way trains go on both. Works on a RailGraph (rail_graph.lua), as
--- a resumable job of plain data.
---
--- Where a planned track crosses another is a meeting. Both tracks have legs there: rail
--- ends up to LEG tiles before and after it. A turn goes from a leg where trains come to
--- one of the other track where they leave.
---
--- Built and planned again, it comes out the same: turns that are there are used as they
--- are, and aren't track to connect to themselves (see `skipped`).
local graph = require("scripts.build.rail_graph")
local directions = require("scripts.build.travel")
local turns = require("scripts.build.turns")
local heaps = require("scripts.build.heap")

local lib = {}

--- How far from a meeting (tiles) a turn may leave and join, and track is followed to
--- tell what it is.
lib.LEG = 40
--- Searches for a turn when pieces of the ones found don't fit.
lib.TRIES = 3
--- The longest way there already that's taken for a turn (tiles).
local ROUTE = 80
--- Work units for asking whether a piece fits.
local FITS_COST = 5

--- @class ConnectTrack  # a planned track; its pieces are in the graph
--- @field on boolean        # it connects
--- @field travel integer    # 1 forwards, -1 backwards, 0 both
--- @field ids integer[]
--- @field pieces RailPiece[]
--- @field closed boolean|nil

--- @class Turn
--- @field pieces RailPiece[]
--- @field travel 0|1        # 0: used both ways
--- @field track integer     # the planned track it's for
--- @field up boolean|nil

--- @class Meeting
--- @field track integer
--- @field pairs {k: integer, id: integer}[]  # pieces that cross: which one of the track, and the other's id

--- @class TurnWish  # a turn to find
--- @field from LegEnd[]
--- @field to LegEnd[]
--- @field travel 0|1

--- @class MeetingWork  # the meeting whose turns are being found
--- @field at Vector
--- @field wishes TurnWish[]
--- @field next integer
--- @field own table<integer, true>  # pieces of the other track's legs
--- @field route RouteSearch|nil     # looking for a way that's there
--- @field search TurnSearch|nil     # looking for a new one
--- @field tries integer
--- @field made integer

--- @class RouteEnd: HeapNode
--- @field at GraphEnd
--- @field spent number
--- @field long number
--- @field net integer
--- @field way integer
--- @field state integer|nil
--- @field from RouteEnd|nil
--- @field done boolean|nil

--- @class RouteSearch
--- @field heap RouteEnd[]
--- @field seen table<integer, true>
--- @field goals table<integer, LegEnd>

--- @class ConnectionsJob
--- @field graph RailGraph
--- @field tracks ConnectTrack[]
--- @field travel Travel
--- @field stage "find"|"turns"|"done"
--- @field track integer    # find: the track
--- @field cursor integer   # find: its piece; turns: the meeting
--- @field meetings Meeting[]
--- @field first integer    # find: the track's first meeting
--- @field skips table<integer, boolean>  # existing pieces: whether they aren't connected to
--- @field now MeetingWork|nil
--- @field turns Turn[]
--- @field cuts table<integer, {first: integer, last: integer}>  # planned track -> its pieces that stay
--- @field unconnected {x: number, y: number}[]

--- @param g RailGraph  # with the planned pieces in it (piece.track, piece.forward)
--- @param tracks ConnectTrack[]
--- @return ConnectionsJob
function lib.new(g, tracks)
    return { graph = g, tracks = tracks, travel = directions.new(g, tracks), stage = "find", track = 1, cursor = 1,
        meetings = {}, first = 1, skips = {}, turns = {}, cuts = {}, unconnected = {} }
end

--- How far a train turns going through a piece (steps, right is positive).
local function bend(g, state) return turns.steps(graph.turned(graph.joint(g, graph.back(state))).direction, graph.joint(g, state).direction) end

--- The straightest of the ways on. (Of two bends, the left one: whatever order they're in.)
--- @param g RailGraph
--- @param states integer[]
--- @return integer|nil
local function straightest(g, states)
    local best, best_bend
    for _, state in ipairs(states) do
        local b = bend(g, state)
        if not best or math.abs(b) < math.abs(best_bend) or math.abs(b) == math.abs(best_bend) and b < best_bend then best, best_bend = state, b end
    end
    return best
end

local function is_ramp(g, id) return g.pieces[id].name == "rail-ramp" end

--- Where track that's there leads from a state in LEG tiles, the straightest way: more
--- than one where it splits evenly.
--- @param g RailGraph
--- @param from integer
--- @return {direction: integer, branch: boolean}[]|nil  # facing that way, and whether it was a branch of other track on the way; nil: it runs into planned track
local function followed(g, from)
    local out, seen, stack = {}, {}, { { from, 0, false } }
    while stack[1] do
        local state, far, branch = table.unpack(table.remove(stack))
        local states = graph.after(g, state)
        local best = straightest(g, states)
        if not best or far >= lib.LEG then
            out[#out + 1] = { direction = graph.joint(g, state).direction, branch = branch }
        else
            for _, on in ipairs(states) do
                local id = graph.parts(on)
                if math.abs(bend(g, on)) == math.abs(bend(g, best)) and not seen[on] then
                    if g.pieces[id].track then return nil end
                    seen[on] = true
                    stack[#stack + 1] = { on, far + g.pieces[id].length, branch or straightest(g, graph.before(g, on)) ~= state }
                end
            end
        end
    end
    return out
end

--- Whether a piece that's there belongs to a turn of a junction, not to a track to connect
--- to: followed for LEG tiles each way, it runs into planned track (a turn built before), or
--- goes off from other track both ways and turns 45 degrees or more in all.
--- @param job ConnectionsJob
--- @param id integer
--- @return boolean
local function skipped(job, id)
    if job.skips[id] == nil then
        local one = followed(job.graph, graph.state(id, 1))
        local other = one and followed(job.graph, graph.state(id, 2))
        local turn = not other --[[@as boolean]]
        for _, a in ipairs(one or {}) do
            for _, b in ipairs(other or {}) do
                turn = turn or (a.branch and b.branch) and math.abs(turns.steps((a.direction + 8) % 16, b.direction)) >= 2
            end
        end
        job.skips[id] = turn
    end
    return job.skips[id]
end

--- Whether two pieces share an end.
local function touch(g, a, b)
    for _, e in ipairs(g.pieces[a].ends) do
        for _, f in ipairs(g.pieces[b].ends) do
            if e.x == f.x and e.y == f.y and e.direction % 8 == f.direction % 8 then return true end
        end
    end
    return false
end

--- Whether two pieces are the same or next to each other along a track.
local function neighbours(g, a, b)
    if a == b then return true end
    for side = 1, 2 do
        local e = g.pieces[a].ends[side]
        local on = graph.turned(e)
        for _, f in ipairs(g.pieces[b].ends) do
            if f.x == on.x and f.y == on.y and f.direction == on.direction then return true end
        end
    end
    return false
end

--- Pieces that cross: part of a meeting there is already, or a new one.
--- @param job ConnectionsJob
--- @param k integer   # which piece of the track
--- @param id integer  # the other piece
local function meet(job, k, id)
    local g, track, found = job.graph, job.tracks[job.track], nil
    for m = #job.meetings, job.first, -1 do
        local meeting = job.meetings[m]
        local near = false --- @type boolean?
        for _, pair in ipairs(meeting.pairs) do
            local apart = math.abs(pair.k - k)
            near = near or (apart <= 1 or track.closed and apart == #track.ids - 1) and neighbours(g, pair.id, id)
        end
        g.work = g.work + 0.2 * #meeting.pairs
        if near then
            -- (it joins two of them: they're one)
            if found then
                for _, pair in ipairs(found.pairs) do table.insert(meeting.pairs, pair) end
                for i, other in ipairs(job.meetings) do if other == found then table.remove(job.meetings, i) end end
            end
            found = meeting
        end
    end
    if not found then
        found = { track = job.track, pairs = {} }
        table.insert(job.meetings, found)
    end
    table.insert(found.pairs, { k = k, id = id })
end

--- The rail ends of a leg, nearest to the meeting first, facing the way trains go.
--- @param g RailGraph
--- @param state integer  # the piece at the meeting, the way trains go
--- @param before boolean # the leg they come from
--- @param on fun(state: integer): integer|nil  # the state after one, going away from the meeting
--- @param own table<integer, true>|nil  # gets the leg's pieces
--- @return LegEnd[]
local function leg(g, state, before, on, own)
    local at --[[@type integer|nil]] = before and graph.back(state) or state
    local out, far = {}, -g.pieces[(graph.parts(state))].length / 2
    while at do
        local id = graph.parts(at)
        if is_ramp(g, id) then break end
        far = far + g.pieces[id].length
        if far > lib.LEG then break end
        local e = graph.joint(g, at)
        if before then e = graph.turned(e) end
        out[#out + 1] = { x = e.x, y = e.y, direction = e.direction, up = e.up, far = far }
        if own then own[id] = true end
        at = on(at)
    end
    return out
end

--- The state of a track's piece, going along it (way 1) or back (-1).
local function state_of(g, track, k, way)
    local goal, ends = track.pieces[k].goal, g.pieces[track.ids[k]].ends
    local forward = ends[1].x == goal.x and ends[1].y == goal.y and ends[1].direction == goal.direction and 1 or 2
    return graph.state(track.ids[k], way > 0 and forward or 3 - forward)
end

--- A leg of a planned track, along its own pieces.
local function planned_leg(g, track, k, way, before)
    local step, n = before and -way or way, #track.ids
    return leg(g, state_of(g, track, k, way), before, function()
        k = k + step
        if track.closed then k = (k - 1) % n + 1 end
        return track.ids[k] and state_of(g, track, k, step) or nil
    end)
end

--- A leg of track that's there: the straightest way.
local function existing_leg(g, state, before, own)
    return leg(g, state, before, function(at)
        local on = straightest(g, graph.after(g, at))
        return on and not g.pieces[(graph.parts(on))].track and on or nil
    end, own)
end

--- The turns a meeting should get.
--- @param job ConnectionsJob
--- @param meeting Meeting
--- @return MeetingWork|nil  # nil: not known yet, ask again in another step
local function plan_meeting(job, meeting)
    local g, track = job.graph, job.tracks[meeting.track]
    -- (the middle one, whatever order they were found in)
    table.sort(meeting.pairs, function(a, b)
        local p, q = g.pieces[a.id], g.pieces[b.id]
        if a.k ~= b.k then return a.k < b.k end
        if p.x ~= q.x then return p.x < q.x end
        if p.y ~= q.y then return p.y < q.y end
        return p.shape < q.shape
    end)
    local pair = meeting.pairs[math.ceil(#meeting.pairs / 2)]
    if not directions.known(job.travel, graph.state(pair.id, 1)) then return nil end
    local own = {}
    local here, there = g.pieces[track.ids[pair.k]], g.pieces[pair.id]
    local work = { at = { x = (here.x + there.x) / 2, y = (here.y + there.y) / 2 }, wishes = {}, next = 1, own = own, tries = 0, made = 0 }
    local ways, states = {}, directions.used(job.travel, { graph.state(pair.id, 1), graph.state(pair.id, 2) })
    if track.travel >= 0 then ways[#ways + 1] = 1 end
    if track.travel <= 0 then ways[#ways + 1] = -1 end
    -- (both used both ways: a turn and the one back are the same)
    local both = #ways == 2 and #states == 2
    for _, way in ipairs(ways) do
        local from = planned_leg(g, track, pair.k, way, true)
        for _, state in ipairs(states) do
            table.insert(work.wishes, { from = from, to = existing_leg(g, state, false, own), travel = both and 0 or 1 })
        end
    end
    for _, way in ipairs(both and {} or ways) do
        local to = planned_leg(g, track, pair.k, way, false)
        for _, state in ipairs(states) do
            table.insert(work.wishes, { from = existing_leg(g, state, true, own), to = to, travel = 1 })
        end
    end
    return work
end

--- @param wish TurnWish
--- @return RouteSearch
local function new_route(wish)
    local route = { heap = {}, seen = {}, goals = {} }
    for _, e in ipairs(wish.from) do heaps.push(route.heap, { at = e, spent = e.far, cost = e.far, long = 0, net = 0, way = 0 }) end
    for _, e in ipairs(wish.to) do route.goals[graph.key(e)] = e end
    return route
end

--- Look on for a way that's there from one leg to the other, past neither planned track nor
--- the other track's own: a rail end at a time, the cheapest first, at what turns.lua counts.
--- @param job ConnectionsJob
--- @param route RouteSearch
--- @param own table<integer, true>
--- @return boolean done, RailPiece[]|nil
local function step_route(job, route, own)
    local g, node = job.graph, heaps.pop(route.heap)
    if not node then return true, nil end
    if node.done then
        local pieces, at = {}, node.from --[[@as RouteEnd]]
        while at.state do
            local piece, from = g.pieces[(graph.parts(at.state))], at.from --[[@as RouteEnd]]
            table.insert(pieces, 1, {
                name = piece.up and "elevated-" .. piece.name or piece.name, ground_name = piece.name, x = piece.x, y = piece.y, direction = piece.direction,
                from = { x = from.at.x, y = from.at.y, direction = from.at.direction }, goal = { x = at.at.x, y = at.at.y, direction = at.at.direction },
            })
            at = from
        end
        return true, pieces
    end
    local key = node.state and node.state * 3 + node.way + 1
    if key and route.seen[key] then return false end
    if key then route.seen[key] = true end
    local goal = node.state and route.goals[graph.key(node.at)]
    if goal then heaps.push(route.heap, { done = true, from = node, cost = node.spent + goal.far }) end
    for _, state in ipairs(graph.onward(g, node.at)) do
        local id = graph.parts(state)
        local piece, b = g.pieces[id], bend(g, state)
        local net, long = node.net + b, node.long + piece.length
        if not piece.track and not own[id] and not is_ramp(g, id) and long <= ROUTE and math.abs(net) <= turns.MAX_STEPS then
            local spent = node.spent + piece.length + (b * node.way < 0 and turns.SWITCH or 0)
            heaps.push(route.heap, { at = graph.joint(g, state), state = state, from = node, spent = spent, cost = spent, long = long, net = net, way = b ~= 0 and b or node.way })
        end
    end
    return false
end

--- The first new piece of a turn that doesn't fit.
--- @param job ConnectionsJob
--- @param pieces RailPiece[]
--- @param up boolean|nil
--- @param fits fun(piece: RailPiece, up: boolean|nil): boolean
--- @return RailPiece|nil
local function misfit(job, pieces, up, fits)
    local g = job.graph
    for _, piece in ipairs(pieces) do
        graph.load(g, piece.x, piece.y)
        local a, b = piece.from, piece.goal
        local state = graph.between(g, { x = a.x, y = a.y, direction = a.direction, up = up }, { x = b.x, y = b.y, direction = b.direction, up = up })
        if not (state and g.pieces[(graph.parts(state))].there) then
            g.work = g.work + FITS_COST
            if not fits(piece, up) then return piece end
        end
    end
    return nil
end

--- @class ConnectionStages
local STAGES = {}

--- The planned pieces that cross track that's there, not just share an end with it.
function STAGES.find(job, k)
    local g, track = job.graph, job.tracks[job.track]
    if not track then return "turns" end
    local id = track.on and track.ids[k]
    if not id then
        job.track, job.first = job.track + 1, #job.meetings + 1
        job.cursor = 0
        return nil
    end
    if is_ramp(g, id) then return nil end
    for _, other in ipairs(graph.crossings(g, id)) do
        if not g.pieces[other].track and not is_ramp(g, other) and not touch(g, id, other) and not skipped(job, other) then meet(job, k, other) end
    end
end

--- Each meeting's turns, one after the other.
function STAGES.turns(job, m, fits, budget)
    local g, meeting = job.graph, job.meetings[m]
    if not meeting then return "done" end
    local now = job.now or plan_meeting(job, meeting)
    if not now then return "again" end
    job.now = now
    local wish = now.wishes[now.next]
    if not wish then
        if now.made == 0 then graph.mark(job.unconnected, now.at.x, now.at.y) end
        job.now = nil
        return nil
    end
    local pieces, missing = nil, false
    if not now.search then
        now.route = now.route or new_route(wish)
        local done, there = step_route(job, now.route, now.own)
        if not done then return "again" end
        now.route, pieces = nil, there
        if not pieces then
            now.search, now.tries = turns.new(wish.from, wish.to, now.at), 0
            -- (too sharp, or no track there to turn from or to)
            if now.search then return "again" end
        end
    else
        local done, used = turns.step(now.search, budget)
        g.work = g.work + used
        if not done then return "again" end
        local found = now.search.found
        local bad = found and misfit(job, found.pieces, wish.from[1].up, fits) or nil
        if bad then
            now.tries = now.tries + 1
            if now.tries < lib.TRIES then
                turns.ban(now.search, bad)
                return "again"
            end
        end
        pieces, missing = not bad and found and found.pieces or nil, bad ~= nil or not found
    end
    if pieces then
        now.made = now.made + 1
        table.insert(job.turns, { pieces = pieces, travel = wish.travel, track = meeting.track, up = wish.from[1].up })
    elseif missing then
        graph.mark(job.unconnected, now.at.x, now.at.y)
    end
    now.search, now.next = nil, now.next + 1
    return "again"
end

--- Do up to about `budget` units of work.
--- @param job ConnectionsJob
--- @param budget number
--- @param fits fun(piece: RailPiece, up: boolean|nil): boolean  # besides track, is there room for a piece here
--- @return boolean done, number used
function lib.step(job, budget, fits)
    local spent = 0
    while job.stage ~= "done" and spent < budget do
        local before = job.graph.work
        local next_stage = STAGES[job.stage](job, job.cursor, fits, budget - spent)
        spent = spent + 1 + job.graph.work - before
        if next_stage == "again" then
            -- (more to do for the same one)
        elseif next_stage then job.stage, job.cursor = next_stage, 1 else job.cursor = job.cursor + 1 end
    end
    return job.stage == "done", spent
end

return lib
