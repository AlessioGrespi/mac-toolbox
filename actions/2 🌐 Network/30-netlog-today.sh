#!/bin/bash
# title: netlog report: today
# output: window
# when: [ -x "$NETLOG_DIR/report.sh" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
"$NETLOG_DIR/report.sh" 1
