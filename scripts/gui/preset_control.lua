--- The preset bar above the layer list (group = "preset"): switch, rename, copy,
--- delete, export and import layer stacks, and the preset manager window's
--- actions (gui/preset_manager.lua builds it): select, reorder, hide, rename,
--- copy and delete any preset, every shown preset to a blueprint book and presets
--- back from one. The drop-down lists the shown presets (and the selected one). A
--- preset another drawing uses can't be deleted. The export window
--- also makes a blueprint of the preset, like the book's; the import button imports
--- straight away while the player holds such a blueprint (or book).
local drawings = require("scripts.drawings")
local presets = require("scripts.presets")
local preset_book = require("scripts.preset_book")
local preset_manager = require("scripts.gui.preset_manager")
local state = require("scripts.state")
local window = require("scripts.gui.window")
local layer_view = require("scripts.gui.layer_view")
local string_window = require("scripts.gui.string_window")

local lib = {}

--- @param name string
--- @param sprite string
--- @param tooltip string
--- @param action string
--- @param extra table|nil
local function tool_button(parent, name, sprite, tooltip, action, extra)
    local params = {
        type = "sprite-button",
        name = name,
        sprite = sprite,
        tooltip = { "tooltip." .. tooltip },
        tags = { group = "preset", action = action },
        style = "tool_button",
    }
    for k, v in pairs(extra or {}) do params[k] = v end
    return parent.add(params)
end

--- @param frame LuaGuiElement
--- @param player LuaPlayer
local function fill_bar(frame, player)
    frame.clear()
    local controller = state.get(player.index)
    local ui = controller.ui
    local mode = ui.preset_mode

    local bar = frame.add { type = "flow", name = "preset_bar", direction = "horizontal" }
    bar.style.vertical_align = "center"
    bar.style.horizontal_spacing = 8
    if mode == "rename" then
        local field = bar.add {
            type = "textfield",
            name = "preset_name",
            text = controller.presets[ui.preset_index].name,
            tags = { group = "preset", action = "rename" },
            tooltip = { "tooltip.preset-name" },
        }
        field.style.horizontally_stretchable = true
        field.style.horizontally_squashable = true
        field.style.minimal_width = 0
        field.focus()
        field.select_all()
    else
        local names, selected = {}, 0
        for k, i in ipairs(presets.listed(controller)) do
            names[k] = controller.presets[i].name
            if i == ui.preset_index then selected = k end
        end
        local select = bar.add {
            type = "drop-down",
            name = "preset_select",
            items = names,
            selected_index = selected,
            tags = { group = "preset", action = "switch" },
            tooltip = { "tooltip.preset-select" },
        }
        -- A drop-down is as wide as its text: squashable, so a long preset name
        -- is cut off rather than pushing the buttons out of the window.
        select.style.horizontally_stretchable = true
        select.style.horizontally_squashable = true
        select.style.minimal_width = 0
    end
    -- (narrow window: switching only)
    if ui.narrow then return end
    tool_button(bar, "preset_new", "utility/add", "preset-new", "new")
    tool_button(bar, "preset_rename", "utility/rename_icon", "preset-rename", "toggle_rename",
        { auto_toggle = true, toggled = mode == "rename" })
    tool_button(bar, "preset_copy", "utility/copy", "preset-copy", "copy")
    local kept = drawings.keeps_preset(controller, ui.preset_index)
    tool_button(bar, "preset_delete", "utility/trash", "preset-delete" .. (kept and "-" .. kept or ""), "delete", { enabled = kept == nil })
    -- (export / import: the import / export window; pressed while it shows them)
    local open = string_window.get(player)
    local open_mode = open and open.tags.kind == "preset" and open.tags.mode
    tool_button(bar, "preset_export", "utility/export", "preset-export", "toggle_export",
        { auto_toggle = true, toggled = open_mode == "export" })
    tool_button(bar, "preset_import", "utility/import", "preset-import", "toggle_import",
        { auto_toggle = true, toggled = open_mode == "import" })
    tool_button(bar, "preset_manager_button", "utility/list_view", "preset-manager", "toggle_manager",
        { auto_toggle = true, toggled = preset_manager.get(player) ~= nil })
end

--- The preset bar, greyed out while a layer's settings are open.
--- @param frame LuaGuiElement
--- @param player LuaPlayer
local function fill(frame, player)
    fill_bar(frame, player)
    local ui = state.ui(player.index)
    if ui.editing then window.lock_main(player, ui) end
end

--- @param parent LuaGuiElement
--- @param player LuaPlayer
function lib.add(parent, player)
    local frame = parent.add { type = "flow", name = "preset_frame", direction = "vertical" }
    fill(frame, player)
end

--- The preset bar and the preset manager.
--- @param player LuaPlayer
function lib.refresh(player)
    local frame = window.find(player, "preset_frame")
    if frame then fill(frame, player) end
    preset_manager.refresh(player)
end

--- Another preset is selected (or the list changed): plan again, show its layers.
--- @param player LuaPlayer
local function preset_changed(player)
    layer_view.accept(player)
    -- (a preset's export string would be out of date)
    local open = string_window.get(player)
    if open and open.tags.kind == "preset" then string_window.close_window(player) end
    local ui = state.ui(player.index)
    ui.selected_layer = 0
    ui.preset_mode = nil
    state.changed(player.index)
    lib.refresh(player)
    layer_view.refresh(player)
end

--- @param e EventData.on_gui_selection_state_changed
lib["switch"] = function(e)
    local player = game.get_player(e.player_index)
    local controller = state.get(e.player_index)
    local index = presets.listed(controller)[e.element.selected_index]
    if player and index and presets.select(controller, index) then
        preset_changed(player)
    end
end

--- @param player LuaPlayer
--- @param mode "rename"
local function toggle_mode(player, mode)
    local ui = state.ui(player.index)
    ui.preset_mode = ui.preset_mode ~= mode and mode or nil
    lib.refresh(player)
end

--- @param e EventData.on_gui_click
lib["toggle_rename"] = function(e)
    local player = game.get_player(e.player_index)
    if player then toggle_mode(player, "rename") end
end

--- @param e EventData.on_gui_click
lib["toggle_export"] = function(e)
    local player = game.get_player(e.player_index)
    if player then string_window.toggle(player, "preset", "export") end
end

local report_import

--- Holding a blueprint (or book) that carries presets: import them straight away.
--- Otherwise (nothing held, or no preset in it) the import window, to paste a string.
--- @param e EventData.on_gui_click
lib["toggle_import"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local result = preset_book.import(player)
    if result.imported == 0 and (result.error == "preset-book-none" or result.error == "preset-book-no-data") then
        string_window.toggle(player, "preset", "import")
    else
        report_import(player, result)
    end
end

--- Export window: the selected preset as a blueprint in the cursor, like the
--- book's (made over the next ticks: jobs.lua, work.book).
--- @param e EventData.on_gui_click
lib["export_blueprint"] = function(e)
    local controller = state.get(e.player_index)
    -- (a book export still being made shares work.book: let it finish)
    if controller.work.book and not controller.work.book.single then return end
    preset_book.start(controller, preset_book.new_job(controller, true))
end

--- @param e EventData.on_gui_confirmed
lib["rename"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    presets.rename(state.get(e.player_index), e.element.text)
    state.ui(e.player_index).preset_mode = nil
    lib.refresh(player)
end

--- @param e EventData.on_gui_click
lib["copy"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    if presets.duplicate(state.get(e.player_index)) then
        preset_changed(player)
    else
        player.print({ "bezierio-message.preset-too-many" })
    end
end

--- @param e EventData.on_gui_click
lib["delete"] = function(e)
    local player, controller = game.get_player(e.player_index), state.get(e.player_index)
    if not player or drawings.keeps_preset(controller, controller.ui.preset_index) then return end
    if presets.delete(controller) then preset_changed(player) end
end

--- Add a preset from an export string and select it.
--- @param player LuaPlayer
--- @param text string
--- @return boolean ok  # (otherwise the player was told why)
function lib.load(player, text)
    local ok, result = presets.import(state.get(player.index), text)
    if not ok then
        player.print({ "bezierio-message.preset-" .. result })
        return false
    end
    if #result > 0 then
        player.print({ "bezierio-message.preset-missing-items", table.concat(result --[[@as string[] ]], ", ") })
    end
    preset_changed(player)
    return true
end

--- Preset manager: every shown preset in a blueprint book, in the cursor once
--- it's made (over a few ticks: jobs.lua). Again while one is being made: starts over.
--- @param e EventData.on_gui_click
lib["export_book"] = function(e)
    local controller = state.get(e.player_index)
    preset_book.start(controller, preset_book.new_job(controller))
end

--- Say how adding the held book's (or blueprint's) presets went.
--- @param player LuaPlayer
--- @param result PresetBookImport
report_import = function(player, result)
    if result.imported > 0 then
        preset_changed(player)
        player.print({ "bezierio-message.preset-book-imported", result.imported })
    else
        lib.refresh(player) -- (the import button: not left pressed)
        if result.error and not result.full then player.print({ "bezierio-message." .. result.error }) end
    end
    if result.full then player.print({ "bezierio-message.preset-too-many" }) end
    if #result.missing > 0 then
        player.print({ "bezierio-message.preset-missing-items", table.concat(result.missing, ", ") })
    end
end

--- Preset manager: the presets the held book (or blueprint) carries, added.
--- @param e EventData.on_gui_click
lib["import_book"] = function(e)
    local player = game.get_player(e.player_index)
    if player then report_import(player, preset_book.import(player)) end
end

--- The preset bar's list button, and the manager's close button.
--- @param e EventData.on_gui_click
lib["toggle_manager"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    if preset_manager.get(player) then preset_manager.close_window(player) else preset_manager.open(player) end
end

--- Preset manager: a shown preset's name, clicked: select it.
--- @param e EventData.on_gui_click
lib["manager_select"] = function(e)
    local player = game.get_player(e.player_index)
    if player and presets.select(state.get(e.player_index), e.element.tags.idx --[[@as integer]]) then
        preset_changed(player)
    end
end

--- Preset manager: up / down (tags.delta).
--- @param e EventData.on_gui_click
lib["manager_move"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local tags = e.element.tags
    if presets.move(state.get(e.player_index), tags.idx --[[@as integer]], tags.delta --[[@as integer]]) then
        state.ui(e.player_index).manager_rename = nil
    end
    lib.refresh(player)
end

--- Preset manager: the eye; hide from the drop-down or show again.
--- @param e EventData.on_gui_click
lib["manager_visible"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local controller = state.get(e.player_index)
    local idx = e.element.tags.idx --[[@as integer]]
    local preset = controller.presets[idx]
    presets.set_hidden(controller, idx, not (preset and preset.hidden))
    lib.refresh(player)
end

--- Preset manager: the rename button shows a name field in its row (again: hides it).
--- @param e EventData.on_gui_click
lib["manager_toggle_rename"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local ui = state.ui(e.player_index)
    local idx = e.element.tags.idx --[[@as integer]]
    ui.manager_rename = ui.manager_rename ~= idx and idx or nil
    lib.refresh(player)
end

--- Preset manager: Enter in a row's name field.
--- @param e EventData.on_gui_confirmed
lib["manager_rename"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    presets.rename(state.get(e.player_index), e.element.text, e.element.tags.idx --[[@as integer]])
    state.ui(e.player_index).manager_rename = nil
    lib.refresh(player)
end

--- Preset manager: a copy right after the row's preset.
--- @param e EventData.on_gui_click
lib["manager_copy"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    if presets.copy(state.get(e.player_index), e.element.tags.idx --[[@as integer]]) then
        state.ui(e.player_index).manager_rename = nil
    else
        player.print({ "bezierio-message.preset-too-many" })
    end
    lib.refresh(player)
end

--- Preset manager: delete the row's preset.
--- @param e EventData.on_gui_click
lib["manager_delete"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local controller = state.get(e.player_index)
    local before, idx = controller.presets[controller.ui.preset_index], e.element.tags.idx --[[@as integer]]
    if drawings.keeps_preset(controller, idx) or not presets.delete(controller, idx) then return end
    controller.ui.manager_rename = nil
    if controller.presets[controller.ui.preset_index] ~= before then preset_changed(player) else lib.refresh(player) end
end

--- A new preset with just an empty layer 0, selected.
--- @param e EventData.on_gui_click
lib["new"] = function(e)
    local player = game.get_player(e.player_index)
    if player and presets.new(state.get(e.player_index)) then preset_changed(player) end
end

--- @param e EventData.on_gui_click
lib["import"] = function(e)
    local player = game.get_player(e.player_index)
    local box = player and window.find(player, "preset_import_text")
    if not (player and box) then return end
    lib.load(player, box.text)
end

return lib
