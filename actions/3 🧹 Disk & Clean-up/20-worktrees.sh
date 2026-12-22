#!/bin/bash
# title: Git worktrees left behind (report)
# output: window
# when: have_git && [ -d "$GITHUB_DIR" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
have_git || { echo "git is not installed (run: xcode-select --install)"; exit 1; }
# Lists every <repo>/.claude/worktrees/* under ~/Documents/GitHub with size, state and age.
found=0
for repo in "$GITHUB_DIR"/*/; do
  repo=${repo%/}; [ -e "$repo/.git" ] || continue
  base=$(git -C "$repo" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)
  [ -n "$base" ] || for b in main master; do git -C "$repo" rev-parse -q --verify "$b" >/dev/null && { base=$b; break; }; done
  git -C "$repo" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' | while read -r wt; do
    case "$wt" in */.claude/worktrees/*) ;; *) continue ;; esac
    if [ ! -d "$wt" ]; then echo "  (gone) $wt : run 'git worktree prune' in ${repo##*/}"; continue; fi
    br=$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null)
    dirty=$(git -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    ahead=$(git -C "$repo" rev-list --count "$base..$br" 2>/dev/null || echo "?")
    idx="$(git -C "$wt" rev-parse --git-dir)/index"; age=$(( ($(date +%s) - $(stat -f %m "$idx" 2>/dev/null || date +%s)) / 86400 ))
    state="merged"; [ "$ahead" != "0" ] && state="$ahead commit(s) not in $base"
    [ "$dirty" != "0" ] && state="$state, $dirty uncommitted"
    printf '%8s  %-22s %-38s %s, %sd idle\n' "$(du -sh "$wt" 2>/dev/null | cut -f1)" "${repo##*/}" "${wt##*/.claude/worktrees/}" "$state" "$age"
  done
  found=1
done
echo
echo "'Remove merged worktrees' deletes only ones that are merged, clean and idle for over a day."
echo "Squash-merged branches show as 'not in main': check their PR, then remove by hand."
