--- Track as a graph: planned pieces and the ones already there (existing_track.lua),
--- joined at their ends, with the signals standing beside them. What crosses what and
--- where signals fit comes from the game (rail_data.lua). Plain data.
---
--- A state is a piece and the side it's left by: a train going through it that way.
--- The joint a state leads to is that end of the piece. It faces the way the train
--- goes, and the signal for the train there is the one for the joint.
local data = require("scripts.build.rail_data")
local existing_track = require("scripts.build.existing_track")

local lib = {}

--- @class GraphEnd: TrackEnd
--- @field up boolean|nil  # on elevated track

--- @class GraphPiece
--- @field name string       # its ground rail's name (rail-ramp for ramps)
--- @field direction integer
--- @field shape string      # both of those
--- @field x number
--- @field y number
--- @field up boolean|nil    # elevated (a ramp isn't)
--- @field ends GraphEnd[]   # both, facing out of it (a ramp: its foot, then its top)
--- @field length number
--- @field track integer|nil # the planned track it's part of
--- @field forward integer|nil  # ... and the side it's left by going along that
--- @field crosses integer[]|nil  # the pieces crossing it, once asked for
--- @field there true|nil    # on the map already
--- @field gone true|nil     # taken out again (`remove`)

--- @class GraphSignal
--- @field x number
--- @field y number
--- @field direction integer
--- @field up boolean|nil
--- @field chain boolean
--- @field wired boolean  # has circuit wires
--- @field in_way boolean|nil  # stands where planned track goes: it won't stay

--- @class RailGraph
--- @field world TrackWorld|nil     # where to read existing track from (nil: there's none)
--- @field pieces GraphPiece[]
--- @field by_end table<integer, integer[]>  # end key -> states leaving by it (see `state`)
--- @field near table<integer, integer[]>    # bucket -> pieces
--- @field signals table<integer, GraphSignal>  # spot key -> the signal there
--- @field signal_tiles table<integer, integer>  # tile -> the spot key of the signal on it
--- @field tiles table<integer, table<integer, true>>  # bucket -> tiles under the ground track that's there (see `on_track`)
--- @field work number  # work units used so far (reading the map, following track)
--- @field legacy table<integer, table<integer, {x: number, y: number}>>  # bucket -> tile -> a rail from before 2.0: nothing is known about them

--- Bucket size (tiles) for finding pieces near each other.
local BUCKET = 16
--- Work units for each piece looked at there.
local NEAR_COST = 0.2

--- A number for a place, facing and level (coordinates within the map's million tiles;
--- halves count).
local function pack(x, y, direction, up)
    return (((x * 2 + 2097152) * 4194304 + y * 2 + 2097152) * 16 + direction) * 2 + (up and 1 or 0)
end

--- @param at GraphEnd|GraphSignal
--- @return integer
function lib.key(at) return pack(at.x, at.y, at.direction, at.up) end

local function tile_key(x, y, up) return pack(math.floor(x), math.floor(y), 0, up) end

local function bucket(x, y) return math.floor(x / BUCKET) * 1048576 + math.floor(y / BUCKET) end

--- Each piece's ends, relative to its position, by name and direction.
--- @type table<string, GraphEnd[]>
local shapes = {}
local function add_shape(d, ext, ramp)
    shapes[ext.name .. "/" .. ext.direction] = shapes[ext.name .. "/" .. ext.direction] or {
        { x = -ext.x, y = -ext.y, direction = (d + 8) % 16 },
        { x = ext.goal.x - ext.x, y = ext.goal.y - ext.y, direction = ext.goal.direction, up = ramp or nil },
    }
end
for d = 0, 15 do
    for _, entry in pairs(data.ends[d]) do
        for _, ext in ipairs(entry.extensions) do add_shape(d, ext) end
    end
    if data.ramps and data.ramps.up[d] then add_shape(d, data.ramps.up[d], true) end
end

--- Where a piece of each kind crosses one of another: overlaps[a][b][packed offset].
--- @type table<string, table<string, table<integer, true>>>
local crossing = {}
--- ... and the farthest of those offsets (tiles).
local FARTHEST = 0
for a, others in pairs(data.overlaps) do
    crossing[a] = {}
    for b, list in pairs(others) do
        local set = {}
        for _, offset in ipairs(list) do
            set[offset] = true
            FARTHEST = math.max(FARTHEST, math.abs(math.floor(offset / 64) - 32), math.abs(offset % 64 - 32))
        end
        crossing[a][b] = set
    end
end

--- @param world TrackWorld|nil
--- @return RailGraph
function lib.new(world)
    return { world = world, pieces = {}, by_end = {}, near = {}, signals = {}, signal_tiles = {}, tiles = {}, work = 0, legacy = {} }
end

--- A state as a number: piece `id`, left by side 1 or 2.
--- @param id integer
--- @param side integer
--- @return integer
function lib.state(id, side) return id * 2 + side - 1 end

--- @param state integer
--- @return integer id, integer side
function lib.parts(state) return math.floor(state / 2), state % 2 + 1 end

--- The same piece, the other way.
--- @param state integer
--- @return integer
function lib.back(state) return state % 2 == 0 and state + 1 or state - 1 end

--- The state of the piece between two ends, if there is one.
--- @param g RailGraph
--- @param from GraphEnd  # where a train comes onto it, facing the way it goes
--- @param to GraphEnd    # ... and leaves it
--- @return integer|nil
function lib.between(g, from, to)
    local a = lib.key(lib.turned(from))
    for _, state in ipairs(g.by_end[lib.key(to)] or {}) do
        if lib.key(lib.joint(g, lib.back(state))) == a then return state end
    end
    return nil
end

--- A piece, not in any graph yet.
--- @param name string  # its ground rail's name
--- @param direction integer
--- @param x number
--- @param y number
--- @param up boolean|nil
--- @return GraphPiece|nil  # nil: not one the game's rail planner lays
function lib.piece(name, direction, x, y, up)
    local key = name .. "/" .. direction
    if not shapes[key] then
        direction = (direction + 8) % 16 -- (half a turn round, it's the same piece)
        key = name .. "/" .. direction
    end
    local shape = shapes[key]
    if not shape then return nil end
    local ends = {}
    for i, e in ipairs(shape) do
        ends[i] = { x = x + e.x, y = y + e.y, direction = e.direction, up = up or e.up or nil }
    end
    return { name = name, direction = direction, shape = key, x = x, y = y, up = up or nil, ends = ends,
        length = math.sqrt((ends[1].x - ends[2].x) ^ 2 + (ends[1].y - ends[2].y) ^ 2) }
end

--- The same piece on the other level, not in any graph.
--- @param piece GraphPiece
--- @return GraphPiece|nil  # nil: a ramp
function lib.flipped(piece)
    if piece.name == "rail-ramp" then return nil end
    return lib.piece(piece.name, piece.direction, piece.x, piece.y, not piece.up)
end

--- A turn's piece's ends, facing the way trains go: where they come onto it, and leave it.
--- @param piece RailPiece
--- @return GraphEnd from, GraphEnd goal
function lib.ends_of(piece)
    local from, goal, ramp = piece.from, piece.goal, piece.ground_name == "rail-ramp"
    local climbs = ramp and goal.direction == piece.direction
    return { x = from.x, y = from.y, direction = from.direction, up = piece.up or ramp and not climbs or nil },
        { x = goal.x, y = goal.y, direction = goal.direction, up = piece.up or climbs or nil }
end

--- Add a piece; one already there (the same ends) stays as it is.
--- @param g RailGraph
--- @param name string  # its ground rail's name
--- @param direction integer
--- @param x number
--- @param y number
--- @param up boolean|nil
--- @return integer|nil id  # nil: not a piece the game's rail planner lays
function lib.add(g, name, direction, x, y, up)
    local piece = lib.piece(name, direction, x, y, up)
    if not piece then return nil end
    local ends = piece.ends
    local there = lib.between(g, lib.turned(ends[1]), ends[2])
    if there then return (lib.parts(there)) end
    local id = #g.pieces + 1
    g.pieces[id] = piece
    for side, e in ipairs(ends) do
        local k = lib.key(e)
        g.by_end[k] = g.by_end[k] or {}
        table.insert(g.by_end[k], lib.state(id, side))
    end
    local at = bucket(x, y)
    g.near[at] = g.near[at] or {}
    table.insert(g.near[at], id)
    return id
end

local function take_out(list, value)
    for i, v in ipairs(list) do
        if v == value then return table.remove(list, i) end
    end
end

--- Take a planned piece out again.
--- @param g RailGraph
--- @param id integer
function lib.remove(g, id)
    local piece = g.pieces[id]
    assert(not piece.there, "that piece is on the map")
    for _, other in ipairs(lib.crossings(g, id)) do take_out(g.pieces[other].crosses or {}, id) end
    for side, e in ipairs(piece.ends) do take_out(g.by_end[lib.key(e)], lib.state(id, side)) end
    take_out(g.near[bucket(piece.x, piece.y)], id)
    piece.gone, piece.track = true, nil
end

--- Pieces were added: ask again what crosses what.
--- @param g RailGraph
function lib.forget_crossings(g)
    for _, piece in ipairs(g.pieces) do piece.crosses = nil end
end

--- @param g RailGraph
--- @param signal GraphSignal
function lib.add_signal(g, signal)
    local key = lib.key(signal)
    if g.signals[key] then return end -- (chunks are read with a margin: read before)
    g.signals[key] = signal
    g.signal_tiles[tile_key(signal.x, signal.y, signal.up)] = key
end

--- @param g RailGraph
--- @param at {x: number, y: number}
function lib.add_legacy(g, at)
    local near = bucket(at.x, at.y)
    g.legacy[near] = g.legacy[near] or {}
    g.legacy[near][tile_key(at.x, at.y)] = at
end

--- Whether there's a rail from before 2.0 nearer to a place than `reach` (a bucket at most).
--- @param g RailGraph
--- @param x number
--- @param y number
--- @param reach number
--- @return boolean
function lib.legacy_near(g, x, y, reach)
    for bx = -1, 1 do
        for by = -1, 1 do
            for _, at in pairs(g.legacy[bucket(x + bx * BUCKET, y + by * BUCKET)] or {}) do
                g.work = g.work + 0.1
                if (at.x - x) ^ 2 + (at.y - y) ^ 2 < reach ^ 2 then return true end
            end
        end
    end
    return false
end

--- Know the existing track around a place.
--- @param g RailGraph
--- @param x number
--- @param y number
function lib.load(g, x, y)
    local read = existing_track.read(g.world, x, y)
    if not read then return end
    for _, rail in ipairs(read.rails) do
        local id = lib.add(g, rail.name, rail.direction, rail.x, rail.y, rail.up)
        if id then g.pieces[id].there = true end
    end
    for _, signal in ipairs(read.signals) do lib.add_signal(g, signal) end
    for _, at in ipairs(read.legacy) do lib.add_legacy(g, at) end
    g.work = g.work + existing_track.COST + 4 * #read.rails
end

--- A signal goes: its tile is free. (It stays known: it's still on the map, and read
--- again with the next chunk.)
--- @param g RailGraph
--- @param signal GraphSignal
function lib.free_tile(g, signal) g.signal_tiles[tile_key(signal.x, signal.y, signal.up)] = nil end

--- A tile's number, whatever the level.
--- @param x number
--- @param y number
--- @return integer
function lib.tile(x, y) return tile_key(x, y) end

--- What's under a tile, worked out a bucket at a time.
--- @param g RailGraph
--- @param known table<integer, table<integer, any>>  # bucket -> tile -> that
--- @param x integer
--- @param y integer
--- @param what fun(piece: GraphPiece): any  # what a piece counts as (nil: nothing)
--- @return any
local function tile_of(g, known, x, y, what)
    lib.load(g, x, y)
    local at = bucket(x, y)
    if not known[at] then
        local tiles = {}
        for bx = -1, 1 do
            for by = -1, 1 do
                for _, id in ipairs(g.near[bucket(x + bx * BUCKET, y + by * BUCKET)] or {}) do
                    local piece = g.pieces[id]
                    local kind = what(piece)
                    if kind then
                        g.work = g.work + 1
                        for _, c in ipairs(data.cells[piece.shape]) do
                            local key = tile_key(piece.x + c[1], piece.y + c[2])
                            if tiles[key] ~= "ramp" and (kind ~= "up" or not tiles[key]) then tiles[key] = kind end
                        end
                    end
                end
            end
        end
        known[at] = tiles
    end
    return known[at][tile_key(x, y)]
end

local function there_on_ground(piece) return piece.there and not piece.up or nil end
local function kind_of(piece) return piece.name == "rail-ramp" and "ramp" or piece.up and "up" or "rail" end

--- Whether a tile is under track that's there, or a signal of it. (On the ground.)
--- @param g RailGraph
--- @param x integer
--- @param y integer
--- @return boolean
function lib.on_track(g, x, y) return tile_of(g, g.tiles, x, y, there_on_ground) or g.signal_tiles[tile_key(x, y)] ~= nil end

--- What a tile is under, planned or there: a ramp, else a rail on the ground, else one up there.
--- @param g RailGraph
--- @param known table<integer, table<integer, string>>  # what was worked out before (as long as no planned track changes)
--- @param x integer
--- @param y integer
--- @return "up"|"rail"|"ramp"|nil
function lib.under_track(g, known, x, y) return tile_of(g, known, x, y, kind_of) end

--- The joint a state leads to.
--- @param g RailGraph
--- @param state integer
--- @return GraphEnd
function lib.joint(g, state)
    local id, side = lib.parts(state)
    return g.pieces[id].ends[side]
end

--- The joint the other way.
--- @param e GraphEnd
--- @return GraphEnd
function lib.turned(e) return { x = e.x, y = e.y, direction = (e.direction + 8) % 16, up = e.up } end

--- Where a train goes from a joint, one state per way at a switch.
--- @param g RailGraph
--- @param e GraphEnd
--- @return integer[]
function lib.onward(g, e)
    g.work = g.work + 2
    lib.load(g, e.x, e.y)
    local out = {}
    for _, other in ipairs(g.by_end[lib.key(lib.turned(e))] or {}) do out[#out + 1] = lib.back(other) end
    return out
end

--- Where a train goes from a state.
--- @param g RailGraph
--- @param state integer
--- @return integer[]
function lib.after(g, state) return lib.onward(g, lib.joint(g, state)) end

--- Where a train comes from.
--- @param g RailGraph
--- @param state integer
--- @return integer[]
function lib.before(g, state)
    local out = lib.after(g, lib.back(state))
    for i, other in ipairs(out) do out[i] = lib.back(other) end
    return out
end

--- The pieces that cross one, in the graph or not.
--- @param g RailGraph
--- @param piece GraphPiece
--- @param id integer|nil  # its own
--- @return integer[]
function lib.crossed_by(g, piece, id)
    g.work = g.work + 10
    lib.load(g, piece.x, piece.y)
    local out = {}
    for bx = -1, 1 do
        for by = -1, 1 do
            local near = g.near[bucket(piece.x + bx * BUCKET, piece.y + by * BUCKET)] or {}
            g.work = g.work + #near * NEAR_COST
            for _, other_id in ipairs(near) do
                local other = g.pieces[other_id]
                local dx, dy = other.x - piece.x, other.y - piece.y
                if other_id ~= id and math.abs(dx) <= FARTHEST and math.abs(dy) <= FARTHEST and (other.up or false) == (piece.up or false) then
                    local set = crossing[piece.shape][other.shape]
                    if not (set and set[(dx + 32) * 64 + dy + 32]) then
                        set = crossing[other.shape][piece.shape]
                        dx, dy = -dx, -dy
                    end
                    if set and set[(dx + 32) * 64 + dy + 32] then out[#out + 1] = other_id end
                end
            end
        end
    end
    table.sort(out)
    return out
end

--- The pieces that cross a piece, or go off from the same end (a switch).
--- @param g RailGraph
--- @param id integer
--- @return integer[]
function lib.crossings(g, id)
    local piece = g.pieces[id]
    piece.crosses = piece.crosses or lib.crossed_by(g, piece, id)
    return piece.crosses
end

--- The states whose joint is near a place (at most a bucket away), on the same level.
--- @param g RailGraph
--- @param at GraphEnd
--- @param reach number
--- @return integer[]
function lib.joints_near(g, at, reach)
    lib.load(g, at.x, at.y)
    local out = {}
    for bx = -1, 1 do
        for by = -1, 1 do
            local near = g.near[bucket(at.x + bx * BUCKET, at.y + by * BUCKET)] or {}
            g.work = g.work + #near * NEAR_COST
            for _, id in ipairs(near) do
                for side, e in ipairs(g.pieces[id].ends) do
                    if (e.x - at.x) ^ 2 + (e.y - at.y) ^ 2 <= reach ^ 2 and (e.up or false) == (at.up or false) then out[#out + 1] = lib.state(id, side) end
                end
            end
        end
    end
    return out
end

--- The places for a signal at a joint, for a train going each way: at the end of the rail
--- before the joint (`out`) or at the start of the next (`into`), some with a second one.
--- Relative to the joint; `before`: beside the rail before it; `across` is the one opposite, for trains the other way.
--- @type table<integer, {x: number, y: number, direction: integer, across: {x: number, y: number, direction: integer}, before: boolean}[]>
local spots = {}
for d = 0, 15 do
    local _, before = next(data.ends[d])
    local _, after = next(data.ends[(d + 8) % 16])
    local out, into = before.signals, after.signals
    spots[d] = {}
    for i, at in ipairs({
        { out.out_signal_location, out.in_signal_location }, { into.in_signal_location, into.out_signal_location },
        { out.alternative_out_signal_location, out.in_signal_location }, { into.alternative_in_signal_location, into.out_signal_location },
    }) do
        if at[1] then spots[d][#spots[d] + 1] = { x = at[1].x, y = at[1].y, direction = at[1].direction, across = at[2], before = i % 2 == 1 } end
    end
end

local function spot_at(e, loc)
    return { x = e.x + loc.x, y = e.y + loc.y, direction = loc.direction, up = e.up, chain = false, wired = false }
end

--- The places for a new signal at a joint, best first: not beside a rail that isn't there
--- (where the track ends).
--- @param g RailGraph
--- @param e GraphEnd
--- @param first integer  # 1: at the end of the rail before it, 2: at the start of the next
--- @return table[]
local function places(g, e, first)
    local out = {}
    for _, i in ipairs({ first, 3 - first }) do
        local loc = spots[e.direction][i]
        if g.by_end[lib.key(loc.before and e or lib.turned(e))] then out[#out + 1] = loc end
    end
    return out
end

--- The signal for a train at a joint, if there is one already.
--- @param g RailGraph
--- @param e GraphEnd
--- @param any boolean|nil  # also one that won't stay (in_way)
--- @return GraphSignal|nil signal, table|nil place  # and which of `spots` it's at
function lib.signal(g, e, any)
    for _, loc in ipairs(spots[e.direction]) do
        local found = g.signals[pack(e.x + loc.x, e.y + loc.y, loc.direction, e.up)]
        if found and (any or not found.in_way) then return found, loc end
    end
    return nil
end

--- Places for the signals at a joint, the ones there or free ones. A pair stands
--- opposite each other (the game takes no other place for the second one).
--- @param g RailGraph
--- @param e GraphEnd
--- @param paired boolean  # one for each way
--- @param free fun(spot: GraphSignal): boolean  # besides track, is there room
--- @return GraphSignal|nil spot, GraphSignal|nil other  # nil: no room. The other way's (nil: not paired, or no room beside the one there)
function lib.place(g, e, paired, free)
    local there, place = lib.signal(g, e)
    local function fits(spot) return lib.room(g, e, spot) and free(spot) end
    if not paired then
        if there then return there end
        for _, loc in ipairs(places(g, e, 1)) do
            local spot = spot_at(e, loc)
            if fits(spot) then return spot end
        end
        return nil
    end
    local back = lib.turned(e)
    local other, other_place = lib.signal(g, back)
    if there and other then return there, other end
    if there then
        local across = spot_at(e, place.across)
        return there, fits(across) and across or nil
    elseif other then
        local across = spot_at(e, other_place.across)
        if fits(across) then return across, other end
        return nil
    end
    -- (the same two whichever way it's asked for)
    for _, loc in ipairs(places(g, e, e.direction < 8 and 1 or 2)) do
        local spot, across = spot_at(e, loc), spot_at(e, loc.across)
        if fits(spot) and fits(across) then return spot, across end
    end
    return nil
end

--- The signals standing where a piece goes. (Not the ones at its own ends: they fit.)
--- @param g RailGraph
--- @param piece GraphPiece  # in the graph or not
--- @return GraphSignal[]
function lib.under(g, piece)
    local out, own = {}, {}
    lib.load(g, piece.x, piece.y)
    for _, e in ipairs(piece.ends) do
        for _, at in ipairs({ e, lib.turned(e) }) do
            local signal = lib.signal(g, at, true)
            if signal then own[signal] = true end
        end
    end
    for _, c in ipairs(data.signal_blocks[piece.shape]) do
        local key = g.signal_tiles[tile_key(piece.x + c[1], piece.y + c[2], piece.up)]
        local signal = key and g.signals[key]
        if signal and not own[signal] then out[#out + 1] = signal end
    end
    return out
end

--- Whether a place for a signal is one of a piece's own.
--- @param piece GraphPiece
--- @param at {x: number, y: number, direction: integer}
--- @return boolean
function lib.is_beside(piece, at)
    for _, e in ipairs(piece.ends) do
        for _, before in ipairs({ true, false }) do
            for _, loc in ipairs(spots[before and e.direction or (e.direction + 8) % 16]) do
                if loc.before == before and e.x + loc.x == at.x and e.y + loc.y == at.y and loc.direction == at.direction then return true end
            end
        end
    end
    return false
end

--- The signal for trains the other way at the same joint.
--- @param g RailGraph
--- @param signal GraphSignal
--- @return GraphSignal|nil
function lib.twin(g, signal)
    -- (the joint is where the signal's own place is relative to it)
    local direction = (signal.direction + 8) % 16
    for _, loc in ipairs(spots[direction]) do
        local e = { x = signal.x - loc.x, y = signal.y - loc.y, direction = direction, up = signal.up }
        if g.by_end[lib.key(e)] or g.by_end[lib.key(lib.turned(e))] then return (lib.signal(g, lib.turned(e), true)) end
    end
    return nil
end

--- Whether track leaves room for a signal of a joint. Its own pieces always do, but the
--- game takes no signal at either end of a ramp.
--- @param g RailGraph
--- @param e GraphEnd
--- @param spot GraphSignal  # its place
--- @return boolean
function lib.room(g, e, spot)
    g.work = g.work + 10
    lib.load(g, spot.x, spot.y)
    local there = g.signal_tiles[tile_key(spot.x, spot.y, spot.up)]
    if there and not g.signals[there].in_way then return false end
    local tx, ty = math.floor(spot.x), math.floor(spot.y)
    for bx = -1, 1 do
        for by = -1, 1 do
            local near = g.near[bucket(spot.x + bx * BUCKET, spot.y + by * BUCKET)] or {}
            g.work = g.work + #near * NEAR_COST
            for _, id in ipairs(near) do
                local piece, own = g.pieces[id], false
                for _, other in ipairs(piece.ends) do
                    if other.x == e.x and other.y == e.y and other.direction % 8 == e.direction % 8 and (other.up or false) == (e.up or false) then
                        own = true
                    end
                end
                if own then
                    if piece.name == "rail-ramp" then return false end
                elseif (piece.up or false) == (e.up or false) and math.abs(piece.x - tx) < 12 and math.abs(piece.y - ty) < 12 then
                    for _, c in ipairs(data.signal_blocks[piece.shape]) do
                        if piece.x + c[1] == tx and piece.y + c[2] == ty then return false end
                    end
                end
            end
        end
    end
    return true
end

--- Marks closer than this (tiles) are one.
local MARK_APART = 10

--- Mark a place on the map, unless there's a mark near it.
--- @param marks {x: number, y: number}[]
--- @param x number
--- @param y number
function lib.mark(marks, x, y)
    for _, at in ipairs(marks) do
        if (at.x - x) ^ 2 + (at.y - y) ^ 2 < MARK_APART ^ 2 then return end
    end
    table.insert(marks, { x = x, y = y })
end

return lib
