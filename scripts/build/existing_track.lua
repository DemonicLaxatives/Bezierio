--- Reading the track that's already on the map, for signalling crossings
--- (rail_graph.lua, crossings.lua): a map chunk at a time, into plain data. The only
--- part of that which touches the game.
local rails = require("scripts.build.rails")

local lib = {}

--- Work units for reading a chunk, besides the rails in it.
lib.COST = 100
--- How far past a chunk's edges it's read (tiles): all that touches or crosses track in it.
local MARGIN = 10

--- @class TrackWorld
--- @field surface LuaSurface
--- @field force LuaForce
--- @field read table<integer, true>   # chunks read
--- @field chunks {x: integer, y: integer}[]  # ... in order
--- @field hash number                 # of everything found (see lib.hash)
--- @field found boolean               # there is track

--- Rail types and the ground rail each is shaped like. (Types, so modded rails count too.)
local GROUND, TYPES, ELEVATED = {}, { "rail-ramp" }, { "rail-ramp" }
for _, name in ipairs({ "straight-rail", "half-diagonal-rail", "curved-rail-a", "curved-rail-b" }) do
    GROUND[name], GROUND["elevated-" .. name] = name, name
    TYPES[#TYPES + 1] = name
    TYPES[#TYPES + 1] = "elevated-" .. name
    ELEVATED[#ELEVATED + 1] = "elevated-" .. name
end
GROUND["rail-ramp"] = "rail-ramp"
local LEGACY = { ["legacy-straight-rail"] = true, ["legacy-curved-rail"] = true }
for name in pairs(LEGACY) do TYPES[#TYPES + 1] = name end
table.sort(TYPES)
--- @type table<string, integer>
local NUMBER = {}
for i, name in ipairs(TYPES) do NUMBER[name] = i end
local SIGNALS = { "rail-signal", "rail-chain-signal" }
local IS_SIGNAL = { ["rail-signal"] = true, ["rail-chain-signal"] = true }

--- @param surface LuaSurface
--- @param force LuaForce
--- @return TrackWorld
function lib.new(surface, force)
    return { surface = surface, force = force, read = {}, chunks = {}, hash = 0, found = false }
end

--- Whether a signal (or ghost of one) is on elevated track. A ghost doesn't say, but a
--- blueprint of it does: asked only where there's elevated track beside it.
--- @param signal LuaEntity
--- @return boolean
function lib.is_up(signal)
    if signal.type ~= "entity-ghost" then return signal.rail_layer == defines.rail_layer.elevated end
    local surface, p, up = signal.surface, signal.position, false
    for _, field in ipairs({ "type", "ghost_type" }) do
        up = up or surface.count_entities_filtered { position = p, radius = 6, limit = 1, [field] = ELEVATED } > 0
    end
    if not up then return false end
    local inventory = game.create_inventory(1)
    inventory.insert { name = "blueprint" }
    local item = inventory[1]
    -- (what's elevated is selected where it's drawn, 3 tiles further up)
    local from = item.create_blueprint { surface = surface, force = signal.force, area = { { p.x - 0.4, p.y - 3.4 }, { p.x + 0.4, p.y + 0.4 } } }
    local entities = item.get_blueprint_entities() or {}
    up = false
    for i, entity in pairs(from) do
        if entity == signal and entities[i] and entities[i].rail_layer == "elevated" then up = true end
    end
    inventory.destroy()
    return up
end

--- For the hash: the largest prime whose square is still a whole number in Lua.
local PRIME = 94906249

--- Everything in a chunk that matters, and a number that changes when any of it does
--- (whatever order the game lists it in).
--- @param surface LuaSurface
--- @param force LuaForce
--- @param cx integer
--- @param cy integer
local function read_chunk(surface, force, cx, cy)
    local area = { { cx * 32 - MARGIN, cy * 32 - MARGIN }, { cx * 32 + 32 + MARGIN, cy * 32 + 32 + MARGIN } }
    local rails, signals, legacy, hash = {}, {}, {}, 0
    local function count(x, y, direction, kind)
        local h = ((x * 2 + 2097152) * 7919 + (y * 2 + 2097152) * 104729) % PRIME
        h = (h * 31 + direction * 64 + kind) % PRIME
        -- (squared: else changes that even out, like two signals swapping kinds, wouldn't show)
        hash = (hash + h * h) % PRIME
    end
    local function rail(entity, kind)
        local p, d = entity.position, entity.direction
        if LEGACY[kind] then
            legacy[#legacy + 1] = { x = p.x, y = p.y }
        else
            rails[#rails + 1] = { name = GROUND[kind], direction = d, x = p.x, y = p.y, up = (GROUND[kind] ~= kind) or nil }
        end
        count(p.x, p.y, d, NUMBER[kind])
    end
    local function signal(entity, kind, ghost)
        -- (marked for an upgrade: what it will be)
        if not ghost and entity.to_be_upgraded() then
            local target = entity.get_upgrade_target()
            if target then kind = target.type end
        end
        local wired = false
        for _, connector in pairs(entity.get_wire_connectors(false)) do
            if connector.connection_count > 0 then wired = true end
        end
        local p, up = entity.position, lib.is_up(entity)
        signals[#signals + 1] = { x = p.x, y = p.y, direction = entity.direction, up = up or nil, chain = kind == "rail-chain-signal", wired = wired }
        count(p.x, p.y, entity.direction, 32 + (kind == "rail-chain-signal" and 1 or 0) + (up and 2 or 0) + (wired and 4 or 0))
    end
    for _, entity in pairs(surface.find_entities_filtered { area = area, type = TYPES, force = force, to_be_deconstructed = false }) do
        rail(entity, entity.type)
    end
    for _, ghost in pairs(surface.find_entities_filtered { area = area, ghost_type = TYPES, force = force }) do
        rail(ghost, ghost.ghost_type)
    end
    for _, entity in pairs(surface.find_entities_filtered { area = area, type = SIGNALS, force = force, to_be_deconstructed = false }) do
        signal(entity, entity.type, false)
    end
    for _, ghost in pairs(surface.find_entities_filtered { area = area, ghost_type = SIGNALS, force = force }) do
        signal(ghost, ghost.ghost_type, true)
    end
    return { rails = rails, signals = signals, legacy = legacy }, hash
end

--- The track in the chunk around a place; nil when it was read before.
--- @param world TrackWorld|nil
--- @param x number
--- @param y number
--- @return {rails: table[], signals: GraphSignal[], legacy: {x: number, y: number}[]}|nil
function lib.read(world, x, y)
    if not (world and world.surface.valid and world.force.valid) then return nil end
    local cx, cy = math.floor(x / 32), math.floor(y / 32)
    local key = cx * 1048576 + cy
    if world.read[key] then return nil end
    world.read[key] = true
    world.chunks[#world.chunks + 1] = { x = cx, y = cy }
    local found, hash = read_chunk(world.surface, world.force, cx, cy)
    world.hash = (world.hash + hash) % PRIME
    world.found = world.found or #found.rails > 0 or #found.legacy > 0
    return found
end

--- The hash of these chunks as they are now (see TrackWorld.hash).
--- @param surface LuaSurface
--- @param force LuaForce
--- @param chunks {x: integer, y: integer}[]
--- @return number
function lib.hash(surface, force, chunks)
    local total = 0
    for _, c in ipairs(chunks) do
        local _, hash = read_chunk(surface, force, c.x, c.y)
        total = (total + hash) % PRIME
    end
    return total
end

--- Whether there's any track of a force in an area.
--- @param surface LuaSurface
--- @param force LuaForce
--- @param area BoundingBox
--- @return boolean
function lib.any(surface, force, area)
    return surface.count_entities_filtered { area = area, type = TYPES, force = force, limit = 1 } > 0
        or surface.count_entities_filtered { area = area, ghost_type = TYPES, force = force, limit = 1 } > 0
end

--- Whether there's room for a signal here; trees and rocks don't count. (Not whether it's
--- by a rail.)
--- @param surface LuaSurface
--- @param force LuaForce
--- @param name string
--- @param spot {x: number, y: number, direction: integer, up?: boolean}
--- @return boolean
function lib.takes_signal(surface, force, name, spot)
    -- (The check for a player's own building also refuses signals that, with those standing
    -- so far, lead trains nowhere: halfway through signalling a junction there are such.)
    return surface.can_place_entity {
        name = name, position = { spot.x, spot.y }, direction = spot.direction --[[@as defines.direction]], force = force,
        rail_layer = spot.up and defines.rail_layer.elevated or defines.rail_layer.ground,
        build_check_type = defines.build_check_type.blueprint_ghost, forced = true,
    }
end

--- The same while planning, beside track that's there already.
--- @param world TrackWorld|nil
--- @param name string
--- @param spot GraphSignal
--- @return boolean
function lib.fits(world, name, spot)
    if not (world and world.surface.valid and world.force.valid) then return true end
    return lib.takes_signal(world.surface, world.force, name, spot)
end

--- Whether the game would take a piece of rail here (whatever carries it). This force's
--- signals don't count (see plan/track.lua for those), nor trees and rocks.
--- @param world TrackWorld|nil
--- @param piece RailPiece  # a turn's
--- @return boolean
function lib.fits_rail(world, piece)
    if not (world and world.surface.valid and world.force.valid) then return true end
    local surface, force = world.surface, world.force
    if surface.can_place_entity {
            name = piece.name, position = { piece.x, piece.y }, direction = piece.direction --[[@as defines.direction]], force = force,
            build_check_type = defines.build_check_type.manual_ghost, forced = true,
        } then
        return true
    end
    -- (is it only signals? The game doesn't say what's in the way)
    local name = piece.ground_name or piece.name
    local layers, only_signals = prototypes.entity[piece.name].collision_mask.layers, false
    for _, c in ipairs(rails.cells(name, piece.direction)) do
        local x, y = math.floor(piece.x + c[1]), math.floor(piece.y + c[2])
        for layer in pairs(surface.get_tile(x, y).prototype.collision_mask.layers) do
            if layers[layer] then return false end
        end
        for _, entity in pairs(surface.find_entities { { x + 0.1, y + 0.1 }, { x + 0.9, y + 0.9 } }) do
            local ghost = entity.type == "entity-ghost"
            local kind, collides = ghost and entity.ghost_type or entity.type, false
            for layer in pairs((ghost and entity.ghost_prototype or entity.prototype).collision_mask.layers) do collides = collides or layers[layer] end
            local own = entity.force == force
            if IS_SIGNAL[kind] and own then
                -- (one on the other level isn't in the way, but for a ramp, on both)
                if lib.is_up(entity) == (piece.up == true) then only_signals = true elseif name == "rail-ramp" then return false end
            elseif collides and not (GROUND[kind] and own and kind ~= "rail-ramp" and name ~= "rail-ramp") and kind ~= "tree"
                and not (kind == "simple-entity" and entity.prototype.count_as_rock_for_filtered_deconstruction) then
                return false
            end
        end
    end
    return only_signals
end

--- Whether a support for elevated track stands here already (or a ghost of one).
--- @param world TrackWorld|nil
--- @param name string
--- @param at TrackEnd
--- @return boolean
function lib.support_there(world, name, at)
    if not (world and world.surface.valid and world.force.valid) then return false end
    local surface, force, place, direction = world.surface, world.force, { at.x, at.y }, at.direction % 8
    for _, field in ipairs({ "name", "ghost_name" }) do
        for _, there in pairs(surface.find_entities_filtered { position = place, radius = 0.1, force = force, to_be_deconstructed = false, [field] = name }) do
            if there.direction % 8 == direction then return true end
        end
    end
    return false
end

--- Whether a place is over one that stands here (or a ghost of one).
--- @param world TrackWorld|nil
--- @param name string
--- @param spot {x: number, y: number}
--- @return boolean
function lib.over_support(world, name, spot)
    if not (world and world.surface.valid and world.force.valid) then return false end
    local x, y = math.floor(spot.x), math.floor(spot.y)
    for _, field in ipairs({ "name", "ghost_name" }) do
        for _, there in pairs(world.surface.find_entities_filtered { position = { spot.x, spot.y }, radius = 4, force = world.force, [field] = name }) do
            for _, c in ipairs(rails.support_cells(there.direction --[[@as integer]])) do
                if there.position.x + c[1] == x and there.position.y + c[2] == y then return true end
            end
        end
    end
    return false
end

--- Whether the game would take a support here, or has it.
--- @param world TrackWorld|nil
--- @param name string
--- @param at TrackEnd
--- @return boolean
function lib.fits_support(world, name, at)
    if not (world and world.surface.valid and world.force.valid) or lib.support_there(world, name, at) then return true end
    return world.surface.can_place_entity {
        name = name, position = { at.x, at.y }, direction = at.direction % 8 --[[@as defines.direction]], force = world.force,
        build_check_type = defines.build_check_type.manual_ghost, forced = true,
    }
end

return lib
