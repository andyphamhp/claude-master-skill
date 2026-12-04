#!/bin/zsh
# Created by Andy
# Sourced by open-session.sh, close-session.sh, heavy.sh:  source ${0:A:h}/perf-event.sh
# Defines perf_event <event> <name> [detail]: appends "<ts>\t<event>\t<name>\t<detail>" to $STATE/perf/events.log.
# Why: perf-log.sh samples the machine every minute; these events say WHAT master was doing at that minute, so perf-report.sh
# can relate load / freezes to sessions opened and heavy jobs. Logging must never change a script's stdout or exit code: every
# failure is swallowed and the function always returns 0.
_perf_skill=${${(%):-%x}:A:h}
perf_event() {
  {
    local d=${MASTER_STATE_DIR:-$_perf_skill/state}/perf
    mkdir -p $d && printf '%s\t%s\t%s\t%s\n' "$(date +%FT%T)" "$1" "${2//$'\t'/ }" "${3//$'\t'/ }" >> $d/events.log
  } >/dev/null 2>&1
  return 0
}
