#!/bin/bash
# title: LM Studio server (:1234)
# output: notify
# state: curl -s -m 1 -o /dev/null http://127.0.0.1:1234/v1/models
# when: have_lmstudio
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
if curl -s -m 1 -o /dev/null http://127.0.0.1:1234/v1/models; then lms server stop 2>&1 | tail -1
else lms server start 2>&1 | tail -1; fi
