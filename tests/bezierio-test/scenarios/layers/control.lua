-- The layer list and detail pane, the view settings, and window state.
-- tests/run.sh layers
local flow = require("__bezierio-test__/lib/flow")
-- (the mod itself requires it as scripts.builtin_presets; from this mod only the full path works)
---@diagnostic disable-next-line: different-requires
local builtin_presets = require("__Bezierio__/scripts/builtin_presets")
local P, dev, check, el, step = flow.P, flow.dev, flow.check, flow.el, flow.step
local controller, layers = flow.controller, flow.layers

step("setup + open window", function(player)
  flow.prepare_ground(player.surface)
  flow.open_window(player)
end)

step("configure layers", function(player)
  -- Clicking the picker (which opens the item chooser in the real game) must not
  -- rebuild the pane: that destroyed the picker before it could open.
  local picker = el(player, "layer_type")
  dev("click", P, picker)
  check(picker.valid, "item picker survives being clicked")
  check(layers()[0].type == "empty", "click alone changes nothing")

  local offered = {}
  for _, n in pairs(dev("item_filter")[1].name) do offered[n] = true end
  check(offered["stone-wall"] and offered["small-electric-pole"] and offered["rail"], "walls, poles and rails offered in the picker")

  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
  dev("set_value", P, "radius_slider", 2)
  check(layers()[0].radius == 2, "radius from slider")
  local radius_box = el(player, "radius_value")
  dev("click", P, radius_box)
  check(radius_box.valid, "number box survives being clicked")
  dev("set_text", P, "radius_value", "99")
  check(layers()[0].radius == 10, "radius clamped to 10")
  dev("set_text", P, "radius_value", "1")

  dev("click", P, "add_layer_above")
  check(controller().ui.selected_layer == 1, "new layer selected")
  dev("set_elem", P, "layer_type", { name = "small-electric-pole", quality = "normal" })
  check(layers()[1].size == 1, "small pole is 1x1, not 2x2: " .. layers()[1].size)
  check(not el(player, "smart_placement"), "smart placement checkbox gone")
  dev("set_checked", P, "red_wire", true)
  check(layers()[1].red_wire == true and not layers()[1].green_wire, "red wire on, green off")
  dev("set_checked", P, "green_wire", true)

  dev("click", P, "add_layer_below")
  dev("set_elem", P, "layer_type", { name = "stone-brick", quality = "normal" })
  dev("set_value", P, "radius_slider", 3)
  dev("set_value", P, "checkerboard_slider", -2)
  check(layers()[-1].type == "tile" and layers()[-1].radius == 3, "tile layer")
  -- another similar item keeps the settings (and so does switching back)
  dev("set_elem", P, "layer_type", { name = "concrete", quality = "normal" })
  check(layers()[-1].name == "concrete" and layers()[-1].radius == 3 and layers()[-1].checkerboard == -2
    and el(player, "radius_slider").slider_value == 3, "settings kept when the item changes")
  dev("set_elem", P, "layer_type", { name = "stone-brick", quality = "normal" })
  check(layers()[-1].radius == 3 and layers()[-1].checkerboard == -2, "settings kept switching back")

  dev("click", P, "add_layer_above")
  dev("set_elem", P, "layer_type", { name = "laser-turret", quality = "normal" })
  dev("set_value", P, "offset_slider", 1)
  dev("set_value", P, "spacing_slider", 6)
  check(layers()[2].size == 2 and layers()[2].offset == 1, "turret layer")

  -- an empty layer 3; move it and the selection follows; delete it
  dev("click", P, "add_layer_above")
  dev("click", P, "layer_ok")
  dev("drag", P, "layer_grip_3", "layer_label_2")
  check(layers()[2].type == "empty" and layers()[2].idx == 2 and layers()[3].type == "electric-turret" and layers()[3].idx == 3
    and controller().ui.selected_layer == 2 and el(player, "layer_select_2").toggled, "dragged down, selected")
  dev("drag", P, "layer_grip_2", "layer_grip_-1")
  check(layers()[-1].type == "empty" and layers()[0].placed_by == "stone-brick" and layers()[3].type == "electric-turret", "over several rows, across layer 0: those between move over")
  dev("drag", P, "layer_grip_-1", "layer_settings_2")
  check(layers()[2].type == "empty" and layers()[0].name == "stone-wall" and layers()[-1].placed_by == "stone-brick" and layers()[-1].idx == -1, "and back")
  local revision = controller().revision
  dev("drag", P, "layer_grip_2", "layer_label_1", true)
  dev("drag", P, "layer_grip_2", "layer_grip_2")
  dev("drag", P, "layer_grip_2", nil)
  dev("drag", P, "layer_grip_2", "preset_select")
  check(controller().revision == revision and not controller().ui.row_drag, "a click, or let go on its own row or outside the list: nothing moves")
  dev("drag", P, "layer_grip_2", "layer_place_3")
  dev("click", P, "layer_delete_3")
  check(layers()[3] == nil and layers()[2].type == "electric-turret", "deleted")

  dev("click", P, "layer_select_0")
  check(controller().ui.selected_layer == 0 and el(player, "layer_type").elem_value.name == "stone-wall", "layer 0 selected")
  local delete_0 = el(player, "layer_delete_0")
  check(not delete_0.enabled and delete_0.tooltip[1] == "tooltip.delete-layer-0", "layer 0 can't be deleted, says why")
  check(el(player, "layer_rows").type == "scroll-pane", "layer list scrolls")
end)

step("narrow window: everyday controls only", function(player)
  dev("click", P, "pointer_button")
  for i = 1, 6 do dev("pointer", P, { x = i * 10.5, y = 0.5 }) end
  dev("click", P, "pointer_button")
  check(el(player, "cp_x_1") and el(player, "layer_delete_1") and el(player, "layer_settings_1") and el(player, "curve_export"), "wide: everything")
  dev("click", P, "main_narrow_button")
  check(controller().ui.narrow == true and player.gui.screen.bezierio_window, "narrowed")
  check(el(player, "cp_label_6") and not el(player, "cp_x_1") and not el(player, "cp_delete_1"), "points as chips")
  check(el(player, "move_curve") and el(player, "control_points_clear") and el(player, "closed_loop") and not el(player, "curve_export"), "curve tools in two rows")
  check(el(player, "layer_select_2") and el(player, "layer_preview_2") and not el(player, "layer_delete_1") and el(player, "layer_grip_1"), "layer rows reduced")
  check(el(player, "layer_settings_1") and el(player, "add_layer_above") and el(player, "add_layer_below"), "settings buttons and add bars kept")
  dev("click", P, "layer_settings_1")
  check(player.gui.screen.bezierio_layer_window and el(player, "spacing_slider"), "layer settings open from the narrow window too")
  dev("click", P, "layer_ok")
  check(el(player, "preset_select") and not el(player, "preset_copy"), "presets: switching only")
  check(el(player, "build") and el(player, "blueprint_load") and not el(player, "totals_items").visible, "build buttons, items in a tooltip")
  dev("click", P, "cp_label_3")
  check(controller().ui.selected_point == 3 and el(player, "cp_label_3").toggled, "a chip selects its point")
  dev("click", P, "main_narrow_button")
  check(not controller().ui.narrow and el(player, "cp_x_1") and el(player, "layer_delete_1"), "wide again")
  dev("click", P, "control_points_clear")
end)

step("layer settings window: locks the main window, OK keeps, Cancel and Esc revert", function(player)
  local main = player.gui.screen.bezierio_window
  dev("click", P, "layer_settings_1")
  local frame = player.gui.screen.bezierio_layer_window
  check(frame and player.opened == frame and controller().ui.editing, "open, editing")
  local picker = el(player, "layer_type")
  check(picker.elem_tooltip and picker.elem_tooltip.type == "item-with-quality" and picker.elem_tooltip.name == layers()[1].placed_by
    and (picker.tooltip == "" or picker.tooltip == nil), "the picker shows the picked item's own tooltip")
  dev("click_raw", P, "main_narrow_button")
  check(not controller().ui.narrow and player.gui.screen.bezierio_layer_window, "the main window is locked")
  check(not el(player, "preset_select").enabled and not el(player, "layer_settings_1").enabled
    and not el(player, "build").enabled and not el(player, "main_narrow_button").enabled, "its controls greyed out")
  local offset = layers()[1].offset
  dev("set_value", P, "offset_slider", offset + 3)
  check(layers()[1].offset == offset + 3, "live edit")
  check(not el(player, "layer_settings_1").enabled and not el(player, "layer_preview_1").enabled, "rows rebuilt by the edit: greyed out too")
  dev("click", P, "layer_cancel")
  check(not player.gui.screen.bezierio_layer_window and layers()[1].offset == offset and not controller().ui.editing, "Cancel: back as it was")
  check(el(player, "preset_select").enabled and el(player, "layer_settings_1").enabled and el(player, "build").enabled
    and not el(player, "layer_delete_0").enabled, "usable again (layer 0's delete stays disabled)")
  dev("click_raw", P, "main_narrow_button")
  check(controller().ui.narrow, "unlocked")
  dev("click_raw", P, "main_narrow_button")
  main = player.gui.screen.bezierio_window
  check(player.opened == main, "the main window is the opened GUI again")
  dev("click", P, "layer_settings_1")
  dev("set_value", P, "offset_slider", offset + 2)
  player.opened = nil -- (Esc)
  check(not player.gui.screen.bezierio_layer_window and layers()[1].offset == offset and main.valid, "Esc: as Cancel, main window stays")
  dev("click", P, "layer_settings_1")
  dev("set_value", P, "offset_slider", offset + 1)
  dev("click", P, "layer_ok")
  check(layers()[1].offset == offset + 1 and not player.gui.screen.bezierio_layer_window, "OK keeps it")
  dev("click", P, "layer_settings_1")
  dev("set_value", P, "offset_slider", offset)
  dev("click", P, "layer_ok")
  local top = 0
  for k in pairs(layers()) do top = math.max(top, k) end
  dev("click", P, "add_layer_above")
  check(layers()[top + 1] and player.gui.screen.bezierio_layer_window, "a new layer opens its settings")
  local empty = el(player, "layer_type")
  check(empty.elem_value == nil and empty.elem_tooltip == nil, "nothing picked yet")
  dev("click", P, "layer_cancel")
  check(layers()[top + 1] == nil and not el(player, "layer_select_" .. (top + 1)), "Cancel removes the new layer")
end)

step("Esc on the layer window: the main window is opened again", function(player)
  local revision = controller().revision
  dev("click", P, "layer_settings_1")
  player.opened = nil -- (Esc)
  check(not player.gui.screen.bezierio_layer_window, "closed")
  check(controller().revision == revision, "nothing changed: no new plan")
end)

step("... (next tick); a chest opened over the layer window", function(player)
  check(player.opened == player.gui.screen.bezierio_window, "the main window is the opened GUI")
  dev("click", P, "layer_settings_1")
  storage.chest = player.surface.create_entity { name = "wooden-chest", position = { x = 2, y = 2 }, force = player.force }
  player.opened = storage.chest
  check(not player.gui.screen.bezierio_layer_window, "the layer window closed (as Cancel)")
end)

step("... the chest stays open", function(player)
  check(player.opened == storage.chest, "the chest is still the opened GUI")
  player.opened = nil
end)

step("E (the game's Confirm) on the layer window: as OK", function(player)
  dev("confirm_gui", P) -- (no layer window: nothing happens)
  check(not player.gui.screen.bezierio_layer_window and not controller().ui.editing, "nothing to confirm")
  dev("click", P, "layer_settings_1")
  storage.offset = layers()[1].offset
  dev("set_value", P, "offset_slider", storage.offset + 2)
  dev("confirm_gui", P)
  check(not player.gui.screen.bezierio_layer_window and not controller().ui.editing and layers()[1].offset == storage.offset + 2,
    "closed, the edit kept")
  -- (the game closes what was open when E was pressed after the mod's event: the
  -- main window is opened again only next tick, so that isn't what it closes)
  check(player.opened ~= player.gui.screen.bezierio_window and controller().ui.reopen_main, "the main window waits a tick")
end)

step("... (next tick) the main window is the opened GUI", function(player)
  check(player.opened == player.gui.screen.bezierio_window, "the main window is the opened GUI again")
  dev("click", P, "layer_settings_1")
  dev("set_value", P, "offset_slider", storage.offset)
  dev("click", P, "layer_ok")
end)

step("E with an item picker's popup open: the game's, it closes the popup", function(player)
  dev("click", P, "layer_settings_1")
  dev("click", P, "layer_type") -- (opens the game's item selection popup)
  check(controller().ui.picking, "the picker may be open")
  dev("confirm_gui", P)
  check(player.gui.screen.bezierio_layer_window and controller().ui.editing and not controller().ui.picking,
    "the layer window stays open")
  dev("click", P, "layer_type")
  dev("set_elem", P, "layer_type", { name = layers()[1].placed_by, quality = layers()[1].quality }) -- (picked: popup closed)
  check(not controller().ui.picking, "picking an item closes it")
  dev("confirm_gui", P)
  check(not player.gui.screen.bezierio_layer_window, "then E is OK again")
end)

step("... closed: the main window is the opened GUI again", function(player)
  check(player.opened == player.gui.screen.bezierio_window, "the main window is opened again")
  storage.chest.destroy()
end)

step("no switching presets while a layer's settings are open", function(player)
  -- (controller() is a copy: read it again after each action)
  local function offsets() local p = controller().presets return p[1].layers[1].offset, p[2].layers[1].offset end
  dev("click", P, "preset_copy")
  dev("select", P, "preset_select", 1)
  check(#controller().presets == 2 and controller().ui.preset_index == 1, "two presets, the first selected")
  local before1, before2 = offsets()
  dev("click", P, "layer_settings_1")
  dev("select_raw", P, "preset_select", 2)
  check(controller().ui.preset_index == 1, "the switch is ignored")
  dev("set_value", P, "offset_slider", before1 + 2)
  dev("click", P, "layer_ok")
  local after1, after2 = offsets()
  check(after1 == before1 + 2 and after2 == before2, "OK changed the first preset only: " .. after1 .. "/" .. after2)
  check(el(player, "preset_select").selected_index == 1, "the drop-down shows the first preset")
  dev("click", P, "layer_settings_1")
  dev("set_value", P, "offset_slider", before1)
  dev("click", P, "layer_ok")
  dev("select", P, "preset_select", 2)
  dev("click", P, "preset_delete")
  check(#controller().presets == 1, "the copy deleted again")
end, "idle")

step("follow the rails: the row above the layers", function(player)
  dev("click", P, "preset_new")
  local function preset() return controller().presets[controller().ui.preset_index] end
  check(preset().follow_rails == true and not el(player, "follow_rails"), "a new preset follows the rails, nothing to show without any")
  dev("click", P, "layer_select_0")
  dev("set_elem", P, "layer_type", { name = "rail", quality = "normal" })
  check(el(player, "follow_rails") and el(player, "follow_rails").state and el(player, "follow_smoothing_slider").slider_value == 2, "with a rail layer: the row, on, smoothing 2")
  check(not el(player, "smoothing_slider").enabled and not el(player, "smoothing_value").enabled, "the layer's own Smoothing greyed out")
  local revision = controller().revision
  dev("set_value", P, "follow_smoothing_slider", 5)
  check(preset().smoothing == 5 and el(player, "follow_smoothing_value").text == "5" and controller().revision > revision, "slider: planned again")
  dev("set_text", P, "follow_smoothing_value", "99")
  check(preset().smoothing == 6 and el(player, "follow_smoothing_slider").slider_value == 6, "number box, clamped")
  dev("set_checked", P, "follow_rails", false)
  check(preset().follow_rails == nil and not el(player, "follow_smoothing_slider").enabled, "off: its Smoothing greyed out")
  dev("click", P, "layer_select_0")
  check(el(player, "smoothing_slider").enabled, "... and the layer's own is back")
  dev("click", P, "layer_ok")
  dev("click", P, "main_narrow_button")
  check(not el(player, "follow_rails"), "narrow window: without the row")
  dev("click", P, "main_narrow_button")
  dev("click", P, "layer_select_0")
  dev("set_elem", P, "layer_type", { name = "stone-wall", quality = "normal" })
  check(not el(player, "follow_rails"), "no rail layer any more: no row")
  dev("click", P, "layer_ok")
  dev("click", P, "preset_delete")
end, "idle")

step("built-in presets, as players get them", function(player)
  dev("add_builtin_presets", P, true)
  local list = controller().presets
  local folder = controller().preset_nodes[controller().builtin_folder]
  check(folder.name == "Built-in" and folder.parent == 1 and #folder.children == 4 and controller().ui.preset_index == 1,
    "in a folder of their own, Default still selected")
  check(#list == 10 and list[2].name == "early-game wall" and list[3].name == "mid-game wall" and list[4].name == "railway",
    "after Default: " .. (list[2] and list[2].name or "?") .. ", " .. (list[3] and list[3].name or "?") .. ", " .. (list[4] and list[4].name or "?"))
  local mid = list[3].layers
  check(mid[-1].type == "turret" and mid[-1].name == "flamethrower-turret" and mid[-2].type == "pipe" and mid[0].name == "stone-wall",
    "mid-game wall: flamethrowers, a pipe line, walls")
  check(list[4].layers[1].type == "straight-rail" and list[4].layers[0].type == "electric-pole", "railway: rails and big poles")
  check(list[4].layers[1].smoothing == 2 and list[4].layers[-2].smoothing == 2, "railway: both tracks smoothed (2)")
  check(list[4].follow_rails and list[4].smoothing == 2 and not list[2].follow_rails, "railway: follows the rails")
  local showcase = controller().preset_nodes[folder.children[4]]
  local release = controller().preset_nodes[showcase.children[1]]
  check(showcase.name == "release showcase" and release.name == "v0.5.0" and #release.children == 6, "the release showcase, a folder in it")
  local four = list[6].layers
  check(list[5].name == "walled double track" and list[6].name == "four tracks" and list[5].follow_rails and list[6].follow_rails, "following the rails: two presets")
  check(list[5].layers[1].type == "straight-rail" and list[5].layers[2].name == "stone-wall" and list[5].layers[0].name == "big-electric-pole"
    and four[-3].type == "straight-rail" and four[3].type == "straight-rail" and four[2].type == "belt" and four[2].lines == 2, "... with all their layers")
  check(list[7].name == "signalled main line" and list[7].layers[1].signal_crossings and list[7].layers[-1].chain_signal_name, "signalling crossings: one")
  check(list[8].name == "connected main line" and list[8].layers[1].connect_track and list[8].layers[-1].connect_track, "connecting to track: one")
  check(list[9].name == "elevated main line" and list[9].layers[0].elevated and list[9].layers[1].connect_levels == "each"
    and list[10].name == "elevated main line, shared ramps" and list[10].layers[0].elevated and list[10].layers[1].connect_levels == "shared", "connecting to the other level: two")
  -- (a setting misspelt in the file would be left out without a word)
  local written = {}
  for _, preset in ipairs(builtin_presets) do written[#written + 1] = preset end
  for _, release in ipairs(builtin_presets.showcase) do
    for _, preset in ipairs(release.presets) do written[#written + 1] = preset end
  end
  for i, preset in ipairs(written) do
    for _, entry in ipairs(preset.layers) do
      local layer = list[i + 1].layers[entry.idx]
      for key, value in pairs(entry) do
        check(layer[key == "item" and "placed_by" or key] == value, preset.name .. ", layer " .. entry.idx .. ": " .. key .. " as written")
      end
    end
  end
  for i = 2, #list do check(list[i].description and #list[i].description > 20, "described: " .. list[i].name) end
  dev("select", P, "preset_select", 3)
  check(el(player, "preset_select").tooltip[2] == list[3].description, "in the drop-down's tooltip")
  -- (each planned without a map)
  dev("click", P, "preset_manager_button")
  dev("click", P, "preset_manager_label_1")
  dev("click", P, "preset_book_export")
end, "idle")

step("... in a blueprint book", function(player)
  local list, folder = controller().presets, controller().preset_nodes[controller().builtin_folder]
  local book = player.cursor_stack
  check(book and book.valid_for_read and book.is_blueprint_book, "all of them exported")
  player.clear_cursor()
  dev("click", P, "preset_manager_button")
  for _ = 2, #list do
    dev("select", P, "preset_select", 2)
    dev("click", P, "preset_delete")
  end
  check(#controller().presets == 1, "deleted again")
  dev("click", P, "preset_manager_button")
  dev("click", P, "preset_manager_label_" .. folder.id)
  dev("click", P, "preset_manager_delete")
  check(#controller().preset_nodes[1].children == 1, "and their folder")
  dev("click", P, "preset_manager_button")
end)

step("pin: other GUIs don't close the window", function(player)
  dev("click", P, "main_pin_button")
  check(controller().ui.pinned == true and player.opened == nil, "pinned: not the opened GUI")
  player.opened = defines.gui_type.production
  check(player.gui.screen.bezierio_window, "still open with another GUI open")
  player.opened = nil
  check(player.gui.screen.bezierio_window, "and after it closes")
  dev("click", P, "main_pin_button")
  check(not controller().ui.pinned and player.opened == player.gui.screen.bezierio_window, "unpinned: the opened GUI again")
end)

step("underlay option", function(player)
  dev("click", P, "layer_select_-1")
  dev("set_checked", P, "under", true)
  check(layers()[-1].under == true and el(player, "layer_label_-1").caption[1] == "label.layer-row"
    and el(player, "layer_label_-1").tooltip[2][1] == "checkbox.under", "tiles under: said in the tooltip, not the caption")
  dev("set_checked", P, "under", false)
  check(layers()[-1].under == false and el(player, "layer_label_-1").caption[1] == "label.layer-row", "back beside")
  dev("click", P, "layer_select_0")
end)

step("presets", function(player)
  local function presets() return controller().presets end
  check(#presets() == 1 and el(player, "preset_delete").enabled == false, "one preset, can't be deleted")

  dev("click", P, "preset_copy")
  check(#presets() == 2 and controller().ui.preset_index == 2 and presets()[2].name == "Default 2", "copied and selected")
  dev("click", P, "preset_rename")
  dev("set_text", P, "preset_name", "Light")
  check(presets()[2].name == "Light" and el(player, "preset_select").get_item(2) == "Light", "renamed")
  check(not el(player, "preset_description") and el(player, "preset_select").tooltip[1] == "tooltip.preset-select", "no description yet")
  dev("click", P, "preset_manager_button")
  dev("click", P, "preset_rename")
  local box = el(player, "preset_description")
  dev("type_text", P, box, " For the night")
  dev("type_text", P, box, ("Long "):rep(200))
  check(box.valid and #presets()[2].description == 500, "a description, kept as it's typed, cut at 500")
  el(player, "preset_name").text = "Lights"
  dev("click", P, "preset_rename")
  local id = presets()[2].id
  check(presets()[2].name == "Lights" and not el(player, "preset_description"), "the pencil again: the name typed is kept too")
  check(el(player, "preset_select").tooltip[2] == presets()[2].description and el(player, "preset_manager_label_" .. id).tooltip == presets()[2].description,
    "in the tooltips of the drop-down and the manager's row")
  dev("click", P, "preset_manager_visible_" .. id)
  check(el(player, "preset_manager_label_" .. id).tooltip[4][1] == "tooltip.preset-manager-hidden", "hidden: above what says so")
  dev("click", P, "preset_manager_visible_" .. id)
  dev("click", P, "preset_manager_button")
  dev("click", P, "preset_rename")
  dev("type_text", P, "preset_description", "")
  dev("set_text", P, "preset_name", "Light")
  check(presets()[2].description == "" and el(player, "preset_select").tooltip[1] == "tooltip.preset-select", "cleared")
  dev("click", P, "layer_delete_2")
  dev("click", P, "layer_delete_1")
  check(layers()[1] == nil and presets()[1].layers[2].type == "electric-turret", "edits only change the selected preset")

  dev("select", P, "preset_select", 1)
  check(controller().ui.preset_index == 1 and el(player, "layer_select_2"), "switched back, its layers shown")
  dev("input", P, "bezierio-previous-preset")
  check(controller().ui.preset_index == 2 and el(player, "preset_select").selected_index == 2, "previous preset key wraps to the last")
  dev("input", P, "bezierio-next-preset")
  check(controller().ui.preset_index == 1 and el(player, "preset_select").selected_index == 1, "next preset key wraps to the first")

  -- export, then import the string as a new preset
  dev("click", P, "preset_export")
  local text = el(player, "preset_string").text
  check(#text > 20 and player.gui.screen.bezierio_string_window and el(player, "preset_export").toggled, "export string shown in its own window")
  dev("click", P, "preset_import")
  check(not el(player, "preset_string") and el(player, "preset_import_text"), "import box replaces export box")
  el(player, "preset_import_text").text = "not a preset"
  dev("click", P, "preset_import_confirm")
  check(#presets() == 2, "bad string refused")
  el(player, "preset_import_text").text = text
  dev("click", P, "preset_import_confirm")
  check(#presets() == 3 and controller().ui.preset_index == 3 and presets()[3].name == "Default 2", "imported and selected")
  check(not player.gui.screen.bezierio_string_window and not el(player, "preset_import").toggled, "window closed after the import")
  local a, b = presets()[1].layers, presets()[3].layers
  check(b[2].type == "electric-turret" and b[2].spacing == a[2].spacing and b[-1].radius == a[-1].radius
    and b[1].red_wire == true and b[1].green_wire == true, "import matches the export")

  -- out-of-range values in a string are clamped and rounded as the sliders would
  local data = helpers.json_to_table(helpers.decode_string(text) --[[@as string]]) --[[@as table]]
  for _, entry in ipairs(data.layers) do
    if entry.idx == -1 then entry.offset, entry.radius = 1e5, 2.5 end
  end
  dev("click", P, "preset_import")
  el(player, "preset_import_text").text = helpers.encode_string(helpers.table_to_json(data))
  dev("click", P, "preset_import_confirm")
  local odd = presets()[4].layers[-1]
  check(#presets() == 4 and odd.offset == 10 and odd.radius == 3, "import clamps and rounds: offset "
    .. tostring(odd.offset) .. ", radius " .. tostring(odd.radius))
  dev("click", P, "preset_delete")

  -- plain JSON export and import (a name with spaces keeps them)
  dev("select", P, "preset_select", 1)
  dev("click", P, "preset_export")
  dev("set_checked", P, "string_raw", true)
  local json = el(player, "preset_string").text
  check(json:sub(1, 1) == "{" and helpers.json_to_table(json).name == "Default", "preset as plain JSON")
  dev("set_checked", P, "string_raw", false)
  data = helpers.json_to_table(json) --[[@as table]]
  data.name = "Plain json"
  dev("click", P, "preset_import")
  el(player, "preset_import_text").text = helpers.table_to_json(data)
  dev("click", P, "preset_import_confirm")
  check(#presets() == 4 and presets()[4].name == "Plain json" and presets()[4].layers[2].spacing == presets()[1].layers[2].spacing,
    "plain JSON imported")
  dev("click", P, "preset_delete")

  dev("click", P, "preset_delete")
  dev("click", P, "preset_delete")
  check(#presets() == 1 and presets()[1].name == "Default" and controller().ui.preset_index == 1, "deleted back to one")
  check(el(player, "preset_select").selected_index == 1, "bar shows it")
  dev("click", P, "preset_new")
  check(#presets() == 2 and controller().ui.preset_index == 2 and presets()[2].name == "Preset", "new preset added and selected")
  check(presets()[2].layers[0].type == "empty" and not presets()[2].layers[1] and not el(player, "layer_select_1"), "with just an empty layer 0")
  dev("click", P, "preset_delete")
  check(#presets() == 1, "deleted again")
end, "idle")

step("settings window", function(player)
  dev("click", P, "settings_button")
  check(player.gui.screen.bezierio_settings_window and el(player, "view_settings"), "settings window open")
  dev("select", P, "view_curve_color", 4)
  check(controller().view.curve_color == "red", "curve colour set: " .. controller().view.curve_color)
  dev("set_value", P, "view_preview_opacity", 50)
  check(controller().view.preview_opacity == 50 and el(player, "view_preview_opacity_value").caption == "50", "opacity set")
  dev("set_text", P, "setting_highlight_seconds", "99999")
  check(controller().settings.highlight_seconds == 3600 and el(player, "setting_highlight_seconds").text == "3600", "mark time clamped to an hour")
  dev("set_checked", P, "setting_blueprint_source", false)
  check(controller().settings.blueprint_source == false, "blueprint source off")
  check(el(player, "setting_draw_on_map").state, "drawing on the map: on by default")
  dev("set_checked", P, "setting_draw_on_map", false)
  check(controller().settings.draw_on_map == false, "drawing on the map off")
  check(el(player, "setting_preview_on_map").state, "previews on the map: on by default")
  dev("set_checked", P, "setting_preview_on_map", false)
  check(controller().settings.preview_on_map == false, "previews on the map off")
  dev("set_elem", P, "setting_cover_2", "landfill")
  check(controller().settings.cover_tiles[1] == "landfill" and el(player, "setting_cover_1").elem_value == "landfill"
    and el(player, "setting_cover_2").elem_value == nil, "cover tiles: listed, closed up")
  dev("set_elem", P, "setting_cover_3", "iron-plate")
  check(#controller().settings.cover_tiles == 1 and el(player, "setting_cover_3").elem_value == nil, "not a tile: dropped")
  dev("set_elem", P, "setting_cover_3", "concrete")
  check(controller().settings.cover_tiles[2] == "concrete" and el(player, "setting_cover_2").elem_value == "concrete", "a floor tile: kept, closed up")
  dev("click", P, "view_reset")
  check(controller().view.curve_color == "blue" and el(player, "view_preview_opacity").slider_value == 30, "reset")
  check(controller().settings == nil and el(player, "setting_highlight_seconds").text == "60" and el(player, "setting_blueprint_source").state
    and el(player, "setting_draw_on_map").state, "other settings reset too")
  dev("click", P, "settings_button")
  check(not player.gui.screen.bezierio_settings_window and not el(player, "settings_button").toggled, "settings window closed")
end)

--- The preset manager's marked row acted on: mark one by name (nil: as it is), click a button.
local function manage(name, button)
  if name then
    for id, node in pairs(controller().preset_nodes) do
      if node.name == name then dev("click", P, "preset_manager_label_" .. id) end
    end
  end
  if button then dev("click", P, "preset_manager_" .. button) end
end
local function preset_id(name)
  for id, node in pairs(controller().preset_nodes) do
    if node.name == name and id ~= 1 then return id end
  end
end
--- The presets' tree in one line: Name, Folder[...], hidden ones with a star.
local function preset_tree(id)
  local out = {}
  for i, child in ipairs(controller().preset_nodes[id or 1].children) do
    local node = controller().preset_nodes[child]
    out[i] = node.name .. (node.hidden and "*" or "") .. (node.children and "[" .. preset_tree(child) .. "]" or "")
  end
  return table.concat(out, ",")
end

step("preset manager: select, reorder, hide, rename, copy, delete", function(player)
  dev("add_builtin_presets", P)
  local function dropdown()
    local d, out = el(player, "preset_select"), {}
    for i = 1, #d.items do out[i] = d.get_item(i) end
    return table.concat(out, ",")
  end
  local function selected() return controller().presets[controller().ui.preset_index].name end
  local function eye(name) return "preset_manager_visible_" .. preset_id(name) end
  check(preset_tree() == "Default,early-game wall,mid-game wall,railway", "four presets: " .. preset_tree())
  dev("click", P, "preset_manager_button")
  check(player.gui.screen.bezierio_preset_window and el(player, "preset_manager_button").toggled
    and el(player, "preset_manager_label_" .. preset_id("railway")) and #el(player, "preset_manager_table").children == 5 * 4, "manager open, a row per preset and the top one")
  dev("click", P, "preset_manager_label_1")
  check(not el(player, "preset_manager_grip_1") and not el(player, "preset_manager_delete").enabled and not el(player, "preset_manager_copy").enabled
    and el(player, "preset_manager_export").enabled and not el(player, "preset_manager_visible_1"), "the top row stays as it is")

  manage("early-game wall")
  check(selected() == "early-game wall" and el(player, "preset_select").selected_index == 2
    and el(player, "preset_manager_label_" .. preset_id("early-game wall")).toggled, "a row clicked: marked and selected")
  dev("drag", P, "preset_manager_grip_" .. preset_id("early-game wall"), "preset_manager_label_" .. preset_id("mid-game wall"))
  check(preset_tree() == "Default,mid-game wall,early-game wall,railway" and controller().ui.preset_index == 3, "moved down, still selected")
  check(dropdown() == "Default,mid-game wall,early-game wall,railway" and el(player, "preset_select").selected_index == 3, "the drop-down follows")
  dev("drag", P, "preset_manager_grip_" .. preset_id("early-game wall"), eye("mid-game wall"))
  check(preset_tree() == "Default,early-game wall,mid-game wall,railway" and controller().ui.preset_index == 2, "and back up")

  dev("click", P, eye("mid-game wall"))
  check(preset_tree() == "Default,early-game wall,mid-game wall*,railway" and dropdown() == "Default,early-game wall,railway", "hidden from the drop-down")
  manage("mid-game wall")
  check(selected() == "early-game wall" and el(player, eye("mid-game wall")).toggled == false, "a hidden one is marked, not selected")
  dev("select", P, "preset_select", 3)
  check(controller().ui.preset_index == 4 and el(player, "preset_manager_label_" .. preset_id("railway")).toggled, "the drop-down's third entry is the fourth preset, marked")
  dev("click", P, eye("railway"))
  check(selected() == "railway" and dropdown() == "Default,early-game wall,railway" and el(player, "preset_select").selected_index == 3,
    "the selected one hidden: still selected (its drawing uses it), and listed")
  dev("select", P, "preset_select", 2)
  check(selected() == "early-game wall" and dropdown() == "Default,early-game wall", "another selected: not listed any more")
  dev("click", P, eye("Default"))
  check(not el(player, eye("early-game wall")).enabled, "the last shown one can't be hidden")
  dev("click", P, eye("Default"))
  check(preset_tree() == "Default,early-game wall,mid-game wall*,railway*", "shown again")

  manage("Default", "rename")
  dev("set_text", P, "preset_manager_name_" .. preset_id("Default"), "Start")
  check(preset_tree():sub(1, 6) == "Start," and dropdown():sub(1, 6) == "Start," and el(player, "preset_manager_label_" .. preset_id("Start")), "renamed in the manager")
  manage(nil, "copy")
  check(preset_tree() == "Start,Start 2,early-game wall,mid-game wall*,railway*" and selected() == "Start"
    and el(player, "preset_manager_label_" .. preset_id("Start 2")).toggled, "a copy right after, marked; the selection stays")
  manage(nil, "delete")
  check(preset_tree() == "Start,early-game wall,mid-game wall*,railway*" and selected() == "Start", "deleted")
  manage("early-game wall", "delete")
  check(preset_tree() == "Start,mid-game wall*,railway*" and selected() == "Start", "the selected one deleted: the one before it")
  dev("click", P, "preset_manager_label_1")
  manage(nil, "new")
  check(preset_tree() == "Start,mid-game wall*,railway*,Preset" and selected() == "Preset", "a new one, selected")
  manage(nil, "delete")

  -- locked while a layer's settings are open
  manage("Start")
  dev("click", P, "layer_settings_1")
  check(not el(player, "preset_manager_copy").enabled and not el(player, eye("mid-game wall")).enabled
    and not el(player, "preset_manager_new").enabled, "manager greyed out")
  local tree = preset_tree()
  dev("drag", P, "preset_manager_grip_" .. preset_id("Start"), "preset_manager_label_" .. preset_id("railway"))
  dev("drag", P, "layer_grip_1", "layer_label_0")
  check(preset_tree() == tree and not controller().ui.row_drag and controller().ui.editing.idx == 1, "rows can't be dragged then")
  dev("set_value", P, "offset_slider", 2) -- (a live edit rebuilds the main window's rows)
  dev("click_raw", P, "preset_manager_button")
  dev("click_raw", P, "preset_manager_button")
  check(not el(player, "preset_manager_new").enabled and not el(player, "preset_manager_copy").enabled, "still greyed out after a rebuild")
  dev("click_raw", P, eye("mid-game wall"))
  check(preset_tree() == "Start,mid-game wall*,railway*", "and its buttons do nothing")
  dev("click", P, "layer_cancel")
  check(el(player, "preset_manager_copy").enabled and el(player, eye("mid-game wall")).enabled, "usable again")
  dev("click", P, "preset_manager_close")
  check(not player.gui.screen.bezierio_preset_window and not el(player, "preset_manager_button").toggled, "closed")
  dev("click", P, "preset_manager_button")
  manage("mid-game wall", "delete")
  manage("railway", "delete")
  check(preset_tree() == "Start" and not el(player, "preset_manager_delete").enabled, "back to one preset")
  manage("Start", "rename")
  dev("set_text", P, "preset_manager_name_" .. preset_id("Start"), "Default")
  dev("click", P, "preset_manager_button")
end)

step("preset manager: folders", function(player)
  dev("add_builtin_presets", P)
  dev("click", P, "preset_manager_button")
  local function eye(name) return "preset_manager_visible_" .. preset_id(name) end
  dev("click", P, "preset_manager_label_1")
  manage(nil, "new_folder")
  local walls = preset_id("Folder")
  check(el(player, "preset_manager_name_" .. walls), "a new folder, to be named")
  dev("set_text", P, "preset_manager_name_" .. walls, "Walls")
  local function drag(name, to) dev("drag", P, "preset_manager_grip_" .. preset_id(name), "preset_manager_" .. to) end
  drag("railway", "label_" .. walls)
  check(preset_tree() == "Default,early-game wall,mid-game wall,Walls[railway]", "dropped on its name: into the folder")
  drag("Walls", "grip_" .. preset_id("mid-game wall"))
  drag("mid-game wall", "grip_" .. walls)
  check(preset_tree() == "Default,early-game wall,mid-game wall,Walls[railway]", "on its grip: beside it: " .. preset_tree())
  drag("Walls", "label_" .. preset_id("railway"))
  check(preset_tree() == "Default,early-game wall,mid-game wall,Walls[railway]", "not into itself")
  drag("mid-game wall", "label_" .. walls)
  check(preset_tree() == "Default,early-game wall,Walls[railway,mid-game wall]", "two in it: " .. preset_tree())
  manage("Walls", "new")
  check(controller().preset_nodes[walls].children[3] == preset_id("Preset") and controller().ui.preset_index == 5, "a new one goes in the marked folder")
  manage("Default")
  dev("click", P, eye("Walls"))
  check(#el(player, "preset_select").items == 2 and not el(player, eye("Walls")).toggled and el(player, eye("railway")).toggled, "a folder's eye hides all in it")
  manage("railway")
  check(controller().presets[controller().ui.preset_index].name == "Default", "not to be selected then")
  dev("click", P, eye("Walls"))
  check(#el(player, "preset_select").items == 5, "listed again")
  dev("click", P, "preset_manager_arrow_" .. walls)
  check(not el(player, "preset_manager_label_" .. preset_id("railway")) and el(player, "preset_manager_label_" .. walls).toggled, "folded: the folder is marked")

  -- as a string, and back
  manage("Walls", "export")
  local text = el(player, "presets_string").text
  local data = helpers.json_to_table(helpers.decode_string(text) --[[@as string]])
  check(data and data.format == "bezierio-presets" and data.nodes[1].name == "Walls" and #data.nodes[1].children == 3
    and el(player, "preset_manager_export").toggled, "the folder as a string")
  dev("click", P, "preset_manager_label_1")
  check(not player.gui.screen.bezierio_string_window and not el(player, "preset_manager_export").toggled, "another row: closed")
  local before = #controller().presets
  manage(nil, "import")
  el(player, "preset_import_text").text = text
  dev("click", P, "preset_import_confirm")
  local copy = controller().preset_nodes[preset_id("Walls 2")]
  check(#controller().presets == before + 3 and copy and copy.parent == 1 and #copy.children == 3
    and not player.gui.screen.bezierio_string_window, "and back, a folder: " .. preset_tree())

  -- in a book: the folder is a book in it (the empty preset left out)
  dev("click", P, eye("Walls 2"))
  dev("click", P, "preset_manager_label_1")
  dev("click", P, "preset_book_export")
end, "idle")

step("... in a blueprint book, and back", function(player)
  local book = player.cursor_stack
  check(book and book.valid_for_read and book.is_blueprint_book and book.label == "Bézierio presets", "a book in the cursor")
  local inv = book.get_inventory(defines.inventory.item_main) --[[@as LuaInventory]]
  local inner
  for i = 1, #inv do if inv[i].valid_for_read and inv[i].is_blueprint_book then inner = inv[i] end end
  local count = inner and inner.get_inventory(defines.inventory.item_main).get_item_count("blueprint")
  check(inner and inner.label == "Walls" and count == 2 and inv.get_item_count("blueprint") == 2 and inv.get_item_count("blueprint-book") == 1,
    "a book in it for the shown folder")
  local before = #controller().presets
  dev("click", P, "preset_book_import")
  local copy = controller().preset_nodes[preset_id("Walls 3")]
  check(#controller().presets == before + 4 and copy and #copy.children == 2, "and back: " .. preset_tree())
  player.clear_cursor()

  -- a folder is deleted at the second click
  manage("Walls 3", "delete")
  check(controller().preset_nodes[preset_id("Walls 3")] and el(player, "preset_manager_delete_confirm").visible, "asked first")
  manage("Default")
  check(not el(player, "preset_manager_delete_confirm").visible, "taken back")
  for _, name in ipairs({ "Walls", "Walls 2", "Walls 3" }) do
    manage(name, "delete")
    manage(nil, "delete")
    check(not preset_id(name), name .. " deleted")
  end
  while #controller().presets > 1 do manage(controller().presets[2].name, "delete") end
  check(preset_tree() == "Default" and controller().ui.preset_index == 1, "one left: " .. preset_tree())
  dev("click", P, "preset_manager_button")
end)

step("presets to a blueprint book and back", function(player)
  dev("add_builtin_presets", P)
  dev("click", P, "preset_new") -- builds nothing: left out of the book
  -- tiles only: a constant combinator carries it
  dev("click", P, "preset_import")
  el(player, "preset_import_text").text = '{"format":"bezierio-preset","version":1,"name":"Path","layers":[{"idx":0,"offset":0,"item":"stone-brick","quality":"normal"}]}'
  dev("click", P, "preset_import_confirm")
  local list = controller().presets
  local n = #list
  check(n == 6 and list[5].layers[1] == nil and list[6].name == "Path" and list[6].layers[0].type == "tile",
    "four presets with entities, an empty one and a tiles-only one")
  dev("click", P, "preset_manager_button")
  dev("click", P, "preset_manager_visible_" .. list[2].id) -- hidden: left out of the book
  dev("click", P, "preset_manager_label_1")
  dev("click", P, "preset_book_export")
  check(not (player.cursor_stack.valid_for_read and player.cursor_stack.is_blueprint_book) and controller().work.book, "made over the next ticks")
end, "idle")

step("... the book in the cursor, and back", function(player)
  local list = controller().presets
  local n = #list
  local book = player.cursor_stack
  check(book and book.valid_for_read and book.is_blueprint_book and book.label == "Bézierio presets", "a book in the cursor")
  local inv = book.get_inventory(defines.inventory.item_main) --[[@as LuaInventory]]
  local bps = {}
  for i = 1, #inv do if inv[i].valid_for_read then bps[#bps + 1] = inv[i] end end
  check(#bps == 4 and bps[1].label == list[1].name and bps[2].label == "mid-game wall" and bps[3].label == "railway"
    and bps[4].label == "Path", "a blueprint for each shown preset that builds, in order: " .. #bps)
  local tag = bps[2].get_blueprint_entity_tag(1, "bezierio")
  local data = tag and helpers.json_to_table(helpers.decode_string(tag.preset) --[[@as string]])
  check(data and data.name == "mid-game wall" and tag.curve == nil, "the first entity carries the preset (no curve)")
  local function names(bp)
    local count = {}
    for _, e in pairs(bp.get_blueprint_entities() or {}) do count[e.name] = (count[e.name] or 0) + 1 end
    return count
  end
  local mid = names(bps[2])
  check(mid["flamethrower-turret"] == 1 and (mid["stone-wall"] or 0) > 0 and (mid["pipe"] or 0) > 0, "mid-game slice: one flamethrower, walls, pipe")
  local railway = names(bps[3])
  check((railway["straight-rail"] or 0) >= 1 and railway["big-electric-pole"] == 1 and not railway["rail-ramp"], "railway slice: track and one big pole")
  local path = names(bps[4])
  local path_tag = bps[4].get_blueprint_entity_tag(1, "bezierio")
  check(path["constant-combinator"] == 1 and table_size(path) == 1 and #(bps[4].get_blueprint_tiles() or {}) > 0
    and path_tag and helpers.json_to_table(helpers.decode_string(path_tag.preset) --[[@as string]]).name == "Path",
    "tiles-only slice: its tiles, and a constant combinator carrying the preset")
  check(bps[1].blueprint_absolute_snapping == false and bps[1].blueprint_description:find("Bézierio", 1, true), "no snapping, a note")

  -- the whole book back: every preset added (shown), the last one selected
  dev("click", P, "preset_book_import")
  check(#controller().presets == n + 4 and controller().ui.preset_index == n + 4
    and controller().presets[n + 2].name == "mid-game wall 2" and not controller().presets[n + 2].hidden
    and controller().presets[n + 4].name == "Path 2" and controller().presets[n + 4].layers[0].type == "tile", "book imported: " .. #controller().presets)
  local a, b = controller().presets[3].layers, controller().presets[n + 2].layers
  check(b[-1].name == a[-1].name and b[-1].spacing == a[-1].spacing and b[0].name == a[0].name, "the same layers")
  -- a single blueprint from it
  local scratch = game.create_inventory(1)
  scratch[1].set_stack(bps[3])
  player.cursor_stack.set_stack(scratch[1])
  scratch.destroy()
  dev("click", P, "preset_book_import")
  check(#controller().presets == n + 5 and controller().presets[n + 5].name == "railway 3", "one blueprint imported: "
    .. tostring(controller().presets[n + 5] and controller().presets[n + 5].name))
  -- Load from generated blueprint takes its preset too (the curve stays)
  local curve_before = helpers.table_to_json(controller().curve)
  dev("click", P, "blueprint_load")
  check(#controller().presets == n + 6 and controller().presets[n + 6].name == "railway 4"
    and helpers.table_to_json(controller().curve) == curve_before, "Load from generated blueprint: the preset added, the curve kept")
  -- nothing held, or not a blueprint
  player.clear_cursor()
  dev("click", P, "preset_book_import")
  player.cursor_stack.set_stack { name = "iron-plate", count = 1 }
  dev("click", P, "preset_book_import")
  check(#controller().presets == n + 6, "nothing to import without a blueprint")
  player.clear_cursor()
  while #controller().presets > 1 do manage(controller().presets[2].name, "delete") end
  dev("click", P, "preset_manager_button")
  check(controller().ui.preset_index == 1 and not controller().presets[1].hidden, "one preset left, selected")
end)

step("a preset as a blueprint", function(player)
  dev("click", P, "preset_export")
  dev("click", P, "preset_export_blueprint")
  check(controller().work.book and controller().work.book.single, "made over the next ticks")
end, "idle")

step("... in the cursor, and back with the import button", function(player)
  local bp = player.cursor_stack
  local name = controller().presets[1].name
  check(bp and bp.valid_for_read and bp.is_blueprint and bp.label == name, "a blueprint of the preset in the cursor")
  local tag = bp.get_blueprint_entity_tag(1, "bezierio")
  local data = tag and helpers.json_to_table(helpers.decode_string(tag.preset) --[[@as string]])
  check(data and data.name == name and bp.blueprint_description:find("Bézierio", 1, true), "carrying the preset, with the note")
  dev("click", P, "preset_import")
  check(#controller().presets == 2 and controller().ui.preset_index == 2 and controller().presets[2].name == name .. " 2"
    and not player.gui.screen.bezierio_string_window and not el(player, "preset_import").toggled, "imported straight away")
  -- holding something else: the import window, as before
  player.cursor_stack.set_stack { name = "iron-plate", count = 1 }
  dev("click", P, "preset_import")
  local frame = player.gui.screen.bezierio_string_window
  check(frame and frame.tags.mode == "import" and #controller().presets == 2, "an iron plate: the import window")
  dev("click", P, "preset_import")
  player.clear_cursor()
  dev("click", P, "preset_delete")
  check(#controller().presets == 1 and controller().ui.preset_index == 1, "one preset left")
end)

step("close and reopen keeps state", function(player)
  dev("click", P, "draw_curve")
  if player.gui.screen.bezierio_layer_window then dev("click", P, "layer_ok") end
  player.opened = nil
  check(not player.gui.screen.bezierio_window, "window closed via on_gui_closed")
  flow.open_window(player)
  check(el(player, "draw_curve").toggled, "draw toggle restored")
  check(el(player, "layer_type").elem_value.name == "stone-wall", "layer type restored")
  check(el(player, "layer_select_2") and el(player, "layer_select_-1"), "layer rows restored")
end)

flow.run("layers")
