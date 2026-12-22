#!/bin/bash
# title: Homebrew: upgrade all
# output: window
# confirm: Upgrade every outdated Homebrew formula and cask? (Casks that need a password will fail here; run those in Terminal.)
# when: have_brew
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
brew upgrade 2>&1
brew outdated --quiet > "$STATE/brew-outdated" 2>/dev/null
echo; echo "$(grep -c . "$STATE/brew-outdated") still outdated."
