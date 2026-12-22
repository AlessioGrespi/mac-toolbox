#!/bin/bash
# title: Sync SSD to NAS now
# output: window
# when: nas_configured && [ -f "$SSD_SYNC_CONF" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
exec /bin/bash "$TOOLBOX_DIR/ssd-sync/ssd-sync.sh" now
