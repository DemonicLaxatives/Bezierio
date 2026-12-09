# Handoff: freehand drawing

Status (2026-12-09, later): the pencil is now the pointer for every kind (drag a
point to move it), gated by the `bezierio-pencil` map setting (off: pointer only,
no Freehand); players can choose the pointer (`use_pointer` setting). Pencil clicks
and drags are still untried in the real client.

Status (2026-12-09): built as the **Freehand** curve type (last in the drop-down),
not yet tried in the real client. Decided: freehand keeps its own points
(`handles.freehand`, sampled as a spline, its own closed loop toggle); the pointer button and
ALT + Z give the pencil (`bezierio-pencil`) while it's chosen, each stroke
replaces the last, no per-point editing; RDP tolerance fixed at 0.5
(`curve.STROKE_TOLERANCE`); `base >= 2.1.22`. The probe questions below are
still open.

Status (2026-12-07): looked into, not built. Nothing in the mod has changed yet.
The idea is that the player draws a curve by dragging the mouse instead of
clicking each control point. It looks doable. One question can only be answered
in the real client, and a probe mod is ready for it (see [The probe](#the-probe)).

## What the API offers

There is no mouse-move event, and scripts can't read the cursor position. It
only arrives with input events. That is why the pointer works by clicks
(`scripts/custom_input.lua`).

**Factorio 2.1.22** added pre-selection events for selection tools (in the
changelog: "Added selection tool preselection events"). A `selection-tool` item
with `send_pre_selection_events = true` raises:

| Event | When | Useful fields |
|---|---|---|
| `on_player_start_selected_area` | the drag starts | `cursor_position`, `position` (start) |
| `on_player_change_selected_area` | the selection area (or type) changes during the drag | `cursor_position` |
| `on_player_cancel_selected_area` | the drag is cancelled | |
| `on_player_selected_area` (existing) | the button is released | `position` (start), `cursor_position` (end) |

Together these give a stream of cursor positions while the player drags.
`mode = { "nothing" }` keeps `entities` and `tiles` empty, so the events stay
cheap. All of this comes from the local 2.1.25 docs
(`~/Games/factorio/doc-html/runtime-api.json`).

**The docs call it best effort:** "Because a player's selection state exists
solely on their local client and not in game state, this event and the other
area preselection events are provided with 'best effort', but are not
guaranteed. In some situations, such as after loading an existing save or in a
multiplayer game, preselection events may not be received in an order that
makes sense for the current game state or may be dropped altogether." The release
event is a normal input action and is reliable, so a stroke always has at least
its start and end.

Rejected alternatives: dragging to build a dummy entity (`on_pre_build` with
`created_by_moving`; it creates real entities or ghosts and snaps to tiles), a
capsule with a short cooldown (`on_player_used_capsule`; needs a character and
has a range), and painting tiles (changes the map). Each changes the world or
needs a character.

## Still unknown (answer with the probe)

1. **Sampling rate:** does the change event fire every tick, only when the
   rectangle's tile-snapped size changes, or more than once a tick? This decides
   whether a fast stroke gives usable shape or only a few corners.
2. **Remote and map view:** do the events fire there too? Bézierio is used a lot
   from map view.
3. **Granularity:** is `cursor_position` continuous or snapped to tiles?
4. **Multiplayer:** how many events get dropped or reordered. This belongs with
   the [Multiplayer test](ROADMAP.md#multiplayer-test).

## The probe

`~/Documents/hobby/factorio-stufs/bezierio-stroke-probe` is a separate throwaway mod of about
80 lines. It is symlinked into `~/Games/factorio/mods/`. Restart the game to
load it. It hasn't been loaded yet: a headless `--dump-data` check failed
because the running game held the lock.

- **ALT + X** spawns the "Stroke probe" selection tool. Drag it.
- Orange: the raw cursor trail from the change events. Green: the points kept
  after Ramer-Douglas-Peucker simplification (`TOLERANCE = 0.5` tiles, at the top
  of `control.lua`).
- On release it prints: events and ticks (and the most events in one tick),
  distinct points, stroke length, mean and largest step between samples, the
  points RDP kept, and the final cursor position.
- `rdp_check.lua` is a small assert test of the simplifier:
  `lua rdp_check.lua control.lua` prints `rdp ok`.

Read the results like this: a small max step at a normal drag speed (around 1
tile or less) means the stream is good enough. Large steps, or about one event
per tile crossed, mean the events follow the rectangle's size rather than the
cursor. Then a fast stroke only keeps its corners, which may still be usable
after smoothing.

## Proposed design

Freehand only produces **control points for the existing spline**. The curve
model and the planner stay as they are.

- **Tool:** a separate `selection-tool` item, a pencil (`prototypes/items.lua`),
  spawned by its own key or a button next to the pointer button. Don't turn the
  pointer (`bezierio-pointer`, a plain item) into a selection tool: its clicks
  go through custom inputs (`prototypes/custom_input.lua`), and a click with a
  selection tool also fires a zero-size selection.
- **During the drag:** append the `cursor_position`s that differ from the last
  one to a per-player list in `storage`, and draw the trail with
  `rendering.draw_line`. Don't replan here.
- **On release:** simplify (RDP, the same as the probe), switch to the
  `catmull_rom` kind, call `curve_lib.set_points(curve, pts)`
  (`scripts/curve/curve.lua:130`, which rounds to 0.01), then
  `curve_control.points_changed(player)` (`scripts/gui/curve_control.lua:673`).
  That replans through the usual tick loop.
- **After that:** the result is an ordinary spline. The pointer edits it as
  usual: move, insert with shift, remove.

Open decisions (for the user):
- Replace the current curve, or append to it (for example with SHIFT + drag)?
- Close the loop automatically when the stroke ends near its start
  (`curve.closed`)?
- Should the RDP tolerance be a setting, or fixed?
- Should the mod require `base >= 2.1.22` (now `>= 2.1` in `info.json`), or turn
  the pencil off on older versions?

## Project rules to remember

- New locale keys (pencil item name, control, any button) each need the
  `;` comment (CLAUDE.md, DEVELOPMENT.md "Locale").
- Heavy work stays in the tick loop (planning is spread across ticks). Event
  handlers only collect points and set them.
- Add a scenario in `tests/` for a stroke, using `scripts/dev.lua` to fake the
  event sequence the way it already fakes pointer clicks.
