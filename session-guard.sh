#!/bin/zsh
# Created by Andy
# PreToolUse hook (Bash) for the implementer sessions open-session.sh starts (loaded with claude --settings session-settings.json,
# never installed globally). The prose rule failed three times (03/12 `pkill vitest`, 05/12 `pkill -f mcpbridge`, 06/12
# `pkill heavy.sh`: each killed other sessions' processes on the shared Mac), and 03/12 master's `git worktree remove` lost
# git-ignored test inputs. It denies:
#   - pkill / killall (by name or pattern): kill only the exact pid of a process you started
#   - git worktree remove: close-session / master removes worktrees after checking ignored files
# Anything else, a payload it cannot read, or any error: exit 0 with no output (never block a session by accident).
input=$(cat)
reason=$(print -r -- "$input" | python3 -I ${0:A:h}/session-guard.py 2>/dev/null)
[ -z "$reason" ] && exit 0
python3 -I -c 'import json, sys; print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": sys.argv[1]}}))' "$reason"
exit 0
