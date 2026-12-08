# Created by Andy
# The rules of session-guard.sh (kept apart so its quotes need no shell escaping). Prints the deny reason, or nothing.
import json, re, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if d.get("tool_name") != "Bash":
    sys.exit(0)
c = (d.get("tool_input") or {}).get("command") or ""
# Code inside `sh -c "..."` counts; any other quoted text (a commit message, a grep pattern) does not.
c = re.sub(r"""(-c\s+)(["'])(.*?)\2""", lambda m: m.group(1) + " ; " + m.group(3) + " ; ", c, flags=re.S)
c = re.sub(r'"(?:\\.|[^"\\])*"', '""', c, flags=re.S)
c = re.sub(r"'[^']*'", "''", c)
# the start of a simple command: line or separator, then any wrappers (sudo -n, env -i X=1, nice -n 5, time, command, then, do…)
wrap = r"(?:then|do|else|!|command|time|exec|nohup|nice(?:\s+-n\s*-?\d+)?|sudo(?:\s+-\S+)*|env(?:\s+-\S+)*(?:\s+\w+=\S*)*|xargs(?:\s+-\S+)*|timeout\s+\S+)"
start = r"(?:^|[;&|(`{]|\$\()\s*(?:" + wrap + r"\s+)*"
killer = re.search(start + r"(?:/usr/bin/|/bin/)?(?:pkill|killall)\b", c, re.M) \
    or re.search(r"\bpgrep\b[^;&\n]*\|\s*xargs\s+(?:-\S+\s+)*kill\b", c) \
    or re.search(start + r"kill\b[^;&\n]*(?:\$\(|`)\s*pgrep\b", c, re.M)
if killer:
    print("Do not use pkill / killall / pgrep | xargs kill: this Mac is shared and they killed other sessions processes three times (03-06/12). Kill only the exact pid of a process you started yourself (kill <pid>).")
elif re.search(start + r"git(?:\s+-\S+(?:\s+\S+)?)*\s+worktree\s+remove\b", c, re.M):
    print("Do not remove worktrees yourself: git-ignored test inputs were lost that way (03/12). Report done; master removes the worktree after checking its ignored files.")
