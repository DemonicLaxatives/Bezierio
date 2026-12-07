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
  check(player.cursor_stack.valid_for_read and player.cursor_stack.name == "bezierio-pointer"
    and inventory.get_item_count("iron-plate") == 10, "pointer in the cursor, plates in the inventory")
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
  check(player.cursor_stack.valid_for_read and player.cursor_stack.name == "bezierio-pointer", "pointer in cursor")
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

step("shapes with the pointer", function(player)
  local function active() return controller().curve.handles[controller().curve.kind] end
  local spline = controller().curve.points
  dev("select", P, "curve_kind", 2) -- circle
  check(controller().curve.kind == "circle" and not el(player, "closed_loop").visible, "circle selected, no closed toggle")
  check(el(player, "no_points").caption[1] == "label.next-handle", "says what to click next")
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = 0.5, y = 0.5 })      -- centre
  dev("pointer", P, { x = 0.5, y = -9.5 })     -- radius 10
  dev("pointer", P, { x = 30, y = 30 })        -- a third handle: refused
  check(#active() == 2 and not el(player, "no_points"), "two handles, list complete")
  local plan = dev("plan", P)
  check(plan.closed and #plan.entities > 40, "circle planned: " .. #plan.entities)
  for _, e in pairs(plan.entities) do
    local d = math.sqrt((e.position.x - 0.5) ^ 2 + (e.position.y - 0.5) ^ 2)
    check(d > 8.5 and d < 11.5, "wall on the circle")
  end

  -- the centre moves the whole circle
  dev("pointer", P, { x = 0.5, y = 0.5 })      -- select C
  dev("pointer", P, { x = 20.5, y = 0.5 })     -- move it
  check(active()[1].x == 20.5 and active()[2].x == 20.5 and active()[2].y == -9.5, "circle moved with its centre")
  dev("pointer_remove", P, { x = 0, y = 0 })   -- deselect
  dev("click", P, "reverse_points")
  check(controller().curve.reversed.circle == true and el(player, "reverse_points").toggled, "reverse flips the circle's direction")

  -- move mode: clicks move the centre there; right-click ends it
  dev("click", P, "move_curve")
  check(controller().ui.pointer_mode == "move", "move mode on")
  dev("pointer", P, { x = -10.5, y = 5.5 })
  check(active()[1].x == -10.5 and active()[1].y == 5.5 and active()[2].y == -4.5, "moved to the click")
  dev("pointer_remove", P, { x = 0, y = 0 })
  check(controller().ui.pointer_mode == nil and not el(player, "move_curve").toggled, "right-click ends move mode")

  check(el(player, "shape_info").caption[1] == "label.shape-info-circle" and el(player, "shape_info").caption[2] == "10.0", "radius shown")

  -- an ellipse: its width handle only counts by its distance from the first axis
  dev("select", P, "curve_kind", 3)
  dev("pointer", P, { x = 0, y = 0 })
  dev("pointer", P, { x = 20, y = 0 })
  dev("pointer", P, { x = 12, y = 6 })
  check(el(player, "shape_info").caption[2] == "20.0" and el(player, "shape_info").caption[3] == "6.0", "radii shown: 20 x 6")

  -- an arc: centre, start, end; then back to the curve, its points untouched
  dev("select", P, "curve_kind", 4)
  dev("pointer", P, { x = 0, y = 0 })
  dev("pointer", P, { x = 0, y = -15 })
  dev("pointer", P, { x = 30, y = 0 })
  check(#active() == 3 and not dev("plan", P).closed and #dev("plan", P).entities > 10, "arc planned")
  local info = el(player, "shape_info").caption
  check(info[2] == "15.0" and info[3] == "90", "arc shown as radius 15, 90 degrees (the end handle's distance doesn't count)")

  -- a rounded rectangle, a hexagon, a spiral and a wave
  dev("select", P, "curve_kind", 5)
  check(el(player, "no_points").caption[2][1] == "bezierio-handle.center", "rectangle: centre first")
  for _, at in ipairs({ { x = 0.5, y = 0.5 }, { x = 20.5, y = 10.5 }, { x = 16.5, y = 6.5 } }) do dev("pointer", P, at) end
  info = el(player, "shape_info").caption
  check(info[1] == "label.shape-info-rectangle" and info[2] == "40.0" and info[3] == "20.0" and info[4] == "4.0", "rectangle 40 x 20, corner radius 4")
  plan = dev("plan", P)
  check(plan.closed and #plan.entities > 80, "rectangle planned: " .. #plan.entities)
  dev("select", P, "curve_kind", 6)
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 15, y = 0 }, { x = 7, y = 13 }, { x = 13, y = 0 } }) do dev("pointer", P, at) end
  info = el(player, "shape_info").caption
  -- (the rounding handle 15 cos 30° - 13 cos 30° from the sides at the first vertex)
  check(info[1] == "label.shape-info-polygon" and info[2] == "6" and info[3] == "15.0" and info[4] == "1.7", "hexagon of radius 15, corners rounded 1.7")
  dev("select", P, "curve_kind", 7)
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 3, y = 0 }, { x = 11, y = 0 }, { x = -27, y = 0 } }) do dev("pointer", P, at) end
  info = el(player, "shape_info").caption
  check(info[1] == "label.shape-info-spiral" and info[2] == "3.5" and info[3] == "8.0", "spiral: 3.5 turns, 8 apart")
  check(#dev("plan", P).entities > 100, "spiral planned")
  dev("select", P, "curve_kind", 8)
  check(el(player, "no_points").caption[2][1] == "bezierio-handle.wave-start", "wave: start first")
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 60, y = 0 }, { x = 7.5, y = 5 } }) do dev("pointer", P, at) end
  info = el(player, "shape_info").caption
  check(info[1] == "label.shape-info-wave" and info[2] == "30.0" and info[3] == "5.0", "wave: wavelength 30, amplitude 5")
  dev("pointer", P, { x = 0, y = 0 })          -- select the start
  dev("pointer", P, { x = 0, y = 10 })         -- move it: the start alone
  check(active()[1].y == 10 and active()[2].y == 0, "a wave's start moves alone")
  dev("pointer_remove", P, { x = 0, y = 0 })
  dev("select", P, "curve_kind", 1)
  check(controller().curve.kind == "catmull_rom" and el(player, "closed_loop").visible
    and #controller().curve.points == #spline and el(player, "cp_label_1").caption == "P1", "back to the curve, points kept")

  dev("click", P, "move_curve")
  dev("pointer", P, { x = 100, y = 100 })
  local p = controller().curve.points
  check(math.abs((p[1].x + p[3].x) / 2 - 100) < 0.01, "spline moved by its middle")
  dev("pointer", P, { x = 0, y = -17.5 })      -- back roughly where it was
  dev("pointer_remove", P, { x = 0, y = 0 })
  dev("click", P, "pointer_button")
end, "idle")

step("shapes from their definitions", function(player)
  local curve = function() return controller().curve end
  local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
  -- (a copy: read again after each change)
  local function handles(kind) return curve().handles[kind] end
  check(not el(player, "definition_tabs"), "the curve has no tabs")
  dev("select", P, "curve_kind", 2) -- circle: centre (-10.5, 5.5), radius 10, from before
  check(el(player, "definition_tabs").selected_tab_index == 1 and el(player, "cp_label_1"), "circle starts on its points")
  dev("select_tab", P, "definition_tabs", 2)
  check(controller().ui.definitions.circle == "radius" and el(player, "param_radius_value").text == "10"
    and el(player, "param_x_1").text == "-10.5", "radius tab: centre and radius read from the handles")
  dev("set_value", P, "param_radius_slider", 15)
  local h = handles("circle")
  check(math.abs(dist(h[1], h[2]) - 15) < 0.01 and h[2].x == -10.5 and el(player, "param_radius_value").text == "15", "slider: radius 15, the handle north still")
  dev("set_text", P, "param_radius_value", "7.25")
  h = handles("circle")
  check(math.abs(dist(h[1], h[2]) - 7.25) < 0.01 and math.abs(el(player, "param_radius_slider").slider_value - 7.25) <= 0.25, "box: radius 7.25 exactly, the slider follows (on its steps)")
  dev("set_text", P, "param_radius_value", "250")
  h = handles("circle")
  check(math.abs(dist(h[1], h[2]) - 250) < 0.01 and el(player, "param_radius_slider").slider_value == 250, "past the slider's end: it stretches")
  dev("set_text", P, "param_x_1", "0.5")
  h = handles("circle")
  check(h[1].x == 0.5 and h[2].x == 0.5, "the centre box moves the circle")

  -- ellipse: the handles from before (centre, A at (20, 0), B 6 across)
  dev("select", P, "curve_kind", 3)
  check(el(player, "definition_tabs").selected_tab_index == 1, "the ellipse keeps its own tab: points")
  dev("select_tab", P, "definition_tabs", 2)
  check(el(player, "param_semi-axis-a_value").text == "20" and el(player, "param_semi-axis-b_value").text == "6", "axes 20 and 6")
  dev("set_value", P, "param_tilt_slider", 90)
  h = handles("ellipse")
  check(math.abs(h[2].x) < 0.01 and math.abs(h[2].y - 20) < 0.01, "tilt 90: the A handle turned south (clockwise)")
  dev("select_tab", P, "definition_tabs", 3)
  check(el(player, "param_semi-major_value").text == "20" and el(player, "param_eccentricity_value").text == "0.95"
    and el(player, "param_tilt_value").text == "90", "the same ellipse as a / e / tilt")
  dev("set_value", P, "param_eccentricity_slider", 0)
  h = handles("ellipse")
  local d = dev("plan", P)
  check(math.abs(dist(h[1], h[3]) - 20) < 0.01 and d.closed, "e 0: a circle of 20")
  -- foci tab: no centre; a focus is a control point, its chip picks it for the pointer
  dev("select_tab", P, "definition_tabs", 4)
  check(not el(player, "param_x_1") and el(player, "param_select_2").caption[1] == "bezierio-param-short.focus-2", "foci: F1 and F2, no centre")
  dev("click", P, "param_select_2")
  check(controller().ui.selected_point == 2 and el(player, "param_select_2").toggled, "F2 picked")
  local c = handles("ellipse")[1]
  dev("pointer", P, { x = c.x + 10, y = c.y })
  h = handles("ellipse")
  check(math.abs(tonumber(el(player, "param_focus-2_x").text) - (c.x + 10)) < 0.02 and math.abs(h[1].x - (c.x + 5)) < 0.02
    and el(player, "param_semi-major_value").text == "20", "F2 moved by the pointer: the centre between the foci, a kept")
  dev("select_tab", P, "definition_tabs", 1)
  check(controller().ui.selected_point == nil, "another tab: nothing picked")
  dev("click", P, "pointer_button")

  -- back to the circle: its tab remembered; cleared, one click makes a default one
  dev("select", P, "curve_kind", 2)
  check(el(player, "definition_tabs").selected_tab_index == 2 and el(player, "param_radius_slider"), "circle back on its radius tab")
  dev("click", P, "control_points_clear")
  check(el(player, "no_points") and not el(player, "param_radius_slider").enabled, "cleared: says to place the centre, sliders off")
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = 3, y = 4 })
  h = handles("circle")
  check(#h == 2 and math.abs(dist(h[1], h[2]) - 10) < 0.01 and el(player, "param_radius_slider").enabled, "one click: a circle of the default radius")
  -- a handle deleted (in the points tab: a tab's points aren't the handles): no
  -- shape in the tab (nothing made up for it) until it's placed again
  dev("select_tab", P, "definition_tabs", 1)
  dev("pointer_remove", P, { x = h[2].x, y = h[2].y })
  dev("select_tab", P, "definition_tabs", 2)
  check(#handles("circle") == 1 and not el(player, "param_radius_slider").enabled
    and el(player, "no_points").caption[2][1] == "bezierio-handle.radius" and #dev("plan", P).entities == 0, "R deleted: no circle, says to place R")
  dev("pointer", P, { x = 3, y = 10 })
  check(#handles("circle") == 2 and el(player, "param_radius_value").text == "6", "R placed again: radius 6")
  dev("select_tab", P, "definition_tabs", 1)
  check((controller().ui.definitions or {}).circle == nil and el(player, "cp_label_2"), "points tab again: the handle list")

  -- a rectangle: three clicks draw it, a fourth may tilt it; its Size tab follows
  dev("select", P, "curve_kind", 5)
  dev("click", P, "control_points_clear")
  for _, at in ipairs({ { x = 0, y = 0 }, { x = 10, y = 4 }, { x = 10, y = 0 } }) do dev("pointer", P, at) end
  check(el(player, "no_points").caption[1] == "label.next-handle-optional" and #dev("plan", P).entities > 0, "drawn; the tilt handle offered")
  dev("pointer", P, { x = 10, y = 10 })
  dev("select_tab", P, "definition_tabs", 2)
  check(el(player, "param_tilt_value").text == "45", "tilted 45 by the fourth handle")
  dev("set_value", P, "param_tilt_slider", 0)
  h = handles("rectangle")
  check(math.abs(h[4].y) < 0.01 and h[4].x > 0, "tilt 0: the tilt handle due east")
  local function size() return tonumber(el(player, "param_width_value").text), tonumber(el(player, "param_height_value").text) end
  local width, height = size()
  dev("select_tab", P, "definition_tabs", 3)
  dev("set_value", P, "param_tilt_slider", 30)
  dev("select_tab", P, "definition_tabs", 2)
  local w2, h2 = size()
  -- (within the handles' rounding)
  check(el(player, "param_tilt_value").text == "30" and math.abs(w2 - width) < 0.05 and math.abs(h2 - height) < 0.05,
    "corners tab, tilt 30: turned, the same size")

  -- an arc's bulge: its sign is the direction option
  dev("select", P, "curve_kind", 4)
  dev("click", P, "control_points_clear")
  dev("select_tab", P, "definition_tabs", 3)
  dev("pointer", P, { x = 0, y = 0 })
  check(#handles("arc") == 3 and not el(player, "option_counterclockwise").state, "chord tab: a clockwise arc from one click")
  dev("set_value", P, "param_bulge_slider", -3)
  check(controller().curve.options.arc.counterclockwise == true and el(player, "option_counterclockwise").state
    and el(player, "param_bulge_value").text == "-3", "negative bulge: counter-clockwise, ticked")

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
