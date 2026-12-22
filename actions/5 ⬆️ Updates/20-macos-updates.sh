#!/bin/bash
# title: macOS: check for updates
# output: window
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
echo "Asking Apple (can take a minute)…"; echo
softwareupdate -l 2>&1 | tee "$STATE/macos-updates"
if grep -q '^\* Label:' "$STATE/macos-updates"; then open "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"; fi
