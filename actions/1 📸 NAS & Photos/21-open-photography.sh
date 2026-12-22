#!/bin/bash
# title: Open the NAS (Photography folder, if there is one)
# output: none
# when: nas_configured
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
mount_nas || { echo "Couldn't mount the NAS"; exit 1; }
dir="$NAS_MOUNT/Photography"; [ -d "$dir" ] || dir=$NAS_MOUNT
open "$dir"
