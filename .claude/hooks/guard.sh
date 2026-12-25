#!/usr/bin/env bash
# PreToolUse: generated files are remade by their scripts, not edited by hand.
f="$(jq -r '.tool_input.file_path // empty')"
case "$f" in
  */scripts/build/rail_data.lua)       how="run tests/gen-rail-data.sh space-age elevated-rails quality" ;;
  */scripts/colormap_data.lua)         how="run python3 tests/gen-colormaps.py" ;;
  */tests/unit/snapshots/plans.txt)    how="run lua5.4 tests/unit/plan_snapshot.lua --update, only for an intended change" ;;
  *) exit 0 ;;
esac
echo "Generated file: $how" >&2
exit 2
