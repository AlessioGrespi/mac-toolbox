#!/bin/bash
# title: Offline job gate (netgate)
# output: window
# netgate keeps internet-only launchd jobs quiet while offline or on the iPhone hotspot.
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh" 2>/dev/null

NG="$HOME/.local/bin/netgate"
LOG="$HOME/Library/Logs/netgate.log"

if [ ! -x "$NG" ]; then
  echo "netgate is not installed."
  echo
  echo "List the launchd jobs to gate in ~/.config/netgate/labels (one per line), then in Terminal:"
  echo "  bash ~/.toolbox/netgate/install.sh --dry-run    # see what it would do"
  echo "  bash ~/.toolbox/netgate/install.sh"
  exit 0
fi

"$NG" status
echo
if [ -s "$LOG" ]; then
  echo "Last 20 lines of $LOG:"
  tail -n 20 "$LOG"
else
  echo "No log yet ($LOG): nothing has been skipped."
fi
