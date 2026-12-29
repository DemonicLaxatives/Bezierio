--- Single source of truth for the shape of `storage`.
--- Every other module goes through these accessors instead of indexing `storage`.
---
--- storage.schema_version   integer, see MIGRATIONS
--- storage.controllers[i]   per-player Controller
--- storage.sprites[i]       per-player render objects (SpriteCache)
---
--- Nothing that can be derived from the mod's code and the prototypes is kept in
--- storage (the item picker filter, layer values like sizes and wire reach are
--- recomputed), so a code update needs no migration for it: a save made before a
--- new layer type was added still offers it.
local registry = require("scripts.layers.registry")
local curve_lib = require("scripts.curve.curve")
local palette = require("scripts.palette")
local presets_lib = require("scripts.presets")
local drawings = require("scripts.drawings")

local lib = {}

--- @class InterfaceState
--- @field preset_index integer          # the selected preset: always the selected drawing's (or the draft's)
--- @field drawing integer|nil           # the selected drawing (nil: the draft)
--- @field node integer|nil              # the drawing manager's marked row: a drawing or folder (nil: the root)
--- @field selected_point integer|nil   # control point the pointer moves (until right-click)
--- @field selected_layer integer        # layer shown in the detail pane
--- @field preset_mode "rename"|nil  # the preset bar shows the name and description fields (window only)
--- @field pointer_mode "move"|nil        # clicks move the curve (until right-click)
--- @field stroke {start: Vector, points: Vector[], lines: LuaRenderObject[]}|nil  # a pencil drag under way, from start (custom_input.lua)
--- @field drag {idx: integer, from: Vector, start: Vector}|nil  # a point (or tab step) dragged with the pencil: where it was, where the drag started (custom_input.lua)
--- @field widget {x: number, y: number, vertical: boolean}|nil  # where the selected drawing's widgets go, and whether its curve runs up or down there (widgets.lua)
--- @field grab Grab|nil                 # the move icon or handle pressed last, and its drag (mover.lua)
--- @field mover Mover|nil               # the handle that moves a folder's drawings (mover.lua)
--- @field consumed Vector|nil           # where the last press was on a widget or selected another drawing: a pencil drag from there does nothing (custom_input.lua)
--- @field row_drag RowDrag|nil          # the list row whose grip was pressed (gui/row_grip.lua)
--- @field narrow boolean|nil            # the window is narrowed (everyday controls only)
--- @field pinned boolean|nil            # the window stays open when other GUIs open
--- @field editing {idx: integer, backup: Layer|nil, new: boolean|nil, revision: integer|nil, locked: table<integer, true>|nil}|nil  # layer settings window open (backup: to cancel to; revision: when it opened; locked: main window and preset manager elements greyed out, window.lock_main)
--- @field reopen_main boolean|nil      # make the main window the opened GUI next tick (window.focus_main)
--- @field preset_node integer|nil       # the preset manager's marked row: a preset or folder (nil: the root)
--- @field manager_rename integer|nil    # the preset manager row showing a name field
--- @field manager_delete integer|nil    # the preset folder whose delete button asks for a second click
--- @field drawing_rename integer|nil   # the drawing manager row showing a name field
--- @field drawing_delete integer|nil   # the folder whose delete button asks for a second click
--- @field export_raw boolean|nil       # the import / export window shows plain JSON, not the encoded string
--- @field picking boolean|nil          # an item picker's popup may be open (interactions.on_confirm_gui)
--- @field marks_off table<HighlightKind, true>|nil  # warning marks the player clicked off (shown by default)

--- @class PresetNode: TreeNode  # a preset, or a folder of them
--- @field hidden true|nil                 # left out of the main window's drop-down, with all that's in it (preset manager)

--- @class Preset: PresetNode
--- @field description string|nil          # shown in its tooltips (nil: never had one, "": cleared)
--- @field layers table<integer, Layer>   # layer index (… -1, 0, 1 …) -> layer
--- @field follow_rails true|nil           # all layers are laid out from one track (does nothing without a rail layer)
--- @field smoothing integer|nil           # ... with this Smoothing (nil: presets.SMOOTHING.default), instead of the rail layers' own

--- @class Work  # a player's jobs (a drawing's own plan and progress: drawings.lua, DrawingWork)
--- @field builds {id: integer, mode: BezierioBuildMode|"blueprint", replanned: boolean|nil}[]  # builds requested, waiting for their drawing's plan and the builds before them (replanned: once already, for track that changed)
--- @field build BuildJob|BlueprintJob|nil
--- @field undo UndoJob|nil               # a build being undone or redone, item by item (build/undo.lua)
--- @field undo_seen UndoSeen|nil         # their undo and redo stacks at the end of the last tick
--- @field status string|nil              # last status line shown (to update only on change)
--- @field totals_revision integer|nil    # the selected drawing's revision whose totals are shown
--- @field marks_revision integer|nil     # ... whose warning marks were shown by default
--- @field highlight HighlightQueue|nil    # unpowered / unfed marks being drawn (highlight.lua)
--- @field mover string|nil               # what the handle that moves a folder was drawn for (widgets.lua)
--- @field widget WidgetState|nil         # the widgets beside the selected drawing (widgets.lua)
--- @field book PresetBookJob|nil         # presets being put in a blueprint book (preset_book.lua)

--- @class Controller
--- @field ui InterfaceState
--- @field nodes table<integer, DrawingNode>  # the drawings and their folders, by id (drawings.lua)
--- @field next_node integer
--- @field draft Drawing|nil             # with no drawing selected: the next one, until its curve has a point
--- @field queue integer[]                # unselected drawings with something left to plan or draw (jobs.lua)
--- @field presets Preset[]             # all of them, in the tree's order (presets.lua keeps it so)
--- @field preset_nodes table<integer, PresetNode>  # ... and with their folders, by id
--- @field next_preset_node integer
--- @field builtin_folder integer|nil    # the folder of built-in presets they were given (nil: not yet; its node is gone once deleted)
--- @field showcase_given table<string, true>|nil  # the releases whose showcase presets they were given (presets.give_showcase)
--- @field view ViewSettings             # how this player's drawings look
--- @field redraw_points boolean|nil       # the point markers changed
--- @field work Work
--- @field settings PlayerSettings|nil   # (missing fields: SETTING_DEFAULTS)

--- @class DrawingSprites
--- @field curve LuaRenderObject[]
--- @field preview LuaRenderObject[]

--- @class SpriteCache
--- @field drawings table<integer, DrawingSprites>  # by drawing id
--- @field control_points LuaRenderObject[]         # the selected drawing's
--- @field widget LuaRenderObject[]|nil              # ... and its widgets (widgets.lua)
--- @field mover LuaRenderObject[]|nil               # the handle that moves a folder (widgets.lua)
--- @field highlight_unpowered LuaRenderObject[]|nil  # marks (highlight.lua): kept when the drawing is redone
--- @field highlight_unfed LuaRenderObject[]|nil
--- @field highlight_broken LuaRenderObject[]|nil
--- @field highlight_unsignalled LuaRenderObject[]|nil
--- @field highlight_unconnected LuaRenderObject[]|nil
--- @field highlight_removed LuaRenderObject[]|nil
--- @field trash (LuaRenderObject[]|LuaRenderObject)[]|nil  # retired caches, destroyed a few objects per tick

--- @return Work
function lib.new_work()
    return { builds = {}, build = nil }
end

--- Every player gets the built-in presets, once (the test mod turns this off: its
--- scenarios count presets).
lib.with_builtin_presets = true

--- Give a player the folder of built-in presets, unless they had it before (they may
--- have deleted it), and in it what shows the releases since.
--- @param controller Controller
local function give_builtin_presets(controller)
    -- (in the game only: reading them needs the prototypes)
    if not lib.with_builtin_presets or not prototypes then return end
    if not controller.builtin_folder then presets_lib.add_builtin(controller) end
    presets_lib.give_showcase(controller)
    presets_lib.describe_builtin(controller)
end

--- @return Controller
function lib.new_controller()
    local controller = {
        ui = { preset_index = 1, selected_point = nil, selected_layer = 0 },
        view = lib.default_view(),
        presets = {},
        work = lib.new_work(),
    }
    presets_lib.init(controller)
    give_builtin_presets(controller)
    -- (there's always a preset: none built in, or none that could be read)
    if not controller.presets[1] then
        presets_lib.add(controller, { name = "Default", layers = { [0] = registry.new_empty(0) } })
    end
    controller.draft = drawings.new(controller.presets[1])
    drawings.init(controller)
    return controller
end

--- Per-player settings besides the view (the settings window; they were per-user
--- mod settings before). Missing ones read as these.
--- @class PlayerSettings
--- @field highlight_seconds integer   # unpowered / unfed marks fade after this (0: until hidden)
--- @field blueprint_source boolean    # blueprints carry the curve and preset
--- @field cover_tiles string[]|nil    # cover items for force builds, in order (build/cover.lua)
--- @field draw_on_map boolean         # the curve and the warning marks are drawn on the map too (draw.render_modes)
--- @field preview_on_map boolean      # ... and the build previews
--- @field move_on_grid boolean        # whole curves move by whole tiles, two with rails (mover.lua)
--- @field ghosts_only boolean         # debug mode only: ghosts even in the map editor and cheat mode (executor.builds_instantly)
--- @field carry_shape boolean         # switching definition tabs fills the new tab from the shape (curve/tabs.lua switch)
--- @field keep_stroke boolean         # Freehand: the strokes drawn stay on show beside the curve made from them (draw.live_trail)
--- @field use_pointer boolean         # the pointer button gives the plain pointer, not the pencil (not in Freehand; the map setting off: always; curve_control.tool)
--- @field undo_items integer          # how many undo items a build may be split into, at most (build/undo.lua)
--- (cover_tiles: none set means each tile's own default cover, build/cover.lua)
lib.SETTING_DEFAULTS = { highlight_seconds = 60, blueprint_source = true, cover_tiles = nil, draw_on_map = true, preview_on_map = true, move_on_grid = true, ghosts_only = false, carry_shape = true, keep_stroke = true, use_pointer = false, undo_items = 25 }

--- A player's setting (its default if never set).
--- @param player_index integer
--- @param name string
--- @return any
function lib.setting(player_index, name)
    local controller = storage.controllers and storage.controllers[player_index]
    local value = controller and controller.settings and controller.settings[name]
    if value == nil then return lib.SETTING_DEFAULTS[name] end
    return value
end

--- @param player_index integer
--- @param name string
--- @param value any
function lib.set_setting(player_index, name, value)
    local controller = lib.get(player_index)
    controller.settings = controller.settings or {}
    controller.settings[name] = value
end

--- @return ViewSettings
function lib.default_view()
    local view = {}
    for k, v in pairs(palette.VIEW_DEFAULTS) do view[k] = v end
    return view
end

-- Lifecycle -------------------------------------------------------------------

--- Version of the layout of `storage`. Upgrades are migration files in
--- migrations/, run by the game once per save in file name order when a save is
--- loaded. Each acts only on its own starting version, so they are harmless on new
--- games, which run them all after on_init.
---
--- Changing the layout: bump this, add migrations/<mod version>[-n].lua that
--- upgrades from the previous version, sets the new one and sets
--- `storage.rebuild_needed`, using only `storage`, `game`, `rendering` and
--- `prototypes` (not this code: it will change). Add the case to
--- tests/unit/migrations.lua.
---
--- The game doesn't raise on_configuration_changed when it only applied
--- migrations (2.1.24, mod version unchanged), so `rebuild_needed` makes the next
--- access do what on_configuration_changed does (lib.ensure_rebuilt).
lib.SCHEMA_VERSION = 12

--- Bézierio's windows (the main one, settings, a layer's settings, import / export, preset and drawing managers).
local WINDOWS = { "bezierio_window", "bezierio_settings_window", "bezierio_layer_window", "bezierio_string_window", "bezierio_preset_window", "bezierio_drawing_window" }

--- Close every Bézierio window of every player: after a mod change they may be
--- built by older code (other names, tags), and a layer edit can't be cancelled
--- any more (its edits are kept).
local function close_windows()
    if not game then return end
    for _, player in pairs(game.players) do
        for _, name in ipairs(WINDOWS) do
            local window = player.gui.screen[name]
            if window then window.destroy() end
        end
        local controller = storage.controllers and storage.controllers[player.index]
        if controller and controller.ui then controller.ui.editing = nil end
    end
end

--- Discard everything: a fresh, empty layout.
local function reset()
    if rendering then rendering.clear(script.mod_name) end
    close_windows()
    for key in pairs(storage) do storage[key] = nil end
    storage.controllers = {}
    storage.sprites = {}
    storage.schema_version = lib.SCHEMA_VERSION
end

--- Let the tick loop plan and draw a drawing (the selected one it looks at anyway).
--- @param controller Controller
--- @param d Drawing
local function enqueue(controller, d)
    if not d.id or d.queued then return end
    d.queued = true
    table.insert(controller.queue, d.id)
end
lib.enqueue = enqueue

--- A drawing's curve or layers changed: plan it again (once edits pause) and redraw it.
--- @param controller Controller
--- @param d Drawing
local function bump(controller, d)
    d.revision = d.revision + 1
    d.changed_tick = game and game.tick or 0
    d.box, d.shift = nil, nil
    if controller.ui.mover then controller.ui.mover.box = nil end
    enqueue(controller, d)
end

--- New game, or the mod was added to a save (script.on_init).
function lib.init()
    reset()
end

--- Mods, prototypes, startup settings or migrations changed
--- (script.on_configuration_changed). Rebuild everything derived: running jobs
--- refer to plans for prototypes that may be gone, and drawings may be stale. Fill
--- in settings, and the built-in presets and their descriptions, added since the data was saved.
function lib.on_configuration_changed()
    storage.rebuild_needed = nil
    if storage.schema_version ~= lib.SCHEMA_VERSION then
        -- From a newer version of the mod, or not migrated: start over.
        reset()
    end
    if rendering then rendering.clear(script.mod_name) end
    close_windows()
    storage.sprites = {}
    storage.item_filter = nil -- (kept in storage before schema 9; now derived on use)
    for _, controller in pairs(storage.controllers) do
        for _, preset in pairs(controller.presets) do lib.refresh_layers(preset.layers) end
        give_builtin_presets(controller)
        local book = controller.work and controller.work.book
        if book and book.items and book.items.valid then book.items.destroy() end -- (blueprints made for it)
        controller.work = lib.new_work()
        controller.redraw_points = true
        controller.queue = {}
        local function rebuild(d)
            d.work, d.queued = drawings.new_work(), nil
            bump(controller, d)
        end
        drawings.each(controller, rebuild)
        if controller.draft then rebuild(controller.draft) end
        -- (a shape's selection was a handle before 0.2.7, now a tab's step; the
        -- spline's is still its point)
        local d = controller.nodes[controller.ui.drawing] or controller.draft
        if d and not curve_lib.is_spline(d.curve) then controller.ui.selected_point = nil end
        controller.view = controller.view or {}
        for key, value in pairs(palette.VIEW_DEFAULTS) do
            if controller.view[key] == nil then controller.view[key] = value end
        end
    end
end

--- Recompute the values layers derive from their prototypes (sizes, wire reach,
--- power, undergrounds, ...): mods may have changed them, and newer code may derive
--- more. Layers whose prototype or type is gone become empty. Called on
--- configuration changes and before every plan.
--- @param layers table<integer, Layer>
function lib.refresh_layers(layers)
    if not prototypes then return end
    for idx, layer in pairs(layers) do
        if not registry.types[layer.type] or not registry.refresh(layer) then
            local empty = registry.new_empty(idx)
            empty.offset = layer.offset or 0
            layers[idx] = empty
        end
    end
end

--- After migrations: rebuild once, on whatever touches storage first.
function lib.ensure_rebuilt()
    if storage.rebuild_needed then lib.on_configuration_changed() end
end

-- Accessors -------------------------------------------------------------------

--- @param player_index integer
--- @return Controller
function lib.get(player_index)
    lib.ensure_rebuilt()
    local controller = storage.controllers[player_index]
    if not controller then
        controller = lib.new_controller()
        storage.controllers[player_index] = controller
    end
    return controller
end

--- @param player_index integer
--- @return InterfaceState
function lib.ui(player_index)
    return lib.get(player_index).ui
end

--- @param player_index integer
--- @return ViewSettings
function lib.view(player_index)
    return lib.get(player_index).view
end

--- The drawing the window, the pointer and the builds act on: the selected one,
--- or the draft.
--- @param player_index integer
--- @return Drawing
function lib.drawing(player_index)
    local controller = lib.get(player_index)
    local ui = controller.ui
    local d = ui.drawing and controller.nodes[ui.drawing]
    if d then return d --[[@as Drawing]] end
    ui.drawing = nil
    if not controller.draft then controller.draft = drawings.new(controller.presets[ui.preset_index]) end
    return controller.draft
end

--- @param player_index integer
--- @return Curve
function lib.curve(player_index)
    return lib.drawing(player_index).curve
end

--- @param controller Controller
--- @return table<integer, Layer>
function lib.layers_of(controller)
    return controller.presets[controller.ui.preset_index].layers
end

--- @param player_index integer
--- @return table<integer, Layer>
function lib.layers(player_index)
    return lib.layers_of(lib.get(player_index))
end

--- @param player_index integer
--- @return SpriteCache
function lib.sprites(player_index)
    lib.ensure_rebuilt()
    local sprites = storage.sprites[player_index]
    if not sprites then
        sprites = { drawings = {}, control_points = {} }
        storage.sprites[player_index] = sprites
    end
    return sprites
end

--- @param player_index integer
--- @param id integer
--- @return DrawingSprites
function lib.drawing_sprites(player_index, id)
    local all = lib.sprites(player_index).drawings
    if not all[id] then all[id] = { curve = {}, preview = {} } end
    return all[id]
end

--- The selected drawing's curve changed, or another preset was selected (which is
--- the drawing's from now on): plan it again (in the tick loop). The draft joins
--- the tree once its curve has a point.
--- @param player_index integer
--- @return boolean adopted  # the draft did
function lib.changed(player_index)
    local controller, d = lib.get(player_index), lib.drawing(player_index)
    d.preset = controller.presets[controller.ui.preset_index]
    local adopted = d == controller.draft and drawings.started(d.curve)
    if adopted then drawings.adopt(controller, game.get_player(player_index).surface) end
    bump(controller, d)
    return adopted
end

--- A drawing's whole curve was moved. Its plan and what's drawn are moved along
--- where planning again would give the same (jobs.lua).
--- @param controller Controller
--- @param d Drawing
--- @param x number
--- @param y number
--- @param exact boolean  # its points moved by just that (drawings.translate)
function lib.moved(controller, d, x, y, exact)
    local before = d.shift or d.work.revision == d.revision and { x = 0, y = 0 } or nil
    bump(controller, d)
    if exact and before then d.shift = { x = before.x + x, y = before.y + y } end
end

--- The selected preset's layers changed: plan every drawing using it again.
--- @param player_index integer
function lib.layers_changed(player_index)
    local controller, selected = lib.get(player_index), lib.drawing(player_index)
    local preset = controller.presets[controller.ui.preset_index]
    if not selected.id then bump(controller, selected) end
    drawings.each(controller, function(d)
        if d.preset == preset then bump(controller, d) end
    end)
end

--- Only the view changed: redraw every drawing (those using a preset, given one).
--- @param player_index integer
--- @param preset Preset|nil
function lib.request_redraw(player_index, preset)
    local controller = lib.get(player_index)
    controller.redraw_points = true
    drawings.each(controller, function(d)
        if preset and d.preset ~= preset then return end
        d.redraw = true
        enqueue(controller, d)
    end)
end

--- Only the point markers changed (e.g. the selection): redraw just those.
--- @param player_index integer
function lib.request_point_redraw(player_index)
    lib.get(player_index).redraw_points = true
end

--- Build the selected drawing once its plan is ready, after the builds asked for
--- before. Asked for again while it waits, the new mode replaces the old one.
--- @param player_index integer
--- @param mode BezierioBuildMode|"blueprint"
function lib.request_build(player_index, mode)
    local id, builds = lib.drawing(player_index).id, lib.get(player_index).work.builds
    if not id then return end
    for _, waiting in ipairs(builds) do
        if waiting.id == id then
            waiting.mode = mode
            return
        end
    end
    table.insert(builds, { id = id, mode = mode })
end

--- Every item a layer can be (the layer type picker offers the ones the player's
--- force has unlocked, scripts/unlocks.lua): built from the layer types and the prototypes,
--- so it's the same on every machine and kept out of storage (a save made before a
--- layer type existed offers it all the same).
--- @type string[]|nil
local layer_items_cache = nil

--- @return string[]
function lib.layer_items()
    if not layer_items_cache then layer_items_cache = registry.layer_item_names() end
    return layer_items_cache
end

--- The same as a picker filter.
--- @return ItemPrototypeFilter[]
function lib.item_filter()
    return { { filter = "name", name = lib.layer_items() } }
end

--- Destroy every render object in a (nested) table.
--- @param cache table
local function destroy_all(cache)
    for _, obj in pairs(cache) do
        if type(obj) == "table" then
            destroy_all(obj)
        elseif obj.valid then
            obj.destroy()
        end
    end
end

--- @param player_index integer
function lib.remove_player(player_index)
    destroy_all(storage.sprites[player_index] or {})
    storage.sprites[player_index] = nil
    storage.controllers[player_index] = nil
end

return lib
