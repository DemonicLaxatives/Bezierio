-- Screenshots of the narrow window for each curve type and tab (not a test: for
-- looking at the layout). Run it with tests/screens.sh: it needs the game in a window.
local flow = require("__bezierio-test__/lib/flow")
local P, dev, step = flow.P, flow.dev, flow.step

local function shot(player, name)
  game.take_screenshot { player = player, by_player = player, path = "screens/" .. name .. ".png",
    show_gui = true, resolution = { 1920, 1080 }, zoom = 1, force_render = true }
end

step("setup", function(player)
  flow.prepare_ground(player.surface)
  flow.open_window(player)
  player.opened = nil
  if player.gui.screen.bezierio_layer_window then player.gui.screen.bezierio_layer_window.destroy() end
  dev("click", P, "main_narrow_button")
end, 10)

local KINDS = { "catmull_rom", "circle", "ellipse", "arc", "rectangle", "polygon", "spiral", "wave", "freehand" }
for k, kind in ipairs(KINDS) do
  step("kind " .. kind, function(player)
    dev("select", P, "curve_kind", k)
  end, 10)
  step("shot " .. kind, function(player)
    shot(player, string.format("%d-%s-1", k, kind))
  end, 10)
  for tab = 2, 3 do
    step("tab " .. kind .. " " .. tab, function(player)
      local tabs = flow.el(player, "definition_tabs")
      if tabs and #tabs.tabs >= tab then dev("select_tab", P, "definition_tabs", tab) end
    end, 10)
    step("shot " .. kind .. " " .. tab, function(player)
      local tabs = flow.el(player, "definition_tabs")
      if tabs and #tabs.tabs >= tab then shot(player, string.format("%d-%s-%d", k, kind, tab)) end
    end, 10)
  end
end

flow.run("screens")
