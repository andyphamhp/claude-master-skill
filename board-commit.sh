#!/bin/zsh
# Created by Andy
# Commit master's own files and push them, as ONE command that either fully succeeds or exits non-zero.
# Why (review of 08-12/12): master's own git use failed 29 times; half of the failures sat inside `a && b; c` chains that still
# returned success, so a commit that never reached origin looked done. Two were real rebase conflicts in append-only files.
# And master's commits titled "Andy 09/12: …" passed watch.sh's default --skip '^Master', so about 96 watch wakes were master
# waking itself for its own bookkeeping.
#
# usage: board-commit.sh <repo> -m "<subject>" [--no-push] [--now] [--prefix P] <path>...
#   <path>...   only these paths are added and committed (`git commit --only`): other staged or unstaged changes in the
#               checkout (a session's, or Andy's) are never swept in. A listed path that was deleted (by rm or git rm) is committed as deleted;
#               one that is nowhere is skipped and named ("; not found: x" in the result line).
#   -m          the subject. It always starts with "Master" (the watch's default skip): one that does not gets "Master: " in front.
#   --prefix P  another fixed prefix instead of "Master: " (a profile whose watch skips another word)
#   --no-push   commit only (a repo without a remote)
#   --now       also while an item lands (next lines)
# While an item of this repo is the named lander (allow.sh land), a changed path that a gate of .claude/master/gate-map.tsv reads is held:
# "board-commit HELD: …", nothing staged or committed, exit 1. Pushed now, it would make the lander run that gate again (31/12: a
# third run for a ledger file); so is one in an earlier commit of master's that this push would take along. Files no gate reads always go through. Without a lander, but with a gates run going in this repo, the
# commit goes through and a second line names the gate that must run again. MASTER_GATE_MAP: another map (tests).
# Before anything is staged, secret-scan.py reads the ADDED lines of the paths and the subject: a key, token or password →
# "FAIL secret: <file>:<line> <kind>" (never the value), nothing staged or committed.
# Steps: add the paths → commit only them → `git pull --rebase --autostash` → push (the autostash puts other changes in the
# checkout back unstaged: they stay in the working tree and are never part of master's commit). A push refused because origin moved
# (another machine pushed in between) pulls and pushes again; a git lock (index.lock, "cannot lock ref") is waited out and
# retried. A rebase conflict is aborted (the checkout is left as it was before the pull, the commit stays local) and reported.
# Prints ONE line:
#   board-commit ok <hash> pushed (<n> files)  |  board-commit ok <hash> committed, not pushed (--no-push)
#   board-commit nothing to commit (<paths>)                                           exit 0
#     (an earlier master commit still ahead of origin — a rerun after a failed push — is pushed instead: "ok … pushed (0 files, 1 earlier …)")
#   Unpushed commits on the branch that are not master's (subject without the prefix word) → FAIL push, nothing committed:
#   master never pushes someone else's work under its name.
#   board-commit FAIL <step>: <first error line>                                       exit 1
#   usage: …                                                                           exit 2
# MASTER_GIT_TRIES (default 5) and MASTER_GIT_WAIT (seconds between tries, default 2) tune the retries (tests).
usage="usage: board-commit.sh <repo> -m \"<subject>\" [--no-push] [--now] [--prefix P] <path>..."
repo=$1; [ -z "$repo" ] && { echo $usage; exit 2; }
shift
msg=""; push=1; now=0; prefix="Master: "; paths=()
while [ $# -gt 0 ]; do
  case $1 in
    -m) [ $# -ge 2 ] || { echo $usage; exit 2; }; msg=$2; shift 2 ;;
    --no-push) push=0; shift ;;
    --now) now=1; shift ;;
    --prefix) [ $# -ge 2 ] || { echo $usage; exit 2; }; prefix=$2; shift 2 ;;
    --) shift; paths+=("$@"); break ;;
    -*) echo $usage; exit 2 ;;
    *) paths+=("$1"); shift ;;
  esac
done
[ -z "$msg" ] || [ ${#paths} -eq 0 ] && { echo $usage; exit 2; }
[ -d "$repo" ] || { echo "board-commit FAIL repo: no folder $repo"; exit 1; }
scan=${0:A:h}/secret-scan.py   # before the cd: a relative path to this script would not resolve after it
state=${MASTER_STATE_DIR:-${0:A:h}/state}; allow=${MASTER_ALLOW_DIR:-$state/allow}; source ${0:A:h}/lib.sh
cd "$repo" || { echo "board-commit FAIL repo: cannot enter $repo"; exit 1; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "board-commit FAIL repo: $repo is not a git checkout"; exit 1; }
# the watch skips master's commits by their subject; the fixed word goes first
p0=${prefix%%[: ]*}
[[ $msg == ${p0}* ]] || msg="$prefix$msg"
tries=${MASTER_GIT_TRIES:-5}; wait_s=${MASTER_GIT_WAIT:-2}
err=$(mktemp); trap 'rm -f $err' EXIT
fail() { echo "board-commit FAIL $1: $(grep -v '^[[:space:]]*$' $err | grep -vE '^(hint|  \(use)' | head -1 | cut -c1-200)"; exit 1; }
# one git command; a lock held by another git process is waited out (it is not an error of ours)
g() {
  local i
  for i in {1..$tries}; do
    git "$@" 2>$err >/dev/null && return 0
    grep -qE 'index\.lock|cannot lock ref|Unable to create .*\.lock|could not lock|failed to lock|Cannot rebase onto multiple branches' $err || return 1
    sleep $wait_s
  done
  return 1
}
branch=$(git symbolic-ref -q --short HEAD) || { echo "board-commit FAIL branch: HEAD is detached (master commits on a branch)"; exit 1; }
has_up=0; git rev-parse -q --verify '@{upstream}' >/dev/null 2>&1 && has_up=1
# Commits already ahead of the upstream before this run. Master's own (subject's first word is exactly the prefix word, e.g. "Master:"; "Masterplan" is foreign: a run whose push
# failed) are pushed now; anyone else's are never pushed under master's name: refuse before committing anything.
earlier=0
if [ $push = 1 ] && [ $has_up = 1 ]; then
  foreign=$(git log --format='%h %s' '@{upstream}..HEAD' | awk -v w="$p0" '!($2 == w || $2 == w ":")' | head -3 | tr '\n' ';')
  [ -n "$foreign" ] && { echo "board-commit FAIL push: $branch holds unpushed commits not made by master: ${foreign%;} (nothing committed; push or move them first)"; exit 1; }
  earlier=$(git rev-list --count '@{upstream}..HEAD')
fi
# 15/12 (3 times) `git add` failed "pathspec did not match" on a brief already removed with git rm, or on a path that is nowhere.
# A path in the tree or the index is added; one only in HEAD (git rm done) is committed as deleted without an add; one that is
# nowhere is named in the result line and skipped.
add=(); keep=(); gone=()
for p in "${paths[@]}"; do
  if [ -e "$p" ] || [ -n "$(git ls-files -- "$p" 2>/dev/null)" ]; then add+=("$p"); keep+=("$p")
  elif [ -n "$(git ls-tree --name-only HEAD -- "$p" 2>/dev/null)" ]; then keep+=("$p")
  else gone+=("$p"); fi
done
nf=""; [ ${#gone} -gt 0 ] && nf="not found: ${(j:, :)gone}"
# 27/12: no secret goes into history. Only the added lines are looked at, before anything is staged; values are never printed.
hits=$(python3 -I $scan --message "$msg" 2>&1) && { [ ${#add} -eq 0 ] || hits=$(python3 -I $scan "${add[@]}" 2>&1); }
rc=$?
if [ $rc != 0 ]; then
  found=(${(f)hits})
  echo "board-commit FAIL secret: ${(j:; :)found[1,5]}$([ ${#found} -gt 5 ] && echo " (+$(( ${#found} - 5 )) more)")"
  [ $rc = 1 ] && echo "  nothing staged or committed; mask the value, or for a false hit add a line to .claude/master/secret-allow.tsv"
  exit 1
fi
# does this commit cost a landing item another gates run?
note=""; map=${MASTER_GATE_MAP:-$(git rev-parse --show-toplevel)/.claude/master/gate-map.tsv}
if [ $push = 1 ] && [ $now = 0 ] && [ $(( ${#keep} + earlier )) -gt 0 ] && [ -f $map ]; then
  common=$(git rev-parse --path-format=absolute --git-common-dir); common=${common:A}
  lander=$(head -1 $allow/lander 2>/dev/null)
  # the state is shared by all projects: the lander counts when its folder is a worktree of this repo
  [ -n "$lander" ] && ! git worktree list --porcelain | grep -qxE "worktree .*/${lander//./\\.}" && lander=""
  busy=""
  for f in $state/gates-running/<->(N); do
    [[ "$(ps -o command= -p ${f:t} 2>/dev/null)" == *gates.sh* ]] || continue
    IFS=$'\t' read -r c item h < $f; [ "${c:A}" = "$common" ] && busy+="${busy:+, }$item @$h"
  done
  if [ -n "$lander$busy" ]; then
    # without a path git would list every change in the checkout, a session's too
    changed=(${(fu)"$([ ${#keep} -gt 0 ] && { git -c core.quotePath=false diff --name-only --no-renames --no-relative HEAD -- "${keep[@]}"; git -c core.quotePath=false ls-files -o --exclude-standard --full-name -- "${keep[@]}"; }
      [ $earlier -gt 0 ] && git -c core.quotePath=false diff --name-only --no-renames --no-relative '@{upstream}...HEAD')"})
    gate_map $map; readers=(${(f)"$(gate_readers "${changed[@]}")"})
    if [ ${#readers} -gt 0 ]; then
      which="${readers[1]%%$'\t'*} is read by the gate: ${readers[1]#*$'\t'}"; [ ${#readers} -gt 1 ] && which+=" (and ${#readers[2,-1]} more: ${(j:, :)${(@)readers[2,6]%%$'\t'*}})"
      if [ -n "$lander" ]; then
        echo "board-commit HELD: $lander is landing, and $which. Nothing committed: commit it after the landing (allow.sh land --clear), or with --now, then $lander runs that gate again"; exit 1
      fi
      note="  gates are running for $busy, and $which: that gate must run again before it lands"
    fi
  fi
fi
[ ${#add} -gt 0 ] && { g add -A -- "${add[@]}" || fail add; }
n=0
if [ ${#keep} -eq 0 ] || git diff --cached --quiet -- "${keep[@]}" 2>/dev/null; then
  # nothing new, but an earlier master commit still waits for its push (a rerun after a failed push): go on and push it
  [ $earlier -gt 0 ] || { echo "board-commit nothing to commit (${${nf:+${(j:, :)keep}${keep:+; }$nf}:-${(j:, :)paths}})"; exit 0; }
else
  n=$(git diff --cached --name-only -- "${keep[@]}" | wc -l | tr -d ' ')
  # HUSKY=0: a project's husky pre-commit hook is for code, not master's board files (15/12 ibl: 3 FAILs, then HUSKY=0 by hand)
  HUSKY=0 g commit -q --only -m "$msg" -- "${keep[@]}" || fail commit
fi
h=$(git rev-parse --short HEAD)
[ $push = 0 ] && { echo "board-commit ok $h committed, not pushed ($n files${nf:+; $nf})"; exit 0; }
[ $has_up = 1 ] || { echo "board-commit FAIL push: branch $branch has no upstream (commit $h is local; use --no-push or set one)"; exit 1; }
what="$n files$([ $earlier -gt 0 ] && echo ", $earlier earlier master commit(s)")${nf:+; $nf}"
for i in {1..$tries}; do
  if ! g pull -q --rebase --autostash; then
    if [ -d "$(git rev-parse --git-path rebase-merge)" ] || [ -d "$(git rev-parse --git-path rebase-apply)" ]; then
      files=$(git diff --name-only --diff-filter=U | tr '\n' ' ')
      git rebase --abort >/dev/null 2>&1
      echo "board-commit FAIL rebase: conflict in ${files% } (rebase aborted; commit $(git rev-parse --short HEAD) is local, not pushed)"; exit 1
    fi
    fail pull
  fi
  # the rebase worked but putting the other changes back did not: the checkout holds a conflicted file and git kept them in a
  # stash. Nothing is pushed; name both, so they are fixed by hand before a rerun (which then pushes the commit).
  files=$(git diff --name-only --diff-filter=U | tr '\n' ' ')
  if [ -n "$files" ] || grep -q 'Applying autostash resulted in conflicts' $err; then
    st=$(git stash list | grep -m1 -i autostash | cut -d: -f1)
    echo "board-commit FAIL autostash: conflict in ${files% } (other uncommitted changes; they are kept in ${st:-a stash}; commit $(git rev-parse --short HEAD) is local, not pushed)"; exit 1
  fi
  g push -q && { echo "board-commit ok $(git rev-parse --short HEAD) pushed ($what)${note:+$'\n'$note}"; exit 0; }
  # refused because origin moved between our pull and push: pull again
  grep -qE 'rejected|fetch first|non-fast-forward|stale info' $err || fail push
  sleep $wait_s
done
fail push
