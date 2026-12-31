-- Track on the map for the scenarios that build across it (crossings, connections): laying
-- it, comparing what stands, what robots would do, the rules for crossings, trains.
local flow = require("__bezierio-test__/lib/flow")
local P, dev, check = flow.P, flow.dev, flow.check

local lib = {}

lib.SIGNALS = { "rail-signal", "rail-chain-signal" }
lib.AREA = { { -100, -100 }, { 100, 100 } }
lib.RAILS = { "straight-rail", "half-diagonal-rail", "curved-rail-a", "curved-rail-b", "rail-ramp", "elevated-straight-rail", "elevated-half-diagonal-rail", "elevated-curved-rail-a", "elevated-curved-rail-b" }

function lib.clear_all(s)
  for _, e in pairs(s.find_entities_filtered { area = lib.AREA }) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
end

--- A signal of the track at `x` for trains southwards (or northwards, opposite it), at the
--- joint at `y`.
function lib.signal(s, x, y, north, name)
  return s.create_entity { name = name or "rail-signal", force = "player", direction = north and 8 or 0,
    position = north and { x + 1.5, y - 0.5 } or { x - 1.5, y - 0.5 } }
end

function lib.track(s, x)
  for y = -89, 89, 2 do s.create_entity { name = "straight-rail", position = { x, y }, direction = 0, force = "player" } end
end

--- Three tracks from north to south, 40 tiles apart.
function lib.lay_existing(s)
  lib.clear_all(s)
  -- one-way: signals far off, needless ones by the crossing, and one where the new track goes
  lib.track(s, -41)
  for _, y in ipairs({ -60, -8, 2, 20, 60 }) do lib.signal(s, -41, y) end
  -- two-way
  lib.track(s, 1)
  for _, y in ipairs({ -60, 60 }) do
    lib.signal(s, 1, y)
    lib.signal(s, 1, y, true)
  end
  -- no signals at all
  lib.track(s, 41)
end

--- Everything there, in one string to compare.
function lib.state_of(s)
  local out = {}
  for _, e in pairs(s.find_entities_filtered { area = lib.AREA, force = "player" }) do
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
function lib.difference(a, b)
  local has, out = {}, {}
  for line in a:gmatch("[^\n]+") do has[line] = true end
  for line in b:gmatch("[^\n]+") do if has[line] then has[line] = nil else out[#out + 1] = "+" .. line end end
  for line in pairs(has) do out[#out + 1] = "-" .. line end
  table.sort(out)
  return #out .. ": " .. table.concat(out, "; ", 1, math.min(#out, 12))
end

--- What robots would do.
function lib.finish_ghosts(s)
  for _, e in pairs(s.find_entities_filtered { area = lib.AREA, to_be_deconstructed = true }) do e.destroy() end
  for _, e in pairs(s.find_entities_filtered { area = lib.AREA, name = lib.SIGNALS }) do
    if e.to_be_upgraded() then
      s.create_entity { name = e.get_upgrade_target().name, position = e.position, direction = e.direction, force = e.force, fast_replace = true, spill = false }
    end
  end
  -- (signals once their rails are there, and elevated rails from their supports on)
  local left, before = s.find_entities_filtered { area = lib.AREA, type = "entity-ghost" }, math.huge
  while #left < before do
    before = #left
    for _, g in pairs(left) do g.revive() end
    left = s.find_entities_filtered { area = lib.AREA, type = "entity-ghost" }
  end
  local names = {}
  for i, g in ipairs(left) do if i <= 5 then names[i] = g.ghost_name .. " " .. g.position.x .. "," .. g.position.y end end
  check(#left == 0, #left .. " ghosts can't be built: " .. table.concat(names, "; "))
end

--- Every signal of the selected drawing's plan is there (or a ghost of it).
function lib.check_signals(s, what)
  for _, e in pairs(flow.controller().work.plan.plan.entities) do
    if e.name:find("signal") then
      local there = s.find_entity(e.name, e.position) or s.find_entities_filtered { ghost_name = e.name, position = e.position, radius = 0.4 }[1]
      check(there, what .. ": a planned signal is missing at " .. e.position.x .. "," .. e.position.y)
    end
  end
end

--- Every planned signal that's built has a use: the game says so of ones with the same block on both sides.
function lib.check_divide(s, what)
  for _, e in pairs(flow.controller().work.plan.plan.entities) do
    local there = e.name:find("signal") and s.find_entity(e.name, e.position)
    check(not there or there.status ~= defines.entity_status.cant_divide_segments, what .. ": a signal divides nothing at " .. e.position.x .. "," .. e.position.y)
  end
end

--- The rules, asked of the game: only chain signals let trains into a crossing.
function lib.check_crossings(s, count)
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
  for _, one in pairs(s.find_entities_filtered { area = lib.AREA, name = lib.SIGNALS }) do
    check(#one.get_connected_rails() > 0, "every signal is on track: " .. one.position.x .. "," .. one.position.y)
  end
end

--- All of a plan's track stands (or its ghosts), and what's up on supports is carried: a
--- player's own build of it isn't refused.
function lib.check_carried(s, plan)
  local loose, signals = {}, {}
  -- (a rail taken out for a moment takes signals with it)
  for _, e in pairs(s.find_entities_filtered { area = lib.AREA, name = lib.SIGNALS }) do
    signals[#signals + 1] = { entity = e, again = { name = e.name, position = e.position, direction = e.direction, rail_layer = e.rail_layer, force = e.force } }
  end
  for _, e in pairs(plan.entities) do
    if e.track then
      local at = " " .. e.name .. " " .. e.position.x .. "," .. e.position.y
      local there = s.find_entities_filtered { name = e.name, position = e.position, direction = e.direction, radius = 0.4 }[1]
      check(there, "built:" .. at)
      if e.name:find("^elevated%-") then
        there.destroy()
        if not s.can_place_entity { name = e.name, position = e.position, direction = e.direction, force = "player", build_check_type = defines.build_check_type.manual } then loose[#loose + 1] = at end
        s.create_entity { name = e.name, position = e.position, direction = e.direction, force = "player" }
      end
    elseif e.name == "rail-support" then
      check(s.count_entities_filtered { name = e.name, position = e.position, radius = 0.1 } == 1, "a support at " .. e.position.x .. "," .. e.position.y)
    end
  end
  for _, one in pairs(signals) do
    if not one.entity.valid then check(s.create_entity(one.again), "the signal is back") end
  end
  check(#loose == 0, #loose .. " pieces nothing carries:" .. table.concat(loose, ";", 1, math.min(#loose, 5)))
end

--- A train of three with its front at a place, going to a stop of its own, or a rail (no
--- `stop_direction`: there are no stops up on elevated track). Or one of `cars`.
function lib.train(s, name, front, back, direction, stop, stop_direction, cars)
  local record = { station = name }
  if stop_direction then
    local there = s.find_entity("train-stop", stop) or s.create_entity { name = "train-stop", position = stop, direction = stop_direction, force = "player" }
    there.backer_name = name
  else
    record = { rail = s.find_entities_filtered { type = lib.RAILS, position = stop, radius = 0.4 }[1], temporary = true }
  end
  local loco = s.create_entity { name = "locomotive", position = front, direction = direction, force = "player" }
  check(loco, name .. ": locomotive")
  loco.insert { name = "rocket-fuel", count = 10 }
  for i = 1, (cars or 3) - 1 do
    check(s.create_entity { name = "cargo-wagon", position = { front[1] + back[1] * i, front[2] + back[2] * i }, direction = direction, force = "player" }, name .. ": wagon " .. i)
  end
  local t = loco.train
  check(#t.carriages == (cars or 3), name .. ": one train of " .. #t.carriages)
  record.wait_conditions = { { type = "time", compare_type = "or", ticks = 100000 } }
  t.schedule = { current = 1, records = { record } }
  t.manual_mode = false
  return t
end

--- Whether a train can get from a rail to another by the rails alone (signals aside), in
--- at most `most` pieces: both by a place on the rail and the way the train faces.
function lib.leads(s, from, facing, to, facing_there, most)
  local start = s.find_entities_filtered { type = lib.RAILS, position = from, radius = 0.4 }[1]
  check(start, "a rail at " .. from[1] .. "," .. from[2])
  local ends, seen = {}, {}
  for _, side in ipairs({ defines.rail_direction.front, defines.rail_direction.back }) do
    local e = start.get_rail_end(side)
    if e.location.direction == facing then ends[1] = { e, 0 } end
  end
  check(ends[1], "a rail facing " .. facing)
  while ends[1] do
    local at, far = table.unpack(table.remove(ends, 1))
    local rail, facing_now = at.rail, at.location.direction
    if rail.position.x == to[1] and rail.position.y == to[2] and facing_now == facing_there then return true end
    local key = rail.unit_number .. "/" .. at.direction
    if not seen[key] and far < most then
      seen[key] = true
      for _, way in ipairs({ defines.rail_connection_direction.straight, defines.rail_connection_direction.left, defines.rail_connection_direction.right }) do
        local on = at.make_copy()
        if on.move_forward(way) then ends[#ends + 1] = { on, far + 1 } end
      end
    end
  end
  return false
end

--- Draw a curve through these points, in place of the one there.
function lib.curve(points)
  dev("click", P, "control_points_clear")
  dev("click", P, "pointer_button")
  for _, p in ipairs(points) do dev("pointer", P, { x = p[1], y = p[2] }) end
  dev("click", P, "pointer_button")
end

--- The selected drawing's plan is what planning it now gives, and all of it is drawn.
function lib.check_fits(what)
  local plan, fresh = flow.controller().work.plan.plan, dev("plan", P)
  local function text(p)
    local out = {}
    for i, e in pairs(p.entities) do out[i] = e.name .. e.position.x .. "," .. e.position.y .. "/" .. (e.direction or 0) end
    for _, r in pairs(p.removed_at) do out[#out + 1] = "removed " .. r.x .. "," .. r.y end
    table.sort(out)
    return table.concat(out, "\n")
  end
  check(plan.done and text(plan) == text(fresh), what .. ": as planned afresh: " .. lib.difference(text(fresh), text(plan)))
  check(flow.controller().work.draw.preview_entities == #plan.entities, what .. ": all drawn")
end

return lib
