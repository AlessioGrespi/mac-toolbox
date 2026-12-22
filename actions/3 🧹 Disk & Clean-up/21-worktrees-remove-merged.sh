#!/bin/bash
# title: Remove merged worktrees
# output: window
# confirm: Removes worktrees under ~/Documents/GitHub/*/.claude/worktrees that are fully merged, have no uncommitted changes and have been idle for over a day. Continue?
# when: have_git && [ -d "$GITHUB_DIR" ]
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
have_git || { echo "git is not installed (run: xcode-select --install)"; exit 1; }
removed=0
for repo in "$GITHUB_DIR"/*/; do
  repo=${repo%/}; [ -e "$repo/.git" ] || continue
  base=$(git -C "$repo" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)
  [ -n "$base" ] || for b in main master; do git -C "$repo" rev-parse -q --verify "$b" >/dev/null && { base=$b; break; }; done
  [ -n "$base" ] || continue
  for wt in $(git -C "$repo" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' | grep '/.claude/worktrees/' | tr ' ' '\001'); do
    wt=$(echo "$wt" | tr '\001' ' ')
    [ -d "$wt" ] || continue
    br=$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null)
    [ "$(git -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')" = "0" ] || { echo "keep  ${repo##*/}/${wt##*/}  (uncommitted changes)"; continue; }
    [ "$(git -C "$repo" rev-list --count "$base..$br" 2>/dev/null)" = "0" ] || { echo "keep  ${repo##*/}/${wt##*/}  (commits not in $base)"; continue; }
    idx="$(git -C "$wt" rev-parse --git-dir)/index"
    [ $(( $(date +%s) - $(stat -f %m "$idx" 2>/dev/null || date +%s) )) -gt 86400 ] || { echo "keep  ${repo##*/}/${wt##*/}  (used in the last day)"; continue; }
    sz=$(du -sh "$wt" 2>/dev/null | cut -f1)
    if git -C "$repo" worktree remove "$wt" 2>/dev/null; then
      git -C "$repo" branch -d "$br" >/dev/null 2>&1
      echo "removed  ${repo##*/}/${wt##*/}  ($sz)"; removed=$((removed+1))
    else echo "failed  ${repo##*/}/${wt##*/}"; fi
  done
  git -C "$repo" worktree prune 2>/dev/null
done
echo; echo "Removed $removed worktree(s)."
