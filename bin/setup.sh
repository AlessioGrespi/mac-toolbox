#!/bin/bash
# setup.sh [--if-needed] [--no-launch]: set up or update ~/.toolbox from the folder this script came
# with (Toolbox.app/Contents/Resources). Used by install.sh and by the app itself when it starts.
# Never touches ~/.toolbox/config, ~/.toolbox/my-actions or your settings files. Doesn't start or
# quit the app, and leaves nothing in ~/.toolbox that points back at the app.
#   --if-needed   do nothing if ~/.toolbox was set up from this same build (see "build" below)
#   --no-launch   don't call launchctl
set -euo pipefail
cd "$(dirname "$0")/.."

needed=1; launch=1
for a in "$@"; do
  case "$a" in
    --if-needed) needed=0 ;;
    --no-launch) launch=0 ;;
    *) echo "Usage: setup.sh [--if-needed] [--no-launch]" >&2; exit 2 ;;
  esac
done
: "${HOME:?HOME is not set}"
DEST="$HOME/.toolbox"

# build: written by scripts/build-app.sh, "<version>-<hash of these files>".
[ -f build ] || { echo "This copy of Toolbox.app is incomplete (no build stamp)." >&2; exit 1; }
if [ $needed = 0 ] && cmp -s build "$DEST/build" && [ -f "$DEST/lib.sh" ] && [ -f "$DEST/status.sh" ] && [ -d "$DEST/actions" ]; then
  echo "$DEST is up to date ($(cat build))"
  exit 0
fi

# Copies are made with rsync or cat: cp and install would also copy the "downloaded from the
# internet" mark (com.apple.quarantine) that a browser puts on the app.
mkdir -p "$DEST"/{actions,my-actions,status.d,state,logs,ssd-sync,hotspot-src,netgate}
rm -f "$DEST/build"            # written again at the end: a set-up that fails is repeated next time
put() { cat "$1" > "$2.new"; chmod "$3" "$2.new"; mv -f "$2.new" "$2"; }
put bin/status.sh "$DEST/status.sh" 755
put bin/lib.sh "$DEST/lib.sh" 644
put uninstall.sh "$DEST/uninstall.sh" 755
[ -e "$DEST/config" ] || [ -L "$DEST/config" ] || put config.example "$DEST/config" 644

# Managed folders mirror the originals (your own scripts go in ~/.toolbox/my-actions).
rsync -rI --delete actions/ "$DEST/actions/"
rsync -rI --delete status.d/ "$DEST/status.d/"
rsync -rI --delete ssd-sync/ "$DEST/ssd-sync/"
rsync -rI --delete netgate/ "$DEST/netgate/"
# Your groups.conf copy: replaced with the new one only if you never edited it.
user_groups="$DEST/hotspot/groups.conf"
fresh=0; [ -f "$user_groups" ] && cmp -s "$user_groups" "$DEST/hotspot-src/groups.conf" && fresh=1
[ $fresh = 0 ] || cat hotspot/groups.conf > "$user_groups"
rsync -rI --delete hotspot/ "$DEST/hotspot-src/"

# If the SSD sync agent is already set up, refresh its plist from the template. It is only reloaded
# when the plist changed, as that stops a sync that is running.
agent=com.alessio.toolbox.ssd-sync
plist="$HOME/Library/LaunchAgents/$agent.plist"
if [ -f "$plist" ]; then
  new=$(sed "s#__HOME__#$HOME#g" "ssd-sync/$agent.plist")
  if [ "$new" != "$(cat "$plist")" ]; then
    printf '%s\n' "$new" > "$plist"
    if [ $launch = 1 ]; then
      launchctl bootout "gui/$(id -u)/$agent" 2>/dev/null || true
      launchctl bootstrap "gui/$(id -u)" "$plist" || true
    fi
  fi
fi

put build "$DEST/build" 644
echo "Set up $DEST ($(cat build))"
