#!/bin/bash
# title: Set up SSD sync (choose the drive)
# output: window
# input: folder
# when: nas_configured
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
nas_configured || { echo "No NAS set: add NAS_URL and NAS_MOUNT to $TOOLBOX_DIR/config first."; exit 1; }
vol="$1"
case "$vol" in /Volumes/*) ;; *) echo "Pick the SSD itself (it lives under /Volumes)."; exit 1 ;; esac
vol="/Volumes/$(echo "${vol#/Volumes/}" | cut -d/ -f1)"
[ "$vol" = "$NAS_MOUNT" ] && { echo "That's the NAS: pick the external SSD."; exit 1; }
info=$(diskutil info "$vol" 2>/dev/null) || { echo "$vol is not a disk."; exit 1; }
echo "$info" | grep -qE 'Internal: +Yes' && { echo "$vol is an internal disk."; exit 1; }
uuid=$(echo "$info" | awk -F': *' '/Volume UUID/{print $2; exit}')
name=$(basename "$vol")
dest="$NAS_MOUNT/SSD Backup/$name"
cat > "$SSD_SYNC_CONF" <<EOF
# SSD -> NAS sync (Toolbox). Edit freely.
SSD_VOLUME="$vol"
SSD_UUID="$uuid"
NAS_DEST="$dest"
SSD_SYNC_AUTO=yes
# yes = mirror (files deleted on the SSD move to .ssd-sync-deleted on the NAS); no = never delete
SSD_SYNC_DELETE=no
# seconds between automatic syncs
SSD_SYNC_MIN_GAP=3600
EOF
plist="$HOME/Library/LaunchAgents/com.alessio.toolbox.ssd-sync.plist"
mkdir -p "$HOME/Library/LaunchAgents"
sed "s#__HOME__#$HOME#g" "$TOOLBOX_DIR/ssd-sync/com.alessio.toolbox.ssd-sync.plist" > "$plist"
launchctl bootout "gui/$(id -u)/com.alessio.toolbox.ssd-sync" 2>/dev/null
launchctl bootstrap "gui/$(id -u)" "$plist" && loaded=yes
echo "SSD:          $vol ($(df -h "$vol" | awk 'NR==2{print $3" used"}'), UUID $uuid)"
echo "NAS folder:   $dest"
echo "Direction:    SSD -> NAS, one way. Nothing on the NAS is ever deleted (SSD_SYNC_DELETE=no)."
echo "Automatic:    when this SSD is plugged in on home Wi-Fi, at most once an hour${loaded:+ (agent loaded)}"
[ -n "$HOME_GATEWAYS" ] || echo "              Never runs yet: set HOME_GATEWAYS in $TOOLBOX_DIR/config (this network's is $(default_gateway))"
echo
echo "Settings: $SSD_SYNC_CONF"
echo "Next: 'Preview sync' to see what would be copied, or 'Sync SSD to NAS now'."
