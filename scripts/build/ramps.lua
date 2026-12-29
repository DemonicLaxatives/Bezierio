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

--- @class RampPlace: HeapNode
--- @field key integer
--- @field drawer integer

--- @class RampSearch
--- @field group RampGroup
--- @field lane integer      # matching: a source, or a sink after those
--- @field cursor integer    # ... its rail end; then in `keys`
--- @field lanes table<integer, integer>[][]  # by lane, by `drawer`: a place -> the cheapest curve there (cost * COST * PICKS + rail end * PICK + shape)
--- @field keys integer[]       # the places sources lead to
--- @field best RampPlace[]     # the best so far, the worst of them first
--- @field places integer[]     # the best ones, best first: each its key, then each lane's curve (0: none)
--- @field ranked boolean       # ... and they're all there
--- @field asked integer
--- @field found RampFound|nil
--- @field found_turns integer
--- @field done boolean

--- (more than there are shapes from a rail end)
local PICK = 4096
--- (more than there are of them from a leg)
local PICKS = PICK * 256
--- Costs are compared to this part of a tile.
local COST = 1024
--- (more than twice the steps there can be to turn, on a track that bends too)
local NETS = 64
--- Places are kept in this many tables for each lane: one that grows large takes long to
--- grow further, all in one step.
local DRAWERS = 64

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

--- @class ShapeList  # shapes up to a length, by the column they lead to and the way they face there
--- @field shapes Shape[]
--- @field x integer[]
--- @field d integer[]
--- @field y integer[]
--- @field net integer[]
--- @field cost integer[]  # in parts of a tile (COST)

--- @type table<integer, ShapeList>
local lists = {}
--- @param d integer
--- @param long number
--- @return ShapeList
local function list_of(d, long)
    local id = long * 16 + d
    if not lists[id] then
        local list = { shapes = {}, x = {}, d = {}, y = {}, net = {}, cost = {} }
        for _, s in ipairs(lib.shapes(d)) do if s.cost <= long then list.shapes[#list.shapes + 1] = s end end
        table.sort(list.shapes, function(a, b)
            if a.x ~= b.x then return a.x < b.x end
            if a.d ~= b.d then return a.d < b.d end
            if a.y ~= b.y then return a.y < b.y end
            return a.net < b.net
        end)
        for i, s in ipairs(list.shapes) do list.x[i], list.d[i], list.y[i], list.net[i], list.cost[i] = s.x, s.d, s.y, s.net, math.floor(s.cost * COST + 0.5) end
        lists[id] = list
    end
    return lists[id]
end

--- @param group RampGroup
--- @param places integer[]|nil  # what an earlier search for this group found (`places`)
--- @return RampSearch
function lib.new(group, places)
    return { group = group, lane = 1, cursor = 1, lanes = {}, keys = {}, best = {}, places = places or {}, ranked = places ~= nil, asked = 0, found_turns = 0, done = false }
end

--- Where the shapes from one rail end lead.
--- @param s RampSearch
--- @param e LegEnd
--- @param first_end LegEnd  # the leg's
--- @param source boolean
--- @return number used
local function match(s, e, first_end, source)
    local lanes, want, keys, n = s.lanes, s.group.want, s.keys, #s.group.sources
    local list = list_of(source and e.direction or (e.direction + 8) % 16, s.group.long)
    local xs, ds, ys, nets, costs = list.x, list.d, list.y, list.net, list.cost
    -- (what the track itself turns up to there doesn't count)
    local bend = steps(first_end.direction, e.direction)
    local far, pick = math.floor(e.far * COST + 0.5), s.cursor * PICK
    -- (the sources to ask whether a place is new, or whether any leads there)
    local others = source and s.lane - 1 or n
    local column, facing, drawer, mine, base
    for i = 1, #xs do
        if xs[i] ~= column or ds[i] ~= facing then
            column, facing = xs[i], ds[i]
            -- (where the ramp starts, and the way trains go on it)
            local x, y, d = e.x + column, e.y, facing
            if not source then
                d = (d + 8) % 16
                x = x + (d == 12 and RAMP or d == 4 and -RAMP or 0)
                y = y + (d == 0 and RAMP or d == 8 and -RAMP or 0)
            end
            drawer = x % 16 * 4 + d / 4 + 1
            mine, base = lanes[s.lane][drawer], ((x + 1048576) * 2097152 + y + 1048576) * 4 + d / 4
        end
        local key = base + ys[i] * 4
        if want then key = key * NETS + (source and 0 or want) + nets[i] + bend + NETS / 2 end
        local known, cost = mine[key], (far + costs[i]) * PICKS + pick + i
        if known then
            if cost < known then mine[key] = cost end
        else
            local led = false
            for lane = 1, others do led = led or lanes[lane][drawer][key] ~= nil end
            if source and not led then keys[#keys + 1] = key end
            if source or led then mine[key] = cost end
        end
    end
    return #xs * lib.MATCH_COST
end

--- Put a place that sources lead to among the best, if it's one: those with more turns
--- before all others, then the cheapest.
--- @param s RampSearch
--- @param key integer
--- @return number used
local function rank(s, key)
    local n, from, to, cost = #s.group.sources, 0, 0, 0
    local place = s.group.want and math.floor(key / NETS) or key
    local drawer = math.floor(place / 8388608) % 16 * 4 + place % 4 + 1
    for lane, drawers in ipairs(s.lanes) do
        local pick = drawers[drawer][key]
        if pick then
            cost = cost + math.floor(pick / PICKS)
            if lane <= n then from = from + 1 else to = to + 1 end
        end
    end
    if to == 0 then return 0.05 end
    cost = cost / COST - from * to * 1e6
    -- (a heap gives the cheapest first: the worst, this way round)
    local best = s.best
    if #best == lib.ASK then
        if cost >= -best[1].cost then return 0.1 end
        heaps.pop(best)
    end
    heaps.push(best, { cost = -cost, key = key, drawer = drawer })
    return 0.4
end

--- Write down the best places, and forget the rest.
--- @param s RampSearch
--- @return number used
local function settle(s)
    local width, count = 1 + #s.lanes, #s.best
    for k = count, 1, -1 do
        local node = heaps.pop(s.best) --[[@as RampPlace]]
        local at = (k - 1) * width
        s.places[at + 1] = node.key
        for lane, drawers in ipairs(s.lanes) do s.places[at + 1 + lane] = (drawers[node.drawer][node.key] or 0) % PICKS end
    end
    s.lanes, s.keys, s.ranked = {}, {}, true
    return count * 0.4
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

--- A place's ramp.
--- @param s RampSearch
--- @param key integer
--- @return RailPiece
local function ramp_at(s, key)
    local place = s.group.want and math.floor(key / NETS) or key
    local d = place % 4 * 4
    place = math.floor(place / 4)
    local x, y = math.floor(place / 2097152) - 1048576, place % 2097152 - 1048576
    local kind = data.ramps[s.group.down and "down" or "up"][d]
    return {
        name = "rail-ramp", ground_name = "rail-ramp", x = x + kind.x, y = y + kind.y, direction = kind.direction,
        from = { x = x, y = y, direction = d }, goal = { x = x + kind.goal.x, y = y + kind.goal.y, direction = d },
    }
end

--- The curves to and from a place's ramp.
--- @param s RampSearch
--- @param at integer  # where it is in `places`
--- @return RampCurve[] curves, number[] costs
local function curves_at(s, at)
    local group, curves, costs = s.group, {}, {}
    local n = #group.sources
    for lane = 1, n + #group.sinks do
        local pick = s.places[at + lane]
        if pick > 0 then
            local source = lane <= n
            local leg = (source and group.sources[lane] or group.sinks[lane - n])[math.floor(pick / PICK)]
            local shape = list_of(source and leg.direction or (leg.direction + 8) % 16, group.long).shapes[pick % PICK]
            curves[#curves + 1] = { source = source and lane or nil, sink = not source and lane - n or nil, leg = leg, pieces = trace(leg, shape, source == group.down, not source) }
            costs[#costs + 1] = leg.far + shape.cost
        end
    end
    return curves, costs
end

--- Ask about the best place left.
--- @param s RampSearch
--- @param ask AskCurves
--- @param free AskRamp|nil
--- @return number used
local function try(s, ask, free)
    local group = s.group
    local at, from, to = s.asked * (1 + #group.sources + #group.sinks) + 1, 0, 0
    for i = 1, #group.sources do if (s.places[at + i] or 0) > 0 then from = from + 1 end end
    for i = 1, #group.sinks do if (s.places[at + #group.sources + i] or 0) > 0 then to = to + 1 end end
    if not s.places[at] or from * to < s.found_turns then
        s.done = true
        return 1
    end
    s.asked = s.asked + 1
    local ramp, used = ramp_at(s, s.places[at]), 0
    if free then
        local is_free
        is_free, used = free(ramp)
        if not is_free then return used + 2 end
    end
    local curves, costs = curves_at(s, at)
    local fit, work = ask(ramp, curves)
    local n, cost = 0, RAMP
    from, to = 0, 0
    local kept = {}
    for i, curve in ipairs(curves) do
        n = n + #curve.pieces
        if fit[i] then
            kept[#kept + 1] = curve
            cost = cost + costs[i]
            if curve.source then from = from + 1 else to = to + 1 end
        end
    end
    local turns = from * to
    if turns > s.found_turns or turns > 0 and turns == s.found_turns and cost < s.found.cost then
        s.found, s.found_turns = { ramp = ramp, curves = kept, cost = cost }, turns
    end
    if #kept == #curves then s.done = true end
    return used + work + 2 + n / 2
end

--- Whether a ramp fits, and the work of finding out.
--- @alias AskRamp fun(ramp: RailPiece): boolean, number
--- Which of the curves to and from it do.
--- @alias AskCurves fun(ramp: RailPiece, curves: RampCurve[]): boolean[], number

--- Do up to about `budget` units of work.
--- @param s RampSearch
--- @param budget number
--- @param ask AskCurves
--- @param free AskRamp|nil  # (nil: they all do)
--- @return boolean done, number used
function lib.step(s, budget, ask, free)
    local group, used = s.group, 0
    local n = #group.sources
    while not s.done and used < budget do
        local leg = not s.ranked and (group.sources[s.lane] or group.sinks[s.lane - n])
        if s.ranked then
            used = used + try(s, ask, free)
        elseif leg then
            if not s.lanes[s.lane] then
                s.lanes[s.lane] = {}
                for i = 1, DRAWERS do s.lanes[s.lane][i] = {} end
            end
            if leg[s.cursor] then
                used = used + match(s, leg[s.cursor], leg[1], s.lane <= n)
                s.cursor = s.cursor + 1
            else
                s.lane, s.cursor = s.lane + 1, 1
            end
        elseif s.keys[s.cursor] then
            used = used + rank(s, s.keys[s.cursor])
            s.cursor = s.cursor + 1
        else
            used = used + settle(s)
        end
    end
    return s.done, used
end

-- (at once, so it isn't in the middle of a game)
if script and script.active_mods["elevated-rails"] then
    for d = 0, 15 do for _, long in ipairs({ lib.EACH, lib.SHARED }) do list_of(d, long) end end
end

return lib
