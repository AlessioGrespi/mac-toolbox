#!/bin/bash
# Tests for install.sh, uninstall.sh, get.sh, the .dmg and the set-up the app does when it starts, in
# temporary homes. The app is only run with --setup-only, never with its menu.
#   bash tests/test_install.sh
# Everything runs under sandbox-exec: writes to your real Toolbox folders are refused, and so are
# launchctl, pkill, open and sudo. The "bare" runs also hide the developer tools, Homebrew and the
# optional apps, to look like a Mac fresh out of the box.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
REAL=$HOME
PASS=0; FAIL=0
ok()    { PASS=$((PASS + 1)); echo "ok   $*"; }
bad()   { FAIL=$((FAIL + 1)); echo "FAIL $*"; return 1; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }
not()   { ! "$@"; }

T=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/tbinstall.XXXXXX")" && pwd -P)
MNT="$T/mnt"
detach() { mount | grep -qF " on $MNT (" || return 0; hdiutil detach -quiet "$MNT" || hdiutil detach -quiet -force "$MNT"; }
trap 'detach; rm -rf "$T"' EXIT
trap 'exit 1' INT TERM
export TB_APPLICATIONS="$T/Applications"   # stands in for /Applications
mkdir "$TB_APPLICATIONS"
export TB_HOTSPOT_PLIST="$T/no-guard.plist" CALLS="$T/calls"
: > "$CALLS"

# ---- sandbox -----------------------------------------------------------------
cat > "$T/safe.sb" <<SB
(version 1)
(allow default)
(deny file-write* (subpath "/Applications") (subpath "$REAL/.toolbox") (subpath "$REAL/Applications") (subpath "$REAL/.config")
  (subpath "$REAL/.local") (subpath "$REAL/Library/LaunchAgents"))
(deny process-exec (literal "/bin/launchctl") (literal "/usr/bin/pkill") (literal "/usr/bin/open") (literal "/usr/bin/sudo"))
SB
cat "$T/safe.sb" - > "$T/bare.sb" <<SB
(deny file-read* (subpath "/Library/Developer") (subpath "/opt/homebrew") (subpath "/usr/local")
  (regex #"^/Applications/(Xcode|Docker|Adobe)") (literal "/private/var/db/xcode_select_link"))
(deny process-exec (literal "/usr/bin/git") (literal "/usr/bin/python3") (literal "/usr/bin/xcrun")
  (literal "/usr/bin/swiftc") (literal "/usr/bin/lipo"))
SB
# Commands that must not run are stubs that record the call (for scripts that keep our PATH).
mkdir "$T/live-stubs" "$T/dev-stubs"
stub() { printf '#!/bin/bash\necho "%s $*" >> "$CALLS"\nexit 1\n' "$2" > "$1/$2"; chmod +x "$1/$2"; }
for c in launchctl pkill pgrep open sudo defaults; do stub "$T/live-stubs" $c; done
for c in git python3 xcrun swiftc lipo; do stub "$T/dev-stubs" $c; done
P=/usr/bin:/bin:/usr/sbin:/sbin
safe() { local h=$1; shift; env -u TOOLBOX_DIR HOME="$h" PATH="$T/live-stubs:$P" sandbox-exec -f "$T/safe.sb" "$@"; }
bare() { local h=$1; shift; env -u TOOLBOX_DIR HOME="$h" PATH="$T/live-stubs:$T/dev-stubs:$P" sandbox-exec -f "$T/bare.sb" "$@"; }
newhome() { mkdir -p "$T/$1/Library/Logs"; echo "$T/$1"; }
tree() { (cd "$1" && find . ! -name .DS_Store | sort); }

check "bare sandbox: xcode-select finds no tools" not bare "$T" xcode-select -p 2>/dev/null
check "bare sandbox: git, python3, swiftc cannot run" not bare "$T" /bin/bash -c '/usr/bin/git --version || /usr/bin/python3 -V || /usr/bin/swiftc -version' 2>/dev/null

# ---- builds, side by side ------------------------------------------------------
echo "# build"
REL="$T/release"; HS=$(newhome from-source)
scripts/build-release.sh "$REL" > "$T/build.log" 2>&1 & b1=$!
safe "$HS" /bin/bash install.sh --no-launch > "$T/source.log" 2>&1 & b2=$!
wait $b1; rc=$?; check "build-release.sh" [ $rc = 0 ] || cat "$T/build.log"
wait $b2; rc=$?; check "install from a checkout" [ $rc = 0 ] || cat "$T/source.log"
check "checkout install: app built and signed" codesign --verify --deep --strict "$HS/Applications/Toolbox.app"
check "checksum files match the zip and the dmg" sh -c 'cd "$1" && shasum -a 256 -c mac-toolbox.zip.sha256 Toolbox.dmg.sha256 >/dev/null 2>&1' _ "$REL"
mkdir "$T/x"; ditto -x -k "$REL/mac-toolbox.zip" "$T/x"; B="$T/x/mac-toolbox"; BIN="$B/Toolbox.app/Contents/MacOS/Toolbox"
both_archs() { local x; x=" $(lipo -archs "$1/Contents/MacOS/Toolbox") "; case "$x" in *" arm64 "*) ;; *) return 1 ;; esac; case "$x" in *" x86_64 "*) ;; *) return 1 ;; esac; }
check "binary has arm64 and x86_64" both_archs "$B/Toolbox.app"
for a in arm64 x86_64; do
  check "$a slice targets macOS 13.0" sh -c 'xcrun vtool -arch "$2" -show-build "$1" | grep -q "minos 13.0"' _ "$BIN" "$a"
done
check "bundled app: signature valid" codesign --verify --deep --strict "$B/Toolbox.app"
check "bundle has no source app or junk" sh -c '[ -z "$(find "$1" -name "*.swift" -o -name .DS_Store -o -name "._*")" ]' _ "$B"

# ---- release bundle on a bare Mac ----------------------------------------------
echo "# release bundle, bare Mac"
H=$(newhome bare); TB="$H/.toolbox"
bare "$H" /bin/bash "$B/install.sh" --no-launch > "$T/out" 2>&1; rc=$?
check "installs with no developer tools" [ $rc = 0 ] || cat "$T/out"
check "app installed, signature intact" codesign --verify --deep --strict "$H/Applications/Toolbox.app"
check "same files as an install from a checkout" [ "$(tree "$TB")" = "$(tree "$HS/.toolbox")" ]
check "config is the example" cmp -s "$TB/config" config.example
bare "$H" /bin/bash "$ROOT/install.sh" --no-launch > "$T/out" 2>&1; rc=$?
check "checkout without tools: refused, says how to get them" sh -c '[ "$1" != 0 ] && grep -q "xcode-select --install" "$2"' _ $rc "$T/out"
check "unknown option refused" not bare "$H" /bin/bash "$B/install.sh" --nope 2>/dev/null

echo "# empty config, bare Mac"
mkdir -p "$TB/state"; echo "No new software available." > "$TB/state/macos-updates"   # don't ask Apple
bare "$H" /bin/bash "$TB/status.sh" > "$T/status" 2> "$T/err"; rc=$?
check "status.sh: exit 0, silent stderr" sh -c '[ "$1" = 0 ] && [ ! -s "$2" ]' _ $rc "$T/err" || cat "$T/err"
check "status.sh: lines well formed" not grep -vE '^(s=[a-z0-9-]+\|(ok|warn|crit|info)\|[^|]+\|[a-z0-9-]*|badge=.+|notify=[^|]+\|.+)$' "$T/status"
check "status.sh: core rows there" sh -c 'grep -q "^s=disk|" "$1" && grep -q "^s=memory|" "$1"' _ "$T/status"
check "status.sh: no rows for absent things" not grep -E '^s=(nas|lightroom|netlog|ssd|netgate|services\|.*: none)' "$T/status"
check "status.sh: updates row is macOS only" grep -qx 's=updates|info|⬆️ Updates: macOS up to date|macos-updates' "$T/status"

# visible: ids of the menu items shown, evaluated the way Toolbox.swift does.
header() { head -30 "$2" | sed -n "s/^# $1: //p" | head -1; }
visible() {
  local f w s
  for f in "$TB"/actions/*/*.sh; do
    w=$(header when "$f"); s=$(header state "$f")
    if [ -n "$w" ]; then
      TOOLBOX_DIR="$TB" /bin/bash -c '. "$TOOLBOX_DIR/lib.sh"; '"$w"' >/dev/null' 2>> "$T/err" || continue
    fi
    [ -z "$s" ] || TOOLBOX_DIR="$TB" /bin/bash -c '. "$TOOLBOX_DIR/lib.sh"; '"$s"' >/dev/null' 2>> "$T/err"
    basename "$f" .sh | sed -E 's/^[0-9]+[ _-]+//'
  done
}
export T TB; export -f header visible
: > "$T/err"; bare "$H" /bin/bash -c visible > "$T/ids"
check "when/state tests: silent stderr" [ ! -s "$T/err" ] || cat "$T/err"
hidden_ok=1
for i in mount-nas unmount-nas open-lightroom open-photography backup-lightroom-catalogue deliver-photos \
  photo-deliveries netlog-today netlog-week worktrees worktrees-remove-merged postgres-17 postgres-16 docker \
  lmstudio-server lmstudio-models brew-outdated brew-upgrade claude-update ssd-sync-now ssd-sync-preview \
  ssd-sync-auto ssd-sync-setup ssd-sync-log; do
  ls "$TB"/actions/*/*-"$i.sh" >/dev/null 2>&1 || { bad "no such action: $i"; hidden_ok=0; }
  grep -qx "$i" "$T/ids" && { bad "$i is shown but its tool or setting is absent"; hidden_ok=0; }
done
check "items for absent tools and settings are hidden" [ $hidden_ok = 1 ]
for i in network-info speed-test system-data-report system-data-cleanup macos-updates keep-awake top-processes hotspot; do
  grep -qx "$i" "$T/ids" || bad "$i is hidden on a bare Mac"
done
# lib.sh resets PATH, so the stubs can't see these: check the text of what a menu refresh runs.
sed 's/#.*//' "$TB/status.sh" "$TB"/status.d/*.sh "$TB"/actions/*/*-hotspot.sh > "$T/refresh"
grep -hE '^# (when|state): ' "$TB"/actions/*/*.sh >> "$T/refresh"
check "a menu refresh never runs a developer-tool shim" not grep -E '(^|[^A-Za-z_/.-])(git|python3|xcrun|swiftc) ' "$T/refresh"
bare "$H" env TOOLBOX_DIR="$TB" /bin/bash "$(ls "$TB"/actions/*/*-hotspot.sh)" menu > "$T/hs"
check "hotspot menu: says to run xcode-select --install, no install item" sh -c 'grep -qx "header=xcode-select --install" "$1" && ! grep -q "^item=" "$1"' _ "$T/hs"

echo "# settings"
lib() { printf '%s\n' "$1" > "$T/tb-lib/config"; TOOLBOX_DIR="$T/tb-lib" LR_BACKUP_DIR=/env /bin/bash -c '. bin/lib.sh; echo "$NAS_MOUNT|$LR_BACKUP_DIR"'; }
mkdir "$T/tb-lib"
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: want '$3', got '$2'"; }
is "nothing set: no NAS paths" "$(lib '')" "|"
is "backup folder follows NAS_MOUNT from config" "$(lib 'NAS_MOUNT=/Volumes/Share')" "/Volumes/Share|/Volumes/Share/Lightroom Catalogue Backups"
is "explicit LR_BACKUP_DIR wins" "$(lib 'NAS_MOUNT=/Volumes/Share; LR_BACKUP_DIR=/Volumes/B/x')" "/Volumes/Share|/Volumes/B/x"
is "NAS_MOUNT=/ counts as not set" "$(lib 'NAS_MOUNT=/')" "|"
is "relative NAS_MOUNT counts as not set" "$(lib 'NAS_MOUNT=Share')" "|"
is "trailing slash dropped" "$(lib 'NAS_MOUNT=/Volumes/Share/' | cut -d'|' -f1)" "/Volumes/Share"
for i in unmount-nas open-photography backup-lightroom-catalogue ssd-sync-setup; do
  out=$(bare "$H" env TOOLBOX_DIR="$TB" /bin/bash "$(ls "$TB"/actions/*/*-"$i.sh")" /Volumes/none 2>&1); rc=$?
  check "$i run with no NAS: stops ($out)" [ $rc != 0 ]
done
check "no SSD sync files written" [ ! -e "$TB/ssd-sync.conf" ]

# ---- re-install ------------------------------------------------------------------
echo "# re-install"
printf 'NAS_URL="smb://nas.local/Share"\nNAS_MOUNT="/Volumes/Share"\n' > "$TB/config"
mkdir -p "$TB/my-actions/1 Mine" "$TB/hotspot" "$H/Library/LaunchAgents"
echo 'echo mine' > "$TB/my-actions/1 Mine/10-mine.sh"
echo 'x|Edited|on|' > "$TB/hotspot/groups.conf"
echo stale > "$TB/actions/stale.sh"
echo old > "$H/Library/LaunchAgents/com.alessio.toolbox.ssd-sync.plist"
cp "$TB/config" "$T/config.want"
bare "$H" /bin/bash "$B/install.sh" --no-launch > "$T/out" 2>&1; rc=$?
check "re-install" [ $rc = 0 ] || cat "$T/out"
check "config kept" cmp -s "$TB/config" "$T/config.want"
check "my-actions kept" grep -q mine "$TB/my-actions/1 Mine/10-mine.sh"
check "edited groups.conf kept" grep -q Edited "$TB/hotspot/groups.conf"
check "stale managed file removed" [ ! -e "$TB/actions/stale.sh" ]
check "SSD sync agent refreshed" grep -q "$H/.toolbox/ssd-sync/ssd-sync.sh" "$H/Library/LaunchAgents/com.alessio.toolbox.ssd-sync.plist"
cp "$TB/hotspot-src/groups.conf" "$TB/hotspot/groups.conf"; echo '# older' >> "$TB/hotspot-src/groups.conf"; echo '# older' >> "$TB/hotspot/groups.conf"
bare "$H" /bin/bash "$B/install.sh" --no-launch >/dev/null 2>&1
check "unedited groups.conf updated" cmp -s "$TB/hotspot/groups.conf" hotspot/groups.conf
bare "$H" /bin/bash -c visible > "$T/ids"
check "NAS set: its items appear" sh -c 'grep -qx mount-nas "$1" && grep -qx ssd-sync-setup "$1"' _ "$T/ids"

# ---- netgate from the installed copy -----------------------------------------------
echo "# netgate from ~/.toolbox"
printf '#!/bin/bash\nexit 0\n' > "$T/launchctl"; chmod +x "$T/launchctl"
ng() { local s=$1; shift; NETGATE_LAUNCHCTL="$T/launchctl" bare "$H" /bin/bash "$TB/netgate/$s" "$@"; }
job="$H/Library/LaunchAgents/com.example.job.plist"
plutil -create xml1 "$job"; plutil -insert ProgramArguments -json '["/usr/bin/true"]' "$job"
out=$(ng install.sh 2>&1); rc=$?
check "no labels: installs the tools, wraps nothing, says so" sh -c '[ "$1" = 0 ] && [ -x "$2/.local/bin/netgate" ] && echo "$3" | grep -q "no jobs"' _ $rc "$H" "$out"
ng install.sh com.example.job >/dev/null 2>&1
check "label given: job wrapped" grep -q when-online "$job"

# ---- uninstall -------------------------------------------------------------------------
echo "# uninstall"
other() { mkdir -p "$1/Contents"; plutil -create xml1 "$1/Contents/Info.plist"; plutil -insert CFBundleIdentifier -string com.example.toolbox "$1/Contents/Info.plist"; }
other "$TB_APPLICATIONS/Toolbox.app"
touch "$TB/ssd-sync.conf"
bare "$H" /bin/bash "$TB/uninstall.sh" --no-launch > "$T/out" 2>&1; rc=$?
check "uninstall from ~/.toolbox" [ $rc = 0 ] || cat "$T/out"
check "app and SSD sync agent gone" sh -c '[ ! -e "$1/Applications/Toolbox.app" ] && [ ! -e "$1/Library/LaunchAgents/com.alessio.toolbox.ssd-sync.plist" ]' _ "$H"
is "only the user's files and netgate are left" "$(ls "$TB" | tr '\n' ' ')" "config hotspot my-actions netgate ssd-sync.conf "
check "config unchanged" cmp -s "$TB/config" "$T/config.want"
check "a different Toolbox.app in /Applications is left alone" [ -f "$TB_APPLICATIONS/Toolbox.app/Contents/Info.plist" ]
rm -rf "$TB_APPLICATIONS/Toolbox.app"
check "points to the netgate uninstaller, not the guard's" sh -c 'grep -q "netgate/uninstall.sh" "$1" && ! grep -q uninstall-guard "$1"' _ "$T/out"
ng uninstall.sh > "$T/out" 2>&1
check "netgate uninstall finds and unwraps the job without a labels file" not grep -q when-online "$job"
check "netgate removed" sh -c '[ ! -e "$1/.local/bin/netgate" ] && [ ! -e "$1/.local/bin/when-online" ]' _ "$H"

bare "$H" /bin/bash "$B/install.sh" --no-launch >/dev/null 2>&1
touch "$T/guard.plist"
TB_HOTSPOT_PLIST="$T/guard.plist" bare "$H" /bin/bash "$TB/uninstall.sh" --no-launch > "$T/out" 2>&1
check "guard installed: points to its uninstaller and keeps it" sh -c 'grep -q "sudo bash .*hotspot-src/uninstall-guard.sh" "$1" && [ -f "$2/hotspot-src/uninstall-guard.sh" ]' _ "$T/out" "$TB"
bare "$H" /bin/bash "$B/uninstall.sh" --purge --no-launch > "$T/out" 2>&1
check "--purge removes ~/.toolbox" [ ! -e "$TB" ] || ls -A "$TB"

# ---- /Applications ------------------------------------------------------------------------
echo "# app in /Applications"
ditto "$B/Toolbox.app" "$TB_APPLICATIONS/Toolbox.app"; echo old > "$TB_APPLICATIONS/Toolbox.app/Contents/Resources/old"
A=$(newhome apps)
bare "$A" /bin/bash "$B/install.sh" --no-launch >/dev/null 2>&1
check "install.sh updates the copy in /Applications, makes no second one" [ ! -e "$TB_APPLICATIONS/Toolbox.app/Contents/Resources/old" -a ! -e "$A/Applications/Toolbox.app" ]
mkdir -p "$A/Applications"; other "$A/Applications/Toolbox.app"
bare "$A" /bin/bash "$A/.toolbox/uninstall.sh" --no-launch > "$T/out" 2>&1; rc=$?
check "uninstall removes it from /Applications" [ $rc = 0 -a ! -e "$TB_APPLICATIONS/Toolbox.app" ] || cat "$T/out"
check "a different Toolbox.app in ~/Applications is left alone" [ -f "$A/Applications/Toolbox.app/Contents/Info.plist" ]
bare "$A" /bin/bash "$B/install.sh" --no-launch > "$T/out" 2>&1; rc=$?
check "install.sh refuses to replace a different app" [ $rc != 0 -a -f "$A/Applications/Toolbox.app/Contents/Info.plist" ]

# ---- .dmg and first launch -----------------------------------------------------------------
echo "# .dmg"
D=$(newhome dmg); DB="$D/.toolbox"
setup() { bare "$D" "$1/Contents/MacOS/Toolbox" --setup-only > "$T/out" 2>&1; }
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MNT" "$REL/Toolbox.dmg"
check "dmg: app and a link to /Applications" [ -d "$MNT/Toolbox.app" -a "$(readlink "$MNT/Applications")" = /Applications ]
setup "$MNT/Toolbox.app"; rc=$?
check "fresh set-up, run straight from the dmg" [ $rc = 0 ] || cat "$T/out"
ditto "$MNT/Toolbox.app" "$TB_APPLICATIONS/Toolbox.app"
detach
check "dmg detached" [ ! -e "$MNT/Toolbox.app" ]
APPD="$TB_APPLICATIONS/Toolbox.app"
check "copy from the dmg: codesign --verify --deep --strict" codesign --verify --deep --strict "$APPD"
check "copy from the dmg: both architectures" both_archs "$APPD"
check "same ~/.toolbox as install.sh makes" diff -r "$HS/.toolbox" "$DB"
check "nothing in it points at the dmg or the app" not grep -rqF -e "$MNT" -e "$TB_APPLICATIONS" "$DB"
mkdir -p "$DB/state"; echo "No new software available." > "$DB/state/macos-updates"
check "status.sh works with the dmg gone" sh -c 'echo "$1" | grep -q "^s=disk|"' _ "$(bare "$D" /bin/bash "$DB/status.sh" 2>&1)"

echo "# later launches"
echo mark > "$DB/actions/mark.sh"
setup "$APPD"; rc=$?
check "same build: nothing is copied again" [ $rc = 0 -a -e "$DB/actions/mark.sh" ] || cat "$T/out"
printf 'NAS_URL="smb://nas.local/Share"\n' > "$DB/config"; cp "$DB/config" "$T/config.want"
mkdir -p "$DB/my-actions/1 Mine" "$DB/hotspot"; echo 'echo mine' > "$DB/my-actions/1 Mine/10-mine.sh"
echo 'x|Edited|on|' > "$DB/hotspot/groups.conf"
echo 0.9-older > "$DB/build"
setup "$APPD"; rc=$?
check "different build: updated, stamp too" [ $rc = 0 -a ! -e "$DB/actions/mark.sh" -a "$(cat "$DB/build")" = "$(cat "$APPD/Contents/Resources/build")" ] || cat "$T/out"
check "update keeps config, my-actions and an edited groups.conf" sh -c 'cmp -s "$1/config" "$2" && grep -q mine "$1/my-actions/1 Mine/10-mine.sh" && grep -q Edited "$1/hotspot/groups.conf"' _ "$DB" "$T/config.want"
rm "$DB/lib.sh"; setup "$APPD"
check "missing file: set up again" [ -f "$DB/lib.sh" ]

# A browser marks the app as downloaded; the scripts must not inherit that. (Only the files the
# set-up reads are marked: running a marked binary would bring up a Gatekeeper dialog.)
Q=$(newhome marked); xattr -r -w com.apple.quarantine "0081;00000000;Safari;" "$APPD/Contents/Resources"
D=$Q; setup "$APPD"; rc=$?
check "quarantine is not passed on to ~/.toolbox" [ $rc = 0 -a -z "$(xattr -r "$Q/.toolbox" | grep quarantine)" ]

F=$(newhome broken); echo "in the way" > "$F/.toolbox"
D=$F; setup "$APPD"; rc=$?
check "set-up fails: exit status and a message ($(head -1 "$T/out"))" [ $rc != 0 -a -s "$T/out" ]
P2=$(newhome partial); plist="$P2/Library/LaunchAgents/com.alessio.toolbox.ssd-sync.plist"
mkdir -p "$P2/.toolbox" "$P2/Library/LaunchAgents"; echo 0.9-older > "$P2/.toolbox/build"
echo old > "$plist"; chmod 400 "$plist"          # can't be refreshed: fails near the end
D=$P2; setup "$APPD"; rc=$?; chmod 600 "$plist"
check "set-up stops half way: no build stamp, so it is repeated" [ $rc != 0 -a ! -e "$P2/.toolbox/build" ]
setup "$APPD"; rc=$?; check "…and then works" [ $rc = 0 -a -f "$P2/.toolbox/build" ] || cat "$T/out"

# With launchctl allowed (a stub), as the app calls it: only when the agent's plist changed.
S="$APPD/Contents/Resources/bin/setup.sh"
echo old > "$plist"
CALLS="$T/calls2" bare "$P2" /bin/bash "$S" >/dev/null 2>&1; CALLS="$T/calls3" bare "$P2" /bin/bash "$S" >/dev/null 2>&1
check "set-up reloads a changed SSD agent once, and calls nothing else" [ "$(cut -d' ' -f1,2 "$T/calls2" | tr '\n' ' ')" = "launchctl bootout launchctl bootstrap " -a ! -e "$T/calls3" ]
bare "$P2" /bin/bash "$P2/.toolbox/uninstall.sh" --purge --no-launch >/dev/null 2>&1
check "uninstall removes the copy from the dmg and its set-up" [ ! -e "$APPD" -a ! -e "$P2/.toolbox" ]

# ---- get.sh ------------------------------------------------------------------------------
echo "# get.sh"
G=$(newhome get); mkdir "$T/get-tmp"
get() { TMPDIR="$T/get-tmp" TOOLBOX_BASE_URL="file://$1" bare "$G" /bin/bash -s -- --no-launch; }
sed '$d' get.sh | get "$REL" > "$T/out" 2>&1
check "cut-short download of get.sh runs nothing" [ ! -e "$G/.toolbox" ]
mkdir "$T/evil"; cp "$REL"/* "$T/evil/"; echo x >> "$T/evil/mac-toolbox.zip"
get "$T/evil" < get.sh > "$T/out" 2>&1; rc=$?
check "bad checksum: refused, nothing installed" sh -c '[ "$1" != 0 ] && grep -q "Checksum mismatch" "$2" && [ ! -e "$3/.toolbox" ] && [ ! -e "$3/Applications" ]' _ $rc "$T/out" "$G"
: > "$T/evil/mac-toolbox.zip.sha256"
get "$T/evil" < get.sh > "$T/out" 2>&1; rc=$?
check "empty checksum file: refused" sh -c '[ "$1" != 0 ] && [ ! -e "$2/.toolbox" ]' _ $rc "$G"
get "$T/nowhere" < get.sh > "$T/out" 2>&1; rc=$?
check "missing download: fails" sh -c '[ "$1" != 0 ] && [ ! -e "$2/.toolbox" ]' _ $rc "$G"
get "$REL" < get.sh > "$T/out" 2>&1; rc=$?
check "installs through file://" [ $rc = 0 ] || cat "$T/out"
check "get.sh: app and scripts in place" sh -c 'codesign --verify --deep --strict "$1/Applications/Toolbox.app" && [ -f "$1/.toolbox/status.sh" ]' _ "$G"
check "get.sh: temp files cleaned up" [ -z "$(ls -A "$T/get-tmp")" ]

check "no launchctl, pkill, open, sudo, defaults or developer tool was called" [ ! -s "$CALLS" ] || cat "$CALLS"
echo; echo "$PASS passed, $FAIL failed"
[ $FAIL = 0 ]
