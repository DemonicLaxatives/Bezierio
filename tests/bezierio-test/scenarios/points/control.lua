-- Editing the curve: the pointer in the world, the point list, closed loops.
-- tests/run.sh points
local flow = require("__bezierio-test__/lib/flow")
local P, dev, check, el, step = flow.P, flow.dev, flow.check, flow.el, flow.step
local controller, point_count = flow.controller, flow.point_count

step("setup + open window", function(player)
  flow.prepare_ground(player.surface)
  flow.open_window(player)
  check(el(player, "no_points"), "empty point list shows a hint")
end)

step("pointer puts the hand away first", function(player)
  local inventory = player.get_main_inventory()
  player.cursor_stack.set_stack { name = "iron-plate", count = 10 }
  dev("click", P, "pointer_button")
  check(player.cursor_stack.valid_for_read and player.cursor_stack.name == "bezierio-pencil"
    and inventory.get_item_count("iron-plate") == 10, "pointer (the pencil) in the cursor, plates in the inventory")
  dev("click", P, "pointer_button")
  inventory.clear()
  -- a full inventory: the hand is kept, no pointer
  while inventory.insert { name = "stone", count = 1000 } > 0 do end
  player.cursor_stack.set_stack { name = "iron-plate", count = 10 }
  dev("click", P, "pointer_button")
  check(player.cursor_stack.valid_for_read and player.cursor_stack.name == "iron-plate"
    and player.cursor_stack.count == 10 and not el(player, "pointer_button").toggled, "full inventory: hand kept, button off")
  player.cursor_stack.clear()
  inventory.clear()
end)

step("pointer adds points", function(player)
  dev("click", P, "pointer_button")
  check(player.cursor_stack.valid_for_read and player.cursor_stack.name == "bezierio-pencil", "pointer (the pencil) in cursor")
  dev("pointer", P, { x = -30.3, y = 5 })
  dev("pointer", P, { x = 0, y = -40 })
  dev("pointer", P, { x = 99, y = 99 }, "cp_x_1") -- click on a GUI element: ignored
  dev("pointer", P, { x = 98, y = 98 }, true)     -- over a GUI, no element reported: ignored
  dev("pointer", P, { x = 30, y = 5 })
  check(point_count() == 3, "3 points: " .. point_count())
  check(el(player, "cp_x_1").text == "-30.3" and el(player, "cp_y_3").text == "5", "point list shows coordinates")
end)

step("pointer selects, moves and removes points", function(player)
  local function selected() return controller().ui.selected_point end
  dev("pointer", P, { x = 0.4, y = -39.5 })        -- near P2: select it
  check(selected() == 2 and el(player, "cp_label_2").toggled, "P2 selected, list shows it")
  dev("pointer", P, { x = 0, y = -35 })            -- move it
  local p2 = controller().curve.points[2]
  check(selected() == 2 and p2.x == 0 and p2.y == -35, "P2 moved and still selected")
  dev("pointer", P, { x = 0, y = -40 })            -- move it back
  check(controller().curve.points[2].y == -40 and point_count() == 3, "moved back, nothing added")
  dev("select_step", P, 1)
  check(selected() == 3, "alt+wheel: next point")
  dev("select_step", P, 1)
  check(selected() == 1, "alt+wheel: wraps to P1")
  dev("select_step", P, -1)
  check(selected() == 3 and el(player, "cp_label_3").toggled and not el(player, "cp_label_1").toggled, "alt+wheel: previous")
  dev("pointer_remove", P, { x = 0, y = 0 })       -- right-click: deselect
  check(selected() == nil and point_count() == 3, "deselected, nothing removed")
  dev("select_step", P, 1)
  check(selected() == nil, "no cycling without a selection")
  dev("pointer", P, { x = 20, y = 20 })            -- nothing selected: P4 added
  check(point_count() == 4, "P4 added")
  dev("pointer_remove", P, { x = 20.5, y = 19.5 }) -- right-click near P4
  check(point_count() == 3, "P4 removed")
end)

step("pointer inserts points, reverse", function(player)
  dev("pointer_insert", P, { x = -16, y = -20 })    -- shift+click beside the P1-P2 stretch
  local points = controller().curve.points
  check(#points == 4 and points[2].x == -16 and points[2].y == -20, "inserted as P2")
  check(controller().ui.selected_point == 2, "inserted point selected")
  dev("click", P, "cp_delete_2")
  check(point_count() == 3 and controller().ui.selected_point == nil, "deleted, selection gone")
  dev("pointer_insert", P, { x = 35, y = 8 })      -- past the end: appended
  check(point_count() == 4 and controller().curve.points[4].x == 35, "inserted past the end")
  dev("click", P, "cp_delete_4")

  dev("click", P, "cp_label_3")
  dev("click", P, "reverse_points")
  points = controller().curve.points
  check(points[1].x == -30.3 and points[3].x == 30 and controller().ui.selected_point == 3, "reversed: points and selection unchanged")
  check(controller().curve.reversed.catmull_rom == true and el(player, "reverse_points").toggled, "reversed, button shows it")
  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
  local plan = dev("plan", P)
  check(plan.entities[1] and math.abs(plan.entities[1].position.x - 30) < 3, "the curve now starts at P3")
  dev("click", P, "reverse_points")
  check(not controller().curve.reversed.catmull_rom and not el(player, "reverse_points").toggled, "reversed back")
  dev("click", P, "cp_label_3")
  check(controller().ui.selected_point == nil, "list button deselects")
end)

step("point list edits", function(player)
  dev("set_text", P, "cp_x_3", "abc")
  check(el(player, "cp_x_3").text == "30", "invalid input reverted")
  dev("pointer", P, { x = 10, y = 10 })
  check(point_count() == 4, "P4 added")
  dev("click", P, "cp_delete_4")
  check(point_count() == 3 and not el(player, "cp_x_4"), "P4 deleted from the list")
  dev("click", P, "pointer_button") -- put the pointer away
  check(not player.cursor_stack.valid_for_read, "pointer put away")
  dev("click", P, "cp_label_2")      -- selecting in the list takes the pointer
  check(controller().ui.selected_point == 2 and player.cursor_stack.valid_for_read
    and el(player, "pointer_button").toggled, "list selection takes the pointer")
  dev("click", P, "cp_label_2")
  dev("click", P, "pointer_button")
  check(not player.cursor_stack.valid_for_read and controller().ui.selected_point == nil, "pointer put away again")
end)

step("draw curve", function(player)
  dev("click", P, "draw_curve")
  check(controller().ui.draw_curve, "draw toggled on")
end, "idle")

--- The mod's objects drawn on the map, by type, and the widest map line and
--- largest map circle (the curve, a point marker).
local function on_map()
  local count, width, radius = {}, 0, 0
  for _, o in pairs(rendering.get_all_objects("Bezierio")) do
    if o.valid and o.render_mode == "chart" then
      count[o.type] = (count[o.type] or 0) + 1
      if o.type == "line" then width = math.max(width, o.width) end
      if o.type == "circle" then radius = math.max(radius, o.radius) end
    end
  end
  return count, width, radius
end

local function map_lines() return on_map().line or 0 end

step("curve rendered", function(player)
  check(dev("render_count") > 10, "curve sprites drawn: " .. dev("render_count"))
  local count, width, radius = on_map()
  local view = controller().view
  check((count.line or 0) > 10, "the curve on the map too: " .. tostring(count.line))
  check((count.circle or 0) == #controller().curve.points and (count.text or 0) == #controller().curve.points,
    "the control points and their labels on the map")
  check(width == view.curve_width * view.map_scale, "map curve width scaled: " .. width)
  check(radius == 0.5 * view.map_scale, "map point markers scaled: " .. radius)
  dev("click", P, "settings_button")
  dev("set_value", P, "view_map_scale", 6)
  dev("click", P, "settings_button")
end, "idle")

step("a larger map scale", function(player)
  local _, width, radius = on_map()
  check(controller().view.map_scale == 6 and width == controller().view.curve_width * 6 and radius == 3,
    "redrawn larger: width " .. width .. ", radius " .. radius)
  dev("click", P, "settings_button")
  dev("set_checked", P, "setting_draw_on_map", false)
  dev("click", P, "settings_button")
end, "idle")

step("map drawing off: the curve and points in the world only", function(player)
  check(controller().settings.draw_on_map == false, "setting off")
  check(next((on_map())) == nil and dev("render_count") > 10, "nothing on the map, world ones redrawn: " .. map_lines())
  dev("click", P, "settings_button")
  dev("set_checked", P, "setting_draw_on_map", true)
  dev("click", P, "view_reset")
  dev("click", P, "settings_button")
end, "idle")

step("map drawing on again", function(player)
  check(map_lines() > 10 and controller().view.map_scale == 3, "the curve back on the map, scale reset: " .. map_lines())
end)

step("closed loop", function(player)
  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
  dev("click", P, "closed_loop")
  check(controller().curve.closed == true and el(player, "closed_loop").toggled, "closed loop toggled on")
  local plan = dev("plan", P)
  check(plan.closed and #plan.entities > 100, "closed loop planned: " .. #plan.entities)
  dev("click", P, "closed_loop")
  check(controller().curve.closed == false, "and off")
end)

step("key bindings for the buttons", function(player)
  local draw = controller().ui.draw_curve
  dev("input", P, "bezierio-toggle-draw")
  check(controller().ui.draw_curve == not draw and el(player, "draw_curve").toggled == not draw, "Draw toggled, its button follows")
  dev("input", P, "bezierio-toggle-draw")
  dev("input", P, "bezierio-toggle-closed")
  check(controller().curve.closed == true and el(player, "closed_loop").toggled, "closed loop by key")
  dev("input", P, "bezierio-toggle-closed")
  dev("input", P, "bezierio-reverse")
  check(controller().curve.reversed.catmull_rom == true and el(player, "reverse_points").toggled, "reversed by key")
  dev("input", P, "bezierio-reverse")
  check(not controller().curve.reversed.catmull_rom and not el(player, "reverse_points").toggled, "and back")
end)

step("shapes with the pointer", function(player)
  local function active() return controller().curve.handles[controller().curve.kind] end
  local function value(name) return tonumber(el(player, "param_" .. name .. "_value").text) end
  local function selected() return controller().ui.selected_point end
  local spline = controller().curve.points
  dev("select", P, "curve_kind", 2) -- circle
  check(controller().curve.kind == "circle" and not el(player, "closed_loop").visible, "circle selected, no closed toggle")
  check(not el(player, "definition_tabs") and el(player, "definition_hint").caption[1] == "bezierio-step.radius-center",
    "one definition, no tabs; says what to click first")
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = 0.5, y = 0.5 })      -- centre
  dev("pointer", P, { x = 0.5, y = -9.5 })     -- radius 10
  dev("pointer", P, { x = 30, y = 30 })        -- all set, nothing there: ignored
  check(#active() == 2 and value("radius") == 10, "two handles, radius 10")
  local plan = dev("plan", P)
  check(plan.closed and #plan.entities > 40, "circle planned: " .. #plan.entities)
  for _, e in pairs(plan.entities) do
    local d = math.sqrt((e.position.x - 0.5) ^ 2 + (e.position.y - 0.5) ^ 2)
    check(d > 8.5 and d < 11.5, "wall on the circle")
  end

  -- the centre picked: each click sets it, and it stays picked
  dev("pointer", P, { x = 0.5, y = 0.5 })      -- pick C
  check(selected() == 1 and el(player, "step_select_1").toggled, "centre picked")
  dev("pointer", P, { x = 10.5, y = 0.5 })
  dev("pointer", P, { x = 20.5, y = 0.5 })
  check(active()[1].x == 20.5 and active()[2].x == 20.5 and active()[2].y == -9.5 and selected() == 1,
    "circle moved with its centre, twice; still picked")
  dev("pointer_remove", P, { x = 0, y = 0 })   -- unpick
  check(selected() == nil, "right-click unpicks")
  dev("click", P, "reverse_points")
  check(controller().curve.reversed.circle == true and el(player, "reverse_points").toggled, "reverse flips the circle's direction")

  -- move mode: clicks move the centre there; right-click ends it
  dev("click", P, "move_curve")
  check(controller().ui.pointer_mode == "move", "move mode on")
  dev("pointer", P, { x = -10.5, y = 5.5 })
  check(active()[1].x == -10.5 and active()[1].y == 5.5 and active()[2].y == -4.5, "moved to the click")
  dev("pointer_remove", P, { x = 0, y = 0 })
  check(controller().ui.pointer_mode == nil and not el(player, "move_curve").toggled, "right-click ends move mode")

  -- an ellipse by its axes: B by its distance from the A axis
  dev("select", P, "curve_kind", 3)
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 20, y = 0 }, { x = 12, y = 6 } }) do dev("pointer", P, at) end
  check(value("semi-axis-a") == 20 and value("semi-axis-b") == 6, "axes: 20 x 6")

  -- an arc: centre, radius, sweep
  dev("select", P, "curve_kind", 4)
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 0, y = -15 }, { x = 30, y = 0 } }) do dev("pointer", P, at) end
  check(#active() == 3 and not dev("plan", P).closed and #dev("plan", P).entities > 10, "arc planned")
  check(value("radius") == 15 and value("sweep") == 90, "radius 15, 90 degrees (the sweep click's distance doesn't count)")

  -- a rectangle, a hexagon, a spiral and a wave
  dev("select", P, "curve_kind", 5)
  check(el(player, "definition_hint").caption[1] == "bezierio-step.size-center", "rectangle: centre first")
  for _, at in ipairs({ { x = 0.5, y = 0.5 }, { x = 20.5, y = 10.5 } }) do dev("pointer", P, at) end
  dev("set_value", P, "param_corner-radius_slider", 4)
  check(value("width") == 40 and value("height") == 20 and value("corner-radius") == 4, "rectangle 40 x 20, corner radius 4")
  plan = dev("plan", P)
  check(plan.closed and #plan.entities > 80, "rectangle planned: " .. #plan.entities)
  dev("select", P, "curve_kind", 6)
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 15, y = 0 } }) do dev("pointer", P, at) end
  check(value("sides") == 6 and value("circumradius") == 15 and #dev("plan", P).entities > 0, "hexagon of radius 15")
  dev("select", P, "curve_kind", 7)
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 3, y = 0 }, { x = 11, y = 0 }, { x = -27, y = 0 } }) do dev("pointer", P, at) end
  check(value("gap") == 8 and math.abs(value("turns") - 3.5) < 0.01, "spiral: 3.5 turns, 8 apart")
  check(#dev("plan", P).entities > 100, "spiral planned")
  dev("select", P, "curve_kind", 8)
  check(el(player, "definition_hint").caption[1] == "bezierio-step.ends-wave-start", "wave: start first")
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 60, y = 0 }, { x = 7.5, y = 5 } }) do dev("pointer", P, at) end
  check(value("half-waves") == 4 and math.abs(value("amplitude")) == 5, "wave: the crest sets 4 half-waves, amplitude 5")
  dev("pointer", P, { x = 0, y = 0 })          -- pick the start
  dev("pointer", P, { x = 0, y = 10 })         -- set it: the start alone
  check(active()[1].y == 10 and active()[2].y == 0 and selected() == 1, "a wave's start moves alone, still picked")
  dev("pointer_remove", P, { x = 0, y = 0 })
  dev("select", P, "curve_kind", 1)
  check(controller().curve.kind == "catmull_rom" and el(player, "closed_loop").visible
    and #controller().curve.points == #spline and el(player, "cp_label_1").caption == "P1", "back to the curve, points kept")

  dev("click", P, "move_curve")
  dev("pointer", P, { x = 100, y = 100 })
  local p = controller().curve.points
  check(math.abs((p[1].x + p[3].x) / 2 - 100) <= 0.5, "spline moved by its middle, by whole tiles")
  dev("pointer", P, { x = 0, y = -17.5 })      -- back roughly where it was
  dev("pointer_remove", P, { x = 0, y = 0 })
  dev("click", P, "pointer_button")
end, "idle")

-- With only the curve shown, a slider that scales it moves the drawn curve and its
-- samples instead of sampling and drawing it again (jobs.lua start_move)
local function curve_lines() return dev("storage").sprites[P].drawings[controller().ui.drawing].curve end
local drawn
step("the circle drawn", function(player)
  dev("select", P, "curve_kind", 2)
end, "idle")

step("a slider scales the drawn circle", function(player)
  drawn = #curve_lines()
  dev("set_value", P, "param_radius_slider", 25)
end, "idle")

step("the same lines, on the larger circle", function(player)
  local c, lines = controller().curve.handles.circle[1], curve_lines()
  check(controller().work.plan.moved ~= nil and #lines == drawn, "moved, not drawn again: " .. #lines .. " lines, were " .. drawn)
  local worst = 0
  for _, line in pairs(lines) do
    for _, at in ipairs({ line.from.position, line.to.position }) do
      worst = math.max(worst, math.abs(math.sqrt((at.x - c.x) ^ 2 + (at.y - c.y) ^ 2) - 25))
    end
  end
  check(worst < 0.02, "every line on the circle: " .. worst .. " off")
  dev("click", P, "preview_build")
end, "idle")

step("the preview plans from fresh samples", function(player)
  local job = controller().work.plan
  check(job.moved == nil and job.plan.done and #job.plan.entities == #dev("plan", P).entities, "a new plan, as planned in one go")
  dev("click", P, "preview_build")
  -- (as before, for the next step)
  dev("set_value", P, "param_radius_slider", 10)
  dev("select", P, "curve_kind", 1)
end, "idle")

step("shapes from their definitions", function(player)
  local curve = function() return controller().curve end
  local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
  -- (copies: read again after each change)
  local function handles(kind) return curve().handles[kind] end
  local function values(kind, tab) return curve().definitions[kind].values[tab] end
  local function hint()
    local label = el(player, "definition_hint")
    return label and label.visible and label.caption[1] or nil
  end
  local function planned() return #dev("plan", P).entities > 0 end
  check(not el(player, "definition_tabs"), "the curve has no tabs")

  -- circle: its one definition, as left before
  dev("select", P, "curve_kind", 2) -- circle: centre (-10.5, 5.5), radius 10, from before
  check(el(player, "param_radius_value").text == "10" and el(player, "param_center_x").text == "-10.5" and not hint(), "radius and centre shown")
  dev("set_value", P, "param_radius_slider", 15)
  local h = handles("circle")
  check(math.abs(dist(h[1], h[2]) - 15) < 0.01 and h[2].x == -10.5 and el(player, "param_radius_value").text == "15", "slider: radius 15, the start north still")
  dev("set_text", P, "param_radius_value", "250")
  h = handles("circle")
  check(math.abs(dist(h[1], h[2]) - 250) < 0.01 and el(player, "param_radius_slider").slider_value == 250, "past the slider's end: it stretches")
  dev("set_text", P, "param_center_x", "0.5")
  h = handles("circle")
  check(h[1].x == 0.5 and h[2].x == 0.5, "the centre box moves the circle")

  -- cleared: built step by step, nothing made up
  dev("click", P, "control_points_clear")
  check(hint() == "bezierio-step.radius-center" and #handles("circle") == 0 and el(player, "param_center_x").text == ""
    and not el(player, "param_radius_slider").enabled and el(player, "step_select_1").toggled, "cleared: asks for the centre, no circle")
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = 3, y = 4 })
  check(hint() == "bezierio-step.radius-radius" and #handles("circle") == 0, "the centre: asks for the radius, no circle yet")
  dev("pointer", P, { x = 3, y = 10 })
  check(#handles("circle") == 2 and el(player, "param_radius_value").text == "6" and not hint() and planned(), "the radius clicked: a circle of 6")
  -- an x typed into a centre not set: its y where the player stands
  dev("click", P, "control_points_clear")
  dev("set_text", P, "param_center_x", "7")
  local c = values("circle", "radius").center
  check(c.x == 7 and math.abs(c.y - player.position.y) < 0.01, "x typed: y from the player")

  -- ellipse, Foci: three clicks; too far apart is kept, and says why
  dev("select", P, "curve_kind", 3)
  dev("select_tab", P, "definition_tabs", 3)
  dev("click", P, "control_points_clear")
  check(hint() == "bezierio-step.foci-focus-1" and not el(player, "param_center_x") and #handles("ellipse") == 0, "foci: no centre, asks for a focus")
  dev("pointer", P, { x = -16, y = 0 })
  -- (a step waiting: a click beside the F1 marker sets F2, it doesn't pick F1)
  dev("pointer", P, { x = -15.5, y = 0 })
  check(values("ellipse", "foci")["focus-2"].x == -15.5 and controller().ui.selected_point == nil, "beside F1: F2 set there")
  dev("pointer_remove", P, { x = -15.5, y = 0 })
  check(values("ellipse", "foci")["focus-2"] == nil and values("ellipse", "foci")["focus-1"].x == -16, "right-click: F2 unset, F1 kept")
  dev("pointer", P, { x = 16, y = 0 })
  dev("pointer", P, { x = 0, y = 12 })
  check(#handles("ellipse") == 3 and el(player, "param_semi-major_value").text == "20" and planned(), "three clicks: an ellipse, semi-major 20")
  dev("set_text", P, "param_focus-2_x", "50")
  check(#handles("ellipse") == 0 and not planned() and hint() == "bezierio-no-shape.foci-apart"
    and el(player, "param_focus-2_x").text == "50" and el(player, "param_semi-major_value").text == "20", "foci too far: no shape, the values kept, why")
  dev("set_text", P, "param_focus-2_x", "16")
  check(#handles("ellipse") == 3 and planned() and not hint(), "back: drawn again")
  -- a focus picked by its button, moved with the pointer
  dev("click", P, "step_select_2")
  check(controller().ui.selected_point == 2 and el(player, "step_select_2").toggled, "F2 picked")
  dev("pointer", P, { x = 12, y = 0 })
  dev("pointer", P, { x = 10, y = 0 })
  check(values("ellipse", "foci")["focus-2"].x == 10 and controller().ui.selected_point == 2 and #handles("ellipse") == 3, "F2 moved there twice, still picked")
  -- translated to Axes; the centre right-clicked there: unset, asked for again
  dev("select_tab", P, "definition_tabs", 1)
  check(el(player, "param_semi-axis-a_value").text == "20" and el(player, "param_center_x").text == "-3", "axes: translated")
  dev("pointer_remove", P, { x = -3, y = 0 })
  check(hint() == "bezierio-step.axes-center" and #handles("ellipse") == 0 and el(player, "param_semi-axis-a_value").text == "20", "the centre right-clicked: asked for again, the rest kept")
  -- from a tab with no shape nothing is carried: the foci keep theirs
  dev("select_tab", P, "definition_tabs", 3)
  check(values("ellipse", "foci")["focus-2"].x == 10 and #handles("ellipse") == 3, "foci keep their own values")
  -- move mode moves the tab's points
  dev("click", P, "move_curve")
  local before = values("ellipse", "foci")["focus-1"].x
  local centre = handles("ellipse")[1]
  dev("pointer", P, { x = centre.x + 5, y = centre.y })
  check(math.abs(values("ellipse", "foci")["focus-1"].x - (before + 5)) < 0.01, "move mode: the foci moved")
  dev("pointer_remove", P, { x = 0, y = 0 }) -- (leaves move mode)
  -- carry off: each tab keeps its own
  dev("click", P, "settings_button")
  dev("set_checked", P, "setting_carry_shape", false)
  dev("click", P, "settings_button")
  dev("select_tab", P, "definition_tabs", 2)
  check(hint() == "bezierio-step.eccentricity-center" and #handles("ellipse") == 0, "carry off: eccentricity keeps its own (nothing)")
  dev("select_tab", P, "definition_tabs", 3)
  check(#handles("ellipse") == 3, "back to the foci: theirs")
  dev("click", P, "settings_button")
  dev("set_checked", P, "setting_carry_shape", true)
  dev("click", P, "settings_button")

  -- a rectangle: tilted on its Size tab, then on Corners: turned, the same size
  dev("select", P, "curve_kind", 5)
  dev("select_tab", P, "definition_tabs", 1)
  dev("click", P, "control_points_clear")
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 10, y = 4 } }) do dev("pointer", P, at) end
  dev("set_value", P, "param_tilt_slider", 45)
  check(planned() and el(player, "param_tilt_value").text == "45", "drawn, tilted 45")
  local function size() return tonumber(el(player, "param_width_value").text), tonumber(el(player, "param_height_value").text) end
  local width, height = size()
  dev("select_tab", P, "definition_tabs", 2)
  dev("set_value", P, "param_tilt_slider", 30)
  dev("select_tab", P, "definition_tabs", 1)
  local w2, h2 = size()
  check(el(player, "param_tilt_value").text == "30" and math.abs(w2 - width) < 0.05 and math.abs(h2 - height) < 0.05, "corners tab, tilt 30: turned, the same size")

  -- an arc through three clicks; the bulge's sign is the direction
  dev("select", P, "curve_kind", 4)
  dev("select_tab", P, "definition_tabs", 2)
  dev("click", P, "control_points_clear")
  dev("pointer", P, { x = 0, y = -10 })
  dev("pointer", P, { x = 10, y = 0 })
  dev("pointer", P, { x = 7.07, y = -7.07 })
  check(#handles("arc") == 3 and not el(player, "option_counterclockwise").state, "chord tab: a clockwise arc through three clicks")
  dev("set_value", P, "param_bulge_slider", -3)
  check(curve().options.arc.counterclockwise == true and el(player, "option_counterclockwise").state
    and el(player, "param_bulge_value").text == "-3", "negative bulge: counter-clockwise, ticked")
  dev("set_checked", P, "option_counterclockwise", false)
  check(el(player, "param_bulge_value").text == "3", "unticked: the bulge flips")

  -- a spiral, counter-clockwise: the option under its tabs, kept for it
  dev("select", P, "curve_kind", 7)
  check(not el(player, "option_counterclockwise").state, "spiral: clockwise")
  dev("set_checked", P, "option_counterclockwise", true)
  check(controller().curve.options.spiral.counterclockwise == true, "counter-clockwise kept")
  dev("select", P, "option_spiral-type", 2)
  check(controller().curve.options.spiral["spiral-type"] == "logarithmic" and el(player, "option_counterclockwise").state, "logarithmic, still counter-clockwise")
  dev("click", P, "pointer_button")

  -- the curve: no tabs, its list and its alpha
  dev("select", P, "curve_kind", 1)
  check(not el(player, "definition_tabs") and el(player, "cp_label_1") and el(player, "option_alpha_value").text == "0.5", "the curve: no tabs, its list, alpha 0.5")
  dev("set_value", P, "option_alpha_slider", 1)
  check(controller().curve.options.catmull_rom.alpha == 1 and el(player, "option_alpha_value").text == "1", "chordal")
  dev("set_text", P, "option_alpha_value", "0.5")
  check(controller().curve.options.catmull_rom == nil, "back to centripetal: nothing kept")
end)

step("freehand: the pencil draws", function(player)
  dev("select", P, "curve_kind", 9)
  check(el(player, "closed_loop").visible and not el(player, "closed_loop").toggled, "freehand: a closed loop toggle, off")
  check(el(player, "pointer_button").sprite == "item/bezierio-pencil", "the pointer button shows the pencil")
  dev("click", P, "pointer_button")
  check(player.cursor_stack.valid_for_read and player.cursor_stack.name == "bezierio-pencil"
    and el(player, "pointer_button").toggled, "the pointer button gives the pencil")
  local stroke = {}
  for i = 0, 20 do stroke[#stroke + 1] = { x = i, y = 30 + (i % 2) * 0.2 } end
  for i = 1, 10 do stroke[#stroke + 1] = { x = 20, y = 30 + i } end
  dev("stroke", P, stroke)
  local pts = controller().curve.handles.freehand
  check(#pts == 3 and pts[2].x == 20 and point_count() == 3, "the stroke, down to its corners; the spline's points kept")
  check(not controller().ui.stroke, "the trail is gone")
  dev("pointer", P, { x = 50, y = 50 })
  check(#controller().curve.handles.freehand == 3, "a pencil click adds no point")
  dev("stroke", P, { { x = 0, y = 0 }, { x = 5, y = 3 }, { x = 10, y = 0 } }, true)
  pts = controller().curve.handles.freehand
  check(#pts == 2 and pts[1].x == 0 and pts[2].x == 10, "drag events lost: from the start to the release")
  local dense = {}
  for i = 0, 100 do dense[#dense + 1] = { x = 10, y = i / 10 } end
  dev("stroke", P, dense, false, true)
  pts = controller().curve.handles.freehand
  check(#pts == 3 and pts[2].x == 10 and pts[3].y == 10, "an alt-select stroke adds to the end")
  local trail = controller().nodes[controller().ui.drawing].trail
  check(trail and #trail.strokes == 2, "both strokes kept")
  local kept = trail.strokes[2]
  check(#kept == 21 and kept[#kept].y == 10, "kept thinned to half a tile, its end kept: " .. #kept)
  dev("click", P, "closed_loop")
  check(controller().curve.options.freehand.closed == true and not controller().curve.closed, "freehand closed, the spline not")
  dev("select", P, "curve_kind", 1)
  check(not el(player, "closed_loop").toggled, "the spline: its own flag, off")
  dev("select", P, "curve_kind", 9)
  check(el(player, "closed_loop").toggled, "freehand: still closed")
  dev("click", P, "closed_loop")
  check(not (controller().curve.options or {}).freehand, "open again: back to the default")
end, "idle")

--- The kept strokes' lines (orange: draw.TRAIL).
local function trail_lines()
  local n = 0
  for _, o in ipairs(rendering.get_all_objects("Bezierio")) do
    local c = o.type == "line" and o.color
    if c and c.r == 1 and c.g == 0.5 and c.b == 0 then n = n + 1 end
  end
  return n
end

step("freehand: the strokes stay on show", function(player)
  check(trail_lines() > 0, "the strokes drawn: " .. trail_lines())
  dev("click", P, "settings_button")
  dev("set_checked", P, "setting_keep_stroke", false)
  dev("click", P, "settings_button")
end, "idle")

step("freehand: strokes hidden by the setting", function(player)
  check(trail_lines() == 0, "setting off: not drawn")
  dev("click", P, "settings_button")
  dev("set_checked", P, "setting_keep_stroke", true)
  dev("click", P, "settings_button")
  dev("set_text", P, "cp_x_1", "1") -- (a point changed some other way)
end, "idle")

step("freehand: strokes dropped once the points change", function(player)
  check(trail_lines() == 0 and not controller().nodes[controller().ui.drawing].trail, "the points changed: the strokes no longer shown, nor kept")
  dev("select", P, "curve_kind", 1)
  check(player.cursor_stack.name == "bezierio-pencil", "back to the curve: still the pencil")
  check(el(player, "pointer_button").sprite == "item/bezierio-pencil", "and on the button")
  dev("click", P, "pointer_button")
end)

step("freehand: drag events lost or out of order", function(player)
  local function pts() return controller().curve.handles.freehand end
  local corner = { { x = 0, y = 0 }, { x = 5, y = 0 }, { x = 10, y = 0 }, { x = 10, y = 5 }, { x = 10, y = 10 } }
  local elsewhere = { { x = 50, y = 50 }, { x = 60, y = 50 }, { x = 70, y = 60 } }
  dev("select", P, "curve_kind", 9)
  local before = helpers.table_to_json(pts())
  dev("stroke", P, corner)
  check(helpers.table_to_json(pts()) == before, "the pencil not in hand: its events are ignored")
  dev("click", P, "pointer_button")
  dev("stroke", P, corner, "start")
  check(#pts() == 3 and pts()[2].x == 10 and pts()[2].y == 0, "start lost: the moves still count, the corner kept")
  dev("stroke", P, elsewhere, false, false, "lost")      -- its cancel lost
  dev("stroke", P, corner, "start")
  check(#pts() == 3 and pts()[1].x == 0, "a stroke whose cancel was lost isn't added to the next")
  dev("stroke", P, corner, false, false, "lost")         -- under way
  dev("stroke", P, elsewhere, true, false, true)         -- a late cancel of another drag
  check(controller().ui.stroke ~= nil, "a late cancel from another drag: the stroke goes on")
  dev("stroke", P, corner, true)                         -- its release
  check(#pts() == 3 and pts()[2].x == 10 and not controller().ui.stroke, "and is drawn whole")
  dev("stroke", P, corner, false, false, "lost")
  dev("set_pencil", false)
  check(not controller().ui.stroke, "the host turns the pencil off mid-stroke: the stroke and its trail are gone")
  dev("set_pencil", true)
  dev("select", P, "curve_kind", 1)
  dev("click", P, "pointer_button")
end)

local function near(a, b) return math.abs(a.x - b.x) < 1e-9 and math.abs(a.y - b.y) < 1e-9 end

step("the pencil drags points", function(player)
  dev("click", P, "pointer_button")
  check(player.cursor_stack.name == "bezierio-pencil", "the pencil in hand for the curve too")
  local count, p1 = point_count(), controller().curve.points[1]
  local mid, to = { x = p1.x + 2, y = p1.y }, { x = p1.x + 4, y = p1.y + 1 }
  dev("pointer", P, p1)                              -- the press: selects P1
  dev("stroke", P, { p1, mid, to })
  check(near(controller().curve.points[1], to) and point_count() == count and not controller().ui.drag,
    "P1 dragged to where it was let go, nothing added")
  dev("stroke", P, { to, p1 }, true)
  check(near(controller().curve.points[1], p1), "drag events lost: from the start to the release")
  dev("stroke", P, { p1, mid, to }, false, false, true)
  check(near(controller().curve.points[1], p1) and not controller().ui.drag, "Esc: back where it was")
  local revision = controller().revision
  dev("stroke", P, { p1 })
  check(controller().revision == revision, "a click drags nothing")
  dev("stroke", P, { { x = p1.x + 300, y = p1.y }, { x = p1.x + 310, y = p1.y } }, true)
  check(near(controller().curve.points[1], p1) and point_count() == count, "a drag from empty ground moves nothing")
  dev("pointer_remove", P, { x = 500, y = 500 })     -- deselect

  dev("select", P, "curve_kind", 2)                  -- circle: a tab's markers drag too
  dev("click", P, "control_points_clear")
  dev("pointer", P, { x = 3, y = 4 })                -- centre
  dev("pointer", P, { x = 3, y = 10 })               -- radius 6
  dev("stroke", P, { { x = 3, y = 4 }, { x = 6, y = 4 } }, true)
  local h = controller().curve.handles.circle
  check(near(h[1], { x = 6, y = 4 }) and near(h[2], { x = 6, y = 10 }), "the circle's centre dragged, the circle with it")
  dev("select", P, "curve_kind", 1)
end)

step("the player's pointer instead of the pencil", function(player)
  dev("click", P, "settings_button")
  dev("set_checked", P, "setting_use_pointer", true)
  check(player.cursor_stack.name == "bezierio-pointer" and el(player, "pointer_button").sprite == "item/bezierio-pointer",
    "the pointer in hand and on the button")
  dev("select", P, "curve_kind", 9)
  check(player.cursor_stack.name == "bezierio-pencil", "Freehand still has the pencil")
  dev("select", P, "curve_kind", 1)
  check(player.cursor_stack.name == "bezierio-pointer", "back to the curve: the pointer")
  dev("set_checked", P, "setting_use_pointer", false)
  dev("click", P, "settings_button")
  check(player.cursor_stack.name == "bezierio-pencil", "unchecked: the pencil again")
end)

step("the host turns the pencil off", function(player)
  dev("select", P, "curve_kind", 9)
  local drawn = #controller().curve.handles.freehand
  dev("set_pencil", false)
  check(controller().curve.kind == "catmull_rom" and #controller().curve.handles.freehand == drawn,
    "Freehand became the curve, the drawing kept")
  check(#el(player, "curve_kind").items == 8 and el(player, "curve_kind").selected_index == 1, "no Freehand to pick")
  check(player.cursor_stack.name == "bezierio-pointer" and el(player, "pointer_button").sprite == "item/bezierio-pointer",
    "the pointer in hand and on the button")
  dev("set_pencil", true)
  check(#el(player, "curve_kind").items == 9 and controller().curve.kind == "catmull_rom", "Freehand offered again, the curve stays")
  check(player.cursor_stack.name == "bezierio-pencil", "the pencil again")
  dev("click", P, "pointer_button")
end)

step("export and import the curve", function(player)
  local before = helpers.table_to_json(controller().curve)
  dev("click", P, "curve_export")
  local text = el(player, "curve_string").text
  check(#text > 20 and player.gui.screen.bezierio_string_window and player.opened == player.gui.screen.bezierio_string_window, "export string shown in its own window")
  player.opened = nil -- (Esc)
  check(not player.gui.screen.bezierio_string_window and player.gui.screen.bezierio_window, "Esc closes it, the main window stays")
  dev("click", P, "control_points_clear")
  check(point_count() == 0, "cleared")
  dev("click", P, "curve_import")
  check(not el(player, "curve_string") and el(player, "curve_import_text"), "import box replaces the export")
  el(player, "curve_import_text").text = "nonsense"
  dev("click", P, "curve_import_confirm")
  check(point_count() == 0, "bad string refused")
  el(player, "curve_import_text").text = text
  dev("click", P, "curve_import_confirm")
  check(point_count() == 3 and not player.gui.screen.bezierio_string_window and not el(player, "curve_import").toggled, "curve back, window closed")
  check(player.opened == player.gui.screen.bezierio_window, "the main window is the opened GUI again")
  check(helpers.table_to_json(controller().curve) == before, "exactly the same curve")

  -- plain JSON: shown with the checkbox, kept for the next export, imported too
  dev("click", P, "curve_export")
  dev("set_checked", P, "string_raw", true)
  local json = el(player, "curve_string").text
  check(json:sub(1, 1) == "{" and json:find("\n  \"", 1, true) and helpers.json_to_table(json) ~= nil, "plain JSON shown, indented")
  check(helpers.json_to_table(json).kind == "catmull_rom" and helpers.json_to_table(json).handles == nil, "only the active kind exported (the shapes from before left out)")
  dev("click", P, "curve_export")
  dev("click", P, "curve_export")
  check(el(player, "string_raw").state == true and el(player, "curve_string").text == json, "plain JSON kept for the next export")
  dev("set_checked", P, "string_raw", false)
  check(el(player, "curve_string").text == text and controller().ui.export_raw == nil, "back to the encoded string")
  dev("click", P, "control_points_clear")
  dev("click", P, "curve_import")
  el(player, "curve_import_text").text = "  " .. json .. "\n"
  dev("click", P, "curve_import_confirm")
  check(helpers.table_to_json(controller().curve) == before, "plain JSON imported: the same curve")
end)

step("clear points", function(player)
  dev("click", P, "control_points_clear")
  check(point_count() == 0, "cleared")
end, "idle")

step("cleared curve leaves nothing rendered", function(player)
  check(dev("render_count") == 0, "no sprites after clear: " .. dev("render_count"))
end)

flow.run("points")
