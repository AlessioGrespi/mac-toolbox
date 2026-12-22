#!/bin/bash
# netgate status row: shown only when jobs were skipped offline in the last 24 h or are waiting
# to catch up. Reads two local files; no network.
CONF="${NETGATE_HOME_CONF:-$HOME/.config/netgate}"
LOG="${NETGATE_LOG:-$HOME/Library/Logs/netgate.log}"

pending=0
if [ -d "$CONF/pending" ]; then
  pending=$(ls -1 "$CONF/pending" 2>/dev/null | wc -l | tr -d ' ')
fi
skips=0
if [ -f "$LOG" ]; then
  cutoff=$(date -v-24H '+%Y-%m-%d %H:%M:%S')
  skips=$(tail -n 2000 "$LOG" | awk -v c="$cutoff" '$3 == "skipped" && ($1 " " $2) >= c { n++ } END { print n + 0 }')
fi
[ "$pending" -gt 0 ] || [ "$skips" -gt 0 ] || exit 0
runs=runs; [ "$skips" -eq 1 ] && runs=run
echo "s=netgate|info|⏸ netgate: skipped $skips $runs offline in the last 24 h ($pending waiting to catch up)|netgate-status"
