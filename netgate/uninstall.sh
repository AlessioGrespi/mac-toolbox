#!/bin/bash
# Uninstall netgate: unwrap the jobs, remove the com.alessio.netgate LaunchAgent and the two
# scripts in ~/.local/bin. Keeps ~/.config/netgate (backups, settings) and the log.
#
#   ./netgate/uninstall.sh [label...]

SRC=$(cd "$(dirname "$0")" && pwd)
BIN="$HOME/.local/bin"
LABEL=com.alessio.netgate
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"
LAUNCHCTL="${NETGATE_LAUNCHCTL:-launchctl}"   # test hook

# This copy of netgate, not the installed one: an older one may not find every wrapped job.
# Taken before unwrapping, because afterwards nothing is wrapped any more.
labels=$("$SRC/netgate" labels 2>/dev/null)
failed=0
if [ $# -gt 0 ] || [ -n "$labels" ]; then
  echo "Unwrapping jobs:"
  "$SRC/netgate" uninstall "$@" || failed=1
else
  echo "No jobs to unwrap."
fi
if [ $failed = 1 ]; then
  echo "Some jobs could not be unwrapped (see above). Nothing was removed: they still need when-online." >&2
  exit 1
fi

if [ $# -gt 0 ]; then
  echo "Labels given: left the netgate LaunchAgent and scripts installed."
  exit 0
fi

"$LAUNCHCTL" bootout "$DOMAIN/$LABEL" 2>/dev/null

# A job that was running during the unwrap keeps the old (wrapped) definition loaded until it is
# reloaded, so keep when-online around for it.
still=""
for l in $labels; do
  "$LAUNCHCTL" print "$DOMAIN/$l" 2>/dev/null | grep -q when-online && still="$still $l"
done
rm -f "$PLIST" "$BIN/netgate"
if [ -n "$still" ]; then
  echo "Kept $BIN/when-online: still loaded wrapped by:$still (remove it after they reload or after a reboot)."
else
  rm -f "$BIN/when-online"
fi
rm -rf "$HOME/.config/netgate/pending"
echo "Removed $LABEL and $BIN/netgate (kept ~/.config/netgate and ~/Library/Logs/netgate.log)."
