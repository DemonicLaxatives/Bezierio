--- Turns a finished plan into a blueprint in the player's cursor, as a resumable
--- job: the blueprint data is collected a budgeted amount per tick, and the last
--- step writes it into the cursor.
---
--- With a source, the blueprint carries the curve and preset it was made from:
--- tags on its first entity (a description holds at most 500 characters), and a
--- note in the description; the Load button reads them back (gui/control.lua).
---
--- The blueprint uses absolute snapping with a grid the size of the build, offset
--- so that it snaps exactly onto where the plan was previewed (and stamps further
--- copies end to end). With track, the grid keeps to the 2x2 rail grid: its corner
--- on an even tile and its size even (up to a tile more each way).
---
--- `step_collect` runs the stages before writing (for data not meant for the
--- cursor), and `fill` writes the result into any blueprint item (the preset and
--- drawing books: preset_book.lua).
local wires = require("scripts.build.wires")
local insert_plan = require("scripts.build.insert_plan")

local lib = {}

--- The description of a blueprint that carries its curve and preset.
lib.NOTE =
"Made with Bézierio. To get its curve and preset back, hold this blueprint and click Load from generated blueprint in the Bézierio window."

--- Work units per item, for budgeting.
lib.COST = { entity = 1, tile = 1, wire = 1, write = 0.5 }

--- @class BlueprintSource
--- @field curve string|nil  # curve export string (not in a preset book's blueprints)
--- @field preset string     # preset export string

--- @class BlueprintJob: WireWalk
--- @field kind "blueprint"
--- @field player_index integer|nil  # (nil: collected, not for a cursor)
--- @field plan BuildPlan
--- @field label string
--- @field source BlueprintSource|nil
--- @field stage "bounds"|"entities"|"tiles"|"wires"|"write"|"done"
--- @field cursor integer
--- @field min_x number|nil                    # bounds: the plan's extent
--- @field min_y number|nil
--- @field max_x number|nil
--- @field max_y number|nil
--- @field rail_grid boolean|nil               # it holds track: its grid on the 2x2 rail grid
--- @field origin {x: integer, y: integer}|nil   # world position of blueprint (0, 0)
--- @field size {x: integer, y: integer}|nil
--- @field entities BlueprintEntity[]
--- @field tiles Tile[]
--- @field result {entities: integer, tiles: integer}|nil
--- @field error string|nil                     # locale key suffix, when it couldn't be written

--- @param player LuaPlayer|nil
--- @param plan BuildPlan  # must be done
--- @param label string
--- @param source BlueprintSource|nil
--- @return BlueprintJob
function lib.new_job(player, plan, label, source)
    local chain_keys = wires.chain_keys(plan)
    return {
        kind = "blueprint",
        player_index = player and player.index,
        plan = plan,
        label = label,
        source = source,
        stage = "bounds",
        cursor = 1,
        chain_keys = chain_keys,
        chain_cursor = 1,
        entities = {},
        tiles = {},
        min_x = math.huge,
        min_y = math.huge,
        max_x = -math.huge,
        max_y = -math.huge,
    }
end

--- How many of the plan's entities go in: not signals beside track that's only on the
--- map (they come last).
--- @param plan BuildPlan
--- @return integer
local function own_entities(plan) return plan.foreign_from and plan.foreign_from - 1 or #plan.entities end

--- @param job BlueprintJob
--- @return number
function lib.progress(job)
    local plan = job.plan
    local total = 2 * (own_entities(plan) + #plan.tiles)
    if total == 0 then return 1 end
    local done = 0
    if job.stage == "bounds" then
        done = job.cursor - 1
    elseif job.stage == "entities" then
        done = own_entities(plan) + #plan.tiles + job.cursor - 1
    elseif job.stage == "tiles" then
        done = 2 * own_entities(plan) + #plan.tiles + job.cursor - 1
    else
        done = total
    end
    return math.min(1, done / total)
end

--- @param job BlueprintJob
local function grow(job, x1, y1, x2, y2)
    if x1 < job.min_x then job.min_x = x1 end
    if y1 < job.min_y then job.min_y = y1 end
    if x2 > job.max_x then job.max_x = x2 end
    if y2 > job.max_y then job.max_y = y2 end
end

--- The bounding box of everything planned (entities, then tiles, one item each).
--- @param job BlueprintJob
--- @param budget number
--- @return number used
local function step_bounds(job, budget)
    local plan, used = job.plan, 0
    local n_entities = own_entities(plan)
    local total = n_entities + #plan.tiles
    while job.cursor <= total and used < budget do
        local i = job.cursor
        if i <= n_entities then
            local e = plan.entities[i]
            local half = e.size / 2
            grow(job, e.position.x - half, e.position.y - half, e.position.x + half, e.position.y + half)
            if e.track then job.rail_grid = true end
        else
            local t = plan.tiles[i - n_entities]
            grow(job, t.x, t.y, t.x + 1, t.y + 1)
        end
        job.cursor = i + 1
        used = used + lib.COST.entity
    end
    if job.cursor > total then
        local ox, oy = math.floor(job.min_x), math.floor(job.min_y)
        local sx, sy = math.max(1, math.ceil(job.max_x) - ox), math.max(1, math.ceil(job.max_y) - oy)
        if job.rail_grid then
            -- Track lies on a 2x2 grid: the blueprint's grid has to as well (the
            -- game rounds an odd grid size up, and its blueprint window refuses an
            -- odd grid position: "need to be either all even or all odd"). So
            -- the corner goes to an even tile and the size up to an even one.
            local ex, ey = ox % 2, oy % 2
            ox, oy = ox - ex, oy - ey
            sx, sy = sx + ex, sy + ey
            sx, sy = sx + sx % 2, sy + sy % 2
        end
        job.origin = { x = ox, y = oy }
        job.size = { x = sx, y = sy }
        job.stage, job.cursor = "entities", 1
    end
    return used
end

--- @param job BlueprintJob
--- @param budget number
--- @return number used
local function step_entities(job, budget)
    local plan, used, origin = job.plan, 0, job.origin
    while job.cursor <= own_entities(plan) and used < budget do
        local i = job.cursor
        local e = plan.entities[i]
        local entry = {
            entity_number = i,
            name = e.name,
            position = { x = e.position.x - origin.x, y = e.position.y - origin.y },
            quality = (e.quality and e.quality ~= "normal") and e.quality or nil,
            direction = (e.direction and e.direction ~= 0) and e.direction or nil,
            color = e.color,
            always_on = e.always_on,
            artillery_auto_targeting = e.auto_targeting,
            type = e.belt_type,
            rail_layer = e.rail_layer,
            -- the curve and preset, for loading them back
            tags = (i == 1 and job.source) and { bezierio = { curve = job.source.curve, preset = job.source.preset } } or
                nil,
        }
        if e.priority_targets then
            local list = {}
            for k, name in ipairs(e.priority_targets) do list[k] = { index = k, name = name } end
            entry["priority-list"] = list
            entry["ignore-unprioritised"] = e.ignore_unprioritised == true or nil
        end
        if e.ammo then entry.items = insert_plan.ammo(e.name, e.ammo) end
        job.entities[i] = entry
        job.cursor = i + 1
        used = used + lib.COST.entity
    end
    if job.cursor > own_entities(plan) then job.stage, job.cursor = "tiles", 1 end
    return used
end

--- @param job BlueprintJob
--- @param budget number
--- @return number used
local function step_tiles(job, budget)
    local plan, used, origin = job.plan, 0, job.origin
    while job.cursor <= #plan.tiles and used < budget do
        local t = plan.tiles[job.cursor]
        job.tiles[job.cursor] = { name = t.name, position = { x = t.x - origin.x, y = t.y - origin.y } }
        job.cursor = job.cursor + 1
        used = used + lib.COST.tile
    end
    if job.cursor > #plan.tiles then job.stage, job.cursor = "wires", 1 end
    return used
end

--- Pole chains: copper between consecutive poles, red and green too if asked.
--- @param job BlueprintJob
--- @param budget number
--- @return number used
local function step_wires(job, budget)
    local ids = defines.wire_connector_id
    local function add(a, b, id)
        local source = job.entities[a]
        source.wires = source.wires or {}
        table.insert(source.wires, { a, id, b, id })
    end
    local used, done = wires.step(job, job.plan, budget, lib.COST.wire,
        function(chain, a, b)
            add(a, b, ids.pole_copper)
            if chain.red then add(a, b, ids.circuit_red) end
            if chain.green then add(a, b, ids.circuit_green) end
        end,
        function(link)
            if link.red then add(link.a, link.b, ids.circuit_red) end
            if link.green then add(link.a, link.b, ids.circuit_green) end
        end)
    if done then job.stage = "write" end
    return used
end

--- Write collected data into a blueprint item (the cursor's, a book's, ...).
--- @param stack LuaItemStack
--- @param job BlueprintJob  # collected (stage "write" or later)
--- @param snap boolean  # absolute snapping onto where the plan lies
function lib.fill(stack, job, snap)
    stack.set_blueprint_entities(job.entities, false)
    stack.set_blueprint_tiles(job.tiles)
    stack.label = job.label
    stack.preview_icons = stack.default_icons
    if snap then
        local size, origin = job.size, job.origin
        stack.blueprint_snap_to_grid = { x = size.x, y = size.y }
        stack.blueprint_absolute_snapping = true
        stack.blueprint_position_relative_to_grid = { x = origin.x % size.x, y = origin.y % size.y }
    end
end

--- Put the blueprint in the cursor. One engine call for the whole blueprint.
--- @param job BlueprintJob
--- @param player LuaPlayer
--- @return number used
local function write(job, player)
    job.stage = "done"
    job.result = { entities = #job.entities, tiles = #job.tiles }
    if #job.entities == 0 and #job.tiles == 0 then
        job.error = "blueprint-empty"
        return 0
    end
    if not player.clear_cursor() then
        job.error = "blueprint-cursor"
        return 0
    end
    local stack = player.cursor_stack
    if not (stack and stack.set_stack { name = "blueprint", count = 1 }) then
        job.error = "blueprint-cursor"
        return 0
    end
    lib.fill(stack, job, true)
    if job.source and job.result.entities > 0 then stack.blueprint_description = lib.NOTE end
    -- The data now lives in the item; don't keep a second copy in storage.
    job.entities, job.tiles = {}, {}
    return (job.result.entities + job.result.tiles) * lib.COST.write
end

--- The stages before writing, up to about `budget` units of work; done when the
--- job's stage is "write".
--- @param job BlueprintJob
--- @param budget number
--- @return number used
local function step_collect(job, budget)
    local used = 0
    if job.stage == "bounds" then used = used + step_bounds(job, budget) end
    if job.stage == "entities" and used < budget then used = used + step_entities(job, budget - used) end
    if job.stage == "tiles" and used < budget then used = used + step_tiles(job, budget - used) end
    if job.stage == "wires" and used < budget then used = used + step_wires(job, budget - used) end
    return used
end

--- Do up to about `budget` units of work.
--- @param job BlueprintJob
--- @param budget number
--- @return boolean done, number used
function lib.step(job, budget)
    local player = job.player_index and game.get_player(job.player_index)
    if not (player and player.valid) then
        job.stage = "done"
        return true, 0
    end
    local used = step_collect(job, budget)
    if job.stage == "write" and used < budget then used = used + write(job, player) end
    return job.stage == "done", used
end
lib.step_collect = step_collect

return lib
