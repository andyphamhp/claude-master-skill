#!/bin/zsh
# Created by Andy
# Run a HEAVY command (full test suite, xcodebuild, simulator run, bundle build, headless-Chrome walk) through a machine-wide
# slot limit, at lower CPU priority. Why (Andy 04/12 15:03: "sau khi dùng hay có dấu hiệu quá tải máy, iterminal session hay bị đơ";
# 24/11: parallel suites from several sessions pushed the load to 200+ on this 10-core Mac): sessions of every project ran their
# suites at once. Now at most $MASTER_HEAVY_SLOTS (default 2) heavy jobs run on the whole machine; the rest wait their turn.
# Usage: heavy.sh <command> [args…]      → runs it, exit code = the command's exit code
#        heavy.sh --status                → one line: "heavy <busy>/<slots>: <pid label>, …"
# Waits at most $MASTER_HEAVY_WAIT seconds (default 3600) for a slot, then exits 75 with "heavy: no slot after …" (never runs unlimited).
# A slot is a dir slot-<n> holding the owner pid; a slot whose pid is gone is free (crashed jobs never hold a slot).
# Per-machine limits (not in git): state/machine.env, e.g. MASTER_HEAVY_SLOTS=1 on a machine whose perf-report shows overload.
# An env var set by the caller still wins (the file only fills what is unset).
_me=${MASTER_STATE_DIR:-${0:A:h}/state}/machine.env
[ -f $_me ] && while IFS='=' read k v; do [[ $k =~ ^MASTER_[A-Z_]+$ ]] && [ -z "${(P)k}" ] && export $k=$v; done < $_me
dir=${MASTER_STATE_DIR:-${0:A:h}/state}/heavy; mkdir -p $dir
slots=${MASTER_HEAVY_SLOTS:-2}
source ${0:A:h}/perf-event.sh 2>/dev/null || perf_event() { return 0; }   # events.log for perf-report.sh; never affects output or exit code
if [ "$1" = --status ]; then
  busy=(); for s in $dir/slot-*(N); do p=$(<$s/pid 2>/dev/null); kill -0 ${p:-0} 2>/dev/null && busy+=("$p ${$(<$s/label 2>/dev/null):0:40}"); done
  echo "heavy ${#busy}/$slots${busy:+: ${(j:, :)busy}}"; exit 0
fi
[ $# -eq 0 ] && { echo "usage: heavy.sh <command> [args…] | --status"; exit 2; }
mine=""
# A lock dir is stale when its owner is gone, or its pid file never got written and the dir is older than a minute.
stale() { local p=""; [ -d $1 ] || return 1; [ -f $1/pid ] && p=$(<$1/pid)
  { [ -n "$p" ] && ! kill -0 $p 2>/dev/null; } || { [ -z "$p" ] && [ -n "$(find $1 -maxdepth 0 -mmin +1 2>/dev/null)" ]; }; }
# Remove a stale lock dir under one machine-wide cleanup mutex, re-checking inside it: two waiters that both saw the same dead
# owner must not both remove it (the second would delete the slot the first had just taken).
reap() {
  local g=$dir/reap-lock
  mkdir $g 2>/dev/null || { [ -n "$(find $g -maxdepth 0 -mmin +1 2>/dev/null)" ] && rm -rf $g; return 1; }
  stale $1 && rm -rf $1
  rm -rf $g
}
take() {
  local i s
  for i in {1..$slots}; do
    s=$dir/slot-$i
    stale $s && reap $s
    if mkdir $s 2>/dev/null; then echo $$ > $s/pid; echo "$*" > $s/label; mine=$s; return 0; fi
  done
  return 1
}
trap '[ -n "$mine" ] && rm -rf $mine' EXIT INT TERM HUP
waited=0; max=${MASTER_HEAVY_WAIT:-3600}; said=0
until take "$@"; do
  [ $said = 0 ] && { echo "heavy: waiting for a slot ($($0 --status))" >&2; said=1; }
  [ $waited -ge $max ] && { echo "heavy: no slot after ${max}s ($($0 --status))" >&2; exit 75; }
  sleep 5; waited=$((waited+5))
done
# nice 10: the job yields CPU to the UI (WindowServer, iTerm, Claude TUIs) and to interactive work; it is not throttled when the Mac is idle.
# Cap each job's worker fan-out (04/12 perf-log: with slots respected, Mac 2 still hit load 270 and a 166 s stall: every vitest run
# starts one worker per core, so 2 slots = 2× the cores). Default per job = cores / slots − 1 (min 2); MASTER_HEAVY_WORKERS overrides.
# Vitest 2 and 5 read VITEST_MAX_WORKERS / _THREADS / _FORKS; numeric Python libs read the *_NUM_THREADS ones. A value the caller set wins.
w=${MASTER_HEAVY_WORKERS:-$(( $(sysctl -n hw.ncpu 2>/dev/null || echo 4) / slots - 1 ))}; [ $w -lt 2 ] && w=2
for v in VITEST_MAX_WORKERS VITEST_MAX_THREADS VITEST_MAX_FORKS OMP_NUM_THREADS OPENBLAS_NUM_THREADS MKL_NUM_THREADS VECLIB_MAXIMUM_THREADS NUMEXPR_MAX_THREADS; do
  [ -z "${(P)v}" ] && export $v=$w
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
# One xcodebuild test / archive at a time on the machine (04/12 21:26 lead Mac: two `xcodebuild test` in the 2 slots at once,
# each with its simulator clones → load 440). A second one waits here for the xcode lock (same 1 h limit), holding its slot.
xlock=""
# Found anywhere in the command line (`xcrun xcodebuild test`, `zsh -c "xcodebuild … test"`), not only as the command itself.
if [[ " $* " =~ 'xcodebuild[[:space:]].*(test|test-without-building|archive)[[:space:]]' ]]; then
  xw=0
  until mkdir $dir/xcode-lock 2>/dev/null; do
    stale $dir/xcode-lock && reap $dir/xcode-lock && continue
    [ $xw -ge $max ] && { echo "heavy: no xcode lock after ${max}s" >&2; exit 75; }
    sleep 5; xw=$((xw+5))
  done
  echo $$ > $dir/xcode-lock/pid; xlock=$dir/xcode-lock; waited=$((waited+xw))
fi
trap '[ -n "$mine" ] && rm -rf $mine; [ -n "$xlock" ] && rm -rf $xlock' EXIT INT TERM HUP
lbl=${${(j: :)@}:0:60}; t0=$(date +%s); perf_event heavy-start "$lbl" "waited ${waited}s"
nice -n ${MASTER_HEAVY_NICE:-10} "$@"; rc=$?
perf_event heavy-end "$lbl" "$(( $(date +%s) - t0 ))s exit $rc"
exit $rc
