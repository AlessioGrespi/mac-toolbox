#!/bin/bash
# title: Back up Lightroom catalogue to NAS
# output: window
# confirm: Zip the Lightroom catalogue (~1 GB) to the NAS? Lightroom must be closed.
# when: nas_configured && [ -f "$LR_CATALOG" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
set -e
nas_configured || { echo "No NAS set: add NAS_URL and NAS_MOUNT to $TOOLBOX_DIR/config"; exit 1; }
lr_running && { echo "Quit Lightroom Classic first: the catalogue is a live database while it is open."; exit 1; }
[ -f "$LR_CATALOG" ] || { echo "No catalogue at $LR_CATALOG"; exit 1; }
echo "Mounting the NAS…"
mount_nas || { echo "Couldn't mount $NAS_URL. Are you on home Wi-Fi?"; exit 1; }
mkdir -p "$LR_BACKUP_DIR"
stamp=$(date +%Y-%m-%d_%H%M)
dest="$LR_BACKUP_DIR/Lightroom Catalog $stamp.zip"
cd "$(dirname "$LR_CATALOG")"
base=$(basename "$LR_CATALOG")
items=("$base"); [ -d "${base%.lrcat}.lrcat-data" ] && items+=("${base%.lrcat}.lrcat-data")
echo "Zipping ${items[*]} ($(hk "$(du -sk "${items[@]}" | awk '{s+=$1} END{print s}')"))…"
tmp="$TMPDIR/lrcat-$stamp.zip"
rm -f "$tmp"
zip -qr "$tmp" "${items[@]}"
echo "Checking the zip…"
unzip -tq "$tmp" >/dev/null
echo "Copying $(hk "$(size_k "$tmp")") to the NAS…"
cp "$tmp" "$dest.partial" && mv "$dest.partial" "$dest"
rm -f "$tmp"
date +%s > "$STATE/lr-backup-last"
echo
echo "Saved: $dest"
n=$(ls "$LR_BACKUP_DIR"/*.zip 2>/dev/null | wc -l | tr -d ' ')
echo "$n backups on the NAS, $(hk "$(size_k "$LR_BACKUP_DIR")") in total (delete old ones from Finder when you like)."
