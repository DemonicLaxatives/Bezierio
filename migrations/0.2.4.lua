-- Schema 9 -> 10: lamp layers no longer pick a named colour; they set it as RGB
-- (0..255 each: color_red, color_green, color_blue) or use a colormap. Named
-- colours become their RGB values, and "default" (the lamp's own colour) white.
-- The rainbow becomes the cyclic colormap "rainbow" (color = "cyclic",
-- cyclic_colormap), its rainbow_length the cycle_length.
--
-- Migrations run once per save, also when the mod is first added (after on_init),
-- so this must do nothing on data that is already current.
if storage.schema_version ~= 9 then return end

-- The named colours as palette.lua had them, scaled to 0..255.
local NAMED = {
  default = { 255, 255, 255 },
  white   = { 255, 255, 255 },
  grey    = { 140, 140, 140 },
  black   = { 13, 13, 13 },
  red     = { 255, 26, 26 },
  orange  = { 255, 128, 26 },
  amber   = { 255, 217, 51 },
  green   = { 51, 217, 51 },
  teal    = { 51, 204, 191 },
  blue    = { 26, 77, 179 },
  sky     = { 89, 179, 255 },
  violet  = { 128, 0, 255 },
  magenta = { 230, 51, 204 },
  crimson = { 128, 0, 51 },
}

--- @param layer table
local function migrate_layer(layer)
  if type(layer) ~= "table" or layer.type ~= "lamp" then return end
  if layer.color == "rainbow" then
    layer.color = "cyclic"
    layer.cyclic_colormap = "rainbow"
    layer.cycle_length = layer.rainbow_length
    layer.rainbow_length = nil
    return
  end
  layer.rainbow_length = nil -- (kept from a rainbow before, unused)
  local rgb = NAMED[layer.color] or NAMED.default
  layer.color = "rgb"
  layer.color_red, layer.color_green, layer.color_blue = rgb[1], rgb[2], rgb[3]
end

for _, controller in pairs(storage.controllers or {}) do
  for _, preset in pairs(controller.presets or {}) do
    for _, layer in pairs(preset.layers or {}) do migrate_layer(layer) end
  end
  -- (the layer settings window's copy to go back to, should it still be open)
  local editing = controller.ui and controller.ui.editing
  if editing then migrate_layer(editing.backup) end
end
storage.schema_version = 10
storage.rebuild_needed = true
