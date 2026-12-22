#!/bin/bash
# title: Keep the Mac awake
# output: notify
# state: [ -f "$STATE/caffeinate.pid" ] && kill -0 "$(cat "$STATE/caffeinate.pid")"
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
pidf="$STATE/caffeinate.pid"
if [ -f "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null; then
  kill "$(cat "$pidf")"; rm -f "$pidf"; echo "The Mac can sleep again"
else
  nohup caffeinate -dims </dev/null >/dev/null 2>&1 &
  echo $! > "$pidf"; echo "Keeping the Mac and display awake (click again to stop)"
fi
