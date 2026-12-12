#!/bin/zsh
# Created by Andy
# Start a master session with master's own compaction threshold (~150k tokens), without touching Andy's global settings.
# Why (review 08-12/12): master's context averaged ~312k tokens per call (about 923M cache-read tokens over 2,553 calls). The
# global ~/.claude/settings.json sets CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=60, which on the 1M window compacts near ~588k; that file
# serves all of Andy's sessions, so it stays as it is and master gets its own settings here:
#   --autocompact 200k                     the auto-compact window in tokens (documented: beats any settings scope; min 100k)
#   --settings master-settings.json        env CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=75 (a --settings file ranks above user settings)
# → compaction at ~75 % of 200k ≈ 150k. If the percentage were not applied, the global 60 gives ~120k; if neither, the window's
# own threshold (< 200k). open-session.sh starts implementer sessions with the same two settings.
# usage: start-master.sh <master name> [claude args…]
#   e.g. screen -S master ~/.claude/skills/master/start-master.sh schuco-lead --remote-control      (then /master)
# MASTER_AUTOCOMPACT overrides the window (e.g. 300k). MASTER_DRY=1 prints the command instead of running it (tests).
name=$1
[ -z "$name" ] && { echo "usage: start-master.sh <master name> [claude args…]"; exit 2; }
[[ $name =~ '^[A-Za-z0-9_-]+$' ]] || { echo "start-master: a master name uses only letters, digits, - and _"; exit 2; }
shift
cmd=(claude -n $name --autocompact ${MASTER_AUTOCOMPACT:-200k} --settings ${0:A:h}/master-settings.json "$@")
[ -n "$MASTER_DRY" ] && { print -r -- "${cmd[*]}"; exit 0; }
# started from inside another Claude session's shell it would inherit that session's CLAUDE_* markers and run as its child
unset -m 'CLAUDE*'
exec "${cmd[@]}"
