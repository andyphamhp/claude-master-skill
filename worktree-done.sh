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
#     build, .build, DerivedData, __pycache__, .pytest_cache, .venv, venv, coverage, .turbo, .next, .vite, .cache, .work,
#     xcuserdata, dist-demo, .wrangler, fitting-pictures, fp-pictures, viewer3d, *.pyc, .DS_Store, *.tsbuildinfo; 16/12: release
#     .work and xcuserdata refused 11 times; 19/12 disk full: 17 landed worktrees kept only for the web build outputs); the ignored paths are the
#     ones that match a rule (--ignored=matching), not a folder git folds them into; anything else (test inputs, evidence, DXF work files) keeps the worktree;
#   - no live process has its working directory inside it (a session or server still using it);
#   - evidence pictures (ignored png / jpg / pdf / webp / gif under docs/evidence, kept in R2 since 25/12) go only when the main
#     checkout's "tools/evidence.sh pending" says each one is in the worktree's docs/evidence/R2-INDEX.tsv with this content; a
#     folder name on the disposable list does not cover them.
# --sweep also keeps (review: a sweep removed a freshly made clean worktree, HEAD = main, e.g. one made for a queued item or another
# session's on the shared Mac):
#   - a worktree with no commits of its own: its HEAD reflog has no commit / merge / rebase / cherry-pick / pull entry, so "in main"
#     only means it was never used;
#   - a worktree younger than MASTER_WT_MIN_AGE_H hours (default 2; its admin dir's birth time).
# The single-worktree form removes what master names (it just accepted that item), with the other checks above.
# The cloud-tests start folder (…/schuco-cloud-tests/folder) is never removed.
# Branches are not deleted (a merged branch costs no disk). --dry says what it would do and changes nothing.
# Prints: "removed <wt>" (exit 0) | "kept <wt>: <why>" (exit 3) | for --sweep one line
#         "worktrees removed <n>, kept <k>[ (<name>: <why>; …)]" (exit 0). Usage → exit 2, a git error → exit 1.
usage="usage: worktree-done.sh <worktree> | --sweep <repo>  [--main B] [--dry]"
sweep=0; target=""; mainb=""; dry=0
while [ $# -gt 0 ]; do
  case $1 in
    --sweep) [ $# -ge 2 ] || { echo $usage; exit 2; }; sweep=1; target=$2; shift 2 ;;
    --main) [ $# -ge 2 ] || { echo $usage; exit 2; }; mainb=$2; shift 2 ;;
    --dry) dry=1; shift ;;
    -*) echo $usage; exit 2 ;;
    *) target=$1; shift ;;
  esac
done
[ -z "$target" ] && { echo $usage; exit 2; }
[ -d "$target" ] || { echo "worktree-done: no folder $target"; exit 1; }
target=${target:A}
disp=${MASTER_WT_DISPOSABLE:-'^(node_modules|dist|build|\.build|DerivedData|__pycache__|\.pytest_cache|\.venv|venv|coverage|\.turbo|\.next|\.vite|\.cache|\.work|xcuserdata|dist-demo|\.wrangler|fitting-pictures|fp-pictures|viewer3d|.*\.pyc|\.DS_Store|.*\.tsbuildinfo)$'}
# cwd of every live process of this user, once (lsof prints "n<path>" lines)
cwds=$(lsof -a -u $USER -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | sort -u)

# why a worktree must stay, or nothing when it may go. $1 = worktree, $2 = repo (main checkout)
why_keep() {
  local wt=$1 rp=$2 h b ok ign p part bad=() pics=0 out
  [ "${wt:A}" = "${rp:A}" ] && { echo "main checkout"; return; }
  # 30/12: cloud-tests starts its sessions in this one worktree (trusted like its repo); a new one needs no trust, but runs use it
  [[ ${wt:A} == */schuco-cloud-tests/folder ]] && { echo "kept for good: cloud-tests starts its sessions there"; return; }
  git -C $rp worktree list --porcelain | awk -v w="$wt" '$1=="worktree" {cur=$2} $1=="locked" && cur==w {f=1} END {exit !f}' && { echo "locked"; return; }
  h=$(git -C $wt rev-parse -q --verify HEAD 2>/dev/null) || { echo "no HEAD"; return; }
  ok=0
  for b in refs/heads/$mainb refs/remotes/origin/$mainb; do
    git -C $rp rev-parse -q --verify $b >/dev/null 2>&1 && git -C $rp merge-base --is-ancestor $h $b 2>/dev/null && { ok=1; break; }
  done
  [ $ok = 1 ] || { echo "not in $mainb (${h:0:9})"; return; }
  if [ $sweep = 1 ]; then
    local gd born
    gd=$(git -C $wt rev-parse --absolute-git-dir 2>/dev/null); born=$(stat -f %B $gd 2>/dev/null)
    [[ $born == <-> ]] && [ $(( $(date +%s) - born )) -lt $(( ${MASTER_WT_MIN_AGE_H:-2} * 3600 )) ] && { echo "younger than ${MASTER_WT_MIN_AGE_H:-2} h"; return; }
    git -C $wt reflog --format=%gs HEAD 2>/dev/null | grep -qE '^(commit|merge|rebase|cherry-pick|pull)' || { echo "no commits of its own (empty or just made)"; return; }
  fi
  [ -n "$(git -C $wt status --porcelain --untracked-files=all 2>/dev/null)" ] && { echo "uncommitted or untracked files"; return; }
  for ign in ${(f)"$(git -C $wt -c core.quotePath=false status --porcelain --ignored=matching --untracked-files=all 2>/dev/null | sed -n 's/^!! //p')"}; do
    p=${${ign#\"}%\"}; p=${p%/}; ok=0
    # before the disposable names: a picture in docs/evidence/x/fp-pictures/ is evidence too
    [[ -f $rp/tools/evidence.sh && $p == docs/evidence/* && ${(L)p} == *.(png|jpg|jpeg|pdf|webp|gif) ]] && { pics=1; continue; }
    for part in ${(s:/:)p}; do [[ $part =~ $disp ]] && { ok=1; break; }; done
    [ $ok = 1 ] || bad+=($p)
  done
  [ ${#bad} -gt 0 ] && { echo "ignored files kept: ${(j:, :)${bad[1,3]}}$([ ${#bad} -gt 3 ] && echo ", …")"; return; }
  if [ $pics = 1 ]; then
    out=$(EVIDENCE_REPO=$wt sh $rp/tools/evidence.sh pending 2>&1) || { echo "evidence pictures not pushed to R2 (tools/evidence.sh push): ${${(f)out}[1]}"; return; }
  fi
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
