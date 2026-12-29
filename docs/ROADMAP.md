# Bézierio roadmap

What's left to do. Done work isn't listed: the git history has it, and the roadmap
as it stood before this cleanup is `git show 42e9e52:docs/ROADMAP.md` (phases 0
to 3, with the reviews and their findings).

Throughout: play-test in the real client as features land. Headless tests can't
judge feel: pointer handling, map view, preview readability. Every bug found by hand
gets a scenario in `tests/`, so it stays fixed, and so does every new layer type
(ghost counts match the plan, no overlaps). Run `tests/unit/run_all.sh` after
touching the planner; update the snapshot only for intended changes.

## Multiplayer test

Everything is per player and in `storage`, but nothing has run two players at once
yet. A manual session (a host and a second client, or two clients on a local
headless server), checking:

- **Isolation:** each player's window, drawings, folders, presets, settings, previews
  and marks are their own; one player's edits don't redraw or replan the other's, and
  a click never selects the other's drawing. Neither sees the other's widgets.
- **Working at once:** both plan and preview big curves together (the work budget is
  per player: watch the update time); both build together, also over each other's
  spots; each build's undo items are in its own player's undo stack, and one player
  undoing a large build doesn't touch the other's.
- **Many drawings:** both with a few hundred drawings, some on another surface;
  one deletes a surface (or a platform) the other has drawings on.
- **Clicks with lag:** selecting a drawing by clicking it with the pencil never draws
  a stroke or moves a point (a press and its drag arrive as separate events).
- **Dragging rows with lag:** a layer, preset or drawing dragged by its grip lands on
  the row it was let go on.
- **Joining and leaving:** a player joining mid-build sees none of the other's
  drawings; a player leaving mid-build stops their build cleanly; rejoining finds
  their drawings and presets.
- **Permissions:** a player whose group can't build gets the message; the other
  still builds.
- **Desyncs:** part of the session with the game's consistency checks on (jobs are
  plain data in `storage`, so there should be none).

Afterwards: turn what the session found into scenarios where a single headless
player can reproduce it.

## Rail junctions

Signalled crossings and connections on the same level and between levels are done
(DEVELOPMENT.md, Signalled crossings and Connections). Each of the next builds on them and
needs a design of its own first:

1. Elevated rails inside a junction, so that fewer of its tracks cross.
2. Move existing poles that stand where new track goes: a new one beside it with the same
   wires, then the old one removed. Now they block that piece of track in a normal build.

## Known limits

- Signalled crossings: a preview doesn't notice track built nearby later (it's corrected
  on the next edit or build). Crossings with rails from before 2.0 are marked, not
  signalled. Trains longer than the signal spacing (or 6 wagons) can stop on a crossing.
  After a ghost build, robots may remove an old signal before the new ones are up. A
  second build can move a signal to a better place, one the first build freed. Existing
  track with signals that contradict each other counts as used both ways, and so does
  track with no signal within 1,000 tiles.
- New poles, turrets, lamps and the like keep off existing rails and signals only if a rail
  layer has *Signal crossings*, *Connect to track* or *Other level* on, and never off other buildings.
- Connections: trees in a normal build can block a piece of a turn, as with any rail, and
  so can what's built there after the preview. Layers beside the track go on to the curve's
  end where the track is cut before it. Rails from before 2.0 aren't connected, nor are
  loops' ends or, without *Other level*, an elevated track's ramp at its end. Turns you deleted come back when that
  drawing is built again. A track that starts at the new one's rail end and joins others
  within 60 tiles is taken for a turn of an earlier build, and isn't connected to. So is a
  line between two others with one ramp in it and at most 70 tiles on each side of that.
- Connections between levels need a lot of room: about 95 x 95 tiles for a double line over
  a double line at a right angle, 60 x 80 with shared ramps. Where there's less, turns are
  left out and marked. A train waiting at a shared ramp can hold up the track it came from.
  Two slanted tracks that meet at 22.5° get no turn. Loose rail ends on the other level
  aren't joined.
- Drawings that cross don't know about each other: the one built second meets the
  first as it meets any other building. Nothing warns about it beforehand.
- The managers build all their rows at once: 30 to 80 ms whenever the tree
  changes with 1,000 of them showing.
- Dragging a curve or a folder (instead of clicking) relies on the pencil's drag
  events, which the game may drop in multiplayer.
- Dragging a row by its grip relies on when the game raises hover events, which isn't
  documented (DEVELOPMENT.md, Row grips); nothing else reorders rows.
- With scattered land mines, off the grid, or near other track with *Signal crossings* on, a
  moved drawing is planned again.
- A preview cut short by the object limit doesn't grow when other previews are
  hidden, only when it's drawn again.
- Deleting a drawing can't be undone.
- Spread undo covers what Bézierio built, not large blueprints. While someone is in
  the map editor, those are undone slower (DEVELOPMENT.md, Spread undo). A player's action while a
  build runs puts the rest of the build in one undo item, undone in one tick.
- Ghosts revived by an instant build (cheat mode, map editor) aren't in the build's
  undo item: `LuaEntity.revive` takes no undo index.
- Planning: `paths.pieces` and `join_corners` work on one whole line part or
  segment per call (about 4 ms per 8,000 tiles); split them if lines get much longer.
- Super force with ghosts marks obstacles for deconstruction before the final
  placement check; if the entity still can't go there, the marks stay.
- Cover tiles (landfill, foundation, ...) aren't in the totals or in blueprints:
  the planner doesn't look at the ground.
- Geometry: on the inside of a bend tighter than a side layer's distance from the
  curve, that layer splits; a near-cusp can leave stray pieces; where the curve
  folds back on itself, or a squeezed bend leaves no free corner, a belt or pipe
  line splits; rails cover more than one tile, so wall layers right beside them get
  cut (turn on *Follow the rails*, or use *Offset*).
- Follow the rails: a bend too tight for an inner track has that whole track fitted
  alone, not just the bend. At Smoothing 0, tracks far from the middle make the
  guide stray up to about 8 tiles, even on gentle curves. Poles, roboports and other spaced
  entities take the nearest free spot, so they can sit slightly off their line at bends.
- The lint (`tests/lint/check.sh`) catches API misuse like unknown fields, but not
  every wrong argument type.
- Scenarios name GUI elements as strings through the `bezierio-dev` remote
  interface (`dev("click", P, "pointer_button")`, `scripts/dev.lua`), so a renamed
  element only fails when a scenario reaches that line. All 138 names they use
  existed on 2026-12-08; 19 are a field name plus a suffix (`radius` ..
  `"_slider"`), so search for the field name when renaming. A lint for this would
  sit beside `tests/lint/locale_keys.py`.
