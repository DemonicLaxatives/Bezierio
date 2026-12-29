-- Used by tests/migrate-save.sh. When the save is created (with a copy of Bézierio
-- that has no migrations/ folder), it overwrites Bézierio's storage with data in
-- an old layout. When the save is loaded with the real mod, the game applies the
-- migration files and then raises on_configuration_changed, where this checks the
-- result on the first tick (the game doesn't raise on_configuration_changed when
-- it only applied migrations; Bézierio's tick handler runs first, as this mod
-- depends on it).
---@diagnostic disable-next-line: param-type-mismatch
local function dev(fn, ...) return remote.call("bezierio-dev", fn, ...) end

-- Storage as schema 10 (0.3.2) left it: one curve per player. When a release
-- migrates N -> N+1, put the layout of schema N here and check its conversion in
-- verify() (tests/unit/migrations.lua covers the older ones).
local OLD = {
  schema_version = 10,
  sprites = {},
  controllers = {
    [1] = {
      ui = { preset_index = 1, selected_layer = 0, draw_curve = true, preview_build = true },
      view = {},
      presets = { { name = "Default", layers = { [0] = { type = "empty", name = "", idx = 0, offset = 0 } } } },
      curve = { kind = "catmull_rom", closed = false, points = { { x = 1, y = 2 }, { x = 30, y = 4 } } },
      work = {},
      revision = 3,
      redraw = true,
    },
  },
}

script.on_init(function()
  dev("set_storage", OLD)
  log("MIGRATION FIXTURE written, schema " .. tostring(dev("storage").schema_version))
end)

local function verify(when)
  local s = dev("storage")
  local problems = {}
  local function check(cond, msg) if not cond then table.insert(problems, msg) end end
  check(s.schema_version == dev("schema_version"), "schema " .. tostring(s.schema_version))
  local c = s.controllers[1]
  local d = c and c.nodes and c.nodes[2]
  check(d and d.id == c.ui.drawing and #d.curve.points == 2, "the curve is a drawing, selected")
  check(d and d.draw and d.preview and c.ui.draw_curve == nil and c.curve == nil, "its toggles moved")
  check(d and d.surface == game.surfaces[1] and d.preset.name == "Default", "on the first surface (there is no player), with its preset")
  check(d and d.work and d.work.draw, "its work made anew")
  check(c and c.preset_nodes and c.preset_nodes[2] and c.preset_nodes[2].name == "Default" and c.presets[1].id == 2, "the preset in a tree")
  local builtin = c and c.preset_nodes[c.builtin_folder]
  check(builtin and builtin.name == "Built-in" and #builtin.children == 4 and #c.preset_nodes[1].children == 2 and c.ui.preset_index == 1,
    "the built-in presets in a folder beside it")
  local showcase = builtin and c.preset_nodes[builtin.children[4]]
  local release = showcase and showcase.children and c.preset_nodes[showcase.children[1]]
  check(showcase and showcase.name == "release showcase" and release and release.name == "v0.5.0" and #release.children == 6, "and the release showcase in it")
  check(builtin and c.preset_nodes[builtin.children[1]].description, "described")
  check(s.rebuild_needed == nil, "rebuilt")
  if #problems == 0 then
    log("MIGRATION PASS (" .. when .. ")")
  else
    log("MIGRATION FAIL (" .. when .. "): " .. table.concat(problems, "; "))
  end
end

script.on_event(defines.events.on_tick, function(e)
  if e.tick > 0 then
    verify("first tick")
    script.on_event(defines.events.on_tick, nil)
  end
end)
