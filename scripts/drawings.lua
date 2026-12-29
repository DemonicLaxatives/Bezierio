--- A player's drawings: a tree of folders and drawings (tree.lua; controller.nodes,
--- by id; ROOT holds everything). A drawing is a curve on a surface, the preset it's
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
local tree_lib = require("scripts.tree")

local lib = {}

lib.ROOT = tree_lib.ROOT

--- The operations of the drawings' tree.
local tree = tree_lib.of { nodes = "nodes", next = "next_node", mark = "node", new_folder = function() return { draw = true, preview = true } end }
lib.parent, lib.each, lib.count, lib.folder = tree.parent, tree.each, tree.count, tree.folder
lib.mark, lib.toggle_collapsed, lib.new_folder = tree.mark, tree.toggle_collapsed, tree.new_folder
lib.place, lib.rename, lib.delete = tree.place, tree.rename, tree.delete

lib.FORMAT = "bezierio-drawings"
lib.VERSION = 1
--- Folders in folders an import may have.
lib.MAX_DEPTH = 100

--- The step (tiles) a curve is sampled at to see whether a click is on it.
lib.HIT_STEP = 2

--- @class DrawingWork
--- @field revision integer        # the drawing's revision its plan and picture belong to
--- @field plan PlannerJob|nil     # (dropped once an unselected drawing is drawn: jobs.lua)
--- @field shift DrawingShift|nil  # its plan and picture are being moved along with the curve (draw.step_shift)
--- @field draw DrawProgress
--- @field track_hash number|nil   # of the existing track its picture was drawn for (TrackRead.hash)

--- @class DrawingNode: TreeNode  # a folder (with children) or a drawing (with a curve; no id: the draft)
--- @field draw boolean            # show the curve (a folder: those in it)
--- @field preview boolean         # show what would be built

--- @class Folder: DrawingNode
--- @field children integer[]

--- @class Drawing: DrawingNode
--- @field curve Curve
--- @field preset Preset
--- @field surface LuaSurface|nil  # where it was drawn (nil: the draft)
--- @field revision integer        # bumped whenever its curve or layers change
--- @field changed_tick integer|nil
--- @field redraw boolean|nil      # redraw it from scratch (the view settings changed)
--- @field shift Vector|nil        # since the revision its plan belongs to it was only moved, this far (state.moved)
--- @field queued true|nil         # in controller.queue
--- @field box {x1: number, y1: number, x2: number, y2: number}|nil  # round its drawn curve (lib.hit; nil: not known)
--- @field trail {strokes: Vector[][], for_points: Vector[]}|nil  # the pencil strokes drawn, kept on show while the freehand points are still for_points (draw.live_trail)
--- @field work DrawingWork

--- @class DrawProgress
--- @field curve_cursor integer           # next curve sample to draw
--- @field curve_last integer|nil         # the sample the last drawn curve segment ends at
--- @field curve_from integer[]            # each drawn curve line (sprites.curve): the samples it joins
--- @field curve_to integer[]
--- @field curve_finished boolean
--- @field curve_samples integer|nil      # ... from this many samples
--- @field preview_tiles integer          # planned tiles drawn so far
--- @field preview_entities integer
--- @field preview_warnings integer
--- @field preview_count integer          # its objects in the world
--- @field preview_max integer|nil        # render objects its preview may use in the world (draw.preview_limit less the others')
--- @field preview_finished boolean|nil   # all of the plan is drawn (or the cap was reached)
--- @field preview_partial true|nil       # ... it was
--- @field preview_arrow integer|nil      # belt cells since the last arrow
--- @field preview_phase "index"|"join"|"map"|nil  # the plan is drawn: joining runs to blocks, copying those to the map
--- @field preview_cursor integer|nil     # ... the next run
--- @field preview_runs PreviewRun[]|nil  # the runs drawn, while drawing (draw.lua), and:
--- @field tile_runs table<integer, PreviewRun>|nil    # by the cells at their ends
--- @field entity_runs table<integer, PreviewRun>|nil
--- @field blocks table<integer, table<integer, PreviewRun>>|nil  # by layer and top left cell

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
    tree.init(controller)
    controller.queue = {}
end

-- The tree ------------------------------------------------------------------------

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

--- Why a preset, or a folder of them, can't be deleted: there'd be none left, or
--- another drawing uses one (the selected drawing gets the preset selected next).
--- Nil if it can.
--- @param controller Controller
--- @param id integer                    # its node in the presets' tree
--- @param used table<Preset, true>|nil  # lib.used_presets, when asking about several
--- @return "last"|"used"|nil
function lib.keeps_preset(controller, id, used)
    local count, in_use = 0, false
    used = used or lib.used_presets(controller)
    presets_lib.each(controller, function(preset)
        count, in_use = count + 1, in_use or used[preset] == true
    end, id)
    if count >= #controller.presets then return "last" end
    return in_use and "used" or nil
end

--- Whether a curve has anything placed yet.
--- @param curve Curve
--- @return boolean
function lib.started(curve)
    if tabs.active(curve) then return next(tabs.markers(curve)) ~= nil end
    return #curve_lib.active(curve) > 0
end

--- The draft joins the tree, in the marked folder, and is selected.
--- @param controller Controller
--- @param surface LuaSurface
--- @return Drawing
function lib.adopt(controller, surface)
    local d, folder = controller.draft --[[@as Drawing]], lib.folder(controller)
    d.surface = surface
    d.name = tree.free_name(controller, folder, "Drawing " .. lib.count(controller) + 1)
    controller.ui.drawing = tree.insert(controller, d, folder)
    lib.mark(controller, controller.ui.drawing)
    controller.draft = nil
    return d
end

--- @param value any
--- @return any
local function deep_copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = deep_copy(v) end
    return out
end

--- Copy a node, with everything in it, right after it; its drawings go on `surface`.
--- @param controller Controller
--- @param id integer
--- @param surface LuaSurface
--- @return integer|nil id  # the copy's
function lib.copy(controller, id, surface)
    return tree.copy(controller, id, function(from)
        local d = lib.new(from.preset)
        d.name, d.draw, d.preview, d.curve, d.surface = from.name, from.draw, from.preview, deep_copy(from.curve), surface
        d.trail = deep_copy(from.trail)
        return d
    end)
end

--- Move a drawing's curve.
--- @param d Drawing
--- @param x number
--- @param y number
--- @return boolean exact  # its points moved by just that (a definition's tab works its handles out anew, rounded)
function lib.translate(d, x, y)
    local before = {}
    for i, p in ipairs(curve_lib.active(d.curve)) do before[i] = { x = p.x, y = p.y } end
    curve_lib.translate(d.curve, x, y)
    local after = curve_lib.active(d.curve)
    local exact = #after == #before
    for i, p in ipairs(before) do
        local q = after[i]
        exact = exact and math.abs(q.x - p.x - x) + math.abs(q.y - p.y - y) < 1e-6
    end
    return exact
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
    -- (the same preset: the same layers, laid out the same way)
    local function same(preset, layers, other)
        return presets_lib.follow(preset) == presets_lib.follow(other.preset) and equal(layers, other.layers)
    end
    local found, added, missing, seen = {}, {}, {}, {}
    for i, entry in ipairs(type(data.presets) == "table" and data.presets or {}) do
        local preset, absent = presets_lib.from_data(entry, make_layer)
        if not preset then return nil, absent == "unknown-version" and absent or "not-drawings" end
        for _, name in ipairs(absent --[[@as string[] ]]) do
            if not seen[name] then seen[name], missing[#missing + 1] = true, name end
        end
        local layers = presets_lib.to_data(preset).layers
        for _, other in ipairs(known) do
            if not found[i] and same(preset, layers, other) then found[i] = other.preset end
        end
        if not found[i] then
            found[i], added[#added + 1], known[#known + 1] = preset, preset, { preset = preset, layers = layers }
        end
    end

    --- @return table|nil node, string|nil err
    local function node_of(entry, depth)
        if type(entry) ~= "table" or depth > lib.MAX_DEPTH then return nil, "not-drawings" end
        local name = tree_lib.clean_name(type(entry.name) == "string" and entry.name or "")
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
    if #added > presets_lib.room(controller) then return nil, "too-many" end

    for _, preset in ipairs(added) do presets_lib.add(controller, preset) end
    local folder, ids = lib.folder(controller), {}
    for i, node in ipairs(nodes) do
        node.name = tree.free_name(controller, folder, node.name)
        ids[i] = tree.insert(controller, node, folder)
    end
    return ids, missing
end

return lib
