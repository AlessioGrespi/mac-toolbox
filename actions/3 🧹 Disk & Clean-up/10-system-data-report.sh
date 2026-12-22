#!/bin/bash
# title: What's in System Data? (report)
# output: window
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
# "System Data" in Settings > Storage is everything macOS can't file elsewhere: caches,
# logs, snapshots, VM swap, and every hidden folder in your home (~/.cache, ~/.lmstudio…).
show() { local k; k=$(size_k "$1"); [ "$k" -gt 0 ] && printf '%10s  %s\n' "$(hk "$k")" "${2:-${1/#$HOME/~}}"; }
echo "Disk: $(df -h / | awk 'NR==2{print $4" free of "$2}')"
echo
echo "== Hidden folders in your home (all counted as System Data) =="
du -sk "$HOME"/.[!.]* 2>/dev/null | sort -rn | head -12 | while read -r k p; do printf '%10s  %s\n' "$(hk "$k")" "${p/#$HOME/~}"; done
echo
echo "== Caches & logs (safe to clear: Clean up System Data) =="
show "$HOME/.cache/uv" "~/.cache/uv  (Python package cache)"
show "$HOME/.npm" "~/.npm  (npm cache)"
show "$HOME/Library/pnpm/store" "~/Library/pnpm/store  (pnpm store)"
show "$(brew --cache 2>/dev/null)" "Homebrew downloads"
show "$HOME/Library/Caches" "~/Library/Caches  (all apps)"
du -sk "$HOME/Library/Caches"/* 2>/dev/null | sort -rn | head -8 | while read -r k p; do printf '%10s      %s\n' "$(hk "$k")" "${p##*/}"; done
show "$HOME/Library/Logs" "~/Library/Logs"
show "$HOME/Library/Developer/Xcode/DerivedData" "Xcode DerivedData"
show "$HOME/Library/Developer/Xcode/iOS DeviceSupport" "Xcode iOS DeviceSupport"
show "$HOME/Library/Developer/CoreSimulator" "iOS simulators"
snaps=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c com.apple)
echo "     $snaps  local APFS snapshots"
echo
echo "== Big things that are yours, not junk (decide yourself) =="
show "$HOME/.lmstudio/models" "~/.lmstudio/models  (LM Studio models)"
du -sk "$HOME/.lmstudio/models"/*/* 2>/dev/null | sort -rn | head -12 | while read -r k p; do printf '%10s      %s\n' "$(hk "$k")" "${p#$HOME/.lmstudio/models/}"; done
show "$HOME/.cache/huggingface" "~/.cache/huggingface  (HF models: TTS/ASR)"
show "$HOME/.claude/jobs" "~/.claude/jobs  (Claude background jobs; removed when you delete the job)"
show "$HOME/.claude/projects" "~/.claude/projects  (Claude transcripts)"
show "$HOME/Library/Application Support/Steam" "Steam games"
show "$HOME/Library/Application Support/Claude" "Claude desktop app data"
show "$HOME/Downloads" "~/Downloads"
show "$HOME/Pictures/Lightroom" "Lightroom catalogue + previews"
if pgrep -x com.docker.backend >/dev/null; then echo; echo "== Docker =="; docker system df 2>/dev/null; fi
echo
echo "Note: Settings > Storage also counts 'purgeable' space and swap (/private/var/vm), which macOS manages itself."
