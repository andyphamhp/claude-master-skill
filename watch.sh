#!/bin/zsh
# Created by Andy
# The silent watch (idea from master-agent's inbox watch, MIT © 2026 Quang Tran Minh): checks cheap things itself, with no model
# turn, and exits only when something changed — so a quiet project costs master nothing. Master runs it as a background job
# (Bash run_in_background); its exit wakes master, which acts on the lines, then starts it again. It replaces the 20-minute
# heartbeat cron, which cost a full model turn every time even when nothing had happened.
#
# usage: watch.sh <master> [--repo DIR]... [--branch B] [--skip RE] [--briefs DIR]... [--fetch-min N] [--channel-cmd CMD]
#                 [--channel-min N] [--publish-log FILE] [--publish-stale-h H] [--tick-min N] [--every S] [--max-hours H] [--once]
#   --repo DIR         a git repo: new commits on its main branch (and, with --fetch-min, new origin/site-status lines). Only main:
#                      sessions' own branches move dozens of times a day and their end shows up as a done file or an ENDED line
#                      (08/12 schuco data: 54-68 commit bursts a day would have woken master as often as the old cron).
#   --branch B         the branch to watch (default: main, else master)
#   --skip RE          commits whose subject matches RE never wake master (default '^Master': master's own bookkeeping commits,
#                      119 on 05/12, would otherwise wake it again right after every turn that commits)
#   --briefs DIR       a folder whose new *.done.md files are reported
#   --fetch-min N      git fetch every N minutes (a lead with a site: the site's fallback lines arrive only by fetch)
#   --channel-cmd CMD  the profile's new-message command (prints one line per message); run every --channel-min minutes
#                      (default 30); wakes with CHANNEL only when its output is new (08/12: Zalo went unread for 35 hours)
#   --publish-log FILE the metrics publish log; wakes with METRICS when its last line changes and does not say "published"
#                      (04-08/12: publishing failed 487 times in a background hook and nobody saw it for 3.5 days)
#   --publish-stale-h H  also wake once (METRICS stale …) when the publish log was not written for H hours (default 6): the
#                      background publisher itself may have died without writing a line
#   --tick-min N       also wake every N minutes with TICK (only while something needs a timer: a PAUSED session, a Queued row waiting
#                      for a busy machine, an unanswered lead line, a session in flight); left out → no timer at all
#   --every S          seconds between checks (default 60)
#   --max-hours H      wake with TIMEOUT after H hours (default 12), so a forgotten watch never runs forever
#   --once             one check, print, exit (tests; the first ever check only records the baseline)
# Prints one line per event, then exits 0:
#   COMMIT <repo> <branch> <hash> [(+n)] <subject>   the main branch moved (newest commit not skipped)
#   SITE <line>                                       a new site-status line (each one, oldest first)
#   DONE <path>                                       a new done file
#   ENDED <session>                                   a session master opened has ended (its slot is free)
#   CHANNEL <n> new: <first line>                     new messages on the project's channel
#   METRICS <last log line>                           the metrics publish failed (or: METRICS stale …, the log is not written any more)
#   CHANNEL-ERROR rc=<n> <first stderr line>          the channel command itself fails (once per distinct failure)
#   SWEPT <sweep line>                                close-session.sh --sweep (run here every 10 min) closed or found something
#   TICK / TIMEOUT
# Refuses a second watch for the same master: "ALREADY <pid>", exit 1. A pid file left by a dead watch (older than the last boot,
# pid now another program, or a watch whose parent died: ppid 1, which is killed) never blocks a new one.
usage="usage: watch.sh <master> [--repo DIR]... [--branch B] [--skip RE] [--briefs DIR]... [--fetch-min N] [--channel-cmd CMD] [--channel-min N] [--publish-log FILE] [--tick-min N] [--every S] [--max-hours H] [--once]"
m=$1
[ -z "$m" ] && { echo $usage; exit 2; }
shift
repos=(); briefs=(); fetch=0; tick=0; every=60; maxh=12; once=0; branch=""; skip='^Master'
chcmd=""; chmin=30; publog=""; pubstale=6
while [ $# -gt 0 ]; do
  case $1 in
    --repo) repos+=(${2:A}); shift 2 ;;
    --branch) branch=$2; shift 2 ;;
    --skip) skip=$2; shift 2 ;;
    --briefs) briefs+=(${2:A}); shift 2 ;;
    --fetch-min) fetch=$2; shift 2 ;;
    --channel-cmd) chcmd=$2; shift 2 ;;
    --channel-min) chmin=$2; shift 2 ;;
    --publish-log) publog=${2:A}; shift 2 ;;
    --publish-stale-h) pubstale=$2; shift 2 ;;
    --tick-min) tick=$2; shift 2 ;;
    --every) every=$2; shift 2 ;;
    --max-hours) maxh=$2; shift 2 ;;
    --once) once=1; shift ;;
    *) echo "watch: unknown argument $1"; exit 2 ;;
  esac
done
dir=${MASTER_STATE_DIR:-${0:A:h}/state}; mkdir -p $dir
source ${0:A:h}/lib.sh
st=$dir/watch-$m; mkdir -p $st
pidf=$st/pid
has_claude_ancestor() {
  local p=$1 i c
  for i in {1..12}; do
    p=$(ps -o ppid= -p $p 2>/dev/null | tr -d ' ')
    [ -z "$p" ] || [ "$p" -le 1 ] && return 1
    c=$(ps -o command= -p $p 2>/dev/null)
    [[ $c =~ ${MASTER_WATCH_CLAUDE_RE:-'^(/[^ ]*/)?claude( |$)|claude-code/cli\.js|/claude/versions/'} ]] && return 0
  done
  return 1
}
if [ $once = 0 ]; then
  op=$(cat $pidf 2>/dev/null)
  if [ -n "$op" ] && [ "$op" != $$ ] && kill -0 $op 2>/dev/null && ! older_than_boot $pidf; then
    # alive only if it is a watch.sh of this master; a reused pid is some other program
    if ps -o command= -p $op 2>/dev/null | grep -qE "watch\.sh $m( |\$)"; then
      # Claude Code starts a background command under a wrapper zsh, so the parent is never pid 1 while master lives: the watch
      # is orphaned when no live claude process is among its ancestors; then nobody reads its wake-up: end it and take over
      if has_claude_ancestor $op; then echo "ALREADY $op"; exit 1; fi
      kill $op 2>/dev/null
      for i in {1..$(( (every + 5) * 2 ))}; do kill -0 $op 2>/dev/null || break; sleep 0.5; done
      kill -9 $op 2>/dev/null
    fi
  fi
  echo $$ > $pidf
  trap '[ "$(cat $pidf 2>/dev/null)" = $$ ] && rm -f $pidf' EXIT
  # a trapped TERM / INT / HUP would not stop the loop in zsh: it must exit, or kill never ends a watch
  trap '[ -n "$slp" ] && kill $slp 2>/dev/null; exit 143' TERM
  trap '[ -n "$slp" ] && kill $slp 2>/dev/null; exit 130' INT
  trap '[ -n "$slp" ] && kill $slp 2>/dev/null; exit 129' HUP
fi

key() { echo ${1//\//_}; }
main_of() {
  [ -n "$branch" ] && { echo refs/heads/$branch; return; }
  git -C $1 show-ref -q --verify refs/heads/main && { echo refs/heads/main; return; }
  echo refs/heads/master
}
refs_of() {
  local mr=$(main_of $1) h
  h=$(git -C $1 rev-parse -q --verify $mr 2>/dev/null) && echo "$mr $h"
  h=$(git -C $1 rev-parse -q --verify refs/remotes/origin/site-status 2>/dev/null) && echo "refs/remotes/origin/site-status $h"
}

check() {
  local out=() r k old new ref h line f n subjects shown
  for r in $repos; do
    k=$st/refs-$(key $r)
    new=$(refs_of $r)
    if [ -f $k ]; then
      while read ref h; do
        [ -z "$ref" ] && continue
        line=$(awk -v r="$ref" '$1==r {print $2}' $k)
        [ "$line" = "$h" ] && continue
        if [ $ref = refs/remotes/origin/site-status ]; then
          # a branch seen for the first time reports its last 20 lines, not its whole history
          if [ -n "$line" ]; then f=$(git -C $r log --reverse --format=%s $line..$h 2>/dev/null)
          else f=$(git -C $r log -20 --format=%s $h 2>/dev/null | tail -r); fi
          for f in ${(f)f}; do out+=("SITE $f"); done
        else
          # newest first: hash + subject, without the skipped (master's own) commits
          [ -z "$line" ] && continue   # a main branch seen for the first time is only the baseline
          subjects=$(git -C $r log --format='%h %s' $line..$h 2>/dev/null \
            | awk -v re="$skip" '{s=$0; sub(/^[^ ]+ /, "", s); if (re == "" || s !~ re) print}')
          [ -z "$subjects" ] && continue
          n=$(echo "$subjects" | wc -l | tr -d ' ')
          shown=$(echo "$subjects" | head -1)
          out+=("COMMIT ${r:t} ${ref#refs/heads/} ${shown%% *}$([ $n -gt 1 ] && echo " (+$((n-1)))") ${shown#* }")
        fi
      done <<< "$new"
    fi
    echo "$new" > $k
  done
  for b in $briefs; do
    k=$st/done-$(key $b)
    new=$(find $b -name '*.done.md' 2>/dev/null | sort)
    if [ -f $k ]; then
      for f in ${(f)"$(comm -13 $k <(echo "$new"))"}; do [ -n "$f" ] && out+=("DONE $f"); done
    fi
    echo "$new" > $k
  done
  # sessions master opened (windows.log) that no longer run claude
  k=$st/live
  new=""
  if [ -f $dir/windows.log ]; then
    while read wid tty sname; do
      ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -q "claude -n" && new+="$sname"$'\n'
    done < $dir/windows.log
  fi
  new=$(echo -n "$new" | sort)
  if [ -f $k ]; then
    for f in ${(f)"$(comm -23 $k <(echo "$new"))"}; do [ -n "$f" ] && out+=("ENDED $f"); done
  fi
  echo "$new" > $k
  # the metrics publish log: a new last line that is not a success
  if [ -n "$publog" ] && [ -f $publog ]; then
    k=$st/publog; line=$(grep -v '^[[:space:]]*$' $publog | tail -1)
    if [[ ${(L)line} == published* ]]; then state=ok; else state=fail; fi
    [ -f $k ] && [ $state = fail ] && [ "$(cat $k)" != fail ] && out+=("METRICS ${line:0:200}")
    echo $state > $k
  fi
  # the publish log itself has gone quiet: the publisher may be dead (wake once per stale log state)
  if [ -n "$publog" ] && [ -f $publog ]; then
    k=$st/publog-stale; local pm=$(stat -f %m $publog 2>/dev/null)
    if [[ $pm == <-> ]] && [ $(( $(date +%s) - pm )) -ge $(( pubstale * 3600 )) ]; then
      [ "$(cat $k 2>/dev/null)" != "$pm" ] && { echo $pm > $k; out+=("METRICS stale: publish log not written for $(( ($(date +%s) - pm) / 3600 )) h"); }
    fi
  fi
  [ ${#out} -gt 0 ] && printf '%s\n' "${out[@]}"
  return $(( ${#out} == 0 ))
}

# the channel's new-message command: wakes only when its output differs from the last output seen
channel() {
  local o k=$st/channel h raw rc errf=$st/channel.err e
  raw=$(timeout -k 10 120 zsh -c "$chcmd" 2>$errf); rc=$?
  if [ $rc -ne 0 ]; then
    e="CHANNEL-ERROR rc=$rc $(head -1 $errf | cut -c1-120)"
    [ "$e" = "$(cat $st/channel-error 2>/dev/null)" ] && return 1
    echo $e > $st/channel-error; echo $e; return 0
  fi
  rm -f $st/channel-error
  o=$(echo "$raw" | grep -v '^[[:space:]]*$')
  [ -z "$o" ] && return 1
  h=$(echo "$o" | shasum | cut -c1-16)
  [ "$h" = "$(cat $k 2>/dev/null)" ] && return 1
  echo $h > $k
  echo "CHANNEL $(echo "$o" | wc -l | tr -d ' ') new: $(echo "$o" | head -1 | cut -c1-120)"
}

if [ $once = 1 ]; then check; [ -n "$chcmd" ] && channel; exit 0; fi
t0=$(date +%s); lastfetch=0; lastsweep=$t0; lastchan=0
while true; do
  now=$(date +%s)
  if [ $fetch -gt 0 ] && [ $(( now - lastfetch )) -ge $(( fetch * 60 )) ]; then
    for r in $repos; do timeout 60 git -C $r fetch -q origin 2>/dev/null; done; lastfetch=$now
  fi
  check && exit 0
  if [ -n "$chcmd" ] && [ $(( now - lastchan )) -ge $(( chmin * 60 )) ]; then lastchan=$now; channel && exit 0; fi
  if [ -z "$MASTER_WATCH_NO_SWEEP" ] && [ $(( now - lastsweep )) -ge ${MASTER_SWEEP_EVERY:-600} ]; then
    s=$(${=MASTER_SWEEP_CMD:-${0:A:h}/close-session.sh --sweep} 2>/dev/null); lastsweep=$now
    # wake only for work done (closed / killed) or for a suspect list that differs from the one last reported (pids only: ages change)
    sn=${${s#swept }%%,*}; so=${${s#*orphans }%%,*}; so=${so%% *}
    sig=$(echo "$s" | sed -n 's/.*suspects [0-9]* (\(.*\))$/\1/p' | tr ';' '\n' | awk 'NF {print $1}' | sort | tr '\n' ' ')
    last=$(cat $st/suspects 2>/dev/null)
    echo "$sig" > $st/suspects
    if [[ $sn == <-> && $so == <-> ]] && { [ $sn -gt 0 ] || [ $so -gt 0 ] || { [ -n "$sig" ] && [ "$sig" != "$last" ]; }; }; then echo "SWEPT $s"; exit 0; fi
  fi
  [ $tick -gt 0 ] && [ $(( now - t0 )) -ge $(( tick * 60 )) ] && { echo TICK; exit 0; }
  [ $(( now - t0 )) -ge $(( maxh * 3600 )) ] && { echo TIMEOUT; exit 0; }
  sleep $every & slp=$!   # waited for, so a signal ends the watch at once
  wait $slp; slp=""
done
