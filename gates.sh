#!/bin/zsh
# Created by Andy
# Runs the gates a change needs, on the exact committed tree, and writes a receipt; verifies a receipt before landing or accepting.
# 01-06/12 schuco: about 11 broken mains came from suites that were not run, or not run on the code that landed ("that session did
# not run the iOS suite", a done file that "claimed exit 0", 1456 green from a stale DerivedData). The list of required suites was
# prose in the profile; master only read the done file.
#
# usage: gates.sh run <repo> <item> --map <file> [--base B] [--out DIR] [--no-heavy] [--no-cloud] [--no-second-machine] [--fresh]
#        gates.sh verify <receipt> <repo> <hash> --map <file> [--base B]
# The gate map (path in the profile, "Gate map: <file>"): one rule per line, "<glob><TAB><command>"; "#" starts a comment. A glob
# matches a changed path (zsh pattern, "*" crosses "/"); "*" alone = every change. Commands run from the repo root.
# Optional third column "<TAB><deps>": the files / folders (from the repo root, space-separated, no globs) the command reads.
#   "!path" takes a file or folder out of a dep that holds it ("fixtures !fixtures/requirements"): a new folder beside it stays in.
# A map with at least one third column turns reuse on; a map with none behaves as before (every command runs).
# Cloud (30/12): a map line "# cloud: <runner>" lets run hand commands to <runner> (contract above cloud_start) while the others
#   run here; --no-cloud keeps everything here. No verdict for this tree = the command runs here, said in one line. The receipt
#   marks such a command with "cloud": "<run>". A green verdict is kept for reuse (below) as a record of its own, marked
#   "reused from cloud run <run>": the cloud is not this machine, so it is taken only while the map still has a runner, the
#   runner (its file and the folder of the same name) is unchanged, and without --no-cloud. A red one, here or there, drops both.
# Second machine (31/12): a map line "# second-machine: <runner>" does the same with a runner that takes the answer of another Mac
#   (same contract). It is never the cloud: its own switch (--no-second-machine), its own receipt field ("second_machine"), its own
#   kept record and its own events, and a "# cloud:" line does not take its passes, nor it the cloud's. A map may have one of the
#   two lines, once; more is an error (exit 2).
#   A command that was red, here or there, leaves a mark for its content (<key>.red, also with --fresh and for a row that is never
#   reused): until it passes on this Mac no green verdict of the second machine counts for it, so a second run cannot turn it green.
#   A red answer that came and that no run judged yet counts too (open_reds: asked before anything is reused, and once more when the
#   runner ended, before its green verdicts and its kept passes count). No mark can be written, or the runner cannot say which
#   answers are red = nothing of the second machine counts in this run.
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
#   log to read. Each named test is then run once more alone (vitest, unittest, pytest, node --test; the first 5) and the
#   line says "red again alone" or "green alone (load or order)", in the output, the log and the receipt ("alone"). The gate
#   stays red either way. The receipt gets, per command, "log" (relative to <state>/gates-logs), "load_start" / "load_end" (1 minute load; the wait for a heavy slot is
#   between them) and "failed" (names only: no other output goes into a receipt). A log that cannot be written changes nothing. "map" is
#   relative to the repo when it lies inside it.
# verify: the receipt is for the same tree as <hash> (or what changed since is read by no gate, or only by gates that passed on the new content: see since()), every command passed, and it covers every rule the map gives for
#   <base>...<hash> now. Prints a "reused: …" line per reused pass, then "gates verified <item> @<hash>" or one "FAIL …" line per problem (exit 1).
# run is called directly, without heavy.sh in front (it stops with exit 2 when it runs under one).
skill=${0:A:h}
usage="usage: gates.sh run <repo> <item> --map <file> [--base B] [--out DIR] [--no-heavy] [--no-cloud] [--no-second-machine] [--fresh] | gates.sh verify <receipt> <repo> <hash> --map <file> [--base B]"
args=("$@")
cmd=$1; shift 2>/dev/null
case $cmd in run|verify) ;; *) echo $usage; exit 2 ;; esac
pos=(); map=""; base=""; out=""; heavy=1; fresh=0; cloud=1; second=1
while [ $# -gt 0 ]; do
  case $1 in
    --map) map=${2:A}; shift 2 ;;
    --base) base=$2; shift 2 ;;
    --out) out=${2:A}; shift 2 ;;
    --no-heavy) heavy=0; shift ;;
    --fresh) fresh=1; shift ;;
    --no-cloud) cloud=0; shift ;;
    --no-second-machine) second=0; shift ;;
    -*) echo $usage; exit 2 ;;
    *) pos+=($1); shift ;;
  esac
done
# run takes a heavy slot per command: under a heavy.sh that is alive, the slot it holds is one the commands may wait for
# (30/12: two sessions did this, both slots were held, nothing ran for 79 min)
hp=${MASTER_HEAVY_HELD%% *}; hs=${MASTER_HEAVY_HELD#* }
if [ $cmd = run ] && (( heavy )) && [ -n "$hp" ] && [ "$(cat $hs/pid 2>/dev/null)" = "$hp" ] && kill -0 $hp 2>/dev/null; then
  echo "gates: not under heavy.sh, it takes its own slot per command: run without heavy.sh → $skill/gates.sh ${(j: :)${(q-)args[@]}}"; exit 2
fi
[ -f "$map" ] || { echo "no gate map ${map:-(--map missing)}"; exit 2; }
# where the map's runner is: mark = its line in the map and the end of its kept records, place / there = its name in the output,
# away = may commands go there. One runner a map: with two, which verdict stands would depend on the order of the lines.
[ $(grep -cE '^# (cloud|second-machine):' $map) -le 1 ] || ! grep -q '^# second-machine:' $map || { echo "gate map $map names more than one runner (# cloud: / # second-machine:): keep one line"; exit 2; }
if grep -q '^# second-machine:' $map; then mark=second-machine; place="second machine"; there="on the second machine"; away=$second
else mark=cloud; place=cloud; there="in the cloud"; away=$cloud; fi
# one known runner for the second machine: the line can never be pointed at the cloud's (30/12: the cloud is off, by Andy)
if [ $mark = second-machine ] && ! grep -qE '^# second-machine:[[:space:]]*tools/site-suites\.sh[[:space:]]*$' $map; then
  echo "gate map $map: the runner of # second-machine: is tools/site-suites.sh and no other"; exit 2
fi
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
  while IFS=$'\t' read -r glob command deps || [[ -n $glob ]]; do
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
red = re.compile(r"^(FAIL\b|FAILED\b|[✘✖✗] |not ok )|^Test Case .* failed|^ERROR: \w+ \([\w.]+\)")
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
# Each named failing test once more, alone (27/12: a red suite cost a run by hand to tell a real failure from a busy machine).
# <command> <names file> <log> <heavy 0|1>, run from the repo root. Prints one line per test and writes them to <names file>.alone
# for the receipt. The gate stays red whatever it says. A verdict needs proof in the output that the test itself ran.
alone() {
  python3 -I - "$1" "$2" "$3" "$4" "$skill/heavy.sh" <<'PY'
import json, os, re, shlex, subprocess, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
command, names_file, log, heavy, heavy_sh = sys.argv[1:6]
ansi = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
m = re.match(r"^\s*cd\s+(\S+)\s*&&\s*(.*)$", command)
folder, rest = (m.group(1), m.group(2)) if m else (".", command)

def vitest_here():
    if re.search(r"\bvitest\b", rest):
        return True
    if not re.match(r"(\w+=\S*\s+)*npm (run )?test\b", rest):
        return False
    try:
        with open(os.path.join(folder, "package.json"), encoding="utf-8") as f:
            return "vitest" in json.load(f)["scripts"]["test"]
    except (OSError, ValueError, KeyError, TypeError):
        return False

def words(s):
    try:
        return shlex.split(s)
    except ValueError:
        return []

def plan(name):
    """(shell command, proof of green, proof of red) for one failing test, or None"""
    cd = f"cd {shlex.quote(folder)} && " if folder != "." else ""
    # the rerun keeps the command's own options and environment; a chain or a pipe cannot take more words
    plain = not re.search(r"[;&|<>]", rest)
    v = re.match(r"^FAIL\s+(?:\|[^|]*\|\s+)?(\S+\.[cm]?[jt]sx?)(?:\s+>\s+(.*)|\s+\[.*\])?$", name)
    if v and plain and vitest_here():
        # vitest 5 joins suite and test with " > ", older ones with a space
        title = "( > | )".join(re.escape(t) for t in v.group(2).split(" > ")) if v.group(2) else ""
        pick = f" -t {shlex.quote('^' + title + '$')}" if title else ""
        sep = " --" if re.match(r"(\w+=\S*\s+)*npm ", rest) and not re.search(r"\s--(\s|$)", rest) else ""
        return (f"{cd}{rest}{sep} {shlex.quote(v.group(1))}{pick}",
                r"^\s*Tests\s+[1-9]\d* passed", r"^\s*(Tests\s+.*\d+ failed|FAIL\s)")
    u = re.match(r"^(?:FAIL|ERROR): (\w+) \(([\w.]+)\)", name)
    if u:
        dotted = u.group(2) if u.group(2).endswith("." + u.group(1)) else u.group(2) + "." + u.group(1)
        module = dotted.split(".")[0]
        parts = words(rest)
        env = []
        while parts and re.match(r"[A-Za-z_]\w*=", parts[0]):
            env.append(parts.pop(0))
        runner = next((i for i, p in enumerate(parts) if p.endswith("run_tests.py")), None)
        top = []
        if runner is not None and runner > 0:
            py, folders = parts[0], [p for p in parts[runner + 1:] if not p.startswith("-")]
        elif "unittest" in parts and "-s" in parts[:-1]:
            py, folders = parts[0], [parts[parts.index("-s") + 1]]
            if "-t" in parts[:-1]:
                top = ["-t", parts[parts.index("-t") + 1]]
        else:
            return None
        home = next((d for d in folders if os.path.isfile(os.path.join(folder, d, module + ".py"))), None)
        if home is None:
            return None
        if "--fresh" in parts:
            env.append("CAD_TEST_FRESH=1")
        prefix = "".join(f"{k}={shlex.quote(x)} " for k, x in (e.split("=", 1) for e in env))
        args = " ".join(shlex.quote(a) for a in top)
        # -k matches part of a name: only a run of exactly one test says anything about this one
        return (f"{cd}{prefix}{shlex.quote(py)} -m unittest discover -v -s {shlex.quote(home)} {args} -p {module}.py -k {shlex.quote(dotted)}",
                r"^Ran 1 test [^\n]*\n\s*OK\b(?! \(skipped)", r"^Ran 1 test [^\n]*\n\s*FAILED \(")
    p = re.match(r"^FAILED (\S+::\S+)", name)
    if p:
        if not plain or not re.search(r"\bpytest\b", rest):
            return None
        # keep every option; take out the test paths the command names, or they all run again
        kept, before, takes_path = rest, "", ("-c", "--rootdir", "--confcutdir", "--ignore", "--deselect", "-p")
        for w in words(rest.split("pytest", 1)[1]):
            if not w.startswith("-") and before not in takes_path and (w.endswith(".py") or "::" in w or os.path.isdir(os.path.join(folder, w))):
                kept = re.sub(rf"\s+{re.escape(w)}(?=\s|$)", "", kept, count=1)
            before = w
        return (f"{cd}{kept} {shlex.quote(p.group(1))}", r"\b[1-9]\d* passed\b", r"\b[1-9]\d* (failed|error)")
    n = re.match(r"^✖ (.*?)(?: \([\d.]+ ?ms\))?$", name)
    if n and plain and len(re.findall(r"(?<!\S)--test(?!\S)", rest)) == 1:
        title = n.group(1)
        picked = re.sub(r"(^|\s)--test(?=\s|$)", lambda x: x.group(0) + " " + shlex.quote("--test-name-pattern=^" + re.escape(title) + "$"), rest, count=1)
        t = re.escape(title)
        return (cd + picked, rf"^\s*✔ {t}( \(|$)", rf"^\s*✖ {t}( \(|$)")
    return None

with open(names_file, encoding="utf-8") as f:
    names = [n for n in f.read().split("\n") if n]
# "FAILED: <file>" is run_tests.py's own summary of the tests already named
tests = [n for n in names if n != "✖ failing tests:" and not re.match(r"FAILED \(", n)  # headings and totals, not tests
         and not (n.startswith("FAILED: ") and any(x.startswith(("FAIL: ", "ERROR: ")) for x in names))]
out, seen = [], set()
for name in tests:
    todo = plan(name)
    if todo is None:
        verdict = "not run alone (no rule for this runner)"
    elif todo[0] in seen:
        continue
    elif len(seen) >= 5:
        verdict = "not run alone (only the first 5 are)"
    else:
        cmd, green, red = todo
        seen.add(cmd)
        argv = ([heavy_sh] if heavy == "1" else []) + ["zsh", "-c", cmd]
        # no __pycache__ in the gated repo: a Python that writes it beside the source (Homebrew) made every later run refuse the tree
        r = subprocess.run(argv, capture_output=True, stdin=subprocess.DEVNULL, env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
        text = ansi.sub("", (r.stdout + r.stderr).decode("utf-8", "replace"))
        if r.returncode == 0 and re.search(green, text, re.M):
            verdict = "green alone (load or order)"
        elif r.returncode != 0 and re.search(red, text, re.M):
            verdict = "red again alone"
        else:
            verdict = f"not run alone (the rerun did not show the test, exit {r.returncode})"
        try:
            with open(log, "a", encoding="utf-8") as f:
                f.write(f"\n=== alone: {name} → {verdict}\n$ {cmd}\n{text[-100000:]}")
        except OSError:
            pass
    out.append({"test": name, "alone": verdict})
    print(f"    {verdict}: {name}")
with open(names_file + ".alone", "w", encoding="utf-8") as f:
    json.dump(out, f)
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
    local -a inc not under
    local x held
    for p in ${=deps}; do
      if [[ $p == '!'* ]]; then p=${p#?}; not+=("${p%/}"); else inc+=("${p%/}"); fi
    done
    for x in "${not[@]}"; do
      [[ -z $x || $x == *[\*\?\[]* ]] && return 1
      held=0; for p in "${inc[@]}"; do [[ $x == "$p"/* ]] && held=1; done
      (( held )) || return 1   # an exclusion that no dep holds is a mistake: run
    done
    for p in "${inc[@]}"; do
      [[ -z $p || $p == *[\*\?\[]* ]] && return 1
      under=(${(M)not:#$p/*})
      if (( $#under )); then   # the files of $p, without those at or below an excluded path
        entry=$(git -C $repo ls-tree -r --full-tree $head -- $p 2>/dev/null | NOT="${(F)under}" awk -F'\t' '
          BEGIN { k = split(ENVIRON["NOT"], x, "\n") }
          { n = $2; sub(/^"/, "", n); sub(/"$/, "", n)
            for (i = 1; i <= k; i++) if (n == x[i] || index(n, x[i] "/") == 1) next
            print }')
      else entry=$(git -C $repo ls-tree --full-tree $head -- $p 2>/dev/null); fi
      [ -n "$entry" ] || return 1
      src+="$entry"$'\n'
    done
    src+=$(git -C $repo ls-tree --full-tree $head | awk -F'\t' '$1 ~ / blob / && $2 !~ /\.md$/') || return 1
    src+=$'\n'$(git -C $repo ls-tree -r --full-tree $head | sed 's/"$//' | awk -F'\t' '{ n = $2; sub(/.*\//, "", n) }
      n ~ /^(package-lock\.json|npm-shrinkwrap\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lockb?|Podfile\.lock|Package\.resolved|Cargo\.lock|Gemfile\.lock|go\.sum|poetry\.lock|uv\.lock|composer\.lock|requirements.*\.txt)$/') || return 1
  fi
  print -r -- "v1"$'\n'"$gd"$'\n'"$command"$'\n'"$nv"$'\n'"$src" | shasum -a 256 | cut -c1-64
}

# the runner's path from the map's "# cloud:" or "# second-machine:" line
cloud_runner() {
  [ $mark = second-machine ] && { echo tools/site-suites.sh; return; }   # the one value that passed the check above
  sed -n "s/^# $mark:[[:space:]]*//p" $map | head -n 1
}
# the paths <command>'s row names that $head does not have: key_of gives no key then, so its pass is never kept (31/12: the real
# ledger row named a folder that had left the repo; every landing paid for it and nothing said so)
gone_deps() {
  local p; local -aU gone
  for p in ${=$(deps_of "$1")}; do
    [[ $p == '!'* || $p == - || $p == *[\*\?\[]* ]] && continue
    [ -n "$(git -C $repo ls-tree --full-tree $head -- ${p%/} 2>/dev/null)" ] || gone+=("$p")
  done
  print -r -- "${(j:, :)gone}"
}
# the runner as committed: its file and the folder of the same name (where it says what it keeps local); fails without one. The second
# machine's runner takes its time rule from the cloud runner's folder: that one counts too
runner_hash() {
  local r entry also=
  r=$(cloud_runner)
  [[ -n $r && $r != /* && $r != *..* ]] || return 1
  entry=$(git -C $repo ls-tree --full-tree $head -- $r 2>/dev/null)
  [ -n "$entry" ] || return 1
  [ $mark = second-machine ] && also=$'\n'$(git -C $repo ls-tree --full-tree $head -- tools/cloud-tests 2>/dev/null)
  print -r -- "$entry"$'\n'"$(git -C $repo ls-tree --full-tree $head -- ${r:r} 2>/dev/null)$also" | shasum -a 256 | cut -c1-64
}
young() { [[ $when == <-> ]] && (( $(date +%s) - when >= 0 && $(date +%s) - when <= 7 * 86400 )); }
# is <command>'s pass in the cache? Sets key, and when / at / from / fhead / secs of that pass; crun = its cloud run, "" = made
# here. A pass made in the cloud or on the second machine is its own record ($key.$mark): taken only when that place is on and the
# runner is unchanged.
reusable() {
  # key also when nothing may be kept: a red result must still find the earlier pass to drop it
  crun=""; key=$(key_of "$1" "$(deps_of "$1")") || key=""
  redf=$cache/${key:-$(print -r -- "$tree"$'\n'"$1" | shasum -a 256 | cut -c1-64)}.red
  (( keep && reuse && ! fresh )) && [ -n "$key" ] || return 1
  if [ -f $cache/$key ]; then
    IFS=$'\t' read -r when at from fhead secs < $cache/$key
    young && return 0
  fi
  (( away )) && [ -f $cache/$key.$mark ] && ! was_red || return 1
  local made
  IFS=$'\t' read -r when at from fhead secs crun made < $cache/$key.$mark
  young && [ -n "$crun" ] && [ "$made" = "$(runner_hash)" ]
}
# only a pass on this Mac counts for the command that reusable looked at last: it was red and has not passed here since
was_red() { [ $mark = second-machine ] && [ -f $redf ]; }
# <command> failed, here or elsewhere: all of its earlier passes go
forget_pass() { { print -n > $redf; } 2>/dev/null; [ -n "$key" ] && rm -f $cache/$key $cache/$key.cloud $cache/$key.second-machine; }
# the second machine's red answers that no run judged yet, before anything is reused: a pass of it that was kept for the same content
# goes. One for this commit is judged by the runner in this run; one for another commit with the same content is not, so it leaves the mark.
# "open_reds late", when the runner has ended: each of them leaves the mark.
open_reds() {
  [ $mark = second-machine ] && (( away )) || return 0
  local runner=$(cloud_runner) said="" why="" line late=${1:-}
  if [ ! -x $repo/$runner ]; then why="runner $runner is not an executable file in the repo"
  elif ! { : > $cache/.can-write.$$ && rm -f $cache/.can-write.$$; } 2>/dev/null; then why="no mark can be written in $cache"
  elif ! said=$(cd $repo && timeout -k 5 ${MASTER_CLOUD_COVERS_WAIT:-60} ./$runner --reds 2>/dev/null); then why="$runner --reds gave no list"; fi
  for line in ${(f)said}; do
    [[ $line =~ $'^([0-9a-f]{40}|[0-9a-f]{64})\t[^\t\r]+$' ]] || why="$runner --reds gave a line that is no <commit><TAB><command>"
    [ -z "$why" ] && (( ${${(f)cmds}[(Ie)${line#*$'\t'}]} )) && ! git -C $repo rev-parse -q --verify "${line%%$'\t'*}^{tree}" >/dev/null 2>&1 &&
      why="a red answer for ${line%%$'\t'*}, a commit not in this repo, cannot be compared"
  done
  if [ -n "$why" ]; then away=0; echo "$place: $why: all commands run here"; return 0; fi
  for line in ${(f)said}; do
    (( ${${(f)cmds}[(Ie)${line#*$'\t'}]} )) && open_red "${line%%$'\t'*}" "${line#*$'\t'}"
  done
  return 0
}
# an open red counts whatever the options and the older passes are: only a pass made here that this run takes answers it
open_red() {   # <commit> <command>; head and tree are that commit's for reusable, which sets key and redf
  local now=$head head=$1 tree
  tree=$(git -C $repo rev-parse "$head^{tree}")
  reusable "$2" && [ -z "$crun$late" ] && { rm -f $cache/$key.second-machine; return 0; }
  [ -n "$key" ] && rm -f $cache/$key.second-machine
  [ $head = $now ] && [ -z "$late" ] || print -n > $redf
}
# keep_pass <file name> <field>…: one record, written whole or not at all
keep_pass() {
  local file=$1; shift
  { print -r -- "${(pj:\t:)@}" > $cache/.$file.$$ && mv -f $cache/.$file.$$ $cache/$file; } 2>/dev/null
}
# a command or another session moved HEAD or changed the tree: nothing from here on is reused or kept
check_tree() { { dirty || [ "$(git -C $repo rev-parse HEAD)" != $head ]; } && keep=0; }
# one line per folder that has no node_modules although a command about to run needs it ("command<TAB>deps" rows in $1):
# the folder a command cd's into (any dependency), or a folder of its third column (runtime dependencies: its source is imported)
uninstalled() {
  GATES_REPO=$repo python3 -I - $1 <<'PY'
import json, os, re, shlex, sys
repo = os.environ["GATES_REPO"]

def pkg(folder):
    try:
        with open(os.path.join(repo, folder, "package.json"), encoding="utf-8") as f:
            p = json.load(f)
        return p if isinstance(p, dict) else {}
    except (OSError, ValueError):
        return {}

def here(folder, name):
    return os.path.exists(os.path.join(repo, folder, name))

def installed(folder):
    if here(folder, "node_modules"):
        return True
    while folder not in ("", "."):  # an npm workspace installs at its root
        folder = os.path.dirname(folder) or "."
        if pkg(folder).get("workspaces") and here(folder, "node_modules"):
            return True
    return False

missing = {}
for line in open(sys.argv[1], encoding="utf-8").read().splitlines():
    command, _, deps = line.partition("\t")
    if re.search(r"\b(npm (ci|install|i)|pnpm install|yarn install)\b", command):
        continue
    cds = [x.strip("'\"") for x in re.findall(r"(?:^|&&|\|\||;|\()\s*cd\s+([^\s;&|()]+)", command)]
    if not cds and re.match(r"\s*(\w+=\S*\s+)*(npm|npx)\s", command):
        cds = ["."]
    both = ("dependencies", "devDependencies")
    for folder, keys in [(d, both) for d in cds] + [(d, both[:1]) for d in deps.split()]:
        folder = os.path.normpath(folder)
        if folder.startswith(("/", "..", "~")) or "$" in folder:
            continue
        if any(pkg(folder).get(k) for k in keys) and not installed(folder):
            missing.setdefault(folder, command)
for folder, command in missing.items():
    install = "npm ci" if here(folder, "package-lock.json") or here(folder, "npm-shrinkwrap.json") else "npm install"
    where = os.path.normpath(os.path.join(repo, folder))
    print(f"  {folder}: no node_modules (needed by: {command}) → cd {shlex.quote(where)} && {install}")
PY
}

# one command here (through heavy.sh), its row in $rows, its pass kept for reuse. Call reusable "$1" first: it sets key.
run_one() {
  local c=$1
  d=$(perf_describe "$c"); short=${${d#*$'\t'}//[^A-Za-z0-9._-]/-}; short=${short[1,40]:-job}
  log=$(new_log $short); names=""; (( n_cmd += 1 ))
  t0=$(date +%s); l0=$(load1)
  if [ $heavy = 1 ]; then (cd $repo && MASTER_ITEM=$item $skill/heavy.sh zsh -c "$c") >${log:-/dev/null} 2>&1; else (cd $repo && zsh -c "$c") >${log:-/dev/null} 2>&1; fi
  rc=$?
  [ $rc -eq 0 ] || forget_pass   # at once: whoever stops this process while the red tests run again must not lose the red
  secs=$(( $(date +%s) - t0 )); l1=$(load1)
  if [ -n "$log" ] && [ $(wc -c < $log) -gt 5242880 ]; then
    { (umask 077; tail -c 5242880 $log > $log.tail) && mv -f $log.tail $log; } 2>/dev/null || rm -f $log.tail
  fi
  if [ $rc -ne 0 ] && [ -n "$log" ]; then
    names=$tmpd/$n_cmd
    report+=$'\n'"  red: $c"$'\n'"$(failures $log $names)"
    again=""; [ -s $names ] && again=$(cd $repo && MASTER_ITEM=$item alone "$c" $names $log $heavy)
    [ -n "$again" ] && report+=$'\n'"  the failing tests again, alone:"$'\n'"$again"
    report+=$'\n'"  log, last 60 lines: tail -n 60 $log"
  elif [ $rc -ne 0 ]; then report+=$'\n'"  red: $c (no log could be written)"
  fi
  printf '%s\t%s\t\t\t%s\t%s\t%s\t%s\t%s\n' $rc $secs "$l0" "$l1" "${log#$logroot/}" "$names" "$c" >> $rows
  check_tree
  if [ $rc -ne 0 ]; then
    rc_all=1; [ -z "$failed" ] && failed="$c exit $rc"
  elif (( keep )); then
    rm -f $redf
    [ -n "$key" ] && keep_pass $key $(date +%s) "$(date '+%F %H:%M')" $item ${head:0:8} $secs
  fi
}
# A map line "# cloud: <runner>" or "# second-machine: <runner>" (a path in the repo) lets commands run elsewhere. The runner:
#   <runner> --open                                           prints how many sessions of its ENDED runs are still open there.
#                                                             A runner closes (deletes) what it opened, also after a failed
#                                                             run (30/12: 105 stayed in Andy's sidebar). Not "0" = no new ones
#   <runner> --reds                                           second machine only: <commit><TAB><command> of each red answer
#                                                             that no run judged yet
#   <runner> --judged <commit> <command>                      second machine only: the mark for this red command is written, its
#                                                             red answers are closed
#   <runner> --covers <file of commands>                      prints those of them it would run (nothing = not worth it)
#   <runner> <head> --commands <file> --out <result.json>     writes {"run", "tree", "commands": [{"command", "exit",
#                                                             "seconds", "failed": [names]}]}: only full verdicts
#                                                             Optional, for perf-report.sh --cloud: "wall" (s, asked to
#                                                             verdict), "week" ("23%->24%"), "sessions": [{"id", "model",
#                                                             "in", "out", "cache_write", "cache_read"}]
# Its exit code is not trusted: a command counts only with a verdict for this tree. Anything else runs here.
# The runner gets MASTER_CLOUD_PARENT (this pid: it must end itself when this process is gone) and MASTER_CLOUD_TURN (a
#   file: it starts nothing heavy on this Mac before the file exists, so one run holds one heavy slot at a time).
# Time limits, then the commands run here: MASTER_CLOUD_COVERS_WAIT (s, 60) for --open and --covers; MASTER_CLOUD_WAIT (s, 1800) for
#   the answer, counted from when the local commands are done.
cloud_start() {
  covered=(); cpid=""; cloud_note=""
  (( away )) || return 0
  local runner c left todo=()
  runner=$(cloud_runner)
  [ -n "$runner" ] || return 0
  if [[ $runner == /* || $runner == *..* || ! -x $repo/$runner ]]; then
    cloud_note="$place runner $runner is not an executable file in the repo: all commands run here"; echo $cloud_note; return 0
  fi
  for c in ${(f)cmds}; do reusable "$c" || was_red || todo+=("$c"); done
  (( ${#todo} )) || return 0
  print -rl -- "${todo[@]}" > $tmpd/needed
  for c in ${(f)"$(cd $repo && timeout -k 5 ${MASTER_CLOUD_COVERS_WAIT:-60} ./$runner --covers $tmpd/needed 2>$tmpd/cloud.out)"}; do
    (( ${todo[(Ie)$c]} )) && covered+=("$c")
  done
  (( ${#covered} )) || return 0
  left=$(cd $repo && timeout -k 5 ${MASTER_CLOUD_COVERS_WAIT:-60} ./$runner --open 2>/dev/null) || left=""
  if [ "$left" != 0 ]; then
    covered=(); [[ $left == <-> ]] && left="$left session(s) of ended runs still open" || left="it does not say what it left open"
    cloud_note="$place runner $runner --open: $left: all commands run here"; echo $cloud_note; return 0
  fi
  print -rl -- "${covered[@]}" > $tmpd/covered
  # no trap here: zsh would hold it until the command in front ends. The runner watches this pid and ends itself.
  (cd $repo && MASTER_ITEM=$item MASTER_CLOUD_PARENT=$$ MASTER_CLOUD_TURN=$tmpd/turn exec ./$runner $head --commands $tmpd/covered --out $tmpd/cloud.json) >$tmpd/cloud.out 2>&1 &
  cpid=$!
}
# the runner's turn for heavy work, then its end, at most MASTER_CLOUD_WAIT seconds: after that it is stopped
cloud_wait() {
  local end=$(( $(date +%s) + ${MASTER_CLOUD_WAIT:-1800} )) n=0
  : > $tmpd/turn
  while kill -0 $cpid 2>/dev/null; do
    if (( $(date +%s) >= end )); then
      echo "$place runner gave no answer in ${MASTER_CLOUD_WAIT:-1800}s: stopped" | tee -a $tmpd/cloud.out
      kill $cpid 2>/dev/null
      while kill -0 $cpid 2>/dev/null && (( n++ < 175 )); do sleep 0.2; done
      kill -9 $cpid 2>/dev/null
      rm -f $tmpd/cloud.json
      break
    fi
    sleep 0.5
  done
  wait $cpid 2>/dev/null; cpid=""
}
# what each cloud session of the run cost, from its own usage record; a number the runner could not read is "unknown"
cloud_log() {
  local line
  [ -f $tmpd/cloud.json ] || return 0
  for line in ${(f)"$(python3 -I - $tmpd/cloud.json 2>/dev/null <<'PY'
import json, re, sys
def word(x):
    return re.sub(r"[^A-Za-z0-9._%>-]", "", str(x))[:80] or "unknown"
r = json.load(open(sys.argv[1], encoding="utf-8"))
for s in r.get("sessions", []):
    print(word(r.get("run")) + "\t" + " ".join(f"{k}={word(s.get(k, 'unknown'))}" for k in ("id", "model", "in", "out", "cache_write", "cache_read"))
          + f" week={word(r.get('week', 'unknown'))}")
PY
  )"}; do
    perf_event $mark-session "${line%%$'\t'*}" "${line#*$'\t'} project=$project item=$item commit=${head:0:8}"
  done
}
# the row of one command from the runner's result; fails when the result holds no verdict for it on this tree
cloud_row() {
  local c=$1 got run
  reusable "$c"
  names=$tmpd/$(( n_cmd + 1 ))
  got=$(python3 -I - $tmpd/cloud.json $tree "$c" $names 2>/dev/null <<'PY'
import json, sys
path, tree, command, names = sys.argv[1:5]
result = json.load(open(path, encoding="utf-8"))
if result["tree"] != tree:
    sys.exit(1)
rows = [r for r in result["commands"] if r["command"] == command]
if len(rows) != 1 or type(rows[0]["exit"]) is not int:
    sys.exit(1)
failed = [" ".join(str(n).split())[:300] for n in rows[0].get("failed", [])][:50]
if failed:
    open(names, "w", encoding="utf-8").write("".join(n + "\n" for n in failed))
run = "".join(ch for ch in str(result.get("run", "")) if ch.isalnum() or ch in "-_.") or "?"
print(rows[0]["exit"], int(rows[0].get("seconds", 0)), run, int(result.get("wall", 0)))
PY
  ) || return 1
  read -r rc secs run wall <<< "$got"
  if [ $rc -eq 0 ] && was_red; then echo "red here or there meanwhile, only a pass here counts" >> $tmpd/cloud.out; return 1; fi
  if [ $rc -eq 0 ] && (( ! away )); then echo "red answers unknown, only a pass here counts" >> $tmpd/cloud.out; return 1; fi
  (( n_cmd += 1 )); [ -f $names ] || names=""
  printf '%s\t%s\t\t%s\t\t\t\t%s\t%s\n' $rc $secs $run "$names" "$c" >> $rows
  d=$(perf_describe "$c"); perf_event gate-$mark "${d#*$'\t'}" "${secs}s exit $rc project=$project item=$item kind=${d%%$'\t'*} run=$run wall=$wall commit=${head:0:8}"
  if [ $rc -ne 0 ]; then
    rc_all=1; [ -z "$failed" ] && failed="$c exit $rc"
    report+=$'\n'"  red ($place run $run): $c"
    [ -n "$names" ] && report+=$'\n'"$(head -n 20 $names | sed 's/^/    /')"
    reusable "$c"; forget_pass
    [ $mark = second-machine ] && [ -f $redf ] &&   # the mark first; not closed = it is judged again, never lost
      (cd $repo && timeout -k 5 ${MASTER_CLOUD_COVERS_WAIT:-60} ./$(cloud_runner) --judged $head "$c") >/dev/null 2>&1
  else [ $mark = second-machine ] && taken+=("$c"); fi
  if [ $rc -eq 0 ] && [ -z "$names" ] && [ "$run" != "?" ]; then
    # reusable reads an older record into the same names: keep this verdict's seconds first
    local took=$secs made
    check_tree
    reusable "$c"
    (( keep )) && [ -n "$key" ] && made=$(runner_hash) &&
      keep_pass $key.$mark $(date +%s) "$(date '+%F %H:%M')" $item ${head:0:8} $took $run $made
  fi
  return 0
}

# the row of a command whose pass is reused; reusable "$1" just said yes
reused_row() {
  if [ -n "$crun" ]; then source_of="$place run $crun, $from @$fhead"; else source_of="$from @$fhead"; fi
  printf '0\t0\treused from %s, %s\t\t\t\t\t\t%s\n' "$source_of" "$at" "$1" >> $rows
  (( reused_n += 1 ))
  d=$(perf_describe "$1"); perf_event gate-reused "${d#*$'\t'}" "${secs}s project=$project item=$item kind=${d%%$'\t'*}"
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
  rows=$(mktemp); rc_all=0; failed=""; reused_n=0; report=""; tmpd=$(mktemp -d); n_cmd=0; lost=(); taken=()
  open_reds
  # preflight: a suite that cannot run for want of node_modules stops the whole run now, not after the suites before it
  for c in ${(f)cmds}; do reusable "$c" || printf '%s\t%s\n' "$c" "$(deps_of "$c")" >> $tmpd/todo; done
  if [ -f $tmpd/todo ]; then
    lacking=$(uninstalled $tmpd/todo)
    if [ -n "$lacking" ]; then
      rm -rf $rows ${tmpd:?}
      echo "gates FAIL $item: node_modules missing; no command was run"; print -r -- "$lacking"; exit 1
    fi
  fi
  # board-commit.sh asks who is at work: a mark for as long as this process lives
  running=${MASTER_STATE_DIR:-$skill/state}/gates-running
  mkdir -p $running && print -r -- "$(git -C $repo rev-parse --path-format=absolute --git-common-dir)"$'\t'"$item"$'\t'"${head:0:8}" > $running/$$
  trap 'rm -f $running/$$' EXIT
  cloud_start
  later=(); kept=()
  for c in ${(f)cmds}; do
    # first: a command handed to the runner is waited for, also when its pass can be reused by now
    if (( ${covered[(Ie)$c]} )); then later+=("$c"); continue; fi
    if reusable "$c"; then
      # a pass of the second machine counts at the end: a red answer may come while the rest runs
      if [ -n "$crun" ] && [ $mark = second-machine ]; then kept+=("$c"); else reused_row "$c"; fi
      continue
    fi
    run_one "$c"
  done
  # the runner was at work while the commands above ran here; what it has no verdict for runs here too
  (( ${#later} )) && cloud_wait
  (( ${#later} + ${#kept} )) && open_reds late
  for c in "${kept[@]}"; do
    if reusable "$c"; then [ -z "$crun" ] || taken+=("$c"); reused_row "$c"; else run_one "$c"; fi
  done
  if (( ${#later} )); then
    cloud_log
    lost=()
    for c in "${later[@]}"; do cloud_row "$c" || lost+=("$c"); done
    if (( ${#lost} )); then
      why=$(grep -v '^[[:space:]]*$' $tmpd/cloud.out 2>/dev/null | tail -n 1)
      cloud_note="$place gave no answer for ${#lost} command(s) (${why[1,160]:-no output}): run here"
      echo $cloud_note
      perf_event $mark-fallback "$item" "n=${#lost} project=$project commit=${head:0:8} why=${why[1,160]:-no output}"
      for c in "${lost[@]}"; do reusable "$c"; run_one "$c"; done
    fi
  fi
  # right before the receipt, until nothing is left to run: a green of the second machine counts only while no red is known for it
  while (( ${#taken} )); do
    open_reds late; lost_now=()
    for c in "${taken[@]}"; do reusable "$c"; (( away )) && ! was_red || lost_now+=("$c"); done
    (( ${#lost_now} )) || break
    echo "$place: a red answer came, or none can be asked for, after ${#lost_now} green one(s) were taken: run here"
    for c in "${lost_now[@]}"; do
      taken[(Ie)$c]=()
      if (( ${later[(Ie)$c]} )); then lost+=("$c"); else (( reused_n -= 1 )); fi
      MASTER_ROW=$c awk -F'\t' '{ r = $0; for (i = 0; i < 8; i++) sub(/^[^\t]*\t/, "", r) } r != ENVIRON["MASTER_ROW"]' $rows > $tmpd/rows && cat $tmpd/rows > $rows
      reusable "$c"; run_one "$c"
    done
  done
  for c in ${(f)cmds}; do
    why=$(gone_deps "$c"); [ -n "$why" ] && echo "runs every time: $c — its map row names $why, which this commit does not have: correct the row"
  done
  mkdir -p $out
  GATES_REPO=$repo python3 -I - "$out/$item.gates.json" "$item" "$head" "$tree" "$base" "$map" "$rows" "$mark" <<'EOF' || exit 2
import json, os, sys, time
path, item, head, tree, base, gmap, rows, mark = sys.argv[1:9]
cmds = []
for line in open(rows).read().splitlines():
    rc, secs, reused, run, l0, l1, log, names, command = line.split("\t", 8)
    extra = {"reused": reused} if reused else {}
    if run:
        extra[mark.replace("-", "_")] = run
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
    if names and os.path.exists(names + ".alone"):
        try:
            extra["alone"] = json.load(open(names + ".alone", encoding="utf-8"))
        except (OSError, ValueError):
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
  (( ${#later} - ${#lost} > 0 )) && note+=", $(( ${#later} - ${#lost} )) $there"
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
# What changed since the gated head, 29/12 and 31/12 (reports after the gates; master's board commits on main under a landing item): the
# receipt for another tree still counts when every changed path is one of these:
#   - read by gates (gate_reads in lib.sh), and each of those gates has a pass on the NEW content in the pass cache (same key and
#     age as `run` reuses): what its own run on this commit would answer;
#   - read by no gate, added or changed (not deleted, not a link), and a document by its name (paper below). Narrow on purpose: tests do
#     read files a deps column may miss (evidence drawings, documents that must exist).
# Every command this change needs must name its deps (none = the whole tree, "-" = more than the files).
# Sets why = the first reason that it does not count, else since_files; passed = the passes it leans on.
paper() {
  [[ $1 == *.md || $1 == docs/*.gates.json || $1 == docs/evidence/R2-INDEX.tsv || $1 == docs/review-runner/cost-log.jsonl ]] ||
    [[ $1 == docs/briefs/*.(patch|txt|log) || ${1:l} == docs/*.(png|jpg|jpeg|webp) ]]
}
# has <command> passed on the content of $hash? Asked once per command.
typeset -A asked; passed=()
passed_new() {
  if [ -z "${asked[$1]}" ]; then
    if reusable "$1"; then asked[$1]=yes; passed+=("$1 — $from @$fhead, $at"); else asked[$1]=no; fi
  fi
  [ "${asked[$1]}" = yes ]
}
since() {
  local line st f i j c
  for c in ${(f)"$(<$nf)"}; do
    i=${gm_cmds[(Ie)$c]}; [[ -z ${gm_deps[$i]} || ${gm_deps[$i]} == - ]] && { why="$c does not name what it reads"; return; }
  done
  # <mode before> <mode after> <hash> <hash> <status>, then the path
  git -C $repo cat-file -e "$1^{tree}" 2>/dev/null || { why="the gated tree is not in this repo"; return; }
  for line in ${(f)"$(git -C $repo -c core.quotePath=false diff-tree -r --no-renames $1 $tree)"}; do
    f=${line#*$'\t'}; st=(${=line%%$'\t'*}); since_files+=("$f"); c=""
    if [[ $st[5] == A || $st[5] == M ]] && [[ $st[2] == 100* ]]; then
      for i in {1..$#gm_cmds}; do
        gate_reads $i "$f" || continue
        c=${gm_cmds[$i]}
        (( gm_loose )) && { why="$f starts $c, but the third column of its map row does not hold it: a kept pass says nothing about it"; return; }
        passed_new "$c" || { why=$(gone_deps "$c"); why="$f is read by: $c (${${why:+its map row names $why, not in this commit: its pass is never kept}:-no pass on the new content yet})"; return; }
      done
      [ -n "$c" ] || paper "$f" || { why="$f is in no row of the gate map and is not a document"; return; }
    elif [[ $st[5] == D && $f == docs/(*.done.md|*.review*.md|*.walk.md|*.gates.json) ]] && [ -z "$(gate_readers "$f")" ]; then :
    else why="$f was deleted, or is not a plain file"; return; fi
  done
}
source $skill/lib.sh; gate_map $map
rtree=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("tree",""))' $receipt 2>/dev/null)
why="" since_files=() reports=""
if [ "$rtree" != "$tree" ]; then
  head=$(git -C $repo rev-parse "$hash^{commit}"); cache=${MASTER_STATE_DIR:-$skill/state}/gates-cache; keep=1; reuse=1; fresh=0; away=0
  if [[ $rtree =~ '^[0-9a-f]{40,64}$' ]]; then since $rtree; else why="the receipt names no tree"; fi
  if [ -z "$why" ]; then
    reports="${(j:, :)since_files[1,12]}"; (( $#since_files > 12 )) && reports+=" (+$(( $#since_files - 12 )) more)"
    [ -n "$reports" ] || why="no difference found"
    # a gate the receipt lacks: main may have brought its first reason to run
    ran=$(python3 -I -c 'import json,sys; print("\n".join(c["command"] for c in json.load(open(sys.argv[1]))["commands"]))' $receipt 2>/dev/null)
    for c in ${(f)"$(<$nf)"}; do (( ${${(f)ran}[(Ie)$c]} )) || passed_new "$c"; done
  fi
fi
python3 -I - $receipt "$tree" "$hash" $nf "$reports" "$why" "${(F)passed}" <<'EOF'
import json, sys
receipt, tree, hash_, nf, reports, why, passed = sys.argv[1:8]
passed = dict(p.split(" — ", 1) for p in passed.splitlines())
r = json.load(open(receipt))
need = open(nf).read().splitlines()
bad = []
if r.get("tree") != tree and not reports:
    bad.append(f"FAIL receipt is for another tree (head {r.get('head', '?')[:8]}), not {hash_[:8]}: run the gates again on this commit, what did not change is reused ({why})")
ran = {c["command"]: c["exit"] for c in r.get("commands", [])}
for c in ran:
    if ran[c] != 0:
        bad.append(f"FAIL gate failed: {c} exit {ran[c]}")
for c in need:
    if c and c not in ran and c not in passed:
        bad.append(f"FAIL gate not run: {c}")
if bad:
    print("\n".join(bad)); sys.exit(1)
if reports:
    head = r.get("head", "?")[:8]
    print(f"every gate that reads what changed since the gated head {head} passed on it: {reports}" if passed
          else f"no gate reads what changed since the gated head {head}: {reports}")
    for c, where in passed.items():
        print(f"passed on the new content: {c} — {where}")
for c in r.get("commands", []):
    if c.get("reused"):
        print(f"reused: {c['command']} — {c['reused']}")
    if c.get("cloud"):
        print(f"cloud: {c['command']} — run {c['cloud']}")
    if c.get("second_machine"):
        print(f"second machine: {c['command']} — run {c['second_machine']}")
print(f"gates verified {r.get('item')} @{hash_[:8]}")
EOF
