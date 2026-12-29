--- Output: ghosts for robots (or the player) to build. Obstacles are marked for
--- deconstruction.
local insert_plan = require("scripts.build.insert_plan")

--- @type BuildOutput
return {
    name = "ghost",

    matching_tile_ghost = function(job, player, ghost)
        return "existing"
    end,

    place_tile = function(job, player, tile, undo_index)
        job.surface.create_entity {
            name = "tile-ghost", inner_name = tile.name, position = { x = tile.x + 0.5, y = tile.y + 0.5 },
            force = job.force, player = player, raise_built = true, undo_index = undo_index,
        }
    end,

    flush = function(job, player, undo_index) end,

    -- (an entity ghost may stand on a tile ghost: robots lay the cover first)
    place_cover = function(job, player, cell, undo_index)
        job.surface.create_entity {
            name = "tile-ghost", inner_name = cell.tile, position = { x = cell.x + 0.5, y = cell.y + 0.5 },
            force = job.force, player = player, raise_built = true, undo_index = undo_index,
        }
    end,

    matching_entity_ghost = function(job, player, ghost, entity)
        return "existing"
    end,

    clear = function(job, player, obstacle, undo_index)
        obstacle.order_deconstruction(job.force, player, undo_index)
    end,

    upgrade = function(job, player, target, undo_index, name)
        return target.order_upgrade { target = name, force = job.force, player = player, undo_index = undo_index }
    end,

    create_entity = function(job, player, entity, undo_index)
        local ghost = job.surface.create_entity {
            name = "entity-ghost", inner_name = entity.name, position = entity.position, quality = entity.quality,
            direction = entity.direction --[[@as defines.direction?]], color = entity.color, always_on = entity.always_on, type = entity.belt_type,
            artillery_auto_targeting = entity.auto_targeting,
            rail_layer = entity.rail_layer and defines.rail_layer[entity.rail_layer] or nil,
            -- (a ghost's colour can't be read back: the tag says it, for building over it, executor.lua)
            tags = entity.color and { bezierio_color = { r = entity.color.r, g = entity.color.g, b = entity.color.b } } or nil,
            force = job.force, player = player, raise_built = true, undo_index = undo_index,
        }
        -- (raise_built: another mod may have removed it already)
        if not (ghost and ghost.valid) then return nil end
        -- Targeting priorities: ghosts keep them, and so does the turret built from one.
        if entity.priority_targets then
            for i, name in ipairs(entity.priority_targets) do ghost.set_priority_target(i, name) end
            ghost.ignore_unprioritised_targets = entity.ignore_unprioritised == true
        end
        -- Ammo arrives with the robots that build it.
        if entity.ammo then ghost.insert_plan = insert_plan.ammo(entity.name, entity.ammo) end
        return ghost
    end,
}
