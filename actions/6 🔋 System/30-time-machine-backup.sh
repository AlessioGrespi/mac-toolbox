#!/bin/bash
# title: Time Machine: back up now
# output: notify
# when: tmutil destinationinfo 2>/dev/null | grep -q '^Name'
tmutil startbackup --auto && echo "Time Machine backup started"
