-- The curve pointer: held in the cursor to place, move and remove control points.
---@type ItemPrototype
local pointer = {
  type = "item",
  name = "bezierio-pointer",
  icon = "__Bezierio__/graphics/icons/pointer.png",
  icon_size = 64,
  flags = { "only-in-cursor", "spawnable", "not-stackable" },
  subgroup = "other",
  order = "a[bezierio-pointer]",
  stack_size = 1,
}
-- The pencil: the pointer while the bezierio-pencil map setting allows it (drag a
-- point to move it; in Freehand, drag to draw). A selection tool only for its
-- drag events (send_pre_selection_events: the cursor while dragging); it selects
-- nothing and shows no box.
---@type SelectionToolPrototype
local pencil = {
  type = "selection-tool",
  name = "bezierio-pencil",
  icon = "__Bezierio__/graphics/icons/pencil.png",
  icon_size = 64,
  flags = { "only-in-cursor", "spawnable", "not-stackable" },
  subgroup = "other",
  order = "a[bezierio-pencil]",
  stack_size = 1,
  send_pre_selection_events = true,
  select = { border_color = { 0, 0, 0, 0 }, cursor_box_type = "entity", mode = { "nothing" } },
  alt_select = { border_color = { 0, 0, 0, 0 }, cursor_box_type = "entity", mode = { "nothing" } },
}
-- Typed locals: checked against data:extend's every-prototype union, a literal
-- costs the language server seconds.
data:extend { pointer, pencil }
