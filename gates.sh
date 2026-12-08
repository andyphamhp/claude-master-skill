#!/bin/zsh
# Created by Andy
# Runs the gates a change needs, on the exact committed tree, and writes a receipt; verifies a receipt before landing or accepting.
# 01-06/12 schuco: about 11 broken mains came from suites that were not run, or not run on the code that landed ("that session did
# not run the iOS suite", a done file that "claimed exit 0", 1456 green from a stale DerivedData). The list of required suites was
# prose in the profile; master only read the done file.
#
# usage: gates.sh run <repo> <item> --map <file> [--base B] [--out DIR] [--no-heavy]
#        gates.sh verify <receipt> <repo> <hash> --map <file> [--base B]
# The gate map (path in the profile, "Gate map: <file>"): one rule per line, "<glob><TAB><command>"; "#" starts a comment. A glob
# matches a changed path (zsh pattern, "*" crosses "/"); "*" alone = every change. Commands run from the repo root.
#   engine-ts/*	cd engine-ts && npx vitest run
#   ios/*	xcodebuild test -scheme App -destination 'platform=iOS Simulator,name=gates'
# run: refuses a tree with uncommitted changes; runs every command whose glob matches a file changed in <base>...HEAD (each through
#   heavy.sh unless --no-heavy); writes <out>/<item>.gates.json (head, tree, base, each command with its exit code and seconds).
#   Prints "gates ok <item> @<head> (<n> commands)" or "gates FAIL <item>: <command> exit <rc>" (exit 1).
# verify: the receipt is for the same tree as <hash>, every command passed, and it covers every rule the map gives for
#   <base>...<hash> now. Prints "gates verified <item> @<hash>" or one "FAIL …" line per problem (exit 1).
skill=${0:A:h}
usage="usage: gates.sh run <repo> <item> --map <file> [--base B] [--out DIR] [--no-heavy] | gates.sh verify <receipt> <repo> <hash> --map <file> [--base B]"
cmd=$1; shift 2>/dev/null
case $cmd in run|verify) ;; *) echo $usage; exit 2 ;; esac
pos=(); map=""; base=""; out=""; heavy=1
while [ $# -gt 0 ]; do
  case $1 in
    --map) map=${2:A}; shift 2 ;;
    --base) base=$2; shift 2 ;;
    --out) out=${2:A}; shift 2 ;;
    --no-heavy) heavy=0; shift ;;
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
  local changed=$1 glob command f seen=()
  while IFS=$'\t' read -r glob command; do
    [[ -z $glob || $glob == \#* || -z $command ]] && continue
    (( ${seen[(Ie)$command]} )) && continue
    for f in ${(f)changed}; do
      if [[ $glob == '*' || $f == ${~$(pat $glob)} ]]; then seen+=("$command"); break; fi
    done
  done < $map
  printf '%s\n' "${seen[@]}"
}

if [ $cmd = run ]; then
  [ ${#pos} -eq 2 ] || { echo $usage; exit 2; }
  repo=${pos[1]:A}; item=${pos[2]}; out=${out:-$repo}
  [ -n "$(git -C $repo status --porcelain 2>/dev/null)" ] && { echo "gates FAIL $item: uncommitted changes in $repo (gates run on a committed tree only)"; exit 1; }
  head=$(git -C $repo rev-parse HEAD) || exit 2
  tree=$(git -C $repo rev-parse 'HEAD^{tree}')
  base_of $repo
  changed=$(git -C $repo diff --name-only $base...HEAD 2>/dev/null)
  # nothing changed against the base = the wrong base, or a run on main after landing (the gates would run nothing)
  [ -z "$changed" ] && { echo "gates FAIL $item: no change against $base (run on the item's branch before it lands, or pass --base <main before the merge>)"; exit 1; }
  cmds=$(needed "$changed")
  rows=$(mktemp); rc_all=0; failed=""
  for c in ${(f)cmds}; do
    t0=$(date +%s)
    if [ $heavy = 1 ]; then (cd $repo && $skill/heavy.sh zsh -c "$c") >/dev/null 2>&1; else (cd $repo && zsh -c "$c") >/dev/null 2>&1; fi
    rc=$?
    printf '%s\t%s\t%s\n' $rc $(( $(date +%s) - t0 )) "$c" >> $rows
    [ $rc -ne 0 ] && { rc_all=1; [ -z "$failed" ] && failed="$c exit $rc"; }
  done
  mkdir -p $out
  GATES_REPO=$repo python3 -I - "$out/$item.gates.json" "$item" "$head" "$tree" "$base" "$map" "$rows" <<'EOF' || exit 2
import json, os, sys, time
path, item, head, tree, base, gmap, rows = sys.argv[1:8]
cmds = []
for line in open(rows).read().splitlines():
    rc, secs, command = line.split("\t", 2)
    cmds.append({"command": command, "exit": int(rc), "seconds": int(secs)})
base_sha = __import__("subprocess").run(["git", "-C", os.environ.get("GATES_REPO", "."), "merge-base", head, base], capture_output=True, text=True).stdout.strip() or base
json.dump({"item": item, "head": head, "tree": tree, "base": base_sha, "map": gmap,
           "at": time.strftime("%Y-%m-%d %H:%M"), "commands": cmds}, open(path, "w"), indent=2)
EOF
  rm -f $rows
  n=$(echo -n "$cmds" | grep -c .)
  [ $rc_all = 0 ] && { echo "gates ok $item @${head:0:8} ($n commands) → $out/$item.gates.json"; exit 0; }
  echo "gates FAIL $item: $failed → $out/$item.gates.json"; exit 1
fi

# verify
[ ${#pos} -eq 3 ] || { echo $usage; exit 2; }
receipt=${pos[1]}; repo=${pos[2]:A}; hash=${pos[3]}
[ -f $receipt ] || { echo "FAIL no gates receipt $receipt"; exit 1; }
tree=$(git -C $repo rev-parse "$hash^{tree}" 2>/dev/null) || { echo "FAIL unknown commit $hash"; exit 1; }
base_of $repo
[ -z "${pos[4]}" ] || true
rbase=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("base",""))' $receipt 2>/dev/null)
changed=$(git -C $repo diff --name-only $base...$hash 2>/dev/null)
# on main after landing, main...hash is empty: then judge by the receipt's own base
[ -z "$changed" ] && [ -n "$rbase" ] && git -C $repo rev-parse -q --verify "$rbase^{commit}" >/dev/null && changed=$(git -C $repo diff --name-only $rbase...$hash 2>/dev/null)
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
print(f"gates verified {r.get('item')} @{hash_[:8]}")
EOF
