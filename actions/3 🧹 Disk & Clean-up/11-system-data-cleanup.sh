#!/bin/bash
# title: Clean up System Data (caches, logs)
# output: window
# confirm: Clears package caches (uv, npm, pnpm, Homebrew), app caches that rebuild themselves, logs older than 14 days and Xcode leftovers. Your files, models and apps are not touched. Continue?
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
before=$(df -k / | awk 'NR==2{print $4}')
step() { echo; echo "== $1"; }
step "uv cache"; command -v uv >/dev/null && uv cache prune 2>&1 | tail -2
step "npm cache"; command -v npm >/dev/null && npm cache clean --force 2>&1 | tail -1
step "pnpm store"; command -v pnpm >/dev/null && pnpm store prune 2>&1 | tail -2
step "Homebrew"; have_brew && brew cleanup --prune=all 2>&1 | tail -2
step "App caches (only for apps that aren't running)"
clear_cache() { # <folder in ~/Library/Caches> <process name to check>
  local d="$HOME/Library/Caches/$1"; [ -e "$d" ] || return 0
  if [ -n "$2" ] && pgrep -qf "$2"; then echo "  skip $1 ($2 is running)"; return; fi
  local k; k=$(size_k "$d"); rm -rf "$d"; echo "  cleared $1 ($(hk "$k"))"
}
clear_cache Adobe "Adobe Lightroom|Photoshop|Creative Cloud"
clear_cache com.adobe.LightroomClassicCC7 "Adobe Lightroom"
clear_cache Google "Google Chrome"
clear_cache ms-playwright ""
clear_cache pnpm ""
clear_cache pip ""
clear_cache node-gyp ""
clear_cache Yarn ""
clear_cache com.bambulab.bambu-studio "BambuStudio"
clear_cache ollama ""
step "Logs older than 14 days"
n=$(find "$HOME/Library/Logs" -type f -mtime +14 2>/dev/null | wc -l | tr -d ' ')
find "$HOME/Library/Logs" -type f -mtime +14 -delete 2>/dev/null; echo "  removed $n old log files"
step "Xcode"
rm -rf "$HOME/Library/Developer/Xcode/DerivedData/"* 2>/dev/null && echo "  DerivedData cleared"
have_devtools && xcrun simctl delete unavailable 2>/dev/null && echo "  unavailable simulators removed"
if pgrep -x com.docker.backend >/dev/null; then step "Docker (unused images, stopped containers, build cache; not volumes)"; docker system prune -f 2>&1 | tail -1; fi
after=$(df -k / | awk 'NR==2{print $4}')
echo; echo "Freed about $(hk $((after > before ? after - before : 0))). Disk: $(hk "$after") free."
echo "Still big? Run 'What's in System Data?': LM Studio models and Hugging Face models are yours to prune."
