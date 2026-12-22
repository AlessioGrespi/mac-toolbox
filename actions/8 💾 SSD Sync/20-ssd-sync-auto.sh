#!/bin/bash
# title: Sync automatically when plugged in at home
# output: notify
# state: grep -q '^SSD_SYNC_AUTO=yes' "$SSD_SYNC_CONF"
# when: nas_configured && [ -f "$SSD_SYNC_CONF" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
if grep -q '^SSD_SYNC_AUTO=yes' "$SSD_SYNC_CONF"; then v=no; else v=yes; fi
grep -v '^SSD_SYNC_AUTO=' "$SSD_SYNC_CONF" > "$SSD_SYNC_CONF.tmp"; echo "SSD_SYNC_AUTO=$v" >> "$SSD_SYNC_CONF.tmp"; mv "$SSD_SYNC_CONF.tmp" "$SSD_SYNC_CONF"
[ $v = yes ] && echo "Auto sync on: plugging the SSD in at home copies it to the NAS" || echo "Auto sync off"
