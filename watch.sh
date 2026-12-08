#!/bin/zsh
# Created by Andy
# The silent watch (idea from master-agent's inbox watch, MIT © 2026 Quang Tran Minh): checks cheap things itself, with no model
# turn, and exits only when something changed — so a quiet project costs master nothing. Master runs it as a background job
# (Bash run_in_background); its exit wakes master, which acts on the lines, then starts it again. It replaces the 20-minute
# heartbeat cron, which cost a full model turn every time even when nothing had happened.
#
# usage: watch.sh <master> [--repo DIR]... [--branch B] [--skip RE] [--briefs DIR]... [--fetch-min N] [--channel-cmd CMD]
#                 [--channel-min N] [--publish-log FILE] [--tick-min N] [--every S] [--max-hours H] [--once]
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
#   METRICS <last log line>                           the metrics publish failed
#   SWEPT <sweep line>                                close-session.sh --sweep (run here every 10 min) closed or found something
#   TICK / TIMEOUT
# Refuses a second watch for the same master: "ALREADY <pid>", exit 1.
usage="usage: watch.sh <master> [--repo DIR]... [--branch B] [--skip RE] [--briefs DIR]... [--fetch-min N] [--channel-cmd CMD] [--channel-min N] [--publish-log FILE] [--tick-min N] [--every S] [--max-hours H] [--once]"
m=$1
[ -z "$m" ] && { echo $usage; exit 2; }
shift
repos=(); briefs=(); fetch=0; tick=0; every=60; maxh=12; once=0; branch=""; skip='^Master'
chcmd=""; chmin=30; publog=""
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
    --tick-min) tick=$2; shift 2 ;;
    --every) every=$2; shift 2 ;;
    --max-hours) maxh=$2; shift 2 ;;
    --once) once=1; shift ;;
    *) echo "watch: unknown argument $1"; exit 2 ;;
  esac
done
dir=${MASTER_STATE_DIR:-${0:A:h}/state}; mkdir -p $dir
st=$dir/watch-$m; mkdir -p $st
pidf=$st/pid
if [ $once = 0 ]; then
  op=$(cat $pidf 2>/dev/null)
  [ -n "$op" ] && [ "$op" != $$ ] && kill -0 $op 2>/dev/null && { echo "ALREADY $op"; exit 1; }
  echo $$ > $pidf
  trap '[ "$(cat $pidf 2>/dev/null)" = $$ ] && rm -f $pidf' EXIT INT TERM HUP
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
  [ ${#out} -gt 0 ] && printf '%s\n' "${out[@]}"
  return $(( ${#out} == 0 ))
}

# the channel's new-message command: wakes only when its output differs from the last output seen
channel() {
  local o k=$st/channel h
  o=$(timeout 120 zsh -c "$chcmd" 2>/dev/null | grep -v '^[[:space:]]*$')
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
  if [ -z "$MASTER_WATCH_NO_SWEEP" ] && [ $(( now - lastsweep )) -ge 600 ]; then
    s=$(${0:A:h}/close-session.sh --sweep 2>/dev/null); lastsweep=$now
    [ -n "$s" ] && [ "$s" != "swept 0, orphans 0" ] && { echo "SWEPT $s"; exit 0; }
  fi
  [ $tick -gt 0 ] && [ $(( now - t0 )) -ge $(( tick * 60 )) ] && { echo TICK; exit 0; }
  [ $(( now - t0 )) -ge $(( maxh * 3600 )) ] && { echo TIMEOUT; exit 0; }
  sleep $every
done
