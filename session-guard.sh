#!/bin/zsh
# Created by Andy
# PreToolUse hook (Bash) for the implementer sessions open-session.sh starts (loaded with claude --settings session-settings.json,
# never installed globally). The prose rule failed three times (03/12 `pkill vitest`, 05/12 `pkill -f mcpbridge`, 06/12
# `pkill heavy.sh`: each killed other sessions' processes on the shared Mac), and 03/12 master's `git worktree remove` lost
# git-ignored test inputs. It denies:
#   - pkill / killall (by name or pattern): kill only the exact pid of a process you started
#   - git worktree remove: close-session / master removes worktrees after checking ignored files (a scratch worktree with a
#     literal path under /private/tmp, /var/folders or a scratchpad is allowed: 15-16/12, 4 false denials)
#   - rm with a bare $VAR (not "${VAR:?}"): 15-16/12 it raised permission prompts even in bypass mode, 4 declined by master
#   - headless Chrome or a walk / replay script outside heavy.sh (31/12: one took 55 GB, kernel panic)
#   - npm / pnpm / yarn that write through a node_modules that is a link (31/12: npm ci emptied the main checkout's folder)
# Blocks added since 01/01/2027 only watch until master turns them on (guard_watch.py: list, report, enforce <rule>, observe <rule>):
#   - suite-by-hand: a full suite of the project's gate map started outside gates.sh (30/12: 244 full suites in a day, 11.5 h)
#   - suite-third: gates.sh run for an item that already has two finished full runs of one suite in 3 days; not for the item that lands
#   - saved-projects: documents of saved projects read from the live database without leaving out 9f666de8 (deploys 30 and 31)
#   The way out of both: MASTER_WHY="reason" directly before the command that starts the suite, 8 letters or more
# It hints, and lets the command run: the shell's Node is not one that the packages take (31/12: installed with Node 20).
# Heredoc bodies and quoted text are not commands. Every reason says nothing in the command ran (16/12: a chained commit was lost).
# Anything else, a payload it cannot read, or any error: exit 0 with no output (never block a session by accident).
input=$(cat)
reason=$(print -r -- "$input" | python3 -I ${0:A:h}/session-guard.py 2>/dev/null)
[ -z "$reason" ] && exit 0
if [[ $reason == "hint: "* ]]; then
  python3 -I -c 'import json, sys; print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": sys.argv[1]}}))' "${reason#hint: }"
  exit 0
fi
python3 -I -c 'import json, sys; print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": sys.argv[1]}}))' "$reason"
exit 0
