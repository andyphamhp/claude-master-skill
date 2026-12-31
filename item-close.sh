#!/bin/zsh
# Created by Andy
# Finish an accepted item: close its session, take its links away, bring its worktree up to origin's main, remove it.
# Run from the main checkout.
# usage: item-close.sh <item> <master>
# Steps: close-session.sh <item>; remove the profile's "Worktree links" in ../<repo>-wt/<item>, each only when it is a symlink;
# `git merge --ff-only` to origin's main when the tree is clean and HEAD is already in it (27/12: a landed worktree was kept
# because its copy of an index file was older); worktree-done.sh; tidy.sh --item (the item's merged local branch,
# the servers its ended sessions left running, their scratch folders once the item is in main; a worktree that has to stay gives
# back what a build or an install writes again). Nothing else is ever deleted.
# Prints one line per step that did not go through, then worktree-done's line and what tidy.sh removed; exit code = worktree-done's.
# A session another master opened, or one that does not exit, stops everything (exit 1).
[ $# = 2 ] || { echo "usage: item-close.sh <item> <master>"; exit 2; }
item=$1; master=$2
fail() { echo "FAILED $item: $1"; exit 1; }
[[ $item =~ '^[A-Za-z0-9_-]+$' ]] || fail "the item name takes letters, digits, - and _"
source ${0:A:h}/lib.sh
repo=$(git rev-parse --show-toplevel 2>/dev/null) || fail "not in a git repository"
repo=${repo:A}
[ "$(project_of $repo)" = $repo ] || fail "run it from the main checkout, not a worktree"
wt=${repo:h}/${repo:t}-wt/$item
[ -d $wt ] && [ "$(project_of $wt)" = $repo ] || fail "no worktree of this repo at $wt"
rec=$(awk -v n=$item '$1==n {print $2}' ${MASTER_STATE_DIR:-${0:A:h}/state}/session-masters.log 2>/dev/null | tail -1)
[ -n "$rec" ] && [ "$rec" != $master ] && fail "master $rec opened that session"
out=$(MASTER_SESSION_DIR=$wt ${MASTER_CLOSE_SESSION:-${0:A:h}/close-session.sh} $item 2>&1); rc=$?
if [ $rc -ne 0 ]; then
  print -r -- "$out"
  [[ $out == "no running session named"* ]] || fail "its session is still there, nothing removed"
else
  print -r -- "$out" | grep -E '^(stopped headless Chrome|left running in) '   # what close-session found in the worktree
fi
if profile=$(${0:A:h}/profile.sh $repo 2>/dev/null); then
  line=$(grep -m1 -E '^[-*[:space:]]*(\*\*)?Worktree links(\*\*)?:' $profile)
  line=${line#*Worktree links}; line=${line#\*\*}; line=${line#:}; line=${line//\*\*/}; line=${line//\`/}
  setopt extendedglob
  for l in ${(s:,:)line}; do
    l=${l##[[:space:]]##}; l=${l%%[[:space:]]##}
    [ -n "$l" ] || continue
    [[ $l == /* || /$l/ == */../* || $l == */ ]] && { echo "$l: not a path inside the repo, left"; continue; }
    if [ -L $wt/$l ]; then rm ${wt:?}/${l:?} || echo "$l: link not removed"
    elif [ -e $wt/$l ]; then echo "$l is not a link, left"; fi
  done
fi
git -C $repo fetch -q origin 2>/dev/null || echo "fetch did not work: origin's main may be old"
main=origin/main; git -C $repo rev-parse -q --verify refs/remotes/$main >/dev/null || main=origin/master
if [ -z "$(git -C $wt status --porcelain 2>&1)" ] && git -C $wt merge-base --is-ancestor HEAD $main 2>/dev/null; then
  git -C $wt merge -q --ff-only $main >/dev/null 2>&1 || echo "fast-forward to $main did not work"
else
  echo "not fast-forwarded: the tree is changed or HEAD is not in $main"
fi
${0:A:h}/tidy.sh $master --repo $repo --item $item --do   # first its servers (one that works in the worktree would keep it), then its branch
${0:A:h}/worktree-done.sh $wt; rc=$?
${0:A:h}/tidy.sh $master --repo $repo --item $item --do
exit $rc
