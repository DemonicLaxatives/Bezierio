#!/usr/bin/env bash
# Screenshots of the narrow window for every curve type and tab (scenario
# bezierio-test/screens), to check the layout by eye. The test runner is headless
# and can't take screenshots, so this starts the game in a window (it opens on
# your screen for about 20 s) and quits it once the scenario is done.
# Usage: tests/screens.sh
#   FACTORIO=/path/to/bin/x64/factorio  (default: ~/Games/factorio/bin/x64/factorio)
#   WORKDIR=/some/dir                   (default: a fresh mktemp dir)
# Images: $WORKDIR/write/script-output/screens/, and with ImageMagick each cropped
# to the window, side by side, in $WORKDIR/sheet-1.png and sheet-2.png.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
FACTORIO="${FACTORIO:-$HOME/Games/factorio/bin/x64/factorio}"
READ_DATA="$(cd "$(dirname "$FACTORIO")/../../data" && pwd)"
WORKDIR="${WORKDIR:-$(mktemp -d)}"

mkdir -p "$WORKDIR/mods" "$WORKDIR/write"
ln -sfn "$REPO" "$WORKDIR/mods/Bezierio"
ln -sfn "$REPO/tests/bezierio-test" "$WORKDIR/mods/bezierio-test"
echo '{"mods":[{"name":"base","enabled":true},{"name":"Bezierio","enabled":true},{"name":"bezierio-test","enabled":true},{"name":"elevated-rails","enabled":false},{"name":"quality","enabled":false},{"name":"space-age","enabled":false}]}' > "$WORKDIR/mods/mod-list.json"
printf '[path]\nread-data=%s\nwrite-data=%s\n[graphics]\nfull-screen=false\n' "$READ_DATA" "$WORKDIR/write" > "$WORKDIR/config.ini"

LOG="$WORKDIR/stdout.log"
"$FACTORIO" -c "$WORKDIR/config.ini" --mod-directory "$WORKDIR/mods" \
  --load-scenario bezierio-test/screens --disable-audio > "$LOG" 2>&1 &
pid=$!
for _ in $(seq 1 120); do
  grep -q "TEST PASS\|TEST FAIL\|Error" "$LOG" 2>/dev/null && break
  kill -0 $pid 2>/dev/null || break
  sleep 1
done
sleep 3 # (the last screenshots are written after their tick)
kill $pid 2>/dev/null; wait $pid 2>/dev/null

SHOTS="$WORKDIR/write/script-output/screens"
if ! grep -q "TEST PASS" "$LOG"; then
  grep -E "Error|error|FAIL" "$LOG" | tail -20
  echo "screenshots failed   (full log: $LOG)"
  exit 1
fi
if command -v magick > /dev/null; then
  # (the window opens at 75, 75 in a 1920x1080 shot)
  mkdir -p "$WORKDIR/crops"
  for f in "$SHOTS"/*.png; do magick "$f" -crop 330x1000+70+70 +repage "$WORKDIR/crops/$(basename "$f")"; done
  magick "$WORKDIR"/crops/[1-5]-*.png -background black -splice 6x0 +append "$WORKDIR/sheet-1.png"
  magick "$WORKDIR"/crops/[6-9]-*.png -background black -splice 6x0 +append "$WORKDIR/sheet-2.png"
  echo "sheets: $WORKDIR/sheet-1.png $WORKDIR/sheet-2.png"
fi
echo "$(ls "$SHOTS" | wc -l) screenshots in $SHOTS"
