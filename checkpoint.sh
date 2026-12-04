#!/bin/zsh
# Created by Andy
# Master checkpoint (Andy 04/12: "cần có một cơ chế update memory bank, context rồi clean để tránh bị tràn context, dẫn tới việc
# nhầm lẫn cần tôi cấp quyền như 5 tiếng trước, ngoài ra giúp tiết kiệm token").
# usage: checkpoint.sh tick <master>   count one heartbeat; prints "checkpoint due (<why>)" or "ok <n>"
#        checkpoint.sh path <master>   prints the checkpoint file path
#        checkpoint.sh done <master>   checks the checkpoint file just written; prints "checkpoint ok" (resets the count) or the problems
# State: $MASTER_STATE_DIR (default state/ next to this script): checkpoint-<master>.md and checkpoint-<master>.count.
cmd=$1; m=$2
[ -z "$cmd" ] || [ -z "$m" ] && { echo "usage: checkpoint.sh tick|path|done <master>"; exit 2; }
dir=${MASTER_STATE_DIR:-${0:A:h}/state}; mkdir -p $dir
file=$dir/checkpoint-$m.md; count=$dir/checkpoint-$m.count
every=${MASTER_CHECKPOINT_EVERY:-6}; hours=${MASTER_CHECKPOINT_HOURS:-2}
age_min() { [ -f $1 ] && echo $(( ($(date +%s) - $(stat -f %m $1)) / 60 )) || echo 99999; }
case $cmd in
  path) echo $file ;;
  tick)
    n=$(( $(cat $count 2>/dev/null || echo 0) + 1 )); echo $n > $count
    a=$(age_min $file)
    if [ ! -f $file ]; then echo "checkpoint due (no checkpoint yet)"
    elif [ $n -ge $every ]; then echo "checkpoint due ($n heartbeats)"
    elif [ $a -ge $((hours*60)) ]; then echo "checkpoint due (last one ${a} min ago)"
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
    [ $(wc -l < $file) -le ${MASTER_CHECKPOINT_MAX_LINES:-80} ] || p+=("longer than ${MASTER_CHECKPOINT_MAX_LINES:-80} lines")
    # remember which claude process is this master, so the SessionStart "compact" hook (on-compact.sh) can feed the checkpoint back
    if [ ${#p} -eq 0 ]; then echo 0 > $count; [ -n "$CLAUDE_PID" ] && echo $CLAUDE_PID > $dir/master-pid-$m; echo "checkpoint ok"; else printf '%s\n' "${p[@]}"; exit 1; fi ;;
  *) echo "usage: checkpoint.sh tick|path|done <master>"; exit 2 ;;
esac
