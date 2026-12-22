#!/bin/bash
# Install netgate: when-online + netgate into ~/.local/bin, the com.alessio.netgate LaunchAgent
# (catch-up every 5 min and on every network change), then wrap the internet-only jobs.
#
#   ./netgate/install.sh [--dry-run] [label...]
#
# --dry-run prints what would happen and touches nothing. Without labels it wraps the jobs listed
# in ~/.config/netgate/labels; if there are none, it installs the tools and wraps nothing.

DRY=0
[ "${1:-}" = "--dry-run" ] && { DRY=1; shift; }

SRC=$(cd "$(dirname "$0")" && pwd)
BIN="$HOME/.local/bin"
AGENTS="$HOME/Library/LaunchAgents"
LABEL=com.alessio.netgate
PLIST="$AGENTS/$LABEL.plist"
DOMAIN="gui/$(id -u)"
LAUNCHCTL="${NETGATE_LAUNCHCTL:-launchctl}"   # test hook

run() {
  if [ $DRY -eq 1 ]; then echo "would run: $*"; else "$@"; fi
}

[ $DRY -eq 1 ] && echo "netgate install (dry run: nothing is changed)"

run mkdir -p "$BIN" "$AGENTS" "$HOME/Library/Logs" "$HOME/.config/netgate"
run install -m 0755 "$SRC/when-online" "$BIN/when-online"
run install -m 0755 "$SRC/netgate" "$BIN/netgate"

if [ $DRY -eq 1 ]; then
  echo "would write: $PLIST (from com.alessio.netgate.plist, __HOME__ -> $HOME)"
else
  tmp=$(mktemp "${TMPDIR:-/tmp}/netgate.XXXXXX")
  sed "s#__HOME__#$HOME#g" "$SRC/com.alessio.netgate.plist" > "$tmp"
  plutil -lint "$tmp" >/dev/null || { echo "LaunchAgent template failed lint" >&2; rm -f "$tmp"; exit 1; }
  cat "$tmp" > "$PLIST" && rm -f "$tmp"
  echo "wrote $PLIST"
fi
run "$LAUNCHCTL" bootout "$DOMAIN/$LABEL" 2>/dev/null
run "$LAUNCHCTL" bootstrap "$DOMAIN" "$PLIST"

if [ $DRY -eq 1 ]; then
  echo "would run: $BIN/netgate install $*"
  echo
  echo "Current state of the jobs it would wrap:"
  "$SRC/netgate" status "$@"
else
  echo "Wrapping jobs:"
  "$BIN/netgate" install "$@"
  if [ $? -ne 3 ]; then echo; "$BIN/netgate" status "$@"; fi
fi
exit 0
