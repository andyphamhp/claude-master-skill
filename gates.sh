#!/bin/zsh
# Created by Andy
# Runs the gates a change needs, on the exact committed tree, and writes a receipt; verifies a receipt before landing or accepting.
# 01-06/12 schuco: about 11 broken mains came from suites that were not run, or not run on the code that landed ("that session did
# not run the iOS suite", a done file that "claimed exit 0", 1456 green from a stale DerivedData). The list of required suites was
# prose in the profile; master only read the done file.
#
# usage: gates.sh run <repo> <item> --map <file> [--base B] [--out DIR] [--no-heavy] [--fresh]
#        gates.sh verify <receipt> <repo> <hash> --map <file> [--base B]
# The gate map (path in the profile, "Gate map: <file>"): one rule per line, "<glob><TAB><command>"; "#" starts a comment. A glob
# matches a changed path (zsh pattern, "*" crosses "/"); "*" alone = every change. Commands run from the repo root.
# Optional third column "<TAB><deps>": the files / folders (from the repo root, space-separated, no globs) the command reads.
# A map with at least one third column turns reuse on; a map with none behaves as before (every command runs).
# Reuse (25/12: 393 test runs in 24 h, many on content that had already passed): a pass on this machine is reused when it is the
#   same command, the same node version and the same content, at most 7 days old. Content = the deps' tree hashes + every
#   top-level file except *.md + every lockfile; a row without deps = the whole tree; "-" = never reuse (use it when the result
#   depends on more than the files: git history, the network, a live service). Only exit 0 on a committed, clean tree is kept;
#   a failure drops the earlier pass; a path that is not in the commit, a hidden (assume-unchanged / skip-worktree) file or a
#   tree a command has changed = run. The receipt says "reused from <item> @<hash>, <time>". --fresh runs everything.
#   Ignored files (.env, node_modules) are not part of the content: after changing one by hand, pass --fresh.
# A changed top-level file (not *.md) also runs every command that has a third column: no folder glob names it.
#   engine-ts/*	cd engine-ts && npx vitest run
#   ios/*	xcodebuild test -scheme App -destination 'platform=iOS Simulator,name=gates'
# run: refuses a tree with uncommitted changes; runs every command whose glob matches a file changed in <base>...HEAD (each through
#   heavy.sh unless --no-heavy); writes <out>/<item>.gates.json (head, tree, base, each command with its exit code and seconds).
#   Prints "gates ok <item> @<head> (<n> commands[, <k> reused])" or "gates FAIL <item>: <command> exit <rc>" (exit 1).
# Output (26/12: three red commands cost a second run each, because the output was thrown away): every command that runs writes its
#   output to <state>/gates-logs/<item>/<n>-<short name>.log (folder 700, file 600: a test may print anything), kept 7 days, the
#   last 5 MB of each. A red command prints, after the one line, the failing test names found (with the line under each) and the
#   log to read. The receipt gets, per command, "log" (relative to <state>/gates-logs), "load_start" / "load_end" (1 minute load; the wait for a heavy slot is
#   between them) and "failed" (names only: no other output goes into a receipt). A log that cannot be written changes nothing. "map" is
#   relative to the repo when it lies inside it.
# verify: the receipt is for the same tree as <hash>, every command passed, and it covers every rule the map gives for
#   <base>...<hash> now. Prints a "reused: …" line per reused pass, then "gates verified <item> @<hash>" or one "FAIL …" line per problem (exit 1).
skill=${0:A:h}
usage="usage: gates.sh run <repo> <item> --map <file> [--base B] [--out DIR] [--no-heavy] [--fresh] | gates.sh verify <receipt> <repo> <hash> --map <file> [--base B]"
cmd=$1; shift 2>/dev/null
case $cmd in run|verify) ;; *) echo $usage; exit 2 ;; esac
pos=(); map=""; base=""; out=""; heavy=1; fresh=0
while [ $# -gt 0 ]; do
  case $1 in
    --map) map=${2:A}; shift 2 ;;
    --base) base=$2; shift 2 ;;
    --out) out=${2:A}; shift 2 ;;
    --no-heavy) heavy=0; shift ;;
    --fresh) fresh=1; shift ;;
    -*) echo $usage; exit 2 ;;
    *) pos+=($1); shift ;;
  esac
done
[ -f "$map" ] || { echo "no gate map ${map:-(--map missing)}"; exit 2; }
# the base must exist (08/12 review: a repo whose branch is master, with base main, gave an empty change list and "gates ok")
base_of() {
  if [ -n "$base" ]; then git -C $1 rev-parse -q --verify "$base^{commit}" >/dev/null || { echo "FAIL base $base does not exist in $1"; exit 2; }
  elif git -C $1 rev-parse -q --verify main >/dev/null; then base=main
  elif git -C $1 rev-parse -q --verify master >/dev/null; then base=master
  else echo "FAIL no main or master branch in $1: pass --base"; exit 2; fi
}
# a map glob as a zsh pattern: "**/" also matches no folder at all ("src/**/*.ts" matches src/a.ts)
pat() { local g=${1//\*\*\//(*\/|)}; echo $g; }

# the rules the map gives for a list of changed paths: one command per line, each once, in map order
needed() {
  local changed=$1 glob command deps f seen=() root=0
  # a root file except *.md is an input of every command with a third column (as in key_of), and no folder glob names it
  for f in ${(f)changed}; do [[ $f == */* || $f == *.md ]] || root=1; done
  while IFS=$'\t' read -r glob command deps; do
    [[ -z $glob || $glob == \#* || -z $command ]] && continue
    (( ${seen[(Ie)$command]} )) && continue
    (( root )) && [ -n "$deps" ] && { seen+=("$command"); continue; }
    for f in ${(f)changed}; do
      if [[ $glob == '*' || $f == ${~$(pat $glob)} ]]; then seen+=("$command"); break; fi
    done
  done < $map
  printf '%s\n' "${seen[@]}"
}

# the third column for a command, over all its rows: "" = the whole tree (also when one row has none), "-" = never reuse
deps_of() {
  GATE_CMD=$1 awk -F'\t+' '!/^#/ && $2 == ENVIRON["GATE_CMD"] { if ($3 == "-") no = 1; else if ($3 == "") whole = 1; else d = d " " $3 }
    END { print (no ? "-" : whole ? "" : d) }' $map
}
load1() { sysctl -n vm.loadavg 2>/dev/null | awk '{ print $2 }'; }
# a new, empty log for the command with short name $1: <n> counts up across runs, so a rerun never overwrites the red log.
# Prints nothing when no log can be made, or when the folder is inside the repo and git would see it.
new_log() {
  local idir=$logroot/${item//\//_} f k last=0 i
  { (umask 077; mkdir -p $idir) && chmod 700 $logroot $idir; } 2>/dev/null || return 0
  [[ ${logroot:A} == ${repo:A}/* ]] && ! git -C $repo check-ignore -q ${idir:A}/x.log && return 0
  for f in $idir/*.log(N); do k=${${f:t}%%-*}; [[ $k == <-> ]] && (( k > last )) && last=$k; done
  for i in {1..20}; do
    f=$idir/$((last + i))-$1.log
    (umask 077; setopt noclobber; : > $f) 2>/dev/null && { print -r -- $f; return 0; }
  done
}
# the failing test names in a log → <names file>, one per line; prints them, each with the line under it
failures() {
  python3 -I - "$1" "$2" <<'PY'
import re, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # a non-UTF-8 locale must not break the report
ansi = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
with open(sys.argv[1], "rb") as f:
    # a progress line rewritten with \r: each part is a line of its own
    lines = [ansi.sub("", l).strip() for l in re.split(r"\r\n|\r|\n", f.read().decode("utf-8", "replace"))]
# vitest "FAIL file > test", run.sh / unittest "FAIL ...", pytest "FAILED ...", node:test / Swift Testing marks, TAP, xcodebuild
red = re.compile(r"^(FAIL\b|FAILED\b|[✘✖✗] |not ok )|^Test Case .* failed")
if not any(red.search(l) for l in lines):
    red = re.compile(r"^× ")
found = {}
for i, l in enumerate(lines):
    if red.search(l) and l[:300] not in found:
        under = lines[i + 1] if i + 1 < len(lines) else ""
        found[l[:300]] = "" if red.search(under) else under[:200]
for name, under in list(found.items())[:20]:
    print("    " + name)
    if under:
        print("        " + under)
if len(found) > 20:
    print(f"    … {len(found) - 20} more")
if not found:
    print("    no failing test name found")
# the receipt gets the name only: pytest and Swift Testing put the failed values on the same line
def name_of(l):
    if l.startswith("FAILED "):
        return l.split(" - ")[0]
    if l.startswith(("✘", "✖", "✗")):
        return l.split(" recorded an issue")[0]
    return l
names = list(dict.fromkeys(name_of(n) for n in found))[:50]
open(sys.argv[2], "w", encoding="utf-8").write("".join(n + "\n" for n in names))
PY
}
dirty() { [ -n "$(git -C $repo status --porcelain --untracked-files=normal --ignore-submodules=none 2>/dev/null)" ]; }
# the cache key of <command> with <deps> on $head; fails (= run) on any doubt
key_of() {
  local command=$1 deps=$2 gd nv src entry p
  [[ $deps == - ]] && return 1
  gd=$(git -C $repo rev-parse --git-common-dir) && gd=$(cd $repo && cd $gd && pwd -P) || return 1
  nv=$(cd $repo && zsh -c 'node -v' 2>/dev/null) || nv=none
  if [ -z "$deps" ]; then src=$tree
  else
    for p in ${=deps}; do
      p=${p%/}
      [[ -z $p || $p == *[\*\?\[]* ]] && return 1
      entry=$(git -C $repo ls-tree --full-tree $head -- $p 2>/dev/null)
      [ -n "$entry" ] || return 1
      src+="$entry"$'\n'
    done
    src+=$(git -C $repo ls-tree --full-tree $head | awk -F'\t' '$1 ~ / blob / && $2 !~ /\.md$/') || return 1
    src+=$'\n'$(git -C $repo ls-tree -r --full-tree $head | sed 's/"$//' | awk -F'\t' '{ n = $2; sub(/.*\//, "", n) }
      n ~ /^(package-lock\.json|npm-shrinkwrap\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lockb?|Podfile\.lock|Package\.resolved|Cargo\.lock|Gemfile\.lock|go\.sum|poetry\.lock|uv\.lock|composer\.lock|requirements.*\.txt)$/') || return 1
  fi
  print -r -- "v1"$'\n'"$gd"$'\n'"$command"$'\n'"$nv"$'\n'"$src" | shasum -a 256 | cut -c1-64
}

if [ $cmd = run ]; then
  [ ${#pos} -eq 2 ] || { echo $usage; exit 2; }
  repo=${pos[1]:A}; item=${pos[2]}; out=${out:-$repo}
  dirty && { echo "gates FAIL $item: uncommitted changes in $repo (gates run on a committed tree only)"; exit 1; }
  head=$(git -C $repo rev-parse HEAD) || exit 2
  tree=$(git -C $repo rev-parse 'HEAD^{tree}')
  base_of $repo
  changed=$(git -C $repo -c core.quotePath=false diff --no-renames --name-only $base...HEAD 2>/dev/null)
  # nothing changed against the base = the wrong base, or a run on main after landing (the gates would run nothing)
  [ -z "$changed" ] && { echo "gates FAIL $item: no change against $base (run on the item's branch before it lands, or pass --base <main before the merge>)"; exit 1; }
  cmds=$(needed "$changed")
  source $skill/lib.sh; source $skill/perf-event.sh
  project=$(cd $repo && project_name)
  cache=${MASTER_STATE_DIR:-$skill/state}/gates-cache; mkdir -p $cache 2>/dev/null; rm -f $cache/*(N.mh+168) 2>/dev/null
  reuse=0; awk -F'\t+' '!/^#/ && NF >= 3 && $3 != "" { f = 1 } END { exit !f }' $map && reuse=1
  keep=1; git -C $repo ls-files -v 2>/dev/null | grep -q '^[a-zS]' && keep=0
  logroot=${MASTER_STATE_DIR:-$skill/state}/gates-logs
  rm -f $logroot/*/*.log(N.mh+168) 2>/dev/null; rmdir $logroot/*(N/) 2>/dev/null
  rows=$(mktemp); rc_all=0; failed=""; reused_n=0; report=""; tmpd=$(mktemp -d); n_cmd=0
  for c in ${(f)cmds}; do
    key=""; (( keep )) && { key=$(key_of "$c" "$(deps_of "$c")") || key=""; }
    if (( reuse && ! fresh )) && [ -n "$key" ] && [ -f $cache/$key ]; then
      IFS=$'\t' read -r when at from fhead secs < $cache/$key
      if [[ $when == <-> ]] && (( $(date +%s) - when >= 0 && $(date +%s) - when <= 7 * 86400 )); then
        printf '0\t0\treused from %s @%s, %s\t\t\t\t\t%s\n' "$from" "$fhead" "$at" "$c" >> $rows
        (( reused_n += 1 ))
        d=$(perf_describe "$c"); perf_event gate-reused "${d#*$'\t'}" "${secs}s project=$project item=$item kind=${d%%$'\t'*}"
        continue
      fi
    fi
    d=$(perf_describe "$c"); short=${${d#*$'\t'}//[^A-Za-z0-9._-]/-}; short=${short[1,40]:-job}
    log=$(new_log $short); names=""; (( n_cmd += 1 ))
    t0=$(date +%s); l0=$(load1)
    if [ $heavy = 1 ]; then (cd $repo && MASTER_ITEM=$item $skill/heavy.sh zsh -c "$c") >${log:-/dev/null} 2>&1; else (cd $repo && zsh -c "$c") >${log:-/dev/null} 2>&1; fi
    rc=$?
    secs=$(( $(date +%s) - t0 )); l1=$(load1)
    if [ -n "$log" ] && [ $(wc -c < $log) -gt 5242880 ]; then
      { (umask 077; tail -c 5242880 $log > $log.tail) && mv -f $log.tail $log; } 2>/dev/null || rm -f $log.tail
    fi
    if [ $rc -ne 0 ] && [ -n "$log" ]; then
      names=$tmpd/$n_cmd
      report+=$'\n'"  red: $c"$'\n'"$(failures $log $names)"$'\n'"  log, last 60 lines: tail -n 60 $log"
    elif [ $rc -ne 0 ]; then report+=$'\n'"  red: $c (no log could be written)"
    fi
    printf '%s\t%s\t\t%s\t%s\t%s\t%s\t%s\n' $rc $secs "$l0" "$l1" "${log#$logroot/}" "$names" "$c" >> $rows
    # a command that moved HEAD or changed the tree: nothing from here on is reused or kept
    { dirty || [ "$(git -C $repo rev-parse HEAD)" != $head ]; } && keep=0
    if [ $rc -ne 0 ]; then
      rc_all=1; [ -z "$failed" ] && failed="$c exit $rc"
      [ -n "$key" ] && rm -f $cache/$key
    elif (( keep )) && [ -n "$key" ]; then
      { printf '%s\t%s\t%s\t%s\t%s\n' $(date +%s) "$(date '+%F %H:%M')" $item ${head:0:8} $secs > $cache/.$key.$$ &&
        mv -f $cache/.$key.$$ $cache/$key; } 2>/dev/null
    fi
  done
  mkdir -p $out
  GATES_REPO=$repo python3 -I - "$out/$item.gates.json" "$item" "$head" "$tree" "$base" "$map" "$rows" <<'EOF' || exit 2
import json, os, sys, time
path, item, head, tree, base, gmap, rows = sys.argv[1:8]
cmds = []
for line in open(rows).read().splitlines():
    rc, secs, reused, l0, l1, log, names, command = line.split("\t", 7)
    extra = {"reused": reused} if reused else {}
    for key, v in (("load_start", l0), ("load_end", l1)):
        if v:
            extra[key] = float(v.replace(",", "."))
    if log:
        extra["log"] = log
    if names and os.path.exists(names):
        try:  # the names are a help: a bad file must never cost the receipt
            extra["failed"] = open(names, encoding="utf-8", errors="replace").read().split("\n")[:-1]
        except OSError:
            pass
    cmds.append({"command": command, "exit": int(rc), "seconds": int(secs), **extra})
# the receipt is committed to the repo: no path with the user's folders when the map is inside it
repo = os.environ.get("GATES_REPO", ".")
if gmap.startswith(repo + os.sep):
    gmap = os.path.relpath(gmap, repo)
base_sha = __import__("subprocess").run(["git", "-C", os.environ.get("GATES_REPO", "."), "merge-base", head, base], capture_output=True, text=True).stdout.strip() or base
json.dump({"item": item, "head": head, "tree": tree, "base": base_sha, "map": gmap,
           "at": time.strftime("%Y-%m-%d %H:%M"), "commands": cmds}, open(path, "w"), indent=2)
EOF
  rm -rf $rows ${tmpd:?}
  n=$(echo -n "$cmds" | grep -c .)
  note=""; (( reused_n )) && note=", $reused_n reused"
  [ $rc_all = 0 ] && { echo "gates ok $item @${head:0:8} ($n commands$note) → $out/$item.gates.json"; exit 0; }
  echo "gates FAIL $item: $failed → $out/$item.gates.json"
  [ -n "$report" ] && print -r -- "${report#$'\n'}"
  exit 1
fi

# verify
[ ${#pos} -eq 3 ] || { echo $usage; exit 2; }
receipt=${pos[1]}; repo=${pos[2]:A}; hash=${pos[3]}
[ -f $receipt ] || { echo "FAIL no gates receipt $receipt"; exit 1; }
tree=$(git -C $repo rev-parse "$hash^{tree}" 2>/dev/null) || { echo "FAIL unknown commit $hash"; exit 1; }
base_of $repo
[ -z "${pos[4]}" ] || true
rbase=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("base",""))' $receipt 2>/dev/null)
changed=$(git -C $repo -c core.quotePath=false diff --no-renames --name-only $base...$hash 2>/dev/null)
# on main after landing, main...hash is empty: then judge by the receipt's own base
[ -z "$changed" ] && [ -n "$rbase" ] && git -C $repo rev-parse -q --verify "$rbase^{commit}" >/dev/null && changed=$(git -C $repo -c core.quotePath=false diff --no-renames --name-only $rbase...$hash 2>/dev/null)
[ -z "$changed" ] && { echo "FAIL no change against $base to verify: pass --base <main before the merge>"; exit 1; }
nf=$(mktemp); needed "$changed" > $nf; trap 'rm -f $nf' EXIT
python3 -I - $receipt "$tree" "$hash" $nf <<'EOF'
import json, sys
receipt, tree, hash_, nf = sys.argv[1:5]
r = json.load(open(receipt))
need = open(nf).read().splitlines()
bad = []
if r.get("tree") != tree:
    bad.append(f"FAIL receipt is for another tree (head {r.get('head', '?')[:8]}), not {hash_[:8]}: run the gates again on this commit")
ran = {c["command"]: c["exit"] for c in r.get("commands", [])}
for c in ran:
    if ran[c] != 0:
        bad.append(f"FAIL gate failed: {c} exit {ran[c]}")
for c in need:
    if c and c not in ran:
        bad.append(f"FAIL gate not run: {c}")
if bad:
    print("\n".join(bad)); sys.exit(1)
for c in r.get("commands", []):
    if c.get("reused"):
        print(f"reused: {c['command']} — {c['reused']}")
print(f"gates verified {r.get('item')} @{hash_[:8]}")
EOF
