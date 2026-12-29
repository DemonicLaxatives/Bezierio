--- Finding where a ramp fits between tracks on different levels, with a curve to it from
--- each track that trains come from (a source) and one from it to each that they go to (a
--- sink). A resumable job of plain data.
---
--- Ramps only stand along the map's axes, and a curve is one of a list of shapes: so every
--- shape from every rail end of a source leads to a place where the ramp could start, and
--- likewise, backwards, from a sink. The ramp goes where the most of them meet, the least
--- track first.
---
--- The shapes are worked out from the rail data, once: they're the same for everyone, and
--- never count as work. (Else a player who joins later would take other steps than the
--- rest, and the game would desync.)
local data = require("scripts.build.rail_data")
local rails = require("scripts.build.rails")
local heaps = require("scripts.build.heap")

local lib = {}

--- The longest curve to or from a ramp (tiles, and SWITCH for a change of side): for one
--- turn, and for several that share it, where some trains have to turn right round.
lib.EACH = 35
lib.SHARED = 66
--- The most steps (of 22.5 degrees) such a curve turns.
lib.MAX_NET = 9
--- What changing between turning left and right costs (tiles). At most once a curve.
lib.SWITCH = 4
--- Places asked about before settling for the best so far.
lib.ASK = 400
--- Work units for each shape from each rail end.
lib.MATCH_COST = 0.04

--- A ramp's length (tiles).
local RAMP = 16

--- @class Shape  # a curve from a rail end at (0, 0) to one facing along an axis
--- @field x integer
--- @field y integer
--- @field d integer     # the way it faces there
--- @field net integer   # steps turned, right less left
--- @field cost number
--- @field moves string  # its pieces: l and r a step left and right, s straight on

--- @class RampGroup  # tracks to join with one ramp
--- @field down boolean      # trains go down it
--- @field long number       # the longest curve
--- @field want integer|nil  # steps to turn from the first rail end of the source to the first of the sink (nil: any)
--- @field sources LegEnd[][]
--- @field sinks LegEnd[][]

--- @class RampCurve
--- @field source integer|nil  # which source it comes from
--- @field sink integer|nil    # ... or sink it goes to
--- @field pieces RailPiece[]  # the way trains go
--- @field leg LegEnd          # where it leaves the source, or joins the sink
--- @field supports TrackEnd[]|nil  # what carries it, if it's elevated (connections.lua)

--- @class RampFound
--- @field ramp RailPiece
--- @field curves RampCurve[]  # the ones that fit
--- @field cost number

--- @class RampPlace: HeapNode  # cheapest first, those with more turns before all others
--- @field key integer
--- @field turns integer

--- @class RampSearch
--- @field group RampGroup
--- @field lane integer      # matching: a source, or a sink after those
--- @field cursor integer    # ... its rail end; then in `keys`
--- @field costs table<integer, number>[]   # by lane: a place -> the cheapest curve there
--- @field picks table<integer, integer>[]  # ... rail end * PICK + shape
--- @field from table<integer, integer>     # a place -> how many sources lead there
--- @field to table<integer, integer>       # ... and sinks
--- @field total table<integer, number>     # ... what they cost in all
--- @field keys integer[]                   # the places sources lead to
--- @field heap RampPlace[]
--- @field asked integer
--- @field found RampFound|nil
--- @field found_turns integer
--- @field done boolean

--- (more than there are shapes from a rail end)
local PICK = 65536
--- (more than twice the steps there can be to turn, on a track that bends too)
local NETS = 64

local function steps(from, to) return (to - from + 8) % 16 - 8 end

--- The shapes from a rail end facing 0 to 3.
--- @param d integer
--- @return Shape[]
local function work_out(d)
    local heap, seen, best, out = {}, {}, {}, {}
    heaps.push(heap, { x = 0, y = 0, d = d, net = 0, way = 0, switches = 0, cost = 0, moves = "" })
    while true do
        local node = heaps.pop(heap)
        if not node then return out end
        local place = (((node.x * 2 + 1024) * 4096 + node.y * 2 + 1024) * 16 + node.d) * 32 + node.net + 16
        local key = (place * 4 + node.way + 1) * 2 + node.switches
        if not seen[key] then
            seen[key] = true
            if node.d % 4 == 0 and node.moves ~= "" and not best[place] then
                best[place] = true
                out[#out + 1] = { x = node.x, y = node.y, d = node.d, net = node.net, cost = node.cost, moves = node.moves }
            end
            for _, ext in ipairs(rails.extensions(node.d)) do
                local step = steps(node.d, ext.goal.direction)
                local switch = step * node.way < 0 and 1 or 0
                local cost = node.cost + math.sqrt(ext.goal.x ^ 2 + ext.goal.y ^ 2) + switch * lib.SWITCH
                -- (straight on at first: the same curve from the track's next rail end)
                if node.switches + switch <= 1 and cost <= lib.SHARED and math.abs(node.net + step) <= lib.MAX_NET and not (node.moves == "" and step == 0) then
                    heaps.push(heap, {
                        x = node.x + ext.goal.x, y = node.y + ext.goal.y, d = ext.goal.direction, net = node.net + step, way = step ~= 0 and step or node.way,
                        switches = node.switches + switch, cost = cost, moves = node.moves .. (step > 0 and "r" or step < 0 and "l" or "s"),
                    })
                end
            end
        end
    end
end

--- @type table<integer, Shape[]>
local shapes = {}
--- The curves from a rail end facing `d` to one along an axis, the cheapest first: one for
--- each place, way it faces and `net`, up to SHARED long.
--- @param d integer
--- @return Shape[]
function lib.shapes(d)
    if not shapes[d] then
        if d < 4 then
            shapes[d] = work_out(d)
        else
            -- (a quarter turn on from those)
            local out = {}
            for i, s in ipairs(lib.shapes(d - 4)) do out[i] = { x = -s.y, y = s.x, d = (s.d + 4) % 16, net = s.net, cost = s.cost, moves = s.moves } end
            shapes[d] = out
        end
    end
    return shapes[d]
end

--- @param group RampGroup
--- @return RampSearch
function lib.new(group)
    return { group = group, lane = 1, cursor = 1, costs = {}, picks = {}, from = {}, to = {}, total = {}, keys = {}, heap = {}, asked = 0, found_turns = 0, done = false }
end

--- Where the shapes from one rail end lead.
--- @param s RampSearch
--- @param e LegEnd
--- @param first_end LegEnd  # the leg's
--- @param source boolean
--- @return number used
local function match(s, e, first_end, source)
    local costs, picks, total, want = s.costs[s.lane], s.picks[s.lane], s.total, s.group.want
    local at, first = source and s.from or s.to, s.cursor * PICK
    local list = lib.shapes(source and e.direction or (e.direction + 8) % 16)
    -- (what the track itself turns up to there doesn't count)
    local bend = steps(first_end.direction, e.direction)
    for i, shape in ipairs(list) do
        if shape.cost > s.group.long then return i * lib.MATCH_COST end
        -- (where the ramp starts, and the way trains go on it)
        local x, y, d, net = e.x + shape.x, e.y + shape.y, shape.d, shape.net + bend
        if not source then
            d = (d + 8) % 16
            x = x + (d == 12 and RAMP or d == 4 and -RAMP or 0)
            y = y + (d == 0 and RAMP or d == 8 and -RAMP or 0)
            if want then net = want + net end
        end
        local key = ((x + 1048576) * 2097152 + y + 1048576) * 4 + d / 4
        if want then key = key * NETS + net + NETS / 2 end
        if source or s.from[key] then
            local cost, known = e.far + shape.cost, costs[key]
            if not known or cost < known then
                if not known then
                    if source and not at[key] then s.keys[#s.keys + 1] = key end
                    at[key] = (at[key] or 0) + 1
                end
                total[key] = (total[key] or 0) + cost - (known or 0)
                costs[key], picks[key] = cost, first + i
            end
        end
    end
    return #list * lib.MATCH_COST
end

--- The pieces of a shape from a rail end.
--- @param e LegEnd
--- @param shape Shape
--- @param up boolean
--- @param backwards boolean  # trains go the other way
--- @return RailPiece[]
local function trace(e, shape, up, backwards)
    local out = {}
    local at = { x = e.x, y = e.y, direction = backwards and (e.direction + 8) % 16 or e.direction }
    for move in shape.moves:gmatch(".") do
        local want = (at.direction + (move == "r" and 1 or move == "l" and -1 or 0)) % 16
        for _, ext in ipairs(rails.extensions(at.direction)) do
            if ext.goal.direction == want then
                local goal = { x = at.x + ext.goal.x, y = at.y + ext.goal.y, direction = want }
                local piece = { name = up and "elevated-" .. ext.name or ext.name, ground_name = ext.name, x = at.x + ext.x, y = at.y + ext.y, direction = ext.direction, up = up }
                if backwards then
                    piece.from = { x = goal.x, y = goal.y, direction = (want + 8) % 16 }
                    piece.goal = { x = at.x, y = at.y, direction = (at.direction + 8) % 16 }
                    table.insert(out, 1, piece)
                else
                    piece.from, piece.goal = at, goal
                    out[#out + 1] = piece
                end
                at = goal
                break
            end
        end
    end
    return out
end

--- A place's ramp and the curves to and from it.
--- @param s RampSearch
--- @param key integer
--- @return RailPiece ramp, RampCurve[] curves
local function lay(s, key)
    local group, place = s.group, s.group.want and math.floor(key / NETS) or key
    local d = place % 4 * 4
    place = math.floor(place / 4)
    local x, y = math.floor(place / 2097152) - 1048576, place % 2097152 - 1048576
    local kind = data.ramps[group.down and "down" or "up"][d]
    local ramp = {
        name = "rail-ramp", ground_name = "rail-ramp", x = x + kind.x, y = y + kind.y, direction = kind.direction,
        from = { x = x, y = y, direction = d }, goal = { x = x + kind.goal.x, y = y + kind.goal.y, direction = d },
    }
    local curves, n = {}, #group.sources
    for lane, picks in ipairs(s.picks) do
        if picks[key] then
            local source = lane <= n
            local leg = (source and group.sources[lane] or group.sinks[lane - n])[math.floor(picks[key] / PICK)]
            local shape = lib.shapes(source and leg.direction or (leg.direction + 8) % 16)[picks[key] % PICK]
            curves[#curves + 1] = { source = source and lane or nil, sink = not source and lane - n or nil, leg = leg, pieces = trace(leg, shape, source == group.down, not source) }
        end
    end
    return ramp, curves
end

--- Ask about the best place left.
--- @param s RampSearch
--- @param ask fun(ramp: RailPiece, curves: RampCurve[]): boolean[]|nil, number
--- @return number used
local function try(s, ask)
    local place = heaps.pop(s.heap)
    if not place or s.asked >= lib.ASK or place.turns < s.found_turns then
        s.done = true
        return 1
    end
    s.asked = s.asked + 1
    local ramp, curves = lay(s, place.key)
    local fit, used = ask(ramp, curves)
    local n, n_from, n_to, cost = 0, 0, 0, RAMP
    local kept = {}
    for i, curve in ipairs(curves) do
        n = n + #curve.pieces
        if fit and fit[i] then
            kept[#kept + 1] = curve
            cost = cost + s.costs[curve.source or #s.group.sources + curve.sink][place.key]
            if curve.source then n_from = n_from + 1 else n_to = n_to + 1 end
        end
    end
    local turns = n_from * n_to
    if turns > s.found_turns or turns > 0 and turns == s.found_turns and cost < s.found.cost then
        s.found, s.found_turns = { ramp = ramp, curves = kept, cost = cost }, turns
    end
    if #kept == #curves then s.done = true end
    return used + 1 + n / 2
end

--- Do up to about `budget` units of work.
--- @param s RampSearch
--- @param budget number
--- @param ask fun(ramp: RailPiece, curves: RampCurve[]): boolean[]|nil, number  # which curves fit (nil: the ramp doesn't), and the work of finding out
--- @return boolean done, number used
function lib.step(s, budget, ask)
    local group, used = s.group, 0
    local n = #group.sources
    while not s.done and used < budget do
        local leg = group.sources[s.lane] or group.sinks[s.lane - n]
        if leg then
            s.costs[s.lane], s.picks[s.lane] = s.costs[s.lane] or {}, s.picks[s.lane] or {}
            if leg[s.cursor] then
                used = used + match(s, leg[s.cursor], leg[1], s.lane <= n)
                s.cursor = s.cursor + 1
            else
                s.lane, s.cursor = s.lane + 1, 1
            end
        elseif s.keys[s.cursor] then
            local key = s.keys[s.cursor]
            if s.to[key] then
                local turns = s.from[key] * s.to[key]
                heaps.push(s.heap, { key = key, turns = turns, cost = s.total[key] - turns * 1e6 })
                used = used + 0.4
            end
            used, s.cursor = used + 0.05, s.cursor + 1
        else
            used = used + try(s, ask)
        end
    end
    return s.done, used
end

-- (at once, so it isn't in the middle of a game)
if script and script.active_mods["elevated-rails"] then
    for d = 0, 15 do lib.shapes(d) end
end

return lib
