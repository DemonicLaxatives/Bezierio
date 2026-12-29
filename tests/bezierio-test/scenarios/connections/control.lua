-- Connecting to track: turns where a new track crosses or ends at existing ones, as ghosts
-- and instantly, undone, round obstacles, and with trains on them. tests/run.sh connections
local flow = require("__bezierio-test__/lib/flow")
local P, dev, check, step = flow.P, flow.dev, flow.check, flow.step

local track_lib = require("__bezierio-test__/lib/track")
local SIGNALS, AREA = track_lib.SIGNALS, track_lib.AREA
local clear_all, signal, track, lay_existing = track_lib.clear_all, track_lib.signal, track_lib.track, track_lib.lay_existing
local state_of, difference, finish_ghosts, check_crossings, train = track_lib.state_of, track_lib.difference, track_lib.finish_ghosts, track_lib.check_crossings, track_lib.train
local curve, check_fits, leads = track_lib.curve, track_lib.check_fits, track_lib.leads

local NORTH, EAST, SOUTH, WEST = 0, 4, 8, 12

local function the_plan() return flow.controller().work.plan.plan end

--- Every way there should be between the new track (eastwards at y = 1) and those it crosses,
--- and none against a one-way track.
local WAYS = {
  { "new to one-way", { -79, 1 }, EAST, { -41, 79 }, SOUTH, true },
  { "one-way to new", { -41, -79 }, SOUTH, { 79, 1 }, EAST, true },
  { "against the one-way track", { -79, 1 }, EAST, { -41, -79 }, NORTH, false },
}
for _, x in ipairs({ 1, 41 }) do
  WAYS[#WAYS + 1] = { "new to south at " .. x, { -79, 1 }, EAST, { x, 79 }, SOUTH, true }
  WAYS[#WAYS + 1] = { "new to north at " .. x, { -79, 1 }, EAST, { x, -79 }, NORTH, true }
  WAYS[#WAYS + 1] = { "from the north at " .. x, { x, -79 }, SOUTH, { 79, 1 }, EAST, true }
  WAYS[#WAYS + 1] = { "from the south at " .. x, { x, 79 }, NORTH, { 79, 1 }, EAST, true }
end
local function check_ways(s, except)
  for _, way in ipairs(WAYS) do
    if way[1] ~= except then check(leads(s, way[2], way[3], way[4], way[5], 160) == way[6], way[1] .. ": " .. tostring(not way[6])) end
  end
end

step("setup", function(player)
  local s = player.surface
  flow.prepare_ground(s)
  player.teleport({ -80, -80 })
  flow.open_window(player)
  curve({ { -89, 1 }, { 89, 1 } })
  dev("set_elem", P, "layer_type", { name = "rail", quality = "normal" })
  dev("set_value", P, "signal_spacing_slider", 0)
  check(flow.layers()[0].connect_track == false, "off by default")
  dev("set_checked", P, "connect_track", true)
  lay_existing(s)
  dev("click", P, "preview_build")
end, "idle")

step("planned", function(player)
  local plan = the_plan()
  log("plan: " .. serpent.line { flow.count_planned(plan), removed = plan.removed, unsignalled = plan.unsignalled, unconnected = plan.unconnected })
  check(plan.unsignalled == 0 and #plan.warnings == 0, "all signalled")
  check(plan.unconnected == 0, "all connected: " .. tostring(plan.unconnected))
  storage.rails = 0
  for _, e in pairs(plan.entities) do if e.track then storage.rails = storage.rails + 1 end end
  storage.before = state_of(player.surface)
  dev("click", P, "normal_build")
end, "idle")

step("ghosts of every rail; undo", function(player)
  local s, n = player.surface, 0
  for _, g in pairs(s.find_entities_filtered { area = AREA, type = "entity-ghost" }) do
    if g.ghost_type ~= "rail-signal" and g.ghost_type ~= "rail-chain-signal" then n = n + 1 end
  end
  check(n == storage.rails, "every rail, also where a signal stood: " .. n .. " of " .. storage.rails)
  player.undo_redo_stack.undo()
end, "idle")

step("undone: as it was; build again", function(player)
  check(state_of(player.surface) == storage.before, "undone: " .. difference(storage.before, state_of(player.surface)))
  dev("click", P, "normal_build")
end, "idle")

step("ghosts built: joined every way; built again", function(player)
  local s = player.surface
  finish_ghosts(s)
  check_crossings(s, 3)
  check_ways(s)
  track_lib.check_signals(s, "ghosts built")
  storage.after = state_of(s)
  dev("click", P, "normal_build")
end, "idle")

step("building again changes nothing; instantly", function(player)
  local s = player.surface
  check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
  lay_existing(s)
  player.cheat_mode = true
  dev("click", P, "normal_build")
end, "idle")

step("instantly: the same as ghosts; undo", function(player)
  local s = player.surface
  check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
  player.undo_redo_stack.undo()
end, "idle")

-- Things in the way -------------------------------------------------------------------

--- Build the straight track with a new plan. (A preview notices new track, but not new walls.)
local function build_anew(mode)
  curve({ { -89, 1 }, { 89, 1 } })
  dev("click", P, mode or "normal_build")
end

--- Rails and ghosts of them in an area.
local function rails_in(s, area)
  return s.count_entities_filtered { area = area, type = track_lib.RAILS } + s.count_entities_filtered { area = area, ghost_type = track_lib.RAILS }
end

step("undone; a wall right across a turn", function(player)
  local s = player.surface
  finish_ghosts(s)
  check(state_of(s) == storage.before, "undone: " .. difference(storage.before, state_of(s)))
  player.cheat_mode = false
  for i = 0, 46 do for j = 0, 1 do
    s.create_entity { name = "stone-wall", position = { -43.5 - i - j, 3.5 + i }, force = "player" }
  end end
  build_anew()
end, "idle")
step("... no such turn, a mark", function(player)
  local s, plan = player.surface, the_plan()
  check(plan.unconnected == 1 and #plan.unconnected_at == 1, "one left out: " .. tostring(plan.unconnected))
  local at = plan.unconnected_at[1]
  check(math.abs(at.x + 41) < 45 and math.abs(at.y - 1) < 45, "marked by the crossing: " .. at.x .. "," .. at.y)
  check(rails_in(s, { { -90, 3.2 }, { -42.5, 60 } }) == 0, "none of it is built")
  finish_ghosts(s)
  check_crossings(s, 3)
  check_ways(s, "new to one-way")
  check(not leads(s, { -79, 1 }, EAST, { -41, 79 }, SOUTH, 160), "no way there")
  check(#flow.controller().work.highlight.items >= 1 or #(dev("storage").sprites[P].highlight_unconnected or {}) > 0, "marks on the map")
  -- one wall, on the turn's own track
  lay_existing(s)
  build_anew()
end, "idle")
step("a wall on the turn", function(player)
  local s = player.surface
  local turn
  for _, g in pairs(s.find_entities_filtered { area = { { -90, 3.5 }, { -43, 60 } }, ghost_type = track_lib.RAILS }) do
    if g.ghost_name == "curved-rail-b" then turn = turn or g.position end
  end
  check(turn, "a turn there")
  storage.wall = turn
  lay_existing(s)
  for x = -1, 0 do for y = -1, 0 do
    check(s.create_entity { name = "stone-wall", position = { turn.x + x + 0.5, turn.y + y + 0.5 }, force = "player" }, "a wall")
  end end
  build_anew()
end, "idle")
step("... round it; trees, rocks and signals are no obstacle", function(player)
  local s, at = player.surface, storage.wall
  check(the_plan().unconnected == 0, "all connected: " .. tostring(the_plan().unconnected))
  finish_ghosts(s)
  check_ways(s)
  check(s.count_entities_filtered { name = "stone-wall", position = { at.x, at.y }, radius = 2 } == 4, "the wall stays")
  lay_existing(s)
  for _, side in ipairs({ -1, 1 }) do
    s.create_entity { name = "tree-01", position = { at.x + side, at.y } }
    s.create_entity { name = "big-rock", position = { at.x, at.y + side } }
  end
  -- (all along the old track: every turn has some of them in its way)
  for y = -30, 30, 4 do signal(s, 1, y) signal(s, 1, y, true) end
  build_anew("build")
end, "idle")
step("... they go; a lake is one", function(player)
  local s, at = player.surface, storage.wall
  local plan = the_plan()
  check(plan.unconnected == 0, "all connected: " .. tostring(plan.unconnected))
  for _, thing in pairs(s.find_entities_filtered { position = at, radius = 3, name = { "tree-01", "big-rock" } }) do
    check(thing.to_be_deconstructed(), "a " .. thing.name .. " goes")
  end
  local ghosts = s.find_entities_filtered { area = AREA, ghost_type = track_lib.RAILS }
  check(#ghosts == storage.rails, "the turns are the same: " .. #ghosts .. " of " .. storage.rails)
  lay_existing(s)
  storage.lake = {}
  for x = -80, -45 do for y = 4, 40 do storage.lake[#storage.lake + 1] = { x, y } end end
  local tiles = {}
  for i, p in ipairs(storage.lake) do tiles[i] = { name = "water", position = p } end
  s.set_tiles(tiles)
  build_anew()
end, "idle")
step("... no turn over the water", function(player)
  local s = player.surface
  check(rails_in(s, { { -80, 5 }, { -46, 40 } }) == 0, "nothing in the lake")
  check(the_plan().unconnected == 1, "left out: " .. tostring(the_plan().unconnected))
  local tiles = {}
  for i, p in ipairs(storage.lake) do tiles[i] = { name = "grass-1", position = p } end
  s.set_tiles(tiles)
end)

for _, side in ipairs({ -1, 1 }) do
  step("signals in pairs, one of each wired", function(player)
    local s = player.surface
    clear_all(s)
    track(s, 1)
    local pole
    for y = -40, 40, 4 do
      local pair = { [-1] = signal(s, 1, y), [1] = signal(s, 1, y, true) }
      local red = defines.wire_connector_id.circuit_red
      local on = s.create_entity { name = "small-electric-pole", position = { 1 + side * 4, y - 0.5 }, force = "player" }
      check(pair[side].get_wire_connector(red, true).connect_to(on.get_wire_connector(red, true)), "wired")
      pole = on
    end
    check(pole, "poles")
    build_anew()
  end, "idle")
  step("... every turn planned is whole", function(player)
    for _, e in pairs(the_plan().entities) do
      if e.track then
        check(player.surface.count_entities_filtered { ghost_name = e.name, position = e.position, direction = e.direction, radius = 0.4 }
          + player.surface.count_entities_filtered { name = e.name, position = e.position, direction = e.direction, radius = 0.4 } > 0,
          "a hole at " .. e.name .. " " .. e.position.x .. "," .. e.position.y)
      end
    end
  end)
end

-- What the map does meanwhile ---------------------------------------------------------

step("a plan for the track as it is", function(player)
  local s = player.surface
  lay_existing(s)
  dev("click", P, "normal_build")
end, "idle")
step("track changed after that", function(player)
  local s = player.surface
  lay_existing(s)
  for _, e in pairs(s.find_entities_filtered { area = { { 38, -100 }, { 44, 100 } }, force = "player" }) do e.destroy() end
  dev("click", P, "normal_build")
end, "idle")
step("... no turns to what's gone; without Signal crossings, moved", function(player)
  check(rails_in(player.surface, { { 20, 3 }, { 90, 60 } }) + rails_in(player.surface, { { 20, -60 }, { 90, -1 } }) == 0, "nothing there")
  lay_existing(player.surface)
  dev("set_checked", P, "signal_crossings", false)
end, "idle")
step("... turns alone", function()
  check_fits("no signals")
  local n = flow.count_planned(the_plan())
  check(not n["rail-chain-signal"] and n["curved-rail-a"] >= 20, "turns alone: " .. tostring(n["curved-rail-a"]))
  dev("click", P, "pointer_button")
end)
step("... moved", function()
  local at = dev("widget", P, "move")
  dev("pointer", P, at)
  dev("stroke", P, { at, { x = at.x, y = at.y + 3 }, { x = at.x, y = at.y + 10 } })
end, "idle")
step("... planned again there", function()
  check_fits("moved")
  dev("click", P, "pointer_button")
  dev("set_checked", P, "signal_crossings", true)
end, "idle")

-- Where the new track ends ------------------------------------------------------------

--- {name, the curve, lay what's there, from, facing, to, facing there, train's stop}
local ENDS = {
  { "a T-junction, south", { { -89, 1 }, { -3, 1 } }, function(s) track(s, 1) end,
    { -79, 1 }, EAST, { 1, 79 }, SOUTH, { -1, 87 } },
  { "a T-junction, north", { { -89, 1 }, { -3, 1 } }, function(s) track(s, 1) end,
    { -79, 1 }, EAST, { 1, -79 }, NORTH, { 3, -87 } },
  { "a siding", { { -70, 9 }, { 30, 9 } }, function(s)
    for x = -89, 89, 2 do s.create_entity { name = "straight-rail", position = { x, 5 }, direction = EAST, force = "player" } end
  end, { -21, 9 }, EAST, { 79, 5 }, EAST, { 87, 7 } },
  { "a loose end", { { -89, 1 }, { 0, 1 } }, function(s)
    for x = 3, 89, 2 do s.create_entity { name = "straight-rail", position = { x, 3 }, direction = EAST, force = "player" } end
  end, { -79, 1 }, EAST, { 79, 3 }, EAST, { 87, 5 } },
}
for _, case in ipairs(ENDS) do
  step(case[1], function(player)
    clear_all(player.surface)
    case[3](player.surface)
    player.cheat_mode = true
    curve(case[2])
    dev("click", P, "normal_build")
  end, "idle")
  step("... joined; a train", function(player)
    local s, from = player.surface, case[4]
    check(the_plan().unconnected == 0, "connected")
    track_lib.check_signals(s, case[1])
    check(leads(s, from, case[5], case[6], case[7], 160), "a way there")
    storage.after = state_of(s)
    dev("click", P, "normal_build")
  end, "idle")
  step("... (built again: the same)", function(player)
    local s, from = player.surface, case[4]
    check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
    storage.trains = { train(s, "there", { from[1] + 11, from[2] }, { -7, 0 }, EAST, case[8], case[7]) }
  end, 500)
  step("... arrived", function()
    local t = storage.trains[1]
    check(t.valid and t.state == defines.train_state.wait_station, "arrived: " .. (t.valid and t.state or "gone"))
  end)
end

-- A main line across a main line --------------------------------------------------------

local function lay_double(s)
  clear_all(s)
  track(s, -1)
  track(s, 5)
  for _, y in ipairs({ -60, 60 }) do
    signal(s, -1, y)
    signal(s, 5, y, true)
  end
end
step("a double line over a double line", function(player)
  lay_double(player.surface)
  curve({ { -89, 2 }, { 89, 2 } })
  dev("click", P, "add_layer_above")
  dev("set_elem", P, "layer_type", { name = "rail", quality = "normal" })
  dev("set_value", P, "signal_spacing_slider", 0)
  dev("set_value", P, "offset_slider", 2)
  dev("set_checked", P, "connect_track", true)
  dev("set_value", P, "direction_of_travel_slider", -1)
end, "idle")
step("... planned", function()
  local plan, at = the_plan(), {}
  for _, e in pairs(plan.entities) do
    if e.track and e.position.x == -79 then at[#at + 1] = { y = e.position.y, layer = e.layer } end
  end
  table.sort(at, function(a, b) return a.y < b.y end)
  log("double: " .. serpent.line { at, unconnected = plan.unconnected, unsignalled = plan.unsignalled })
  check(#at == 2, "two tracks")
  storage.lines = at
  -- (trains keep right: the southern one goes east)
  if at[2].layer ~= 0 then
    for idx, travel in pairs({ [0] = -1, [1] = 1 }) do
      dev("click", P, "layer_settings_" .. idx)
      dev("set_value", P, "direction_of_travel_slider", travel)
    end
  end
end, "idle")
step("... built", function(player)
  check(the_plan().unconnected == 0 and the_plan().unsignalled == 0, "all connected and signalled")
  dev("click", P, "normal_build")
end, "idle")

for round, name in ipairs({ "left", "right" }) do
  step("trains turning " .. name, function(player)
    local s = player.surface
    for _, one in pairs(s.find_entities_filtered { area = AREA, name = SIGNALS }) do
      check(#one.get_connected_rails() > 0, "every signal is on track: " .. one.position.x .. "," .. one.position.y)
    end
    local west, east = storage.lines[1].y, storage.lines[2].y
    -- (the ends of the lines: where to stop, facing which way)
    local out = { [NORTH] = { { 7, -87 }, NORTH }, [SOUTH] = { { -3, 87 }, SOUTH }, [EAST] = { { 87, east + 2 }, EAST }, [WEST] = { { -87, west - 2 }, WEST } }
    local from = {
      [EAST] = { { -70, east }, { -7, 0 } }, [WEST] = { { 70, west }, { 7, 0 } },
      [SOUTH] = { { -1, -70 }, { 0, -7 } }, [NORTH] = { { 5, 70 }, { 0, 7 } },
    }
    storage.trains = {}
    for facing, place in pairs(from) do
      local goal = out[(facing + (round == 1 and 12 or 4)) % 16]
      storage.trains[#storage.trains + 1] = train(s, name .. " from facing " .. facing, place[1], place[2], facing, goal[1], goal[2])
    end
    storage.square = { { -2, west - 1 }, { 6, east + 1 } }
    storage.stopped, storage.started = 0, game.tick
  end)
  for _ = 1, 90 do
    step("trains run", function()
      local a, b = storage.square[1], storage.square[2]
      for _, t in pairs(storage.trains) do
        check(t.valid, "no train was hit")
        if t.speed == 0 and game.tick > storage.started + 60 then
          for _, c in pairs(t.carriages) do
            local p = c.position
            if p.x > a[1] and p.x < b[1] and p.y > a[2] and p.y < b[2] then storage.stopped = storage.stopped + 1 end
          end
        end
      end
    end, 10)
  end
  step("all arrived, none stopped on the crossing", function(player)
    for _, t in pairs(storage.trains) do
      check(t.valid and t.state == defines.train_state.wait_station, "arrived: " .. (t.valid and t.state or "gone"))
      for _, c in pairs(t.carriages) do check(c.health == c.max_health, "no collision") end
    end
    check(storage.stopped == 0, "stopped on the crossing: " .. storage.stopped)
    for _, e in pairs(player.surface.find_entities_filtered { type = { "locomotive", "cargo-wagon", "train-stop" } }) do e.destroy() end
  end)
end

-- Up on elevated track (elevated-rails mod) ---------------------------------------------

-- Poles beside the track, across a double line: where they'd be spaced is on it
step("poles across existing track", function(player)
  local s = player.surface
  clear_all(s)
  for _, x in ipairs({ 1, 5 }) do
    for y = -89, 89, 2 do s.create_entity { name = "straight-rail", position = { x, y }, direction = NORTH, force = "player" } end
  end
  dev("click", P, "add_layer_above")
  dev("set_elem", P, "layer_type", { name = "big-electric-pole", quality = "normal" })
  dev("set_value", P, "spacing_slider", 30)
  curve({ { -89, 1 }, { 89, 1 } })
end, "idle")
step("... none on it, none missing", function(player)
  local s, plan, poles = player.surface, the_plan(), 0
  for _, e in pairs(plan.entities) do
    if e.name == "big-electric-pole" then
      poles = poles + 1
      check(s.can_place_entity { name = e.name, position = e.position, force = "player", build_check_type = defines.build_check_type.manual }, "room for the pole at " .. e.position.x .. "," .. e.position.y)
    end
  end
  check(poles >= 6 and plan.gaps == 0, "poles: " .. poles .. ", gaps: " .. plan.gaps)
  storage.poles = poles
  dev("click", P, "normal_build")
end, "idle")
step("... built", function(player)
  finish_ghosts(player.surface)
  check(player.surface.count_entities_filtered { name = "big-electric-pole" } == storage.poles, "all of them")
  storage.after = state_of(player.surface)
  dev("click", P, "normal_build")
end, "idle")
step("... building again adds none", function(player)
  local s = player.surface
  check(state_of(s) == storage.after, "the same track: " .. difference(storage.after, state_of(s)))
  check(s.count_entities_filtered { name = "big-electric-pole" } == storage.poles and s.count_entities_filtered { type = "entity-ghost" } == 0, "the same poles")
  for _, e in pairs(s.find_entities_filtered { name = "big-electric-pole" }) do e.destroy() end
  local top = 0
  for idx in pairs(flow.layers()) do top = math.max(top, idx) end
  dev("click", P, "layer_delete_" .. top)
end)

local elevated = prototypes.entity["elevated-straight-rail"] ~= nil
local function lay_elevated(s)
  clear_all(s)
  for y = -80, 80, 20 do s.create_entity { name = "rail-support", position = { 1, y }, direction = 0, force = "player" } end
  for y = -89, 89, 2 do s.create_entity { name = "elevated-straight-rail", position = { 1, y }, direction = 0, force = "player" } end
  -- (on the ground: under where the turns would stand)
  for _, y in ipairs({ -13, -7, 9, 15 }) do
    for x = -89, 89, 2 do s.create_entity { name = "straight-rail", position = { x, y }, direction = EAST, force = "player" } end
  end
end
if elevated then
  step("elevated track over elevated track", function(player)
    lay_elevated(player.surface)
    dev("click", P, "layer_delete_1")
    curve({ { -89, 1 }, { 89, 1 } })
    dev("click", P, "layer_settings_0")
    dev("set_value", P, "direction_of_travel_slider", 1)
    dev("set_checked", P, "elevated", true)
    dev("set_checked", P, "ramps", false)
    dev("click", P, "normal_build")
  end, "idle")
  step("... joined, on supports the game takes", function(player)
    local s, plan = player.surface, the_plan()
    log("elevated: " .. serpent.line { flow.count_planned(plan), unconnected = plan.unconnected, warnings = plan.warnings })
    check(plan.unconnected == 0 and #plan.warnings == 0, "all connected and carried: " .. #plan.warnings)
    for _, e in pairs(plan.entities) do
      if e.name == "rail-support" then check(s.count_entities_filtered { name = e.name, position = e.position, radius = 0.1 } == 1, "a support at " .. e.position.x .. "," .. e.position.y) end
      if e.track then check(e.name:find("^elevated%-"), "up there: " .. e.name) end
    end
    -- (as a player's build: refused where nothing carries it)
    local loose = 0
    for _, e in pairs(plan.entities) do
      if e.track then
        local there = s.find_entities_filtered { name = e.name, position = e.position, direction = e.direction, radius = 0.4 }[1]
        check(there, "built: " .. e.name .. " " .. e.position.x .. "," .. e.position.y)
        there.destroy()
        if not s.can_place_entity { name = e.name, position = e.position, direction = e.direction, force = "player", build_check_type = defines.build_check_type.manual } then loose = loose + 1 end
        s.create_entity { name = e.name, position = e.position, direction = e.direction, force = "player" }
      end
    end
    check(loose == 0, "pieces nothing carries: " .. loose)
    for _, way in ipairs({ { { -79, 1 }, EAST, { 1, 79 }, SOUTH }, { { -79, 1 }, EAST, { 1, -79 }, NORTH }, { { 1, -79 }, SOUTH, { 79, 1 }, EAST }, { { 1, 79 }, NORTH, { 79, 1 }, EAST } }) do
      check(leads(s, way[1], way[2], way[3], way[4], 160), "a way from " .. way[2] .. " to " .. way[4])
    end
    storage.after = state_of(s)
    dev("click", P, "normal_build")
  end, "idle")
  step("... building again changes nothing; a train", function(player)
    local s = player.surface
    check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
    storage.trains = { train(s, "up there", { -70, 1 }, { -7, 0 }, EAST, { 1, 79 }) }
  end, 500)
  step("... arrived", function()
    local t = storage.trains[1]
    check(t.valid and t.state == defines.train_state.wait_station, "arrived: " .. (t.valid and t.state or "gone"))
  end)
end

flow.run("connections")
