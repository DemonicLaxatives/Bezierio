---
name: verify-mod
description: Use when Bézierio code, locale, prototypes or migrations changed and need checking, before saying a change works or committing it, or when a unit test, lint or game scenario fails to start or fails oddly here.
---

# Verify the mod

Run from the repository root. What each test covers: `docs/DEVELOPMENT.md`, Testing.

## Every change: unit tests and lint (seconds each)

```sh
tests/unit/run_all.sh

export LUALS="${LUALS:-$(ls -d "$HOME"/.vscode/extensions/sumneko.lua-*/server/bin/lua-language-server | sort -V | tail -1)}"
export LUALS_LIBRARY="${LUALS_LIBRARY:-$(ls -dt "$HOME"/.config/Code/User/workspaceStorage/*/justarandomgeek.factoriomod-debug/sumneko-3rd | head -1)}"
tests/lint/check.sh && python3 tests/lint/locale_keys.py
```

One unit test alone: `lua5.4 tests/unit/<name>.lua`. Always `lua5.4`: plain `lua`
can be a newer version, under which tests crash though the code is fine.

Changed `tests/lint/`: also `uv run --frozen pytest -q tests/lint`.

## Then the game scenarios for what changed

`tests/run.sh <scenario> [mods]` runs headless, isolated from the user's game.
DLC = `space-age quality elevated-rails`.

| Changed | Run |
|---|---|
| `scripts/curve/`, `custom_input.lua`, `gui/curve_control.lua` | `points` |
| `drawings.lua`, `mover.lua`, `widgets.lua`, `gui/drawing_*.lua` | `drawings` |
| `tree.lua`, `gui/tree_window.lua`, `gui/row_grip.lua` | `drawings` and `layers` |
| `gui/layer_*.lua`, `gui/preset_*.lua`, `gui/view_settings.lua`, `presets.lua`, `preset_book.lua` | `layers` |
| `draw.lua`, `jobs.lua`, `build/executor.lua`, `build/outputs/`, `build/blueprint.lua`, `build/wires.lua`, `build/undo.lua` | `build`, and `build` with DLC |
| `build/undo.lua`, or what calls it | `undo` too |
| `layers/` (turrets, lamps, mines, radars, ...), `build/plan/spaced.lua` | `types`, and `types` with DLC |
| `build/paths.lua`, `build/plan/lines.lua`, `layers/belt.lua`, `layers/pipe.lua` | `paths` |
| `build/feeds.lua`, `build/insert_plan.lua` | `feeds` |
| `build/rails.lua`, `build/plan/track.lua`, `build/plan/guide.lua`, `layers/rail.lua` | `rails`, and `rails` with DLC |
| `migrations/`, `state.lua` | `tests/migrate-save.sh` |
| `data*.lua`, `settings.lua`, `prototypes/`, `init.lua` | `smoke` |
| several of these, `build/planner.lua`, anything not listed, or before a release | `tests/run_all.sh` (unit tests and every scenario, no lint) |

## Reading the results

- `run.sh` prints `exit code: N` and the full log's path: read that log on a failure.
- `plan_snapshot` failing means the planner's output changed. If that wasn't the
  aim, it's a regression. If it was, run `lua5.4 tests/unit/plan_snapshot.lua --update`
  and review the diff of `tests/unit/snapshots/plans.txt`.
- Report which of these ran and which didn't. `tests/screens.sh` opens a game
  window: ask first.
