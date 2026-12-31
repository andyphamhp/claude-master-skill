#!/bin/zsh
# Created by Andy
# Remove a git worktree once its item has landed, without losing anything.
# Why (review 08-12/12): 19 worktrees of landed items were never removed and the disk went down to 8 GB free. And
# `git worktree remove` deletes git-ignored files without a word (03/12: ignored test inputs in tools/cad-import/work/dw70 were
# lost that way), so "clean" in `git status` is not enough.
#
# usage: worktree-done.sh <worktree> [--main B] [--dry]          one worktree (master runs it when it accepts / closes an item)
#        worktree-done.sh <worktree> --careful [--dry]           one worktree nobody named, with --sweep's two extra checks (tidy.sh)
#        worktree-done.sh --same <repo> <ref> [--main B]         exit 0 = what this branch changed is in main by other commits (tidy.sh)
#        worktree-done.sh --sweep <repo> [--main B] [--dry]      every worktree of <repo> (checkpoint, cleanup)
# A worktree is removed only when ALL hold:
#   - it is not the main checkout and not locked (`git worktree lock`);
#   - its HEAD is in the main branch (local B or origin/B; default main, else master): the work has landed; or its branch stands on
#     origin at this very commit (asked now) and each file it changed is in origin/B with the same content, or was since the two
#     parted and the whole change is still in it (merged in once more it changes nothing; where the branch only added lines, none of
#     the file's lines is gone); a file it deleted is not there either. Both branches stay;
#     (so a file main has since rewritten beside the change, moved or deleted, or a newer picture, reads as not in main, as does work
#     that came in by a pull merge, a branch that changed no file, and everything while origin's main is newer than here);
#   - (a file on the profile's "Generated files" line that only differs from its commit is no change: a build writes it again)
#   - no file git was told not to look at (skip-worktree, assume-unchanged) is there: its edits do not show in git status;
#   - no git checkout (but a package a build fetched, without own work) and no *-keep folder inside what is disposable;
#   - no tracked change and no untracked file, no rebase, merge, cherry-pick, revert or bisect stopped halfway (its autostash is
#     uncommitted work that git status does not show);
#   - every git-ignored path is disposable: one of its path parts matches MASTER_WT_DISPOSABLE (default: node_modules, dist,
#     build, .build, DerivedData, __pycache__, .pytest_cache, .venv, venv, coverage, .turbo, .next, .vite, .cache, .work,
#     xcuserdata, dist-demo, .wrangler, fitting-pictures, fp-pictures, viewer3d, *.pyc, .DS_Store, *.tsbuildinfo; 16/12: release
#     .work and xcuserdata refused 11 times; 19/12 disk full: 17 landed worktrees kept only for the web build outputs); the ignored paths are the
#     ones that match a rule (--ignored=matching), not a folder git folds them into; anything else (test inputs, evidence, DXF work files) keeps the worktree;
#   - no live process has its working directory inside it (a session or server still using it);
#   - evidence pictures (ignored png / jpg / pdf / webp / gif under docs/evidence, kept in R2 since 25/12) go only when the main
#     checkout's "tools/evidence.sh pending" says each one is in the worktree's docs/evidence/R2-INDEX.tsv with this content; a
#     folder name on the disposable list does not cover them.
# Commits only its reflog or its own refs (refs/worktree, refs/bisect, refs/rewritten) know (reset, amended, rebased) are first kept
# as local refs refs/tidy/<worktree>/<sha>, in every form.
# Entries whose folder is gone are only counted: the folder may be moved or its disk not mounted, and `git worktree prune` deletes
# their HEAD, index and reflog.
# --sweep also keeps (review: a sweep removed a freshly made clean worktree, HEAD = main, e.g. one made for a queued item or another
# session's on the shared Mac):
#   - a worktree with no commits of its own: its HEAD reflog has no commit / merge / rebase / cherry-pick / pull entry, so "in main"
#     only means it was never used;
#   - a worktree younger than MASTER_WT_MIN_AGE_H hours (default 2; its admin dir's birth time).
# The single-worktree form removes what master names (it just accepted that item), with the other checks above.
# The cloud-tests start folder (…/schuco-cloud-tests/folder) is never removed.
# Branches are not deleted (a merged branch costs no disk). --dry says what it would do and removes nothing (a sweep still fetches origin first).
# Prints: "removed <wt>" (exit 0) | "kept <wt>: <why>" (exit 3) | for --sweep one line
#         "worktrees removed <n>, kept <k>[ (<name>: <why>; …)]" (exit 0). Usage → exit 2, a git error → exit 1.
usage="usage: worktree-done.sh <worktree> [--careful] | --sweep <repo> | --same <repo> <ref>  [--main B] [--dry]"
sweep=0; careful=0; same=""; target=""; mainb=""; dry=0
while [ $# -gt 0 ]; do
  case $1 in
    --sweep) [ $# -ge 2 ] || { echo $usage; exit 2; }; sweep=1; target=$2; shift 2 ;;
    --same) [ $# -ge 3 ] && [ -n "$3" ] || { echo $usage; exit 2; }; target=$2; same=$3; shift 3 ;;
    --main) [ $# -ge 2 ] || { echo $usage; exit 2; }; mainb=$2; shift 2 ;;
    --careful) careful=1; shift ;;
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
# (in another locale lsof writes a name with other letters as \\x.., and it would not be found)
cwds=$(LC_ALL= LC_CTYPE=en_US.UTF-8 lsof -a -u $USER -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | sort -u)

# Removing a worktree deletes its reflog, for some commits (reset, amended, rebased, detached) the only thing that still knows
# them. Each one no branch, remote or tag reaches gets a local ref refs/tidy/<worktree>/<sha>; it blocks nothing and is never
# pushed. See them: git for-each-ref refs/tidy. Returns 1 when one cannot be written: then the worktree stays.
keep_commits() {
  local shas sha new name=${${1:t}//[^A-Za-z0-9_-]/-}
  shas=$(git -C $1 log -g --format=%H HEAD 2>/dev/null && git -C $1 for-each-ref --format='%(objectname)' refs/worktree refs/bisect refs/rewritten 2>/dev/null) || return 1
  for sha in ${(u)${(f)shas}}; do   # newest first: one ref covers the commits below it
    new=$(git -C $1 rev-list -1 $sha --not --branches --remotes --tags --glob=refs/tidy 2>/dev/null) || return 1
    [ -z "$new" ] || git -C $1 update-ref refs/tidy/$name/$sha $sha 2>/dev/null || return 1
  done
}

# git that asks origin: no password question, and an origin that does not answer costs seconds, not minutes
ask_git() {
  local ssh=${GIT_SSH_COMMAND:-$(git -C $1 config core.sshCommand 2>/dev/null || echo ssh)}
  GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="$ssh -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=15" \
    git -C $1 -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=15 "${@:2}" 2>/dev/null </dev/null
}

# Is everything this branch changed in origin's main, by other commits? $1 = branch, $2 = repo, $3 = its commit.
# Anything that cannot be read is a no; 2 = origin's main is newer than the one known here.
same_in_main() {
  local m=refs/remotes/origin/$mainb b=$1 mb there meta file mode sha kind now f raw old n=0 mc
  [ -z "$MASTER_NO_ORIGIN" ] || return 1   # the sweep's fetch (tidy.sh's too) just failed: not once more per worktree
  [ -n "$b" ] && mc=$(git -C $2 rev-parse -q --verify $m 2>/dev/null) || return 1
  there=$(ask_git $2 ls-remote origin refs/heads/$b refs/heads/$mainb) || return 1
  there=$'\n'$there$'\n'
  [[ $there == *$'\n'"$3"$'\t'"refs/heads/$b"$'\n'* ]] || return 1
  [[ $there == *$'\n'"$mc"$'\t'"refs/heads/$mainb"$'\n'* ]] || return 2
  mb=$(git -C $2 merge-base $m $3 2>/dev/null) && [ -n "$mb" ] || return 1
  raw=$(mktemp -d) || return 1
  { git -C $2 diff-tree -r --raw --no-renames --no-abbrev -z $mb $3 > $raw/list 2>/dev/null || return 1
    while IFS= read -r -d '' meta && IFS= read -r -d '' file; do
      f=(${=meta}); mode=$f[2]; sha=$f[4]; kind=$f[5]; old=$f[3]; n=$((n+1))
      now=$(git -C $2 --literal-pathspecs ls-tree --full-tree $m -- "$file" 2>/dev/null) || return 1
      if [ "$kind" = D ]; then [ -z "$now" ] && continue; return 1; fi
      [ -n "$now" ] || return 1
      f=(${=${now%%$'\t'*}}); [ "$f[1] $f[3]" = "$mode $sha" ] && continue
      [ "$f[1]" = "$mode" ] || return 1
      git -C $2 --literal-pathspecs log -m --first-parent --raw --no-renames --no-abbrev --format= $mb..$m -- "$file" 2>/dev/null |
        awk -v m=$mode -v s=$sha '$2 == m && $4 == s {f=1} END {exit !f}' || return 1
      # main has another version now: is the whole change still in it, or was it taken back, even in part?
      [ "$sha" = "$old" ] && continue   # it only changed the mode
      if [ "$kind" = A ]; then   # no line of it is gone ("-" = not a text)
        now=$(git -C $2 diff --numstat --no-ext-diff --no-textconv $sha $f[3] 2>/dev/null) && [[ $now == <->$'\t'0$'\t'* ]] && continue
        return 1
      fi
      # only added lines, and none of the file's lines is gone since
      now=$(git -C $2 diff --numstat --no-ext-diff --no-textconv $old $sha 2>/dev/null) && [[ $now == <->$'\t'0$'\t'* ]] &&
        now=$(git -C $2 diff --numstat --no-ext-diff --no-textconv $sha $f[3] 2>/dev/null) && [[ $now == <->$'\t'0$'\t'* ]] && continue
      # else merged into main's file once more it changes nothing (taking it out as a patch may fit the same lines elsewhere)
      git -C $2 cat-file blob $f[3] > $raw/m 2>/dev/null && git -C $2 cat-file blob $old > $raw/o 2>/dev/null && git -C $2 cat-file blob $sha > $raw/b 2>/dev/null || return 1
      git merge-file -p -q $raw/m $raw/o $raw/b > $raw/x 2>/dev/null && cmp -s $raw/x $raw/m || return 1
    done < $raw/list
  } always { rm -rf "${raw:?}" }
  [ $n -gt 0 ]
}

# A git checkout or a *-keep folder in one of these folders: prints the first. A package a build fetched does not count when it
# is clean and has no commit, stash or tag that only this copy knows; nor do SwiftPM's own bare copies of them. $@ = folders
# Returns 1 when a folder could not be read to its end: then nobody knows what is in it.
checkout_in() {
  local g r found
  while [ $# -gt 0 ]; do   # in portions: thousands of paths are too long for one command
    found+=$(find -x "${@[1,200]}" \( -name .git -o -type d -name '*-keep' \) -prune -print0 -o -type f -name HEAD -print0 2>/dev/null) || return 1
    shift $(( $# < 200 ? $# : 200 ))
  done
  for g in ${(0)found}; do
    r=${g:h}
    if [ ${g:t} = HEAD ]; then   # a bare repo has no .git
      [ -d $r/objects ] && [ -d $r/refs ] && [[ ${r:h} != */(SourcePackages|.build)/repositories ]] || continue
      print -r -- $r; return
    fi
    if [[ ${r:h} == */(SourcePackages|.build)/checkouts && -d $g ]] &&
       [ -z "$(git --no-optional-locks -C $r status --porcelain --untracked-files=all 2>&1 || echo no)" ] &&
       [ -z "$(git --git-dir $g rev-list -1 HEAD --all --reflog --not --remotes 2>&1 || echo no)" ]; then continue; fi
    print -r -- $g; return
  done
  return 0
}

# why a worktree must stay, or nothing when it may go. $1 = worktree, $2 = repo (main checkout)
why_keep() {
  local wt=$1 rp=$2 h b ok ign p part bad=() pics=0 out st own drop=()
  [ "${wt:A}" = "${rp:A}" ] && { echo "main checkout"; return; }
  # 30/12: cloud-tests starts its sessions in this one worktree (trusted like its repo); a new one needs no trust, but runs use it
  [[ ${wt:A} == */schuco-cloud-tests/folder ]] && { echo "kept for good: cloud-tests starts its sessions there"; return; }
  [[ $wt == *[\\[:cntrl:]]* ]] && { echo "its name cannot be looked up among the open files"; return; }
  [[ ${wt:A:h}/ == *-keep/* ]] && { echo "kept for good: set aside in a *-keep folder"; return; }
  git -C $rp worktree list --porcelain | awk -v w="$wt" '$1=="worktree" {cur=$2} $1=="locked" && cur==w {f=1} END {exit !f}' && { echo "locked"; return; }
  h=$(git -C $wt rev-parse -q --verify HEAD 2>/dev/null) || { echo "no HEAD"; return; }
  ok=0
  for b in refs/heads/$mainb refs/remotes/origin/$mainb; do
    git -C $rp rev-parse -q --verify $b >/dev/null 2>&1 && git -C $rp merge-base --is-ancestor $h $b 2>/dev/null && { ok=1; break; }
  done
  [ $ok = 1 ] || { same_in_main "$(git -C $wt symbolic-ref -q --short HEAD 2>/dev/null)" $rp $h; ok=$?
    [ $ok = 2 ] && { echo "not in $mainb as known here (${h:0:9}), origin's is newer: git fetch first"; return; }
    [ $ok = 0 ] || { echo "not in $mainb (${h:0:9})"; return; }; }
  own=$(git -C $wt rev-parse --absolute-git-dir 2>/dev/null) && [ -d "$own" ] || { echo "no git folder"; return; }
  for p in rebase-merge rebase-apply MERGE_HEAD MERGE_AUTOSTASH CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG sequencer; do
    [ -e $own/$p ] && { echo "stopped halfway ($p)"; return; }
  done
  if (( sweep || careful )); then
    local gd born
    gd=$(git -C $wt rev-parse --absolute-git-dir 2>/dev/null); born=$(stat -f %B $gd 2>/dev/null)
    [[ $born == <-> ]] && [ $(( $(date +%s) - born )) -lt $(( ${MASTER_WT_MIN_AGE_H:-2} * 3600 )) ] && { echo "younger than ${MASTER_WT_MIN_AGE_H:-2} h"; return; }
    git -C $wt reflog --format=%gs HEAD 2>/dev/null | grep -qE '^(commit|merge|rebase|cherry-pick|pull)' || { echo "no commits of its own (empty or just made)"; return; }
  fi
  st=$(git -C $wt status --porcelain -z --untracked-files=all 2>/dev/null) || { echo "git status does not work"; return; }
  for p in ${(0)st}; do
    [[ $p == ' M '* ]] && (( ${generated[(Ie)${p# M }]} )) && continue
    echo "uncommitted or untracked files"; return
  done
  st=$(git -C $wt ls-files -v -z 2>/dev/null | tr '\n\0' '\0\n' | LC_ALL=C grep -a '^[Sa-z] '; [ "${pipestatus[1]}" = 0 ]) || { echo "git ls-files does not work"; return; }
  for p in ${(f)st}; do [ -e "$wt/${p#? }" -o -L "$wt/${p#? }" ] && { echo "git was told not to look at ${p#? }, so it does not show its edits"; return; }; done
  st=$(git -C $wt status --porcelain -z --ignored=matching --untracked-files=all 2>/dev/null) || { echo "git status does not work"; return; }
  for ign in ${(M)${(0)st}:#!! *}; do
    p=${${ign#!! }%/}; ok=0
    # before the disposable names: a picture in docs/evidence/x/fp-pictures/ is evidence too
    [[ -f $rp/tools/evidence.sh && $p == docs/evidence/* && ${(L)p} == *.(png|jpg|jpeg|pdf|webp|gif) ]] && { pics=1; continue; }
    for part in ${(s:/:)p}; do [[ $part =~ $disp ]] && { ok=1; break; }; done
    [ $ok = 1 ] || { bad+=($p); continue; }
    [ -d "$wt/$p" ] && drop+=("$wt/$p")
  done
  [ ${#bad} -gt 0 ] && { echo "ignored files kept: ${(j:, :)${bad[1,3]}}$([ ${#bad} -gt 3 ] && echo ", …")"; return; }
  p=$(checkout_in $drop) || { echo "its build folders cannot be read to the end"; return; }
  [[ $p == *-keep ]] && { echo "a *-keep folder in a build folder: ${p#$wt/}"; return; }
  [ -n "$p" ] && { echo "a git checkout in a build folder: ${${p#$wt/}%/.git}"; return; }
  if [ $pics = 1 ]; then
    out=$(EVIDENCE_REPO=$wt sh $rp/tools/evidence.sh pending 2>&1) || { echo "evidence pictures not pushed to R2 (tools/evidence.sh push): ${${(f)out}[1]}"; return; }
  fi
  [ -n "$cwds" ] || { echo "cannot tell whether a process works in it (lsof)"; return; }
  print -r -- "$cwds" | awk -v w="$wt" '$0 == w || index($0, w "/") == 1 {f=1} END {exit !f}' && { echo "a live process works in it"; return; }
}
main_of() { local c; c=$(git -C $1 rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1; c=${c:A}; [[ ${c:t} = .git ]] && echo ${c:h} || echo $c; }
repo=$(main_of $target) || { echo "worktree-done: $target is not in a git repo"; exit 1; }
if [ -z "$mainb" ]; then git -C $repo show-ref -q --verify refs/heads/main && mainb=main || mainb=master; fi
if [ -n "$same" ]; then
  h=$(git -C $repo rev-parse -q --verify "$same^{commit}" 2>/dev/null) || exit 1
  same_in_main ${${same#refs/heads/}#refs/remotes/origin/} $repo $h; exit
fi
generated=()
profile=$(${0:A:h}/profile.sh $repo 2>/dev/null) && generated=(${(f)"$(source ${0:A:h}/lib.sh; profile_list $profile "Generated files")"})
remove() {  # $1 = worktree; prints nothing, returns git's status, 3 = a commit could not be kept
  [ $dry = 1 ] && return 0
  keep_commits $1 || return 3
  local g i=0 rc=0 old; old=$(mktemp -d) || return 1
  for g in $generated; do   # all are saved before the first is put back; a link is saved as the link
    i=$((i+1)); git -C $1 diff --quiet -- "$g" 2>/dev/null; [ $? = 1 ] || continue
    cp -pP "$1/$g" $old/$i || { rm -rf "${old:?}"; return 1; }
  done
  i=0; for g in $generated; do i=$((i+1)); [ -e $old/$i -o -L $old/$i ] || continue; git -C $1 checkout -q -- "$g" 2>/dev/null; done
  git -C $repo worktree remove $1 >/dev/null 2>&1; rc=$?
  i=0; [ $rc = 0 ] || for g in $generated; do   # it stays: as it was
    i=$((i+1)); [ -e $old/$i -o -L $old/$i ] || continue
    rm -f "${1:?}/${g:?}"; cp -pP $old/$i "$1/$g"
  done
  rm -rf "${old:?}"; return $rc
}
if [ $sweep = 0 ]; then
  why=$(why_keep $target $repo)
  [ -n "$why" ] && { echo "kept $target: $why"; exit 3; }
  remove $target; rc=$?
  [ $rc = 3 ] && { echo "kept $target: a commit only its reflog has could not be kept under refs/tidy"; exit 3; }
  [ $rc = 0 ] || { echo "worktree-done: git worktree remove $target failed"; exit 1; }
  echo "$([ $dry = 1 ] && echo "would remove" || echo removed) $target"; exit 0
fi
# what landed from elsewhere is only known after a fetch; without one those worktrees stay
ask_git $repo fetch -q origin || MASTER_NO_ORIGIN=1
n=0; lost=0; kept=()
for wt in ${(f)"$(git -C $repo worktree list --porcelain | sed -n 's/^worktree //p')"}; do
  [ "${wt:A}" = "${repo:A}" ] && continue
  [ -d $wt ] || { lost=$((lost+1)); continue; }
  why=$(why_keep $wt $repo)
  if [ -z "$why" ] && { remove $wt; rc=$?; [ $rc = 0 ]; }; then n=$((n+1))
  else kept+=("${wt:t}: ${why:-$([ "$rc" = 3 ] && echo "a commit only its reflog has could not be kept" || echo "remove failed")}"); fi
done
echo "worktrees $([ $dry = 1 ] && echo "to remove" || echo removed) $n, kept ${#kept}${kept:+ (${(j:; :)kept})}$([ $lost = 0 ] || echo "; $lost without a folder, left: git worktree list")"
exit 0
