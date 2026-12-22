#!/bin/bash
# title: Empty the Bin
# output: notify
# confirm: Permanently delete everything in the Bin?
osascript -e 'tell application "Finder" to empty trash' >/dev/null && echo "Bin emptied"
