#!/bin/bash
# title: Live photo deliveries
# output: window
# when: command -v deliver-photos
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
deliver-photos list
