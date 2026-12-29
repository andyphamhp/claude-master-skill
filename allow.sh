#!/bin/zsh
# Created by Andy
# Permits that session-guard.py asks for. A rule written only in a brief was broken again and again (28-29/12), so the guard blocks
# and master opens the door for one item. Only master runs this; a session that is blocked asks master.
# usage: allow.sh land <item>                              this item is the one lander: only it may push to main
#        allow.sh land --clear                             nobody may push to main
#        allow.sh db-write <item> <minutes> "<why: Andy's words + time, or the deploy brief>"   writes to the live database
#        allow.sh db-write <item> --clear
#        allow.sh list
# MASTER_ALLOW_DIR overrides the folder (tests).
d=${MASTER_ALLOW_DIR:-${0:A:h}/state/allow}; mkdir -p $d
usage() { sed -n '5,9p' $0 | sed 's/^# //'; exit 2; }
ok() { [[ "$1" =~ '^[a-z0-9][a-z0-9.-]*$' ]] || { echo "FAILED bad item name: $1"; exit 2; }; }
case "$1" in
  land)
    [ -n "$2" ] || usage
    if [ "$2" = --clear ]; then rm -f $d/lander; echo "lander: nobody"; exit 0; fi
    ok "$2"; old=$(cat $d/lander 2>/dev/null)
    [ -n "$old" ] && [ "$old" != "$2" ] && { echo "FAILED $old is the lander: wait for its report, then allow.sh land --clear"; exit 1; }
    print -r -- "$2" > $d/lander; echo "lander: $2";;
  db-write)
    ok "$2"
    if [ "$3" = --clear ]; then rm -f $d/db-write.$2; echo "db-write $2: closed"; exit 0; fi
    [[ "$3" = <1-240> ]] && [ -n "$4" ] || usage
    print -r -- "$(( $(date +%s) + $3 * 60 )) $4" > $d/db-write.$2; echo "db-write $2: open for $3 min";;
  list)
    echo "lander: $(cat $d/lander 2>/dev/null || echo nobody)"; now=$(date +%s)
    for f in $d/db-write.*(N); do read -r t why < $f; [ $t -gt $now ] && echo "db-write ${f:t:s/db-write.//}: $(( (t - now) / 60 )) min left, $why" || rm -f $f; done;;
  *) usage;;
esac
