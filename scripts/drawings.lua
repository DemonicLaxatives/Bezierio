--- A player's drawings: a tree of folders and drawings (controller.nodes, by id;
--- ROOT holds everything). A drawing is a curve on a surface, the preset it's
--- built with, its two toggles (Draw, Preview) and its own plan and drawing
--- progress. A folder's toggles hide everything in it; what's in it keeps its own.
---
--- One drawing is selected (ui.drawing): the window, the pointer and the builds
--- act on it. With none selected, they act on the draft (controller.draft), a
--- blank drawing that joins the tree once its curve has a point (lib.adopt).
--- state.drawing gives whichever it is.
---
--- `preset` is the preset's own table (storage keeps shared references), so
--- reordering presets needs nothing here; `parent` and `children` are ids.
---
--- Export data holds a node with everything in it, and the presets its drawings
--- use. It leaves out the surface: imports land on the one given.
local vect = require("scripts.vector_math")
local curve_lib = require("scripts.curve.curve")
local tabs = require("scripts.curve.tabs")
local presets_lib = require("scripts.presets")

local lib = {}

--- The folder that holds everything.
lib.ROOT = 1

lib.FORMAT = "bezierio-drawings"
lib.VERSION = 1
--- Folders in folders an import may have.
lib.MAX_DEPTH = 100

--- The step (tiles) a curve is sampled at to see whether a click is on it.
lib.HIT_STEP = 2

--- @class DrawingWork
--- @field revision integer        # the drawing's revision its plan and picture belong to
--- @field plan PlannerJob|nil     # (dropped once an unselected drawing is drawn: jobs.lua)
--- @field draw DrawProgress

--- @class DrawingNode  # a folder (with children) or a drawing (with a curve)
--- @field id integer|nil          # (nil: the draft)
--- @field name string
--- @field parent integer|nil      # its folder (nil: ROOT, the draft)
--- @field draw boolean            # show the curve (a folder: those in it)
--- @field preview boolean         # show what would be built
--- @field children integer[]|nil  # a folder's nodes, in order (nil: a drawing)
--- @field collapsed true|nil      # a folder's rows are hidden in the manager

--- @class Folder: DrawingNode
--- @field children integer[]

--- @class Drawing: DrawingNode
--- @field curve Curve
--- @field preset Preset
--- @field surface LuaSurface|nil  # where it was drawn (nil: the draft)
--- @field revision integer        # bumped whenever its curve or layers change
--- @field changed_tick integer|nil
--- @field redraw boolean|nil      # redraw it from scratch (the view settings changed)
--- @field queued true|nil         # in controller.queue
--- @field box {x1: number, y1: number, x2: number, y2: number}|nil  # round its drawn curve (lib.hit; nil: not known)
--- @field work DrawingWork

--- @class DrawProgress
--- @field curve_cursor integer           # next curve sample to draw
--- @field curve_last integer|nil         # the sample the last drawn curve segment ends at
--- @field curve_from integer[]            # each drawn curve line (sprites.curve): the samples it joins
--- @field curve_to integer[]
--- @field curve_finished boolean
--- @field preview_tiles integer          # planned tiles drawn so far
--- @field preview_entities integer
--- @field preview_warnings integer
--- @field preview_count integer
--- @field preview_max integer|nil        # render objects its preview may use (draw.MAX_PREVIEW_OBJECTS less the others')
--- @field preview_finished boolean|nil   # all of the plan is drawn (or the cap was reached)
--- @field tile_runs table<integer, PreviewRun>|nil    # drawn runs of cells by the cells at their ends, while drawing (draw.lua)
--- @field entity_runs table<integer, PreviewRun>|nil

--- @return DrawProgress
function lib.new_progress()
    return {
        curve_cursor = 1, curve_last = nil, curve_finished = false, curve_from = {}, curve_to = {},
        preview_tiles = 0, preview_entities = 0, preview_warnings = 0, preview_count = 0,
    }
end

--- @return DrawingWork
function lib.new_work()
    return { revision = 0, plan = nil, draw = lib.new_progress() }
end

--- A blank drawing, not in the tree: the draft. It takes over the last one's
--- preset, curve type (and definition tab) and Preview toggle.
--- @param preset Preset
--- @param last Drawing|nil
--- @return Drawing
function lib.new(preset, last)
    local curve = curve_lib.new()
    if last then
        local kind = last.curve.kind
        local tab = last.curve.definitions and last.curve.definitions[kind]
        curve.kind = kind
        if tab and tab.tab then curve.definitions = { [kind] = { tab = tab.tab, values = {} } } end
    end
    return {
        name = "", draw = true, preview = last ~= nil and last.preview, curve = curve, preset = preset,
        revision = 1, redraw = true, work = lib.new_work(),
    }
end

--- The tree of a new player: just the root folder.
--- @param controller Controller
function lib.init(controller)
    controller.nodes = { [lib.ROOT] = { id = lib.ROOT, name = "", draw = true, preview = true, children = {} } }
    controller.next_node = lib.ROOT + 1
    controller.queue = {}
end

-- The tree ------------------------------------------------------------------------

--- @param list integer[]
--- @param id integer
--- @return integer|nil
local function index_of(list, id)
    for i, other in ipairs(list) do
        if other == id then return i end
    end
    return nil
end

--- @param controller Controller
--- @param node DrawingNode
--- @return Folder|nil
function lib.parent(controller, node)
    return node.parent and controller.nodes[node.parent] --[[@as Folder|nil]]
end

--- Every drawing under a node (the node itself, if it's one), in the tree's order.
--- @param controller Controller
--- @param fn fun(drawing: Drawing)
--- @param id integer|nil  # default: all
function lib.each(controller, fn, id)
    local node = controller.nodes[id or lib.ROOT]
    if not node then return end
    if not node.children then return fn(node --[[@as Drawing]]) end
    for _, child in ipairs(node.children) do lib.each(controller, fn, child) end
end

--- How many drawings are under a node.
--- @param controller Controller
--- @param id integer|nil
--- @return integer
function lib.count(controller, id)
    local n = 0
    lib.each(controller, function() n = n + 1 end, id)
    return n
end

--- Whether a drawing's curve ("draw") or preview ("preview") is shown: its own
--- toggle and those of the folders it's in.
--- @param controller Controller
--- @param node DrawingNode|nil
--- @param key "draw"|"preview"
--- @return boolean
function lib.shown(controller, node, key)
    while node do
        if not node[key] then return false end
        node = lib.parent(controller, node)
    end
    return true
end

--- The presets drawings other than the selected one use.
--- @param controller Controller
--- @return table<Preset, true>
function lib.used_presets(controller)
    local used = {}
    lib.each(controller, function(d)
        if d.id ~= controller.ui.drawing then used[d.preset] = true end
    end)
    return used
end

--- Why a preset can't be deleted: it's the last one, or another drawing uses it
--- (the selected drawing gets the preset selected next). Nil if it can.
--- @param controller Controller
--- @param index integer
--- @param used table<Preset, true>|nil  # lib.used_presets, when asking about several
--- @return "last"|"used"|nil
function lib.keeps_preset(controller, index, used)
    if #controller.presets <= 1 then return "last" end
    return (used or lib.used_presets(controller))[controller.presets[index]] and "used" or nil
end

--- The folder new drawings and folders go in: the one marked in the manager, or
--- the marked drawing's.
--- @param controller Controller
--- @return Folder
function lib.folder(controller)
    local node = controller.nodes[controller.ui.node or lib.ROOT]
    if node and not node.children then return lib.parent(controller, node) --[[@as Folder]] end
    return (node or controller.nodes[lib.ROOT]) --[[@as Folder]]
end

--- A name no other node in the folder has.
--- @param controller Controller
--- @param folder Folder
--- @param base string
--- @return string
local function unique_name(controller, folder, base)
    local list = {}
    for i, id in ipairs(folder.children) do list[i] = controller.nodes[id] end
    return presets_lib.unique_name(list, base)
end

--- Put a node into a folder, with a new id.
--- @param controller Controller
--- @param node DrawingNode
--- @param folder Folder
--- @param at integer|nil  # its place (default: last)
--- @return integer id
local function insert(controller, node, folder, at)
    local id = controller.next_node
    controller.next_node = id + 1
    node.id, node.parent = id, folder.id
    controller.nodes[id] = node
    table.insert(folder.children, at or #folder.children + 1, id)
    return id
end

--- Whether a curve has anything placed yet.
--- @param curve Curve
--- @return boolean
function lib.started(curve)
    if tabs.active(curve) then return next(tabs.markers(curve)) ~= nil end
    return #curve_lib.active(curve) > 0
end

--- Mark a row of the manager, opening the folders it's in: its buttons act on the
--- marked row, so that one has to be in view.
--- @param controller Controller
--- @param id integer
function lib.mark(controller, id)
    controller.ui.node = id
    local folder = lib.parent(controller, controller.nodes[id])
    while folder do
        folder.collapsed = nil
        folder = lib.parent(controller, folder)
    end
end

--- Open or close a folder's rows in the manager. The marked row, closed away,
--- gives its mark to the folder.
--- @param controller Controller
--- @param id integer
function lib.toggle_collapsed(controller, id)
    local folder = controller.nodes[id] --[[@as Folder]]
    folder.collapsed = not folder.collapsed or nil
    local node = folder.collapsed and controller.nodes[controller.ui.node]
    while node do
        if node == folder then controller.ui.node = id end
        node = lib.parent(controller, node)
    end
end

--- The draft joins the tree, in the marked folder, and is selected.
--- @param controller Controller
--- @param surface LuaSurface
--- @return Drawing
function lib.adopt(controller, surface)
    local d, folder = controller.draft --[[@as Drawing]], lib.folder(controller)
    d.surface = surface
    d.name = unique_name(controller, folder, "Drawing " .. lib.count(controller) + 1)
    controller.ui.drawing = insert(controller, d, folder)
    lib.mark(controller, controller.ui.drawing)
    controller.draft = nil
    return d
end

--- A new folder in the marked one, marked.
--- @param controller Controller
--- @return integer id
function lib.new_folder(controller)
    local folder = lib.folder(controller)
    local id = insert(controller, { name = unique_name(controller, folder, "Folder"), draw = true, preview = true, children = {} }, folder)
    lib.mark(controller, id)
    return id
end

--- @param controller Controller
--- @param id integer
--- @param name string
--- @return boolean renamed  # false for an empty name
function lib.rename(controller, id, name)
    name = presets_lib.clean_name(name)
    local node = controller.nodes[id]
    if not node or id == lib.ROOT or name == "" then return false end
    node.name = name
    return true
end

--- Move a node a row up (-1) or down (1), as in an outline: past the node next to
--- it, into that one if it's an open folder, and at the end of its folder out of it.
--- @param controller Controller
--- @param id integer
--- @param delta -1|1
--- @return boolean moved
function lib.move(controller, id, delta)
    local node = controller.nodes[id]
    local folder = node and lib.parent(controller, node)
    if not folder then return false end
    local at = index_of(folder.children, id) --[[@as integer]]
    local other = controller.nodes[folder.children[at + delta]]
    if other and other.children and not other.collapsed then
        table.remove(folder.children, at)
        table.insert(other.children, delta > 0 and 1 or #other.children + 1, id)
        node.parent = other.id
    elseif other then
        folder.children[at], folder.children[at + delta] = other.id, id
    else
        local outer = lib.parent(controller, folder)
        if not outer then return false end
        table.remove(folder.children, at)
        table.insert(outer.children, index_of(outer.children, folder.id) + (delta > 0 and 1 or 0), id)
        node.parent = outer.id
    end
    return true
end

--- @param value any
--- @return any
local function deep_copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = deep_copy(v) end
    return out
end

--- A copy of a node and everything in it, its drawings on `surface`; its children
--- are still nodes, not ids.
--- @param controller Controller
--- @param node DrawingNode
--- @param surface LuaSurface
--- @return table
local function copy_node(controller, node, surface)
    if node.children then
        local children = {}
        for i, id in ipairs(node.children) do children[i] = copy_node(controller, controller.nodes[id], surface) end
        return { name = node.name, draw = node.draw, preview = node.preview, collapsed = node.collapsed, children = children }
    end
    local from = node --[[@as Drawing]]
    local d = lib.new(from.preset)
    d.name, d.draw, d.preview, d.curve, d.surface = from.name, from.draw, from.preview, deep_copy(from.curve), surface
    return d
end

--- Put a node whose children are nodes (copy_node, an import) into a folder.
--- @param controller Controller
--- @param node table
--- @param folder Folder
--- @param at integer|nil
--- @return integer id
local function insert_tree(controller, node, folder, at)
    local children = node.children
    if children then node.children = {} end
    local id = insert(controller, node, folder, at)
    for _, child in ipairs(children or {}) do insert_tree(controller, child, node) end
    return id
end

--- Copy a node, with everything in it, right after it; its drawings go on `surface`.
--- @param controller Controller
--- @param id integer
--- @param surface LuaSurface
--- @return integer|nil id  # the copy's
function lib.copy(controller, id, surface)
    local node = controller.nodes[id]
    local folder = node and lib.parent(controller, node)
    if not folder then return nil end
    local copy = copy_node(controller, node, surface)
    copy.name = unique_name(controller, folder, node.name)
    return insert_tree(controller, copy, folder, index_of(folder.children, id) + 1)
end

--- Delete a node and everything in it (not the root). The marked row, if it was
--- in there, becomes the folder it was in.
--- @param controller Controller
--- @param id integer
--- @return integer[]|nil ids  # the deleted drawings
function lib.delete(controller, id)
    local node = controller.nodes[id]
    local folder = node and lib.parent(controller, node)
    if not folder then return nil end
    table.remove(folder.children, index_of(folder.children, id))
    local ids = {}
    local function drop(n)
        controller.nodes[n.id] = nil
        if not n.children then ids[#ids + 1] = n.id end
        for _, child in ipairs(n.children or {}) do drop(controller.nodes[child]) end
    end
    drop(node)
    if not controller.nodes[controller.ui.node] then controller.ui.node = folder.id end
    return ids
end

-- Clicking ------------------------------------------------------------------------

--- The box round some points.
--- @param points Vector[]
--- @return {x1: number, y1: number, x2: number, y2: number}|nil
function lib.box_of(points)
    if #points == 0 then return nil end
    local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(points) do
        local x, y = p.x, p.y
        if x < x1 then x1 = x end
        if x > x2 then x2 = x end
        if y < y1 then y1 = y end
        if y > y2 then y2 = y end
    end
    return { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end

--- How far a curve passes from a position.
--- @param curve Curve
--- @param position Vector
--- @return number
function lib.distance(curve, position)
    local samples, best = curve_lib.samples(curve, lib.HIT_STEP), math.huge
    for i = 2, #samples do
        local a, b = samples[i - 1], samples[i]
        local along = vect.sub(b, a)
        local length = vect.dot(along, along)
        local s = length > 0 and math.max(0, math.min(1, vect.dot(vect.sub(position, a), along) / length)) or 0
        best = math.min(best, vect.distance(position, vect.add(a, vect.scale(s, along))))
    end
    return best
end

--- The drawing whose curve passes nearest a click, within `radius`: of those drawn
--- on the surface, leaving out the selected one.
--- @param controller Controller
--- @param surface LuaSurface
--- @param position Vector
--- @param radius number
--- @return Drawing|nil
function lib.hit(controller, surface, position, radius)
    local best, best_d = nil, radius
    lib.each(controller, function(d)
        if d.surface ~= surface or d.id == controller.ui.drawing or not d.work.draw.curve_finished
            or not lib.shown(controller, d, "draw") then
            return
        end
        local box, x, y = d.box, position.x, position.y
        if box and (x < box.x1 - radius or x > box.x2 + radius or y < box.y1 - radius or y > box.y2 + radius) then return end
        local distance = lib.distance(d.curve, position)
        if distance <= best_d then best, best_d = d, distance end
    end)
    return best
end

-- Export / import -------------------------------------------------------------------

--- Plain data for an export string: a node with everything in it (the root: all
--- that's in it), and the presets used.
--- @param controller Controller
--- @param id integer
--- @return table
function lib.to_data(controller, id)
    local used, index = {}, {}
    local function data_of(node)
        local entry = { name = node.name, draw = node.draw, preview = node.preview }
        if node.children then
            entry.children = {}
            for i, child in ipairs(node.children) do entry.children[i] = data_of(controller.nodes[child]) end
            return entry
        end
        local d = node --[[@as Drawing]]
        if not index[d.preset] then
            used[#used + 1] = presets_lib.to_data(d.preset)
            index[d.preset] = #used
        end
        entry.curve, entry.preset = curve_lib.to_data(d.curve), index[d.preset]
        return entry
    end
    local top = data_of(controller.nodes[id])
    return { format = lib.FORMAT, version = lib.VERSION, presets = used, nodes = id == lib.ROOT and top.children or { top } }
end

--- @param a any
--- @param b any
--- @return boolean
local function equal(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not equal(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

--- Add the drawings in export data to the marked folder, on `surface`. A preset
--- with the same layers as one the player has isn't added again. Nothing is added
--- when it fails.
--- @param controller Controller
--- @param data any
--- @param surface LuaSurface
--- @param make_layer LayerMaker
--- @return integer[]|nil ids, string[]|string missing_or_error  # the nodes added (not those in them); items this game doesn't have; a locale key suffix
function lib.from_data(controller, data, surface, make_layer)
    if type(data) ~= "table" or data.format ~= lib.FORMAT or type(data.nodes) ~= "table" then return nil, "not-drawings" end
    if data.version ~= lib.VERSION then return nil, "unknown-version" end

    local known = {}
    for i, preset in ipairs(controller.presets) do known[i] = { preset = preset, layers = presets_lib.to_data(preset).layers } end
    local found, added, missing, seen = {}, {}, {}, {}
    for i, entry in ipairs(type(data.presets) == "table" and data.presets or {}) do
        local preset, absent = presets_lib.from_data(entry, make_layer)
        if not preset then return nil, absent == "unknown-version" and absent or "not-drawings" end
        for _, name in ipairs(absent --[[@as string[] ]]) do
            if not seen[name] then seen[name], missing[#missing + 1] = true, name end
        end
        local layers = presets_lib.to_data(preset).layers
        for _, other in ipairs(known) do
            if not found[i] and equal(layers, other.layers) then found[i] = other.preset end
        end
        if not found[i] then
            found[i], added[#added + 1], known[#known + 1] = preset, preset, { preset = preset, layers = layers }
        end
    end

    --- @return table|nil node, string|nil err
    local function node_of(entry, depth)
        if type(entry) ~= "table" or depth > lib.MAX_DEPTH then return nil, "not-drawings" end
        local name = presets_lib.clean_name(type(entry.name) == "string" and entry.name or "")
        if name == "" then name = "Imported" end
        if type(entry.children) == "table" then
            local children = {}
            for i, child in ipairs(entry.children) do
                local node, err = node_of(child, depth + 1)
                if not node then return nil, err end
                children[i] = node
            end
            return { name = name, draw = entry.draw ~= false, preview = entry.preview ~= false, children = children }
        end
        local curve, err = curve_lib.from_data(entry.curve)
        if not curve then return nil, err == "unknown-version" and err or "not-drawings" end
        local preset = found[entry.preset]
        if not preset then return nil, "not-drawings" end
        local d = lib.new(preset)
        d.name, d.draw, d.preview, d.curve, d.surface = name, entry.draw ~= false, entry.preview == true, curve, surface
        return d
    end
    local nodes = {}
    for i, entry in ipairs(data.nodes) do
        local node, err = node_of(entry, 1)
        if not node then return nil, err --[[@as string]] end
        nodes[i] = node
    end
    if not nodes[1] then return nil, "not-drawings" end
    if #controller.presets + #added > presets_lib.MAX_PRESETS then return nil, "too-many" end

    for _, preset in ipairs(added) do
        preset.name = presets_lib.unique_name(controller.presets, preset.name)
        table.insert(controller.presets, preset)
    end
    local folder, ids = lib.folder(controller), {}
    for i, node in ipairs(nodes) do
        node.name = unique_name(controller, folder, node.name)
        ids[i] = insert_tree(controller, node, folder)
    end
    return ids, missing
end

return lib
