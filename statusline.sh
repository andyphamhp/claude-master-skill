#!/bin/zsh
# Created by Andy
# Status line: saves the JSON Claude Code passes (incl. rate_limits when present) so master can read weekly usage.
in=$(cat)
d=$HOME/.claude/master; mkdir -p "$d"
print -r -- "$in" > "$d/statusline-last.json.tmp" && mv "$d/statusline-last.json.tmp" "$d/statusline-last.json"
print -r -- "$in" | /usr/bin/python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: print(""); sys.exit()
r=d.get("rate_limits") or {}
def pct(k):
    v=r.get(k) or {}
    p=v.get("used_percentage", v.get("utilization"))
    return None if p is None else round(float(p))
w,f=pct("seven_day"),pct("five_hour")
m=(d.get("model") or {}).get("display_name","")
import os
w0=(d.get("workspace") or {}).get("project_dir") or d.get("cwd") or ""
pn=(d.get("session_name") or "").strip() or os.path.basename(w0.rstrip("/"))
print(" · ".join(x for x in [pn, m, f"5h {f}%" if f is not None else "", f"week {w}%" if w is not None else ""] if x))
'
