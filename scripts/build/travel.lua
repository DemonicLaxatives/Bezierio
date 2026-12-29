--- Which ways trains go through track: a planned one's direction, and for the track that's
--- there what its signals say. Works on a RailGraph (rail_graph.lua), on plain data.
local graph = require("scripts.build.rail_graph")

local lib = {}

--- How far (tiles) existing track is followed for signals telling which way it runs.
lib.REACH = 1000
--- Pieces of plain track it's settled for at once.
local PLAIN = 60
--- Map chunks read at once for that, and work units: the rest in another step.
local READS, WORK = 2, 500

--- @class Travel
--- @field graph RailGraph
--- @field tracks {travel: integer}[]   # the planned ones: 1 forwards, -1 backwards, 0 both
--- @field runs table<integer, boolean> # state -> whether trains go that way
--- @field pause {reads: number, work: number}|nil  # chunks read and work done at which working out `runs` stops for now (see `known`)
--- @field walks table<string, {open: boolean|nil, seen: table<integer, true>, stack: [integer, number][]}>  # ... and how far that is

--- @param g RailGraph
--- @param tracks {travel: integer}[]
--- @return Travel
function lib.new(g, tracks) return { graph = g, tracks = tracks, runs = {}, walks = {} } end

--- Whether trains leave a planned piece by a side.
--- @param t Travel
--- @param piece GraphPiece
--- @param side integer
--- @return boolean
local function track_runs(t, piece, side)
    local travel = t.tracks[piece.track].travel
    return travel == 0 or (travel == 1) == (side == piece.forward)
end

--- Whether `known` has done enough for now.
--- @param t Travel
--- @return boolean
local function enough(t)
    local g, pause = t.graph, t.pause
    return pause ~= nil and (g.work >= pause.work or g.world ~= nil and #g.world.chunks >= pause.reads)
end

--- Whether nothing tells trains not to go on from a state (step: graph.after) or not to
--- come to it (graph.before), up to the next signal: one for the other way only, or
--- planned track that goes the other way.
--- @param t Travel
--- @param from integer
--- @param step fun(g: RailGraph, state: integer): integer[]
--- @return boolean
local function open_way(t, from, step)
    local g, key = t.graph, (step == graph.after and "after " or "before ") .. from
    local walk = t.walks[key] or { seen = { [from] = true }, stack = { { from, 0 } } }
    t.walks[key] = walk
    local seen, stack = walk.seen, walk.stack
    while walk.open == nil and stack[1] and not enough(t) do
        local state, far = table.unpack(table.remove(stack))
        local others = step(g, state)
        -- (the joint between: where the earlier of the two leads)
        local joint = step == graph.after and graph.joint(g, state) or graph.turned(graph.joint(g, graph.back(state)))
        if graph.signal(g, joint, true) or far > lib.REACH or not others[1] then walk.open = true end
        if not graph.signal(g, graph.turned(joint), true) then
            for _, other in ipairs(others) do
                local id, side = graph.parts(other)
                local piece = g.pieces[id]
                if piece.track then
                    if track_runs(t, piece, side) then walk.open = true end
                elseif not seen[other] then
                    seen[other] = true
                    stack[#stack + 1] = { other, far + piece.length }
                end
            end
        end
    end
    return walk.open == true
end

--- Whether trains go through a piece this way: planned track's direction, else what the
--- signals along it say. Without any (or with contradicting ones), both ways.
--- @param t Travel
--- @param state integer
--- @return boolean|nil  # nil: stopped for now, only in `known`
function lib.runs(t, state)
    if t.runs[state] == nil then
        local id, side = graph.parts(state)
        local piece, back = t.graph.pieces[id], graph.back(state)
        if piece.track then
            t.runs[state], t.runs[back] = track_runs(t, piece, side), track_runs(t, piece, 3 - side)
        else
            local a = open_way(t, state, graph.after) and open_way(t, state, graph.before)
            local b = open_way(t, back, graph.after) and open_way(t, back, graph.before)
            if enough(t) then return nil end
            t.walks = {}
            t.runs[state], t.runs[back] = a or not b, b or not a
            -- (the same along plain track, without following it again from every piece)
            for _, from in ipairs({ state, back }) do
                local g, way, other_way = t.graph, t.runs[from], t.runs[graph.back(from)]
                for _ = 1, PLAIN do
                    local at, next_ones = graph.joint(g, from), graph.after(g, from)
                    if #next_ones ~= 1 or #graph.before(g, next_ones[1]) ~= 1 or graph.signal(g, at, true)
                        or graph.signal(g, graph.turned(at), true) then break end
                    from = next_ones[1]
                    if t.runs[from] ~= nil or t.graph.pieces[(graph.parts(from))].track then break end
                    t.runs[from], t.runs[graph.back(from)] = way, other_way
                end
            end
        end
    end
    return t.runs[state]
end

--- Whether it's worked out which ways trains go through a piece (`runs`). If not, ask
--- again in another step: it goes on from there.
--- @param t Travel
--- @param state integer
--- @return boolean
function lib.known(t, state)
    local g = t.graph
    t.pause = { reads = (g.world and #g.world.chunks or 0) + READS, work = g.work + WORK }
    local way = lib.runs(t, state)
    t.pause = nil
    return way ~= nil
end

--- @param t Travel
--- @param state integer
--- @return boolean
function lib.both_ways(t, state) return lib.runs(t, state) == true and lib.runs(t, graph.back(state)) == true end

--- Those of some states that trains use.
--- @param t Travel
--- @param states integer[]
--- @return integer[]
function lib.used(t, states)
    local out = {}
    for _, state in ipairs(states) do if lib.runs(t, state) then out[#out + 1] = state end end
    return out
end

return lib
