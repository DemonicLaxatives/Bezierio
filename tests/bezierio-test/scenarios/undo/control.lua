-- Large builds undone and redone one undo item per tick (build/undo.lua). A script's
-- undo() raises the same event as the player's key, so it stands in for it here.
local flow = require("__bezierio-test__/lib/flow")
local step, check, dev, P = flow.step, flow.check, flow.dev, flow.P

local function work() return flow.controller().work end

--- What the builds made: ghosts, tiles and wires, in one string to compare.
local function built(player)
  local s = player.surface
  local area = { { -60, -60 }, { 60, 60 } }
  local wires = 0
  for _, pole in pairs(flow.ghosts(s, "small-electric-pole")) do
    for _, connector in pairs(pole.get_wire_connectors(false)) do wires = wires + connector.connection_count end
  end
  return serpent.line {
    walls = #flow.ghosts(s, "stone-wall"), poles = #flow.ghosts(s, "small-electric-pole"), turrets = #flow.ghosts(s, "laser-turret"),
    tiles = s.count_entities_filtered { type = "tile-ghost", area = area }, wires = wires,
  }
end
local EMPTY = serpent.line { walls = 0, poles = 0, turrets = 0, tiles = 0, wires = 0 }

--- Something of the player's own, one undo item: a ghost chest.
local function own(player, x)
  return player.surface.create_entity { name = "entity-ghost", inner_name = "wooden-chest", position = { x + 0.5, 50.5 },
    force = player.force, player = player, undo_index = 0 }
end
local function chests(player) return #flow.ghosts(player.surface, "wooden-chest") end

local function wipe(player)
  local stack = player.undo_redo_stack
  flow.clear_build(player.surface)
  while stack.get_undo_item_count() > 0 do stack.remove_undo_item(1) end
  while stack.get_redo_item_count() > 0 do stack.remove_redo_item(1) end
end

step("setup", function(player)
  flow.prepare_ground(player.surface)
  flow.open_window(player)
  flow.standard_curve()
  flow.standard_layers()
  dev("set_spread_undo", true, 20)
end, "idle")

step("a large build", function(player)
  wipe(player)
  own(player, 0)
  dev("click", P, "normal_build")
end, "idle")
step("... takes several items; one undo", function(player)
  local stack = player.undo_redo_stack
  storage.items = stack.get_undo_item_count() - 1
  check(storage.items > 5 and storage.items <= 25, "several undo items: " .. storage.items)
  storage.built = built(player)
  check(storage.built ~= EMPTY, "something built")
  stack.undo()
  check(built(player) ~= EMPTY, "not all in this tick")
end, "idle")
step("... undoes all of it and nothing else; one redo", function(player)
  local stack = player.undo_redo_stack
  check(built(player) == EMPTY, "all undone: " .. built(player))
  check(chests(player) == 1 and stack.get_undo_item_count() == 1, "the player's older action stays")
  check(stack.get_redo_item_count() == storage.items, "all to be redone: " .. stack.get_redo_item_count())
  stack.redo()
end, "idle")
step("... brings all of it back, wires too; undone again", function(player)
  check(built(player) == storage.built, "redone: " .. built(player) .. " / " .. storage.built)
  player.undo_redo_stack.undo()
end, 1)

step("undo pressed again and again", function(player)
  check(work().undo, "still at it")
  for _ = 1, 3 do player.undo_redo_stack.undo() end
  check(work().undo, "and still")
end, "idle")
step("... only speeds it up; undo, then redo before it's done", function(player)
  check(built(player) == EMPTY and chests(player) == 1, "the build undone, the older action not")
  player.undo_redo_stack.redo()
end, "idle")
step("... ", function(player) player.undo_redo_stack.undo() end, 3)
step("... turns round", function(player)
  check(work().undo and not work().undo.redo, "undoing")
  check(built(player) ~= EMPTY, "not done yet")
  player.undo_redo_stack.redo()
end, "idle")
step("... to the whole build; something else done during an undo", function(player)
  check(built(player) == storage.built, "whole again: " .. built(player))
  player.undo_redo_stack.undo()
end, 3)
step("... the player acts", function(player)
  check(work().undo, "undoing")
  own(player, 2)
end, "idle")
step("... stops the undo, without touching it", function(player)
  check(chests(player) == 2, "the new action stays")
  check(built(player) ~= EMPTY and built(player) ~= storage.built, "part of the build is left")
  player.undo_redo_stack.undo() -- (their own)
  check(chests(player) == 1, "their own undone")
end, 2)
step("... nor does undoing that", function(player)
  check(not work().undo and built(player) ~= EMPTY, "the build's rest waits for another undo")
  player.undo_redo_stack.undo()
end, "idle")
step("... and the next undo of the build does the rest", function(player)
  check(built(player) == EMPTY and chests(player) == 1, "all undone")
end)

-- While building
step("the player acts while it builds", function(player)
  wipe(player)
  dev("set_budget", 200)
  dev("click", P, "normal_build")
end, 6)
step("... ", function(player)
  check(work().build, "building")
  storage.before = player.undo_redo_stack.get_undo_item_count()
  check(storage.before > 0, "some of it done")
  own(player, 4)
end, "idle")
step("... the rest goes below their action", function(player)
  local stack = player.undo_redo_stack
  check(built(player) == storage.built, "all built: " .. built(player))
  check(stack.get_undo_item_count() == storage.before + 1, "no items above it: " .. stack.get_undo_item_count())
  stack.undo()
  check(chests(player) == 0 and built(player) == storage.built, "theirs is undone first")
end, 2)
step("... ", function(player) player.undo_redo_stack.undo() end, "idle")
step("... then the build; undone while it builds", function(player)
  check(built(player) == EMPTY and player.undo_redo_stack.get_undo_item_count() == 0, "all of it")
  dev("click", P, "normal_build")
end, 6)
step("... ", function(player)
  check(work().build and player.undo_redo_stack.get_undo_item_count() > 1, "building, in items")
  storage.id = work().build.undo.id
  player.undo_redo_stack.undo()
end, 1)
step("... the build waits", function()
  check(work().undo and work().build, "both under way")
end, "idle")
step("... it goes on in items of its own", function(player)
  local stack = player.undo_redo_stack
  check(built(player) ~= EMPTY and built(player) ~= storage.built, "the rest was built")
  check(stack.get_undo_tag(1, 1, "bezierio_build") ~= storage.id, "with another id")
  stack.undo()
end, "idle")
step("... and is undone", function(player)
  check(built(player) == EMPTY, "all of it")
  dev("set_budget", 1000)
end)

-- Off, and never split
step("the player's setting", function(player)
  dev("click", P, "settings_button")
  dev("set_text", P, "setting_undo_items", "99")
  check(flow.controller().settings.undo_items == 25, "at most 25")
  dev("set_text", P, "setting_undo_items", "3")
  wipe(player)
  dev("click", P, "normal_build")
end, "idle")
step("... 3", function(player)
  check(player.undo_redo_stack.get_undo_item_count() == 3, "3 items: " .. player.undo_redo_stack.get_undo_item_count())
  dev("set_text", P, "setting_undo_items", "1")
  wipe(player)
  dev("click", P, "normal_build")
end, "idle")
step("... 1", function(player)
  check(player.undo_redo_stack.get_undo_item_count() == 1, "never split")
  dev("set_text", P, "setting_undo_items", "25")
  dev("click", P, "settings_button")
  wipe(player)
  dev("click", P, "normal_build")
end, "idle")
step("the map setting off during an undo", function(player)
  player.undo_redo_stack.undo()
  dev("set_spread_undo", false)
end, "idle")
step("... stops it; a build made with it off", function(player)
  check(built(player) ~= EMPTY, "part of the build is left")
  wipe(player)
  dev("click", P, "normal_build")
end, "idle")
step("... is one item, and undoing it starts nothing", function(player)
  local stack = player.undo_redo_stack
  check(stack.get_undo_item_count() == 1, "one item: " .. stack.get_undo_item_count())
  stack.undo()
  check(built(player) == EMPTY and not work().undo, "all undone at once")
  dev("set_spread_undo", true)
end)

step("a build of one item undone, then something else done", function(player)
  dev("set_setting", P, "undo_items", 1)
  wipe(player)
  dev("click", P, "normal_build")
end, "idle")
step("... ", function(player) player.undo_redo_stack.undo() end, 2)
step("... ", function(player)
  check(player.undo_redo_stack.get_redo_tag(1, 1, "bezierio_build"), "to be redone")
  own(player, 6) -- (one item less to redo and one more to undo, as if it was redone)
end, 2)
step("... isn't taken for the build", function(player)
  check(not player.undo_redo_stack.get_undo_tag(1, 1, "bezierio_build"), "the player's own")
  dev("set_setting", P, "undo_items", 25)
end)

-- A full stack, and real entities and tiles
step("the stack full", function(player)
  wipe(player)
  for i = 1, 110 do own(player, -55 + i) end
  dev("click", P, "normal_build")
end, "idle")
step("... undone", function(player)
  check(player.undo_redo_stack.get_undo_item_count() == 100, "full")
  check(built(player) == storage.built, "built: " .. built(player))
  -- (the counts look as if an item of the build was undone: one dropped off the bottom)
  own(player, 56)
  player.undo_redo_stack.undo()
end, 3)
step("... an action done and undone at once leaves the build", function(player)
  check(player.undo_redo_stack.get_undo_item_count() == 99 and built(player) == storage.built, "whole: " .. built(player))
  player.undo_redo_stack.undo()
end, "idle")
step("... the player's own stay; an instant build", function(player)
  check(built(player) == EMPTY and chests(player) == 110, "only the build is undone: " .. chests(player))
  wipe(player)
  player.cheat_mode = true
  dev("click", P, "normal_build")
end, "idle")
local function left(player)
  local s, n = player.surface, 0
  for _, e in pairs(s.find_entities_filtered { name = { "stone-wall", "small-electric-pole", "laser-turret" } }) do
    if not e.to_be_deconstructed() then n = n + 1 end
  end
  return n, s.count_entities_filtered { type = "deconstructible-tile-proxy" }
end
step("... undone (marked for deconstruction)", function(player)
  storage.real = left(player)
  check(storage.real > 50 and player.undo_redo_stack.get_undo_item_count() > 1, "built, in items")
  player.undo_redo_stack.undo()
end, "idle")
step("... and redone", function(player)
  local entities, tiles = left(player)
  check(entities == 0 and tiles > 0, "all of it marked, tiles too: " .. entities .. ", " .. tiles)
  player.undo_redo_stack.redo()
end, "idle")
step("... ", function(player)
  local entities, tiles = left(player)
  check(entities == storage.real and tiles == 0, "none marked: " .. entities .. "/" .. storage.real .. ", " .. tiles)
end)

-- Another player or mod removed the ghost whose action carries the item's tag
step("the first ghost of the newest item gone", function(player)
  player.cheat_mode = false
  wipe(player)
  dev("click", P, "normal_build")
end, "idle")
step("... undone", function(player)
  local first = player.undo_redo_stack.get_undo_item(1)[1].target
  local ghost = player.surface.find_entities_filtered { type = "entity-ghost", position = first.position }[1]
  check(ghost, "found it")
  ghost.destroy()
  player.undo_redo_stack.undo()
end, "idle")
step("... all of it; built again for the editor", function(player)
  check(built(player) == EMPTY, "all undone: " .. built(player))
  wipe(player)
  dev("click", P, "normal_build")
end, "idle")

-- The map editor's paused ticks: nothing runs per tick, so all of it at once.
step("the map editor", function(player)
  player.toggle_map_editor()
  game.tick_paused = false
end, 2)
step("... paused", function(player)
  local stack = player.undo_redo_stack
  local items = stack.get_undo_item_count()
  check(items > 3, "several items: " .. items)
  game.tick_paused = true
  for _ = 1, 2 do
    stack.undo()
    check(built(player) == EMPTY and stack.get_undo_item_count() == 0, "all undone: " .. built(player))
    stack.redo()
    check(stack.get_undo_item_count() == items and stack.get_redo_item_count() == 0, "all redone: " .. stack.get_undo_item_count())
  end
  game.tick_paused = false
  stack.undo()
  check(stack.get_undo_item_count() == items - 1, "not paused: one item in this tick")
end, "idle")
step("... and running", function(player)
  check(player.undo_redo_stack.get_undo_item_count() == 0, "the rest in the next ones")
  player.toggle_map_editor()
  game.tick_paused = false
end, 2)

-- What the last items made is gone: undo() skips those and applies the older action.
-- (No tiles here: undoing those counts as done even when they're gone.)
step("items with nothing left to undo", function(player)
  player.cheat_mode = false
  dev("click", P, "layer_select_-1")
  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
  wipe(player)
  own(player, 0)
  player.undo_redo_stack.set_undo_tag(1, 1, "bezierio_build", "older build")
  dev("click", P, "normal_build")
end, "idle")
step("... undone", function(player)
  local stack = player.undo_redo_stack
  check(stack.get_undo_item_count() > 3, "several items")
  stack.undo()
  for _, name in ipairs({ "stone-wall", "small-electric-pole", "laser-turret" }) do
    for _, ghost in pairs(flow.ghosts(player.surface, name)) do ghost.destroy() end
  end
end, "idle")
step("... the older action is put back", function(player)
  check(chests(player) == 1, "still there")
  check(player.undo_redo_stack.get_undo_item_count() == 1, "and can still be undone: " .. player.undo_redo_stack.get_undo_item_count())
  check(player.undo_redo_stack.get_undo_tag(1, 1, "bezierio_build") == "older build", "as the build's it was")
end)

flow.run("undo")
