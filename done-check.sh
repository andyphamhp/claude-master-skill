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
#   1. scope: every file changed in <base>...<hash> matches the brief's "Files:" line(s) (comma- or space-separated globs; {a,b} is expanded);
#      a brief without a "Files:" line fails (master writes one in every brief that changes code)
#   2. review: the newest <item>.review*.md / <item>.run*.review.md says verdict ok in its last verdict statement (a docs-only change, *.md and docs/, needs
#      none); nothing but docs (*.md, docs/) changed after
#      it: after the "head <hash>" it names, or else after the review file's own time
#   3. gates: with --map, the receipt verifies for <hash> (gates.sh verify); reused passes are printed under the ok line
#   4. done file <item>.done.md exists; every "evidence: <path>[, <path>…]" line names files that exist ("evidence: none (<why>)" is allowed);
#      at least one evidence line. A picture under docs/evidence that is not on this disk counts when docs/evidence/R2-INDEX.tsv
#      lists it (or files below that folder); where the checkout has tools/evidence.sh, no picture in it may be unpushed
#   5. the checkout is clean (git status --porcelain)
#   6. <hash> is on origin/<main> (18-19/12: ota-404 and ring-split-reason were deployed from a branch not on main, and a later
#      deploy from main would have removed the fix; 19/12: commits left unpushed on the main checkout). The session lands
#      (rebase, fast-forward, push, never --force) before done and before any deploy. A repo with no origin remote: not checked.
# Not scope (19/12, 5 items accepted by hand): commits of another item ("other-item: …", "other-item review 2: …", "I-1 x: …")
# and files matching $MASTER_SCOPE_IGNORE (default: the review runner's cost-log.jsonl, which every review appends to).
# Prints "done-check ok <item> @<hash>" or the FAIL lines, then "done-check FAIL <item> (<n> problems)" (exit 1).
skill=${0:A:h}
usage="usage: done-check.sh <repo> <item> <hash> --briefs DIR [--brief FILE] [--base B] [--map FILE]"
pos=(); briefs=""; brief=""; base=""; map=""; note=""; reused=()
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
source ${0:A:h}/perf-event.sh 2>/dev/null && perf_event done-report $item   # landing time: done report → perf-event.sh landed
fails=()
# the base must exist (08/12 review: base main in a master repo gave an empty change list and passed everything)
if [ -n "$base" ]; then git -C $repo rev-parse -q --verify "$base^{commit}" >/dev/null || { echo "FAIL base $base does not exist"; echo "done-check FAIL $item (1 problems)"; exit 1; }
elif git -C $repo rev-parse -q --verify main >/dev/null; then base=main
elif git -C $repo rev-parse -q --verify master >/dev/null; then base=master
else echo "FAIL no main or master branch: pass --base"; echo "done-check FAIL $item (1 problems)"; exit 1; fi
# the files one commit changed; a merge shows only what its merge resolution itself changed (not the merged-in branch)
files_of() { local par=$(git -C $repo rev-list --parents -n 1 $1 | wc -w)
  if [ $par -gt 2 ]; then git -C $repo -c core.quotePath=false diff-tree --cc --name-only -r --no-commit-id $1; else git -C $repo -c core.quotePath=false diff-tree --name-only -r --no-commit-id $1; fi; }
# a brief glob as a zsh pattern; words that are not paths ("(and", "its") are skipped instead of aborting the script
# the brief glob nearest to a file outside them: the longest shared start with the glob's literal part (19/12: a file in
# engine-ts/test/editor/ against engine-ts/test/editor-*.test.ts, a brief mistake the FAIL line now points at)
closest() { local f=$1 g lit n bn=0 best=""
  for g in $orig; do lit=${g%%[\*\?\[]*}; n=0
    while (( n < ${#lit} && n < ${#f} )) && [[ ${lit[n+1]} == ${f[n+1]} ]]; do ((n++)); done
    (( n > bn )) && { bn=$n; best=$g; }; done
  print -r -- $best; }
pat_ok() { [[ $1 != *[\(\)\<\>\|\#\~\^]* ]] && [[ ${#${1//[^\[]/}} == ${#${1//[^\]]/}} ]]; }
# the globs of a brief's "Files:" lines, one per line. A comma or space inside {…} does not end a glob, and the braces are
# expanded here (29/12: "src/{a,b}.ts" was split at its comma, so every file was "outside the brief").
files_globs() { grep -E '^Files:' $1 | python3 -I -c '
import re, sys
def expand(t):
    m = re.search(r"\{([^{}]*,[^{}]*)\}", t)
    return [t] if not m else [g for a in m[1].split(",") for g in expand(t[:m.start()] + a + t[m.end():])]
for line in sys.stdin:
    line = re.sub(r"^Files:\s*", "", line).replace("`", " ")
    whole, depth, cur = line.count("{") == line.count("}"), 0, ""
    for ch in line + " ":
        if whole and ch in "{}": depth = max(0, depth + (1 if ch == "{" else -1))
        if depth and ch.isspace(): continue
        if ch.isspace() or (ch == "," and not depth):
            if cur: print(*expand(cur), sep="\n")
            cur = ""
        else: cur += ch
'; }
# Does the review say ok? The last verdict statement in the file decides (29/12: own-projects-4, "CHANGES NEEDED" then
# "APPROVED", was "not verdict ok"). Fails closed (review 30/12): a line that starts with "verdict" and is not a plain ok is
# a no, a conditional ok ("ok once F1 is fixed") is a no, and an ok inside a quote or a fenced block says nothing. A runner
# file whose job header says changes or blocked stays red: its last chunk can say ok while the whole says changes. Other
# running text and table rows are no statement.
review_ok() { python3 -I -c '
import re, sys
lines = open(sys.argv[1], encoding="utf-8", errors="replace").read().splitlines()
# Only known forms of "ok" count; anything else said about a verdict is a no (30/12: a list of bad wordings was always short).
NO = r"(changes (needed|requested|required)|needs changes|not approved|not ok|do not merge|rejected|blocked)"
SEP = r"(?:\s*[:=→—–|]\s*|\s+-\s+|\s+is\s+|\s+)"
OK = r"(?:ok|approved|safe to merge)(?![\w-])"
# inside an accepted tail: words that make the ok conditional or partial
COND = r"\b(once|if|when|provided|unless|pending|until|except|with|but|assuming|subject)\b"
BADREST = (r"(?<!no )\bchanges (needed|requested|required)\b(?!\))|do not merge|not approved|not ok|must be fixed|\bbut\b"
           r"|\b(once|when|after|until|unless)\b.*\b(fixed|fix|lands|green)\b")

def tail_ok(t):
    t = re.sub(r"^ to (merge|land)\b|-->\s*$", "", t).strip()
    m = re.match(r"\(([^()]*)\)(.*)$", t)
    if m:
        if re.match(r"(only|once|if|when|provided|unless|pending|until|except|with|but|assuming|subject)\b", m[1], re.I) or re.search(r"\b(is|are) fixed\b", m[1]):
            return False
        t = m[2].strip()
    if not re.sub(r"[.! ]", "", t): return True
    if t.startswith("·") or re.match(r"[.!]\s", t):
        return not re.search(BADREST, t, re.I) or bool(re.fullmatch(r"[.!] no changes (needed|requested|required)[.! ]*", t, re.I))
    m = re.match(r"(?:[,;]|[—–]|-\s)\s*(no |nothing |head [0-9a-f]+)(.*)$", t, re.I)
    return bool(m) and not re.search(COND, m[2], re.I)

verdict, fence, comment, pending = None, None, False, False
for i, raw in enumerate(lines):
    l = raw.strip()
    f = re.match(r"(`{3,}(?=[^`]*$)|~{3,})", l)
    if fence:
        if f and f[1][0] == fence[0] and len(f[1]) >= len(fence) and l == f[1]: fence = None; continue
    elif f: fence = f[1]; continue
    job = re.match(r"<!--\s*job\b.*?\bverdict[ =:]+([^\s·>]+)", l)
    if job and not fence:
        if job[1] != "ok":
            if i < 5: sys.exit(1)
            verdict = False
        else: verdict = True
        continue
    quoted = bool(fence) or comment or l.startswith(">") or raw.startswith(("    ", "\t"))
    if not fence:
        if "<!--" in l and "-->" not in l.split("<!--")[-1]: comment = True
        elif "-->" in l: comment = False
    plain = re.sub(r"`[^`]*`", " ", l)
    flat = re.sub(r"[*_`]", "", l)
    # an older pass quoted as history: "(verdict then: not ok)"
    plain, flat = (re.sub(r"\(verdict then:[^()]*\)", " ", x) for x in (plain, flat))
    if pending and flat:
        pending = False
        if not re.match(r"(final |overall )?verdict\b", flat, re.I): flat = "Verdict: " + flat; plain = "Verdict: " + plain
    if not quoted and re.fullmatch(r"#{1,6}\s*(final |overall )?verdict\s*:?", flat, re.I) or (not quoted and re.fullmatch(r"(final |overall )?verdict\s*:", flat, re.I)):
        pending = True
        continue
    head = re.match(r"#{1,6}\s", l)
    s = re.sub(r"^(?:[#>\-+| ]|\d+[.)] )*", "", flat)
    lead = re.match(r"(final |overall )?(verdict|round|head|pass|second|third|re-?review)\b", s, re.I)
    bare = re.fullmatch(r"[#>*\- ]*(APPROVED|CHANGES|BLOCKED)[*.: ]*", l)
    good = bad = False
    m = re.search(r"\bverdict\b" + SEP + OK, flat, re.I)
    if m:
        pre = re.sub(r"^(?:[#>\- ]|\d+[.)] )*", "", flat[:m.start()])
        stated = re.fullmatch(r"(final |overall )?", pre, re.I) or (
            (head or lead or i < 5) and re.search(r"[·:,;(|—–-]\s*$", pre)) or (head and not re.search(r"\b(not|no|expected)\b", pre, re.I))
        if stated:
            if tail_ok(flat[m.end():]): good = True
            else: bad = True
    a = re.match(r"(?:✅\s*)?APPROVED(?![\w-])", s)
    if a and not re.sub(r"[.! ]", "", s[a.end():]): good = True
    h = head and re.search(r": *(APPROVED|ok)(?![\w-])", flat)
    if h:
        if tail_ok(flat[h.end():]) and not re.search(r"\b(not|no)\b", flat[:h.start()], re.I): good = True
        else: bad = True
    if not good and (
            re.search(r"verdict[ =:*]+(changes|blocked|not)\b", plain, re.I)
            or re.search(r"\bverdict\b(\s*[:=→|]|\s+[—–-]\s|\s+is\s)", s if re.match(r"(final |overall )?verdict\b", s, re.I) else "", re.I)
            or re.search(r"\bverdict (is )?(changes|blocked|not ok|rejected)\b|\| *verdict *\| *changes", flat, re.I)
            or re.match(r"(not approved|changes (needed|requested|required)|not ok to (merge|land)|do not merge)\b", s, re.I)
            or re.match(r"(BLOCKED|REJECTED)\b|CHANGES\s*(:|$)", s)
            or ((head or lead) and re.search(r":\s*" + NO + r"\b", plain, re.I))
            or ((head or lead or bare) and (re.search(r"\b(changes (needed|requested|required)|not approved|do not merge)\b", re.sub(r"\bno changes (needed|requested|required)", " ", plain, flags=re.I), re.I)
                                             or re.search(r"\b(CHANGES|BLOCKED)\b", plain)))):
        bad = True
    if bad: verdict = False
    elif good and not quoted: verdict = True
sys.exit(0 if verdict else 1)
' $1; }

# 0. the item's own commits. A landed item (no --base, nothing against main) gets the base before its oldest named commit.
re="(^|[^[:alnum:]_-])${item//./\\.}([^[:alnum:]_-]|\$)"
if [ -z "$given_base" ] && [ -z "$(git -C $repo rev-list -n 1 $base..$hash 2>/dev/null)" ]; then
  first=$(git -C $repo log --format='%H %s' -n 300 $hash | while read -r c s; do [[ $s != Master[:\ ]* && $s =~ $re ]] && print $c; done | tail -1)
  if [ -n "$first" ] && git -C $repo rev-parse -q --verify "$first^" >/dev/null; then
    base=$(git -C $repo rev-parse "$first^"); note+=" (base ${base:0:8}: the item landed)"; fi
fi
# Not the item's: "Master: …" and commits tagged for another item ("I-243 other-name: …"). An untagged commit ("fix review
# findings", "wip") is the session's own and counts (review 16/12: dropping it let an unreviewed fix through).
# A tag is "<ticket> <item>:" or a hyphenated item name then ":" or " review" (19/12: "tuan-10-readiness: …" between
# ring-split-reason's commits counted as untagged, so as its own). One-word prefixes ("fix:", "wip:") stay the session's, and a
# hyphenated prefix counts as another item only when that item has a brief in --briefs ("follow-up: …" stays the session's).
tagre='^[A-Za-z]+-[0-9]+[[:space:]]+[^[:space:]:]+:'; hypre='^([a-z0-9]+(-[a-z0-9.]+)+)(:|[[:space:]]+review)'
own=(); other=(); nmaster=0
for l in ${(f)"$(git -C $repo log --format='%H %s' $base..$hash 2>/dev/null)"}; do
  c=${l%% *}; s=${l#* }
  if [[ $s == Master[:\ ]* ]]; then ((nmaster++))
  elif [[ $s =~ $re ]]; then own+=($c)
  elif [[ $s =~ $tagre ]]; then other+=($c)
  elif [[ $s =~ $hypre ]] && ob=($briefs/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-${match[1]}.md(N)) && (( ${#ob} )); then other+=($c)
  else own+=($c); fi
done
picked=0; mine=()
[ $(( ${#other} + nmaster )) -gt 0 ] && { picked=1; mine=($own); }
[ $picked = 1 ] && [ $(( ${#own} + ${#other} + nmaster )) -gt ${#mine} ] && \
  note+=" (${#mine} of $(( ${#own} + ${#other} + nmaster )) commits are the item's)"

# 1. scope (zsh arrays, not ls: an empty glob made "ls -t" list the cwd, 16/12 "review tsconfig.tsbuildinfo is not verdict ok")
[ -z "$brief" ] && { b=($briefs/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-$item.md(N.om[1])); brief=${b[1]}; }
if [ $picked = 1 ]; then changed=$(for c in $mine; do files_of $c; done | sort -u)
else changed=$(git -C $repo -c core.quotePath=false diff --no-renames --name-only $base...$hash 2>/dev/null); fi
skipre=${MASTER_SCOPE_IGNORE:-'(^|/)cost-log\.jsonl$'}
changed=$(print -r -- "$changed" | grep -v -E "$skipre")
[ -z "$changed" ] && fails+=("FAIL no change against $base (the wrong base, or the item already landed: pass --base <main before the merge>)")
if [ -z "$brief" ] || [ ! -f "$brief" ]; then fails+=("FAIL no brief for $item in $briefs")
else
  globs=(); orig=(); for g in ${(f)"$(files_globs $brief)"}; do
    pat_ok "$g" && { globs+=(${g//\*\*\//(*\/|)}); orig+=($g); }; done
  if [ ${#globs} -eq 0 ]; then fails+=("FAIL the brief ${brief:t} has no \"Files:\" line (the globs the session may change)")
  else
    for f in ${(f)changed}; do
      ok=0; for g in $globs; do [[ $f == ${~g} ]] && { ok=1; break; }; done
      [ $ok = 0 ] && { cg=$(closest $f); fails+=("FAIL outside the brief's Files: $f${cg:+ (closest glob: $cg)}"); }
    done
  fi
fi

# 2. review: the highest run number (<item>.runN.review.md; <item>.review.md is run 1), then the job stamp, then the file
# time (19/12: by file time alone it took run5 although run6 was the last; a checkout gives every file the same time)
rv=""; best=""
for f in $briefs/($item.review*.md|$item.run*.review.md)(N.); do
  t=${f:t}; n=1; [[ $t =~ '\.run([0-9]+)\.review\.md$' || $t =~ '\.review[-.]?([0-9]+)\.md$' ]] && n=$match[1]
  st=$(head -5 $f | grep -o -E '[0-9]{8}-[0-9]{6}' | head -1); st=${st//-/}
  [ -z "$st" ] && st=$(date -r $(stat -f %m $f) +%Y%m%d%H%M%S)
  k=$(printf '%06d%s' $n $st); [[ -z $best || $k > $best ]] && { best=$k; rv=$f; }
done
code=0; for f in ${(f)changed}; do [[ $f == *.md || $f == docs/* ]] || { code=1; break; }; done
if [ -z "$rv" ]; then [ $code = 1 ] && fails+=("FAIL no review file $item.review*.md")
else
  review_ok $rv || fails+=("FAIL review ${rv:t} is not verdict ok")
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
  after=$(for c in ${(f)commits}; do [ $picked = 1 ] && (( ! ${mine[(Ie)$c]} )) && continue; files_of $c; done | sort -u | grep -v -E "$skipre")
  for f in ${(f)after}; do
    [[ $f == *.md || $f == docs/* ]] && continue
    fails+=("FAIL changed after the review (${rv:t}): $f — review again")
  done
fi

# 3. gates
if [ -n "$map" ]; then
  if g=$($skill/gates.sh verify $briefs/$item.gates.json $repo $hash --map $map --base $base); then reused=(${(M)${(f)g}:#reused:*})
  else fails+=(${(f)g}); fi
fi

# 4. done file and evidence
# $1 = path from the repo root: a picture, or a folder of pictures, listed in the R2 index
in_r2() { local k=${1%/}; [[ $k == docs/evidence/?* && -f $repo/docs/evidence/R2-INDEX.tsv ]] || return 1
  k=${k#docs/evidence/} awk -F'\t' 'NR > 1 && ($1 == ENVIRON["k"] || index($1, ENVIRON["k"] "/") == 1) {f=1; exit} END {exit !f}' $repo/docs/evidence/R2-INDEX.tsv; }
if [ -f $repo/tools/evidence.sh ]; then
  out=$(sh $repo/tools/evidence.sh pending 2>&1) || fails+=("FAIL pictures not pushed to R2 (tools/evidence.sh push): ${${(f)out}[1]} (${${(f)out}[-1]})")
fi
df=$briefs/$item.done.md
if [ ! -f $df ]; then fails+=("FAIL no done file ${df:t}")
else
  ev=(${(f)"$(grep -i -E '^[-*[:space:]]*evidence:' $df | sed -E 's/^[-*[:space:]]*[Ee]vidence:[[:space:]]*//')"})
  [ ${#ev} -eq 0 ] && fails+=("FAIL the done file has no \"evidence: <path>\" line (or \"evidence: none (<why>)\")")
  for e in $ev; do
    [[ $e == none* ]] && continue
    p=${e%% \(*}; p=${p//\`/}; p=${p%"${p##*[![:space:]]}"}
    # one path (it may hold a comma), else a comma-joined list (16/12: "evidence: a.png, b.png")
    ps=("$p"); [[ $p == /* ]] || ps=("$repo/$p"); edir=
    [ -e "${ps[1]}" ] || [[ $p != *,* ]] || { ps=(); for q in ${(s:,:)p}; do q=${q#"${q%%[![:space:]]*}"}; q=${q%"${q##*[![:space:]]}"}
      [ -z "$q" ] && continue
      # a bare name after a path is in that path's folder (19/12: "<dir>/fp-compare.md, numbers.json"), never a same-named top file
      if [[ $q == /* ]]; then ps+=("$q"); elif [[ $q != */* && -n $edir ]]; then ps+=("$edir/$q"); else ps+=("$repo/$q"); fi
      [[ $q == */* ]] && edir=${ps[-1]%/*}; done; }
    for q in $ps; do [ -e "$q" ] || in_r2 "${q#$repo/}" || fails+=("FAIL evidence missing: ${q#$repo/}"); done
  done
fi

# 5. clean checkout
[ -n "$(git -C $repo status --porcelain 2>/dev/null)" ] && fails+=("FAIL uncommitted changes in $repo")

# 6. on origin/<main>
if git -C $repo remote get-url origin >/dev/null 2>&1; then
  tmo=(); command -v timeout >/dev/null && tmo=(timeout 60)
  GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh} -o BatchMode=yes" $tmo git -C $repo fetch -q origin 2>/dev/null </dev/null
  om=""; for b in main master; do git -C $repo rev-parse -q --verify refs/remotes/origin/$b >/dev/null && { om=origin/$b; break; }; done
  if [ -z "$om" ]; then fails+=("FAIL no origin/main or origin/master to check that ${hash:0:8} landed")
  elif ! git -C $repo merge-base --is-ancestor $hash $om; then
    fails+=("FAIL ${hash:0:8} is not on $om: land it (rebase on $om, fast-forward, push; never --force) before done and before any deploy")
  fi
else note+=" (no origin remote: landing not checked)"; fi

if [ ${#fails} -eq 0 ]; then echo "done-check ok $item @${hash:0:8}$note"; [ ${#reused} -eq 0 ] || printf '%s\n' "${reused[@]}"; exit 0; fi
printf '%s\n' "${fails[@]}"; echo "done-check FAIL $item (${#fails} problems)"; exit 1
