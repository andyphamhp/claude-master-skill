#!/bin/zsh
# Created by Andy
# Sourced by on-compact.sh, watch.sh, heavy.sh, close-session.sh, open-session.sh:  source ${0:A:h}/lib.sh
# project_of <dir>            the main checkout <dir> belongs to (a git worktree → its main checkout), else <dir> itself
# project_name                this job's project: $MASTER_PROJECT, else the folder name of project_of $PWD; lower case
# boot_epoch                  seconds since 1970 at the last boot (MASTER_BOOT_EPOCH overrides it, tests)
# older_than_boot <path>      true when the path was last changed before the last boot (its pid / owner cannot be alive any more)
# profile_key <profile> <Key> one profile value (see below)
# profile_list <profile> <Key>  the comma separated values of such a line, one per line, without backticks
# state_lock / state_unlock   one small mkdir lock for the read-modify-write of windows.log and repos.log; a lock older than 60 s is
#                             taken over, and nobody waits more than 10 s (then it goes on without the lock, never forever)
project_of() { local c; c=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && { c=${c:A}; [[ ${c:t} = .git ]] && echo ${c:h} || echo $c; } || echo ${1:A}; }
project_name() { local p=$MASTER_PROJECT; [ -n "$p" ] || { p=$(project_of $PWD); p=${p:t}; }; print -r -- ${p:l}; }
boot_epoch() {
  [ -n "$MASTER_BOOT_EPOCH" ] && { echo $MASTER_BOOT_EPOCH; return; }
  sysctl -n kern.boottime 2>/dev/null | sed -n 's/^[^0-9]*\([0-9]*\).*/\1/p'   # { sec = 1798656661, usec = 778869 }: the first number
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

profile_list() {
  local l=$(grep -m1 -E "^[-*[:space:]]*(\*\*)?$2(\*\*)?:" $1 2>/dev/null)
  print -r -- "${l#*:}" | tr -d '`*' | tr ',' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep .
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

# The gate map, for gates.sh verify and board-commit.sh: which command reads a path.
# gate_map <map>            → gm_cmds, and per command (same index) gm_globs (one per line) and gm_deps: its third columns together,
#                             "" when one of its rows has none (the whole tree), "-" when one says never reuse
# gate_reads <index> <path> does that command read the path? As key_of in gates.sh sees it: a root file (not *.md) and a lockfile are read
#                             by every command with deps; else a dep that holds the path decides (its "!" exclusions count), and a
#                             path that no dep holds is read when a glob of the command names it ($gm_loose=1: a kept pass does
#                             not cover that path, its key is made of the deps).
gate_map() {
  local glob command deps i
  typeset -ga gm_cmds gm_globs gm_deps; gm_cmds=(); gm_globs=(); gm_deps=()
  while IFS=$'\t' read -r glob command deps || [[ -n $glob ]]; do
    [[ -z $glob || $glob == \#* || -z $command ]] && continue
    i=${gm_cmds[(Ie)$command]}
    if (( ! i )); then gm_cmds+=("$command"); gm_globs+=("$glob"); gm_deps+=("$deps"); continue; fi
    gm_globs[$i]+=$'\n'$glob
    if [[ $deps == - || ${gm_deps[$i]} == - ]]; then gm_deps[$i]=-
    elif [[ -z $deps || -z ${gm_deps[$i]} ]]; then gm_deps[$i]=""
    else gm_deps[$i]+=" $deps"; fi
  done < $1
}
gate_reads() {
  local f=$2 d=${gm_deps[$1]} g p x hit=0 held=0 out inc not; gm_loose=0
  for g in ${(f)gm_globs[$1]}; do
    [[ $g == '*' && -n $d && $d != - ]] && continue      # every change starts it; what it reads is in its deps
    g=${g//\*\*\//(*\/|)}; [[ $f == ${~g} ]] && { hit=1; break; }
  done
  [[ -z $d || $d == - ]] && return $(( ! hit ))
  [[ $f != */* && $f != *.md ]] && return 0
  [[ ${f:t} == (package-lock.json|npm-shrinkwrap.json|pnpm-lock.yaml|yarn.lock|bun.lock|bun.lockb|Podfile.lock|Package.resolved|Cargo.lock|Gemfile.lock|go.sum|poetry.lock|uv.lock|composer.lock|requirements*.txt) ]] && return 0
  inc=(); not=()
  for p in ${=d}; do if [[ $p == '!'* ]]; then p=${p#?}; not+=("${p%/}"); else inc+=("${p%/}"); fi; done
  for p in $inc; do
    [[ $p == *[\*\?\[]* ]] && return 0                  # not a plain path: gates.sh does not reuse either
    [[ $f == "$p" || $f == "$p"/* ]] || continue
    held=1; out=0
    for x in $not; do [[ $x == "$p"/* && ( $f == "$x" || $f == "$x"/* ) ]] && out=1; done
    (( out )) || return 0
  done
  (( ! held && hit )) && gm_loose=1
}
# paths a gate reads, of those given: one "<path><TAB><command>[ (+n more)]" line each. gate_map first.
gate_readers() {
  local f i by
  for f in "$@"; do
    by=(); for i in {1..$#gm_cmds}; do gate_reads $i "$f" && by+=("${gm_cmds[$i]}"); done
    (( $#by )) && print -r -- "$f"$'\t'"${by[1]}$( (( $#by > 1 )) && echo " (+$(( $#by - 1 )) more)")"
  done
  return 0
}
