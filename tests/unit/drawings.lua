---@diagnostic disable: undefined-global
-- Drawings (scripts/drawings.lua): the tree of folders, what's shown, clicking a
-- curve, and export data.
--   lua5.4 tests/unit/drawings.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local curve_lib = require("scripts.curve.curve")
local drawings = require("scripts.drawings")
local presets = require("scripts.presets")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

local function wall(idx, radius)
    return { idx = idx, type = "wall", name = "stone-wall", placed_by = "stone-wall", quality = "normal", size = 1, offset = 0, checkerboard = 0, radius = radius or 1 }
end
local function make_layer(idx, item, quality)
    if item ~= "stone-wall" then return nil end
    local layer = wall(idx)
    layer.quality = quality
    return layer
end
local HERE, THERE = { valid = true, name = "here" }, { valid = true, name = "there" }

local function controller()
    local c = { ui = { preset_index = 1 }, presets = {
        { name = "A", layers = { [0] = wall(0) } }, { name = "B", layers = { [0] = wall(0, 3) } } } }
    presets.init(c)
    drawings.init(c)
    return c
end
--- A drawing through these points, joined to the tree as a click does it. Left selected.
local function add(c, points, preset, surface)
    c.draft, c.ui.drawing = drawings.new(preset or c.presets[1]), nil
    for _, p in ipairs(points or { { x = 0, y = 0 }, { x = 10, y = 0 } }) do curve_lib.append(c.draft.curve, p) end
    local d = drawings.adopt(c, surface or HERE)
    d.work.draw.curve_finished = true -- (drawn)
    return d
end
--- The tree in one line: Name, Folder[...], (closed folders) Folder<...>
local function outline(c, id)
    local out = {}
    for i, child in ipairs(c.nodes[id or drawings.ROOT].children) do
        local node = c.nodes[child]
        check(node.id == child and node.parent == (id or drawings.ROOT), "ids and parents fit: " .. node.name)
        out[i] = node.name:gsub("Drawing ", "D"):gsub("Folder", "F")
        if node.children then out[i] = out[i] .. (node.collapsed and "<" or "[") .. outline(c, child) .. (node.collapsed and ">" or "]") end
    end
    return table.concat(out, ",")
end

-- Joining the tree ----------------------------------------------------------------
do
    local c = controller()
    check(not drawings.started(curve_lib.new()), "a blank curve isn't started")
    local d = add(c)
    check(d.id == 2 and d.name == "Drawing 1" and d.surface == HERE and c.draft == nil and c.ui.drawing == 2 and c.ui.node == 2, "adopted: named, selected, marked")
    local folder = drawings.new_folder(c)
    check(c.ui.node == folder and outline(c) == "D1,F[]", "a folder beside the marked drawing")
    add(c)
    check(outline(c) == "D1,F[D2]", "the next drawing goes in the marked folder")
    add(c)
    check(outline(c) == "D1,F[D2,D3]", "... and the one after beside it")
    local circle = curve_lib.new()
    circle.kind = "circle"
    require("scripts.curve.tabs").click(circle, 1, { x = 3, y = 3 })
    check(drawings.started(circle), "a shape's first click starts it")
    local last = { preview = true, curve = circle }
    local draft = drawings.new(c.presets[2], last)
    check(draft.curve.kind == "circle" and not drawings.started(draft.curve) and draft.preview and draft.draw and draft.preset == c.presets[2], "a new one: the last one's type and Preview, blank, Draw on")
end

-- Moving: a row dropped on another ----------------------------------------------------
do
    local c = controller()
    local d1 = add(c)
    local f = drawings.new_folder(c)
    local d2 = add(c)
    c.ui.node = drawings.ROOT
    local d3 = add(c)
    check(outline(c) == "D1,F[D2],D3", "set up")
    local function drop(id, to, into, want)
        local before = outline(c)
        local moved = drawings.place(c, id, to, into)
        check(outline(c) == want, "move to " .. want .. ", got " .. outline(c))
        check(moved == (before ~= want), "says whether it moved: " .. want)
    end
    drop(d1.id, d3.id, false, "F[D2],D3,D1")
    drop(d1.id, d3.id, false, "F[D2],D1,D3")
    drop(d1.id, d2.id, false, "F[D1,D2],D3")
    drop(d3.id, d1.id, false, "F[D3,D1,D2]")
    drop(d3.id, drawings.ROOT, false, "F[D1,D2],D3")
    drop(d3.id, drawings.ROOT, true, "F[D1,D2],D3")
    drop(d3.id, f, true, "F[D1,D2,D3]")
    drop(d3.id, f, true, "F[D1,D2,D3]")
    drop(d1.id, f, false, "D1,F[D2,D3]")
    drop(d1.id, d2.id, false, "F[D2,D1,D3]")
    drop(d1.id, f, false, "D1,F[D2,D3]")
    drop(d1.id, f, false, "F[D2,D3],D1")
    drop(d1.id, d2.id, true, "F[D1,D2,D3]") -- (not a folder: beside it)
    local g = drawings.new_folder(c)
    drawings.place(c, g, drawings.ROOT, true)
    c.nodes[g].name = "G"
    drop(g, f, false, "G[],F[D1,D2,D3]")
    drawings.toggle_collapsed(c, f)
    drop(g, f, true, "F<D1,D2,D3,G[]>")
    drop(f, g, true, "F<D1,D2,D3,G[]>")
    drop(f, d1.id, false, "F<D1,D2,D3,G[]>")
    drop(f, f, true, "F<D1,D2,D3,G[]>")
    drop(drawings.ROOT, f, true, "F<D1,D2,D3,G[]>")
    drop(99, f, true, "F<D1,D2,D3,G[]>")
    drop(d1.id, 99, false, "F<D1,D2,D3,G[]>")
    -- the marked row dropped into a closed folder: out of sight, so the folder is marked
    -- (the manager's Delete acts on the marked row)
    drawings.toggle_collapsed(c, f)
    drop(d1.id, f, false, "D1,F[D2,D3,G[]]")
    drawings.toggle_collapsed(c, f)
    drawings.mark(c, d1.id)
    drop(d1.id, f, true, "F<D2,D3,G[],D1>")
    check(c.ui.node == f and c.nodes[f].collapsed, "dropped into a closed folder: the folder is marked, and stays closed")
    drawings.toggle_collapsed(c, f)
    drawings.mark(c, d1.id)
    drop(d1.id, d2.id, false, "F[D1,D2,D3,G[]]")
    check(c.ui.node == d1.id, "in an open one the row stays marked")
    -- closing a folder: the marked row in it gives its mark to it; marking opens it
    drawings.mark(c, d1.id)
    check(not c.nodes[f].collapsed and c.ui.node == d1.id, "marking a row opens the folders it's in")
    drawings.toggle_collapsed(c, f)
    check(c.nodes[f].collapsed and c.ui.node == f, "a folder closed over the marked row is marked")
    check(drawings.folder(c).id == f, "new ones go in it")
end

-- Shown: its own toggle and its folders' ----------------------------------------------
do
    local c = controller()
    local f = drawings.new_folder(c)
    local inner = drawings.new_folder(c)
    local d = add(c)
    d.preview = true
    check(drawings.shown(c, d, "draw") and drawings.shown(c, d, "preview"), "shown")
    c.nodes[f].preview = false
    check(drawings.shown(c, d, "draw") and not drawings.shown(c, d, "preview") and d.preview, "an outer folder's toggle hides it, its own stays on")
    c.nodes[f].preview, c.nodes[inner].draw = true, false
    check(not drawings.shown(c, d, "draw") and drawings.shown(c, d, "preview"), "the inner folder's too")
    check(not drawings.hit(c, HERE, { x = 5, y = 0 }, 1), "a hidden one isn't clicked")
end

-- Copying and deleting -------------------------------------------------------------------
do
    local c = controller()
    local f = drawings.new_folder(c)
    local d = add(c, nil, c.presets[2])
    d.trail = { strokes = {}, for_points = { { x = 0, y = 0 } } }
    drawings.new_folder(c)
    add(c)
    check(outline(c) == "F[D1,F[D2]]", "set up")
    local copy = drawings.copy(c, f, THERE)
    check(outline(c) == "F[D1,F[D2]],F 2[D1,F[D2]]", "a folder copied with everything in it: " .. outline(c))
    local copied = c.nodes[c.nodes[copy].children[1]]
    check(copied.surface == THERE and copied.preset == c.presets[2] and copied.curve ~= d.curve and #copied.curve.points == 2, "on the surface given, the same preset")
    check(copied.trail and copied.trail ~= d.trail and #copied.trail.for_points == 1, "its strokes kept with it")
    copied.curve.points[1].x = 99
    check(d.curve.points[1].x == 0, "the copy is independent")
    check(drawings.count(c) == 4 and drawings.count(c, f) == 2, "counted")
    drawings.mark(c, d.id)
    local ids = drawings.delete(c, f)
    check(outline(c) == "F 2[D1,F[D2]]" and #ids == 2 and c.nodes[d.id] == nil and c.ui.node == drawings.ROOT, "deleted with everything in it, the mark moves out")
    check(drawings.delete(c, drawings.ROOT) == nil and drawings.copy(c, drawings.ROOT, HERE) == nil, "the root stays, and isn't copied")
    check(drawings.rename(c, copy, "  North \n") and c.nodes[copy].name == "North" and not drawings.rename(c, copy, " ") and not drawings.rename(c, 1, "x"), "renamed, trimmed; not to nothing, not the root")
end

-- A preset in use isn't deleted ------------------------------------------------------------
do
    local c = controller()
    local d = add(c)
    check(drawings.keeps_preset(c, c.presets[1].id) == nil and drawings.keeps_preset(c, c.presets[2].id) == nil, "only the selected drawing's: it gets the next one")
    add(c, nil, c.presets[2])
    check(drawings.keeps_preset(c, c.presets[1].id) == "used" and drawings.keeps_preset(c, c.presets[2].id) == nil
        and drawings.keeps_preset(c, presets.ROOT) == "last", "another drawing's stays")
    drawings.delete(c, d.id)
    presets.delete(c, c.presets[2].id)
    check(drawings.keeps_preset(c, c.presets[1].id) == "last", "the last one stays")
end

-- Clicking: every curve type, near and off ---------------------------------------------------
do
    local HANDLES = {
        catmull_rom = { { -20, 0 }, { 0, 12 }, { 20, 0 } }, freehand = { { -20, 0 }, { 0, 12 }, { 20, 0 } },
        circle = { { 0, 0 }, { 15, 0 } }, ellipse = { { 0, 0 }, { 20, 0 }, { 0, 10 } }, arc = { { -15, 0 }, { 0, 10 }, { 15, 0 } },
        rectangle = { { 0, 0 }, { 15, -10 }, { 4, 10 } }, polygon = { { 0, 0 }, { 10, 0 }, { 5, 8 }, { 10, 0 } }, spiral = { { 0, 0 }, { 2, 0 }, { 5, 0 }, { 0, 12 } }, wave = { { -20, 0 }, { 20, 0 }, { -15, 5 } },
    }
    for _, kind in ipairs(curve_lib.KINDS) do
        local c = controller()
        c.draft = drawings.new(c.presets[1])
        c.draft.curve.kind = kind
        for _, h in ipairs(HANDLES[kind]) do curve_lib.append(c.draft.curve, { x = h[1], y = h[2] }) end
        local d = drawings.adopt(c, HERE)
        d.work.draw.curve_finished = true
        local samples = curve_lib.samples(d.curve, 0.5)
        check(#samples > 10, kind .. ": drawable")
        d.box = drawings.box_of(samples)
        c.ui.drawing = nil
        -- (2-tile steps cut the corners of the finest bends by under half a tile)
        local worst = 0
        for _, p in ipairs(samples) do worst = math.max(worst, drawings.distance(d.curve, p)) end
        check(worst < 0.5, kind .. ": every point of it is on it, to " .. worst)
        local mid = samples[math.floor(#samples / 2)]
        check(drawings.hit(c, HERE, mid, 1) == d, kind .. ": clicked")
        check(not drawings.hit(c, HERE, { x = 200, y = 200 }, 1) and not drawings.hit(c, THERE, mid, 1), kind .. ": not far off, not on another surface")
        c.ui.drawing = d.id
        check(not drawings.hit(c, HERE, mid, 1), kind .. ": the selected one is left out")
    end
    -- the nearest of two, and one whose box isn't known yet
    local c = controller()
    add(c, { { x = 0, y = 0 }, { x = 20, y = 0 } })
    local low = add(c, { { x = 0, y = 1.5 }, { x = 20, y = 1.5 } })
    c.ui.drawing = nil
    check(drawings.hit(c, HERE, { x = 10, y = 1 }, 1) == low, "the nearest one")
    low.work.draw.curve_finished = false
    check(drawings.hit(c, HERE, { x = 10, y = 1 }, 1).name == "Drawing 1", "one not drawn yet isn't clicked")
end

-- Export data ----------------------------------------------------------------------------------
do
    local c = controller()
    local f = drawings.new_folder(c)
    drawings.rename(c, f, "North")
    add(c, nil, c.presets[2]).preview = true
    local inner = drawings.new_folder(c)
    c.nodes[inner].draw = false
    add(c, { { x = 1, y = 2 }, { x = 30, y = 4 }, { x = 50, y = 9 } }, c.presets[2])
    c.ui.node = drawings.ROOT
    add(c)
    check(outline(c) == "North[D1,F[D2]],D3", "set up")
    local data = helpers.deepcopy(drawings.to_data(c, drawings.ROOT))
    check(data.format == "bezierio-drawings" and data.version == 1 and #data.nodes == 2 and #data.presets == 2, "everything: the root's nodes, each preset once")
    check(#drawings.to_data(c, f).presets == 1 and #drawings.to_data(c, f).nodes == 1, "a folder: itself, the presets used in it")

    -- into another player's tree
    local to = controller()
    to.presets[2].name = "Mine"
    local ids, missing = drawings.from_data(to, helpers.deepcopy(data), THERE, make_layer)
    check(ids and #ids == 2 and #missing == 0 and outline(to) == outline(c), "the same tree: " .. outline(to))
    check(#to.presets == 2, "presets with the same layers are reused, whatever their names")
    local first = to.nodes[to.nodes[ids[1]].children[1]]
    check(first.preset == to.presets[2] and first.preview and first.surface == THERE and #first.curve.points == 2, "its curve, toggles and preset, on the surface given")
    check(to.nodes[to.nodes[ids[1]].children[2]].draw == false, "a folder's toggle too")
    check(helpers.canonical_table(drawings.to_data(to, 1).nodes) == helpers.canonical_table(data.nodes), "exported again the same")

    -- a preset the player doesn't have
    to = controller()
    to.presets = { { name = "B", layers = { [0] = wall(0, 7) } } }
    presets.init(to)
    ids = drawings.from_data(to, helpers.deepcopy(data), HERE, make_layer)
    check(ids and #to.presets == 3 and to.presets[2].name == "B 2" and to.presets[3].name == "A", "others are added, named apart")

    -- the same layers, but following the rails: another preset
    to = controller()
    to.presets[2].follow_rails = true
    ids = drawings.from_data(to, helpers.deepcopy(data), HERE, make_layer)
    check(ids and #to.presets == 3 and presets.follow(to.presets[3]) == nil, "one following the rails isn't taken for one that doesn't")
    local followed = helpers.deepcopy(data)
    followed.presets[1].follow_rails, followed.presets[2].follow_rails = true, true
    ids = drawings.from_data(to, followed, HERE, make_layer)
    check(ids and #to.presets == 4 and presets.follow(to.presets[4]), "nor the other way round; one that does is reused")

    -- too many presets: refused whole
    to = controller()
    to.presets = {}
    for i = 1, presets.MAX_PRESETS - 1 do to.presets[i] = { name = "P" .. i, layers = { [0] = wall(0, 10 + i) } } end
    local none, err = drawings.from_data(to, helpers.deepcopy(data), HERE, make_layer)
    check(none == nil and err == "too-many" and #to.presets == presets.MAX_PRESETS - 1 and outline(to) == "", "no room for its presets: nothing added")

    -- an item this game doesn't have
    local odd = helpers.deepcopy(data)
    odd.presets[1].layers[1].item = "gone"
    ids, missing = drawings.from_data(controller(), odd, HERE, make_layer)
    check(ids and missing[1] == "gone" and #missing == 1, "a missing item is named, once")

    -- broken data: an error, nothing added
    local function refused(change, want, what)
        local broken, into = helpers.deepcopy(data), controller()
        broken = change(broken) or broken
        local ok, result, why = pcall(drawings.from_data, into, broken, HERE, make_layer)
        check(ok and result == nil and why == want and outline(into) == "" and #into.presets == 2, what .. ": " .. tostring(ok and why or result))
    end
    refused(function() return "text" end, "not-drawings", "not a table")
    refused(function(d) d.format = "bezierio-preset" end, "not-drawings", "another format")
    refused(function(d) d.version = 2 end, "unknown-version", "a later version")
    refused(function(d) d.nodes = {} end, "not-drawings", "nothing in it")
    refused(function(d) d.nodes = { 5 } end, "not-drawings", "a node that's a number")
    refused(function(d) d.presets = nil end, "not-drawings", "no presets")
    refused(function(d) d.presets[1] = { format = "x" } end, "not-drawings", "a broken preset")
    refused(function(d) d.nodes[2].preset = 9 end, "not-drawings", "a preset that isn't there")
    refused(function(d) d.nodes[2].curve = nil end, "not-drawings", "no curve")
    refused(function(d) d.nodes[2].curve.version = 99 end, "unknown-version", "a curve of a later version")
    refused(function(d)
        local node = d.nodes[2]
        for _ = 1, 200 do node = { name = "deep", children = { node } } end
        d.nodes = { node }
    end, "not-drawings", "folders too deep")
end

print(string.format("%d/%d drawing checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
