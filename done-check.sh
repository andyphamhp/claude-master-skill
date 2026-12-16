#!/bin/zsh
# Created by Andy
# The paperwork check of a done report, by script instead of by reading (01-06/12 schuco: 7 of 8 bounces were items accepted
# without a re-review or re-run after their last change: "merged without re-review of its 7 fixes", "review findings fixed but
# not re-reviewed", "did not re-run its tests after the review-fix commit").
#
# usage: done-check.sh <repo> <item> <hash> --briefs DIR [--brief FILE] [--base B] [--map FILE]
#   <repo>   the session's checkout (its worktree), <hash> the commit to accept
#   --brief  default: the newest <briefs>/*-<item>.md
#   --map    the profile's gate map: then a gates receipt (<briefs>/<item>.gates.json, gates.sh) is required and verified
# Checks, one "FAIL …" line each:
#   0. the range is the item's own commits (16/12: after a ff landing, a base before the session's first commit also took in
#      other sessions' and master's commits, 82 "outside Files" lines): in <base>..<hash> a "Master: …" commit never counts, and
#      when some commits name <item> as a word, only those count. Without --base and with nothing new against main (the item
#      landed), the base is the parent of the oldest commit naming <item> in the last 300 of <hash>.
#   1. scope: every file changed in <base>...<hash> matches the brief's "Files:" line(s) (comma- or space-separated globs);
#      a brief without a "Files:" line fails (master writes one in every brief that changes code)
#   2. review: the newest <item>.review*.md / <item>.run*.review.md says verdict ok (a docs-only change, *.md and docs/, needs
#      none); nothing but docs (*.md, docs/) changed after
#      it: after the "head <hash>" it names, or else after the review file's own time
#   3. gates: with --map, the receipt verifies for <hash> (gates.sh verify)
#   4. done file <item>.done.md exists; every "evidence: <path>[, <path>…]" line names files that exist ("evidence: none (<why>)" is allowed);
#      at least one evidence line
#   5. the checkout is clean (git status --porcelain)
# Prints "done-check ok <item> @<hash>" or the FAIL lines, then "done-check FAIL <item> (<n> problems)" (exit 1).
skill=${0:A:h}
usage="usage: done-check.sh <repo> <item> <hash> --briefs DIR [--brief FILE] [--base B] [--map FILE]"
pos=(); briefs=""; brief=""; base=""; map=""; note=""
while [ $# -gt 0 ]; do
  case $1 in
    --briefs) briefs=${2:A}; shift 2 ;;
    --brief) brief=${2:A}; shift 2 ;;
    --base) base=$2; given_base=$2; shift 2 ;;
    --map) map=${2:A}; shift 2 ;;
    -*) echo $usage; exit 2 ;;
    *) pos+=($1); shift ;;
  esac
done
[ ${#pos} -eq 3 ] && [ -d "$briefs" ] || { echo $usage; exit 2; }
repo=${pos[1]:A}; item=${pos[2]}; hash=$(git -C ${pos[1]} rev-parse --verify -q "${pos[3]}^{commit}") || { echo "unknown commit ${pos[3]}"; exit 2; }
fails=()
# the base must exist (08/12 review: base main in a master repo gave an empty change list and passed everything)
if [ -n "$base" ]; then git -C $repo rev-parse -q --verify "$base^{commit}" >/dev/null || { echo "FAIL base $base does not exist"; echo "done-check FAIL $item (1 problems)"; exit 1; }
elif git -C $repo rev-parse -q --verify main >/dev/null; then base=main
elif git -C $repo rev-parse -q --verify master >/dev/null; then base=master
else echo "FAIL no main or master branch: pass --base"; echo "done-check FAIL $item (1 problems)"; exit 1; fi
# the files one commit changed; a merge shows only what its merge resolution itself changed (not the merged-in branch)
files_of() { local par=$(git -C $repo rev-list --parents -n 1 $1 | wc -w)
  if [ $par -gt 2 ]; then git -C $repo diff-tree --cc --name-only -r --no-commit-id $1; else git -C $repo diff-tree --name-only -r --no-commit-id $1; fi; }
# a brief glob as a zsh pattern; words that are not paths ("(and", "its") are skipped instead of aborting the script
pat_ok() { [[ $1 != *[\(\)\<\>\|\#\~\^]* ]] && [[ ${#${1//[^\[]/}} == ${#${1//[^\]]/}} ]]; }

# 0. the item's own commits. A landed item (no --base, nothing against main) gets the base before its oldest named commit.
re="(^|[^[:alnum:]_-])${item//./\\.}([^[:alnum:]_-]|\$)"
if [ -z "$given_base" ] && [ -z "$(git -C $repo rev-list -n 1 $base..$hash 2>/dev/null)" ]; then
  first=$(git -C $repo log --format='%H %s' -n 300 $hash | while read -r c s; do [[ $s != Master[:\ ]* && $s =~ $re ]] && print $c; done | tail -1)
  if [ -n "$first" ] && git -C $repo rev-parse -q --verify "$first^" >/dev/null; then
    base=$(git -C $repo rev-parse "$first^"); note+=" (base ${base:0:8}: the item landed)"; fi
fi
# Not the item's: "Master: …" and commits tagged for another item ("I-243 other-name: …"). An untagged commit ("fix review
# findings", "wip") is the session's own and counts (review 16/12: dropping it let an unreviewed fix through).
tagre='^[A-Za-z]+-[0-9]+[[:space:]]+[^[:space:]:]+:'
own=(); other=(); nmaster=0
for l in ${(f)"$(git -C $repo log --format='%H %s' $base..$hash 2>/dev/null)"}; do
  c=${l%% *}; s=${l#* }
  if [[ $s == Master[:\ ]* ]]; then ((nmaster++))
  elif [[ $s =~ $re ]] || ! [[ $s =~ $tagre ]]; then own+=($c); else other+=($c); fi
done
picked=0; mine=()
[ $(( ${#other} + nmaster )) -gt 0 ] && { picked=1; mine=($own); }
[ $picked = 1 ] && [ $(( ${#own} + ${#other} + nmaster )) -gt ${#mine} ] && \
  note+=" (${#mine} of $(( ${#own} + ${#other} + nmaster )) commits are the item's)"

# 1. scope (zsh arrays, not ls: an empty glob made "ls -t" list the cwd, 16/12 "review tsconfig.tsbuildinfo is not verdict ok")
[ -z "$brief" ] && { b=($briefs/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-$item.md(N.om[1])); brief=${b[1]}; }
if [ $picked = 1 ]; then changed=$(for c in $mine; do files_of $c; done | sort -u)
else changed=$(git -C $repo diff --name-only $base...$hash 2>/dev/null); fi
[ -z "$changed" ] && fails+=("FAIL no change against $base (the wrong base, or the item already landed: pass --base <main before the merge>)")
if [ -z "$brief" ] || [ ! -f "$brief" ]; then fails+=("FAIL no brief for $item in $briefs")
else
  globs=(); for g in ${=${(j: :)${(f)"$(grep -E '^Files:' $brief | sed -E 's/^Files:[[:space:]]*//; s/[`,]/ /g')"}}}; do
    pat_ok "$g" && globs+=(${g//\*\*\//(*\/|)}); done
  if [ ${#globs} -eq 0 ]; then fails+=("FAIL the brief ${brief:t} has no \"Files:\" line (the globs the session may change)")
  else
    for f in ${(f)changed}; do
      ok=0; for g in $globs; do [[ $f == ${~g} ]] && { ok=1; break; }; done
      [ $ok = 0 ] && fails+=("FAIL outside the brief's Files: $f")
    done
  fi
fi

# 2. review
r=($briefs/($item.review*.md|$item.run*.review.md)(N.om[1])); rv=${r[1]}
code=0; for f in ${(f)changed}; do [[ $f == *.md || $f == docs/* ]] || { code=1; break; }; done
if [ -z "$rv" ]; then [ $code = 1 ] && fails+=("FAIL no review file $item.review*.md")
else
  head -5 $rv | grep -q -E 'verdict[ =:]+ok' || fails+=("FAIL review ${rv:t} is not verdict ok")
  rhead=$(head -5 $rv | grep -o -E 'head[ =:]+[0-9a-f]{7,40}' | head -1 | grep -o -E '[0-9a-f]{7,40}$')
  # the branch's own commits after the review: after the "head <hash>" it names, else after its own time (a "YYYYMMDD-HHMMSS"
  # job stamp or "YYYY-MM-DD HH:MM" in its header, else the file's time), compared with each commit's AUTHOR time (a rebase
  # keeps it). Merges count only their own resolution changes.
  if [ -n "$rhead" ] && git -C $repo rev-parse -q --verify "$rhead^{commit}" >/dev/null; then
    commits=$(git -C $repo rev-list $rhead..$hash --not $base 2>/dev/null)
  else
    stamp=$(head -5 $rv | grep -o -E '[0-9]{8}-[0-9]{6}' | head -1)
    if [ -n "$stamp" ]; then since=$(date -j -f '%Y%m%d-%H%M%S' $stamp +%s 2>/dev/null)
    else stamp=$(head -5 $rv | grep -o -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}' | head -1)
      [ -n "$stamp" ] && since=$(date -j -f '%Y-%m-%d %H:%M' "$stamp" +%s 2>/dev/null); fi
    [ -z "$since" ] && since=$(stat -f %m $rv)
    commits=$(git -C $repo log --format='%at %H' $base..$hash 2>/dev/null | awk -v t=$since '$1 > t {print $2}')
  fi
  after=$(for c in ${(f)commits}; do [ $picked = 1 ] && (( ! ${mine[(Ie)$c]} )) && continue; files_of $c; done | sort -u)
  for f in ${(f)after}; do
    [[ $f == *.md || $f == docs/* ]] && continue
    fails+=("FAIL changed after the review (${rv:t}): $f — review again")
  done
fi

# 3. gates
if [ -n "$map" ]; then
  g=$($skill/gates.sh verify $briefs/$item.gates.json $repo $hash --map $map --base $base) || fails+=(${(f)g})
fi

# 4. done file and evidence
df=$briefs/$item.done.md
if [ ! -f $df ]; then fails+=("FAIL no done file ${df:t}")
else
  ev=(${(f)"$(grep -i -E '^[-*[:space:]]*evidence:' $df | sed -E 's/^[-*[:space:]]*[Ee]vidence:[[:space:]]*//')"})
  [ ${#ev} -eq 0 ] && fails+=("FAIL the done file has no \"evidence: <path>\" line (or \"evidence: none (<why>)\")")
  for e in $ev; do
    [[ $e == none* ]] && continue
    p=${e%% \(*}; p=${p//\`/}; p=${p%"${p##*[![:space:]]}"}
    # one path (it may hold a comma), else a comma-joined list (16/12: "evidence: a.png, b.png")
    ps=("$p"); [[ $p == /* ]] || ps=("$repo/$p")
    [ -e "${ps[1]}" ] || [[ $p != *,* ]] || { ps=(); for q in ${(s:,:)p}; do q=${q#"${q%%[![:space:]]*}"}; q=${q%"${q##*[![:space:]]}"}
      [ -n "$q" ] && { [[ $q == /* ]] && ps+=("$q") || ps+=("$repo/$q"); }; done; }
    for q in $ps; do [ -e "$q" ] || fails+=("FAIL evidence missing: ${q#$repo/}"); done
  done
fi

# 5. clean checkout
[ -n "$(git -C $repo status --porcelain 2>/dev/null)" ] && fails+=("FAIL uncommitted changes in $repo")

if [ ${#fails} -eq 0 ]; then echo "done-check ok $item @${hash:0:8}$note"; exit 0; fi
printf '%s\n' "${fails[@]}"; echo "done-check FAIL $item (${#fails} problems)"; exit 1
