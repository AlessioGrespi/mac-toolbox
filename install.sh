#!/bin/bash
# install.sh [--no-launch]: install Toolbox for this user and (re)launch it.
#   Toolbox.app   built here from a checkout, or the prebuilt one in a release. Goes to
#                 ~/Applications, or replaces the copy in /Applications if that is where you have it
#   ~/.toolbox    the scripts, set up by bin/setup.sh (the app does the same when it starts)
# Safe to re-run. Never touches ~/.toolbox/config, ~/.toolbox/my-actions or your settings files.
# Root parts (hotspot guard) are installed from the menu; netgate has its own netgate/install.sh.
# --no-launch only writes files: it doesn't quit or open the app, or call launchctl.
set -euo pipefail
cd "$(dirname "$0")"

LAUNCH=1
for a in "$@"; do
  case "$a" in
    --no-launch) LAUNCH=0 ;;
    *) echo "Usage: install.sh [--no-launch]" >&2; exit 2 ;;
  esac
done

: "${HOME:?HOME is not set}"
[ "$(id -u)" != 0 ] || { echo "Run this from your own account, without sudo." >&2; exit 1; }
os=$(sw_vers -productVersion)
[ "${os%%.*}" -ge 13 ] || { echo "Toolbox needs macOS 13 or later (this is $os)." >&2; exit 1; }

is_toolbox() { [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null)" = com.alessio.toolbox ]; }
APP="$HOME/Applications/Toolbox.app"
sys="${TB_APPLICATIONS:-/Applications}"     # override: tests
if is_toolbox "$sys/Toolbox.app" && [ -w "$sys" ] && [ -w "$sys/Toolbox.app" ]; then APP="$sys/Toolbox.app"; fi
if [ -e "$APP" ] && ! is_toolbox "$APP"; then
  echo "$APP is a different app: move or rename it first." >&2; exit 1
fi

# The app comes first, so a failed build leaves an existing install as it was.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/toolbox-install.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
if [ -d Toolbox.app ]; then
  new=Toolbox.app
else
  # Without developer tools swiftc is a shim that opens an install dialog: ask xcode-select.
  xcode-select -p >/dev/null 2>&1 || {
    echo "Building from source needs Apple's Command Line Tools: run xcode-select --install first." >&2
    echo "The release needs no tools: see Install in README.md." >&2
    exit 1; }
  new="$tmp/Toolbox.app"
  echo "Building Toolbox.app…"
  scripts/build-app.sh "$new"
fi

if [ $LAUNCH = 1 ]; then /bin/bash "$new/Contents/Resources/bin/setup.sh"
else /bin/bash "$new/Contents/Resources/bin/setup.sh" --no-launch; fi

# Quit the running copy, wherever it is, but not another app that is also called Toolbox.
if [ $LAUNCH = 1 ]; then
  for pid in $(pgrep -x Toolbox); do
    exe=$(ps -o comm= -p "$pid") || continue
    if is_toolbox "${exe%/Contents/MacOS/Toolbox}"; then kill "$pid" || true; fi
  done
fi
mkdir -p "$(dirname "$APP")"
rm -rf "${APP:?}"
ditto "$new" "$APP"
if [ $LAUNCH = 1 ]; then
  sleep 0.5
  open "$APP"
fi
echo "Installed $APP"
