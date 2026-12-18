-- Measures what a thousand drawings cost: adding and drawing them, idling, a click,
-- selecting one, the manager's list, a preset edit reaching them all.
-- tests/run.sh bench-drawings, then read the "BENCH" lines. Not part of the regular test run.
local P, FOLDERS, EACH = 1, 20, 50
---@diagnostic disable-next-line: param-type-mismatch
local function dev(fn, ...) return remote.call("bezierio-dev", fn, ...) end

--- Run and log how long it took, in this tick.
local function time(name, fn)
  local profiler = helpers.create_profiler()
  fn()
  profiler.stop()
  log({ "", "BENCH ", name, ": ", profiler })
end

--- A thousand 60-tile waves in a grid, in folders, on two presets; half with Preview on.
local function data()
  local function preset(name, item)
    return { format = "bezierio-preset", version = 1, name = name, layers = { { idx = 0, offset = 0, item = item } } }
  end
  local nodes = {}
  for f = 1, FOLDERS do
    local children = {}
    for i = 1, EACH do
      local x, y = (f - FOLDERS / 2) * 70, (i - EACH / 2) * 12
      children[i] = { name = "Drawing " .. i, draw = true, preview = i % 2 == 0, preset = i % 2 + 1,
        curve = { format = "bezierio-curve", version = 1, kind = "catmull_rom",
          points = { { x = x, y = y }, { x = x + 20, y = y + 8 }, { x = x + 40, y = y - 2 }, { x = x + 60, y = y + 5 } } } }
    end
    nodes[f] = { name = "Folder " .. f, children = children }
  end
  return { format = "bezierio-drawings", version = 1, presets = { preset("A", "stone-wall"), preset("B", "small-electric-pole") }, nodes = nodes }
end

local function find(el, name)
  if el.name == name then return el end
  for _, c in pairs(el.children) do
    local found = find(c, name)
    if found then return found end
  end
end

local steps, at, waiting, from = {}, 1, nil, nil
local function step(name, fn) steps[#steps + 1] = { name = name, fn = fn } end

step("import (one tick)", function(player)
  dev("click", P, find(player.gui.top, "bezierio_button"))
  dev("click", P, "drawing_manager_button")
  dev("click", P, "drawing_import")
  find(player.gui.screen.bezierio_string_window, "drawing_import_text").text = helpers.encode_string(helpers.table_to_json(data())) --[[@as string]]
  time("import 1000 drawings", function() dev("click", P, "drawing_import_confirm") end)
end)
step("all drawn", function()
  local drawings = 0
  for _ in pairs(dev("storage").sprites[P].drawings) do drawings = drawings + 1 end
  log("BENCH " .. drawings .. " drawings, " .. dev("render_count") .. " render objects")
  time("click on one (hit test and select)", function()
    dev("click", P, "pointer_button")
    dev("pointer", P, { x = 20, y = 32 })
  end)
end)
step("selected one planned", function()
  local name = dev("controller", P).nodes[dev("controller", P).ui.drawing].name
  time("click on empty ground by others: a point added", function() dev("pointer", P, { x = 12, y = 600 }) end)
  time("let go", function() dev("pointer_remove", P, { x = 2000, y = 2000 }) end)
  time("select another by its row (after " .. name .. ")", function() dev("click", P, "drawing_label_" .. 500) end)
end)
step("another planned", function()
  time("fold a folder: the list rebuilt", function() dev("click", P, "drawing_arrow_2") end)
  time("a preset edit", function()
    dev("click", P, "layer_select_0")
    dev("set_elem", P, "layer_type", { name = "medium-electric-pole", quality = "normal" })
    dev("click", P, "layer_ok")
  end)
end)
step("500 planned and drawn again", function()
  time("hide all", function() dev("click", P, "drawing_draw_1") end)
end)
step("all curves gone", function()
  log("BENCH " .. dev("render_count") .. " render objects left")
  dev("click", P, "drawing_draw_1")
end)
step("all curves back", function() end)
step("300 idle ticks", function() end)

script.on_event(defines.events.on_tick, function(e)
  if e.tick < 30 then return end
  if waiting == "idle" then
    if e.tick == from + 1 or not dev("idle", P) then return end
    log("BENCH ... " .. steps[at].name .. ": " .. e.tick - from .. " ticks")
  elseif waiting and e.tick < waiting then
    return
  end
  if waiting and at == #steps then
    log("BENCH 300 idle ticks end")
    script.finish_test(true)
    return
  end
  if waiting then at = at + 1 end
  from = e.tick
  steps[at].fn(game.get_player(P))
  waiting = at == #steps and e.tick + 300 or "idle"
  if at == #steps then log("BENCH 300 idle ticks start") end
end)
