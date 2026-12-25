#!/bin/zsh
# Created by Andy
# Master checkpoint (Andy 04/12: "cần có một cơ chế update memory bank, context rồi clean để tránh bị tràn context, dẫn tới việc
# nhầm lẫn cần tôi cấp quyền như 5 tiếng trước, ngoài ra giúp tiết kiệm token").
# usage: checkpoint.sh tick <master>   count one heartbeat; prints "checkpoint due (<why>) → read …/ref/checkpoint.md" or "ok <n>"
#        checkpoint.sh path <master>   prints the checkpoint file path
#        checkpoint.sh done <master>   checks the checkpoint file just written; prints "checkpoint ok" (resets the count) or the problems
#        checkpoint.sh done <master> site   the same for a SITE master, plus: a "## Lead's tasks" section (one "- <item> P<n> brief <path> …"
#                                      line per task) and the site board file (Sessions + Queued tables) must exist
#        checkpoint.sh done <master> [site] --andy <file>   also: every standing word is found word for word in Andy's source file
#        checkpoint.sh board <master>  prints the site board path (a site master's own queue; it never edits the lead's board)
# State: $MASTER_STATE_DIR (default state/ next to this script): checkpoint-<master>.md, checkpoint-<master>.count, site-board-<master>.md.
cmd=$1; m=$2; role=""; andy=""
usage="usage: checkpoint.sh tick|path|board <master> | done <master> [site] [--andy <file>]"
[ -z "$cmd" ] || [ -z "$m" ] && { echo $usage; exit 2; }
shift 2
while [ $# -gt 0 ]; do
  case $1 in
    site) role=site; shift ;;
    --andy) andy=$2; [ -f "$andy" ] || { echo "no Andy source file $andy"; exit 2; }; shift 2 ;;
    *) echo $usage; exit 2 ;;
  esac
done
dir=${MASTER_STATE_DIR:-${0:A:h}/state}; mkdir -p $dir
file=$dir/checkpoint-$m.md; count=$dir/checkpoint-$m.count; board=$dir/site-board-$m.md
every=${MASTER_CHECKPOINT_EVERY:-6}; hours=${MASTER_CHECKPOINT_HOURS:-2}
age_min() { [ -f $1 ] && echo $(( ($(date +%s) - $(stat -f %m $1)) / 60 )) || echo 99999; }
case $cmd in
  path) echo $file ;;
  board) echo $board ;;
  tick)
    c=$(cat $count 2>/dev/null); [[ $c == <-> ]] || c=0   # a corrupt count file must not break every tick
    n=$(( c + 1 )); echo $n > $count
    a=$(age_min $file)
    # a due checkpoint names the file that holds the procedure (it left SKILL.md's core)
    ref="→ read ~/.claude/skills/master/ref/checkpoint.md"
    if [ ! -f $file ]; then echo "checkpoint due (no checkpoint yet) $ref"
    elif [ $n -ge $every ]; then echo "checkpoint due ($n heartbeats) $ref"
    elif [ $a -ge $((hours*60)) ]; then echo "checkpoint due (last one ${a} min ago) $ref"
    else echo "ok $n"; fi ;;
  done)
    p=()
    [ -f $file ] || { echo "no checkpoint file $file"; exit 1; }
    [ $(age_min $file) -le 10 ] || p+=("checkpoint not written in the last 10 min")
    for h in "## In flight" "## Queued" "## Waiting for Andy" "## Andy's standing words" "## Promises to Andy" "## Resume"; do
      grep -q "^$h" $file || p+=("missing section: $h")
    done
    # Every standing word is Andy's own, quoted, with the time it was said: no rule may come from a summary or from memory.
    bad=$(awk '/^## /{s=($0 ~ /^## Andy.s standing words/)} s && /^- / && !/^- [0-9][0-9]\/[0-9][0-9] [0-9][0-9]:[0-9][0-9] "/' $file | head -3)
    [ -n "$bad" ] && p+=("standing words must read: - DD/MM HH:MM \"verbatim\" … — not: ${bad//$'\n'/ | }")
    # "Waiting for Andy" holds only items Andy's own words or the skill's fixed list made his (08/12: checkpoint-schuco-6e listed
    # "his checks (QR camera scan…)" with neither, and master kept waiting on them)
    badw=$(awk '/^## /{s=($0 ~ /^## Waiting for Andy/)} s && /^- / && !/^- (none|[0-9][0-9]\/[0-9][0-9] [0-9][0-9]:[0-9][0-9] ")/ && !/\(fixed list: / && !/[0-9][0-9]\/[0-9][0-9] [0-9][0-9]:[0-9][0-9] "/' $file | head -3)
    [ -n "$badw" ] && p+=("waiting for Andy needs his words (DD/MM HH:MM \"…\") or (fixed list: …) — not: ${badw//$'\n'/ | }")
    # every standing word must be in Andy's source file word for word (a summary can invent one: 04/12 "money waits for Andy")
    if [ -n "$andy" ]; then
      src=$(tr -s '[:space:]' ' ' < $andy)
      while IFS= read -r q; do
        [ -z "$q" ] && continue
        [[ $src == *"$q"* ]] || p+=("standing word not in ${andy:t}: \"${q:0:60}\"")
      done < <(awk '/^## /{s=($0 ~ /^## Andy.s standing words/)} s && /^- [0-9]/' $file | sed -E 's/^- [0-9\/]+ [0-9:]+ "//; s/"[^"]*$//' | tr -s ' \t' ' ')
    fi
    # A site master's queue must live in files, never only in its context (05-06/12: Mac 2's queued briefs lived only in its scratchpad).
    if [ "$role" = site ]; then
      grep -q "^## Lead's tasks" $file || p+=("missing section: ## Lead's tasks")
      badt=$(awk '/^## /{s=($0 ~ /^## Lead.s tasks/)} s && /^- / && !/^- (none|[A-Za-z0-9_-]+ P[0-9] .*brief [^ ]+)/' $file | head -3)
      [ -n "$badt" ] && p+=("lead's tasks must read: - <item> P<n> brief <path> … — not: ${badt//$'\n'/ | }")
      if [ -f $board ]; then
        for h in "## Sessions" "## Queued"; do grep -q "^$h" $board || p+=("site board missing table: $h"); done
      else p+=("no site board $board"); fi
    fi
    [ $(wc -l < $file) -le ${MASTER_CHECKPOINT_MAX_LINES:-80} ] || p+=("longer than ${MASTER_CHECKPOINT_MAX_LINES:-80} lines")
    # remember which claude process is this master, so the SessionStart "compact" hook (on-compact.sh) can feed the checkpoint back
    if [ ${#p} -eq 0 ]; then echo 0 > $count; [ -n "$CLAUDE_PID" ] && echo $CLAUDE_PID > $dir/master-pid-$m; echo "checkpoint ok"; ${0:A:h}/perf-report.sh --line 2>/dev/null; else printf '%s\n' "${p[@]}"; exit 1; fi ;;
  *) echo $usage; exit 2 ;;
esac
