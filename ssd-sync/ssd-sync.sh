#!/bin/bash
# ssd-sync.sh: copy the external SSD to the NAS, one way (SSD -> NAS).
#   ssd-sync.sh auto      started by Toolbox.app every minute (status.d/ssd-sync.sh); syncs only when the
#                         SSD is plugged in, you're on home Wi-Fi and the last try is older than SSD_SYNC_MIN_GAP
#                         NOT from launchd: macOS refuses launchd jobs access to external and network drives.
#   ssd-sync.sh now       sync now (from the Toolbox menu)
#   ssd-sync.sh preview   dry run: list what would be copied
# Config: ~/.toolbox/ssd-sync.conf (written by "Set up SSD sync…"):
#   SSD_VOLUME=/Volumes/<name>  SSD_UUID=<volume uuid>  NAS_DEST=<folder on the NAS>
#   SSD_SYNC_AUTO=yes|no  SSD_SYNC_DELETE=no|yes  SSD_SYNC_MIN_GAP=3600
# Deletions: by default nothing is ever deleted on the NAS. With SSD_SYNC_DELETE=yes the NAS copy
# mirrors the SSD: files deleted on the SSD are moved to <NAS_DEST>/../.ssd-sync-deleted/<date>/.
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"

mode=${1:-now}
LOG="$HOME/Library/Logs/toolbox-ssd-sync.log"
LOCK="$STATE/ssd-sync.lock"
LAST="$STATE/ssd-sync-last"
FAILED="$STATE/ssd-sync-failed"   # exists while syncs are failing; its mtime is the last failed try
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }
say() { echo "$*"; log "$*"; }
# Record a failure; in auto mode notify only for the first one in a row.
failed() {
  [ "$mode" = preview ] && return
  [ "$mode" = auto ] && [ ! -f "$FAILED" ] && notify "SSD sync failed" "$1"
  echo "$1" > "$FAILED"
}

[ -f "$SSD_SYNC_CONF" ] || { [ "$mode" = auto ] && exit 0; echo "Not set up yet: use 'Set up SSD sync…'"; exit 1; }
[ -n "$NAS_MOUNT" ] || { [ "$mode" = auto ] && exit 0; echo "No NAS set: add NAS_URL and NAS_MOUNT to $TOOLBOX_DIR/config"; exit 1; }
SSD_SYNC_AUTO=yes; SSD_SYNC_DELETE=no; SSD_SYNC_MIN_GAP=3600
. "$SSD_SYNC_CONF"

ssd_present() {
  [ -d "$SSD_VOLUME" ] || return 1
  [ -z "$SSD_UUID" ] && return 0
  [ "$(diskutil info "$SSD_VOLUME" 2>/dev/null | awk -F': *' '/Volume UUID/{print $2; exit}')" = "$SSD_UUID" ]
}

if [ "$mode" = auto ]; then
  [ "$SSD_SYNC_AUTO" = yes ] || exit 0
  ssd_present || exit 0
  on_home_wifi || exit 0
  if [ -f "$LAST" ] && [ $(( $(now) - $(cat "$LAST") )) -lt "$SSD_SYNC_MIN_GAP" ]; then exit 0; fi
  if [ -f "$FAILED" ] && [ $(( $(now) - $(stat -f %m "$FAILED") )) -lt "$SSD_SYNC_MIN_GAP" ]; then exit 0; fi
else
  ssd_present || { echo "The SSD isn't plugged in ($SSD_VOLUME)."; exit 1; }
fi

# One sync at a time (the app tries again every minute while this one runs).
if ! mkdir "$LOCK" 2>/dev/null; then
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +720 2>/dev/null)" ]; then rm -rf "$LOCK"; mkdir "$LOCK"
  else [ "$mode" = auto ] && exit 0; echo "A sync is already running."; exit 1; fi
fi
trap 'rm -rf "$LOCK"' EXIT

mount_nas || { say "Couldn't mount the NAS ($NAS_URL)"; failed "Couldn't mount the NAS"; exit 1; }
mkdir -p "$NAS_DEST" || { say "Can't create $NAS_DEST"; failed "Can't create $NAS_DEST"; exit 1; }

name=$(basename "$SSD_VOLUME")
args=(-rt --modify-window=2 --stats
      --exclude=.Spotlight-V100 --exclude=.fseventsd --exclude=.Trashes --exclude=.TemporaryItems
      --exclude=.DocumentRevisions-V100 --exclude=.DS_Store --exclude='._*' --exclude='$RECYCLE.BIN'
      --exclude='System Volume Information')
[ "$mode" = preview ] && args+=(-n)

# Mirror mode: move files that are on the NAS copy but no longer on the SSD into a dated folder.
# (Done here, not with rsync --delete --backup-dir: macOS openrsync silently skips deletes then.)
if [ "$SSD_SYNC_DELETE" = yes ]; then
  bk="$(dirname "$NAS_DEST")/.ssd-sync-deleted/$(date +%F_%H%M)"
  moved=0
  while IFS= read -r -d '' f; do
    f=${f#./}
    [ -e "$SSD_VOLUME/$f" ] && continue
    moved=$((moved + 1))
    if [ "$mode" = preview ]; then echo "would move aside (deleted on SSD): $f"; continue; fi
    mkdir -p "$bk/$(dirname "$f")" && mv "$NAS_DEST/$f" "$bk/$f"
  done < <(cd "$NAS_DEST" && find . -type f ! -name .DS_Store ! -name '._*' -print0)
  if [ "$moved" -gt 0 ]; then
    [ "$mode" = preview ] || { find "$NAS_DEST" -mindepth 1 -type d -empty -delete 2>/dev/null; say "Moved $moved file(s) deleted on the SSD to $bk"; }
  fi
fi

say "$( [ "$mode" = preview ] && echo Previewing || echo Syncing ) $SSD_VOLUME -> $NAS_DEST"
start=$(now)
# -v lists every file; show the first 50 and then every 500th so big syncs stay readable.
# rsync's own errors also go to the log, and the number of files copied to $LOCK/copied.
rsync -v "${args[@]}" "$SSD_VOLUME/" "$NAS_DEST/" 2>&1 | awk -v log_file="$LOG" -v copied="$LOCK/copied" '
  /^rsync(\([0-9]+\))?: /{print; if (++e<=20) print "  " $0 >> log_file; next}
  /^Number of (regular )?files transferred:/ {c=$NF; gsub(/[^0-9]/,"",c); print c > copied}
  /^(Number of|Total|sent |total size|File list)/ {print; next}
  {n++; if (n<=50 || n%500==0) print (n>50 ? "… " n " files so far: " : "") $0}
  END {if (n>50) print "(" n " lines of file list in total)"}'
rc=${PIPESTATUS[0]}
took=$(( $(now) - start ))

if [ "$mode" = preview ]; then echo; echo "Dry run only: nothing was copied."; exit "$rc"; fi
if [ "$rc" -eq 0 ]; then
  now > "$LAST"; rm -f "$FAILED"
  n=$(cat "$LOCK/copied" 2>/dev/null)
  say "SSD sync OK in $(ago "$took"): ${n:-0} file(s) copied"
  [ "$mode" = auto ] && [ "${n:-0}" -gt 0 ] && notify "SSD sync" "$name: $n file(s) copied to the NAS ($(ago "$took"))"
else
  say "SSD sync FAILED (rsync exit $rc) after $(ago "$took")"
  failed "rsync exit $rc: Toolbox > SSD Sync > Show log"
fi
exit "$rc"
