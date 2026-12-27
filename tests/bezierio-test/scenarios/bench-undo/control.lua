-- What undoing and redoing costs the engine, by kind and number of actions, as one
-- undo item and split into 25; and what the engine does with tags, events and wires
-- when it undoes from a script (build/undo.lua relies on it).
-- tests/run.sh bench-undo, then read the "BENCH" and "FACT" lines. Not part of the
-- regular test run. Drives the engine directly, not through the mod.
local SPLIT = 25
local SIZES = { 1000, 5000, 20000, 50000 }
local WIDTH = 250 -- cells per row; the field is WIDTH x 200 around the origin

local events = {}
local function on_applied(name)
  return function(e)
    local p = game.get_player(e.player_index)
    events[#events + 1] = { name = name, actions = e.actions, redo = p.undo_redo_stack.get_redo_item_count(), undo = p.undo_redo_stack.get_undo_item_count() }
  end
end
local function listen(on)
  script.on_event(defines.events.on_undo_applied, on and on_applied("undo") or nil)
  script.on_event(defines.events.on_redo_applied, on and on_applied("redo") or nil)
end

local function cell(i) return { x = -WIDTH / 2 + (i - 1) % WIDTH, y = -100 + math.floor((i - 1) / WIDTH) } end
local function centre(i) local c = cell(i) return { c.x + 0.5, c.y + 0.5 } end

local function clear(player)
  local s, stack = player.surface, player.undo_redo_stack
  for _, e in pairs(s.find_entities_filtered { area = { { -140, -110 }, { 140, 110 } } }) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for i = 1, WIDTH * 200 do tiles[i] = { name = "grass-1", position = cell(i) } end
  s.set_tiles(tiles)
  while stack.get_undo_item_count() > 0 do stack.remove_undo_item(1) end
  while stack.get_redo_item_count() > 0 do stack.remove_redo_item(1) end
end

-- kind -> place(player, index, undo_index)
local function ghost(name)
  return function(p, i, undo_index)
    p.surface.create_entity { name = "entity-ghost", inner_name = name, position = centre(i), force = p.force, player = p, undo_index = undo_index }
  end
end
local kinds = {
  ["entity-ghost"] = { place = ghost("stone-wall") },
  ["belt-ghost"] = { place = ghost("transport-belt") },
  ["ghost-in-network"] = { place = ghost("stone-wall"), network = true },
  ["entity"] = { cheat = true, place = function(p, i, undo_index)
    p.surface.create_entity { name = "stone-wall", position = centre(i), force = p.force, player = p, undo_index = undo_index }
  end },
  -- (one connected area: marking its pipes takes time in proportion to n squared)
  ["pipe"] = { cheat = true, max = 20000, place = function(p, i, undo_index)
    p.surface.create_entity { name = "pipe", position = centre(i), force = p.force, player = p, undo_index = undo_index }
  end },
  ["tile-ghost"] = { place = function(p, i, undo_index)
    p.surface.create_entity { name = "tile-ghost", inner_name = "stone-path", position = centre(i), force = p.force, player = p, undo_index = undo_index }
  end },
  ["tile"] = { cheat = true, batch = function(p, from, to, undo_index)
    local tiles = {}
    for i = from, to do tiles[#tiles + 1] = { name = "stone-path", position = cell(i) } end
    p.surface.set_tiles(tiles, true, "abort_on_collision", true, true, p, undo_index)
  end },
  ["deconstruct"] = { before = function(p, i)
    p.surface.create_entity { name = "stone-wall", position = centre(i), force = p.force }
  end, place = function(p, i, undo_index)
    local e = p.surface.find_entity("stone-wall", centre(i))
    e.order_deconstruction(p.force, p, undo_index)
  end },
}
local ORDER = { "entity-ghost", "belt-ghost", "ghost-in-network", "entity", "pipe", "tile-ghost", "tile", "deconstruct" }

local function count(s)
  return s.count_entities_filtered { type = { "entity-ghost", "tile-ghost", "wall", "pipe" }, to_be_deconstructed = false, area = { { -140, -110 }, { 140, 110 } } }
    + s.count_tiles_filtered { name = "stone-path", area = { { -140, -110 }, { 140, 110 } } }
end

local function fill(player, kind, n, items)
  if kind.before then for i = 1, n do kind.before(player, i) end end
  local per = math.ceil(n / items)
  for item = 0, items - 1 do
    local from, to = item * per + 1, math.min(n, (item + 1) * per)
    if kind.batch then
      kind.batch(player, from, to, 0)
    else
      for i = from, to do kind.place(player, i, i == from and 0 or 1) end
    end
  end
end

-- One log line per undo / redo call; the reader takes the worst and the sum.
local function apply(player, label, what)
  local stack = player.undo_redo_stack
  local left = what == "undo" and stack.get_undo_item_count or stack.get_redo_item_count
  while left() > 0 do
    local profiler = helpers.create_profiler()
    if what == "undo" then stack.undo() else stack.redo() end
    profiler.stop()
    log({ "", "BENCH ", label, " ", what, " ", profiler })
    events = {}
  end
end

local function fact(name, value) log("FACT " .. name .. ": " .. (type(value) == "string" and value or serpent.line(value))) end

local function tags_of(stack, which, item)
  local found = {}
  local n = #stack["get_" .. which .. "_item"](item)
  for a = 1, n do
    local t = stack["get_" .. which .. "_tag"](item, a, "probe")
    if t then found[#found + 1] = a .. "/" .. n .. "=" .. tostring(t) end
  end
  return table.concat(found, " ")
end

local function wires(s, name)
  local n = 0
  for _, e in pairs(s.find_entities_filtered { ghost_name = name }) do
    for _, c in pairs(e.get_wire_connectors(false)) do n = n + c.connection_count end
  end
  return n / 2
end

-- Poles in a row, wired as the executor wires them (no undo index), in `items` items.
local function poles(player, items)
  clear(player)
  local list, s = {}, player.surface
  for i = 1, 12 do
    list[i] = s.create_entity { name = "entity-ghost", inner_name = "small-electric-pole", position = { -30.5 + i * 5, 0.5 }, force = player.force,
      player = player, raise_built = true, undo_index = ((i - 1) % (12 / items) == 0) and 0 or 1 }
  end
  for i = 1, 11 do
    for _, id in ipairs({ defines.wire_connector_id.pole_copper, defines.wire_connector_id.circuit_red }) do
      list[i].get_wire_connector(id, true).connect_to(list[i + 1].get_wire_connector(id, true), true, defines.wire_origin.player)
    end
  end
end

local function facts(player)
  local s, stack = player.surface, player.undo_redo_stack
  listen(true)
  -- Tags and events
  clear(player)
  for i = 1, 5 do kinds["entity-ghost"].place(player, i, i == 1 and 0 or 1) end
  stack.set_undo_tag(1, 1, "probe", "A")
  events = {}
  fact("undo returns", stack.undo())
  fact("event raised inside undo()", #events)
  fact("redo items when the event fires", events[1] and events[1].redo)
  local first = events[1] and events[1].actions
  local at = {}
  for i, a in ipairs(first or {}) do if a.tags and a.tags.probe then at[#at + 1] = i .. "/" .. #first end end
  fact("tag in event.actions at", table.concat(at, " "))
  fact("tag on the redo item", tags_of(stack, "redo", 1))
  events = {}
  stack.redo()
  fact("tag on the undo item after redo", tags_of(stack, "undo", 1))
  stack.undo()
  fact("tag on the redo item after a second undo", tags_of(stack, "redo", 1))
  -- A new action and the redo stack
  kinds["entity-ghost"].place(player, 40, 0)
  fact("redo items after a new action by script", stack.get_redo_item_count())

  -- The ghosts gone before the undo
  clear(player)
  for i = 1, 5 do kinds["entity-ghost"].place(player, i, i == 1 and 0 or 1) end
  stack.set_undo_tag(1, 1, "probe", "B")
  for _, e in pairs(s.find_entities_filtered { type = "entity-ghost" }) do e.destroy() end
  events = {}
  fact("undo with nothing left to undo returns", stack.undo())
  fact("... events, actions", { #events, events[1] and #events[1].actions })
  fact("... undo / redo items left", { stack.get_undo_item_count(), stack.get_redo_item_count() })
  if stack.get_redo_item_count() > 0 then
    fact("... actions in the redo item", #stack.get_redo_item(1))
    local ok, r = pcall(stack.get_redo_tag, 1, 1, "probe")
    fact("... its tag", { ok, tostring(r) })
  end
  -- ... with an older item below it
  clear(player)
  kinds["entity-ghost"].place(player, 1, 0)
  kinds["entity-ghost"].place(player, 2, 0)
  s.find_entities_filtered { ghost_name = "stone-wall", position = centre(2) }[1].destroy()
  stack.undo()
  fact("undo skips an item with nothing left and applies the older one", #s.find_entities_filtered { ghost_name = "stone-wall" } == 0)
  -- An item emptied
  clear(player)
  kinds["entity-ghost"].place(player, 1, 0)
  stack.remove_undo_action(1, 1)
  fact("items after removing an item's only action", stack.get_undo_item_count())
  if stack.get_undo_item_count() > 0 then
    local ok, r = pcall(stack.get_undo_tag, 1, 1, "probe")
    fact("tag of an item with no actions", { ok, tostring(r) })
  end

  -- Wires, and the same result split or not
  for _, items in ipairs({ 1, 2, 4 }) do
    poles(player, items)
    local before = wires(s, "small-electric-pole")
    for _ = 1, items do stack.undo() end
    local gone = #s.find_entities_filtered { ghost_name = "small-electric-pole" }
    for _ = 1, items do stack.redo() end
    fact("poles in " .. items .. " items: wires before, poles after undo, poles / wires after redo",
      { before, gone, #s.find_entities_filtered { ghost_name = "small-electric-pole" }, wires(s, "small-electric-pole") })
  end
  listen(false)
end

local tasks = {}
for _, name in ipairs(ORDER) do
  for _, n in ipairs(SIZES) do
    if n <= (kinds[name].max or n) then for _, items in ipairs({ 1, SPLIT }) do
      for _, heard in ipairs({ false, true }) do
        if not heard or name == "entity-ghost" or name == "tile" then
          tasks[#tasks + 1] = { name = name, n = n, items = items, heard = heard }
        end
      end
    end end
  end
end

local at = 0
script.on_event(defines.events.on_tick, function(e)
  if e.tick < 5 then return end
  local player = game.get_player(1)
  if at == 0 then
    player.surface.request_to_generate_chunks({ 0, 0 }, 8)
    player.surface.force_generate_chunk_requests()
    player.surface.always_day = true
    facts(player)
    at = 1
    return
  end
  local t = tasks[at]
  if not t then
    script.finish_test(true)
    return
  end
  at = at + 1
  local kind = kinds[t.name]
  clear(player)
  player.cheat_mode = kind.cheat == true
  if kind.network then
    for x = -100, 100, 50 do
      for y = -75, 75, 50 do
        local r = player.surface.create_entity { name = "roboport", position = { x, y + 110 }, force = player.force }
        if r then r.energy = 1e9 end
      end
    end
  end
  listen(t.heard)
  fill(player, kind, t.n, t.items)
  local label = t.name .. (t.heard and "+event" or "") .. " n=" .. t.n .. " items=" .. t.items
  local placed = count(player.surface)
  apply(player, label, "undo")
  local undone = count(player.surface)
  apply(player, label, "redo")
  log("BENCH-COUNT " .. label .. " placed=" .. placed .. " undone=" .. undone .. " redone=" .. count(player.surface))
end)
