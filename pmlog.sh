#!/bin/zsh
# Created by Andy
# Writes and checks the master's metrics log (the profile's "log file", e.g. docs/pm-log.json) so no hand-typed row can break it.
# 04/12 21:22 a row with "at": "2026-12-04 21:2x" stopped the scorecard publish for 3.5 days (487 failed runs nobody saw), and five
# more rows had guessed times. The time now comes from the clock, never from master.
# usage: pmlog.sh add <log.json> <list> what=<text> [key=value]...   append one row; "at" = now, Vietnam time ("YYYY-MM-DD HH:MM")
#        pmlog.sh check <log.json>                                   list EVERY bad row (not only the first); exit 1 if any
# <list> is one of the log's lists (escapes, reasks, interruptions, incidents, bounces, intake, escapeReviews). A list the file does
# not have yet is refused, so a typo cannot start a list the metrics never read (03-06/12: 36 rows went into an unread "events").
# Prints "added <list>[<n>] <at>" / "ok <rows> rows" or one "BAD <list>[<i>]: <why>" line per problem.
cmd=$1; f=$2
usage="usage: pmlog.sh add <log.json> <list> what=<text> [key=value]... | pmlog.sh check <log.json>"
[ -z "$cmd" ] || [ -z "$f" ] && { echo $usage; exit 2; }
[ -f "$f" ] || { echo "no log file $f"; exit 2; }
case $cmd in add|check) ;; *) echo $usage; exit 2 ;; esac
shift 2
TZ=${MASTER_TZ:-Asia/Ho_Chi_Minh} exec python3 -I - "$cmd" "$f" "$@" <<'EOF'
import fcntl, json, os, re, stat, sys, tempfile, time
cmd, path, args = sys.argv[1], sys.argv[2], sys.argv[3:]
# the lists the metrics read (SKILL.md "Metrics"); anything else is a dead list nobody counts
LISTS = os.environ.get("MASTER_PMLOG_LISTS", "escapes reasks interruptions incidents bounces intake escapeReviews").split()
lockf = open(path + ".lock", "w")
fcntl.flock(lockf, fcntl.LOCK_EX)
AT = re.compile(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})?$")
try:
    with open(path, encoding="utf-8") as h:
        data = json.load(h)
except ValueError as e:
    print(f"BAD file: not JSON ({e})"); sys.exit(1)

def problems(d):
    out = []
    for name, rows in d.items():
        if name.startswith("_"):
            continue
        if name not in LISTS:
            out.append(f"BAD {name}: a list the metrics do not read ({len(rows) if isinstance(rows, list) else '?'} rows): move them into {', '.join(LISTS)}")
            continue
        if not isinstance(rows, list):
            out.append(f"BAD {name}: not a list"); continue
        for i, row in enumerate(rows):
            if not isinstance(row, dict):
                out.append(f"BAD {name}[{i}]: not an object"); continue
            at = row.get("at")
            if name == "escapeReviews" and at is None:
                pass
            elif not isinstance(at, str) or not AT.match(at):
                out.append(f"BAD {name}[{i}]: \"at\" must be \"YYYY-MM-DD HH:MM\" (got {json.dumps(at)})")
            if name != "escapeReviews" and not row.get("what"):
                out.append(f"BAD {name}[{i}]: \"what\" is missing")
    return out

if cmd == "check":
    bad = problems(data)
    if bad:
        print("\n".join(bad[:20]) + (f"\n... {len(bad) - 20} more" if len(bad) > 20 else "")); sys.exit(1)
    print(f"ok {sum(len(v) for k, v in data.items() if isinstance(v, list) and not k.startswith('_'))} rows"); sys.exit(0)

if not args:
    print("usage: pmlog.sh add <log.json> <list> what=<text> [key=value]..."); sys.exit(2)
name, pairs = args[0], args[1:]
if name not in LISTS:
    print(f"BAD {name}: no such list (the metrics read: {', '.join(LISTS)})"); sys.exit(1)
data.setdefault(name, [])
row = {"at": time.strftime("%Y-%m-%d %H:%M")}
for p in pairs:
    if "=" not in p:
        print(f"BAD argument {p!r}: want key=value"); sys.exit(2)
    k, v = p.split("=", 1)
    if k == "at":
        print("BAD at: the time comes from the clock, not from the caller"); sys.exit(2)
    row[k] = v
if name != "escapeReviews" and not row.get("what"):
    print("BAD row: what=<text> is required"); sys.exit(2)
data[name].append(row)
bad = problems({name: [row]})
if bad:
    print("\n".join(bad)); sys.exit(1)
mode = stat.S_IMODE(os.stat(path).st_mode)
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(os.path.abspath(path)), suffix=".tmp")
os.chmod(tmp, mode)
with os.fdopen(fd, "w", encoding="utf-8") as h:
    json.dump(data, h, ensure_ascii=False, indent=2)
    h.write("\n")
os.replace(tmp, path)
print(f"added {name}[{len(data[name]) - 1}] {row['at']}")
EOF
