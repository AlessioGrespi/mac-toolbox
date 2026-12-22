#!/bin/bash
# title: Deliver photos to a client
# output: window
# input: path
# when: command -v deliver-photos
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
command -v deliver-photos >/dev/null || { echo "deliver-photos is not installed (~/.local/bin)"; exit 1; }
deliver-photos "$1"
