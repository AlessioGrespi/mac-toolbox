#!/bin/bash
# SSD -> NAS sync status row.
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
nas_configured || exit 0
if [ -f "$SSD_SYNC_CONF" ]; then
  . "$SSD_SYNC_CONF"
  name=$(basename "$SSD_VOLUME")
  if [ -d "$STATE/ssd-sync.lock" ]; then
    echo "s=ssd|info|💾 Copying $name to the NAS…|ssd-sync-log"; echo "badge=💾"
  elif [ -d "$SSD_VOLUME" ]; then
    if [ -f "$STATE/ssd-sync-last" ]; then t="last synced $(ago $(( $(now) - $(cat "$STATE/ssd-sync-last") ))) ago"; else t="never synced"; fi
    echo "s=ssd|info|💾 $name plugged in · $t|ssd-sync-now"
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
