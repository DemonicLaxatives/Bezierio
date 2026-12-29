#!/usr/bin/env bash
# Every test: unit tests, the game scenarios (build also with the DLC mods), and
# the save migration test. Prints one line per test and a summary.
# Usage: tests/run_all.sh   (FACTORIO= as for run.sh)
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
failed=()

echo "== unit"
"$DIR/unit/run_all.sh" || failed+=("unit")

run() {
  local label="$1"; shift
  local out
  out="$("$@" 2>&1)"
  # (the game also exits with 0 when a scenario runs out of ticks: only its own word counts)
  local code=$? passed
  passed="$(grep -oE "TEST PASS.*|SMOKE OK.*|MIGRATION PASS.*" <<<"$out" | tail -1)"
  if [[ $code -eq 0 && -n "$passed" ]]; then
    echo "ok    $label: $passed"
  else
    echo "FAIL  $label"
    grep -E "FAIL|Error" <<<"$out" | tail -5 | sed 's/^/      /'
    failed+=("$label")
  fi
}

echo "== game"
for s in smoke points drawings layers build types paths feeds rails crossings connections undo; do run "$s" "$DIR/run.sh" "$s"; done
run "build (space-age, quality, elevated-rails)" "$DIR/run.sh" build space-age quality elevated-rails
run "types (space-age, quality, elevated-rails)" "$DIR/run.sh" types space-age quality elevated-rails
run "rails (space-age, quality, elevated-rails)" "$DIR/run.sh" rails space-age quality elevated-rails
run "crossings (space-age, quality, elevated-rails)" "$DIR/run.sh" crossings space-age quality elevated-rails
run "connections (space-age, quality, elevated-rails)" "$DIR/run.sh" connections space-age quality elevated-rails
run "ramps (space-age, quality, elevated-rails)" "$DIR/run.sh" ramps space-age quality elevated-rails
run "migrate-save" "$DIR/migrate-save.sh"

if [[ ${#failed[@]} -eq 0 ]]; then
  echo "all passed"
else
  echo "failed: ${failed[*]}"
  exit 1
fi
