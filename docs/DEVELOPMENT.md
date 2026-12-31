# Bézierio: developer notes

## Layout

```
info.json, data.lua, control.lua   mod entry points
data-final-fixes.lua     records each pipe's max_pipeline_extent (not readable at runtime) in mod-data
settings.lua             map settings: work budget per tick, the previews' object limit, the pencil, spread undo
migrations/              storage upgrades, run by the game once per save (see Storage)
prototypes/
  items.lua              bezierio-pointer: cursor-only item for placing control points
  custom_input.lua       pointer click / shift-click / right-click / alt-wheel, Alt+Z, Confirm (E);
                         unbound: the window's toggles, clear, builds, next / previous preset
  sprites.lua            GUI icons: centred build icons, reverse, narrow / widen, colour swatches
  style.lua              GUI styles: shaded lists, add-layer bars, point chips, layer window sections
scripts/
  state.lua              the definition of `storage`, accessors, migrations (start here)
  tree.lua               a tree of folders: moving, copying, deleting, marking; the drawings' and the presets'
  drawings.lua           the drawings in their tree: visibility, copying, which curve a click is on, export data
  jobs.lua               per-tick runner: planning, drawing, building, within a budget
  draw.lua               rendering: control points, curve, build preview, bend warnings
  widgets.lua            the icons beside the selected drawing, clicked with the pointer, and the handle that moves a folder
  mover.lua              moving whole curves: the move icon, move mode, the handle; on the grid or off it
  highlight.lua          marks on unpowered / unfed entities, broken belt lines' ends, crossings without signals, connections left out and signals to remove, toggled from the window
  presets.lua            named layer stacks in their tree: the flat list, copy, delete, hide, export/import strings
  export_string.lua      export strings: encoded or indented plain JSON; import reads either
  preset_book.lua        presets to nested blueprint books, or one to a blueprint (a planned slice each, tagged with the preset), or drawings to nested books (all they build); a job over ticks; and presets or drawings back from them
  palette.lua            one colour per layer; named colours and defaults for the view settings
  colormap_data.lua      matplotlib's colormaps, sampled, for lamp layers, generated (tests/gen-colormaps.py): don't edit
  unlocks.lua            which items a force has unlocked (an enabled recipe makes them), for the layer pickers
  init.lua               on_init / on_configuration_changed / players, mod-gui button
  custom_input.lua       the curve pointer in the world
  shortcuts.lua          key bindings for the window's buttons (unbound): run their handlers, window open or not
  dev.lua                remote interface for the test scenarios (only when `bezierio-test` is active)
  debug.lua              debug.print and the Ghosts only setting (ghosts in the map editor and cheat mode, to test ghost builds); `lib.debug` should be false for releases
  vector_math.lua        2D vector helpers
  curve/
    curve.lua            curve data ({points, closed}), editing, resumable sampling
    catmull_rom.lua      Catmull-Rom spline through the points (centripetal unless its alpha is set)
    shapes.lua           circles, ellipses, arcs, rectangles, polygons, spirals, waves from handles, sampled exactly
    definitions.lua      a shape's other definitions (the curve section's tabs): steps, to and from handles; options handles don't hold
    tabs.lua             curve.definitions: the active tab and each tab's own values; set, click, switch; the handles derived from the tab
  layers/
    registry.lua         layer types: lookup, fields, new layers, item picker filter
    common.lua           pieces shared by layer types
    empty.lua wall.lua tile.lua electric_pole.lua electric_turret.lua turret.lua roboport.lua rail.lua
    belt.lua pipe.lua lamp.lua land_mine.lua radar.lua solar_panel.lua accumulator.lua
    lightning_attractor.lua
  build/
    geometry.lua         frames, spatial index, grid distance from the curve, square distance from a track
    planner.lua          curve + layers -> BuildPlan, as a resumable job: makes the job, runs the stages
    plan/                the planner's stages:
      common.lua           costs, sample step, cell keys, grid helpers they share
      curve.lua            samples, tangents, normals and the spatial index
      bands.lua            the band layout, the bands stage, tight-bend warnings
      guide.lua            the guide stage: the track that presets following the rails are laid out from
      track.lua            the rails stage (fitting in build/rails.lua) and the signals stage
      raster.lua           the rasterize stage: cells to bands (walls, tiles, mines, path cells)
      lines.lua            the paths stage: belt and pipe lines (build/paths.lua)
      joins.lua            the joins stage: corner-only wall cells joined
      spaced.lua           the spaced stage: poles, turrets, lamps, ... and their feeds
    executor.lua         BuildPlan -> world, as a resumable job (incl. wiring)
    blueprint.lua        BuildPlan -> blueprint in the cursor, as a resumable job (or only collected, then filled into any blueprint item)
    wires.lua            walking a plan's pole chains and links, for the executor and the blueprint
    cover.lua            cover tiles (landfill, foundation, ...) for force builds, from the prototypes
    paths.lua            belt and pipe lines: segments, corners, pieces
    feeds.lua            turret feeds: fluid connections, inserters
    insert_plan.lua      insert plans (turret ammo) spread over an inventory's stacks, a stack at most each
    rails.lua            rail track fitted to a line, signals' sides, elevated supports
    rail_data.lua        the game's rail planner data, generated (tests/gen-rail-data.sh): don't edit
    rail_graph.lua       planned and existing track as a graph: what leads where, what crosses, where signals fit
    travel.lua           which ways trains go through a piece: planned track's direction, existing track's signals
    crossings.lua        the rules for signals at crossings, on that graph
    turns.lua            the search for one turn's track between two others
    ramps.lua            the search for a ramp between tracks on different levels, and the curves to it
    connections.lua      where planned track meets existing track, and the turns there
    heap.lua             a queue that gives the cheapest first (rails.lua, turns.lua, ramps.lua, connections.lua)
    existing_track.lua   reading the track on the map, a chunk at a time, and what the map has room for
    smart_poles.lua      pole lines as far apart as reach allows, powering what needs it
    undo.lua             keeps a build together in the undo stack; undoes / redoes large ones over many ticks
    outputs/ghost.lua    ... as ghosts
    outputs/instant.lua  ... as real entities (map editor, cheat mode)
  gui/
    interactions.lua     routes GUI events to lib[tags.group][tags.action](event)
    window.lua           find window elements by name; give the main window back its place as the opened GUI
    layout.lua           main window: title bar (pin, narrow), the sections in one column (group "main")
    control.lua          Build section: Draw / Preview / Build buttons, status and totals lines (group "control")
    curve_control.lua    Curve section: pointer button, closed loop, reverse, point list, definition tabs (group "curve")
    drawing_control.lua  selecting a drawing, Draw / Preview of any drawing or folder, the drawing manager's actions (group "drawing")
    tree_window.lua      a manager window: a tree as rows, with toggles, and buttons that act on the marked one
    drawing_manager.lua  drawing manager window (a tree_window): each row with its Draw and Preview toggles
    view_settings.lua    settings window: colours, curve width, preview opacity, mark time, blueprint source (group "view")
    preset_control.lua   preset bar above the layer list, and the preset manager's actions (group "preset")
    preset_manager.lua   preset manager window (a tree_window): each row with the eye that hides it
    row_grip.lua         rows dragged by a grip and dropped on another (layer list, managers)
    string_window.lua    import / export window for curve, preset and drawings strings (group "strings")
    layer_view.lua       layer list, and the layer settings window
    layer_control.lua    layer actions (group "layer")
tests/                   see Testing
```

## How work flows

GUI and input handlers never plan, draw or build. They change data and say what
changed:

- `state.changed(i)`: the selected drawing's curve or preset changed. This bumps
  its `revision`; its plan is redone.
- `state.layers_changed(i)`: the selected preset's layers changed: the same for
  every drawing using it.
- `state.request_redraw(i)`: only the view changed (view settings): every drawing
  is drawn again, from its plan (planned again if it was dropped, see below).
- `state.request_point_redraw(i)`: only the point markers changed (selection).
- `state.request_build(i, mode)`: build the selected drawing once the plan for its
  current revision is ready, after the builds asked for before it.

Draw and Preview (`drawing_control.set_shown`) don't go through these: hiding one
moves its render objects to the trash, showing it draws it from the plan, as above.

Moving a drawing (`mover.lua`, `state.moved`) only adds up how far (`work.shift`)
where the plan can move along: by whole periods of the pattern
(`planner.can_shift`: 2 tiles with rails, twice a checkerboard's squares, a mine
grid's spacing; never with scattered mines). `step_drawing` then moves the plan
(`planner.shift`) and the render objects (`draw.step_shift`), both budgeted,
instead of planning and drawing again. The moved plan is exactly what planning
there gives (`plan_shift.lua` checks it): an unselected drawing drops its plan,
and what's drawn has to fit the next one. Any other move is a new revision. The
setting `move_on_grid` (on by default) keeps moves to whole tiles, by two with
rails, so nearly all of them take the short way.

`jobs.lua` runs every tick and, per player, spends a budget of work units
(`jobs.BUDGET`):

0. **Clear old drawings.** Destroy retired render objects, a budgeted number per
   tick, at most `draw.TRASH_SHARE` of the budget (`draw.step_trash`).
   `draw.delete_sprites` moves whole caches into the trash without looking at
   them, so clearing a 50,000-object preview costs nothing up front.
1. **Step drawings** (`step_drawing`, steps 2 to 4 for one drawing). The selected
   one goes first, then the one the next build waits for, then the queued ones
   (`controller.queue`, those with something left to plan or draw) until the
   budget runs out. One waiting its turn keeps its old picture.
2. **Reset if needed.** On a new revision, once edits have paused for
   `SETTLE_TICKS`, drop the plan and redraw. On a redraw request, retire the
   render objects and redraw the control points (cheap).
   With only the curve shown, a new revision that just moves, turns or uniformly
   scales it (`curve.similarity` against the curve the samples came from: a
   slider, the move tool; a layer change is no move at all) doesn't wait: the
   job's samples are moved, and the drawn curve's lines set on them again
   (`draw.step_move`, budgeted; each line knows the samples it joins; not when
   the curve was drawn from another number of samples, as rounding may have it
   after a move without its plan). That's
   about 6× cheaper per line than drawing it, so the curve follows a dragged
   slider. Edits while a move runs wait for it, and then go as one. Moved
   samples are only for drawing (a scale spaces them out): once a plan is
   needed, or the view is redrawn mid-move, the job is dropped and sampled again.
   A rectangle without a tilt keeps to the map's axes, so for it only a move or
   scale counts.
3. **Draw.** Draw what the planner has produced so far, using at most
   `DRAW_SHARE` of the budget. A layer's 1×1 cells share rectangles along rows
   or columns: a cell next to the end of a run drawn already, in line with it,
   lengthens that run's rectangle (moving a corner takes ~0.5 µs, drawing a
   rectangle ~2.6 µs), so walls and tiles show as stripes. The plan doesn't list
   a row's cells one after another, so only this joins them. Belts share them
   too, with an arrow per `draw.ARROW_RUN` cells along their line. The curve's lines join its samples,
   each at least `draw.CURVE_SEGMENT` apart, and longer (up to
   `draw.STRAIGHT_SEGMENT`) where it runs straight. Once everything is planned,
   runs of the same length side by side are joined into blocks, and those are
   drawn again on the map, without arrows (`preview_on_map`, on by default). A
   player's previews stop at the map setting `bezierio-preview-limit` together
   (100,000 render objects by default; half as many in the world while they're on
   the map too; the status line says so when the selected one is cut short).
4. **Plan.** Advance the planner: only up to the curve samples when just the curve
   is shown; the whole plan when the preview is on or a build is waiting.
5. **Build.** Start the next waiting build (`work.builds`, first come first served)
   when its plan is done, then advance the build job.
6. **Window.** Update the status line (progress) and, once the selected drawing's
   plan is done, the totals (length; items summed by item and quality, per layer
   in the tooltip; bend warnings and pole gaps, with tooltips explaining them).
   Put the widgets in place.

**Any number of drawings.** The selected drawing keeps its plan, for the totals,
the marks and moving it. The others drop theirs once everything they show is
drawn (`release`), and keep only their curve, a box round it (for clicks) and
their render objects, so the tick loop never looks at an idle drawing. Selecting one
plans it again but doesn't draw it again: plans are deterministic, so how far its
drawing got (`work.draw`) still fits the new one. (Unless existing track they looked at
has changed: Signalled crossings, below.)

Heavy work is never done in a single tick. Every job is plain data in
`storage.controllers[i]` (`work`, and each drawing's `work`): no closures or
coroutines. So jobs survive save/load and run identically on every multiplayer
peer. Costs per operation
are in each module's `COST` table, and the budget counts work units, not time,
which keeps it deterministic. The planner's costs (`plan/common.lua`) are in
proportion to measured time, so a faster operation needs a lower cost before it
plans in fewer ticks. The curve, the control points with their lines,
and the warning marks are drawn once per render mode (`draw.render_modes`: the
world, and the map unless the player's `draw_on_map` setting is off, since no
mode does both), so they cost that many times as much. On the map, the curve's
and the points' sizes (widths, radii, dashes, label scale) are multiplied by the
view setting `map_scale` (`draw_each_mode`), so they stay visible zoomed out.

The budget is the map setting `bezierio-work-budget` (default 1000). Measured
with the `bench` scenario:
- one unit is about 2.5–3 µs, whether planning, drawing or building;
- the default costs roughly 2.5–3 ms per tick per player;
- the 1,250-tile, 23k-placement test curve plans and previews in ~165 ticks
  (3,800 render objects with the map's, 1,700 of them the preview in the world) and
  builds in ~125.

After changing costs or the planner, rerun the bench and keep the units balanced.

The `bench-drawings` scenario does the same for many drawings: 1,000 curves, 62
tiles long, in 20 folders, importing, drawing, selecting, one preset edit
reaching 500 of them. Measured:
- they take 81,000 render objects (14,500 fewer without the previews on the map) and about 1,500 ticks (25 s) to draw the first
  time;
- a click on one takes 7 ms, letting go or selecting from the list 5 ms;
- rebuilding the manager's list takes 30 to 80 ms with every row showing, and
  happens only when the tree changes; closed folders' rows cost nothing.

The map editor starts with ticks paused, and then nothing happens. Unpause it
when testing.

## Storage

The shape is documented at the top of [scripts/state.lua](../scripts/state.lua):

```
storage.schema_version
storage.controllers[player_index]
    ui        preset_index (the selected drawing's), drawing (the selected one's id; nil: the draft),
              node, preset_node (the marked rows of the drawing and the preset manager),
              grab, mover (a curve being dragged, a folder's handle: mover.lua), selected_point, selected_layer, widget,
              preset_mode, pointer_mode, narrow, pinned,
              editing {idx, backup, new, revision} (the layer settings window is open),
              reopen_main (give the main window back its place as the opened GUI next tick)
    nodes     {[id] = Folder | Drawing} (1: the root folder), next_node (the next id)
              folder:  {id, name, parent, children = {ids}, draw, preview, collapsed}
              drawing: {id, name, parent, draw, preview, curve, preset, surface,
                        revision (bumped on curve / layer changes; changed_tick: when),
                        redraw, queued, box, trail (the Freehand strokes kept on show),
                        work = {revision, plan (PlannerJob), draw (progress)}}
    draft     a drawing not in nodes yet: what the pointer starts while none is selected
    queue     ids of unselected drawings with something left to plan or draw
    presets   {{id, parent, name, description, layers = {[k] = Layer}, hidden, follow_rails, smoothing}}     (layer k: … -1, 0, 1 …):
              the presets of preset_nodes, in the tree's order (presets.lua: sync);
              follow_rails and its smoothing: see Follow the rails (nil: off, as in every preset from before it)
    preset_nodes  {[id] = Folder | Preset} (1: the root folder), next_preset_node
              folder:  {id, name, parent, children = {ids}, hidden, collapsed}
    builtin_folder  the id of the folder of built-in presets this player was given (nil: not yet)
    showcase_given  {[version] = true}: the releases whose showcase presets they were given
    view      colours (names from palette.NAMED), curve_width, preview_opacity
    settings  the player's other settings, only where changed (state.SETTING_DEFAULTS)
    redraw_points   the point markers need redrawing
    work      jobs: builds = {{id, mode}, ...} (waiting), build (BuildJob or BlueprintJob),
              highlight, book, widget, and what the window shows
storage.sprites[player_index]   LuaRenderObjects: drawings[id] = {curve, preview}, control_points,
                                widget, highlight_<kind>; trash: retired caches (arrays), emptied from the end
storage.in_editor               someone is in the map editor (build/undo.lua listens for undos then)
storage.item_filter             ItemPrototypeFilter for the layer pickers
storage.rebuild_needed          set by migrations: rebuild derived data on next access
```

A drawing's `curve` is
    {kind, points = {{x, y}, ...}, closed, handles = {circle, ellipse, arc}, reversed = {[kind] = true},
     options = {[kind] = {name = value}} (only values other than the defaults; none: nil),
     definitions = {[kind] = {tab, values = {[tab] = {name = value}}}} (curve/tabs.lua; none: the first tab, from the handles)}

Always go through the `state` accessors. `state.drawing(i)` always gives a drawing,
the selected one or the draft, and `state.curve(i)` its curve, so the code that
edits a curve doesn't care which. `drawing.preset` is the preset's own table and
`drawing.surface` the LuaSurface (`storage` keeps shared references), so
reordering presets or deleting a surface needs no bookkeeping; `parent` and
`children` are ids.

Upgrades follow the game's [migration
mechanism](https://lua-api.factorio.com/latest/auxiliary/migrations.html): Lua files
in `migrations/`. The game runs each file once per save, in byte-wise file name
order, when a save is loaded. It also runs all of them when the mod is added to a
save or a new game starts, right after `on_init`. Hence:

- each file acts only when `storage.schema_version` is its starting version, and
  sets the next one, so it does nothing on current data;
- files use only `storage`, `game`, `rendering` and `prototypes`, never the mod's
  modules: a migration must keep doing what it did when it was written;
- derived data (jobs, drawings, the item filter, settings added later) isn't
  migrated. `state.on_configuration_changed` rebuilds it. The game doesn't raise
  `on_configuration_changed` when it only applied migrations (seen in 2.1.24 with
  the mod version unchanged), so migrations set `storage.rebuild_needed` and the
  first tick or event does the rebuild (`state.ensure_rebuilt`). The map editor
  starts paused, so a GUI event may come first.

Files: `0.2.0.lua` discards 0.1.x data (no `schema_version`); 0.2 development
saves (an older schema) are reset by `on_configuration_changed`. `0.2.4.lua`
(schema 9 -> 10) turns lamp layers' named colours into RGB values (`color = "rgb"`,
`color_red` / `color_green` / `color_blue`, 0..255; the lamp's own colour becomes
white), and their rainbow into the cyclic colormap `rainbow` (`color = "cyclic"`,
`cyclic_colormap`; `rainbow_length` becomes `cycle_length`). `0.4.0.lua` (schema
10 -> 11) turns the one curve, its toggles, the selected preset and the player's
surface into "Drawing 1" (with its Freehand strokes), or into the draft when it has no points. `0.4.0b.lua`
(schema 11 -> 12) puts the presets in a tree, side by side; a file of its own
because play-test saves had run `0.4.0.lua` already. Name later ones
after the mod version that introduces them. Names sort byte-wise, so `0.10.0.lua`
would run before `0.9.0.lua`: once versions get there, rename or pad accordingly.

**Keep derived data out of storage.** Anything computed from the mod's code and
the prototypes (the item picker filter, layer values like sizes and wire reach)
is recomputed instead of stored: the filter is a per-session cache
(`state.layer_items`), and layers are refreshed (`state.refresh_layers`) on
configuration changes and before every plan. Otherwise a code update without a
migration leaves saves with stale data: a save from before belts existed didn't
offer them in the picker. The layer settings pickers offer only what the player's
force has unlocked (`unlocks.lua`: an enabled recipe makes it, or no recipe does),
plus the item the layer already holds; that is worked out from the force each time
the window is built, and the open window's pickers are updated on research events.

**Changing the layout:**
1. Bump `state.SCHEMA_VERSION`.
2. Add a migration file that upgrades from the previous version, sets the new one
   and sets `storage.rebuild_needed = true`.
3. Add cases to `tests/unit/migrations.lua` (it runs the files the way the game
   does), and update the fixture in `tests/bezierio-migration-fixture` if it
   helps.

Data from a newer version of the mod is discarded (on_configuration_changed).

## Drawings

A drawing is a curve on a surface, with the preset it's built with and its own
Draw and Preview toggles (`drawings.lua`; the tree itself: `tree.lua`, shared with
the presets). Folders hold drawings and folders; a
folder's toggles hide everything in it, and what's in it keeps its own
(`drawings.shown`).

One drawing is selected, and the window, the pointer and the builds act on it.
With none selected they act on the draft, a blank drawing which `state.changed`
puts in the tree (`drawings.adopt`), in the folder marked in the manager, once its
curve has a point. It starts with Draw on and the last drawing's preset, curve
type and Preview.

- **Presets.** Editing a preset changes every drawing using it. Choosing another
  one changes the selected drawing. A preset another drawing uses can't be deleted
  (`drawings.keeps_preset`), nor a folder with one in it.
- **Surfaces.** A drawing stays on the surface it was drawn on, and only those on
  the player's surface can be selected. Going to another surface lets go of it
  (`on_player_changed_surface`, raised only after the script that teleports ends).
  When a surface is deleted its drawings stay in the list, to copy or export.
  Copies and imports go on the player's surface, at the same coordinates.
- **Clicks on a curve** (`drawings.hit`): the drawings on the surface whose curve
  is shown, first by their box, then by distance to the curve sampled every
  `HIT_STEP` tiles. The nearest within the pick radius counts.
- **Drawings that cross** don't know about each other: whichever is built second
  meets the first as it meets any other building.

**Widgets** (`widgets.lua`): a row of icons beside the selected drawing while the
player holds the pointer: Move, Draw, Preview, the three builds, Blueprint. A click
on one runs the window button's handler; Move is also dragged, and takes the whole
curve along. They go next to the last click on the
drawing, or its end when it was selected in the manager, across the way the curve
runs there, so they aren't under the next click along it. They keep their size on
screen: the panel is placed again whenever `player.zoom` changes. The game doesn't
report hovering over render objects, so they have no tooltips.

The icons are texts holding an image (`draw_text`, `[img=…]`), not sprites: lines
and filled rectangles cover every sprite, whatever its render layer, so a preview
would hide them. Texts, lines and rectangles are drawn in the order they were
made, or brought to the front (`bring_to_front`).

**Moving a folder.** The drawing manager's Move button (`ui.mover`) shows a handle
in the middle of the marked row's drawings on this surface, hidden ones too:
dragged, or clicked and then the place clicked, it moves them all. A right click
takes it away. Drags need the pencil, whose drag events the game may drop in
multiplayer; clicking works either way.

**Export strings** hold a node with everything in it and the presets used:
`{format = "bezierio-drawings", version, presets, nodes}`. A preset with the same
layers as one the player has isn't added again. When the others don't fit under
`MAX_PRESETS`, or any part can't be read, nothing is imported.

**Blueprint books** (`preset_book.new_drawings_job`): a blueprint of everything each
drawing builds, with the usual curve and preset tag, folders as books in the book.
Its blueprints are written one by one into a script inventory (`job.items`,
destroyed at the end) and put together in the last step. Import reads the book
into the same data as a string's, so both go through `drawings.from_data`. A book
doesn't hold the toggles: those drawings come in with Draw on and Preview off.

## Curves

A curve is a list of control points and a `closed` flag. It is drawn as a
Catmull-Rom spline (`curve/catmull_rom.lua`):

- it passes through every point;
- each point only bends the curve between its neighbours;
- by default centripetal (alpha 0.5), which never forms cusps or loops within a
  segment. Its option `alpha` (under the point list) makes it uniform (0) or
  chordal (1), or anything between.

Open curves get reflected end neighbours, so they start and end exactly on the
first and last points. Closed curves wrap around. Consecutive duplicate points are
dropped before sampling. The sampler is resumable, one piece of a segment at a time.

The pointer (`custom_input.lua`) edits the list. One point can be selected
(`ui.selected_point`, also from the point list in the window). A left-click does
the first of these that applies:
- on a widget: presses it;
- on a point (within `PICK_RADIUS`): selects it;
- with a point selected: moves it there (it stays selected);
- with a shape begun: sets its next step (see Definitions);
- on another drawing's curve: selects that drawing;
- otherwise: appends a point.

The other clicks:
- shift + left-click inserts a point where `curve.insertion_index` says: into the
  segment passing nearest the click (16 evaluations per segment), or before the
  first / after the last point when the click lies beyond an end of an open curve.
  The new point is selected;
- right-click deselects, or removes the point under the cursor, or else lets go of
  the drawing: the next click starts a new one;
- alt + mouse wheel selects the next / previous point.

In Freehand, the pencil's clicks only select another drawing or let go of this
one. A press that selected a drawing or pressed a widget is remembered
(`ui.consumed`), and a drag starting there is ignored: otherwise the mouse moving
a little during the click would draw a stroke over the drawing just selected.

Changing the selection only redraws the point markers, not the preview. The
reverse button flips the active kind's direction (see Curve kinds); the
points stay as they are.

**Curve kinds.** `curve.kind` is `"catmull_rom"` (the spline through
`curve.points`) or a shape: `"circle"`, `"ellipse"`, `"arc"`, `"rectangle"`,
`"polygon"`, `"spiral"` or `"wave"`, defined by the handles in
`curve.handles[kind]` (`shapes.HANDLES`; see `curve/shapes.lua` for what each
handle means). Each kind keeps its own points (a kind's list is made when it is
first used, so a new kind needs no migration). The spline's points are edited
with the functions in `curve.lua` (append, set_point, remove, insert,
point_near, ...); a shape's handles are derived from its definition (see
Definitions), which the pointer and the window edit instead. Moving a shape
moves its definition's points; move mode puts its centre (a first handle named
`center`, `shapes.moves_whole`) where you click, and a wave, which has no centre,
by the middle of its handles. Shapes are sampled exactly from their parameters, so no
control-point approximation is involved. `shapes.describe` gives one of four
forms: an ellipse (circle, ellipse, arc), a path of lines and arcs at unit speed
(rectangle, polygon: a convex polygon with its sides pulled in by the corner
radius, joined by arcs round the pulled-in corners), a spiral or a wave. Each has a `speed` (an upper
bound on the distance per unit of t), from which the sampler picks its step, and
a path has `breaks` (its corners), which get a sample each. Loops end on exactly
their first sample, as the planner expects. Handles that are only partly used
have their effect snapped or projected (the polygon's next vertex to 360°/n, the
wave's crest to whole half waves between start and end, the spiral's end to the
turn passing nearest). A rounding handle (rectangle, polygon) counts by its
distance from the nearest side's line; the nearest side is the one whose segment
is nearest, so a handle outside counts from the side it is beside. `curve.reversed[kind]` makes that kind run
the other way, for the spline too: its points keep their order and numbers, and
it is sampled backwards (a loop keeps its seam at P1). Move
mode (`ui.pointer_mode = "move"`) makes clicks move `curve_lib.center` to the
click: a shape's centre, or the middle of the spline's bounding box.

**Definitions** (`curve/definitions.lua`, `curve/tabs.lua`). Shapes are defined
in tabs of the curve section (no tabs for a kind with one definition), each a
tool of its own, built step by step (in order; the numbers in brackets start set):

| kind / tab | steps | settings |
|---|---|---|
| circle / Radius | centre; radius (a point on it: it starts there) | |
| ellipse / Axes | centre; A (its end: also the tilt); B (the distance across A) | tilt |
| ellipse / Eccentricity | centre; semi-major (its end: also the tilt); eccentricity (a point it passes through) | tilt |
| ellipse / Foci | focus 1; focus 2; semi-major (a point it passes through) | |
| arc / Angles | centre; radius (the start: also the start angle); sweep (the end's direction) | |
| arc / Chord | start; end; bulge (a point it passes through; positive: left of start -> end, clockwise; negative: counter-clockwise) | |
| rectangle / Size | centre; corner (width and height along the tilt) | tilt (0), corner radius (0) |
| rectangle / Corners | corner 1; corner 2 | tilt (0), corner radius (0) |
| polygon / Regular | centre; vertex (circumradius, rotation) | sides (6), corner radius (0); inradius and side length are the circumradius typed another way |
| spiral / Turns | centre; start (inner radius, start angle); gap; end (the turns) | |
| spiral / Radii | centre; start; outer radius | turns (3) |
| wave / Ends | start; end; amplitude (the first crest: its side is the sign) | half waves (4) |
| wave / Heading | start; heading and length (the end); amplitude | half waves (4) |

Each tab keeps its own values in `curve.definitions[kind].values[tab]`, any of
them unset, and keeps them even when they make no shape. While a tab is the
active one, the kind's handles are derived from it (`tabs.refresh`:
`to_handles`, or none while a step is unset or the values make no shape, so
nothing is drawn or planned). A definition
has `params` (rows: points and sliders; `start`: a setting's starting value),
`steps` (`sets`: the params a step sets; `ref`: the point it's measured from;
`click(v, p, o)`: the values a click sets, nil: ignored; `marker`: the handle
it lands on), `hidden` values the steps imply (orientation: the circle's start,
the ellipse's width side, ...; fallbacks when unset), `to_handles(v, o)`
(handles, or nil and a `bezierio-no-shape` reason; the Chord tab also returns the
direction option), `from_handles(h, o)`, and optionally `changed` (the polygon's
three sizes, the Corners tab's tilt turning the corners about their middle) and
`on_option` (ticking the arc's direction flips the Chord tab's bulge). A value
changed changes only itself (rotations turn the shape without resizing it).
Values typed into a box can go past the slider's ends (the slider stretches),
within the param's `lo` / `hi`; nothing is clamped to make a shape fit.

The tab asks for its first unset step (`bezierio-step.<tab>-<step>`), or says why
there is no shape. The pointer (`custom_input`) works as on the spline's
points: a click on a marker picks its step (also its button, `step_select_<i>`)
unless a step waits to be set and none is picked (its click may land beside a
marker: a spiral's start at its centre), else sets the step picked (it stays
picked, as a selected point does), else the next one unset; right-click unpicks,
else unsets the step under the cursor. The markers (`tabs.markers`)
are drawn with their `bezierio-param-short.<step>` labels and a dashed line from
the point they're measured from. Switching tabs (`tabs.switch`) with the
player's `carry_shape` setting on fills the new tab from the shape, if there is
one; otherwise the new tab keeps its own values. Moving the curve moves the tab's points (`tabs.translate`);
clear empties the tab; export strings carry the kind's tab and values (an
import without them: the first tab, filled from the handles). Only the chosen tab's contents are built; a
slider being dragged is left alone while the rest of the tab follows
(`sync_definition`).

**Options** (`definitions.OPTIONS`) hold what handles can't: the spline's
`alpha`, the arc's `counterclockwise`, the spiral's `spiral-type` (Archimedean, or
logarithmic: the gap handle gives the first turn's gap, the next ones grow in
proportion) and `counterclockwise`. They're shown under every tab of their kind, stored in
`curve.options[kind]` only when not the default (`curve_lib.set_option`, checked
by `definitions.check_option`), and exported with the kind (an import keeps only
the ones it knows, with values that fit). `shapes.describe` and the sampler take
them (`curve_lib.options(curve)`, defaults filled in).

**Optional handles.** `shapes.REQUIRED[kind]` handles draw a shape; the rest of
`HANDLES[kind]` are optional. The rectangle's fourth, `tilt` (set from the tabs'
tilt), turns it (only its direction counts; the corner
is measured along the tilt). Rectangles from before have three handles and stay
axis-aligned.

## Layer types

A layer type is one file in `scripts/layers/`, listed in `TYPE_FILES` in
`registry.lua`. It declares:

- `entity_types` (or `tile = true`): which picked items select this type;
- `placement`:
  - `"band"`: fills its band (walls, tiles);
  - `"spaced"`: entities every `spacing` tiles along the band's middle;
  - `"rail"`: track fitted to the band's middle (see Rails below);
  - `"unsupported"`: shown, but skipped when building;
  - `"none"`: builds nothing (empty);
- `output` (`"entity"` or `"tile"`) and `priority` (higher claims contested cells
  first);
- `fields`: editable settings. The GUI builds its controls from these:
  - `widget`: `"slider"` (min/max as numbers or functions of the layer; only one
    value possible: the value shown, no slider; optional
    word labels), `"checkbox"`, `"choice"` (a drop-down of `options`, labels from
    `label_prefix`), `"item"` (an item picker with `item_filters`, narrowed to what the force has
    unlocked and to what `valid(layer, value)` accepts, which also refuses
    anything else picked, e.g. ammo the turret doesn't fire) or
    `"targets"` (a list of entity pickers, at most `registry.MAX_TARGETS`: turret
    targeting priorities, carried to ghosts, built turrets and blueprints as
    `priority-list` / `ignore-unprioritised`), or `"swatch"` (display only, stores
    nothing: a row of flat colour bars from `colors(layer)`, redrawn as sliders
    move; the lamp colour preview);
  - `default`, `visible_if(layer)` (hide when irrelevant, e.g. facing for turrets
    that turn all the way round), `disabled_by` (a checkbox that makes it moot);
- every layer with an item can be placed or not: the build toggle in its row of
  the layer list (`place`, `registry.place_field`, stored only when false; the
  eye next to it is `preview`, the drawing only). The planner swaps a layer that
  isn't placed for an empty stand-in of the same width (`stage_bands`), so the
  layers outside it don't move;
- `init(layer, prototype)` for derived values (e.g. pole wire reach, a turret's
  range (spacing goes up to twice it: `common.turret_spacing`; quality's
  `range_multiplier` in, research bonuses not), turn range and ammo categories
  (artillery: `ammo_stack_limit` shells a slot, though they stack to 1), a
  lightning attractor's range: all taken for
  the layer's quality, so they grow with it), and `thickness(layer)` if the band width isn't
  the footprint size;
- band layers: `keep(layer, x, y)` instead of the checkerboard (land mine density:
  a fixed per-cell hash, exact in both integers and doubles), and `join_corners`
  (walls, without a checkerboard: see the joins stage);
- spaced layers: `decorate(layer, entity, info)` adds `direction`, `color` or
  `ammo` to a planned entity. `info.outward` is the normal on the layer's side
  (layer 0: layer 1's side), `info.arc` the distance along the curve. Non-square
  turrets keep to 4 directions and are shifted onto their own grid inside the
  square the planner reserved.
- `upgrade(entry)`: an imported layer (export strings, blueprints) in an older
  form, in the current one, before it's checked (`presets.from_data`; lamps: the
  named colours and the rainbow from before 0.2.4). Saves are converted by
  migrations instead.

Spaced layers can also have `wants_feed(layer)`, `can_attach(layer, entity,
ctx)` and `attach(layer, entity, ctx)`: turrets with a feed (`build/feeds.lua`).
Their spot search only takes spots where the feed fits (falling back to a plain
spot, counted in `plan.unfed`). Then `attach` adds the feed through a
`FeedContext`, which sees the belt and pipe cells the paths stage made:
- an inserter in a free cell beside the turret, turned so its drop (the inserter
  prototype's `inserter_drop_position`) lands in the turret and its pickup on a
  belt. An inserter's direction is its pickup side. "In the turret" means the
  tile under the drop position overlaps the turret's collision box
  (`layer.turret_box`, facing north) turned with the turret, 45° steps included
  (`feeds.box_over_tile`, a separating-axis test). That matched the game on every
  one of about 1,800 inserters around railguns in all 8 facings (`drop_target`).
  The turret's square isn't enough: a 3x5 railgun leaves strips of it empty, and
  its corners too when facing diagonally. On a 45° stretch a diagonal railgun's
  back stays two or three cells from the belt beyond the pole band, out of a
  straight inserter's reach, so many of those are unfed;
- a pipe stub of up to `MAX_STUB` cells from one of the turret's fluid
  connections to a pipe line, touching no other pipe line. Connections facing
  straight are the prototype's north ones rotated. Facing diagonally, each north
  connection is turned 45° and rounded to the grid, and points along whichever
  straight direction beside the turned one leads out of the turret's square. That
  matches the game for the flamethrower (a reference blueprint and a probe of
  `get_fluid_box_pipe_connections`).

**Gates** are decided when building, as they depend on the world: a wall cell
(`entity.gate`, from the wall layer's *Gates on rails*) with a straight rail
under it becomes a gate. The gate is turned whichever way the game allows over
that rail, checked with `manual_ghost` and not forced, because a forced check
refuses gates over rails. Super force doesn't clear rails for such walls.
The other way round, a planned straight rail facing north/south/east/west
(`entity.gate` and `entity.track`, from the rail layer's *Gates in walls*) swaps your walls
under it for gates turned across it (ghost: walls marked for deconstruction and
gate ghosts; instant: replaced). Rails only go over other layers' walls this way;
the planner keeps planned walls off the track's cells.

The outputs and the blueprint writer carry `direction`, `color`, `always_on` and
`auto_targeting` (as `artillery_auto_targeting`; only when off, the game's default being on)
into the entity (a lamp ghost keeps a colour only when given at creation, and
doesn't report it back), and `ammo` as
an insert plan (ghost, blueprint) or by inserting it (instant). `plan.links` holds
wires that aren't pole chains (land mines: each to the nearest of the layer's last
`LINK_WINDOW` mines within reach), wired after the chains.

Layers are plain data. They name prototypes rather than holding them, so saves
survive mods changing prototypes. `layer.preview == false` hides a layer in the
preview only (a view flag: toggling it redraws without replanning, and presets
don't export it). Picking another item for a layer makes a fresh layer and then
`registry.carry_over` keeps every setting the new type also has (same field name),
clamped to the new range, plus the offset.

## How the planner works (`scripts/build/planner.lua`, `plan/`, `geometry.lua`)

1. **Sample** the curve so that no step exceeds 0.25 tiles. Each sample gets a
   tangent `t`, a normal `n` (to the right of the travel direction) and
   `w = |n.x| + |n.y|`.
2. **Distances are in grid units**: `u = d / w`. `w` is the width of one grid cell
   projected onto the normal, so a band 1 unit wide is a 4-connected staircase on
   diagonals. Walls never join only at corners.
3. **Layers become bands** `[lo, hi)` of `u`. Layer 0 is centred; ±k stack
   outward, each starting `offset` after the previous one. The width comes from
   the layer type. A tile layer with *Under entities* (`registry.is_underlay`)
   takes no room: the next layer out starts where it starts.
4. **Rasterize**: sweep cells near the curve and compute each cell centre's `u`.
   - Exact nearest sample via a spatial hash. Where the curve passes near itself,
     the branch with the smallest |u| wins (of equal ones, the earlier sample).
   - Most cells skip that search (`geometry.grid_distance_near`, the same answer):
     when the samples around the probing one are a single stretch of the curve that
     bends gently compared with the cell's distance, the distance falls to one
     minimum along it, so walking from the probing sample finds the nearest, and the
     foot points are its neighbours. Per bucket of the index, the stretch and its
     sharpest bend are counted once (`job.reach`). `tests/unit/geometry.lua` checks
     it against the full search on every cell.
   - `u` is quantized to 1/1024 so exact ties on rational slopes fall
     deterministically into one band.
   - Each cell gets at most one band, so layers never overlap. Underlay bands are
     the exception: a cell also gets the first underlay containing it, unless its
     own band placed a tile there.
   - Band layers emit placements as cells are classified, in order along the
     curve: a cell whose own frame is more than `raster.AHEAD` frames ahead of the
     probing one (a later stretch passing near, like a tight spiral's next turn)
     waits in `job.waiting` until the sweep reaches that frame, so the preview
     doesn't draw the next turn's walls early.
   - Open curves also get a few probes past each end (`END_PROBE_STEP`): cells
     count as beside the curve up to half a grid unit past its end, and no probe
     across the end frame may cross them.
5. **Tight bends**: a stage measures curvature (the turn of the tangent between
   neighbouring samples). Where a bend is tighter than the outermost layer on its
   inside, it records a warning position (`plan.warnings`); the preview marks
   them.
6. **Spaced layers** walk their band's centre line by arc length, in priority
   order.
   - Each placement tries the 4 nearest grid-aligned positions, then the same
     with the target shifted up to ±2 tiles along the curve.
   - It is skipped only if all of those are taken.
   - On a closed curve, a spot in the loop's second half within half a spacing
     of the first entity is left out, so the seam gets 0.5 to 1.5 spacings instead
     of an entity next to the first one (`walk.first`, `walk.centre`).
   - Non-square entities (a 2x3 flamethrower, modded ones) are moved onto their
     own grid within the reserved square (`common.fit_footprint`: an even side
     needs a whole-number centre, an odd one a half).
   - **Pole layers** (with `wire_distance`) also form a chain (`plan.chains`, in
     order along the curve). If the next pole would be out of wire reach of the
     previous one, poles are inserted in between, halving the gap recursively;
     closed curves also close the chain.
   - **By track that's on the map** (`job.there`, only if a rail layer reads the map):
     spaced entities and turret feeds keep off its rails and the signals that stay
     (`rail_graph.on_track`), and poles look for a spot up to half their reach along the
     curve, as a junction's turns leave little room. Nothing else on the map is looked at.
   - Gaps that can't be bridged because there's no room are counted in
     `plan.gaps` and reported.
   - **Smart pole layers** (`smart_poles.lua`) ignore the spacing. A consumer's
     footprint is checked per axis (`smart_poles.footprint`: a pump's own, a
     non-square turret's or modded entity's turned the way it's placed, square
     when facing diagonally; a turret's inserter or pipe stub its own size, not
     the turret's); planning the layout still treats it as a square. After the greedy
     walk, a refine pass drops poles nothing needs (neighbours in reach, every
     consumer they power powered by another pole too; an open line's end pole if
     the next is within a third of the reach) and slides the rest towards the middle
     between their neighbours as far as reach and the consumers only they power
     allow. The greedy walk alone leaves a pole at full reach followed by one a
     couple of tiles on when a consumer can only be powered from a short stretch. They build the
     band's centre line with arc lengths, project every powered entity in the
     plan onto it, then walk greedily. Each next pole is the farthest free spot
     (tried every 0.5 tiles back from the wire reach) that is in reach of the
     previous pole and powers the first unpowered entity plus every unpowered one
     before the spot. If no spot can, that entity is given up on. At the end,
     entities still outside every pole's supply area are counted in
     `plan.unpowered`, in a phase of its own (`count`): the poles are put in
     buckets of `BUCKET` tiles square, and each consumer looks only at the
     buckets its pole reach touches, a budgeted number per step. (Checking every
     consumer against every pole in one call took 0.45 s at 8,000 tiles.) Spaced entities record the sample they were placed at
     (`frame`), so projection doesn't jump to another stretch where the curve
     crosses itself. Pole layers run last (lowest priority), so every consumer is
     already planned. From the first pole until refining is done,
     `plan.draft_from` marks where the line's poles start in `plan.entities`: the
     preview draws only what comes before it, since refining moves, drops and
     rewrites those poles.

**Path layers** (belts, pipes; `build/paths.lua`). Each line is a one-cell
sub-band of the layer's band (`lines` of them, `line_gap` empty cells between).
The rasterizer collects each line's cells with the curve sample they belong to
(`grid_distance` returns it), and a `paths` stage (between rasterize and spaced)
builds the lines, a budgeted amount per step (the setup files the lines' cells a
number at a time; each line's progress is kept in its `path_queue` item):
- `paths.step_segments` (resumable; `paths.segments` runs it in one go) drops
  repeated cells, sorts them along the curve with a merge sort that can stop
  anywhere, then orders them by walking from neighbour to neighbour,
  preferring the way that continues along the curve over a dead end (a spur
  at a bend) and refusing neighbours from another stretch of a curve that comes
  back near itself. It steps diagonally only when it must.
- Lines are routed (segments + corners) for every line first, and only then made
  into entities. A belt line may take a corner from another line of its layer
  (preferring a free cell); the cell is locked to it and the other line is routed
  again (`MAX_REROUTES`), so no corner can appear in front of a belt that already
  chose its direction. On a closed curve, distances along the curve are measured
  around the loop, and a loop whose ends meet diagonally is closed through a corner.
  Pieces shorter than `MIN_SCRAP` beside a long stretch are dropped.
- `paths.join_corners` (a segment per call) fills a diagonal step with a corner cell. Bands get
  squeezed on the inside of bends, so a one-cell line isn't always 4-connected
  there. A corner may be a free cell or, for belts, a cell of a line of the same
  layer not built yet (that line goes round it). Pipe corners must not touch
  another pipe line. A step with no usable corner splits the line.
- `paths.pieces` (a part per call; the part's entities are then added a budgeted
  number at a time) makes the entities: belts point at the next cell (the last
  one straight on or away from other belts, so it never feeds one from the side,
  and line ends hemmed in by belts are dropped). Undergrounds go on straight
  runs, the entrance fed from behind and the exit feeding a cell that continues
  in line, chained for long runs. Pumps (pipes) go every `pump_spacing` cells
  on the next stretch straight enough for a pump with pipe in line at both ends.
  The pump is the layer's `pump` item (the base game's by default, else the
  first by name that fits). It has to fit in the line, which is one cell wide:
  `pipe.lua`'s `pump_length` takes a pump one tile wide, with just two pipe
  connections, the output at the front and the input at the back, both on the
  middle axis, and gives its length along the line (`layer.pump_length`, 2 for
  the base pump). Wider pumps, or ones with offset connections, are refused by
  the picker. The spacing is capped at the pipeline's extent limit less the
  pump's cells: `FluidBox::max_pipeline_extent`, the smallest of the pipe's and its
  underground's, recorded by `data-final-fixes.lua` in the
  `bezierio-pipeline-extent` mod-data because the runtime API doesn't expose it.
  Pumps that run on electricity carry `power` (`layer.pump_power`), so smart
  poles reach them.
Undergrounds and pumps are counted in `plan.extra_counts` for the totals.

**Joins** (a stage between paths and spaced). Walls only connect side by side.
A 1-wide band is an unbroken staircase where the curve runs straight, but off to
the side of a bend the grid distance also changes along the curve, so a side
layer's cells can meet only at a corner (layer 0 never does). For layers with
`join_corners` (walls without a checkerboard), the rasterizer records their cells
in order. Wherever two meet only at a corner, the stage fills one of the two
corner cells with the layer: the free one (no entity, no tile other than an
underlay) whose grid distance is nearest the layer's band. It runs after paths,
so belt and pipe corners are taken first, and before spaced layers, which find
spots around the walls.

**Rails** (`build/rails.lua`, a `rails` stage between bends and rasterize, one
piece per step). The rail layer's band middle is sampled about once a tile into a
line. The fit is a chain of rail ends, from `rail_data.lua`: the game's rail
planner offers three pieces at an end facing one of 16 directions (straight on, or
one direction step either way), each with its other end ("goal") where the next
attaches. The data, the tiles each piece covers and the signal locations at each
end come from `tests/gen-rail-data.sh`, which runs the `rail-data` scenario (a
search over `LuaRailEnd.get_rail_extensions`); rerun it with `space-age
elevated-rails quality` if the game's rails change.
- The fit starts at the line's start snapped to the rail grid. Each step scores
  every sequence of the next `DEPTH` pieces by how far their ends land from the
  line (squared) plus `ANGLE_WEIGHT` × the direction error (squared), and lays
  the first piece of the best. Past the line's ends, distance is to the line
  extended, so the lookahead doesn't bend the track towards the end point.
- Before the fit, `rails.round_line` rounds the line where it bends tighter than
  rails turn (`MAX_CURVATURE`: 22.5° per 5.1-tile curved piece, about 13 tiles of
  radius, measured over `BEND_SPAN` tiles each way). That happens to the middle
  of a band on the inside of a bend tighter than its distance from the curve:
  nearly a corner. The track used to overshoot it and, looking only `DEPTH`
  pieces ahead, find no way back that didn't first lead further away, so it ran
  on straight (70 tiles in a reported railway) before swinging back. Each such
  stretch is replaced by its average over a window of points, twice, the window
  doubled until the rails can follow; the rest of the line stays as it is. So the
  track turns early and cuts inside the corner, away from the layers on the
  other side.
- **Detours:** a fit that ends up off the line anyway (`fit.lost` tiles: a hairpin, a
  corner between long legs), or at the end of a loop without having met its start, takes a
  detour (`step_detour`). The lookahead can't find the way back there: it compares ways of
  equally many pieces, and as a straight piece is 2 tiles and a curved one 5, going
  straight on always looks nearer to the line than turning round. So the track is taken up
  a little (`DETOUR_BACK`, `CLOSE_BACK`) and Dijkstra's search over the rail ends finds the
  cheapest way back, a tile of track costing 1 + its distance from the line squared. A
  way that ends up a whole turn more or less round than the line costs `SPIN` more: it's
  often shorter, but loops over everything. It isn't used at all with room for the tracks
  beside it (`need`), as a fit without comes next. It gives up after `DETOUR_ENDS` ends, or
  when nothing is left within `DETOUR_WIDTH` of the line. A U-turn tries about 2,000 ends,
  two ticks' work.
- *Smoothing* (0 to 6, default 2, also in the built-in railway preset;
  `rails.smoothing`) trades closeness for calm track. Layers from before the
  setting get the default too (`registry.check_fields`). The
  fit at 0 hugs the line, so where the line heads between two of the 16 rail
  directions it turns back and forth every few pieces. Each level lets the track
  stray another half tile from the line at no cost (only distance beyond that
  counts), and charges for every piece that turns another way than the one
  before (straight on, left, right: up to 3 from level 4). Longer runs of one
  direction come out of that, within the same 4-piece lookahead. Tuned on random
  calm curves: level 6 changes its turning about a third as often as 0 and strays
  about 2 tiles on average (0.4 at 0); beyond that it got no smoother. Ends are
  reported only beyond `TOLERANCE` plus 1.5 times the free distance.
- A closed curve ends with a detour from `CLOSE_BACK` points before its end, to meet the
  start end exactly. An open one stops near its end, or where it leaves the line with less
  than `DETOUR_LEFT` of it to go, heading back the other way (a hooked end). Ends further than
  `TOLERANCE` from the line, a fit that stops getting along the line (`STALL`),
  an unclosed loop or a missing ramp down become `plan.warnings`.
- Pieces claim their tiles (`rails.cells`) as `"rail"`, so later layers keep off.
  Each carries `track = {from, to}` (drawn as a line in the preview).
- Signals every `signal_spacing × WAGON` tiles along the track, at the end's
  `out_signal_location` (the side for forward travel; verified in the game),
  or the reversed end's for backward travel. For both ways, the end's
  `in_signal_location` too: with a signal on one side of a stretch, the game takes one
  on the other side only right opposite it. They may stand on
  `"rail"` cells. None goes at either end of a ramp: the game doesn't let a player
  place a signal there, top or foot, even with track on both sides (script
  creation does, so an instant build got one: at the foot, given as elevated,
  it hung in the air beyond the ramp). Such a signal moves on to the next joint.
- Elevated (the elevated-rails mod): pieces are `elevated-*`, claim no tiles and
  signals get `rail_layer = "elevated"` (the outputs pass it to `create_entity`;
  the executor skips ground checks for them). With *Ramps* (open curves only), the
  fit starts with a ramp up and finishes with a ramp down at the last orthogonal
  end it can. If the band bends until too near its end for a ramp to land there,
  the ramp goes down from where the track ends, past the curve's end. Ramps are straight and orthogonal only. `rails.supports` then puts
  supports at joints greedily as far apart as the game lets them carry the track.
  Measured there: a piece is carried when both its ends are within `range - 1` (10)
  of one support, or `ramp_range - 1` (8) of a ramp's top; two supports 20 apart
  carry all the straight track between them, but a piece with each end in reach
  of a different support isn't carried. At the first piece not carried, the
  support goes at the furthest joint ahead that carries it and everything up to
  there. Script and ghost placement don't check this (an instant build or ghosts
  succeed without supports): the `rails` scenario places the planned pieces with
  a player's check instead, and checks that no support could be left out.
  Supports and ramps are wider than the track. A support's collision box turns
  with its 8 directions (d and d + 8 are the same support), so it covers a 4x4
  square around its joint, with the corners cut facing diagonally
  (`rails.support_cells`, measured by the `rail-data` scenario with a probe wall
  filling almost its tile); a ramp is 4 tiles across. The ramps' tiles are claimed
  first, then each support claims its own, at the joint where it would go if
  those tiles are free (of other track, ramps and earlier supports), else at the
  next nearer one, else an earlier one that still carries the piece; a piece no
  support can carry is a warning. An elevated layer's band is that wide (`rails.elevated_width`,
  4), so the layers beside it keep clear of them. Supports are planned before
  the rails, so their ghosts are there when the elevated rail ghosts are placed.
  The preview draws them without an arrow (`arrow = false`): their direction
  only follows the track's.
Rail items per piece come from `items_to_place_this` (curved pieces cost more).

**Follow the rails** (`preset.follow_rails`; the planner's `follow`: its Smoothing, or
nil). Track can't follow the curve exactly, so layers laid out from the curve run into
it, and tracks fitted one by one aren't evenly spaced. With it on, a `guide` stage
(`plan/guide.lua`, in place of `bends`) fits one track along the curve's middle and
makes `job.frames` and `job.index` anew along that, so every later stage lays its layers
out from the track. It does nothing without a rail layer. Off, plans are what they were
(`plan_snapshot.lua`).
- **Square distance:** `u` is then the larger of dx and dy to the track
  (`geometry.square_distance`), not the distance along the normal. The two agree on
  straights. Around bends only the square one is what tracks beside each other keep:
  with the normal's, up to 15% of the tiles of a track 12 tiles out fell outside its
  band. It's a true distance, so layers on the inside of a bend never fold over or
  split. `C.offset_point` is its inverse.
- **Tracks beside the guide** (`rails.parallel`) aren't fitted: they're its pieces shifted
  by the distance D in both x and y, which stay on the rail grid for an even D.
  Stretches facing north, east, south or west get D straight pieces more on the
  outside of a bend, D fewer on the inside. So `bands_of` moves rail layers outward to an
  even distance, and an odd-width layer 0 takes its half tile on the left.
- **Room for the inner tracks:** the guide's fit gets `need`, the furthest track's
  distance on each side. A stretch facing north, east, south or west between two turns
  the same way must have that many straights (`too_soon`), which widens tight bends. When
  that strays too far or doesn't get to the end, the curve is fitted again without
  it, and the better one is used. A track that then has no room is fitted alone
  along its own line, all of it, with a warning at each bend that's too tight.
- **Lost track:** a detour can find no way (some loops folded over themselves). Then
  everything is laid out from the curve after all (`job.follow` is dropped; `job.smoothing`
  keeps the preset's Smoothing for the tracks), so only the track goes astray.
- **Warnings:** the guide's track is compared with the curve as drawn, not as rounded by
  `round_line` for the fit: one warning per stretch further away than the fit's tolerance. With
  those for tracks without room, one per bend (`C.warn_bend`).
- Rail layers with *Place* off count too, so switching one off moves nothing else.
- Signals still take a tile beside the track, in a wall right beside it too.

It plans slower, at the same work per tick: a 1,250-tile curve with four layers, one of
them a rail, took about 520 ticks with it and 230 without (the `bench` stack plus a rail layer).

A finished job keeps only what's read afterwards (`planner.KEEP_WHEN_DONE`:
stage, layers, closed, points for drawing the curve, the plan); the per-cell
working tables would otherwise stay in the save.

Values a layer derives from its prototype (size, wire reach, supply area,
`needs_power` = has an electric energy source) are set by `registry.refresh`, for new
layers and again on every configuration change; layers whose prototype is gone
become empty, and so do layers whose item is gone. An unknown quality becomes
normal. `registry.check_fields` then clamps the numbers into their (possibly
new) ranges (a slider missing from an older layer gets its default) and drops items and priority targets that are gone or no longer
fit; it also runs on new layers after their defaults, and import strings go
through `registry.carry_over`, which rounds and clamps like the sliders and
takes only enemy types as priority targets (`registry.is_target`).

Entity sizes come from the prototype's `tile_width`/`tile_height`. The collision
box is smaller than the footprint; rounding it outward made 1×1 entities 2×2.

Each stage keeps a cursor, so `planner.step(job, budget)` can stop anywhere and
continue next tick. The plan also records the curve length and placements per
layer, for the totals line.

Known geometric limits:
- On the inside of a bend tighter than a side layer's distance from the curve,
  that layer splits (there is no room there).
- A near-cusp can leave small stray pieces.

### Signalled crossings (`rail_graph.lua`, `crossings.lua`, `existing_track.lua`)

With *Signal crossings* on for some rail layer, signals wait until all tracks are laid:
the `signals` stage puts them in a graph with the track on the map, works out the
crossings' signals, then places the regularly spaced ones clear of those.

- **The graph.** A piece is known by its two ends, so a planned piece that's built already
  is the same piece, and building twice changes nothing. A *state* is a piece and the side
  it's left by: a train going through it one way. What crosses what
  (`rail_data.overlaps`) and which tiles beside a piece take no signal of other track
  (`signal_blocks`) come from the game: no distance between centre lines gives the same
  answer. Elevated pieces cross each other like ground ones; ramps cross only what's on
  the ground. A joint has up to four places for a signal each way (`spots`: at the end of
  the rail before it or the start of the next), and a player's may be in any; new ones
  take the first with room, pairs opposite each other.
- **Which way existing track runs** (`travel.lua`): followed up to `REACH` (1,000) tiles
  each way; a signal for one way only closes the other. Track without signals runs both
  ways. The answer goes for the plain track either side too. Following stops after a few
  chunks or some work a step (`known`) and goes on from there in the next (`walks`): in a
  yard this was 150 ms in one tick. 24 lines of 2,200 tiles without a signal add about
  1.6 s of work, spread over ticks.
- **The rules** (`crossings.lua`, stage by stage): `find` the crossing pieces, and the
  signals standing where track goes; `choose` the nearest joint with room before and after
  each crossing; `drop` one of two chain signals (or pairs) on plain track with no room for a
  train between; `blocks`, `useless`: leave out signals with the same block on both sides, as
  another way through the junction without a signal joins them (the game says "Cannot divide
  segments"); `guard`: the signals before such a one become chain signals, and the ones after
  it are exits; `clear` signals the new ones make needless (up to `NEAR` tiles before a crossing, a
  train's length after one; not wired ones or ones guarding another crossing or switch);
  `inside`: signals between two crossing pieces; `finish`: chain or normal. A search that
  finds no room up to `REACH` pieces away, or up to the end of a track with room for a
  train on it, marks the crossing (`unsignalled`).
- **Pairs** stay whole: on track used both ways one signal alone lets trains go only one
  way. Both old ones of a pair name both new ones as stand-ins, and each planned one
  knows its `twin`: the executor builds neither if one of them has no room.
- **Work:** everything that looks at rails nearby counts them (`NEAR_COST`), as a yard has
  hundreds. `choose` looks on from one piece a step.
- **Reading the map** is `existing_track.lua`'s alone: chunk by chunk as the graph gets
  there, only the player's force, ghosts too, what's marked for deconstruction not, what's
  marked for an upgrade as what it will be. A ghost signal doesn't say whether it's on
  elevated track, but a blueprint of it does.
- **The plan** gets signals beside existing track last (`foreign_from`; blueprints stop
  there), `removed_at` and `unsignalled_at`. `track_read` has the chunks read and a hash of
  what was there. So `jobs.lua` plans again when that changed before a build (once),
  doesn't move a plan along near other track, and redraws a drawing selected again if the
  hash isn't the one it was drawn for.
- **The executor** upgrades normal signals to chain signals in every mode, clears trees and
  rocks for signals in every mode (the planner takes such places as free), removes signals
  in the way of track before the entities and the others after them, each only if it's
  still there, unwired, and what stands in for it was built. All in the build's undo items.
- **Room for a signal** is asked with the game's check for blueprints
  (`existing_track.takes_signal`). The one for a player's own building also refuses signals
  that, with those standing so far, lead trains nowhere: which ones depends on the order,
  and halfway through a T-junction there always are some. That check takes signals away from
  any rail too, so the executor also looks for the rail the signal belongs to
  (`signal_fits`): it may have been blocked.

### Connections (`connections.lua`, `turns.lua`)

With *Connect to track* or *Other level* on for some rail layer, the fitted tracks aren't laid until the
`connect` stage has found the turns between them and the track on the map (`plan/track.lua`,
`stage_connect`). It puts them in the same graph, cuts their ends, and adds each turn as a
track of its own with its own direction, so signalling needs no rules for turns. All the
ground is claimed first, then everything is laid, a track or turn at a time. Without a
surface, or a layer that connects, the stage doesn't run.

- **A meeting** is a stretch where a planned track crosses an existing one; crossing
  pieces next to each other are one. For each way both tracks' directions allow
  (`travel.lua`) there is one turn, up to 135°.
- **Finding a turn:** it may leave its first track and join its second at any rail end up
  to `LEG` (40) tiles from the meeting (`legs`), followed the straightest way past
  switches and across a loop's seam. `turns.lua` searches the game's rail pieces for the
  cheapest way from any of the ones to any of the others (A*: length, plus how far from
  the meeting it leaves and joins, plus 4 for each change of side). Sharp turns bend one
  way only: about 270 rail ends are tried for 90°, 2,200 for 135°.
- **What's in the way:** each new piece of a found turn is asked about
  (`existing_track.fits_rail`; signals the signalling will remove, trees and rocks don't
  count). If one doesn't fit, the search starts over and asks about every piece it tries
  (`be_careful`), so it finds a way round if there is one. With none, the place is marked
  (`unconnected_at`, at most one per 10 tiles). A turn that
  touches other track halfway is searched again too (`AVOID`), as trains could change
  there.
- **Left out:** the junctions already there. Track that ends in a switch on both sides and
  turns 45° or more between them is a junction's own turn, not a track to connect to.
  So is one with a single ramp, up to `BUILT` tiles on each side of it (`branches`).
- **Ends.** Within `END` (12) tiles of a track, the new one is cut at the last turn (a
  T-junction). A line that ends before a double line reaches the second track up to `END`
  tiles behind the first. Tracks crossed on the pieces cut off, or up to `END` tiles before
  the cut, are joined the same way (`cut_off`), so one that ends past a double line gets
  both too. Beside a track it joins it (a siding). A loose rail end within `LOOSE` (4)
  tiles, facing it roughly, is joined by a tail instead (`tails`); a track crossed on the
  pieces the tail replaces is marked.
- **Built twice, nothing changes.** On the second plan the first one's turns are on the
  map. A turn is recognised by where it comes from: track trains only get to from planned
  track, until it joins other track, within `BUILT` (70) tiles (stages `leave`, `derive`,
  `mark`). Those aren't met, and a way that exists already (`step_route`) is used as it
  is. On random layouts about 2% still change something the second time. No turn goes to
  a track's last rail end if nothing goes on there: it would lead nowhere, and couldn't be
  recognised.
- **Elevated** track connects to elevated track the same way. Its supports ask the map for
  room (`fits_support`), as there are others already, and maybe track below.
- **Work:** 24 tracks crossed by a double line of 1,000 tiles, 128 turns, take about 180
  ticks, 1.4 a turn.

### Connections between levels (`connections.lua`, `ramps.lua`)

*Other level* (`connect_levels`, only with the Elevated Rails mod) connects track to track it
passes over or under. Meetings, directions, ends and turns that are there work as on one
level, with the planned piece looked at as if it were on the other one (`graph.flipped`).
Legs are longer (`RAMP_LEG`, 60 tiles) and stop at ramps. A piece of a turn knows its own
level (`up`; nil for the ramp).

- **Groups.** A ramp serves a group: sources trains come from and sinks they leave by.
  *Ramp per turn* (`each`) makes a group of every turn. *Shared ramps* (`shared`) makes a
  junction of meetings up to `JOIN` (12) tiles apart, `SPAN` (24) in all, with one group
  down and one up. If a ramp serves only some of a group's turns, the rest try another
  together. If it serves none, each gets one of its own.
- **Finding a ramp** (`ramps.lua`). Ramps stand along the axes only, and a curve to or from
  one is a shape from a list: up to `EACH` (35) or `SHARED` (66) tiles, changing side at most
  once. Every shape from every rail end of a source gives a place where a ramp could start,
  and the same backwards from the sinks. The place that serves the most turns wins, then the
  least track. The shapes are worked out when the mod loads (about 0.1 s). They're the same
  for everyone and never count as work: else a player who joins later would take other steps
  than the rest, and the game would desync.
- **What fits** (`strip_free`, `curve_fits`). A ramp's 4 x 16 strip blocks both levels, for
  track, ramps and supports alike. Its curves touch no other track halfway and don't run
  along any: they'd have joined it before the leg, where the next build doesn't look.
- **Supports** are found with the turn's place (`carry`), as they need room too. So the new
  line's own ones are chosen first (stage `stand`). The game drops the ghost of an elevated
  signal when a support is built right below it at a moment when signals further along make
  the track one-way: layers that connect keep elevated signals off all supports.
- **Rounds.** Ramps take each other's room, so which goes first matters. After placing all
  of them, those left out, or split over several ramps, go first in the next round, up to
  `ROUNDS` (4), or until one is no better. The one with the most turns stays, then the
  fewest ramps. The ramps at an end are placed once only, as where they leave says where the
  track is cut.
- **Built twice:** the turns of a junction that are there are looked up on the junction's
  legs before its ramps are placed (stage `routes`), so the rest get the ramps they need and
  no more. On random layouts under 1% change something the second time.
- **Room:** a double line over a double line gets 8 turns with 8 or 2 ramps. One track
  over 24 that are 4 tiles apart, all one-way, gets 13 of 48 turns with a ramp each, 20 with
  shared ramps, and marks for the rest.
- **Work:** a double line of 1,000 tiles over 24 tracks 40 tiles apart (192 turns) takes about
  1,000 ticks with a ramp each, 5 a turn. With shared ramps it's 3,600: about 130 a junction
  where they're this tight, 55 for one alone. Most of that is matching 2,500 shapes from every
  rail end, which shorter ones would save, but then a double line over a double line gets
  four ramps instead of two. A group's best places (`RampSearch.places`) are kept for later
  rounds. Steps are about 3 ms; a few reach 10 to 17, at other places each run.

## Building (`scripts/build/executor.lua`, `outputs/`)

Three modes, as the game's (FFF-383): **Build** (`normal`) places only where
nothing is in the way (signals clear trees and rocks); **Force build** (`forced`) also removes trees, rocks and
cliffs in the way (marked for deconstruction as ghosts; a cliff only with cliff
explosives) and lays cover tiles; **Super force** (`superforced`) also removes
the player's own and neutral entities in the way.

Cover (`build/cover.lua`, forced modes): an entity needs it where a tile's
collision mask meets its own (water and walls share `water_tile`; ice and
heat-needing entities share `meltable`); a planned floor tile where its item's
`place_as_tile_result` can't go on the tile there. Cover takes up to two layers:
ammoniacal ocean takes an ice platform, which a wall still can't stand on, so
concrete goes on top; rough ice takes concrete directly. At each layer the
choice is the first that can go on what's below (its `condition` / `invert` /
`tile_condition`): the player's `cover_tiles` setting in order, then that tile's
`default_cover_tile` (water: landfill, lava: foundation, ammoniacal ocean: ice
platform, empty space: space platform foundation), then any tile item by its
tile's `order` (stone path, concrete, ... first). Under a planned floor tile only
foundation tiles go. Nothing is named for a planet: modded ones work the same
way. A cover ghost already in the cell is built on. Ghosts: tile ghosts, stacked
(an entity ghost stands on the top one); instant: `set_tiles`, one layer after
the other (concrete on ice platform becomes the game's frozen concrete, the
ocean and the platform hidden below). A force build checks first that nothing
it won't remove is in the way, so a blocked spot isn't left with landfill.
Elevated pieces need none. Rail pieces need it only on the tiles they stand on
(`rails.cover_cells`, from `rail_data.lua`'s `cover`: the game's own minimum,
measured by `tests/gen-rail-data.sh` on water), not the square around a curve.

With ghosts, nothing is placed that the player couldn't place, in any mode: an
entity whose `surface_conditions` the surface doesn't meet (rails need gravity:
none on a space platform) is blocked, and after super force has cleared the way
(marked for deconstruction) the game's placement check must pass, so tiles the
entity can't stand on or another force's buildings still block it (track keeps
going over other track). The map editor and cheat mode skip both. In every mode,
nothing is built where the map isn't generated yet (a curve drawn on the map view
over unexplored land): the game places nothing there, and its tiles can't be read
(`get_tile` gives an invalid tile), so those entities and tiles count as blocked.

The executor walks the plan's tiles, then its entities. For each placement it:

1. builds over what's already there: an entity or ghost of the planned name, of
   the player's force, is turned the planned way and given the planned
   settings in place, at once and for free in every mode, as a player rotating
   it or pasting settings onto it (`turn`, `configure`; counted `updated` and
   reported on a line of its own, or `existing` when nothing changed). Turning:
   anything whose prototype `supports_direction`, except track (signals, supports, and
   rails, which are only taken for the planned one when they're the same piece,
   opposite directions counting as one where the game folds them together); only where
   it keeps its cells (square, or a half turn: a flamethrower). Underground
   belts don't take a direction: they're `rotate`d (in <-> out and the other
   way round, the pair with them), only when that is the planned way; anything
   that doesn't end up the planned way is put back as it was. Settings: a lamp's colour and *Always on*, a turret's targeting
   priorities and *Ignore unlisted targets*, artillery's *Auto targeting*, and its ammo (`reload`): a ghost's
   insert plan; a built turret topped up to the planned count, other ammo
   taken out, at once when building instantly (dropping a request left from a
   ghost build), otherwise asked of the robots with an item request proxy
   (insert and removal plans spread over the stacks with room,
   `insert_plan.lua`; an unchanged request is left as it is). A ghost's colour can't be read or
   changed (2.1 ignores the write), so lamp ghosts carry it in a tag
   (`bezierio_color`, set by `outputs/ghost.lua`); a lamp ghost without the
   planned one is replaced by a new ghost (the old one's removal in the build's
   undo item, as for a ghost super force replaces). What can't be turned so (or another
   force's, facing another way) is in the way: a normal build counts it
   blocked, super force replaces it (the placement check doesn't catch it:
   belts can be placed over belts). A matching ghost is revived by `instant`
   (characters on it moved to the nearest free spot outside it first, as
   `create_entity`'s `move_stuck_players` does: reviving has no such option),
   which then counts the entity as its own and gives it its priorities and
   ammo (dropping the ghost's ammo request). Turning and settings aren't in the
   build's undo item: the game records neither for scripts;
2. runs the placement check;
3. lays cover where needed (forced modes), then handles obstacles: normal =
   none (blocked), forced = trees, rocks and cliffs (cleared first when only they
   fail the check), superforced = own and neutral entities, only where the spot
   is blocked, within the collision box turned
   the planned way (`obstacle_area`; a square for diagonals and track). Super
   force never clears anything the build itself made (`job.own`, by unit
   number), only its own force's ghosts, and nothing of the types in
   `IGNORED_IN_THE_WAY` (characters and corpses, items on the ground, ore,
   robots, effects, proxies: entity types, not names). Track (rails, signals,
   supports) never clears other track: the square searched around a curved
   rail reaches far past it, and rails may cross and overlap. Elevated pieces
   clear nothing on the ground.

The outputs return nil when what they created is already gone (another mod's
`on_built` handler may destroy it), and a build whose surface or force went away
stops (`job.aborted`) without a report.

After the entities, the executor connects each pole chain's consecutive poles
(ghosts or real) with copper wire, plus red and / or green wire as the layer's
*Red wire* / *Green wire* say. Then it wires `plan.links` (land mines). The
blueprint writer walks the wires the same way (`build/wires.lua`).

Every action carries an `undo_index`, so a build spread over many ticks stays
together in the undo stack (`build/undo.lua`). Items are addressed from the top of the
stack, which holds at most 100: once full, a new item drops the oldest and the size
stops growing, so counting can't find the build's items. They are tagged instead
(`bezierio_build` on their first action: the build's id, `#`, and what tells the item from its others) and looked
for from where the newest was last seen, as the player's own actions push it down. To
recognise a new item, the top item gets a `bezierio_seen` tag before an action that
may start one. Ghosts revived by an instant build aren't in them
(`LuaEntity.revive` takes no undo index).

**Spread undo.** The engine undoes an item in one go, about 1.5 µs per action, and a
script can only apply whole items (`LuaUndoRedoStack.undo`, 2.1.28). So a large build
is recorded as several items: up to the player's `undo_items` setting (25 at most, of
their 100), none planned smaller than `undo.MIN_ACTIONS`. Each tick, `undo.notice`
compares the player's stacks with how the last tick left them (`undo.remember`): when
one of the build's items moved from one to the other, they undid it, and that starts a
job (`work.undo`). `undo.step` then undoes one more per tick
while the top item has the build's id. Redo likewise. The rules:
- Undo pressed again takes the next item (faster, no further than the build); redo
  pressed during an undo turns the job round.
- Something of the player's on top ends the job; undoing that and pressing undo
  again goes on with the rest. While building, it makes the build put all the rest in
  its newest item (a new one would land above the player's).
- Builds wait while a job runs, then go on with a new id.
- With the ticks paused (the map editor can), nothing runs per tick: there
  `on_undo_applied` / `on_redo_applied` tell, and all of the build goes at once. They are
  listened to only while someone is in the editor (`storage.in_editor`).
- The map setting `bezierio-spread-undo`, off: one item per build, nothing watched.

What the engine does, checked by `bench-undo` (its `FACT` lines):
- tags are lost when an item moves to the other stack, so they are set again;
- `undo()` skips items with nothing left to undo (their ghosts are gone) and applies
  the next one, which may be the player's own: `undo.step` then puts that back;
- wires between poles in different items come back on redo;
- for the events, every action is copied to each mod that listens. With 407,000 actions
  in one item an undo took 1,040 ms instead of 660, a redo 1,510 instead of 650, whoever
  built it; hence the comparing instead (which costs nothing measurable). In the
  editor that price is still paid.

Measured (407,000 ghosts, 25 items): 590 ms in one tick becomes about 60 ms at
the key press, then 23 ticks of about 35 ms. Placed pipes that all connect are far
slower than the rest, in proportion to their number squared: 20,000 take 3.8 s, 0.3 s
at worst when split.

It then hands off to an output module:
- `ghost` places ghosts and marks obstacles for deconstruction;
- `instant` (map editor or cheat mode) builds real entities, removes obstacles,
  revives matching ghosts and batches tiles into `set_tiles`.

The blueprint writer (`build/blueprint.lua`) is the third, run by `jobs.lua`
in place of the executor. Unless the player's `blueprint_source` setting
is off, the blueprint's first entity carries a `bezierio` tag with the curve and
preset export strings (a description holds at most 500 characters: too few), and
the description a note. **Load from generated blueprint** (`gui/control.lua`) reads the tag
from the held blueprint (cursor item, the active one in a book, or a library
record) and loads both through the import paths (`curve_control.load`,
`preset_control.load`).

A blueprint with track keeps its grid on the 2x2 rail grid: its corner on an even
tile and its size even, a tile bigger each way at most (`rail_grid`). The game
rounds an odd grid size of such a blueprint up (it would no longer snap onto the
preview), and its blueprint window refuses an odd grid position ("Grid position
and blueprint grid position coordinates need to be either all even or all
odd"); the API accepts both. Without track the grid is exactly the build's
size, so copies stamp end to end.

When a plan's warnings are shown (a finished preview, once per plan revision:
`work.marks_revision`) and again after an executor build, `jobs.lua` marks the
plan's unpowered and unfed entities and the loose ends of broken belt lines
(`plan.unpowered_at`, `plan.unfed_at`, `plan.broken_at`, recorded by
`smart_poles.lua`, the feed context and the paths stage: a belt line emitted in
more than one part, or a loop's line that doesn't close, may be broken between
them; mostly same-layer lines squeezed into each other on a bend's inside. Once
every line is made, a break counts when one of its ends is loose: the end
doesn't feed straight into the start of another part, or the start isn't fed by
one. Lines swapping places aren't broken. Only the loose ends are marked, on the
planned belts themselves) with `highlight.lua`: a frame and an icon each, in the world and again on
the map (`render_mode = "chart"`, unless `draw_on_map` is off), drawn a budgeted number
per tick from `work.highlight`, with `time_to_live` from the player's
`highlight_seconds` setting. They live in `storage.sprites[i].highlight_<kind>`,
which a redraw of the preview leaves alone. They belong to the plan whose totals
and warnings are shown: when an edit drops that plan, they are hidden with it
(`highlight.hide_all`). Clicking the warning label toggles them; a kind clicked
off stays off for later plans and builds (`ui.marks_off`) until clicked on again.

Placement is checked with the real entity name and
`build_check_type.manual_ghost, forced = true`. Don't check with
`name = "entity-ghost", inner_name = …`: in 2.1.24 that rejects free spots
west/north of existing walls.

## The window

One column of sections (`gui/layout.lua`): Curve, Layers (presets, the layer
list) and Build. All sections share the column's width (`WIDE_WIDTH`,
`NARROW_WIDTH`). Lists (points, layers) and the build summary sit in sunken panes
(`inside_deep_frame`); buttons in a row are 8 px apart. While planning or building,
the summary pane shows the progress and a bar instead of the summary
(`jobs.lua`, `show_progress`); the summary comes back when it's done. The
progress line names the running build and the next waiting command
(`work.builds`, which wait while a build runs), with a cancel button
that drops them all (`control.cancel_build`; the executor flushes its tile batch
every step, so stopping between ticks loses nothing).

Five more windows, found by `window.find` like the main one (element names are
unique across all of them):

- **Layer settings** (`bezierio_layer_window`, `layer_view.open_settings`): a
  layer's item or settings button opens it, so does a new layer. It becomes
  `player.opened`, and the main window is locked until it closes: its controls
  are greyed out (`window.lock_main`, again after the layer list, point list or
  preset bar is rebuilt meanwhile; it remembers which it disabled, so
  `unlock_main` leaves controls disabled for their own reasons alone), and
  `interactions.handle_event` ignores events from it while `ui.editing` is set.
  (Switching presets then would have sent the edits to the other preset.)
  (`ignored_by_interaction` on the main window would pass clicks through to the
  world, where the pointer acts on them.) Edits apply live; `ui.editing` keeps a copy of the layer from when it
  opened. OK (`accept`) keeps the edits, Cancel or Esc (`on_gui_closed`) puts the
  copy back, or removes a new layer. E, the game's Confirm control (a custom
  input linked to `confirm-gui`, so it follows the player's binding), is OK while
  the window is the opened GUI (`interactions.on_confirm_gui`). The mod hears the
  key before the game, which then closes whatever was open when it was pressed:
  the window is gone by then, so that isn't taken as Cancel, and the main window
  becomes the opened GUI again only next tick (`window.in_key_event`), so the game
  doesn't close that instead. With an item picker's selection popup open, E is
  left to the game (it closes the popup). The API says nothing about that popup,
  so `ui.picking` is set by the left click on a picker and cleared by the next
  event in our windows (picking an item is one); a popup closed with Esc or a
  click outside leaves it set, and the next E only clears it. The popup's title
  ("Set the filter") is the game's `[gui] set-filter`, the same for every picker:
  overriding it in our locale would rename every other picker too. Headless tests
  can't press keys: `dev("confirm_gui")` raises the handler. Moving or deleting layers, switching
  presets, narrowing or closing the main window accept first.
- **Settings** (`bezierio_settings_window`, the gear in the title bar): the view
  settings and the player's other settings, `controller.settings`
  (`state.SETTING_DEFAULTS`, read with `state.setting`: missing ones read as
  their default, so old saves need nothing). They were per-user mod settings
  before.
- **The managers** (`tree_window.lua`) show a tree (`tree.lua`) as rows, indented,
  with their toggles. Clicking a row marks it, and the buttons below the list act on
  the marked row, so a row stays small: new, new folder, rename, copy, delete,
  export and import. A row is moved by its grip (below): dropped on a folder's name it
  goes in the folder, at its end (on the top row: out of all folders), anywhere else
  on a row beside that one (`tree.place`). Deleting a folder with
  something in it takes a second click. New things and imports go in the marked
  folder. `refresh` rebuilds the list when the tree changes; `sync` and
  `sync_toggles` only change the rows concerned. Neither is `player.opened` (no Esc).
- **Row grips** (`row_grip.lua`; the layer list and the managers): press a row's
  grip, hold, and let go on another row. The game has no drag events for rows, and
  no event for letting go of the mouse, so this is told from the hover events. None
  of it is documented; seen in the real client, 2.1:
  - an `empty-widget` raises `on_gui_click` when the button goes down;
  - while it's held only the grip itself raises hover events, so nothing can follow
    the mouse until it's let go;
  - then the element under the mouse raises `on_gui_hover`, and right after it the
    grip `on_gui_leave`, its second in a row (it raised one when the mouse left it).
    After a plain click there is no second one.

  So every part of a row has `raise_hover_events` and says in its tags which row it
  is (`row_grip.target`), and `ui.row_drag` follows the drag (`handle_hover` in
  `interactions.lua`), which calls the group's `drop`. If a game update breaks this,
  nothing else reorders rows: the up and down buttons are gone.
  `LuaGuiElement.drag_target` was tried: with the window as the target, put back at
  every `on_gui_location_changed`, the distance can be read and the rows follow, but
  the whole window shakes.
- **Drawing manager** (`bezierio_drawing_window`, the list button beside the
  drawing's name in the Curve section, wide window only): Draw and Preview per row.
  Clicking a drawing on the player's surface selects it. It isn't locked while a
  layer's settings are open: selecting another drawing accepts the edit, as clicking
  one in the world does.
- **Preset manager** (`bezierio_preset_window`, the list button on the preset
  bar, wide window only): an eye per row. Clicking a shown preset selects it. Its
  actions are the preset group's (`preset_control.lua`), and
  `preset_control.refresh` rebuilds it with the preset bar. Like the main window it
  is locked while a layer's settings are open (`window.LOCKED`: greyed out by
  `lock_main`, its events ignored), since switching presets would drop the edit.

  `hidden` leaves a preset, or all in a folder (`presets.shown`), out of the main
  window's drop-down, which stays a flat list in the tree's order and maps its
  entries to preset indices through `presets.listed`. Hiding the selected
  preset doesn't switch away from it, since that would change the drawing's layers:
  it stays listed until another is selected. One preset is always shown: what holds
  the last shown one can't be hidden, and a delete or move that would leave none
  shown shows the selected one. Export strings leave `hidden` out, so imports are
  shown.

  A preset's export string is what it always was (`bezierio-preset`); a folder's,
  or all of them, is `{format = "bezierio-presets", version, nodes}`, a node being
  a preset's data or `{name, children}`. `presets.import_data` takes either: what
  can't be read, or doesn't fit under `MAX_PRESETS`, is left out.

  A preset's `description` (`MAX_DESCRIPTION` bytes at most) is shown in the tooltip of its
  row and of the preset bar's drop-down, and edited with the name (the bar's pencil).
  It's kept as it's typed: a text box has no `on_gui_confirmed`. nil means it never had
  one, `""` that the player cleared it: `presets.describe_builtin` fills in only the
  first, for built-in presets given before there were descriptions.

  **Built-in presets** (`scripts/builtin_presets.lua`, tables like what an export
  string holds, which Plain JSON in the export window shows) are in a
  folder, `Built-in` (`presets.add_builtin`). It's all a new player has: there's a
  `Default` only if none can be read. Players from before it get it beside their own
  presets, on the next configuration change (`state.on_configuration_changed`), names
  already taken numbered. `controller.builtin_folder` remembers that they had it, so
  it doesn't come back once deleted. What's in it doesn't count towards `MAX_PRESETS`
  (`presets.room`). What a player adds while a row in it is marked (new, copied,
  imported, a folder) goes in the root instead (`tree.lua`, `closed`); only dragging
  puts something in there.

  Presets showing what a release brings go in it too, in
  `release showcase/vX.Y.Z` (CLAUDE.md): `showcase` in `builtin_presets.lua`, a
  list of `{version, presets}`. `presets.give_showcase` adds the releases a player
  wasn't given before (`controller.showcase_given`), also on the update that brings them.
  A deleted one doesn't come back, and who deleted `Built-in` gets none.

  Its blueprint book buttons (`preset_book.lua`) put the shown presets in the marked
  row in a blueprint book in the cursor, folders as books in it, and add the presets
  a held book or single blueprint carries. Each preset's blueprint is a slice: the
  preset planned along a straight line `SLICE_LENGTH` (2) tiles long, rail ramps off,
  so it holds one of each spaced entity, a track piece and a few cells of the band
  and path layers; `blueprint.step_collect` and `blueprint.fill` turn it into the
  blueprint. Exporting is a job in `work.book` (`preset_book.new_job`, `step`,
  `finish`), run by jobs.lua within the work budget like the others: the button
  only snapshots the presets (export string and layers), the slices are
  planned and collected over the next ticks, and the last step writes the book
  into the cursor. The status line shows its progress. Clicking again meanwhile
  starts over. Load from generated blueprint takes a preset book's blueprint too: it
  adds the preset and leaves the curve alone.
  Its first entity's `bezierio` tag holds `{preset = <export string>}` (no
  curve). A tiles-only slice gets a constant combinator (`preset_book.CARRIER`) left
  of its tiles to carry the tag; a preset that places nothing is left out.
  Import reads the tag from every blueprint in the book (books in it as folders,
  library records too), generated blueprints included.

  The preset export window's Export as blueprint button runs the same job for
  the selected preset alone (`new_single_job`, `job.single`): the
  same slice, tag and note, as one blueprint in the cursor instead of a book.
  The preset bar's import button imports straight away while the player holds
  something that carries a preset (such a blueprint, a book of them, a generated
  blueprint), as the manager's import button does: it runs `preset_book.import`,
  and when that finds nothing held or no preset in it, opens the import window.
  A preset that several blueprints carry (a book of drawings) is added once.
  Export as blueprint while a book is still being made does nothing (they share
  `work.book`).
- **Import / export** (`bezierio_string_window`): the export and import buttons of
  the curve, the preset bar and both managers open it, one at a time (another replaces it;
  the same button again closes it). It becomes `player.opened`, so Esc closes it,
  but the main window stays usable. A successful import closes it; switching
  presets closes a preset's. Exports are encoded strings, or indented plain JSON
  with the Plain JSON checkbox (`ui.export_raw`); imports take either
  (`export_string.lua`). A curve string holds only the active kind
  (`curve_lib.to_data`); importing one (`curve_lib.apply_data`) writes that kind's
  points, direction and, for a spline, closed, and makes it the active kind: the
  other kinds keep their points. Strings from before, which held every kind, give
  only their active kind.

When the layer or import window closes, the main window gets its place as the
opened GUI back (`window.focus_main`), unless it's pinned. From an
`on_gui_closed` handler that waits for the next tick (`ui.reopen_main`): the
event may come from another GUI opening (a chest clicked), and setting
`player.opened` there fights it. While another GUI is open it keeps waiting.
A reset (schema change) and configuration changes close all the windows
(`state.close_windows`).

- **Narrow** (`ui.narrow`, the chevrons in the title bar) rebuilds the window
  where it was. Each section then shows only its everyday controls: the points as
  chips (`CHIP_COLUMNS` × `CHIP_ROWS` before the list scrolls, the selected one
  kept in view), the curve tools in two rows (export / import left out), layer
  rows without their move / delete buttons, the preset
  drop-down only, the item list in the length's tooltip.
- **Pinned** (`ui.pinned`): the window isn't `player.opened`, so other GUIs and
  Esc leave it open. Letting go of it as the opened GUI raises `on_gui_closed`
  for it, which the handler ignores while pinned (and while a layer's settings
  are open, which take over as the opened GUI).
- Lists (points, layers) are tables with the `bezierio_striped_table` style:
  shaded odd rows, the game's own graphic.

## GUI events

`gui/interactions.lua` sends each GUI event to `lib[tags.group][tags.action]`, but
only for the element types listed in `routed_types`:

- clicks → buttons, and labels with tags (the unpowered / unfed / broken warnings), left
  mouse button only (a right-click on a delete button shouldn't delete);
- elem changed → choose-elem-buttons;
- confirmed → textfields;
- value changed → sliders;
- checked state changed → checkboxes;
- selection changed → drop-downs.

Events from the main window are ignored while a layer's settings are open (see
The window).

Every element raises `on_gui_click`. Without this filter, clicking an item picker
ran its "type changed" action, which rebuilt the row and destroyed the picker
before it could open.

Pointer clicks (`bezierio-pointer`) are ignored when the event has `in_gui` or an
`element` set. `element` alone isn't enough: slider clicks don't report one.

Element names are unique across the windows (`cp_x_3`, `radius_slider`,
`layer_select_-1`, ...). `gui/window.lua` finds elements by name, so code and tests
don't depend on the layout. Found elements are remembered per player (in a plain
Lua table, not saved: a valid element of that name is the one, so results don't
depend on it).

## Locale

All texts are in `locale/en/Bezierio.cfg`. **Every key has a comment line (`;`)
right above it**: which element it's for (window, section, widget) and what that
element does, plus what `__1__`, `__2__` stand for. A section header gets one
too when its keys are built from names at runtime (layer fields, view settings,
modes).

When adding a key: write its comment. When changing what an element does,
update the comment.

Shortcuts are written as the player's own bindings, never as fixed keys:
`__CONTROL__bezierio-pointer__` (the mod's custom inputs), `__CONTROL__toggle-menu__`
(the game's controls, as the game's own locale names them), so they stay right
when rebound. They read like "Left mouse button" or "Shift + Left mouse button".
A headless game can't resolve them ("Unknown control sequence"), so check them
in a normal game. Keys of text boxes (Enter, Ctrl+C) aren't controls and stay
as text.

Keys built at runtime (`"tooltip." .. field.name`, `"label.command-" .. mode`,
`"bezierio-message." .. error`) don't show up in a search for the full key:
adding a mode, field or error means adding its key. A layer field or a shape's
value whose caption says it all has no tooltip: it's listed in `gui/tooltip.lua`
instead (`tests/unit/locale.lua` checks that each has one or the other).

Keep tooltips short: what the caption or icon doesn't say, not how the game works.
Where the game has the same feature, use its own text (`data/core/locale/en`), and
say in the comment which key it's from.

## Testing

```sh
tests/run_all.sh                                       # everything below except the benches and screens, with a summary
tests/unit/run_all.sh                                  # all unit tests, no game needed, in parallel (JOBS=n: processes per slow test)
tests/run.sh smoke                                     # loads, runs 120 ticks with a player
tests/run.sh points                                    # the pointer, point list, closed loops
tests/run.sh drawings                                  # many drawings: selecting by click, a preset edit reaching all, builds in line, surfaces, the manager, widgets, strings and nested books
tests/run.sh layers                                    # layer list and detail pane, the Follow the rails row, presets, view settings, the preset manager, presets to a blueprint book and back
tests/run.sh build                                     # preview, totals, builds in all modes, blueprints
tests/run.sh types                                     # turrets, lamps, mines, radars, solar panels, accumulators, built over with new settings (lamp colours, flamethrowers turned, priorities, ammo requested or loaded, artillery auto targeting; lamp ghosts replaced), the ammo picker and count (with space-age: railguns fed, lightning rods on Fulgora)
tests/run.sh paths                                     # belts and pipes: real entities flow, undergrounds pair, turned ones turned back in place (instant and ghost builds), Ghosts only (debug mode), pumps split segments, the pump picker
tests/run.sh feeds                                     # inserters feed turrets, flamethrowers piped (straight, diagonal), gates over rails
tests/run.sh rails                                     # continuous track, signal sides, ghosts, blueprints, gates across walls (blueprints of track on the rail grid and stamping onto the plan wherever the build lies; smoothing: fewer turns, one continuous track; following the rails: three tracks and the walls beside them all built, the walls unbroken; elevated with the DLC: every piece carried by the supports, every signal one a player could place there, none of the supports needless, 20 apart on a straight; walls right beside them all built)
tests/run.sh crossings                                 # a track across existing ones (one-way, two-way, no signals) as ghosts, undone, instantly, twice; the game's own signals before each crossing; trains from all sides; track changed after the preview; signals kept (stand-in blocked, wired); pairs whole with a tree or a chest in one's place; a yard without room, marked; the force merged into another while planning; blueprint; moved and selected again
tests/run.sh connections                               # turns to and from the same three tracks, as ghosts, undone, instantly, twice; the way there by the game's own rail ends; round a wall, out of a lake, through trees and signals, marked when left out; a T-junction, a siding, a loose end, each with a train; a double line across another with a train on every turn and no signal that divides nothing; poles that keep off a double line; with the DLC elevated over elevated on supports that hold
tests/run.sh ramps space-age quality elevated-rails    # connections between levels: a ramp per turn and shared ones, elevated over ground and the other way, as ghosts, undone, instantly, twice, with something in the way; T-junctions; a double line over another with a train on every turn at once; without the DLC, no setting
tests/run.sh undo                                      # large builds undone and redone over ticks: undo spam, turned round, the player acting meanwhile, both settings, a full stack
tests/run.sh build space-age quality elevated-rails    # same, with DLC mods enabled
tests/gen-rail-data.sh space-age elevated-rails quality # regenerate scripts/build/rail_data.lua (after a game update: no git diff = the game's rails, crossings and signal places are as they were)
python3 tests/gen-colormaps.py                         # regenerate scripts/colormap_data.lua (needs matplotlib)
tests/migrate-save.sh                                  # the game applies migrations/ to a real save
tests/run.sh bench                                     # timing (read the BENCH lines in the log)
tests/run.sh bench-drawings                            # timing with 1,000 drawings (BENCH lines too)
tests/run.sh bench-undo                                # what undo and redo cost the engine, by kind and number (BENCH lines), and what it does with tags and wires (FACT lines)
tests/screens.sh                                       # screenshots of the narrow window, every curve type and tab, the drawing manager and the widgets (opens the game in a window)
```

**Unit tests** (`tests/unit/`, plain Lua 5.4) load mod modules through
`helpers.lua`. `run_all.sh` runs them in parallel, each in its own process, and
splits the slow ones (`planner_jobs`, `plan_properties`, `crossings`, ...) over several: with
`BEZIERIO_SHARD=k/n` set, `helpers.take()` says yes to every n-th piece of work,
from the k-th, and the parts' counts are added up. Every part still draws every
case, so the cases are the same however it's split: a test draws a case's inputs,
then asks `take` whether to plan and check it (never draw after asking). A check
over all cases (some underlay lies under an entity) is made on the sum by
`run_all.sh`. Run on its own, a test does everything (about 80 s for
`plan_properties`, 30 s for `planner_jobs`; the whole set takes about 15 s in
parallel on 24 threads):

| Test | What it checks |
|---|---|
| `plan_snapshot.lua` | Planner output for 37 fixed cases matches `snapshots/plans.txt`. Run with `--update` only for an intended change, and review the diff. |
| `planner_jobs.lua` | Running the planner in tiny slices gives exactly the one-shot plan; a finished job keeps only `KEEP_WHEN_DONE`. |
| `geometry.lua` | `grid_distance_near` (the rasterize stage's shortcut) gives exactly `grid_distance`'s answer on every cell it takes, on random curves, a spiral and shapes; both run. |
| `plan_properties.lua` | Random curves and loops: no overlaps, wall layers never joined only at a corner where a corner cell was free, an unbroken layer 0 wall line (a ring through the seam for loops), poles in reach except counted gaps, and bend warnings where they belong. Adding an underlay anywhere never moves an entity or a tile. Smart poles: every powered entity is covered or counted in `plan.unpowered` (exactly), and without consumers the poles are about a wire reach apart. Circles and ellipses make an unbroken 1-wide wall ring; arcs are one piece. |
| `plan_shift.lua` | A plan moved by `planner.shift` is exactly the plan made there, for every kind of layer; `can_shift` refuses the moves where it isn't. |
| `preview.lua` | The preview covers each planned cell as often as before the runs were joined into blocks, in the world and on the map, and stops at the limit. |
| `curve_edit.lua` | Inserting (including where a shift-click goes); reversing keeps the points and samples the curve backwards. |
| `layers.lua` | Which layer settings survive picking another item (`registry.carry_over`). |
| `presets.lua` | The presets' tree and flat list: folders, moving, copying, deleting, hiding, one always shown; export data round trip, folders too, and import validation; descriptions, and filling in the built-in presets'. |
| `drawings.lua` | The tree: moving in and out of folders, copying, deleting, names; visibility through folders; presets in use; which drawing a click is on, for every curve kind; export data round trip, broken data refused with nothing added, presets reused, the preset limit. |
| `export_string.lua` | Plain JSON indented to read, values kept as written; what isn't JSON comes back unchanged. |
| `layer_types.lua` | Turret facing (both sides, inward) and non-square footprints (other types too), ammo, lamp colours (RGB; cyclic colormaps with length and phase, seamless; stretched colormaps from the curve's start to its end, on a bend too; the preview matching the planned lamps) and always on, radar and lightning attractor spacing, land mine density, determinism and wires; side wall layers around a circle joined side by side. |
| `paths.lua` | Belts fed only from behind and lines continuous, undergrounds paired within reach, pipe lines connected and apart, pumps (1x3 ones too); on a gentle curve, a loop and random curves. |
| `feeds.lua` | Fluid connection targets in every facing (straight and diagonal, against the game), inserters picking from a belt and dropping into their turret (normal and long reach, straight and curved lines; railguns, which don't fill their square, by their turned collision box), smart poles counting inserters of non-square turrets by their own footprint, pipe stubs reaching one network, and a plain pipe where the line has pipes-to-ground. |
| `rails.lua` | The rail data; fits stay near calm curves, circles close, elevated track has ramps at both ends and every piece carried by a support or a ramp, supports 20 apart on a straight, slanted ends warn; each smoothing level turns back and forth less and stays within its allowance; a railway with a bend tighter than its inner track can follow has that track cut inside the corner, near the curve and apart from the other track; on hairpins, small circles and random curves the track gets to the end, or closes, within 32 tiles of the curve; `round_line` rounds a right angle to what rails follow and leaves the rest; no signal at a ramp's ends, the rest of an elevated track's elevated; no support shares a tile with anything (two elevated tracks side by side with walls beside them, a figure eight crossing itself), a support whose joint is taken moves to another in reach, and one that fits nowhere is reported; signal counts follow the spacing (doubled both ways); planning progress never goes back. |
| `crossings.lua` | Signals at crossings on hand-laid track, case by case, through the planner, and on 500 random layouts the rules checked by walking the result: only chain signals before a crossing, a train fits after a normal one (on closed loops too), no new signal that divides nothing, no two new chain signals on plain track without room for a train between, no signal in a rail's way, pairs whole, wired ones kept, yards and long tracks planned in short steps, reading the map and its hash on a made-up surface, the same in slices, nothing changes when built again. |
| `ramps.lua` | The curve shapes, and the ramp two or more straight tracks get: every angle, down and up, shared by several, with places taken, the same in slices. |
| `connections.lua` | The search for a turn against known shapes, far from the origin too, in slices and without a banned piece; which turns every kind of meeting gets (one-way, two-way, slanted, elevated, near a switch, through a junction, along the same rails, a loop's seam); ends (before and past double lines), sidings and loose ends; turns round a pole at every place near them; signals far away; poles kept off the track that's there; on 400 random layouts every way is there or marked, and little changes when built again; the same between levels, for both kinds of ramps: nothing else on a ramp's strip, every elevated piece carried, few ramps for shared ones; whole plans, the same in slices. |
| `follow_rails.lua` | Presets that follow the rails: `square_distance` against brute force; parallel tracks joined, on the grid and exactly their distance apart, also round loops and with ramps; no rail tile outside its band; walls between tracks and inside a tight corner unbroken; a bend too tight for the inner track fits that one alone, with one warning however many tracks; walls go along round a hairpin too tight for rails; track that gets lost takes no walls with it; track far from the drawn curve always warns, calm curves never; random stacks never overlap and plan the same in slices. |
| `shapes.lua` | What the handles mean; samples exactly on circles, (rotated) ellipses, arcs, rectangles and polygons (corners hit, rounded corners turning smoothly), spirals and waves; snapping of partly used handles; direction; editing shapes and moving curves; spaced entities round a loop keep apart at the seam; the new shapes plan. |
| `migrations.lua` | The files in `migrations/`, run like the game does: 0.1 data discarded, pre-release dev data reset, the one curve of schema 10 becoming a drawing or the draft, the presets of schema 11 in a tree, the built-in presets given once, current data untouched, newer data reset. |

`helpers.plan` is the only place the tests touch the planner API.

**Game tests** (`run.sh`) need a local Factorio 2.1 install (default
`~/Games/factorio`; override with `FACTORIO=`).

- `run.sh` creates a throwaway config, write-data and mod folder (`WORKDIR=` to
  keep them), so it doesn't touch your game.
- Scenarios use `--test-scenario`, which runs headless with one player. They drive
  the real GUI handlers through the `bezierio-dev` remote interface. Scripts can't
  click elements or fire custom inputs, so `dev.lua` imitates what the engine does
  first. The hooks act as a player would: on the main window while a layer's
  settings are open, they press OK first; for a name that isn't there (a layer
  setting after that), they open the selected layer's settings again.
  `click_raw` / `select_raw` act without either, to test the lock (and, like the
  engine, do nothing on a disabled element). `set_budget` sets the
  work budget.
- Steps that start work wait for `dev("idle")`, i.e. for jobs to catch up.
- Scenarios share helpers, a standard curve and layer stack, and the step runner
  in `tests/bezierio-test/lib/flow.lua`.
- `tests/bezierio-test/data.lua` adds test-only prototypes standing in for other
  mods' (a 1x3 pump that fits a pipe line, a 2x2 one that doesn't). They're in
  every scenario's game, so pickers offer them too. It also adds
  `bezierio-test-probe`, a wall filling almost its whole tile (no item), with
  which the `rail-data` scenario measures the tiles a rail support covers.
- To add a scenario: create `tests/bezierio-test/scenarios/<name>/control.lua`,
  add steps with `flow.step` and end with `flow.run("<name>")`, and add it to
  `tests/run_all.sh`.
- `migrate-save.sh` creates a save with a copy of the mod that has no
  `migrations/` folder; the `bezierio-migration-fixture` mod writes old data into
  its storage (schema 10: one curve, presets in a list). It then loads the save with the real mod and
  the fixture checks the result on the first tick. When a release migrates schema
  N -> N+1, the fixture writes schema N's layout instead, and `tests/unit/migrations.lua`
  gets the same case (see the template there).

**Lint** (`tests/lint/`, also in CI): `check.sh` type-checks the mod with the Lua
language server and FMTK's Factorio API stubs (`LUALS=`, `LUALS_LIBRARY=`, see
the README), as the editor does; `need-check-nil` is off (optional API returns
the logic already guards), and the stubs' `LocalisedString` (a variadic tuple
the server can't match `{ "key", value }` against) is filtered out by message.
New fields on a job or class go into its `@class` (undeclared ones fail the
check). Give a prototype a typed local (`---@type CustomInputPrototype[]`,
`---@type ModBoolSettingPrototype`) and pass that to `data:extend`: a literal
there is matched against every prototype type, about a second each (the check
took 39 s that way, 5 s typed), and the typed one catches bad values the union
let through. `locale_keys.py` checks every fully written locale key exists.

The `tests/` folder sits inside the mod folder; `.gitattributes` leaves it (and
the other repository files) out of release zips.
