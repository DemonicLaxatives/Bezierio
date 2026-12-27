-- Schema 11 -> 12: presets in folders. Every preset becomes a node of a tree
-- (controller.preset_nodes), side by side in its root folder, in the order they had;
-- controller.presets stays the flat list, in the tree's order. A file of its own,
-- after 0.4.0.lua, for the saves that ran that one before this existed.
--
-- Migrations run once per save, also when the mod is first added (after on_init),
-- so this must do nothing on data that is already current.
if storage.schema_version ~= 11 then return end

for _, controller in pairs(storage.controllers or {}) do
  local root = { id = 1, name = "", children = {} }
  controller.preset_nodes = { [1] = root }
  for i, preset in ipairs(controller.presets) do
    preset.id, preset.parent = i + 1, 1
    controller.preset_nodes[i + 1] = preset
    root.children[i] = i + 1
  end
  controller.next_preset_node = #controller.presets + 2
  controller.ui.manager_rename = nil -- (was a place in the list)
end
storage.schema_version = 12
storage.rebuild_needed = true
