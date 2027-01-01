#!/bin/bash
# SSD -> NAS sync: starts the automatic sync when it is due, then prints the status row.
# The sync starts here, as a child of Toolbox.app, because macOS gives the app access to external and
# network drives but refuses launchd jobs ("Operation not permitted").
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
nas_configured || exit 0
if [ -f "$SSD_SYNC_CONF" ]; then
  . "$SSD_SYNC_CONF"
  name=$(basename "$SSD_VOLUME")
  if [ "${SSD_SYNC_AUTO:-yes}" = yes ] && [ -d "$SSD_VOLUME" ] && [ ! -d "$STATE/ssd-sync.lock" ]; then
    /bin/bash "$TOOLBOX_DIR/ssd-sync/ssd-sync.sh" auto </dev/null >/dev/null 2>&1 &
  fi
  if [ -d "$STATE/ssd-sync.lock" ]; then
    echo "s=ssd|info|💾 Copying $name to the NAS…|ssd-sync-log"; echo "badge=💾"
  elif [ -d "$SSD_VOLUME" ]; then
    if [ -f "$STATE/ssd-sync-last" ]; then t="last synced $(ago $(( $(now) - $(cat "$STATE/ssd-sync-last") ))) ago"; else t="never synced"; fi
    if [ -f "$STATE/ssd-sync-failed" ]; then echo "s=ssd|warn|💾 $name sync failing · $t|ssd-sync-log"
    else echo "s=ssd|info|💾 $name plugged in · $t|ssd-sync-now"; fi
  fi
else
  # An external drive is plugged in but sync isn't set up yet.
  for v in /Volumes/*; do
    [ "$v" = "$NAS_MOUNT" ] && continue
    mount | grep -qE " on $v \((apfs|exfat|hfs|msdos|ntfs)" || continue
    diskutil info "$v" 2>/dev/null | grep -qE 'Device Location: +External|Removable Media: +Removable' || continue
    diskutil info "$v" 2>/dev/null | grep -qE 'Protocol: +Disk Image' && continue
    echo "s=ssd|info|💾 $(basename "$v") plugged in · click to set up NAS sync|ssd-sync-setup"; break
  done
fi
