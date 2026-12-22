#!/bin/bash
# title: Postgres 16
# output: notify
# state: pgrep -f 'postgresql@16/bin/postgres'
# when: have_brew && brew_opt postgresql@16
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
if pgrep -f 'postgresql@16/bin/postgres' >/dev/null; then brew services stop postgresql@16 >/dev/null && echo "Postgres 16 stopped"
else brew services start postgresql@16 >/dev/null && echo "Postgres 16 started"; fi
