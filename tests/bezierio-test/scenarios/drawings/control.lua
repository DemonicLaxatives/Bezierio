-- Many drawings at once: selecting them in the world, letting go, builds in line,
-- surfaces.
-- tests/run.sh drawings
local flow = require("__bezierio-test__/lib/flow")
local P, dev, check, el, step = flow.P, flow.dev, flow.check, flow.el, flow.step
local controller, layers = flow.controller, flow.layers

-- (what dev returns is copied each time: compare names and ids, not tables)
local function ui() return controller().ui end
local function node(id) return controller().nodes[id] end
--- Render objects a drawing has: its curve's, its preview's.
local function drawn(id)
  local s = dev("storage").sprites[P].drawings[id]
  local function valid(list)
    local n = 0
    for _, o in pairs(list or {}) do if o.valid then n = n + 1 end end
    return n
  end
  return valid(s and s.curve), valid(s and s.preview)
end
--- Two clicks on empty ground.
local function line(x1, y1, x2, y2)
  dev("pointer", P, { x = x1, y = y1 })
  dev("pointer", P, { x = x2, y = y2 })
end
--- Let go of the drawing: a right click on empty ground.
local function let_go() dev("pointer_remove", P, { x = 90, y = 90 }) end
local function at(list, x, y)
  for _, e in pairs(list) do if math.abs(e.position.x - x) < 1 and math.abs(e.position.y - y) < 1 then return e end end
end

step("setup: the first drawing", function(player)
  flow.prepare_ground(player.surface)
  storage.draw_off = true -- (Draw stays on, as new drawings have it)
  flow.open_window(player)
  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
  check(ui().drawing == nil and el(player, "draw_curve").toggled and not el(player, "preview_build").toggled, "none yet: Draw on, Preview off")
  dev("click", P, "preview_build")
  check(ui().drawing == nil and controller().draft.preview, "Preview on for the one to come")
  dev("click", P, "pointer_button")
  dev("pointer_remove", P, { x = 0, y = 0 })
  check(ui().drawing == nil and #controller().nodes[1].children == 0, "nothing to let go of")
  line(-40, 0, 40, 0)
  local d = node(ui().drawing)
  check(d and d.name == "Drawing 1" and d.surface == player.surface and d.preview, "two clicks: Drawing 1, selected")
  storage.first = d.id
end, "idle")

step("let go, and start another with another preset", function(player)
  local curve, preview = drawn(storage.first)
  check(curve > 0 and preview > 0, "drawn and previewed: " .. curve .. ", " .. preview)
  storage.curve, storage.preview = curve, preview
  let_go()
  check(ui().drawing == nil and el(player, "no_points") and #controller().nodes[1].children == 1, "let go: nothing selected, the drawing stays")
  dev("click", P, "preset_new")
  dev("click", P, "layer_select_0")
  dev("set_elem", P, "layer_type", { name = "small-electric-pole", quality = "normal" })
  dev("click", P, "layer_ok")
  check(node(storage.first).preset.name == "Default" and controller().draft.preset.name == "Preset", "the new preset is the next drawing's only")
  line(-40, 20, 40, 20)
  storage.second = ui().drawing
  check(node(storage.second).name == "Drawing 2" and node(storage.second).preview and #node(storage.first).curve.points == 2, "Drawing 2, the first left alone")
end, "idle")

step("both drawn; the first one's plan was dropped", function()
  local curve, preview = drawn(storage.first)
  check(curve == storage.curve and preview == storage.preview, "the first drawn as before")
  local c2, p2 = drawn(storage.second)
  check(c2 > 0 and p2 > 0, "the second too")
  check(node(storage.first).work.plan == nil and node(storage.first).box and node(storage.second).work.plan, "only the selected one keeps its plan")
  storage.ids = {}
  for i, o in pairs(dev("storage").sprites[P].drawings[storage.first].preview) do storage.ids[i] = o.id end
end)

step("a click on the first one's curve selects it", function(player)
  dev("pointer", P, { x = 10, y = 0.6 })
  check(ui().drawing == storage.first and #controller().curve.points == 2, "selected, no point added")
  check(layers()[0].name == "stone-wall" and el(player, "preset_select").selected_index == 1 and el(player, "layer_label_0"), "its preset with it")
  check(el(player, "cp_y_1").text == "0", "its points listed")
end, "idle")

step("... planned again, not drawn again", function(player)
  check(node(storage.first).work.plan.plan.done and el(player, "totals").visible, "planned, the totals shown")
  local same = true
  for i, o in pairs(dev("storage").sprites[P].drawings[storage.first].preview) do same = same and o.id == storage.ids[i] end
  check(same, "the same render objects")
  -- its own points come before another drawing's curve
  dev("pointer", P, { x = 10, y = 19.5 })
  check(ui().drawing == storage.second, "the second selected")
  dev("pointer", P, { x = 40, y = 20 })
  check(ui().drawing == storage.second and ui().selected_point == 2, "a click on an own point picks it")
  dev("pointer", P, { x = 30, y = 0 })
  check(ui().drawing == storage.second and controller().curve.points[2].y == 0, "with a point picked, a click on another curve moves it there")
  dev("pointer", P, { x = 40, y = 20 })
  dev("pointer_remove", P, { x = 0, y = 0 })
  check(ui().selected_point == nil and ui().drawing == storage.second, "a right click unpicks first")
  dev("pointer", P, { x = 50, y = 60 })
  check(#controller().curve.points == 3 and ui().drawing == storage.second, "a click on empty ground adds a point")
  dev("pointer_remove", P, { x = 50, y = 60 })
  check(#controller().curve.points == 2, "a right click on it removes it")
end, "idle")

step("a preset's edit reaches every drawing using it", function()
  let_go()
  line(-40, 40, 40, 40)
  storage.third = ui().drawing
  check(node(storage.third).preset.name == "Preset" and node(storage.second).preset.name == "Preset", "the third has the second's preset")
  storage.revision = { node(storage.first).revision, node(storage.second).revision }
  dev("click", P, "layer_select_0")
  dev("set_elem", P, "layer_type", { name = "medium-electric-pole", quality = "normal" })
  dev("click", P, "layer_ok")
  check(node(storage.second).revision > storage.revision[2] and node(storage.first).revision == storage.revision[1], "the second planned again, the first not")
end, "idle")

step("three builds in line", function(player)
  player.cheat_mode = false
  dev("click", P, "normal_build")
  dev("pointer", P, { x = 10, y = 0 })
  dev("click", P, "normal_build")
  dev("pointer", P, { x = 10, y = 20 })
  dev("click", P, "normal_build")
  check(ui().drawing == storage.second and #controller().work.builds == 3, "three waiting")
end, "idle")

step("... all three built, each with its preset", function(player)
  local walls, poles = flow.ghosts(player.surface, "stone-wall"), flow.ghosts(player.surface, "medium-electric-pole")
  check(at(walls, 0.5, -0.5) and not at(walls, 0.5, 19.5), "walls along the first")
  local second, third = 0, 0
  for _, p in pairs(poles) do
    if math.abs(p.position.y - 20) < 2 then second = second + 1 elseif math.abs(p.position.y - 40) < 2 then third = third + 1 end
  end
  check(second > 5 and third > 5 and second + third == #poles, "poles along the others: " .. second .. ", " .. third)
  flow.clear_build(player.surface)
  for _, p in pairs(flow.ghosts(player.surface, "medium-electric-pole")) do p.destroy() end
end)

step("a half-made shape asks for its next step first", function(player)
  let_go()
  dev("select", P, "curve_kind", 2) -- (circle: centre, then radius)
  dev("pointer", P, { x = 10, y = 0 })
  check(ui().drawing == storage.first, "not begun: the curve under the click is selected")
  let_go()
  dev("select", P, "curve_kind", 2)
  dev("pointer", P, { x = 0, y = -20 })
  storage.circle = ui().drawing
  check(node(storage.circle).curve.kind == "circle" and storage.circle ~= storage.first, "begun on empty ground")
  dev("pointer", P, { x = 0, y = 0 })
  check(ui().drawing == storage.circle and #controller().curve.handles.circle == 2, "its radius set by a click on the first one's curve")
  dev("pointer", P, { x = 30, y = 20 })
  check(ui().drawing == storage.second, "finished: a click on another curve selects that")
  dev("pointer_remove", P, { x = 90, y = 90 })
  dev("select", P, "curve_kind", 9)
end, "idle")

step("freehand: a click on a curve selects it, a drag from there draws nothing", function()
  check(controller().curve.kind == "freehand" and ui().drawing == nil, "a new one, freehand")
  dev("pointer", P, { x = -40, y = 60 })
  dev("stroke", P, { { x = -40, y = 60 }, { x = -20, y = 70 }, { x = 0, y = 60 } })
  storage.sketch = ui().drawing
  check(storage.sketch and #controller().curve.handles.freehand >= 2, "a stroke is a drawing")
  let_go()
  check(ui().drawing == nil and controller().curve.kind == "freehand", "let go with the pencil")
  dev("pointer", P, { x = 20, y = 60 })
  dev("stroke", P, { { x = 20, y = 60 }, { x = 40, y = 70 }, { x = 60, y = 60 } })
  check(ui().drawing ~= storage.sketch, "another stroke, another drawing")
end, "idle")

step("... not over the drawing it selects", function(player)
  local before = serpent.line(node(storage.sketch).curve.handles.freehand)
  local second_stroke = ui().drawing
  dev("pointer", P, { x = -20, y = 70 })
  check(ui().drawing == storage.sketch, "clicked: selected")
  dev("stroke", P, { { x = -20, y = 70 }, { x = -18, y = 71 }, { x = -16, y = 72 } })
  check(serpent.line(node(storage.sketch).curve.handles.freehand) == before and ui().stroke == nil, "the mouse moved while clicking: the stroke is kept")
  -- the next press is a new one
  dev("pointer", P, { x = -60, y = 90 })
  dev("stroke", P, { { x = -60, y = 90 }, { x = -50, y = 80 }, { x = -40, y = 90 } })
  check(serpent.line(node(storage.sketch).curve.handles.freehand) ~= before, "a drag elsewhere replaces it")
  -- shift-drag draws from another curve without selecting it
  dev("pointer_insert", P, { x = 40, y = 70 })
  dev("stroke", P, { { x = 40, y = 70 }, { x = 50, y = 85 } }, nil, true)
  check(ui().drawing == storage.sketch and #node(second_stroke).curve.handles.freehand >= 2, "a shift-drag from another curve adds to this one")
end, "idle")

step("another surface", function(player)
  dev("pointer", P, { x = 10, y = 0 })
  check(ui().drawing == storage.first, "the first selected")
  storage.home = player.surface.name
  local away = game.create_surface("away", { width = 200, height = 200 })
  flow.prepare_ground(away)
  player.teleport({ 0, 10 }, away)
end)

step("... lets go; a drawing there is that surface's", function(player)
  check(ui().drawing == nil, "let go of")
  dev("pointer", P, { x = 10, y = 0 })
  check(#controller().curve.points == 1 and ui().drawing ~= storage.first and node(ui().drawing).surface.name == "away", "a click where the first one is, over there: a new drawing")
  dev("pointer", P, { x = 10, y = 30 })
  storage.away = ui().drawing
end, "idle")

step("... and deleted with the surface, only the picture goes", function(player)
  check(drawn(storage.away) > 0, "drawn there")
  game.delete_surface("away")
end, 5)

step("... the drawing stays in the list", function(player)
  local d = node(storage.away)
  check(player.surface.name == storage.home and ui().drawing == nil and d and not (d.surface and d.surface.valid), "back home, let go of, the drawing kept")
  check(dev("idle", P), "nothing left running")
  dev("click", P, "pointer_button")
  dev("click", P, "settings_button")
end, "idle")

-- The manager ------------------------------------------------------------------------

--- The manager's rows, top to bottom: names set in by level, * the marked one,
--- ! the selected one.
local function rows(player)
  local out = {}
  for _, child in pairs(el(player, "drawing_manager_table").children) do
    local id = child.name:match("^drawing_row_(%d+)$")
    local label = id and child["drawing_label_" .. id]
    if label then
      local level = math.floor(child.style.left_padding / 14)
      out[#out + 1] = string.rep(">", level) .. (type(label.caption) == "table" and "All" or label.caption)
        .. (label.toggled and "*" or "") .. (tonumber(id) == ui().drawing and "!" or "")
    end
  end
  return (table.concat(out, " "):gsub("Drawing ", "D"))
end
local function shows(player, want, what)
  local got = rows(player)
  check(got == want, what .. ": " .. got .. " (not " .. want .. ")")
end

step("manager: a row per drawing, a click selects", function(player)
  dev("click", P, "settings_button")
  check(not player.gui.screen.bezierio_drawing_window, "closed at first")
  dev("click", P, "drawing_manager_button")
  check(player.gui.screen.bezierio_drawing_window and el(player, "drawing_manager_button").toggled, "open")
  shows(player, "All >>D1 >>D2 >>D3 >>D4 >>D5 >>D6 >>D7*", "every drawing")
  dev("click", P, "drawing_label_" .. storage.first)
  check(ui().drawing == storage.first and layers()[0].name == "stone-wall", "a row clicked: selected")
  shows(player, "All >>D1*! >>D2 >>D3 >>D4 >>D5 >>D6 >>D7", "marked")
  check(el(player, "drawing_name").caption == "Drawing 1", "named in the main window")
  dev("click", P, "drawing_label_" .. storage.away)
  check(ui().drawing == storage.first and ui().node == storage.away, "one whose surface is gone is only marked")
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = 30, y = 20 })
  shows(player, "All >>D1 >>D2*! >>D3 >>D4 >>D5 >>D6 >>D7", "selected in the world: its row marked")
end, "idle")

step("manager: folders, moving and renaming", function(player)
  dev("click", P, "drawing_new_folder")
  local f = ui().node
  check(el(player, "drawing_name_" .. f) and ui().drawing == storage.second, "a new folder, its name to be typed")
  dev("set_text", P, "drawing_name_" .. f, "North")
  shows(player, "All >>D1 >>D2! >>D3 >>D4 >>D5 >>D6 >>D7 >North*", "named")
  storage.folder = f
  for _ = 1, 5 do dev("click", P, "drawing_up") end
  shows(player, "All >>D1 >>D2! >North* >>D3 >>D4 >>D5 >>D6 >>D7", "moved up")
  dev("click", P, "drawing_label_" .. storage.second)
  dev("click", P, "drawing_down")
  shows(player, "All >>D1 >North >>>D2*! >>D3 >>D4 >>D5 >>D6 >>D7", "down into the folder")
  dev("click", P, "drawing_new")
  check(ui().drawing == nil and ui().node == storage.second and el(player, "drawing_name").caption[1] == "label.drawing-none", "new: let go of, the folder still marked by it")
  line(-40, -50, 40, -50)
  storage.eighth = ui().drawing
  shows(player, "All >>D1 >North >>>D2 >>>D8*! >>D3 >>D4 >>D5 >>D6 >>D7", "the new one in the folder")
  dev("click", P, "drawing_rename")
  dev("set_text", P, "drawing_name_" .. storage.eighth, "Far wall")
  check(el(player, "drawing_name").caption == "Far wall", "renamed, in the main window too")
  dev("click", P, "drawing_arrow_" .. f)
  shows(player, "All >>D1 >North* >>D3 >>D4 >>D5 >>D6 >>D7", "folded: the folder marked")
  dev("pointer_remove", P, { x = 90, y = 90 })
  dev("pointer", P, { x = 30, y = 20 })
  shows(player, "All >>D1 >North >>>D2*! >>>Far wall >>D3 >>D4 >>D5 >>D6 >>D7", "one in it selected in the world: unfolded")
end, "idle")

step("manager: a folder's toggles hide what's in it", function(player)
  local curve, preview = drawn(storage.second)
  check(curve > 0 and preview > 0, "shown")
  storage.shown = { curve, preview }
  dev("click", P, "drawing_preview_" .. storage.folder)
end, "idle")

step("... its previews", function(player)
  local curve, preview = drawn(storage.second)
  check(curve == storage.shown[1] and preview == 0 and node(storage.second).preview, "the preview gone, the curve not, its own toggle still on")
  check(select(2, drawn(storage.eighth)) == 0 and select(2, drawn(storage.first)) > 0, "the other's in it too, not the ones outside")
  dev("click", P, "drawing_preview_" .. storage.folder)
  dev("click", P, "drawing_draw_1")
end, "idle")

step("... and all curves", function(player)
  local curve, preview = drawn(storage.second)
  check(curve == 0 and preview == storage.shown[2], "the preview back, every curve hidden")
  check(drawn(storage.first) == 0, "the first's too")
  dev("pointer_remove", P, { x = 90, y = 90 })
  dev("click", P, "drawing_draw_1")
end, "idle")

step("... and back; the main window's toggles are the selected one's", function(player)
  check(drawn(storage.second) == storage.shown[1], "shown again")
  dev("click", P, "drawing_label_" .. storage.second)
  dev("click", P, "preview_build")
  check(not el(player, "drawing_preview_" .. storage.second).toggled, "its row follows the main window")
  dev("click", P, "drawing_preview_" .. storage.second)
  check(el(player, "preview_build").toggled, "and the other way round")
end, "idle")

step("manager: copies", function(player)
  dev("click", P, "drawing_label_" .. storage.away)
  dev("click", P, "drawing_copy")
  local copy = node(ui().drawing)
  check(copy and copy.name == "Drawing 7 2" and copy.surface == player.surface and #copy.curve.points == 2, "one from a deleted surface, here and selected")
  dev("click", P, "drawing_delete")
  check(ui().drawing == nil and node(copy.id) == nil and ui().node == 1, "a drawing is deleted at once")
  dev("click", P, "drawing_label_" .. storage.folder)
  dev("click", P, "drawing_copy")
  shows(player, "All >>D1 >North >>>D2 >>>Far wall >North 2* >>>D2 >>>Far wall >>D3 >>D4 >>D5 >>D6 >>D7", "a folder with all in it")
  storage.copied = ui().node
end, "idle")

step("manager: deleting a folder asks first", function(player)
  local inside = node(storage.copied).children[1]
  check(drawn(inside) > 0, "the copies are drawn")
  dev("click", P, "drawing_label_" .. inside)
  dev("click", P, "drawing_label_" .. storage.copied)
  dev("click", P, "drawing_delete")
  check(node(storage.copied) and el(player, "drawing_delete_confirm").visible and tostring(el(player, "drawing_delete_confirm").caption[2]) == "2", "asked: 2 drawings")
  dev("click", P, "drawing_label_" .. storage.copied)
  check(not el(player, "drawing_delete_confirm").visible, "anything else takes it back")
  dev("click", P, "drawing_delete")
  dev("click", P, "drawing_delete")
  check(node(storage.copied) == nil and node(inside) == nil and ui().drawing == nil, "deleted on the second click, and let go of")
  check(dev("storage").sprites[P].drawings[inside] == nil, "its picture too")
  check(not el(player, "drawing_delete").enabled, "nothing to do to the top row")
end, "idle")

step("a preset in use can't be deleted", function(player)
  dev("click", P, "drawing_label_" .. storage.first)
  dev("click", P, "preset_manager_button")
  check(not el(player, "preset_manager_delete_2").enabled and el(player, "preset_manager_delete_2").tooltip[1] == "tooltip.preset-delete-used", "other drawings use it")
  dev("click", P, "preset_manager_new")
  check(node(storage.first).preset.name == "Preset 2" and el(player, "preset_manager_delete_3").enabled, "one only the selected drawing uses can be")
  dev("click", P, "preset_manager_delete_3")
  check(node(storage.first).preset.name == "Preset", "the drawing gets the one selected next")
  dev("click", P, "preset_manager_button")
  dev("click", P, "main_close_button")
  check(not player.gui.screen.bezierio_drawing_window, "the manager closes with the main window")
end)

-- The widgets ------------------------------------------------------------------------

step("widgets: beside the selected drawing", function(player)
  check(ui().drawing and dev("widget", P, "draw"), "shown with the pointer in hand")
  player.clear_cursor()
end, 2)

step("... not without the pointer", function(player)
  check(not dev("widget", P, "draw"), "hidden with the hand empty")
  flow.open_window(player)
  dev("click", P, "layer_ok")
  dev("click", P, "pointer_button")
  let_go()
  player.zoom = 1
  dev("pointer", P, { x = -10, y = -90 })
end)

step("... above a curve going sideways", function(player)
  check(not dev("widget", P, "draw"), "none with one point")
  dev("pointer", P, { x = 10, y = -90 })
end, "idle")

step("... clicked", function(player)
  local first, last = dev("widget", P, "draw"), dev("widget", P, "blueprint")
  check(first and last.x > first.x and first.y < -91 and math.abs((first.x + last.x) / 2 - 10) < 0.01, "in a row above the last click")
  local points, id = #controller().curve.points, ui().drawing
  storage.preview = node(id).preview
  dev("pointer", P, dev("widget", P, "preview"))
  check(node(id).preview == not storage.preview and el(player, "preview_build").toggled == node(id).preview, "Preview toggled, the window's button too")
  check(#controller().curve.points == points and ui().drawing == id, "and nothing else")
  dev("pointer_remove", P, dev("widget", P, "preview"))
  check(ui().drawing == id, "a right click on them does nothing")
  if not node(id).preview then dev("pointer", P, dev("widget", P, "preview")) end
  dev("pointer", P, dev("widget", P, "forced"))
  check(controller().work.builds[1].mode == "forced", "a build asked for")
end, "idle")

step("... the same size on screen at any zoom", function(player)
  local s = dev("storage").sprites[P].widget
  check(#s == 2 * (1 + 2 * 6), "a panel, six buttons and icons, in the world and on the map: " .. #s)
  local function width() return dev("widget", P, "blueprint").x - dev("widget", P, "draw").x end
  storage.width = width()
  player.zoom = 0.5
end, 3)

step("... zoomed out: twice as wide in the world", function(player)
  local width = dev("widget", P, "blueprint").x - dev("widget", P, "draw").x
  check(math.abs(width - 2 * storage.width) < 0.01, width .. " tiles, " .. storage.width .. " before")
  player.zoom = 1
  local id = ui().drawing
  dev("pointer", P, { x = 10, y = -90 }) -- (its last point)
  dev("pointer_remove", P, { x = 90, y = 0 })
  dev("pointer", P, { x = 10, y = -75 })
  dev("pointer", P, { x = 10, y = -60 })
  check(ui().drawing == id, "the curve turned down")
end, "idle")

step("... left of a curve going down; gone with the pointer", function(player)
  local first, last = dev("widget", P, "draw"), dev("widget", P, "blueprint")
  check(last.x < 10 and math.abs(first.y + 60) < 0.01, "left of the last click")
  storage.old = {}
  for i, o in pairs(dev("storage").sprites[P].widget) do storage.old[i] = o end
  dev("click", P, "pointer_button")
end, 2)

step("... no objects left", function()
  check(not dev("widget", P, "draw") and dev("storage").sprites[P].widget == nil, "hidden")
  for _, o in pairs(storage.old) do check(not o.valid, "destroyed") end
end)

-- Import and export --------------------------------------------------------------------

step("export a folder as a string, and back in", function(player)
  dev("click", P, "drawing_manager_button")
  dev("click", P, "drawing_label_" .. storage.folder)
  dev("click", P, "drawing_export")
  local text = el(player, "drawing_string").text
  local data = helpers.json_to_table(helpers.decode_string(text) --[[@as string]])
  check(data and data.format == "bezierio-drawings" and data.nodes[1].name == "North" and #data.nodes[1].children == 2 and #data.presets == 1,
    "the folder, its drawings and their preset")
  dev("click", P, "drawing_label_1")
  check(not player.gui.screen.bezierio_string_window, "another row marked: the string closed")
  dev("click", P, "drawing_import")
  el(player, "drawing_import_text").text = "nonsense"
  dev("click", P, "drawing_import_confirm")
  check(player.gui.screen.bezierio_string_window, "nonsense: still open")
  local presets = #controller().presets
  el(player, "drawing_import_text").text = text
  dev("click", P, "drawing_import_confirm")
  local f = node(ui().node)
  check(not player.gui.screen.bezierio_string_window and f.name == "North 2" and f.parent == 1 and #f.children == 2, "imported, marked")
  check(#controller().presets == presets and node(f.children[1]).preset.name == "Preset", "with the preset the player has")
  storage.imported = f.id
end, "idle")

step("... drawn, then exported to a blueprint book", function(player)
  local inside = node(storage.imported).children
  local curve, preview = drawn(inside[1])
  check(curve > 0 and preview > 0, "drawn like the original")
  -- a folder in it with a drawing that lays only tiles, one that builds nothing, one not begun
  dev("click", P, "drawing_new_folder")
  dev("set_text", P, "drawing_name_" .. ui().node, "Inner")
  dev("click", P, "pointer_button")
  dev("click", P, "drawing_new")
  dev("select", P, "curve_kind", 1)
  dev("click", P, "preset_new")
  dev("click", P, "layer_select_0")
  dev("set_elem", P, "layer_type", { name = "stone-brick", quality = "normal" })
  dev("click", P, "layer_ok")
  line(-60, 33, -40, 33)
  storage.path = ui().drawing
  dev("click", P, "drawing_new")
  dev("click", P, "preset_new")
  line(-60, 44, -40, 44)
  dev("click", P, "drawing_label_" .. storage.imported)
  dev("click", P, "drawing_book_export")
  check(controller().work.book, "made over the next ticks")
end, "idle")

step("... folders as books in it, blueprints of all they build", function(player)
  local book = player.cursor_stack
  check(book.valid_for_read and book.is_blueprint_book and book.label == "North 2", "in the cursor, named after the folder")
  local inv = book.get_inventory(defines.inventory.item_main) --[[@as LuaInventory]]
  local out = {}
  for i = 1, #inv do if inv[i].valid_for_read then out[#out + 1] = inv[i] end end
  check(#out == 3 and out[1].is_blueprint and out[1].label == "Drawing 2" and out[2].label == "Far wall" and out[3].is_blueprint_book and out[3].label == "Inner", "two blueprints and a book")
  local bp = out[1]
  check(bp.blueprint_absolute_snapping and bp.get_blueprint_entity_count() > 5, "everything it builds, snapping onto where it is")
  local nested = out[3].get_inventory(defines.inventory.item_main) --[[@as LuaInventory]]
  check(nested[1].valid_for_read and (#nested == 1 or not nested[2].valid_for_read), "what builds nothing left out")
  check(#nested[1].get_blueprint_tiles() > 10 and nested[1].get_blueprint_entity_tag(1, "bezierio").curve, "tiles, a carrier for the curve")
  check(controller().work.book == nil, "done")
  -- and back in, at the top
  dev("click", P, "drawing_label_1")
  local presets = #controller().presets
  dev("click", P, "drawing_book_import")
  local f = node(ui().node)
  check(f.name == "North 2 2" and f.parent == 1 and #f.children == 3 and #controller().presets == presets, "the folder again, no new presets")
  local inner = node(f.children[3])
  check(inner.name == "Inner" and #inner.children == 1 and node(inner.children[1]).preset.layers[0].type == "tile", "the folder in it, its drawing")
  local a, b = node(node(storage.imported).children[1]).curve, node(f.children[1]).curve
  check(serpent.line(a.points) == serpent.line(b.points) and node(f.children[1]).surface == player.surface, "the same curve, here")
  storage.back = f.id
end, "idle")

step("... everything, and a single drawing", function(player)
  player.clear_cursor()
  dev("click", P, "drawing_label_" .. storage.back)
  dev("click", P, "drawing_delete")
  dev("click", P, "drawing_delete")
  dev("click", P, "drawing_label_" .. storage.first)
  dev("click", P, "drawing_book_export")
end, "idle")

step("... come back without a folder of their own", function(player)
  check(player.cursor_stack.label == "Bézierio drawings", "one drawing: a book for no folder")
  local count = #node(1).children
  dev("click", P, "drawing_label_1")
  dev("click", P, "drawing_book_import")
  check(#node(1).children == count + 1 and ui().drawing and node(ui().drawing).name == "Drawing 1 2", "imported beside the others, selected")
  dev("click", P, "drawing_delete")
  dev("click", P, "drawing_book_export")
end, "idle")

step("... nothing held, or nothing in it", function(player)
  local count = #node(1).children
  dev("click", P, "drawing_book_import")
  check(#node(1).children == 2 * count, "all of them: " .. #node(1).children .. ", " .. count .. " before")
  player.clear_cursor()
  dev("click", P, "drawing_book_import")
  player.cursor_stack.set_stack { name = "blueprint", count = 1 }
  dev("click", P, "drawing_book_import")
  check(#node(1).children == 2 * count, "nothing to import")
  player.clear_cursor()
end, "idle")

flow.run("drawings")
