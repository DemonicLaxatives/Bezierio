--- Signals where planned track crosses other track, planned or there already: a chain
--- signal before each crossing, a normal one after it if a train fits before the next
--- signal, else a chain signal. Works on a RailGraph (rail_graph.lua), as a resumable
--- job of plain data.
---
--- Existing track gets signals too, and loses ones that the new ones make needless.
--- Trains that run both ways on a track need its signals in pairs: there, every joint
--- used gets one for each way, both chain signals (two trains must not enter it from both ends).
local graph = require("scripts.build.rail_graph")

local lib = {}

--- Pieces looked at each way for room for a signal, before giving up.
lib.REACH = 60
--- How far (tiles) existing track is followed for signals telling which way it runs.
lib.DIRECTION_REACH = 200
--- Map chunks read at once for that: the next ones in another step.
local READS = 2
--- A signal up to this far (tiles) before the one at a crossing is needless.
lib.NEAR = 12
--- Crossings without signals closer than this (tiles) are one mark.
local MARK_APART = 10
--- Rails from before 2.0 nearer than this (tiles) to a planned one may cross it.
local LEGACY_NEAR = 5

--- @class CrossingTrack  # a planned track
--- @field layer integer
--- @field on boolean      # its crossings are signalled
--- @field travel integer  # 1 forwards, -1 backwards, 0 both
--- @field train number    # a train's length (tiles)

--- @class CrossingSignal
--- @field spot GraphSignal
--- @field chain boolean
--- @field layer integer
--- @field twin GraphSignal|nil  # the other one of a pair
--- @field foreign boolean    # beside track that isn't planned

--- @class SignalRemoval
--- @field spot GraphSignal
--- @field first boolean|nil     # it stands where planned track goes: before that's built
--- @field instead GraphSignal[]  # the signals that make it needless: without them it stays (none: no train comes that way)

--- @class ChosenJoint
--- @field at GraphEnd
--- @field state integer    # the state leading to it
--- @field entry boolean|nil  # a crossing comes after it
--- @field exit boolean|nil   # a crossing comes before it
--- @field chain boolean|nil
--- @field paired boolean     # trains run both ways here
--- @field track integer      # the planned track it's for
--- @field dropped boolean|nil

--- @class CrossingLook  # a search from a crossing piece for the joints to signal
--- @field from integer  # state
--- @field kind "entry"|"exit"
--- @field track integer
--- @field seen table<integer, true>
--- @field stack number[][]  # to look on from: state, pieces and tiles from the crossing

--- @class CrossingsJob
--- @field graph RailGraph
--- @field tracks CrossingTrack[]
--- @field stage "find"|"choose"|"drop"|"clear"|"inside"|"finish"|"done"
--- @field cursor integer
--- @field at table<integer, integer>   # piece -> the planned track whose crossing it's in
--- @field list integer[]               # those pieces, in order
--- @field looks CrossingLook[]|nil     # choose: those left for the piece at the cursor
--- @field runs table<integer, boolean> # state -> whether trains go that way
--- @field reads integer|nil         # chunks read at which working out `runs` stops for now (see `known`)
--- @field chosen ChosenJoint[]
--- @field by_joint table<integer, integer>  # joint key -> index in chosen
--- @field spots table<integer, GraphSignal>  # joint key -> where its signal is or goes
--- @field taken table<integer, true>         # tiles with those
--- @field removed table<integer, true>      # spot keys of signals to remove
--- @field inside {spot: GraphSignal, state: integer, instead: GraphSignal[]|nil}[]  # signals to remove from inside crossings
--- @field signals CrossingSignal[]
--- @field removals SignalRemoval[]
--- @field unsignalled {x: number, y: number}[]

--- @param g RailGraph  # with the planned pieces in it (piece.track, piece.forward)
--- @param tracks CrossingTrack[]
--- @return CrossingsJob
function lib.new(g, tracks)
    return { graph = g, tracks = tracks, stage = "find", cursor = 1, at = {}, list = {}, runs = {}, chosen = {}, by_joint = {},
        spots = {}, taken = {}, removed = {}, inside = {}, signals = {}, removals = {}, unsignalled = {} }
end

--- @param job CrossingsJob
--- @param x number
--- @param y number
local function mark(job, x, y)
    for _, at in ipairs(job.unsignalled) do
        if (at.x - x) ^ 2 + (at.y - y) ^ 2 < MARK_APART ^ 2 then return end
    end
    table.insert(job.unsignalled, { x = x, y = y })
end

local function is_foreign(job, state) return job.graph.pieces[(graph.parts(state))].track == nil end

--- Whether trains leave a planned piece by a side.
--- @param job CrossingsJob
--- @param piece GraphPiece
--- @param side integer
--- @return boolean
local function track_runs(job, piece, side)
    local travel = job.tracks[piece.track].travel
    return travel == 0 or (travel == 1) == (side == piece.forward)
end

--- Whether `known` has read enough of the map for now.
--- @param job CrossingsJob
--- @return boolean
local function read_enough(job)
    return job.reads ~= nil and #job.graph.world.chunks >= job.reads
end

--- Whether nothing tells trains not to go on from a state (step: graph.after) or not to
--- come to it (graph.before), up to the next signal: one for the other way only, or
--- planned track that goes the other way.
--- @param job CrossingsJob
--- @param from integer
--- @param step fun(g: RailGraph, state: integer): integer[]
--- @return boolean
local function open_way(job, from, step)
    local g, seen, stack = job.graph, { [from] = true }, { { from, 0 } }
    while stack[1] and not read_enough(job) do
        local state, far = table.unpack(table.remove(stack))
        local others = step(g, state)
        -- (the joint between: where the earlier of the two leads)
        local joint = step == graph.after and graph.joint(g, state) or graph.turned(graph.joint(g, graph.back(state)))
        if graph.signal(g, joint, true) or far > lib.DIRECTION_REACH or not others[1] then return true end
        if not graph.signal(g, graph.turned(joint), true) then
            for _, other in ipairs(others) do
                local id, side = graph.parts(other)
                local piece = g.pieces[id]
                if piece.track then
                    if track_runs(job, piece, side) then return true end
                elseif not seen[other] then
                    seen[other] = true
                    stack[#stack + 1] = { other, far + piece.length }
                end
            end
        end
    end
    return false
end

--- Whether trains go through a piece this way: planned track's direction, else what the
--- signals along it say. Without any (or with contradicting ones), both ways.
--- @param job CrossingsJob
--- @param state integer
--- @return boolean|nil  # nil: stopped for now, only in `known`
local function runs(job, state)
    if job.runs[state] == nil then
        local id, side = graph.parts(state)
        local piece, back = job.graph.pieces[id], graph.back(state)
        if piece.track then
            job.runs[state], job.runs[back] = track_runs(job, piece, side), track_runs(job, piece, 3 - side)
        else
            local a = open_way(job, state, graph.after) and open_way(job, state, graph.before)
            local b = open_way(job, back, graph.after) and open_way(job, back, graph.before)
            if read_enough(job) then return nil end
            job.runs[state], job.runs[back] = a or not b, b or not a
            -- (the same along plain track, without following it again from every piece)
            for _, from in ipairs({ state, back }) do
                local g, way, other_way = job.graph, job.runs[from], job.runs[graph.back(from)]
                for _ = 1, lib.REACH do
                    local at, next_ones = graph.joint(g, from), graph.after(g, from)
                    if #next_ones ~= 1 or #graph.before(g, next_ones[1]) ~= 1 or graph.signal(g, at, true)
                        or graph.signal(g, graph.turned(at), true) then break end
                    from = next_ones[1]
                    if job.runs[from] ~= nil or not is_foreign(job, from) then break end
                    job.runs[from], job.runs[graph.back(from)] = way, other_way
                end
            end
        end
    end
    return job.runs[state]
end

--- Whether it's worked out which ways trains go through a piece (`runs`). If not, it has
--- read some of the map: ask again in another step, it gets further with that read.
--- @param job CrossingsJob
--- @param state integer
--- @return boolean
local function known(job, state)
    local world = job.graph.world
    job.reads = world and #world.chunks + READS
    local way = runs(job, state)
    job.reads = nil
    return way ~= nil
end

--- @param job CrossingsJob
--- @param state integer
--- @return boolean
local function both_ways(job, state) return runs(job, state) == true and runs(job, graph.back(state)) == true end

--- The states next to one that trains use.
local function used(job, states)
    local out = {}
    for _, state in ipairs(states) do if runs(job, state) then out[#out + 1] = state end end
    return out
end

local function tile(spot) return graph.key({ x = math.floor(spot.x), y = math.floor(spot.y), direction = 0, up = spot.up }) end

--- @param job CrossingsJob
--- @param at GraphEnd
--- @param spot GraphSignal
local function take(job, at, spot)
    job.spots[graph.key(at)] = spot
    job.taken[tile(spot)] = true
end

--- Find the place of a joint's signal, or both of a pair: whether there is one.
--- @param job CrossingsJob
--- @param at GraphEnd
--- @param foreign boolean
--- @param paired boolean
--- @param free fun(spot: GraphSignal, foreign: boolean): boolean
--- @return boolean
local function place(job, at, foreign, paired, free)
    if job.spots[graph.key(at)] then return true end
    local spot, other = graph.place(job.graph, at, paired, function(s) return not job.taken[tile(s)] and free(s, foreign) end)
    if not spot then return false end
    take(job, at, spot)
    if other then take(job, graph.turned(at), other) end
    return true
end

--- @param job CrossingsJob
--- @param state integer  # leading to the joint
--- @param kind "entry"|"exit"
--- @param track integer
--- @param paired boolean
--- @param chain boolean|nil
local function choose(job, state, kind, track, paired, chain)
    local at = graph.joint(job.graph, state)
    local key = graph.key(at)
    local i = job.by_joint[key]
    if not i then
        i = #job.chosen + 1
        job.chosen[i] = { at = { x = at.x, y = at.y, direction = at.direction, up = at.up }, state = state, paired = paired, track = track }
        job.by_joint[key] = i
        if not job.spots[key] then take(job, at, (graph.signal(job.graph, at)) --[[@as GraphSignal]]) end
    end
    local chosen = job.chosen[i]
    chosen[kind] = true
    chosen.chain = chosen.chain or chain or kind == "entry" or paired
end

--- Look from a crossing piece for the nearest joints to signal: where trains come to it
--- (entry) or leave it (exit), past other crossings and switches in between. A piece at
--- a time: call it while there are any left.
--- @param job CrossingsJob
--- @param one CrossingLook
--- @param free fun(spot: GraphSignal, foreign: boolean): boolean
local function look(job, one, free)
    local g, seen, stack = job.graph, one.seen, one.stack
    local from, kind, track = one.from, one.kind, one.track
    local step = kind == "entry" and graph.before or graph.after
    local function give_up() mark(job, g.pieces[(graph.parts(from))].x, g.pieces[(graph.parts(from))].y) end
    local state, depth, far = table.unpack(stack[#stack])
    local others = step(g, state)
    for _, other in ipairs(others) do if not known(job, other) then return end end
    table.remove(stack)
    far = far + g.pieces[(graph.parts(state))].length
    -- (the track ends: a train standing there has no signal before the crossing)
    if kind == "entry" and not others[1] and far >= job.tracks[track].train then give_up() end
    for _, other in ipairs(used(job, others)) do
        if not seen[other] then
            seen[other] = true
            -- (the state leading to the joint between the two)
            local lead = kind == "entry" and other or state
            local at = graph.joint(g, lead)
            local id = graph.parts(other)
            local signal = graph.signal(g, at)
            local paired = both_ways(job, other)
            if job.at[id] then
                -- That piece's crossing has its own entries and exits. A signal right between
                -- two such pieces would stop a train on them: it goes, or (wired, or its
                -- twin is) becomes a chain signal.
                if signal and job.at[(graph.parts(state))] and not job.by_joint[graph.key(at)] then
                    local twin = graph.signal(g, graph.turned(at))
                    if signal.wired or paired and twin and twin.wired then
                        choose(job, lead, kind, track, paired, true)
                    elseif not job.removed[graph.key(signal)] then
                        job.removed[graph.key(signal)] = true
                        table.insert(job.inside, { spot = signal, state = lead })
                    end
                end
            elseif graph.crossings(g, id)[1] then
                if signal then -- (another crossing's or a switch's own: it stays)
                    choose(job, lead, kind, track, paired, true)
                elseif depth >= lib.REACH then
                    give_up()
                else
                    stack[#stack + 1] = { other, depth + 1, far }
                end
            elseif place(job, at, is_foreign(job, lead), paired, free) then
                choose(job, lead, kind, track, paired)
                -- (never half a pair: that would make the track one-way)
                if paired and job.spots[graph.key(graph.turned(at))] then
                    choose(job, graph.back(kind == "entry" and state or other), kind == "entry" and "exit" or "entry", track, true)
                end
            elseif depth >= lib.REACH then
                give_up()
            else
                stack[#stack + 1] = { other, depth + 1, far }
            end
        end
    end
end

--- Whether a stretch goes on without a crossing, switch or end up to its next signal
--- that stays. True at the end of the track too, or when it goes on for long.
--- @param job CrossingsJob
--- @param state integer
--- @param step fun(g: RailGraph, state: integer): integer[]
--- @return boolean
local function clear_run(job, state, step)
    local g, far = job.graph, 0
    while far < lib.DIRECTION_REACH do
        if step == graph.after then
            -- (the joint this state leads to)
            local at = graph.joint(g, state)
            local signal = graph.signal(g, at)
            if job.by_joint[graph.key(at)] or signal and not job.removed[graph.key(signal)] then return true end
        end
        local others = step(g, state)
        if not others[1] then return true end
        if others[2] then return false end
        state = others[1]
        if step == graph.before then
            local at = graph.joint(g, state)
            local signal = graph.signal(g, at)
            if job.by_joint[graph.key(at)] or signal and not job.removed[graph.key(signal)] then return true end
        end
        local id = graph.parts(state)
        if graph.crossings(g, id)[1] then return false end
        far = far + g.pieces[id].length
    end
    return true
end

--- Remove the signals a chosen one makes needless: up to NEAR tiles before an entry, up
--- to a train's length after an exit. Only along plain track: ones guarding another
--- crossing or a switch stay, and so do wired ones.
--- @param job CrossingsJob
--- @param chosen ChosenJoint
--- @param step fun(g: RailGraph, state: integer): integer[]
--- @param reach number
local function clear(job, chosen, step, reach)
    local g, far = job.graph, 0
    -- (what stands in for them: both of a pair, or trains would only go one way)
    local state, instead = chosen.state, { job.spots[graph.key(chosen.at)] }
    if chosen.paired then instead[2] = job.spots[graph.key(graph.turned(chosen.at))] end
    if step == graph.after then
        local others = graph.after(g, state)
        if #others ~= 1 then return end
        state = others[1]
    end
    while true do
        local id = graph.parts(state)
        if graph.crossings(g, id)[1] then return end
        far = far + g.pieces[id].length
        if far >= reach then return end
        local others = step(g, state)
        if #others ~= 1 then return end
        -- (the joint at the far end of this piece)
        local lead = step == graph.after and state or others[1]
        local at = graph.joint(g, lead)
        if job.by_joint[graph.key(at)] then return end
        local signal, twin = graph.signal(g, at), graph.signal(g, graph.turned(at))
        if signal and not job.removed[graph.key(signal)] then
            if signal.wired or twin and twin.wired then return end
            if graph.crossings(g, (graph.parts(others[1])))[1] or not clear_run(job, others[1], step) then return end
            for _, s in ipairs({ signal, twin }) do
                job.removed[graph.key(s)] = true
                table.insert(job.removals, { spot = s, instead = instead })
            end
        end
        state = others[1]
    end
end

--- Whether the next signal that a train meets after a chosen joint is nearer than a train
--- is long (or the next crossing, when it has no signal of its own).
--- @param job CrossingsJob
--- @param chosen ChosenJoint
--- @return boolean
local function short_exit(job, chosen)
    local g, train = job.graph, job.tracks[chosen.track].train
    local seen, stack = {}, {}
    for _, state in ipairs(used(job, graph.after(g, chosen.state))) do stack[#stack + 1] = { state, 0 } end
    while stack[1] do
        local state, far = table.unpack(table.remove(stack))
        local id = graph.parts(state)
        if job.at[id] then return true end
        far = far + g.pieces[id].length
        if far < train and not seen[state] then
            seen[state] = true
            local at = graph.joint(g, state)
            local i, signal = job.by_joint[graph.key(at)], graph.signal(g, at)
            if i and not job.chosen[i].dropped or signal and not job.removed[graph.key(signal)] then return true end
            for _, other in ipairs(used(job, graph.after(g, state))) do stack[#stack + 1] = { other, far } end
        end
    end
    return false
end

--- Where a train is too long to stop between two crossings, one signal does for both: the
--- first. The second's entry goes, unless trains come to it another way too.
--- @param job CrossingsJob
--- @param chosen ChosenJoint
local function drop_next(job, chosen)
    local g, state, far = job.graph, chosen.state, 0
    while true do
        local others = graph.after(g, state)
        if #others ~= 1 or #graph.before(g, others[1]) ~= 1 then return end
        state = others[1]
        local id = graph.parts(state)
        if graph.crossings(g, id)[1] then return end -- (it has its own signals)
        far = far + g.pieces[id].length
        if far >= job.tracks[chosen.track].train then return end
        local at = graph.joint(g, state)
        local i, signal = job.by_joint[graph.key(at)], graph.signal(g, at)
        local next_one = i and job.chosen[i]
        local twin = graph.signal(g, graph.turned(at))
        if not next_one and signal and (signal.wired or twin and twin.wired) then return end -- (they stay)
        if next_one then
            if next_one.entry and not next_one.exit and not next_one.paired and not graph.signal(g, at) then
                next_one.dropped = true
                chosen.chain = true
            end
            return
        end
    end
end

local STAGES = {}

--- The planned pieces that cross other track, and what they cross.
function STAGES.find(job, i)
    local g = job.graph
    local piece = g.pieces[i]
    if not piece then return "choose" end
    if not piece.track then return end
    for _, other in ipairs(graph.crossings(g, i)) do
        local track = job.tracks[piece.track].on and piece.track or g.pieces[other].track
        if track and job.tracks[track].on then
            for _, id in ipairs({ i, other }) do
                if not job.at[id] then
                    job.at[id] = g.pieces[id].track and job.tracks[g.pieces[id].track].on and g.pieces[id].track or track
                    job.list[#job.list + 1] = id
                end
            end
        end
    end
    if job.tracks[piece.track].on then
        for _, signal in ipairs(graph.under(g, i)) do
            -- (both of a pair, or trains would only go one way)
            local pair = { signal, graph.twin(g, signal) }
            if not signal.in_way and not signal.wired and not (pair[2] and pair[2].wired) then
                for _, s in ipairs(pair) do
                    s.in_way = true
                    job.removed[graph.key(s)] = true
                    table.insert(job.removals, { spot = s, instead = {}, first = true })
                end
            end
        end
    end
    if job.tracks[piece.track].on and not piece.up then
        if graph.legacy_near(g, piece.x, piece.y, LEGACY_NEAR) then mark(job, piece.x, piece.y) end
    end
end

function STAGES.choose(job, i, free)
    local id = job.list[i]
    if not id then return "drop" end
    if not job.looks then
        if not known(job, graph.state(id, 1)) then return "again" end
        job.looks = {}
        for side = 1, 2 do
            local state = graph.state(id, side)
            for _, kind in ipairs(runs(job, state) and { "entry", "exit" } or {}) do
                table.insert(job.looks, { from = state, kind = kind, track = job.at[id], seen = { [state] = true }, stack = { { state, 0, 0 } } })
            end
        end
    end
    local one = job.looks[1]
    if not one then
        job.looks = nil
        return nil
    end
    look(job, one, free)
    if not one.stack[1] then table.remove(job.looks, 1) end
    return "again"
end

function STAGES.drop(job, i)
    local chosen = job.chosen[i]
    if not chosen then return "clear" end
    if chosen.exit and not chosen.paired then drop_next(job, chosen) end
end

function STAGES.clear(job, i)
    local chosen = job.chosen[i]
    if not chosen then return "inside" end
    if not chosen.dropped then
        if chosen.entry then clear(job, chosen, graph.before, lib.NEAR) end
        if chosen.exit then clear(job, chosen, graph.after, job.tracks[chosen.track].train) end
    end
end

--- A signal inside a crossing goes when the ones before that crossing stand.
function STAGES.inside(job, i)
    local found = job.inside[i]
    if not found then return "finish" end
    local g, seen, stack, instead = job.graph, { [found.state] = true }, { { found.state, 0 } }, {}
    -- (one of a pair: the ones for the other way too, so both go or stay)
    local twin = graph.signal(g, graph.turned(graph.joint(g, found.state)))
    for _, other in ipairs(twin and job.removed[graph.key(twin)] and graph.after(g, found.state) or {}) do
        seen[graph.back(other)] = true
        stack[#stack + 1] = { graph.back(other), 0 }
    end
    while stack[1] do
        local state, depth = table.unpack(table.remove(stack))
        for _, other in ipairs(depth < lib.REACH and used(job, graph.before(g, state)) or {}) do
            local at = graph.joint(g, other)
            if job.by_joint[graph.key(at)] then
                instead[#instead + 1] = job.spots[graph.key(at)]
            elseif not seen[other] then
                seen[other] = true
                stack[#stack + 1] = { other, depth + 1 }
            end
        end
    end
    for _, other in ipairs(job.inside) do if other.spot == twin then other.instead = instead end end
    table.insert(job.removals, { spot = found.spot, instead = found.instead or instead })
end

function STAGES.finish(job, i)
    local chosen = job.chosen[i]
    if not chosen then return "done" end
    if not chosen.dropped then
        local there = graph.signal(job.graph, chosen.at)
        table.insert(job.signals, {
            spot = job.spots[graph.key(chosen.at)], twin = chosen.paired and job.spots[graph.key(graph.turned(chosen.at))] or nil, layer = job.tracks[chosen.track].layer, foreign = is_foreign(job, chosen.state),
            -- (a chain signal that's there already stays one)
            chain = chosen.chain or (there ~= nil and there.chain) or short_exit(job, chosen),
        })
    end
end

--- Whether a joint of a planned track got a signal, for either way.
--- @param job CrossingsJob
--- @param at TrackEnd
--- @param up boolean|nil
--- @return boolean
function lib.has_signal(job, at, up)
    for _, direction in ipairs({ at.direction, (at.direction + 8) % 16 }) do
        local i = job.by_joint[graph.key({ x = at.x, y = at.y, direction = direction, up = up or nil })]
        if i and not job.chosen[i].dropped then return true end
    end
    return false
end

--- Do up to about `budget` units of work.
--- @param job CrossingsJob
--- @param budget number
--- @param free fun(spot: GraphSignal, foreign: boolean): boolean  # besides track, is there room for a signal here
--- @return boolean done, number used
function lib.step(job, budget, free)
    local spent = 0
    while job.stage ~= "done" and spent < budget do
        local before = job.graph.work
        local next_stage = STAGES[job.stage](job, job.cursor, free)
        spent = spent + 1 + job.graph.work - before
        if next_stage == "again" then
            -- (more to do for the same one)
        elseif next_stage then job.stage, job.cursor = next_stage, 1 else job.cursor = job.cursor + 1 end
    end
    return job.stage == "done", spent
end

return lib
