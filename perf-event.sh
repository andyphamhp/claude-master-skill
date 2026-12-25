#!/bin/zsh
# Created by Andy
# Sourced by open-session.sh, close-session.sh, heavy.sh, done-check.sh, gates.sh:  source ${0:A:h}/perf-event.sh
# Defines perf_event <event> <name> [detail]: appends "<ts>\t<event>\t<name>\t<detail>" to $STATE/perf/events.log.
#         perf_describe <command line> → "<kind>\t<short label>" (perf-kind.awk)
#         perf_item [dir] → this job's item: $MASTER_ITEM (set by the launcher), else the folder name of the git worktree, else "-"
# Run directly for what no script can see:  perf-event.sh landed <item>   (master, when the item is live)
#                                           perf-event.sh review <item>   (each review run)
# Why: perf-log.sh samples the machine every minute; these events say WHAT master was doing at that minute, so perf-report.sh
# can relate load / freezes to sessions opened and heavy jobs, and count what the tests cost. Logging must never change a
# script's stdout or exit code: every failure is swallowed and the functions always return 0.
# Never put command arguments, file content, secrets or customer names in an event.
_perf_skill=${${(%):-%x}:A:h}
perf_event() {
  {
    local d=${MASTER_STATE_DIR:-$_perf_skill/state}/perf
    mkdir -p $d && printf '%s\t%s\t%s\t%s\n' "$(date +%FT%T)" "$1" "${2//$'\t'/ }" "${3//$'\t'/ }" >> $d/events.log
  } >/dev/null 2>&1
  return 0
}
perf_describe() {
  MASTER_CMD="$1" awk -f $_perf_skill/perf-kind.awk -f <(print -r -- 'BEGIN { print describe(ENVIRON["MASTER_CMD"]) }') </dev/null 2>/dev/null
  return 0
}
perf_item() {
  local i=$MASTER_ITEM
  [ -n "$i" ] || { i=$(git -C ${1:-$PWD} rev-parse --show-toplevel 2>/dev/null) && i=${i:t}; }
  print -r -- "${${i:--}//[[:space:]]/_}"
}
if [[ $ZSH_EVAL_CONTEXT == toplevel ]]; then
  case $1 in
    landed|review) [ -n "$2" ] || { echo "usage: perf-event.sh landed|review <item>"; exit 2; }; perf_event $1 "$2"; echo "logged $1 $2" ;;
    *) echo "usage: perf-event.sh landed|review <item>"; exit 2 ;;
  esac
fi
