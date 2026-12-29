--- Connections between planned track and the track that's there: turns to and from each
--- one it crosses or ends at, every way trains go on both. Works on a RailGraph
--- (rail_graph.lua), as a resumable job of plain data.
---
--- Where a planned track crosses another is a meeting. Both tracks have legs there: rail
--- ends up to LEG tiles before and after it. A turn goes from a leg where trains come to
--- one of the other track where they leave.
---
--- Where a planned track ends near another, that's one too, but it only has the leg up to
--- its end, and is cut where the last turn leaves it. Near a loose rail end that faces it,
--- it's led there instead (a tail).
---
--- A planned track may connect to track on the other level too, over ramps. The turns that
--- needs are collected first, in groups that get a ramp each (ramps.lua), once all the
--- others are known.
---
--- Built and planned again, nothing changes: turns that are there are used as they are.
--- Which ones are turns is worked out first (stages leave, derive, mark), and they're left
--- out of what's followed and connected to: so it's the same track as the first time.
local graph = require("scripts.build.rail_graph")
local directions = require("scripts.build.travel")
local turns = require("scripts.build.turns")
local ramps = require("scripts.build.ramps")
local heaps = require("scripts.build.heap")
local rails = require("scripts.build.rails")

local lib = {}

--- How far from a meeting (tiles) a turn may leave and join, and track is followed to
--- tell what it is.
lib.LEG = 40
--- ... and for turns over a ramp.
lib.RAMP_LEG = 60
--- How far apart (tiles) meetings with track on the other level are that share ramps: each
--- from the nearest one, and any two of them.
lib.JOIN = 12
lib.SPAN = 24
--- How far (tiles) from its end a planned track meets others there, and past it. Past the
--- end, others may be as far again behind the first one (the second track of a line).
lib.END = 12
--- How far (tiles) from its end a loose rail end or a track beside it may be.
lib.LOOSE = 4
--- The longest turn there already that's told from track (tiles).
local BUILT = 70
--- The longest way there already that's taken for a turn (tiles).
local ROUTE = 80
--- Both of them, over a ramp.
lib.RAMP_ROUTE = 160
--- Searches for a turn that doesn't touch other track halfway: then one that does will do.
local AVOID = 5
--- Times all the ramps are placed, those that found no place, or not for all their turns, before the others.
local ROUNDS = 4
--- Work units for asking whether a piece fits.
local FITS_COST = 5
--- What a unit of finding a ramp is in work units (measured in the game).
local RAMPS_COST = 1.8
--- How far a support carries (tiles).
local SUPPORT_REACH = 10
--- ... and for looking at a tile.
local TILE_COST = 0.05

--- @class ConnectTrack  # a planned track; its pieces are in the graph
--- @field on boolean        # it connects to track on its own level
--- @field levels "each"|"shared"|nil  # ... and on the other one: a ramp for each turn, or shared ones
--- @field travel integer    # 1 forwards, -1 backwards, 0 both
--- @field ids integer[]
--- @field pieces RailPiece[]
--- @field closed boolean|nil

--- @class Turn
--- @field pieces RailPiece[]
--- @field travel 0|1        # 0: used both ways
--- @field track integer     # the planned track it's for
--- @field supports TrackEnd[]|nil  # over a ramp: what carries it

--- @class PlannedEnd: LegEnd  # on a planned track
--- @field k integer|nil  # its pieces before this rail end, going forwards

--- @class Meeting
--- @field track integer
--- @field other true|nil  # they're on different levels
--- @field pairs {k: integer, id: integer}[]  # pieces that cross: which one of the track, and the other's id

--- @class RampTurn: TurnWish  # a turn that needs a ramp
--- @field track integer
--- @field at Vector           # its meeting
--- @field meets EndMeeting|nil  # ... at the end of a track
--- @field own table<integer, true>  # see MeetingWork

--- @class LookUp  # which turns of a group are there already
--- @field next integer        # the wish to look at
--- @field route RouteSearch|nil
--- @field found MeetingTurn[]
--- @field missing RampWish[]

--- @class RampWish: {turn: RampTurn, source: integer, sink: integer}  # ... over the group's

--- @class Junction  # meetings whose turns share ramps
--- @field places Vector[]
--- @field turns RampTurn[]

--- @class RampRound  # placing all the ramps
--- @field number integer
--- @field others integer          # turns there are besides these
--- @field missing RampWish[]      # without a place
--- @field again ConnectGroup[]    # ... their groups, and ones that took more than one ramp
--- @field ramps integer           # how many it took
--- @field order ConnectGroup[]    # all of them, as they were taken
--- @field best {turns: Turn[], missing: RampWish[], ramps: integer}|nil  # of the rounds so far

--- @class ConnectGroup  # turns over one ramp
--- @field wishes RampWish[]
--- @field group RampGroup
--- @field shared true|nil       # by turns of a junction (nil: one turn)
--- @field part ConnectGroup|nil  # it's what found no place of this one
--- @field parts ConnectGroup[]|nil  # ... and all those of this one so far, for the next round
--- @field places integer[]|nil  # where its ramp could stand (RampSearch.places), once that's searched

--- @class TurnWish  # a turn to find
--- @field from LegEnd[]
--- @field to LegEnd[]
--- @field travel 0|1

--- @class TrackEndWork  # the end of a planned track being joined
--- @field list EndMeeting[]
--- @field next integer
--- @field cut integer|nil  # the pieces before the rail end where the last turn leaves
--- @field looked true|nil   # for crossings on the pieces cut off

--- @class EndMeeting  # track near the end of a planned one
--- @field id integer      # its piece
--- @field at Vector
--- @field other true|nil  # on the other level
--- @field far number      # from the end (tiles)
--- @field k integer|nil   # the planned piece that crosses it (nil: it lies past the end, or beside it)
--- @field beside boolean|nil
--- @field joined boolean|nil  # it got turns
--- @field loose LegEnd|nil  # its loose end, facing the way the planned track goes

--- @class MeetingTurn
--- @field pieces RailPiece[]
--- @field from PlannedEnd
--- @field to PlannedEnd
--- @field travel 0|1
--- @field supports TrackEnd[]|nil
--- @field track integer|nil       # over a new ramp
--- @field meets EndMeeting|nil

--- @class MeetingWork  # the meeting whose turns are being found
--- @field track integer
--- @field at Vector
--- @field other true|nil  # on the other level: turns that aren't there are left to a group
--- @field meets EndMeeting|nil  # at the end of a track
--- @field wishes TurnWish[]
--- @field next integer
--- @field own table<integer, true>  # pieces of the other track's legs
--- @field route RouteSearch|nil     # looking for a way that's there
--- @field search TurnSearch|nil     # looking for a new one
--- @field avoided integer
--- @field made integer
--- @field found MeetingTurn[]  # ... these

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

--- Besides track, is there room for a piece of this planned track here.
--- @alias FitsRail fun(piece: RailPiece, t: integer): boolean
--- ... or for a support. ("there": one stands there.)
--- @alias FitsSupport fun(at: TrackEnd, t: integer): boolean|"there"

--- What a tile is under, of the turns found: what matters most to others, last.
local RANK = { up = 1, rail = 2, support = 3, ramp = 4 }

--- @class ConnectionsJob
--- @field graph RailGraph
--- @field tracks ConnectTrack[]
--- @field travel Travel
--- @field stage "leave"|"derive"|"mark"|"stand"|"ends"|"find"|"turns"|"routes"|"ramps"|"done"
--- @field track integer    # leave, find: the track
--- @field cursor integer   # leave, find: its piece; derive, mark: in `queue`; stand: the track; ends: each track's start and stop; turns: the meeting; routes, ramps: the group
--- @field queue {state: integer, far: number, over: boolean|nil}[]|nil  # derive: states to look at; mark: ones on a turn
--- @field derived table<integer, boolean>|nil  # states that trains only get to from planned track
--- @field built table<integer, true>  # existing pieces of turns to and from planned track
--- @field joined {start: boolean, stop: boolean}|nil  # the ends of the track at the cursor that are on others already
--- @field ending TrackEndWork|nil
--- @field inner table<integer, {first: integer, last: integer}>  # planned track -> the pieces whose crossings don't belong to its ends
--- @field meetings Meeting[]
--- @field first integer    # find: the track's first meeting
--- @field skips table<integer, boolean>  # existing pieces: whether they aren't connected to
--- @field now MeetingWork|nil
--- @field turns Turn[]
--- @field wanted RampTurn[]     # the meeting's, or the end's, that need a ramp
--- @field junctions Junction[]
--- @field looking ConnectGroup[]  # shared ones, before it's known which turns are there
--- @field look LookUp|nil
--- @field groups ConnectGroup[]
--- @field ramp RampSearch|nil
--- @field round RampRound|nil
--- @field supports table<integer, TrackEnd[]>  # what carries the planned tracks up there (chosen here only if some connect to the other level)
--- @field standing table<integer, true>        # ... by place (support_key)
--- @field ahead integer|nil                    # the piece of the track up to which the map is read for that
--- @field covered table<integer, "up"|"rail"|"support"|"ramp">  # tiles under the turns found (up: only elevated track) and their supports
--- @field under table<integer, table<integer, string>>  # ... and under all other track (graph.under_track)
--- @field turn_ends table<integer, table<integer, true>>  # rail end of a turn's piece -> the other ends of those there
--- @field cuts table<integer, {first: integer, last: integer}>  # planned track -> its pieces that stay
--- @field tails table<integer, {start: RailPiece[]|nil, stop: RailPiece[]|nil}>  # ... and those in place of the ones cut, going forwards
--- @field unconnected {x: number, y: number}[]

--- @param g RailGraph  # with the planned pieces in it (piece.track, piece.forward)
--- @param tracks ConnectTrack[]
--- @return ConnectionsJob
function lib.new(g, tracks)
    return { graph = g, tracks = tracks, travel = directions.new(g, tracks), stage = "leave", track = 1, queue = {}, derived = {}, built = {}, inner = {}, cursor = 1,
        meetings = {}, first = 1, skips = {}, turns = {}, wanted = {}, junctions = {}, looking = {}, groups = {}, supports = {}, standing = {}, covered = {}, under = {}, turn_ends = {}, cuts = {}, tails = {}, unconnected = {} }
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

--- Leave out the turns that were built to and from planned track.
local function unbuilt(job, states)
    local out = {}
    for _, state in ipairs(states) do if not job.built[(graph.parts(state))] then out[#out + 1] = state end end
    return out
end
local function onward(job, e) return unbuilt(job, graph.onward(job.graph, e)) end
local function after(job, state) return unbuilt(job, graph.after(job.graph, state)) end
local function before(job, state) return unbuilt(job, graph.before(job.graph, state)) end

--- Where track that's there leads from a state in LEG tiles, the straightest way: more
--- than one where it splits evenly.
--- @param job ConnectionsJob
--- @param from integer
--- @return {direction: integer, branch: boolean}[]|nil  # facing that way, and whether it was a branch of other track on the way; nil: it runs into planned track
local function followed(job, from)
    local g, out, seen, stack = job.graph, {}, {}, { { from, 0, false } }
    while stack[1] do
        local state, far, branch = table.unpack(table.remove(stack))
        local states = after(job, state)
        local best = straightest(g, states)
        if not best or far >= lib.LEG then
            out[#out + 1] = { direction = graph.joint(g, state).direction, branch = branch }
        else
            for _, on in ipairs(states) do
                local id = graph.parts(on)
                if math.abs(bend(g, on)) == math.abs(bend(g, best)) and not seen[on] then
                    if g.pieces[id].track then return nil end
                    seen[on] = true
                    stack[#stack + 1] = { on, far + g.pieces[id].length, branch or straightest(g, before(job, on)) ~= state }
                end
            end
        end
    end
    return out
end

--- How far it is on from a state along track that's there to where that goes off from other
--- track, and to a ramp past which it does. (Into planned track: that's other track too.
--- A turn is up to BUILT tiles on each side of its one ramp.)
--- @param job ConnectionsJob
--- @param from integer
--- @return number branch, number ramp  # (math.huge: there's none)
local function branches(job, from)
    local g, seen, stack, branch, ramp = job.graph, {}, { { from, 0 } }, math.huge, math.huge
    while stack[1] do
        local state, far, over = table.unpack(table.remove(stack))
        local states = far < BUILT and after(job, state) or {}
        local best = straightest(g, states)
        for _, on in ipairs(states) do
            local id = graph.parts(on)
            local up = is_ramp(g, id)
            if math.abs(bend(g, on)) == math.abs(bend(g, best)) and not seen[on] and not (over and up) then
                seen[on] = true
                if g.pieces[id].track or straightest(g, before(job, on)) ~= state then
                    if over then ramp = math.min(ramp, over) else branch = math.min(branch, far) end
                end
                if not g.pieces[id].track then stack[#stack + 1] = { on, up and 0 or far + g.pieces[id].length, up and far or over } end
            end
        end
    end
    return branch, ramp
end

--- Whether a piece that's there belongs to a turn of a junction, not to a track to connect
--- to: followed for LEG tiles each way, it goes off from other track both ways and turns 45
--- degrees or more in all. Or it goes off both ways with one ramp in between, near enough.
--- Or it runs into planned track: it's joined already.
--- @param job ConnectionsJob
--- @param id integer
--- @return boolean
local function skipped(job, id)
    if job.skips[id] == nil then
        local one = followed(job, graph.state(id, 1))
        local other = one and followed(job, graph.state(id, 2))
        local turn = not other --[[@as boolean]]
        for _, a in ipairs(one or {}) do
            for _, b in ipairs(other or {}) do
                turn = turn or (a.branch and b.branch) and math.abs(turns.steps((a.direction + 8) % 16, b.direction)) >= 2
            end
        end
        if not turn then
            local branch, ramp = branches(job, graph.state(id, 1))
            local back_branch, back_ramp = branches(job, graph.state(id, 2))
            turn = math.min(branch + back_ramp, ramp + back_branch) + job.graph.pieces[id].length <= BUILT
        end
        job.skips[id] = turn
    end
    return job.skips[id]
end

--- Whether two pieces share an end.
--- @param a GraphPiece
--- @param b GraphPiece
--- @return boolean
local function touch(a, b)
    for _, e in ipairs(a.ends) do
        for _, f in ipairs(b.ends) do
            if e.x == f.x and e.y == f.y and e.direction % 8 == f.direction % 8 then return true end
        end
    end
    return false
end

--- The tracks to connect to that cross a piece: that are there, and don't just share an end with it.
--- @param job ConnectionsJob
--- @param piece GraphPiece
--- @param crossed integer[]
--- @return integer[]
local function crossed_tracks(job, piece, crossed)
    local g, out = job.graph, {}
    for _, id in ipairs(crossed) do
        if not g.pieces[id].track and not job.built[id] and not is_ramp(g, id) and not touch(piece, g.pieces[id]) and not skipped(job, id) then out[#out + 1] = id end
    end
    return out
end

--- The tracks to connect to that a planned piece crosses, by level.
--- @param job ConnectionsJob
--- @param t integer
--- @param id integer
--- @return {crossed: integer[], other: true|nil}[]
local function crossed_by_planned(job, t, id)
    local g, track, out = job.graph, job.tracks[t], {}
    local piece = g.pieces[id]
    if track.on then out[1] = { crossed = crossed_tracks(job, piece, graph.crossings(g, id)) } end
    local flipped = track.levels and graph.flipped(piece)
    if flipped then out[#out + 1] = { crossed = crossed_tracks(job, flipped, graph.crossed_by(g, flipped)), other = true } end
    return out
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
--- @param other true|nil  # on the other level
local function meet(job, k, id, other)
    local g, track, found = job.graph, job.tracks[job.track], nil
    for m = #job.meetings, job.first, -1 do
        local meeting = job.meetings[m]
        local near = false --- @type boolean?
        for _, pair in ipairs(meeting.other == other and meeting.pairs or {}) do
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
        found = { track = job.track, other = other, pairs = {} }
        table.insert(job.meetings, found)
    end
    table.insert(found.pairs, { k = k, id = id })
end

--- The rail ends of a leg, nearest to the meeting first, facing the way trains go. (Not the
--- last one where track ends: a turn would lead nowhere.)
--- @param g RailGraph
--- @param state integer  # the piece at the meeting, the way trains go
--- @param before boolean # the leg they come from
--- @param on fun(state: integer): integer|nil  # the state after one, going away from the meeting
--- @param own table<integer, true>|nil  # gets the leg's pieces
--- @param far number|nil  # from the meeting to that piece (nil: it's in the middle of it)
--- @param reach number|nil  # how far it goes (LEG)
--- @return LegEnd[]
local function leg(g, state, before, on, own, far, reach)
    local at --[[@type integer|nil]] = before and graph.back(state) or state
    local out = {}
    far = far or -g.pieces[(graph.parts(state))].length / 2
    while at do
        local id = graph.parts(at)
        if is_ramp(g, id) then break end
        far = far + g.pieces[id].length
        if far > (reach or lib.LEG) then break end
        local e = graph.joint(g, at)
        if before then e = graph.turned(e) end
        out[#out + 1] = { x = e.x, y = e.y, direction = e.direction, up = e.up, far = far }
        if own then own[id] = true end
        local next_one = on(at)
        if not next_one and not graph.onward(g, graph.joint(g, at))[1] then out[#out] = nil end
        at = next_one
    end
    return out
end

--- The state of a track's piece, going along it (way 1) or back (-1).
local function state_of(g, track, k, way)
    local goal, ends = track.pieces[k].goal, g.pieces[track.ids[k]].ends
    local forward = ends[1].x == goal.x and ends[1].y == goal.y and ends[1].direction == goal.direction and 1 or 2
    return graph.state(track.ids[k], way > 0 and forward or 3 - forward)
end

--- A leg of a planned track, along its own pieces that stay.
--- @param job ConnectionsJob
--- @param t integer
--- @param k integer       # the piece at the meeting
--- @param way integer     # trains go along the track (1) or back (-1)
--- @param before boolean
--- @param far number|nil  # see `leg`
--- @param reach number|nil
--- @return PlannedEnd[]
local function planned_leg(job, t, k, way, before, far, reach)
    local g, track = job.graph, job.tracks[t]
    local step, n, at = before and -way or way, #track.ids, k
    local stay = job.cuts[t] or { first = 1, last = n }
    if at < stay.first or at > stay.last then return {} end
    local out = leg(g, state_of(g, track, k, way), before, function()
        at = at + step
        if track.closed then at = (at - 1) % n + 1 end
        return at >= stay.first and at <= stay.last and state_of(g, track, at, step) or nil
    end, nil, far, reach) --[=[@as PlannedEnd[]]=]
    for i, e in ipairs(out) do e.k = step > 0 and k + i - 1 or k - i end
    return out
end

--- A leg of track that's there: the straightest way.
local function existing_leg(job, state, before, own, reach)
    local g = job.graph
    return leg(g, state, before, function(at)
        local on = straightest(g, after(job, at))
        return on and not g.pieces[(graph.parts(on))].track and on or nil
    end, own, nil, reach)
end

--- The turns between a planned track's legs and track that's there.
--- @param job ConnectionsJob
--- @param t integer
--- @param id integer   # the other track's piece at the meeting
--- @param at Vector
--- @param comes PlannedEnd[][]  # legs that trains come from, one for each way they use
--- @param goes PlannedEnd[][]   # ... and that they leave by
--- @param other true|nil        # it's on the other level
--- @return MeetingWork|nil  # nil: not known yet, ask again in another step
local function plan_turns(job, t, id, at, comes, goes, other)
    if not directions.known(job.travel, graph.state(id, 1)) then return nil end
    local wishes, own, reach = {}, {}, other and lib.RAMP_LEG
    local states = directions.used(job.travel, { graph.state(id, 1), graph.state(id, 2) })
    -- (both used both ways: a turn and the one back are the same. Not over shared ramps, one down and one up)
    local both = job.tracks[t].travel == 0 and #states == 2 and not (other and job.tracks[t].levels == "shared")
    for _, from in ipairs(comes) do
        for _, state in ipairs(states) do
            table.insert(wishes, { from = from, to = existing_leg(job, state, false, own, reach), travel = both and 0 or 1 })
        end
    end
    for _, to in ipairs(both and {} or goes) do
        for _, state in ipairs(states) do
            table.insert(wishes, { from = existing_leg(job, state, true, own, reach), to = to, travel = 1 })
        end
    end
    return { track = t, at = at, other = other, wishes = wishes, next = 1, own = own, avoided = 0, made = 0, found = {} }
end

--- The turns a meeting should get.
--- @param job ConnectionsJob
--- @param meeting Meeting
--- @return MeetingWork|nil  # nil: not known yet, ask again in another step
local function plan_meeting(job, meeting)
    local g, t = job.graph, meeting.track
    -- (the middle one, whatever order they were found in)
    table.sort(meeting.pairs, function(a, b)
        local p, q = g.pieces[a.id], g.pieces[b.id]
        if a.k ~= b.k then return a.k < b.k end
        if p.x ~= q.x then return p.x < q.x end
        if p.y ~= q.y then return p.y < q.y end
        return p.shape < q.shape
    end)
    local pair = meeting.pairs[math.ceil(#meeting.pairs / 2)]
    local here, there = g.pieces[job.tracks[t].ids[pair.k]], g.pieces[pair.id]
    local comes, goes, reach = {}, {}, meeting.other and lib.RAMP_LEG
    for _, way in ipairs({ 1, -1 }) do
        if job.tracks[t].travel * way >= 0 then
            comes[#comes + 1] = planned_leg(job, t, pair.k, way, true, nil, reach)
            goes[#goes + 1] = planned_leg(job, t, pair.k, way, false, nil, reach)
        end
    end
    return plan_turns(job, t, pair.id, { x = (here.x + there.x) / 2, y = (here.y + there.y) / 2 }, comes, goes, meeting.other)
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
--- @param over true|nil  # to the other level, over ramps
--- @return boolean done, {pieces: RailPiece[], from: LegEnd, to: LegEnd}|nil
local function step_route(job, route, own, over)
    local g, node = job.graph, heaps.pop(route.heap)
    if not node then return true, nil end
    if node.done then
        local pieces, at = {}, node.from --[[@as RouteEnd]]
        while at.state do
            local piece, from = g.pieces[(graph.parts(at.state))], at.from --[[@as RouteEnd]]
            local up = piece.up == true --- @type boolean|nil
            if piece.name == "rail-ramp" then up = nil end
            table.insert(pieces, 1, {
                name = piece.up and "elevated-" .. piece.name or piece.name, ground_name = piece.name, x = piece.x, y = piece.y, direction = piece.direction, up = up,
                from = { x = from.at.x, y = from.at.y, direction = from.at.direction }, goal = { x = at.at.x, y = at.at.y, direction = at.at.direction },
            })
            at = from
        end
        return true, { pieces = pieces, from = at.at --[[@as LegEnd]], to = node.at --[[@as LegEnd]] }
    end
    local key = node.state and node.state * 3 + node.way + 1
    if key and route.seen[key] then return false end
    if key then route.seen[key] = true end
    local goal = node.state and route.goals[graph.key(node.at)]
    if goal then heaps.push(route.heap, { done = true, at = goal, from = node, cost = node.spent + goal.far }) end
    for _, state in ipairs(graph.onward(g, node.at)) do
        local id = graph.parts(state)
        local piece, b = g.pieces[id], bend(g, state)
        local net, long = node.net + b, node.long + piece.length
        if not piece.track and not own[id] and (over and long <= lib.RAMP_ROUTE or not is_ramp(g, id) and long <= ROUTE and math.abs(net) <= turns.MAX_STEPS) then
            local spent = node.spent + piece.length + (b * node.way < 0 and turns.SWITCH or 0)
            heaps.push(route.heap, { at = graph.joint(g, state), state = state, from = node, spent = spent, cost = spent, long = long, net = net, way = b ~= 0 and b or node.way })
        end
    end
    return false
end

--- Whether a turn's piece fits, or is there already.
--- @param job ConnectionsJob
--- @param piece RailPiece
--- @param t integer  # the planned track it's for
--- @param fits FitsRail
--- @return boolean
local function piece_fits(job, piece, t, fits)
    local g = job.graph
    graph.load(g, piece.x, piece.y)
    local state = graph.between(g, graph.ends_of(piece))
    if state and g.pieces[(graph.parts(state))].there then return true end
    -- (off the turns' ramps, on either level, and on the ground off their supports)
    if next(job.covered) then
        for _, c in ipairs(rails.cells(piece.ground_name, piece.direction)) do
            local taken = job.covered[graph.tile(piece.x + c[1], piece.y + c[2])]
            if taken == "ramp" or taken == "support" and not piece.up then return false end
        end
    end
    g.work = g.work + FITS_COST
    return fits(piece, t)
end

--- The keys of a piece's two ends, facing out of it: where trains come onto it, and leave.
local function end_keys(piece)
    local from, goal = graph.ends_of(piece)
    return graph.key(graph.turned(from)), graph.key(goal)
end

--- A piece of a turn at a place where other track passes, or another turn: trains could
--- change over there, and it couldn't be told from track the next time (`derive`).
--- @param job ConnectionsJob
--- @param found MeetingTurn
--- @return RailPiece|nil
local function touches(job, found)
    local g, pieces = job.graph, found.pieces
    --- Whether a piece that isn't planned, or this one, has an end there.
    local function other(key, mine)
        for _, state in ipairs(g.by_end[key] or {}) do
            if not g.pieces[(graph.parts(state))].track and graph.key(graph.joint(g, graph.back(state))) ~= mine then return true end
        end
        for far in pairs(job.turn_ends[key] or {}) do if far ~= mine then return true end end
        return false
    end
    for i, piece in ipairs(pieces) do
        local before, joint = end_keys(piece)
        if i == 1 and found.from.k and other(graph.key(found.from)) then return piece end
        if not pieces[i + 1] then return found.to.k and other(graph.key(graph.turned(found.to))) and piece or nil end
        local on, after = end_keys(pieces[i + 1])
        if other(joint, before) and other(on, after) then return piece end
    end
    return nil
end

--- @param job ConnectionsJob
--- @param at {x: number, y: number}
--- @param cells integer[][]
--- @param what "up"|"rail"|"support"|"ramp"
local function cover(job, at, cells, what)
    local covered = job.covered
    for _, c in ipairs(cells) do
        local tile = graph.tile(at.x + c[1], at.y + c[2])
        if not covered[tile] or RANK[what] > RANK[covered[tile]] then covered[tile] = what end
    end
    job.graph.work = job.graph.work + #cells * TILE_COST
end

--- Remember where a turn is, for those after it.
--- @param job ConnectionsJob
--- @param pieces RailPiece[]
--- @param supports TrackEnd[]|nil
local function take_place(job, pieces, supports)
    for _, at in ipairs(supports or {}) do cover(job, at, rails.support_cells(at.direction), "support") end
    for _, piece in ipairs(pieces) do
        local one, other = end_keys(piece)
        for from, to in pairs({ [one] = other, [other] = one }) do
            job.turn_ends[from] = job.turn_ends[from] or {}
            job.turn_ends[from][to] = true
        end
        cover(job, piece, rails.cells(piece.ground_name, piece.direction), piece.ground_name == "rail-ramp" and "ramp" or piece.up and "up" or "rail")
    end
end

--- Whether there's room for a new support. It gets its tiles in `here`.
--- @param job ConnectionsJob
--- @param at TrackEnd
--- @param here table<integer, any>  # tiles not to stand on
--- @param t integer
--- @param stand FitsSupport|nil
--- @return boolean
local function takes_support(job, at, here, t, stand)
    local g, cells = job.graph, rails.support_cells(at.direction)
    g.work = g.work + #cells * TILE_COST + FITS_COST
    for _, c in ipairs(cells) do
        local x, y = at.x + c[1], at.y + c[2]
        if here[graph.tile(x, y)] then return false end
        local taken, track = job.covered[graph.tile(x, y)], graph.under_track(g, job.under, x, y)
        if taken and taken ~= "up" or track and track ~= "up" then return false end
    end
    if stand and stand(at, t) == false then return false end
    for _, c in ipairs(cells) do here[graph.tile(at.x + c[1], at.y + c[2])] = "support" end
    return true
end

--- A support's place, the same for a rail end of the track it carries: other track may pass
--- there, facing another way.
--- @param at TrackEnd
--- @return integer
local function support_key(at) return graph.key({ x = at.x, y = at.y, direction = at.direction % 8 }) end

--- What carries a turn's elevated track: supports that stand already, on it or on the track
--- it goes off from, and new ones.
--- @param job ConnectionsJob
--- @param pieces RailPiece[]  # with its ramp
--- @param leg LegEnd[]  # the elevated track it leaves or joins
--- @param at LegEnd|PlannedEnd  # ... and where
--- @param here table<integer, any>  # tiles not to stand on
--- @param t integer
--- @param stand FitsSupport|nil
--- @return TrackEnd[]|nil supports  # nil: something can't be carried. (Without those of track that's there already.)
local function carry(job, pieces, leg, at, here, t, stand)
    local g, held, supports = job.graph, {}, {}
    local function stands(e)
        g.work = g.work + FITS_COST
        return stand and stand(e, t) == "there"
    end
    for _, e in ipairs(leg) do
        if e.far >= at.far and (e.x - at.x) ^ 2 + (e.y - at.y) ^ 2 <= SUPPORT_REACH ^ 2 and (job.standing[support_key(e)] or stands(e)) then held[#held + 1] = e end
    end
    for i = 0, #pieces do
        local from, goal = graph.ends_of(pieces[math.max(i, 1)])
        local e = i == 0 and from or goal
        if e.up and not (e.x == at.x and e.y == at.y and (not at.k or job.standing[support_key(e)])) and stands(e) then
            held[#held + 1], supports[#supports + 1] = e, e
        end
    end
    local out, missing = rails.supports({ pieces = pieces }, function(place) return takes_support(job, place, here, t, stand) end, held)
    for _, place in ipairs(out) do supports[#supports + 1] = place end
    return not missing[1] and supports or nil
end

--- The elevated part of a turn, with its ramp.
--- @param pieces RailPiece[]
--- @return RailPiece[]
local function raised(pieces)
    local out = {}
    for _, piece in ipairs(pieces) do if piece.up ~= false then out[#out + 1] = piece end end
    return out
end

--- A group for one turn.
--- @param turn TurnWish
--- @return ConnectGroup|nil  # nil: it's too sharp
local function own_group(turn)
    local want = turns.steps(turn.from[1].direction, turn.to[1].direction)
    if math.abs(want) > turns.MAX_STEPS then return nil end
    return {
        wishes = { { turn = turn, source = 1, sink = 1 } },
        group = { down = turn.from[1].up == true, long = ramps.EACH, want = want, sources = { turn.from }, sinks = { turn.to } },
    }
end

--- Put a leg among others: one of the same track, going the same way, counts once. The
--- nearest to the middle of the junction stays.
--- @param legs {leg: LegEnd[], far: number}[]
--- @param leg LegEnd[]
--- @param far number  # its meeting from the middle
--- @return integer  # which one it is
local function same_leg(legs, leg, far)
    local function on(a, b)
        for _, e in ipairs(b) do if e.x == a[1].x and e.y == a[1].y and e.direction == a[1].direction then return true end end
        return false
    end
    for i, known in ipairs(legs) do
        if on(leg, known.leg) or on(known.leg, leg) then
            if far < known.far then legs[i] = { leg = leg, far = far } end
            return i
        end
    end
    legs[#legs + 1] = { leg = leg, far = far }
    return #legs
end

--- Groups for turns that share ramps: one for those down, one for those up.
--- @param all RampTurn[]
--- @param middle Vector  # of their junction
--- @return ConnectGroup[]
local function shared_groups(all, middle)
    local out = {}
    for _, down in ipairs({ true, false }) do
        local wishes, sources, sinks, known = {}, {}, {}, {}
        for _, turn in ipairs(all) do
            if (turn.from[1].up == true) == down then
                local far = (turn.at.x - middle.x) ^ 2 + (turn.at.y - middle.y) ^ 2
                local source, sink = same_leg(sources, turn.from, far), same_leg(sinks, turn.to, far)
                local key = source * 1000 + sink
                -- (tracks that cross twice: one turn does)
                if not known[key] then wishes[#wishes + 1] = { turn = turn, source = source, sink = sink } end
                known[key] = true
            end
        end
        for i, one in ipairs(sources) do sources[i] = one.leg end
        for i, one in ipairs(sinks) do sinks[i] = one.leg end
        if wishes[1] then
            out[#out + 1] = { wishes = wishes, shared = true, group = { down = down, long = ramps.SHARED, sources = sources, sinks = sinks } }
        end
    end
    return out
end

--- The same group with only some of its turns.
--- @param one ConnectGroup
--- @param wishes RampWish[]
--- @return ConnectGroup
local function only(one, wishes)
    local out, source, sink = {}, {}, {}
    local group = { down = one.group.down, long = one.group.long, sources = {}, sinks = {} }
    for i, wish in ipairs(wishes) do
        if not source[wish.source] then
            table.insert(group.sources, one.group.sources[wish.source])
            source[wish.source] = #group.sources
        end
        if not sink[wish.sink] then
            table.insert(group.sinks, one.group.sinks[wish.sink])
            sink[wish.sink] = #group.sinks
        end
        out[i] = { turn = wish.turn, source = source[wish.source], sink = sink[wish.sink] }
    end
    return { wishes = out, shared = one.shared, group = group }
end

--- @param places Vector[]
--- @return Vector
local function middle_of(places)
    local x, y = 0, 0
    for _, at in ipairs(places) do x, y = x + at.x, y + at.y end
    return { x = x / #places, y = y / #places }
end

--- What to try next for the turns that got none from their group's ramp: another ramp for
--- them all, or, when nothing serves any of them, one each.
--- @param one ConnectGroup
--- @param some boolean  # others of it did
--- @param missing RampWish[]
--- @return ConnectGroup[]
local function rest_of(one, some, missing)
    local out = {}
    if not one.shared then return out end
    if some then
        out[1] = only(one, missing)
    else
        for _, wish in ipairs(missing) do
            -- (the junction's legs: it's looked for on them the next time)
            local turn, alone = wish.turn, nil
            alone = own_group({ from = one.group.sources[wish.source], to = one.group.sinks[wish.sink], travel = turn.travel })
            if alone then
                alone.wishes[1].turn = turn
                out[#out + 1] = alone
            end
        end
    end
    -- (the same one as in an earlier round: its places are known)
    local whole = one.part or one
    whole.parts = whole.parts or {}
    for i, part in ipairs(out) do
        local known
        for _, other in ipairs(whole.parts) do
            local same = other.shared == part.shared and #other.wishes == #part.wishes
            for k, wish in ipairs(part.wishes) do same = same and other.wishes[k].turn == wish.turn end
            if same then known = other end
        end
        if not known then
            part.part = whole
            table.insert(whole.parts, part)
        end
        out[i] = known or part
    end
    return out
end

--- A turn that needs a ramp.
--- @param job ConnectionsJob
--- @param now MeetingWork
--- @param wish TurnWish
--- @return boolean  # false: too sharp, or no track there to turn from or to
local function want_ramp(job, now, wish)
    if not (wish.from[1] and wish.to[1]) then return false end
    local turn = { track = now.track, at = now.at, from = wish.from, to = wish.to, travel = wish.travel, meets = now.meets, own = now.own }
    if job.tracks[now.track].levels ~= "shared" and not own_group(turn) then return false end
    table.insert(job.wanted, turn)
    return true
end

--- A meeting's turns that need ramps: groups of their own, or part of a junction.
--- @param job ConnectionsJob
--- @param now MeetingWork
local function sort_wanted(job, now)
    local all = job.wanted
    job.wanted = {}
    if job.tracks[now.track].levels ~= "shared" then
        for _, turn in ipairs(all) do table.insert(job.groups, own_group(turn)) end
        return
    end
    local junction
    for _, one in ipairs(job.junctions) do
        local near, within = false, true
        for _, at in ipairs(one.places) do
            local far = (at.x - now.at.x) ^ 2 + (at.y - now.at.y) ^ 2
            near, within = near or far <= lib.JOIN ^ 2, within and far <= lib.SPAN ^ 2
        end
        if near and within then
            junction = one
            break
        end
    end
    if not junction then
        junction = { places = {}, turns = {} }
        table.insert(job.junctions, junction)
    end
    table.insert(junction.places, now.at)
    for _, turn in ipairs(all) do table.insert(junction.turns, turn) end
end

--- Look for a group's turns that are there, a rail end at a time.
--- @param job ConnectionsJob
--- @param one ConnectGroup
--- @param stand FitsSupport|nil
--- @return MeetingTurn[]|nil found, RampWish[] missing  # nil: not done yet
local function look_up(job, one, stand)
    job.look = job.look or { next = 1, found = {}, missing = {} }
    local look = job.look --[[@as LookUp]]
    local wish = one.wishes[look.next]
    if not wish then
        job.look = nil
        return look.found, look.missing
    end
    local from, to = one.group.sources[wish.source], one.group.sinks[wish.sink]
    look.route = look.route or new_route({ from = from, to = to, travel = wish.turn.travel })
    local done, there = step_route(job, look.route, wish.turn.own, true)
    if not done then return nil, {} end
    if there then
        local down, t = one.group.down, wish.turn.track
        local supports = carry(job, raised(there.pieces), down and from or to, down and there.from or there.to, {}, t, stand)
        table.insert(look.found, { pieces = there.pieces, from = there.from, to = there.to, travel = wish.turn.travel, supports = supports, track = t, meets = wish.turn.meets })
        take_place(job, there.pieces, supports)
    else
        table.insert(look.missing, wish)
    end
    look.next, look.route = look.next + 1, nil
    return nil, {}
end

--- Go on with a meeting's turns: ones that are there, else new ones that fit.
--- @param job ConnectionsJob
--- @param now MeetingWork
--- @param fits FitsRail
--- @param stand FitsSupport|nil
--- @param budget number
--- @return boolean done
local function make_turns(job, now, fits, stand, budget)
    local g, wish = job.graph, now.wishes[now.next]
    if not wish then
        if now.made == 0 then graph.mark(job.unconnected, now.at.x, now.at.y) end
        return true
    end
    local found
    local missing = false
    if now.other and job.tracks[now.track].levels == "shared" then
        if want_ramp(job, now, wish) then now.made = now.made + 1 end
    elseif not now.search then
        now.route = now.route or new_route(wish)
        local done, there = step_route(job, now.route, now.own, now.other)
        if not done then return false end
        now.route, found = nil, there
        if not found and now.other then
            if want_ramp(job, now, wish) then now.made = now.made + 1 end
        elseif not found then
            now.search, now.avoided = turns.new(wish.from, wish.to, now.at), 0
            -- (too sharp, or no track there to turn from or to)
            if now.search then return false end
        end
    else
        local done, used = turns.step(now.search, budget, function(piece)
            local before = g.work
            local fit = piece_fits(job, piece, now.track, fits)
            local work = g.work - before
            g.work = before -- (it's in what the step used)
            return fit, work
        end)
        g.work = g.work + used
        if not done then return false end
        found = now.search.found
        for _, piece in ipairs(found and not now.search.fit and found.pieces or {}) do
            if not piece_fits(job, piece, now.track, fits) then
                turns.be_careful(now.search)
                return false
            end
        end
        local touching = found and now.avoided < AVOID and touches(job, found --[[@as MeetingTurn]])
        if touching then
            now.avoided = now.avoided + 1
            turns.ban(now.search, touching)
            return false
        end
        missing = not found
    end
    if found then
        now.made = now.made + 1
        local supports
        local up = wish.from[1].up
        -- (up there with ramps to come: before they take the room)
        if now.other or up and job.tracks[now.track].levels then
            supports = carry(job, raised(found.pieces), up and wish.from or wish.to, up and found.from or found.to, {}, now.track, stand)
        end
        table.insert(now.found, { pieces = found.pieces, from = found.from, to = found.to, travel = wish.travel, supports = supports })
        take_place(job, found.pieces, supports)
    elseif missing then
        graph.mark(job.unconnected, now.at.x, now.at.y)
    end
    now.search, now.next = nil, now.next + 1
    return false
end

--- @param job ConnectionsJob
--- @param now {track: integer|nil, found: MeetingTurn[]}  # (nil: they say)
local function add_turns(job, now)
    for _, turn in ipairs(now.found) do
        table.insert(job.turns, { pieces = turn.pieces, travel = turn.travel, track = now.track or turn.track, supports = turn.supports })
    end
end

-- Ramps -------------------------------------------------------------------------

--- Whether a ramp has its strip to itself: nothing else may be there, on either level.
--- @param job ConnectionsJob
--- @param ramp RailPiece
--- @return boolean
local function strip_free(job, ramp)
    local g = job.graph
    for _, c in ipairs(rails.cells("rail-ramp", ramp.direction)) do
        local x, y = math.floor(ramp.x + c[1]), math.floor(ramp.y + c[2])
        g.work = g.work + TILE_COST
        if job.covered[graph.tile(x, y)] or graph.under_track(g, job.under, x, y) then return false end
    end
    return true
end

--- Whether a curve to or from a ramp fits: on no ramp's strip, nor touching other track or
--- running along it, and carried where it's elevated (by `curve.supports`). It gets its tiles in `here`.
--- @param job ConnectionsJob
--- @param curve RampCurve
--- @param ramp RailPiece
--- @param leg LegEnd[]  # the track it leaves or joins
--- @param here table<integer, "ramp"|"rail"|"support">  # what the ramp and its other curves take up
--- @param t integer
--- @param fits FitsRail
--- @param stand FitsSupport|nil
--- @return boolean
local function curve_fits(job, curve, ramp, leg, here, t, fits, stand)
    local g, pieces = job.graph, curve.pieces
    for i, piece in ipairs(pieces) do
        local own = i == (curve.source and #pieces or 1) -- (it joins the ramp)
        for _, c in ipairs(rails.cells(piece.ground_name, piece.direction)) do
            local x, y = math.floor(piece.x + c[1]), math.floor(piece.y + c[2])
            g.work = g.work + TILE_COST
            if not own and here[graph.tile(x, y)] == "ramp" or graph.under_track(g, job.under, x, y) == "ramp" then return false end
        end
    end
    for _, piece in ipairs(pieces) do
        -- (along track it would have joined before its leg, where the next build doesn't look)
        if graph.between(g, graph.ends_of(piece)) or not piece_fits(job, piece, t, fits) then return false end
    end
    -- (with the ramp: how the curve comes to it matters too)
    local turn = { pieces = { table.unpack(pieces) }, from = curve.source and curve.leg or {}, to = curve.sink and curve.leg or {}, travel = 1 }
    table.insert(turn.pieces, curve.source and #pieces + 1 or 1, ramp)
    if touches(job, turn) then return false end
    if pieces[1].up then
        curve.supports = carry(job, turn.pieces, leg, curve.leg, here, t, stand)
        return curve.supports ~= nil
    end
    for _, piece in ipairs(pieces) do
        for _, c in ipairs(rails.cells(piece.ground_name, piece.direction)) do
            local tile = graph.tile(piece.x + c[1], piece.y + c[2])
            here[tile] = here[tile] or "rail"
        end
    end
    return true
end

--- The turns of a group, with the ramp they go over.
--- @param job ConnectionsJob
--- @param one ConnectGroup
--- @param fits FitsRail
--- @param stand FitsSupport|nil
--- @param budget number
--- @return MeetingTurn[]|nil found, RampWish[] missing  # nil: not done yet
local function place_ramp(job, one, fits, stand, budget)
    local g = job.graph
    job.ramp = job.ramp or ramps.new(one.group, one.places)
    local t = one.wishes[1].turn.track
    local done, used = ramps.step(job.ramp, budget / RAMPS_COST, function(ramp, curves)
        local before, out, here = g.work, {}, {}
        for _, c in ipairs(rails.cells("rail-ramp", ramp.direction)) do here[graph.tile(ramp.x + c[1], ramp.y + c[2])] = "ramp" end
        -- (on the ground first: supports can stand elsewhere)
        for _, up in ipairs({ false, true }) do
            for c, curve in ipairs(curves) do
                local leg = curve.source and one.group.sources[curve.source] or one.group.sinks[curve.sink]
                if curve.pieces[1].up == up then out[c] = curve_fits(job, curve, ramp, leg, here, t, fits, stand) end
            end
        end
        local work = g.work - before
        g.work = before -- (it's in what the step used)
        return out, work
    end, function(ramp)
        local before = g.work
        local free = strip_free(job, ramp) and piece_fits(job, ramp, t, fits)
        local work = g.work - before
        g.work = before
        return free, work
    end)
    g.work = g.work + used * RAMPS_COST
    if not done then return nil, {} end
    one.places = job.ramp.places
    local from, to, turned, missing = {}, {}, {}, {}
    for _, curve in ipairs(job.ramp.found and job.ramp.found.curves or {}) do
        if curve.source then from[curve.source] = curve else to[curve.sink] = curve end
    end
    for _, wish in ipairs(one.wishes) do
        local a, b = from[wish.source], to[wish.sink]
        if a and b then
            local pieces = {}
            for _, piece in ipairs(a.pieces) do pieces[#pieces + 1] = piece end
            pieces[#pieces + 1] = job.ramp.found.ramp
            for _, piece in ipairs(b.pieces) do pieces[#pieces + 1] = piece end
            local supports = a.supports or b.supports
            turned[#turned + 1] = { pieces = pieces, from = a.leg, to = b.leg, travel = wish.turn.travel, supports = supports, track = wish.turn.track, meets = wish.turn.meets }
            take_place(job, pieces, supports)
        else
            missing[#missing + 1] = wish
        end
    end
    job.ramp = nil
    return turned, missing
end

-- Ends --------------------------------------------------------------------------

--- The last rail end of a planned track, facing out of it.
local function last_joint(g, track, stop)
    return graph.joint(g, state_of(g, track, stop and #track.ids or 1, stop and 1 or -1))
end

--- The rail ends of a planned track up to one of its ends, for trains going a way. (One
--- piece of it stays, whatever leaves where. If it ends in its own ramp, from its top on.)
--- @param job ConnectionsJob
--- @param t integer
--- @param stop boolean
--- @param way integer
--- @param far number  # from the meeting to that end
--- @param reach number|nil  # see `leg`
--- @return PlannedEnd[]
local function end_leg(job, t, stop, way, far, reach)
    local g, track = job.graph, job.tracks[t]
    local stay, k = job.cuts[t] or { first = 1, last = #track.ids }, stop and #track.ids or 1
    if is_ramp(g, track.ids[k]) then
        local length = g.pieces[track.ids[k]].length
        far, reach, k = far + length, reach and reach + length, k + (stop and -1 or 1)
        if not track.ids[k] then return {} end
    end
    local e = graph.joint(g, state_of(g, track, k, stop and 1 or -1))
    if (way > 0) ~= stop then e = graph.turned(e) end
    local all = { { x = e.x, y = e.y, direction = e.direction, up = e.up, far = far, k = stop and k or k - 1 } }
    for _, other in ipairs(planned_leg(job, t, k, way, (way > 0) == stop, far, reach)) do all[#all + 1] = other end
    local out = {}
    for _, other in ipairs(all) do
        if other.k >= stay.first and stop or other.k < stay.last and not stop then out[#out + 1] = other end
    end
    return out
end

--- Whether the end of a planned track is on track that goes on from there: joined already.
--- If its last pieces are that track's own, it's cut where they start.
--- @param job ConnectionsJob
--- @param t integer
--- @param stop boolean
--- @return boolean
local function joined_already(job, t, stop)
    local g, track = job.graph, job.tracks[t]
    local on = false
    for _, state in ipairs(onward(job, last_joint(g, track, stop))) do on = on or not g.pieces[(graph.parts(state))].track end
    if not on then return false end
    local k, step, far = stop and #track.ids or 1, stop and -1 or 1, 0
    while track.ids[k] and g.pieces[track.ids[k]].there and far < lib.END do
        far = far + g.pieces[track.ids[k]].length
        local from = straightest(g, before(job, state_of(g, track, k, -step)))
        if from and not g.pieces[(graph.parts(from))].track then
            if track.ids[k + step] then
                local stay = job.cuts[t] or { first = 1, last = #track.ids }
                stay[stop and "last" or "first"] = k + step
                job.cuts[t] = stay
            end
            break
        end
        k = k + step
    end
    return true
end

--- A loose rail end near a planned track's, about facing it.
--- @param job ConnectionsJob
--- @param e GraphEnd  # that track's
--- @return EndMeeting|nil
local function loose_end(job, e)
    local g, best = job.graph, nil
    for _, state in ipairs(graph.joints_near(g, e, lib.LOOSE)) do
        local id = graph.parts(state)
        local at = graph.turned(graph.joint(g, state))
        if not g.pieces[id].track and not is_ramp(g, id) and math.abs(turns.steps(e.direction, at.direction)) <= 2 and not graph.onward(g, graph.joint(g, state))[1] then
            local far = math.sqrt((at.x - e.x) ^ 2 + (at.y - e.y) ^ 2)
            if not best or far < best.far or far == best.far and graph.key(at) < graph.key(best.loose) then
                best = { id = id, at = { x = at.x, y = at.y }, far = far, loose = { x = at.x, y = at.y, direction = at.direction, up = at.up, far = 0 } }
            end
        end
    end
    return best
end

--- Where a planned track was led to a loose end before: the rail end nearest to its own on
--- track that goes off from it there. A turn to other track does too, but joins that.
--- @param job ConnectionsJob
--- @param t integer
--- @param stop boolean
--- @param e GraphEnd
--- @return EndMeeting|nil, boolean|nil joins  # whether it's a turn by its looks
local function tail_there(job, t, stop, e)
    local g, best, best_joins = job.graph, nil, nil
    for _, from in ipairs(end_leg(job, t, stop, stop and 1 or -1, 0)) do
        for _, state in ipairs(graph.onward(g, from)) do
            local far, joins, found = 0, job.built[(graph.parts(state))] == true, nil
            local at = state --- @type integer|nil
            while at and far < lib.LEG do
                local id = graph.parts(at)
                if g.pieces[id].track or is_ramp(g, id) then break end
                local joint = graph.joint(g, at)
                far = far + g.pieces[id].length
                local off = math.sqrt((joint.x - e.x) ^ 2 + (joint.y - e.y) ^ 2)
                if off <= lib.LOOSE and math.abs(turns.steps(e.direction, joint.direction)) <= 2 and (not found or off < found.far) then
                    found = { id = id, at = { x = joint.x, y = joint.y }, far = off, loose = { x = joint.x, y = joint.y, direction = joint.direction, up = joint.up, far = 0 } }
                end
                at = straightest(g, graph.after(g, at))
            end
            if found and (not best or best_joins and not joins or best_joins == joins and found.far < best.far) then best, best_joins = found, joins end
        end
    end
    return best, best_joins
end

--- Track near an end, each once, nearest first.
--- @param job ConnectionsJob
--- @param all EndMeeting[]
--- @param own table<integer, true>  # pieces of tracks met already; gets those of these
--- @return EndMeeting[]
local function each_once(job, all, own)
    local g, out = job.graph, {}
    table.sort(all, function(a, b)
        local p, q = g.pieces[a.id], g.pieces[b.id]
        if a.beside ~= b.beside then return b.beside end
        if a.far ~= b.far then return a.far < b.far end
        if p.x ~= q.x then return p.x < q.x end
        if p.y ~= q.y then return p.y < q.y end
        return p.shape < q.shape
    end)
    for _, one in ipairs(all) do
        if not own[one.id] then
            out[#out + 1] = one
            for side = 1, 2 do existing_leg(job, graph.state(one.id, side), false, own) end
        end
    end
    return out
end

--- The tracks that a planned one crosses on its pieces past where it's cut, or shortly
--- before that, besides the ones joined there: its end is their end too. (Turns from them
--- onto it would only lead to the ones joined at its end.)
--- @param job ConnectionsJob
--- @param t integer
--- @param stop boolean
--- @param work TrackEndWork
--- @return EndMeeting[]
local function cut_off(job, t, stop, work)
    local g, track, all, own, far = job.graph, job.tracks[t], {}, {}, 0
    for _, one in ipairs(work.list) do
        for side = 1, one.joined and 2 or 0 do existing_leg(job, graph.state(one.id, side), false, own) end
    end
    local k, step, before = stop and #track.ids or 1, stop and -1 or 1, 0
    while track.ids[k] do
        local id = track.ids[k]
        local kept = stop and k <= work.cut or not stop and k > work.cut
        -- (a loose end: trains go on there)
        if kept and (before >= lib.END or work.list[1].loose) then break end
        if kept then before = before + g.pieces[id].length end
        local piece = g.pieces[id]
        for _, level in ipairs(crossed_by_planned(job, t, id)) do
            for _, other in ipairs(level.crossed) do
                all[#all + 1] = { id = other, other = level.other, far = far + piece.length / 2, at = { x = (piece.x + g.pieces[other].x) / 2, y = (piece.y + g.pieces[other].y) / 2 }, beside = false, k = k }
            end
        end
        far, k = far + piece.length, k + step
    end
    if not work.list[1].loose then
        local inner = job.inner[t]
        if stop then inner.last = math.min(inner.last, k) else inner.first = math.max(inner.first, k) end
    end
    return each_once(job, all, own)
end

--- The tracks that a planned one meets at its end: that its last pieces cross, or that
--- it would cross going straight on, or beside it. Each once, nearest first.
--- @param job ConnectionsJob
--- @param t integer
--- @param stop boolean
--- @param e GraphEnd  # its end, on the level to look at
--- @param level true|nil  # that's the other one
--- @return EndMeeting[]
local function tracks_at(job, t, stop, e, level)
    local g, track, all = job.graph, job.tracks[t], {}
    local function add(id, far, x, y, beside, k)
        all[#all + 1] = { id = id, other = level, far = far, at = { x = x, y = y }, beside = beside, k = k }
    end
    local k, far = stop and #track.ids or 1, 0
    while track.ids[k] and far < lib.END do
        local piece = g.pieces[track.ids[k]]
        if is_ramp(g, track.ids[k]) then break end
        for _, one in ipairs(crossed_by_planned(job, t, track.ids[k])) do
            for _, id in ipairs(one.other == level and one.crossed or {}) do
                add(id, far + piece.length / 2, (piece.x + g.pieces[id].x) / 2, (piece.y + g.pieces[id].y) / 2, false, k)
            end
        end
        k, far = k + (stop and -1 or 1), far + piece.length
    end
    local straight
    for _, ext in ipairs(rails.extensions(e.direction)) do if ext.goal.direction == e.direction then straight = ext end end
    local length = math.sqrt(straight.goal.x ^ 2 + straight.goal.y ^ 2)
    local i, limit = 0, lib.END
    while i * length < limit do
        local piece = graph.piece(straight.name, straight.direction, e.x + i * straight.goal.x + straight.x, e.y + i * straight.goal.y + straight.y, e.up) --[[@as GraphPiece]]
        for _, id in ipairs(crossed_tracks(job, piece, graph.crossed_by(g, piece))) do
            add(id, (i + 0.5) * length, (piece.x + g.pieces[id].x) / 2, (piece.y + g.pieces[id].y) / 2, false)
            if limit == lib.END then limit = i * length + lib.END end
        end
        i = i + 1
    end
    for _, state in ipairs(graph.joints_near(g, e, lib.LOOSE)) do
        local id, at = graph.parts(state), graph.joint(g, state)
        if not g.pieces[id].track and not job.built[id] and not is_ramp(g, id) and not skipped(job, id) then
            add(id, math.sqrt((at.x - e.x) ^ 2 + (at.y - e.y) ^ 2), at.x, at.y, true)
        end
    end
    return each_once(job, all, {})
end

--- What a planned track meets at one of its ends.
--- @param job ConnectionsJob
--- @param t integer
--- @param stop boolean
--- @return EndMeeting[]
local function meets_at(job, t, stop)
    local g, track = job.graph, job.tracks[t]
    local n = #track.ids
    local e, own_ramp, out = last_joint(g, track, stop), is_ramp(g, track.ids[stop and n or 1]), {}
    if track.on and not own_ramp then
        local loose = loose_end(job, e)
        if loose then return { loose } end
        local tail, joins = tail_there(job, t, stop, e)
        if tail and not joins then return { tail } end
        out = tracks_at(job, t, stop, e)
        if not out[1] and tail then return { tail } end
    end
    if track.levels then
        -- (its own ramp's foot is on the other level already)
        local there = { x = e.x, y = e.y, direction = e.direction, up = own_ramp == (e.up or false) or nil }
        for _, one in ipairs(tracks_at(job, t, stop, there, true)) do out[#out + 1] = one end
    end
    if out[1] then
        local inner, far = job.inner[t] or { first = 1, last = n }, 0
        local k = stop and n or 1
        while track.ids[k] and far < lib.END do
            far, k = far + g.pieces[track.ids[k]].length, k + (stop and -1 or 1)
        end
        inner[stop and "last" or "first"] = k
        job.inner[t] = inner
    end
    return out
end

--- The turns at the end of a planned track, or its way to a loose end.
--- @param job ConnectionsJob
--- @param t integer
--- @param stop boolean
--- @param one EndMeeting
--- @return MeetingWork|nil  # nil: not known yet, ask again in another step
local function plan_end(job, t, stop, one)
    local outward = stop and 1 or -1
    if one.loose then
        local at = one.loose
        if not stop then at = { x = at.x, y = at.y, direction = (at.direction + 8) % 16, up = at.up, far = 0 } end
        local leg_there, own_end = { at }, end_leg(job, t, stop, 1, 0)
        return { track = t, at = one.at, wishes = { { from = stop and own_end or leg_there, to = stop and leg_there or own_end, travel = 1 } },
            next = 1, own = {}, avoided = 0, made = 0, found = {} }
    end
    local comes, goes, reach = {}, {}, one.other and lib.RAMP_LEG
    local function leg_for(way)
        if one.k then return planned_leg(job, t, one.k, way, way == outward, nil, reach) end
        return end_leg(job, t, stop, way, one.far, reach)
    end
    if job.tracks[t].travel * outward >= 0 then comes[1] = leg_for(outward) end
    if job.tracks[t].travel * outward <= 0 then goes[1] = leg_for(-outward) end
    local now = plan_turns(job, t, one.id, one.at, comes, goes, one.other)
    if now then now.meets = one end
    return now
end

--- @class ConnectionStages
local STAGES = {}

--- The states going off from planned track.
function STAGES.leave(job, k)
    local g, track = job.graph, job.tracks[job.track]
    if not track then
        job.track = 1
        return "derive"
    end
    local id = (track.on or track.levels) and track.ids[k]
    if not id then
        job.track, job.cursor = job.track + 1, 0
        return nil
    end
    for side = 1, 2 do
        for _, state in ipairs(graph.after(g, graph.state(id, side))) do
            if not g.pieces[(graph.parts(state))].track then table.insert(job.queue, { state = state, far = 0 }) end
        end
    end
end

--- Those that trains only get to from planned track, up to BUILT tiles on. (RAMP_ROUTE, once
--- over a ramp.)
function STAGES.derive(job, i)
    local g, one = job.graph, job.queue[i]
    if not one then return "mark" end
    local id = graph.parts(one.state)
    if job.derived[one.state] or one.far > (one.over and lib.RAMP_ROUTE or BUILT) then return nil end
    for _, from in ipairs(graph.before(g, one.state)) do
        -- (it's in the queue again if that one turns out to be derived)
        if not g.pieces[(graph.parts(from))].track and not job.derived[from] then return nil end
    end
    job.derived[one.state] = true
    for _, on in ipairs(graph.after(g, one.state)) do
        if not g.pieces[(graph.parts(on))].track then table.insert(job.queue, { state = on, far = one.far + g.pieces[id].length, over = one.over or is_ramp(g, id) }) end
    end
end

--- Those of them that lead on to other track are turns.
function STAGES.mark(job, i)
    local g, one = job.graph, job.queue[i]
    if not one then
        job.queue, job.derived = nil, nil
        return "stand"
    end
    if not job.derived[one.state] then return nil end
    local joins = false
    for _, on in ipairs(graph.after(g, one.state)) do
        joins = joins or g.pieces[(graph.parts(on))].track ~= nil
        for _, from in ipairs(graph.before(g, on)) do joins = joins or not g.pieces[(graph.parts(from))].track and job.derived[from] == nil end
    end
    local stack = joins and { one.state } or {}
    while stack[1] do
        local state = table.remove(stack)
        job.derived[state] = false -- (each once; nil: not derived)
        job.built[(graph.parts(state))] = true
        for _, from in ipairs(graph.before(g, state)) do if job.derived[from] then stack[#stack + 1] = from end end
    end
end

--- Around a piece, as far as supports at its ends reach (tiles).
local CORNERS = { { -5, -5 }, { 5, -5 }, { -5, 5 }, { 5, 5 } }

--- What carries the planned tracks up there, before any ramp can take its room. (Only if
--- there will be ramps: else that's done when they're laid.)
function STAGES.stand(job, t, _, stand)
    local g, track, ramped = job.graph, job.tracks[t], false
    if not track then return "ends" end
    for _, other in ipairs(job.tracks) do ramped = ramped or other.levels ~= nil end
    if not ramped then return "ends" end
    -- (first the map along it, a piece at a time)
    job.ahead = (job.ahead or 0) + 1
    local id = track.ids[job.ahead]
    if id then
        local piece = g.pieces[id]
        if piece.up then
            for _, c in ipairs(CORNERS) do graph.under_track(g, job.under, math.floor(piece.x + c[1]), math.floor(piece.y + c[2])) end
        end
        return "again"
    end
    job.ahead = nil
    local up = false
    for _, other in ipairs(track.ids) do up = up or g.pieces[other].up == true end
    if not up then return nil end
    g.work = g.work + #track.ids
    local here = {}
    job.supports[t] = rails.supports(track, function(at) return takes_support(job, at, here, t, stand) end)
    for _, at in ipairs(job.supports[t]) do
        job.standing[support_key(at)] = true
        cover(job, at, rails.support_cells(at.direction), "support")
    end
end

--- Both ends of each planned track.
function STAGES.ends(job, i, fits, stand, budget)
    local g, t, stop = job.graph, math.ceil(i / 2), i % 2 == 0
    local track = job.tracks[t]
    if not track then return "find" end
    if not (track.on or track.levels) or track.closed or not track.ids[1] then return nil end
    -- (both first: how much of the track stays matters to either)
    if not stop then job.joined = { start = joined_already(job, t, false), stop = joined_already(job, t, true) } end
    if job.joined[stop and "stop" or "start"] or not track.levels and is_ramp(g, track.ids[stop and #track.ids or 1]) then return nil end
    if not job.ending then
        job.ending = { list = meets_at(job, t, stop), next = 1 }
        return "again"
    end
    local work = job.ending
    local one = work.list[work.next]
    --- Where the track is cut for a turn.
    local function cut_at(found)
        local k = found.from.k or found.to.k --[[@as integer]]
        work.cut = work.cut and (stop and math.max or math.min)(work.cut, k) or k
    end
    -- (its ramps right away: where they leave says where it's cut)
    if not one and job.wanted[1] then
        local places = {}
        for i, turn in ipairs(job.wanted) do places[i] = turn.at end
        if track.levels == "shared" then job.looking = shared_groups(job.wanted, middle_of(places)) end
        for _, turn in ipairs(track.levels ~= "shared" and job.wanted or {}) do table.insert(job.groups, own_group(turn)) end
        job.wanted = {}
    end
    if not one and (job.looking[1] or job.groups[1]) then
        local group, looking = job.looking[1] or job.groups[1], job.looking[1] ~= nil
        local found, missing
        if looking then found, missing = look_up(job, group, stand) else found, missing = place_ramp(job, group, fits, stand, budget) end
        if not found then return "again" end
        table.remove(looking and job.looking or job.groups, 1)
        add_turns(job, { found = found })
        for _, turn in ipairs(found) do
            cut_at(turn)
            turn.meets.joined = true
        end
        local rest = missing[1] and rest_of(group, looking or found[1] ~= nil, missing) or {}
        for _, part in ipairs(rest) do table.insert(job.groups, part) end
        for _, wish in ipairs(rest[1] and {} or missing) do graph.mark(job.unconnected, wish.turn.at.x, wish.turn.at.y) end
        return "again"
    end
    if not one then
        -- (once: the cut only moves outwards from here)
        local cut = work.cut and not work.looked and cut_off(job, t, stop, work) or {}
        work.looked = true
        for _, other in ipairs(cut) do
            if work.list[1].loose then
                -- (the way to the loose end runs over it, and trains go on there: no end of theirs)
                graph.mark(job.unconnected, other.at.x, other.at.y)
            else
                table.insert(work.list, other)
            end
        end
        if work.list[work.next] then return "again" end
        if work.cut then
            local stay = job.cuts[t] or { first = 1, last = #track.ids }
            if stop then stay.last = work.cut else stay.first = work.cut + 1 end
            job.cuts[t] = stay
        end
        job.ending = nil
        return nil
    end
    job.now = job.now or plan_end(job, t, stop, one)
    if not job.now or not make_turns(job, job.now, fits, stand, budget) then return "again" end
    for _, found in ipairs(job.now.found) do
        cut_at(found)
        if one.loose then
            job.tails[t] = job.tails[t] or {}
            job.tails[t][stop and "stop" or "start"] = found.pieces
        end
    end
    one.joined = job.now.found[1] ~= nil
    if not one.loose then add_turns(job, job.now) end
    job.now, work.next = nil, work.next + 1
    return "again"
end

--- The planned pieces that cross track that's there.
function STAGES.find(job, k)
    local g, track = job.graph, job.tracks[job.track]
    if not track then return "turns" end
    local id = (track.on or track.levels) and track.ids[k]
    if not id then
        job.track, job.first = job.track + 1, #job.meetings + 1
        job.cursor = 0
        return nil
    end
    for _, span in pairs({ job.inner[job.track], job.cuts[job.track] }) do
        if k < span.first or k > span.last then return nil end
    end
    if is_ramp(g, id) then return nil end
    for _, level in ipairs(crossed_by_planned(job, job.track, id)) do
        for _, other in ipairs(level.crossed) do meet(job, k, other, level.other) end
    end
end

--- Each meeting's turns, one after the other.
function STAGES.turns(job, m, fits, stand, budget)
    local meeting = job.meetings[m]
    if not meeting then
        for _, junction in ipairs(job.junctions) do
            for _, one in ipairs(shared_groups(junction.turns, middle_of(junction.places))) do table.insert(job.looking, one) end
        end
        return "routes"
    end
    job.now = job.now or plan_meeting(job, meeting)
    if not job.now or not make_turns(job, job.now, fits, stand, budget) then return "again" end
    add_turns(job, job.now)
    if job.now.other then sort_wanted(job, job.now) end
    job.now = nil
end

--- The turns of junctions that are there already.
function STAGES.routes(job, i, _, stand)
    local looking = job.looking[i]
    if not looking then
        -- (shared ramps first, then the sharpest turns: they have the fewest places)
        local order = {}
        for i, one in ipairs(job.groups) do order[one] = i end
        table.sort(job.groups, function(a, b)
            local p, q = math.abs(a.group.want or 16), math.abs(b.group.want or 16)
            if p ~= q then return p > q end
            return order[a] < order[b]
        end)
        job.round = { number = 1, others = #job.turns, missing = {}, again = {}, ramps = 0, order = { table.unpack(job.groups) } }
        return "ramps"
    end
    local found, missing = look_up(job, looking, stand)
    if not found then return "again" end
    add_turns(job, { found = found })
    if missing[1] then table.insert(job.groups, only(looking, missing)) end
end

--- All the ramps are placed: once more, if some found no place or took more than one, or settle for the best.
--- @param job ConnectionsJob
--- @return "ramps"|"done"
local function next_round(job)
    local round = job.round --[[@as RampRound]]
    local best = round.best
    local better = not best or #round.missing < #best.missing or #round.missing == #best.missing and round.ramps < best.ramps
    if better then
        round.best = { turns = { table.unpack(job.turns, round.others + 1) }, missing = round.missing, ramps = round.ramps }
    end
    local first, same = {}, true
    for i, one in ipairs(round.again) do
        first[one] = true
        same = same and round.order[i] == one
    end
    -- (in the same order they'd find the same)
    local last = round.number == ROUNDS or same or not better
    for i = #job.turns, round.others + 1, -1 do job.turns[i] = nil end
    if last then
        for _, turn in ipairs(round.best.turns) do table.insert(job.turns, turn) end
        for _, wish in ipairs(round.best.missing) do graph.mark(job.unconnected, wish.turn.at.x, wish.turn.at.y) end
        return "done"
    end
    for _, one in ipairs(round.order) do if not first[one] then table.insert(round.again, one) end end
    job.groups = { table.unpack(round.again) }
    job.covered, job.turn_ends = {}, {}
    for _, supports in pairs(job.supports) do for _, at in ipairs(supports) do cover(job, at, rails.support_cells(at.direction), "support") end end
    for _, turn in ipairs(job.turns) do take_place(job, turn.pieces, turn.supports) end
    job.round = { number = round.number + 1, others = round.others, missing = {}, again = {}, ramps = 0, order = round.again, best = round.best }
    return "ramps"
end

--- Each group's ramp, one after the other.
function STAGES.ramps(job, i, fits, stand, budget)
    local one, round = job.groups[i], job.round --[[@as RampRound]]
    if not one then return next_round(job) end
    local found, missing = place_ramp(job, one, fits, stand, budget)
    if not found then return "again" end
    add_turns(job, { found = found })
    if found[1] then round.ramps = round.ramps + 1 end
    if not missing[1] then return nil end
    local rest, known = rest_of(one, found[1] ~= nil, missing), false
    for k, part in ipairs(rest) do table.insert(job.groups, i + k, part) end
    for _, wish in ipairs(rest[1] and {} or missing) do table.insert(round.missing, wish) end
    for _, other in ipairs(round.again) do known = known or other == (one.part or one) end
    if not known then table.insert(round.again, one.part or one) end
end

--- Do up to about `budget` units of work.
--- @param job ConnectionsJob
--- @param budget number
--- @param fits FitsRail
--- @param stand FitsSupport|nil  # (nil: they always fit)
--- @return boolean done, number used
function lib.step(job, budget, fits, stand)
    local spent = 0
    while job.stage ~= "done" and spent < budget do
        local before = job.graph.work
        local next_stage = STAGES[job.stage](job, job.cursor, fits, stand, budget - spent)
        spent = spent + 1 + job.graph.work - before
        if next_stage == "again" then
            -- (more to do for the same one)
        elseif next_stage then job.stage, job.cursor = next_stage, 1 else job.cursor = job.cursor + 1 end
    end
    return job.stage == "done", spent
end

return lib
