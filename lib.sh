#!/bin/zsh
# Created by Andy
# Sourced by on-compact.sh, watch.sh, heavy.sh, close-session.sh, open-session.sh:  source ${0:A:h}/lib.sh
# project_of <dir>            the main checkout <dir> belongs to (a git worktree → its main checkout), else <dir> itself
# project_name                this job's project: $MASTER_PROJECT, else the folder name of project_of $PWD; lower case
# boot_epoch                  seconds since 1970 at the last boot (MASTER_BOOT_EPOCH overrides it, tests)
# older_than_boot <path>      true when the path was last changed before the last boot (its pid / owner cannot be alive any more)
# profile_key <profile> <Key> one profile value (see below)
# state_lock / state_unlock   one small mkdir lock for the read-modify-write of windows.log and repos.log; a lock older than 60 s is
#                             taken over, and nobody waits more than 10 s (then it goes on without the lock, never forever)
project_of() { local c; c=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && { c=${c:A}; [[ ${c:t} = .git ]] && echo ${c:h} || echo $c; } || echo ${1:A}; }
project_name() { local p=$MASTER_PROJECT; [ -n "$p" ] || { p=$(project_of $PWD); p=${p:t}; }; print -r -- ${p:l}; }
boot_epoch() {
  [ -n "$MASTER_BOOT_EPOCH" ] && { echo $MASTER_BOOT_EPOCH; return; }
  sysctl -n kern.boottime 2>/dev/null | sed -n 's/.*sec = \([0-9]*\).*/\1/p'
}
older_than_boot() {
  local b=$(boot_epoch) m
  [[ $b == <-> ]] || return 1
  m=$(stat -f %m $1 2>/dev/null); [[ $m == <-> ]] || return 1
  [ $m -lt $b ]
}
_state_lock_held=""
state_lock() {
  local d=${MASTER_STATE_DIR:-${${(%):-%x}:A:h}/state} t0=$SECONDS
  mkdir -p $d; _state_lock_dir=$d/state.lock
  while [ $(( SECONDS - t0 )) -lt ${MASTER_LOCK_WAIT:-10} ]; do
    if mkdir $_state_lock_dir 2>/dev/null; then _state_lock_held=1; return 0; fi
    [ -n "$(find $_state_lock_dir -maxdepth 0 -mmin +1 2>/dev/null)" ] && rm -rf $_state_lock_dir
    sleep 0.1
  done
  _state_lock_held=""; return 1
}
state_unlock() { [ -n "$_state_lock_held" ] && rm -rf $_state_lock_dir; _state_lock_held=""; return 0; }
# profile_key <profile> <Key>  the value of a "- Key: value" / "- **Key:** value" line of the profile (first match): the first
#                              `backticked` part when there is one (exactly, spaces kept), else the rest of the line, trimmed. Empty when missing.
profile_key() {
  local l=$(grep -m1 -E "^[-*[:space:]]*(\*\*)?$2(\*\*)?:" $1 2>/dev/null)
  [ -n "$l" ] || return 1
  l=${l#*$2}; l=${l#\*\*}; l=${l#:}; l=${l#\*\*}
  if [[ $l == *'`'*'`'* ]]; then l=${l#*\`}; print -r -- "${l%%\`*}"; return; fi
  l="${l#"${l%%[![:space:]]*}"}"; l="${l%"${l##*[![:space:]]}"}"; print -r -- "$l"
}

# Minutes for which the job in a heavy slot has used next to no CPU, in REPLY; fails when that is not known (its guard, mem-guard.py,
# writes it every second: a reading older than a minute says nothing), or when the job holds the xcode lock (simulator apps and test
# runners are children of launchd_sim, so their work is not seen in the job's tree).   idle_min <slot dir>
idle_min() {
  local h=${1:h} p f x s
  p=$(cat $1/pid 2>/dev/null); [ -n "$p" ] && kill -0 $p 2>/dev/null || return 1
  for x in $h/xcode-lock/**/pid(N) $h/xcode-lock/pid(N); do
    for f in $1/pid $1/nested/**/pid(N) $1/nested/pid(N); do [ "$(cat $x 2>/dev/null)" = "$(cat $f 2>/dev/null)" ] && return 1; done
  done
  f=$h/mem-$p.json; [ -n "$(find $f -maxdepth 0 -mtime -60s 2>/dev/null)" ] || return 1
  s=$(cat $f 2>/dev/null); [[ $s =~ '"idle_since": ([0-9]+)' ]] || return 1
  REPLY=$(( ($(date +%s) - match[1]) / 60 ))
}
# How long until an idle job's slot is lent (heavy.sh) and master hears of it (watch.sh HEAVY-IDLE), minutes; 0 = never
lend_min() { REPLY=${MASTER_HEAVY_LEND_MIN:-5}; [[ $REPLY == <-> ]] || REPLY=5; [ $REPLY -gt 0 ]; }
