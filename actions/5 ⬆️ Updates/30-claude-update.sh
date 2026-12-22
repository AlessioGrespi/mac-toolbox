#!/bin/bash
# title: Claude Code: update
# output: window
# when: command -v claude
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
claude --version; claude update 2>&1
