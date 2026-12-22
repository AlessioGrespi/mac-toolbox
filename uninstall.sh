#!/bin/bash
# uninstall.sh [--purge] [--no-launch]: remove Toolbox.app (from /Applications and ~/Applications),
# its scripts and the SSD sync agent.
# Keeps your files in ~/.toolbox (config, my-actions, hotspot/, ssd-sync.conf) unless --purge.
# The hotspot guard (root) and netgate have their own uninstallers: if they are installed, this
# says how to run them. --no-launch only removes files: it doesn't quit the app or call launchctl.
set -u

# By bundle id: other apps are called Toolbox too.
is_toolbox() { [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null)" = com.alessio.toolbox ]; }

# In a function: this script deletes its own file (~/.toolbox/uninstall.sh) while it runs.
main() {
  local purge=0 launch=1 a pid exe app guard=0 netgate=0 found=0 rc=0
  for a in "$@"; do
    case "$a" in
      --purge) purge=1 ;;
      --no-launch) launch=0 ;;
      *) echo "Usage: uninstall.sh [--purge] [--no-launch]" >&2; exit 2 ;;
    esac
  done
  : "${HOME:?HOME is not set}"
  local tb="$HOME/.toolbox" agent=com.alessio.toolbox.ssd-sync
  cd / || exit 1

  if [ $launch = 1 ]; then
    for pid in $(pgrep -x Toolbox); do
      exe=$(ps -o comm= -p "$pid")
      is_toolbox "${exe%/Contents/MacOS/Toolbox}" && kill "$pid"
    done
    launchctl bootout "gui/$(id -u)/$agent" 2>/dev/null
    # "Keep the Mac awake" would otherwise stay on with nothing to switch it off.
    pid=$(cat "$tb/state/caffeinate.pid" 2>/dev/null)
    [ -n "$pid" ] && ps -o comm= -p "$pid" 2>/dev/null | grep -q caffeinate && kill "$pid"
  fi

  [ -f "${TB_HOTSPOT_PLIST:-/Library/LaunchDaemons/com.alessio.toolbox.hotspot.plist}" ] && guard=1   # override: tests
  { [ -e "$HOME/.local/bin/netgate" ] || [ -e "$HOME/Library/LaunchAgents/com.alessio.netgate.plist" ]; } && netgate=1

  rm -f "$HOME/Library/LaunchAgents/$agent.plist"
  for app in "${TB_APPLICATIONS:-/Applications}/Toolbox.app" "$HOME/Applications/Toolbox.app"; do   # override: tests
    [ -e "$app" ] || continue
    if ! is_toolbox "$app"; then echo "Left $app alone: it is a different app."; continue; fi
    found=1
    if rm -rf "${app:?}" 2>/dev/null; then echo "Removed $app"
    else echo "Could not remove $app: drag it to the Bin." >&2; rc=1; fi
  done
  [ $found = 1 ] || echo "No Toolbox.app in /Applications or ~/Applications. If you keep it elsewhere, drag it to the Bin: opening it sets everything up again."
  rm -rf "$tb/actions" "$tb/status.d" "$tb/ssd-sync" "$tb/state" "$tb/logs"
  rm -f "$tb/lib.sh" "$tb/status.sh" "$tb/build" "$tb/uninstall.sh"
  # Their uninstallers live here, so these two stay until they have been run.
  [ $guard = 1 ] || rm -rf "$tb/hotspot-src"
  [ $netgate = 1 ] || rm -rf "$tb/netgate"
  if [ $purge = 1 ]; then
    rm -rf "$tb/my-actions" "$tb/hotspot"
    rm -f "$tb/config" "$tb/ssd-sync.conf" "$HOME/Library/Logs/toolbox-ssd-sync.log"
    [ $launch = 1 ] && defaults delete com.alessio.toolbox >/dev/null 2>&1
  fi
  rmdir "$tb" 2>/dev/null

  [ $rc = 1 ] || echo "Toolbox removed."
  [ $purge = 1 ] || [ ! -d "$tb" ] || echo "Your settings and scripts are still in $tb (--purge removes them)."
  if [ $guard = 1 ]; then
    echo; echo "The hotspot guard is still installed and still blocks on the iPhone hotspot. To remove it:"
    echo "  sudo bash \"$tb/hotspot-src/uninstall-guard.sh\" && rm -rf \"$tb/hotspot-src\""
  fi
  if [ $netgate = 1 ]; then
    echo; echo "netgate is still installed. To unwrap its jobs and remove it:"
    echo "  bash \"$tb/netgate/uninstall.sh\" && rm -rf \"$tb/netgate\""
  fi
  exit $rc
}
main "$@"
