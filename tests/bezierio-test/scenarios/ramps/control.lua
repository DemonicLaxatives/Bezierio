-- Connecting to track on the other level: turns over ramps where a new track crosses or ends
-- at existing ones, as ghosts and instantly, round obstacles, and with trains on them. Needs
-- the elevated-rails mod. tests/run.sh ramps space-age quality elevated-rails
local flow = require("__bezierio-test__/lib/flow")
local P, dev, check, step = flow.P, flow.dev, flow.check, flow.step

local track_lib = require("__bezierio-test__/lib/track")
local SIGNALS, AREA = track_lib.SIGNALS, track_lib.AREA
local clear_all, signal, track = track_lib.clear_all, track_lib.signal, track_lib.track
local state_of, difference, finish_ghosts, train = track_lib.state_of, track_lib.difference, track_lib.finish_ghosts, track_lib.train
local curve, leads = track_lib.curve, track_lib.leads

local NORTH, EAST, SOUTH, WEST = 0, 4, 8, 12
local EACH, SHARED = 2, 3 -- (1: off)

local function the_plan() return flow.controller().work.plan.plan end
local function log_plan(what)
  local plan = the_plan()
  log(what .. ": " .. serpent.line { flow.count_planned(plan), unconnected = plan.unconnected, unsignalled = plan.unsignalled, warnings = plan.warnings })
  return plan
end

--- Two tracks from north to south, on the ground or up on supports: two-way at x = -19,
--- one-way (southwards) at 21.
local function lay(s, up)
  clear_all(s)
  for _, x in ipairs({ -19, 21 }) do
    if up then
      for y = -90, 90, 20 do s.create_entity { name = "rail-support", position = { x, y }, direction = 0, force = "player" } end
      for y = -89, 89, 2 do s.create_entity { name = "elevated-straight-rail", position = { x, y }, direction = 0, force = "player" } end
      for _, y in ipairs(x == 21 and { -80, 80 } or {}) do
        check(s.create_entity { name = "rail-signal", force = "player", direction = 0, position = { x - 1.5, y - 0.5 }, rail_layer = defines.rail_layer.elevated }, "a signal up there")
      end
    else
      track(s, x)
      for _, y in ipairs(x == 21 and { -80, 80 } or {}) do signal(s, x, y) end
    end
  end
end

--- Every way there should be between the new track (eastwards at y = 1) and those two, and
--- none against the one-way one.
local WAYS = {
  { "new to one-way", { -87, 1 }, EAST, { 21, 87 }, SOUTH, true },
  { "one-way to new", { 21, -87 }, SOUTH, { 87, 1 }, EAST, true },
  { "against the one-way track", { -87, 1 }, EAST, { 21, -87 }, NORTH, false },
  { "new to south", { -87, 1 }, EAST, { -19, 87 }, SOUTH, true },
  { "new to north", { -87, 1 }, EAST, { -19, -87 }, NORTH, true },
  { "from the north", { -19, -87 }, SOUTH, { 87, 1 }, EAST, true },
  { "from the south", { -19, 87 }, NORTH, { 87, 1 }, EAST, true },
}
local function check_ways(s)
  local wrong = {}
  for _, way in ipairs(WAYS) do
    if leads(s, way[2], way[3], way[4], way[5], 200) ~= way[6] then wrong[#wrong + 1] = way[1] .. ": " .. tostring(not way[6]) end
  end
  check(#wrong == 0, table.concat(wrong, ", "))
end

--- What's built is all there and works: joined, carried, signalled.
local function check_built(s, plan)
  track_lib.check_carried(s, plan)
  track_lib.check_signals(s, "built")
  for _, one in pairs(s.find_entities_filtered { area = AREA, name = SIGNALS }) do
    check(#one.get_connected_rails() > 0, "every signal is on track: " .. one.position.x .. "," .. one.position.y)
  end
end

--- A new plan for the straight track. (A preview notices new track, but not new walls.)
local function plan_anew(points)
  curve(points or { { -89, 1 }, { 89, 1 } })
end

local elevated = prototypes.entity["elevated-straight-rail"] ~= nil
step("setup", function(player)
  local s = player.surface
  flow.prepare_ground(s)
  if not elevated then return end
  player.teleport({ -80, -80 })
  flow.open_window(player)
  plan_anew()
  dev("set_elem", P, "layer_type", { name = "rail", quality = "normal" })
  dev("set_value", P, "signal_spacing_slider", 0)
  check(flow.layers()[0].connect_levels == "off", "off by default: " .. tostring(flow.layers()[0].connect_levels))
  dev("select", P, "connect_levels", EACH)
  check(flow.layers()[0].connect_levels == "each", "a ramp per turn")
  dev("set_checked", P, "elevated", true)
  dev("set_checked", P, "ramps", false)
end, "idle")

if elevated then
  for _, up in ipairs({ true, false }) do
    step(up and "elevated over ground track" or "ground under elevated track", function(player)
      player.cheat_mode = false
      lay(player.surface, not up)
      dev("set_checked", P, "elevated", up)
      storage.before = state_of(player.surface)
      plan_anew()
      dev("click", P, "normal_build")
    end, "idle")
    step("ghosts built: joined every way; built again", function(player)
      local s, plan = player.surface, log_plan("ramps")
      check(plan.unconnected == 0 and plan.unsignalled == 0 and #plan.warnings == 0, "no marks")
      check(flow.count_planned(plan)["rail-ramp"] == 6, "a ramp per turn: " .. tostring(flow.count_planned(plan)["rail-ramp"]))
      finish_ghosts(s)
      check_built(s, plan)
      check_ways(s)
      storage.after = state_of(s)
      dev("click", P, "normal_build")
    end, "idle")
    step("building again changes nothing; instantly", function(player)
      local s = player.surface
      check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
      lay(s, not up)
      player.cheat_mode = true
      dev("click", P, "normal_build")
    end, "idle")
    step("instantly: the same as ghosts; undo", function(player)
      local s = player.surface
      check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
      player.undo_redo_stack.undo()
    end, "idle")
    step("undone: as it was", function(player)
      local s = player.surface
      finish_ghosts(s)
      check(state_of(s) == storage.before, "undone: " .. difference(storage.before, state_of(s)))
    end)

    -- Things in the way: walls all along one side, a ramp and rails on both levels, water
    for _, thing in ipairs({ "walls", "a ramp", "a lake" }) do
      step(thing .. " in the way", function(player)
        local s = player.surface
        lay(s, not up)
        if thing == "walls" then
          for x = -89, 89 do
            if math.abs(x + 19) > 4 and math.abs(x - 21) > 4 then s.create_entity { name = "stone-wall", position = { x + 0.5, 9.5 }, force = "player" } end
          end
        elseif thing == "a ramp" then
          for _, x in ipairs({ -39, 1, 41 }) do
            for _, y in ipairs({ -24, 24 }) do check(s.create_entity { name = "rail-ramp", position = { x, y }, direction = 0, force = "player" }, "a ramp there") end
          end
        else
          local tiles = {}
          for x = -60, -30 do for y = 6, 40 do tiles[#tiles + 1] = { name = "water", position = { x, y } } end end
          s.set_tiles(tiles)
        end
        player.cheat_mode = true
        plan_anew()
        dev("click", P, "normal_build")
      end, "idle")
      step("... round it, or marked; all that's planned is built", function(player)
        local s, plan = player.surface, log_plan(thing)
        check((flow.count_planned(plan)["rail-ramp"] or 0) >= 3, "some turns")
        check_built(s, plan)
        local tiles = {}
        for x = -60, -30 do for y = 6, 40 do tiles[#tiles + 1] = { name = "grass-1", position = { x, y } } end end
        s.set_tiles(tiles)
      end)
    end
  end

  -- T-junctions: where a track ends ----------------------------------------------------------

  for _, case in ipairs({ { "down", true, false }, { "down, not over its own ramp", true, true }, { "up", false, false } }) do
    local name, up, own_ramp = table.unpack(case)
    step("ends at track on the other level: " .. name, function(player)
      player.cheat_mode = false
      lay(player.surface, not up)
      dev("set_checked", P, "elevated", up)
      if up then dev("set_checked", P, "ramps", own_ramp) end
      plan_anew({ { -89, 1 }, { -26, 1 } })
      dev("click", P, "normal_build")
    end, "idle")
    step("... joined both ways; built again", function(player)
      local s, plan = player.surface, log_plan("ends " .. name)
      check(plan.unconnected == 0 and plan.unsignalled == 0 and #plan.warnings == 0, "no marks")
      -- (its own at the start)
      check(flow.count_planned(plan)["rail-ramp"] == (own_ramp and 3 or 2), "a ramp per turn: " .. tostring(flow.count_planned(plan)["rail-ramp"]))
      finish_ghosts(s)
      check_built(s, plan)
      local start
      for _, e in pairs(plan.entities) do if e.track and (not start or e.position.x < start[1]) then start = { e.position.x, e.position.y } end end
      check(leads(s, start, EAST, { -19, 87 }, SOUTH, 200) and leads(s, start, EAST, { -19, -87 }, NORTH, 200), "both ways")
      storage.after = state_of(s)
      dev("click", P, "normal_build")
    end, "idle")
    step("... nothing changes; a train", function(player)
      local s = player.surface
      check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
      -- (no room for one between its own ramp and the turns)
      storage.train = not own_ramp and train(s, "to the end", { -70, 1 }, { -7, 0 }, EAST, up and { -21, 87 } or { -19, 87 }, up and SOUTH or nil)
    end, 1200)
    step("... arrived", function(player)
      check(own_ramp or storage.train.valid and storage.train.state == defines.train_state.wait_station, "arrived: " .. (storage.train and storage.train.valid and storage.train.state or "gone"))
      for _, e in pairs(player.surface.find_entities_filtered { type = { "locomotive", "cargo-wagon", "train-stop" } }) do e.destroy() end
    end)
  end

  -- A main line over a main line ----------------------------------------------------------

  local function lay_double(s)
    clear_all(s)
    track(s, -1)
    track(s, 5)
    for _, y in ipairs({ -80, 80 }) do
      signal(s, -1, y)
      signal(s, 5, y, true)
    end
  end
  for _, levels in ipairs({ EACH, SHARED }) do
    step("a double line over a double line" .. (levels == SHARED and ", shared ramps" or ""), function(player)
      lay_double(player.surface)
      player.cheat_mode = true
      plan_anew()
      if flow.layers()[1] then
        dev("click", P, "layer_settings_0")
        dev("select", P, "connect_levels", levels)
        dev("click", P, "layer_settings_1")
      else
        dev("set_checked", P, "elevated", true)
        dev("set_checked", P, "ramps", false)
        dev("select", P, "connect_levels", levels)
        dev("click", P, "add_layer_above")
        dev("set_elem", P, "layer_type", { name = "rail", quality = "normal" })
        dev("set_value", P, "signal_spacing_slider", 0)
        dev("set_checked", P, "elevated", true)
        dev("set_checked", P, "ramps", false)
        dev("set_value", P, "offset_slider", 2)
        dev("set_value", P, "direction_of_travel_slider", -1)
        dev("click", P, "preview_build")
      end
      dev("select", P, "connect_levels", levels)
    end, "idle")
    step("... planned", function()
      local plan, at = log_plan("double"), {}
      for _, e in pairs(plan.entities) do
        if e.track and e.position.x == -79 then at[#at + 1] = { y = e.position.y, layer = e.layer } end
      end
      table.sort(at, function(a, b) return a.y < b.y end)
      check(#at == 2, "two tracks: " .. #at)
      storage.lines = at
      -- (trains keep right: the southern one goes east)
      if at[2].layer ~= 0 then
        for idx, travel in pairs({ [0] = -1, [1] = 1 }) do
          dev("click", P, "layer_settings_" .. idx)
          dev("set_value", P, "direction_of_travel_slider", travel)
        end
      end
    end, "idle")
    step("... built", function()
      local plan = log_plan("double")
      check(plan.unconnected == 0 and plan.unsignalled == 0 and #plan.warnings == 0, "no marks")
      check(flow.count_planned(plan)["rail-ramp"] == (levels == SHARED and 2 or 8), "ramps: " .. tostring(flow.count_planned(plan)["rail-ramp"]))
      dev("click", P, "normal_build")
    end, "idle")
    step("... all there; built again", function(player)
      check_built(player.surface, the_plan())
      storage.after = state_of(player.surface)
      dev("click", P, "normal_build")
    end, "idle")
    step("... nothing changes", function(player)
      check(state_of(player.surface) == storage.after, "the same: " .. difference(storage.after, state_of(player.surface)))
    end)

    for round, name in ipairs({ "left", "right" }) do
      step("trains turning " .. name, function(player)
        local s = player.surface
        local west, east = storage.lines[1].y, storage.lines[2].y
        -- (the ends of the lines: where to stop, facing which way; up there, a rail)
        local out = { [NORTH] = { { 7, -87 }, NORTH }, [SOUTH] = { { -3, 87 }, SOUTH }, [EAST] = { { 87, east } }, [WEST] = { { -87, west } } }
        local from = {
          [EAST] = { { -70, east }, { -7, 0 } }, [WEST] = { { 70, west }, { 7, 0 } },
          [SOUTH] = { { -1, -70 }, { 0, -7 } }, [NORTH] = { { 5, 70 }, { 0, 7 } },
        }
        storage.trains = {}
        for facing, place in pairs(from) do
          local goal = out[(facing + (round == 1 and 12 or 4)) % 16]
          storage.trains[#storage.trains + 1] = train(s, name .. " from facing " .. facing, place[1], place[2], facing, goal[1], goal[2])
        end
      end, levels == SHARED and 2400 or 1200) -- (they wait for each other at the ramps)
      step("all arrived", function(player)
        for _, t in pairs(storage.trains) do
          check(t.valid and t.state == defines.train_state.wait_station, "arrived: " .. (t.valid and t.state or "gone"))
          for _, c in pairs(t.carriages) do check(c.health == c.max_health, "no collision") end
        end
        for _, e in pairs(player.surface.find_entities_filtered { type = { "locomotive", "cargo-wagon", "train-stop" } }) do e.destroy() end
      end)
    end

    step("one for each turn, all at once", function(player)
      local s = player.surface
      local west, east = storage.lines[1].y, storage.lines[2].y
      local out = { [NORTH] = { { 7, -87 }, NORTH }, [SOUTH] = { { -3, 87 }, SOUTH }, [EAST] = { { 87, east } }, [WEST] = { { -87, west } } }
      local from = {
        [EAST] = { { -66, east }, { -76, east } }, [WEST] = { { 66, west }, { 76, west } },
        [SOUTH] = { { -1, -66 }, { -1, -76 } }, [NORTH] = { { 5, 66 }, { 5, 76 } },
      }
      -- (a signal between the two on each track: else the one behind reserves the junction)
      signal(s, -1, -70)
      signal(s, 5, 70, true)
      local up = defines.rail_layer.elevated
      check(s.create_entity { name = "rail-signal", position = { -70.5, east + 1.5 }, direction = WEST, rail_layer = up, force = "player" }, "a signal eastwards")
      check(s.create_entity { name = "rail-signal", position = { 70.5, west - 1.5 }, direction = EAST, rail_layer = up, force = "player" }, "a signal westwards")
      storage.trains = {}
      for facing, places in pairs(from) do
        for i, place in ipairs(places) do
          local to = (facing + (i == 1 and 12 or 4)) % 16
          storage.trains[#storage.trains + 1] = train(s, "facing " .. to, place, nil, facing, out[to][1], out[to][2], 1)
        end
      end
    end, 60)
    for _ = 1, 60 do
      -- (each makes room for the next one there)
      step("... on their way", function()
        for i = #storage.trains, 1, -1 do
          local t = storage.trains[i]
          check(t.valid, "no collision")
          if t.state == defines.train_state.wait_station then
            t.carriages[1].destroy()
            table.remove(storage.trains, i)
          end
        end
      end, 60)
    end
    step("... all arrived", function(player)
      for _, t in ipairs(storage.trains) do
        local at = t.carriages[1].position
        log(string.format("still at %g,%g to %s: %s", at.x, at.y, t.schedule and (t.schedule.records[1].station or serpent.line(t.schedule.records[1].rail.position)) or "?", tostring(t.state)))
      end
      check(#storage.trains == 0, #storage.trains .. " still on their way after a minute")
      for _, e in pairs(player.surface.find_entities_filtered { type = { "locomotive", "train-stop" } }) do e.destroy() end
    end)
  end
end

flow.run("ramps")
