#!/bin/bash
# Quits every running WinEx (from /Applications, build/ or anywhere else — not the scenario
# runner's copy in build/scenario/) and opens the fresh build/WinEx.app.
#   relaunch.sh quit    — only quit them
#   relaunch.sh open    — only open build/WinEx.app
#   relaunch.sh         — both
set -uo pipefail
cd "$(dirname "$0")/../../.."
APP="$PWD/build/WinEx.app"

# PIDs of the main WinEx app (process name exactly "WinEx": not WinExStack and other helpers)
winex_pids() {
  for pid in $(pgrep -x WinEx); do
    path=$(ps -o command= -p "$pid" 2>/dev/null) || continue
    case "$path" in
      */build/scenario/*) ;;                       # a scenario run: not the user's
      */WinEx.app/Contents/MacOS/WinEx*) echo "$pid" ;;
    esac
  done
}

quit_all() {
  local pids
  pids=$(winex_pids)
  [ -z "$pids" ] && { echo "no WinEx running"; return; }
  echo "quitting WinEx: $(echo $pids)"
  # Politely, as ⌘Q would: the app saves its state and puts the desktop back
  # (System Events' «quit» on a process does nothing and still succeeds: the app itself is told, by its path)
  for pid in $pids; do
    bundle=$(ps -o command= -p "$pid" | sed 's#/Contents/MacOS/WinEx.*##')
    osascript -e "tell application \"$bundle\" to quit" >/dev/null 2>&1 || echo "  quit event to $bundle failed"
  done
  for _ in $(seq 1 40); do
    left=""
    for pid in $pids; do kill -0 "$pid" 2>/dev/null && left="$left $pid"; done
    [ -z "$left" ] && { echo "all quit"; return; }
    sleep 0.25
  done
  # Still running after 10 s (a dialog, a hang): ask the process itself to end — never by path.
  # TERM skips WinEx's own quitting (Finder's desktop isn't given back, next launch says it quit
  # unexpectedly), so it is only the last resort
  echo "!! still running after 10 s:$left — sending TERM (WinEx didn't quit normally)"
  for pid in $left; do kill -TERM "$pid" 2>/dev/null; done
  sleep 1
}

open_build() {
  [ -d "$APP" ] || { echo "no $APP"; exit 1; }
  open "$APP" && echo "opened $APP"
  sleep 2
  pid=$(winex_pids | head -1)
  [ -n "$pid" ] && echo "running: pid $pid — $(ps -o command= -p "$pid")" || echo "!! WinEx did not start"
}

case "${1:-all}" in
  quit) quit_all ;;
  open) open_build ;;
  *) quit_all; open_build ;;
esac
