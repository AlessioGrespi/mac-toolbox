#!/bin/bash
# title: Mount NAS
# output: notify
# when: nas_configured && ! nas_mounted
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
if mount_nas; then echo "NAS mounted at $NAS_MOUNT"; else echo "Couldn't reach $NAS_URL (home Wi-Fi? NAS asleep?)"; exit 1; fi
