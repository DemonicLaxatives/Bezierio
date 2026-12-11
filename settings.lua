-- Typed locals: checked against data:extend's every-prototype union, a literal
-- costs the language server seconds.
---@type ModIntSettingPrototype
local work_budget = {
  -- Work units per player per tick for planning, drawing and building (see
  -- scripts/jobs.lua). Higher finishes sooner but costs more time per tick;
  -- 1000 is ~2.5-3 ms per tick per player.
  type = "int-setting",
  name = "bezierio-work-budget",
  setting_type = "runtime-global",
  default_value = 1000,
  minimum_value = 200,
  maximum_value = 100000,
  order = "a",
}
---@type ModBoolSettingPrototype
local pencil = {
  -- Players get the pencil (a selection tool, for its drag events) as the curve
  -- tool, and Freehand. The game sends drag events "best effort" (they may be
  -- dropped in multiplayer); off, everyone gets the plain pointer (clicks only).
  type = "bool-setting",
  name = "bezierio-pencil",
  setting_type = "runtime-global",
  default_value = true,
  order = "b",
}
data:extend { work_budget, pencil }
