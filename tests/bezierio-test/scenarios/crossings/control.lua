-- Signalling crossings: a new track across existing ones, one-way, two-way and without
-- signals, as ghosts and instantly, undone, and with trains on it. tests/run.sh crossings
local flow = require("__bezierio-test__/lib/flow")
local P, dev, check, step = flow.P, flow.dev, flow.check, flow.step

local SIGNALS = { "rail-signal", "rail-chain-signal" }
local AREA = { { -100, -100 }, { 100, 100 } }

local function clear_all(s)
  for _, e in pairs(s.find_entities_filtered { area = AREA }) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
end

--- A signal of the track at `x` for trains southwards (or northwards, opposite it), at the
--- joint at `y`.
local function signal(s, x, y, north, name)
  return s.create_entity { name = name or "rail-signal", force = "player", direction = north and 8 or 0,
    position = north and { x + 1.5, y - 0.5 } or { x - 1.5, y - 0.5 } }
end
local function track(s, x)
  for y = -89, 89, 2 do s.create_entity { name = "straight-rail", position = { x, y }, direction = 0, force = "player" } end
end

--- Three tracks from north to south, 40 tiles apart.
local function lay_existing(s)
  clear_all(s)
  -- one-way: signals far off, needless ones by the crossing, and one where the new track goes
  track(s, -41)
  for _, y in ipairs({ -60, -8, 2, 20, 60 }) do signal(s, -41, y) end
  -- two-way
  track(s, 1)
  for _, y in ipairs({ -60, 60 }) do
    signal(s, 1, y)
    signal(s, 1, y, true)
  end
  -- no signals at all
  track(s, 41)
end

--- Everything there, in one string to compare.
local function state_of(s)
  local out = {}
  for _, e in pairs(s.find_entities_filtered { area = AREA, force = "player" }) do
    if e.type ~= "character" and e.type ~= "locomotive" and e.type ~= "cargo-wagon" and e.type ~= "train-stop" then
      local name = e.type == "entity-ghost" and "ghost " .. e.ghost_name or e.name
      if e.type ~= "entity-ghost" and e.to_be_upgraded() then name = name .. ">" .. e.get_upgrade_target().name end
      if e.to_be_deconstructed() then name = name .. "!" end
      out[#out + 1] = name .. " " .. e.position.x .. "," .. e.position.y .. "/" .. e.direction
    end
  end
  table.sort(out)
  return table.concat(out, "\n")
end
--- The first lines two of those differ in.
local function difference(a, b)
  local has, out = {}, {}
  for line in a:gmatch("[^\n]+") do has[line] = true end
  for line in b:gmatch("[^\n]+") do if has[line] then has[line] = nil else out[#out + 1] = "+" .. line end end
  for line in pairs(has) do out[#out + 1] = "-" .. line end
  table.sort(out)
  return #out .. ": " .. table.concat(out, "; ", 1, math.min(#out, 12))
end

--- What robots would do.
local function finish_ghosts(s)
  for _, e in pairs(s.find_entities_filtered { area = AREA, to_be_deconstructed = true }) do e.destroy() end
  for _, e in pairs(s.find_entities_filtered { area = AREA, name = SIGNALS }) do
    if e.to_be_upgraded() then
      s.create_entity { name = e.get_upgrade_target().name, position = e.position, direction = e.direction, force = e.force, fast_replace = true, spill = false }
    end
  end
  for _ = 1, 2 do -- (signals once their rails are there)
    for _, g in pairs(s.find_entities_filtered { area = AREA, type = "entity-ghost" }) do g.revive() end
  end
  check(s.count_entities_filtered { area = AREA, type = "entity-ghost" } == 0, "every ghost can be built")
end

--- The rules, asked of the game: only chain signals let trains into a crossing.
local function check_crossings(s, count)
  local crossings = 0
  for _, x in ipairs({ -41, 1, 41, 61 }) do
    local rail = s.find_entity("straight-rail", { x, 1 })
    if rail and s.count_entities_filtered { area = { { x - 0.5, 0.5 }, { x + 0.5, 1.5 } }, type = "straight-rail" } == 2 then
      crossings = crossings + 1
      local inbound = rail.get_inbound_signals()
      check(#inbound >= 2, "signals before the crossing at " .. x .. ": " .. #inbound)
      for _, one in pairs(inbound) do
        check(one.type == "rail-chain-signal", "a chain signal before the crossing at " .. x .. ", not at " .. one.position.x .. "," .. one.position.y)
      end
      for _, one in pairs(rail.get_outbound_signals()) do
        check(#one.get_connected_rails() > 0, "the signal after it is on the track")
      end
    end
  end
  check(crossings == count, "crossings: " .. crossings)
  for _, one in pairs(s.find_entities_filtered { area = AREA, name = SIGNALS }) do
    check(#one.get_connected_rails() > 0, "every signal is on track: " .. one.position.x .. "," .. one.position.y)
  end
end

step("setup", function(player)
  local s = player.surface
  flow.prepare_ground(s)
  player.teleport({ -80, -80 })
  flow.open_window(player)
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = -89, y = 1 })
  dev("pointer", P, { x = 89, y = 1 })
  dev("click", P, "pointer_button")
  dev("set_elem", P, "layer_type", { name = "rail", quality = "normal" })
  check(flow.layers()[0].chain_signal_name == "rail-chain-signal", "the layer knows chain signals")
  dev("set_value", P, "signal_spacing_slider", 0)
  lay_existing(s)
  dev("click", P, "preview_build")
end, "idle")

step("planned", function(player)
  local plan = flow.controller().work.plan.plan
  local n = flow.count_planned(plan)
  log("plan: " .. serpent.line { n, removed = plan.removed, unsignalled = plan.unsignalled, foreign = plan.foreign_from and #plan.entities - plan.foreign_from + 1 })
  check(plan.track_read and plan.track_read.found, "existing track read")
  check(plan.unsignalled == 0, "all crossings signalled")
  check(plan.removed >= 2, "signals to remove: " .. plan.removed)
  check(#plan.warnings == 0 and n["straight-rail"] > 80, "straight track: " .. n["straight-rail"])
  storage.rails = n["straight-rail"]
  storage.before = state_of(player.surface)
  dev("click", P, "normal_build")
end, "idle")

step("ghosts: orders on what's there; undo", function(player)
  local s = player.surface
  local marked = #s.find_entities_filtered { area = AREA, name = SIGNALS, to_be_deconstructed = true }
  local plan = flow.controller().work.plan.plan
  check(marked == plan.removed, "signals marked for removal: " .. marked .. "/" .. plan.removed)
  check(#flow.ghosts(s, "straight-rail") == storage.rails, "all rails, also where a signal stood: " .. #flow.ghosts(s, "straight-rail"))
  check(state_of(s) ~= storage.before, "something changed")
  player.undo_redo_stack.undo()
end, "idle")

step("undone: as it was; build again", function(player)
  check(state_of(player.surface) == storage.before, "undone: " .. difference(storage.before, state_of(player.surface)))
  dev("click", P, "normal_build")
end, "idle")

step("ghosts built; built again", function(player)
  local s = player.surface
  finish_ghosts(s)
  check_crossings(s, 3)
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
  check_crossings(s, 3)
  check(state_of(s) == storage.after, "the same: " .. difference(storage.after, state_of(s)))
  player.undo_redo_stack.undo()
end, "idle")

step("undone (as ghosts and orders); trains", function(player)
  local s = player.surface
  -- (undoing an instant build marks things and leaves ghosts, as after a player's own)
  finish_ghosts(s)
  check(state_of(s) == storage.before, "undone: " .. difference(storage.before, state_of(s)))
  dev("click", P, "normal_build")
end, "idle")

-- Trains --------------------------------------------------------------------------

local function train(s, name, front, back, direction, stop, stop_direction)
  s.create_entity { name = "train-stop", position = stop, direction = stop_direction, force = "player" }.backer_name = name
  local loco = s.create_entity { name = "locomotive", position = front, direction = direction, force = "player" }
  check(loco, name .. ": locomotive")
  loco.insert { name = "rocket-fuel", count = 10 }
  for i = 1, 2 do
    check(s.create_entity { name = "cargo-wagon", position = { front[1] + back[1] * i, front[2] + back[2] * i }, direction = direction, force = "player" }, name .. ": wagon " .. i)
  end
  local t = loco.train
  check(#t.carriages == 3, name .. ": one train of " .. #t.carriages)
  t.schedule = { current = 1, records = { { station = name, wait_conditions = { { type = "time", compare_type = "or", ticks = 100000 } } } } }
  t.manual_mode = false
  return t
end

step("trains from every side at once", function(player)
  local s = player.surface
  check_crossings(s, 3)
  storage.trains = {
    train(s, "east", { -70, 1 }, { -7, 0 }, 4, { 87, 3 }, 4),
    train(s, "one-way", { -41, -70 }, { 0, -7 }, 8, { -43, 87 }, 8),
    train(s, "two-way", { 1, 70 }, { 0, 7 }, 0, { 3, -87 }, 0),
    train(s, "no signals before", { 41, -70 }, { 0, -7 }, 8, { 39, 87 }, 8),
  }
  storage.stopped, storage.started = 0, game.tick
end)
for _ = 1, 90 do
  step("trains run", function(player)
    for _, t in pairs(storage.trains) do
      check(t.valid, "no train was hit")
      if t.speed == 0 and game.tick > storage.started + 60 then
        for _, c in pairs(t.carriages) do
          for _, x in ipairs({ -41, 1, 41 }) do
            if math.abs(c.position.x - x) < 5 and math.abs(c.position.y - 1) < 5 then storage.stopped = storage.stopped + 1 end
          end
        end
      end
    end
  end, 10)
end
step("all arrived, none stopped on a crossing", function(player)
  for _, t in pairs(storage.trains) do
    check(t.valid and t.state == defines.train_state.wait_station, "arrived: " .. (t.valid and t.state or "gone"))
    for _, c in pairs(t.carriages) do check(c.health == c.max_health, "no collision") end
  end
  check(storage.stopped == 0, "stopped on a crossing: " .. storage.stopped)
  lay_existing(player.surface)
  player.cheat_mode = false
end, "idle")

-- What the map does meanwhile -------------------------------------------------------

step("track changed after the preview", function(player)
  track(player.surface, 61)
  dev("click", P, "normal_build")
end, "idle")
step("... is seen by the build; a signal's place taken after the plan", function(player)
  local s = player.surface
  finish_ghosts(s)
  check_crossings(s, 4)
  lay_existing(s)
  dev("click", P, "normal_build") -- (a plan for the track as it is)
end, "idle")
step("... the old signal stays", function(player)
  local s = player.surface
  player.undo_redo_stack.undo()
  local plan = flow.controller().work.plan.plan
  for _, r in pairs(plan.removed_at) do
    if not r.first and r.instead[1] and not storage.kept then
      storage.kept = r
      check(s.create_entity { name = "wooden-chest", position = { r.instead[1].x, r.instead[1].y }, force = "player" }, "a chest in the way")
    end
  end
  check(storage.kept, "a signal that needs a stand-in")
  dev("click", P, "normal_build")
end, "idle")
step("... as its stand-in couldn't be built; a wired one", function(player)
  local s, r = player.surface, storage.kept
  local kept = s.find_entities_filtered { position = { r.x, r.y }, radius = 0.4, name = SIGNALS }[1]
  check(kept and not kept.to_be_deconstructed(), "the old signal stays")
  lay_existing(s)
  local wired = s.find_entities_filtered { position = { r.x, r.y }, radius = 0.4, name = SIGNALS }[1]
  local pole = s.create_entity { name = "small-electric-pole", position = { r.x - 3, r.y }, force = "player" }
  local red = defines.wire_connector_id.circuit_red
  check(wired.get_wire_connector(red, true).connect_to(pole.get_wire_connector(red, true)), "wired")
  dev("click", P, "normal_build")
end, "idle")
step("... stays too; the blueprint", function(player)
  local s, r = player.surface, storage.kept
  local kept = s.find_entities_filtered { position = { r.x, r.y }, radius = 0.4, name = SIGNALS }[1]
  check(kept and not kept.to_be_deconstructed(), "the wired signal stays")
  lay_existing(s)
  dev("click", P, "blueprint_build")
end, "idle")
step("... has only the new track's own signals", function(player)
  local plan = flow.controller().work.plan.plan
  local n = 0
  for _, e in pairs(player.cursor_stack.get_blueprint_entities()) do
    if e.name ~= "straight-rail" then
      n = n + 1
      check(e.direction == 12, "a signal of the new track: " .. tostring(e.direction))
    end
  end
  check(n >= 4, "signals in the blueprint: " .. n)
  player.clear_cursor()
  dev("click", P, "layer_settings_0")
  dev("set_checked", P, "signal_crossings", false)
end, "idle")
step("turned off: none", function(player)
  local plan = flow.controller().work.plan.plan
  local n = flow.count_planned(plan)
  check(not n["rail-chain-signal"] and not n["rail-signal"] and plan.removed == 0, "no signals")
  dev("set_checked", P, "signal_crossings", true)
end, "idle")

local function curve(points)
  dev("click", P, "control_points_clear")
  dev("click", P, "pointer_button")
  for _, p in ipairs(points) do dev("pointer", P, { x = p[1], y = p[2] }) end
  dev("click", P, "pointer_button")
end

-- Pairs: on track used both ways, one signal alone would let trains go only one way ----

--- The two-way track, with a pair by the crossing that new ones make needless.
local function lay_two_way(s)
  clear_all(s)
  track(s, 1)
  for _, y in ipairs({ -60, -8, 60 }) do
    signal(s, 1, y)
    signal(s, 1, y, true)
  end
end
--- Signals (and ghosts of them) that stay, by joint: every one has its twin.
local function check_pairs(s, what)
  local n, by_y = 0, {}
  for _, field in ipairs({ "type", "ghost_type" }) do
    for _, e in pairs(s.find_entities_filtered { area = { { -1, -100 }, { 3, 100 } }, [field] = SIGNALS }) do
      if e.direction % 8 == 0 and not e.to_be_deconstructed() then
        n = n + 1
        by_y[e.position.y] = (by_y[e.position.y] or 0) + (e.direction == 0 and 1 or 2)
      end
    end
  end
  for y, sides in pairs(by_y) do check(sides == 3, what .. ": a pair at " .. y .. ", not only side " .. sides) end
  return n
end
step("a pair by the crossing", function(player) lay_two_way(player.surface) dev("click", P, "preview_build") end, "idle")
step("... planned again for it", function(player) dev("click", P, "preview_build") dev("click", P, "normal_build") end, "idle")
for _, thing in ipairs({ "tree-01", "wooden-chest" }) do
  for side = 1, 2 do
    step("a " .. thing .. " on side " .. side .. " of a pair", function(player)
      local s = player.surface
      if thing == "tree-01" and side == 1 then
        local plan = flow.controller().work.plan.plan
        storage.spots, storage.pair = {}, {}
        for _, r in pairs(plan.removed_at) do
          check(#r.instead == 2, "a pair stands in for each: " .. #r.instead)
          storage.pair[#storage.pair + 1] = r
          storage.spots = r.instead
        end
        check(#storage.pair == 2, "the needless pair: " .. #storage.pair)
      end
      lay_two_way(s)
      local at = storage.spots[side]
      check(s.create_entity { name = thing, position = { at.x, at.y }, force = thing == "tree-01" and "neutral" or "player" }, "it's there")
      dev("click", P, "normal_build")
    end, "idle")
    step("... pairs are whole", function(player)
      local s = player.surface
      check_pairs(s, thing .. " " .. side)
      local at = storage.spots[side]
      local built = #s.find_entities_filtered { ghost_type = SIGNALS, position = { at.x, at.y }, radius = 0.4 }
      if thing == "tree-01" then
        local tree = s.find_entities_filtered { type = "tree", position = { at.x, at.y }, radius = 1 }[1]
        check(tree and tree.to_be_deconstructed() and built == 1, "the tree goes, the signal comes: " .. built)
      else
        check(built == 0, "nothing in the chest's place")
        for _, r in pairs(storage.pair) do
          local old = s.find_entities_filtered { type = SIGNALS, position = { r.x, r.y }, radius = 0.4 }[1]
          check(old and not old.to_be_deconstructed(), "the old pair stays")
        end
      end
    end)
  end
end
step("a yard: tracks side by side with no signals", function(player)
  local s = player.surface
  clear_all(s)
  for i = 0, 3 do track(s, 1 + 2 * i) end
  dev("click", P, "normal_build")
end, "idle")
step("... marked", function()
  local plan = flow.controller().work.plan.plan
  check(plan.unsignalled > 0 and not plan.foreign_from, "no room for signals: " .. plan.unsignalled .. " marks")
end)

-- Another force's end while a plan is made
step("the force goes away meanwhile", function(player)
  local s = player.surface
  lay_two_way(s)
  local force = game.create_force("others")
  player.force = force
  for _, e in pairs(s.find_entities_filtered { area = AREA, force = "player" }) do if e.type ~= "character" then e.force = force end end
  dev("set_budget", 200)
  curve({ { -89, 1 }, { 89, 1 } })
end, 1)
for _ = 1, 200 do
  step("... while it's signalling", function()
    local job = flow.controller().work.plan
    local work = job and job.stage == "signals" and job.signal_work
    if storage.merged or not (work and work.crossings and work.crossings.stage == "choose") then return end
    game.merge_forces("others", "player")
    storage.merged = true
  end, 1)
end
step("... no harm done", function(player)
  check(storage.merged and player.force.name == "player", "merged in time")
  dev("set_budget", 1000)
end, "idle")

-- Bends across bends, at any angle ----------------------------------------------------

local BENDS = {
  { { { -80, -61 }, { -10, 30 }, { 80, 10 } }, { { -80, 40 }, { 0, -20 }, { 80, -60 } } },
  { { { -80, 0 }, { 0, 50 }, { 80, -50 } }, { { -70, 70 }, { 10, -10 }, { 70, 70 } } },
  { { { 0, -80 }, { 60, 0 }, { -30, 80 } }, { { 80, -70 }, { -20, 10 }, { 80, 60 } } },
}
for i, pair in ipairs(BENDS) do
  for _, travel in ipairs({ 1, 0, -1 }) do
    local name = "bends " .. i .. ", travel " .. travel
    step(name .. ": the first", function(player)
      clear_all(player.surface)
      player.cheat_mode = true
      dev("set_value", P, "direction_of_travel_slider", i - 2)
      dev("set_value", P, "signal_spacing_slider", 2)
      curve(pair[1])
      dev("click", P, "normal_build")
    end, "idle")
    step("... the one across it", function(player)
      dev("set_value", P, "direction_of_travel_slider", travel)
      curve(pair[2])
      dev("click", P, "normal_build")
    end, "idle")
    step("... " .. name .. " signalled", function(player)
      local s, plan = player.surface, flow.controller().work.plan.plan
      check(plan.unsignalled == 0, "all signalled")
      local crossing, missing = 0, 0
      for _, e in pairs(plan.entities) do
        if e.name:find("signal") and not s.find_entity(e.name, e.position) then
          missing = missing + 1
        end
        local rail = e.track and s.find_entities_filtered { name = e.name, position = e.position, radius = 0.4, direction = e.direction }[1]
        if rail and #rail.get_rail_segment_overlaps() > 0 then
          crossing = crossing + 1
          for _, one in pairs(rail.get_inbound_signals()) do
            check(one.type == "rail-chain-signal", "a chain signal before it, not at " .. one.position.x .. "," .. one.position.y)
          end
        end
      end
      check(missing == 0, "the game took every signal: " .. missing .. " missing")
      check(crossing > 0, "they cross")
      for _, one in pairs(s.find_entities_filtered { area = AREA, name = SIGNALS }) do
        check(#one.get_connected_rails() > 0, "every signal is on track: " .. one.position.x .. "," .. one.position.y)
      end
    end)
  end
end
step("back to the straight one", function(player)
  player.cheat_mode = false
  dev("set_value", P, "direction_of_travel_slider", 1)
  dev("set_value", P, "signal_spacing_slider", 0)
  lay_existing(player.surface)
  curve({ { -89, 1 }, { 89, 1 } })
end, "idle")

-- Moving and selecting ----------------------------------------------------------------

--- The selected drawing's plan is what planning it now gives, and all of it is drawn.
local function check_fits(what)
  local plan, fresh = flow.controller().work.plan.plan, dev("plan", P)
  local function text(p)
    local out = {}
    for i, e in pairs(p.entities) do out[i] = e.name .. e.position.x .. "," .. e.position.y .. "/" .. (e.direction or 0) end
    for _, r in pairs(p.removed_at) do out[#out + 1] = "removed " .. r.x .. "," .. r.y end
    table.sort(out)
    return table.concat(out, "\n")
  end
  check(plan.done and text(plan) == text(fresh), what .. ": as planned afresh: " .. difference(text(fresh), text(plan)))
  check(flow.controller().work.draw.preview_entities == #plan.entities, what .. ": all drawn")
end
local function render_objects() return #dev("storage").sprites[P].drawings[storage.drawing].preview end

step("moved by whole tiles", function(player)
  check_fits("before")
  dev("click", P, "pointer_button")
end)
step("... with the move icon", function(player)
  storage.first = flow.controller().curve.points[1].y
  local at = dev("widget", P, "move")
  dev("pointer", P, at)
  dev("stroke", P, { at, { x = at.x, y = at.y + 3 }, { x = at.x, y = at.y + 10 } })
  check(flow.controller().curve.points[1].y == storage.first + 10, "moved: " .. flow.controller().curve.points[1].y)
end, "idle")
step("... planned again for the track there", function(player)
  check_fits("moved")
  dev("click", P, "pointer_button")
  storage.drawing = flow.controller().ui.drawing
  if not player.gui.screen.bezierio_drawing_window then dev("click", P, "drawing_manager_button") end
  dev("click", P, "drawing_new")
end, "idle")
step("another drawing selected; the track changed", function(player)
  check(flow.controller().ui.drawing ~= storage.drawing, "another one")
  storage.objects = render_objects()
  for _, e in pairs(player.surface.find_entities_filtered { area = { { 38, -100 }, { 44, 100 } }, force = "player" }) do e.destroy() end
  dev("click", P, "drawing_label_" .. storage.drawing)
end, "idle")
step("... selected again: planned and drawn for it", function(player)
  check(flow.controller().ui.drawing == storage.drawing, "selected")
  check_fits("selected again")
  check(render_objects() < storage.objects, "fewer signals drawn: " .. render_objects() .. " of " .. storage.objects)
  lay_existing(player.surface)
  dev("click", P, "layer_settings_0")
end, "idle")

step("elevated: only where it's on the ground", function(player)
  if not prototypes.entity["elevated-straight-rail"] then
    log("(no elevated-rails mod: skipped)")
    return
  end
  dev("set_checked", P, "elevated", true)
end, "idle")
step("... no signals at the crossings below", function(player)
  if not prototypes.entity["elevated-straight-rail"] then return end
  local plan = flow.controller().work.plan.plan
  check(not plan.foreign_from and plan.removed == 0, "existing track left alone: " .. tostring(plan.foreign_from) .. ", " .. plan.removed)
end)

flow.run("crossings")
