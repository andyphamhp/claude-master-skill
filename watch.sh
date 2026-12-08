#!/bin/zsh
# Created by Andy
# The silent watch (idea from master-agent's inbox watch, MIT © 2026 Quang Tran Minh): checks cheap things itself, with no model
# turn, and exits only when something changed — so a quiet project costs master nothing. Master runs it as a background job
# (Bash run_in_background); its exit wakes master, which acts on the lines, then starts it again. It replaces the 20-minute
# heartbeat cron, which cost a full model turn every time even when nothing had happened.
#
# usage: watch.sh <master> [--repo DIR]... [--briefs DIR]... [--fetch-min N] [--tick-min N] [--every S] [--max-hours H] [--once]
#   --repo DIR     a git repo to watch: new commits on its local branches (and, with --fetch-min, on origin/site-status and origin/site/*)
#   --briefs DIR   a folder whose new *.done.md files are reported
#   --fetch-min N  git fetch every N minutes (a lead with a site: the site's branches and fallback lines arrive only by fetch)
#   --tick-min N   also wake every N minutes with TICK (only while something needs a timer: a PAUSED session, a Queued row waiting
#                  for a busy machine, an unanswered lead line); left out → no timer at all
#   --every S      seconds between checks (default 60)
#   --max-hours H  wake with TIMEOUT after H hours (default 12), so a forgotten watch never runs forever
#   --once         one check, print, exit (tests; the first ever check only records the baseline)
# Prints one line per event, then exits 0:
#   COMMIT <repo> <branch> <hash> <subject>   a branch moved (the newest commit; "+n" when several)
#   SITE <line>                               a new site-status line (each one, oldest first)
#   DONE <path>                               a new done file
#   ENDED <session>                           a session master opened has ended (its slot is free)
#   SWEPT <sweep line>                        close-session.sh --sweep (run here every 10 min) closed or found something
#   TICK / TIMEOUT
# Refuses a second watch for the same master: "ALREADY <pid>", exit 1.
m=$1
[ -z "$m" ] && { echo "usage: watch.sh <master> [--repo DIR]... [--briefs DIR]... [--fetch-min N] [--tick-min N] [--every S] [--max-hours H] [--once]"; exit 2; }
shift
repos=(); briefs=(); fetch=0; tick=0; every=60; maxh=12; once=0
while [ $# -gt 0 ]; do
  case $1 in
    --repo) repos+=(${2:A}); shift 2 ;;
    --briefs) briefs+=(${2:A}); shift 2 ;;
    --fetch-min) fetch=$2; shift 2 ;;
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
refs_of() { git -C $1 for-each-ref --format='%(refname) %(objectname)' refs/heads refs/remotes/origin/site-status 'refs/remotes/origin/site/' 2>/dev/null; }

check() {
  local out=() r k old new ref h line b f n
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
          b=${ref#refs/heads/}; b=${b#refs/remotes/}
          if [ -n "$line" ]; then n=$(git -C $r rev-list --count $line..$h 2>/dev/null); n=$([ "${n:-1}" -gt 1 ] && echo " (+$((n-1)))")
          else n=" (new)"; fi
          out+=("COMMIT ${r:t} $b ${h:0:8}$n $(git -C $r log -1 --format=%s $h 2>/dev/null)")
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
  [ ${#out} -gt 0 ] && printf '%s\n' "${out[@]}"
  return $(( ${#out} == 0 ))
}

if [ $once = 1 ]; then check; exit 0; fi
t0=$(date +%s); lastfetch=0; lastsweep=$t0
while true; do
  now=$(date +%s)
  if [ $fetch -gt 0 ] && [ $(( now - lastfetch )) -ge $(( fetch * 60 )) ]; then
    for r in $repos; do timeout 60 git -C $r fetch -q origin 2>/dev/null; done; lastfetch=$now
  fi
  check && exit 0
  if [ -z "$MASTER_WATCH_NO_SWEEP" ] && [ $(( now - lastsweep )) -ge 600 ]; then
    s=$(${0:A:h}/close-session.sh --sweep 2>/dev/null); lastsweep=$now
    [ -n "$s" ] && [ "$s" != "swept 0, orphans 0" ] && { echo "SWEPT $s"; exit 0; }
  fi
  [ $tick -gt 0 ] && [ $(( now - t0 )) -ge $(( tick * 60 )) ] && { echo TICK; exit 0; }
  [ $(( now - t0 )) -ge $(( maxh * 3600 )) ] && { echo TIMEOUT; exit 0; }
  sleep $every
done
