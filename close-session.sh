#!/bin/zsh
# Created by Andy
# Close a finished implementer session: /exit its Claude (only from a plain input line, never into a prompt), then end its screen (default) or close its iTerm window.
# Usage: close-session.sh <session-name>   (the -n name master launched it with)
name=$1; [ -z "$name" ] && { echo "usage: close-session.sh <name> | --sweep [--master <master>]"; exit 2; }
# --sweep --master M: touch only the sessions master M opened (state/session-masters.log) or that have no master record (older
# than 09/12: cleanup for anyone); another master's dead shells are left for that master's own sweep. Without --master: all.
# --sweep: quit every screen / close every window open-session.sh registered whose tty no longer runs claude (an empty shell left behind).
# Only registered windows are touched, never Andy's own terminals. Also drops repos.log lines of sessions no longer running. Prints "swept <n>, orphans <m>".
# Every osascript call has a time limit: iTerm2 can stop answering (04/12, see open-session.sh) and master must not hang.
osa() { timeout ${MASTER_OSA_TIMEOUT:-15} ${MASTER_OSASCRIPT:-osascript} "$@"; }
scr=${MASTER_SCREEN:-screen}
# `screen -S <name>` also matches a longer name that starts with it (10/12 review: it quit another project's `fix-ui` for a dead `fix`):
# always address a screen as <pid>.<name>, found by an exact name match in `screen -ls`; nothing found → nothing to quit
scr_full() { $scr -ls 2>/dev/null | awk -v n="$1" '{i=index($1,"."); if (i && substr($1,i+1)==n) {print $1; exit}}'; }
state_dir=${MASTER_STATE_DIR:-${0:A:h}/state}
source ${0:A:h}/perf-event.sh 2>/dev/null || perf_event() { return 0; }
source ${0:A:h}/lib.sh   # events.log for perf-report.sh; never affects output or exit code
# Orphans (Andy 04/12 15:03 "quá tải máy"): processes left by ended sessions whose parent is gone (ppid 1), of this user only:
# headless Chrome of screenshot / print / walk tools (18/11: one blocked Chrome itself) and vitest / tsx workers.
# Never a process that still has a live parent. MASTER_NO_ORPHANS=1 skips it (tests).
# ps etime ([[dd-]hh:]mm:ss) → seconds
etime_s() { local e=$1 d=0 h=0 m s; [[ $e == *-* ]] && { d=${e%%-*}; e=${e#*-}; }
  local parts=(${(s.:.)e}); [ ${#parts} -eq 3 ] && { h=${parts[1]}; parts=(${parts[2,3]}); }
  m=${parts[1]}; s=${parts[2]}; echo $(( 10#$d*86400 + 10#$h*3600 + 10#$m*60 + 10#$s )); }
orphans() {
  [ -n "$MASTER_NO_ORPHANS" ] && [ -z "$MASTER_ORPHAN_DRY" ] && { echo 0; return; }
  # Processes left by ended sessions (Andy 04/12 15:03 "quá tải máy"; 06/12 Mac 2: a closed session's python ran at 95 % CPU
  # for 4 h): ppid 1, this user, running ≥ 1 h. A detached job of a session that is still alive also has ppid 1, and a session
  # that resumed in a new claude process (app restart) still owns what it started (08/12 review). So:
  #  - headless Chrome (a Chrome / Chromium / headless-shell binary with --headless or --headless=…) and node vitest / tinypool
  #    workers are killed only when older than every live claude process by at least an hour (MASTER_ORPHAN_MARGIN);
  #  - a python job in a Claude scratchpad is never killed: it may be a server a resumed session still uses; it is reported.
  #  - anything else in between is a suspect: reported (pid, age, what), never killed. No claude found → nothing is killed.
  local suspects=() pids=() line p age cmd cwd kind
  local oldest=${MASTER_CLAUDE_OLDEST:-$(ps -axo etime=,command= | awk '{e=$1; $1=""} $0 ~ /(^|[ \/])claude( |$)|claude-code\/cli\.js|\/claude\/versions\// {print e}' | while read e; do etime_s $e; done | sort -n | tail -1)}
  oldest=${oldest:-999999999}
  local margin=${MASTER_ORPHAN_MARGIN:-3600}
  for line in ${(f)"$(ps -axo pid=,ppid=,user=,etime=,command= | awk -v u=$USER '$2==1 && $3==u {print}')"}; do
    p=${${(z)line}[1]}; age=$(etime_s ${${(z)line}[4]}); cmd=${line#*[0-9]:[0-9][0-9] }
    [ $age -ge ${MASTER_ORPHAN_MIN_AGE:-3600} ] || continue
    kind=""
    if [[ $cmd == *(Chrome|Chromium|chromium|chrome-headless-shell|headless_shell)* && $cmd == *--headless* ]]; then kind=chrome
    elif [[ $cmd == (node|*/node)\ * && $cmd == *(vitest|tinypool)* ]]; then kind=worker
    elif [[ $cmd == ([Pp]ython*|*/[Pp]ython*)* ]]; then
      cwd=$(lsof -a -p $p -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
      [[ $cwd == /private/tmp/claude-* || $cwd == /tmp/claude-* ]] || continue
      suspects+=("$p ${age}s $cwd"); continue
    else continue; fi
    if [ $age -gt $(( oldest + margin )) ]; then pids+=($p); else suspects+=("$p ${age}s ${cmd:0:60}"); fi
  done
  if [ -n "$MASTER_ORPHAN_DRY" ]; then
    for p in $pids; do echo "kill $p"; done
    for line in $suspects; do echo "suspect $line"; done
    return
  fi
  [ ${#pids} -gt 0 ] && kill ${pids[@]} 2>/dev/null
  for line in $suspects; do perf_event orphan-suspect "${line%% *}" "${line#* }"; done
  echo "${#pids}${suspects:+, suspects ${#suspects} (${(j:; :)suspects})}"
}
# Leftovers (30/12: a session reported nothing running; nine headless Chrome of its worktree ran for 2.5 h): what still has its
# working folder in the closed session's worktree. Headless Chrome with a temp profile is stopped by its own pid; anything else
# is named in one line and left. The worktree is $MASTER_SESSION_DIR (item-close.sh) or the session's repos.log line. Only a
# linked worktree (never a main checkout), and not one that another running session is registered for.
in_dir() { lsof -a -p $1 -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | awk -v w="$2" '$0 == w || index($0, w "/") == 1 {f=1} END {exit !f}'; }
chrome_bin() { local comm=$(ps -o comm= -p $1 2>/dev/null); [[ ${comm:t} == (Google Chrome*|Chromium*|chrome-headless-shell|headless_shell|chrome) ]]; }
temp_chrome() {   # <pid> <command>: a main headless Chrome whose one profile folder really is in a temp folder (links resolved)
  local dir t
  chrome_bin $1 || return 1
  [[ $2 == *" --headless"* && $2 == *" --user-data-dir="* && $2 != *" --type="* ]] || return 1
  [[ $2 == *" --user-data-dir="*" --user-data-dir="* ]] && return 1
  dir=${2#* --user-data-dir=}; dir=${dir%% --*}
  [[ $dir == /* && $dir != */..(|/*) ]] || return 1
  dir=${dir:A}
  for t in /tmp /private/tmp /var/folders /private/var/folders ${TMPDIR%/}; do [[ -n $t && $dir == ${t:A}/* ]] && return 0; done
  return 1
}
leftovers() {   # <session-name>
  local wt=$MASTER_SESSION_DIR h d p cmd i live="" found=() mine=() stop=() keep=()   # held: names a sweep keeps
  [ -n "$wt" ] || wt=$(awk -v n="$1" '$1==n {sub(/^[^ ]+ /, ""); print}' $state_dir/repos.log 2>/dev/null | tail -1)
  [ -n "$wt" ] && [ -d $wt ] || return 0
  wt=${wt:A}
  [ "$(project_of $wt)" != $wt ] && [ "$(git -C $wt rev-parse --show-toplevel 2>/dev/null)" = $wt ] || return 0
  while read h d; do
    d=${d:A}; [ "$h" != $1 ] && [[ $d == $wt || $d == $wt/* ]] && { (( ${held[(Ie)$h]} )) || pgrep -f "claude -n $h( |\$)" >/dev/null 2>&1; } && return 0
  done < <(cat $state_dir/repos.log 2>/dev/null)
  p=$$; while [[ $p == <-> ]] && [ $p -gt 1 ]; do mine+=($p); p=$(ps -o ppid= -p $p 2>/dev/null); p=${p// /}; done
  for p in ${(f)"$(cd /; lsof -a -u $USER -d cwd -Fpn 2>/dev/null | awk -v w="$wt" '
    /^p/ {p=substr($0,2)} /^n/ {d=substr($0,2); if (d == w || index(d, w "/") == 1) print p}')"}; do
    (( ${mine[(Ie)$p]} )) && continue
    cmd=$(ps -o command= -p $p 2>/dev/null); [ -n "$cmd" ] || continue
    [[ $cmd =~ '(^|[ /])claude( |$)|claude-code/cli\.js|/claude/versions/' ]] && live=1
    found+=($p)
  done
  # a claude still works there (started without -n, a reviewer, Andy's own): its Chrome is not a leftover → only name
  for p in $found; do
    cmd=$(ps -o command= -p $p 2>/dev/null); [ -n "$cmd" ] || continue
    # a Chrome helper goes with its main process: never stopped or listed on its own
    [[ $cmd == *" --type="* ]] && chrome_bin $p && continue
    [[ $(ps -o comm= -p $p 2>/dev/null) == *chrome_crashpad_handler ]] && continue   # no --type=; ends with its Chrome
    if [ -z "$live" ] && temp_chrome $p "$cmd"; then stop+=($p); else keep+=("$p ${cmd:0:60}"); fi
  done
  for p in $stop; do kill $p 2>/dev/null; done
  for p in $stop; do
    for i in {1..50}; do kill -0 $p 2>/dev/null || break; sleep 0.1; done
    # still the same process (a reused pid would not be in this worktree with these flags) → it ignored TERM
    kill -0 $p 2>/dev/null && in_dir $p $wt && temp_chrome $p "$(ps -o command= -p $p 2>/dev/null)" && kill -9 $p 2>/dev/null
    for i in {1..20}; do kill -0 $p 2>/dev/null || break; sleep 0.1; done
    if kill -0 $p 2>/dev/null; then keep+=("$p headless Chrome that did not stop")
    else echo "stopped headless Chrome pid $p (in $wt)"; fi
  done
  [ ${#keep} -gt 0 ] && echo "left running in $wt: ${(j:; :)keep}"
  return 0
}
# A key is typed into a session only when its screen was read and shows the plain input line (30/12: a session at a permission
# prompt, and an Enter or Esc there answers it in Andy's name). Plain = the last pointer line near the bottom starts in column 0,
# holds nothing (or the "Try …" hint, or exactly <typed>) and has a rule above and below. A menu, a dialog, text somebody is
# typing, an empty or unreadable screen → not plain. screen draws "❯ " as "o"+NBSP and "─" as NUL.
plain_input() {   # <file> [typed]
  python3 -I - "$1" "$2" 2>/dev/null <<'PY'
import re, sys
raw = open(sys.argv[1], "rb").read().replace(b"\0", b"-")
try:
    text = raw.decode("utf-8")
except UnicodeDecodeError:
    text = raw.decode("latin-1")
typed = sys.argv[2]
lines = [l.rstrip(" \t\r") for l in text.replace("\u2500", "-").split("\n") if l.strip(" \t\r")][-16:]
found = [(i, m) for i, l in enumerate(lines) for m in [re.match("([ \t]*)(?:o\xa0|\u276f|>(?= |$))(.*)$", l)] if m]
if not found:
    sys.exit(1)
i, m = found[-1]
held = m.group(2).strip(" \t\xa0")
ok = not m.group(1) and (held == typed or (not typed and held.startswith('Try "')))
ok = ok and 0 < i < len(lines) - 1 and lines[i - 1].startswith("-----") and lines[i + 1].startswith("-----")
sys.exit(0 if ok else 1)
PY
}
# What a detached screen shows now, into <file> (empty when it cannot be read).
hardcopy() {   # <screen> <file>
  rm -f $2; $scr -S $1 -p 0 -X hardcopy $2 >/dev/null 2>&1
  local i; for i in {1..20}; do [ -s $2 ] && return 0; sleep 0.1; done
  return 1
}
# --orphan-check (tests): print what the python rule would do ("kill <pid>" / "suspect <pid> <age>s <cwd>"), kill nothing.
[ "$name" = "--orphan-check" ] && { MASTER_ORPHAN_DRY=1 orphans; exit 0; }
# launcher files of sessions that are not running any more pile up in state/: drop those older than a day
prune_launchers() {   # $state_dir: set at the top level ($0 in a function is its name, 16/12)
  local f nm sd=$state_dir
  for f in $sd/launch-*.sh(N.mh+24) $sd/launch-*.command(N.mh+24); do
    nm=${f:t}; nm=${nm#launch-}; nm=${nm%.*}
    pgrep -f "claude -n $nm( |\$)" >/dev/null 2>&1 || rm -f $f
  done
}
if [ "$name" = "--sweep" ]; then
  smaster=""; [ "$2" = --master ] && smaster=$3
  log=${MASTER_STATE_DIR:-${0:A:h}/state}/windows.log; n=0; prune_launchers; [ -f $log ] || { echo "swept 0, orphans $(orphans)"; exit 0; }
  tmp=$(mktemp); snap=$(mktemp); closed=()
  # the loop below can take a while (osascript); lines appended meanwhile are merged back under the lock at the end
  state_lock; cp $log $snap; state_unlock
  while read wid tty sname; do
    if ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -qE "claude -n $sname( |\$)"; then echo "$wid $tty $sname" >> $tmp; continue; fi
    # a dead session of another master (09/12 watch-scope): not this sweep's to close, quit or forget
    if [ -n "$smaster" ]; then
      rec=$(awk -v n="$sname" '$1==n {print $2}' ${log:h}/session-masters.log 2>/dev/null | tail -1)
      [ -n "$rec" ] && [ "$rec" != "$smaster" ] && { echo "$wid $tty $sname" >> $tmp; continue; }
    fi
    # a screen session ends by itself when claude exits; quit a leftover one (nothing is drawn, no dialog possible)
    [ "$wid" = screen ] && { f=$(scr_full $sname); [ -n "$f" ] && $scr -S $f -X quit >/dev/null 2>&1; n=$((n+1)); closed+=($sname); continue; }
    # something besides the shell still runs there (an MCP child of a killed claude): closing would raise iTerm's dialog; keep it
    ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -vqE '^-?(zsh|bash|login)' && { echo "$wid $tty $sname" >> $tmp; continue; }
    closed+=($sname)   # from here the entry is dropped
    [ "$wid" = terminal ] && continue   # Terminal.app window: shows "[Process completed]", nothing to close by script
    osa -e "tell application \"iTerm2\" to close (first window whose id is $wid)" >/dev/null 2>&1 && n=$((n+1))
  done < $snap
  # the same cleanup as a close (leftovers), before the repos.log lines of these sessions are dropped; a name that runs again is not closed
  held=(${(f)"$(awk '{print $3}' $tmp)"})   # entries this sweep keeps: their worktrees are not touched
  for sname in ${(u)closed}; do
    (( ${held[(Ie)$sname]} )) || pgrep -f "claude -n $sname( |\$)" >/dev/null 2>&1 || MASTER_SESSION_DIR= leftovers $sname
  done
  state_lock
  # a line closed (removed) while the sweep ran stays out; lines appended meanwhile stay in
  new=$(mktemp)
  grep -xFf $log $tmp > $new 2>/dev/null
  grep -vxFf $snap $log >> $new 2>/dev/null
  mv $new $log; rm -f $tmp
  # which sessions this sweep closed, with their master (a watch wakes with SWEPT only for its own master's); then drop the master
  # records of sessions no longer registered
  mlog=${log:h}/session-masters.log; [ -n "$smaster" ] && : > ${log:h}/sweep-closed-$smaster   # only a scoped sweep reports, one file per master (concurrent sweeps)
  if [ -f $mlog ]; then
    mtmp=$(mktemp)
    while read mname mmaster; do
      grep -qE " $mname\$" $log && echo "$mname $mmaster" >> $mtmp
      grep -qE " $mname\$" $snap && ! grep -qE " $mname\$" $log && { [ -z "$smaster" ] || [ "$mmaster" != "$smaster" ] || echo "$mname $mmaster" >> ${log:h}/sweep-closed-$smaster; }
    done < $mlog
    mv $mtmp $mlog
  fi
  rlog=${log:h}/repos.log
  if [ -f $rlog ]; then
    rtmp=$(mktemp)
    # a line stays while its session is still registered: the sweep that closes it (maybe another master's) needs the worktree
    while read hname hrepo; do
      { grep -qE " $hname\$" $log || pgrep -f "claude -n $hname( |\$)" >/dev/null; } && echo "$hname $hrepo" >> $rtmp
    done < $rlog
    mv $rtmp $rlog
  fi
  state_unlock
  rm -f $snap
  # Terminal.app (fallback) windows stay open as "[Process completed]" after claude exits (Andy 04/12: "các session terminal gọi lên
  # đang không tự đóng à ?"). Close only windows whose tab has NO process left: nothing runs there, so Terminal shows no dialog,
  # and Andy's own idle shells (which still have login + zsh) are never touched. MASTER_NO_TERMINAL_SWEEP=1 skips it (tests).
  # (only when Terminal is already running: osascript would launch it otherwise)
if [ -z "$MASTER_NO_TERMINAL_SWEEP" ] && ${MASTER_PGREP:-pgrep} -xq Terminal; then
    t=$(osa -e 'tell application "Terminal"
  set n to 0
  repeat with w in (every window)
    try
      if (count of (processes of tab 1 of w)) is 0 then
        close w
        set n to n + 1
      end if
    end try
  end repeat
  return n
end tell' 2>/dev/null)
    [[ $t = <-> ]] && n=$((n+t))
  fi
  echo "swept $n, orphans $(orphans)"; exit 0
fi
line=$(ps -axo pid=,tty=,command= | grep -E "claude -n $name( |$)" | grep -v grep | head -1)
[ -z "$line" ] && { echo "no running session named $name"; leftovers $name; exit 1; }
pid=${${(z)line}[1]}; tty=/dev/${${(z)line}[2]}
# A screen session: type /exit, then Enter as its own keystroke (sent together, Claude takes them as a paste and does not run it;
# -p 0 is needed for a detached session), each only into a plain input line just read (plain_input). Anything else: no key at
# all. Still running after 20 s, or nothing typed → quit the screen (hang-up ends claude). No AppleScript.
if $scr -ls 2>/dev/null | grep -qE "[0-9]+\.${name}[[:space:]]"; then
  sf=$(scr_full $name); sf=${sf:-$name}
  mkdir -p $state_dir; hc=${state_dir:A}/hardcopy-close-$name
  if hardcopy $sf $hc && plain_input $hc; then
    $scr -S $sf -p 0 -X stuff '/exit'; sleep 1
    if hardcopy $sf $hc && plain_input $hc /exit; then
      $scr -S $sf -p 0 -X stuff $'\r'
      for i in {1..20}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
    fi
  fi
  rm -f $hc
  kill -0 $pid 2>/dev/null && { $scr -S $sf -X quit >/dev/null 2>&1; sleep 2; }
  kill -0 $pid 2>/dev/null && { echo "$name (pid $pid) did not exit, screen quit did not end it"; exit 1; }
  state_lock; sed -i "" "/ $name\$/d" ${MASTER_STATE_DIR:-${0:A:h}/state}/windows.log 2>/dev/null; sed -i "" "/^$name /d" ${MASTER_STATE_DIR:-${0:A:h}/state}/session-masters.log 2>/dev/null; state_unlock
  perf_event closed $name "screen item=$name"
  echo "closed $name (screen)"; leftovers $name; exit 0
fi
# A window: the same rule. Its text is read first (iTerm2; no tab there has this tty, or iTerm not answering → Terminal.app:
# 04/12 a Terminal.app session never got /exit), and /exit goes only to the app whose tab showed the plain input line.
mkdir -p $state_dir; hc=$state_dir/hardcopy-close-$name; app=iTerm2
osa -e "tell application \"iTerm2\" to repeat with w in windows
  repeat with t in tabs of w
    repeat with s in sessions of t
      if tty of s is \"$tty\" then return contents of s
    end repeat
  end repeat
end repeat" > $hc 2>/dev/null
[ -s $hc ] || { app=Terminal; osa -e "tell application \"Terminal\" to repeat with w in windows
  repeat with t in tabs of w
    if tty of t is \"$tty\" then return contents of t
  end repeat
end repeat" > $hc 2>/dev/null; }
plain_input $hc; plain=$?; rm -f $hc
[ $plain = 0 ] || { echo "$name (pid $pid): no plain input line on its screen, nothing typed; window left open"; exit 1; }
if [ $app = iTerm2 ]; then
  osa -e "tell application \"iTerm2\" to repeat with w in windows
  repeat with t in tabs of w
    repeat with s in sessions of t
      if tty of s is \"$tty\" then
        tell s to write text \"/exit\"
        return \"hit\"
      end if
    end repeat
  end repeat
end repeat" >/dev/null 2>&1
else
  osa -e "tell application \"Terminal\" to repeat with w in windows
  repeat with t in tabs of w
    if tty of t is \"$tty\" then do script \"/exit\" in t
  end repeat
end repeat" >/dev/null 2>&1
fi
for i in {1..20}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
kill -0 $pid 2>/dev/null && { echo "$name (pid $pid) did not exit after /exit; window left open"; exit 1; }
# A window started with the launcher as its command closes by itself when claude exits; this only closes older shell windows.
# Never close a window while anything still runs on its tty (that is what raises iTerm's "close window?" dialog).
ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -vqE '^-?(zsh|bash|login)' || osa -e "tell application \"iTerm2\" to repeat with w in windows
  repeat with t in tabs of w
    repeat with s in sessions of t
      if tty of s is \"$tty\" then
        close w
        return
      end if
    end repeat
  end repeat
end repeat" >/dev/null
state_lock; sed -i "" "/ $name\$/d" ${MASTER_STATE_DIR:-${0:A:h}/state}/windows.log 2>/dev/null; sed -i "" "/^$name /d" ${MASTER_STATE_DIR:-${0:A:h}/state}/session-masters.log 2>/dev/null; state_unlock
perf_event closed $name "$tty item=$name"
echo "closed $name ($tty)"
leftovers $name
