--- Selecting a drawing (the window, the pointer and the builds then act on it) and
--- letting go of it, the Draw and Preview toggles of any drawing or folder, and the
--- drawing manager's actions (group = "drawing"; gui/drawing_manager.lua builds it).
local drawings = require("scripts.drawings")
local export_string = require("scripts.export_string")
local presets = require("scripts.presets")
local preset_book = require("scripts.preset_book")
local draw = require("scripts.draw")
local highlight = require("scripts.highlight")
local state = require("scripts.state")
local window = require("scripts.gui.window")
local curve_control = require("scripts.gui.curve_control")
local mover = require("scripts.mover")
local drawing_manager = require("scripts.gui.drawing_manager")
local layer_view = require("scripts.gui.layer_view")
local preset_control = require("scripts.gui.preset_control")
local string_window = require("scripts.gui.string_window")
local row_grip = require("scripts.gui.row_grip")

local lib = {}

--- Show the selected drawing's Draw and Preview on the main window's buttons.
--- @param player LuaPlayer
local function sync_toggles(player)
    local d = state.drawing(player.index)
    for name, on in pairs({ draw_curve = d.draw, preview_build = d.preview }) do
        local button = window.find(player, name)
        if button then button.toggled = on end
    end
end

--- Select a drawing, or let go of the selected one (nil): the pointer then starts
--- a new drawing (the draft), with the same preset, curve type and Preview toggle.
--- Layer edits under way are kept, as with OK.
--- @param player LuaPlayer
--- @param id integer|nil
function lib.select(player, id)
    local controller, last = state.get(player.index), state.drawing(player.index)
    local ui = controller.ui
    if id == last.id then return end
    layer_view.accept(player)
    -- (an export of the last one, or a preset's that may not be this one's)
    string_window.close_window(player)
    -- (its plan can go once it's drawn: jobs.lua)
    if last.id then state.enqueue(controller, last) end
    ui.drawing = id
    if id then
        controller.draft = nil
        drawings.mark(controller, id)
        local d = controller.nodes[id] --[[@as Drawing]]
        for i, preset in ipairs(controller.presets) do
            if preset == d.preset then ui.preset_index = i end
        end
    else
        controller.draft = drawings.new(last.preset, last)
    end
    ui.selected_point, ui.pointer_mode, ui.drag = nil, nil, nil
    if ui.grab and not ui.grab.id then ui.grab = nil end
    ui.selected_layer, ui.preset_mode = 0, nil
    highlight.hide_all(player, controller)
    -- (the revisions are the last drawing's: show this one's totals and marks)
    controller.work.totals_revision, controller.work.marks_revision = controller.work.totals_revision and -1, nil
    curve_control.place_widgets(player)
    state.request_point_redraw(player.index)
    curve_control.refresh(player)
    preset_control.refresh(player)
    layer_view.refresh(player)
    sync_toggles(player)
    drawing_manager.sync(player)
end

--- Turn Draw or Preview on or off for a drawing or folder (nil: the draft).
--- @param player LuaPlayer
--- @param id integer|nil
--- @param key "draw"|"preview"
--- @param on boolean
function lib.set_shown(player, id, key, on)
    local controller = state.get(player.index)
    local node = id and controller.nodes[id] or controller.draft
    if not node then return end
    node[key] = on
    draw.sync_shown(player, controller, id)
    sync_toggles(player)
    if id then drawing_manager.sync_toggles(player, id) end
end

--- Take away the handle that moves a folder's drawings.
--- @param player LuaPlayer
function lib.stop_moving(player)
    mover.stop(player)
    local button = window.find(player, "drawing_move")
    if button then button.toggled = false end
end

--- A drawing stays on its surface: on another one, let go of it. (A running build
--- continues where it started.)
script.on_event(defines.events.on_player_changed_surface,
    --- @param e EventData.on_player_changed_surface
    function(e)
        local player = game.get_player(e.player_index)
        local d = player and state.drawing(e.player_index)
        if not (player and d) then return end
        lib.stop_moving(player)
        if d.id and d.surface ~= player.surface then lib.select(player, nil) end
        drawing_manager.refresh(player) -- (which drawings are here)
    end)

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
        local id = e.element.tags.id or controller.ui.node or drawings.ROOT
        if not controller.nodes[id] then return end
        if name ~= "delete" then controller.ui.drawing_delete = nil end
        fn(player, controller, id, e)
    end
end

action("toggle_manager", function(player)
    if drawing_manager.get(player) then drawing_manager.close_window(player) else drawing_manager.open(player) end
end)

--- @param player LuaPlayer
--- @param controller Controller
--- @param id integer
local function mark(player, controller, id)
    if controller.ui.mover and controller.ui.mover.id ~= id then lib.stop_moving(player) end
    drawings.mark(controller, id)
    -- (the string shown for another row)
    local open = string_window.get(player)
    if open and open.tags.kind == "drawing" then string_window.close_window(player) end
end

--- A row: marked, and a drawing on the player's surface selected.
action("mark", function(player, controller, id)
    local node = controller.nodes[id]
    mark(player, controller, id)
    if not node.children and (node --[[@as Drawing]]).surface == player.surface then lib.select(player, id) end
    drawing_manager.sync(player)
end)

action("fold", function(player, controller, id)
    drawings.toggle_collapsed(controller, id)
    drawing_manager.refresh(player)
end)

action("draw", function(player, _, id, e) lib.set_shown(player, id, "draw", e.element.toggled) end)
action("preview", function(player, _, id, e) lib.set_shown(player, id, "preview", e.element.toggled) end)

--- The next click with the pointer starts a drawing, in the marked folder.
action("new", function(player)
    lib.select(player, nil)
    curve_control.take_pointer(player)
    drawing_manager.sync(player)
end)

action("new_folder", function(player, controller)
    controller.ui.drawing_rename = drawings.new_folder(controller) -- (to be named at once)
    drawing_manager.refresh(player)
end)

--- The handle that moves the marked row's drawings in the world; again: away with it.
action("toggle_move", function(player, controller, id, e)
    if controller.ui.mover then return lib.stop_moving(player) end
    mover.start(player, id)
    e.element.toggled = true
end)

--- A row's grip was pressed: the row is marked.
action("grab", function(player, controller, _, e)
    mark(player, controller, row_grip.start(e))
    drawing_manager.sync(player)
end)

--- A row was dropped on another (row_grip.lua).
--- @param player LuaPlayer
--- @param id integer
--- @param to integer
--- @param into boolean|nil  # into that folder, not beside it
function lib.drop(player, id, to, into)
    local controller = state.get(player.index)
    if not drawings.place(controller, id, to, into) then return end
    -- (into or out of a folder that's hidden)
    draw.sync_shown(player, controller, id)
    drawing_manager.refresh(player)
    drawing_manager.sync(player)
end

action("toggle_rename", function(player, controller, id)
    local ui = controller.ui
    ui.drawing_rename = ui.drawing_rename ~= id and id ~= drawings.ROOT and id or nil
    drawing_manager.refresh(player)
end)

action("rename_row", function(player, controller, id, e)
    drawings.rename(controller, id, e.element.text)
    controller.ui.drawing_rename = nil
    curve_control.show_name(player)
    drawing_manager.refresh(player)
end)

--- Nodes were added (a copy, an import): draw them, and select the first if it's a
--- drawing, else mark it.
--- @param player LuaPlayer
--- @param controller Controller
--- @param ids integer[]
local function added(player, controller, ids)
    for _, id in ipairs(ids) do
        drawings.each(controller, function(d) state.enqueue(controller, d) end, id)
    end
    drawings.mark(controller, ids[1])
    if not controller.nodes[ids[1]].children then lib.select(player, ids[1]) end
    preset_control.refresh(player) -- (presets in use, or new)
    drawing_manager.refresh(player)
    drawing_manager.sync(player)
end

--- Right after the marked one, on the player's surface.
action("copy", function(player, controller, id)
    local copy = drawings.copy(controller, id, player.surface)
    if copy then added(player, controller, { copy }) end
end)

--- The marked row, with everything in it: a folder with drawings only when clicked again.
action("delete", function(player, controller, id)
    local ui = controller.ui
    if id == drawings.ROOT then return end
    if controller.nodes[id].children and drawings.count(controller, id) > 0 and ui.drawing_delete ~= id then
        ui.drawing_delete = id
        drawing_manager.sync(player)
        return
    end
    ui.drawing_delete, ui.drawing_rename = nil, nil
    drawings.each(controller, function(d)
        if d.id == ui.drawing then lib.select(player, nil) end
    end, id)
    lib.stop_moving(player)
    for _, gone in ipairs(drawings.delete(controller, id) or {}) do draw.forget(player, gone) end
    preset_control.refresh(player) -- (its preset may be deleted now)
    drawing_manager.refresh(player)
end)

-- Export and import: the marked row with everything in it, into the marked folder ------

action("toggle_export", function(player) string_window.toggle(player, "drawing", "export") end)
action("toggle_import", function(player) string_window.toggle(player, "drawing", "import") end)

--- Add the drawings in export data, on the player's surface.
--- @param player LuaPlayer
--- @param controller Controller
--- @param data any
--- @return boolean ok  # (otherwise the player was told why)
local function load(player, controller, data)
    local ids, result = drawings.from_data(controller, data, player.surface, presets.make_layer)
    if not ids then
        player.print({ "bezierio-message.drawing-" .. result })
        return false
    end
    if #result > 0 then
        player.print({ "bezierio-message.preset-missing-items", table.concat(result --[[@as string[] ]], ", ") })
    end
    local count = 0
    for _, id in ipairs(ids) do count = count + drawings.count(controller, id) end
    added(player, controller, ids)
    player.print({ "bezierio-message.drawing-imported", count })
    return true
end

--- The import window's button: the pasted string.
action("import", function(player, controller)
    local box = window.find(player, "drawing_import_text")
    if box and load(player, controller, export_string.decode(box.text)) then string_window.close_window(player) end
end)

--- A blueprint book, in the cursor once it's made (jobs.lua: work.book).
action("export_book", function(_, controller, id)
    preset_book.start(controller, preset_book.new_drawings_job(controller, id))
end)

action("import_book", function(player, controller)
    local data, err = preset_book.read_drawings(player)
    if data then load(player, controller, data) else player.print({ "bezierio-message." .. err }) end
end)

return lib
