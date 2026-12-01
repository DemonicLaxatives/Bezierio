--- Insert plans (BlueprintInsertPlan, as ghosts, item request proxies and blueprints
--- take them): items for an inventory, spread over its stacks, at most a stack
--- each. A single stack can't take more, and a turret's ammo count may fill several.
local lib = {}

--- How many of an item a stack of an entity's inventory holds: the item's stack
--- size, but for artillery its ammo_stack_limit (15 shells, which stack to 1).
--- @param entity_name string|nil
--- @param item_name string
--- @return integer
function lib.stack_size(entity_name, item_name)
    local entity = entity_name and prototypes.entity[entity_name]
    if entity and (entity.type == "artillery-turret" or entity.type == "artillery-wagon") then
        return entity.ammo_stack_limit
    end
    local item = prototypes.item[item_name]
    return item and item.stack_size or 1
end

--- `count` of an item into an inventory, stack by stack from the first, at most
--- `stack_size` each. With `rooms`, the room left in each stack (1-based; 0: none)
--- and nothing beyond them; without, every stack is empty and there are as many
--- as needed.
--- @param name string
--- @param quality string
--- @param inventory defines.inventory
--- @param count integer
--- @param stack_size integer
--- @param rooms integer[]|nil
--- @return BlueprintInsertPlan[]  # empty when nothing goes in
function lib.spread(name, quality, inventory, count, stack_size, rooms)
    local places = {}
    local stack = 0
    while count > 0 do
        local room = stack_size
        if rooms then
            if stack >= #rooms then break end
            room = math.min(stack_size, rooms[stack + 1])
        end
        if room > 0 then
            local n = math.min(room, count)
            places[#places + 1] = { inventory = inventory, stack = stack, count = n }
            count = count - n
        end
        stack = stack + 1
    end
    if #places == 0 then return {} end
    return { { id = { name = name, quality = quality }, items = { in_inventory = places } } }
end

--- A planned entity's ammo as an insert plan.
--- @param entity_name string  # the turret
--- @param ammo {name: string, quality: string, count: integer, inventory: string}
--- @return BlueprintInsertPlan[]
function lib.ammo(entity_name, ammo)
    return lib.spread(ammo.name, ammo.quality, defines.inventory[ammo.inventory], ammo.count, lib.stack_size(entity_name, ammo.name))
end

return lib
