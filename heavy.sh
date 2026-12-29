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
# While a job waits for a slot or the xcode lock it keeps wait-<pid> in the state folder (watch.sh reads it for HEAVY-STUCK).
# An xcodebuild test gives the xcode lock back while it has no slot: a slot holder may need it for a nested test, and the reserved
# project is not queued behind a waiter. One already RUNNING still holds the lock until it ends.
# A job runs under `timeout -k 30 $MASTER_HEAVY_MAX_RUN` (default 5400 s): longer → killed, exit 124, one line on stderr.
# The job runs in its own process group, whose id is kept in the slot dir (and the xcode lock): a slot / lock stays held while that
# group lives, even when heavy.sh itself was killed with -9, so a survivor never runs beside a new job. INT / TERM / HUP go to the group.
# A lock dir older than the last boot is stale (pids are reused after a reboot).
# Waits at most $MASTER_HEAVY_WAIT seconds (default 3600) for a slot, then exits 75 with "heavy: no slot after …" (never runs unlimited).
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
  busy=(); for s in $dir/slot-*(N); do p=$(<$s/pid 2>/dev/null); g=$(<$s/pgid 2>/dev/null); { kill -0 ${p:-0} 2>/dev/null || { [ -n "$g" ] && kill -0 -- -$g 2>/dev/null; }; } && busy+=("$p ${$(<$s/label 2>/dev/null):0:40}"); done
  kept=""; [ $keep -gt 0 ] && kept=" [kept $rproj:$keep]"
  echo "heavy ${#busy}/$slots${busy:+: ${(j:, :)busy}}$kept"; exit 0
fi
[ $# -eq 0 ] && { echo "usage: heavy.sh <command> [args…] | --status"; exit 2; }
mine=""
# A lock dir is stale when it is older than the last boot, or its owner AND its job's process group are gone, or its pid file never
# got written and the dir is older than a minute.
# A slot with a nested job still running in it (see take_nested) is not stale, though its own job has ended.
stale() { [ -d $1 ] || return 1; older_than_boot $1 && return 0
  [ -d $1/nested ] && ! stale $1/nested && return 1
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
others() { local s n=0; for s in $dir/slot-*(N); do stale $s && continue; [ "$(cat $s/project 2>/dev/null)" = "$rproj" ] || n=$((n+1)); done; echo $n; }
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
    if mkdir $s 2>/dev/null; then echo $proj > $s/project; echo $$ > $s/pid; echo "$*" > $s/label; mine=$s; unlock_take; return 0; fi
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
xlock=""; cpgid=""; child=""
# A slot whose nested job outlives this one stays: it is reaped (stale) once that job has ended too.
cleanup() {
  unlock_take; rm -f $dir/wait-$$
  [ -n "$mine" ] && { [ -d $mine/nested ] && ! stale $mine/nested || rm -rf $mine; }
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
    : > $dir/wait-$$
    sleep 5; waited=$((waited+5))
  done
  echo $$ > $l/pid; xlock=$l
}
proj=$(project_name)
while true; do
  [ $xcode = 1 ] && [ -z "$xlock" ] && get_xlock
  take "$@" && break
  take_nested && break
  # a job without a slot keeps no xcode lock: a slot holder may need it for a nested test (and the reserved project is not
  # queued behind another project's waiter)
  [ -n "$xlock" ] && { rm -rf $xlock; xlock=""; }
  : > $dir/wait-$$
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
load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{ print $2 }')
extra="project=${proj//[[:space:]]/_} item=$(perf_item) kind=$kind wait=${waited:-0} workers=$w load=${load:-0}"
t0=$(date +%s); perf_event heavy-start "$short" "waited ${waited}s $extra"
limit=${MASTER_HEAVY_MAX_RUN:-5400}
# the job is its own process group leader: GNU timeout makes itself one (`setopt monitor` would need a tty). stdin is kept as it is.
# BSD timeout puts itself in its own group: on a terminal it needs --foreground or its terminal reads stop it (SIGTTIN)
tcmd=$(command -v timeout || command -v gtimeout)
if [ -n "$tcmd" ]; then
  tmo=($tcmd -k 30); [ -t 0 ] && tmo+=(--foreground)
  $tmo $limit nice -n ${MASTER_HEAVY_NICE:-10} "$@" <&0 &
else
  echo "heavy: no timeout / gtimeout command: running without a run-time limit" >&2
  nice -n ${MASTER_HEAVY_NICE:-10} "$@" <&0 &
fi
child=$!
for i in {1..20}; do
  kill -0 $child 2>/dev/null || break
  cpgid=$(ps -o pgid= -p $child 2>/dev/null | tr -d ' ')
  [ -n "$cpgid" ] && [ "$cpgid" != "$(ps -o pgid= -p $$ | tr -d ' ')" ] && break
  cpgid=""; sleep 0.1
done
[ -n "$cpgid" ] && for d in $mine $xlock; do [ -n "$d" ] && echo $cpgid > $d/pgid; done
wait $child; rc=$?
{ [ $rc = 124 ] || { [ $rc = 137 ] && [ $(( $(date +%s) - t0 )) -ge $limit ]; }; } && echo "heavy: killed after the ${limit}s run limit: $lbl" >&2
perf_event heavy-end "$short" "$(( $(date +%s) - t0 ))s exit $rc $extra"
exit $rc
