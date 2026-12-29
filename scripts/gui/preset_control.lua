--- The preset bar above the layer list (group = "preset"), and the preset's own
--- settings below it (gui/layer_view.lua builds that row): switch, rename, describe, copy,
--- delete, export and import layer stacks, and the preset manager window's
--- actions (gui/preset_manager.lua builds it), on its marked row: a preset, or a
--- folder with everything in it. The drop-down lists the shown presets (and the selected one). A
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
local row_grip = require("scripts.gui.row_grip")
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
            text = presets.selected(controller).name,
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
            tooltip = preset_manager.describe(presets.selected(controller), { "tooltip.preset-select" }),
        }
        -- A drop-down is as wide as its text: squashable, so a long preset name
        -- is cut off rather than pushing the buttons out of the window.
        select.style.horizontally_stretchable = true
        select.style.horizontally_squashable = true
        select.style.minimal_width = 0
    end
    -- (narrow window: switching only)
    if ui.narrow then return end
    if mode == "rename" then
        local box = frame.add {
            type = "text-box",
            name = "preset_description",
            text = presets.selected(controller).description or "",
            tags = { group = "preset", action = "describe" },
            tooltip = { "tooltip.preset-description" },
        }
        box.word_wrap = true
        box.style.horizontally_stretchable = true
        box.style.minimal_width = 0
        box.style.maximal_width = 1000
        box.style.height = 80
        box.style.top_margin = 4
    end
    tool_button(bar, "preset_new", "utility/add", "preset-new", "new")
    tool_button(bar, "preset_rename", "utility/rename_icon", "preset-rename", "toggle_rename",
        { auto_toggle = true, toggled = mode == "rename" })
    tool_button(bar, "preset_copy", "utility/copy", "preset-copy", "copy")
    local kept = drawings.keeps_preset(controller, presets.selected(controller).id)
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
    if open and (open.tags.kind == "preset" or open.tags.kind == "presets") then string_window.close_window(player) end
    local ui = state.ui(player.index)
    ui.selected_layer = 0
    ui.preset_mode = nil
    state.changed(player.index)
    lib.refresh(player)
    layer_view.refresh(player)
    preset_manager.sync(player)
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

--- Whether the preset's layers follow the rails (the row above the layer list).
--- @param e EventData.on_gui_checked_state_changed
lib["follow"] = function(e)
    presets.selected(state.get(e.player_index)).follow_rails = e.element.state or nil
    state.layers_changed(e.player_index)
    local player = game.get_player(e.player_index)
    if player then layer_view.refresh(player) end
end

--- ... and that track's Smoothing.
--- @param e EventData.on_gui_value_changed|EventData.on_gui_confirmed
lib["follow_smoothing"] = function(e)
    local element, range = e.element, presets.SMOOTHING
    local preset = presets.selected(state.get(e.player_index))
    local value = element.type == "slider" and element.slider_value or tonumber(element.text) or preset.smoothing or range.default
    value = math.max(range.min, math.min(range.max, math.floor(value + 0.5)))
    preset.smoothing = value
    local player = game.get_player(e.player_index)
    local slider, box = player and window.find(player, "follow_smoothing_slider"), player and window.find(player, "follow_smoothing_value")
    if slider then slider.slider_value = value end
    if box then box.text = tostring(value) end
    state.layers_changed(e.player_index)
end

--- The name and description fields, or back to the drop-down, keeping the name typed.
--- @param e EventData.on_gui_click
lib["toggle_rename"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local controller = state.get(e.player_index)
    local ui, field = controller.ui, window.find(player, "preset_name")
    if ui.preset_mode and field then presets.rename(controller, presets.selected(controller).id, field.text) end
    ui.preset_mode = not ui.preset_mode and "rename" or nil
    lib.refresh(player)
end

--- The description, as it's typed.
--- @param e EventData.on_gui_text_changed
lib["describe"] = function(e)
    presets.selected(state.get(e.player_index)).description = presets.clean_description(e.element.text)
end

--- @param e EventData.on_gui_click
lib["toggle_export"] = function(e)
    local player = game.get_player(e.player_index)
    if player then string_window.toggle(player, "preset", "export") end
end

local report_import, report_book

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
        report_book(player, result)
    end
end

--- Export window: the selected preset as a blueprint in the cursor, like the
--- book's (made over the next ticks: jobs.lua, work.book).
--- @param e EventData.on_gui_click
lib["export_blueprint"] = function(e)
    local controller = state.get(e.player_index)
    -- (a book export still being made shares work.book: let it finish)
    if controller.work.book and not controller.work.book.single then return end
    preset_book.start(controller, preset_book.new_single_job(controller))
end

--- @param e EventData.on_gui_confirmed
lib["rename"] = function(e)
    local player = game.get_player(e.player_index)
    if not player then return end
    local controller = state.get(e.player_index)
    presets.rename(controller, presets.selected(controller).id, e.element.text)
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
    local id = presets.selected(controller).id --[[@as integer]]
    if not player or drawings.keeps_preset(controller, id) then return end
    if presets.delete(controller, id) then preset_changed(player) end
end

--- Say how adding presets went.
--- @param player LuaPlayer
--- @param result PresetImport
--- @return boolean ok  # some were added
report_import = function(player, result)
    if result.imported > 0 then
        preset_changed(player)
    else
        lib.refresh(player) -- (the import button: not left pressed)
        if result.error and not result.full then player.print({ "bezierio-message." .. result.error }) end
    end
    if result.full then player.print({ "bezierio-message.preset-too-many" }) end
    if #result.missing > 0 then
        player.print({ "bezierio-message.preset-missing-items", table.concat(result.missing, ", ") })
    end
    return result.imported > 0
end

--- Add the presets of an export string; the last one is selected.
--- @param player LuaPlayer
--- @param text string
--- @return boolean ok  # (otherwise the player was told why)
function lib.load(player, text)
    local result = presets.import(state.get(player.index), text)
    if result.imported > 1 then player.print({ "bezierio-message.preset-book-imported", result.imported }) end
    return report_import(player, result)
end

--- Say how adding the held book's (or blueprint's) presets went.
--- @param player LuaPlayer
--- @param result PresetImport
report_book = function(player, result)
    if report_import(player, result) then player.print({ "bezierio-message.preset-book-imported", result.imported }) end
end

--- A new preset with just an empty layer 0, selected.
--- @param e EventData.on_gui_click
lib["new"] = function(e)
    local player = game.get_player(e.player_index)
    if player and presets.new(state.get(e.player_index)) then preset_changed(player) end
end

-- The manager ------------------------------------------------------------------------

--- Add an action of the manager's. Any but Delete itself takes back the question
--- whether to delete.
--- @param name string
--- @param fn fun(player: LuaPlayer, controller: Controller, id: integer, e: table)  # id: the element's node, else the marked row
local function action(name, fn)
    lib[name] = function(e)
        local player = game.get_player(e.player_index)
        if not player then return end
        local controller = state.get(e.player_index)
        local id = e.element.tags.id or controller.ui.preset_node or presets.ROOT
        if not controller.preset_nodes[id] then return end
        if name ~= "manager_delete" then controller.ui.manager_delete = nil end
        fn(player, controller, id, e)
    end
end

--- The preset bar's list button, and the manager's close button.
action("toggle_manager", function(player)
    if preset_manager.get(player) then preset_manager.close_window(player) else preset_manager.open(player) end
end)

--- @param player LuaPlayer
--- @param controller Controller
--- @param id integer
local function mark(player, controller, id)
    presets.mark(controller, id)
    -- (the string shown for another row)
    local open = string_window.get(player)
    if open and open.tags.kind == "presets" then string_window.close_window(player) end
end

--- A row: marked, and a shown preset selected.
action("mark", function(player, controller, id)
    mark(player, controller, id)
    for i, preset in ipairs(controller.presets) do
        if preset.id == id and presets.select(controller, i) then return preset_changed(player) end
    end
    preset_manager.sync(player)
end)

action("fold", function(player, controller, id)
    presets.toggle_collapsed(controller, id)
    preset_manager.refresh(player)
end)

--- The eye: list it in the main window's drop-down, or not.
action("visible", function(player, controller, id, e)
    presets.set_hidden(controller, id, not e.element.toggled)
    lib.refresh(player)
end)

action("new_folder", function(player, controller)
    controller.ui.manager_rename = presets.new_folder(controller) -- (to be named at once)
    preset_manager.refresh(player)
end)

--- A row's grip was pressed: the row is marked.
action("grab", function(player, controller, _, e)
    mark(player, controller, row_grip.start(e))
    preset_manager.sync(player)
end)

--- A row was dropped on another (row_grip.lua).
--- @param player LuaPlayer
--- @param id integer
--- @param to integer
--- @param into boolean|nil  # into that folder, not beside it
function lib.drop(player, id, to, into)
    if not presets.place(state.get(player.index), id, to, into) then return end
    lib.refresh(player)
    preset_manager.sync(player)
end

action("manager_toggle_rename", function(player, controller, id)
    local ui = controller.ui
    ui.manager_rename = ui.manager_rename ~= id and id ~= presets.ROOT and id or nil
    preset_manager.refresh(player)
end)

action("rename_row", function(player, controller, id, e)
    presets.rename(controller, id, e.element.text)
    controller.ui.manager_rename = nil
    lib.refresh(player)
end)

--- Right after the marked one, and marked.
action("manager_copy", function(player, controller, id)
    local copy = presets.copy(controller, id)
    if not copy then return player.print({ "bezierio-message.preset-too-many" }) end
    presets.mark(controller, copy)
    lib.refresh(player)
    preset_manager.sync(player)
end)

--- The marked row, with everything in it: a folder with presets only when clicked again.
action("manager_delete", function(player, controller, id)
    local ui, before = controller.ui, presets.selected(controller)
    if id == presets.ROOT or drawings.keeps_preset(controller, id) then return end
    if controller.preset_nodes[id].children and presets.count(controller, id) > 0 and ui.manager_delete ~= id then
        ui.manager_delete = id
        preset_manager.sync(player)
        return
    end
    ui.manager_delete, ui.manager_rename = nil, nil
    if not presets.delete(controller, id) then return end
    if presets.selected(controller) ~= before then preset_changed(player) else lib.refresh(player) end
end)

action("manager_toggle_export", function(player) string_window.toggle(player, "presets", "export") end)

--- The marked row in a blueprint book, in the cursor once it's made (over a few
--- ticks: jobs.lua). Again while one is being made: starts over.
action("export_book", function(_, controller, id)
    preset_book.start(controller, preset_book.new_job(controller, id))
end)

action("import_book", function(player) report_book(player, preset_book.import(player)) end)

--- @param e EventData.on_gui_click
lib["import"] = function(e)
    local player = game.get_player(e.player_index)
    local box = player and window.find(player, "preset_import_text")
    if not (player and box) then return end
    lib.load(player, box.text)
end

return lib
