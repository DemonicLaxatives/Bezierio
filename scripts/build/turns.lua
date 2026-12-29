--- The search for the track of one turn: from a rail end of one track to one of another,
--- as compact as the game's rail pieces allow. A resumable job of plain data.
---
--- A* over rail ends: the cheapest first, counting the least there can still be to go.
--- What a way costs is its track, how far from the meeting it leaves and joins, and a bit
--- for each change between left and right.
local rails = require("scripts.build.rails")
local graph = require("scripts.build.rail_graph")
local heaps = require("scripts.build.heap")

local lib = {}

--- The most a turn may turn (steps of 22.5 degrees): 135 degrees.
lib.MAX_STEPS = 6
--- What changing between turning left and right costs (tiles).
lib.SWITCH = 4
--- Turns from this many steps on only bend one way: a tenth of the ends to try, and the
--- same track in the end.
lib.ONE_WAY = 3
--- Ways that cost more than this (tiles) aren't gone on with.
lib.MAX_COST = 160
--- Rail ends tried before giving up. (90 degrees: about 300, 135: about 2,200.)
lib.LIMIT = 4000
--- Work units for each.
lib.COST = 2

--- The least track one step takes (tiles): the shortest curved piece.
local STEP = 5

--- @class LegEnd: GraphEnd  # a rail end of a leg, facing the way trains go
--- @field far number  # tiles of track from the meeting

--- @class TurnEnd: GraphEnd, HeapNode  # a rail end the search got to
--- @field net integer      # steps turned so far, right less left
--- @field way integer      # the last turn: 1 right, -1 left, 0 none yet
--- @field spent number
--- @field cost number      # ... and the least still to go
--- @field from TurnEnd|nil
--- @field ext table|nil    # the piece from there
--- @field start LegEnd|nil # where the search began
--- @field stop LegEnd|nil  # finished: where it joined

--- @class TurnSearch
--- @field from LegEnd[]
--- @field to LegEnd[]
--- @field at Vector         # the meeting
--- @field want integer      # steps to turn
--- @field nearest number    # from the meeting to `to`
--- @field goals table<integer, LegEnd>
--- @field headings integer[]  # the ways `to` faces
--- @field heap TurnEnd[]
--- @field seen table<integer, table<integer, true>>  # by how it's turned so far, then the rail end
--- @field banned table<string, true>  # pieces not to use
--- @field fit table<string, boolean>|nil  # careful: whether pieces fit, for those asked about
--- @field tried integer
--- @field done boolean
--- @field found {pieces: RailPiece[], from: LegEnd, to: LegEnd}|nil

--- @param from integer
--- @param to integer
--- @return integer  # steps from one direction to another, right is positive
function lib.steps(from, to) return (to - from + 8) % 16 - 8 end
local steps = lib.steps

local function distance(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

--- The least a way can still cost from a rail end.
--- @param s TurnSearch
--- @param node TurnEnd
--- @return number
local function to_go(s, node)
    local least = math.huge
    for _, heading in ipairs(s.headings) do least = math.min(least, math.abs(steps(node.direction, heading))) end
    return math.max(0, distance(node, s.at) - s.nearest - 2, least * STEP)
end

--- @param s TurnSearch
local function start(s)
    s.heap, s.seen, s.tried, s.done, s.found = {}, {}, 0, false, nil
    for _, e in ipairs(s.from) do
        local node = { x = e.x, y = e.y, direction = e.direction, up = e.up, net = 0, way = 0, spent = e.far, start = e }
        node.cost = node.spent + to_go(s, node)
        heaps.push(s.heap, node)
    end
end

--- @param from LegEnd[]  # where the turn may leave, nearest to the meeting first
--- @param to LegEnd[]    # where it may join, likewise
--- @param at Vector      # the meeting
--- @return TurnSearch|nil  # nil: too sharp, or nothing to go from or to
function lib.new(from, to, at)
    if not (from[1] and to[1]) then return nil end
    local want = steps(from[1].direction, to[1].direction)
    if math.abs(want) > lib.MAX_STEPS then return nil end
    local s = { from = from, to = to, at = { x = at.x, y = at.y }, want = want, nearest = math.huge, goals = {}, headings = {}, banned = {} }
    local faced = {}
    for _, e in ipairs(to) do
        s.goals[graph.key(e)] = e
        s.nearest = math.min(s.nearest, distance(e, at))
        if not faced[e.direction] then table.insert(s.headings, e.direction) end
        faced[e.direction] = true
    end
    start(s)
    return s
end

--- A piece by its two ends, whichever way it's gone through.
local function piece_key(from, goal)
    local a = string.format("%g,%g/%d", from.x, from.y, from.direction)
    local b = string.format("%g,%g/%d", goal.x, goal.y, (goal.direction + 8) % 16)
    return a < b and a .. " " .. b or b .. " " .. a
end

--- Start over, without a piece.
--- @param s TurnSearch
--- @param piece RailPiece
function lib.ban(s, piece)
    s.banned[piece_key(piece.from, piece.goal)] = true
    start(s)
end

--- Start over, asking about every piece on the way whether it fits. That's more work: only
--- for when something is in the way of the first turn found.
--- @param s TurnSearch
function lib.be_careful(s)
    s.fit = {}
    start(s)
end

--- The piece that leads to a rail end.
--- @param node TurnEnd
--- @return RailPiece
local function piece_to(node)
    local from, ext = node.from --[[@as TurnEnd]], node.ext --[[@as table]]
    return {
        name = node.up and "elevated-" .. ext.name or ext.name, ground_name = ext.name, x = from.x + ext.x, y = from.y + ext.y, direction = ext.direction, up = node.up == true,
        from = { x = from.x, y = from.y, direction = from.direction }, goal = { x = node.x, y = node.y, direction = node.direction },
    }
end

--- @param s TurnSearch
--- @param last TurnEnd  # the finished one
local function trace(s, last)
    local pieces = {}
    local node = last.from --[[@as TurnEnd]]
    while node.from do
        table.insert(pieces, 1, piece_to(node))
        node = node.from --[[@as TurnEnd]]
    end
    s.found = { pieces = pieces, from = node.start, to = last.stop }
end

--- Do up to about `budget` units of work.
--- @param s TurnSearch
--- @param budget number
--- @param fits (fun(piece: RailPiece): boolean, number)|nil  # for a careful search: whether a piece fits, and the work of asking
--- @return boolean done, number used
function lib.step(s, budget, fits)
    local used = 0
    while not s.done and used < budget do
        used = used + lib.COST
        local node = s.tried < lib.LIMIT and heaps.pop(s.heap) or nil
        if not node then
            s.done = true
        elseif node.stop then
            trace(s, node)
            s.done = true
        else
            -- (a key of all of it would need more bits than a number has)
            local bends, key = node.net * 3 + node.way, graph.key(node)
            local seen = s.seen[bends] or {}
            s.seen[bends] = seen
            local fit = true --- @type boolean|nil
            if s.fit and node.from and not seen[key] then
                local piece = piece_key(node.from --[[@as TurnEnd]], node)
                fit = s.fit[piece]
                if fit == nil then
                    local work
                    fit, work = fits(piece_to(node))
                    s.fit[piece], used = fit, used + work
                end
            end
            if fit and not seen[key] then
                seen[key] = true
                s.tried = s.tried + 1
                local goal = node.from and s.goals[graph.key(node)]
                if goal then
                    heaps.push(s.heap, { from = node, stop = goal, cost = node.spent + goal.far })
                end
                for _, ext in ipairs(rails.extensions(node.direction)) do
                    local step = steps(node.direction, ext.goal.direction)
                    local net = node.net + step
                    local spent = node.spent + math.sqrt(ext.goal.x ^ 2 + ext.goal.y ^ 2) + (step * node.way < 0 and lib.SWITCH or 0)
                    local on = { x = node.x + ext.goal.x, y = node.y + ext.goal.y, direction = ext.goal.direction, up = node.up, net = net,
                        way = step ~= 0 and step or node.way, spent = spent, from = node, ext = ext }
                    if math.abs(net) <= lib.MAX_STEPS and spent <= lib.MAX_COST
                        and not (math.abs(s.want) >= lib.ONE_WAY and step * s.want < 0)
                        and not (next(s.banned) and s.banned[piece_key(node, on)]) then
                        on.cost = spent + to_go(s, on)
                        heaps.push(s.heap, on)
                    end
                end
            end
        end
    end
    return s.done, used
end

return lib
