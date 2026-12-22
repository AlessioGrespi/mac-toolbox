#!/bin/bash
# title: Postgres 17
# output: notify
# state: pgrep -f 'postgresql@17/bin/postgres'
# when: have_brew && brew_opt postgresql@17
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
if pgrep -f 'postgresql@17/bin/postgres' >/dev/null; then brew services stop postgresql@17 >/dev/null && echo "Postgres 17 stopped"
else brew services start postgresql@17 >/dev/null && echo "Postgres 17 started"; fi
