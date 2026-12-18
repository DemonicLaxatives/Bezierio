-- Screenshots of the narrow window for each curve type and tab, and before those of
-- the drawing manager and the widgets (not a test: for looking at the layout). Run it with tests/screens.sh: it needs the game in a window.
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
  dev("click", P, "draw_curve")
  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
  dev("click", P, "layer_ok")
  dev("click", P, "preview_build")
  if player.character then player.character.destroy() end -- (free to look about)
  player.teleport { 0, 0 }
  dev("click", P, "drawing_manager_button")
  dev("click", P, "drawing_new_folder")
  dev("set_text", P, "drawing_name_" .. flow.controller().ui.node, "North wall")
  dev("click", P, "pointer_button")
end, 10)

local function line(x1, y1, x2, y2)
  dev("pointer_remove", P, { x = 60, y = 60 })
  dev("pointer", P, { x = x1, y = y1 })
  dev("pointer", P, { x = x2, y = y2 })
end
step("drawings", function()
  line(-10, 12, 8, 12)
  line(-4, 14, 24, 14)
  dev("click", P, "drawing_new_folder")
  dev("click", P, "drawing_up")
  dev("set_text", P, "drawing_name_" .. flow.controller().ui.node, "Rails with a name too long to fit in the row")
  line(-12, 6, 22, 6)
  line(-6, 4, 14, -2)
end, 60)
step("shot drawings", function(player) shot(player, "drawings-1") end, 10)
-- (over a preview and a curve; beside one going down)
step("drawings again", function()
  dev("pointer", P, { x = 6, y = 14 })
end, 60)
step("shot drawings again", function(player) shot(player, "drawings-2") end, 10)
step("one going down", function()
  line(16, -14, 16, 8)
end, 60)
step("shot one going down", function(player) shot(player, "drawings-3") end, 10)
step("narrow", function(player)
  dev("click", P, "pointer_button")
  dev("click", P, "preview_build")
  dev("click", P, "draw_curve")
  dev("click", P, "main_narrow_button")
  dev("pointer_remove", P, { x = 60, y = 60 })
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
