#!/bin/sh
# Capture Glide UI screenshots into ../.scratch/ui/, each cropped to a
# Glide-owned window (the demo stage or an app window), never the desktop.
#
#   scripts/ui-shots.sh [overlay|windows|all]
#
# Uses `freefall-client overlay-demo` (own backdrop, no input injected) and
# `FreefallApp --shot NAME`. Both render one window parked off screen behind
# every app, so nothing covers what the user is doing.
set -eu
cd "$(dirname "$0")/.."
OUT="../.scratch/ui"
mkdir -p "$OUT"
FREEFALL_CLIENT=".build/debug/freefall-client"
APP=".build/debug/FreefallApp"
WHAT="${1:-all}"
FRAME="$(mktemp -t ffframe)"

grab() {  # window-id-file out: `screencapture -l` now and then misses a fresh window; try again
  for _ in 1 2 3; do
    screencapture -x -o -l "$(cat "$1")" "$2" 2>/dev/null && return 0
    sleep 0.15
  done
  echo "could not capture $2" >&2
}

shot_overlay() {  # state theme delay
  "$FREEFALL_CLIENT" overlay-demo --state "$1" --theme "$2" --seconds "$(echo "$3 + 1.5" | bc)" --frame-file "$FRAME" >/dev/null 2>&1 &
  pid=$!
  sleep "$3"
  grab "$FRAME" "$OUT/overlay-$1-$2.png"
  wait "$pid" 2>/dev/null || true
  echo "$OUT/overlay-$1-$2.png"
}

shot_sheet() {  # theme
  "$FREEFALL_CLIENT" overlay-demo --sheet --theme "$1" --seconds 3.5 --frame-file "$FRAME" >/dev/null 2>&1 &
  pid=$!
  sleep 2
  grab "$FRAME" "$OUT/buddy-states-$1.png"
  wait "$pid" 2>/dev/null || true
  echo "$OUT/buddy-states-$1.png"
}

shot_window() {  # name theme
  "$APP" --shot "$1" --theme "$2" --frame-file "$FRAME" >/dev/null 2>&1 &
  pid=$!
  sleep 2.5
  grab "$FRAME" "$OUT/$1-$2.png"
  wait "$pid" 2>/dev/null || true
  echo "$OUT/$1-$2.png"
}

if [ "$WHAT" = overlay ] || [ "$WHAT" = all ]; then
  for theme in light dark; do shot_sheet "$theme"; done
  shot_overlay idle light 1.4
  shot_overlay handsfree light 1.4
  shot_overlay listening light 1.6
  shot_overlay thinking light 1.6
  shot_overlay working light 1.05
  shot_overlay waiting light 2.4
  shot_overlay waiting dark 2.4
  shot_overlay working dark 1.05
  shot_overlay guide light 2.2
  shot_overlay guide dark 2.2
  shot_overlay answer light 1.6
  shot_overlay stopped light 1.6
  shot_overlay error light 1.3
  shot_overlay error dark 1.3
  shot_overlay done light 2.3
fi
if [ "$WHAT" = windows ] || [ "$WHAT" = all ]; then
  for theme in light dark; do
    for w in popover popover-demo onboarding onboarding-model onboarding-share onboarding-permissions onboarding-voice onboarding-modes onboarding-try disclosure settings history; do shot_window "$w" "$theme"; done
  done
fi
rm -f "$FRAME"
