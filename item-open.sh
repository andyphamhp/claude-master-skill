#!/bin/zsh
# Created by Andy
# Start an item: its worktree, the links the profile names, and its session, in one command. Run from the main checkout.
# usage: item-open.sh <item> <model> <brief> <master> [--from <ref>]
# Makes ../<repo>-wt/<item> on branch andy-<date>-<item> from origin's main (after a fetch), or from <ref>; links each
# repo-relative path of the profile's "Worktree links:" (comma list) to the main checkout's own; calls open-session.sh with
# the brief inside the worktree and prints its line (its exit code is kept).
# Refuses before anything is made: the brief is not in that commit, the folder exists, a link target is missing.
usage="usage: item-open.sh <item> <model> <brief> <master> [--from <ref>]"
from=""
if [ $# = 6 ] && [ "$5" = --from ]; then from=$6; elif [ $# != 4 ]; then echo $usage; exit 2; fi
item=$1; model=$2; brief=$3; master=$4
fail() { echo "FAILED $item: $1"; exit 1; }
[[ $item =~ '^[A-Za-z0-9_-]+$' ]] || fail "the item name takes letters, digits, - and _"
source ${0:A:h}/lib.sh
repo=$(git rev-parse --show-toplevel 2>/dev/null) || fail "not in a git repository"
repo=${repo:A}
[ "$(project_of $repo)" = $repo ] || fail "run it from the main checkout, not a worktree"
wt=${repo:h}/${repo:t}-wt/$item
opener=${MASTER_OPEN_SESSION:-${0:A:h}/open-session.sh}
[ -e $wt ] || [ -L $wt ] && fail "$wt exists (only its session to open: $opener $item $model $wt/${brief#$repo/} $wt $master)"
git -C $repo fetch -q origin 2>/dev/null || fail "git fetch origin did not work"
if [ -z "$from" ]; then
  git -C $repo rev-parse -q --verify refs/remotes/origin/main >/dev/null && from=origin/main || from=origin/master
fi
base=$(git -C $repo rev-parse -q --verify "$from^{commit}") || fail "no commit $from"
[[ $brief == /* ]] && brief=${brief:A} && brief=${brief#$repo/}
[[ $brief != /* ]] && git -C $repo cat-file -e $base:$brief 2>/dev/null || fail "the brief $brief is not in $from (commit and push it first)"
links=()
if profile=$(${0:A:h}/profile.sh $repo 2>/dev/null); then
  line=$(grep -m1 -E '^[-*[:space:]]*(\*\*)?Worktree links(\*\*)?:' $profile)
  line=${line#*Worktree links}; line=${line#\*\*}; line=${line#:}; line=${line//\*\*/}; line=${line//\`/}
  setopt extendedglob
  for l in ${(s:,:)line}; do
    l=${l##[[:space:]]#}; l=${l%%[[:space:]]#}
    [ -n "$l" ] && links+=($l)
  done
fi
for l in $links; do
  [[ $l == /* || /$l/ == */../* || $l == */ ]] && fail "Worktree links takes paths inside the repo, got $l"
  [ -e $repo/$l ] || fail "link target $repo/$l is missing"
  git -C $repo cat-file -e $base:$l 2>/dev/null && fail "$l is tracked in $from: it cannot be a link"
done
git -C $repo worktree add -q --no-track -b andy-$(date +%Y-%m-%d)-$item $wt $base >/dev/null || fail "git worktree add did not work"
for l in $links; do
  mkdir -p $wt/${l:h} && ln -s $repo/$l $wt/$l || fail "could not link $l (the worktree $wt is left)"
  # "tools/.venv/" in .gitignore matches a folder, not a link: the worktree would be dirty and the link committable
  if ! git -C $wt check-ignore -q -- $l; then
    exclude=$(git -C $repo rev-parse --path-format=absolute --git-common-dir)/info/exclude
    mkdir -p ${exclude:h} && print -r -- "/$l" >> $exclude && git -C $wt check-ignore -q -- $l ||
      fail "git does not ignore the link $l (the worktree $wt is left)"
    echo "added /$l to .git/info/exclude: .gitignore does not ignore it as a link"
  fi
done
$opener $item $model $wt/$brief $wt $master
rc=$?
[ $rc = 3 ] && echo "the worktree is ready; when it can start: $opener $item $model $wt/$brief $wt $master"
exit $rc
