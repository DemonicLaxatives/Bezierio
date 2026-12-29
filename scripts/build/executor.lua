--- Builds a plan into the world, as a resumable job.
---
--- What "building" means is up to the output module (outputs/*.lua): ghosts, or
--- real entities in the map editor / cheat mode. This module does what they share:
--- skipping what's already there, the placement check, finding obstacles, wiring
--- pole chains, and keeping everything in one undo item.
local undo = require("scripts.build.undo")
local wires = require("scripts.build.wires")
local cover = require("scripts.build.cover")
local rails = require("scripts.build.rails")
local existing_track = require("scripts.build.existing_track")
local rail_graph = require("scripts.build.rail_graph")
local debug = require("scripts.debug")
local state = require("scripts.state")
local insert_plan = require("scripts.build.insert_plan")

local lib = {}

--- How hard a build pushes (as the game's build modes, FFF-383):
--- - normal: anything in the way blocks;
--- - forced: trees, rocks and cliffs in the way are removed (marked for
---   deconstruction, as ghosts), and cover tiles (landfill, foundation, ...) are
---   laid where the ground can't take what's planned (build/cover.lua);
--- - superforced: as forced, and the player's own and neutral entities in the way
---   are removed too.
--- @alias BezierioBuildMode "normal"|"forced"|"superforced"

--- @class BuildOutput
--- @field name string
--- @field matching_tile_ghost fun(job: BuildJob, player: LuaPlayer, ghost: LuaEntity): "existing"|nil
--- @field place_tile fun(job: BuildJob, player: LuaPlayer, tile: PlannedTile, undo_index: integer)
--- @field flush fun(job: BuildJob, player: LuaPlayer, undo_index: integer)
--- @field matching_entity_ghost fun(job: BuildJob, player: LuaPlayer, ghost: LuaEntity, entity: PlannedEntity): "placed"|"existing", LuaEntity|nil  # the entity revived from it (already turned and set up as planned)
--- @field clear fun(job: BuildJob, player: LuaPlayer, obstacle: LuaEntity, undo_index: integer)
--- @field create_entity fun(job: BuildJob, player: LuaPlayer, entity: PlannedEntity, undo_index: integer): LuaEntity|nil
--- @field upgrade fun(job: BuildJob, player: LuaPlayer, target: LuaEntity, undo_index: integer, name: string): boolean  # a signal into another kind, in place
--- @field place_cover fun(job: BuildJob, player: LuaPlayer, cell: {x: integer, y: integer, tile: string}, undo_index: integer)  # at once, before what goes on it

--- @type table<string, BuildOutput>
lib.outputs = {
    ghost = require("scripts.build.outputs.ghost"),
    instant = require("scripts.build.outputs.instant"),
}

--- Work units per placement, for budgeting.
lib.COST = { tile = 3, entity = 6, wire = 4 }

--- @class BuildResult
--- @field placed integer
--- @field existing integer
--- @field updated integer  # already there, turned or given the planned settings
--- @field blocked integer
--- @field covered integer|nil  # cover tiles laid
--- @field removed integer|nil  # needless signals beside track that was there

--- @class BuildJob: WireWalk
--- @field player_index integer
--- @field surface LuaSurface
--- @field force LuaForce
--- @field mode BezierioBuildMode
--- @field output string          # key in lib.outputs
--- @field plan BuildPlan         # finished plan (read only)
--- @field stage "tiles"|"clearing"|"entities"|"removals"|"wires"|"done"
--- @field cursor integer
--- @field tile_batch Tile[]      # used by the instant output
--- @field undo UndoTracking
--- @field result BuildResult
--- @field own table<integer, true>|nil  # unit numbers of what this build made
--- @field cover_tiles string[]|nil  # the player's cover items, in order
--- @field aborted boolean|nil  # stopped: its surface or force went away

--- Entity types super force never clears: characters and their corpses, items on
--- the ground, ore, robots in flight, effects, request proxies (entity types, not
--- names: an item on the ground is an "item-entity").
local IGNORED_IN_THE_WAY = {}
for _, t in ipairs({
    "character", "character-corpse", "corpse", "resource", "item-entity", "item-request-proxy",
    "entity-ghost", "tile-ghost", "deconstructible-tile-proxy",
    "construction-robot", "logistic-robot", "combat-robot", "capture-robot",
    "projectile", "beam", "stream", "fire", "sticker", "explosion", "smoke-with-trigger", "particle-source",
    "highlight-box", "speech-bubble",
}) do IGNORED_IN_THE_WAY[t] = true end

--- Players in the map editor or with cheat mode get real entities, not ghosts
--- (unless, in debug mode, their Ghosts only setting asks for ghosts anyway, for
--- testing ghost builds).
--- @param player LuaPlayer
--- @return boolean
function lib.builds_instantly(player)
    if debug.debug and state.setting(player.index, "ghosts_only") then return false end
    return player.cheat_mode
        or player.controller_type == defines.controllers.editor
        or player.physical_controller_type == defines.controllers.editor
end

--- @param player LuaPlayer
--- @param plan BuildPlan  # must be done
--- @param mode BezierioBuildMode
--- @param cover_tiles string[]|nil  # the player's cover items, in order (none: each tile's default)
--- @param surface LuaSurface
--- @return BuildJob
function lib.new_job(player, plan, mode, cover_tiles, surface)
    local chain_keys = wires.chain_keys(plan)
    return {
        player_index = player.index,
        surface = surface,
        force = player.force --[[@as LuaForce]],
        mode = mode,
        output = lib.builds_instantly(player) and "instant" or "ghost",
        plan = plan,
        stage = "tiles",
        cursor = 1,
        chain_keys = chain_keys,
        chain_cursor = 1,
        tile_batch = {},
        undo = undo.new(player, #plan.tiles + #plan.entities + #(plan.removed_at or {})),
        result = { placed = 0, existing = 0, updated = 0, blocked = 0, covered = 0 },
        cover_tiles = cover_tiles,
    }
end

--- Rough share of the work done, 0..1.
--- @param job BuildJob
--- @return number
function lib.progress(job)
    local total = #job.plan.tiles + #job.plan.entities
    if total == 0 or job.stage == "done" or job.stage == "wires" or job.stage == "removals" then return 1 end
    local done = job.stage == "tiles" and job.cursor - 1 or #job.plan.tiles + (job.stage == "entities" and job.cursor - 1 or 0)
    return done / total
end

--- Run one output action inside the job's undo items. `arg` is the action's subject
--- (tile, entity, obstacle) or nil for actions without one.
--- @param job BuildJob
--- @param player LuaPlayer
--- @param fn function
--- @param arg any
--- @param actions integer|nil  # how many undo actions it is (1)
--- @return any
local function with_undo(job, player, fn, arg, actions)
    local index = undo.index(job.undo, player)
    local result
    if arg == nil then
        result = fn(job, player, index)
    else
        result = fn(job, player, arg, index)
    end
    undo.after(job.undo, player, actions or 1)
    return result
end

--- The item that places a tile, if any.
--- @param name string
--- @return LuaItemPrototype|nil
local function tile_item(name)
    local tile = prototypes.tile[name]
    local item = tile and cover.item_of(tile)
    return item and prototypes.item[item] or nil
end

--- Cover choices already worked out: by priority list, start tile and what's
--- planned (a per-session cache: the prototypes don't change while the game runs).
--- @type table<string, {tile: string, item: string}[]|false>
local chosen = {}

--- What to lay at a cell, bottom first, so that `takes` holds: {} when it holds
--- already (the ground, or a tile ghost there), nil when nothing fits. A cover
--- ghost already there (ice platform from an earlier build) is built on.
--- @param job BuildJob
--- @param x integer
--- @param y integer
--- @param what string      # what's planned (for the cache)
--- @param takes fun(tile: LuaTilePrototype): boolean
--- @param foundations_only boolean
--- @return {tile: string, item: string}[]|nil
local function cover_plan(job, x, y, what, takes, foundations_only)
    local surface = job.surface
    local start = surface.get_tile(x, y).prototype
    if takes(start) then return {} end
    for _, ghost in pairs(surface.find_entities_filtered { type = "tile-ghost", position = { x + 0.5, y + 0.5 } }) do
        local t = prototypes.tile[ghost.ghost_name]
        if t then
            if takes(t) then return {} end
            if t.is_foundation then start = t end
        end
    end
    local key = table.concat(job.cover_tiles or {}, ",") .. "|" .. start.name .. "|" .. what
    if chosen[key] == nil then chosen[key] = cover.choose(start, takes, job.cover_tiles, foundations_only) or false end
    return chosen[key] or nil
end

--- Whether the map is generated under the cells from (x0, y0) to (x1, y1). Past it
--- the game places nothing, and its tiles can't be read (an invalid LuaTile).
--- @param surface LuaSurface
--- @return boolean
local function generated(surface, x0, y0, x1, y1)
    for _, x in ipairs({ x0, x1 }) do
        for _, y in ipairs({ y0, y1 }) do
            if not surface.is_chunk_generated({ math.floor(x / 32), math.floor(y / 32) }) then return false end
        end
    end
    return true
end

--- @param job BuildJob
--- @param player LuaPlayer
--- @param output BuildOutput
--- @param tile PlannedTile
local function build_tile(job, player, output, tile)
    local surface, result = job.surface, job.result
    if not generated(surface, tile.x, tile.y, tile.x, tile.y) then
        result.blocked = result.blocked + 1
        return
    end
    local position = { x = tile.x + 0.5, y = tile.y + 0.5 }
    if surface.get_tile(tile.x, tile.y).name == tile.name then
        result.existing = result.existing + 1
        return
    end
    for _, ghost in pairs(surface.find_entities_filtered { type = "tile-ghost", position = position }) do
        if ghost.ghost_name == tile.name then
            if output.matching_tile_ghost(job, player, ghost) == "existing" then
                result.existing = result.existing + 1
                return
            end
            break
        end
    end
    -- Ground the tile can't go on (water under a stone path): cover first, when
    -- forced. (The ghost check doesn't know about a cover ghost under it.)
    local here = surface.get_tile(tile.x, tile.y).prototype
    local item = tile_item(tile.name)
    local covered = false
    if item and not cover.item_goes_on(item, here) then
        if job.mode == "normal" then
            result.blocked = result.blocked + 1
            return
        end
        -- (only foundations under a floor: no concrete under a stone path)
        local layers = cover_plan(job, tile.x, tile.y, "tile:" .. tile.name,
            function(t) return cover.item_goes_on(item, t) end, true)
        if not layers then
            result.blocked = result.blocked + 1
            return
        end
        for _, c in ipairs(layers) do
            with_undo(job, player, output.place_cover, { x = tile.x, y = tile.y, tile = c.tile })
            result.covered = (result.covered or 0) + 1
        end
        covered = true
    end
    if not covered and not surface.can_place_entity {
            name = "tile-ghost", inner_name = tile.name, position = position, force = job.force,
            build_check_type = defines.build_check_type.manual_ghost,
        } then
        result.blocked = result.blocked + 1
        return
    end
    with_undo(job, player, output.place_tile, tile)
    result.placed = result.placed + 1
end

--- Entity types a rail is made of (a gate goes over them; never cleared for one).
local RAIL_TYPES = { "straight-rail", "half-diagonal-rail", "curved-rail-a", "curved-rail-b", "rail-ramp", "legacy-straight-rail", "legacy-curved-rail" }
local IS_RAIL = {}
for _, t in ipairs(RAIL_TYPES) do IS_RAIL[t] = true end

--- Elevated rail pieces: nothing on the ground is in their way.
local IS_ELEVATED = {
    ["elevated-straight-rail"] = true, ["elevated-half-diagonal-rail"] = true,
    ["elevated-curved-rail-a"] = true, ["elevated-curved-rail-b"] = true,
}

--- What track is made of: rails cross and overlap each other, and signals and
--- supports stand among them, so building track never clears any of these.
local IS_TRACK = { ["rail-signal"] = true, ["rail-chain-signal"] = true, ["rail-support"] = true }
for t in pairs(IS_RAIL) do IS_TRACK[t] = true end
for t in pairs(IS_ELEVATED) do IS_TRACK[t] = true end

--- Remember an entity (or ghost) this build made, so that super force never clears it.
--- @param job BuildJob
--- @param made LuaEntity|nil
local function own(job, made)
    if not (made and made.valid) then return nil end
    if made.unit_number then
        job.own = job.own or {}
        job.own[made.unit_number] = true
    end
    return made
end

--- @param job BuildJob
--- @param other LuaEntity
local function is_own(job, other)
    return job.own ~= nil and other.unit_number ~= nil and job.own[other.unit_number] == true
end

-- What's already there -----------------------------------------------------------
-- An entity or ghost of the planned name where one is planned is built over: turned
-- the planned way and given the planned settings, free and at once in every mode
-- (as a player rotating it or pasting settings onto it).

--- Rails that are the same piece turned half round.
local SAME_TURNED = { ["straight-rail"] = true, ["half-diagonal-rail"] = true, ["elevated-straight-rail"] = true, ["elevated-half-diagonal-rail"] = true }

--- The entity of the planned name where it's planned, or with field "ghost_name" the
--- ghost. Rails: only the same piece (one crossing it can have the same position).
--- @param surface LuaSurface
--- @param field "name"|"ghost_name"
--- @param entity PlannedEntity
--- @param kind string  # its type
--- @return LuaEntity|nil
local function planned_there(surface, field, entity, kind)
    local p = entity.position
    if not (IS_RAIL[kind] or IS_ELEVATED[kind]) then
        if field == "name" then return surface.find_entity(entity.name, p) end
        return surface.find_entities_filtered { ghost_name = entity.name, position = p, limit = 1 }[1]
    end
    local turn = SAME_TURNED[kind] and 8 or 16
    for _, found in pairs(surface.find_entities_filtered { [field] = entity.name, position = p, radius = 0.5 }) do
        local at = found.position
        if at.x == p.x and at.y == p.y and (found.direction - (entity.direction or 0)) % turn == 0 then return found end
    end
    return nil
end

--- Does what's there (an entity or ghost of the planned name) face the planned way?
--- Not compared: track (the game folds opposite directions together, and a signal's
--- way is its side of the rail) and what can't turn. Planned north is nil.
--- @param found LuaEntity
--- @param entity PlannedEntity
--- @param prototype LuaEntityPrototype
--- @return boolean
local function same_way(found, entity, prototype)
    local kind = prototype.type
    if IS_TRACK[kind] or not prototype.supports_direction then return true end
    if found.direction ~= (entity.direction or 0) then return false end
    if entity.belt_type and kind == "underground-belt" and found.belt_to_ground_type ~= entity.belt_type then
        return false
    end
    return true
end

--- Turn what's there the planned way, in place. Only where it keeps its cells:
--- square ones, or a half turn of others (a flamethrower). Underground belts turn
--- as the player turns them (they don't take a direction): in <-> out and the other
--- way round, the pair with them, so only when that is the planned way. Anything
--- that doesn't end up the planned way is left as it was.
--- @param found LuaEntity
--- @param entity PlannedEntity
--- @param prototype LuaEntityPrototype
--- @return boolean|nil  # true: turned; false: already right; nil: can't be turned so
local function turn(found, entity, prototype)
    if same_way(found, entity, prototype) then return false end
    local want = entity.direction or 0
    local before = found.direction
    local half_turn = (before - want) % 16 == 8
    if prototype.tile_width ~= prototype.tile_height and not half_turn then return nil end
    if prototype.type == "underground-belt" then
        local flips = entity.belt_type ~= nil and found.belt_to_ground_type ~= entity.belt_type
        if not (flips and half_turn) then return nil end
        found.rotate()
        if same_way(found, entity, prototype) then return true end
        found.rotate() -- (back: rotating an underground belt twice undoes it)
        return nil
    end
    found.direction = want --[[@as defines.direction]]
    if same_way(found, entity, prototype) then return true end
    found.direction = before
    return nil
end

--- Remove a ghost a build replaces, in the build's undo item (undoing the build
--- brings it back).
--- @param job BuildJob
--- @param player LuaPlayer
--- @param ghost LuaEntity
--- @param undo_index integer
local function remove_ghost(job, player, ghost, undo_index)
    ghost.destroy { player = player, undo_index = undo_index }
end

--- Turret types with a targeting priority list.
local PRIORITISED = { ["ammo-turret"] = true, ["fluid-turret"] = true, ["electric-turret"] = true }

--- Close enough to count as the same colour (a step of the 0..255 sliders is 1/255).
--- @param a Color|nil
--- @param b Color|nil
--- @return boolean
local function same_color(a, b)
    if not (a and b) then return a == b end
    local function c(x, k) return x[k] or x[k == "r" and 1 or k == "g" and 2 or 3] or 0 end
    for _, k in ipairs({ "r", "g", "b" }) do
        if math.abs(c(a, k) - c(b, k)) > 0.5 / 255 then return false end
    end
    return true
end

--- A ghost's colour can't be read or changed (2.1: writes are ignored), so lamp
--- ghosts this mod makes carry their colour in a tag. Does this ghost have the
--- planned one? (Untagged ones, made otherwise: unknown, so no.)
--- @param ghost LuaEntity
--- @param entity PlannedEntity
--- @return boolean
local function ghost_color_ok(ghost, entity)
    if not entity.color then return true end
    local tags = ghost.tags
    return tags ~= nil and same_color(tags.bezierio_color --[[@as Color?]], entity.color)
end

--- Paste the planned settings onto what's there: a lamp's colour (not on ghosts,
--- see ghost_color_ok) and always on; a turret's targeting priorities, artillery's
--- auto targeting. (Its ammo: reload.)
--- @param found LuaEntity
--- @param entity PlannedEntity
--- @param kind string  # the planned prototype's type
--- @return boolean changed
local function configure(found, entity, kind)
    local changed = false
    if kind == "lamp" then
        if entity.color and found.type ~= "entity-ghost" and not same_color(found.color, entity.color) then
            found.color = entity.color
            changed = true
        end
        local on = entity.always_on == true
        if found.always_on ~= on then
            found.always_on = on
            changed = true
        end
    elseif PRIORITISED[kind] then
        local want = entity.priority_targets or {}
        local have = found.priority_targets or {}
        local differs = #want ~= #have
        for i = 1, #want do
            if not differs and have[i].name ~= want[i] then differs = true end
        end
        if differs then
            -- (the slots past the planned list cleared from the end, in case clearing
            -- one closes the gap; then the list itself)
            for i = math.max(#want, #have), #want + 1, -1 do found.set_priority_target(i, nil) end
            for i = 1, #want do found.set_priority_target(i, want[i]) end
            changed = true
        end
        local only = entity.ignore_unprioritised == true
        if found.ignore_unprioritised_targets ~= only then
            found.ignore_unprioritised_targets = only
            changed = true
        end
    elseif kind == "artillery-turret" then
        local auto = entity.auto_targeting ~= false
        if found.artillery_auto_targeting ~= auto then
            found.artillery_auto_targeting = auto
            changed = true
        end
    end
    return changed
end

--- A plan to remove `count` items from one stack of an inventory.
--- @param name string
--- @param quality string
--- @param inventory defines.inventory
--- @param stack integer  # 0-based
--- @param count integer
--- @return BlueprintInsertPlan
local function stack_plan(name, quality, inventory, stack, count)
    return { id = { name = name, quality = quality }, items = { in_inventory = { { inventory = inventory, stack = stack, count = count } } } }
end

--- What some insert plans move, item by item, as a comparable string.
--- @param plans BlueprintInsertPlan[]|nil
--- @return string
local function plans_key(plans)
    local totals, keys = {}, {}
    for _, plan in ipairs(plans or {}) do
        local id = plan.id --[[@as any]] -- (names or prototypes, quality optional)
        local key = (type(id.name) == "string" and id.name or id.name.name) .. "/" ..
            (id.quality == nil and "normal" or type(id.quality) == "string" and id.quality or id.quality.name)
        for _, at in ipairs(plan.items and plan.items.in_inventory or {}) do
            if not totals[key] then keys[#keys + 1] = key end
            totals[key] = (totals[key] or 0) + (at.count or 1)
        end
    end
    table.sort(keys)
    for i, key in ipairs(keys) do keys[i] = key .. "=" .. totals[key] end
    return table.concat(keys, ",")
end

--- The planned ammo onto a turret that's already there. A ghost gets it as its
--- insert plan. A built turret is topped up to the planned count (more of that
--- ammo stays), and ammo of another kind in it comes out: at once when building
--- instantly, otherwise asked of the robots (an item request proxy, replacing one
--- that asked for something else).
--- @param job BuildJob
--- @param player LuaPlayer
--- @param found LuaEntity
--- @param entity PlannedEntity
--- @return boolean changed
local function reload(job, player, found, entity)
    local ammo = entity.ammo
    if not ammo then return false end
    local inventory = defines.inventory[ammo.inventory]
    if found.type == "entity-ghost" then
        local plan = insert_plan.ammo(entity.name, ammo)
        if plans_key(found.insert_plan) == plans_key(plan) then return false end
        found.insert_plan = plan
        return true
    end
    local contents = found.get_inventory(inventory)
    if not contents then return false end
    -- (rooms: what each stack can still take of the planned ammo, once other ammo is out)
    local stack_size = insert_plan.stack_size(entity.name, ammo.name)
    local have, other, rooms = 0, {}, {}
    for i = 1, #contents do
        local stack = contents[i]
        rooms[i] = stack_size
        if stack.valid_for_read then
            if stack.name == ammo.name and stack.quality.name == ammo.quality then
                have = have + stack.count
                rooms[i] = math.max(0, stack_size - stack.count)
            else
                other[#other + 1] = { slot = i, name = stack.name, quality = stack.quality.name, count = stack.count }
            end
        end
    end
    local need = ammo.count - have
    if job.output == "instant" then
        -- (a request left from a ghost build is done with: the ammo is loaded here)
        local proxy = found.item_request_proxy
        if proxy then proxy.destroy() end
        for _, o in ipairs(other) do contents[o.slot].clear() end
        if need > 0 then found.insert { name = ammo.name, quality = ammo.quality, count = need } end
        return proxy ~= nil or #other > 0 or need > 0
    end
    local insert = need > 0 and insert_plan.spread(ammo.name, ammo.quality, inventory, need, stack_size, rooms) or {}
    local removal = {}
    for _, o in ipairs(other) do removal[#removal + 1] = stack_plan(o.name, o.quality, inventory, o.slot - 1, o.count) end
    local proxy = found.item_request_proxy
    if proxy and plans_key(proxy.insert_plan) == plans_key(insert) and plans_key(proxy.removal_plan) == plans_key(removal) then
        return false
    end
    if proxy then proxy.destroy() end
    if #insert == 0 and #removal == 0 then return proxy ~= nil end
    with_undo(job, player, function(_, p, target, undo_index)
        job.surface.create_entity {
            name = "item-request-proxy", position = target.position, force = target.force, target = target,
            modules = insert, removal_plan = removal, player = p, undo_index = undo_index,
        }
    end, found)
    return true
end

--- A wall planned where a straight rail crosses: the gate to build instead, if one
--- fits over the rail (gates only go over straight, axis-aligned rails).
--- @param job BuildJob
--- @param entity PlannedEntity
--- @return PlannedEntity|nil
local function gate_instead(job, entity)
    local p = entity.position
    local area = { { p.x - 0.4, p.y - 0.4 }, { p.x + 0.4, p.y + 0.4 } }
    if not job.surface.find_entities_filtered { area = area, type = "straight-rail", limit = 1 }[1] then return nil end
    for _, direction in ipairs({ defines.direction.north, defines.direction.east }) do
        -- (A forced check refuses gates over rails.)
        if job.surface.can_place_entity {
                name = entity.gate, position = p, direction = direction, force = job.force,
                build_check_type = defines.build_check_type.manual_ghost,
            } then
            return { name = entity.gate, quality = entity.quality, position = p, size = 1, layer = entity.layer, direction = direction }
        end
    end
    return nil
end

--- Straight rail planned across walls already there: the walls become gates
--- (turned across the rail), then the rail goes through them.
--- @param job BuildJob
--- @param player LuaPlayer
--- @param output BuildOutput
--- @param entity PlannedEntity  # a straight rail with `gate`
local function gate_walls(job, player, output, entity)
    local p = entity.position
    local area = { { p.x - 1, p.y - 1 }, { p.x + 1, p.y + 1 } }
    local gate_direction = (entity.direction == defines.direction.north or entity.direction == defines.direction.south)
        and defines.direction.east or defines.direction.north
    local surface, result = job.surface, job.result
    for _, wall in pairs(surface.find_entities_filtered { area = area, type = "wall", force = job.force }) do
        -- (built over before: its gate ghost is there already)
        if wall.valid and not surface.find_entities_filtered { ghost_name = entity.gate, position = wall.position, limit = 1 }[1] then
            local at, name, quality = wall.position, wall.name, wall.quality.name
            local gate = { name = entity.gate, quality = "normal", position = at, size = 1, direction = gate_direction }
            with_undo(job, player, output.clear, wall)
            -- Ghosts go over a wall marked for removal; built for real, the wall is
            -- gone first, and comes back if the gate can't go there after all.
            local fits = job.output == "ghost" or surface.can_place_entity {
                name = entity.gate, position = at, direction = gate_direction, force = job.force,
                build_check_type = defines.build_check_type.manual_ghost,
            }
            if fits and own(job, with_undo(job, player, output.create_entity, gate)) then
                result.placed = result.placed + 1
            elseif job.output ~= "ghost" then
                with_undo(job, player, output.create_entity, { name = name, quality = quality, position = at, size = 1 })
                result.blocked = result.blocked + 1
            end
        end
    end
end

--- Where obstacles are looked for: the collision box turned the planned way, or
--- for diagonals and track a square around it (a curved rail's box isn't its
--- footprint).
--- @param prototype LuaEntityPrototype
--- @param entity PlannedEntity
--- @return BoundingBox
local function obstacle_area(prototype, entity)
    local box, p = prototype.collision_box, entity.position
    local l, t, r, b = box.left_top.x, box.left_top.y, box.right_bottom.x, box.right_bottom.y
    local d = entity.direction or 0
    if IS_TRACK[prototype.type] or d % 4 ~= 0 then
        local half = math.max(-l, -t, r, b)
        l, t, r, b = -half, -half, half, half
    elseif d == 4 then -- east: (x, y) -> (-y, x)
        l, t, r, b = -b, l, -t, r
    elseif d == 8 then -- south
        l, t, r, b = -r, -b, -l, -t
    elseif d == 12 then -- west: (x, y) -> (y, -x)
        l, t, r, b = t, -r, b, -l
    end
    return { left_top = { x = p.x + l, y = p.y + t }, right_bottom = { x = p.x + r, y = p.y + b } }
end

--- Does the surface meet the entity's surface conditions (gravity, pressure, ...)?
--- Rails need gravity: none on a space platform.
--- @param surface LuaSurface
--- @param prototype LuaEntityPrototype
--- @return boolean
local function surface_allows(surface, prototype)
    for _, c in pairs(prototype.surface_conditions or {}) do
        local value = surface.get_property(c.property)
        if (c.min and value < c.min) or (c.max and value > c.max) then return false end
    end
    return true
end

--- Types a force build removes when they're in the way.
local NATURAL = { "tree", "simple-entity", "cliff" }
local IS_NATURAL = { tree = true, ["simple-entity"] = true, cliff = true }

--- The cells under an area.
--- @param area BoundingBox
--- @return {x: integer, y: integer}[]
local function cells_of(area)
    local out = {}
    for x = math.floor(area.left_top.x), math.ceil(area.right_bottom.x) - 1 do
        for y = math.floor(area.left_top.y), math.ceil(area.right_bottom.y) - 1 do
            out[#out + 1] = { x = x, y = y }
        end
    end
    return out
end

--- The cells under a planned entity that may need cover: for rail pieces the ones
--- they stand on (from the game, build/rails.lua); for others the cells under its
--- obstacle area.
--- @param entity PlannedEntity
--- @param area BoundingBox
--- @return {x: integer, y: integer}[]
local function cover_cells_of(entity, area)
    local offsets = rails.cover_cells(entity.name, entity.direction or 0)
    if not offsets then return cells_of(area) end
    local out, p = {}, entity.position
    for _, o in ipairs(offsets) do out[#out + 1] = { x = math.floor(p.x + o[1]), y = math.floor(p.y + o[2]) } end
    return out
end

--- Lay cover where the ground under an entity can't take it (water under a
--- wall). False when some cell has no cover that fits: then nothing is laid.
--- @param job BuildJob
--- @param player LuaPlayer
--- @param output BuildOutput
--- @param prototype LuaEntityPrototype
--- @param entity PlannedEntity
--- @param area BoundingBox
--- @return boolean ok
local function lay_cover(job, player, output, prototype, entity, area)
    local surface = job.surface
    local function takes(t) return not cover.entity_needs(prototype, t) end
    local todo = {}
    for _, c in ipairs(cover_cells_of(entity, area)) do
        if cover.entity_needs(prototype, surface.get_tile(c.x, c.y).prototype) then
            local layers = cover_plan(job, c.x, c.y, prototype.name, takes, false)
            if not layers then return false end
            for _, layer in ipairs(layers) do todo[#todo + 1] = { x = c.x, y = c.y, tile = layer.tile } end
        end
    end
    for _, cell in ipairs(todo) do
        with_undo(job, player, output.place_cover, cell)
        job.result.covered = (job.result.covered or 0) + 1
    end
    return true
end

--- Is anything a force build doesn't remove in the way? (Checked before laying
--- cover, so a blocked spot isn't left with landfill.)
--- @param job BuildJob
--- @param area BoundingBox
--- @return boolean
local function hard_obstacle(job, area)
    for _, other in pairs(job.surface.find_entities_filtered { area = area }) do
        if other.valid and not IGNORED_IN_THE_WAY[other.type] and not IS_NATURAL[other.type] then return true end
    end
    return false
end

-- Signals ----------------------------------------------------------------------

local SIGNALS = { "rail-signal", "rail-chain-signal" }

--- The signal (or ghost of one) of our force at a place, for trains the same way.
--- @param job BuildJob
--- @param at {x: number, y: number, direction: integer, up: boolean|nil}
--- @return LuaEntity|nil
local function signal_at(job, at)
    for _, field in ipairs({ "type", "ghost_type" }) do
        local filter = { position = { at.x, at.y }, radius = 0.4, force = job.force, [field] = SIGNALS }
        for _, found in pairs(job.surface.find_entities_filtered(filter)) do
            if found.direction == at.direction and not found.to_be_deconstructed() and existing_track.is_up(found) == (at.up or false) then return found end
        end
    end
    return nil
end

--- A planned signal where there's one of the other kind: a chain signal takes the place
--- of a normal one, in every mode (half a signalled crossing isn't safe). The other way
--- round it stays: a chain signal does there too.
--- @param job BuildJob
--- @param player LuaPlayer
--- @param output BuildOutput
--- @param entity PlannedEntity
--- @param kind string  # the planned type
--- @return boolean handled
local function over_signal(job, player, output, entity, kind)
    local p, result = entity.position, job.result
    local found = signal_at(job, { x = p.x, y = p.y, direction = entity.direction or 0, up = entity.rail_layer == "elevated" })
    if not found then return false end
    if found.type == "entity-ghost" then
        if found.ghost_type == kind then return false end
        if kind == "rail-chain-signal" then
            with_undo(job, player, remove_ghost, found)
            return false
        end
        local outcome, revived = output.matching_entity_ghost(job, player, found, entity)
        own(job, revived)
        result[outcome] = result[outcome] + 1
        return true
    end
    local target = found.to_be_upgraded() and found.get_upgrade_target()
    if found.type == kind or kind == "rail-signal" or target and target.type == kind then
        result.existing = result.existing + 1
    elseif with_undo(job, player, function(_, _, signal, undo_index) return output.upgrade(job, player, signal, undo_index, entity.name) end, found) then
        result.updated = result.updated + 1
    else
        result.blocked = result.blocked + 1
    end
    return true
end

--- Remove a signal the new ones make needless, if it's still as the plan found it and
--- they're all there.
--- @param job BuildJob
--- @param player LuaPlayer
--- @param output BuildOutput
--- @param signal RemovedSignal
local function remove_signal(job, player, output, signal)
    local found = signal_at(job, signal)
    if not found then return end
    for _, connector in pairs(found.get_wire_connectors(false)) do
        if connector.connection_count > 0 then return end
    end
    for _, at in ipairs(signal.instead) do
        if not signal_at(job, at) then return end
    end
    with_undo(job, player, found.type == "entity-ghost" and remove_ghost or output.clear, found)
    job.result.removed = (job.result.removed or 0) + 1
end

--- Remove the plan's needless signals: those standing where track goes before the
--- entities, the others after them.
--- @param job BuildJob
--- @param player LuaPlayer
--- @param output BuildOutput
--- @param first boolean
--- @param budget number
--- @return boolean done, number used
local function step_removals(job, player, output, first, budget)
    local list, used = job.plan.removed_at or {}, 0
    while list[job.cursor] and used < budget do
        local signal = list[job.cursor]
        if (signal.first or false) == first then remove_signal(job, player, output, signal) end
        job.cursor = job.cursor + 1
        used = used + lib.COST.entity
    end
    return list[job.cursor] == nil, used
end

--- Whether a signal can go here: there's room, and a rail (or ghost of one) it belongs to.
--- That one may have been blocked.
--- @param job BuildJob
--- @param name string
--- @param at {x: number, y: number, direction: integer}
--- @return boolean
local function signal_fits(job, name, at)
    if not existing_track.takes_signal(job.surface, job.force, name, at) then return false end
    for _, field in ipairs({ "type", "ghost_type" }) do
        for _, rail in pairs(job.surface.find_entities_filtered { position = { at.x, at.y }, radius = 5, [field] = RAIL_TYPES, force = job.force }) do
            local piece = rail_graph.piece(rail[field], rail.direction --[[@as integer]], rail.position.x, rail.position.y)
            if piece and rail_graph.is_beside(piece, at) then return true end
        end
    end
    return false
end

--- Whether the other signal of a pair stands or can be built: with only one of the two,
--- trains would go only one way. (Super force clears its place, except for what another
--- force has there; up on elevated track nothing is in the way.)
--- @param job BuildJob
--- @param entity PlannedEntity
--- @return boolean
local function twin_fits(job, entity)
    local twin = entity.twin
    if not twin or job.mode == "superforced" or entity.rail_layer == "elevated" then return true end
    local at = { x = entity.position.x + twin.x, y = entity.position.y + twin.y, direction = twin.direction }
    if signal_at(job, at) then return true end
    return signal_fits(job, entity.name, at) or job.mode == "forced" and not hard_obstacle(job, { { at.x - 0.4, at.y - 0.4 }, { at.x + 0.4, at.y + 0.4 } })
end

local function build_entity(job, player, output, entity)
    local surface, force, result = job.surface, job.force, job.result
    if entity.gate and entity.track then
        gate_walls(job, player, output, entity)
    elseif entity.gate then
        if surface.find_entity(entity.gate, entity.position)
            or surface.find_entities_filtered { ghost_name = entity.gate, position = entity.position, limit = 1 }[1] then
            result.existing = result.existing + 1
            return
        end
        local gate = gate_instead(job, entity)
        if gate then
            if own(job, with_undo(job, player, output.create_entity, gate)) then
                result.placed = result.placed + 1
            else
                result.blocked = result.blocked + 1
            end
            return
        end
    end
    local prototype = prototypes.entity[entity.name]
    if not prototype then
        result.blocked = result.blocked + 1
        return
    end
    local area = obstacle_area(prototype, entity)
    -- (an entity is smaller than a chunk: its corners' chunks are all it touches)
    if not generated(surface, math.floor(area.left_top.x), math.floor(area.left_top.y),
            math.ceil(area.right_bottom.x) - 1, math.ceil(area.right_bottom.y) - 1) then
        result.blocked = result.blocked + 1
        return
    end
    local position = entity.position
    if (prototype.type == "rail-signal" or prototype.type == "rail-chain-signal")
        and over_signal(job, player, output, entity, prototype.type) then
        return
    end

    -- Already there: our force's is turned the planned way and given the planned
    -- settings, free and at once in any mode. One that can't be turned so (or
    -- another force's, facing another way) is in the way (the placement check may
    -- not say so: belts can be placed over belts), replaced by super force.
    local planned_type = prototype.type
    local found = planned_there(surface, "name", entity, planned_type)
    if found then
        local ours = found.force == force and not is_own(job, found)
        local turned
        if ours then turned = turn(found, entity, prototype) elseif same_way(found, entity, prototype) then turned = false end
        if turned ~= nil then
            local configured = ours and configure(found, entity, planned_type)
            local reloaded = ours and reload(job, player, found, entity)
            if turned or configured or reloaded then result.updated = result.updated + 1 else result.existing = result.existing + 1 end
            return
        end
        if job.mode ~= "superforced" or is_own(job, found) or found.force ~= force then
            result.blocked = result.blocked + 1
            return
        end
        with_undo(job, player, output.clear, found)
    end
    local ghost = planned_there(surface, "ghost_name", entity, planned_type)
    if ghost then
        local ours = ghost.force == force
        local turned
        if ours then turned = turn(ghost, entity, prototype) elseif same_way(ghost, entity, prototype) then turned = false end
        if turned ~= nil and (not ours or ghost_color_ok(ghost, entity)) then
            local configured = ours and configure(ghost, entity, planned_type)
            configured = (ours and reload(job, player, ghost, entity)) or configured
            local outcome, revived = output.matching_entity_ghost(job, player, ghost, entity)
            if revived then
                own(job, revived)
                if ours then configure(revived, entity, planned_type) end
            end
            if outcome == "existing" and (turned or configured) then outcome = "updated" end
            result[outcome] = result[outcome] + 1
            return
        elseif turned ~= nil then
            -- In another colour, which a ghost doesn't take: a new ghost instead (free).
            with_undo(job, player, remove_ghost, ghost)
        elseif job.mode ~= "superforced" or not ours then
            result.blocked = result.blocked + 1
            return
        else
            with_undo(job, player, remove_ghost, ghost)
        end
    end

    -- Check with the real entity name: with name = "entity-ghost" + inner_name the
    -- engine's manual ghost check rejects free spots next to existing walls (2.1.24).
    -- With forced = true, trees and rocks don't block (they get cleared below).
    -- (Signals clear them in every mode: half a signalled crossing isn't safe.)
    local signal = prototype.type == "rail-signal" or prototype.type == "rail-chain-signal"
    local function placeable()
        if signal then
            return signal_fits(job, entity.name, { x = position.x, y = position.y, direction = entity.direction or 0 })
        end
        return surface.can_place_entity {
            name = entity.name, position = position, direction = entity.direction, force = force,
            build_check_type = defines.build_check_type.manual_ghost, forced = job.mode ~= "normal",
        }
    end
    if not twin_fits(job, entity) then
        result.blocked = result.blocked + 1
        return
    end

    -- Ghosts the game wouldn't let the player place aren't placed in any mode:
    -- surface conditions (rails on a space platform). In the map editor and cheat
    -- mode, anything goes.
    local ghosts = job.output == "ghost"
    if ghosts and not surface_allows(surface, prototype) then
        result.blocked = result.blocked + 1
        return
    end

    -- Cover first, where the ground can't take it (forced: only if nothing that
    -- stays is in the way).
    if job.mode ~= "normal" and entity.rail_layer ~= "elevated" and not IS_ELEVATED[prototype.type] then
        local needs = false
        for _, c in ipairs(cover_cells_of(entity, area)) do
            if cover.entity_needs(prototype, surface.get_tile(c.x, c.y).prototype) then needs = true break end
        end
        if needs then
            if job.mode == "forced" and hard_obstacle(job, area) then
                result.blocked = result.blocked + 1
                return
            end
            if not lay_cover(job, player, output, prototype, entity, area) then
                result.blocked = result.blocked + 1
                return
            end
        end
    end

    if entity.rail_layer == "elevated" then
        -- Up on elevated track: nothing on the ground in the way (and the ground
        -- placement check doesn't know about elevated rails).
    elseif job.mode == "superforced" and not IS_ELEVATED[prototype.type] and not placeable() then
        -- Clear what's in the way: never what this build made, and for track never
        -- other track (the square around a curved rail reaches far past it).
        local track = IS_TRACK[prototype.type]
        for _, other in pairs(surface.find_entities_filtered { area = area }) do
            if other.valid and not is_own(job, other) then
                local kind = other.type == "entity-ghost" and other.ghost_type or other.type
                if track and IS_TRACK[kind] then
                    -- rails over rails
                elseif other.type == "entity-ghost" then
                    -- (only our own force's ghosts)
                    if other.force == force then other.destroy() end
                elseif not IGNORED_IN_THE_WAY[other.type] and not (entity.gate and IS_RAIL[other.type])
                    and (other.force == force or other.force.name == "neutral") then
                    with_undo(job, player, output.clear, other)
                end
            end
        end
        -- With the way cleared (marked for deconstruction), the ghost must still
        -- pass the game's check: tiles it can't stand on, what wasn't cleared
        -- (another force's). Track keeps going over other track.
        if ghosts and not track and not placeable() then
            result.blocked = result.blocked + 1
            return
        end
    elseif job.mode == "normal" then
        if not placeable() then
            result.blocked = result.blocked + 1
            return
        end
        for _, other in pairs(signal and surface.find_entities_filtered { area = area, type = NATURAL } or {}) do
            with_undo(job, player, output.clear, other)
        end
    else
        -- Trees and rocks don't fail the forced check, cliffs do: when only those
        -- are in the way, clear them, then check again.
        local fits = placeable()
        if not fits and hard_obstacle(job, area) then
            result.blocked = result.blocked + 1
            return
        end
        for _, other in pairs(surface.find_entities_filtered { area = area, type = NATURAL }) do
            with_undo(job, player, output.clear, other)
        end
        if not fits and not placeable() then
            result.blocked = result.blocked + 1
            return
        end
    end

    if own(job, with_undo(job, player, output.create_entity, entity)) then
        result.placed = result.placed + 1
    else
        result.blocked = result.blocked + 1
    end
end

--- The pole (or pole ghost) built for a planned entity.
--- @param surface LuaSurface
--- @param entity PlannedEntity
--- @return LuaEntity|nil
local function built_entity(surface, entity)
    return surface.find_entity(entity.name, entity.position)
        or surface.find_entities_filtered { ghost_name = entity.name, position = entity.position, limit = 1 }[1]
end

--- Connect two entities (or ghosts): poles with copper, and red / green wire as asked.
--- @param a LuaEntity
--- @param b LuaEntity
--- @param copper boolean
--- @param red boolean
--- @param green boolean
local function connect(a, b, copper, red, green)
    local ids = {}
    if copper then table.insert(ids, defines.wire_connector_id.pole_copper) end
    if red then table.insert(ids, defines.wire_connector_id.circuit_red) end
    if green then table.insert(ids, defines.wire_connector_id.circuit_green) end
    for _, id in ipairs(ids) do
        local from = a.get_wire_connector(id, true)
        local to = b.get_wire_connector(id, true)
        if from and to then from.connect_to(to, true, defines.wire_origin.player) end
    end
end

--- Wire each pole chain in order along the curve, then the other links (land mines).
--- @param job BuildJob
--- @param budget number
--- @return number used
local function step_wires(job, budget)
    local plan, surface = job.plan, job.surface
    local used, done = wires.step(job, plan, budget, lib.COST.wire,
        function(chain, a, b)
            local x, y = built_entity(surface, plan.entities[a]), built_entity(surface, plan.entities[b])
            if x and y then connect(x, y, true, chain.red, chain.green) end
        end,
        function(link)
            local x, y = built_entity(surface, plan.entities[link.a]), built_entity(surface, plan.entities[link.b])
            if x and y then connect(x, y, false, link.red, link.green) end
        end)
    if done then job.stage = "done" end
    return used
end

--- Do up to about `budget` units of work: tiles, then entities (needless signals before
--- and after them), then wires.
--- @param job BuildJob
--- @param budget number
--- @return boolean done, number used
function lib.step(job, budget)
    local player = game.get_player(job.player_index)
    if not (player and player.valid and job.surface.valid and job.force.valid) then
        -- (the surface or force is gone: nothing to report)
        job.stage, job.aborted = "done", true
        return true, 0
    end
    local output = lib.outputs[job.output]
    local used, plan = 0, job.plan

    if job.stage == "tiles" then
        while job.cursor <= #plan.tiles and used < budget do
            build_tile(job, player, output, plan.tiles[job.cursor])
            job.cursor = job.cursor + 1
            used = used + lib.COST.tile
        end
        with_undo(job, player, output.flush, nil, #job.tile_batch)
        if job.cursor > #plan.tiles then
            job.stage, job.cursor = "clearing", 1
        end
    end
    if job.stage == "clearing" then
        local done, more = step_removals(job, player, output, true, budget - used)
        used = used + more
        if done then job.stage, job.cursor = "entities", 1 end
    end
    if job.stage == "entities" then
        while job.cursor <= #plan.entities and used < budget do
            build_entity(job, player, output, plan.entities[job.cursor])
            job.cursor = job.cursor + 1
            used = used + lib.COST.entity
        end
        if job.cursor > #plan.entities then
            job.stage, job.cursor = "removals", 1
        end
    end
    if job.stage == "removals" then
        local done, more = step_removals(job, player, output, false, budget - used)
        used = used + more
        if done then job.stage, job.cursor = "wires", 1 end
    end
    if job.stage == "wires" and used < budget then
        used = used + step_wires(job, budget - used)
    end
    return job.stage == "done", used
end

return lib
