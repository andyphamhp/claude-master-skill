#!/bin/zsh
# Created by Andy
# Tests for the master skill scripts. Safe to run any time: it never opens a window and never touches a live session
# (state goes to a temp dir via MASTER_STATE_DIR; osascript, open and screen are stubs unless a test names its own stub).
# Idea from master-agent's tests (MIT © 2026 Quang Tran Minh): every script command quoted in SKILL.md must exist and run.
# Prints "ok <n>" or one "FAIL …" line per failure; exit 1 on any failure.
skill=${0:A:h:h}; tmp=$(mktemp -d)
# Every process a test starts dies with the run (10/12: four real `claude -n probe-scr-…` sessions started by this file sat idle
# for 32 h in Terminal.app windows). Three guards:
#  1. nothing can open a real UI: open / osascript / screen default to a stub that fails and MASTER_UI is cleared, so a test
#     that forgets its own stub (or a caller's MASTER_UI=iterm) still opens nothing;
#  2. every child carries MASTER_TEST_RUN in its environment, and every fake process name ends in -$$;
#  3. cleanup_run (on exit, and before the summary) kills what is left of both, by pid; a survivor fails the run.
unset MASTER_UI MASTER_NAME
# Run through heavy.sh (as the machine rule says), the caller hands down its machine.env limits and worker counts
# (MASTER_HEAVY_WORKERS, MASTER_MACHINE_MAX, VITEST_MAX_WORKERS…): they beat each test's own settings, and 3 tests failed on a
# Mac whose machine.env sets them (16/12, master-names "6 failing on baseline"). Every test starts from none of them.
unset -m 'MASTER_*'; unset -m 'VITEST_*'; unset OMP_NUM_THREADS OPENBLAS_NUM_THREADS MKL_NUM_THREADS VECLIB_MAXIMUM_THREADS NUMEXPR_MAX_THREADS
printf '#!/bin/zsh\nexit 1\n' > $tmp/no-ui; chmod +x $tmp/no-ui
export MASTER_OPEN=$tmp/no-ui MASTER_OSASCRIPT=$tmp/no-ui MASTER_SCREEN=$tmp/no-ui
export MASTER_TEST_RUN=$$-$RANDOM
# open-session.sh refuses a folder Claude Code does not trust: here every temp folder is trusted (the trust tests name their own file)
print -r -- '{"projects":{"/":{"hasTrustDialogAccepted":true}}}' > $tmp/trust.json; export MASTER_CLAUDE_JSON=$tmp/trust.json
own_cmd=$(ps -o command= -p $$)
test_pids() {  # live processes of this run: the environment marker (ps -e appends the environment) or a probe name ending in -$$
  ps -axeww -o pid=,command= 2>/dev/null | while read -r p c; do
    [ "$p" = $$ ] && continue
    [[ $c == "$own_cmd"* ]] && continue                      # a subshell of this script (the one running this loop, too)
    [[ ${c%% *} == (|*/)(ps|awk|grep|sed) ]] && continue
    [[ $c == *"MASTER_TEST_RUN=$MASTER_TEST_RUN"* || $c =~ "probe-[A-Za-z0-9]*-$$( |\$)" ]] && echo $p
  done
}
screens_left() {  # screen sessions this run made: a probe name ending in -$$, or a launcher under $tmp in the daemon's command line
  command screen -ls 2>/dev/null | awk '$1 ~ /^[0-9]+\./ {print $1}' | while read -r s; do   # (macOS shows no environment for screen)
    [[ ${s#*.} == *-$$ || "$(ps -ww -o command= -p ${s%%.*} 2>/dev/null)" == *"$tmp/"* ]] && echo $s
  done
}
cleanup_run() {
  local pids=(${(f)"$(test_pids)"}) s
  [ ${#pids} -gt 0 ] && { kill ${pids[@]} 2>/dev/null; sleep 1; kill -9 ${pids[@]} 2>/dev/null; }
  # a real screen session a test may have started under a probe name
  for s in ${(f)"$(command screen -ls 2>/dev/null | awk -v p="-$$" '{i=index($1,"."); n=substr($1,i+1)} i && n ~ ("^probe-.*" p "$") {print $1}')"}; do
    command screen -S $s -X quit >/dev/null 2>&1
  done
}
trap 'cleanup_run; rm -rf $tmp' EXIT
export MASTER_CLAUDE_BIN=/usr/bin/false
export MASTER_STATE_DIR=$tmp MASTER_NO_ORPHANS=1
# tidy.sh: every folder it reads is an empty fake one, and the real disk (often under 30 GB) raises no TIDY in the other watch tests
mkdir -p $tmp/tidy/{scratch,projects,sessions,memory}
export MASTER_TIDY_SCRATCH=$tmp/tidy/scratch MASTER_TIDY_PROJECTS=$tmp/tidy/projects MASTER_TIDY_SESSIONS=$tmp/tidy/sessions MASTER_TIDY_MEMORY=$tmp/tidy/memory MASTER_TIDY_TMP=$tmp/tidy/tmp MASTER_TIDY_CACHE=$tmp/tidy/cache MASTER_TIDY_FREE_GB=0 MASTER_TIDY_ITEM_MIN_S=0
print -r -- "{\"pid\":$$,\"sessionId\":\"probe\",\"cwd\":\"/\",\"name\":\"someone\"}" > $tmp/tidy/sessions/someone.json
# memory: the tests see a Mac with plenty of it, whatever the real one is doing, and `sweep` may stop only processes of these tests
printf 'free=90\npressure=1\nswap=0\nsegments=0\ndisk=100000\n' > $tmp/mem.fake; export MASTER_MEM_FAKE=$tmp/mem.fake MASTER_MEM_ITEMS="^probe-mem-$$\$"
export MASTER_NO_TERMINAL_SWEEP=1   # never close real Terminal windows from a test
export MASTER_WATCH_CLAUDE_RE='run\.sh'   # watch.sh: the test run stands in for the claude that owns a watch
export MASTER_CLAUDE_MATCH=zsh   # on-compact.sh wants a claude pid; here the test shell stands in for it
export MASTER_CLAUDE_CMD='claude -n probe --autocompact 200k'   # profile.sh --load: the claude it checks (the real one may lack it)
pass=0; fail=0
check() { if () { eval "$1"; } "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1"; fi; }

# a body that leaves by itself (for … || return 1) is counted: until 31/12 it left check too, neither ok nor FAIL
for s in run.sh tidy.sh heavy-lend.zsh; do
  helper=$(grep -m1 -E '^ *check\(\) \{' $skill/tests/$s)
  out=$(eval "$helper"; pass=0; fail=0; check a 'return 1' >/dev/null; check b 'return 0'; check c 'false' >/dev/null; print -r -- "$pass $fail")
  check "the check helper of $s counts a body that returns" '[ "$out" = "1 2" ]'
done

for s in $skill/*.sh $skill/tests/*.sh; do check "syntax ${s:t}" "zsh -n $s"; done

out=$($skill/open-session.sh 2>&1); rc=$?
check "open-session no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
out=$($skill/close-session.sh 2>&1); rc=$?
check "close-session no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
out=$($skill/close-session.sh probe-no-such-session-$$ 2>&1); rc=$?
check "close-session unknown name → exit 1" '[ $rc = 1 ] && [[ $out == "no running session named"* ]]'

out=$($skill/close-session.sh --sweep); check "sweep with no registry → swept 0, orphans 0" '[ "$out" = "swept 0, orphans 0" ]'
echo "999999 /dev/ttys999 probe-dead" > $tmp/windows.log
out=$($skill/close-session.sh --sweep)
check "sweep drops a dead entry" '[ "$out" = "swept 0, orphans 0" ] && [ ! -s $tmp/windows.log ]'
# Terminal.app sweep: a fake osascript says it closed 2 process-less windows → swept counts them; a non-number is ignored.
printf '#!/bin/zsh\necho 2\n' > $tmp/fakeosa2; chmod +x $tmp/fakeosa2
printf '#!/bin/zsh\necho oops\n' > $tmp/fakeosaX; chmod +x $tmp/fakeosaX
: > $tmp/windows.log
printf '#!/bin/zsh\nexit 0\n' > $tmp/pg-yes; printf '#!/bin/zsh\nexit 1\n' > $tmp/pg-no; chmod +x $tmp/pg-yes $tmp/pg-no
out=$(MASTER_NO_TERMINAL_SWEEP= MASTER_PGREP=$tmp/pg-no MASTER_OSASCRIPT=$tmp/fakeosa2 $skill/close-session.sh --sweep)
check "sweep skips Terminal.app when it is not running" '[ "$out" = "swept 0, orphans 0" ]'
out=$(MASTER_NO_TERMINAL_SWEEP= MASTER_PGREP=$tmp/pg-yes MASTER_OSASCRIPT=$tmp/fakeosa2 $skill/close-session.sh --sweep)
check "sweep counts closed Terminal windows" '[ "$out" = "swept 2, orphans 0" ]'
out=$(MASTER_NO_TERMINAL_SWEEP= MASTER_PGREP=$tmp/pg-yes MASTER_OSASCRIPT=$tmp/fakeosaX $skill/close-session.sh --sweep)
check "sweep ignores a non-number from Terminal" '[ "$out" = "swept 0, orphans 0" ]'
grep -q 'processes of tab 1 of w)) is 0' $skill/close-session.sh; check "Terminal sweep closes only process-less windows" '[ $? = 0 ]'

# A live claude -n session (read only): the sweep must keep its entry, and open-session must refuse its name.
live=$(ps -axo tty=,command= | grep -E "claude -n [A-Za-z0-9_-]+ --model" | grep -vE "grep|pgrep" | head -1)  # a real launch, not a pgrep pattern
if [ -n "$live" ]; then
  ltty=/dev/${${(z)live}[1]}; lname=$(echo "$live" | sed -E 's/.*claude -n ([^ ]+).*/\1/')
  echo "999998 $ltty $lname" > $tmp/windows.log
  out=$($skill/close-session.sh --sweep)
  check "sweep keeps a live entry" '[ "$out" = "swept 0, orphans 0" ] && grep -q " $lname\$" $tmp/windows.log'
else
  echo "skip: 1 live-session check (no claude -n session running on this machine)"
fi

# A running name is refused. A fake holder, not a real session: the real one can be a parent of this run, which pgrep leaves out.
zsh -c "exec -a 'claude -n probe-running-$$' sleep 30" & runner=$!; sleep 1
out=$($skill/open-session.sh probe-running-$$ sonnet /dev/null 2>&1); rc=$?
check "open-session refuses a running name" '[ $rc = 1 ] && [[ $out == "FAILED probe-running-$$: a session with that name is already running" ]]'
check "refused open writes no launcher" '[ ! -e $tmp/launch-probe-running-$$.sh ]'
kill $runner 2>/dev/null

# Repo lock, with a fake live holder (a sleep whose argv reads "claude -n probe-holder-$$"), so it runs even with no real session.
zsh -c "exec -a 'claude -n probe-holder-$$' sleep 30" & holder=$!; sleep 1
lrepo=$(mktemp -d); echo "probe-holder-$$ ${lrepo:A}" > $tmp/repos.log; echo "probe-dead-$$ /x" >> $tmp/repos.log; : > $tmp/windows.log
out=$($skill/open-session.sh probe-repo-$$ sonnet /dev/null $lrepo 2>&1); rc=$?
check "open-session queues a repo held by a live session" '[ $rc = 3 ] && [[ $out == "QUEUED probe-repo-$$ (repo held by probe-holder-$$)" ]]'
check "repo-held open writes no launcher" '[ ! -e $tmp/launch-probe-repo-$$.sh ]'
$skill/close-session.sh --sweep >/dev/null
check "sweep keeps live repo lock, drops dead one" 'grep -q "^probe-holder-$$ " $tmp/repos.log && ! grep -q "probe-dead-$$" $tmp/repos.log'
kill $holder 2>/dev/null; rm -rf $lrepo

# Per-project limits + machine check (Andy 03/12). Fake readings via MASTER_PERF; no window is ever opened because every case queues.
prA=$(mktemp -d); prB=$(mktemp -d)
zsh -c "exec -a 'claude -n probe-a1-$$' sleep 30" & pa1=$!
zsh -c "exec -a 'claude -n probe-a2-$$' sleep 30" & pa2=$!; sleep 1
ttyof() { ps -o tty= -p $1 | tr -d ' '; }
: > $tmp/repos.log; : > $tmp/windows.log
for n in a1 a2; do echo "probe-$n-$$ ${prA:A}" >> $tmp/repos.log; done
# the fake sleeps have no tty, so register this test shell's tty only if it shows a claude -n process; instead fake ps via a 1-session cap:
out=$(MASTER_SHARED_REPO=1 MASTER_PERF="90 50 4000" MASTER_MAX_SESSIONS=0 $skill/open-session.sh probe-max-$$ sonnet /dev/null $prA 2>&1); rc=$?
check "project at max → QUEUED (n/max running in project)" '[ $rc = 3 ] && [[ $out == "QUEUED probe-max-$$ (0/0 running in ${prA:t})" ]]'
out=$(MASTER_SHARED_REPO=1 MASTER_PERF="90 5 4000" $skill/open-session.sh probe-crit-$$ sonnet /dev/null $prB 2>&1); rc=$?
check "critical memory blocks even the first session" '[ $rc = 3 ] && [[ $out == "QUEUED probe-crit-$$ (machine busy: memory free 5%)" ]]'
out=$(MASTER_SHARED_REPO=1 MASTER_PERF="90 50 100" $skill/open-session.sh probe-crit2-$$ sonnet /dev/null $prB 2>&1); rc=$?
check "critical swap blocks first session" '[ $rc = 3 ] && [[ $out == *"swap free 100MB"* ]]'
out=$(MASTER_SHARED_REPO=1 MASTER_PERF="90 50 100" $skill/open-session.sh probe-crit3-$$ sonnet /dev/null $prB master --force 2>&1); rc=$?
check "--force does not skip the critical check" '[ $rc = 3 ] && [[ $out == *"machine busy"* ]]'
check "machine-blocked open writes no launcher" '[ ! -e $tmp/launch-probe-crit-$$.sh ]'
kill $pa1 $pa2 2>/dev/null

# The real per-project count: two fake sessions on real ttys (script gives each a pty) registered in project A.
# A is at its max of 2 → QUEUED 2/2; project B, with none of its own, passes the project check (stopped later by a critical machine).
: > $tmp/repos.log; : > $tmp/windows.log
for n in c1 c2; do
  (script -q /dev/null zsh -c "exec -a 'claude -n probe-$n-$$' sleep 30" </dev/null >/dev/null 2>&1 &)
done
sleep 1
for n in c1 c2; do
  t=$(ps -axo tty=,command= | awk -v n="claude -n probe-$n-$$" 'index($0, n) && $1 != "??" {print $1; exit}')
  echo "screen /dev/$t probe-$n-$$" >> $tmp/windows.log; echo "probe-$n-$$ ${prA:A}" >> $tmp/repos.log
done
out=$(MASTER_SHARED_REPO=1 MASTER_PERF="90 50 4000" MASTER_MAX_SESSIONS=2 $skill/open-session.sh probe-cnt-$$ sonnet /dev/null $prA 2>&1); rc=$?
check "counts a project's live sessions → QUEUED 2/2" '[ $rc = 3 ] && [[ $out == "QUEUED probe-cnt-$$ (2/2 running in ${prA:t})" ]]'
out=$(MASTER_SHARED_REPO=1 MASTER_PERF="90 5 4000" MASTER_MAX_SESSIONS=2 $skill/open-session.sh probe-cntb-$$ sonnet /dev/null $prB 2>&1); rc=$?
check "another project's sessions take no slot" '[ $rc = 3 ] && [[ $out == *"machine busy"* ]]'
pkill -f "claude -n probe-c[12]-$$" 2>/dev/null
rm -rf $prA $prB; : > $tmp/repos.log; : > $tmp/windows.log

text=$(<$skill/SKILL.md)
check "front matter name: master" '[ "$(sed -n 1,2p $skill/SKILL.md)" = "---"$'"'"'\n'"'"'"name: master" ] && sed -n 3p $skill/SKILL.md | grep -q "^description: " && [ "$(sed -n 4p $skill/SKILL.md)" = "---" ]'
desc=$(sed -n '3p' $skill/SKILL.md | sed 's/^description: //')
check "description has no second ': ' (YAML)" '[[ $desc != *": "* ]]'
# the skill is SKILL.md (core) + ref/ (rare detail) + role/ (lead / site protocol): every path quoted in any of them exists
docs=($skill/SKILL.md $skill/ref/*.md(N) $skill/role/*.md(N))
for p in ${(u)${(f)"$(grep -ohE '~/\.claude/skills/master/[A-Za-z0-9_./-]+' $docs)"}}; do
  f=$skill/${p#'~/.claude/skills/master/'}; f=${f%.}   # in the tree under test: a new script is not in the live folder yet
  check "skill doc path exists: $p" '[ -e $f ]'
done
alltext=$(cat $docs)
for c in "open-session.sh <item>" "repo held by" "machine busy" "running in <project>" "close-session.sh <name>" "close-session.sh --sweep" "tests/run.sh" "heavy.sh" "screen -r"; do
  check "skill docs mention $c" '[[ $alltext == *"$c"* ]]'
done
# every ref/ or role/ file SKILL.md names exists, and every such file is named in SKILL.md (none orphaned, none missing)
for r in ${(u)${(f)"$(grep -oE '(ref|role)/[a-z-]+\.md' $skill/SKILL.md)"}}; do check "SKILL.md names an existing $r" '[ -f $skill/$r ]'; done
for f in $skill/ref/*.md(N) $skill/role/*.md(N); do r=${f#$skill/}; check "SKILL.md names $r" '[[ $text == *"$r"* ]]'; done
# the pointers scripts print land on a real section
for e in PROMPT SWEPT CHANNEL-ERROR METRICS TIMEOUT ALREADY rebaseline timer; do check "ref/watch.md has §$e" 'grep -q "^## §$e" $skill/ref/watch.md'; done
for e in open limits heavy locks close done-check; do check "ref/sessions.md has §$e" 'grep -q "^## §$e" $skill/ref/sessions.md'; done
# the part the harness re-attaches after a compaction (first ~5,000 tokens) holds the core rules and stays small
head_txt=$(awk '/compaction-mark/{exit} {print}' $skill/SKILL.md)
check "SKILL.md above the compaction mark is under 12,000 characters (${#head_txt}; re-attach keeps ~5,000 tokens)" '[ ${#head_txt} -lt 12000 ]'
for c in "board-commit.sh" "chưa kiểm chứng" "never call the Skill tool" "Andy's stop words: three levels" "since.sh" "An approval quotes Andy" "Every message stands alone" "profile.sh --load"; do
  check "SKILL.md core (above the mark) keeps: $c" '[[ $head_txt == *"$c"* ]]'
done

# iTerm not answering AppleScript (04/12): a hung osascript must time out, then Terminal.app is tried; with both stubbed to do
# nothing, open-session fails fast with a clear line and writes the .command launcher. Never opens a window.
stub=$tmp/stub; mkdir -p $stub; printf '#!/bin/zsh\nsleep 30\n' > $stub/osa-hang; printf '#!/bin/zsh\nexit 0\n' > $stub/open-noop; chmod +x $stub/*
t0=$SECONDS
out=$(MASTER_UI=iterm MASTER_SHARED_REPO=1 MASTER_OSA_TIMEOUT=1 MASTER_OSASCRIPT=$stub/osa-hang MASTER_OPEN=$stub/open-noop MASTER_START_WAIT=1 \
  $skill/open-session.sh probe-hang-$$ sonnet /dev/null $tmp probe-master 2>&1); rc=$?
check "iTerm hang → FAILED fast, says not answering" '[ $rc = 1 ] && [[ $out == *"not answering"* ]] && [ $((SECONDS-t0)) -lt 10 ]'
check "launcher clears inherited CLAUDE_* (child-session marker)" 'grep -q "^unset -m .CLAUDE\\*." $tmp/launch-probe-hang-$$.command'
check "iTerm hang → Terminal launcher written" '[ -x $tmp/launch-probe-hang-$$.command ]'
# 16/12 log review: a relative brief path broke the first Read in 22 sessions (the launcher cds into the repo); the prompt said
# "2 heavy jobs" on a 1-slot machine; the default node may be broken (dyld icu4c) and 26+ sessions exported an nvm PATH by hand.
mkdir -p $tmp/proj/briefs; : > $tmp/proj/briefs/rel-x.md
out=$(cd $tmp/proj && MASTER_HEAVY_SLOTS=1 MASTER_UI=iterm MASTER_SHARED_REPO=1 MASTER_OSA_TIMEOUT=1 MASTER_OSASCRIPT=$stub/osa-hang \
  MASTER_OPEN=$stub/open-noop MASTER_START_WAIT=1 $skill/open-session.sh probe-rel-$$ sonnet briefs/rel-x.md $tmp probe-master 2>&1)
lf=$tmp/launch-probe-rel-$$.command
check "launch prompt names the brief by its absolute path" 'grep -q "Đọc và làm theo ${tmp:A}/proj/briefs/rel-x.md " $lf'
check "launch prompt gives this machine's heavy slots" 'grep -q "tối đa 1 job nặng" $lf'
check "launch prompt: push after commit, land on main before deploy, never --force" 'grep -q "Commit xong thì push ngay" $lf && grep -q "land lên main trước" $lf && grep -q "không bao giờ --force" $lf'
check "launcher falls back to an nvm node when the default node is broken" 'grep -q "node -v" $lf && grep -q ".nvm/versions/node" $lf'
echo "terminal /dev/ttys998 probe-term" > $tmp/windows.log
out=$(MASTER_OSASCRIPT=$stub/osa-hang MASTER_OSA_TIMEOUT=1 $skill/close-session.sh --sweep)
check "sweep skips Terminal entries, no osascript" '[ "$out" = "swept 0, orphans 0" ]'

# Machine-wide limit + memory pressure (Andy 04/12 15:03 "quá tải máy"): busy check only, the first session of a project still opens.
prC=$(mktemp -d)
out=$(MASTER_SHARED_REPO=1 MASTER_FAKE_RUNNING=1 MASTER_PERF="90 50 4000 6 1" $skill/open-session.sh probe-mm-$$ sonnet /dev/null $prC 2>&1); rc=$?
check "2nd session with 6 busy claude on the Mac → busy" '[ $rc = 3 ] && [[ $out == *"6 busy claude sessions on this Mac (max 6)"* ]]'
out=$(MASTER_SHARED_REPO=1 MASTER_FAKE_RUNNING=1 MASTER_PERF="90 50 4000 2 2" $skill/open-session.sh probe-mw-$$ sonnet /dev/null $prC 2>&1); rc=$?
check "2nd session under memory pressure warn → busy" '[ $rc = 3 ] && [[ $out == *"memory pressure warn"* ]]'
out=$(MASTER_SHARED_REPO=1 MASTER_PERF="90 50 4000 0 4" $skill/open-session.sh probe-mp-$$ sonnet /dev/null $prC master --force 2>&1); rc=$?
check "memory pressure critical blocks even --force" '[ $rc = 3 ] && [[ $out == *"memory pressure critical"* ]]'
rm -rf $prC

# Default UI = detached screen: with screen stubbed to do nothing, open fails fast naming screen, never touches iTerm/osascript.
printf '#!/bin/zsh\nexit 0\n' > $stub/screen-noop; printf '#!/bin/zsh\necho called >> '$tmp'/osa-called\n' > $stub/osa-log; chmod +x $stub/*
out=$(MASTER_SHARED_REPO=1 MASTER_SCREEN=$stub/screen-noop MASTER_OSASCRIPT=$stub/osa-log MASTER_START_WAIT=1 \
  $skill/open-session.sh probe-scr-$$ sonnet /dev/null $tmp probe-master 2>&1); rc=$?
check "screen launch failure → FAILED … in screen" '[ $rc = 1 ] && [[ $out == "FAILED probe-scr-$$: claude did not start in screen"* ]]'
check "screen launch never calls osascript" '[ ! -e $tmp/osa-called ]'
# The 09/12 leak: an open-session test that reached the iTerm / Terminal.app path with the real `open` started a real claude.
# With no per-test stub at all (and MASTER_UI=iterm), the harness defaults must still open nothing.
out=$(MASTER_UI=iterm MASTER_SHARED_REPO=1 MASTER_OSA_TIMEOUT=1 MASTER_START_WAIT=1 \
  $skill/open-session.sh probe-ui-$$ sonnet /dev/null $tmp probe-master 2>&1); rc=$?
check "harness: an unstubbed open-session opens nothing (FAILED, no claude started)" '[ $rc = 1 ] && ! pgrep -f "claude -n probe-ui-$$" >/dev/null'
echo "screen /dev/ttys997 probe-scr-dead" > $tmp/windows.log
out=$(MASTER_SCREEN=$stub/screen-noop $skill/close-session.sh --sweep)
check "sweep quits a dead screen entry" '[ "$out" = "swept 1, orphans 0" ] && [ ! -s $tmp/windows.log ]'

# close-session on a screen session takes the screen branch (04/12: "$name[[:space:]]" was read by zsh as a subscript → error).
printf '#!/bin/zsh\n[ "$1" = -ls ] && printf "\\t123.probe-cs-'$$'\\t(Detached)\\n"; exit 0\n' > $stub/screen-ls; chmod +x $stub/screen-ls
zsh -c "exec -a 'claude -n probe-cs-$$ --model x' sleep 60" & pcs=$!; sleep 1
out=$(MASTER_SCREEN=$stub/screen-ls $skill/close-session.sh probe-cs-$$ 2>&1); rc=$?
check "close-session takes the screen branch" '[ $rc = 1 ] && [[ $out == "probe-cs-$$ (pid "*"screen quit did not end it" ]]'
kill $pcs 2>/dev/null
# heavy.sh: exit code passes through; a full machine waits and gives up with 75; a dead owner frees its slot.
h=$skill/heavy.sh
out=$($h 2>&1); rc=$?; check "heavy no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
$h zsh -c 'exit 7'; rc=$?; check "heavy passes the exit code" '[ $rc = 7 ]'
MASTER_HEAVY_SLOTS=1 $h sleep 8 & hj=$!; sleep 1
out=$(MASTER_HEAVY_SLOTS=1 $h --status); check "heavy status shows the busy slot" '[[ $out == "heavy 1/1: "*"sleep 8"* ]]'
out=$(MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=0 $h true 2>&1); rc=$?
check "heavy full → exit 75, no slot" '[ $rc = 75 ] && [[ $out == *"no slot after 0s"* ]]'
kill $hj 2>/dev/null; wait $hj 2>/dev/null
mkdir -p $tmp/heavy/slot-1; echo 999999 > $tmp/heavy/slot-1/pid
MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=0 $h true; rc=$?; check "heavy takes a slot whose owner is gone" '[ $rc = 0 ]'

# heavy.sh events: exit code kept, heavy-start / heavy-end written to perf/events.log.
rm -rf $tmp/heavy; : > /dev/null
$h true; rc=$?; check "heavy true → exit 0" '[ $rc = 0 ]'
$h false; rc=$?; check "heavy false → exit 1" '[ $rc = 1 ]'
check "heavy writes heavy-start/heavy-end events" '[ "$(grep -c "	heavy-start	" $tmp/perf/events.log)" -ge 2 ] && grep -q "	heavy-end	false	.*exit 1" $tmp/perf/events.log'

# watch.sh DAILY (30/12 cloud-tests): one event a day at 21:00 for a repo with cloud tests; missed = at the next start, once
dw=$(mktemp -d); git init -q $dw/r; mkdir -p $dw/r/.claude/master; printf '# cloud: tools/cloud.sh\n' > $dw/r/.claude/master/gate-map.tsv
dy() { out=$(MASTER_STATE_DIR=$dw/state MASTER_WATCH_NOW="$1" $skill/watch.sh probe-daily --repo $dw/r ${2:---once} 2>&1); rc=$?; }
dy "2026-12-30 14"; check "watch daily: first use before 21:00 says nothing" '[[ $out != *DAILY* ]]'
dy "2026-12-30 21" --rebaseline; check "watch daily: --rebaseline does not take it" '[[ $out != *DAILY* ]]'
dy "2026-12-30 21"; check "watch daily: at 21:00 the day is due" '[[ $out == *"DAILY 2026-12-30"* ]]'
dy "2026-12-30 22"; check "watch daily: once" '[[ $out != *DAILY* ]]'
dy "2027-01-02 09"; check "watch daily: a missed report comes at the next start" '[[ $out == *"DAILY 2027-01-01"* ]]'
dy "2027-01-02 10"; check "watch daily: the missed one comes once" '[[ $out != *DAILY* ]]'
printf 'x\n' > $dw/r/.claude/master/gate-map.tsv
dy "2027-01-02 21"; check "watch daily: a repo without cloud tests is silent" '[[ $out != *DAILY* ]]'
check "watch daily: its section in ref/watch.md" 'grep -q "^## §DAILY" $skill/ref/watch.md && grep -q "HEAVY-STUCK|DAILY" $skill/watch.sh'
rm -rf $dw

# watch.sh TIDY (Andy 30/12 22:13 "thêm bước dọn dẹp"): once a day from 08:00, and at once when the disk is short
yw=$(mktemp -d); git init -q $yw/r
ty() { out=$(MASTER_STATE_DIR=$yw/state MASTER_WATCH_NOW="$1" MASTER_DISK_MIN_GB=0 MASTER_TIDY_FREE_GB=${yf:-0} $skill/watch.sh ${ym:-probe-tidyw} --repo $yw/r ${2:---once} 2>&1); }
ty "2026-12-30 14"; check "watch tidy: the first day says nothing" '[ -z "$out" ]'
ty "2026-12-31 07"; check "watch tidy: not before 08:00" '[ -z "$out" ]'
ty "2026-12-31 08" --rebaseline; check "watch tidy: --rebaseline does not take it" '[[ $out != *TIDY* ]]'
ty "2026-12-31 08"; check "watch tidy: once a day" '[ "$out" = "TIDY 2026-12-31" ]'
ty "2026-12-31 20"; check "watch tidy: not twice a day" '[ -z "$out" ]'
ym=probe-tidyw2 ty "2026-12-31 20"; ym=probe-tidyw2 ty "2027-01-01 09"; check "watch tidy: each master has its own day" '[ "$out" = "TIDY 2027-01-01" ]'
yf=100000000 ty "2026-12-31 21"; check "watch tidy: disk short → at once" '[[ $out == "TIDY disk "<->" GB free" ]]'
yf=100000000 ty "2026-12-31 22"; check "watch tidy: disk once per crossing" '[ -z "$out" ]'
ty "2026-12-31 22"; yf=100000000 ty "2026-12-31 23"; check "watch tidy: enough again, then short again → again" '[[ $out == "TIDY disk "* ]]'
check "watch tidy: a rare event with its section" 'grep -q "DAILY|TIDY)" $skill/watch.sh && grep -q "^## §TIDY" $skill/ref/watch.md'
rm -rf $yw

# perf-report.sh --cloud (30/12 cloud-tests): a day with cloud runs, one with only fallbacks, one without cloud, an empty one
cr=$(mktemp -d); mkdir -p $cr/perf
ev() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >> $cr/perf/events.log; }
ev 2026-12-28T10:00:00 heavy-end "npm test" "600s exit 0 project=p item=a kind=suite wait=300 workers=3 load=5"
ev 2026-12-29T10:00:00 heavy-end "npm test" "300s exit 1 project=p item=a kind=suite wait=0 workers=3 load=5"
ev 2026-12-30T10:00:00 gate-cloud "npm test" "320s exit 0 project=p item=a kind=suite run=r1 wall=360 commit=abc"
ev 2026-12-30T10:00:00 cloud-session r1 "id=s1 model=m in=2 out=4 cache_write=100 cache_read=0 week=23%->24% project=p item=a commit=abc"
ev 2026-12-30T11:00:00 gate-cloud "npm test" "320s exit 1 project=p item=a kind=suite run=r2 wall=420 commit=abd"
ev 2026-12-30T11:00:00 cloud-session r2 "id=s2 model=m in=unknown out=unknown cache_write=unknown cache_read=unknown week=24%->24% project=p item=a commit=abd"
ev 2026-12-31T11:00:00 cloud-fallback a "n=2 project=p commit=abe why=cloud did not start"
ev 2026-12-31T11:05:00 heavy-end "npm test" "300s exit 0 project=p item=a kind=suite wait=0 workers=3 load=5"
ev 2027-01-02T11:05:00 heavy-end "npm test" "300s exit 0 project=p item=a kind=suite wait=0 workers=3 load=5"
crep() { out=$(MASTER_STATE_DIR=$cr $skill/perf-report.sh --cloud $1 2>&1); rc=$?; }
crep 2026-12-30
check "perf-report --cloud: runs, red, times, tokens with unknown, at most 10 lines" '[ $rc = 0 ] && [[ $out == *"runs cloud 2 (2 suite commands), suite runs here 0 | red cloud 1"* ]] && [[ $out == *"median 6.5 min, longest 7.0 min"* ]] && [[ $out == *"per run median 106, highest 106"* ]] && [[ $out == *"unknown for 1"* ]] && [[ $out == *"23% at the first run -> 24%"* ]] && [ ${#${(f)out}} -le 10 ]'
check "perf-report --cloud: hours freed and better than this Mac before" '[[ $out == *"Mac time freed: 0.2 h"* ]] && [[ ${${(f)out}[-1]} == "better: cloud median 6.5 min"*"before 10.0 min" ]]'
crep 2026-12-31
check "perf-report --cloud: a day with only fallbacks" '[ $rc = 0 ] && [[ $out == *"runs cloud 0"*"fallbacks to this Mac 1"* ]] && [[ $out == *"1x cloud did not start"* ]] && [[ $out != *"tokens:"* ]] && [[ ${${(f)out}[-1]} == "same: no cloud result"* ]]'
crep 2027-01-02
check "perf-report --cloud: a day without cloud runs" '[ $rc = 0 ] && [[ $out == *"runs cloud 0"*"suite runs here 1"* ]] && [[ ${${(f)out}[-1]} == "same: no cloud result"* ]]'
crep 2027-02-01
check "perf-report --cloud: the timed-out count stands above the verdict" '[[ ${${(f)out}[-2]} == "timed out in the cloud, run here: "* ]]'
check "perf-report --cloud: an empty day" '[ $rc = 0 ] && [[ ${${(f)out}[-1]} == "same: no test run that day" ]]'
crep nonsense
check "perf-report --cloud: bad day → usage, exit 2" '[ $rc = 2 ]'
rm -rf $cr

# perf-log.sh / perf-report.sh (never --install from a test): one sample, a faked stall gap, a diag report, the report on a fixture.
pl=$skill/perf-log.sh; pr=$skill/perf-report.sh
printf '  100  81.5 204800 /Applications/iTerm.app/Contents/MacOS/iTerm2\n  101  10.0 1024 /usr/bin/claude\n  102  55.0 2048 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome Helper\n  103   0.1 10 /bin/ps\n' > $tmp/fakeps
export MASTER_PERF_FAKE_PS=$tmp/fakeps MASTER_PERF_DIAG_DIRS=$tmp/diag
mkdir -p $tmp/diag; rm -rf $tmp/perf
$pl; rc=$?; pf=$(echo $tmp/perf/*.tsv)
check "perf-log one sample: header + 1 line, 21 columns" '[ $rc = 0 ] && [ "$(wc -l < $pf | tr -d " ")" = 2 ] && [ "$(awk -F"\t" "{print NF}" $pf | sort -u)" = 21 ]'
check "perf-log fake ps: claude 1, iterm 81.5%, top3 names without spaces" '[ "$(tail -1 $pf | cut -f9)" = 1 ] && [ "$(tail -1 $pf | cut -f14)" = 81.5 ] && [[ "$(tail -1 $pf | cut -f21)" = iTerm2:81.5,Google_Chrome_Helper:55.0,claude:10.0 ]]'
now=$(date +%s)
MASTER_PERF_NOW=$((now+1000)) $pl
check "perf-log second run far later → stall gap" '[ "$(tail -1 $pf | cut -f19)" -ge 1000 ] && [ "$(tail -1 $pf | cut -f20)" = stall ] && grep -q "	stall	-	" $tmp/perf/events.log'
touch -t 202001010000 $tmp/perf/.last-diag; echo x > $tmp/diag/iTerm2_probe.hang
$pl; check "perf-log records a new diagnostic report once" '[ "$(grep -c "	diag	iTerm2_probe.hang" $tmp/perf/events.log)" = 1 ]'
$pl; check "perf-log does not repeat a diag report" '[ "$(grep -c "	diag	iTerm2_probe.hang" $tmp/perf/events.log)" = 1 ]'
out=$($pr 1); rc=$?
check "perf-report prints a day block, table, Suggestions:" '[ $rc = 0 ] && [[ $out == *"samples 4"* ]] && [[ $out == *"stalls 1"* ]] && [[ $out == *"By claude_count"* ]] && [[ $out == *"Suggestions:"* ]]'
out=$($pr x 2>&1); rc=$?; check "perf-report bad arg → usage, exit 2" '[ $rc = 2 ]'
check "perf-log --status runs" '[[ "$($pl --status)" == "perf-log "* ]]'
unset MASTER_PERF_FAKE_PS MASTER_PERF_DIAG_DIRS

# Tracking log (brief 25/12, point 5): every heavy job says project, item, kind, wait, workers, load; a short label only.
tl=$(mktemp -d); mkdir -p $tl/bin $tl/perf; printf '#!/bin/sh\nexit 0\n' > $tl/bin/vitest; chmod +x $tl/bin/vitest
MASTER_STATE_DIR=$tl MASTER_ITEM=it-x MASTER_PROJECT=pj $skill/heavy.sh $tl/bin/vitest run >/dev/null 2>&1
MASTER_STATE_DIR=$tl MASTER_ITEM=it-x MASTER_PROJECT=pj $skill/heavy.sh $tl/bin/vitest run src/Nguyen-house.test.ts >/dev/null 2>&1
check "tracking: a full suite line has project, item, kind, wait, workers, load" 'grep -Eq "	heavy-end	vitest run	[0-9]+s exit 0 project=pj item=it-x kind=suite wait=[0-9]+ workers=[0-9]+ load=[0-9.]+" $tl/perf/events.log'
MASTER_STATE_DIR=$tl MASTER_ITEM=it-c MASTER_PROJECT=pj $skill/heavy.sh zsh -c 'true Nguyen && true' >/dev/null 2>&1
want=$(python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import guard_watch; print(guard_watch.mark(sys.argv[2]))' $skill 'true Nguyen && true')
check "tracking: a job says which command it was by a mark (cmd=), the same one session-guard.py makes" '[ ${#want} = 8 ] && grep -Eq "	heavy-end	.* item=it-c .* load=[0-9.]+ cmd=$want( |$)" $tl/perf/events.log'
check "tracking: a filtered run is related tests" 'grep -q "	heavy-end	vitest run	.* kind=related " $tl/perf/events.log'
check "tracking: no command arguments in the log" '! grep -q "Nguyen" $tl/perf/events.log'
desc() { zsh -c "source $skill/perf-event.sh; perf_describe \"\$1\"" x "$1" | tr '\t' '|'; }
bad=""
for c in 'zsh -c cd engine-ts && npx vitest run=suite|vitest run' 'npm test=suite|npm test' 'zsh -c cd web/app && npx vitest run src/a.test.ts=related|vitest run' \
         'npx tsc --noEmit=typecheck|tsc' 'npm run build=build|npm run build' 'node tools/x/replay.mjs /a/job.fp=replay|replay.mjs' \
         'npx tsx scripts/hinge-sweep.ts=sweep|hinge-sweep.ts' 'node shot.mjs https://x/y?token=abc=browser|shot.mjs' 'tests/run.sh=suite|run.sh' \
         'xcodebuild -scheme A test=suite|xcodebuild test' 'xcodebuild -scheme A -only-testing:T/a test=related|xcodebuild test' \
         '.venv/bin/python -m unittest discover -s tests=suite|python unittest' 'grep -r Smith .=other|job' \
         'zsh -c AUTH="Bearer abc123" node live.mjs=browser|live.mjs' 'zsh -c NOTE="Nguyen house" npm test=suite|npm test' \
         'env NOTE=Nguyen house npm test=other|job' 'zsh -c for d in a b; do a/.venv/bin/python -m unittest discover -s $d || exit 1; done=suite|python unittest' \
         'zsh -c cd engine-ts && npx tsx --test ../tools/a/*.test.ts ../tools/b/*.test.ts=suite|tsx test' \
         'zsh -c cd engine-ts && npm test -- --exclude test/ios-only/a.test.ts=suite|npm test' 'npx vitest run --exclude=a.test.ts=suite|vitest run' \
         'npx vitest run --exclude a.test.ts src/b.test.ts=related|vitest run' 'npx vitest run --outputFile /x/out.json=suite|vitest run' \
         'npx vitest run --shard 1/2=related|vitest run' 'npx vitest run --shard=1/2=related|vitest run' \
         '.venv/bin/python tools/cad-import/run_tests.py tools/cad-import --fresh=suite|run_tests.py' \
         'node --test tools/a/test/Nguyen.test.mjs=related|node test' '"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=browser|chrome'; do
  got=$(desc "${c%=*}"); [ "$got" = "${c##*=}" ] || bad+="[${c%=*} → $got] "
done
check "tracking: kind and short label ($bad)" '[ -z "$bad" ]'
out=$(MASTER_STATE_DIR=$tl $skill/heavy.sh zsh -c 'echo hi; exit 3' 2>/dev/null); rc=$?
rm -f $tl/perf/events.log; mkdir $tl/perf/events.log
out2=$(MASTER_STATE_DIR=$tl $skill/heavy.sh zsh -c 'echo hi; exit 3' 2>/dev/null); rc2=$?
check "tracking: an unwritable log changes neither output nor exit code" '[ "$out" = hi ] && [ "$out2" = hi ] && [ $rc = 3 ] && [ $rc2 = 3 ]'
rmdir $tl/perf/events.log
MASTER_STATE_DIR=$tl $skill/perf-event.sh landed it-x; MASTER_STATE_DIR=$tl $skill/perf-event.sh review it-x
check "tracking: perf-event.sh records a landing and a review from the command line" 'grep -q "	landed	it-x	" $tl/perf/events.log && grep -q "	review	it-x	" $tl/perf/events.log'
d=$(date +%F); y=$(date -v-1d +%F)
{ printf '%sT09:00:00\theavy-start\tzsh -c cd engine-ts && npx vitest run\twaited 600s\n' $y
  printf '%sT10:00:00\theavy-end\tzsh -c cd engine-ts && npx vitest run\t3600s exit 0\n' $y
  printf '%sT08:00:00\tstall\t-\t200s\n' $d
  printf '%sT09:00:00\tdone-report\tit-a\t\n' $d
  printf '%sT10:00:00\theavy-end\tvitest run\t3600s exit 0 project=pj item=it-a kind=suite wait=1800 workers=4 load=3.0\n' $d
  printf '%sT10:30:00\theavy-end\tvitest run\t1800s exit 1 project=pj item=it-a kind=suite wait=0 workers=4 load=3.0\n' $d
  printf '%sT10:40:00\theavy-end\ttsc\t360s exit 0 project=pj item=it-b kind=typecheck wait=0 workers=4 load=3.0\n' $d
  printf '%sT10:50:00\tgate-reused\tvitest run\t3600s project=pj item=it-b kind=suite\n' $d
  printf '%sT11:00:00\treview\tit-a\t\n%sT12:00:00\tlanded\tit-a\t\n%sT12:01:00\topened\tit-b\tscreen project=pj item=it-b model=sonnet\n' $d $d $d
} > $tl/perf/events.log
out=$(MASTER_STATE_DIR=$tl $skill/perf-report.sh 1 2>&1)
check "report: one line a day with full suites, hours, reused" '[[ $out == *"$d  full suites 2 (1.5 h), reused 1 (saved 1.0 h), queue 0.5 h"* ]]'
check "report: per project and kind with the days before" '[[ $out == *"pj"*"suite"*"runs 2  1.5 h  wait 0.5 h  failed 1  reused 1  saved 1.0 h"* ]] && [[ $out == *"before: full suites 1 (1.0 h), queue 0.2 h"* ]]'
check "report: items, reviews, landing time, sessions, stalls, suggestions" '[[ $out == *"it-a"*"reviews 1"* ]] && [[ $out == *"it-a 3.0 h"* ]] && [[ $out == *"sessions opened 1"* ]] && [[ $out == *"stalls 1 (before 0)"* ]] && [[ $out == *"Suggestions (tests):"* ]]'
out=$(MASTER_STATE_DIR=$tl $skill/perf-report.sh --line 2>&1)
check "report --line: today and the day before in one line" '[[ $out == "tests today: full suites 2 (1.5 h), reused 1, queue 0.5 h; day before: full suites 1 (1.0 h), queue 0.2 h" ]]'
printf '## In flight\n## Queued\n## Waiting for Andy\n## Andy'"'"'s standing words\n## Promises to Andy\n## Resume\n' > $tl/checkpoint-tm.md
out=$(MASTER_STATE_DIR=$tl $skill/checkpoint.sh done tm)
check "checkpoint done prints the trend line" '[[ $out == "checkpoint ok
tests today: full suites 2"* ]]'
printf '2020-01-05T00:00:00\tmark\t-\told\n%sT00:00:00\tmark\t-\tnew\n' $d > $tl/perf/events.log
MASTER_STATE_DIR=$tl MASTER_PERF_DIAG_DIRS=$tl/none $skill/perf-log.sh
check "perf-log compresses old months, deletes nothing" '! grep -q "	old" $tl/perf/events.log && [[ "$(gzip -dc $tl/perf/events-2020-01.log.gz)" == *"	old" ]]'
rm -rf $tl

# perf-log.sh: a hog line names the process, never its command line; old hog lines lose their detail when compressed
hs=$(mktemp -d); mkdir $hs/perf
zsh -c 'exec -a "node live.mjs --token=abc123" sleep 30' & hp=$!
print -r -- "  $hp 900.0 100 /bin/sleep" > $hs/ps
printf '2020-01-05T00:00:00\thog\ts1\t900%% pid 5: node x.mjs --token=old456\n' > $hs/perf/events.log
MASTER_STATE_DIR=$hs MASTER_PERF_FAKE_PS=$hs/ps MASTER_PERF_DIAG_DIRS=$hs/none $skill/perf-log.sh
kill $hp 2>/dev/null
check "perf-log hog line: pid and process name, no arguments" 'grep -q "	hog	.*900.0% pid $hp: sleep$" $hs/perf/events.log && ! grep -q "abc123" $hs/perf/events.log'
check "perf-log drops the command from an old hog line it compresses" '[[ "$(gzip -dc $hs/perf/events-2020-01.log.gz)" == *"900% pid 5"* ]] && [[ "$(gzip -dc $hs/perf/events-2020-01.log.gz)" != *old456* ]]'
rm -rf "${hs:?}"
# one month that cannot be written leaves the log and every other month as they were (no duplicates next time)
pm=$(mktemp -d); mkdir -p $pm/perf/events-2020-02.log.gz
printf '2020-01-05T00:00:00\tmark\t-\tone\n2020-02-05T00:00:00\tmark\t-\ttwo\n' > $pm/perf/events.log
MASTER_STATE_DIR=$pm MASTER_PERF_DIAG_DIRS=$pm/none $skill/perf-log.sh 2>/dev/null
check "perf-log: a failed month keeps every line in the log and appends nothing" 'grep -q "	one$" $pm/perf/events.log && grep -q "	two$" $pm/perf/events.log && [ ! -e $pm/perf/events-2020-01.log.gz ]'
rm -rf "${pm:?}"

# checkpoint.sh: tick says due with no file, then counts; done checks sections + verbatim-quote format; done resets the count.
c=$skill/checkpoint.sh
out=$($c 2>&1); rc=$?; check "checkpoint no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
out=$($c tick probe-m); check "tick with no checkpoint → due" '[[ $out == "checkpoint due (no checkpoint yet) → read ~/.claude/skills/master/ref/checkpoint.md" ]]'
cf=$($c path probe-m); check "path is in the state dir" '[ "$cf" = $tmp/checkpoint-probe-m.md ]'
printf '## In flight\n## Queued\n## Waiting for Andy\n## Andy'"'"'s standing words\n- prices wait for Andy\n## Promises to Andy\n## Resume\n' > $cf
out=$($c done probe-m); rc=$?; check "done refuses a standing word without date + quote" '[ $rc = 1 ] && [[ $out == *"standing words must read"* ]]'
printf '## In flight\n## Queued\n## Waiting for Andy\n## Andy'"'"'s standing words\n- 04/12 07:58 "Wtf, làm đi, t nói lúc nào ?"\n## Promises to Andy\n## Resume\n' > $cf
out=$($c done probe-m); check "done accepts a good checkpoint" '[ "$out" = "checkpoint ok" ]'
out=$($c tick probe-m); check "tick after done → ok 1" '[ "$out" = "ok 1" ]'
out=$(MASTER_CHECKPOINT_EVERY=2 $c tick probe-m); check "tick reaches the limit → due" '[[ $out == "checkpoint due (2 heartbeats) → read ~/.claude/skills/master/ref/checkpoint.md" ]]'
printf '## In flight\n' > $cf
out=$($c done probe-m); rc=$?; check "done lists missing sections" '[ $rc = 1 ] && [[ $out == *"missing section: ## Queued"* ]]'

# profile.sh: the main checkout's profile wins over a worktree's stale copy; a plain folder uses its own; none → exit 1.
pm=$(mktemp -d); git -C $pm init -q; mkdir -p $pm/.claude; echo main > $pm/.claude/master-profile.md
git -C $pm add -A; git -C $pm -c user.email=t@t -c user.name=t commit -qm init; pw=$pm-wt; git -C $pm worktree add -q $pw 2>/dev/null
echo stale > $pw/.claude/master-profile.md
out=$($skill/profile.sh $pw); check "profile.sh: worktree reads the main checkout's profile" '[ "$out" = ${pm:A}/.claude/master-profile.md ]'
pf=$(mktemp -d); mkdir -p $pf/.claude; : > $pf/.claude/master-profile.md
out=$($skill/profile.sh $pf); check "profile.sh: a folder that is not a repo uses its own" '[ "$out" = ${pf:A}/.claude/master-profile.md ]'
pn=$(mktemp -d); out=$($skill/profile.sh $pn); rc=$?; check "profile.sh: none → no profile, exit 1" '[ $rc = 1 ] && [ "$out" = "no profile" ]'
rm -rf $pm $pw $pf $pn

# checkpoint.sh site mode: a site master's queue must be on disk (Lead's tasks section + site board).
out=$($c done probe-m bogus 2>&1); rc=$?; check "done with a bad role → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
sb=$($c board probe-s); check "board path is in the state dir" '[ "$sb" = $tmp/site-board-probe-s.md ]'
sf=$($c path probe-s)
printf '## In flight\n## Queued\n## Waiting for Andy\n## Andy'"'"'s standing words\n## Promises to Andy\n## Resume\n' > $sf
out=$($c done probe-s site); rc=$?; check "site done needs Lead's tasks + board" '[ $rc = 1 ] && [[ $out == *"missing section: ## Lead'"'"'s tasks"* ]] && [[ $out == *"no site board"* ]]'
printf '## Lead'"'"'s tasks\n- sliding-fp P1 brief docs/briefs/x.md @abc queued\n- do the rollers\n' >> $sf
printf '## Sessions\n' > $sb
out=$($c done probe-s site); rc=$?; check "site done refuses a task line without brief + a board without Queued" '[ $rc = 1 ] && [[ $out == *"lead'"'"'s tasks must read"*"do the rollers"* ]] && [[ $out == *"site board missing table: ## Queued"* ]]'
printf '## In flight\n## Queued\n## Waiting for Andy\n## Andy'"'"'s standing words\n## Promises to Andy\n## Resume\n## Lead'"'"'s tasks\n- sliding-fp P1 brief docs/briefs/x.md @abc queued\n' > $sf
printf '## Sessions\n## Queued\n' > $sb
out=$($c done probe-s site); check "site done accepts tasks + board" '[ "$out" = "checkpoint ok" ]'
echo $$ > $tmp/master-pid-probe-s; rm -f $tmp/master-pid-probe-m
out=$(MASTER_HOOK_PID=$$ $skill/on-compact.sh); check "hook prints the site board too" '[[ $out == "MASTER RESUME (probe-s)"* ]] && [[ $out == *"SITE BOARD"* ]]'
rm -f $tmp/master-pid-probe-s

# on-compact.sh: prints the checkpoint only under the registered master pid.
# --mark: Andy's "máy đơ" moment lands in events.log and in the report
mt=$(mktemp -d); out=$(MASTER_STATE_DIR=$mt MASTER_PERF_DIAG_DIRS=$mt/none $skill/perf-log.sh --mark "may do test")
check "perf-log --mark logs a mark" '[ "$out" = marked ] && grep -q "mark.*may do test" $mt/perf/events.log'
out=$(MASTER_STATE_DIR=$mt $skill/perf-report.sh 1)
check "perf-report shows Andy marks" '[[ $out == *"Andy marks:"*"may do test"* ]]'
rm -rf $mt

echo $$ > $tmp/master-pid-probe-m
out=$(MASTER_HOOK_PID=$$ $skill/on-compact.sh); check "hook prints the checkpoint for the master" '[[ $out == "MASTER RESUME (probe-m)"* ]]'
out=$(MASTER_HOOK_PID=1 $skill/on-compact.sh); check "hook prints nothing for other sessions" '[ -z "$out" ]'

grep -q 'PHẢI chạy qua ~/.claude/skills/master/heavy.sh' $skill/open-session.sh; check "launch prompt carries the heavy.sh rule" '[ $? = 0 ]'

out=$(MASTER_HEAVY_WORKERS=3 $skill/heavy.sh zsh -c 'echo $VITEST_MAX_WORKERS $OMP_NUM_THREADS $VITEST_MIN_THREADS $VITEST_MIN_FORKS'); check "heavy caps workers per job (mins 1)" '[ "$out" = "3 3 1 1" ]'
out=$(VITEST_MAX_WORKERS=2 MASTER_HEAVY_WORKERS=3 $skill/heavy.sh zsh -c 'echo $VITEST_MAX_WORKERS'); check "heavy keeps a caller's lower worker count" '[ "$out" = 2 ]'
out=$(VITEST_MAX_WORKERS=9 OMP_NUM_THREADS=9 MASTER_HEAVY_WORKERS=3 $skill/heavy.sh zsh -c 'echo $VITEST_MAX_WORKERS $OMP_NUM_THREADS'); check "heavy lowers a caller's higher worker count to the cap (10/12: 9 workers froze the Mac)" '[ "$out" = "3 3" ]'
ncpu=$(sysctl -n hw.ncpu); mkdir -p $tmp/hv-empty
out=$(MASTER_STATE_DIR=$tmp/hv-empty MASTER_HEAVY_SLOTS=1 $skill/heavy.sh zsh -c 'echo $VITEST_MAX_WORKERS'); exp=$(( ncpu / 2 )); [ $exp -lt 2 ] && exp=2
check "heavy: one slot still caps the default at half the cores ($out, want $exp)" '[ "$out" = $exp ]'

fx=$tmp/xcodebuild; printf '#!/bin/zsh\necho "$@"\n' > $fx; chmod +x $fx
out=$(MASTER_HEAVY_WORKERS=3 $skill/heavy.sh $fx test -scheme X); check "heavy caps xcodebuild test (jobs + sim workers)" '[ "$out" = "test -scheme X -jobs 3 -parallel-testing-worker-count 2" ]'
out=$(MASTER_HEAVY_WORKERS=3 $skill/heavy.sh $fx build -jobs 8); check "heavy keeps xcodebuild's own -jobs" '[ "$out" = "build -jobs 8" ]'
echo "MASTER_HEAVY_WORKERS=5" > $tmp/machine.env
out=$($skill/heavy.sh zsh -c 'echo $VITEST_MAX_WORKERS'); check "machine.env sets per-machine limits" '[ "$out" = 5 ]'
out=$(MASTER_HEAVY_WORKERS=3 $skill/heavy.sh zsh -c 'echo $VITEST_MAX_WORKERS'); check "env beats machine.env" '[ "$out" = 3 ]'
rm -f $tmp/machine.env

mkdir -p $tmp/heavy/xcode-lock; echo $$ > $tmp/heavy/xcode-lock/pid
out=$(MASTER_HEAVY_WAIT=6 $skill/heavy.sh $fx test -scheme X 2>&1); rc=$?
check "second xcodebuild test waits for the xcode lock" '[ $rc = 75 ] && [[ $out == *"no xcode lock"* ]]'
echo 999999 > $tmp/heavy/xcode-lock/pid
out=$(MASTER_HEAVY_WORKERS=3 $skill/heavy.sh $fx test -scheme X); check "a dead holder's xcode lock is taken" '[[ $out == "test -scheme X"* ]] && [ ! -d $tmp/heavy/xcode-lock ]'

# heavy.sh: `xcrun xcodebuild test` gets the same caps and the same xcode lock as a bare xcodebuild.
fxr=$tmp/xcrun; printf '#!/bin/zsh\necho "$@"\n' > $fxr; chmod +x $fxr
out=$(MASTER_HEAVY_WORKERS=3 $skill/heavy.sh $fxr xcodebuild test -scheme X); check "heavy caps xcrun xcodebuild test" '[ "$out" = "xcodebuild test -scheme X -jobs 3 -parallel-testing-worker-count 2" ]'
mkdir -p $tmp/heavy/xcode-lock; echo $$ > $tmp/heavy/xcode-lock/pid
out=$(MASTER_HEAVY_WAIT=0 $skill/heavy.sh zsh -c "$fx test -scheme X" 2>&1); rc=$?
check "xcodebuild test inside zsh -c waits for the xcode lock" '[ $rc = 75 ] && [[ $out == *"no xcode lock"* ]]'
rm -rf $tmp/heavy/xcode-lock
# A lock dir whose pid was never written is freed after a minute (the holder died between mkdir and the pid write).
mkdir -p $tmp/heavy/xcode-lock; touch -t 202001010000 $tmp/heavy/xcode-lock
out=$(MASTER_HEAVY_WAIT=0 MASTER_HEAVY_WORKERS=3 $skill/heavy.sh $fx test -scheme X 2>&1); check "a pid-less old xcode lock is taken" '[[ $out == "test -scheme X"* ]]'
# Reap under the mutex: a held reap-lock means another waiter is cleaning, so this one does not remove the slot.
mkdir -p $tmp/heavy/slot-1 $tmp/heavy/reap-lock; echo 999999 > $tmp/heavy/slot-1/pid
MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=0 $h true 2>/dev/null; rc=$?; check "a held reap lock leaves the dead slot to its cleaner" '[ $rc = 75 ] && [ -d $tmp/heavy/slot-1 ]'
rmdir $tmp/heavy/reap-lock; rm -rf $tmp/heavy/slot-1

# Orphan rule (dry run, kills nothing): python in a scratchpad is only ever a suspect; headless Chrome is killed only when
# older than every live claude by the margin; inside the margin it is a suspect.
od=/private/tmp/claude-$(id -u)/master-test-$$; mkdir -p $od
(zsh -c "cd $od; exec -a 'python3 probe-orphan-$$' sleep 30" </dev/null >/dev/null 2>&1 &)
(zsh -c "exec -a '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless=new probe-chrome-$$' sleep 30" </dev/null >/dev/null 2>&1 &)
sleep 2; op=$(pgrep -f "python3 probe-orphan-$$" | head -1); cp_=$(pgrep -f "probe-chrome-$$" | head -1)
out=$(MASTER_ORPHAN_MIN_AGE=0 MASTER_CLAUDE_OLDEST=0 MASTER_ORPHAN_MARGIN=0 $skill/close-session.sh --orphan-check)
check "orphans: an old scratchpad python is only a suspect" '[ -n "$op" ] && [[ $out == *"suspect $op "*"$od"* ]] && [[ $out != *"kill $op"* ]]'
check "orphans: an old headless Chrome (--headless=new) is killed" '[ -n "$cp_" ] && [[ $out == *"kill $cp_"* ]]'
out=$(MASTER_ORPHAN_MIN_AGE=0 MASTER_CLAUDE_OLDEST=0 MASTER_ORPHAN_MARGIN=3600 $skill/close-session.sh --orphan-check)
check "orphans: Chrome inside the margin is a suspect" '[[ $out == *"suspect $cp_ "* ]] && [[ $out != *"kill $cp_"* ]]'
out=$(MASTER_ORPHAN_MIN_AGE=3600 MASTER_CLAUDE_OLDEST=0 $skill/close-session.sh --orphan-check)
check "orphans: younger than an hour is left alone" '[[ $out != *"$op"* ]] && [[ $out != *"$cp_"* ]]'
kill $op $cp_ 2>/dev/null; rm -rf $od

# watch.sh: silent until something changes; reports commits, site-status lines, done files and ended sessions.
w=$skill/watch.sh
out=$($w 2>&1); rc=$?; check "watch no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
wr=$(mktemp -d); git -C $wr init -q; gcm() { git -C $wr -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$1"; }
gcm base; wb=$(mktemp -d); : > $tmp/windows.log
out=$($w probe-w --repo $wr --briefs $wb --once); check "watch: first check only records a baseline" '[ -z "$out" ]'
out=$($w probe-w --repo $wr --briefs $wb --once); check "watch: nothing changed → prints nothing" '[ -z "$out" ]'
gcm "R-1 item-a: first"; gcm "R-1 item-a: second"; touch $wb/item-a.done.md
out=$($w probe-w --repo $wr --briefs $wb --once)
check "watch: a moved branch and a new done file" '[[ $out == *"COMMIT ${wr:t} "*" (+1) R-1 item-a: second"* ]] && [[ $out == *"DONE ${wb:A}/item-a.done.md"* ]]'
gcm "status one"; git -C $wr update-ref refs/remotes/origin/site-status HEAD
out=$($w probe-w --repo $wr --once); check "watch: a new site-status branch reports its lines" '[[ $out == *"SITE status one"* ]]'
gcm "start: item-b session x"; gcm "ready: item-b"; git -C $wr update-ref refs/remotes/origin/site-status HEAD
out=$($w probe-w --repo $wr --once); check "watch: each new site line, oldest first" '[[ $out == *"SITE start: item-b session x"$'"'"'\n'"'"'"SITE ready: item-b"* ]]'
(script -q /dev/null zsh -c "exec -a 'claude -n probe-ws-$$' sleep 30" </dev/null >/dev/null 2>&1 &); sleep 1
t=$(ps -axo tty=,command= | awk -v n="claude -n probe-ws-$$" 'index($0, n) && $1 != "??" {print $1; exit}')
echo "screen /dev/$t probe-ws-$$" > $tmp/windows.log
echo "probe-ws-$$ probe-w" > $tmp/session-masters.log   # a session belongs to the master that opened it
$w probe-w --once >/dev/null; pkill -f "claude -n probe-ws-$$"; sleep 1
out=$($w probe-w --once); check "watch: an ended session" '[ "$out" = "ENDED probe-ws-$$" ]'
: > $tmp/windows.log
MASTER_WATCH_NO_SWEEP=1 $w probe-w --repo $wr --every 1 > $tmp/watch-out & wp=$!; sleep 2
out=$($w probe-w --repo $wr --every 1 2>&1); rc=$?; check "watch: a second watch for the same master is refused" '[ $rc = 1 ] && [ "$out" = "ALREADY $wp" ]'
check "watch: a quiet loop keeps running" 'kill -0 $wp 2>/dev/null'
gcm "R-2 item-c: done"; sleep 3
check "watch: the loop exits on a change and prints it" '! kill -0 $wp 2>/dev/null && grep -q "R-2 item-c: done" $tmp/watch-out'
kill $wp 2>/dev/null; rm -rf $wr $wb

# watch.sh filters (08/12 schuco data): only main wakes it, master's own commits never do; channel and publish-log events.
wr=$(mktemp -d); git -C $wr init -q -b main; gcm() { git -C $wr -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$1"; }
gcm base; $w probe-f --repo $wr --once >/dev/null
gcm "Master: board"; out=$($w probe-f --repo $wr --once); check "watch: master's own commit wakes nothing" '[ -z "$out" ]'
git -C $wr checkout -q -b item-x; gcm "R-3 item-x: wip"; out=$($w probe-f --repo $wr --once); check "watch: a session branch wakes nothing" '[ -z "$out" ]'
git -C $wr checkout -q main; git -C $wr merge -q --ff-only item-x; gcm "Master: accept"
out=$($w probe-f --repo $wr --once); check "watch: main moved → the session commit, master's skipped" '[[ $out == "COMMIT ${wr:t} main "*" R-3 item-x: wip" ]]'
pl=$tmp/publish.log; echo "published 1" > $pl; $w probe-f --publish-log $pl --once >/dev/null
echo "Error: bounces[5] at" >> $pl; out=$($w probe-f --publish-log $pl --once); check "watch: a failed publish → METRICS" '[ "$out" = "METRICS Error: bounces[5] at" ]'
out=$($w probe-f --publish-log $pl --once); check "watch: the same failure wakes once" '[ -z "$out" ]'
out=$($w probe-f --channel-cmd "printf 'a: hi\nb: yo\n'" --once); check "watch: new channel messages → CHANNEL" '[ "$out" = "CHANNEL 2 new: a: hi" ]'
out=$($w probe-f --channel-cmd "printf 'a: hi\nb: yo\n'" --once); check "watch: the same channel output wakes once" '[ -z "$out" ]'
out=$($w probe-f --channel-cmd "true" --once); check "watch: an empty channel wakes nothing" '[ -z "$out" ]'
out=$($w probe-f --channel-cmd "printf '0 new\nreaction 2026-12-19 15:21:05 Phạm Hoài Anh 👍 on 2026-12-19 15:20:00 Minh: ok\n12-19 15:22 Phạm Hoài Anh [self] ok\n'" --channel-self '^(reaction )?[0-9-]+ [0-9:]+ Phạm Hoài Anh ' --once)
check "watch: our own reactions and sends never wake (19/12 master's 👍)" '[ -z "$out" ]'
out=$($w probe-f --channel-cmd "printf '1 new\n12-19 15:23 Minh hi\nreaction 2026-12-19 15:24:00 Phạm Hoài Anh 👍 on 2026-12-19 15:23:00 Minh: hi\n'" --channel-self '^(reaction )?[0-9-]+ [0-9:]+ Phạm Hoài Anh ' --once)
check "watch: a client message still wakes, without our line" '[ "$out" = "CHANNEL 2 new: 1 new" ]'
out=$(MASTER_DISK_MIN_GB=100000000 $w probe-dk --once); check "watch: free disk under the floor → one DISK line (19/12 ENOSPC)" '[[ $out == "DISK "<->" GB free on "* ]]'
out=$(MASTER_DISK_MIN_GB=100000000 $w probe-dk --once); check "watch: DISK once per crossing, not every check" '[ -z "$out" ]'
MASTER_DISK_MIN_GB=0 $w probe-dk --once >/dev/null; out=$(MASTER_DISK_MIN_GB=100000000 $w probe-dk --once)
check "watch: back over the floor, then under again → DISK again" '[[ $out == "DISK "* ]]'
# --rebaseline (review 08-12/12, ~96 self-wakes): it absorbs what master already handled, says what it absorbed, and the next
# check is quiet; the channel is never absorbed.
gcm "R-4 item-y: handled already"; out=$($w probe-f --repo $wr --channel-cmd "echo 'c: new'" --rebaseline)
check "watch --rebaseline prints what it absorbed as seen lines" '[[ $out == "seen COMMIT ${wr:t} main "*" R-4 item-y: handled already" ]]'
out=$($w probe-f --repo $wr --once); check "watch: after --rebaseline the handled commit wakes nothing" '[ -z "$out" ]'
out=$($w probe-f --channel-cmd "echo 'c: new'" --once); check "watch --rebaseline never swallows channel messages" '[ "$out" = "CHANNEL 1 new: c: new" ]'
# a rare event in the loop ends with a pointer to its section of ref/watch.md
echo "published 2" >> $pl; $w probe-f --publish-log $pl --once >/dev/null; echo "Error: again" >> $pl
MASTER_WATCH_NO_SWEEP=1 $w probe-f --publish-log $pl --every 1 > $tmp/ptr-out 2>&1 & ptp=$!
for i in {1..10}; do kill -0 $ptp 2>/dev/null || break; sleep 1; done; kill $ptp 2>/dev/null
check "watch loop: a METRICS wake ends with the ref/watch.md pointer" '[ "$(tail -1 $tmp/ptr-out)" = "see ~/.claude/skills/master/ref/watch.md §METRICS" ]'

# board-commit.sh (review 08-12/12: 29 git errors in master's own Bash, half hidden in chains that returned success; 2 rebase
# conflicts in append-only files; master commits titled "Andy 09/12: …" woke its own watch)
bc=$skill/board-commit.sh
out=$($bc 2>&1); rc=$?; check "board-commit no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
bare=$tmp/bc-remote.git; git init -q --bare -b main $bare
bcA=$tmp/bc-a; bcB=$tmp/bc-b
gA() { git -C $bcA -c user.email=t@t -c user.name=t "$@"; }; gB() { git -C $bcB -c user.email=t@t -c user.name=t "$@"; }
git init -q -b main $bcA; gA remote add origin $bare
printf 'board\n' > $bcA/board.md; printf '{"n":0}\n' > $bcA/cost.jsonl; printf 'x\n' > $bcA/other.txt; printf 'gone\n' > $bcA/old.md
printf 'cost.jsonl merge=union\n' > $bcA/.gitattributes
gA add -A; gA commit -q -m base; gA push -q -u origin main 2>/dev/null
git clone -q $bare $bcB 2>/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
printf 'board 2\n' > $bcA/board.md; printf 'y\n' > $bcA/other.txt; gA add other.txt
out=$($bc $bcA -m "Andy 09/12: stop now" board.md); rc=$?
check "board-commit: one ok line, exit 0" '[ $rc = 0 ] && [[ $out == "board-commit ok "*" pushed (1 files)" ]]'
check "board-commit: the subject gets the Master prefix" '[ "$(git -C $bare log -1 --format=%s main)" = "Master: Andy 09/12: stop now" ]'
# (the pull's --autostash puts other changes back unstaged: they stay in the working tree, never in master's commit)
check "board-commit: a path it was not given stays out of the commit (change kept)" '[ "$(cat $bcA/other.txt)" = y ] && ! git -C $bare show --stat main | grep -q other.txt'
gA checkout -q -- other.txt; gA reset -q
printf 'board 3\n' > $bcA/board.md; out=$($bc $bcA -m "Master: board" board.md)
check "board-commit: a Master subject is not prefixed twice" '[ "$(git -C $bare log -1 --format=%s main)" = "Master: board" ]'
# the watch never wakes for a board-commit
$w probe-bc --repo $bare --once >/dev/null; printf 'board 4\n' > $bcA/board.md; $bc $bcA -m "Andy 10/12: resume" board.md >/dev/null
out=$($w probe-bc --repo $bare --once); check "watch: a board-commit titled 'Andy …' wakes nothing" '[ -z "$out" ]'
# origin moved (the other machine pushed): append-only file with merge=union → both lines kept, push ok
gB pull -q; printf '{"n":1}\n' >> $bcB/cost.jsonl; gB commit -q -am "R-5 x: review cost"; gB push -q 2>/dev/null
printf '{"n":2}\n' >> $bcA/cost.jsonl; out=$($bc $bcA -m "review cost log" cost.jsonl); rc=$?
check "board-commit: origin moved, union file → rebased and pushed, both lines kept" '[ $rc = 0 ] && [[ $out == "board-commit ok "* ]] && git -C $bare show main:cost.jsonl | grep -q "\"n\":1" && git -C $bare show main:cost.jsonl | grep -q "\"n\":2"'
# a real conflict: aborted, reported, exit 1, the checkout is not left mid-rebase
gB pull -q; printf 'board B\n' > $bcB/board.md; gB commit -q -am "R-6 y: board"; gB push -q 2>/dev/null
printf 'board A\n' > $bcA/board.md; out=$($bc $bcA -m "board" board.md); rc=$?
check "board-commit: a rebase conflict → FAIL rebase naming the file, exit 1" '[ $rc = 1 ] && [[ $out == "board-commit FAIL rebase: conflict in board.md"* ]]'
check "board-commit: after a conflict the checkout is not mid-rebase" '[ ! -d $bcA/.git/rebase-merge ] && [ ! -d $bcA/.git/rebase-apply ]'
gA fetch -q; gA reset -q --hard origin/main
out=$($bc $bcA -m "board" board.md); check "board-commit: nothing to commit → exit 0, says so" '[ $? = 0 ] && [ "$out" = "board-commit nothing to commit (board.md)" ]'
# a held git lock is waited out
printf 'board 5\n' > $bcA/board.md; touch $bcA/.git/index.lock; (sleep 2; rm -f $bcA/.git/index.lock) &
out=$(MASTER_GIT_WAIT=1 $bc $bcA -m "board" board.md); rc=$?
check "board-commit: waits out an index.lock and succeeds" '[ $rc = 0 ] && [[ $out == "board-commit ok "* ]]'
rm $bcA/old.md; out=$($bc $bcA -m "drop old" old.md)
check "board-commit: a deleted path is committed as deleted" '[[ $out == "board-commit ok "* ]] && ! git -C $bare cat-file -e main:old.md 2>/dev/null'
# 15/12 itek ×3: "add: pathspec … did not match" for a brief already removed with git rm, or a path that is nowhere
printf 'b\n' > $bcA/brief-x.md; gA add brief-x.md; gA commit -q -m "Master: brief" brief-x.md; gA push -q 2>/dev/null; gA rm -q brief-x.md
printf 'board 5b\n' > $bcA/board.md; out=$($bc $bcA -m "drop brief" board.md brief-x.md no-such.md); rc=$?
check "board-commit: a path removed with git rm is committed, one that is nowhere is named and skipped" '[ $rc = 0 ] && [[ $out == "board-commit ok "*" pushed (2 files; not found: no-such.md)" ]] && ! git -C $bare cat-file -e main:brief-x.md 2>/dev/null'
out=$($bc $bcA -m "x" no-such.md); rc=$?; check "board-commit: only paths that are nowhere → nothing to commit, says not found" '[ $rc = 0 ] && [ "$out" = "board-commit nothing to commit (not found: no-such.md)" ]'
# 15/12 ibl: a husky pre-commit hook failed master's board commit ×3; then every call carried HUSKY=0 by hand
mkdir -p $bcA/.hk; printf '#!/bin/sh\n[ "$HUSKY" = 0 ] && exit 0\necho "husky - DEPRECATED" >&2; exit 1\n' > $bcA/.hk/pre-commit; chmod +x $bcA/.hk/pre-commit; gA config core.hooksPath .hk
printf 'board 5c\n' > $bcA/board.md; out=$($bc $bcA -m "board" board.md); rc=$?; gA config --unset core.hooksPath; rm -rf "${bcA:?}/.hk"
check "board-commit: a husky hook does not block master's own commit (HUSKY=0)" '[ $rc = 0 ] && [[ $out == "board-commit ok "* ]]'
printf 'board 6\n' > $bcA/board.md; out=$($bc $bcA -m "local" --no-push board.md)
check "board-commit --no-push commits only" '[[ $out == "board-commit ok "*" committed, not pushed (1 files)" ]]'
# secrets (27/12: a client chat held a password line, masked by hand). The fake values are put together here so this file holds none.
fk=Zz9; sh0=$(git -C $bcA rev-parse HEAD)
printf 'board 6\n- Mật khẩu: %s\n' "Abc@${fk}${fk}" > $bcA/board.md; printf 'token ghp_%s\n' "${fk}${fk}${fk}${fk}${fk}${fk}${fk}" > $bcA/new.md
out=$($bc $bcA -m "board" board.md new.md); rc=$?
check "board-commit: a secret in an added line or a new file → FAIL secret with file:line and kind" '[ $rc = 1 ] && [[ $out == "board-commit FAIL secret: "* && $out == *"board.md:2 password / token / secret value"* && $out == *"new.md:1 GitHub token"* ]]'
check "board-commit: the value is never printed; nothing staged or committed" '[[ $out != *${fk}${fk}* ]] && gA diff --cached --quiet && [ $(git -C $bcA rev-parse HEAD) = $sh0 ]'
rm -f $bcA/new.md
kinds_of() { printf '%s\n' "$1" > $bcA/probe.md; (cd $bcA && python3 -I $skill/secret-scan.py probe.md); }
for l in "-----BEGIN OPENSSH PRIVATE ""KEY-----" "key sk-ant-api03-${fk}${fk}${fk}${fk}${fk}${fk}${fk}" "xoxb-""1234567890-abcdef" "AKIA""ABCDEFGHIJKLMNOP" \
  "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.${fk}${fk}${fk}" "url https://admin:${fk}${fk}@example.com/x" "DB_PASSWORD=""12345678" "\"api_key\": \"${fk}${fk}x\"" "- **Password**: \`${fk}${fk}\`" "mk: ""0901234567" "Password: Abc""\$1234" "Mật khẩu: Abc(""123)9" "pass: ""12345678" \
  "Mật khẩu đăng nhập: ""Abc@1234" "mật khẩu mới: ""Abc@1234" "pass wifi: ""12345678" "Password for admin: ""Abc@1234" \
  "Password: Abc,""12345" "pwd: Abc;""12345" "Mật khẩu: Nguyen.""van2024" \
  "secret password: ""12345678" "api key and password: ""12345678" "secret password: Nguyen.""van2024" 'DB_PASSWORD=$DB_PASS1;API_'"TOKEN=abc12345x"; do
  out=$(kinds_of "$l"); rc=$?; check "secret-scan hits: ${l[1,14]}" '[ $rc = 1 ] && [[ $out == "probe.md:1 "* && $out != *${fk}${fk}* ]]'
done
for l in "Password: ******" "password: …" "token: read it from the env" "token = process.env.TOKEN_V2" "tokens: 150000" "tests pass: 665/665" "secret: <the value>" \
  'PASSWORD=$DB_PASS1' "https://user:***@host/x" "the password line was masked by hand" "sk-short1" "api key: see 1Password" 'password: ${DB_PASS}' 'token=$(cat tok)' "password: z.string().min(8)" "password: (empty)" \
  "  password: z.string()," "password = form.password2" "token: auth.tokenV2," 'password: ${DB_PASS};' "Password: ******," "pass rate over all runs: 99.5%" \
  "gates pass at commit: 6c4cb7b" "mk=99.9,ab=99.9;return" "mk=a9(bb(),2),cc=dd.length2;x" "mk=(.9,ee=f(g=>g.width2))"; do
  out=$(kinds_of "$l"); rc=$?; check "secret-scan passes: $l" '[ $rc = 0 ] && [ -z "$out" ]'
done
mkdir -p $bcA/.claude/master; printf '# c\nprobe.md\t^DB_PASSWORD=\n' > $bcA/.claude/master/secret-allow.tsv
kinds_of "DB_PASSWORD=""12345678" >/dev/null; check "secret-scan: an allow-list line passes its file and pattern only" '[ $? = 0 ] && ! kinds_of "PWD2 password=""12345678" >/dev/null'
rm -rf "${bcA:?}/.claude" $bcA/probe.md
printf 'DB_PASSWORD=%s\n' "12345678" > "$bcA/we\"ird.md"; out=$(cd $bcA && git add 'we"ird.md' && python3 -I $skill/secret-scan.py 'we"ird.md' 2>&1); rc=$?
check "secret-scan: a file name git quotes is not skipped in silence (exit 2)" '[ $rc = 2 ] && [[ $out != *12345678* ]]'
gA rm -qf --cached 'we"ird.md'; rm -f "$bcA/we\"ird.md"
out=$($bc $bcA -m "board token ghp_${fk}${fk}${fk}${fk}${fk}${fk}${fk}" board.md); check "board-commit: a secret in the subject fails" '[[ $out == "board-commit FAIL secret: commit subject: "* && $out != *${fk}${fk}* ]]'
out=$(cd $skill && ./board-commit.sh $bcA -m "board token ghp_${fk}${fk}${fk}${fk}${fk}${fk}${fk}" board.md 2>&1)
check "board-commit: a relative path to the script still finds the scanner" '[[ $out == "board-commit FAIL secret: commit subject: "* ]]'
gA checkout -q -- board.md
# review: a rerun after a failed push used to say "nothing to commit" while the commit sat unpushed
out=$($bc $bcA -m "board" board.md); rc=$?
check "board-commit: rerun with nothing new pushes master's earlier unpushed commit" '[ $rc = 0 ] && [[ $out == "board-commit ok "*" pushed (0 files, 1 earlier master commit(s))" ]] && [ "$(git -C $bare rev-parse main)" = "$(git -C $bcA rev-parse HEAD)" ]'
# review: someone else's unpushed local commit must not be pushed under master's name
printf 'other work\n' > $bcA/other.txt; gA commit -q -m "R-9 someone: local work" other.txt; hd=$(git -C $bcA rev-parse HEAD)
printf 'board 8\n' > $bcA/board.md; out=$($bc $bcA -m "board" board.md); rc=$?
check "board-commit: refuses when the branch holds another author's unpushed commit, commits nothing" '[ $rc = 1 ] && [[ $out == "board-commit FAIL push: main holds unpushed commits not made by master: "*"R-9 someone: local work"* ]] && [ "$(git -C $bcA rev-parse HEAD)" = $hd ] && ! git -C $bare log main | grep -q "R-9 someone"'
gA reset -q --hard origin/main
# review 2: a foreign subject that merely starts with the prefix letters ("Masterplan") is still foreign
printf 'plan\n' > $bcA/plan.txt; gA add plan.txt; gA commit -q -m "Masterplan: session work" plan.txt; hd=$(git -C $bcA rev-parse HEAD)
printf 'board 8b\n' > $bcA/board.md; out=$($bc $bcA -m "board" board.md); rc=$?
check "board-commit: 'Masterplan:' is not a master commit" '[ $rc = 1 ] && [[ $out == *"Masterplan: session work"* ]] && [ "$(git -C $bcA rev-parse HEAD)" = $hd ]'
gA reset -q --hard origin/main
# review: an autostash that conflicts left a UU file + stash@{0} and still printed "ok … pushed"
gB pull -q; printf 'B side\n' > $bcB/other.txt; gB commit -q -am "R-7 z: other"; gB push -q 2>/dev/null
printf 'A side, uncommitted\n' > $bcA/other.txt; printf 'board 9\n' > $bcA/board.md
out=$($bc $bcA -m "board" board.md); rc=$?
check "board-commit: an autostash conflict → FAIL naming the file and the stash, nothing pushed" '[ $rc = 1 ] && [[ $out == "board-commit FAIL autostash: conflict in other.txt"*"stash@{0}"* ]] && ! git -C $bare log -1 --format=%s main | grep -q "^Master: board$"'
gA checkout -q -- . 2>/dev/null; gA reset -q --hard origin/main; gA stash drop -q 2>/dev/null
# review: an option with no value looped forever ("shift count must be <= $#")
out=$(timeout 5 $bc $bcA board.md -m 2>&1); rc=$?; check "board-commit: -m with no value → usage, exit 2 (no loop)" '[ $rc = 2 ] && [[ $out == usage:* ]]'
gA checkout -q -b no-up; printf 'board 7\n' > $bcA/board.md; out=$($bc $bcA -m "x" board.md); rc=$?
check "board-commit: no upstream → FAIL push, exit 1" '[ $rc = 1 ] && [[ $out == "board-commit FAIL push: branch no-up has no upstream"* ]]'
unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

# since.sh ("từ đêm qua đã làm gì"): items from main's subjects, master's bookkeeping apart, board rows, open tracker files
sr=$tmp/since-r; git init -q -b main $sr; gs() { git -C $sr -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$1"; }
GIT_COMMITTER_DATE="2026-12-01T10:00:00" GIT_AUTHOR_DATE="2026-12-01T10:00:00" gs "R-0 old-item: before the window"
gs "R-1 item-a: first"; gs "R-1 item-a: second"; gs "deploy-9: web live"; gs "Master: Andy 11/12: board"; gs "Master: item-a accepted"; gs "fix a typo"
git -C $sr checkout -q -b side; gs "R-2 side-item: not on main"; git -C $sr checkout -q main
printf '## Sessions\n| Session | Item |\n|---|---|\n| s1 | item-b |\n| s2 | item-c |\n\n## Queued\n| P | Item |\n|---|---|\n| P2 | q1 |\n\n## Waiting\n| Who | What |\n|---|---|\n' > $tmp/since-board.md
printf '| Received | From | File | What | Status |\n|---|---|---|---|---|\n| 11/12 | Tiến | CHECK001.xlsx | FP job | done abc123 |\n| 11/12 | Tiến | CHECK002.xlsx | FP job | in work item-a |\n| 11/12 | Lịch | prices.xlsx | prices | new |\n' > $tmp/since-tracker.md
out=$($skill/since.sh $sr "2026-12-05" --board $tmp/since-board.md --tracker $tmp/since-tracker.md); rc=$?
check "since: header counts commits, items, master's" '[ $rc = 0 ] && [[ ${${(f)out}[1]} == "since 2026-12-05 · main @"*": 6 commits, 2 items, 2 by master" ]]'
check "since: one line per item, newest first, ids kept" '[[ $out == *"- deploy-9 (-, 1 commits, last "*"): web live"*"- item-a (R-1, 2 commits, last "*"): second"* ]]'
check "since: commits outside the window or off main are left out" '[[ $out != *old-item* ]] && [[ $out != *side-item* ]]'
check "since: an unparsed subject is counted as other" '[[ $out == *"- other: 1 commits (fix a typo)"* ]]'
check "since: master lists only accept / land / deploy lines" '[[ $out == *"master: "*" Master: item-a accepted"* ]] && [[ $out != *"Andy 11/12: board"* ]]'
check "since: board rows" '[[ $out == *"board: sessions 2 (s1, s2) · queued 1 · waiting 0"* ]]'
check "since: tracker open files" '[[ $out == *"tracker: 3 files, 2 open — CHECK002.xlsx (in work item-a); prices.xlsx (new)"* ]]'
out=$($skill/since.sh 2>&1); rc=$?; check "since no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
# review: "… live" never matched (\> is literal in macOS awk); item lines uncapped; the "—" placeholder row counted as a session
gs "Master: web live"; printf '| — | nothing | \n' >> $tmp/since-board.md; sed -i "" 's/^| s2 | item-c |$/| — | placeholder |/' $tmp/since-board.md
out=$(MASTER_SINCE_ITEMS=1 $skill/since.sh $sr "2026-12-05" --board $tmp/since-board.md)
check "since: a master '… live' line is listed" '[[ $out == *"master: "*" Master: web live"* ]]'
check "since: items capped, the rest named in one line" '[[ $out == *"- deploy-9 ("* ]] && [[ $out != *"- item-a ("* ]] && [[ $out == *"- +1 more items: item-a"* ]]'
check "since: a — placeholder row is not counted" '[[ $out == *"board: sessions 1 (s1) · queued 1"* ]]'
# statusline.sh (review: untracked, yet the 90 % weekly stop on both Macs reads its file): saves the JSON, prints the usage
sh_home=$tmp/sl-home; mkdir -p $sh_home
out=$(echo '{"model":{"display_name":"Opus"},"rate_limits":{"seven_day":{"used_percentage":41.6},"five_hour":{"used_percentage":7}}}' | HOME=$sh_home $skill/statusline.sh)
check "statusline: prints model and usage, saves statusline-last.json" '[ "$out" = "Opus · 5h 7% · week 42%" ] && grep -q seven_day $sh_home/.claude/master/statusline-last.json'
# review: the split contradicted itself in two places
grep -q 'diff <old>..<new> -- SKILL.md role ref' $skill/role/lead-site.md; check "role/lead-site.md: a site re-reads SKILL.md, role and ref after a skill pull" '[ $? = 0 ]'
grep -q 'one written exception' $skill/role/site.md && grep -q 'One exception: role/site.md' $skill/SKILL.md; check "the site-status hand push / worktree remove is written down as the one exception" '[ $? = 0 ]'

# worktree-done.sh (review 08-12/12: 19 landed worktrees left, disk 8 GB; `git worktree remove` deletes ignored files silently)
wd=$skill/worktree-done.sh; wrp=$tmp/wd-r; git init -q -b main $wrp
gw() { git -C $1 -c user.email=t@t -c user.name=t "${@:2}"; }
printf 'node_modules/\nwork/\n' > $wrp/.gitignore; gw $wrp add -A; gw $wrp commit -q -m base
gw $wrp worktree add -q $tmp/wd-landed -b landed; gw $tmp/wd-landed commit -q --allow-empty -m "R-1 landed: x"; gw $wrp merge -q --ff-only landed
mkdir -p $tmp/wd-landed/node_modules/m; touch $tmp/wd-landed/node_modules/m/i.js
out=$($wd $tmp/wd-landed); rc=$?
check "worktree-done: a landed, clean worktree (only node_modules ignored) is removed" '[ $rc = 0 ] && [ "$out" = "removed ${tmp:A}/wd-landed" ] && [ ! -d $tmp/wd-landed ]'
gw $wrp worktree add -q $tmp/wd-rel -b rel; gw $tmp/wd-rel commit -q --allow-empty -m "R-9 rel: x"; gw $wrp merge -q --ff-only rel
printf '.work/\nxcuserdata/\n' >> $wrp/.git/info/exclude; mkdir -p $tmp/wd-rel/tools/release/.work/a $tmp/wd-rel/A.xcodeproj/xcuserdata
touch $tmp/wd-rel/tools/release/.work/a/x.ipa $tmp/wd-rel/A.xcodeproj/xcuserdata/u.plist
out=$($wd $tmp/wd-rel); check "worktree-done: a release .work folder and xcuserdata are disposable (16/12: 11 refusals, 7 hand rm -rf)" '[ "$out" = "removed ${tmp:A}/wd-rel" ]'
gw $wrp worktree add -q $tmp/wd-dd -b dd; gw $tmp/wd-dd commit -q --allow-empty -m "R-9 dd: x"; gw $wrp merge -q --ff-only dd
printf 'dist-demo/\n.wrangler/\nfitting-pictures/\nfp-pictures/\nviewer3d/\n' >> $wrp/.git/info/exclude
mkdir -p $tmp/wd-dd/web/app/dist-demo $tmp/wd-dd/.wrangler/state $tmp/wd-dd/web/public/fitting-pictures $tmp/wd-dd/fp-pictures $tmp/wd-dd/web/public/viewer3d
touch $tmp/wd-dd/web/app/dist-demo/i.js $tmp/wd-dd/.wrangler/state/d $tmp/wd-dd/web/public/fitting-pictures/a.png $tmp/wd-dd/fp-pictures/b.png $tmp/wd-dd/web/public/viewer3d/v.js
out=$($wd $tmp/wd-dd); check "worktree-done: dist-demo, .wrangler, fitting-pictures, fp-pictures, viewer3d are disposable (19/12 disk full: 17 kept)" '[ "$out" = "removed ${tmp:A}/wd-dd" ]'
gw $wrp worktree add -q $tmp/wd-open -b open; gw $tmp/wd-open commit -q --allow-empty -m "R-2 open: wip"
out=$($wd $tmp/wd-open); rc=$?; check "worktree-done: work not in main → kept, exit 3" '[ $rc = 3 ] && [[ $out == "kept ${tmp:A}/wd-open: not in main"* ]] && [ -d $tmp/wd-open ]'
gw $wrp worktree add -q $tmp/wd-ign -b ign; mkdir -p $tmp/wd-ign/work/dw70; touch $tmp/wd-ign/work/dw70/input.dxf
out=$($wd $tmp/wd-ign); rc=$?; check "worktree-done: ignored test inputs keep the worktree (03/12 loss)" '[ $rc = 3 ] && [[ $out == *"ignored files kept: work"* ]] && [ -f $tmp/wd-ign/work/dw70/input.dxf ]'
gw $wrp worktree add -q $tmp/wd-dirty -b dirty; touch $tmp/wd-dirty/new.txt
out=$($wd $tmp/wd-dirty); check "worktree-done: an untracked file keeps the worktree" '[[ $out == *"uncommitted or untracked files" ]]'
gw $wrp worktree add -q $tmp/wd-busy -b busy; (cd $tmp/wd-busy && exec -a "probe-wdbusy-$$" sleep 30) & wdp=$!; sleep 1
out=$($wd $tmp/wd-busy); check "worktree-done: a live process in it keeps the worktree" '[[ $out == *"a live process works in it" ]]'
kill $wdp 2>/dev/null; wait $wdp 2>/dev/null
out=$($wd $wrp); check "worktree-done: never the main checkout" '[[ $out == *": main checkout" ]] && [ -d $wrp/.git ]'
# a landed worktree with a commit of its own (the sweep's only removable kind)
gw $wrp worktree add -q $tmp/wd-land2 -b land2; gw $tmp/wd-land2 commit -q --allow-empty -m "R-3 land2: x"; gw $wrp merge -q --ff-only land2
out=$($wd --sweep $wrp --dry); check "worktree-done --sweep: a worktree younger than 2 h is kept" '[[ $out == "worktrees to remove 0, kept 5 ("*"wd-land2: younger than 2 h"* ]]'
export MASTER_WT_MIN_AGE_H=0
out=$($wd --sweep $wrp --dry); check "worktree-done --sweep --dry removes nothing" '[[ $out == "worktrees to remove 1, kept 4 ("* ]] && [ -d $tmp/wd-land2 ]'
out=$($wd --sweep $wrp)
check "worktree-done --sweep: removes the landed one with own commits, names the kept ones" '[[ $out == "worktrees removed 1, kept 4 ("*"wd-open: not in main"* ]] && [ ! -d $tmp/wd-land2 ] && [ -d $tmp/wd-open ]'
check "worktree-done --sweep: a clean worktree with no commits of its own (HEAD = main) is kept (review)" '[[ $out == *"wd-busy: no commits of its own"* ]] && [ -d $tmp/wd-busy ]'
unset MASTER_WT_MIN_AGE_H
# review: an option with no value looped forever ("shift count must be <= $#")
for mc in "$wd --sweep" "$wd $wrp --main" "$skill/since.sh $wrp today --board" "$skill/watch.sh probe-x --repo" "$skill/watch.sh probe-x --tick-min"; do
  out=$(timeout 5 zsh -c "$mc" 2>&1); rc=$?; check "missing option value → usage, exit 2: ${mc#$skill/}" '[ $rc = 2 ] && [[ $out == usage:* ]]'
done

# pmlog.sh: the time comes from the clock; every bad row is listed; unknown lists and caller times are refused.
pf=$tmp/pm-log.json; printf '{"_about":"x","bounces":[{"at":"2026-12-04 21:2x","what":"a"},{"at":"2026-12-05 00:4x","what":"b"}],"escapeReviews":[{"key":"k","verdict":"escape"}]}' > $pf
out=$($skill/pmlog.sh check $pf); rc=$?; check "pmlog check lists every bad row" '[ $rc = 1 ] && [ $(echo "$out" | grep -c "^BAD bounces") = 2 ]'
out=$($skill/pmlog.sh add $pf bounces what="x" id=R-1); check "pmlog add stamps the time" '[[ $out == "added bounces[2] "2???-??-??" "??:?? ]] && grep -q "\"id\": \"R-1\"" $pf'
out=$($skill/pmlog.sh add $pf bouncs what=x); rc=$?; check "pmlog refuses an unknown list" '[ $rc = 1 ] && [[ $out == "BAD bouncs: no such list"* ]]'
out=$($skill/pmlog.sh add $pf bounces what=x at=2026-12-08); rc=$?; check "pmlog refuses a caller's time" '[ $rc = 2 ]'

# gates.sh + done-check.sh on a tiny repo: the map picks suites by changed path; a receipt binds the exact tree.
gr=$(mktemp -d); git -C $gr init -q -b main; gc() { git -C $gr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
echo a > $gr/README.md; git -C $gr add -A; gc base; git -C $gr checkout -q -b item-g
mkdir -p $gr/web $gr/ios; echo 1 > $gr/web/a.ts; git -C $gr add -A; gc "R-9 item-g: web"
gm=$tmp/gates.tsv; printf '# map\nweb/*\ttrue web-suite\nios/*\tfalse ios-suite\n' > $gm; gb=$(mktemp -d)
out=$($skill/gates.sh run $gr item-g --map $gm --out $gb --no-heavy); check "gates run: only the suites the change needs" '[[ $out == "gates ok item-g @"*" (1 commands)"* ]]'
hd=$(git -C $gr rev-parse HEAD)
out=$($skill/gates.sh verify $gb/item-g.gates.json $gr $hd --map $gm); check "gates verify: same tree passes" '[[ $out == "gates verified item-g @"* ]]'
echo 2 > $gr/ios/b.swift; git -C $gr add -A; gc "R-9 item-g: ios"; hd2=$(git -C $gr rev-parse HEAD)
out=$($skill/gates.sh verify $gb/item-g.gates.json $gr $hd2 --map $gm); rc=$?
check "gates verify: a later commit needs a new run, and the new suite" '[ $rc = 1 ] && [[ $out == *"another tree"* ]] && [[ $out == *"gate not run: false ios-suite"* ]]'
out=$($skill/gates.sh run $gr item-g --map $gm --out $gb --no-heavy); rc=$?; check "gates run: a failing suite → FAIL" '[ $rc = 1 ] && [[ $out == "gates FAIL item-g: false ios-suite exit 1"* ]]'
echo x >> $gr/web/a.ts; out=$($skill/gates.sh run $gr item-g --map $gm --out $gb --no-heavy); rc=$?; check "gates run: refuses uncommitted changes" '[ $rc = 1 ] && [[ $out == *"uncommitted"* ]]'
git -C $gr checkout -q -- web/a.ts
printf '# Brief\nFiles: web/*, ios/*\n' > $gb/2026-12-08-item-g.md
printf '<!-- review · verdict ok -->\n' > $gb/item-g.review.md; touch -t 202001010000 $gb/item-g.review.md
printf 'commit x\nevidence: README.md\n' > $gb/item-g.done.md
out=$($skill/done-check.sh $gr item-g $hd2 --briefs $gb); rc=$?
check "done-check: commits after the review fail" '[ $rc = 1 ] && [[ $out == *"changed after the review"*"web/a.ts"* ]]'
touch $gb/item-g.review.md; out=$($skill/done-check.sh $gr item-g $hd2 --briefs $gb); check "done-check: all in order → ok" '[[ $out == "done-check ok item-g @"* ]]'
printf '# Brief\nFiles: web/*\n' > $gb/2026-12-08-item-g.md; out=$($skill/done-check.sh $gr item-g $hd2 --briefs $gb); rc=$?
check "done-check: a file outside the brief's Files: fails" '[ $rc = 1 ] && [[ $out == *"outside the brief"*"ios/b.swift"* ]]'
printf '# Brief\nFiles: web/*, ios/*\n' > $gb/2026-12-08-item-g.md; printf 'commit x\n' > $gb/item-g.done.md
out=$($skill/done-check.sh $gr item-g $hd2 --briefs $gb); rc=$?; check "done-check: a done file without evidence fails" '[ $rc = 1 ] && [[ $out == *"no \"evidence:"* ]]'
printf 'evidence: README.md\n' > $gb/item-g.done.md; printf 'web/*\ttrue web-suite\n' > $gm
out=$($skill/done-check.sh $gr item-g $hd2 --briefs $gb --map $gm); rc=$?; check "done-check --map: a receipt with a failed gate fails" '[ $rc = 1 ] && [[ $out == *"gate failed: false ios-suite exit 1"* ]]'
rm -rf $wr $gr $gb

# gates.sh reuse (brief 2026-12-25-skill-test-rules): a pass is reused only for the same command on the same committed content.
kr=$(mktemp -d); git -C $kr init -q -b main; kc() { git -C $kr add -A; git -C $kr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
mkdir -p $kr/docs; echo a > $kr/docs/n.md; echo '{}' > $kr/cfg.json; kc base; git -C $kr checkout -q -b it
mkdir -p $kr/engine $kr/fixtures $kr/app; echo 1 > $kr/engine/a.ts; echo t > $kr/engine/a.test.ts; echo f > $kr/fixtures/f.json
echo l > $kr/app/package-lock.json; kc "it: work"
kb=$(mktemp -d); km=$kb/map.tsv; cnt=$kb/count; rcf=$kb/rc; echo 0 > $rcf; : > $cnt
kcmd="echo x >> $cnt; exit \$(cat $rcf)"
printf 'engine/*\t%s\tengine fixtures\n' $kcmd > $km
kg() { out=$($skill/gates.sh run $kr it --map $km --out $kb --no-heavy "$@"); rc=$?; }
n() { wc -l < $cnt | tr -d ' '; }
ran() { local b=$(n); kg "$@"; [ $(n) = $((b+1)) ] && [[ $out != *reused* ]]; }
reused() { local b=$(n); kg "$@"; [ $(n) = $b ] && [ $rc = 0 ] && [[ $out == "gates ok it @"*"1 reused"* ]]; }
check "reuse: the first run runs" 'ran'
check "reuse: same content → reused" 'reused'
check "reuse: the receipt names its source run" 'grep -q "reused from it @[0-9a-f]\{8\}, 2" $kb/it.gates.json'
out=$($skill/gates.sh verify $kb/it.gates.json $kr $(git -C $kr rev-parse HEAD) --map $km); check "reuse: verify accepts and prints the reused line" '[[ $out == *"reused from it @"* ]] && [[ $out == *"gates verified it @"* ]]'
echo b > $kr/docs/n.md; kc "it: docs"; check "reuse: a commit outside the dependencies → reused" 'reused'
echo 2 > $kr/engine/a.ts; kc "it: dep"; check "reuse: one byte in a dependency → runs" 'ran'
echo u > $kr/engine/a.test.ts; kc "it: test"; check "reuse: a changed test → runs" 'ran'
echo g > $kr/fixtures/f.json; kc "it: fixture"; check "reuse: a changed fixture → runs" 'ran'
echo m > $kr/app/package-lock.json; kc "it: lock"; check "reuse: a changed lockfile outside the dependencies → runs" 'ran'
echo '{"a":1}' > $kr/cfg.json; kc "it: config"; check "reuse: a changed root config → runs" 'ran'
check "reuse: --fresh runs" 'ran --fresh'
echo dirty >> $kr/engine/a.ts; b=$(n); kg; check "reuse: dirty tree → refused" '[ $rc = 1 ] && [[ $out == *uncommitted* ]] && [ $(n) = $b ]'
git -C $kr checkout -q -- engine/a.ts
git -C $kr config status.showUntrackedFiles no; echo z > $kr/engine/new.test.ts; kg
check "reuse: an untracked file is dirty even when git hides it" '[ $rc = 1 ] && [[ $out == *uncommitted* ]]'
rm $kr/engine/new.test.ts; git -C $kr config --unset status.showUntrackedFiles
git -C $kr update-index --assume-unchanged engine/a.ts; check "reuse: assume-unchanged files → runs" 'ran'
git -C $kr update-index --no-assume-unchanged engine/a.ts
echo 1 > $rcf; kg --fresh; check "reuse: a failure with --fresh" '[ $rc = 1 ]'
echo 0 > $rcf; check "reuse: a failure removes the earlier pass" 'ran'
echo 3 > $kr/engine/a.ts; kc "it: dep 3"; echo 1 > $rcf; kg
check "reuse: a failed run is never reused" 'ran && [ $rc = 1 ] && [[ $out == "gates FAIL it:"* ]]'
echo 0 > $rcf; kg; check "reuse: green again after the failure" 'reused'
# one suite red, one green: the next run repeats the red one only, on the same head and after its fix (brief suite-cap, point 4)
g2=$kb/green; : > $g2; mkdir -p $kr/web; echo 1 > $kr/web/w.ts; kc "it: web"
printf 'engine/*\t%s\tengine\nweb/*\techo x >> %s\tweb\n' $kcmd $g2 > $km; echo 1 > $rcf; kg
two() { print -r -- "$(n) $(wc -l < $g2 | tr -d " ")"; }; b=$(n)
check "reuse: one red, one green: both ran" '[ $rc = 1 ] && [ "$(two)" = "$b 1" ]'
kg; check "reuse: one red, one green: the next run repeats the red one only" '[ $rc = 1 ] && [ "$(two)" = "$((b+1)) 1" ]'
echo 0 > $rcf; echo 9 > $kr/engine/a.ts; kc "it: the fix"; kg
check "reuse: after the fix of the red one, the green one is not run again" '[ $rc = 0 ] && [[ $out == *"2 commands, 1 reused"* ]] && [ "$(two)" = "$((b+2)) 1" ]'
printf 'engine/*\t%s\tengine fixtures\n' $kcmd > $km; kg
for f in $tmp/gates-cache/*(N.); do python3 -I -c 'import sys;p=sys.argv[1];a=open(p).read().split("\t");a[0]=str(int(a[0])-8*86400);open(p,"w").write("\t".join(a))' $f; done
check "reuse: a receipt older than 7 days → runs" 'ran'
mkdir -p $kb/bin; printf '#!/bin/sh\necho v0.0.1\n' > $kb/bin/node; chmod +x $kb/bin/node
op=$PATH; PATH=$kb/bin:$PATH; check "reuse: another node version → runs" 'ran'; PATH=$op
printf 'engine/*\t%s\n' $kcmd > $km; kg; check "reuse: a map without third column runs every time" 'ran'
printf 'engine/*\t%s\nnone/*\ttrue\t-\n' $kcmd > $km; kg; check "reuse: a row without deps in a 3-column map → whole tree" 'reused'
echo c > $kr/docs/n.md; kc "it: docs 2"; check "reuse: whole tree: a docs commit → runs" 'ran'
printf 'engine/*\t%s\t-\n' $kcmd > $km; kg; check "reuse: deps \"-\" → never reused" 'ran'
printf 'engine/*\t%s\tengine nope\n' $kcmd > $km; kg; check "reuse: a dependency path that does not exist → runs" 'ran'
printf 'engine/*\t%s\tengine/*\n' $kcmd > $km; kg; check "reuse: a glob as dependency → runs" 'ran'
# "!path" takes a folder out of a dep (30/12 ledger-own-gate: a ledger line under fixtures/ made the whole engine suite run again)
mkdir -p $kr/fixtures/req $kr/fixtures/req2; echo 1 > $kr/fixtures/req/l.json; echo 1 > $kr/fixtures/req2/l.json; kc "it: ledger"
printf 'engine/*\t%s\tengine fixtures !fixtures/req\n' $kcmd > $km; kg
echo 2 > $kr/fixtures/req/l.json; kc "it: ledger 2"; check "reuse: a change under an excluded path → reused" 'reused'
echo 2 > $kr/fixtures/req2/l.json; kc "it: beside"; check "reuse: a folder whose name only starts like the excluded one → runs" 'ran'
echo h > $kr/fixtures/f.json; kc "it: fixture 2"; check "reuse: another file in the dep that has an exclusion → runs" 'ran'
echo n > $kr/fixtures/new.json; kc "it: new"; check "reuse: a new file beside the exclusion → runs" 'ran'
echo 4 > $kr/engine/a.ts; kc "it: dep 4"; check "reuse: a second dep next to an exclusion → runs" 'ran'
printf 'engine/*\t%s\tengine !fixtures/req\n' $kcmd > $km; kg; check "reuse: an exclusion no dep holds → runs every time" 'ran'
printf 'engine/*\t%s\tengine fixtures !\n' $kcmd > $km; kg; check "reuse: an empty exclusion → runs every time" 'ran'
printf 'engine/*\techo y >> engine/a.ts\tengine\n' > $km; kg; git -C $kr checkout -q -- engine/a.ts
kg; check "reuse: a command that changes the tree is not cached" '[ $rc = 0 ] && [[ $out != *reused* ]]'
git -C $kr checkout -q -- engine/a.ts
printf 'engine/*\ttrue eng\tengine\n' > $km; kg; kg
printf 'commit x\nevidence: none (test)\n' > $kb/it.done.md; printf '# B\nFiles: *\n' > $kb/2026-12-25-it.md; printf '<!-- review · verdict ok -->\n' > $kb/it.review.md
out=$($skill/done-check.sh $kr it $(git -C $kr rev-parse HEAD) --briefs $kb --map $km 2>&1); check "reuse: done-check accepts and prints the reused line" '[[ $out == "done-check ok it @"*"reused from it @"* ]]'
# the launcher keeps the master's Claude account (config dir): set → passed on after the CLAUDE* unset, not set → not invented
cl=$(mktemp -d); mkdir $cl/bin; printf '#!/bin/sh\nexit 0\n' > $cl/bin/open; chmod +x $cl/bin/open
cfg_open() { MASTER_STATE_DIR=$cl MASTER_SCREEN=/usr/bin/true MASTER_OPEN=$cl/bin/open MASTER_START_WAIT=1 MASTER_SHARED_REPO=1 MASTER_PERF="90 50 4000" "$@" $skill/open-session.sh probe-cfg-$$ sonnet briefs/x.md $cl probe-master >/dev/null 2>&1; }
cfg_open env CLAUDE_CONFIG_DIR="$cl/acc two"
check "launcher: CLAUDE_CONFIG_DIR is passed on after the unset" '[ "$(sed -n "/^unset -m/,\$p" $cl/launch-probe-cfg-$$.sh | grep -c "^export CLAUDE_CONFIG_DIR=")" = 1 ] && [ "$(eval "$(grep "^export CLAUDE_CONFIG_DIR=" $cl/launch-probe-cfg-$$.sh)"; print -r -- $CLAUDE_CONFIG_DIR)" = "$cl/acc two" ]'
cfg_open env -u CLAUDE_CONFIG_DIR
check "launcher: no CLAUDE_CONFIG_DIR → none invented" '[ -f $cl/launch-probe-cfg-$$.sh ] && ! grep -q "CLAUDE_CONFIG_DIR=" $cl/launch-probe-cfg-$$.sh'
check "launcher: the config dir used is logged, path only" 'grep -q "	opened-config	probe-cfg-$$	$cl/acc two$" $cl/perf/events.log && grep -q "	opened-config	probe-cfg-$$	default$" $cl/perf/events.log'
rm -rf "${cl:?}"
check "reuse: gates writes gate-reused events" 'grep -q "	gate-reused	" $tmp/perf/events.log'
rm -rf $kr $kb

# gates.sh cloud runner (30/12 cloud-tests): a command counts from the runner only with a verdict for this very tree.
cr=$(mktemp -d); cb=$(mktemp -d); cc=$cb/count; cmode=$cb/mode; cm=$cb/map.tsv; : > $cc
git -C $cr init -q -b main; cg() { git -C $cr add -A; git -C $cr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
mkdir -p $cr/tools; cat > $cr/tools/cloud.sh <<EOF
#!/bin/zsh
mode=\$(cat $cmode)
if [ \$1 = --open ]; then case \$mode in leftopen) echo 105 ;; noopen) ;; openfail) echo 0; exit 1 ;; *) echo 0 ;; esac; exit 0; fi
if [ \$1 = --covers ]; then [ \$mode = coverhang ] && exec sleep 30; grep big \$2; exit 0; fi
tree=\$(git rev-parse 'HEAD^{tree}'); n=0; rc=0; names='[]'; run_id=r1
case \$mode in
  dirties) echo z >> a.ts ;;
  norun) run_id= ;;
  silent) echo "cloud-tests: no answer from the cloud"; exit 75 ;;
  wrongtree) tree=0000 ;;
  turn) echo "parent \$MASTER_CLOUD_PARENT" > $cb/env; until [ -f \$MASTER_CLOUD_TURN ]; do sleep 0.1; done; echo turn >> $cc ;;
  hang) exec sleep 30 ;;
  badjson) echo '{"tree": ' > \$5; exit 0 ;;
  red) rc=1; names='["FAIL a.test.ts > breaks"]' ;;
  named) names='["FAIL a.test.ts > breaks"]' ;;
esac
command=\$(head -n 1 \$3)
[ \$mode = partial ] && command=\$(tail -n 1 \$3)
print -r -- "{\\"run\\": \\"\$run_id\\",\\"tree\\": \\"\$tree\\", \\"commands\\": [{\\"command\\": \\"\$command\\", \\"exit\\": \$rc, \\"seconds\\": 7, \\"failed\\": \$names}]}" > \$5
exit \$rc
EOF
chmod +x $cr/tools/cloud.sh; echo a > $cr/README.md; cg base; git -C $cr checkout -q -b it; echo 1 > $cr/a.ts; cg work
c1="echo big1 >> $cc"; c2="echo big2 >> $cc"; c3="echo small >> $cc"
printf '# cloud: tools/cloud.sh\n*\t%s\n*\t%s\n*\t%s\n' $c1 $c2 $c3 > $cm
cl_run() { echo $1 > $cmode; : > $cc; shift; out=$($skill/gates.sh run $cr it --map $cm --out $cb --no-heavy "$@"); rc=$?; }
ran_here() { [ "$(tr '\n' ' ' < $cc)" = "$1" ]; }
printf '# cloud: tools/cloud.sh\n*\t%s\n*\t%s\n' $c1 $c3 > $cm
cl_run ok; check "cloud: a verdict stands, the rest runs here" '[ $rc = 0 ] && ran_here "small " && [[ $out == "gates ok it @"*"1 in the cloud"* ]]'
check "cloud: the receipt names the run" 'grep -q "\"cloud\": \"r1\"" $cb/it.gates.json'
out=$($skill/gates.sh verify $cb/it.gates.json $cr $(git -C $cr rev-parse HEAD) --map $cm); check "cloud: verify accepts the receipt and names the run" '[[ $out == *"cloud: $c1 — run r1"*"gates verified it @"* ]]'
cl_run red; check "cloud: a red verdict fails the gate with the names" '[ $rc = 1 ] && ran_here "small " && [[ $out == "gates FAIL it: $c1 exit 1"* ]] && [[ $out == *"red (cloud run r1)"*"a.test.ts > breaks"* ]] && grep -q "a.test.ts > breaks" $cb/it.gates.json'
cl_run silent; check "cloud: no answer → runs here, said in one line" '[ $rc = 0 ] && ran_here "small big1 " && [[ $out == *"cloud gave no answer for 1 command(s) (cloud-tests: no answer from the cloud): run here"* ]] && ! grep -q "\"cloud\"" $cb/it.gates.json'
cl_run wrongtree; check "cloud: a verdict for another tree does not count" '[ $rc = 0 ] && ran_here "small big1 "'
printf '# cloud: tools/cloud.sh\n*\t%s\n*\t%s\n*\t%s\n' $c1 $c2 $c3 > $cm
cl_run partial; check "cloud: only the command without a verdict runs here" '[ $rc = 0 ] && ran_here "small big1 " && [[ $out == *"1 in the cloud"* ]]'
printf '# cloud: tools/cloud.sh\n*\t%s\n*\t%s\n' $c1 $c3 > $cm
cl_run turn; check "cloud: the runner's turn for heavy work comes after the commands here" '[ $rc = 0 ] && ran_here "small turn " && grep -Eq "^parent [0-9]+$" $cb/env'
t0=$(date +%s); MASTER_CLOUD_WAIT=2 cl_run hang; check "cloud: a runner that does not answer in time is stopped, the command runs here" '[ $rc = 0 ] && ran_here "small big1 " && [[ $out == *"gave no answer in 2s: stopped"* ]] && (( $(date +%s) - t0 < 25 ))'
t0=$(date +%s); MASTER_CLOUD_COVERS_WAIT=1 cl_run coverhang; check "cloud: a hanging --covers is stopped, all runs here" '[ $rc = 0 ] && ran_here "big1 small " && (( $(date +%s) - t0 < 25 ))'
for mo in leftopen noopen openfail; do   # 30/12: 105 finished sessions stayed in Andy's sidebar
  cl_run $mo; check "cloud: $mo (sessions left open, or it cannot say) → nothing goes there, said" '[ $rc = 0 ] && ran_here "big1 small " && [[ $out == *"--open"*"all commands run here"* ]]'
done
cl_run badjson; check "cloud: a broken result file does not count" '[ $rc = 0 ] && ran_here "small big1 "'
printf '# cloud: tools/cloud.sh\n*\t%s\n*\t%s\n*\t%s\n' $c1 $c2 $c3 > $cm
cl_run ok --no-cloud; check "cloud: --no-cloud keeps everything here" '[ $rc = 0 ] && ran_here "big1 big2 small "'
printf '# cloud: ../elsewhere.sh\n*\t%s\n' $c1 > $cm
cl_run ok; check "cloud: a runner outside the repo is not run" '[ $rc = 0 ] && ran_here "big1 " && [[ $out == *"not an executable file in the repo"* ]]'

# A cloud pass is kept for reuse under the local key (30/12: a docs-only merge after a green cloud run paid a whole new run).
# "silent" = the runner would say "no answer" if it were asked at all, and the command would then run here.
passes() { print -r -- $tmp/gates-cache/*.cloud(N) | wc -w | tr -d ' '; }
forget() { rm -f $tmp/gates-cache/*(N); }
seed() { forget; cl_run ok; }
from_cloud() { [ $rc = 0 ] && ran_here "" && [[ $out == "gates ok it @"*"1 reused"* ]] && grep -q "\"reused\": \"reused from cloud run r1, it @[0-9a-f]\{8\}, 2" $cb/it.gates.json; }
runs_here() { [ $rc = 0 ] && ran_here "big1 " && [[ $out != *reused* ]]; }
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n' $c1 > $cm
seed; check "cloud reuse: a green verdict is kept" '[ $rc = 0 ] && ran_here "" && [ $(passes) = 1 ]'
cl_run silent; check "cloud reuse: same content → reused, marked with the run" 'from_cloud'
out=$($skill/gates.sh verify $cb/it.gates.json $cr $(git -C $cr rev-parse HEAD) --map $cm); check "cloud reuse: verify prints where the pass was made" '[[ $out == *"reused: $c1 — reused from cloud run r1"*"gates verified it @"* ]]'
echo n > $cr/README.md; cg "docs only"; cl_run silent; check "cloud reuse: a docs commit → still reused" 'from_cloud'
cl_run silent --fresh; check "cloud reuse: --fresh runs" 'runs_here'
seed; cl_run silent --no-cloud; check "cloud reuse: --no-cloud takes no cloud pass" 'runs_here'
seed; for f in $tmp/gates-cache/*.cloud(N); do python3 -I -c 'import sys;p=sys.argv[1];a=open(p).read().split("\t");a[0]=str(int(a[0])-8*86400);open(p,"w").write("\t".join(a))' $f; done
cl_run silent; check "cloud reuse: older than 7 days → runs" 'runs_here'
seed; printf '*\t%s\ta.ts\n' $c1 > $cm; cl_run silent; check "cloud reuse: a map without runner takes no cloud pass" 'runs_here'
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n' $c1 > $cm
seed; echo '# now keeps it local' >> $cr/tools/cloud.sh; cg "runner"; cl_run silent; check "cloud reuse: a changed runner → runs" 'runs_here'
seed; mkdir -p $cr/tools/cloud; echo '{"local": []}' > $cr/tools/cloud/config.json; cg "runner config"; cl_run silent; check "cloud reuse: a changed file in the runner's folder → runs" 'runs_here'
forget; cl_run red; check "cloud reuse: a red verdict is not kept" '[ $rc = 1 ] && [ $(passes) = 0 ]'
seed; cl_run red --fresh; cl_run silent; check "cloud reuse: a red verdict drops the earlier pass" 'runs_here'
forget; cl_run named; check "cloud reuse: exit 0 with failed names is not kept" '[ $(passes) = 0 ]'
forget; cl_run wrongtree; check "cloud reuse: a verdict for another tree is not kept" '[ $(passes) = 0 ]'
forget; cl_run badjson; check "cloud reuse: a broken result is not kept" '[ $(passes) = 0 ]'
forget; cl_run silent; check "cloud reuse: no answer is not kept" '[ $(passes) = 0 ]'
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n*\t%s\ta.ts\n' $c1 $c2 > $cm
forget; cl_run partial; check "cloud reuse: a partial result keeps only the command with a verdict" '[ $rc = 0 ] && [ $(passes) = 1 ]'
c4="echo big4 >> $cc; exit \$(cat $cb/rc)"; printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n' $c4 > $cm; echo 0 > $cb/rc
seed; echo 1 > $cb/rc; cl_run silent --fresh --no-cloud; check "cloud reuse: a red run here drops the cloud pass" '[ $rc = 1 ] && [ $(passes) = 0 ]'
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n*\techo z >> a.ts\t-\n' $c1 > $cm
forget; cl_run ok; check "cloud reuse: a tree changed during the gate keeps nothing" '[ $rc = 0 ] && [ $(passes) = 0 ]'
git -C $cr checkout -q -- a.ts
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n' $c1 > $cm
forget; cl_run dirties; check "cloud reuse: a tree changed while only the cloud ran keeps nothing" '[ $(passes) = 0 ]'
git -C $cr checkout -q -- a.ts
forget; cl_run norun; check "cloud reuse: a verdict without a run id is not kept" '[ $rc = 0 ] && [ $(passes) = 0 ]'
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n' $c1 > $cm; seed
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n*\techo z >> a.ts\t-\n' $c1 > $cm; cl_run red --fresh; git -C $cr checkout -q -- a.ts
printf '# cloud: tools/cloud.sh\n*\t%s\ta.ts\n' $c1 > $cm; cl_run silent; check "cloud reuse: a red verdict on a changed tree still drops the pass" 'runs_here'
rm -rf $cr $cb

# gates.sh logs (26/12: three red gate commands cost a second run each, because their output was thrown away; one stayed unexplained).
lr=$(mktemp -d); git -C $lr init -q -b main; lc() { git -C $lr add -A; git -C $lr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
echo a > $lr/README.md; lc base; git -C $lr checkout -q -b it; mkdir -p $lr/engine; echo 1 > $lr/engine/a.ts
# the commands are scripts in the repo: the map stays one line each
cat > $lr/red.sh <<'EOF'
echo "noise before"
printf ' \033[31m FAIL \033[39m test/sliding.test.ts > sliding > reads back S31 2B\n'
echo "AssertionError: SECRET-ERROR-TEXT boom"
echo "not ok 3 - tap name"
exit 1
EOF
echo 'echo GREEN-OUTPUT' > $lr/green.sh
echo "head -c 20000000 /dev/zero | tr '\\\\0' x; echo; echo FAIL big-end-mark; exit 1" > $lr/big.sh
lc "it: work"
lb=$(mktemp -d); lb=${lb:A}; lm=$lb/map.tsv; ls_=$(mktemp -d); logs=$ls_/gates-logs/it
lg() { out=$(MASTER_STATE_DIR=$ls_ $skill/gates.sh run $lr it --map $lm --out $lb --no-heavy "$@" 2>&1); rc=$?; }
rj() { python3 -I -c 'import json,sys; c=json.load(open(sys.argv[1]))["commands"][int(sys.argv[2])]; v=c.get(sys.argv[3]); print("" if v is None else v)' $lb/it.gates.json $1 $2; }
printf 'engine/*\tzsh red.sh\n' > $lm; lg; rlog=$ls_/gates-logs/$(rj 0 log)
check "gates log: a red command keeps the old first line and exit 1" '[ $rc = 1 ] && [[ ${out%%$'"'"'\n'"'"'*} == "gates FAIL it: zsh red.sh exit 1 → $lb/it.gates.json" ]]'
check "gates log: the failing test names and their error are printed, colours stripped" '[[ $out == *"test/sliding.test.ts > sliding > reads back S31 2B"* && $out == *"SECRET-ERROR-TEXT boom"* && $out == *"not ok 3 - tap name"* && $out != *$'"'"'\e'"'"'* ]]'
check "gates log: the log path is printed for its last 60 lines" '[[ -f $rlog && $out == *"tail -n 60 $rlog"* ]]'
check "gates log: the whole output is in the log, outside the repo" '[[ $rlog == $logs/1-*.log ]] && grep -q "noise before" $rlog && [ -z "$(git -C $lr status --porcelain)" ]'
check "gates log: folder 700, log 600" '[ "$(ls -ld $logs | cut -c1-10)" = "drwx------" ] && [ "$(ls -ld $ls_/gates-logs | cut -c1-10)" = "drwx------" ] && [ "$(ls -l $rlog | cut -c1-10)" = "-rw-------" ]'
check "gates log: receipt has log, load at start and end, failed names; no output text" '[[ "$(rj 0 load_start)" == <->(|.<->) && "$(rj 0 load_end)" == <->(|.<->) && "$(rj 0 failed)" == *"reads back S31 2B"* ]] && ! grep -q SECRET-ERROR-TEXT $lb/it.gates.json'
lg; check "gates log: a second run does not overwrite the red log" '[ -f $rlog ] && [[ $ls_/gates-logs/$(rj 0 log) != $rlog ]]'
printf 'engine/*\tzsh green.sh\n' > $lm; lg; glog=$ls_/gates-logs/$(rj 0 log)
check "gates log: a green command: one line only, log and load kept" '[ $rc = 0 ] && [[ $out == "gates ok it @"*"(1 commands)"* && $out != *$'"'"'\n'"'"'* ]] && grep -q GREEN-OUTPUT $glog && [[ "$(rj 0 load_end)" == <->(|.<->) ]]'
out=$($skill/gates.sh verify $lb/it.gates.json $lr $(git -C $lr rev-parse HEAD) --map $lm); check "gates log: verify reads the new receipt" '[[ $out == "gates verified it @"* ]]'
printf 'engine/*\tzsh big.sh\n' > $lm; lg; blog=$ls_/gates-logs/$(rj 0 log)
check "gates log: 20 MB of output: at most the last 5 MB are kept" '[ $rc = 1 ] && [ $(wc -c < $blog) -le 5242880 ] && [ $(wc -c < $blog) -ge 5000000 ] && [ "$(tail -n 1 $blog)" = "FAIL big-end-mark" ] && [[ $out == *"FAIL big-end-mark"* ]]'
touch -t 202001010000 $glog; printf 'engine/*\tzsh green.sh\tengine\n' > $lm; lg; check "gates log: a log older than 7 days is removed" '[ ! -e $glog ]'
n=$(ls $logs | wc -l | tr -d " "); lg
check "gates log: a reused command: no new log, no log or load in its entry" '[[ $out == *"1 reused"* ]] && [ $(ls $logs | wc -l) = $n ] && [ -z "$(rj 0 log)$(rj 0 load_start)" ]'
printf 'engine/*\tzsh green.sh || npx vitest run\n' > $lm; lg --fresh; slog=$ls_/gates-logs/$(rj 0 log)
check "gates log: the log name has no space, so the printed tail line can be pasted" '[[ ${slog:t} == <->-*vitest*.log && $slog != *" "* ]]'
cat > $lr/names.sh <<'EOF'
echo "FAILED tests/t.py::test_a - AssertionError: assert 'SECRET-PYTEST' == 'x'"
printf '\342\234\230 Test foo() recorded an issue at A.swift:3:5: Expectation failed: "SECRET-SWIFT"\n'
printf 'FAIL t.ts > a\rSECRET-CR progress\n'
printf 'running\rFAIL after-return\n'
printf 'FAIL caf\303\251 test\n'
exit 1
EOF
lc "it: names"; printf 'engine/*\tzsh names.sh\n' > $lm; lg; names="$(rj 0 failed)"
check "gates log: the receipt gets test names only, not the output on the same line" '[[ $names == *"tests/t.py::test_a"* && $names == *"Test foo()"* && $names == *"FAIL t.ts > a"* && $names == *"FAIL after-return"* && $names == *"café test"* && $names != *SECRET* ]] && ! grep -q SECRET $lb/it.gates.json'
check "gates log: the terminal keeps the whole red line" '[[ $out == *SECRET-PYTEST* && $out == *SECRET-SWIFT* ]]'
rm -f $lb/it.gates.json; LC_ALL=en_US.ISO8859-1 lg
check "gates log: a non-UTF-8 locale still gives exit 1, the receipt and the names" '[ $rc = 1 ] && [ -f $lb/it.gates.json ] && [[ $out == "gates FAIL it: "* && $out != *Traceback* && "$(rj 0 failed)" == *"FAIL after-return"* ]]'
rm -rf $ls_/gates-logs; : > $ls_/gates-logs; printf 'engine/*\tzsh green.sh\n' > $lm; lg
check "gates log: a log folder that cannot be made does not change the result" '[ $rc = 0 ] && [[ $out == "gates ok it @"* ]] && [ -z "$(rj 0 log)" ]'
rm -f $ls_/gates-logs
mkdir -p $lr/.claude/master; printf 'engine/*\tzsh green.sh\n' > $lr/.claude/master/gate-map.tsv; lc "it: map in the repo"
rj_top() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' $lb/it.gates.json $1; }
lg --map $lr/.claude/master/gate-map.tsv
check "gates receipt: log is relative to the logs folder, map to the repo; no user folder in either" '[[ "$(rj 0 log)" == it/<->-*.log && -f $ls_/gates-logs/$(rj 0 log) && "$(rj_top map)" == .claude/master/gate-map.tsv ]]'
out=$($skill/gates.sh verify $lb/it.gates.json $lr $(git -C $lr rev-parse HEAD) --map $lr/.claude/master/gate-map.tsv); check "gates receipt: verify reads relative paths" '[[ $out == "gates verified it @"* ]]'
python3 -I -c 'import json,sys; p,m,l=sys.argv[1:4]; r=json.load(open(p)); r["map"]=m; r["commands"][0]["log"]=l; json.dump(r,open(p,"w"))' $lb/it.gates.json $lr/.claude/master/gate-map.tsv $ls_/gates-logs/it/1-old.log
out=$($skill/gates.sh verify $lb/it.gates.json $lr $(git -C $lr rev-parse HEAD) --map $lr/.claude/master/gate-map.tsv); check "gates receipt: verify still reads an old one with absolute paths" '[[ $out == "gates verified it @"* ]]'
lg; check "gates receipt: a map outside the repo keeps its full path" '[[ "$(rj_top map)" == $lm ]]'
# a red suite: each named test runs once more alone (27/12: telling a real failure from a busy machine took a run by hand)
mkdir -p $lr/tools/x
cat > $lr/tools/x/test_a.py <<EOF
import os, unittest
class T(unittest.TestCase):
    def test_red(self): self.fail("SECRET-UNIT")
    def test_flaky(self):
        seen = os.path.exists("$lb/flaky-seen"); open("$lb/flaky-seen", "w").close(); self.assertTrue(seen)
    def test_ok(self): pass
EOF
cat > $lr/run_tests.py <<'EOF'
import subprocess, sys
r = subprocess.run([sys.executable, "-B", "-m", "unittest", "discover", "-v", "-s", sys.argv[1]])
if r.returncode: print("FAILED: tools/x/test_a.py")
sys.exit(r.returncode)
EOF
lc "it: unit tests"; printf 'engine/*\tpython3 run_tests.py tools/x\n' > $lm; rm -f $lb/flaky-seen; lg; alog=$ls_/gates-logs/$(rj 0 log)
check "gates rerun: a real failure says red again alone, a first-run-only one green alone" '[[ $out == *"red again alone: FAIL: test_red (test_a.T"* && $out == *"green alone (load or order): FAIL: test_flaky (test_a.T"* && $out != *"alone (no rule"* ]]'
check "gates rerun: the gate stays red; the runner summary line is not rerun" '[ $rc = 1 ] && [[ ${out%%$'"'"'\n'"'"'*} == "gates FAIL it: "* && $out != *"alone: FAILED: "* ]]'
check "gates rerun: verdicts in the log and the receipt, no output text in the receipt" 'grep -q "=== alone: FAIL: test_red (test_a.T.*→ red again alone" $alog && grep -q "→ green alone" $alog && [[ "$(rj 0 alone)" == *"red again alone"*"test_red"* || "$(rj 0 alone)" == *"test_red"*"red again alone"* ]] && ! grep -q SECRET-UNIT $lb/it.gates.json'
# 29/12: a python3 that caches beside the source (Homebrew) left __pycache__ in the repo, and every later run refused "uncommitted changes"
mkdir -p $lb/bin; printf '#!/bin/sh\nexec python3 -X pycache_prefix= "$@"\n' > $lb/bin/py; chmod +x $lb/bin/py
printf 'engine/*\t%s run_tests.py tools/x\n' $lb/bin/py > $lm; rm -f $lb/flaky-seen; lg
check "gates rerun: the rerun leaves the repo clean, also with a Python that writes its caches beside the source" '[[ $out == *"red again alone"* ]] && [ -z "$(git -C $lr status --porcelain)" ]'
rm -rf $lr/tools/x/__pycache__
printf 'engine/*\tzsh names.sh\n' > $lm; lg
check "gates rerun: an unknown runner is said to be not run alone" '[ $rc = 1 ] && [[ $out == *"not run alone (no rule for this runner): FAIL after-return"* && $out != *"red again"* && $out != *"green alone"* ]]'
# vitest, with a stand-in npx: a -t that matches nothing exits 0, which is no proof of green
mkdir -p $lb/bin
cat > $lb/bin/npx <<'EOF'
#!/bin/sh
case "$*" in
  *"run test/real.test.ts -t"*) echo "      Tests  1 failed | 3 skipped (4)"; exit 1;;
  *"run test/load.test.ts -t"*) echo "      Tests  1 passed | 3 skipped (4)"; exit 0;;
  *"run test/gone.test.ts -t"*) echo "      Tests  4 skipped (4)"; exit 0;;
esac
printf ' FAIL  test/real.test.ts > s > a (1)\n FAIL  test/load.test.ts > s > b\n FAIL  test/gone.test.ts > s > c\n'
exit 1
EOF
chmod +x $lb/bin/npx
sed -i '' 's|^case "\$\*" in|echo "$FOO $*" >> "$(dirname "$0")/calls"\ncase "$*" in|; s|\*"run test/\([a-z]*\)\.test\.ts -t"\*)|*"run "*"test/\1.test.ts -t"*)|' $lb/bin/npx
printf 'engine/*\tnpx vitest run\n' > $lm; PATH=$lb/bin:$PATH lg --fresh
check "gates rerun: vitest by file and title; a rerun that ran no test is not called green" '[[ $out == *"red again alone: FAIL  test/real.test.ts > s > a (1)"* && $out == *"green alone (load or order): FAIL  test/load.test.ts > s > b"* && $out == *"not run alone (the rerun did not show the test, exit 0): FAIL  test/gone.test.ts > s > c"* ]]'
printf 'engine/*\tFOO=keep npx vitest run --project unit\n' > $lm; : > $lb/bin/calls; PATH=$lb/bin:$PATH lg --fresh
check "gates rerun: keeps the command's options and environment; the title is matched whole" 'grep -qF "keep vitest run --project unit test/real.test.ts -t ^s( > | )a\ \(1\)$" $lb/bin/calls || { cat $lb/bin/calls; false; }'
# 31/12: vitest 5 joins suite and test with " > ", older ones with a space: 43 of 99 reruns matched nothing
check "gates rerun: the title pattern finds the test in either way vitest joins the names, and no other" 'python3 -I -c "import re,sys; t=re.search(r\"real\\.test\\.ts -t (.*)\", open(sys.argv[1]).read()).group(1); sys.exit(not (re.match(t, \"s > a (1)\") and re.match(t, \"s a (1)\") and not re.match(t, \"s > a (1) b\") and not re.match(t, \"x s > a (1)\")))" $lb/bin/calls'
# 31/12: a rerun that ran 0 tests is no proof of green, also when the runner says "0 passed"
cp $lb/bin/npx $lb/npx.keep
printf '#!/bin/sh\ncase "$*" in *test/zero.test.ts*) echo "      Tests  0 passed (0)"; exit 0;; esac\nprintf " FAIL  test/zero.test.ts > s > z\\n"; exit 1\n' > $lb/bin/npx
printf 'engine/*\tnpx vitest run\n' > $lm; PATH=$lb/bin:$PATH lg --fresh
check "gates rerun: vitest that says 0 passed is not run, not green" '[[ $out == *"not run alone (the rerun did not show the test, exit 0): FAIL  test/zero.test.ts > s > z"* && $out != *"green alone"* ]]'
mv $lb/npx.keep $lb/bin/npx
printf '#!/bin/sh\ncase "$*" in *t.py::test_two*) echo "10 passed in 0.01s"; exit 0;; *::*) echo "0 passed, 1 deselected in 0.01s"; exit 0;; esac\necho "FAILED tests/t.py::test_z - boom"; echo "FAILED tests/t.py::test_two - boom"; exit 1\n' > $lb/bin/pytest; chmod +x $lb/bin/pytest
printf 'engine/*\tpytest -q\n' > $lm; PATH=$lb/bin:$PATH lg --fresh
check "gates rerun: pytest that says 0 passed is not run, 10 passed is green" '[[ $out == *"not run alone (the rerun did not show the test, exit 0): FAILED tests/t.py::test_z"* && $out == *"green alone (load or order): FAILED tests/t.py::test_two"* ]]'
cat > $lb/bin/node <<'EOF'
#!/bin/sh
echo "node $*" >> "$(dirname "$0")/calls"
echo "✖ na (1.0ms)"; exit 1
EOF
chmod +x $lb/bin/node
printf 'engine/*\tnode --test a.mjs && node --test b.mjs\n' > $lm; : > $lb/bin/calls; PATH=$lb/bin:$PATH lg --fresh
check "gates rerun: a chain of two node runs is not run again" '[[ $out == *"not run alone (no rule for this runner): ✖ na"* ]] && ! grep -q name-pattern $lb/bin/calls'
printf '#!/bin/sh\necho "$FOO $*" >> "$(dirname "$0")/calls"\nprintf " FAIL  test/real.test.ts > s > a\\n"; exit 1\n' > $lb/bin/npm; chmod +x $lb/bin/npm
printf '{"scripts":{"test":"vitest run"}}\n' > $lr/package.json; lc "it: package"
printf 'engine/*\tFOO=keep npm test -- --project unit\n' > $lm; : > $lb/bin/calls; PATH=$lb/bin:$PATH lg --fresh
check "gates rerun: npm behind an environment word, with one -- only" 'grep -qF "keep test -- --project unit test/real.test.ts -t ^s( > | )a$" $lb/bin/calls || { cat $lb/bin/calls; false; }'
# preflight (29/12: three full runs lost because backend, tools/pm-metrics or engine-ts had no node_modules)
mkdir -p $lr/pkg/sub $lr/lib $lr/tool $lr/ws/one
printf '{"devDependencies":{"tsx":"1"}}\n' > $lr/pkg/package.json; echo '{}' > $lr/pkg/package-lock.json
printf '{"dependencies":{"zod":"1"}}\n' > $lr/lib/package.json; echo '{}' > $lr/lib/package-lock.json
printf '{"devDependencies":{"tsc":"1"}}\n' > $lr/tool/package.json
echo '{}' > $lr/pkg/sub/package.json
printf '{"workspaces":["one"]}\n' > $lr/ws/package.json; printf '{"devDependencies":{"tsc":"1"}}\n' > $lr/ws/one/package.json
printf 'echo x >> "%s/ran"\n' $lb > $lr/mark.sh; lc "it: packages"
printf 'engine/*\tzsh mark.sh\nengine/*\tcd pkg && zsh ../green.sh\n' > $lm; rm -f $lb/ran $lb/it.gates.json; lg --fresh
check "gates preflight: no node_modules where a suite runs: stops before any command, exit 1" '[ $rc = 1 ] && [[ ${out%%$'"'"'\n'"'"'*} == "gates FAIL it: node_modules missing"* ]] && [ ! -e $lb/ran ] && [ ! -e $lb/it.gates.json ]'
check "gates preflight: the line to type is given exactly" '[[ $out == *"cd ${lr:A}/pkg && npm ci"* ]]'
mkdir -p $lr/pkg/node_modules; lg --fresh
check "gates preflight: installed: the commands run" '[ $rc = 0 ] && [ -e $lb/ran ]'
rmdir $lr/pkg/node_modules
printf 'engine/*\tcd pkg/sub && zsh ../../green.sh\n' > $lm; lg --fresh
check "gates preflight: a package with nothing to install needs no node_modules" '[ $rc = 0 ]'
printf 'engine/*\tzsh green.sh\tengine lib tool\n' > $lm; lg --fresh
check "gates preflight: a deps folder is needed for its dependencies, not for its dev tools" '[ $rc = 1 ] && [[ $out == *"cd ${lr:A}/lib && npm ci"* && $out != *"/tool && npm"* ]]'
mkdir -p $lr/lib/node_modules; lg --fresh; rmdir $lr/lib/node_modules; lg
check "gates preflight: a reused pass needs no node_modules" '[ $rc = 0 ] && [[ $out == *"1 reused"* ]]'
printf 'engine/*\tcd ws/one && zsh ../../green.sh\n' > $lm; mkdir -p $lr/ws/node_modules; lg --fresh
check "gates preflight: a workspace is installed at its root" '[ $rc = 0 ]'
rmdir $lr/ws/node_modules; lg --fresh
check "gates preflight: a folder with no lock file gets npm install" '[ $rc = 1 ] && [[ $out == *"cd ${lr:A}/ws/one && npm install"* ]]'
printf 'engine/*\tcd pkg && echo npm ci && zsh ../green.sh\n' > $lm; lg --fresh
check "gates preflight: a command that installs for itself is left to run" '[ $rc = 0 ]'
rm -rf $lr $lb $ls_

# session-guard.sh: pkill / killall / git worktree remove are denied; kill <pid> and the words in text pass; garbage → silence.
sg() { python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1" | $skill/session-guard.sh; }
check "guard denies pkill -f" '[[ "$(sg "pkill -f vitest")" == *"\"deny\""* ]]'
check "guard denies killall after ;" '[[ "$(sg "ls; killall node")" == *"\"deny\""* ]]'
check "guard denies git worktree remove" '[[ "$(sg "git -C r worktree remove ../wt")" == *"\"deny\""* ]]'
check "guard: a deny says nothing in the command ran (16/12: a chained commit was lost)" '[[ "$(sg "git commit -qm x && git worktree remove ../wt")" == *"Nothing in this command ran"* ]] && [[ "$(sg "rm -rf \$D/x")" == *"\${VAR:?}"* ]]'
check "guard allows kill <pid>, echo pkill, grep killall" '[ -z "$(sg "kill 1234")$(sg "echo pkill")$(sg "grep -r killall .")" ]'
check "guard is silent on garbage" '[ -z "$(echo nope | $skill/session-guard.sh)" ]'
grep -qF 'export MASTER_ITEM=${(q)name}' $skill/open-session.sh && grep -qF 'item=$name model=$model' $skill/open-session.sh; check "tracking: a session knows its item; opened line says item and model" '[ $? = 0 ]'
grep -qF 'full suite một lần trên đúng head sẽ land' $skill/open-session.sh; check "launch prompt carries the fewer-tests rule" '[ $? = 0 ]'
grep -q -- '--settings ${(q)${0:A:h}}/session-settings.json' $skill/open-session.sh; check "launched sessions load session-settings.json" '[ $? = 0 ]'
python3 -I -c 'import json,sys;json.load(open(sys.argv[1]))' $skill/session-settings.json; check "session-settings.json is JSON" '[ $? = 0 ]'

# checkpoint.sh: "Waiting for Andy" needs his words or the fixed list; --andy finds every standing word in his source file.
cf=$($c path probe-c); af=$tmp/andy.md; printf '## 2026-12-04\n- 07:58:01 **Andy**: Wtf, làm đi, t nói lúc nào ?\n' > $af
printf '## In flight\n## Queued\n## Waiting for Andy\n- his checks (QR scan)\n## Andy'"'"'s standing words\n- 04/12 07:58 "money waits for Andy"\n## Promises to Andy\n## Resume\n' > $cf
out=$($c done probe-c --andy $af); rc=$?
check "checkpoint: a waiting item without Andy's words fails" '[ $rc = 1 ] && [[ $out == *"waiting for Andy needs his words"* ]]'
check "checkpoint: an invented standing word fails" '[[ $out == *"standing word not in andy.md"* ]]'
printf '## In flight\n## Queued\n## Waiting for Andy\n- outward note (fixed list: outward message)\n## Andy'"'"'s standing words\n- 04/12 07:58 "Wtf, làm đi, t nói lúc nào ?"\n## Promises to Andy\n## Resume\n' > $cf
out=$($c done probe-c --andy $af); check "checkpoint: fixed list + a real quote pass" '[ "${out%%$'"'"'\n'"'"'*}" = "checkpoint ok" ]'

# profile.sh --lint: lead/site names follow <project>-lead / -site; no old local_ ids.
lp=$(mktemp -d)/acme; mkdir -p $lp/.claude
printf '# p\nMaster address local_3f9bc276-980c-4daa-95b3-950c9128543c\n## Machines\n| Hostname | Role | Master name |\n|---|---|---|\n| h1 | lead | acme-7 |\n| h2 | site of the lead | acme-site |\n' > $lp/.claude/master-profile.md
out=$($skill/profile.sh --lint $lp); rc=$?
check "profile lint: wrong lead name and an old local_ id" '[ $rc = 1 ] && [[ $out == *"want acme-lead"* ]] && [[ $out == *"old local_"* ]] && [[ $out != *"want acme-site"* ]]'
printf '# p\n## Machines\n| Hostname | Role | Master name |\n|---|---|---|\n| h1 | lead | acme-lead |\n' > $lp/.claude/master-profile.md
out=$($skill/profile.sh --lint $lp); check "profile lint: a clean profile" '[[ $out == "lint ok "* ]]'
rm -rf ${lp:h}

# Regressions from the 08/12 review of gates / done-check / guard / pmlog / watch.
rr=$(mktemp -d); git -C $rr init -q -b master; rc_() { git -C $rr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
echo a > $rr/README.md; git -C $rr add -A; rc_ base; git -C $rr checkout -q -b it; mkdir -p $rr/src $rr/ios
echo 1 > $rr/src/a.ts; echo 2 > $rr/ios/x.swift; git -C $rr add -A; rc_ "R-1 it: work"; rh=$(git -C $rr rev-parse HEAD)
rb=$(mktemp -d); printf 'src/**/*.ts\ttrue ts\n' > $rb/map.tsv
out=$($skill/gates.sh run $rr it --map $rb/map.tsv --out $rb --no-heavy --base main 2>&1); rc=$?
check "gates: a base that does not exist is refused" '[ $rc = 2 ] && [[ $out == *"base main does not exist"* ]]'
out=$($skill/gates.sh run $rr it --map $rb/map.tsv --out $rb --no-heavy); check "gates: master repo found by itself; src/**/*.ts matches src/a.ts" '[[ $out == "gates ok it @"*" (1 commands)"* ]]'
ge=$(mktemp -d); out=$(MASTER_ITEM=other-item MASTER_STATE_DIR=$ge $skill/gates.sh run $rr it --map $rb/map.tsv --out $ge --fresh)
check "gates: its heavy jobs are logged under the item it was run for" 'grep -q "	heavy-end	.* item=it " $ge/perf/events.log'
# review 2: a non-ASCII file name still matches its folder; with a third column a changed root file (not *.md) runs every command
gq=$(mktemp -d); git -C $gq init -q -b main; git -C $gq -c user.email=a@b -c user.name=a commit -q --allow-empty -m base
git -C $gq checkout -q -b it; mkdir $gq/web; echo x > "$gq/web/Báo giá.txt"; git -C $gq add -A; git -C $gq -c user.email=a@b -c user.name=a commit -qm vi
printf 'web/*\ttrue web-suite\n' > $gq.map
out=$(MASTER_STATE_DIR=$ge $skill/gates.sh run $gq it --map $gq.map --out $ge --no-heavy --base main); check "gates: a Vietnamese file name matches its folder" '[[ $out == "gates ok it @"*" (1 commands)"* ]]'
out=$(MASTER_STATE_DIR=$ge $skill/gates.sh verify $ge/it.gates.json $gq $(git -C $gq rev-parse HEAD) --map $gq.map --base main); check "gates: verify reads the same names" '[[ $out == "gates verified it @"* ]]'
git -C $gq branch -q -f main HEAD; echo '{}' > $gq/package.json; git -C $gq add -A; git -C $gq -c user.email=a@b -c user.name=a commit -qm root
printf 'web/*\ttrue web-suite\tweb\n' > $gq.map
out=$(MASTER_STATE_DIR=$ge $skill/gates.sh run $gq it --map $gq.map --out $ge --no-heavy --base main); check "gates: a changed root config runs the mapped commands" '[[ $out == "gates ok it @"*" (1 commands)"* ]]'
rm -rf "${gq:?}" "${gq:?}.map"
# review 3: a moved file counts at its old path too (rename detection hid it: "gates ok (0 commands)"), so do a deleted file,
# a mode-only change and a Vietnamese name with spaces
gr=$(mktemp -d); git -C $gr init -q -b main; grc() { git -C $gr add -A; git -C $gr -c user.email=a@b -c user.name=a commit -qm "$1"; }
mkdir -p $gr/fixtures $gr/other; seq 1 40 > $gr/fixtures/a.json; echo b > $gr/fixtures/b.json; echo r > $gr/fixtures/r.sh; echo v > "$gr/fixtures/Báo giá mới.json"; echo k > $gr/other/keep; grc base
gro=$(mktemp -d); printf 'fixtures/*\ttrue fx\tfixtures\n' > $gro/map.tsv
grrun() { out=$(MASTER_STATE_DIR=$gro $skill/gates.sh run $gr it --map $gro/map.tsv --out $gro --no-heavy --fresh --base main); [[ $out == "gates ok it @"*"(1 commands"* ]]; }
grnew() { git -C $gr checkout -q -B it main; }
grnew; git -C $gr mv fixtures/a.json other/a.json; grc mv
check "gates: a file moved out of a mapped folder runs its command" 'grrun'
printf '{"item":"it","tree":"%s","commands":[]}\n' $(git -C $gr rev-parse 'HEAD^{tree}') > $gro/empty.json
out=$($skill/gates.sh verify $gro/empty.json $gr $(git -C $gr rev-parse HEAD) --map $gro/map.tsv --base main); check "gates: verify sees the moved file's old path" '[[ $out == *"gate not run: true fx"* ]]'
grnew; git -C $gr rm -q fixtures/b.json; grc del; check "gates: a deleted file runs its command" 'grrun'
grnew; chmod +x $gr/fixtures/r.sh; grc mode; check "gates: a mode-only change runs its command" 'grrun'
grnew; echo w >> "$gr/fixtures/Báo giá mới.json"; grc vn; check "gates: a Vietnamese name with spaces runs its command" 'grrun'
printf '# B\nFiles: other/*\n' > $gro/2026-12-25-it.md; printf '<!-- job 20991231-000000 · verdict ok -->\n' > $gro/it.review.md; printf 'evidence: none (test)\n' > $gro/it.done.md
grdone() { out=$($skill/done-check.sh $gr it $(git -C $gr rev-parse HEAD) --briefs $gro --base main 2>&1); }
grnew; git -C $gr mv fixtures/a.json other/a.json; grc mv; grdone
check "done-check: a file moved out of a folder the brief does not allow is reported" '[[ $out == *"outside the brief"*"fixtures/a.json"* ]]'
grnew; echo w > "$gr/other/Báo giá mới.txt"; grc vn; grdone
check "done-check: a Vietnamese name inside the brief's Files passes" '[[ $out == "done-check ok it @"* ]]'
echo m > $gr/other/m.txt; grc "Master: note"; grdone
check "done-check: the same name read commit by commit" '[[ $out == "done-check ok it @"* ]]'
rm -rf "${gr:?}" "${gro:?}"
rm -rf "${ge:?}"
rmb=$(git -C $rr rev-parse master); git -C $rr checkout -q master; git -C $rr merge -q --ff-only it
out=$($skill/gates.sh run $rr it --map $rb/map.tsv --out $rb/after --no-heavy); rc=$?; check "gates: a run on main after landing is refused" '[ $rc = 1 ] && [[ $out == *"no change against master"* ]]'
out=$($skill/gates.sh verify $rb/it.gates.json $rr $rh --map $rb/map.tsv); check "gates: verify after landing uses the receipt's base" '[[ $out == "gates verified it @"* ]]'
git -C $rr checkout -q it; git -C $rr branch -f master $rmb
printf '# B\nFiles: src/a.ts (and its test), ios/*\n' > $rb/2026-12-08-it.md; printf '# other\nFiles: nothing\n' > $rb/2026-12-09-fix-it.md
printf '<!-- job 20991231-000000 · verdict ok -->\n' > $rb/it.review.md
mkdir -p "$rr/../ev dir"; touch "$rr/../ev dir/shot 1.png"; printf 'evidence: %s (the screen)\n' "${rr:h}/ev dir/shot 1.png" > $rb/it.done.md
out=$($skill/done-check.sh $rr it $rh --briefs $rb 2>&1); check "done-check: brief words, the item's own brief, an evidence path with spaces" '[[ $out == "done-check ok it @"* ]]'
out=$($skill/done-check.sh $rr it $rh --briefs $rb --base main 2>&1); rc=$?; check "done-check: a missing base fails" '[ $rc = 1 ] && [[ $out == *"base main does not exist"* ]]'
out=$($skill/done-check.sh $rr it $rmb --briefs $rb 2>&1); rc=$?; check "done-check: no change against the base fails" '[ $rc = 1 ] && [[ $out == *"no change against"* ]]'
printf '<!-- job 20200101-000000 · verdict ok -->\n' > $rb/it.review.md
out=$($skill/done-check.sh $rr it $rh --briefs $rb 2>&1); rc=$?; check "done-check: the review's own job stamp beats the file time" '[ $rc = 1 ] && [[ $out == *"changed after the review"* ]]'
rm -rf $rr $rb "${rr:h}/ev dir"
# done-check after the 16/12 log review: only the item's own commits count; "Master: …" never; a landed item finds its own base;
# no review file is not "ls of the cwd"; a docs-only change needs no review; "evidence: a, b" is two paths.
dr=$(mktemp -d); git -C $dr init -q -b main; dc_() { git -C $dr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
echo a > $dr/README.md; git -C $dr add -A; dc_ base; drb=$(git -C $dr rev-parse HEAD); git -C $dr checkout -q -b x
mkdir -p $dr/src $dr/other; echo 1 > $dr/other/o.ts; git -C $dr add -A; dc_ "R-2 other-a: stuff"
echo b > $dr/BOARD.txt; git -C $dr add -A; dc_ "Master: board"
echo 1 > $dr/src/a.ts; git -C $dr add -A; dc_ "R-3 it2: work"; drh=$(git -C $dr rev-parse HEAD)
db=$(mktemp -d); printf '# B\nFiles: src/*\n' > $db/2026-12-16-it2.md; printf '<!-- job 20991231-000000 · verdict ok -->\n' > $db/it2.review.md
printf 'evidence: README.md, src/a.ts (both)\n' > $db/it2.done.md
out=$($skill/done-check.sh $dr it2 $drh --briefs $db --base $drb 2>&1); check "done-check: other sessions' and Master: commits in the range do not count; evidence a, b" '[[ $out == "done-check ok it2 @"* ]]'
git -C $dr checkout -q main; git -C $dr merge -q --ff-only x
out=$($skill/done-check.sh $dr it2 $drh --briefs $db 2>&1); check "done-check: after a ff landing the base is found from the item's commits" '[[ $out == "done-check ok it2 @"* ]]'
printf 'evidence: README.md, nope.png\n' > $db/it2.done.md
out=$($skill/done-check.sh $dr it2 $drh --briefs $db 2>&1); rc=$?; check "done-check: each comma-joined evidence path must exist" '[ $rc = 1 ] && [[ $out == *"evidence missing: nope.png"* ]]'
printf 'evidence: README.md\n' > $db/it2.done.md; rm $db/it2.review.md
out=$(cd $dr && $skill/done-check.sh $dr it2 $drh --briefs $db 2>&1); check "done-check: no review file says so (not a file of the cwd)" '[[ $out == *"no review file it2.review"* ]] && [[ $out != *"README.md is not verdict"* ]]'
mkdir -p $dr/docs; echo n > $dr/docs/n.md; git -C $dr add -A; dc_ "R-4 docit: notes"; drd=$(git -C $dr rev-parse HEAD)
printf '# B\nFiles: docs/*\n' > $db/2026-12-16-docit.md; printf 'evidence: docs/n.md\n' > $db/docit.done.md
out=$($skill/done-check.sh $dr docit $drd --briefs $db --base $drh 2>&1); check "done-check: a docs-only change needs no review" '[[ $out == "done-check ok docit @"* ]]'
# review 16/12: a later commit that names no item ("fix review findings") is still the session's: it counts for scope
git -C $dr checkout -q -b y $drh; echo 2 > $dr/src/a.ts; echo s > $dr/secret.ts; git -C $dr add -A; dc_ "fix review findings"; dry=$(git -C $dr rev-parse HEAD)
printf '<!-- job 20991231-000000 · verdict ok -->\n' > $db/it2.review.md
out=$($skill/done-check.sh $dr it2 $dry --briefs $db --base $drb 2>&1); rc=$?; check "done-check: an untagged later commit still counts (outside Files)" '[ $rc = 1 ] && [[ $out == *"outside the brief"*"secret.ts"* ]] && [[ $out != *"other/o.ts"* ]]'
rm -rf "${dr:?}" "${db:?}"
# done-check after the 19/12 log review: other items' "item: …" commits and the review cost log are not scope; the review is
# picked by run number; "evidence: dir/a.png, b.png" means dir/b.png; a file outside the globs names the closest glob;
# the done commit must be on origin/<main> (deploys from a branch not on main, 18-19/12; unpushed commits, 19/12).
fr=$(mktemp -d); git -C $fr init -q -b main; fc_() { git -C $fr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
echo a > $fr/README.md; git -C $fr add -A; fc_ base; frb=$(git -C $fr rev-parse HEAD); git -C $fr checkout -q -b w
mkdir -p $fr/src $fr/other $fr/docs/review-runner $fr/ev $fr/test/editor; echo 1 > $fr/src/a.ts; git -C $fr add -A; fc_ "it3: work"
echo 1 > $fr/other/o.ts; git -C $fr add -A; fc_ "other-item: stuff"
echo 2 > $fr/other/p.ts; git -C $fr add -A; fc_ "other-item review 2: fixes"
echo '{}' > $fr/docs/review-runner/cost-log.jsonl; echo p > $fr/ev/01.png; echo p > $fr/ev/02.png; git -C $fr add -A; fc_ "it3: review cost log, evidence"
frh=$(git -C $fr rev-parse HEAD)
fb=$(mktemp -d); printf '# B\nFiles: src/*, ev/*\n' > $fb/2026-12-19-it3.md; printf '# B\nFiles: other/*\n' > $fb/2026-12-18-other-item.md
printf '<!-- job 20200101-000000 · verdict ok -->\n' > $fb/it3.run5.review.md; printf '<!-- job 20991231-000000 · verdict ok -->\n' > $fb/it3.run6.review.md
touch -t 202001010000 $fb/it3.run6.review.md; printf '<!-- job 20200101-000000 · verdict changes -->\n' > $fb/it3.review.md
printf -- '- evidence: `ev/01.png`, `02.png` (the two screens)\n' > $fb/it3.done.md
out=$($skill/done-check.sh $fr it3 $frh --briefs $fb --base $frb 2>&1)
check "done-check: another item's \"item: …\" commits are not scope (19/12)" '[[ $out != *"other/o.ts"* ]] && [[ $out != *"other/p.ts"* ]]'
check "done-check: the review cost log is not scope (19/12)" '[[ $out != *"cost-log.jsonl"* ]]'
check "done-check: the highest run number is the review, not the newest file (19/12 run5 vs run6)" '[[ $out != *"changed after the review"* ]] && [[ $out != *"not verdict ok"* ]]'
check "done-check: a bare name after a comma is in the previous path's folder (19/12)" '[[ $out != *"evidence missing"* ]]'
check "done-check: all the 19/12 false FAILs gone → ok" '[[ $out == "done-check ok it3 @"* ]]'
echo t > $fr/test/editor/x.test.ts; git -C $fr add -A; fc_ "it3: test"; printf '# B\nFiles: src/*, ev/*, test/editor-*.test.ts\n' > $fb/2026-12-19-it3.md
out=$($skill/done-check.sh $fr it3 HEAD --briefs $fb --base $frb 2>&1)
check "done-check: a file outside the globs names the closest glob (19/12 engine-ts/test/editor/)" '[[ $out == *"outside the brief"*"test/editor/x.test.ts (closest glob: test/editor-*.test.ts)"* ]]'
# origin: the done commit must be on origin/main
fo=$(mktemp -d); git init -q --bare -b main $fo; git -C $fr remote add origin $fo; git -C $fr push -q origin ${frb}:refs/heads/main 2>/dev/null
printf "# B\nFiles: src/*, ev/*, test/**/*.ts\n" > $fb/2026-12-19-it3.md; git -C $fr rm -q -r test; fc_ "it3: drop test"; frh=$(git -C $fr rev-parse HEAD)
out=$($skill/done-check.sh $fr it3 $frh --briefs $fb --base $frb 2>&1); rc=$?
check "done-check: a done commit not on origin/main fails (18-19/12 deploy from a branch)" '[ $rc = 1 ] && [[ $out == *"not on origin/main"* ]]'
git -C $fr checkout -q main; git -C $fr merge -q --ff-only w
out=$($skill/done-check.sh $fr it3 $frh --briefs $fb 2>&1); rc=$?
check "done-check: landed on local main but not pushed fails (19/12)" '[ $rc = 1 ] && [[ $out == *"not on origin/main"*"push"* ]]'
git -C $fr push -q origin main 2>/dev/null
out=$($skill/done-check.sh $fr it3 $frh --briefs $fb 2>&1); check "done-check: landed and pushed → ok" '[[ $out == "done-check ok it3 @"* ]]'
# review 19/12: a hyphenated prefix with no brief ("follow-up: …") is the session's own; a bare evidence name never resolves to a top file
mkdir -p $fr/lib; echo z > $fr/lib/z.ts; git -C $fr add -A; fc_ "follow-up: null guard"; git -C $fr push -q origin main 2>/dev/null
out=$($skill/done-check.sh $fr it3 HEAD --briefs $fb --base $frb 2>&1); rc=$?
check "done-check: \"follow-up: …\" (no such brief) counts as the item's → outside Files" '[ $rc = 1 ] && [[ $out == *"outside the brief"*"lib/z.ts"* ]]'
git -C $fr rm -q -r lib; fc_ "it3: drop lib"; git -C $fr push -q origin main 2>/dev/null
printf -- '- evidence: `ev/01.png`, README.md\n' > $fb/it3.done.md
out=$($skill/done-check.sh $fr it3 HEAD --briefs $fb --base $frb 2>&1); rc=$?
check "done-check: a bare name after a path is that folder's, not a same-named top file" '[ $rc = 1 ] && [[ $out == *"evidence missing: ev/README.md"* ]]'
rm -rf "${fr:?}" "${fb:?}" "${fo:?}"
# done-check, 29/12: a brace glob in Files: was split at its comma; a review whose later pass approved was "not verdict ok"
vr=$(mktemp -d); vb=$(mktemp -d); git -C $vr init -q -b main; vc() { git -C $vr add -A; git -C $vr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
echo a > $vr/README.md; vc base; vbase=$(git -C $vr rev-parse HEAD)
mkdir -p $vr/src/pages; echo 1 > $vr/src/a.ts; echo 1 > $vr/src/b.ts; echo 1 > $vr/src/pages/C.tsx; vc "it4: work"; vh=$(git -C $vr rev-parse HEAD)
printf -- '- evidence: none (test)\n' > $vb/it4.done.md
vd() { out=$($skill/done-check.sh $vr it4 $vh --briefs $vb --base $vbase 2>&1); rc=$?; }
printf '# Brief\nFiles: `src/{a,b}.ts`, src/pages/{C, D}.tsx (and its tests)\n' > $vb/2026-12-29-it4.md
printf 'verdict: ok\n' > $vb/it4.review.md; vd
check "done-check: a brace glob in Files: is its alternatives, not two broken halves" '[[ $out == "done-check ok it4 @"* ]]'
printf '# Brief\nFiles: src/{a,x}.ts, src/pages/**\n' > $vb/2026-12-29-it4.md; vd
check "done-check: a file no alternative names is still outside Files" '[ $rc = 1 ] && [[ $out == *"outside the brief"*"src/b.ts"* && $out != *"Files: src/a.ts"* ]]'
printf '# Brief\nFiles: src/**\n' > $vb/2026-12-29-it4.md
# <name> <ok|red> <review text>
rv() { printf -- "$3" > $vb/it4.review.md; vd; if [ $2 = ok ]; then check "done-check review: $1" '[[ $out == "done-check ok it4 @"* ]]'; else check "done-check review: $1" '[ $rc = 1 ] && [[ $out == *"it4.review.md is not verdict ok"* ]]'; fi; }
rv "two passes, the last APPROVED (own-projects-4)" ok '# review\n\n## First pass, at `aaa`: CHANGES NEEDED\n| 1 | x | fixed |\n\n## Second pass, at `bbb`: APPROVED\nclosed.\n\n## After the second pass\nnotes\n\nAPPROVED\n'
rv "a bare APPROVED line at the end" ok '# review\ntext\n\n**APPROVED**\n'
rv "Verdict: ok to merge below the header" ok '# review\n\n\n\n\n\n\nVerdict: ok to merge\n'
rv "the runner form" ok '<!-- job 20261229-1 · model opus · verdict ok · $1 -->\nbody\n\n\n\n\nVERDICT: ok\n'
rv "CHANGES after an ok header is red" red 'verdict: ok\n\n## Second pass: CHANGES NEEDED\n- x\n'
rv "CHANGES after APPROVED is red" red '## First pass: APPROVED\n\n## Second pass: CHANGES NEEDED\n'
rv "a later VERDICT: changes is red" red 'verdict ok\n\n\n\n\n\nVERDICT: changes\n'
rv "NOT APPROVED is not APPROVED" red '# review\n## Pass 2: NOT APPROVED\n'
rv "a runner file that says changes stays red, whatever its last chunk says" red '<!-- job 20261229-1 · verdict changes · $1 -->\nVERDICT: changes\nVERDICT: ok\n'
rv "approval in running text is no verdict" red '# review\nThe first finding was APPROVED by nobody.\nverdict pending\n'
rv "no verdict at all is red" red '# reviews\nFixed (test first).\n'
# review of 30/12: a later "no" in other words, or a quoted / conditional "ok", must not leave the file green
for l in 'CHANGES NEEDED' '**CHANGES NEEDED**' 'NOT APPROVED' 'CHANGES REQUESTED' 'Verdict: `changes`' 'Verdict: needs changes' \
  'Verdict: do not merge' 'Verdict: rejected' 'VERDICT - changes' '## Second pass: changes required' '**Do not merge yet.** F1 is open.'; do
  rv "a later '$l' is red" red "Verdict: ok\n\n## later\n$l\n"; done
for l in '> Verdict: ok' 'Verdict: ok once F1 is fixed' 'Verdict: ok only if F1 is fixed' '**Verdict:** ok after the fix lands' 'APPROVED once F1 is fixed'; do
  rv "'$l' does not turn a changes file green" red "VERDICT: changes\n\n$l\n"; done
rv "a fenced example does not turn a changes file green" red 'VERDICT: changes\n\n```\nverdict: ok\nAPPROVED\n```\n'
rv "**Verdict:** ok with a bold colon" ok '# review\n\n\n\n\n\n\n**Verdict:** ok\n'
rv "an ok after a fenced block still counts" ok '# review\n```\nx\n```\n\nVERDICT: ok\n'
rm -rf "${vr:?}" "${vb:?}"
# second review of 30/12: only known forms of "ok" count, and a "no" may be followed by its reason. The function alone (fast).
vt=$(mktemp -d); eval "$(sed -n '/^review_ok() /,/^. \$1; }$/p' $skill/done-check.sh)"
# <ok|red> <text before> <case...>: the check names the cases that came out wrong
vmany() { local want=$1 pre=$2 c got bad=(); shift 2
  for c; do printf '%s\n' "${(g::)pre}${(g::)c}" > $vt/r.md; review_ok $vt/r.md && got=ok || got=red; [ $got = $want ] || bad+=("$c"); done
  [ ${#bad} = 0 ] || print -r -- "  wrong: ${(j: | :)bad}"; vbad=${#bad}; }
pad='# review\n\n\n\n\n\n'
vmany red "${pad}VERDICT: ok\n\n" 'Changes needed: F1 is open' 'CHANGES NEEDED: fix F1.' 'CHANGES NEEDED (2 findings)' 'Not approved: F1' \
  'NOT APPROVED - F1 open' 'Not ok to merge.' 'Do not merge: F1' 'Do not merge until F1 is fixed.' 'BLOCKED: rebase first' 'CHANGES: F1' 'REJECTED' \
  '## Second pass: not ok' '## Second pass: rejected' '## Second pass: needs changes' '## Final verdict: rejected' 'Final verdict: rejected' \
  'Final verdict: needs changes' 'Overall verdict: not ok' '1. Verdict: rejected' '+ Verdict: rejected' 'Round 2: rejected' 'Round 2: not ok' \
  '## 2. The fixes (3686df5a0): not ok' 'Changes requested by the second pass.' 'The verdict is changes.' '| verdict | changes |' 'Verdict → changes' \
  'Verdict:\nchanges' '## Verdict\nchanges' '## Verdict\n\nCHANGES NEEDED: F1' '## Pass 2 (was: APPROVED): changes' '```x``` note\nVerdict: rejected'
check "done-check review: a later no is red, with or without its reason" '[ $vbad = 0 ]'
vmany red "${pad}VERDICT: changes\n\n" 'Verdict: ok? No, F1 is open' 'Verdict: ok - not yet, F1 open' 'Verdict: ok to merge once F1 is fixed' \
  'Verdict: ok to land once F1 is fixed' 'Verdict: ok, but do not merge' 'Verdict: ok, but F1 must be fixed first' 'Verdict: ok with changes' \
  'Verdict: ok pending F1' 'Verdict: ok, assuming F1 is fixed' 'Verdict: ok subject to F1' 'Verdict: ok as soon as F1 is fixed' \
  'Verdict: ok to merge, but only after F1' 'Verdict: ok to merge when CI is green' 'Verdict: ok until F1' 'Verdict: approved with changes' \
  'Verdict: ok except F1' 'Verdict: ok for slice 1, slice 2 changes' 'Verdict: ok for A; changes for B' 'Verdict: ok (once F1 is fixed)' \
  'Verdict: ok. Merge only once F1 is fixed.' '## Not yet: APPROVED' '## Second pass: ok once F1 is fixed' '~~~\n```\nVERDICT: ok\n~~~' \
  '````\n```\nVERDICT: ok\n```\n````' '```\n<!-- job 1 · verdict ok -->\n```' '    VERDICT: ok' '<!--\nVERDICT: ok\n-->' '<!-- job 1 · verdict ok-with-changes -->'
check "done-check review: a conditional, partial or quoted ok does not turn a changes file green" '[ $vbad = 0 ]'
vmany ok '' '<!-- review · verdict ok -->' '<!-- review · verdict ok · x -->'
check "done-check review: the one-line comment header is a verdict" '[ $vbad = 0 ]'
vmany red '' '# r\nExpected verdict ok; F1 is a blocker.' '# r\nThe first pass had verdict ok but this one found a bug.' '<!-- job 1 · verdict ok-with-changes -->'
check "done-check review: an ok in the prose of the header is no verdict" '[ $vbad = 0 ]'
vmany ok "${pad}VERDICT: changes\n\n" 'VERDICT: ok' 'APPROVED.' 'APPROVED!' '✅ APPROVED' '__APPROVED__' '`APPROVED`' 'Verdict: **ok**' 'VERDICT - ok' 'Verdict — ok' \
  '## Verdict: ok to merge' '## Verdict\n\nok' '## Verdict\nAPPROVED' 'Final verdict: ok' '**Final verdict: ok to land**' '## Second pass: ok' \
  '## Second pass: APPROVED (head abc)' 'Verdict: ok, no changes needed' 'Verdict: ok. No changes needed.' 'Verdict: ok (was changes needed)' \
  'Verdict: ok (first pass said CHANGES)' 'Verdict: ok — nothing BLOCKED' 'Verdict: ok. If F3 bites later, file it.' 'Verdict: ok (after two rounds)' \
  'Verdict: ok (after the fixes in abc)' 'Round 3: head b758e55ee, verdict ok. Open notes' '```x``` note\nVERDICT: ok' '## Run 1: not ok\n\n## Run 4 (after the evidence): ok'
check "done-check review: a real approval turns it green" '[ $vbad = 0 ]'
vmany ok "${pad}VERDICT: ok\n\n" 'Verdict history: changes, then ok' 'Verdicts of the earlier runs are below.' '- `verdict.ts`: fine' '- **`verdict.ts`:** known' \
  'Verdict covers the code only.' '## No changes needed' 'No changes needed.' \
  '# Earlier review, of c44cf83b5 (verdict then: not ok)' 'Re-review of f1b: fixed. First review (verdict then: changes needed); kept below.'
check "done-check review: a line that only mentions a verdict is not a no" '[ $vbad = 0 ]'
rm -rf "${vt:?}"
# gates verify, 29/12: the done file, the review, gates.json and R2-INDEX.tsv committed after the gates made the receipt red
pr=$(mktemp -d); pb=$(mktemp -d); git -C $pr init -q -b main; pc() { git -C $pr add -A; git -C $pr -c user.email=t@t -c user.name=t commit -q -m "$1"; }
mkdir -p $pr/src $pr/docs/prices $pr/docs/evidence; echo a > $pr/README.md; echo p > $pr/docs/prices/p.tsv; echo i > $pr/docs/evidence/R2-INDEX.tsv; pc base
git -C $pr checkout -q -b it5; echo 1 > $pr/src/a.ts; pc "it5: work"; pg=$(git -C $pr rev-parse HEAD)
printf 'src/*\ttrue web\tsrc docs/prices docs/briefs/read.done.md\ndocs/named/*\ttrue named\tsrc\n' > $pb/map.tsv
$skill/gates.sh run $pr it5 --map $pb/map.tsv --out $pb --no-heavy > /dev/null
pv() { out=$($skill/gates.sh verify $pb/it5.gates.json $pr $(git -C $pr rev-parse HEAD) --map ${1:-$pb/map.tsv} --base main 2>&1); rc=$?; }
# <name> <ok|red> <path> ...: one commit on the gated head that writes these paths
pt() { git -C $pr checkout -q -B t5 $pg; for f in "${@:3}"; do mkdir -p $pr/${f:h}; echo x >> $pr/$f; done; pc "it5: $1"; pv
  if [ $2 = ok ]; then check "gates verify after the gates: $1" '[ $rc = 0 ] && [[ $out == *"no gate reads what changed since the gated head"*"gates verified it5 @"* ]]'
  else check "gates verify after the gates: $1" '[ $rc = 1 ] && [[ $out == *"another tree"* ]]'; fi; }
pt "done file, review, walk, gates.json and R2-INDEX.tsv pass" ok docs/briefs/it5.walk.md docs/briefs/it5.done.md docs/briefs/it5.run2.review.md docs/briefs/it5.gates.json docs/evidence/R2-INDEX.tsv
pt "code is red" red docs/briefs/it5.done.md src/a.ts
pt "another document no gate reads passes" ok docs/briefs/notes.md
pt "an evidence file is red (a suite may read it)" red docs/evidence/x/a.dxf
pt "a report name inside a folder a command reads is red" red docs/prices/x.done.md
pt "a report a command names is red" red docs/briefs/read.done.md
pt "a report a map rule matches is red" red docs/named/x.done.md
git -C $pr checkout -q -B t5 $pg; mkdir -p $pr/docs/briefs; git -C $pr mv src/a.ts docs/briefs/a.done.md; pc "it5: moved"; pv
check "gates verify after the gates: code moved to a report name is red" '[ $rc = 1 ] && [[ $out == *"another tree"* ]]'
printf 'src/*\ttrue web\n' > $pb/whole.tsv; git -C $pr checkout -q -B t5 $pg; mkdir -p $pr/docs/briefs; echo x > $pr/docs/briefs/it5.done.md; pc "it5: done"; pv $pb/whole.tsv
check "gates verify after the gates: a command with no deps column reads the whole tree, so red" '[ $rc = 1 ] && [[ $out == *"another tree"* ]]'
printf 'src/*\ttrue web\tsrc\ndocs/named/*\ttrue named\tsrc\n*\ttrue last\tdocs/briefs' > $pb/nonl.tsv
git -C $pr checkout -q -B t5 $pg; mkdir -p $pr/docs/briefs; echo x > $pr/docs/briefs/it5.done.md; pc "it5: done"; pv $pb/nonl.tsv
check "gates verify after the gates: the map's last row counts without a final newline" '[ $rc = 1 ] && [[ $out == *"another tree"* ]]'
rm -rf "${pr:?}" "${pb:?}"
pf=$tmp/pm2.json; printf '{"bounces":[],"events":[{"at":"2026-12-05T05:05"}]}' > $pf; chmod 644 $pf
out=$($skill/pmlog.sh add $pf events what=x); rc=$?; check "pmlog: a list the metrics do not read is refused" '[ $rc = 1 ] && [[ $out == "BAD events: no such list"* ]]'
$skill/pmlog.sh add $pf bounces what=x >/dev/null; check "pmlog: the file keeps its mode" '[ "$(stat -f %Lp $pf)" = 644 ]'
out=$($skill/pmlog.sh check $pf); check "pmlog check: a dead list is reported" '[[ $out == *"BAD events: a list the metrics do not read"* ]]'
pl=$tmp/pub2.log; echo "published 1" > $pl; $w probe-m2 --publish-log $pl --once >/dev/null
echo "err at 10:01" >> $pl; out1=$($w probe-m2 --publish-log $pl --once); echo "err at 10:02" >> $pl; out2=$($w probe-m2 --publish-log $pl --once)
echo "not published: x" >> $pl; out3=$($w probe-m2 --publish-log $pl --once)
check "watch: one METRICS per stretch of failures; 'not published' is a failure" '[ "$out1" = "METRICS err at 10:01" ] && [ -z "$out2" ] && [ -z "$out3" ]'
echo "published 2" >> $pl; $w probe-m2 --publish-log $pl --once >/dev/null; echo "not published: y" >> $pl
out=$($w probe-m2 --publish-log $pl --once); check "watch: a new failure after a success wakes again" '[ "$out" = "METRICS not published: y" ]'
while IFS=$'\t' read -r want gc; do
  gc=${gc//\\n/$'\n'}; got=$([ -n "$(sg "$gc")" ] && echo DENY || echo allow)
  check "guard: $want ${gc//$'\n'/\\n}" '[ $got = $want ]'
done < $skill/tests/guard-cases.tsv
sgc() { python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' "$1" "$2" | $skill/session-guard.sh; }
while IFS=$'\t' read -r want gd gc; do
  got=$([ -n "$(sgc "$gd" "$gc")" ] && echo DENY || echo allow); check "guard in $gd: $want $gc" '[ $got = $want ]'
done < $skill/tests/guard-cwd-cases.tsv
# allow.sh: one lander, and a dated permit for a write to the live database
export MASTER_ALLOW_DIR=$tmp/allow MASTER_ALLOW_WT=$tmp/allow-wt; mkdir -p $tmp/allow-wt/{eds-build-2,deploy-12,qt-face}; $skill/allow.sh land eds-build-2 >/dev/null; $skill/allow.sh db-write deploy-12 60 "deploy brief" >/dev/null
while IFS=$'\t' read -r want gd gc; do
  got=$([ -n "$(sgc "$gd" "$gc")" ] && echo DENY || echo allow); check "guard with permits in ${gd:t}: $want $gc" '[ $got = $want ]'
done < $skill/tests/guard-allow-cases.tsv
out=$($skill/allow.sh land qt-face); check "allow: a second lander is refused" '[ $? = 1 ] && [[ "$out" == FAILED* ]]'
$skill/allow.sh land --clear >/dev/null; check "allow: after --clear nobody may push to main" '[ -n "$(sgc /U/schuco-wt/eds-build-2 "git push origin HEAD:main")" ]'
print "1 old" > $MASTER_ALLOW_DIR/db-write.deploy-12; check "allow: an expired permit does not count" '[ -n "$(sgc /U/schuco-wt/deploy-12 "npx wrangler d1 migrations apply x --remote")" ]'
$skill/allow.sh list >/dev/null; check "allow: list drops expired permits" '[ ! -e $MASTER_ALLOW_DIR/db-write.deploy-12 ]'
unset MASTER_ALLOW_DIR MASTER_ALLOW_WT
source $skill/tests/allow.zsh   # a permit is written for a folder the guard can meet
source $skill/tests/guard-npm.zsh   # no npm install through a linked node_modules, and the hint about Node
source $skill/tests/guard-suites.zsh   # a full suite by hand, a third one for one item, and the observe / enforce switch
source $skill/tests/guard-saved.zsh   # saved projects of the live database, project 9f666de8 left out
python3 -I -m py_compile $skill/session-guard.py $skill/guard_watch.py 2>/dev/null; check "session-guard.py compiles" '[ $? = 0 ]'; rm -rf $skill/__pycache__

# --- stability fixes (hook cap, stale pids, wake rules, heavy groups, locks, pruning) ---
# on-compact.sh: a stale master-pid file (older than boot, or a pid that is not claude) never makes a session act as master; output is capped.
echo $$ > $tmp/master-pid-probe-m; echo hi > $tmp/checkpoint-probe-m.md
out=$(MASTER_BOOT_EPOCH=$(( $(date +%s) + 100 )) MASTER_HOOK_PID=$$ $skill/on-compact.sh); check "hook ignores a master-pid file older than boot" '[ -z "$out" ]'
out=$(MASTER_CLAUDE_MATCH=no-such-program-xyz MASTER_HOOK_PID=$$ $skill/on-compact.sh); check "hook ignores a pid that is not claude" '[ -z "$out" ]'
head -c 30000 /dev/zero | tr '\0' 'a' > $tmp/checkpoint-probe-m.md
out=$(MASTER_HOOK_PID=$$ $skill/on-compact.sh </dev/null); check "hook stays under the 10,000-char hook cap, says (cut) and lists the whole checkpoint to Read" '[ ${#out} -lt 10000 ] && [[ $out == *"(cut)"* ]] && [[ $out == *"READ NOW"*"checkpoint-probe-m.md (the whole checkpoint"* ]]'
# after a compaction: no second Skill load; the rest of SKILL.md from its mark and the role files of the session's folder
mark=$(grep -n compaction-mark $skill/SKILL.md | head -1 | cut -d: -f1)
check "SKILL.md has the compaction mark" '[ -n "$mark" ]'
lp2=$(mktemp -d); mkdir -p $lp2/.claude; printf '# p\n## Machines\n| Hostname | Role | Master |\n|---|---|---|\n| probe-host | lead | x-lead |\n## Metrics\nx\n' > $lp2/.claude/master-profile.md
echo short > $tmp/checkpoint-probe-m.md
out=$(echo "{\"cwd\": \"$lp2\", \"source\": \"compact\"}" | MASTER_HOST=probe-host MASTER_HOOK_PID=$$ $skill/on-compact.sh)
check "hook: says not to call the Skill tool again" '[[ $out == *"do NOT call the Skill tool for master again"* ]]'
check "hook: lists the rest of SKILL.md from the mark" '[[ $out == *"- $skill/SKILL.md from line $mark to the end"* ]]'
check "hook: lists the role and metrics files of the session's folder (cwd from stdin)" '[[ $out == *"- $skill/role/lead-site.md"$'"'"'\n'"'"'"- $skill/role/lead.md"$'"'"'\n'"'"'"- $skill/ref/metrics.md"* ]] && [[ $out == *"This machine: role lead"* ]]'
check "hook: a short checkpoint is printed whole, not listed" '[[ $out != *"(the whole checkpoint"* ]] && [[ $out == *short* ]]'
# profile.sh --load: the role decides which files master reads (SKILL.md Step 0)
out=$(MASTER_HOST=probe-host $skill/profile.sh --load $lp2)
check "profile --load: lead role + its files + metrics" '[ "$out" = "profile ${lp2:A}/.claude/master-profile.md"$'"'"'\n'"'"'"role lead (host probe-host)"$'"'"'\n'"'"'"read $skill/role/lead-site.md"$'"'"'\n'"'"'"read $skill/role/lead.md"$'"'"'\n'"'"'"read $skill/ref/metrics.md" ]'
sed -i "" "/^## Metrics/,\$d" $lp2/.claude/master-profile.md; printf '| probe-site | site of the lead | x-site |\n' >> $lp2/.claude/master-profile.md
out=$(MASTER_HOST=probe-site $skill/profile.sh --load $lp2); check "profile --load: 'site of the lead' is a site" '[[ $out == *"role site (host probe-site)"*"read $skill/role/site.md"* ]] && [[ $out != *metrics* ]]'
out=$(MASTER_HOST=nowhere $skill/profile.sh --load $lp2); check "profile --load: a host not in the table → role unknown, no role files" '[[ $out == *"role unknown (host nowhere"* ]] && [[ $out != *"read "* ]]'
printf '# p\n' > $lp2/.claude/master-profile.md
out=$($skill/profile.sh --load $lp2); check "profile --load: no Machines table → lone, no role files" '[[ $out == *"role lone"* ]] && [[ $out != *"read "* ]]'
for f in ${(f)"$(MASTER_HOST=probe-host $skill/profile.sh --load $lp2 | sed -n 's/^read //p')"} $skill/role/lead-site.md $skill/role/lead.md $skill/role/site.md $skill/ref/metrics.md; do check "profile --load file exists: ${f:t}" '[ -f $f ]'; done
# review: nothing enforced the compaction settings; a master started without start-master.sh gets a LINT line
out=$(MASTER_CLAUDE_CMD="claude -n schuco-lead --remote-control" $skill/profile.sh --load $lp2)
check "profile --load: a claude without --autocompact → LINT compaction" '[[ $out == *"LINT compaction: this claude was not started with --autocompact"* ]]'
out=$($skill/profile.sh --load $lp2); check "profile --load: with --autocompact → no LINT" '[[ $out != *LINT* ]]'
# 31/12: after a crash of the Mac four sessions were dead and the board still said they ran
rs=$tmp/restart; mkdir -p $rs/state $rs/panics $lp2/.claude; printf '# p\n## Machines\n| Hostname | Role | Master name |\n|---|---|---|\n| probe-host | lead | probe-rl |\n' > $lp2/.claude/master-profile.md
git init -q --bare $rs/o.git; for i in rs-dirty rs-clean rs-ahead; do git clone -q $rs/o.git $rs/$i 2>/dev/null; git -C $rs/$i -c user.email=t@t -c user.name=t commit -q --allow-empty -m a; git -C $rs/$i push -q origin HEAD:refs/heads/$i; git -C $rs/$i fetch -q; done
echo x > $rs/rs-dirty/a; echo y > $rs/rs-dirty/b; git -C $rs/rs-ahead -c user.email=t@t -c user.name=t commit -q --allow-empty -m b
printf 'rs-dirty probe-rl\nrs-clean probe-rl\nrs-ahead probe-rl\nrs-live probe-rl\nrs-other other-lead\n' > $rs/state/session-masters.log
for i in rs-dirty rs-clean rs-ahead rs-live rs-other; do echo "$i $rs/$i"; done > $rs/state/repos.log
echo c > $rs/state/checkpoint-probe-rl.md; now=$(date +%s)
(exec -a "claude --model opus -n rs-live --autocompact 200k take over from claude -n rs-clean today" sleep 60) & rs_pid=$!
rl() { out=$(MASTER_HOST=probe-host MASTER_STATE_DIR=$rs/state MASTER_PANIC_DIR=$rs/panics MASTER_BOOT_EPOCH=$1 $skill/profile.sh --load $lp2); line=$(print -r -- "$out" | grep '^RESTART'); }
rl $((now - 600)); check "restart: a checkpoint written after the boot → no line" '[ -z "$line" ]'
rl $((now + 600)); check "restart: one line with the time, the dead sessions of this master only, not the one that runs" '[ $(print -r -- "$line" | grep -c .) = 1 ] && [[ $line == *"$(date -r $((now + 600)) "+%d/%m %H:%M")"* && $line == *"rs-dirty, rs-clean, rs-ahead"* && $line != *rs-live* && $line != *rs-other* ]]'
check "restart: names the worktree with open changes and the one with commits that are not on origin, not the clean one" '[[ $line == *"$rs/rs-dirty (2 files not committed)"* && $line == *"$rs/rs-ahead (1 commit not pushed)"* && $line != *"$rs/rs-clean"* ]]'
check "restart: no crash report → says so" '[[ $line == *"no crash report"* ]]'
echo p > $rs/panics/panic-full-probe.panic; touch -t 202601010000 $rs/panics/panic-full-old.panic
rl $((now + 600)); check "restart: a crash report since the checkpoint is named, an old one is not" '[[ $line == *"$rs/panics/panic-full-probe.panic"* && $line != *panic-full-old* ]]'
# a review found (31/12): macOS moves older reports to Retired/; a folder that is gone was silent; "none" read as "all is well"
mkdir -p $rs/panics/Retired; mv $rs/panics/panic-full-probe.panic $rs/panics/Retired/; echo "rs-gone probe-rl" >> $rs/state/session-masters.log; echo "rs-gone $rs/rs-gone" >> $rs/state/repos.log
rl $((now + 600)); check "restart: a report in Retired/ is found; a session whose folder is gone is said to be not checked" '[[ $line == *"$rs/panics/Retired/panic-full-probe.panic"* && $line == *"; not checked, folder gone or not on record: rs-gone."* ]]'
git init -q $rs/rs-lone; git -C $rs/rs-lone -c user.email=t@t -c user.name=t commit -q --allow-empty -m a; echo "rs-lone probe-rl" >> $rs/state/session-masters.log; echo "rs-lone $rs/rs-lone" >> $rs/state/repos.log
rl $((now + 600)); check "restart: in a repo without a remote no commit counts as not pushed" '[[ $line == *rs-lone* && $line != *"$rs/rs-lone"* ]]'
echo "rs-twin probe-rl" >> $rs/state/session-masters.log; echo "rs-twin $rs/rs-dirty" >> $rs/state/repos.log
rl $((now + 600)); check "restart: two dead sessions in one folder: the folder once" '[[ $line == *rs-twin* && $line == *rs-dirty\ \(* && ${line#*rs-dirty \(} != *rs-dirty\ \(* ]]'
mv $rs/state/session-masters.log $rs/sm.log; rl $((now + 600)); check "restart: no session on record → says so, and does not say all is well" '[[ $line == *"no longer run: none on record"*"read the board"* && $line == *"none found"* ]]'; mv $rs/sm.log $rs/state/session-masters.log
b=$(unset MASTER_BOOT_EPOCH; . $skill/lib.sh; boot_epoch); check "restart: the real boot time is one number in the past" '[[ $b == <1000000000-> ]] && [ $b -le $(date +%s) ]'
rm "${rs:?}/state/checkpoint-probe-rl.md"; rl $((now + 600)); check "restart: no checkpoint yet → no line" '[ -z "$line" ]'
kill $rs_pid 2>/dev/null
rm -rf $lp2
# start-master.sh: master compacts near ~400k (Andy 28/12); open-session.sh: sessions near ~150k (review 08-12/12), the global settings untouched
out=$(MASTER_DRY=1 $skill/start-master.sh probe-lead --remote-control); check "start-master: autocompact window + master settings, extra args kept" '[ "$out" = "claude -n probe-lead --autocompact 534k --settings $skill/master-settings.json --remote-control" ]'
out=$($skill/start-master.sh 2>&1); rc=$?; check "start-master no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
# master: Andy's one command (12/12 "mở master thế này rất phức tạp")
mws=$tmp/mws; mkdir -p $mws/Proj/.claude $mws/Solo/.claude
printf '# P\n## Machines\n| Hostname (`scutil`) | Role | Master name |\n|---|---|---|\n| hostA | lead | proj-lead (fixed) |\n| hostB (Mac 2) | site | proj-site (`x`) |\n## Other\n' > $mws/Proj/.claude/master-profile.md
printf '# S\n' > $mws/Solo/.claude/master-profile.md
out=$(cd $mws/Proj && MASTER_DRY=1 MASTER_HOST=hostA MASTER_WORKSPACE=$mws $skill/master); check "master: lead name from this Mac's Machines row" '[ "$out" = "cd ${mws:A}/Proj && screen -S m-proj -t proj-lead $skill/start-master.sh proj-lead --remote-control=proj-lead /master" ]'
out=$(MASTER_DRY=1 MASTER_HOST=hostB MASTER_WORKSPACE=$mws $skill/master proj); check "master <project>: case-insensitive, host cell's first word matches" '[[ $out == *" proj-site --remote-control=proj-site /master" ]]'
out=$(MASTER_DRY=1 MASTER_HOST=hostZ MASTER_WORKSPACE=$mws $skill/master proj 2>&1); rc=$?; check "master: a Machines table without this Mac → refuse, no guessed name" '[ $rc = 1 ] && [[ $out == *"not in the Machines table"* ]]'
out=$(MASTER_DRY=1 MASTER_HOST=hostZ MASTER_WORKSPACE=$mws $skill/master solo); check "master: no Machines table → <project>-lead" '[[ $out == *" solo-lead --remote-control=solo-lead /master" ]]'
out=$(MASTER_DRY=1 MASTER_HOST=hostA MASTER_WORKSPACE=$mws $skill/master proj); check "master-names: -n, Remote Control name and screen title all hold the project" '[[ $out == *" -t proj-lead "* && $out == *"start-master.sh proj-lead --remote-control=proj-lead /master" ]]'
out=$(MASTER_DRY=1 $skill/start-master.sh probe-lead --remote-control=probe-lead /master); check "master-names: start-master keeps --remote-control=<name> glued, prompt separate" '[[ $out == "claude -n probe-lead "*" --remote-control=probe-lead /master" ]]'
out=$(MASTER_DRY=1 MASTER_WORKSPACE=$mws $skill/master nope 2>&1); rc=$?; check "master: unknown project → exit 2" '[ $rc = 2 ]'
for js in master-settings.json session-settings.json; do
  v=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["env"]["CLAUDE_AUTOCOMPACT_PCT_OVERRIDE"])' $skill/$js 2>/dev/null)
  check "$js sets CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=75" '[ "$v" = 75 ]'
done
grep -q -- '--autocompact ${MASTER_AUTOCOMPACT:-200k} --settings' $skill/open-session.sh; check "launched sessions get the 200k autocompact window" '[ $? = 0 ]'
rm -f $tmp/master-pid-probe-m $tmp/checkpoint-probe-m.md

# checkpoint.sh: a corrupt count file does not break the tick
echo garbage > $tmp/checkpoint-probe-zz.count; out=$($skill/checkpoint.sh tick probe-zz 2>&1); check "checkpoint tick survives a corrupt count file" '[[ $out == "checkpoint due (no checkpoint yet) → read ~/.claude/skills/master/ref/checkpoint.md" ]] && [ "$(cat $tmp/checkpoint-probe-zz.count)" = 1 ]'
rm -f $tmp/checkpoint-probe-zz.count

# lib.sh locks: a stale lock is taken over; a fresh one is waited for only briefly, never forever
mkdir $tmp/state.lock; touch -t 202001010000 $tmp/state.lock
check "state_lock takes over a stale lock" 'zsh -c "source $skill/lib.sh; state_lock && state_unlock"'
mkdir $tmp/state.lock
t1=$SECONDS; zsh -c "MASTER_LOCK_WAIT=2; source $skill/lib.sh; state_lock; echo \$?" > $tmp/lockrc
check "state_lock gives up after its wait, lock untouched" '[ "$(cat $tmp/lockrc)" = 1 ] && [ -d $tmp/state.lock ] && [ $((SECONDS-t1)) -lt 5 ]'
rmdir $tmp/state.lock
# 8 writers each read the line count, wait, then append count+1: only the lock keeps the numbers unique
: > $tmp/windows.log; for i in {1..8}; do (zsh -c "source $skill/lib.sh; state_lock; n=\$(wc -l < $tmp/windows.log); sleep 0.1; echo \$((n+1)) >> $tmp/windows.log; state_unlock" &) ; done; sleep 4
check "locked read-modify-write appends keep every line" '[ $(wc -l < $tmp/windows.log) = 8 ] && [ $(sort -u $tmp/windows.log | wc -l) = 8 ]'
: > $tmp/windows.log
# the sweep keeps a line appended during its run and does not bring back a line closed during its run
printf '#!/bin/zsh\nsleep 3\nexit 0\n' > $tmp/osa-slow; chmod +x $tmp/osa-slow
(script -q /dev/null zsh -c "exec -a 'claude -n probe-sk-$$' sleep 40" </dev/null >/dev/null 2>&1 &); sleep 1
sk=$(ps -axo tty=,command= | awk -v n="claude -n probe-sk-$$" 'index($0, n) && $1 != "??" {print $1; exit}')
if [ -n "$sk" ]; then
  printf '777 /dev/ttys999 probe-dead2\n888 /dev/%s probe-keep\n889 /dev/%s probe-gone\n' $sk $sk > $tmp/windows.log
  MASTER_OSASCRIPT=$tmp/osa-slow $skill/close-session.sh --sweep > $tmp/sweep-out 2>&1 & swp=$!; sleep 1
  zsh -c "source $skill/lib.sh; state_lock; grep -v ' probe-gone\$' $tmp/windows.log > $tmp/wl.new; echo '555 /dev/ttys998 probe-new' >> $tmp/wl.new; cp $tmp/wl.new $tmp/windows.log; state_unlock"
  wait $swp
  check "sweep keeps a line appended during its run, drops one closed during it" 'grep -q " probe-new\$" $tmp/windows.log && grep -q " probe-keep\$" $tmp/windows.log && ! grep -q " probe-gone\$" $tmp/windows.log && ! grep -q " probe-dead2\$" $tmp/windows.log'
  pkill -f "claude -n probe-sk-$$"; sleep 1
else echo "skip: sweep-during-appends check (no pty)"; fi
: > $tmp/windows.log

# close-session --sweep prunes launchers of sessions that are not running (older than 1 day only)
touch -t 202001010000 $tmp/launch-probe-old-$$.sh $tmp/launch-probe-old-$$.command; touch $tmp/launch-probe-new-$$.sh
$skill/close-session.sh --sweep >/dev/null
check "sweep deletes old launchers of dead sessions, keeps new ones" '[ ! -e $tmp/launch-probe-old-$$.sh ] && [ ! -e $tmp/launch-probe-old-$$.command ] && [ -e $tmp/launch-probe-new-$$.sh ]'

# 16/12: prune_launchers used ${0:A:h} inside a function ($0 = the function name), so without MASTER_STATE_DIR it pruned
# "<cwd>/state" and the real state/ kept 197 old launchers.
ps_=$(mktemp -d); cp $skill/close-session.sh $skill/lib.sh $skill/perf-event.sh $ps_/ 2>/dev/null; mkdir -p $ps_/state
touch -t 202001010000 $ps_/state/launch-probe-gone-$$.sh
(cd $tmp && env -u MASTER_STATE_DIR $ps_/close-session.sh --sweep >/dev/null 2>&1)
check "sweep prunes old launchers in the skill's own state/ (no MASTER_STATE_DIR)" '[ ! -e $ps_/state/launch-probe-gone-$$.sh ]'
rm -rf $ps_

# worktree-done.sh: the cloud-tests start folder is skipped by name, landed and clean or not
kf=$(mktemp -d); kf=${kf:A}; git -C $kf init -q -b main repo; git -C $kf/repo -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
git -C $kf/repo worktree add -q --detach $kf/schuco-cloud-tests/folder; git -C $kf/repo worktree add -q --detach $kf/other
git -C $kf/repo worktree add -q $kf/schuco-keep/w -b keep-w 2>/dev/null
check "worktree-done: a folder set aside to keep (*-keep) is never removed" '$skill/worktree-done.sh $kf/schuco-keep/w | grep -q "^kept .*/w: kept for good"'
check "worktree-done keeps the cloud-tests start folder" '$skill/worktree-done.sh $kf/schuco-cloud-tests/folder | grep -q "^kept .*/folder: kept for good"'
MASTER_WT_MIN_AGE_H=0 $skill/worktree-done.sh --sweep $kf/repo >/dev/null
check "worktree-done --sweep keeps the cloud-tests start folder" '[ -d $kf/schuco-cloud-tests/folder ]'
mkdir $kf/bin; printf '#!/bin/sh\nexit 1\n' > $kf/bin/lsof; chmod +x $kf/bin/lsof
check "worktree-done: lsof does not work → kept" 'PATH=$kf/bin:$PATH $skill/worktree-done.sh $kf/other | grep -q "^kept .*lsof"'
rm $kf/bin/lsof; printf '#!/bin/sh\ncase "$*" in *" status "*) exit 128;; esac\nexec %s "$@"\n' $(whence -p git) > $kf/bin/git; chmod +x $kf/bin/git
check "worktree-done: git status does not work → kept" 'PATH=$kf/bin:$PATH $skill/worktree-done.sh $kf/other | grep -q "^kept .*git status"'
git -C $kf/repo worktree add -q --detach $kf/zoo-keep
check "worktree-done: an item whose own name ends in -keep goes" '$skill/worktree-done.sh $kf/zoo-keep | grep -q "^removed "'
check "worktree-done removes another landed clean worktree" '$skill/worktree-done.sh $kf/other | grep -q "^removed "'
rm -rf $kf

# perf-log.sh: events.log lines older than the keep time are trimmed
mt=$(mktemp -d); mkdir $mt/perf; printf '2020-01-01T00:00:00\tmark\t-\told\n%s\tmark\t-\tnew\n' "$(date +%FT%T)" > $mt/perf/events.log
MASTER_STATE_DIR=$mt MASTER_PERF_DIAG_DIRS=$mt/none $skill/perf-log.sh; check "perf-log trims old events.log lines" '! grep -q "	old" $mt/perf/events.log && grep -q "	new" $mt/perf/events.log'
rm -rf $mt

# watch.sh: SWEPT (09/12 watch-scope: the sweep is machine-wide, a watch wakes only for its own master's sessions closed or for a
# suspect under its own --repo / --briefs dirs; the old four tests woke every watch for any sweep result and were rewritten)
sd=$tmp/swd; mkdir -p $sd; sd=${sd:A}   # the watch resolves its dirs (/var → /private/var)
printf '#!/bin/zsh\ncat %s/sweep-out\n[ -f %s/closed-out ] && cp %s/closed-out %s/sweep-closed-probe-sw\nexit 0\n' $tmp $tmp $tmp $tmp > $tmp/fakesweep; chmod +x $tmp/fakesweep
sw() { MASTER_SWEEP_CMD=$tmp/fakesweep MASTER_SWEEP_EVERY=1 $w probe-sw --briefs $sd --every 1 > $tmp/sw-out 2>&1 & swp=$!; }
rm -f $tmp/closed-out
echo "swept 0, orphans 0, suspects 1 (123 5000s $sd/x)" > $tmp/sweep-out; sw; sleep 4
check "watch: a suspect under its own dir wakes with SWEPT" '! kill -0 $swp 2>/dev/null && grep -q "^SWEPT suspect: 123 5000s $sd/x" $tmp/sw-out'
echo "swept 0, orphans 0, suspects 1 (123 9000s $sd/x)" > $tmp/sweep-out; sw; sleep 4
check "watch: the same own suspect (older now) stays silent" 'kill -0 $swp 2>/dev/null'; kill $swp 2>/dev/null; wait $swp 2>/dev/null; sleep 1
echo "swept 0, orphans 0, suspects 1 (456 100s /elsewhere/y)" > $tmp/sweep-out; sw; sleep 4
check "watch: a suspect outside its dirs wakes nobody" 'kill -0 $swp 2>/dev/null'; kill $swp 2>/dev/null; wait $swp 2>/dev/null; sleep 1
echo "swept 3, orphans 2" > $tmp/sweep-out; echo "other-sess other-master" > $tmp/closed-out; sw; sleep 4
check "watch: another master's session closed wakes nothing" 'kill -0 $swp 2>/dev/null'; kill $swp 2>/dev/null; wait $swp 2>/dev/null; sleep 1
printf 'other-sess other-master\nown-sess probe-sw\n' > $tmp/closed-out; sw; sleep 4
check "watch: its own session closed wakes with SWEPT" '! kill -0 $swp 2>/dev/null && grep -q "^SWEPT closed: own-sess$" $tmp/sw-out'
echo "swept 0, orphans 0, suspects 1 (789 7000s /private/tmp/claude-501/${sd//[\/.]/-}/abc/job)" > $tmp/sweep-out; rm -f $tmp/closed-out; sw; sleep 4
check "watch: a suspect in the scratchpad of a session started in its own dir wakes with SWEPT" '! kill -0 $swp 2>/dev/null && grep -q "^SWEPT suspect: 789 " $tmp/sw-out'
rm -rf $tmp/watch-probe-sw $sd $tmp/closed-out

# close-session --sweep: records which master's sessions it closed and prunes master records of sessions no longer registered
printf 'screen /dev/ttys998 sweepdead-%s\n' $$ > $tmp/windows.log
printf 'sweepdead-%s mX\ngone-%s mY\n' $$ $$ > $tmp/session-masters.log
MASTER_SCREEN=$stub/screen-noop $skill/close-session.sh --sweep --master mX >/dev/null
check "sweep: a closed session is listed with its master, master records are pruned" '[ "$(cat $tmp/sweep-closed-mX)" = "sweepdead-$$ mX" ] && [ ! -s $tmp/session-masters.log ]'
printf 'screen /dev/ttys994 plain-%s\n' $$ > $tmp/windows.log; : > $tmp/session-masters.log; echo stale > $tmp/sweep-closed-mX
MASTER_SCREEN=$stub/screen-noop $skill/close-session.sh --sweep >/dev/null
check "a plain sweep never rewrites sweep-closed (only a scoped sweep reports)" '[ "$(cat $tmp/sweep-closed-mX)" = stale ]'
rm -f $tmp/windows.log $tmp/session-masters.log $tmp/sweep-closed-mX $tmp/sweep-closed-mA
# project B's sweep never closes project A's dead session (and A's never B's); records without a master are cleanup for anyone
printf 'screen /dev/ttys991 sc-a-%s\nscreen /dev/ttys992 sc-b-%s\nscreen /dev/ttys993 sc-old-%s\n' $$ $$ $$ > $tmp/windows.log
printf 'sc-a-%s mA\nsc-b-%s mB\n' $$ $$ > $tmp/session-masters.log
out=$(MASTER_SCREEN=$stub/screen-noop $skill/close-session.sh --sweep --master mA)
check "sweep --master A closes A's and unrecorded dead sessions, keeps B's" '[ "$out" = "swept 2, orphans 0" ] && [ "$(cat $tmp/windows.log)" = "screen /dev/ttys992 sc-b-$$" ] && [ "$(cat $tmp/sweep-closed-mA)" = "sc-a-$$ mA" ] && grep -qx "sc-b-$$ mB" $tmp/session-masters.log'
out=$(MASTER_SCREEN=$stub/screen-noop $skill/close-session.sh --sweep --master mA)
check "sweep --master A again leaves B's session registered" '[ "$out" = "swept 0, orphans 0" ] && grep -q "sc-b-$$" $tmp/windows.log'
out=$(MASTER_SCREEN=$stub/screen-noop $skill/close-session.sh --sweep --master mB)
check "sweep --master B closes B's own dead session" '[ "$out" = "swept 1, orphans 0" ] && [ ! -s $tmp/windows.log ]'

# watch.sh pid file: stale ones never block; an orphaned old watch is replaced
mkdir -p $tmp/watch-probe-st; echo $$ > $tmp/watch-probe-st/pid
MASTER_WATCH_NO_SWEEP=1 MASTER_BOOT_EPOCH=$(( $(date +%s) + 100 )) $w probe-st --every 1 > $tmp/st-out 2>&1 & sp=$!; sleep 2
check "watch: a pid file older than boot is stale" 'kill -0 $sp 2>/dev/null && [ "$(cat $tmp/watch-probe-st/pid)" = $sp ]'; kill $sp 2>/dev/null; wait $sp 2>/dev/null
echo $$ > $tmp/watch-probe-st/pid
MASTER_WATCH_NO_SWEEP=1 $w probe-st --every 1 > $tmp/st-out 2>&1 & sp=$!; sleep 2
check "watch: a pid that is not a watch of this master is stale" 'kill -0 $sp 2>/dev/null && ! grep -q ALREADY $tmp/st-out'; kill $sp 2>/dev/null; wait $sp 2>/dev/null
rm -rf $tmp/watch-probe-st
# the real shape: the old watch runs under a wrapper `zsh -c` (as Claude Code starts background commands) with no claude above it
(MASTER_WATCH_CLAUDE_RE= MASTER_WATCH_NO_SWEEP=1 zsh -c "$w probe-or --every 1; :" >/dev/null 2>&1 &); sleep 2; oldp=$(cat $tmp/watch-probe-or/pid)
MASTER_WATCH_CLAUDE_RE= MASTER_WATCH_NO_SWEEP=1 $w probe-or --every 1 > $tmp/or-out 2>&1 & np=$!; sleep 4
check "watch: an old watch with no claude ancestor is killed at once and replaced" '! kill -0 $oldp 2>/dev/null && kill -0 $np 2>/dev/null && ! grep -q ALREADY $tmp/or-out && [ "$(cat $tmp/watch-probe-or/pid)" = $np ]'; kill $np 2>/dev/null; wait $np 2>/dev/null
rm -rf $tmp/watch-probe-or
# a watch with a claude process above it (fake: argv0 "claude -n …") is not orphaned
(exec -a "claude -n probe-ca-$$" zsh -c "MASTER_WATCH_NO_SWEEP=1 $w probe-ca --every 1 >/dev/null 2>&1; :" &) ; sleep 2; oldp=$(cat $tmp/watch-probe-ca/pid)
MASTER_WATCH_CLAUDE_RE= MASTER_WATCH_NO_SWEEP=1 $w probe-ca --every 1 > $tmp/ca-out 2>&1; rc=$?
check "watch: a watch under a claude process is not orphaned → ALREADY" '[ $rc = 1 ] && [ "$(cat $tmp/ca-out)" = "ALREADY $oldp" ] && kill -0 $oldp 2>/dev/null'
kill $oldp 2>/dev/null; sleep 1; rm -rf $tmp/watch-probe-ca
# TERM ends a watch at once, not after its sleep
MASTER_WATCH_NO_SWEEP=1 $w probe-tm --every 30 >/dev/null 2>&1 & tp=$!; sleep 2; t1=$SECONDS; kill $tp; wait $tp 2>/dev/null
check "watch: TERM ends the loop at once" '[ $((SECONDS-t1)) -lt 3 ] && ! kill -0 $tp 2>/dev/null'
rm -rf $tmp/watch-probe-tm

# watch.sh: a failing channel command is reported once; a silent publish log is reported once
out=$($w probe-ce --channel-cmd "echo boom >&2; exit 3" --once); check "watch: a failing channel command → CHANNEL-ERROR" '[ "$out" = "CHANNEL-ERROR rc=3 boom" ]'
out=$($w probe-ce --channel-cmd "echo boom >&2; exit 3" --once); check "watch: the same channel failure wakes once" '[ -z "$out" ]'
pl=$tmp/stale-publish.log; echo "published 1" > $pl; touch -t 202001010000 $pl
out=$($w probe-ps --publish-log $pl --once); check "watch: a silent publish log wakes once (stale)" '[[ $out == "METRICS stale: publish log not written for "* ]]'
out=$($w probe-ps --publish-log $pl --once); check "watch: the stale publish log does not wake twice" '[ -z "$out" ]'

# heavy.sh: run-time limit, signal forwarding, process group kept after kill -9, xcode lock before slot, lock older than boot
rm -rf $tmp/heavy; h=$skill/heavy.sh
t1=$SECONDS; out=$(MASTER_HEAVY_MAX_RUN=1 $h sleep 20 2>&1); rc=$?
check "heavy: a job over the run limit → exit 124 and one line" '[ $rc = 124 ] && [[ $out == *"run limit"* ]] && [ $((SECONDS-t1)) -lt 10 ]'
MASTER_HEAVY_SLOTS=1 $h sleep 20 & hp=$!; sleep 2
pg=$(cat $tmp/heavy/slot-1/pgid 2>/dev/null)
check "heavy: the slot records the job's process group" '[ -n "$pg" ] && kill -0 -- -$pg 2>/dev/null'
kill -9 $hp; wait $hp 2>/dev/null
out=$(MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=0 $h true 2>&1); rc=$?
check "heavy: kill -9 of heavy.sh keeps the slot held while the job lives" '[ $rc = 75 ] && [ -d $tmp/heavy/slot-1 ]'
[[ $pg == <-> ]] && [ $pg -gt 1 ] && kill -- -$pg 2>/dev/null; sleep 1
out=$(MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=0 $h true 2>&1); rc=$?
check "heavy: the slot is free once the job's group is gone" '[ $rc = 0 ]'
rm -rf $tmp/heavy
MASTER_HEAVY_SLOTS=1 $h sleep 20 & hp=$!; sleep 2; pg=$(cat $tmp/heavy/slot-1/pgid)
kill -TERM $hp; wait $hp 2>/dev/null; rc=$?; sleep 1
check "heavy: TERM reaches the job's group, slot freed, exit 143" '[ $rc = 143 ] && ! kill -0 -- -$pg 2>/dev/null && [ ! -d $tmp/heavy/slot-1 ]'
fx=$tmp/fake-xcodebuild; printf '#!/bin/zsh\necho "$@"\n' > $fx; chmod +x $fx
mkdir -p $tmp/heavy/xcode-lock; echo $$ > $tmp/heavy/xcode-lock/pid
MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=8 $h $fx test -scheme X >/dev/null 2>&1 & hp=$!; sleep 2
check "heavy: a waiter for the xcode lock holds no slot" '[ ! -d $tmp/heavy/slot-1 ]'
kill $hp 2>/dev/null; wait $hp 2>/dev/null; rm -rf $tmp/heavy
mkdir -p $tmp/heavy/slot-1; echo $$ > $tmp/heavy/slot-1/pid
out=$(MASTER_BOOT_EPOCH=$(( $(date +%s) + 100 )) MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=0 $h true 2>&1); rc=$?
check "heavy: a slot dir older than boot is stale" '[ $rc = 0 ]'
rm -rf $tmp/heavy
mkdir -p $tmp/heavy/slot-1; echo $$ > $tmp/heavy/slot-1/pid; echo 1 > $tmp/heavy/slot-1/pgid
touch -t $(date -v-10M +%Y%m%d%H%M) $tmp/heavy/slot-1
out=$(MASTER_HEAVY_MAX_RUN=60 MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=0 $h true 2>&1); rc=$?
check "heavy: a slot older than the run limit (+90 s) is stale whatever its pid says" '[ $rc = 0 ]'
rm -rf $tmp/heavy
mkdir -p $tmp/nobin; for f in /bin/* /usr/bin/*; do [ ${f:t} = timeout ] || [ ${f:t} = gtimeout ] || ln -sf $f $tmp/nobin/${f:t} 2>/dev/null; done
out=$(PATH=$tmp/nobin $h zsh -c 'exit 5' 2>&1); rc=$?
check "heavy: no timeout command → runs unlimited with one note, exit code kept" '[ $rc = 5 ] && [[ $out == *"no timeout / gtimeout"* ]]'
rm -rf $tmp/heavy $tmp/nobin

source $skill/tests/mem-guard.zsh

# watch.sh scope (09/12 watch-scope): a watch wakes only for sessions its own master opened (state/session-masters.log "name master");
# old 3-field windows.log lines with no master record are readable and never crash a watch.
fakes() { # start a fake `claude -n NAME` on its own tty; prints "name tty"
  (script -q /dev/null zsh -c "exec -a 'claude -n $1' sleep 60" </dev/null >/dev/null 2>&1 &); sleep 1
  echo "$1 $(ps -axo tty=,command= | awk -v n="claude -n $1" 'index($0, n) && $1 != "??" {print $1; exit}')"
}
read na ta <<< "$(fakes scope-a-$$)"; read nb tb <<< "$(fakes scope-b-$$)"
printf 'screen /dev/%s %s\nscreen /dev/%s %s\n' $ta $na $tb $nb > $tmp/windows.log
printf '%s scope-mA\n%s scope-mB\n' $na $nb > $tmp/session-masters.log
$w scope-mA --once >/dev/null; $w scope-mB --once >/dev/null
pkill -f "claude -n $nb"; sleep 1
out=$($w scope-mA --once); check "watch scope: A ignores the end of B's session" '[ -z "$out" ]'
out=$($w scope-mB --once); check "watch scope: B reports its own ended session" '[ "$out" = "ENDED $nb" ]'
pkill -f "claude -n $na"; sleep 1
out=$($w scope-mA --once); check "watch scope: A reports its own ended session" '[ "$out" = "ENDED $na" ]'
# old 3-field lines, no masters log: no crash, nothing reported for anybody
rm -f $tmp/session-masters.log
read nc tc <<< "$(fakes scope-c-$$)"; echo "screen /dev/$tc $nc" > $tmp/windows.log
$w scope-mOld --once >/dev/null; pkill -f "claude -n $nc"; sleep 1
out=$($w scope-mOld --once 2>&1); rc=$?; check "watch scope: an unrecorded (old) session crashes nothing and is not reported" '[ $rc = 0 ] && [ -z "$out" ]'
# a state older than the stale limit is a new baseline: events of the gap are not reported
read nd td <<< "$(fakes scope-d-$$)"; echo "screen /dev/$td $nd" > $tmp/windows.log; echo "$nd scope-mS" > $tmp/session-masters.log
$w scope-mS --once >/dev/null; pkill -f "claude -n $nd"; sleep 1
touch -t 202001010000 $tmp/watch-scope-mS/*
out=$($w scope-mS --once); check "watch scope: state older than the stale limit is re-baselined, nothing reported" '[ -z "$out" ]'
: > $tmp/windows.log; rm -f $tmp/session-masters.log; rm -rf $tmp/watch-scope-m*

# watch.sh PROMPT: a live screen session of this master showing a permission prompt wakes once; the same prompt stays silent; after it
# clears and comes back it wakes again; another master's session is skipped (fake screen: a MASTER_SCREEN stub serving a fixture)
read np tp <<< "$(fakes prompt-a-$$)"
printf 'screen /dev/%s %s\n' $tp $np > $tmp/windows.log; echo "$np prompt-mA" > $tmp/session-masters.log
printf '#!/bin/zsh\n[ "$1" = -ls ] && { printf "\\t77.%s\\t(Detached)\\n"; exit 0; }\ncp %s/screen-fixture "$7"\n' $np $tmp > $tmp/screen-prompt; chmod +x $tmp/screen-prompt
pfix() { printf 'ls -la x\n\nDo you want to proceed?\n\xe2\x9d\xaf 1. Yes\n  2. No\n' > $tmp/screen-fixture; }
pfix; export MASTER_SCREEN=$tmp/screen-prompt
na=" · do not press Esc or answer; ask Andy in your own chat"
out=$($w prompt-mA --once); check "watch prompt: a permission prompt on a live screen → one PROMPT line" '[ "$out" = "PROMPT $np Do you want to proceed?$na" ]'
out=$($w prompt-mA --once); check "watch prompt: the same prompt again → no line" '[ -z "$out" ]'
printf 'all done\n' > $tmp/screen-fixture; out=$($w prompt-mA --once); check "watch prompt: the prompt cleared → no line" '[ -z "$out" ]'
pfix; out=$($w prompt-mA --once); check "watch prompt: one blank check in between is not a clear → silent" '[ -z "$out" ]'
printf 'all done\n' > $tmp/screen-fixture; $w prompt-mA --once >/dev/null; $w prompt-mA --once >/dev/null
pfix; out=$($w prompt-mA --once); check "watch prompt: the same prompt back after it cleared → wakes again" '[ "$out" = "PROMPT $np Do you want to proceed?$na" ]'
check "watch prompt: events.log gets the prompt and the time until it cleared, never the question" 'grep -q "	prompt	$np	" $tmp/perf/events.log && grep -qE "	prompt-cleared	$np	[0-9]+s$" $tmp/perf/events.log && ! grep -q "want to proceed" $tmp/perf/events.log'
check "launch prompt: short single-purpose commands, a refused one is not sent again" 'grep -q "mỗi lệnh shell ngắn" $skill/open-session.sh && grep -q "bị từ chối thì không gửi lại" $skill/open-session.sh'
printf 'Do you want to proceed?\n\xe2\x9d\xaf 1. Yes\n  2. No\n\xe2\x9c\xbb Working... (esc to interrupt)\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: a busy screen (esc to interrupt) → no PROMPT" '[ -z "$out" ]'
printf 'echo Do you want to proceed?\nDo you want to proceed?\nran fine\nmore output\n' > $tmp/screen-fixture
out=$($w prompt-mA --once); check "watch prompt: the phrase as tool output with no menu → no PROMPT" '[ -z "$out" ]'
printf 'cat y\n\nDo you want to make this edit to z?\n\xe2\x9d\xaf 1. Yes\n  2. No\n' > $tmp/screen-fixture
out=$($w prompt-mA --once); check "watch prompt: an edit prompt with its menu wakes" '[ "$out" = "PROMPT $np Do you want to make this edit to z?$na" ]'
rm -f $tmp/watch-prompt-mA/asked-*; printf 'all done\n' > $tmp/screen-fixture; $w prompt-mA --once >/dev/null; $w prompt-mA --once >/dev/null
check "watch prompt: a prompt recorded by the old watch (no asked- file) is cleared too" '[ -z "$(print -l $tmp/watch-prompt-mA/prompt-*(N))" ]'
printf 'Do you want to proceed?\n\xe2\x9d\xaf 1. Yes\n  2. No\n\n> \n  ? for shortcuts\n' > $tmp/screen-fixture
out=$($w prompt-mA --once); check "watch prompt: a quoted menu above an idle input box → no PROMPT" '[ -z "$out" ]'
printf 'Do you want to proceed?\no\2401. Yes\n  2. No\n' > $tmp/screen-fixture
out=$($w prompt-mA --once); check "watch prompt: a real screen-4.00 menu line (o + no-break space) → PROMPT" '[ "$out" = "PROMPT $np Do you want to proceed?$na" ]'
printf 'Do you want to proceed?\no\2401. Yes\n  2. No\n\no\240Ch\n  bypass permissions on (shift+tab to cycle)\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: a quoted menu above a real idle input line + footer → no PROMPT" '[ -z "$out" ]'
printf 'Do you want to proceed?\no\2401. Yes\n  2. No\n\no\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: a quoted menu above an empty input line → no PROMPT" '[ -z "$out" ]'
out=$($w prompt-mB --once); check "watch prompt: another master's session is not reported" '[ -z "$out" ]'
printf 'Accessing workspace:\n /x/y\n\n\xe2\x9d\xaf No, exit\n  Yes, I trust this folder\n\nEnter to confirm\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: the folder-trust dialog → PROMPT" '[ "$out" = "PROMPT $np folder-trust dialog (Yes, I trust this folder / No, exit)$na" ]'
printf 'Message from schuco-lead held for approval\n\n\xe2\x9d\xaf Deny\n  Deliver\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: the held-message dialog (Deny / Deliver) → PROMPT" '[ "$out" = "PROMPT $np held message dialog (Deny / Deliver)$na" ]'
printf 'grep said: Yes, I trust this folder and No, exit\nalso Deliver it or Deny it\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: the dialog words inside tool output → no PROMPT" '[ -z "$out" ]'
printf 'Accessing workspace:\n\no\240No, exit\n  Yes, I trust this folder\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: the folder-trust dialog as screen 4.00 draws it → PROMPT" '[ "$out" = "PROMPT $np folder-trust dialog (Yes, I trust this folder / No, exit)$na" ]'
printf '  Deny\n  Deliver\n\no\240\n  ? for shortcuts\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: a quoted Deny/Deliver above an idle input box → no PROMPT" '[ -z "$out" ]'
printf 'Do you trust the files in this folder?\n\n\xe2\x9d\xaf 1. Yes, I trust this folder\n  2. No, exit\n' > $tmp/screen-fixture
rm -f $tmp/watch-prompt-mA/prompt-*; out=$($w prompt-mA --once); check "watch prompt: the numbered folder-trust dialog → PROMPT" '[ "$out" = "PROMPT $np folder-trust dialog (Yes, I trust this folder / No, exit)$na" ]'
# 31/12: a prompt that says it blocks itself wakes only when it still stands after 3 minutes
sfix() { printf '%s\n\nDo you want to proceed?\n\xe2\x9d\xaf 1. Yes\n  2. No\n\nClaude Code will automatically block this\nrequest in %s, to avoid holding up an unattended session\n' $1 $2 > $tmp/screen-fixture; }
blank() { printf 'all done\n' > $tmp/screen-fixture; $w prompt-mA --once >/dev/null; $w prompt-mA --once >/dev/null; }
older() { awk -v s=$1 '{$1 -= s; print}' $tmp/watch-prompt-mA/wait-$np > $tmp/wait-new && mv $tmp/wait-new $tmp/watch-prompt-mA/wait-$np; }
blank; sfix "ls x" "2 minutes"; out=$($w prompt-mA --once); check "watch prompt: one that blocks itself → silent at first" '[ -z "$out" ]'
older 170; sfix "ls x" "40 seconds"; out=$($w prompt-mA --once); check "watch prompt: one that blocks itself, under 3 minutes, its countdown moved → silent" '[ -z "$out" ]'
older 20; sfix "ls x" "5 seconds"; out=$($w prompt-mA --once); check "watch prompt: the same one still there after 3 minutes → PROMPT" '[ "$out" = "PROMPT $np Do you want to proceed?$na" ]'
out=$($w prompt-mA --once); check "watch prompt: … once" '[ -z "$out" ]'
sfix "ls other" "2 minutes"; out=$($w prompt-mA --once); check "watch prompt: another one that blocks itself starts its own 3 minutes" '[ -z "$out" ]'
older 190; blank; sfix "ls other" "2 minutes"; out=$($w prompt-mA --once); check "watch prompt: one that cleared and came back starts again" '[ -z "$out" ]'
pfix; out=$($w prompt-mA --once); check "watch prompt: one without that line wakes at once" '[ "$out" = "PROMPT $np Do you want to proceed?$na" ]'
printf 'Claude Code will automatically block this request in 2 minutes\nDo you trust the files in this folder?\n\n\xe2\x9d\xaf 1. Yes, I trust this folder\n  2. No, exit\n' > $tmp/screen-fixture
out=$($w prompt-mA --once); check "watch prompt: a trust question wakes at once, whatever stands above it" '[ "$out" = "PROMPT $np folder-trust dialog (Yes, I trust this folder / No, exit)$na" ]'
# a review found (31/12): the countdown above the command, a row of such prompts, the words quoted by a command, a line that goes away
cfix() { printf 'Claude Code will automatically block this\nrequest in %s, to avoid holding up an unattended session\n\n%s\n\nDo you want to proceed?\n\xe2\x9d\xaf 1. Yes\n  2. No\n' $2 $1 > $tmp/screen-fixture; }
blank; cfix "ls x" "2 minutes"; out=$($w prompt-mA --once); older 170; cfix "ls x" "40 seconds"; out+=$($w prompt-mA --once); check "watch prompt: the countdown above the command, under 3 minutes → silent" '[ -z "$out" ]'
older 20; cfix "ls x" "5 seconds"; out=$($w prompt-mA --once); cfix "ls y" "2 minutes"; o2=$($w prompt-mA --once); older 190; o3=$($w prompt-mA --once); check "watch prompt: … after 3 minutes → PROMPT; another command there is another prompt with its own 3 minutes" '[[ $out == "PROMPT $np "* && -z "$o2" && $o3 == "PROMPT $np "* ]]'
blank; sfix "ls a" "2 minutes"; out=$($w prompt-mA --once); older 100; sfix "ls b" "2 minutes"; out+=$($w prompt-mA --once); older 90; sfix "ls c" "2 minutes"; o2=$($w prompt-mA --once); check "watch prompt: a row of prompts that block themselves, without a break for 3 minutes → PROMPT" '[ -z "$out" ] && [[ $o2 == "PROMPT $np "* ]]'
# a second review found (31/12): one check without a prompt between two of them is a break in the row
blank; sfix "ls a" "2 minutes"; out=$($w prompt-mA --once); older 100; printf 'working\n' > $tmp/screen-fixture; out+=$($w prompt-mA --once); older 85; sfix "ls b" "2 minutes"; out+=$($w prompt-mA --once); older 170; out+=$($w prompt-mA --once); older 20; o2=$($w prompt-mA --once); check "watch prompt: a row with a break in it starts its 3 minutes anew" '[ -z "$out" ] && [[ $o2 == "PROMPT $np "* ]]'
blank; sfix "ls a" "2 minutes"; out=$($w prompt-mA --once); older 100; printf 'redraw\n' > $tmp/screen-fixture; out+=$($w prompt-mA --once); older 85; sfix "ls a" "10 seconds"; o2=$($w prompt-mA --once); check "watch prompt: … one missed look at the same prompt does not" '[ -z "$out" ] && [[ $o2 == "PROMPT $np "* ]]'
blank; printf 'grep "automatically block this request in 2 minutes" x\n\nDo you want to proceed?\n\xe2\x9d\xaf 1. Yes\n  2. No\n' > $tmp/screen-fixture; out=$($w prompt-mA --once); check "watch prompt: a command that only quotes the words wakes at once" '[[ $out == "PROMPT $np "* ]]'
blank; sfix "ls z" "2 minutes"; $w prompt-mA --once >/dev/null; older 190; out=$($w prompt-mA --once); printf 'ls z\n\nDo you want to proceed?\n\xe2\x9d\xaf 1. Yes\n  2. No\n' > $tmp/screen-fixture; o2=$($w prompt-mA --once); check "watch prompt: its countdown line goes away after the report → not said again" '[[ $out == "PROMPT $np "* && -z "$o2" ]]'
export MASTER_SCREEN=$tmp/no-ui; kill $(ps -axo pid=,command= | awk -v n="claude -n $np" 'index($0,n) && !/awk/ {print $1}') 2>/dev/null
: > $tmp/windows.log; rm -f $tmp/session-masters.log $tmp/screen-fixture; rm -rf $tmp/watch-prompt-m*

# state left by an older watch.sh (no last-check) lists sessions of every master as live: the first run on new code is a fresh baseline
mkdir -p $tmp/watch-scope-mOld2; printf 'order-list\nsome-other-project-session\n' > $tmp/watch-scope-mOld2/live
: > $tmp/windows.log; rm -f $tmp/session-masters.log
out=$($w scope-mOld2 --once 2>&1); check "watch scope: old state without last-check is re-baselined, no ENDED for others' sessions" '[ -z "$out" ]'
rm -rf $tmp/watch-scope-mOld2
# `screen -S fix` also matches `fix-ui` (another project's): the sweep of a dead `fix` must address only the exact <pid>.fix
printf '#!/bin/zsh\n[ "$1" = -ls ] && { printf "\\t11.fix-ui\\t(Detached)\\n"; exit 0; }\necho "$*" >> %s/screen-args\nexit 0\n' $tmp > $stub/screen-prefix; chmod +x $stub/screen-prefix
echo "screen /dev/ttys990 fix" > $tmp/windows.log; rm -f $tmp/screen-args
MASTER_SCREEN=$stub/screen-prefix $skill/close-session.sh --sweep >/dev/null
check "sweep never quits a screen whose name only starts with the dead session's name" '[ ! -s $tmp/windows.log ] && [ ! -e $tmp/screen-args ]'
printf '#!/bin/zsh\n[ "$1" = -ls ] && { printf "\\t11.fix-ui\\t(Detached)\\n\\t12.fix\\t(Detached)\\n"; exit 0; }\necho "$*" >> %s/screen-args\nexit 0\n' $tmp > $stub/screen-prefix
echo "screen /dev/ttys990 fix" > $tmp/windows.log
MASTER_SCREEN=$stub/screen-prefix $skill/close-session.sh --sweep >/dev/null
check "sweep quits the exact <pid>.name screen" '[ "$(cat $tmp/screen-args)" = "-S 12.fix -X quit" ]'
rm -f $tmp/windows.log $tmp/screen-args
out=$($skill/open-session.sh 'bad.name' sonnet /dev/null 2>&1); rc=$?
check "open-session refuses a name with regex characters" '[ $rc = 2 ] && [[ $out == "FAILED bad.name:"* ]]'

# ledger-add.sh (19/12: hand-made ledger lines: an invented time, {} for questions, the gate red)
lr=$tmp/ledger-repo; mkdir -p $lr/.claude $lr/docs $lr/led
cat > $lr/.claude/master-profile.md <<'PEOF'
- Ledger Andy file: `docs/andy.md`
- Ledger Andy day file: `led/andy-{date}.json`
- Ledger client day file: `led/{date}.json`
- **Ledger gate:** `./gate.sh` (prints gate=0)
PEOF
cat > $lr/gate.sh <<'GEOF'
#!/bin/zsh
python3 - <<'PY'
import json, glob, hashlib
bad = 0
for f in glob.glob("led/*.json"):
    j = json.load(open(f))
    if not isinstance(j.get("questions"), list) or not isinstance(j.get("requirements"), list): bad = 1
    for k, v in j["messages"].items():
        v.setdefault("h", hashlib.md5(k.encode()).hexdigest()[:8])
    open(f, "w").write(json.dumps(j, ensure_ascii=False, indent=2) + "\n")
print("gate=1\n  - led problem: questions not a list" if bad else "gate=0")
PY
GEOF
chmod +x $lr/gate.sh
printf '# Andy\n\n## 2026-12-18\n\n- 09:00:00 **Andy**: hôm qua\n' > $lr/docs/andy.md
out=$($skill/ledger-add.sh $lr --andy "2026-12-19 10:51:57" --text "Cho t xem ảnh bộ cáp" --info "request: cable picture → none" 2>&1); rc=$?
check "ledger-add: Andy line added, day file made with [] lists, h filled, gate=0 ($out)" '[ $rc = 0 ] && [[ $out == "added andy 2026-12-19 10:51:57 Andy h="[0-9a-f]*" gate=0" ]] && grep -q "\"questions\": \[\]" $lr/led/andy-2026-12-19.json && [ "$(tail -3 $lr/docs/andy.md)" = "## 2026-12-19

- 10:51:57 **Andy**: Cho t xem ảnh bộ cáp" ]'
$skill/ledger-add.sh $lr --andy "2026-12-19 09:00:01" --text "sớm hơn" --info "info" >/dev/null 2>&1
check "ledger-add: a later call with an earlier time lands in time order under the same header" '[ "$(grep -c "^## 2026-12-19" $lr/docs/andy.md)" = 1 ] && [ "$(tail -2 $lr/docs/andy.md | head -1)" = "- 09:00:01 **Andy**: sớm hơn" ]'
out=$($skill/ledger-add.sh $lr --andy "2026-12-19 10:51:57" --text "Cho t xem ảnh bộ cáp" --info "again" 2>&1); rc=$?
check "ledger-add: the same key twice is refused, nothing written ($out)" '[ $rc = 2 ] && [[ $out == "FAILED andy 2026-12-19 10:51:57 Andy is already in"* ]] && [ "$(grep -c "bộ cáp" $lr/docs/andy.md)" = 1 ]'
out=$($skill/ledger-add.sh $lr --andy "10:51" --text "x" --info "y" 2>&1); rc=$?
check "ledger-add: a time without the date / seconds is refused" '[ $rc = 2 ] && [[ $out == "FAILED --andy wants"* ]]'
out=$($skill/ledger-add.sh $lr --andy - --text "x" --info "y" 2>&1); rc=$?
check "ledger-add: no time and no transcript → refused (never invented)" '[ $rc = 2 ] && [[ $out == "FAILED --andy - needs --transcript"* ]]'
print -r -- '{"type":"user","timestamp":"2026-12-19T09:48:46.000Z","message":{"role":"user","content":"hệ EDS này có không ?"}}' > $lr/t.jsonl
out=$($skill/ledger-add.sh $lr --andy - --transcript $lr/t.jsonl --text "hệ EDS này có không ?" --info "question" 2>&1); rc=$?
want=$(python3 -c 'import datetime;print(datetime.datetime.fromisoformat("2026-12-19T09:48:46+00:00").astimezone().strftime("%Y-%m-%d %H:%M:%S"))')
check "ledger-add: the time comes from the transcript's user message, local time ($out)" '[ $rc = 0 ] && [[ $out == "added andy $want Andy h="* ]]'
out=$($skill/ledger-add.sh $lr --andy - --transcript $lr/t.jsonl --text "không có trong transcript" --info "q" 2>&1); rc=$?
check "ledger-add: text not in the transcript → refused" '[ $rc = 2 ] && [[ $out == "FAILED the text is not in a user message"* ]]'
# review 19/12: an empty text, or a text in two messages (a short "ok", a relayed quote), would pick a time: refused
out=$($skill/ledger-add.sh $lr --andy - --transcript $lr/t.jsonl --text "" --info "q" 2>&1); rc=$?
check "ledger-add: an empty --text is refused (it matches every message)" '[ $rc = 2 ] && [[ $out == "FAILED --andy needs a non-empty --text"* ]]'
print -r -- '{"type":"user","timestamp":"2026-12-19T10:00:00.000Z","message":{"role":"user","content":"ok"}}' >> $lr/t.jsonl
print -r -- '{"type":"user","timestamp":"2026-12-19T10:05:00.000Z","message":{"role":"user","content":"ok làm đi"}}' >> $lr/t.jsonl
out=$($skill/ledger-add.sh $lr --andy - --transcript $lr/t.jsonl --text "ok" --info "q" 2>&1); rc=$?
check "ledger-add: a text in two user messages is refused, not the newest guessed" '[ $rc = 2 ] && [[ $out == "FAILED the text is in 2 user messages"* ]]'
print -r -- '{"type":"user","timestamp":"2026-12-19T10:09:00.000Z","message":{"role":"user","content":"<cross-session-message from=\"x\">Andy said: chỉ là trích dẫn</cross-session-message>"}}' >> $lr/t.jsonl
out=$($skill/ledger-add.sh $lr --andy - --transcript $lr/t.jsonl --text "chỉ là trích dẫn" --info "q" 2>&1); rc=$?
check "ledger-add: a relayed session message quoting Andy is not his message" '[ $rc = 2 ] && [[ $out == "FAILED the text is not in a user message"* ]]'
aw=$(cksum < $lr/docs/andy.md); printf '{"messages": [], "questions": [], "requirements": []}\n' > $lr/led/andy-2026-12-22.json
out=$($skill/ledger-add.sh $lr --andy "2026-12-22 08:00:00" --text "x y" --info "q" 2>&1); rc=$?
check "ledger-add: a bad day file is refused before Andy's line is written" '[ $rc = 2 ] && [[ $out == *"messages is not an object"* ]] && [ "$(cksum < $lr/docs/andy.md)" = "$aw" ]'
rm -f $lr/led/andy-2026-12-22.json
out=$($skill/ledger-add.sh $lr --client "2026-12-19 15:19:18 Minh" --info "client acceptance plan → info" 2>&1); rc=$?
check "ledger-add: a client message goes to the client day file, andy.md untouched ($out)" '[ $rc = 0 ] && [[ $out == "added 2026-12-19 15:19:18 Minh h="* ]] && [ -f $lr/led/2026-12-19.json ] && ! grep -q Minh $lr/docs/andy.md'
printf '{"messages": {}, "questions": {}, "requirements": {}}\n' > $lr/led/2026-12-20.json
out=$($skill/ledger-add.sh $lr --client "2026-12-20 08:00:00 Tuấn Vinken" --info "x" 2>&1); rc=$?
check "ledger-add: an empty {} for questions / requirements is turned into [] ($out)" '[ $rc = 0 ] && grep -q "\"requirements\": \[\]" $lr/led/2026-12-20.json'
printf '{"messages": {}, "questions": {"a":1}, "requirements": []}\n' > $lr/led/2026-12-21.json
out=$($skill/ledger-add.sh $lr --client "2026-12-21 08:00:00 Minh" --info "x" 2>&1); rc=$?
check "ledger-add: a non-empty non-list is refused, not rewritten" '[ $rc = 2 ] && [[ $out == *"questions is not a list"* ]]'
printf '{"messages": {}, "questions": "bad", "requirements": []}\n' > $lr/led/zz-bad.json
out=$($skill/ledger-add.sh $lr --client "2026-12-22 08:00:00 Minh" --info "x" 2>&1); rc=$?
check "ledger-add: a red gate → exit 1 with the first problem on the same line ($out)" '[ $rc = 1 ] && [[ $out == "added 2026-12-22 08:00:00 Minh h="*" gate=1: - led problem: questions not a list" ]]'
out=$($skill/ledger-add.sh $lr --andy "2026-12-19 11:00:00" --text $'two\nlines' --info "x" 2>&1); rc=$?
check "ledger-add: a text with a line break is refused" '[ $rc = 2 ] && [[ $out == "FAILED --text has a line break"* ]]'

# channel-like.sh (19/12: the react call was built by hand each time)
cr=$tmp/like-repo; mkdir -p $cr/.claude
print -r -- '- Like command: `print -r -- "react {ids}" >> like.out`' > $cr/.claude/master-profile.md
out=$($skill/channel-like.sh $cr 111,222 2>&1); rc=$?
check "channel-like: runs the profile's Like command with the ids ($out)" '[ $rc = 0 ] && [ "$out" = "liked 2 (111,222)" ] && [ "$(cat $cr/like.out)" = "react 111,222" ]'
out=$($skill/channel-like.sh $cr '1;touch x' 2>&1); rc=$?
check "channel-like: ids that are not digits are refused (no shell injection)" '[ $rc = 2 ] && [[ $out == "FAILED message ids must be digits"* ]] && [ ! -e $cr/x ]'
print -r -- '- Like command: `echo boom; exit 3`' > $cr/.claude/master-profile.md
out=$($skill/channel-like.sh $cr 5 2>&1); rc=$?
check "channel-like: a profile command without {ids} is refused" '[ $rc = 2 ] && [[ $out == *"with {ids}"* ]]'
print -r -- '- Like command: `echo boom {ids}; exit 3`' > $cr/.claude/master-profile.md
out=$($skill/channel-like.sh $cr 5 2>&1); rc=$?
check "channel-like: a failing command → exit 1, its last line" '[ $rc = 1 ] && [ "$out" = "FAILED like rc=3: boom 5" ]'

# The iTerm agent hooks that froze iTerm (05/12) must stay out of settings.json (iTerm re-adds them).
st=${MASTER_SETTINGS:-$HOME/.claude/settings.json}
check "settings.json has no iTerm it2 agent hooks" '! grep -q "it2.*handle-agent-hook" $st 2>/dev/null'

# heavy.sh reserve (23/12, Andy "schuco luôn luôn được 1 slot việc nặng"): MASTER_HEAVY_RESERVE=<project>:<n> keeps n slots for it.
rm -rf $tmp/heavy $tmp/machine.env; h=$skill/heavy.sh; rv=$tmp/rv
mkdir -p $rv/schuco $rv/Itek $rv/scratch; git -C $rv/schuco init -q; git -C $rv/Itek init -q
git -C $rv/schuco -c user.name=t -c user.email=t@t commit -q --allow-empty -m i; git -C $rv/schuco worktree add -q $rv/schuco-wt/x 2>/dev/null
export MASTER_HEAVY_SLOTS=2 MASTER_HEAVY_RESERVE=schuco:1
rh() { local d=$1; shift; (cd $rv/$d && MASTER_HEAVY_WAIT=0 $h "$@" 2>&1); }   # run at once or give up (75)
bg() { local d=$1; shift; (cd $rv/$d && exec $h "$@" >/dev/null 2>&1) & hp=$!; sleep 1; }
stop() { kill $@ 2>/dev/null; wait $@ 2>/dev/null; }
bg Itek sleep 30; a=$hp
rh Itek true >/dev/null; rc=$?; check "reserve: a second job of another project waits" '[ $rc = 75 ]'
rh schuco true >/dev/null; rc=$?; check "reserve: a schuco job runs at once beside it" '[ $rc = 0 ]'
rh schuco-wt/x true >/dev/null; rc=$?; check "reserve: a schuco git worktree counts as schuco" '[ $rc = 0 ]'
rh scratch true >/dev/null; rc=$?; check "reserve: a folder without git is another project" '[ $rc = 75 ]'
(cd $rv/scratch && MASTER_PROJECT=Schuco MASTER_HEAVY_WAIT=0 $h true); rc=$?; check "reserve: MASTER_PROJECT names the project of a scratch folder" '[ $rc = 0 ]'
out=$($h --status); check "reserve: --status keeps its first part and names the kept slot" '[[ $out == "heavy 1/2: "*"sleep 30"*" [kept schuco:1]" ]]'
stop $a
bg schuco sleep 30; a=$hp
check "reserve: a schuco job takes the kept (last) slot first" '[ -d $tmp/heavy/slot-2 ] && [ ! -d $tmp/heavy/slot-1 ]'
rh Itek true >/dev/null; rc=$?; check "reserve: another project runs beside a schuco job" '[ $rc = 0 ]'
bg schuco sleep 30; b=$hp
check "reserve: a second schuco job takes the free slot" '[ -d $tmp/heavy/slot-1 ]'
rh schuco true >/dev/null; rc=$?; check "reserve: never more than SLOTS jobs" '[ $rc = 75 ]'
stop $a
rh Itek true >/dev/null; rc=$?; check "reserve: a schuco job in the other slot does not count against others" '[ $rc = 0 ]'
stop $b; rm -rf $tmp/heavy
pids=(); for i in {1..6}; do (cd $rv/Itek && MASTER_HEAVY_WAIT=0 $h sleep 3 >/dev/null 2>&1) & pids+=($!); done
ran=0; for p in $pids; do wait $p && ran=$((ran+1)); done; check "reserve: six jobs of another project at once → one runs ($ran)" '[ $ran = 1 ]'
for bad in schuco schuco:x :1 "schuco:1 x" schuco:0; do
  export MASTER_HEAVY_RESERVE=$bad; bg Itek sleep 30; a=$hp
  rh Itek true >/dev/null; rc=$?; out=$($h --status); check "reserve '$bad' → as without the setting" '[ $rc = 0 ] && [[ $out != *kept* ]]'
  stop $a
done
export MASTER_HEAVY_RESERVE=schuco:5
rh Itek true >/dev/null; rc=$?; check "reserve of every slot or more still leaves one for others" '[ $rc = 0 ]'
MASTER_HEAVY_SLOTS=1 rh Itek true >/dev/null; rc=$?; check "reserve on a 1-slot machine is off" '[ $rc = 0 ]'
unset MASTER_HEAVY_RESERVE; echo "MASTER_HEAVY_RESERVE=schuco:1" > $tmp/machine.env
bg Itek sleep 30; a=$hp
rh Itek true >/dev/null; rc=$?; check "reserve is read from machine.env" '[ $rc = 75 ]'
stop $a; rm -f $tmp/machine.env; export MASTER_HEAVY_RESERVE=schuco:1
out=$(rh Itek $h echo inner); rc=$?; check "reserve: a nested heavy.sh of another project runs under its parent's slot" '[ $rc = 0 ] && [[ $out == *inner* ]]'
out=$(rh Itek $h $h echo deep); rc=$?; check "reserve: heavy.sh nested two deep still runs" '[ $rc = 0 ] && [[ $out == *deep* ]]'
printf '#!/bin/zsh\nMASTER_HEAVY_WAIT=0 %s sleep 3 >/dev/null 2>&1 & a=$!\nsleep 1; MASTER_HEAVY_WAIT=0 %s true >/dev/null 2>&1; echo second=$?\nwait $a; echo first=$?\n' $h $h > $tmp/two-nested; chmod +x $tmp/two-nested
out=$(rh Itek $tmp/two-nested); check "reserve: one nested job at a time under a parent's slot" '[[ $out == *second=75* && $out == *first=0* ]]'
# a nested job that outlives its parent keeps the parent's slot taken: never more than SLOTS jobs.
rh Itek zsh -c "$h sleep 8 >/dev/null 2>&1 & sleep 1" >/dev/null
rh Itek true >/dev/null; rc=$?; out=$($h --status); check "reserve: a nested job outliving its parent still holds the slot" '[ $rc = 75 ] && [[ $out == "heavy 1/2: "* ]]'
sleep 9; rh Itek true >/dev/null; rc=$?; check "reserve: that slot is free once the nested job ends" '[ $rc = 0 ]'
# the take mutex: a fresh one is respected, one left by a killed job (from before the boot) is taken over.
mkdir -p $tmp/heavy/take-lock; rh Itek true >/dev/null; rc=$?; check "reserve: a held take-lock is respected" '[ $rc = 75 ]'
touch -t 202001010000 $tmp/heavy/take-lock; rh Itek true >/dev/null; rc=$?; check "reserve: a stale take-lock is taken over" '[ $rc = 0 ]'
rm -rf $tmp/heavy
# an xcodebuild test waiting for a slot must not keep the xcode lock: a schuco xcodebuild test would queue behind it.
fx=$tmp/fake-xcodebuild; printf '#!/bin/zsh\necho "$@"\n' > $fx; chmod +x $fx
bg Itek sleep 30; a=$hp
(cd $rv/Itek && MASTER_HEAVY_WAIT=20 exec $h $fx test -scheme X >/dev/null 2>&1) & b=$!; sleep 2
out=$(cd $rv/schuco && MASTER_HEAVY_WAIT=10 $h $fx test -scheme Y 2>&1); rc=$?
check "reserve: a waiting xcodebuild of another project does not hold the xcode lock" '[ $rc = 0 ] && [[ $out == *"test -scheme Y"* ]]'
stop $a $b; rm -rf $tmp/heavy
unset MASTER_HEAVY_SLOTS MASTER_HEAVY_RESERVE
# open-session: the launcher exports the session's project; the reservation is not frozen into the session's environment.
printf '#!/bin/zsh\n[ "$1" = -U ] && echo "reserve=$MASTER_HEAVY_RESERVE slots=$MASTER_HEAVY_SLOTS" > '$tmp'/screen-env\nexit 0\n' > $stub/screen-env; chmod +x $stub/screen-env
printf 'MASTER_HEAVY_SLOTS=2\nMASTER_HEAVY_RESERVE=schuco:1\n' > $tmp/machine.env
MASTER_SHARED_REPO=1 MASTER_SCREEN=$stub/screen-env MASTER_START_WAIT=1 $skill/open-session.sh probe-pj-$$ sonnet /dev/null $rv/schuco-wt/x probe-master >/dev/null 2>&1
check "launcher exports the project of its repo (worktree → main checkout)" 'grep -q "^export MASTER_PROJECT=schuco$" $tmp/launch-probe-pj-$$.sh'
check "open-session does not pass the slot count or the reservation on in the environment" '[ "$(cat $tmp/screen-env)" = "reserve= slots=" ]'
MASTER_HEAVY_SLOTS=1 MASTER_SHARED_REPO=1 MASTER_SCREEN=$stub/screen-env MASTER_START_WAIT=1 $skill/open-session.sh probe-ps-$$ sonnet /dev/null $rv/schuco probe-master >/dev/null 2>&1
check "open-session drops a stale inherited slot count too" '[ "$(cat $tmp/screen-env)" = "reserve= slots=" ]'
echo "MASTER_HEAVY_WORKERS=4" > $tmp/machine.env
MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_RESERVE=schuco:1 MASTER_SHARED_REPO=1 MASTER_SCREEN=$stub/screen-env MASTER_START_WAIT=1 $skill/open-session.sh probe-ph-$$ sonnet /dev/null $rv/schuco probe-master >/dev/null 2>&1
check "open-session drops inherited values the file does not set" '[ "$(cat $tmp/screen-env)" = "reserve= slots=" ]'
# opened from inside a heavy.sh job: the session is no part of that job (31/12: the memory guard would count and stop it)
printf '#!/bin/zsh\n[ "$1" = -U ] && echo "$MASTER_HEAVY_HELD|$MASTER_HEAVY_XHELD|$MASTER_MEM_TOKENS|$MASTER_MEM_TOKEN|$MASTER_MEM_CAP_SUITE" > '$tmp'/screen-env\nexit 0\n' > $stub/screen-env
echo "MASTER_MEM_CAP_SUITE=9000" > $tmp/machine.env
MASTER_HEAVY_HELD="1 x" MASTER_HEAVY_XHELD="1 y" MASTER_MEM_TOKENS=1-2 MASTER_MEM_TOKEN=1-2 MASTER_SHARED_REPO=1 MASTER_SCREEN=$stub/screen-env MASTER_START_WAIT=1 $skill/open-session.sh probe-pt-$$ sonnet /dev/null $rv/schuco probe-master >/dev/null 2>&1
check "open-session: a session opened inside a heavy.sh job carries nothing of it, nor the memory limits" '[ "$(cat $tmp/screen-env)" = "||||" ]'
rm -rf $tmp/machine.env $rv

# usage.sh asks claude -p /usage (a stub here: the suite's default fails, so no test reaches the real one)
ud=$(mktemp -d); iso() { TZ=UTC date -r $1 "+%Y-%m-%dT%H:%M:%S+00:00"; }; lr=$(($(date +%s)+3600))
fake() {   # fake <version> <week %>
  print -r -- '#!/bin/zsh
[ "$1" = --version ] && { echo "'$1' (Claude Code)"; exit 0; }
echo "$* key=$ANTHROPIC_API_KEY" >> '$ud'/calls
echo '"'"'{"type":"system"}'"'"'
echo '"'"'{"type":"assistant","message":{"usage_report":{"account":"x@y.z","rate_limits":{"limits":[{"kind":"weekly_all","percent":'$2',"resets_at":"'$(iso $lr)'"},{"kind":"weekly_scoped","percent":4,"resets_at":"'$(iso $lr)'"},{"kind":"session","percent":7,"resets_at":"'$(iso $lr)'"}]}}}}'"'" > $ud/claude; chmod +x $ud/claude; }
u() { ANTHROPIC_API_KEY=test-key MASTER_CLAUDE_BIN=$ud/claude MASTER_STATE_DIR=$ud MASTER_STATUSLINE=$ud/none.json $skill/usage.sh "$@" 2>&1; }
fake 2.1.358 94; out=$(u 98)
check "usage: claude's own numbers" '[[ $out == "week 94% (resets $(date -r $lr "+%d/%m %H:%M")) · 5h 7% (resets "* && $out != *STOP* && $out != *old* && $out != *x@y* ]]'
check "usage: asked without the API key, with no session kept" 'grep -q -- "-p /usage .*--no-session-persistence key=$" $ud/calls'
fake 2.1.358 99; out=$(u 98); check "usage: an answer is kept for 5 minutes" '[[ $out == "week 94% "* ]] && [ $(wc -l < $ud/calls) = 1 ]'
check "usage: the account is not kept" '! grep -rq "x@y" $ud/usage-*'
rm -f $ud/usage-live.json; fake 2.1.358 99; out=$(u 98); check "usage: STOP from a fresh answer" '[[ $out == "week 99% "*" STOP" ]]'
rm -f $ud/usage-live.json $ud/calls; fake 2.1.100 5; out=$(u)
check "usage: an older claude is never sent the words; the kept value is old" '[ ! -f $ud/calls ] && [[ $out == "week 99% old "* ]]'
rm -rf $ud

# usage.sh: one reading per reset window; an idle session's older, lower number never replaces a higher one.
ud=$(mktemp -d); sl=$ud/statusline.json; now=$(date +%s); r1=$((now+3600)); r2=$((now+7200))
usl() { echo "{\"rate_limits\":{\"seven_day\":{\"used_percentage\":$1,\"resets_at\":$2}}}" > $sl; }
u() { MASTER_STATE_DIR=$ud MASTER_STATUSLINE=$sl $skill/usage.sh "$@" 2>&1; }
usl 93 $r1; out=$(u); check "usage: weekly use and the reset in local time" '[[ $out == "week 93% old (resets $(date -r $r1 "+%d/%m %H:%M"))" ]]'
usl 88 $r1; out=$(u 98); check "usage: a lower number of the same reset is ignored, under the limit no STOP" '[[ $out == "week 93% old "* && $out != *STOP* ]]'
usl 98 $r1; out=$(u 98); check "usage: STOP at the limit" '[[ $out == "week 98% old "*" STOP" ]]'
usl 2 $r2; out=$(u 98); check "usage: a new reset time takes the lower value" '[[ $out == "week 2% old "* && $out != *STOP* ]]'
usl 99 $r1; out=$(u 98); check "usage: a reading of an older window is ignored" '[[ $out == "week 2% old "* && $out != *STOP* ]]'
echo "{\"rate_limits\":{\"seven_day\":{\"used_percentage\":2,\"resets_at\":$r2},\"five_hour\":{\"utilization\":99,\"resets_at\":$r1}}}" > $sl
out=$(u 98); check "usage: 5-hour use shown; STOP is for the week only" '[[ $out == "week 2% old "*" · 5h 99% old "* && $out != *STOP* ]]'
rm -f $ud/usage-*; usl 99 $((now-60)); out=$(u 98); check "usage: a window already reset never says STOP" '[[ $out == "week: reset passed"* && $out != *STOP* ]]'
rm -f $sl $ud/usage-*; out=$(u); rc=$?; check "usage: no reading → FAILED, exit 1" '[ $rc = 1 ] && [[ $out == FAILED* ]]'
out=$(u abc); rc=$?; check "usage: a bad limit → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
rm -rf $ud

# board-row.sh: one Sessions row by its name, one Queued row, the Updated line. Tables are found by their header.
bd=$(mktemp -d); bf=$bd/board.md; br=$skill/board-row.sh
cat > $bf <<'EOF'
# Board

Updated: 01/01 00:00 (old)

## Sessions
| Session | Item | Files held |
|---|---|---|
| alpha (Mac, opus) | first | a.ts |
| beta | second | b.ts |
| beta (Mac 2) | twin | c.ts |

## Queued
| Priority | Item | Brief | Why it waits | Queued at |
|---|---|---|---|---|
| P1 | old | x.md | busy | 01/01 00:00 |

## Older
| Prio | Item |
|---|---|
| P3 | stays |
EOF
cp $bf $bd/before
out=$($br $bf set alpha = "a.ts, d.ts" 2>&1); rc=$?
check "board set: replaces the row by name, '=' keeps a cell" '[ $rc = 0 ] && grep -qx "| alpha (Mac, opus) | first | a.ts, d.ts |" $bf'
$br $bf set "gamma (Mac, sonnet)" third "e|f" >/dev/null 2>&1
check "board set: a new name is added at the end of Sessions, a pipe is escaped" 'grep -A1 "twin" $bf | tail -1 | grep -qF "| gamma (Mac, sonnet) | third | e\\|f |"'
$br $bf del gamma >/dev/null 2>&1; check "board del: removes the row" '! grep -q gamma $bf'
cp $bf $bd/before
printf '| Session | Item |\n|---|---|\n| twin (Mac 1) | a |\n| twin (Mac 2) | b |\n' > $bd/twin.md; cp $bd/twin.md $bd/twin.before
out=$($br $bd/twin.md del twin 2>&1); rc=$?; check "board del: a name matching two rows → FAILED, nothing written" '[ $rc = 1 ] && [[ $out == FAILED* ]] && cmp -s $bd/twin.md $bd/twin.before'
cp $bf $bd/exact.md; $br $bd/exact.md del beta >/dev/null 2>&1
check "board del: an exact first cell wins over a longer twin" '! grep -q "| beta | second" $bd/exact.md && grep -q "beta (Mac 2)" $bd/exact.md'
cp $bf $bd/exact.md; $br $bd/exact.md unqueue old >/dev/null 2>&1; rc=$?
check "board unqueue: removes that Queued row only" '[ $rc = 0 ] && ! grep -q "| P1 | old" $bd/exact.md && grep -qx "| P3 | stays |" $bd/exact.md && grep -q "| beta | second" $bd/exact.md'
cp $bf $bd/pipe.md; $br $bd/pipe.md queue P2 "a|b" x.md y >/dev/null 2>&1; $br $bd/pipe.md unqueue "a|b" >/dev/null 2>&1; rc=$?
check "board unqueue: finds an item that holds a pipe" '[ $rc = 0 ] && cmp -s $bd/pipe.md $bf'
out=$($br $bf unqueue stays 2>&1); rc=$?; check "board unqueue: an item not in Queued → FAILED, nothing written" '[ $rc = 1 ] && [[ $out == FAILED* ]] && cmp -s $bf $bd/before'
out=$($br $bf del nobody 2>&1); rc=$?; check "board del: a name matching no row → FAILED, nothing written" '[ $rc = 1 ] && [[ $out == FAILED* ]] && cmp -s $bf $bd/before'
out=$($br $bf set alpha onlyone 2>&1); rc=$?; check "board set: the wrong number of cells → FAILED, nothing written" '[ $rc = 1 ] && cmp -s $bf $bd/before'
printf '# Board\n\n## Sessions\n| Session | Item | Files held |\n|---|---|---|\n| short | first |\n| open | first | a.ts\n' > $bd/short.md; cp $bd/short.md $bd/short.before
for n in short open; do
  out=$($br $bd/short.md set $n = x 2>&1); rc=$?
  check "board set: '=' on a $n row that lacks a cell or its closing bar → FAILED, nothing written" '[ $rc = 1 ] && [[ $out == FAILED* ]] && cmp -s $bd/short.md $bd/short.before'
done
out=$($br $bf queue P2 new-item "docs/briefs/n.md" "after alpha" 2>&1); rc=$?
check "board queue: a row with the clock's time at the end of Queued" '[ $rc = 0 ] && grep -A1 "| P1 | old" $bf | tail -1 | grep -qE "^\| P2 \| new-item \| docs/briefs/n.md \| after alpha \| [0-9]{2}/[0-9]{2} [0-9]{2}:[0-9]{2} \|$"'
$br $bf updated "(live: web abc)" >/dev/null 2>&1
check "board updated: the line with the clock's time" 'grep -qE "^Updated: [0-9]{2}/[0-9]{2} [0-9]{2}:[0-9]{2} \(live: web abc\)$" $bf'
check "board: the other table is untouched" 'grep -qx "| P3 | stays |" $bf'
printf '| Item |\n|---|\n' > $bd/none.md; out=$($br $bd/none.md del x 2>&1); rc=$?; check "board: no Sessions table → FAILED" '[ $rc = 1 ] && [[ $out == FAILED* ]]'
out=$($br 2>&1); rc=$?; check "board-row no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
rm -rf $bd

# item-open.sh / item-close.sh: a worktree with its links and its session in one command, and back.
id_=$(mktemp -d); id_=${id_:A}; ir=$id_/repo; iw=$id_/repo-wt/item-a; io=$skill/item-open.sh; ic=$skill/item-close.sh
git init -q --bare -b main $id_/origin.git; git init -q -b main $ir
igc() { git -C $ir -c user.email=t@t -c user.name=t commit -q -m "$1"; }
mkdir -p $ir/.claude $ir/docs/briefs $ir/tools
printf -- '- Worktree links: tools/work, tools/.venv\n' > $ir/.claude/master-profile.md
printf 'tools/work\ntools/.venv\n' > $ir/.gitignore; echo brief > $ir/docs/briefs/a.md; echo t > $ir/tools/t
git -C $ir add -A; igc base; git -C $ir remote add origin $id_/origin.git; git -C $ir push -q origin main
printf '#!/bin/zsh\nprint -r -- "opened $*"\n' > $stub/open-item; printf '#!/bin/zsh\nprint -r -- "closed $1"\n' > $stub/close-item
chmod +x $stub/open-item $stub/close-item
iop() { (cd $ir && MASTER_OPEN_SESSION=$stub/open-item $io "$@" 2>&1); }
icl() { (cd $ir && MASTER_CLOSE_SESSION=$stub/close-item $ic "$@" 2>&1); }
out=$($io 2>&1); rc=$?; check "item-open no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'
out=$(iop item-a sonnet docs/briefs/a.md probe-master); rc=$?
check "item-open: a missing link target → FAILED, no worktree" '[ $rc = 1 ] && [[ $out == FAILED* ]] && [ ! -e $iw ]'
mkdir -p $ir/tools/work $ir/tools/.venv; echo data > $ir/tools/work/keep
echo local > $ir/docs/briefs/new.md
out=$(iop item-a sonnet docs/briefs/new.md probe-master); rc=$?
check "item-open: a brief that is not in origin's main → FAILED, no worktree" '[ $rc = 1 ] && [[ $out == FAILED* ]] && [ ! -e $iw ]'
out=$(iop item-a sonnet $ir/docs/briefs/a.md probe-master); rc=$?
check "item-open: opens the session with the brief inside the worktree" '[ $rc = 0 ] && [ "$out" = "opened item-a sonnet $iw/docs/briefs/a.md $iw probe-master" ]'
check "item-open: branch andy-<date>-<item> from origin's main" '[ "$(git -C $iw branch --show-current)" = andy-$(date +%Y-%m-%d)-item-a ]'
check "item-open: links to the main checkout's own" '[ -L $iw/tools/work ] && [ "$(readlink $iw/tools/.venv)" = $ir/tools/.venv ]'
out=$(iop item-a sonnet docs/briefs/a.md probe-master); rc=$?; check "item-open: an existing folder → FAILED" '[ $rc = 1 ] && [[ $out == FAILED* ]]'
# the item lands: main moves on past the worktree's head
echo more > $ir/tools/t; git -C $ir add -A; igc landed; git -C $ir push -q origin main
echo "item-a other-master" > $tmp/session-masters.log
out=$(icl item-a probe-master); rc=$?; check "item-close: another master's session → FAILED, nothing removed" '[ $rc = 1 ] && [[ $out == FAILED* ]] && [ -L $iw/tools/work ]'
: > $tmp/session-masters.log
rm ${iw:?}/tools/.venv; mkdir $iw/tools/.venv; echo real > $iw/tools/.venv/f
out=$(icl item-a probe-master); rc=$?
check "item-close: a link that is a real folder is said" '[[ $out == *"tools/.venv is not a link"* ]]'
check "item-close: links removed, fast-forwarded, worktree removed, the main checkout's own kept" '[ $rc = 0 ] && [[ $out == *"removed $iw"* ]] && [ ! -e $iw ] && [ -f $ir/tools/work/keep ] && [ -d $ir/tools/.venv ]'
check "item-close: the item's own merged branch goes with it, logged" '! git -C $ir branch --list "andy-*-item-a" | grep -q . && grep -q "	branch	andy-.*-item-a	" $tmp/tidy.log'
iop item-b sonnet docs/briefs/a.md probe-master >/dev/null; iwb=$id_/repo-wt/item-b
echo dirty >> $iwb/tools/t
out=$(icl item-b probe-master); rc=$?; check "item-close: a changed worktree is kept, its branch too" '[ $rc = 3 ] && git -C $ir branch --list "andy-*-item-b" | grep -q . && [[ $out == *"kept $iwb"* ]] && [ -d $iwb ]'
# its session left a server that works in the worktree: stopped first, so the worktree can go
iop item-e sonnet docs/briefs/a.md probe-master >/dev/null; iwe=$id_/repo-wt/item-e; ie=$MASTER_TIDY_PROJECTS/${iwe//[^A-Za-z0-9]/-}; mkdir -p $ie
print -r -- "{\"type\":\"user\",\"cwd\":\"$iwe\"}" > $ie/00000000-0000-4000-8000-$(printf %010d $$)e1.jsonl
(cd $iwe && CLAUDE_CODE_SESSION_ID=00000000-0000-4000-8000-$(printf %010d $$)e1 CLAUDE_PID=999999 zsh -c "exec -a 'node vite dev probe-ice-$$' node -e 'setTimeout(()=>{},60000)'" & echo $! > $id_/pid-e); sleep 1
out=$(icl item-e probe-master); rc=$?; check "item-close: the item's own server is stopped before the worktree goes" '[ $rc = 0 ] && [ ! -e $iwe ] && ! kill -0 $(cat $id_/pid-e) 2>/dev/null'
kill $(cat $id_/pid-e) 2>/dev/null
printf '#!/bin/zsh\nprint -r -- "$1 (pid 1) did not exit"; exit 1\n' > $stub/close-item
iop item-c sonnet docs/briefs/a.md probe-master >/dev/null; iwc=$id_/repo-wt/item-c
out=$(icl item-c probe-master); rc=$?; check "item-close: a session that did not exit → nothing removed" '[ $rc = 1 ] && [ -L $iwc/tools/work ]'
printf '#!/bin/zsh\nprint -r -- "closed $1"\n' > $stub/close-item
iop item-d sonnet docs/briefs/a.md probe-master >/dev/null; iwd=$id_/repo-wt/item-d
rm ${iwd:?}/tools/work; mkdir $iwd/tools/work; echo mine > $iwd/tools/work/f
out=$(icl item-d probe-master); rc=$?
check "item-close: a real folder where a link was, with work in it, is kept" '[ $rc = 3 ] && [[ $out == *"tools/work is not a link"* ]] && [ -f $iwd/tools/work/f ]'
printf '#!/bin/zsh\nprint -r -- "QUEUED $1 (session limit)"; exit 3\n' > $stub/open-item
out=$(iop item-e sonnet docs/briefs/a.md probe-master); rc=$?; iwe=$id_/repo-wt/item-e
check "item-open: QUEUED → exit 3 and the command that opens the session later" '[ $rc = 3 ] && [[ $out == *"QUEUED item-e"*"$stub/open-item item-e sonnet $iwe/docs/briefs/a.md $iwe probe-master"* ]]'
out=$(iop item-e sonnet docs/briefs/a.md probe-master); rc=$?
check "item-open: run again on its worktree → says that command" '[ $rc = 1 ] && [[ $out == *"$stub/open-item item-e sonnet $iwe/docs/briefs/a.md $iwe probe-master"* ]]'
printf '#!/bin/zsh\nprint -r -- "opened $*"\n' > $stub/open-item
printf 'tools/work\ntools/.venv/\n' > $ir/.gitignore; git -C $ir add -A; igc "ignore as a folder"; git -C $ir push -q origin main
out=$(iop item-f sonnet docs/briefs/a.md probe-master); rc=$?; iwf=$id_/repo-wt/item-f
check "item-open: a link .gitignore does not cover is excluded; the worktree is clean" '[ $rc = 0 ] && [[ $out == *"added /tools/.venv"* ]] && [ -L $iwf/tools/.venv ] && [ -z "$(git -C $iwf status --porcelain)" ]'
rm -rf ${id_:?}

# watch.sh --ack: the running watch takes what is there now as seen, and keeps running.
wr=$(mktemp -d); git -C $wr init -q -b main; gcm() { git -C $wr -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$1"; }
wb=$(mktemp -d); gcm base
out=$($w probe-a --ack 2>&1); rc=$?; check "watch --ack with no running watch → says so, exit 1" '[ $rc = 1 ] && [[ $out == "no running watch"* ]]'
MASTER_WATCH_NO_SWEEP=1 $w probe-a --repo $wr --briefs $wb --every 30 > $tmp/ack-out 2>&1 & ap=$!; sleep 2
gcm "R-5 item-z: handled"; touch $wb/item-z.done.md
out=$($w probe-a --ack 2>&1); rc=$?
check "watch --ack prints the commit and done file as seen, at once" '[ $rc = 0 ] && [[ $out == *"seen COMMIT ${wr:t} main "*" R-5 item-z: handled"* && $out == *"seen DONE ${wb:A}/item-z.done.md"* ]]'
check "watch --ack leaves the watch running and silent" 'kill -0 $ap 2>/dev/null && [ ! -s $tmp/ack-out ]'
out=$($w probe-a --ack 2>&1); check "watch --ack with nothing new says so" '[ "$out" = "seen nothing new" ]'
gcm "R-6 item-z: after the ack"; kill -USR1 $ap 2>/dev/null
for i in {1..10}; do kill -0 $ap 2>/dev/null || break; sleep 1; done
check "watch: an event after the ack still wakes" '! kill -0 $ap 2>/dev/null && grep -q "R-6 item-z: after the ack" $tmp/ack-out && ! grep -q "R-5" $tmp/ack-out'
kill $ap 2>/dev/null
# the race: the commit and the ack land while a check is running (a slow df holds it open)
mkdir -p $stub/slow; printf '#!/bin/zsh\n[ -f %s ] && { rm %s; : > %s; sleep 3; }\nexec /bin/df "$@"\n' $tmp/slow-on $tmp/slow-on $tmp/slow-in > $stub/slow/df; chmod +x $stub/slow/df
PATH=$stub/slow:$PATH MASTER_WATCH_NO_SWEEP=1 $w probe-a --repo $wr --briefs $wb --every 1 > $tmp/ack-out 2>&1 & ap=$!; sleep 2
: > $tmp/slow-on; for i in {1..50}; do [ -f $tmp/slow-in ] && break; sleep 0.1; done
gcm "R-7 item-z: during a check"
out=$($w probe-a --ack 2>&1); rc=$?
check "watch --ack during a check: absorbed, not a wake" '[ $rc = 0 ] && [[ $out == *"R-7 item-z: during a check"* ]] && kill -0 $ap 2>/dev/null && [ ! -s $tmp/ack-out ]'
kill $ap 2>/dev/null; wait $ap 2>/dev/null
# a channel line is never absorbed: it wakes the watch even when an ack is waiting
MASTER_WATCH_NO_SWEEP=1 $w probe-a --repo $wr --channel-cmd "cat $tmp/ack-ch 2>/dev/null; true" --channel-min 0 --every 30 > $tmp/ack-out 2>&1 & ap=$!; sleep 2
echo "c: hello" > $tmp/ack-ch; out=$($w probe-a --ack 2>&1)
for i in {1..10}; do kill -0 $ap 2>/dev/null || break; sleep 1; done
check "watch --ack never absorbs a channel message" '[[ $out != *hello* ]] && grep -q "CHANNEL 1 new: c: hello" $tmp/ack-out'
kill $ap 2>/dev/null; rm -rf ${wr:?} ${wb:?} $tmp/ack-ch $tmp/slow-in

# open-session trust, 29/12: a folder Claude Code does not trust stops the session at the trust question (2 h 14 min dead)
tr6=$(mktemp -d); tr6=${tr6:A}; mkdir -p $tr6/bin $tr6/yes/sub $tr6/no $tr6/st $tr6/cfg $tr6/home
printf '#!/bin/zsh\nexit 0\n' > $tr6/bin/screen; printf '#!/bin/zsh\necho "$*" >> '$tr6'/screen-called\nexit 0\n' > $tr6/bin/screen-log; chmod +x $tr6/bin/*
git init -q $tr6/main; git -C $tr6/main -c user.email=t@t -c user.name=t commit -q --allow-empty -m a; git -C $tr6/main worktree add -q $tr6/wt >/dev/null 2>&1
printf '{"oauthAccount":{"emailAddress":"secret-marker"},"projects":{"%s":{"hasTrustDialogAccepted":true},"%s":{"hasTrustDialogAccepted":true},"%s":{"hasTrustDialogAccepted":false,"history":["secret-marker"]}}}\n' $tr6/yes $tr6/main $tr6/no > $tr6/trust.json
cp $tr6/trust.json $tr6/trust.before
open6() {  # <repo> [env args...] → $out $rc
  local r=$1; shift
  rm -f $tr6/st/launch-probe-tr-$$.sh $tr6/screen-called
  out=$(env MASTER_STATE_DIR=$tr6/st MASTER_SHARED_REPO=1 MASTER_PERF="90 50 4000" MASTER_START_WAIT=1 MASTER_SCREEN=$tr6/bin/screen-log MASTER_CLAUDE_JSON=$tr6/trust.json env "$@" $skill/open-session.sh probe-tr-$$ sonnet /dev/null $r probe-master 2>&1); rc=$?
}
went() { [[ $out == *"did not start in screen"* ]] && [ -e $tr6/screen-called ] }      # past the check, up to the (stub) screen
stopped() { [ $rc = 1 ] && [[ $out == "FAILED probe-tr-$$: "*"$1"*"Andy"* ]] && [ $(print -r -- $out | wc -l) -eq 1 ] && [ ! -e $tr6/screen-called ] && [ ! -e $tr6/st/launch-probe-tr-$$.sh ] }
open6 $tr6/no;      check "trust: a folder with the flag false → one FAILED line naming it, nothing started" 'stopped $tr6/no'
open6 $tr6/st;      check "trust: a folder with no flag → FAILED" 'stopped $tr6/st'
check "trust: nothing else from the config is printed" '[[ $out != *secret-marker* ]]'
open6 $tr6/yes;     check "trust: a trusted folder opens" 'went'
open6 $tr6/yes/sub; check "trust: a folder under a trusted parent opens" 'went'
open6 $tr6/wt;      check "trust: a worktree of a trusted repository opens" 'went'
check "trust: the config is never written" 'cmp -s $tr6/trust.json $tr6/trust.before'
open6 $tr6/yes MASTER_CLAUDE_JSON=$tr6/absent.json; check "trust: no config file → FAILED" 'stopped $tr6/yes'
print -r -- '{broken secret-marker' > $tr6/bad.json
open6 $tr6/yes MASTER_CLAUDE_JSON=$tr6/bad.json; check "trust: an unreadable config → FAILED, its text not printed" 'stopped $tr6/yes && [[ $out != *secret-marker* ]]'
cp $tr6/trust.json $tr6/cfg/.claude.json; cp $tr6/trust.json $tr6/home/.claude.json
open6 $tr6/yes -u MASTER_CLAUDE_JSON CLAUDE_CONFIG_DIR=$tr6/cfg; check "trust: read from CLAUDE_CONFIG_DIR/.claude.json" 'went'
open6 $tr6/yes -u MASTER_CLAUDE_JSON -u CLAUDE_CONFIG_DIR HOME=$tr6/home; check "trust: read from ~/.claude.json" 'went'
rm -rf "${tr6:?}"
# open-session trust end

# watch NOT STARTED, 30/12: a session with no transcript some minutes after it was opened wakes master once
ns=$(mktemp -d); ns=${ns:A}; mkdir -p $ns/cfg/projects/-repo
read nn nt <<< "$(fakes notstart-$$)"
printf 'screen /dev/%s %s\n' $nt $nn > $tmp/windows.log; echo "$nn ns-mA" > $tmp/session-masters.log
printf '#!/bin/zsh -l\nexport CLAUDE_CONFIG_DIR=%s\n' "${(q)ns}/cfg" > $tmp/launch-$nn.sh
# an older transcript under the same name (the session opened before) does not count
print -r -- '{"type":"custom-title","customTitle":"'$nn'"}' > $ns/cfg/projects/-repo/old.jsonl; touch -t 202601010000 $ns/cfg/projects/-repo/old.jsonl
# another session's transcript that only quotes the name does not count either
ago() { touch -t $(date -v-$1M +%Y%m%d%H%M.%S) $tmp/launch-$nn.sh }
ago 2; print -r -- '{"type":"user","message":"{\"customTitle\":\"'$nn'\"}","customTitle":"master"}' > $ns/cfg/projects/-repo/other.jsonl
out=$($w ns-mA --once); check "watch not started: 2 minutes after opening → silent" '[ -z "$out" ]'
ago 6
out=$($w ns-mA --once); check "watch not started: no transcript after 5 minutes → one NOT STARTED line" '[ "$out" = "NOT STARTED $nn" ]'
out=$($w ns-mA --once); check "watch not started: said once" '[ -z "$out" ]'
ago 7; out=$($w ns-mA --once); check "watch not started: opened again, dead again → said again" '[ "$out" = "NOT STARTED $nn" ]'
ago 8; print -r -- '{"type":"custom-title","customTitle":"'$nn'"}' > $ns/cfg/projects/-repo/new.jsonl
out=$($w ns-mA --once); check "watch not started: a transcript → silent" '[ -z "$out" ]'
ago 9; rm $ns/cfg/projects/-repo/new.jsonl; ago 6; print -r -- '{"type":"agent-name","agentName":"'$nn'"}' > $ns/cfg/projects/-repo/new.jsonl
out=$($w ns-mA --once); check "watch not started: the transcript may name it agentName" '[ -z "$out" ]'
rm $ns/cfg/projects/-repo/new.jsonl
out=$($w ns-mA --once); check "watch not started: seen once as started → never reported later" '[ -z "$out" ]'
ago 6; out=$(MASTER_START_GRACE_MIN=10 $w ns-mA --once); check "watch not started: MASTER_START_GRACE_MIN" '[ -z "$out" ]'
out=$($w ns-mB --once); check "watch not started: another master's session → silent" '[ -z "$out" ]'
# a second fake session: the first one (sleep 60) may be over by now
read nl ntl <<< "$(fakes notstart-loop-$$)"
printf 'screen /dev/%s %s\n' $ntl $nl > $tmp/windows.log; echo "$nl ns-mL" > $tmp/session-masters.log
cp $tmp/launch-$nn.sh $tmp/launch-$nl.sh; touch -t $(date -v-6M +%Y%m%d%H%M.%S) $tmp/launch-$nl.sh
MASTER_WATCH_NO_SWEEP=1 $w ns-mL --every 1 --max-hours 1 > $ns/loop & lp=$!; sleep 4
check "watch not started: the loop wakes with a pointer to ref/watch.md" '! kill -0 $lp 2>/dev/null && grep -qx "NOT STARTED $nl" $ns/loop && grep -q "watch.md §NOT-STARTED" $ns/loop && grep -q "^## §NOT-STARTED" $skill/ref/watch.md'
kill $lp 2>/dev/null
# the two fakes by their own pid, never by pattern
for f in $nn $nl; do kill $(ps -axo pid=,command= | awk -v n="claude -n $f" '$2 == "claude" && index($0, n) {print $1}') 2>/dev/null; done
: > $tmp/windows.log; : > $tmp/session-masters.log; rm -rf "${ns:?}" $tmp/launch-$nn.sh $tmp/launch-$nl.sh
# watch NOT STARTED end

# skill-heavy-nest (30/12, two sessions ran `heavy.sh gates.sh run …`: both slots held by the outer jobs, nothing ran for 79 min).
nh=$skill/heavy.sh; nv=$(mktemp -d); nv=${nv:A}; mkdir -p $nv/state $nv/schuco $nv/Itek; git -C $nv/schuco init -q; git -C $nv/Itek init -q
nr() { local d=$1; shift; (cd $nv/$d && MASTER_STATE_DIR=$nv/state MASTER_HEAVY_WAIT=0 "$@" 2>&1); }
out=$(MASTER_HEAVY_SLOTS=1 nr Itek $nh $nh echo inner); rc=$?
check "heavy nest: without a reservation a nested job runs under its parent's slot" '[ $rc = 0 ] && [[ $out == *inner* ]]'
# the reserved project, the other slot taken: the nested job has only its parent's slot
(cd $nv/Itek && MASTER_STATE_DIR=$nv/state MASTER_HEAVY_SLOTS=2 MASTER_HEAVY_RESERVE=schuco:1 exec $nh sleep 30 >/dev/null 2>&1) & na=$!; sleep 1
out=$(MASTER_HEAVY_SLOTS=2 MASTER_HEAVY_RESERVE=schuco:1 nr schuco $nh $nh echo inner); rc=$?
check "heavy nest: a nested job of the reserved project runs under its parent's slot" '[ $rc = 0 ] && [[ $out == *inner* ]]'
kill $na 2>/dev/null; wait $na 2>/dev/null
# a parent that holds the xcode lock: its own nested xcodebuild test must not wait for it
nx=$nv/xcodebuild; printf '#!/bin/zsh\necho "$@"\n' > $nx; chmod +x $nx
out=$(MASTER_HEAVY_SLOTS=1 nr Itek $nh zsh -c "$nh $nx test -scheme In; : xcodebuild test "); rc=$?
check "heavy nest: a nested xcodebuild test does not wait for its parent's xcode lock" '[ $rc = 0 ] && [[ $out == *"test -scheme In"* ]] && [ ! -d $nv/state/heavy/xcode-lock ]'
# poll until the condition holds (10 s at most): a fixed sleep is a race on a loaded Mac
soon() { local i; for i in {1..100}; do eval "$1" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
# a top-level xcodebuild test that waits for a slot must not keep the xcode lock: the slot's holder may need it nested
printf '#!/bin/zsh\nsleep 2\n%s %s test -scheme In\n' $nh $nx > $nv/inner.sh; chmod +x $nv/inner.sh
(cd $nv/Itek && MASTER_STATE_DIR=$nv/state MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=12 exec $nh $nv/inner.sh > $nv/a.log 2>&1) & na=$!
soon '[ -f $nv/state/heavy/slot-1/pid ]'
out=$(cd $nv/Itek && MASTER_STATE_DIR=$nv/state MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_WAIT=20 $nh $nx test -scheme Wait 2>&1); rc=$?
wait $na; rca=$?
check "heavy nest: a waiter without a slot does not keep the xcode lock from the holder's nested test" '[ $rca = 0 ] && grep -q "test -scheme In" $nv/a.log && [ $rc = 0 ] && [[ $out == *"test -scheme Wait"* ]]'
# a grandchild: the lock belongs to its grandparent
printf '#!/bin/zsh\n%s %s test -scheme Deep\n' $nh $nx > $nv/mid.sh; chmod +x $nv/mid.sh
out=$(MASTER_HEAVY_SLOTS=1 nr Itek $nh zsh -c "$nh $nv/mid.sh; : xcodebuild test "); rc=$?
check "heavy nest: a grandchild xcodebuild test does not wait for its grandparent's xcode lock" '[ $rc = 0 ] && [[ $out == *"test -scheme Deep"* ]] && [ ! -d $nv/state/heavy/xcode-lock ]'

# gates.sh takes its own slot per command: under heavy.sh it stops at once with the command to run instead
ng=$skill/gates.sh
out=$(nr schuco $nh $ng run $nv/schuco it --map $nv/no-map --out $nv); rc=$?
hnl=$'\n'
check "gates under heavy.sh: refused at once, one line with the direct command" '[ $rc = 2 ] && [[ $out != *"$hnl"* ]] && [[ $out == *"without heavy.sh"*"$ng run $nv/schuco it --map $nv/no-map --out $nv"* ]]'
out=$(nr schuco $nh $ng run $nv/schuco it --map $nv/no-map --no-heavy); check "gates --no-heavy under heavy.sh: not refused (it takes no slot)" '[[ $out == "no gate map"* ]]'
mkdir -p $nv/state/heavy/slot-1; echo 999999 > $nv/state/heavy/slot-1/pid
out=$(nr schuco env MASTER_HEAVY_HELD="999999 $nv/state/heavy/slot-1" $ng run $nv/schuco it --map $nv/no-map); check "gates: a left-over MASTER_HEAVY_HELD of a dead job does not refuse" '[[ $out == "no gate map"* ]]'
check "docs say gates.sh is called directly" 'grep -q "without heavy.sh" $skill/SKILL.md && grep -q "without heavy.sh" $skill/ref/sessions.md && grep -q "without heavy.sh" $skill/ref/scripts.md'

# watch HEAVY-STUCK: every slot held, somebody waits, no start / end for 20 minutes, the holders use next to no CPU
nw=$(mktemp -d); nw=${nw:A}
nwatch() { MASTER_STATE_DIR=$nw MASTER_HEAVY_SLOTS=1 $skill/watch.sh ns-nest --once; }
old() { local t=$(date -v-$1M +%Y%m%d%H%M.%S); touch -t $t $nw/heavy/slot-*(N/) }
(cd $nv/Itek && MASTER_STATE_DIR=$nw MASTER_HEAVY_SLOTS=1 exec $nh sleep 60 >/dev/null 2>&1) & na=$!; soon '[ -f $nw/heavy/slot-1/pid ]'
nwatch >/dev/null; old 25
out=$(nwatch); check "watch heavy stuck: nobody waits → silent" '[[ $out != *HEAVY-STUCK* ]]'
: > $nw/heavy/wait-$$
out=$(nwatch); check "watch heavy stuck: a mark whose pid is no heavy.sh is no waiter, and is removed" '[[ $out != *HEAVY-STUCK* ]] && [ ! -e $nw/heavy/wait-$$ ]'
(cd $nv/Itek && MASTER_STATE_DIR=$nw MASTER_HEAVY_SLOTS=1 exec $nh true >/dev/null 2>&1) & nb=$!; soon '[ -n "$(print -l $nw/heavy/wait-*(N))" ]'; old 5
out=$(nwatch); check "watch heavy stuck: a job started 5 minutes ago → silent" '[[ $out != *HEAVY-STUCK* ]]'
old 25; out=$(MASTER_HEAVY_SLOTS=2 MASTER_STATE_DIR=$nw $skill/watch.sh ns-nest --once); check "watch heavy stuck: a slot is free → silent" '[[ $out != *HEAVY-STUCK* ]]'
out=$(nwatch); check "watch heavy stuck: all held, one waits, nothing for 25 min, idle → one line" '[[ $out == "HEAVY-STUCK heavy 1/1: "*"sleep 60"*"1 waiting"* ]] && [[ $out != *"$hnl"* ]]'
out=$(nwatch); check "watch heavy stuck: said once" '[[ $out != *HEAVY-STUCK* ]]'
kill $na 2>/dev/null; wait $na 2>/dev/null; wait $nb 2>/dev/null
check "heavy nest: no waiter mark is left behind" '[ -z "$(print -l $nw/heavy/wait-*(N))" ]'
# the same, but the holder is working
rm -rf $nw/heavy $nw/watch-ns-nest
(cd $nv/Itek && MASTER_STATE_DIR=$nw MASTER_HEAVY_SLOTS=1 exec $nh timeout 60 zsh -c 'while :; do :; done' >/dev/null 2>&1) & na=$!; soon '[ -f $nw/heavy/slot-1/pid ]'
(cd $nv/Itek && MASTER_STATE_DIR=$nw MASTER_HEAVY_SLOTS=1 exec $nh true >/dev/null 2>&1) & nb=$!; soon '[ -n "$(print -l $nw/heavy/wait-*(N))" ]'; sleep 5
nwatch >/dev/null; old 25; rm -f $nw/watch-ns-nest/heavy-stuck
out=$(nwatch); check "watch heavy stuck: the holder uses CPU → silent" '[[ $out != *HEAVY-STUCK* ]]'
out=$(MASTER_HEAVY_IDLE_CPU=100000 nwatch); check "watch heavy stuck: (control) the same state under a high CPU limit fires" '[[ $out == HEAVY-STUCK* ]]'
kill $na 2>/dev/null; wait $na 2>/dev/null; wait $nb 2>/dev/null
# the waiter waits for the xcode lock, not for a slot
rm -rf $nw/heavy $nw/watch-ns-nest
(cd $nv/Itek && MASTER_STATE_DIR=$nw MASTER_HEAVY_SLOTS=1 exec $nh zsh -c "sleep 60; : xcodebuild test " >/dev/null 2>&1) & na=$!; soon '[ -f $nw/heavy/slot-1/pid ]'
(cd $nv/Itek && MASTER_STATE_DIR=$nw MASTER_HEAVY_SLOTS=1 exec $nh $nx test -scheme Q >/dev/null 2>&1) & nb=$!; soon '[ -n "$(print -l $nw/heavy/wait-*(N))" ]'
nwatch >/dev/null; old 25; rm -f $nw/watch-ns-nest/heavy-stuck
out=$(MASTER_HEAVY_IDLE_CPU=100000 nwatch); check "watch heavy stuck: a job that waits for the xcode lock counts as waiting" '[[ $out == HEAVY-STUCK*"1 waiting"* ]]'
# simulator apps and test runners are children of launchd_sim, not of xcodebuild
ln -s /usr/bin/yes $nv/launchd_sim; $nv/launchd_sim >/dev/null 2>&1 & ns=$!; sleep 5
rm -f $nw/watch-ns-nest/heavy-stuck
out=$(nwatch); check "watch heavy stuck: a busy simulator under a held xcode lock → silent" '[[ $out != *HEAVY-STUCK* ]]'
kill $ns 2>/dev/null; wait $ns 2>/dev/null
kill $na 2>/dev/null; wait $na 2>/dev/null; wait $nb 2>/dev/null
check "watch heavy stuck: a rare event with its section in ref/watch.md" 'grep -q "^## §HEAVY-STUCK" $skill/ref/watch.md && grep -q "HEAVY-STUCK.*§\|METRICS|DISK|MEMORY|TIMEOUT|HEAVY-STUCK" $skill/watch.sh'
rm -rf "${nv:?}" "${nw:?}"
source $skill/tests/gates-since.zsh   # what changed since the gated head, and board-commit.sh while an item lands
source $skill/tests/second-machine.zsh   # gates.sh takes a verdict of the second machine; also alone: zsh tests/second-machine.zsh
source $skill/tests/review-cover.zsh   # done-check.sh reads all reviews of an item together
source $skill/tests/heavy-lend.zsh   # a slot whose job only waits is lent; also alone: zsh tests/heavy-lend.zsh
# item 5 (30/12, a closed session left nine headless Chrome running 2.5 h): closing lists what still works in its worktree.
# Stand-ins: perl under a Chrome binary's name, its flags as arguments after the script.
lw=$(mktemp -d); lw=${lw:A}; lr=$lw/repo; lt=$lw/repo-wt/item-x; mkdir -p $lw/state $lw/bin $lr $lw/outside
ln -s $(command -v perl) "$lw/bin/Google Chrome"
git init -q -b main $lr; git -C $lr -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
git -C $lr worktree add -q $lt -b item-x; mkdir $lt/sub
lpids=()
# standin <cwd> <perl|sleep> [flags…]; the pid is in REPLY
standin() { local d=$1 k=$2; shift 2
  if [ $k = chrome ]; then (cd $d && exec "$lw/bin/Google Chrome" -e 'sleep 60' -- "$@") >/dev/null 2>&1 &
  else (cd $d && exec sleep 60) >/dev/null 2>&1 & fi
  REPLY=$!; lpids+=($!); }
lc() { MASTER_STATE_DIR=$lw/state MASTER_SCREEN=$stub/screen-noop $skill/close-session.sh "$@" 2>&1; }
alive() { local s; s=$(ps -o stat= -p $1 2>/dev/null); [ -n "$s" ] && [[ $s != Z* ]]; }
echo "probe-lw-$$ $lt" > $lw/state/repos.log
standin $lt/sub chrome --headless=new --user-data-dir=$lw/profile; c1=$REPLY
standin $lt chrome --headless --user-data-dir=/Users/someone/Library/Chrome; c2=$REPLY
standin $lt sleep; c3=$REPLY
standin $lw/outside chrome --headless --user-data-dir=$lw/profile2; c4=$REPLY
standin $lr chrome --headless --user-data-dir=$lw/profile3; c5=$REPLY
soon "lsof -a -p $c5 -d cwd -Fn | grep -q $lr"; sleep 0.3
out=$(lc probe-lw-$$); rc=$?
check "close: no running session keeps its line and exit 1" '[ $rc = 1 ] && [[ $out == "no running session named"* ]]'
check "close: headless Chrome with a temp profile in the worktree is stopped and said" '! alive $c1 && [[ $out == *"stopped headless Chrome pid $c1"* ]]'
lline=$(print -r -- "$out" | grep '^left running')
check "close: another profile and another program are named in one line and left" 'alive $c2 && alive $c3 && [[ $lline == *"$c2 "* && $lline == *"$c3 "* ]]'
check "close: outside the worktree nothing is touched or named" 'alive $c4 && alive $c5 && [[ $out != *"$c4"* && $out != *"$c5"* ]]'
echo "probe-lm-$$ $lr" > $lw/state/repos.log
out=$(lc probe-lm-$$)
check "close: a session in the main checkout stops nothing" 'alive $c5 && [[ $out != *"headless"* && $out != *"left running"* ]]'
standin $lt chrome --headless --user-data-dir=$lw/profile4; c6=$REPLY
printf '#!/bin/zsh\nsleep 30\n' > $lw/claude; chmod +x $lw/claude
(exec -a "claude -n probe-lo-$$ x" sleep 60) & lo=$!; lpids+=($lo)
printf 'probe-ls-%s %s\nprobe-lo-%s %s\n' $$ $lt $$ $lt > $lw/state/repos.log
soon "pgrep -f 'claude -n probe-lo-$$' >/dev/null"
out=$(lc probe-ls-$$)
check "close: a worktree another running session shares is left alone" 'alive $c6 && [[ $out != *headless* ]]'
kill $lo 2>/dev/null; soon "! alive $lo"
# item-close passes the worktree itself (the sweep may have dropped the repos.log line) and shows the lines
: > $lw/state/repos.log
out=$(cd $lr && MASTER_STATE_DIR=$lw/state MASTER_SCREEN=$stub/screen-noop $skill/item-close.sh item-x probe-master 2>&1)
check "item-close: stops the worktree's headless Chrome without a repos.log line" '! alive $c6 && [[ $out == *"stopped headless Chrome pid $c6"* ]]'
printf '#!/bin/zsh\nprint -r -- "closed $1"; print -r -- "left running in /x: 1 y"\n' > $lw/close; chmod +x $lw/close
git -C $lr worktree add -q $lw/repo-wt/item-y -b item-y
out=$(cd $lr && MASTER_STATE_DIR=$lw/state MASTER_CLOSE_SESSION=$lw/close $skill/item-close.sh item-y probe-master 2>&1)
check "item-close: shows what a closed session left running" '[[ $out == *"left running in /x: 1 y"* && $out != *"closed item-y"* ]]'
# review: a live claude in the worktree (no -n name, or registered on a subfolder) → nothing is stopped
: > $lw/state/repos.log
standin $lt chrome --headless --user-data-dir=$lw/profile5; c7=$REPLY
(cd $lt && exec -a "claude --resume abc" sleep 60) >/dev/null 2>&1 & cl=$!; lpids+=($cl)
soon "lsof -a -p $cl -d cwd -Fn | grep -q item-x"; sleep 0.3
out=$(MASTER_SESSION_DIR=$lt lc probe-ln-$$)
check "close: a claude still working in the worktree keeps its Chrome" 'alive $c7 && [[ $out != *"stopped headless"* && $out == *"left running"*"$c7 "* ]]'
kill $cl 2>/dev/null; soon "! alive $cl"
(exec -a "claude -n probe-lz-$$ x" sleep 60) & lz=$!; lpids+=($lz)
printf 'probe-lz-%s %s\n' $$ $lt/sub > $lw/state/repos.log
soon "pgrep -f 'claude -n probe-lz-$$' >/dev/null"
out=$(MASTER_SESSION_DIR=$lt lc probe-ln-$$)
check "close: a running session registered on a subfolder keeps the worktree" 'alive $c7 && [[ $out != *headless* ]]'
kill $lz 2>/dev/null; soon "! alive $lz"
# only a main Chrome counts; a profile is judged by where it really is, and a repeated flag is not trusted
: > $lw/state/repos.log
ln -s $HOME $lw/homelink
standin $lt chrome --type=renderer --headless --user-data-dir=$lw/profile5; h1=$REPLY
standin $lt chrome --headless --user-data-dir=$lw/homelink; y1=$REPLY
standin $lt chrome --headless --user-data-dir=$lw/profile6 --user-data-dir=/Users/someone/Library/Chrome; y2=$REPLY
soon "lsof -a -p $y2 -d cwd -Fn | grep -q item-x"; sleep 0.3
out=$(MASTER_SESSION_DIR=$lt lc probe-ln-$$)
check "close: a Chrome helper is neither stopped on its own nor listed" 'alive $h1 && [[ $out != *"$h1"* ]]'
check "close: a symlink out of temp or a repeated profile flag is not stopped" 'alive $y1 && alive $y2 && [[ $out == *"left running"*"$y1 "* && $out == *"$y2 "* ]]'
ln -s $(command -v perl) $lw/bin/chrome_crashpad_handler
(cd $lt && exec $lw/bin/chrome_crashpad_handler -e 'sleep 60') >/dev/null 2>&1 & cp1=$!; lpids+=($cp1)
soon "lsof -a -p $cp1 -d cwd -Fn | grep -q item-x"; sleep 0.3
out=$(MASTER_SESSION_DIR=$lt lc probe-ln-$$)
check "close: Chrome's crash handler is not listed" 'alive $cp1 && [[ $out != *"$cp1 "* ]]'
for p in $lpids; do alive $p && kill $p 2>/dev/null; done
wait $lpids 2>/dev/null; lpids=()
# (c) the sweep cleans up for the sessions it closes, by the same function
git -C $lr worktree add -q $lw/repo-wt/item-o -b item-o
git -C $lr worktree add -q $lw/repo-wt/item-r -b item-r
lo2=$lw/repo-wt/item-o; lrn=$lw/repo-wt/item-r
standin $lt chrome --headless --user-data-dir=$lw/s1; w1=$REPLY
standin $lt sleep; w2=$REPLY
standin $lo2 chrome --headless --user-data-dir=$lw/s2; w3=$REPLY
standin $lrn chrome --headless --user-data-dir=$lw/s3; w4=$REPLY
(exec -a "claude -n probe-sw3-$$ x" sleep 60) & lv=$!; lpids+=($lv)
printf 'screen /dev/ttys991 probe-sw1-%s\nscreen /dev/ttys989 probe-sw2-%s\nscreen /dev/ttys988 probe-sw3-%s\n' $$ $$ $$ > $lw/state/windows.log
printf 'probe-sw1-%s mA\nprobe-sw2-%s mB\n' $$ $$ > $lw/state/session-masters.log
printf 'probe-sw1-%s %s\nprobe-sw2-%s %s\nprobe-sw3-%s %s\n' $$ $lt $$ $lo2 $$ $lrn > $lw/state/repos.log
soon "lsof -a -p $w4 -d cwd -Fn | grep -q item-r"; soon "pgrep -f 'claude -n probe-sw3-$$' >/dev/null"; sleep 0.3
out=$(MASTER_SESSION_DIR=$lo2 MASTER_NO_TERMINAL_SWEEP=1 lc --sweep --master mA)
check "sweep: stops the headless Chrome of a session it closes and names the rest" '! alive $w1 && alive $w2 && [[ $out == *"stopped headless Chrome pid $w1"* && $out == *"left running in $lt: $w2 "* ]]'
check "sweep: another master's dead session is not cleaned up" 'alive $w3 && [[ $out != *"$w3"* ]]'
check "sweep: a name that runs again is not cleaned up" 'alive $w4 && [[ $out != *"$w4"* ]]'
check "sweep: the count line stays last" '[[ ${out##*$'\''\n'\''} == "swept "*", orphans "* ]]'
for p in $lpids; do alive $p && kill $p 2>/dev/null; done
printf '#!/bin/zsh\nprint -r -- "left running in /x: 9 y"; print -r -- "swept 1, orphans 0"; print -r -- "s1 probe-sw" > %s/state/sweep-closed-probe-sw\n' $lw > $lw/fsweep; chmod +x $lw/fsweep
MASTER_STATE_DIR=$lw/state MASTER_SWEEP_CMD=$lw/fsweep MASTER_SWEEP_EVERY=1 timeout 20 $skill/watch.sh probe-sw --briefs $lw/outside --every 1 > $lw/sw-out 2>&1
check "watch: SWEPT carries what the closed session left running" 'grep -q "^SWEPT closed: s1" $lw/sw-out && grep -q "^left running in /x: 9 y" $lw/sw-out'
# review: another master's sweep keeps the repos.log line its cleanup needs; a kept session holds a shared worktree
lpids=()
standin $lo2 chrome --headless --user-data-dir=$lw/s4; x1=$REPLY
standin $lt chrome --headless --user-data-dir=$lw/s5; x2=$REPLY
printf 'screen /dev/ttys987 probe-xa-%s\nscreen /dev/ttys986 probe-xb-%s\nscreen /dev/ttys985 probe-xc-%s\n' $$ $$ $$ > $lw/state/windows.log
printf 'probe-xa-%s mA\nprobe-xb-%s mB\nprobe-xc-%s mB\n' $$ $$ $$ > $lw/state/session-masters.log
printf 'probe-xa-%s %s\nprobe-xb-%s %s\nprobe-xc-%s %s\n' $$ $lt $$ $lt $$ $lo2 > $lw/state/repos.log
soon "lsof -a -p $x2 -d cwd -Fn | grep -q item-x"; sleep 0.3
out=$(MASTER_NO_TERMINAL_SWEEP=1 lc --sweep --master mA)
check "sweep: a worktree a kept session is registered for is left alone" 'alive $x2 && [[ $out != *"$x2"* ]]'
check "sweep: another master's repos.log lines stay" 'grep -q "^probe-xc-$$ " $lw/state/repos.log && grep -q "^probe-xb-$$ " $lw/state/repos.log && ! grep -q "^probe-xa-$$ " $lw/state/repos.log'
out=$(MASTER_NO_TERMINAL_SWEEP=1 lc --sweep --master mB)
check "sweep: that master's own sweep then cleans up" '! alive $x1 && ! alive $x2 && [[ $out == *"pid $x1"* && $out == *"pid $x2"* ]]'
for p in $lpids; do alive $p && kill $p 2>/dev/null; done
printf '#!/bin/zsh\nprint -r -- "stopped headless Chrome pid 7 (in /x)"; print -r -- "swept 1, orphans 0"\n' > $lw/fsweep
MASTER_STATE_DIR=$lw/state MASTER_SWEEP_CMD=$lw/fsweep MASTER_SWEEP_EVERY=1 timeout 20 $skill/watch.sh probe-sx --briefs $lw/outside --every 1 > $lw/sw-out 2>&1
check "watch: a stop for a session with no master record is still reported" 'grep -q "^SWEPT leftovers:" $lw/sw-out && grep -q "^stopped headless Chrome pid 7 " $lw/sw-out && grep -q "§SWEPT" $lw/sw-out'
check "ref/watch.md §SWEPT says what to do with the leftover lines" 'sed -n "/^## §SWEPT/,\$p" $skill/ref/watch.md | grep -q "left running in"'
# (b) the launch prompt and the rules say which scripts are never wrapped
check "launch prompt: gates.sh, saved-count and the review runner are called directly" 'grep -q "Riêng gates.sh, saved-count và review runner thì gọi trực tiếp, không bọc heavy.sh: gates.sh tự lấy chỗ" $skill/open-session.sh'
check "SKILL.md and ref/sessions.md: the heavy rule names the exception" '[ $(grep -c "gates.sh is called directly" $skill/SKILL.md) -ge 2 ] && grep -q "saved-count and the review runner" $skill/ref/sessions.md'
wait $lpids 2>/dev/null
rm -rf "${lw:?}"
# skill-heavy-nest end

# skill-no-screen-typing: Andy never has to open a session's screen to type a word (30/12)
# (a) the shapes Claude Code cannot read are refused before it asks
while IFS=$'\t' read -r want gc; do
  gc=${gc//\\n/$'\n'}; got=$([ -n "$(sg "$gc")" ] && echo DENY || echo allow)
  check "guard shape: $want ${gc//$'\n'/\\n}" '[ $got = $want ]'
done < $skill/tests/guard-shape-cases.tsv
out=$(sg 'echo ${#${=F}}')
check "guard shape: the reason says split it, and that nothing ran" '[[ $out == *"split it: one plain command per call, edits with the Edit tool"* && $out == *"Nothing in this command ran"* ]]'
# (b) master's own hook: no key typed into a session's screen
nh=$tmp/nst-home; mkdir -p $nh/.claude/skills; ln -s $skill $nh/.claude/skills/master
mhook=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["hooks"]["PreToolUse"][0]["hooks"][0]["command"])' $skill/master-settings.json 2>/dev/null)
mg() { python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1" | HOME=$nh sh -c "$mhook"; }
while IFS=$'\t' read -r want gc; do
  gc=${gc//\\n/$'\n'}; o=$(mg "$gc" 2>&1); rc=$?; got=$([[ $o == *'"permissionDecision": "deny"'* ]] && echo DENY || echo allow)
  check "master guard: $want ${gc//$'\n'/\\n}" '[ -n "$mhook" ] && [ $got = $want ] && [ $rc = 0 ]'
done < $skill/tests/guard-master-cases.tsv
o=$(mg 'screen -S eds -p 0 -X stuff 1'); check "master guard: the reason says ask Andy in your own chat" '[[ $o == *"ask Andy in your own chat"* && $o == *"andy-word"* ]]'
o=$(print -r -- 'not json' | HOME=$nh sh -c "$mhook" 2>&1); rc=$?
check "master guard: input it cannot read → says so, does not block" '[ -n "$mhook" ] && [ $rc = 1 ] && [[ $o == *"not checked"* ]]'
o=$(print -r -- '{}' | HOME=$tmp/nst-nowhere sh -c "$mhook" 2>&1); rc=$?
check "master guard: script missing → says so, does not block (never exit 2)" '[ -n "$mhook" ] && [ $rc = 1 ] && [[ $o == *"not checked"* ]]'
python3 -I - $skill/master-settings.json <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
cmd = d["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
assert d == {"env": {"CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "75"},
             "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": cmd, "timeout": 10}]}]}}
PY
check "master-settings.json: the env value and one PreToolUse hook, nothing else" '[ $? = 0 ]'
# (c) close-session types /exit only into a plain input line it has read
cat > $stub/screen-nst <<'STUB'
#!/bin/zsh
d=${0:h:h}
[ "$1" = -ls ] && { printf '\t123.%s\t(Detached)\n' "$(cat $d/nst-name)"; exit 0; }
print -r -- "$*" >> $d/nst-calls
[[ "$*" == *"-X hardcopy"* ]] && { cp $d/nst-screen ${@[-1]}; exit 0; }
[[ "$*" == *"-X stuff /exit"* ]] && cp $d/nst-after $d/nst-screen
[[ "$*" == *"-X stuff "$'\r'* || "$*" == *"-X quit"* ]] && kill $(cat $d/nst-pid)
exit 0
STUB
chmod +x $stub/screen-nst
rule='\000\000\000\000\000\000\000\000\000\000\000\000'
box() { printf "  done.\n$rule probe-nst $rule\n$1\n$rule$rule\n  probe-nst · Sonnet\n  bypass permissions on (shift+tab to cycle)\n"; }
nst() {  # <case>: run close-session on a fake claude; $tmp/nst-screen and nst-after are set by the caller
  print -r -- probe-nst-$1-$$ > $tmp/nst-name; rm -f $tmp/nst-calls
  zsh -c "exec -a 'claude -n probe-nst-$1-$$ --model x' sleep 60" & print $! > $tmp/nst-pid; sleep 0.5
  out=$(MASTER_SCREEN=$stub/screen-nst $skill/close-session.sh probe-nst-$1-$$ 2>&1); rc=$?
  calls=$(cat $tmp/nst-calls 2>/dev/null); kill $(cat $tmp/nst-pid) 2>/dev/null
}
box 'o\240' > $tmp/nst-screen; box 'o\240/exit' > $tmp/nst-after; nst plain
check "close: a plain input line → /exit, then Enter" '[[ $calls == *"-X stuff /exit"* && $calls == *"-X stuff "$'"'"'\r'"'"'* && $rc = 0 && $out == "closed probe-nst-plain-"* ]]'
printf '──────────────\n❯ \n──────────────\n  ? for shortcuts\n' > $tmp/nst-screen; printf '──────────────\n❯ /exit\n──────────────\n' > $tmp/nst-after; nst utf8
check "close: the same drawn in UTF-8 → /exit, then Enter" '[[ $calls == *"-X stuff /exit"* && $calls == *"-X stuff "$'"'"'\r'"'"'* && $rc = 0 ]]'
printf " Bash command\n Do you want to proceed?\n o\240 1. Yes\n   2. No\n Esc to cancel\n" > $tmp/nst-screen; nst menu
check "close: a question menu → no key, only quit" '[[ $calls != *"-X stuff"* && $calls == *"-X quit"* && $rc = 0 ]]'
box 'o\240 1. Yes, do it' > $tmp/nst-screen; nst menubox
check "close: a numbered choice between two rules → no key" '[[ $calls != *"-X stuff"* && $calls == *"-X quit"* ]]'
printf 'Do you trust this folder?\no\240No, exit\n  Yes, I trust this folder\n' > $tmp/nst-screen; nst trust
check "close: the folder-trust dialog → no key" '[[ $calls != *"-X stuff"* && $calls == *"-X quit"* ]]'
: > $tmp/nst-screen; nst empty
check "close: an empty hardcopy → no key, only quit" '[[ $calls != *"-X stuff"* && $calls == *"-X quit"* && $rc = 0 ]]'
box 'o\240half typed words' > $tmp/nst-screen; nst typed
check "close: text already in the input line → no key" '[[ $calls != *"-X stuff"* && $calls == *"-X quit"* ]]'
box 'o\240' > $tmp/nst-screen; printf ' Do you want to proceed?\n o\240 1. Yes\n' > $tmp/nst-after; nst race
check "close: a prompt that appears after /exit → no Enter" '[[ $calls == *"-X stuff /exit"* && $calls != *"-X stuff "$'"'"'\r'"'"'* && $calls == *"-X quit"* ]]'
# the iTerm / Terminal.app branch: the same rule
cat > $stub/osa-nst <<'STUB'
#!/bin/zsh
d=${0:h:h}
print -r -- "$*" >> $d/nst-osa
[[ "$*" == *contents* ]] && { cat $d/nst-screen; exit 0; }
[[ "$*" == *"write text"* ]] && { kill $(cat $d/nst-pid); echo hit; }
exit 0
STUB
chmod +x $stub/osa-nst
nsto() {
  rm -f $tmp/nst-osa; zsh -c "exec -a 'claude -n probe-nsto-$1-$$ --model x' sleep 40" & print $! > $tmp/nst-pid; sleep 0.5
  out=$(MASTER_SCREEN=$stub/screen-noop MASTER_OSASCRIPT=$stub/osa-nst $skill/close-session.sh probe-nsto-$1-$$ 2>&1); rc=$?; calls=$(cat $tmp/nst-osa); kill $(cat $tmp/nst-pid) 2>/dev/null; }
printf '──────────────\n❯ \n──────────────\n' > $tmp/nst-screen; nsto plain
check "close (window): a plain input line → write text /exit" '[[ $calls == *"write text"* && $rc = 0 ]]'
printf ' Do you want to proceed?\n ❯ 1. Yes\n   2. No\n' > $tmp/nst-screen; nsto menu
check "close (window): a question menu → nothing typed, window left open" '[[ $calls != *"write text"* && $calls != *"do script"* && $rc = 1 && $out == *"nothing typed"* ]]'
# (d) watch, the ref files and the brief template
check "ref/watch.md §PROMPT: no Esc, no answer, ask Andy" 'w_=$(sed -n "/^## §PROMPT/,/^## §[^P]/p" $skill/ref/watch.md); [[ $w_ == *"do not press Esc or answer"* && $w_ == *"andy-word"* && $w_ != *"decline it"* ]]'
check "ref/sessions.md §andy-word: ask in own chat, quote with time, keep the work, no yes = wait" 'a_=$(sed -n "/^## §andy-word/,/^## §[^a]/p" $skill/ref/sessions.md); [[ $a_ == *"your own chat"* && $a_ == *"quote"*"time"* && $a_ == *"patch"* && $a_ == *"No yes"* && $a_ == *"exactly the steps"* ]]'
check "SKILL.md brief template says one plain command, once" '[ $(grep -c "one plain command per call" $skill/SKILL.md) = 1 ]'
# skill-no-screen-typing end

source $skill/tests/tidy.sh   # tidy.sh on fake folders, repos and processes; also alone: zsh tests/tidy.sh

# before the cleanup quits them: the suite itself leaves no screen session (open-session.sh under a stub screen makes none)
sl=$(screens_left | tr '\n' ' ')
check "no screen session of this test run is left (${sl:-none})" '[ -z "$sl" ]'
for s in ${=sl}; do command screen -S $s -X quit >/dev/null 2>&1; done

# last: nothing this run started is still alive (the cleanup kills it; a survivor of kill -9 means a guard is broken)
n_left=$(test_pids | wc -l | tr -d ' '); [ $n_left -gt 0 ] && echo "cleanup: killing $n_left leftover test process(es)"
cleanup_run
left=$(test_pids | tr '\n' ' ')
check "no process of this test run is left (${left:-none})" '[ -z "$left" ]'

[ $fail = 0 ] && { echo "ok $pass"; exit 0; }; echo "failed $fail of $((pass+fail))"; exit 1
