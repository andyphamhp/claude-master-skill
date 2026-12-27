#!/bin/zsh
# Created by Andy
# The Claude weekly and 5-hour use of this account, and STOP at or above a weekly limit.
# usage: usage.sh [stop %]
# Prints "week 94% (resets 29/12 10:00) · 5h 12% (resets 27/12 14:00)", with " STOP" at the end when the week is at or above
# the limit. No reading at all → "FAILED …", exit 1.
# Asks Claude Code itself (`claude -p /usage`: no model turn, no cost, ~9 s; idea adapted from master-agent-app, MIT © Quang
# Tran Minh), only from 2.1.273 on (an older one could send the words to a model), without ANTHROPIC_API_KEY, and keeps the
# answer 5 minutes in state/. Only the limits are read and kept, nothing about the account.
# When that fails: statusline-last.json, its numbers marked "old". Every session on this Mac writes that file and an idle one
# writes an old number (27/12: 88, then 93 a minute later), so the highest value seen for the same reset time is kept, and a
# lower one is taken only with a later reset time.
lim=$1
[ $# -le 1 ] && [[ -z $lim || $lim == <-> ]] || { echo "usage: usage.sh [stop %]"; exit 2; }
dir=${MASTER_STATE_DIR:-${0:A:h}/state}; mkdir -p $dir
python3 -I - "${MASTER_STATUSLINE:-$HOME/.claude/master/statusline-last.json}" "$dir" "$lim" "${MASTER_CLAUDE_BIN:-claude}" <<'PY'
import datetime, json, os, re, subprocess, sys, time
src, state, lim, claude = sys.argv[1:5]
now = time.time()
NAMES = {"weekly_all": "week", "session": "5h"}

def write(path, text):
    tmp = "%s.%d" % (path, os.getpid())
    with open(tmp, "w") as f:
        f.write(text)
    os.replace(tmp, path)

def report(o):
    """the first usage_report anywhere in one output line"""
    if isinstance(o, dict):
        if isinstance(o.get("usage_report"), dict):
            return o["usage_report"]
        o = list(o.values())
    for v in o if isinstance(o, list) else []:
        found = report(v)
        if found:
            return found

def ask():
    env = {k: v for k, v in os.environ.items() if k != "ANTHROPIC_API_KEY"}
    def run(*args):
        return subprocess.run((claude,) + args, capture_output=True, text=True, env=env, stdin=subprocess.DEVNULL,
                              timeout=60).stdout
    v = re.match(r"(\d+)\.(\d+)\.(\d+)", run("--version"))
    if not v or tuple(map(int, v.groups())) < (2, 1, 273):
        return {}
    for line in run("-p", "/usage", "--output-format", "stream-json", "--verbose", "--no-session-persistence").splitlines():
        try:
            found = report(json.loads(line))
        except ValueError:
            continue
        if found:
            out = {}
            for w in (found.get("rate_limits") or {}).get("limits") or []:
                name, pct, at = NAMES.get(w.get("kind")), w.get("percent"), w.get("resets_at")
                if name and isinstance(pct, (int, float)) and at:
                    out[name] = [int(datetime.datetime.fromisoformat(at.replace("Z", "+00:00")).timestamp()), pct]
            return out
    return {}

cache = os.path.join(state, "usage-live.json")
live = {}
try:
    c = json.load(open(cache))
    if 0 <= now - c["at"] < 300 and all(r > now for r, _ in c["limits"].values()):
        live = c["limits"]
except (OSError, ValueError, KeyError, TypeError):
    pass
if not live:
    try:
        live = ask()
    except (OSError, ValueError, subprocess.SubprocessError, AttributeError, TypeError):
        live = {}
    if "week" in live:
        write(cache, json.dumps({"at": now, "limits": live}))

try:
    status = json.load(open(src)).get("rate_limits") or {}
except (OSError, ValueError, AttributeError):
    status = {}
parts, week = [], None
for key, name in (("seven_day", "week"), ("five_hour", "5h")):
    path = os.path.join(state, "usage-" + name)
    try:
        reset, used = (float(x) for x in open(path).read().split())
    except (OSError, ValueError):
        reset = used = None
    old = ""
    if name in live:
        reset, used = live[name]
        write(path, "%d %s\n" % (reset, used))
    elif "week" in live:
        continue   # a fresh answer without this window: it has no use now
    else:
        old = " old"
        w = status.get(key) or {}
        u = w.get("used_percentage", w.get("utilization"))
        r = w.get("resets_at")
        if isinstance(u, (int, float)) and isinstance(r, (int, float)):
            if reset is None or r > reset:
                reset, used = r, u
            elif r == reset:
                used = max(used, u)
            write(path, "%d %s\n" % (reset, used))
    if reset is None:
        continue
    at = time.strftime("%d/%m %H:%M", time.localtime(reset))
    if reset <= now:
        parts.append("%s: reset passed %s, no new reading" % (name, at))
        continue
    parts.append("%s %g%%%s (resets %s)" % (name, used, old, at))
    if name == "week":
        week = used
if not parts:
    print("FAILED no usage reading (claude -p /usage and " + src + ")")
    sys.exit(1)
stop = " STOP" if lim and week is not None and week >= int(lim) else ""
print(" · ".join(parts) + stop)
PY
