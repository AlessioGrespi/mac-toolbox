#!/bin/bash
# title: Show log
# output: window
# when: [ -f "$HOME/Library/Logs/toolbox-ssd-sync.log" ]
tail -40 "$HOME/Library/Logs/toolbox-ssd-sync.log"
