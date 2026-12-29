#!/usr/bin/env bash
# Run every unit test (no game needed), in parallel: each test in a process of its
# own, and the slow ones split over several (helpers.take, BEZIERIO_SHARD=k/n: the
# same cases, shared out). One line per test, in order, with its FAIL lines below.
# Usage: tests/unit/run_all.sh [lua interpreter]
#   JOBS=n   processes for each slow test (default: the CPU count, at most 12)
set -uo pipefail
LUA="${1:-lua5.4}"
DIR="$(cd "$(dirname "$0")" && pwd)"
TESTS=(plan_snapshot planner_jobs plan_shift preview geometry migrations curve_edit layers layer_types paths feeds rails crossings ramps connections follow_rails presets drawings export_string shapes tabs locale plan_properties)
SPLIT=" planner_jobs plan_properties follow_rails crossings connections "
cpus="$(nproc 2>/dev/null || echo 4)"
JOBS="${JOBS:-$(( cpus < 12 ? cpus : 12 ))}"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

parts() { [[ "$SPLIT" == *" $1 "* ]] && echo "$JOBS" || echo 1; }

for t in "${TESTS[@]}"; do
  n="$(parts "$t")"
  for ((k = 0; k < n; k++)); do
    (
      if (( n > 1 )); then export BEZIERIO_SHARD="$k/$n"; fi
      "$LUA" "$DIR/$t.lua" > "$OUT/$t.$k" 2>&1
      echo $? > "$OUT/$t.$k.code"
    ) &
  done
done
wait

status=0
for t in "${TESTS[@]}"; do
  n="$(parts "$t")"
  failed=0 passed_all=1 summary="" fails=0 total="" overlaps=0
  for ((k = 0; k < n; k++)); do
    out="$OUT/$t.$k"
    [[ "$(cat "$out.code")" == 0 ]] || failed=1
    last="$(tail -1 "$out")"
    # "<passed>/<total> <what>": each part counts the cases it left to the others
    # as passed, so the failures add up and the total is the same in every part.
    if [[ "$last" =~ ^([0-9]+)/([0-9]+)\ (.*)$ ]]; then
      fails=$(( fails + BASH_REMATCH[2] - BASH_REMATCH[1] ))
      total="${BASH_REMATCH[2]}"
      summary="${BASH_REMATCH[3]}"
    else
      passed_all=0
    fi
    if [[ "$(grep -oE '^\(underlay overlaps: [0-9]+\)' "$out")" =~ ([0-9]+) ]]; then
      overlaps=$(( overlaps + BASH_REMATCH[1] ))
    fi
  done
  extra=""
  if (( n > 1 )) && [[ "$t" == plan_properties ]] && (( passed_all && overlaps == 0 )); then
    failed=1 fails=$(( fails + 1 )) extra="FAIL no underlay ever lay under an entity"
  fi
  if (( passed_all )) && [[ -n "$total" ]]; then
    line="$(( total - fails ))/$total $summary"
  else
    line="did not finish (an error, below)"
  fi
  (( n > 1 )) && line="$line   ($n processes)"
  printf '%-18s %s\n' "$t" "$line"
  if (( failed )); then
    status=1
    for ((k = 0; k < n; k++)); do
      [[ "$(cat "$OUT/$t.$k.code")" == 0 ]] && continue
      # the FAIL lines, or the end of a crash
      if grep -q "FAIL" "$OUT/$t.$k"; then grep "FAIL" "$OUT/$t.$k" | head -10; else tail -5 "$OUT/$t.$k"; fi | sed 's/^/    /'
    done
    [[ -n "$extra" ]] && echo "    $extra"
  fi
done
exit $status
