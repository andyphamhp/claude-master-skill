#!/bin/zsh
# Created by Andy
# One change to the coordination board without a hand-written script. Tables are found by their header, never by line number.
# usage: board-row.sh <board> set <name> <cell2> … <cellN>    add or replace the Sessions row of <name>; "=" keeps a cell
#        board-row.sh <board> del <name>                      remove that Sessions row
#        board-row.sh <board> queue <priority> <item> <brief or what> <why it waits>   a Queued row with the time now
#        board-row.sh <board> unqueue <item>                  remove the one Queued row whose Item cell is <item>
#        board-row.sh <board> updated "<text>"                the "Updated:" line: the time now, then <text>
# <name> is a row's first cell, or, when no cell is exactly that, its part before " (". No row or two rows (del, unqueue), two rows (set), a wrong number of cells,
# a table or line not found exactly once → "FAILED …", exit 1, nothing written. Commit with board-commit.sh.
usage="usage: board-row.sh <board> set <name> <cells…> | del <name> | queue <priority> <item> <brief> <why> | unqueue <item> | updated <text>"
case "$2 $#" in
  "set "<4->|"del 3"|"unqueue 3"|"queue 6"|"updated 3") ;;
  *) echo $usage; exit 2 ;;
esac
python3 -I - "$@" <<'PY'
import os, re, shutil, sys, time

def fail(msg):
    print("FAILED " + msg)
    sys.exit(1)

board, cmd, args = sys.argv[1], sys.argv[2], sys.argv[3:]
try:
    lines = open(board, encoding="utf-8").read().split("\n")
except OSError as e:
    fail(str(e))
if any("\n" in a for a in args):
    fail("a cell cannot hold a line break")

def cells(line):
    return [c.strip() for c in re.split(r"(?<!\\)\|", line.strip())[1:-1]]

def row(cs):
    return "| " + " | ".join(re.sub(r"(?<!\\)\|", r"\\|", c) for c in cs) + " |"

def table(head):
    """(header cells, index of the first row, index after the last row) of the one table whose header starts with `head`."""
    at = [i for i in range(len(lines) - 1)
          if lines[i].startswith("|") and cells(lines[i])[:len(head)] == head and re.match(r"\|[\s:|-]+\|\s*$", lines[i + 1])]
    if len(at) != 1:
        fail("%d tables with the header %s in %s" % (len(at), " | ".join(head), board))
    end = at[0] + 2
    while end < len(lines) and lines[end].startswith("|"):
        end += 1
    return cells(lines[at[0]]), at[0] + 2, end

stamp = time.strftime("%d/%m %H:%M")
if cmd == "updated":
    at = [i for i, l in enumerate(lines) if l.startswith("Updated:")]
    if len(at) != 1:
        fail("%d \"Updated:\" lines in %s" % (len(at), board))
    lines[at[0]] = done = "Updated: %s %s" % (stamp, args[0])
elif cmd == "queue":
    head, _, end = table(["Priority", "Item"])
    if len(head) != 5:
        fail("the Queued table has %d columns, not 5" % len(head))
    done = row(args + [stamp])
    lines.insert(end, done)
elif cmd == "unqueue":
    _, start, end = table(["Priority", "Item"])
    item = re.sub(r"(?<!\\)\|", r"\\|", args[0])   # as row() wrote it
    hit = [i for i in range(start, end) if cells(lines[i])[1:2] == [item]]
    if len(hit) != 1:
        fail("%d Queued rows have the item \"%s\"" % (len(hit), args[0]))
    done = "removed " + lines.pop(hit[0])
else:
    head, start, end = table(["Session"])
    key = args[0].split(" (")[0]
    hit = [i for i in range(start, end) if args[0] == cells(lines[i])[0]]
    hit = hit or [i for i in range(start, end) if key == args[0] == cells(lines[i])[0].split(" (")[0]]
    if len(hit) > 1 or (cmd == "del" and not hit):
        fail("%d Sessions rows match \"%s\"" % (len(hit), args[0]))
    if cmd == "del":
        done = "removed " + lines.pop(hit[0])
    else:
        if len(args) != len(head):
            fail("a Sessions row has %d cells (%s), got %d" % (len(head), " | ".join(head), len(args)))
        new = list(args)
        if hit:
            old = cells(lines[hit[0]])
            if "=" in new and (len(old) != len(head) or not lines[hit[0]].rstrip().endswith("|")):
                fail("the row \"%s\" does not have the header's %d cells: give every cell, no \"=\"" % (args[0], len(head)))
            old += [""] * (len(head) - len(old))
            if new[0] == key:
                new[0] = old[0]
            new = [o if n == "=" else n for n, o in zip(new, old)]
            lines[hit[0]] = done = row(new)
        else:
            if "=" in new:
                fail("no row \"%s\" to keep a cell from" % args[0])
            done = row(new)
            lines.insert(end, done)
tmp = "%s.tmp.%d" % (board, os.getpid())
with open(tmp, "w", encoding="utf-8") as f:
    f.write("\n".join(lines))
shutil.copymode(board, tmp)
os.replace(tmp, board)
print(done[:200])
PY
