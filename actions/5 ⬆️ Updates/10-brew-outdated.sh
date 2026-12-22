#!/bin/bash
# title: Homebrew: check for updates
# output: window
# when: have_brew
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
echo "brew update…"; brew update 2>&1 | tail -3; echo
out=$(brew outdated --verbose 2>/dev/null)
brew outdated --quiet > "$STATE/brew-outdated" 2>/dev/null
if [ -z "$out" ]; then echo "Everything is up to date."; else echo "Outdated:"; echo "$out"; echo; echo "Use 'Homebrew: upgrade all' to update."; fi
