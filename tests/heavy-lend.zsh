#!/bin/zsh
# Created by Andy
# A slot whose job only waits is lent, and master hears of it (31/12: 89 min in a slot with 0:00 CPU, a job of the same session behind
# it). run.sh sources this file; it also runs alone: zsh tests/heavy-lend.zsh
# Most holders are fakes: a slot folder with the pid of a `sleep` and hand-written readings, so nothing has to be idle for minutes.
if [ -z "$MASTER_TEST_RUN" ]; then
  hl_alone=1; skill=${0:A:h:h}; tmp=$(mktemp -d) && [ -d "$tmp" ] || exit 1; unset -m 'MASTER_*'; pass=0; fail=0
  export MASTER_TEST_RUN=$$-$RANDOM MASTER_STATE_DIR=$tmp MASTER_NO_ORPHANS=1 MASTER_WATCH_CLAUDE_RE='heavy-lend' MASTER_NO_TERMINAL_SWEEP=1
  printf 'free=90\npressure=1\nswap=0\nsegments=0\ndisk=100000\n' > $tmp/mem.fake; export MASTER_MEM_FAKE=$tmp/mem.fake
  mkdir -p $tmp/tidy/{scratch,projects,sessions,memory}
  export MASTER_TIDY_SCRATCH=$tmp/tidy/scratch MASTER_TIDY_PROJECTS=$tmp/tidy/projects MASTER_TIDY_SESSIONS=$tmp/tidy/sessions MASTER_TIDY_MEMORY=$tmp/tidy/memory MASTER_TIDY_TMP=$tmp/tidy/tmp MASTER_TIDY_CACHE=$tmp/tidy/cache MASTER_TIDY_FREE_GB=0
  check() { if () { eval "$1"; } "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1"; fi; }
  soon() { local i; for i in {1..100}; do eval "$1" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
  trap 'kill $hl_pids 2>/dev/null; rm -rf $tmp' EXIT
fi
hl=$(mktemp -d); hl=${hl:A}; hs=$hl/state/heavy; hh=$skill/heavy.sh; hl_pids=()
mkdir -p $hs $hl/schuco $hl/Itek; git -C $hl/schuco init -q; git -C $hl/Itek init -q
# run a job at once or give up (75):   hr <project> <slots> <reserve or ""> <command…>
hr() { local d=$1 n=$2 r=$3; shift 3; (cd $hl/$d && MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=$n MASTER_HEAVY_RESERVE=$r MASTER_HEAVY_WAIT=0 $hh "$@" 2>&1); }
# a job that holds slot <n> and has been idle for <min> minutes:   hold <n> <project> <min>
hold() {
  sleep 300 & hp=$!; hl_pids+=($hp); mkdir -p $hs/slot-$1
  echo $hp > $hs/slot-$1/pid; echo $2 > $hs/slot-$1/project; echo "node driver.mjs $1" > $hs/slot-$1/label; echo item-$1 > $hs/slot-$1/item
  readings $hp $3
}
readings() { print -r -- "{\"pid\": $1, \"idle_since\": $(( $(date +%s) - $2 * 60 - 5 ))}" > $hs/mem-$1.json; }
clear_all() { kill $hl_pids 2>/dev/null; wait $hl_pids 2>/dev/null; hl_pids=(); rm -rf "${hs:?}"; mkdir -p $hs; }

# --- who gets the slot
hold 1 schuco 9; p1=$hp
out=$(hr schuco 1 "" echo ran); rc=$?
check "lend: a slot whose job has been idle for 9 min is lent to the next job" '[ $rc = 0 ] && [[ $out == *"runs in slot-1, lent by item-1"*"for 9 min"* && $out == *ran* ]]'
check "lend: the idle job lives on and keeps its slot, the loan is gone" 'kill -0 $p1 && [ "$(cat $hs/slot-1/pid)" = $p1 ] && [ ! -e $hs/slot-1/lent ]'
readings $p1 4; hr schuco 1 "" true >/dev/null; rc=$?; check "lend: idle for 4 min → not yet" '[ $rc = 75 ]'
readings $p1 9; MASTER_HEAVY_LEND_MIN=0 hr schuco 1 "" true >/dev/null; rc=$?; check "lend: MASTER_HEAVY_LEND_MIN=0 → never" '[ $rc = 75 ]'
MASTER_HEAVY_LEND_MIN=20 hr schuco 1 "" true >/dev/null; rc=$?; check "lend: the limit is a setting" '[ $rc = 75 ]'
touch -t 202001010000 $hs/mem-$p1.json; hr schuco 1 "" true >/dev/null; rc=$?; check "lend: old readings (no guard writes them) say nothing → not lent" '[ $rc = 75 ]'
print -r -- "{\"pid\": $p1}" > $hs/mem-$p1.json; hr schuco 1 "" true >/dev/null; rc=$?; check "lend: readings without idle_since (an older guard) → not lent" '[ $rc = 75 ]'
readings $p1 9; mkdir -p $hs/xcode-lock; echo $p1 > $hs/xcode-lock/pid
hr schuco 1 "" true >/dev/null; rc=$?; check "lend: a job with the xcode lock is never idle (its simulator is outside its tree)" '[ $rc = 75 ]'
rm -rf $hs/xcode-lock; mkdir -p $hs/slot-1/nested; echo $$ > $hs/slot-1/nested/pid; mkdir -p $hs/xcode-lock; echo $$ > $hs/xcode-lock/pid
hr schuco 1 "" true >/dev/null; rc=$?; check "lend: nor is one whose nested job has the xcode lock" '[ $rc = 75 ]'
rm -rf $hs/xcode-lock $hs/slot-1/nested

# --- one loan at a time; --status; the lender ends first
(cd $hl/schuco && MASTER_ITEM=item-b MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 exec $hh sleep 60 >/dev/null 2>&1) & b=$!; hl_pids+=($b)
soon '[ -f $hs/slot-1/lent/pgid ]'; check "lend: the borrower is written down in the slot" '[ "$(cat $hs/slot-1/lent/pid)" = $b ] && [ "$(cat $hs/slot-1/lent/item)" = item-b ]'
hr schuco 1 "" true >/dev/null; rc=$?; check "lend: one loan per slot" '[ $rc = 75 ]'
out=$(MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 $hh --status); check "lend: --status counts the slot once and names the loan" '[[ $out == "heavy 1/1: $p1 "*"[lent slot-1 $b sleep 60]" ]]'
kill $p1; wait $p1 2>/dev/null
hr schuco 1 "" true >/dev/null; rc=$?; check "lend: the lender has ended, the loan still holds the slot" '[ $rc = 75 ] && [ -d $hs/slot-1/lent ]'
out=$(MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 $hh --status); check "lend: --status still counts it" '[[ $out == "heavy 1/1: $b "* ]]'
kill $b; wait $b 2>/dev/null
hr schuco 1 "" true >/dev/null; rc=$?; check "lend: both have ended → the slot is free" '[ $rc = 0 ] && [ ! -d $hs/slot-1 ]'

# --- the kept slot (schuco:1 of 2)
clear_all; hold 1 Itek 0; hold 2 schuco 9; p2=$hp
hr Itek 2 schuco:1 true >/dev/null; rc=$?; check "lend: a second job of another project does not borrow the kept slot" '[ $rc = 75 ]'
hr schuco 2 schuco:1 true >/dev/null; rc=$?; check "lend: a job of the reserved project does" '[ $rc = 0 ]'
clear_all; hold 1 schuco 0; hold 2 schuco 9
(cd $hl/Itek && MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=2 MASTER_HEAVY_RESERVE=schuco:1 exec $hh sleep 60 >/dev/null 2>&1) & b=$!; hl_pids+=($b)
soon '[ -d $hs/slot-2/lent ]'; check "lend: another project borrows while its own limit leaves room" '[ "$(cat $hs/slot-2/lent/pid)" = $b ]'
readings $(cat $hs/slot-1/pid) 9
hr Itek 2 schuco:1 true >/dev/null; rc=$?; check "lend: a loan counts against that limit" '[ $rc = 75 ]'
clear_all; hold 1 Itek 9; hold 2 schuco 0
hr Itek 2 schuco:1 true >/dev/null; rc=$?; check "lend: another project borrows from its like" '[ $rc = 0 ]'

# --- a real job: the guard's own measure, and what the job's session is told
clear_all
(cd $hl/schuco && MASTER_ITEM=item-a MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_TELL_EVERY=1 exec $hh sleep 60 > $hl/a.log 2>&1) & a=$!; hl_pids+=($a)
soon '[ -s $hs/mem-$a.json ]'
check "lend: the guard writes since when the job is idle, and heavy.sh whose job it is" 'grep -q "\"idle_since\": [0-9]" $hs/mem-$a.json && [ "$(cat $hs/slot-1/item)" = item-a ]'
hr schuco 1 "" true >/dev/null; rc=$?; check "lend: a job that has just begun is not idle" '[ $rc = 75 ]'
# its guard is stopped by its own pid, so that hand-written readings stay
kill $(ps -axo pid=,command= | awk -v f="$hs/mem-$a.json" '/mem-guard.py job/ && index($0, f) {print $1}') 2>/dev/null; sleep 1; readings $a 9; sleep 3
check "lend: nobody waits → the job's session is told nothing" '! grep -q "next to no CPU" $hl/a.log'
(cd $hl/schuco && MASTER_ITEM=item-b MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 exec $hh sleep 60 >/dev/null 2>&1) & b=$!; hl_pids+=($b)
soon 'grep -q "next to no CPU" $hl/a.log'
check "lend: the job's own session hears it: minutes, who has the slot, that it goes on, its pid" 'grep -q "used next to no CPU for 9 min and its slot is lent to item-b. It goes on.*by its own pid [0-9]" $hl/a.log'
sleep 3; check "lend: said once" '[ $(grep -c "next to no CPU" $hl/a.log) = 1 ]'
kill $a; wait $a 2>/dev/null
check "lend: the lender's end leaves the slot to the loan" '[ -d $hs/slot-1/lent ] && kill -0 $b'
kill $b; wait $b 2>/dev/null
# the teller must not hold the caller's pipe, nor change the exit code
clear_all; t1=$SECONDS; out=$(hr schuco 1 "" zsh -c 'sleep 1; exit 7'); rc=$?
check "lend: a short job ends as before (exit code, no wait, nothing said)" '[ $rc = 7 ] && [ -z "$out" ] && [ $((SECONDS-t1)) -lt 10 ]'

# killed with -9 it cannot stop its teller: that one ends by itself at once, so the caller's pipe closes with the job
clear_all; hl_t0=$SECONDS; (cd $hl/schuco && MASTER_ITEM=item-a MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 exec $hh sleep 4 2>&1) | cat > $hl/pipe.log & hl_c=$!
soon '[ -s $hs/slot-1/pgid ]'; kill -9 $(cat $hs/slot-1/pid); wait $hl_c
check "lend: heavy.sh killed with -9 → the caller's pipe closes with the job ($((SECONDS-hl_t0)) s)" '[ $((SECONDS-hl_t0)) -lt 12 ]'
# a setting that is no number of seconds must not make the teller spin
for hl_v in 0 abc; do
  clear_all; (cd $hl/schuco && MASTER_ITEM=item-a MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_TELL_EVERY=$hl_v exec $hh sleep 5 >/dev/null 2>&1) & a=$!; hl_pids+=($a)
  soon '[ -s $hs/slot-1/pgid ]'; sleep 3; hl_cpu=$(ps -axo ppid=,time=,command= | awk -v p=$a '$1 == p && /heavy.sh/ {split($2, t, ":"); s += t[1] * 60 + t[2]} END {printf "%d", s * 100}')
  check "lend: MASTER_HEAVY_TELL_EVERY=$hl_v does not spin ($hl_cpu hundredths of a CPU second in 3 s)" '[ $hl_cpu -lt 15 ]'; wait $a
done
# the take mutex is held by somebody else at the end of a job: the slot is left to be reaped, never removed under a loan that just began
clear_all; (cd $hl/schuco && MASTER_ITEM=item-a MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 exec $hh sleep 2 >/dev/null 2>&1) & a=$!; hl_pids+=($a)
soon '[ -s $hs/slot-1/pgid ]'; mkdir $hs/take-lock; wait $a
check "lend: a job that ends without the mutex leaves its slot to the next one's clean-up" '[ -d $hs/slot-1 ]'
rmdir $hs/take-lock; hr schuco 1 "" true > /dev/null; rc=$?; check "lend: … which takes it at once" '[ $rc = 0 ]'

# --- the watch
wt() { MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=2 $skill/watch.sh hl-watch --once; }
clear_all; hold 1 schuco 9; p1=$hp; hold 2 schuco 0; wt >/dev/null
out=$(wt); check "watch heavy idle: nobody waits → silent" '[[ $out != *HEAVY-IDLE* ]]'
(cd $hl/schuco && MASTER_ITEM=item-w MASTER_HEAVY_LEND_MIN=0 MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=2 exec $hh true waits >/dev/null 2>&1) & c=$!; hl_pids+=($c)
soon '[ -s $hs/wait-$c ]'; readings $p1 12
out=$(wt); check "watch heavy idle: one of two slots idle, one waits → slot, item, minutes, who waits" '[[ $out == "HEAVY-IDLE slot-1 item-1 \"node driver.mjs 1\" (pid $p1): next to no CPU for 12 min; not lent; waiting: item-w \"true waits\"" ]]'
out=$(wt); check "watch heavy idle: said once per job" '[[ $out != *HEAVY-IDLE* ]]'
kill $c; wait $c 2>/dev/null; rm -f $hl/state/watch-hl-watch/heavy-idle-*
(cd $hl/schuco && MASTER_ITEM=item-b MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=2 exec $hh sleep 60 >/dev/null 2>&1) & b=$!; hl_pids+=($b)
soon '[ -s $hs/slot-1/lent/item ]'; readings $p1 13
out=$(wt); check "watch heavy idle: a loan is said, though nobody waits any more" '[[ $out == *"HEAVY-IDLE slot-1 item-1 "*"for 13 min; lent to item-b \"sleep 60\"" ]]'
check "watch heavy idle: a rare event with its section in ref/watch.md" 'grep -q "^## §HEAVY-IDLE" $skill/ref/watch.md && grep -q "(HEAVY-IDLE|" $skill/watch.sh'
clear_all

# --- the measure itself, with a span of one second
out=$(/usr/bin/python3 - $skill/mem-guard.py <<'PY'
import importlib.util, subprocess, sys, time
s = importlib.util.spec_from_file_location('mg', sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
m.Idle.SPAN = 1


def moved(cmd, seconds=4):
    p = subprocess.Popen(cmd)
    idle = m.Idle(1000)
    end = time.time() + seconds
    while time.time() < end:
        since = idle.look({k: v for k, v in m.processes().items() if v.pid == p.pid})
        time.sleep(0.3)
    p.kill()
    p.wait()
    return since != 1000


a = moved(['sleep', '60'])
b = moved([sys.executable, '-c', 'while True: pass'])
c = moved(['/bin/sh', '-c', 'while :; do /usr/bin/python3 -c "sum(range(3000000))"; done'])     # the work is in children that have ended
i = m.Idle(1000)
i.at -= 500                                                                                     # nobody looked for 500 s
print(a, b, c, i.look({}))
PY
)
check "idle measure: a sleeper stays idle, a busy job and one with short-lived children do not, time nobody looked does not count ($out)" '[[ $out == "False True True 1"(499|500|501) ]]'
hl_t=$((100000 + $$ % 90000))      # a number only this run uses: another run on this Mac may do the same
(cd $hl/schuco && MASTER_ITEM=item-a MASTER_STATE_DIR=$hl/state MASTER_HEAVY_SLOTS=1 MASTER_HEAVY_TELL_EVERY=$hl_t $hh sleep 1 > /dev/null 2>&1)
out=$(ps -axo pid=,ppid=,command= | grep "[s]leep $hl_t")
check "a job that has ended leaves no waiting process behind ($out)" '[ -z "$out" ]'
for i in {1..50}; do hl_g=($hs/mem-*.json(N)); [ ${#hl_g} = 0 ] && break; sleep 0.2; done      # its guard still writes there
rm -rf "${hl:?}"

if [ -n "$hl_alone" ]; then [ $fail = 0 ] && { echo "ok $pass"; exit 0; }; echo "failed $fail of $((pass+fail))"; exit 1; fi
