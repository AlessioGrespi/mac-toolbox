#!/bin/bash
# title: Unmount NAS
# output: notify
# when: nas_mounted
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
nas_mounted || { echo "The NAS is not mounted"; exit 1; }
lr_running && { echo "Quit Lightroom first: it has photos open on the NAS"; exit 1; }
diskutil unmount "$NAS_MOUNT" >/dev/null 2>&1 || diskutil unmount force "$NAS_MOUNT" >/dev/null 2>&1 || { echo "Couldn't unmount (a file is still open?)"; exit 1; }
echo "NAS unmounted"
