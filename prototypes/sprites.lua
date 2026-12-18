-- GUI icons.
--
-- The build buttons use the game's ghost cursor art. In the cursor sprites it sits
-- in the top-right corner of the 64px image, so take a square around it to centre it.
---@return SpritePrototype
local function cursor_icon(name, file, tint)
  return {
    type = "sprite",
    name = name,
    filename = "__core__/graphics/icons/mip/" .. file,
    position = { 24, 0 },
    size = 40,
    scale = 0.5,
    tint = tint,
    flags = { "gui-icon" },
  }
end

-- Collected in a typed list: data:extend checks a literal against every prototype
-- type, which costs the language server seconds.
---@type SpritePrototype[]
local sprites = {
  {
    -- The layer list's preview toggle.
    type = "sprite",
    name = "bezierio-eye",
    filename = "__Bezierio__/graphics/icons/eye.png",
    size = 32,
    scale = 0.5,
    flags = { "gui-icon" },
  },
  -- Build: the plain ghost; Force build: the ghost in yellow; Super force: the game's red one.
  cursor_icon("bezierio-build", "cursor-ghost.png"),
  cursor_icon("bezierio-force-build", "cursor-ghost.png", { r = 1, g = 0.85, b = 0.3 }),
  cursor_icon("bezierio-super-force-build", "cursor-super-force-ghost.png"),
  {
    -- The drawing manager's new folder button.
    type = "sprite",
    name = "bezierio-new-folder",
    filename = "__Bezierio__/graphics/icons/new-folder.png",
    size = 32,
    scale = 0.5,
    flags = { "gui-icon" },
  },
  {
    type = "sprite",
    name = "bezierio-reverse",
    filename = "__Bezierio__/graphics/icons/reverse.png",
    size = 32,
    scale = 0.5,
    flags = { "gui-icon" },
  },
}

-- Colour swatches for the view settings menus: a white square tinted per colour.
local palette = require("scripts.palette")
for _, entry in ipairs(palette.NAMED) do
  sprites[#sprites + 1] = {
    type = "sprite",
    name = "bezierio-color-" .. entry.name,
    filename = "__Bezierio__/graphics/icons/swatch.png",
    size = 32,
    scale = 0.5,
    tint = entry.color,
    flags = { "gui-icon" },
  }
end

-- Title bar: narrow / widen the window, settings (white, black when hovered or pressed).
for _, name in ipairs({ "narrow-white", "narrow-black", "widen-white", "widen-black", "settings-white", "settings-black" }) do
  sprites[#sprites + 1] = {
    type = "sprite",
    name = "bezierio-" .. name,
    filename = "__Bezierio__/graphics/icons/" .. name .. ".png",
    size = 32,
    scale = 0.5,
    flags = { "gui-icon" },
  }
end

data:extend(sprites)
