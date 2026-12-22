#!/bin/bash
# title: Preview sync (dry run)
# output: window
# when: nas_configured && [ -f "$SSD_SYNC_CONF" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
exec /bin/bash "$TOOLBOX_DIR/ssd-sync/ssd-sync.sh" preview
