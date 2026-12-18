-- The spaced and scattered layer types: turrets (facing, ammo), lamps, land mines,
-- radars, solar panels, accumulators. tests/run.sh types
local flow = require("__bezierio-test__/lib/flow")
local P, dev, check, el, step = flow.P, flow.dev, flow.check, flow.el, flow.step
local layers = flow.layers

local function on_layer(plan, idx)
  local out = {}
  for _, e in pairs(plan.entities) do if e.layer == idx then table.insert(out, e) end end
  return out
end

local function clear_all(s, keep_ghosts_of)
  for _, e in pairs(s.find_entities_filtered { area = { { -80, -80 }, { 80, 80 } } }) do
    if e.type ~= "character" and not (keep_ghosts_of and e.type == "entity-ghost" and e.ghost_name == keep_ghosts_of) then
      e.destroy()
    end
  end
end

step("setup: a straight curve east", function(player)
  flow.prepare_ground(player.surface)
  flow.open_window(player)
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = -40.5, y = 0.5 })
  dev("pointer", P, { x = 40.5, y = 0.5 })
  dev("click", P, "pointer_button")
  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
end)

--- The item names a picker offers (its elem_filters, as the game hands them back).
local function picker_offers(player, name)
  local set = {}
  for _, f in pairs(el(player, name).elem_filters or {}) do
    for _, n in pairs(type(f.name) == "table" and f.name or { f.name }) do set[n] = true end
  end
  return set
end

step("the layer item picker offers what the force has unlocked", function(player)
  local artillery = player.force.technologies["artillery"]
  local picker = el(player, "layer_type")
  local offers = picker_offers(player, "layer_type")
  check(offers["transport-belt"] and offers["stone-wall"], "belts, and the wall the layer holds, offered")
  check(not offers["artillery-turret"], "artillery turrets not offered before artillery is researched")
  artillery.researched = true
  check(picker.valid, "the picker is updated in place, not rebuilt")
  check(picker_offers(player, "layer_type")["artillery-turret"], "artillery turrets offered once researched")
  artillery.researched = false
  check(not picker_offers(player, "layer_type")["artillery-turret"], "and gone again when the research is undone")
end)

step("pick the new types", function(player)
  local offered = {}
  for _, n in pairs(dev("item_filter")[1].name) do offered[n] = true end
  for _, item in ipairs({ "gun-turret", "flamethrower-turret", "artillery-turret", "small-lamp", "land-mine", "radar", "solar-panel", "accumulator" }) do
    check(offered[item], item .. " offered in the picker")
  end

  -- L1: flamethrowers face outward (south, on this curve)
  dev("click", P, "add_layer_above")
  dev("set_elem", P, "layer_type", { name = "flamethrower-turret", quality = "normal" })
  check(layers()[1].type == "turret" and layers()[1].turn_limited and el(player, "facing") and not el(player, "ammo"), "flamethrower: facing, no ammo")
  dev("set_value", P, "spacing_slider", 8)

  -- L-1: artillery first: its one slot takes 15 shells (ammo_stack_limit), though
  -- they stack to 1 (it once crashed: a slider from 1 to 1); spacing up to twice its range
  dev("click", P, "add_layer_below")
  dev("set_elem", P, "layer_type", { name = "artillery-turret", quality = "normal" })
  local artillery = prototypes.entity["artillery-turret"]
  check(el(player, "spacing_slider").get_slider_maximum() == math.ceil(2 * artillery.attack_parameters.range),
    "artillery spacing up to twice its range: " .. el(player, "spacing_slider").get_slider_maximum())
  check(el(player, "auto_targeting") and el(player, "auto_targeting").state and layers()[-1].auto_targeting == true, "artillery: auto targeting, on by default")
  dev("set_elem", P, "ammo", "artillery-shell")
  check(layers()[-1].ammo == "artillery-shell" and layers()[-1].ammo_count == artillery.automated_ammo_count, "artillery: what inserters top it up to (5): " .. layers()[-1].ammo_count)
  check(el(player, "ammo_count_slider") and el(player, "ammo_count_slider").get_slider_maximum() == artillery.ammo_stack_limit,
    "artillery: up to its ammo_stack_limit (15): " .. (el(player, "ammo_count_slider") and el(player, "ammo_count_slider").get_slider_maximum() or "no slider"))
  -- L-1: gun turrets with ammo (cleared first: switching item keeps shared settings, the count too)
  dev("set_elem", P, "layer_type", nil)
  dev("set_elem", P, "layer_type", { name = "gun-turret", quality = "normal" })
  check(not el(player, "facing") and el(player, "ammo"), "gun turret: ammo, no facing")
  check(not el(player, "auto_targeting"), "gun turret: no auto targeting setting")
  local gun_range = prototypes.entity["gun-turret"].attack_parameters.range
  check(el(player, "spacing_slider").get_slider_maximum() == math.ceil(2 * gun_range), "gun turret spacing up to twice its range")
  -- quality lengthens the range, and so the spacing (with the quality mod)
  if prototypes.quality["uncommon"] and not prototypes.quality["uncommon"].hidden then
    dev("set_elem", P, "layer_type", { name = "gun-turret", quality = "uncommon" })
    local longer = math.ceil(2 * gun_range * prototypes.quality["uncommon"].range_multiplier)
    check(longer > math.ceil(2 * gun_range) and el(player, "spacing_slider").get_slider_maximum() == longer,
      "uncommon gun turret spacing up to " .. longer .. ": " .. el(player, "spacing_slider").get_slider_maximum())
    dev("set_elem", P, "layer_type", nil)
    dev("set_elem", P, "layer_type", { name = "gun-turret", quality = "normal" })
  end
  check(not el(player, "ammo_count_slider"), "no ammo count before ammo is picked")
  -- only ammo a gun turret fires, even once rockets and shells are unlocked
  local rocketry = player.force.technologies["rocketry"]
  rocketry.researched = true
  local offers = picker_offers(player, "ammo")
  check(offers["firearm-magazine"] and not offers["rocket"] and not offers["cannon-shell"], "ammo picker: only what a gun turret fires " .. serpent.line(offers))
  rocketry.researched = false
  check(picker_offers(player, "ammo")["firearm-magazine"] and not picker_offers(player, "ammo")["rocket"],
    "ammo picker: magazines, no rockets before rocketry")
  dev("set_elem", P, "ammo", "rocket")
  check(layers()[-1].ammo == nil and el(player, "ammo").elem_value == nil, "rockets refused for a gun turret")
  dev("set_elem", P, "ammo", "firearm-magazine")
  check(layers()[-1].ammo == "firearm-magazine" and el(player, "ammo_count_slider"), "magazines accepted, count shown")
  check(layers()[-1].ammo_count == prototypes.entity["gun-turret"].automated_ammo_count, "ammo count: what inserters top it up to (10), not cut down: " .. layers()[-1].ammo_count)
  local fits = prototypes.entity["gun-turret"].get_inventory_size(defines.inventory.turret_ammo) * prototypes.item["firearm-magazine"].stack_size
  check(el(player, "ammo_count_slider").get_slider_maximum() == fits, "ammo count up to what fits: " .. el(player, "ammo_count_slider").get_slider_maximum() .. "/" .. fits)
  dev("set_text", P, "ammo_count_value", tostring(fits + 50))
  check(layers()[-1].ammo_count == fits, "more than fits: clamped to " .. fits .. ", got " .. layers()[-1].ammo_count)
  dev("set_value", P, "ammo_count_slider", 25)
  dev("set_value", P, "spacing_slider", 6)
  -- targeting priorities: a slot per entry, one more to add
  check(el(player, "priority_targets_1") and not el(player, "priority_targets_2") and not el(player, "ignore_unprioritised"), "one empty priority slot")
  dev("set_elem", P, "priority_targets_1", "small-biter")
  dev("set_elem", P, "priority_targets_2", "medium-spitter")
  check(layers()[-1].priority_targets[2] == "medium-spitter" and el(player, "priority_targets_3"), "two targets, a third slot")
  dev("set_elem", P, "priority_targets_1", nil)
  check(#layers()[-1].priority_targets == 1 and layers()[-1].priority_targets[1] == "medium-spitter", "clearing a slot closes the gap")
  dev("set_elem", P, "priority_targets_2", "small-biter")
  dev("set_checked", P, "ignore_unprioritised", true)
  check(layers()[-1].ignore_unprioritised == true, "only these targets")

  -- L2: red lamps; L-2: wired mines
  dev("click", P, "add_layer_above")
  dev("set_elem", P, "layer_type", { name = "small-lamp", quality = "normal" })
  check(not el(player, "cycle_length_slider") and not el(player, "cyclic_colormap") and not el(player, "stretched_colormap"), "colormap settings hidden")
  check(layers()[2].color == "rgb" and layers()[2].color_red == 255 and layers()[2].color_green == 255
    and layers()[2].color_blue == 255 and not layers()[2].always_on, "lamp: white RGB, not always on, by default")
  dev("select", P, "color", 2) -- rgb, cyclic, stretched
  check(layers()[2].color == "cyclic" and layers()[2].cyclic_colormap == "rainbow" and el(player, "cycle_length_slider")
    and el(player, "cyclic_colormap") and not el(player, "color_red_slider") and not el(player, "stretched_colormap"), "cyclic: rainbow, length shown, RGB hidden")
  check(#el(player, "color_preview").children == 24 and el(player, "cycle_phase_slider"), "cyclic: phase shown, a strip in the preview")
  local first = el(player, "color_preview").children[1].style.color
  check(first.r > 0.99 and first.g < 0.01 and first.b < 0.01, "rainbow preview starts red")
  dev("set_value", P, "cycle_phase_slider", 50)
  first = el(player, "color_preview").children[1].style.color
  check(layers()[2].cycle_phase == 50 and first.r < 0.01 and first.g > 0.99 and first.b > 0.99, "phase 50: the preview starts cyan " .. serpent.line(first))
  dev("set_value", P, "cycle_phase_slider", 0)
  dev("select", P, "cyclic_colormap", 2) -- twilight
  first = el(player, "color_preview").children[1].style.color
  check(layers()[2].cyclic_colormap == "twilight" and first.r > 0.85 and first.g > 0.8 and first.b > 0.85, "twilight: the preview starts light " .. serpent.line(first))
  dev("select", P, "color", 3)
  check(layers()[2].color == "stretched" and layers()[2].stretched_colormap == "viridis" and el(player, "stretched_colormap")
    and not el(player, "cycle_length_slider") and not el(player, "cyclic_colormap"), "stretched: viridis, no cycle settings")
  local bars = el(player, "color_preview").children
  check(#bars == 24 and bars[1].style.color.b > 0.3 and bars[1].style.color.g < 0.05 and bars[24].style.color.r > 0.95 and bars[24].style.color.g > 0.85,
    "stretched preview: viridis from purple to yellow")
  dev("select", P, "color", 1)
  check(el(player, "color_red_slider") and not el(player, "cycle_length_slider") and not el(player, "stretched_colormap"), "RGB: sliders shown")
  local swatch = el(player, "color_preview")
  check(#swatch.children == 1 and swatch.children[1].style.color.g > 0.99, "RGB: one white swatch")
  dev("set_value", P, "color_green_slider", 20)
  dev("set_value", P, "color_blue_slider", 0)
  local c = el(player, "color_preview").children[1].style.color
  check(c.r > 0.99 and c.g < 0.1 and c.b < 0.01, "the swatch follows the sliders: " .. serpent.line(c))
  dev("set_checked", P, "always_on", true)
  check(layers()[2].color_green == 20 and layers()[2].color_blue == 0 and layers()[2].always_on == true,
    "lamp colour red, always on: " .. tostring(layers()[2].color_green) .. " " .. tostring(layers()[2].always_on))
  dev("click", P, "add_layer_below")
  dev("set_elem", P, "layer_type", { name = "land-mine", quality = "normal" })
  check(el(player, "density_slider") and not el(player, "mine_spacing_slider"), "scattered: density shown")
  dev("select", P, "pattern", 2)
  check(layers()[-2].pattern == "grid" and el(player, "mine_spacing_slider") and not el(player, "density_slider"), "grid: spacing shown")
  dev("select", P, "pattern", 1)
  dev("set_value", P, "density_slider", 30)
  dev("set_value", P, "radius_slider", 3)
  dev("set_checked", P, "red_wire", true)
  check(layers()[-2].type == "land-mine" and layers()[-2].circuit_distance > 0, "mines, with wire reach")

  -- radar spacing follows its range
  dev("click", P, "add_layer_above")
  dev("set_elem", P, "layer_type", { name = "radar", quality = "normal" })
  check(layers()[3].spacing == 192, "radar spacing from its range: " .. layers()[3].spacing)
  dev("set_elem", P, "layer_type", { name = "solar-panel", quality = "normal" })
  check(layers()[3].type == "solar-panel", "solar panels")
  dev("click", P, "layer_select_0")
end)

step("force build ghosts", function(player)
  dev("click", P, "preview_build")
  dev("click", P, "build")
end, "idle")

step("ghosts face, request ammo, are wired", function(player)
  local s = player.surface
  local plan = dev("plan", P)
  local guns_planned = #on_layer(plan, -1)
  check(el(player, "totals_items").caption:find("[item=firearm-magazine]×" .. (25 * guns_planned), 1, true),
    "ammo in the totals: " .. el(player, "totals_items").caption)
  local flamers = s.find_entities_filtered { ghost_name = "flamethrower-turret" }
  check(#flamers == #on_layer(plan, 1) and #flamers > 5, "flamethrower ghosts: " .. #flamers)
  for _, g in pairs(flamers) do check(g.direction == defines.direction.south, "flamethrower faces south (outward)") end
  local guns = s.find_entities_filtered { ghost_name = "gun-turret" }
  check(#guns > 5, "gun turret ghosts")
  for _, g in pairs(guns) do
    local req = g.item_requests[1]
    check(req and req.name == "firearm-magazine" and req.count == 25, "gun turret ghost requests 25 magazines")
    local targets = g.priority_targets
    check(#targets == 2 and targets[1].name == "medium-spitter" and targets[2].name == "small-biter" and g.ignore_unprioritised_targets, "ghost has the priorities")
  end
  local mines = s.find_entities_filtered { ghost_name = "land-mine" }
  check(#mines > 20, "mine ghosts: " .. #mines)
  local wired, green = 0, 0
  for _, m in pairs(mines) do
    local c = m.get_wire_connector(defines.wire_connector_id.circuit_red, false)
    if c and c.connection_count > 0 then wired = wired + 1 end
    local g = m.get_wire_connector(defines.wire_connector_id.circuit_green, false)
    if g and g.connection_count > 0 then green = green + 1 end
  end
  check(wired > #mines * 0.8 and green == 0, "mine ghosts wired red only: " .. wired .. "/" .. #mines .. ", green " .. green)
  local lamp_ghosts = s.find_entities_filtered { ghost_name = "small-lamp" }
  check(#lamp_ghosts == #on_layer(plan, 2), "lamp ghosts")
  for _, g in pairs(lamp_ghosts) do
    -- (a ghost doesn't report its colour; the lamps revived from these are checked for it)
    check(g.always_on, "lamp ghost always on")
  end
  check(#s.find_entities_filtered { ghost_name = "solar-panel" } == #on_layer(plan, 3), "solar panel ghosts")
  clear_all(s, "gun-turret") -- (the gun turret ghosts get revived)
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("instant: loaded turrets, red lamps", function(player)
  local s = player.surface
  local guns = s.find_entities_filtered { name = "gun-turret" }
  check(#guns > 5, "gun turrets built")
  for _, t in pairs(guns) do
    check(t.get_item_count("firearm-magazine") == 25, "loaded with 25 magazines: " .. t.get_item_count("firearm-magazine"))
    check(#t.priority_targets == 2 and t.ignore_unprioritised_targets, "built with the priorities")
  end
  check(#s.find_entities_filtered { type = "entity-ghost" } == 0, "the gun turret ghosts were revived")
  check(#s.find_entities_filtered { type = "item-request-proxy" } == 0, "no ammo request left over")
  for _, lamp in pairs(s.find_entities_filtered { name = "small-lamp" }) do
    check(lamp.color and lamp.color.r > 0.9 and lamp.color.g < 0.2, "lamp is red")
    check(lamp.always_on, "lamp is always on")
  end
  for _, f in pairs(s.find_entities_filtered { name = "flamethrower-turret" }) do
    check(f.direction == defines.direction.south, "flamethrower built facing south")
  end
  player.cheat_mode = false
  clear_all(s)
  dev("click", P, "blueprint_build")
end, "idle")

step("blueprint keeps facing, ammo and colour", function(player)
  local stack = player.cursor_stack
  check(stack.valid_for_read and stack.is_blueprint, "blueprint in cursor")
  local faced, loaded, colored, wired = 0, 0, 0, 0
  for _, e in pairs(stack.get_blueprint_entities()) do
    if e.name == "flamethrower-turret" and e.direction == defines.direction.south then faced = faced + 1 end
    if e.name == "gun-turret" and e.items and e.items[1] and e.items[1].id.name == "firearm-magazine" then loaded = loaded + 1 end
    if e.name == "small-lamp" and e.color and e.color.r > 0.9 and e.color.g < 0.2 and e.always_on then colored = colored + 1 end
    if e.name == "land-mine" and e.wires and #e.wires > 0 then wired = wired + 1 end
    if e.name == "gun-turret" then
      local list = e["priority-list"]
      check(list and #list == 2 and list[1].name == "medium-spitter" and e["ignore-unprioritised"] == true, "priorities in the blueprint")
    end
  end
  check(faced > 5 and loaded > 5 and wired > 10, string.format("facing %d, ammo %d, wired mines %d", faced, loaded, wired))
  log("blueprint lamps with colour: " .. colored)
  check(colored > 0, "lamp colours and always on in the blueprint")
  player.clear_cursor()
end)

step("built over: real lamps, turrets and flamethrowers first", function(player)
  clear_all(player.surface)
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("... new settings, then a ghost build over them", function(player)
  local s = player.surface
  storage.counts = {
    lamps = s.count_entities_filtered { name = "small-lamp" },
    flamers = s.count_entities_filtered { name = "flamethrower-turret" },
    guns = s.count_entities_filtered { name = "gun-turret" },
  }
  check(storage.counts.lamps > 5 and storage.counts.flamers > 5 and storage.counts.guns > 5, "built: " .. serpent.line(storage.counts))
  -- lamps blue, not always on; flamethrowers facing inward; guns with one priority, shooting anything
  dev("click", P, "layer_select_2")
  dev("set_value", P, "color_red_slider", 0)
  dev("set_value", P, "color_blue_slider", 255)
  dev("set_checked", P, "always_on", false)
  dev("click", P, "layer_ok")
  dev("click", P, "layer_select_1")
  dev("select", P, "facing", 2)
  dev("click", P, "layer_ok")
  dev("click", P, "layer_select_-1")
  dev("set_elem", P, "priority_targets_1", nil)
  dev("set_checked", P, "ignore_unprioritised", false)
  dev("set_elem", P, "ammo", "piercing-rounds-magazine")
  dev("set_value", P, "ammo_count_slider", 15)
  dev("click", P, "layer_ok")
  check(layers()[2].color_blue == 255 and layers()[1].facing == "inward" and #layers()[-1].priority_targets == 1, "settings changed")
  player.cheat_mode = false
  dev("click", P, "build")
end, "idle")

step("... the real ones were turned and set up in place, no ghosts", function(player)
  local s = player.surface
  for _, name in ipairs({ "small-lamp", "flamethrower-turret", "gun-turret" }) do
    check(#s.find_entities_filtered { ghost_name = name } == 0, "no " .. name .. " ghosts")
  end
  check(s.count_entities_filtered { name = "small-lamp" } == storage.counts.lamps
    and s.count_entities_filtered { name = "flamethrower-turret" } == storage.counts.flamers
    and s.count_entities_filtered { name = "gun-turret" } == storage.counts.guns, "the same entities")
  for _, lamp in pairs(s.find_entities_filtered { name = "small-lamp" }) do
    check(lamp.color.r < 0.01 and lamp.color.b > 0.99 and not lamp.always_on, "lamp blue, not always on: " .. serpent.line(lamp.color))
    check(not lamp.to_be_deconstructed(), "lamp kept")
  end
  for _, f in pairs(s.find_entities_filtered { name = "flamethrower-turret" }) do
    check(f.direction == defines.direction.north, "flamethrower turned inward (north): " .. f.direction)
  end
  for _, g in pairs(s.find_entities_filtered { name = "gun-turret" }) do
    check(#g.priority_targets == 1 and g.priority_targets[1].name == "small-biter" and not g.ignore_unprioritised_targets, "gun turret priorities pasted")
  end
  -- the new ammo requested: 15 piercing rounds in, the 25 magazines out
  for _, g in pairs(s.find_entities_filtered { name = "gun-turret" }) do
    local proxy = g.item_request_proxy
    local wants = proxy and proxy.item_requests[1]
    local out = proxy and proxy.removal_plan[1]
    check(wants and wants.name == "piercing-rounds-magazine" and wants.count == 15, "piercing rounds requested: " .. serpent.line(wants))
    check(out and out.id.name == "firearm-magazine" and out.items.in_inventory[1].count == 25, "magazines to come out: " .. serpent.line(out))
  end
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("... building instantly loads the new ammo", function(player)
  local s = player.surface
  for _, g in pairs(s.find_entities_filtered { name = "gun-turret" }) do
    check(g.get_item_count("piercing-rounds-magazine") == 15 and g.get_item_count("firearm-magazine") == 0,
      "loaded: " .. g.get_item_count("piercing-rounds-magazine") .. " piercing, " .. g.get_item_count("firearm-magazine") .. " magazines")
  end
  check(#s.find_entities_filtered { type = "item-request-proxy" } == 0, "the requests are done with")
  player.cheat_mode = false
  -- Lamp ghosts in another colour: a ghost doesn't take a new colour, so they're replaced.
  -- (gun turret ghosts too, for their ammo below)
  for _, e in pairs(s.find_entities_filtered { name = { "small-lamp", "gun-turret" } }) do e.destroy() end
  dev("click", P, "build")
end, "idle")

step("lamp ghosts, then a new colour", function(player)
  local s = player.surface
  local ghosts = s.find_entities_filtered { ghost_name = "small-lamp" }
  check(#ghosts == storage.counts.lamps, "lamp ghosts: " .. #ghosts)
  check(ghosts[1].tags and ghosts[1].tags.bezierio_color and ghosts[1].tags.bezierio_color.b > 0.99, "lamp ghosts tagged with their colour")
  for _, g in pairs(s.find_entities_filtered { ghost_name = "gun-turret" }) do
    local wants = g.item_requests[1]
    check(wants and wants.name == "piercing-rounds-magazine" and wants.count == 15, "gun ghost requests 15 piercing rounds")
  end
  dev("click", P, "layer_select_-1")
  dev("set_value", P, "ammo_count_slider", 30)
  dev("click", P, "layer_ok")
  dev("click", P, "layer_select_2")
  dev("set_value", P, "color_red_slider", 255)
  dev("set_value", P, "color_blue_slider", 0)
  dev("set_checked", P, "always_on", true)
  dev("click", P, "layer_ok")
  dev("click", P, "build")
end, "idle")

step("... replaced by ghosts in the new colour", function(player)
  local s = player.surface
  local ghosts = s.find_entities_filtered { ghost_name = "small-lamp" }
  check(#ghosts == storage.counts.lamps, "as many lamp ghosts: " .. #ghosts)
  for _, g in pairs(ghosts) do
    local c = g.tags and g.tags.bezierio_color
    check(c and c.r > 0.99 and c.b < 0.01 and g.always_on, "ghost in the new colour, always on")
  end
  for _, g in pairs(s.find_entities_filtered { ghost_name = "gun-turret" }) do
    local wants = g.item_requests
    check(#wants == 1 and wants[1].name == "piercing-rounds-magazine" and wants[1].count == 30, "gun ghost now requests 30: " .. serpent.line(wants))
  end
  -- the old ghosts' removal is in the build's undo item (undoing brings them back)
  local removed = 0
  for _, action in pairs(player.undo_redo_stack.get_undo_item(1)) do
    if action.type == "removed-entity" and action.target and action.target.name == "small-lamp" then removed = removed + 1 end
  end
  check(removed == #ghosts, "old lamp ghosts' removal can be undone: " .. removed .. "/" .. #ghosts)
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("... and the lamps revived from them too", function(player)
  local s = player.surface
  check(#s.find_entities_filtered { ghost_name = "small-lamp" } == 0, "revived")
  local lamps = s.find_entities_filtered { name = "small-lamp" }
  check(#lamps == storage.counts.lamps, "lamps: " .. #lamps)
  for _, lamp in pairs(lamps) do
    check(lamp.color.r > 0.99 and lamp.color.b < 0.01 and lamp.always_on, "lamp red, always on: " .. serpent.line(lamp.color))
  end
  for _, g in pairs(s.find_entities_filtered { name = "gun-turret" }) do
    check(g.get_item_count("piercing-rounds-magazine") == 30, "gun turret loaded with 30: " .. g.get_item_count("piercing-rounds-magazine"))
  end
  -- (back to facing outward, for the diagonal flamethrowers)
  dev("click", P, "layer_select_1")
  dev("select", P, "facing", 1)
  dev("click", P, "layer_ok")
  player.cheat_mode = false
end)

step("diagonal flamethrowers", function(player)
  local s = player.surface
  clear_all(s)
  dev("click", P, "control_points_clear")
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = -30.5, y = -30.5 })
  dev("pointer", P, { x = 30.5, y = 30.5 })
  dev("click", P, "pointer_button")
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("diagonal flamethrowers built where planned", function(player)
  local s = player.surface
  local planned = on_layer(dev("plan", P), 1)
  check(#planned > 3, "flamethrowers planned")
  for _, e in pairs(planned) do
    check(e.direction == defines.direction.southwest, "planned facing south-west: " .. tostring(e.direction))
    local built = s.find_entity("flamethrower-turret", e.position)
    check(built and built.direction == defines.direction.southwest, "built at " .. e.position.x .. "," .. e.position.y .. ", facing south-west")
  end
  player.cheat_mode = false
end)

step("a layer that isn't placed keeps its room", function(player)
  local before = dev("plan", P)
  if player.gui.screen.bezierio_layer_window then dev("click", P, "layer_ok") end
  check(el(player, "layer_place_1").toggled and not el(player, "place"), "placed by default, toggled in the list")
  dev("click", P, "layer_place_1")
  local after = dev("plan", P)
  check(#on_layer(before, 1) > 5 and #on_layer(after, 1) == 0, "nothing planned on it")
  local a, b = on_layer(before, 2), on_layer(after, 2)
  local same = #a == #b
  for i = 1, #a do same = same and b[i] and a[i].position.x == b[i].position.x and a[i].position.y == b[i].position.y end
  check(same and #a > 0, "the layer outside it where it was")
  local label = el(player, "layer_label_1")
  check(label.tooltip and label.tooltip[1] == "tooltip.layer-not-placed" and label.style.font_color.r < 0.6, "the list says so: greyed, with a tooltip")
  check(not el(player, "layer_place_1").toggled, "the toggle shows it")
  dev("click", P, "layer_place_1")
  check(layers()[1].place == nil and #on_layer(dev("plan", P), 1) > 5, "placed again")
end)

-- Artillery's auto targeting, off: on the ghosts, in blueprints, on the turrets
-- built from them; then switched on and built over them.
local ARTILLERY_PRESET = {
  format = "bezierio-preset", version = 1, name = "artillery",
  layers = { { idx = 0, offset = 0, item = "artillery-turret", quality = "normal", spacing = 30, auto_targeting = false } },
}

step("artillery: auto targeting off", function(player)
  local s = player.surface
  clear_all(s)
  if player.gui.screen.bezierio_layer_window then dev("click", P, "layer_ok") end
  dev("click", P, "preset_import")
  el(player, "preset_import_text").text = helpers.encode_string(helpers.table_to_json(ARTILLERY_PRESET))
  dev("click", P, "preset_import_confirm")
  check(layers()[0].name == "artillery-turret" and layers()[0].auto_targeting == false, "artillery preset imported, auto targeting off")
  dev("click", P, "control_points_clear")
  dev("click", P, "pointer_button")
  -- (clear of the character at the origin, which would keep a ghost from being revived)
  dev("pointer", P, { x = -60.5, y = 20.5 })
  dev("pointer", P, { x = 60.5, y = 20.5 })
  dev("click", P, "pointer_button")
  player.cheat_mode = false
  dev("click", P, "build")
end, "idle")

step("... ghosts with it off", function(player)
  local ghosts = player.surface.find_entities_filtered { ghost_name = "artillery-turret" }
  check(#ghosts > 2, "artillery ghosts: " .. #ghosts)
  for _, g in pairs(ghosts) do check(g.artillery_auto_targeting == false, "ghost: auto targeting off") end
  dev("click", P, "blueprint_build")
end, "idle")

step("... in the blueprint", function(player)
  local stack = player.cursor_stack
  local off = 0
  for _, e in pairs(stack.get_blueprint_entities()) do
    if e.name == "artillery-turret" then
      check(e.artillery_auto_targeting == false, "blueprint: auto targeting off")
      off = off + 1
    end
  end
  check(off > 2, "artillery in the blueprint: " .. off)
  player.clear_cursor()
  -- the character on one of the ghosts: moved aside when it's revived
  local ghost = player.surface.find_entities_filtered { ghost_name = "artillery-turret", limit = 1 }[1]
  player.character.teleport(ghost.position)
  storage.stood = ghost.position
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("... the turrets built from the ghosts, then switched on and built over", function(player)
  local s = player.surface
  local built = s.find_entities_filtered { name = "artillery-turret" }
  local left = #s.find_entities_filtered { ghost_name = "artillery-turret" }
  check(#built > 2 and left == 0, "revived: " .. #built .. " built, " .. left .. " ghosts left")
  local at, stood = player.character.position, storage.stood
  check(math.abs(at.x - stood.x) >= 1.5 or math.abs(at.y - stood.y) >= 1.5,
    "the character moved off the turret: " .. at.x .. "," .. at.y .. " (stood at " .. stood.x .. "," .. stood.y .. ")")
  for _, a in pairs(built) do check(a.artillery_auto_targeting == false, "built: auto targeting off") end
  storage.artillery = #built
  dev("click", P, "layer_select_0")
  dev("set_checked", P, "auto_targeting", true)
  dev("click", P, "layer_ok")
  check(layers()[0].auto_targeting == true, "switched on")
  player.cheat_mode = false
  dev("click", P, "build")
end, "idle")

step("... switched on in place", function(player)
  local s = player.surface
  local built = s.find_entities_filtered { name = "artillery-turret" }
  check(#built == storage.artillery and #s.find_entities_filtered { ghost_name = "artillery-turret" } == 0, "the same turrets, no ghosts")
  for _, a in pairs(built) do check(a.artillery_auto_targeting == true, "auto targeting on now") end
  clear_all(s)
end)

-- Railguns (Space Age): 3x5 and facing 8 ways, so they don't fill their square;
-- every inserter has to drop into the turret itself (it once never did).
local RAILGUN_PRESET = {
  format = "bezierio-preset", version = 1, name = "railguns",
  layers = {
    { idx = -2, offset = 0, item = "turbo-transport-belt", quality = "normal", lines = 1, line_gap = 0, flow = "forward", undergrounds = false },
    { idx = -1, offset = 0, item = "medium-electric-pole", quality = "normal", spacing = 8, smart = true, red_wire = false, green_wire = false },
    { idx = 0, offset = 0, item = "railgun-turret", quality = "normal", spacing = 5, facing = "outward", inserter = "inserter", pipe_feed = false, ammo_count = 10 },
  },
}

step("railguns: fed from the belt", function(player)
  if not prototypes.entity["railgun-turret"] then return log("railguns: no Space Age, skipped") end
  local s = player.surface
  clear_all(s)
  for _, t in pairs({ "railgun", "turbo-transport-belt" }) do
    if player.force.technologies[t] then player.force.technologies[t].researched = true end
  end
  if player.gui.screen.bezierio_layer_window then dev("click", P, "layer_ok") end
  dev("click", P, "preset_import")
  el(player, "preset_import_text").text = helpers.encode_string(helpers.table_to_json(RAILGUN_PRESET))
  dev("click", P, "preset_import_confirm")
  check(layers()[0].name == "railgun-turret" and layers()[0].inserter == "inserter", "railgun preset imported")
  dev("click", P, "control_points_clear")
  dev("click", P, "pointer_button")
  -- straight, then bending through the diagonals (the curve of the bug report)
  dev("pointer", P, { x = -40.5, y = -30.5 })
  dev("pointer", P, { x = -10.5, y = 12.5 })
  dev("pointer", P, { x = 30.5, y = 20.5 })
  dev("pointer", P, { x = 50.5, y = 50.5 })
  dev("click", P, "pointer_button")
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("railguns: every inserter drops into a railgun", function(player)
  if not prototypes.entity["railgun-turret"] then return end
  local s = player.surface
  local plan = dev("plan", P)
  local guns = s.find_entities_filtered { name = "railgun-turret" }
  local inserters = s.find_entities_filtered { name = "inserter" }
  local facings = {}
  for _, g in pairs(guns) do facings[g.direction] = true end
  local n = 0
  for _ in pairs(facings) do n = n + 1 end
  local fed_by = {}
  for _, ins in pairs(inserters) do if ins.drop_target then fed_by[ins.drop_target.unit_number] = true end end
  local per = {}
  for _, g in pairs(guns) do
    per[g.direction] = per[g.direction] or { 0, 0 }
    per[g.direction][fed_by[g.unit_number] and 1 or 2] = per[g.direction][fed_by[g.unit_number] and 1 or 2] + 1
  end
  log("railguns: (fed, unfed) per facing " .. serpent.line(per) .. " inserters " .. #inserters .. " unfed " .. plan.unfed)
  check(#guns > 8 and n >= 2, "railguns built facing straight and diagonally: " .. #guns .. ", " .. n .. " facings")
  -- Straight, every one is fed; on a diagonal the body leaves a gap to the belt
  -- that a straight inserter can't always bridge (those are counted unfed).
  for d, counts in pairs(per) do
    if d % 4 == 0 then check(counts[2] == 0, "facing " .. d .. ": every railgun fed (" .. counts[1] .. ")") end
  end
  for _, ins in pairs(inserters) do
    check(ins.drop_target and ins.drop_target.name == "railgun-turret",
      "inserter at " .. ins.position.x .. "," .. ins.position.y .. " drops into a railgun")
    check(s.find_entities_filtered { position = ins.pickup_position, name = "turbo-transport-belt", limit = 1 }[1],
      "inserter at " .. ins.position.x .. "," .. ins.position.y .. " picks up from the belt")
  end
  check(#inserters + plan.unfed == #guns and #inserters >= #guns / 2,
    "railguns fed: " .. #inserters .. ", counted unfed: " .. plan.unfed .. ", of " .. #guns)
  player.cheat_mode = false
end)

-- Lightning attractors (Space Age): spaced by their attraction range, which grows
-- with quality; smart poles reach them (they deliver electricity).
local ROD_PRESET = {
  format = "bezierio-preset", version = 1, name = "rods",
  layers = {
    { idx = 0, offset = 0, item = "lightning-rod", quality = "normal" },
    { idx = 1, offset = 0, item = "small-electric-pole", quality = "normal", smart = true },
  },
}

step("lightning rods: spacing from the range, quality included", function(player)
  if not prototypes.entity["lightning-rod"] then return log("lightning rods: no Space Age, skipped") end
  local s = player.surface
  clear_all(s)
  local range = prototypes.entity["lightning-rod"].get_attraction_range_elongation("normal")
  dev("click", P, "preset_import")
  el(player, "preset_import_text").text = helpers.encode_string(helpers.table_to_json(ROD_PRESET))
  dev("click", P, "preset_import_confirm")
  dev("click", P, "layer_select_0")
  dev("set_elem", P, "layer_type", { name = "lightning-rod", quality = "normal" })
  local rod = layers()[0]
  check(rod.type == "lightning-attractor" and rod.attraction_range == range and rod.spacing == math.floor(range),
    "rods: range " .. tostring(rod.attraction_range) .. ", spacing " .. tostring(rod.spacing))
  check(el(player, "spacing_slider").get_slider_maximum() == math.floor(2 * range), "spacing up to twice the range")
  check(rod.needs_power, "smart poles reach rods")
  if prototypes.quality["legendary"] then
    local legendary = prototypes.entity["lightning-rod"].get_attraction_range_elongation("legendary")
    dev("set_elem", P, "layer_type", { name = "lightning-rod", quality = "legendary" })
    rod = layers()[0]
    check(legendary > range and rod.attraction_range == legendary, "legendary rods reach further: " .. legendary .. " (normal " .. range .. ")")
    check(el(player, "spacing_slider").get_slider_maximum() == math.floor(2 * legendary), "and may be spaced further apart")
    dev("set_elem", P, "layer_type", { name = "lightning-rod", quality = "normal" })
  end
  dev("click", P, "layer_select_0")
  -- The game only lets players build them where there is lightning (manual and
  -- ghost checks refuse them on Nauvis): build on Fulgora.
  local fulgora = game.planets["fulgora"].surface or game.planets["fulgora"].create_surface()
  flow.prepare_ground(fulgora)
  storage.home = { surface = player.surface.name, position = player.position }
  player.teleport({ 0, -20 }, fulgora)
  check(fulgora.can_place_entity { name = "lightning-rod", position = { 0.5, 40.5 }, force = player.force, build_check_type = defines.build_check_type.manual },
    "rods can be built on Fulgora")
end)

-- (a step later: the game raises on_player_changed_surface after the teleport's tick)
step("lightning rods: a new drawing on the surface travelled to", function(player)
  if not prototypes.entity["lightning-rod"] then return end
  check(dev("controller", P).ui.drawing == nil, "the last surface's drawing let go of")
  dev("click", P, "pointer_button")
  dev("pointer", P, { x = -40.5, y = 0.5 })
  dev("pointer", P, { x = 40.5, y = 20.5 })
  dev("click", P, "pointer_button")
  player.cheat_mode = true
  dev("click", P, "build")
end, "idle")

step("lightning rods: built along the curve, on the network", function(player)
  if not prototypes.entity["lightning-rod"] then return end
  local rods = player.surface.find_entities_filtered { name = "lightning-rod" }
  check(#rods >= 4, "rods built: " .. #rods)
  for _, r in pairs(rods) do
    check(r.electric_network_id ~= nil, "rod at " .. r.position.x .. "," .. r.position.y .. " in a pole's supply area")
  end
  check(dev("plan", P).unpowered == 0, "none reported unpowered")
  player.cheat_mode = false
  player.teleport(storage.home.position, storage.home.surface)
end)

flow.run("types")
