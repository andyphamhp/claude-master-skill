#!/bin/zsh
# Created by Andy
# Close a finished implementer session: /exit its Claude, then end its screen (default) or close its iTerm window.
# Usage: close-session.sh <session-name>   (the -n name master launched it with)
name=$1; [ -z "$name" ] && { echo "usage: close-session.sh <name> | --sweep"; exit 2; }
# --sweep: quit every screen / close every window open-session.sh registered whose tty no longer runs claude (an empty shell left behind).
# Only registered windows are touched, never Andy's own terminals. Also drops repos.log lines of sessions no longer running. Prints "swept <n>, orphans <m>".
# Every osascript call has a time limit: iTerm2 can stop answering (04/12, see open-session.sh) and master must not hang.
osa() { timeout ${MASTER_OSA_TIMEOUT:-15} ${MASTER_OSASCRIPT:-osascript} "$@"; }
scr=${MASTER_SCREEN:-screen}
source ${0:A:h}/perf-event.sh 2>/dev/null || perf_event() { return 0; }   # events.log for perf-report.sh; never affects output or exit code
# Orphans (Andy 04/12 15:03 "quá tải máy"): processes left by ended sessions whose parent is gone (ppid 1), of this user only:
# headless Chrome of screenshot / print / walk tools (18/11: one blocked Chrome itself) and vitest / tsx workers.
# Never a process that still has a live parent. MASTER_NO_ORPHANS=1 skips it (tests).
# ps etime ([[dd-]hh:]mm:ss) → seconds
etime_s() { local e=$1 d=0 h=0 m s; [[ $e == *-* ]] && { d=${e%%-*}; e=${e#*-}; }
  local parts=(${(s.:.)e}); [ ${#parts} -eq 3 ] && { h=${parts[1]}; parts=(${parts[2,3]}); }
  m=${parts[1]}; s=${parts[2]}; echo $(( 10#$d*86400 + 10#$h*3600 + 10#$m*60 + 10#$s )); }
orphans() {
  [ -n "$MASTER_NO_ORPHANS" ] && [ -z "$MASTER_ORPHAN_DRY" ] && { echo 0; return; }
  local suspects=()
  local pids=()
  [ -z "$MASTER_ORPHAN_DRY" ] && pids=(${(f)"$(ps -axo pid=,ppid=,user=,command= | awk -v u=$USER '$2==1 && $3==u && ($0 ~ /--headless/ || $0 ~ /vitest|tinypool/) {print $1}')"})
  # Orphan python left in a Claude scratchpad (06/12 Mac 2: a closed session's python ran at 95 % CPU for 4 h): ppid 1, this user,
  # running ≥ 1 h, cwd under /private/tmp/claude-*. A detached job of a session that is still alive also has ppid 1, so the rule is:
  # a job can only have been started by a claude process alive at its start. If the job is older than EVERY claude process alive
  # now, the session that started it is gone for sure → kill. Otherwise its session may still be alive → never killed, only
  # reported as a suspect (pid, age, cwd) so master can name it to Andy.
  local p cwd age line
  # claude found by its command (a native binary by name or full versions path, or node running claude-code's cli.js)
  local oldest=${MASTER_CLAUDE_OLDEST:-$(ps -axo etime=,command= | awk '{e=$1; $1=""} $0 ~ /(^|[ \/])claude( |$)|claude-code\/cli\.js|\/claude\/versions\// {print e}' | while read e; do etime_s $e; done | sort -n | tail -1)}
  # no claude process found = nothing can be proven orphaned: kill nothing, report suspects only (08/12 review)
  oldest=${oldest:-999999999}
  for line in ${(f)"$(ps -axo pid=,ppid=,user=,etime=,command= | awk -v u=$USER '$2==1 && $3==u && $0 ~ /[Pp]ython/ {print $1, $4}')"}; do
    p=${line%% *}; age=$(etime_s ${line#* })
    [ $age -ge ${MASTER_ORPHAN_MIN_AGE:-3600} ] || continue
    cwd=$(lsof -a -p $p -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
    [[ $cwd == /private/tmp/claude-* || $cwd == /tmp/claude-* ]] || continue
    if [ $age -gt $oldest ]; then pids+=($p); else suspects+=("$p ${age}s $cwd"); fi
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
# --orphan-check (tests): print what the python rule would do ("kill <pid>" / "suspect <pid> <age>s <cwd>"), kill nothing.
[ "$name" = "--orphan-check" ] && { MASTER_ORPHAN_DRY=1 orphans; exit 0; }
if [ "$name" = "--sweep" ]; then
  log=${MASTER_STATE_DIR:-${0:A:h}/state}/windows.log; n=0; [ -f $log ] || { echo "swept 0, orphans $(orphans)"; exit 0; }
  tmp=$(mktemp)
  while read wid tty sname; do
    if ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -q "claude -n"; then echo "$wid $tty $sname" >> $tmp; continue; fi
    # a screen session ends by itself when claude exits; quit a leftover one (nothing is drawn, no dialog possible)
    [ "$wid" = screen ] && { $scr -S $sname -X quit >/dev/null 2>&1 && n=$((n+1)); continue; }
    # something besides the shell still runs there (an MCP child of a killed claude): closing would raise iTerm's dialog; keep it
    ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -vqE '^-?(zsh|bash|login)' && { echo "$wid $tty $sname" >> $tmp; continue; }
    [ "$wid" = terminal ] && continue   # Terminal.app window: shows "[Process completed]", nothing to close by script
    osa -e "tell application \"iTerm2\" to close (first window whose id is $wid)" >/dev/null 2>&1 && n=$((n+1))
  done < $log
  mv $tmp $log
  rlog=${log:h}/repos.log
  if [ -f $rlog ]; then
    rtmp=$(mktemp)
    while read hname hrepo; do pgrep -f "claude -n $hname( |\$)" >/dev/null && echo "$hname $hrepo" >> $rtmp; done < $rlog
    mv $rtmp $rlog
  fi
  # Terminal.app (fallback) windows stay open as "[Process completed]" after claude exits (Andy 04/12: "các session terminal gọi lên
  # đang không tự đóng à ?"). Close only windows whose tab has NO process left: nothing runs there, so Terminal shows no dialog,
  # and Andy's own idle shells (which still have login + zsh) are never touched. MASTER_NO_TERMINAL_SWEEP=1 skips it (tests).
  if [ -z "$MASTER_NO_TERMINAL_SWEEP" ]; then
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
[ -z "$line" ] && { echo "no running session named $name"; exit 1; }
pid=${${(z)line}[1]}; tty=/dev/${${(z)line}[2]}
# A screen session: type /exit, then Enter as its own keystroke (sent together, Claude takes them as a paste and does not run it;
# -p 0 is needed for a detached session). Still running after 20 s → quit the screen (hang-up ends claude). No AppleScript.
if $scr -ls 2>/dev/null | grep -qE "[0-9]+\.${name}[[:space:]]"; then
  $scr -S $name -p 0 -X stuff '/exit'; sleep 1; $scr -S $name -p 0 -X stuff $'\r'
  for i in {1..20}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
  kill -0 $pid 2>/dev/null && { $scr -S $name -X quit >/dev/null 2>&1; sleep 2; }
  kill -0 $pid 2>/dev/null && { echo "$name (pid $pid) did not exit, screen quit did not end it"; exit 1; }
  sed -i "" "/ $name\$/d" ${MASTER_STATE_DIR:-${0:A:h}/state}/windows.log 2>/dev/null
  perf_event closed $name screen
  echo "closed $name (screen)"; exit 0
fi
# The iTerm call "succeeds" even when no tab has this tty (04/12: a Terminal.app session never got /exit), so it must
# report a match; no match (or iTerm not answering) → try Terminal.app.
hit=$(osa -e "tell application \"iTerm2\" to repeat with w in windows
  repeat with t in tabs of w
    repeat with s in sessions of t
      if tty of s is \"$tty\" then
        tell s to write text \"/exit\"
        return \"hit\"
      end if
    end repeat
  end repeat
end repeat" 2>/dev/null)
[ "$hit" = hit ] || osa -e "tell application \"Terminal\" to repeat with w in windows
  repeat with t in tabs of w
    if tty of t is \"$tty\" then do script \"/exit\" in t
  end repeat
end repeat" >/dev/null 2>&1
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
sed -i "" "/ $name\$/d" ${MASTER_STATE_DIR:-${0:A:h}/state}/windows.log 2>/dev/null
perf_event closed $name "$tty"
echo "closed $name ($tty)"
