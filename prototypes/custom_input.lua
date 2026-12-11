-- Typed, so the language server checks each entry against this one class, not
-- every prototype (data:extend's AnyPrototype), which takes it ~1 s an entry.
---@type CustomInputPrototype[]
local inputs = {
  -- With the pointer in hand: click a point to select it; with a point selected,
  -- click to move it there; otherwise click to add a point at the end.
  {
    type = "custom-input",
    name = "bezierio-pointer",
    key_sequence = "mouse-button-1",
    consuming = "none",
  },
  -- With the pointer in hand: add a point into the nearest stretch of curve.
  {
    type = "custom-input",
    name = "bezierio-pointer-insert",
    key_sequence = "SHIFT + mouse-button-1",
    consuming = "none",
  },
  -- With the pointer in hand: deselect the selected point, or remove the point
  -- under the cursor.
  {
    type = "custom-input",
    name = "bezierio-pointer-remove",
    key_sequence = "mouse-button-2",
    consuming = "none",
  },
  -- With the pointer in hand and a point selected: select the next / previous point.
  {
    type = "custom-input",
    name = "bezierio-select-next",
    key_sequence = "ALT + mouse-wheel-down",
    consuming = "none",
  },
  {
    type = "custom-input",
    name = "bezierio-select-previous",
    key_sequence = "ALT + mouse-wheel-up",
    consuming = "none",
  },
  -- The game's Confirm (E by default, as the player has it bound): in the layer
  -- settings window, OK. (Linked controls aren't listed in the controls settings.)
  {
    type = "custom-input",
    name = "bezierio-confirm-gui",
    key_sequence = "",
    linked_game_control = "confirm-gui",
    consuming = "none",
  },
  -- Take the pointer.
  {
    type = "custom-input",
    name = "bezierio-get-pointer",
    key_sequence = "ALT + Z",
    consuming = "game-only",
    action = "spawn-item",
    item_to_spawn = "bezierio-pointer",
  },
  -- Unbound by default (scripts/shortcuts.lua): the window's buttons, which work
  -- with the window closed too.
  { type = "custom-input", name = "bezierio-toggle-draw", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-toggle-preview", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-toggle-closed", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-reverse", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-clear-points", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-normal-build", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-force-build", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-super-force-build", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-next-preset", key_sequence = "", consuming = "none" },
  { type = "custom-input", name = "bezierio-previous-preset", key_sequence = "", consuming = "none" },
}
data:extend(inputs)
