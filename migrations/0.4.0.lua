-- Schema 10 -> 11: any number of drawings instead of one curve. The controller's
-- curve, its Draw and Preview toggles (ui.draw_curve, ui.preview_build), the
-- selected preset and the surface the player is on become a drawing, "Drawing 1",
-- the only one in the tree (controller.nodes), selected. A curve with no points of
-- any kind becomes the draft, the next drawing to be. Plans, progress and render
-- objects are rebuilt (rebuild_needed).
--
-- Migrations run once per save, also when the mod is first added (after on_init),
-- so this must do nothing on data that is already current.
if storage.schema_version ~= 10 then return end

--- Whether any curve type has a point: the spline's, a shape's handles, or a
--- point set in a definition tab that makes no shape yet.
--- @param curve table
--- @return boolean
local function has_points(curve)
  if #(curve.points or {}) > 0 then return true end
  for _, list in pairs(curve.handles or {}) do
    if #list > 0 then return true end
  end
  for _, kind in pairs(curve.definitions or {}) do
    for _, values in pairs(kind.values or {}) do
      for _, value in pairs(values) do
        if type(value) == "table" then return true end
      end
    end
  end
  return false
end

for index, controller in pairs(storage.controllers or {}) do
  local ui = controller.ui
  local player = game.get_player(index)
  local drawing = {
    name = "", draw = ui.draw_curve == true, preview = ui.preview_build == true,
    curve = controller.curve, preset = controller.presets[ui.preset_index], revision = 1,
    trail = ui.trail, -- (the Freehand strokes kept on show)
  }
  local root = { id = 1, name = "", draw = true, preview = true, children = {} }
  controller.nodes, controller.next_node, controller.queue = { [1] = root }, 2, {}
  if has_points(controller.curve) then
    drawing.id, drawing.parent, drawing.name = 2, 1, "Drawing 1"
    drawing.surface = player and player.surface or game.surfaces[1]
    controller.nodes[2], controller.next_node = drawing, 3
    root.children[1] = 2
    ui.drawing, ui.node = 2, 2
  else
    drawing.draw = true -- (as new drawings start)
    controller.draft = drawing
  end
  controller.curve, controller.revision, controller.changed_tick, controller.redraw = nil, nil, nil, nil
  ui.draw_curve, ui.preview_build, ui.trail = nil, nil, nil
end
storage.schema_version = 11
storage.rebuild_needed = true
