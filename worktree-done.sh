#!/bin/zsh
# Created by Andy
# Remove a git worktree once its item has landed, without losing anything.
# Why (review 08-12/12): 19 worktrees of landed items were never removed and the disk went down to 8 GB free. And
# `git worktree remove` deletes git-ignored files without a word (03/12: ignored test inputs in tools/cad-import/work/dw70 were
# lost that way), so "clean" in `git status` is not enough.
#
# usage: worktree-done.sh <worktree> [--main B] [--dry]          one worktree (master runs it when it accepts / closes an item)
#        worktree-done.sh --sweep <repo> [--main B] [--dry]      every worktree of <repo> (checkpoint, cleanup)
# A worktree is removed only when ALL hold:
#   - it is not the main checkout and not locked (`git worktree lock`);
#   - its HEAD is in the main branch (local B or origin/B; default main, else master): the work has landed;
#   - no tracked change and no untracked file;
#   - every git-ignored path is disposable: one of its path parts matches MASTER_WT_DISPOSABLE (default: node_modules, dist,
#     build, .build, DerivedData, __pycache__, .pytest_cache, .venv, venv, coverage, .turbo, .next, .vite, .cache, *.pyc,
#     .DS_Store, *.tsbuildinfo); anything else (test inputs, evidence, DXF work files) keeps the worktree;
#   - no live process has its working directory inside it (a session or server still using it).
# Branches are not deleted (a merged branch costs no disk). --dry says what it would do and changes nothing.
# Prints: "removed <wt>" (exit 0) | "kept <wt>: <why>" (exit 3) | for --sweep one line
#         "worktrees removed <n>, kept <k>[ (<name>: <why>; …)]" (exit 0). Usage → exit 2, a git error → exit 1.
usage="usage: worktree-done.sh <worktree> | --sweep <repo>  [--main B] [--dry]"
sweep=0; target=""; mainb=""; dry=0
while [ $# -gt 0 ]; do
  case $1 in
    --sweep) sweep=1; target=$2; shift 2 ;;
    --main) mainb=$2; shift 2 ;;
    --dry) dry=1; shift ;;
    -*) echo $usage; exit 2 ;;
    *) target=$1; shift ;;
  esac
done
[ -z "$target" ] && { echo $usage; exit 2; }
[ -d "$target" ] || { echo "worktree-done: no folder $target"; exit 1; }
target=${target:A}
disp=${MASTER_WT_DISPOSABLE:-'^(node_modules|dist|build|\.build|DerivedData|__pycache__|\.pytest_cache|\.venv|venv|coverage|\.turbo|\.next|\.vite|\.cache|.*\.pyc|\.DS_Store|.*\.tsbuildinfo)$'}
# cwd of every live process of this user, once (lsof prints "n<path>" lines)
cwds=$(lsof -a -u $USER -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | sort -u)

# why a worktree must stay, or nothing when it may go. $1 = worktree, $2 = repo (main checkout)
why_keep() {
  local wt=$1 rp=$2 h b ok ign p part bad=()
  [ "${wt:A}" = "${rp:A}" ] && { echo "main checkout"; return; }
  git -C $rp worktree list --porcelain | awk -v w="$wt" '$1=="worktree" {cur=$2} $1=="locked" && cur==w {f=1} END {exit !f}' && { echo "locked"; return; }
  h=$(git -C $wt rev-parse -q --verify HEAD 2>/dev/null) || { echo "no HEAD"; return; }
  ok=0
  for b in refs/heads/$mainb refs/remotes/origin/$mainb; do
    git -C $rp rev-parse -q --verify $b >/dev/null 2>&1 && git -C $rp merge-base --is-ancestor $h $b 2>/dev/null && { ok=1; break; }
  done
  [ $ok = 1 ] || { echo "not in $mainb (${h:0:9})"; return; }
  [ -n "$(git -C $wt status --porcelain --untracked-files=all 2>/dev/null)" ] && { echo "uncommitted or untracked files"; return; }
  for ign in ${(f)"$(git -C $wt status --porcelain --ignored 2>/dev/null | sed -n 's/^!! //p')"}; do
    p=${ign%/}; ok=0
    for part in ${(s:/:)p}; do [[ $part =~ $disp ]] && { ok=1; break; }; done
    [ $ok = 1 ] || bad+=($p)
  done
  [ ${#bad} -gt 0 ] && { echo "ignored files kept: ${(j:, :)${bad[1,3]}}$([ ${#bad} -gt 3 ] && echo ", …")"; return; }
  print -r -- "$cwds" | awk -v w="$wt" '$0 == w || index($0, w "/") == 1 {f=1} END {exit !f}' && { echo "a live process works in it"; return; }
}
main_of() { local c; c=$(git -C $1 rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1; c=${c:A}; [[ ${c:t} = .git ]] && echo ${c:h} || echo $c; }
repo=$(main_of $target) || { echo "worktree-done: $target is not in a git repo"; exit 1; }
if [ -z "$mainb" ]; then git -C $repo show-ref -q --verify refs/heads/main && mainb=main || mainb=master; fi
remove() {  # $1 = worktree; prints nothing, returns git's status
  [ $dry = 1 ] && return 0
  git -C $repo worktree remove $1 >/dev/null 2>&1
}
if [ $sweep = 0 ]; then
  why=$(why_keep $target $repo)
  [ -n "$why" ] && { echo "kept $target: $why"; exit 3; }
  remove $target || { echo "worktree-done: git worktree remove $target failed"; exit 1; }
  echo "$([ $dry = 1 ] && echo "would remove" || echo removed) $target"; exit 0
fi
[ $dry = 1 ] || git -C $repo worktree prune 2>/dev/null   # entries whose folder is already gone
n=0; kept=()
for wt in ${(f)"$(git -C $repo worktree list --porcelain | sed -n 's/^worktree //p')"}; do
  [ "${wt:A}" = "${repo:A}" ] && continue
  [ -d $wt ] || continue
  why=$(why_keep $wt $repo)
  if [ -z "$why" ] && remove $wt; then n=$((n+1)); else kept+=("${wt:t}: ${why:-remove failed}"); fi
done
echo "worktrees $([ $dry = 1 ] && echo "to remove" || echo removed) $n, kept ${#kept}${kept:+ (${(j:; :)kept})}"
exit 0
