-- GUI styles.
local styles = data.raw["gui-style"].default

-- Lists (points, layers): a table whose odd rows are shaded, as in the game's own
-- lists (the same graphic).
styles.bezierio_striped_table = {
  type = "table_style",
  parent = "table",
  horizontal_spacing = 8,
  vertical_spacing = 0,
  top_cell_padding = 2,
  bottom_cell_padding = 2,
  left_cell_padding = 4,
  right_cell_padding = 4,
  odd_row_graphical_set = {
    filename = "__core__/graphics/gui-new.png",
    position = { 472, 25 },
    size = 1,
  },
}

-- The control points as chips (narrow window): a tighter grid, shaded the same.
styles.bezierio_striped_chips = {
  type = "table_style",
  parent = "bezierio_striped_table",
  horizontal_spacing = 4,
  left_cell_padding = 2,
  right_cell_padding = 2,
}

-- The grip a row is dragged by (row_grip.lua).
styles.bezierio_row_grip = {
  type = "empty_widget_style",
  parent = "draggable_space",
  size = { 12, 24 },
}

-- The add-layer bars above and below the layer list: full width, low.
styles.bezierio_add_bar = {
  type = "button_style",
  parent = "button",
  height = 18,
  minimal_width = 0,
  padding = 0,
  font = "default-bold",
  horizontally_stretchable = "on",
}

-- The control points as chips (narrow window).
styles.bezierio_point_chip = {
  type = "button_style",
  parent = "button",
  height = 24,
  minimal_width = 30,
  horizontally_stretchable = "on",
  padding = 0,
  font = "default-bold",
}

-- A colour swatch in the layer settings window (lamp colour preview): a full
-- progress bar, flat white so that its colour (set at runtime) shows as it is.
styles.bezierio_swatch = {
  type = "progressbar_style",
  parent = "progressbar",
  minimal_width = 1,
  natural_width = 1,
  height = 20,
  bar_width = 20,
  color = { 1, 1, 1 },
  bar = { filename = "__Bezierio__/graphics/icons/swatch.png", position = { 16, 16 }, size = 1 },
  bar_background = { filename = "__Bezierio__/graphics/icons/swatch.png", position = { 0, 0 }, size = 1 },
}

-- The layer settings window's body: its sections spaced apart.
styles.bezierio_layer_detail = {
  type = "frame_style",
  parent = "inside_shallow_frame_with_padding",
  vertical_flow_style = { type = "vertical_flow_style", vertical_spacing = 8 },
}

-- A section of the layer settings window (the item, values, toggles): a thin
-- border round rows spaced apart.
styles.bezierio_layer_section = {
  type = "frame_style",
  parent = "bordered_frame",
  padding = 8,
  horizontally_stretchable = "on",
  vertical_flow_style = { type = "vertical_flow_style", vertical_spacing = 8 },
}
