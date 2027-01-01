#!/bin/bash
# End-to-end test of ssd-sync.sh with a throwaway disk image as the "SSD" and a temp folder as the NAS.
# No real NAS, no launchd. Run: bash tests/test_ssd_sync.sh
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
pass=0; fail=0
ok()  { echo "ok   $*"; pass=$((pass+1)); }
bad() { echo "FAIL $*"; fail=$((fail+1)); }

vol=/Volumes/TbTestSSD
hdiutil create -quiet -size 20m -fs APFS -volname TbTestSSD "$T/ssd.dmg" || { echo "hdiutil create failed"; exit 1; }
hdiutil attach -quiet "$T/ssd.dmg" || { echo "hdiutil attach failed"; exit 1; }
cleanup() { hdiutil detach -quiet "$vol" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT

mkdir -p "$vol/Photos/2026" "$T/nas"
echo one > "$vol/Photos/2026/a.txt"; echo "two words" > "$vol/Photos/2026/b c.txt"; touch "$vol/._junk" "$vol/.DS_Store"

export TOOLBOX_DIR="$T/tb" HOME="$T/home"   # the log goes to $HOME/Library/Logs
mkdir -p "$HOME/Library/Logs"
mkdir -p "$TOOLBOX_DIR/ssd-sync"
cp "$here/bin/lib.sh" "$TOOLBOX_DIR/"
cp "$here/ssd-sync/ssd-sync.sh" "$TOOLBOX_DIR/ssd-sync/"
cat > "$TOOLBOX_DIR/config" <<EOF
NAS_MOUNT="$T/nas"
nas_mounted() { true; }
NAS_URL="smb://test.invalid/nas"
notify() { echo "\$1: \$2" >> "$T/notes"; }
EOF
uuid=$(diskutil info "$vol" | awk -F': *' '/Volume UUID/{print $2; exit}')
cat > "$TOOLBOX_DIR/ssd-sync.conf" <<EOF
SSD_VOLUME="$vol"
SSD_UUID="$uuid"
NAS_DEST="$T/nas/SSD Backup/TbTestSSD"
SSD_SYNC_AUTO=yes
SSD_SYNC_DELETE=no
EOF
S="$TOOLBOX_DIR/ssd-sync/ssd-sync.sh"
D="$T/nas/SSD Backup/TbTestSSD"

bash "$S" preview >/dev/null 2>&1
[ ! -e "$D/Photos" ] && ok "preview copies nothing" || bad "preview copied files"

bash "$S" now > "$T/out" 2>&1; rc=$?
[ $rc -eq 0 ] && ok "sync exit 0" || { bad "sync exit $rc"; cat "$T/out"; }
[ "$(cat "$D/Photos/2026/a.txt" 2>/dev/null)" = one ] && ok "file copied" || bad "a.txt missing"
[ -f "$D/Photos/2026/b c.txt" ] && ok "file with spaces copied" || bad "spaced file missing"
[ ! -e "$D/._junk" ] && [ ! -e "$D/.DS_Store" ] && ok "macOS junk excluded" || bad "junk copied"
[ -f "$TOOLBOX_DIR/state/ssd-sync-last" ] && ok "last-sync stamp written" || bad "no stamp"

rm "$vol/Photos/2026/a.txt"
bash "$S" now >/dev/null 2>&1
[ -f "$D/Photos/2026/a.txt" ] && ok "no-delete mode keeps NAS copy of a file deleted on the SSD" || bad "deleted on NAS"

echo "SSD_SYNC_DELETE=yes" >> "$TOOLBOX_DIR/ssd-sync.conf"
bash "$S" now > "$T/out" 2>&1
[ ! -f "$D/Photos/2026/a.txt" ] && ok "mirror mode removes it from the copy" || { bad "mirror mode kept it"; cat "$T/out"; }
ls -R "$T/nas/SSD Backup/.ssd-sync-deleted" 2>/dev/null | grep -q a.txt && ok "…and keeps it in .ssd-sync-deleted" || bad "deleted file not kept"

# auto mode: off home Wi-Fi (fake gateway list) -> nothing happens
echo 'HOME_GATEWAYS="203.0.113.1"' >> "$TOOLBOX_DIR/config"
echo new > "$vol/new.txt"
bash "$S" auto; [ ! -f "$D/new.txt" ] && ok "auto skips when not on home Wi-Fi" || bad "auto synced off home"
# auto on home Wi-Fi but inside the min gap -> nothing
echo "HOME_GATEWAYS=\"$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')\"" >> "$TOOLBOX_DIR/config"
bash "$S" auto; [ ! -f "$D/new.txt" ] && ok "auto respects the minimum gap" || bad "auto ignored gap"
echo 0 > "$TOOLBOX_DIR/state/ssd-sync-last"
bash "$S" auto; [ -f "$D/new.txt" ] && ok "auto syncs at home when due" || bad "auto did not sync"

# no NAS set -> refuses, writes nothing
cp "$TOOLBOX_DIR/config" "$T/config.bak"; echo 'NAS_MOUNT="/"' >> "$TOOLBOX_DIR/config"
bash "$S" now > "$T/out" 2>&1 && bad "synced with no NAS set" || { grep -q "No NAS set" "$T/out" && ok "no NAS set: refused" || bad "no NAS set: wrong message"; }
cp "$T/config.bak" "$TOOLBOX_DIR/config"

grep -q "1 file(s) copied" "$T/notes" && ok "auto notifies with the number of files copied" || { bad "no copied notification"; cat "$T/notes"; }

# nothing new -> silent
: > "$T/notes"; echo 0 > "$TOOLBOX_DIR/state/ssd-sync-last"
bash "$S" auto; [ ! -s "$T/notes" ] && ok "auto is silent when there was nothing to copy" || bad "notified for nothing"

# failing syncs: one notification, rsync's error in the log, no retry inside the gap, cleared on success
echo secret > "$vol/locked.txt"; chmod 000 "$vol/locked.txt"
F="$TOOLBOX_DIR/state/ssd-sync-failed"; L="$HOME/Library/Logs/toolbox-ssd-sync.log"
echo 0 > "$TOOLBOX_DIR/state/ssd-sync-last"
bash "$S" auto; [ -f "$F" ] && [ "$(grep -c failed "$T/notes")" = 1 ] && ok "failure is recorded and notified" || bad "failure not notified"
grep -q "rsync.*ermission denied" "$L" && ok "rsync's error is in the log" || bad "rsync's error not logged"
n=$(grep -c FAILED "$L"); bash "$S" auto
[ "$(grep -c FAILED "$L")" = "$n" ] && ok "no retry inside the gap after a failure" || bad "retried straight away"
touch -t 202001010000 "$F"; bash "$S" auto
[ "$(grep -c FAILED "$L")" = $((n+1)) ] && [ "$(grep -c failed "$T/notes")" = 1 ] && ok "repeat failure is not notified again" || bad "repeat failure notified or not tried"
chmod 644 "$vol/locked.txt"; touch -t 202001010000 "$F"

# the status script (run by Toolbox.app) starts the sync
mkdir -p "$TOOLBOX_DIR/status.d"; cp "$here/status.d/ssd-sync.sh" "$TOOLBOX_DIR/status.d/"
bash "$TOOLBOX_DIR/status.d/ssd-sync.sh" | grep -q "sync failing" && ok "status row shows the failure" || bad "status row hides the failure"
for i in $(seq 1 50); do [ -f "$D/locked.txt" ] && [ ! -f "$F" ] && break; sleep 0.1; done
[ -f "$D/locked.txt" ] && [ ! -f "$F" ] && ok "status script starts the sync; success clears the failure" || bad "status script did not sync"

# wrong UUID -> treated as not present
sed -i '' "s/^SSD_UUID=.*/SSD_UUID=\"00000000-0000-0000-0000-000000000000\"/" "$TOOLBOX_DIR/ssd-sync.conf"
bash "$S" now >/dev/null 2>&1 && bad "synced a drive with the wrong UUID" || ok "other drive with same name is ignored"

echo; echo "$pass passed, $fail failed"; [ $fail -eq 0 ]
