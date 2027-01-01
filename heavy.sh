#!/bin/zsh
# Created by Andy
# Run a HEAVY command (full test suite, xcodebuild, simulator run, bundle build, headless-Chrome walk) through a machine-wide
# slot limit, at lower CPU priority. Why (Andy 04/12 15:03: "sau khi dùng hay có dấu hiệu quá tải máy, iterminal session hay bị đơ";
# 24/11: parallel suites from several sessions pushed the load to 200+ on this 10-core Mac): sessions of every project ran their
# suites at once. Now at most $MASTER_HEAVY_SLOTS (default 2) heavy jobs run on the whole machine; the rest wait their turn.
# Usage: heavy.sh <command> [args…]      → runs it, exit code = the command's exit code
#        heavy.sh --status                → one line: "heavy <busy>/<slots>: <pid label>, …" (+ " [kept <project>:<n>]")
# MASTER_HEAVY_RESERVE=<project>:<n> (23/12 Andy: "schuco luôn luôn được 1 slot việc nặng"): jobs of all other projects together
# hold at most slots − n slots, so n are always there for <project>, which takes the last (kept) slots first. n is lowered to
# slots − 1 (others never starve); unset or malformed → no reservation. A job's project = the folder name, lower case, of the main
# checkout of its working directory (a worktree counts as its main checkout); $MASTER_PROJECT wins (scratch folders without git;
# open-session.sh exports it). Waiters read the limits once, at start: a change of machine.env applies to jobs started after it.
# A heavy.sh nested in a job that holds a slot takes a free slot if it may, else runs under its parent's slot (one at a time): it
# never waits for its own parent (30/12: nothing ran for 79 min, the reserved project's nested jobs waited for their parents).
# Running it, not refusing: a suite that calls heavy.sh itself keeps working, and the machine limit holds, since the parent
# waits while its nested job runs. The same for the xcode lock an ancestor holds, at any depth ($MASTER_HEAVY_XHELD, xcode-lock/nested).
# The slot stays taken until that nested job has ended too, also when its parent ends first.
# While a job waits for a slot or the xcode lock it keeps wait-<pid> in the state folder (watch.sh reads it for HEAVY-STUCK): item, label.
# LENDING (31/12: a browser that only waited held a slot for 89 min, a job of the same session behind it): when the whole tree of a
# slot's job has used next to no CPU for $MASTER_HEAVY_LEND_MIN (5) minutes, the next waiting job runs in <slot dir>/lent beside it. The
# idle job is never stopped and keeps its slot; one loan per slot; the memory check counts both; the kept slot stays kept; a job with the
# xcode lock is never seen as idle. When the lender wakes, both run until the loan ends. The slot is free when both have ended.
# An xcodebuild test gives the xcode lock back while it has no slot: a slot holder may need it for a nested test, and the reserved
# project is not queued behind a waiter. One already RUNNING still holds the lock until it ends.
# A job runs under `timeout -k 30 $MASTER_HEAVY_MAX_RUN` (default 5400 s): longer → killed, exit 124, one line on stderr.
# The job runs in its own process group, whose id is kept in the slot dir (and the xcode lock): a slot / lock stays held while that
# group lives, even when heavy.sh itself was killed with -9, so a survivor never runs beside a new job. INT / TERM / HUP go to the group.
# A lock dir older than the last boot is stale (pids are reused after a reboot).
# Waits at most $MASTER_HEAVY_WAIT seconds (default 3600) for a slot, then exits 75 with "heavy: no slot after …" (never runs unlimited).
# MEMORY (kernel panic of 31/12 01:50, one walk took 55 GB; mem-guard.py has the measure and the limits, ref/sessions.md §heavy the
# numbers). Before the start: little free memory, much swap or little free disk → the job waits without a slot and says why, at most
# $MASTER_MEM_WAIT seconds (default 3600), then exits 77: nothing ran. While it runs a guard process sums the memory of its whole
# tree every second, detached children too: over the cap of its kind, or the Mac near its limit → that tree is stopped, exit 76, one
# line with the numbers, a mem-stop event. What a job leaves behind stays guarded until it is gone.
# A slot is a dir slot-<n> holding the owner pid; a slot whose pid is gone is free (crashed jobs never hold a slot).
# Per-machine limits (not in git): state/machine.env, e.g. MASTER_HEAVY_SLOTS=1 on a machine whose perf-report shows overload.
# An env var set by the caller still wins (the file only fills what is unset).
_me=${MASTER_STATE_DIR:-${0:A:h}/state}/machine.env
[ -f $_me ] && while IFS='=' read k v; do [[ $k =~ ^MASTER_[A-Z_]+$ ]] && [ -z "${(P)k}" ] && export $k=$v; done < $_me
dir=${MASTER_STATE_DIR:-${0:A:h}/state}/heavy; mkdir -p $dir
slots=${MASTER_HEAVY_SLOTS:-2}
source ${0:A:h}/lib.sh
source ${0:A:h}/perf-event.sh 2>/dev/null || { perf_event() { return 0; }; perf_describe() { return 0; }; perf_item() { echo -; }; }   # events.log for perf-report.sh; never affects output or exit code
rproj=""; keep=0
if [[ $MASTER_HEAVY_RESERVE =~ '^([A-Za-z0-9._-]+):([0-9]{1,3})$' ]]; then
  rproj=${match[1]:l}; keep=$match[2]; [ $keep -gt $(( slots - 1 )) ] && keep=$(( slots - 1 )); [ $keep -lt 0 ] && keep=0
fi
if [ "$1" = --status ]; then
  alive() { p=$(cat $1/pid 2>/dev/null); g=$(cat $1/pgid 2>/dev/null); { [ -n "$p" ] && kill -0 $p 2>/dev/null; } || { [ -n "$g" ] && kill -0 -- -$g 2>/dev/null; }; }
  busy=(); lent=()
  for s in $dir/slot-*(N); do
    on=0; alive $s && { busy+=("$p ${$(cat $s/label 2>/dev/null):0:40}"); on=1; }
    [ -d $s/lent ] && alive $s/lent && { lent+=("${s:t} $p ${$(cat $s/lent/label 2>/dev/null):0:40}"); [ $on = 1 ] || busy+=("$p ${$(cat $s/lent/label 2>/dev/null):0:40}"); }
  done
  kept=""; [ $keep -gt 0 ] && kept=" [kept $rproj:$keep]"
  echo "heavy ${#busy}/$slots${busy:+: ${(j:, :)busy}}$kept${lent:+ [lent ${(j:, :)lent}]}"; exit 0
fi
[ $# -eq 0 ] && { echo "usage: heavy.sh <command> [args…] | --status"; exit 2; }
mine=""
# A lock dir is stale when it is older than the last boot, or its owner AND its job's process group are gone, or its pid file never
# got written and the dir is older than a minute.
# A slot with a nested job still running in it (see take_nested) is not stale, though its own job has ended.
stale() { [ -d $1 ] || return 1; older_than_boot $1 && return 0
  [ -d $1/nested ] && ! stale $1/nested && return 1
  [ -d $1/lent ] && ! stale $1/lent && return 1
  local p="" g=""
  # older than the longest run allowed (+90 s): its owner is gone whatever a reused pid / pgid says
  [ -n "$(find $1 -maxdepth 0 -mmin +$(( (${MASTER_HEAVY_MAX_RUN:-5400} + 90) / 60 + 1 )) 2>/dev/null)" ] && return 0
  [ -f $1/pid ] && p=$(<$1/pid); [ -f $1/pgid ] && g=$(<$1/pgid)
  [ -n "$g" ] && kill -0 -- -$g 2>/dev/null && return 1
  { [ -n "$p" ] && ! kill -0 $p 2>/dev/null; } || { [ -z "$p" ] && [ -n "$(find $1 -maxdepth 0 -mmin +1 2>/dev/null)" ]; }; }
# Remove a stale lock dir under one machine-wide cleanup mutex, re-checking inside it: two waiters that both saw the same dead
# owner must not both remove it (the second would delete the slot the first had just taken).
reap() {
  local g=$dir/reap-lock
  mkdir $g 2>/dev/null || { [ -n "$(find $g -maxdepth 0 -mmin +1 2>/dev/null)" ] && rm -rf $g; return 1; }
  stale $1 && rm -rf $1
  rm -rf $g
}
# The count of other projects' slots and the take are one step, under a mutex: two of them must not both see room.
tlock=""
lock_take() {
  local t g=$dir/take-lock
  for t in {1..30}; do
    mkdir $g 2>/dev/null && { tlock=$g; return 0; }
    stale $g && reap $g
    sleep 0.1
  done
  return 1
}
unlock_take() { [ -n "$tlock" ] && rmdir $tlock 2>/dev/null; tlock=""; }
# slots in which another project's job is, as holder or on loan
others() {
  local s n=0
  for s in $dir/slot-*(N); do
    stale $s && continue
    if [ "$(cat $s/project 2>/dev/null)" != "$rproj" ]; then n=$((n+1))
    elif [ -d $s/lent ] && ! stale $s/lent && [ "$(cat $s/lent/project 2>/dev/null)" != "$rproj" ]; then n=$((n+1)); fi
  done
  echo $n
}
take() {
  local i s order
  order=({1..$slots})
  if [ $keep -gt 0 ]; then
    if [ "$proj" = "$rproj" ]; then order=(${(Oa)order})
    else
      lock_take || return 1
      [ $(others) -lt $(( slots - keep )) ] || { unlock_take; return 1; }
    fi
  fi
  for i in $order; do
    s=$dir/slot-$i
    stale $s && reap $s
    if mkdir $s 2>/dev/null; then echo $proj > $s/project; echo $$ > $s/pid; echo "$*" > $s/label; perf_item > $s/item; mine=$s; unlock_take; return 0; fi
  done
  unlock_take; return 1
}
# Inside a job that still holds a slot ($MASTER_HEAVY_HELD = "<owner pid> <slot dir>"): run under it, one such job at a time
# (<slot dir>/nested is a slot of its own, so a job nested deeper takes <slot dir>/nested/nested).
take_nested() {
  local p=${MASTER_HEAVY_HELD%% *} s=${MASTER_HEAVY_HELD#* }
  [ -n "$p" ] && [[ $s == $dir/slot-* ]] && [ "$(cat $s/pid 2>/dev/null)" = "$p" ] || return 1
  s=$s/nested; stale $s && reap $s
  mkdir $s 2>/dev/null || return 1
  echo $$ > $s/pid; mine=$s
}
# Run beside a job that only waits, in its slot (LENDING above). Under the take mutex: the lender's own cleanup takes it too, so a
# loan never begins in a slot that is just being given back.
take_lent() {
  local s lim
  lend_min || return 1; lim=$REPLY
  lock_take || return 1
  for s in $dir/slot-*(N/); do
    stale $s && continue
    idle_min $s && [ $REPLY -ge $lim ] || continue
    # the kept slot: another project's job may take the place of its like, or use the room its own limit leaves
    if [ $keep -gt 0 ] && [ "$proj" != "$rproj" ] && [ "$(cat $s/project 2>/dev/null)" = "$rproj" ]; then
      [ $(others) -lt $(( slots - keep )) ] || continue
    fi
    [ -d $s/lent ] && { stale $s/lent && reap $s/lent || continue; }
    mkdir $s/lent 2>/dev/null || continue
    echo $proj > $s/lent/project; echo $$ > $s/lent/pid; echo "$*" > $s/lent/label; perf_item > $s/lent/item; mine=$s/lent
    unlock_take
    echo "heavy: runs in ${s:t}, lent by $(cat $s/item 2>/dev/null): its job has used next to no CPU for $REPLY min" >&2
    return 0
  done
  unlock_take; return 1
}
# what watch.sh reads: who waits, for what
mark_wait() { print -r -- "$(perf_item)"$'\t'"${${(j: :)@}:0:60}" > $dir/wait-$$; }
xlock=""; cpgid=""; child=""; teller=""
# A slot whose nested job (or the job it was lent to) outlives this one stays: it is reaped (stale) once that job has ended too.
cleanup() {
  unlock_take; rm -f $dir/wait-$$; [ -n "$teller" ] && kill $teller 2>/dev/null
  # without the mutex a loan may be starting in this slot right now: leave it, the next taker finds it stale and removes it
  [[ $mine == $dir/slot-<-> ]] && { lock_take || mine=""; }
  [ -n "$mine" ] && { { [ -d $mine/nested ] && ! stale $mine/nested; } || { [ -d $mine/lent ] && ! stale $mine/lent; } || rm -rf $mine; }
  unlock_take
  [ -n "$xlock" ] && { [ -d $xlock/nested ] && ! stale $xlock/nested || rm -rf $xlock; }; mine=""; xlock=""
}
# INT / TERM / HUP: pass it on to the job's group, give it 30 s, then KILL; free the slot and exit like a signalled shell
on_signal() {
  local sig=$1 num=$2 i
  [ -n "$child" ] && kill -$sig $child 2>/dev/null
  [ -n "$cpgid" ] && kill -$sig -- -$cpgid 2>/dev/null
  if [ -n "$child" ]; then
    { sleep 30; [ -n "$cpgid" ] && kill -KILL -- -$cpgid 2>/dev/null; kill -KILL $child 2>/dev/null; } &
    local dog=$!
    wait $child 2>/dev/null
    kill $dog 2>/dev/null
  fi
  [ -n "$cpgid" ] && kill -KILL -- -$cpgid 2>/dev/null
  cleanup; exit $(( 128 + num ))
}
trap cleanup EXIT
trap 'on_signal INT 2' INT
trap 'on_signal TERM 15' TERM
trap 'on_signal HUP 1' HUP
waited=0; max=${MASTER_HEAVY_WAIT:-3600}; said=0
# One xcodebuild test / archive at a time on the machine (04/12 21:26 lead Mac: two `xcodebuild test` in the 2 slots at once,
# each with its simulator clones → load 440). The lock is taken BEFORE a slot: a waiter holds no slot, so it cannot block other jobs.
# Found anywhere in the command line (`xcrun xcodebuild test`, `zsh -c "xcodebuild … test"`), not only as the command itself.
xcode=0; [[ " $* " =~ 'xcodebuild[[:space:]].*(test|test-without-building|archive)[[:space:]]' ]] && xcode=1
get_xlock() {
  # MASTER_HEAVY_XHELD="<pid> <lock dir>": the lock of a job we run inside, at any depth. While that job still owns it, we take
  # the lock nested in it, or we wait for our own parent. Looked at on every pass: the owner may die and the lock be taken anew.
  local l p=${MASTER_HEAVY_XHELD%% *} up=${MASTER_HEAVY_XHELD#* }
  while true; do
    l=$dir/xcode-lock
    [[ $up == $l* ]] && [ "$(cat $up/pid 2>/dev/null)" = "$p" ] && l=$up/nested
    mkdir $l 2>/dev/null && break
    stale $l && reap $l && continue
    [ $waited -ge $max ] && { echo "heavy: no xcode lock after ${max}s" >&2; exit 75; }
    mark_wait $cmdline
    sleep 5; waited=$((waited+5))
  done
  echo $$ > $l/pid; xlock=$l
}
proj=$(project_name); cmdline="$*"
guard=${0:A:h}/mem-guard.py; mwaited=0; msaid=0; mmax=${MASTER_MEM_WAIT:-3600}; mstep=${MASTER_MEM_STEP:-10}
[[ $mmax == <-> ]] || mmax=3600; [[ $mstep == <1-> ]] || mstep=10
# Is there room for one more job? Not asked for a job nested in one that holds a slot: its parent would wait for it with the memory
# it waits for. A guard that does not run (exit code above 1) never stops a job.
mem_ready() {
  local why p=${MASTER_HEAVY_HELD%% *} s=${MASTER_HEAVY_HELD#* }
  [ -n "$p" ] && [ "$(cat $s/pid 2>/dev/null)" = "$p" ] && return 0
  why=$(/usr/bin/python3 $guard ready 2>/dev/null); [ $? = 1 ] && [ -n "$why" ] || return 0
  [ -n "$xlock" ] && { rm -rf $xlock; xlock=""; }
  rm -f $dir/wait-$$        # not a wait for a slot: HEAVY-STUCK must not count it
  [ $msaid = 0 ] && { echo "heavy: waiting for memory: $why" >&2; msaid=1; }
  [ $mwaited -ge $mmax ] && { echo "heavy: no room in memory after ${mmax}s, nothing ran: $why; see ~/.claude/skills/master/ref/sessions.md §heavy" >&2; perf_event mem-refused "$(perf_item)" "${why}"; printf '%s\ta job of %s did not run, no room in memory after %ss: %s\n' "$(date +%FT%T)" "$(perf_item)" $mmax "$why" >> $dir/mem-alerts; exit 77; }
  sleep $mstep; mwaited=$((mwaited + mstep)); return 1
}
while true; do
  mem_ready || continue
  [ $xcode = 1 ] && [ -z "$xlock" ] && { get_xlock; mem_ready || continue; }   # the wait for the lock can take an hour: ask again
  take "$@" && break
  take_nested && break
  take_lent "$@" && break
  # a job without a slot keeps no xcode lock: a slot holder may need it for a nested test (and the reserved project is not
  # queued behind another project's waiter)
  [ -n "$xlock" ] && { rm -rf $xlock; xlock=""; }
  mark_wait $cmdline
  [ $said = 0 ] && { echo "heavy: waiting for a slot ($($0 --status))" >&2; said=1; }
  [ $waited -ge $max ] && { echo "heavy: no slot after ${max}s ($($0 --status)); see ~/.claude/skills/master/ref/sessions.md §heavy" >&2; exit 75; }
  sleep 5; waited=$((waited+5))
done
rm -f $dir/wait-$$
[ -n "$mine" ] && export MASTER_HEAVY_HELD="$$ $mine"
[ -n "$xlock" ] && export MASTER_HEAVY_XHELD="$$ $xlock"
# nice 10: the job yields CPU to the UI (WindowServer, iTerm, Claude TUIs) and to interactive work; it is not throttled when the Mac is idle.
# Cap each job's worker fan-out (04/12 perf-log: with slots respected, Mac 2 still hit load 270 and a 166 s stall: every vitest run
# starts one worker per core, so 2 slots = 2× the cores). Default per job = cores / slots − 1 (min 2); MASTER_HEAVY_WORKERS overrides.
# Vitest 2 and 5 read VITEST_MAX_WORKERS / _THREADS / _FORKS; numeric Python libs read the *_NUM_THREADS ones.
# The default is also capped at half the cores (10/12 20:16: with MASTER_HEAVY_SLOTS=1 the old formula gave 9 workers on a
# 10-core Mac; one suite run took the load to ~254 and froze the Mac 194 s). A caller's own count may go lower, never higher:
# a value above the cap is lowered to it (it used to win). MASTER_HEAVY_WORKERS (the machine's own setting) is taken as is.
ncpu=$(sysctl -n hw.ncpu 2>/dev/null || echo 4)
w=$(( ncpu / slots - 1 )); [ $w -gt $(( ncpu / 2 )) ] && w=$(( ncpu / 2 ))
w=${MASTER_HEAVY_WORKERS:-$w}; [ $w -lt 2 ] && w=2
for v in VITEST_MAX_WORKERS VITEST_MAX_THREADS VITEST_MAX_FORKS OMP_NUM_THREADS OPENBLAS_NUM_THREADS MKL_NUM_THREADS VECLIB_MAXIMUM_THREADS NUMEXPR_MAX_THREADS; do
  if [[ ${(P)v} == <-> ]] && [ ${(P)v} -le $w ]; then continue; fi   # a lower count the caller chose stays
  export $v=$w
done
# vitest 2 refuses a max below its default min ("minThreads and maxThreads must not conflict", Mac 2 04/12): set the mins to 1.
for v in VITEST_MIN_THREADS VITEST_MIN_FORKS; do [ -z "${(P)v}" ] && export $v=1; done
# xcodebuild ignores the vitest/thread vars: `test` clones simulators in parallel and `build` runs one compile job per core
# (Mac 2 04/12: xcodebuild test was the top heavy job at load 460). Add the limits unless the command already sets them.
if [[ ${1:t} == xcodebuild ]] || { [[ ${1:t} == xcrun ]] && [[ ${2:t} == xcodebuild ]]; }; then
  args=("$@")
  (( ${args[(I)-jobs]} )) || args+=(-jobs $w)
  if (( ${args[(I)test]} || ${args[(I)test-without-building]} )); then
    (( ${args[(I)-parallel-testing-enabled]} || ${args[(I)-parallel-testing-worker-count]} )) || args+=(-parallel-testing-worker-count ${MASTER_HEAVY_SIMS:-2})
  fi
  set -- "${args[@]}"
fi
# the event carries a short label and the kind, never the command's arguments; lbl stays for the messages on the terminal
lbl=${${(j: :)@}:0:60}; desc=$(perf_describe "${(j: :)@}")
kind=${desc%%$'\t'*}; short=${desc#*$'\t'}; [ -n "$desc" ] || { kind=other; short=job; }
# which command it was, without saying it: the same mark guard_watch.py mark() makes of a command of the gate map
[[ ${1:t} == (zsh|bash|sh) && $2 == -c ]] && mark=$3 || mark="$*"
mark=$(printf %s "$mark" | /usr/bin/shasum 2>/dev/null | cut -c1-8)
load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{ print $2 }')
extra="project=${proj//[[:space:]]/_} item=$(perf_item) kind=$kind wait=$(( waited + mwaited )) workers=$w load=${load:-0} cmd=$mark"
t0=$(date +%s); perf_event heavy-start "$short" "waited $(( waited + mwaited ))s $extra"
limit=${MASTER_HEAVY_MAX_RUN:-5400}
# every process of the job carries this token, so one that lost its parent before the guard saw it is still known as the job's
mfile=$dir/mem-$$.json; rm -f $mfile; mtoken=$$-$t0; mup=$MASTER_MEM_TOKENS; export MASTER_MEM_TOKENS=${mup:+$mup,}$mtoken
# the guard says through a pipe that it stops the job, and when all of it is gone: a file would need room on the disk
mpipe=$dir/mem-$$.pipe; rm -f $mpipe; mkfifo $mpipe 2>/dev/null || mpipe=/dev/null
exec {mfd}<>$mpipe; [ $mpipe = /dev/null ] || rm -f $mpipe
# the job is its own process group leader: GNU timeout makes itself one (`setopt monitor` would need a tty). stdin is kept as it is.
# BSD timeout puts itself in its own group: on a terminal it needs --foreground or its terminal reads stop it (SIGTTIN)
tcmd=$(command -v timeout || command -v gtimeout)
# the job begins when its guard is watching ($mfile is there): what starts, forks and ends before that would never be seen. Without a
# guard it begins after 2 seconds.
gate=(/bin/sh -c 'i=0; while [ ! -e "$0" ] && [ $i -lt 40 ]; do sleep 0.05; i=$((i+1)); done; exec "$@"' $mfile)
if [ -n "$tcmd" ]; then
  tmo=($tcmd -k 30); [ -t 0 ] && tmo+=(--foreground)
  $tmo $limit nice -n ${MASTER_HEAVY_NICE:-10} $gate "$@" <&0 {mfd}>&- &
else
  echo "heavy: no timeout / gtimeout command: running without a run-time limit" >&2
  nice -n ${MASTER_HEAVY_NICE:-10} $gate "$@" <&0 {mfd}>&- &
fi
child=$!
for i in {1..20}; do
  kill -0 $child 2>/dev/null || break
  cpgid=$(ps -o pgid= -p $child 2>/dev/null | tr -d ' ')
  [ -n "$cpgid" ] && [ "$cpgid" != "$(ps -o pgid= -p $$ | tr -d ' ')" ] && break
  cpgid=""; sleep 0.1
done
[ -n "$cpgid" ] && for d in $mine $xlock; do [ -n "$d" ] && echo $cpgid > $d/pgid; done
# its output goes to a file, never to ours: a caller reading our output to its end must not wait for the guard
MASTER_MEM_TOKENS=$mup MASTER_MEM_TOKEN=$mtoken MASTER_MEM_SINCE=$t0 MASTER_MEM_TELL=3 /usr/bin/python3 $guard job $child ${cpgid:--} "$kind" "$short" $mfile </dev/null >/dev/null 2>>$dir/mem-guard.err 3>&$mfd &!
# the session that runs this job hears it too when the job only waits and somebody needs the place: once, on stderr
if [[ $mine == $dir/slot-<-> ]] && lend_min; then
  lim=$REPLY; every=${MASTER_HEAVY_TELL_EVERY:-30}; [[ $every == <1-> ]] || every=30
  # one second at a time: killed with -9 we cannot stop it, and our caller's pipe stays open as long as it lives
  # waits in the shell, not in a sleep: that would outlive the kill below, and as a member of an outer job keep its guard alive
  { zmodload zsh/zselect; n=0; while zselect -t 100; [ $? = 1 ]; do
      kill -0 $$ 2>/dev/null || break
      (( ++n % every )) && continue
      idle_min $mine && [ $REPLY -ge $lim ] || continue
      if [ -d $mine/lent ]; then who="its slot is lent to $(cat $mine/lent/item 2>/dev/null)"
      else w=($dir/wait-*(N[1])); [ ${#w} -gt 0 ] || continue; who="$(cut -f1 $w[1] 2>/dev/null) waits for a slot"; fi
      echo "heavy: this job has used next to no CPU for $REPLY min and $who. It goes on. If it only waits (an upload, a deploy, a page), run that part without heavy.sh next time; if it hangs, stop it by its own pid $child" >&2
      break
    done } </dev/null >/dev/null &
  teller=$!
fi
wait $child; rc=$?
seen=$(cat $mfile 2>/dev/null); peak=""; [[ $seen =~ '"peak": ([0-9]+)' ]] && peak=" mem_peak=$match[1]"
why=""; IFS= read -r -t 0 -u $mfd why
if [ -n "$why" ]; then
  while [[ $why != 'done '* ]]; do IFS= read -r -t 15 -u $mfd why2 || break; why=$why2; done      # until the whole tree is gone
  echo "heavy: ${why#done }" >&2
  perf_event mem-stop "$short" "exit 76$peak $extra"; rc=76
elif [[ $seen == *'"stopped": '* ]]; then      # the agent did it: the guard was gone
  for i in {1..60}; do [[ $seen == *'"done": '* ]] && break; sleep 0.2; seen=$(cat $mfile 2>/dev/null); done   # until the whole tree is gone
  echo "heavy: $(/usr/bin/python3 $guard verdict $mfile)" >&2
  perf_event mem-stop "$short" "exit 76$peak $extra"; rc=76
fi
# what is left of the job is still watched, with these readings: then the guard removes them
[[ $(cat $mfile 2>/dev/null) == *'"done": '* ]] && rm -f $mfile
{ [ $rc = 124 ] || { [ $rc = 137 ] && [ $(( $(date +%s) - t0 )) -ge $limit ]; }; } && echo "heavy: killed after the ${limit}s run limit: $lbl" >&2
perf_event heavy-end "$short" "$(( $(date +%s) - t0 ))s exit $rc $extra$peak"
exit $rc
