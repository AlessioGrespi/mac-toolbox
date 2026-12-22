#!/bin/bash
# title: Open Lightroom (mounts the NAS first, if set)
# output: none
# when: [ -d "/Applications/Adobe Lightroom Classic" ] || [ -d "$HOME/Applications/Lightroom (NAS).app" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
app="$HOME/Applications/Lightroom (NAS).app"
if [ -d "$app" ]; then open "$app"; else mount_nas; open -b com.adobe.LightroomClassicCC7; fi
