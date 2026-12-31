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
#                      119 on 05/12, would otherwise wake it again right after every turn that commits). board-commit.sh puts
#                      "Master: " in front of every subject, so a commit master titles "Andy 09/12: …" is skipped too
#   --briefs DIR       a folder whose new *.done.md files are reported
#   --fetch-min N      git fetch every N minutes (a lead with a site: the site's fallback lines arrive only by fetch)
#   --channel-cmd CMD  the profile's new-message command (prints one line per message); run every --channel-min minutes
#                      (default 30); wakes with CHANNEL only when its output is new (08/12: Zalo went unread for 35 hours)
#   --channel-self RE  channel lines matching RE are ours (the profile's "Channel self": our sender's name) and never wake
#                      master (19/12: "CHANNEL 2 new: reaction … Phạm Hoài Anh 👍" — master's own 👍 woke master); a "0 new"
#                      header line alone is no news either
#   --publish-log FILE the metrics publish log; wakes with METRICS when its last line changes and does not say "published"
#                      (04-08/12: publishing failed 487 times in a background hook and nobody saw it for 3.5 days)
#   --publish-stale-h H  also wake once (METRICS stale …) when the publish log was not written for H hours (default 6): the
#                      background publisher itself may have died without writing a line
#   --tick-min N       also wake every N minutes with TICK (only while something needs a timer: a PAUSED session, a Queued row waiting
#                      for a busy machine, an unanswered lead line, a session in flight); left out → no timer at all
#   --every S          seconds between checks (default 60)
#   --max-hours H      wake with TIMEOUT after H hours (default 12), so a forgotten watch never runs forever
#   --once             one check, print, exit (tests; the first ever check only records the baseline)
#   --ack              (watch.sh <master> --ack) tells the running watch that what is there now is handled: it prints the present
#                      commits, done files and ended sessions as "seen <EVENT> …" lines (or "seen nothing new") and keeps running.
#                      Channel, prompt, publish and disk lines are never absorbed: they wake it as usual. No running watch →
#                      "no running watch for <master>", exit 1. An event that arrives after the ack wakes. (27/12: 25 restarts.)
#   --rebaseline       one check that records the current state as seen, prints what it absorbed as "seen <EVENT> …" lines and
#                      exits; the channel command is not run (its messages are never absorbed). Master runs it before starting the
#                      watch at the end of a turn whose events it already handled: otherwise the restarted watch wakes it again for
#                      the same commit / done file (review 08-12/12: ~96 "already handled in the previous turn" replies). A "seen"
#                      line master had not handled yet is still news: handle it in that turn.
# Prints one line per event, then exits 0:
#   COMMIT <repo> <branch> <hash> [(+n)] <subject>   the main branch moved (newest commit not skipped)
#   SITE <line>                                       a new site-status line (each one, oldest first)
#   DONE <path>                                       a new done file
#   ENDED <session>                                   a session THIS master opened (state/session-masters.log) has ended; other masters' never
#   NOT STARTED <session>                             a session THIS master opened has written no transcript $MASTER_START_GRACE_MIN (5)
#                      minutes after it was opened: it sits dead (a startup question), once per opening
#   PROMPT <session> <question>                       a session THIS master opened sits on a permission prompt ("Do you want to
#                      proceed?" …, the folder-trust or held-message dialog): once per prompt (a new one, or the same one after it cleared and came back, wakes again)
#                      One that says Claude Code will block it by itself wakes only when it still stands after 3 minutes (31/12)
#                      The line ends "do not press Esc or answer; ask Andy in your own chat" (30/12: an Esc was read as Andy's no)
#   CHANNEL <n> new: <first line>                     new messages on the project's channel
#   METRICS <last log line>                           the metrics publish failed (or: METRICS stale …, the log is not written any more)
#   CHANNEL-ERROR rc=<n> <first stderr line>          the channel command itself fails (once per distinct failure)
#   DISK <free> GB free on <path>                     free space on the volume of $TMPDIR or of a --repo fell under
#                      $MASTER_DISK_MIN_GB (default 10): once per crossing, again only after it was 2 GB over (19/12: ENOSPC)
#   SWEPT closed: <sessions> | SWEPT suspect: <pid age cwd>[; …]   close-session.sh --sweep (run here every 10 min) closed a session
#                      of this master's, or lists a suspect process under one of this watch's --repo / --briefs dirs (new list only)
#   MEMORY <numbers>   the Mac runs short of memory (free, swap, pressure): once per crossing, like DISK; or a line of the memory
#                      guard: a job it stopped, a process that is not ours and grows (mem-guard.py, 31/12: kernel panic)
#   HEAVY-STUCK <heavy.sh --status>; <n> waiting, …   every heavy slot is held, a job waits, no job started or ended for
#                      $MASTER_HEAVY_STUCK_MIN (20) minutes and the holders use under $MASTER_HEAVY_IDLE_CPU (10) % CPU: once per stall
#   HEAVY-IDLE slot-<n> <item> "<label>" …   one slot's job has used next to no CPU for $MASTER_HEAVY_LEND_MIN (5) minutes while another
#                      job waits or runs on loan in its slot: once per job (heavy.sh LENDING)
#   DAILY <date>: the day's cloud-test report is due (21:00, also when nothing ran; a missed one comes at the next start, once;
#     not by --rebaseline), only for a repo whose gate map has a "# cloud:" line
#   TIDY <date> | TIDY disk <n> GB free                tidy.sh is due: once a day from 08:00 (not on the first day), and at once when the
#                      free space falls under $MASTER_TIDY_FREE_GB (30), once per crossing like DISK; not by --rebaseline
#   TICK / TIMEOUT
# In the loop (not --once / --rebaseline), a wake with a rare event (NOT STARTED, PROMPT, SWEPT, CHANNEL-ERROR, METRICS, DISK, MEMORY, HEAVY-STUCK, HEAVY-IDLE, DAILY, TIDY, TIMEOUT) ends with one
# more line, "see ~/.claude/skills/master/ref/watch.md §<EVENT> …": what to do for it lives there, not in SKILL.md.
# Refuses a second watch for the same master: "ALREADY <pid>", exit 1. A pid file left by a dead watch (older than the last boot,
# pid now another program, or a watch whose parent died: ppid 1, which is killed) never blocks a new one.
usage="usage: watch.sh <master> [--repo DIR]... [--branch B] [--skip RE] [--briefs DIR]... [--fetch-min N] [--channel-cmd CMD] [--channel-self RE] [--channel-min N] [--publish-log FILE] [--tick-min N] [--every S] [--max-hours H] [--once | --rebaseline]"
m=$1
[ -z "$m" ] && { echo $usage; exit 2; }
shift
repos=(); briefs=(); fetch=0; tick=0; every=60; maxh=12; once=0; rebase=0; ack=0; branch=""; skip='^Master'
chcmd=""; chself=""; chmin=30; publog=""; pubstale=6
while [ $# -gt 0 ]; do
  case $1 in
    --repo) [ $# -ge 2 ] || { echo $usage; exit 2; }; repos+=(${2:A}); shift 2 ;;
    --branch) [ $# -ge 2 ] || { echo $usage; exit 2; }; branch=$2; shift 2 ;;
    --skip) [ $# -ge 2 ] || { echo $usage; exit 2; }; skip=$2; shift 2 ;;
    --briefs) [ $# -ge 2 ] || { echo $usage; exit 2; }; briefs+=(${2:A}); shift 2 ;;
    --fetch-min) [ $# -ge 2 ] || { echo $usage; exit 2; }; fetch=$2; shift 2 ;;
    --channel-cmd) [ $# -ge 2 ] || { echo $usage; exit 2; }; chcmd=$2; shift 2 ;;
    --channel-self) [ $# -ge 2 ] || { echo $usage; exit 2; }; chself=$2; shift 2 ;;
    --channel-min) [ $# -ge 2 ] || { echo $usage; exit 2; }; chmin=$2; shift 2 ;;
    --publish-log) [ $# -ge 2 ] || { echo $usage; exit 2; }; publog=${2:A}; shift 2 ;;
    --publish-stale-h) [ $# -ge 2 ] || { echo $usage; exit 2; }; pubstale=$2; shift 2 ;;
    --tick-min) [ $# -ge 2 ] || { echo $usage; exit 2; }; tick=$2; shift 2 ;;
    --every) [ $# -ge 2 ] || { echo $usage; exit 2; }; every=$2; shift 2 ;;
    --max-hours) [ $# -ge 2 ] || { echo $usage; exit 2; }; maxh=$2; shift 2 ;;
    --once) once=1; shift ;;
    --rebaseline) once=1; rebase=1; shift ;;
    --ack) ack=1; shift ;;
    *) echo "watch: unknown argument $1"; exit 2 ;;
  esac
done
skill=${0:A:h}   # inside a zsh function $0 is the function's name
dir=${MASTER_STATE_DIR:-${0:A:h}/state}; mkdir -p $dir
source ${0:A:h}/perf-event.sh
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
# --ack: the running watch takes the present commits, done files and ended sessions as seen and goes on. The watch does the
# reading itself (it knows its repos, and no second process touches its state); USR1 only cuts its sleep short. The `ackable`
# file holds the pid of a watch that traps USR1: an older watch.sh would die of it.
if [ $ack = 1 ]; then
  op=$(cat $pidf 2>/dev/null)
  none() { rm -f $st/ack-request $st/ack-done; echo "no running watch for $m${1:+ ($1)}"; exit 1; }
  [ -n "$op" ] && kill -0 $op 2>/dev/null && ! older_than_boot $pidf && ps -o command= -p $op 2>/dev/null | grep -qE "watch\.sh $m( |\$)" || none
  [ "$(cat $st/ackable 2>/dev/null)" = $op ] || none "watch $op is from an older watch.sh: use --rebaseline"
  rm -f $st/ack-done; : > $st/ack-request
  for i in {1..${MASTER_ACK_WAIT:-180}}; do
    kill -USR1 $op 2>/dev/null
    for j in {1..10}; do [ -f $st/ack-done ] && break 2; sleep 0.1; done
    kill -0 $op 2>/dev/null || break
  done
  [ -f $st/ack-done ] || none "it ended or did not answer: read its output"
  if [ -s $st/ack-done ]; then sed 's/^/seen /' $st/ack-done; else echo "seen nothing new"; fi
  rm -f $st/ack-done; exit 0
fi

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
  trap '[ -n "$slp" ] && kill $slp 2>/dev/null' USR1   # --ack
  rm -f $st/ack-request $st/ack-done; echo $$ > $st/ackable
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

# the screen's text for a live screen session: the last permission prompt on it, as "<one-line question>\t<hash>"; nothing when none
# (a session not in screen, or one with no screen, is skipped silently)
screen_prompt() {
  local sc=${MASTER_SCREEN:-screen} id hc txt q i
  id=$($sc -ls 2>/dev/null | awk -v n="$1" '{i=index($1,"."); if (i && substr($1,i+1)==n) {print $1; exit}}')
  [ -z "$id" ] && return 1
  hc=$st/hardcopy-$1; rm -f $hc
  timeout 5 $sc -S $id -p 0 -X hardcopy $hc >/dev/null 2>&1 </dev/null
  for i in {1..10}; do [ -s $hc ] && break; sleep 0.2; done
  [ -f $hc ] || return 1
  txt=$(LC_ALL=C tr -d '\000' < $hc | LC_ALL=C grep -v '^[[:space:]]*$' | tail -12); rm -f $hc
  # only a real, active prompt: a busy session ("esc to interrupt") is never one, and the question must sit in the bottom block
  # with its "1. Yes" menu right below it (the phrase alone can be tool output)
  print -r -- "$txt" | LC_ALL=C grep -qiE 'esc to interrupt' && return 1
  # two unnumbered dialogs (adapted from master-agent #27, MIT © 2026 Quang Tran Minh): the folder-trust question ("No, exit" /
  # "Yes, I trust this folder"; Enter picks "No, exit" and the session dies) and a held cross-session message ("Deny" / "Deliver"):
  # (screen 4.00 draws the "❯ " pointer as "o" + a no-break space) only as two option lines right after each other, with no idle input box or footer below them (else it is quoted old output)
  dialog2() {
    local a b n
    n=$(print -r -- "$txt" | LC_ALL=C grep -nE "^(o[^[:alnum:]])?[^[:alnum:]]*([0-9]+\\. )?($1|$2)([^[:alnum:]]|\$)" | tail -2 | LC_ALL=C cut -d: -f1 | tr '\n' ' ')
    read a b <<< "$n"; [ -n "$b" ] && [ $(( b - a )) -eq 1 ] || return 1
    print -r -- "$txt" | LC_ALL=C sed -n "$a,${b}p" | LC_ALL=C grep -qE "$1" && print -r -- "$txt" | LC_ALL=C sed -n "$a,${b}p" | LC_ALL=C grep -qE "$2" || return 1
    print -r -- "$txt" | LC_ALL=C sed -n "$(( b + 1 )),\$p" | LC_ALL=C grep -qE "$(printf 'for shortcuts|^(o([^[:alnum:]]|$)|> |\342\235\257)')" && return 1
    return 0
  }
  if dialog2 'No, exit' 'Yes, I trust this folder'; then printf '%s\t%s\n' "folder-trust dialog (Yes, I trust this folder / No, exit)" trust; return 0; fi
  if dialog2 'Deny' 'Deliver'; then printf '%s\t%s\n' "held message dialog (Deny / Deliver)" held; return 0; fi
  q=$(print -r -- "$txt" | LC_ALL=C grep -nE '(^|[^[:alnum:]])1\. Yes' | tail -1)
  [ -z "$q" ] && return 1
  i=$(( ${q%%:*} - 1 ))
  # the question line is the one above the menu (a long command may sit between, so look up to 3 lines above for the phrase)
  q=$(print -r -- "$txt" | sed -n "$(( i > 3 ? i - 3 : 1 )),${i}p" | LC_ALL=C grep -E 'Do you want to|Would you like to' | tail -1)
  [ -z "$q" ] && return 1
  # an idle session (its input box or "? for shortcuts" footer below the menu) only quotes a menu in old output
  # (screen 4.00 writes one byte per character: the input line's "❯ " is "o" + a no-break space; a menu line "N. …" is never an input line)
  print -r -- "$txt" | sed -n "$(( i + 2 )),\$p" | LC_ALL=C grep -vE '[0-9]\. ' | LC_ALL=C grep -qE "$(printf 'for shortcuts|^(o([^[:alnum:]]|$)|> |\342\235\257)')" && return 1
  # the key covers the question and the lines above the menu (the command asked about) without the countdown of a prompt that
  # blocks itself (Claude Code 2.1.3xx, about two minutes): that one moves and may wrap. Such a prompt's key starts with "self-".
  local self="" key count='Claude\s+Code\s+will\s+automatically\s+block\s+this\s+request\s+in\s[^,]{1,40},\s+to\s+avoid\s+holding\s+up\s+an\s+unattended\s+session'
  print -r -- "$txt" | LC_ALL=C perl -0777 -ne "exit(!/$count/)" && self=self-
  key=$(print -r -- "$txt" | sed -n "1,${i}p" | LC_ALL=C perl -0777 -pe "s/$count//" | LC_ALL=C grep '[^[:space:]]' | tail -4 | LC_ALL=C tr -s ' \t\r' ' ' | shasum | cut -c1-16)
  printf '%s\t%s\n' "$(print -r -- "$q" | LC_ALL=C sed 's/[^[:print:]]//g' | tr -s ' \t' ' ' | sed 's/^ *//' | cut -c1-120)" "$self$key"
}

# A session open-session.sh called "opened" that writes no transcript sits dead (30/12: 2 h 14 min at the folder-trust question, the
# watch silent). 99 % of 840 real openings had one within 89 s (04-30/12) → after $MASTER_START_GRACE_MIN (default 5) minutes it is
# NOT STARTED. A transcript counts when it is newer than the launcher and names the session itself (customTitle / agentName).
not_started() {  # <name> → true: report it now (once per opening; a settled opening is never looked up again)
  local l=$dir/launch-$1.sh k=$st/start-$1 at cfg
  [ -f $l ] || return 1
  at=$(stat -f %m $l)
  [[ "$(cat $k 2>/dev/null)" == "$at "* ]] && return 1
  cfg=$(sed -n 's/^export CLAUDE_CONFIG_DIR=//p' $l | tail -1); cfg=${(Q)cfg}
  if find ${cfg:-$HOME/.claude}/projects -mindepth 2 -maxdepth 2 -name '*.jsonl' -newer $l -exec grep -qE "\"(customTitle|agentName)\":\"$1\"" {} \; -print 2>/dev/null | grep -q .; then
    echo "$at started" > $k; return 1
  fi
  [ $(( $(date +%s) - at )) -ge $(( ${MASTER_START_GRACE_MIN:-5} * 60 )) ] || return 1
  echo "$at reported" > $k
}

# One slot whose job only waits (31/12: 89 min beside a slot that worked, so HEAVY-STUCK said nothing). One line per slot in reply.
heavy_idle() {
  local h=$dir/heavy s p f lim who w=(); reply=()
  lend_min || return 1; lim=$REPLY
  for f in $h/wait-*(N); do
    [[ $(ps -o command= -p ${f##*-} 2>/dev/null) == *heavy.sh* ]] && w+=("$(awk -F'\t' '{print $1 " \"" $2 "\""}' $f 2>/dev/null)")
  done
  for s in $h/slot-*(N/); do
    [ -d $s/lent ] || [ ${#w} -gt 0 ] || continue
    idle_min $s && [ $REPLY -ge $lim ] || continue
    p=$(cat $s/pid 2>/dev/null); [ "$(cat $st/heavy-idle-${s:t} 2>/dev/null)" = "$p" ] && continue
    echo $p > $st/heavy-idle-${s:t}
    if [ -d $s/lent ]; then who="lent to $(cat $s/lent/item 2>/dev/null) \"${$(cat $s/lent/label 2>/dev/null):0:60}\""; else who="not lent"; fi
    [ ${#w} -gt 0 ] && who+="; waiting: ${(j:, :)w}"
    reply+=("HEAVY-IDLE ${s:t} $(cat $s/item 2>/dev/null) \"${$(cat $s/label 2>/dev/null):0:60}\" (pid $p): next to no CPU for $REPLY min; $who")
  done
  [ ${#reply} -gt 0 ]
}

# Every heavy slot held, somebody waiting, and nothing moves (30/12 04:19-05:38: "2/2" looked like work for 79 min). A start or an
# end rewrites a slot dir, so the newest slot / nested dir is the last one. CPU = the holders' processes, their groups and children.
heavy_stuck() {
  local h=$dir/heavy st_line w=0 f d newest=0 t now idle pids=() groups=() cpu sim=0
  # a mark left by kill -9 or a reboot (its pid now nothing, or another program) is no waiter: removed
  for f in $h/wait-*(N); do
    if [[ $(ps -o command= -p ${f##*-} 2>/dev/null) == *heavy.sh* ]]; then (( w += 1 )); else rm -f $f; fi
  done
  (( w )) || return 1
  st_line=$($skill/heavy.sh --status 2>/dev/null)
  [[ $st_line =~ '^heavy ([0-9]+)/([0-9]+)' ]] && (( match[1] >= match[2] )) || return 1
  now=$(date +%s)
  for d in $h/slot-*(N/) $h/slot-*/**/*(N/); do
    t=$(stat -f %m $d 2>/dev/null); (( t > newest )) && newest=$t
    [ -f $d/pid ] && pids+=($(<$d/pid)); [ -f $d/pgid ] && groups+=($(<$d/pgid))
  done
  idle=$(( (now - newest) / 60 ))
  (( newest && idle >= ${MASTER_HEAVY_STUCK_MIN:-20} )) || return 1
  # simulator apps and test runners are children of launchd_sim, not of xcodebuild: counted while an xcodebuild test holds its lock
  [ -d $h/xcode-lock ] && sim=1
  cpu=$(LC_ALL=C ps -A -o pid=,ppid=,pgid=,%cpu=,command= | LC_ALL=C awk -v P="$pids" -v G="$groups" -v S=$sim '
    S && $5 ~ /(^|\/)launchd_sim$/ { in_[$1] = 1 }
    BEGIN { n = split(P, a, " "); for (i = 1; i <= n; i++) p[a[i]] = 1; n = split(G, b, " "); for (i = 1; i <= n; i++) g[b[i]] = 1 }
    { pp[$1] = $2; c[$1] = $4; if ($1 in p || $3 in g) in_[$1] = 1 }
    END { do { more = 0; for (i in pp) if (!(i in in_) && pp[i] in in_) { in_[i] = 1; more = 1 } } while (more)
          for (i in in_) s += c[i]; printf "%d", s }')
  (( cpu < ${MASTER_HEAVY_IDLE_CPU:-10} )) || return 1
  [ "$(cat $st/heavy-stuck 2>/dev/null)" = $newest ] && return 1
  echo $newest > $st/heavy-stuck
  REPLY="HEAVY-STUCK $st_line; $w waiting, no job started or ended for $idle min, holders $cpu% CPU"
}

# the latest day whose report is due and was not given yet, once over all masters (mkdir is the lock); first use before 21:00
# only remembers yesterday, so switching this on does not report a day that had no cloud runs to speak of
daily() {
  local r on= now due h k=$dir/daily
  for r in $repos; do grep -q '^# cloud:' $r/.claude/master/gate-map.tsv 2>/dev/null && on=1; done
  [ -n "$on" ] || return 1
  now=${MASTER_WATCH_NOW:-$(date '+%F %H')}; due=${now% *}; h=${now#* }
  (( 10#$h < 21 )) && due=$(date -j -v-1d -f %F $due +%F)
  if [ ! -d $k ]; then
    mkdir -p $k
    (( 10#$h < 21 )) && { mkdir -p $k/$due; return 1; }
  fi
  mkdir $k/$due 2>/dev/null || return 1
  REPLY="DAILY $due"
}

# $1 = free KB. The day's TIDY, or the disk's; a disk one counts for the day too
tidy_due() {
  local now=${MASTER_WATCH_NOW:-$(date '+%F %H')} min=$(( ${MASTER_TIDY_FREE_GB:-30} * 1048576 )) dk=$st/tidy-disk dy=$st/tidy-day
  local day=${now% *}
  [ -f $dy ] || echo $day > $dy
  if [[ $1 == <-> ]] && (( $1 < min )); then
    [ "$(cat $dk 2>/dev/null)" = low ] || { echo low > $dk; echo $day > $dy; REPLY="TIDY disk $(( $1 / 1048576 )) GB free"; return 0; }
  elif [[ $1 == <-> ]] && (( $1 >= min + 2097152 )); then echo ok > $dk; fi
  (( 10#${now#* } >= 8 )) && [ "$(<$dy)" != $day ] || return 1
  echo $day > $dy; REPLY="TIDY $day"
}

check() {
  local out=() p r k old new ref h line f n subjects shown
  [ $rebase = 0 ] && daily && out+=($REPLY)
  # a watch that was not running for a long while (its state is not rewritten any more) starts again from a fresh baseline:
  # what happened while nobody watched is not an event of this run
  # (no last-check file = state left by an older watch.sh: its `live` list holds sessions of every master, so it is stale too)
  if [ ! -f $st/last-check ] || [ $(( $(date +%s) - $(stat -f %m $st/last-check 2>/dev/null || echo 0) )) -ge ${MASTER_WATCH_STALE_S:-7200} ]; then
    rm -f $st/refs-*(N) $st/done-*(N) $st/live $st/suspects
  fi
  touch $st/last-check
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
  # sessions THIS master opened (windows.log joined with session-masters.log; a session with no master record, from before
  # 09/12, belongs to nobody) that no longer run claude
  k=$st/live
  new=""
  if [ -f $dir/windows.log ]; then
    while read wid tty sname; do
      grep -qxF "$sname $m" $dir/session-masters.log 2>/dev/null || continue
      ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -qE "claude -n $sname( |\$)" || continue
      new+="$sname"$'\n'
      not_started $sname && out+=("NOT STARTED $sname")
      [ $wid = screen ] || continue
      p=$(screen_prompt $sname)
      if [ -n "$p" ]; then
        [ -f $st/prompt-$sname.miss ] && [ "$(cut -d' ' -f2 $st/wait-$sname 2>/dev/null)" != "${${p#*$'\t'}#self-}" ] && rm -f $st/wait-$sname   # another one after a break
        rm -f $st/prompt-$sname.miss
        [ -f $st/asked-$sname ] || { date +%s > $st/asked-$sname; perf_event prompt $sname; }   # never the question: it quotes a command
        p=("${p%$'\t'*}" "${p#*$'\t'}")
        [ "$(cat $st/prompt-$sname 2>/dev/null)" = "${p[2]#self-}" ] && continue   # said already
        if [[ $p[2] == self-* ]]; then   # it blocks itself: only one that stands, or a row of them without a break, for 3 minutes
          w=$(cut -d' ' -f1 $st/wait-$sname 2>/dev/null); w=${w:-$(date +%s)}
          echo "$w ${p[2]#self-}" > $st/wait-$sname
          [ $(( $(date +%s) - w )) -lt ${MASTER_PROMPT_WAIT_S:-180} ] && continue
          echo "$(date +%s) ${p[2]#self-}" > $st/wait-$sname   # the next one has its own 3 minutes
        fi
        out+=("PROMPT $sname $p[1] · do not press Esc or answer; ask Andy in your own chat"); echo "${p[2]#self-}" > $st/prompt-$sname
      elif [ -f $st/prompt-$sname.miss ]; then   # absent on two checks in a row: cleared (timed to the first of the two)
        [ -f $st/asked-$sname ] && perf_event prompt-cleared $sname "$(( $(cat $st/prompt-$sname.miss) - $(cat $st/asked-$sname) ))s"
        rm -f $st/prompt-$sname $st/prompt-$sname.miss $st/asked-$sname $st/wait-$sname
      elif [ -f $st/asked-$sname ] || [ -f $st/prompt-$sname ]; then date +%s > $st/prompt-$sname.miss; fi   # one blip (a redraw, a failed hardcopy) is not a clear
    done < $dir/windows.log
  fi
  new=$(echo -n "$new" | sort)
  for f in $st/prompt-*(N); do [[ $'\n'$new$'\n' == *$'\n'${${f:t:s/prompt-/}%.miss}$'\n'* ]] || rm -f $f; done
  for f in $st/wait-*(N); do [[ $'\n'$new$'\n' == *$'\n'${f:t:s/wait-/}$'\n'* ]] || rm -f $f; done
  for f in $st/asked-*(N); do   # a session that ended while asking
    [[ $'\n'$new$'\n' == *$'\n'${f:t:s/asked-/}$'\n'* ]] || { perf_event prompt-cleared ${f:t:s/asked-/} "$(( $(date +%s) - $(cat $f) ))s ended"; rm -f $f; }
  done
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
  # free disk: the lowest of $TMPDIR's volume and each repo's; one DISK line when it falls under the floor, none while it stays there;
  # back to "ok" only 2 GB over the floor (a build wobbling around 10 GB must not wake master each time)
  local mn="" kb min=$(( ${MASTER_DISK_MIN_GB:-10} * 1048576 )) dk=$st/disk
  for p in ${TMPDIR:-/tmp} $repos; do
    kb=$(df -k $p 2>/dev/null | awk 'NR==2 {print $4}'); [[ $kb == <-> ]] || continue
    { [ -z "$mn" ] || [ $kb -lt ${mn%% *} ]; } && mn="$kb $p"
  done
  if [ -n "$mn" ] && [ ${mn%% *} -lt $min ]; then
    [ "$(cat $dk 2>/dev/null)" = low ] || out+=("DISK $(( ${mn%% *} / 1048576 )) GB free on ${mn#* }"); echo low > $dk
  elif [ -n "$mn" ] && [ ${mn%% *} -ge $(( min + 2097152 )) ]; then echo ok > $dk; fi
  [ $rebase = 0 ] && tidy_due ${mn%% *} && out+=("$REPLY")
  heavy_stuck && out+=("$REPLY")
  heavy_idle && out+=($reply)
  # memory: "low" once until it is "ok" again ("mid" lies between, so a value at the limit does not wake master each minute)
  local mem=$(/usr/bin/python3 $skill/mem-guard.py machine 2>/dev/null) mk=$st/memory
  case $mem in
    low$'\t'*) [ "$(cat $mk 2>/dev/null)" = low ] || out+=("MEMORY low: ${mem#*$'\t'}"); echo low > $mk ;;
    ok$'\t'*) echo ok > $mk ;;
  esac
  local ma=$dir/heavy/mem-alerts mn_=0 seen_=$(cat $st/mem-alerts 2>/dev/null)
  [ -f $ma ] && mn_=$(wc -l < $ma | tr -d ' ')
  if [[ $seen_ == <-> ]] && [ $mn_ -gt $seen_ ]; then
    out+=(${(f)"$(tail -n +$(( seen_ + 1 )) $ma | awk -F'\t' '{ print "MEMORY " $2 }')"})
  fi
  echo $mn_ > $st/mem-alerts       # the first check only notes where the file stands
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
  o=$(echo "$raw" | grep -v -E '^[[:space:]]*(0 new([[:space:]].*)?)?$')
  [ -n "$chself" ] && o=$(print -r -- "$o" | grep -v -E -- "$chself")
  [ -z "$o" ] && return 1
  h=$(echo "$o" | shasum | cut -c1-16)
  [ "$h" = "$(cat $k 2>/dev/null)" ] && return 1
  echo $h > $k
  echo "CHANNEL $(echo "$o" | wc -l | tr -d ' ') new: $(echo "$o" | head -1 | cut -c1-120)"
}

# print a wake's lines; a rare event adds the pointer to its section of ref/watch.md
emit() {
  print -r -- "$1"
  local evs=(${(u)${(f)"$(print -r -- "$1" | awk '$1 ~ /^(HEAVY-IDLE|PROMPT|SWEPT|CHANNEL-ERROR|METRICS|DISK|MEMORY|TIMEOUT|HEAVY-STUCK|DAILY|TIDY)$/ {print "§" $1} $1 == "NOT" && $2 == "STARTED" {print "§NOT-STARTED"}')"}})
  [ ${#evs} -gt 0 ] && echo "see ${MASTER_SKILL_REF:-~/.claude/skills/master/ref}/watch.md ${(j: :)evs}"
  return 0
}
if [ $rebase = 1 ]; then o=$(check); [ -n "$o" ] && print -r -- "$o" | sed 's/^/seen /'; exit 0; fi
if [ $once = 1 ]; then check; [ -n "$chcmd" ] && channel; exit 0; fi
t0=$(date +%s); lastfetch=0; lastsweep=$t0; lastchan=0
while true; do
  now=$(date +%s)
  if [ $fetch -gt 0 ] && [ $(( now - lastfetch )) -ge $(( fetch * 60 )) ]; then
    for r in $repos; do timeout 60 git -C $r fetch -q origin 2>/dev/null; done; lastfetch=$now
  fi
  o=$(check)
  if [ -f $st/ack-request ]; then
    # sent before or during that check: read once more, so everything that was there when it was sent is in
    o="$o"$'\n'"$(check)"
    print -r -- "$o" | grep -E '^(COMMIT|DONE|ENDED) ' > $st/ack-new
    o=$(print -r -- "$o" | grep -vE '^(COMMIT|DONE|ENDED) ' | grep .)
    rm -f $st/ack-request; mv $st/ack-new $st/ack-done
  fi
  [ -n "$o" ] && { emit "$o"; exit 0; }
  if [ -n "$chcmd" ] && [ $(( now - lastchan )) -ge $(( chmin * 60 )) ]; then lastchan=$now; o=$(channel) && { emit "$o"; exit 0; }; fi
  if [ -z "$MASTER_WATCH_NO_SWEEP" ] && [ $(( now - lastsweep )) -ge ${MASTER_SWEEP_EVERY:-600} ]; then
    rm -f $dir/sweep-closed-$m
    s=$(${=MASTER_SWEEP_CMD:-${0:A:h}/close-session.sh --sweep --master $m} 2>/dev/null); lastsweep=$now
    echo "$s" > $st/last-sweep
    # the sweep is machine-wide: wake only for what belongs to this master: a session of its own that the sweep closed, or a
    # suspect process (pid, age, cwd / command) under one of its --repo / --briefs dirs; the suspect list must differ from the last one
    closed=$(awk -v m=$m '$2==m {print $1}' $dir/sweep-closed-$m 2>/dev/null | tr '\n' ' ')
    mine=()
    for ent in ${(s:; :)${${s#*suspects * \(}%\)}}; do
      [[ $s == *"suspects "* ]] || break
      for d in $repos $briefs; do
        # a path under the dir, or a Claude scratchpad of a session started in it (/private/tmp/claude-<uid>/<dir with / and . as ->/…)
        [[ " $ent " == *" $d"(/*|\ *) || $ent == */claude-*/${d//[\/.]/-}/* ]] && { mine+=($ent); break; }
      done
    done
    sig=$(printf '%s\n' $mine | awk 'NF {print $1}' | sort | tr '\n' ' ')
    last=$(cat $st/suspects 2>/dev/null)
    echo "$sig" > $st/suspects
    o=""
    [ -n "$closed" ] && o="SWEPT closed: ${closed% }"
    # what the sweep stopped or left running in the worktrees of the sessions it closed (close-session.sh leftovers)
    left=$(print -r -- "$s" | grep -E '^(stopped headless Chrome|left running in) ')
    [ -n "$left" ] && o="${o:-SWEPT leftovers:}"$'\n'$left   # also for a closed session with no master record
    [ -n "$sig" ] && [ "$sig" != "$last" ] && o+="${o:+$'\n'}SWEPT suspect: ${(j:; :)mine}"
    [ -n "$o" ] && { emit "$o"; exit 0; }
  fi
  [ $tick -gt 0 ] && [ $(( now - t0 )) -ge $(( tick * 60 )) ] && { echo TICK; exit 0; }
  [ $(( now - t0 )) -ge $(( maxh * 3600 )) ] && { emit TIMEOUT; exit 0; }
  sleep $every & slp=$!   # waited for, so a signal ends the watch at once
  wait $slp; slp=""
done
