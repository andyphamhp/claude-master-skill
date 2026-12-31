#!/bin/zsh
# Created by Andy
# Permits that session-guard.py asks for. A rule written only in a brief was broken again and again (28-29/12), so the guard blocks
# and master opens the door for one item. Only master runs this; a session that is blocked asks master.
# usage: allow.sh land <item>                              this item is the one lander: only it may push to main
#        allow.sh land --clear | land <item> --clear       nobody may push to main; with <item> only when it is the lander
#        allow.sh db-write <item> <minutes> "<why: Andy's words + time, or the deploy brief>"   writes to the live database
#        allow.sh db-write <item> --clear
#        allow.sh list
# An argument it does not know changes nothing (31/12: `land <item> --clear` opened the permit again).
# <item> is the worktree folder the session works in, or the session's name: its folder is looked up. The guard reads the folder, so a
# name that is neither opens nothing (31/12: `land frozen-tab-saves`, the session worked in local-save-full, its push was refused).
# Tests: MASTER_ALLOW_DIR (the permits), MASTER_ALLOW_WT (the worktrees), MASTER_TIDY_SESSIONS (Claude Code's session files).
d=${MASTER_ALLOW_DIR:-${0:A:h}/state/allow}; mkdir -p $d
wt=${MASTER_ALLOW_WT:-$HOME/Workplace/schuco-wt}
usage() { sed -n '5,9p' $0 | sed 's/^# //'; exit 2; }
ok() { [[ "$1" =~ '^[a-z0-9][a-z0-9.-]*$' ]] || { echo "FAILED bad item name: $1"; exit 2; }; }
# folder <name>: sets $item to the folder and $note to the session, or fails with the names that would work
folder() {
  local r; r=$(python3 -I - "$wt" "${MASTER_TIDY_SESSIONS:-$HOME/.claude/sessions}" "$1" <<'PY'
import difflib, glob, json, os, subprocess, sys
wt, registry, name = sys.argv[1:]
folders = sorted(f for f in (os.listdir(wt) if os.path.isdir(wt) else []) if os.path.isdir(os.path.join(wt, f)) and not f.startswith("."))
works = {}                                  # session name -> folders it works in
for f in glob.glob(registry + "/*.json"):
    try:
        s = json.load(open(f)); pid, who, cwd = int(s["pid"]), s.get("name") or "", os.path.normpath(s.get("cwd") or "/")
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        continue
    at = cwd[len(wt) + 1:].split("/")[0] if cwd.startswith(wt + "/") else ""
    if who and at in folders and subprocess.run(["ps", "-p", str(pid)], capture_output=True).returncode == 0:
        works.setdefault(who, set()).add(at)
at = sorted(works.get(name, ()))
if name in folders and (not at or name in at):
    print("ok", name, "")
elif len(at) == 1 and name not in folders:
    print("ok", at[0], name)
elif at:
    print(f"no the session {name} works in {', '.join(at)}" + (", not in the folder of that name" if name in folders else "") + ": give the folder")
else:
    near = difflib.get_close_matches(name, folders + sorted(works), 3, 0.6)
    who = {f: sorted(n for n, a in works.items() if f in a and n != f) for f in folders}
    print(f"no {name} is no folder in {wt} and no session that works in one. " + (f"Near: {', '.join(near)}" if near else
          "There are: " + ", ".join(f + (f" ({', '.join(who[f])})" if who[f] else "") for f in folders)))
PY
) || { echo "FAILED could not look up $1"; exit 1; }
  [[ $r == "ok "* ]] || { echo "FAILED ${r#no }. Nothing opened."; exit 1; }
  item=${${r#ok }%% *}; who=${${r#ok }#* }; note=${who:+ (session $who works there)}
}
extra() { [ $# = 0 ] || { echo "FAILED unknown argument: $* . Nothing changed."; exit 2; }; }
case "$1" in
  land)
    [ -n "$2" ] || usage
    old=$(cat $d/lander 2>/dev/null)
    if [ "$2" = --clear ]; then extra "${@:3}"; rm -f "${d:?}/lander"; echo "lander: nobody"; exit 0; fi
    ok "$2"
    if [ "$3" = --clear ]; then
      extra "${@:4}"
      # the name as written first: its folder may be gone by now
      [ -z "$old" ] || [ "$old" = "$2" ] || [ "$(folder "$2" >/dev/null; print -r -- "$item")" = "$old" ] || {
        echo "FAILED $old is the lander, not $2: still open. To close it: allow.sh land $old --clear"; exit 1; }
      rm -f "${d:?}/lander"; echo "lander: nobody"; exit 0
    fi
    extra "${@:3}"; folder "$2"
    [ -n "$old" ] && [ "$old" != "$item" ] && { echo "FAILED $old is the lander: wait for its report, then allow.sh land --clear"; exit 1; }
    print -r -- "$item" > $d/lander; echo "lander: $item$note";;
  db-write)
    ok "$2"
    if [ "$3" = --clear ]; then
      extra "${@:4}"
      # the name as written first: its folder may be gone by now. Then the permit opened for the session of that name: it may have moved
      # to another folder since. Last the folder it is in, unless that permit was opened for somebody else.
      item=$2
      if [ ! -e $d/db-write.$2 ]; then
        for f in $d/db-write.*(N); do [ "$(sed -n 2p $f)" = "$2" ] && { item=${f:t:s/db-write.//}; break; }; done
        [ $item != $2 ] || { r=$(folder "$2"; print -r -- "$item") && [ -z "$(sed -n 2p $d/db-write.$r 2>/dev/null)" ] && item=$r; }
      fi
      if [ -e $d/db-write.$item ]; then rm -f "${d:?}/db-write.${item:?}"; echo "db-write $item: closed"; exit 0; fi
      open=($d/db-write.*(N:t:s/db-write.//)); [ ${#open} = 0 ] && { echo "db-write $2: was not open"; exit 0; }
      echo "FAILED db-write $2 is not open; open: ${(j:, :)open}"; exit 1
    fi
    [[ "$3" = <1-240> ]] && [ -n "$4" ] || usage
    extra "${@:5}"
    folder "$2"
    print -rl -- "$(( $(date +%s) + $3 * 60 )) ${4//$'\n'/ }" $who > $d/db-write.$item; echo "db-write $item: open for $3 min$note";;
  list)
    extra "${@:2}"
    echo "lander: $(cat $d/lander 2>/dev/null || echo nobody)"; now=$(date +%s)
    for f in $d/db-write.*(N); do read -r t why < $f; [ $t -gt $now ] && echo "db-write ${f:t:s/db-write.//}: $(( (t - now) / 60 )) min left, $why" || rm -f $f; done;;
  *) usage;;
esac
