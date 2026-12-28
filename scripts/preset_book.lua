--- Presets in a blueprint book, their folders as books in it, and back
--- (the preset manager's buttons); or the selected preset as a single blueprint
--- like the book's (the preset export window's button). And drawings in a book,
--- their folders as books in it, and back (the drawing manager's). Game-only.
---
--- Exporting is a job spread over ticks (lib.new_job or new_drawings_job / start /
--- step / finish, run by jobs.lua as work.book): each blueprint is made in an
--- inventory of the job's own, the last step puts them in a book. Each preset gets a blueprint of a slice of what it builds: the preset planned
--- along a short straight line (SLICE_LENGTH tiles; rail ramps left out, a slice
--- has no ends to ramp to), so it shows the layers side by side. Its first entity
--- carries the preset's export string as a `bezierio` tag, as generated
--- blueprints carry theirs (blueprint.lua). A preset that lays only tiles gets a
--- constant combinator beside them to carry it (CARRIER); one that places
--- nothing at all is left out. A drawing's blueprint is all it builds, snapping onto
--- where it was drawn, with the curve and the preset in its tag, like a generated one.
---
--- Importing reads that tag from what the player holds: every blueprint in a book
--- (books in books too), or a single blueprint, generated ones included; from the
--- inventory or the blueprint library. The preset bar's import button imports
--- straight away when what's held carries a preset (lib.import finds none:
--- the import window instead). Both are read into the same data as their export
--- strings hold (read; presets.import_data, drawings.from_data).
local util = require("__core__/lualib/util")
local blueprint = require("scripts.build.blueprint")
local curve_lib = require("scripts.curve.curve")
local drawings = require("scripts.drawings")
local export_string = require("scripts.export_string")
local planner = require("scripts.build.planner")
local presets = require("scripts.presets")
local state = require("scripts.state")

local lib = {}

--- How long the straight line a slice is planned along is, in tiles: one of each
--- spaced entity, a rail piece, and a few cells of the band layers.
lib.SLICE_LENGTH = 2
--- The label of an exported book.
lib.BOOK_LABEL = "Bézierio presets"
--- ... of drawings, when it stands for no folder: all of them, or a single one.
lib.DRAWINGS_LABEL = "Bézierio drawings"
--- The description of a preset's blueprint.
lib.NOTE =
"A Bézierio preset. To add it to your presets, hold this blueprint (or its book) and click Bézierio's preset import button (above the layers), or Import from blueprint book in the preset manager."
--- The description of a drawing's blueprint in a book.
lib.DRAWING_NOTE =
"A Bézierio drawing. To get it back, hold this blueprint (or its book) and click Import from blueprint book in Bézierio's drawing manager."
--- How many entities of a blueprint are looked at for the tag (the first one
--- carries it; a few more in case the blueprint was edited).
lib.TAG_SEARCH = 20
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
--- @field source BlueprintSource          # export strings, for its tag
--- @field layers table<integer, Layer>    # slice_layers, or a copy of the drawing's
--- @field curve Curve|nil                 # a drawing's (nil: a preset's slice)
--- @field follow integer|nil              # a drawing's preset's (presets.follow; a slice is too short for it)

--- A book's contents: books in it (folders), and blueprints (entries).
--- @class PresetBookNode
--- @field label string|nil
--- @field children PresetBookNode[]|nil  # a book
--- @field entry integer|nil              # a blueprint: its place in the job's entries

--- Exporting, spread over ticks like the other work (jobs.lua: work.book):
--- each entry is planned, its blueprint data collected and written into a
--- blueprint, a budgeted amount per tick; the last step puts the book into the
--- cursor.
--- @class PresetBookJob
--- @field kind "preset_book"
--- @field single boolean|nil         # one preset, as a blueprint instead of a book
--- @field tree PresetBookNode        # the book
--- @field drawings boolean|nil       # a book of drawings, not presets
--- @field entries PresetBookEntry[]  # as they were when the button was clicked
--- @field cursor integer             # the entry being worked on
--- @field plan PlannerJob|nil        # its plan being made
--- @field collect BlueprintJob|nil   # its blueprint data being collected
--- @field items LuaInventory|nil     # the blueprints made, by entry (lib.discard destroys it)
--- @field made integer               # how many
--- @field left_out string[]          # names of the entries that place nothing

--- @param preset Preset
--- @return PresetBookEntry
local function entry(preset)
    return { name = preset.name, source = { preset = presets.export(preset) }, layers = slice_layers(preset) }
end

--- @param entries PresetBookEntry[]
--- @param tree PresetBookNode
--- @return PresetBookJob
local function job_of(entries, tree)
    return { kind = "preset_book", entries = entries, tree = tree, cursor = 1, made = 0, left_out = {} }
end

--- A job exporting a node of the presets' tree to a book: everything in it that's
--- shown, or a preset itself.
--- @param controller Controller
--- @param id integer
--- @return PresetBookJob
function lib.new_job(controller, id)
    local entries = {}
    --- @param node PresetNode
    --- @return PresetBookNode|nil
    local function tree_of(node)
        if not node.children then
            entries[#entries + 1] = entry(node --[[@as Preset]])
            return { entry = #entries }
        end
        local children = {}
        for _, child in ipairs(node.children) do
            local inner = controller.preset_nodes[child]
            if not inner.hidden then children[#children + 1] = tree_of(inner) end
        end
        return (children[1] or node.id == id) and { label = node.name, children = children } or nil
    end
    local node = controller.preset_nodes[id]
    local tree = tree_of(node) --[[@as PresetBookNode]]
    if not tree.children then tree = { children = { tree } } end
    if id == presets.ROOT or not node.children then tree.label = lib.BOOK_LABEL end
    return job_of(entries, tree)
end

--- A job exporting the selected preset to a blueprint.
--- @param controller Controller
--- @return PresetBookJob
function lib.new_single_job(controller)
    local job = job_of({ entry(presets.selected(controller)) }, { children = { { entry = 1 } } })
    job.single = true
    return job
end

--- A job exporting a node of the drawings' tree, with everything in it, to a book.
--- @param controller Controller
--- @param id integer
--- @return PresetBookJob
function lib.new_drawings_job(controller, id)
    local entries, left_out, copies = {}, {}, {}
    --- @param node DrawingNode
    --- @return PresetBookNode|nil
    local function tree_of(node)
        if node.children then
            local children = {}
            for _, child in ipairs(node.children) do children[#children + 1] = tree_of(controller.nodes[child]) end
            return { label = node.name, children = children }
        end
        local d = node --[[@as Drawing]]
        if not curve_lib.is_drawable(d.curve) then
            left_out[#left_out + 1] = d.name
            return nil
        end
        -- (a preset's layers and string once, for all drawings using it)
        local copy = copies[d.preset]
        if not copy then
            copy = { layers = util.table.deepcopy(d.preset.layers), text = presets.export(d.preset) }
            state.refresh_layers(copy.layers)
            copies[d.preset] = copy
        end
        entries[#entries + 1] = { name = d.name, layers = copy.layers, follow = presets.follow(d.preset), curve = util.table.deepcopy(d.curve),
            source = { curve = export_string.encode(curve_lib.to_data(d.curve)), preset = copy.text } }
        return { entry = #entries }
    end
    local node = controller.nodes[id]
    local tree = tree_of(node) or { children = {} }
    if not tree.children then tree = { children = { tree } } end
    if id == drawings.ROOT or not node.children then tree.label = lib.DRAWINGS_LABEL end
    local job = job_of(entries, tree)
    job.drawings, job.left_out = true, left_out
    return job
end

--- Run a job from the next tick on, in place of the one under way.
--- @param controller Controller
--- @param job PresetBookJob
function lib.start(controller, job)
    if controller.work.book then lib.discard(controller.work.book) end
    controller.work.book = job
end

--- Destroy what a job made so far.
--- @param job PresetBookJob
function lib.discard(job)
    if job.items and job.items.valid then job.items.destroy() end
    job.items = nil
end

--- Plan and collect up to about `budget` units of work.
--- @param job PresetBookJob
--- @param budget number
--- @return boolean done, number used
function lib.step(job, budget)
    local used = 0
    while used < budget and job.cursor <= #job.entries do
        local entry = job.entries[job.cursor]
        if not (job.plan or job.collect) then job.plan = planner.new_job(entry.curve or slice_curve(), entry.layers, entry.follow) end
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
                job.collect = blueprint.new_job(nil, plan, entry.name, entry.source)
            else
                job.left_out[#job.left_out + 1] = entry.name
                job.cursor = job.cursor + 1
            end
        end
        if job.collect and used < budget then
            used = used + blueprint.step_collect(job.collect, budget - used)
            if job.collect.stage ~= "write" then break end
            local data = job.collect --[[@as BlueprintJob]]
            job.items = job.items or game.create_inventory(#job.entries)
            local item = job.items[job.cursor]
            item.set_stack { name = "blueprint", count = 1 }
            blueprint.fill(item, data, entry.curve ~= nil)
            item.blueprint_description = entry.curve and lib.DRAWING_NOTE or lib.NOTE
            used = used + (#data.entities + #data.tiles) * blueprint.COST.write
            job.made, job.collect = job.made + 1, nil
            job.cursor = job.cursor + 1
        end
    end
    return job.cursor > #job.entries, used
end

--- Share of the work done, 0..1, for progress display.
--- @param job PresetBookJob
--- @return number
function lib.progress(job)
    local within = job.collect and 0.8 or job.plan and 0.8 * planner.progress(job.plan) or 0
    return (job.cursor - 1 + within) / math.max(1, #job.entries)
end

--- A single preset's blueprint into the player's cursor.
--- @param player LuaPlayer
--- @param job PresetBookJob
local function finish_single(player, job)
    if job.made == 0 then
        player.print({ "bezierio-message.preset-blueprint-empty", job.entries[1].name })
        return
    end
    local stack = player.cursor_stack
    if not (player.clear_cursor() and stack and stack.set_stack(job.items[1])) then
        player.print({ "bezierio-message.preset-blueprint-cursor" })
        return
    end
    player.print({ "bezierio-message.preset-blueprint-exported", job.entries[1].name })
end

--- Put a job's blueprints in a book, and the books in it.
--- @param book LuaItemStack
--- @param node PresetBookNode
--- @param items LuaInventory
local function fill_book(book, node, items)
    book.label = node.label or ""
    local inside = book.get_inventory(defines.inventory.item_main) --[[@as LuaInventory]]
    for _, child in ipairs(node.children) do
        if child.children then
            local scratch = game.create_inventory(1)
            scratch[1].set_stack { name = "blueprint-book", count = 1 }
            fill_book(scratch[1], child, items)
            inside.insert(scratch[1])
            scratch.destroy()
        elseif items[child.entry].valid_for_read then
            inside.insert(items[child.entry])
        end
    end
end

--- Put a finished job's book (or blueprint) into the player's cursor, and say how
--- it went.
--- @param player LuaPlayer
--- @param job PresetBookJob
local function finish(player, job)
    if job.single then return finish_single(player, job) end
    local what = job.drawings and "drawing" or "preset"
    if #job.left_out > 0 then
        player.print({ "bezierio-message.preset-book-left-out", table.concat(job.left_out, ", ") })
    end
    if job.made == 0 then
        player.print({ "bezierio-message." .. what .. "-book-empty" })
        return
    end
    local stack = player.cursor_stack
    if not (player.clear_cursor() and stack and stack.set_stack { name = "blueprint-book", count = 1 }) then
        player.print({ "bezierio-message.preset-book-cursor" })
        return
    end
    fill_book(stack, job.tree, job.items)
    player.print({ "bezierio-message." .. what .. "-book-exported", job.made })
end

--- @param player LuaPlayer
--- @param job PresetBookJob
function lib.finish(player, job)
    finish(player, job)
    lib.discard(job)
end

--- The export strings a blueprint carries, if any.
--- @param bp LuaItemStack|LuaRecord
--- @return {preset: string, curve: any}|nil
local function source_tag(bp)
    if not bp.is_blueprint_setup() then return nil end
    for i = 1, math.min(bp.get_blueprint_entity_count(), lib.TAG_SEARCH) do
        local tag = bp.get_blueprint_entity_tag(i, "bezierio")
        if type(tag) == "table" and type(tag.preset) == "string" then return tag --[[@as {preset: string, curve: any}]] end
    end
    return nil
end

--- What's in a held item or library record: a blueprint, or a book's contents.
--- @param item LuaItemStack|LuaRecord
--- @return "blueprint"|(LuaItemStack|LuaRecord)[]|nil
local function contents_of(item)
    if item.object_name == "LuaRecord" then
        if item.type == "blueprint" then return "blueprint" end
        if item.type ~= "blueprint-book" then return nil end
        local contents, out = item.contents, {}
        for i = 1, item.contents_size or 0 do out[#out + 1] = contents[i] end
        return out
    end
    if not item.valid_for_read then return nil end
    if item.is_blueprint then return "blueprint" end
    local inventory = item.is_blueprint_book and item.get_inventory(defines.inventory.item_main)
    if not inventory then return nil end
    local out = {}
    for i = 1, #inventory do out[i] = inventory[i] end
    return out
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

--- What the held book or blueprint carries, as the nodes of export data: books in it
--- are folders, and so is the book itself if it was a folder's.
--- @param player LuaPlayer
--- @param label string  # of a book that stands for no folder
--- @param leaf fun(tag: {preset: string, curve: any}, name: string|nil): table|nil  # a blueprint's node
--- @return table[]|nil nodes, "none"|"no-data"|nil err
local function read(player, label, leaf)
    local item = held(player)
    if not (item and contents_of(item)) then return nil, "none" end
    --- @return table|nil node
    local function node_of(inner, depth)
        local inside = contents_of(inner)
        if not inside or depth > drawings.MAX_DEPTH then return nil end
        if inside == "blueprint" then
            local tag = source_tag(inner)
            return tag and leaf(tag, inner.label)
        end
        local children = {}
        for _, child in ipairs(inside --[[@as table]]) do children[#children + 1] = node_of(child, depth + 1) end
        return children[1] and { name = inner.label, children = children } or nil
    end
    local top = node_of(item, 1)
    if not top then return nil, "no-data" end
    return top.children and (top.name or "") == label and top.children or { top }
end

--- Add every preset the held book or blueprint carries, books in it as folders; one
--- that several blueprints carry (drawings using the same preset) only once.
--- @param player LuaPlayer
--- @return PresetImport  # (error preset-book-none, -no-data: nothing held, no presets in it)
function lib.import(player)
    local seen = {}
    local nodes, err = read(player, lib.BOOK_LABEL, function(tag)
        if seen[tag.preset] then return nil end
        seen[tag.preset] = true
        return export_string.decode(tag.preset) or {} --[[@as table]]
    end)
    if not nodes then return { imported = 0, missing = {}, error = "preset-book-" .. err } end
    return presets.import_data(state.get(player.index), { format = presets.TREE_FORMAT, version = presets.TREE_VERSION, nodes = nodes },
        presets.make_layer)
end

--- The drawings the held book or blueprint carries, as export data (drawings.lua).
--- @param player LuaPlayer
--- @return table|nil data, string|nil err  # an error key suffix
function lib.read_drawings(player)
    local list, index = {}, {}
    local nodes, err = read(player, lib.DRAWINGS_LABEL, function(tag, name)
        local curve = type(tag.curve) == "string" and export_string.decode(tag.curve)
        if not curve then return nil end
        if not index[tag.preset] then
            list[#list + 1] = export_string.decode(tag.preset) or {}
            index[tag.preset] = #list
        end
        return { name = name, curve = curve, preset = index[tag.preset] }
    end)
    if not nodes then return nil, "drawing-book-" .. err end
    return { format = drawings.FORMAT, version = drawings.VERSION, presets = list, nodes = nodes }
end

return lib
