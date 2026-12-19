#!/bin/zsh
# Created by Andy
# ledger-add.sh — add one message to a project's requirements ledger the same way every time, then run the ledger gate.
# 19/12: master hand-edited andy.md and the day JSON, typing the line, the key, an invented time and {} where the parser
# wants [] for questions / requirements; the gate went red and a turn went to fixing it.
#
# usage: ledger-add.sh <repo> --andy  "<YYYY-MM-DD HH:MM:SS>" --text "<verbatim>" --info "<class → action>"
#        ledger-add.sh <repo> --andy  -  --transcript <session.jsonl> --text "<verbatim>" --info "…"
#        ledger-add.sh <repo> --client "<YYYY-MM-DD HH:MM:SS> <sender>" --info "<class → action>" [--text "<verbatim>"]
#   --andy:   appends "- HH:MM:SS **Andy**: <text>" under the "## YYYY-MM-DD" header of the Andy file (made when missing; lines
#             kept in time order), and the ledger entry "<Ledger Andy key>" (default "andy {date} {time} Andy") → {"info": …}.
#             The time is the argument, or with "-" the time of the newest user message in --transcript that contains the text
#             (local time). Never invented: no time and no transcript match → FAILED.
#   --client: the ledger entry only, key "<date> <time> <sender>" as given (the channel archive is written by its own command;
#             --text is then only checked to be one line).
#   The day file is made when missing as {"messages": {}, "questions": [], "requirements": []}. A key already there → FAILED.
#   Then it runs the profile's ledger gate from <repo> (the gate fills the "h" hashes) and reads "h" back.
# Profile keys (ref/scripts.md §ledger-add): Ledger Andy file, Ledger Andy day file, Ledger client day file ({date} in the path),
#   Ledger Andy key (optional), Ledger gate (a command run in <repo>; prints gate=0 when green).
# Prints one line: "added <key> h=<h> gate=0" (exit 0) | "added <key> h=<h> gate=<n>: <first problem>" (exit 1) |
#   "FAILED <why>" (exit 2, nothing written).
source ${0:A:h}/lib.sh
usage="usage: ledger-add.sh <repo> --andy \"<YYYY-MM-DD HH:MM:SS>\"|- [--transcript F] | --client \"<YYYY-MM-DD HH:MM:SS> <sender>\" --text T --info I"
repo=$1; shift 2>/dev/null
[ -d "$repo" ] || { echo "FAILED $usage"; exit 2; }
kind=""; key=""; text=""; info=""; tr=""; textset=0
while [ $# -gt 0 ]; do
  case $1 in
    --andy|--client) kind=${1#--}; key=$2; shift 2 ;;
    --text) text=$2; textset=1; shift 2 ;;
    --info) info=$2; shift 2 ;;
    --transcript) tr=$2; shift 2 ;;
    *) echo "FAILED unknown argument $1 ($usage)"; exit 2 ;;
  esac
done
[ -n "$kind" ] && [ -n "$info" ] || { echo "FAILED $usage"; exit 2; }
[ $kind = andy ] && [ -z "${text//[[:space:]]/}" ] && { echo "FAILED --andy needs a non-empty --text (the verbatim message)"; exit 2; }
[[ $text == *$'\n'* ]] && { echo "FAILED --text has a line break: the archive is one line per message"; exit 2; }
prof=$(${0:A:h}/profile.sh $repo 2>/dev/null) || { echo "FAILED no master profile for $repo"; exit 2; }
gate=$(profile_key $prof "Ledger gate")
[ -n "$gate" ] || { echo "FAILED the profile has no \"Ledger gate:\" line"; exit 2; }
if [ $kind = andy ]; then
  if [ "$key" = - ]; then
    [ -f "$tr" ] || { echo "FAILED --andy - needs --transcript <session.jsonl> (the time is never invented)"; exit 2; }
    key=$(python3 - "$tr" "$text" <<'PY'
import json, sys, datetime, re
path, text = sys.argv[1], sys.argv[2]
found = set()
for line in open(path, encoding="utf-8", errors="replace"):
    try: o = json.loads(line)
    except Exception: continue
    if o.get("type") != "user": continue
    c = (o.get("message") or {}).get("content")
    if isinstance(c, list): c = " ".join(p.get("text", "") for p in c if isinstance(p, dict) and p.get("type") == "text")
    if not isinstance(c, str) or text not in c or not o.get("timestamp") or o.get("isMeta"): continue
    # only a person's message: not a relayed session message, a task event or a reminder that quotes Andy's words
    if re.search(r"<(cross-session-message|task-notification|system-reminder|teammate-message)", c): continue
    t = datetime.datetime.fromisoformat(o["timestamp"].replace("Z", "+00:00")).astimezone()
    found.add(t.strftime("%Y-%m-%d %H:%M:%S"))
# two messages holding the text (a short "ok", a quote): which one is Andy's is a guess, so refuse
print(found.pop() if len(found) == 1 else ("MANY %d" % len(found) if found else ""))
PY
)
    [ -n "$key" ] || { echo "FAILED the text is not in a user message of $tr: give the time"; exit 2; }
    [[ $key == MANY* ]] && { echo "FAILED the text is in ${key#MANY } user messages of $tr: give the time"; exit 2; }
  fi
  [[ $key =~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}) ([0-9]{2}:[0-9]{2}:[0-9]{2})$' ]] || { echo "FAILED --andy wants \"YYYY-MM-DD HH:MM:SS\", got \"$key\""; exit 2; }
  d=$match[1]; t=$match[2]
  afile=$(profile_key $prof "Ledger Andy file"); dayt=$(profile_key $prof "Ledger Andy day file")
  kt=$(profile_key $prof "Ledger Andy key"); kt=${kt:-"andy {date} {time} Andy"}
  [ -n "$afile" ] && [ -n "$dayt" ] || { echo "FAILED the profile needs \"Ledger Andy file:\" and \"Ledger Andy day file:\""; exit 2; }
  lkey=${${kt//\{date\}/$d}//\{time\}/$t}
else
  [[ $key =~ '^([0-9]{4}-[0-9]{2}-[0-9]{2}) [0-9]{2}:[0-9]{2}:[0-9]{2} .+' ]] || { echo "FAILED --client wants \"YYYY-MM-DD HH:MM:SS <sender>\", got \"$key\""; exit 2; }
  d=$match[1]; dayt=$(profile_key $prof "Ledger client day file")
  [ -n "$dayt" ] || { echo "FAILED the profile needs \"Ledger client day file:\""; exit 2; }
  lkey=$key; afile=""
fi
day=$repo/${dayt//\{date\}/$d}
out=$(python3 - "$day" "$lkey" "$info" "${afile:+$repo/$afile}" "$d" "${t:-}" "$text" <<'PY'
import json, os, sys, re
day, key, info, afile, d, t, text = sys.argv[1:8]
if os.path.exists(day):
    try: j = json.load(open(day, encoding="utf-8"))
    except Exception as e: print(f"FAILED {day} is not JSON: {e}"); sys.exit(2)
else:
    j = {"messages": {}, "questions": [], "requirements": []}
for k in ("questions", "requirements"):
    if not isinstance(j.get(k), list):
        if j.get(k) in (None, {}): j[k] = []
        else: print(f"FAILED {day}: {k} is not a list"); sys.exit(2)
j.setdefault("messages", {})
if not isinstance(j["messages"], dict): print(f"FAILED {day}: messages is not an object"); sys.exit(2)
if key in j["messages"]: print(f"FAILED {key} is already in {day}"); sys.exit(2)
if afile:
    line = f"- {t} **Andy**: {text}"
    lines = open(afile, encoding="utf-8").read().split("\n") if os.path.exists(afile) else []
    if line in lines: print(f"FAILED that Andy line is already in {afile}"); sys.exit(2)
    hdr = f"## {d}"
    if hdr in lines:
        i = lines.index(hdr) + 1
        end = next((k for k in range(i, len(lines)) if lines[k].startswith("## ")), len(lines))
        pos = i
        for k in range(i, end):
            m = re.match(r"- (\d\d:\d\d:\d\d) ", lines[k])
            if m and m.group(1) <= t: pos = k + 1
            elif lines[k].strip() and not m: pos = max(pos, k + 1)
        if pos == i: pos = i + 1 if i < len(lines) and lines[i] == "" else i
        lines.insert(pos, line)
    else:
        while lines and lines[-1] == "": lines.pop()
        lines += ["", hdr, "", line]
j["messages"][key] = {"info": info}
body = json.dumps(j, ensure_ascii=False, indent=2) + "\n"
# every check is above: from here only writes (the day file first, then Andy's line)
os.makedirs(os.path.dirname(day) or ".", exist_ok=True)
open(day, "w", encoding="utf-8").write(body)
if afile:
    os.makedirs(os.path.dirname(afile) or ".", exist_ok=True)
    open(afile, "w", encoding="utf-8").write("\n".join(lines).rstrip("\n") + "\n")
PY
) || { echo "${out:-FAILED could not write the ledger}"; exit 2; }
g=$(cd $repo && zsh -c "$gate" 2>&1); grc=$?
h=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["messages"][sys.argv[2]].get("h",""))' "$day" "$lkey" 2>/dev/null)
gl=$(print -r -- "$g" | grep -m1 -Eo 'gate=[0-9]+'); gl=${gl:-gate=$grc}
[ $grc != 0 ] && [ "$gl" = gate=0 ] && gl=gate=$grc
if [ "$gl" = gate=0 ]; then echo "added $lkey h=${h:-none} $gl"; exit 0; fi
prob=$(print -r -- "$g" | grep -v -E '^gate=' | grep -m1 -E '[^[:space:]]' | sed 's/^[[:space:]]*//')
echo "added $lkey h=${h:-none} $gl: ${prob:-see the gate output}"; exit 1
