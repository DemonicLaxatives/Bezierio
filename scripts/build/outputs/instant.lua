--- Output: real entities and tiles, straight away (map editor, cheat mode).
--- Obstacles are removed; existing ghosts on the curve are revived.

--- Turret priorities and ammo, as planned.
--- @param built LuaEntity
--- @param entity PlannedEntity
local function finish(built, entity)
    if entity.priority_targets then
        for i, name in ipairs(entity.priority_targets) do built.set_priority_target(i, name) end
        built.ignore_unprioritised_targets = entity.ignore_unprioritised == true
    end
    if entity.ammo then
        local ammo = entity.ammo
        built.insert { name = ammo.name, quality = ammo.quality, count = ammo.count }
    end
end

--- Move the characters standing on a ghost to the nearest free spot outside it,
--- as building a new entity does (create_entity's move_stuck_players; reviving a
--- ghost has no such option and fails instead).
--- @param ghost LuaEntity
--- @return boolean  # someone was moved
local function move_characters_off(ghost)
    local surface, box = ghost.surface, ghost.bounding_box
    local l, t, r, b = box.left_top.x, box.left_top.y, box.right_bottom.x, box.right_bottom.y
    local moved = false
    for _, character in pairs(surface.find_entities_filtered { type = "character", area = box }) do
        local p = character.position
        local best, best_d
        -- (searched from just past each side; a ghost doesn't collide, so a spot
        -- found inside it is no good)
        for _, from in ipairs({ { x = l - 1, y = p.y }, { x = r + 1, y = p.y }, { x = p.x, y = t - 1 }, { x = p.x, y = b + 1 } }) do
            local spot = surface.find_non_colliding_position("character", from, 8, 0.25)
            if spot and not (spot.x > l - 0.5 and spot.x < r + 0.5 and spot.y > t - 0.5 and spot.y < b + 0.5) then
                local d = (spot.x - p.x) ^ 2 + (spot.y - p.y) ^ 2
                if not best_d or d < best_d then best, best_d = spot, d end
            end
        end
        if best and character.teleport(best) then moved = true end
    end
    return moved
end

--- @type BuildOutput
return {
    name = "instant",

    matching_tile_ghost = function(job, player, ghost)
        ghost.destroy()
        return nil -- carry on and set the tile
    end,

    place_tile = function(job, player, tile, undo_index)
        table.insert(job.tile_batch, { name = tile.name, position = { x = tile.x, y = tile.y } })
    end,

    flush = function(job, player, undo_index)
        if #job.tile_batch > 0 then
            job.surface.set_tiles(job.tile_batch, true, "abort_on_collision", true, true, player, undo_index)
            job.tile_batch = {}
        end
    end,

    -- At once, not batched: what goes on it is checked against it right after.
    place_cover = function(job, player, cell, undo_index)
        job.surface.set_tiles({ { name = cell.tile, position = { x = cell.x, y = cell.y } } },
            true, "abort_on_collision", true, true, player, undo_index)
    end,

    matching_entity_ghost = function(job, player, ghost, entity)
        local _, revived, proxy = ghost.revive { raise_revive = true }
        -- (a character in the way: moved aside, then again)
        if not revived and ghost.valid and move_characters_off(ghost) then
            _, revived, proxy = ghost.revive { raise_revive = true }
        end
        -- (raise_revive: another mod may have removed it already)
        if not (revived and revived.valid) then return "existing" end
        -- The ghost's item request (our ammo, from a ghost build) is filled here.
        if entity.ammo and proxy and proxy.valid then proxy.destroy() end
        finish(revived, entity)
        return "placed", revived
    end,

    clear = function(job, player, obstacle, undo_index)
        obstacle.destroy { raise_destroy = true, player = player, undo_index = undo_index }
    end,

    upgrade = function(job, player, target, undo_index, name)
        return job.surface.create_entity {
            name = name, position = target.position, direction = target.direction, rail_layer = target.rail_layer, quality = target.quality,
            force = job.force, player = player, fast_replace = true, spill = false, raise_built = true, undo_index = undo_index,
        } ~= nil
    end,

    create_entity = function(job, player, entity, undo_index)
        local built = job.surface.create_entity {
            name = entity.name, position = entity.position, quality = entity.quality,
            direction = entity.direction --[[@as defines.direction?]], color = entity.color, always_on = entity.always_on, type = entity.belt_type,
            artillery_auto_targeting = entity.auto_targeting,
            rail_layer = entity.rail_layer and defines.rail_layer[entity.rail_layer] or nil,
            force = job.force, player = player, raise_built = true, move_stuck_players = true,
            undo_index = undo_index,
        }
        -- (raise_built: another mod may have removed it already)
        if not (built and built.valid) then return nil end
        finish(built, entity)
        return built
    end,
}
