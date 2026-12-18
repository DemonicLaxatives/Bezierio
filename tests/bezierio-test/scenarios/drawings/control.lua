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

flow.run("drawings")
