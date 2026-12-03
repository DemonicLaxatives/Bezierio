--- Every shown preset in one blueprint book, and presets back from such a book
--- (the preset manager's buttons); or the selected preset as a single blueprint
--- like the book's (the preset export window's button). Game-only.
---
--- Exporting is a job spread over ticks (lib.new_job / step / finish, run by
--- jobs.lua as work.book). Each preset gets a blueprint of a slice of what it builds: the preset planned
--- along a short straight line (SLICE_LENGTH tiles; rail ramps left out, a slice
--- has no ends to ramp to), so it shows the layers side by side. Its first entity
--- carries the preset's export string as a `bezierio` tag, as generated
--- blueprints carry theirs (blueprint.lua). A preset that lays only tiles gets a
--- constant combinator beside them to carry it (CARRIER); one that places
--- nothing at all is left out.
---
--- Importing reads that tag from what the player holds: every blueprint in a book
--- (books in books too), or a single blueprint, generated ones included; from the
--- inventory or the blueprint library. The preset bar's import button imports
--- straight away when what's held carries a preset (lib.holds_presets).
local blueprint = require("scripts.build.blueprint")
local curve_lib = require("scripts.curve.curve")
local planner = require("scripts.build.planner")
local presets = require("scripts.presets")
local state = require("scripts.state")

local lib = {}

--- How long the straight line a slice is planned along is, in tiles: one of each
--- spaced entity, a rail piece, and a few cells of the band layers.
lib.SLICE_LENGTH = 2
--- The label of an exported book.
lib.BOOK_LABEL = "Bézierio presets"
--- The description of a preset's blueprint.
lib.NOTE =
"A Bézierio preset. To add it to your presets, hold this blueprint (or its book) and click Bézierio's preset import button (above the layers), or Import from blueprint book in the preset manager."
--- How many entities of a blueprint are looked at for the tag (the first one
--- carries it; a few more in case the blueprint was edited).
lib.TAG_SEARCH = 20
--- How deep books in books are opened.
lib.MAX_DEPTH = 10
--- The entity that carries the tag in a tiles-only slice.
lib.CARRIER = "constant-combinator"

--- A carrier for a slice with tiles but no entities: left of its tiles, in the
--- top row. Nil if the game has no such entity (a mod removed it).
--- @param plan BuildPlan
--- @return PlannedEntity|nil
local function carrier(plan)
    if not prototypes.entity[lib.CARRIER] then return nil end
    local min_x, min_y = math.huge, math.huge
    for _, t in ipairs(plan.tiles) do
        if t.x < min_x then min_x = t.x end
        if t.y < min_y then min_y = t.y end
    end
    return { name = lib.CARRIER, quality = "normal", position = { x = min_x - 0.5, y = min_y + 0.5 }, size = 1, layer = 0 }
end

--- The layers a preset's slice is planned with: a copy, rail ramps off,
--- refreshed from the prototypes.
--- @param preset Preset
--- @return table<integer, Layer>
local function slice_layers(preset)
    local layers = {}
    for idx, layer in pairs(preset.layers) do
        local copy = {}
        for k, v in pairs(layer) do copy[k] = v end
        if copy.ramps then copy.ramps = false end
        layers[idx] = copy
    end
    state.refresh_layers(layers)
    return layers
end

--- @return Curve
local function slice_curve()
    local curve = curve_lib.new()
    curve_lib.append(curve, { x = 0, y = 0.5 })
    curve_lib.append(curve, { x = lib.SLICE_LENGTH, y = 0.5 })
    return curve
end

--- @class PresetBookEntry
--- @field name string
--- @field text string                     # its export string
--- @field layers table<integer, Layer>    # slice_layers

--- @class PresetBookSlice
--- @field label string
--- @field entities BlueprintEntity[]
--- @field tiles Tile[]

--- Exporting, spread over ticks like the other work (jobs.lua: work.book):
--- each shown preset is planned, then its blueprint data collected, a budgeted
--- amount per tick; the last step writes the book into the cursor. Plain data.
--- @class PresetBookJob
--- @field kind "preset_book"
--- @field single boolean|nil         # one preset, as a blueprint instead of a book
--- @field entries PresetBookEntry[]  # the shown presets (or the one), as they were when the button was clicked
--- @field cursor integer             # the entry being worked on
--- @field plan PlannerJob|nil        # its slice being planned
--- @field collect BlueprintJob|nil   # its blueprint data being collected
--- @field slices PresetBookSlice[]
--- @field left_out string[]          # names of the presets that place nothing

--- @param preset Preset
--- @return PresetBookEntry
local function entry(preset)
    return { name = preset.name, text = presets.export(preset), layers = slice_layers(preset) }
end

--- A job exporting every shown preset (not hidden from the drop-down) to a book,
--- or with `single`, the selected preset to a blueprint.
--- @param controller Controller
--- @param single boolean|nil
--- @return PresetBookJob
function lib.new_job(controller, single)
    local entries = {}
    if single then
        entries[1] = entry(controller.presets[controller.ui.preset_index])
    else
        for _, i in ipairs(presets.visible(controller)) do entries[#entries + 1] = entry(controller.presets[i]) end
    end
    return { kind = "preset_book", single = single or nil, entries = entries, cursor = 1, slices = {}, left_out = {} }
end

--- Plan and collect up to about `budget` units of work.
--- @param job PresetBookJob
--- @param budget number
--- @return boolean done, number used
function lib.step(job, budget)
    local used = 0
    while used < budget and job.cursor <= #job.entries do
        local entry = job.entries[job.cursor]
        if not (job.plan or job.collect) then job.plan = planner.new_job(slice_curve(), entry.layers) end
        if job.plan then
            local done, plan_used = planner.step(job.plan, budget - used)
            used = used + plan_used
            if not done then break end
            local plan = job.plan.plan
            job.plan = nil
            if #plan.entities == 0 then
                local entity = #plan.tiles > 0 and carrier(plan)
                if entity then plan.entities[1] = entity end
            end
            if #plan.entities > 0 then
                job.collect = blueprint.new_job(nil, plan, entry.name, { preset = entry.text })
            else
                job.left_out[#job.left_out + 1] = entry.name
                job.cursor = job.cursor + 1
            end
        end
        if job.collect and used < budget then
            used = used + blueprint.step_collect(job.collect, budget - used)
            if job.collect.stage ~= "write" then break end
            local c = job.collect
            job.slices[#job.slices + 1] = { label = c.label, entities = c.entities, tiles = c.tiles }
            job.collect = nil
            job.cursor = job.cursor + 1
        end
    end
    return job.cursor > #job.entries, used
end

--- A single preset's blueprint into the player's cursor.
--- @param player LuaPlayer
--- @param job PresetBookJob
local function finish_single(player, job)
    local slice = job.slices[1]
    if not slice then
        player.print({ "bezierio-message.preset-blueprint-empty", job.entries[1].name })
        return
    end
    local stack = player.cursor_stack
    if not (player.clear_cursor() and stack and stack.set_stack { name = "blueprint", count = 1 }) then
        player.print({ "bezierio-message.preset-blueprint-cursor" })
        return
    end
    blueprint.fill(stack, slice, false)
    stack.blueprint_description = lib.NOTE
    player.print({ "bezierio-message.preset-blueprint-exported", job.entries[1].name })
end

--- Write a finished job's book (or blueprint) into the player's cursor, and say
--- how it went.
--- @param player LuaPlayer
--- @param job PresetBookJob
function lib.finish(player, job)
    if job.single then return finish_single(player, job) end
    if #job.left_out > 0 then
        player.print({ "bezierio-message.preset-book-left-out", table.concat(job.left_out, ", ") })
    end
    if #job.slices == 0 then
        player.print({ "bezierio-message.preset-book-empty" })
        return
    end
    local stack = player.cursor_stack
    if not (player.clear_cursor() and stack and stack.set_stack { name = "blueprint-book", count = 1 }) then
        player.print({ "bezierio-message.preset-book-cursor" })
        return
    end
    stack.label = lib.BOOK_LABEL
    local book = stack.get_inventory(defines.inventory.item_main) --[[@as LuaInventory]]
    local scratch = game.create_inventory(1)
    for _, slice in ipairs(job.slices) do
        local item = scratch[1]
        item.set_stack { name = "blueprint", count = 1 }
        blueprint.fill(item, slice, false)
        item.blueprint_description = lib.NOTE
        book.insert(item)
        item.clear()
    end
    scratch.destroy()
    player.print({ "bezierio-message.preset-book-exported", #job.slices })
end

--- The preset export string a blueprint carries, if any.
--- @param bp LuaItemStack|LuaRecord
--- @return string|nil
local function preset_tag(bp)
    if not bp.is_blueprint_setup() then return nil end
    for i = 1, math.min(bp.get_blueprint_entity_count(), lib.TAG_SEARCH) do
        local tag = bp.get_blueprint_entity_tag(i, "bezierio")
        if type(tag) == "table" and type(tag.preset) == "string" then return tag.preset end
    end
    return nil
end

--- The blueprints in an item or library record: itself, or a book's, in order.
--- @param item LuaItemStack|LuaRecord
--- @param out (LuaItemStack|LuaRecord)[]
--- @param depth integer
local function blueprints_in(item, out, depth)
    if depth > lib.MAX_DEPTH then return end
    if item.object_name == "LuaRecord" then
        if item.type == "blueprint" then
            out[#out + 1] = item
        elseif item.type == "blueprint-book" then
            local contents = item.contents
            for i = 1, item.contents_size or 0 do
                if contents[i] then blueprints_in(contents[i], out, depth + 1) end
            end
        end
        return
    end
    if not item.valid_for_read then return end
    if item.is_blueprint then
        out[#out + 1] = item
    elseif item.is_blueprint_book then
        local inventory = item.get_inventory(defines.inventory.item_main)
        if not inventory then return end
        for i = 1, #inventory do blueprints_in(inventory[i], out, depth + 1) end
    end
end

--- What the player holds: a blueprint or book in the cursor, or one from the
--- blueprint library.
--- @param player LuaPlayer
--- @return LuaItemStack|LuaRecord|nil
local function held(player)
    local stack = player.cursor_stack
    if stack and stack.valid_for_read then return stack end
    local record = player.cursor_record
    if record and record.valid then return record end
    return nil
end

--- Whether what the player holds carries a preset (a blueprint of one, a book of
--- them, a generated blueprint).
--- @param player LuaPlayer
--- @return boolean
function lib.holds_presets(player)
    local item = held(player)
    if not item then return false end
    local list = {}
    blueprints_in(item, list, 0)
    for _, bp in ipairs(list) do
        if preset_tag(bp) then return true end
    end
    return false
end

--- @class PresetBookImport
--- @field imported integer
--- @field missing string[]   # items the imported presets use that this game doesn't have
--- @field error string|nil   # an error key suffix: nothing held, no presets in it, or the first refusal
--- @field full boolean|nil   # stopped at the preset limit

--- Add every preset the held book or blueprint carries (the last one added is
--- selected).
--- @param player LuaPlayer
--- @return PresetBookImport
function lib.import(player)
    local result = { imported = 0, missing = {} }
    local item = held(player)
    if not item then
        result.error = "preset-book-none"
        return result
    end
    local list = {}
    blueprints_in(item, list, 0)
    if #list == 0 then
        result.error = "preset-book-none"
        return result
    end
    local controller = state.get(player.index)
    local seen_missing = {}
    local found = false
    for _, bp in ipairs(list) do
        local text = preset_tag(bp)
        if text then
            found = true
            local ok, info = presets.import(controller, text)
            if ok then
                result.imported = result.imported + 1
                for _, name in ipairs(info --[[@as string[] ]]) do
                    if not seen_missing[name] then
                        seen_missing[name] = true
                        result.missing[#result.missing + 1] = name
                    end
                end
            elseif info == "too-many" then
                result.full = true
                break
            elseif not result.error then
                result.error = "preset-" .. info
            end
        end
    end
    if not found then result.error = "preset-book-no-data" end
    return result
end

return lib
