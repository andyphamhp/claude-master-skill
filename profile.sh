#!/bin/zsh
# Created by Andy
# Prints the path of the project's master profile, or "no profile" (exit 1).
# usage: profile.sh [dir]   (default: the current directory)
# The main checkout's profile wins over a worktree's copy: a worktree holds the profile as it was when it branched, so its
# Machines table and rules can be stale (08/12: about 35 schuco worktrees each carried their own copy).
# Order: the main checkout of the repo that holds <dir> (git --git-common-dir), then <dir> itself, then its git root.
d=${${1:-$PWD}:A}
[ -d $d ] || { echo "usage: profile.sh [dir]"; exit 2; }
f=.claude/master-profile.md
c=$(git -C $d rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && { c=${c:A}; [[ ${c:t} = .git ]] && main=${c:h}; }
top=$(git -C $d rev-parse --show-toplevel 2>/dev/null)
for p in ${main:+$main/$f} $d/$f ${top:+$top/$f}; do
  [ -f $p ] && { echo $p; exit 0; }
done
echo "no profile"; exit 1
