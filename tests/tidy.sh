#!/bin/zsh
# Created by Andy
# Tests for tidy.sh. run.sh sources this file; it also runs alone: zsh tests/tidy.sh
# Everything is fake: scratch root, transcripts, session registry, repo, processes (names end in -$$). The real
# /private/tmp/claude-<uid>, ~/.claude and screens are never named here; under MASTER_TEST_RUN tidy.py refuses a path left at its default.
if [ -z "$MASTER_TEST_RUN" ]; then
  td_alone=1; skill=${0:A:h:h}; tmp=$(mktemp -d) && [ -d "$tmp" ] || exit 1; unset -m 'MASTER_*'; pass=0; fail=0
  export MASTER_TEST_RUN=$$-$RANDOM MASTER_STATE_DIR=$tmp
  check() { if () { eval "$1"; } "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1"; fi; }
  trap 'kill ${(f)"$(cat $tmp/td-pids 2>/dev/null)"} 2>/dev/null; rm -rf "${tmp:?}"' EXIT
fi
tg() { git -C $1 -c user.email=t@t -c user.name=t "${@:2}"; }
td_enc() { print -r -- ${1//[^A-Za-z0-9]/-}; }
# td_sess <session id> <cwd> <scratchpad path>: a transcript that owns that scratchpad
td_sess() {
  local d=$tt/$(td_enc $2); mkdir -p $d
  print -r -- "{\"type\":\"user\",\"cwd\":\"$2\",\"sessionId\":\"$1\"}" > $d/$1.jsonl
  print -r -- "{\"type\":\"attachment\",\"cwd\":\"$2\",\"attachment\":{\"type\":\"x\",\"snapshot\":{\"scratchpadDirectory\":\"$3\"}}}" >> $d/$1.jsonl
}
td_run=$(printf %010d $$)  # its own ids: a second run at the same time would stop these processes as its own
td_n=1$(printf %09d $$)
td_id() { print -r -- "00000000-0000-4000-8000-$td_run$1"; }
td_fold() { mkdir -p $ts/s/${td_n}$1/scratchpad; echo data > $ts/s/${td_n}$1/scratchpad/f; }   # folder ${td_n}NN
td_live() { print -r -- "{\"pid\":$1,\"sessionId\":\"$2\",\"cwd\":\"$3\",\"name\":\"$4\"}" > $tr_/$1.json; }
td_new() {   # a fresh fake Mac, each in a new folder: no test empties a folder
  td=$(mktemp -d ${tmp:A}/td.XXXXXX) && [ -d "$td" ] || { echo "tests/tidy.sh: no temporary folder"; exit 1; }
  tp=$td/proj; tw=$td/proj-wt; ts=$td/claude-1; tt=$td/projects; tr_=$td/sessions; tst=$td/state; mkdir -p $ts/s $tt $tr_ $tst $tw $td/tmp
  git init -q --bare -b main $td/origin.git; git init -q -b main $tp; mkdir -p $tp/docs/briefs $tp/.claude/master
  printf 'node_modules/\n' > $tp/.gitignore; echo b > $tp/docs/briefs/a.md
  print -r -- "{\"pid\":$$,\"sessionId\":\"$(td_id 99)\",\"cwd\":\"$td\",\"name\":\"someone\"}" > $tr_/someone.json   # a registry is never empty
  tg $tp add -A; tg $tp commit -q -m base; tg $tp remote add origin $td/origin.git; tg $tp push -q origin main; tg $tp fetch -q
}
td_later=$(( $(date +%s) + 10*86400 ))   # "now" for the runs: ten days on, so what was just made is old
tdy() {
  out=$(env MASTER_STATE_DIR=$tst MASTER_TIDY_SCRATCH=$ts MASTER_TIDY_PROJECTS=$tt MASTER_TIDY_SESSIONS=$tr_ MASTER_TIDY_MEMORY=$td/memory MASTER_TIDY_TMP=$td/tmp MASTER_TIDY_CACHE=$td/cache MASTER_TIDY_SLIM_H=${td_slim-24} \
    MASTER_TIDY_NOW=${td_now-$td_later} MASTER_TIDY_PROC_MIN_S=${td_min-0} MASTER_TIDY_ITEM_MIN_S=${td_imin-0} MASTER_TIDY_FREE_GB=${td_free-0} MASTER_TIDY_LSOF=${td_lsof-} MASTER_TIDY_LOOK_S=${td_look-300} MASTER_WT_MIN_AGE_H=0 \
    $skill/tidy.sh probe-tidy --repo $tp "$@" 2>&1); rc=$?
}
gone() { [ ! -e $ts/s/${td_n}$1 ]; }; there() { [ -f $ts/s/${td_n}$1/scratchpad/f ]; }

out=$($skill/tidy.sh 2>&1); rc=$?; check "tidy no args → usage, exit 2" '[ $rc = 2 ] && [[ $out == usage:* ]]'

# --- scratch folders
td_new
for i in 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25; do td_fold $i; done
own() { td_sess $(td_id $1) ${2:-$tw/it$1} $ts/s/${td_n}$1/scratchpad; }
own 10                                                             # ended, old, nothing refers to it
own 11; td_live $$ $(td_id 11) $tw/it11 it11                       # live
own 13 $td/other                                                   # another project (12: no transcript at all)
own 14; echo "see $ts/s/${td_n}14/scratchpad/x.png" > $tp/docs/briefs/b.md                 # cited, not committed
own 15; tg $tp checkout -q -b open-work; echo "in /s/${td_n}15/" > $tp/docs/c.md; tg $tp add docs/c.md; tg $tp commit -q -m c; tg $tp checkout -q main
own 16; echo "patch: $ts/s/${td_n}16/scratchpad" > $tst/checkpoint-x.md
own 17; git init -q $ts/s/${td_n}17/scratchpad/clone
own 18; (cd $ts/s/${td_n}18/scratchpad && exec -a "probe-tidycwd-$$" sleep 300) & echo $! >> $tmp/td-pids; td_cwd=$!
own 19; ln -s $ts/s/${td_n}19/scratchpad $tp/linked
own 20; td_sess $(td_id 90) $tw/x $ts/s/${td_n}20/scratchpad; td_live $PPID $(td_id 90) $tw/x x   # a second owner, live
own 21; touch -t $(date -j -f %s $((td_later - 3600)) +%Y%m%d%H%M) $ts/s/${td_n}21/scratchpad/f   # a file written an hour ago
own 22; mkdir -p $td/precious; echo keep > $td/precious/f; ln -s $td/precious $ts/s/${td_n}22/scratchpad/link
print -r -- "{\"type\":\"user\",\"cwd\":\"$tw/z\",\"text\":\"scratchpadDirectory $ts/s/${td_n}23/scratchpad\"}" > $tt/$(td_enc $tw/it10)/$(td_id 91).jsonl   # a mention is no ownership
own 24; mkdir -p $ts/s/${td_n}24/scratchpad/dd/SourcePackages/checkouts; git clone -q $td/origin.git $ts/s/${td_n}24/scratchpad/dd/SourcePackages/checkouts/lib
own 25; mkdir -p $td/memory; echo "${td_n}25" > $td/memory/m.md
rm -r "${ts:?}/s/${td_n:?}12/scratchpad/f"; echo data > $ts/s/${td_n}12/scratchpad/f
mkdir -p $ts/$(td_enc $tw/it10)/$(td_id 10)/tasks $ts/$(td_enc $tw/it11)/$(td_id 11)/tasks $ts/$(td_enc $tw/it11)/$(td_id 77)/tasks
sleep 0.3
tdy; td_rep=$out
check "tidy: the report removes nothing" '[ $rc = 0 ] && for i in 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25; do there $i || return 1; done && [ ! -e $tst/tidy.log ]'
check "tidy: the report counts what may go, with size and age" '[[ $out == *"scratch folders of ended sessions: 4 may go ("*", oldest "* ]]'
check "tidy: another project's and unmapped folders are only a count" '[[ $out == *"owner unknown: 4, left alone"* && $out != *$td/other* ]]'
check "tidy: other projects are not named while the disk is fine" '[[ $out != *"other projects:"* ]]'
td_free=100000000 tdy; check "tidy: disk short → one line with the GB of other projects" '[ $(print -r -- "$out" | grep -c "^other projects: ") = 1 ]'
td_lsof=/usr/bin/false tdy --do; check "tidy: lsof gives nothing → no folder removed, exit 1" '[ $rc = 1 ] && there 10 && [[ $out == *lsof* ]]'
echo '{"pid": 1' > $tr_/broken.json; tdy --do
check "tidy: a registry file it cannot read → nothing removed, exit 1" '[ $rc = 1 ] && there 10 && [[ $out == *registry* ]]'; rm $tr_/broken.json
mv $tr_ $td/away; tdy --do; check "tidy: no registry → nothing removed" '[ $rc = 1 ] && there 10'; mv $td/away $tr_
tdy --do
check "tidy --do: the folder of an ended session goes" '[ $rc = 0 ] && gone 10 && [ ! -e $ts/$(td_enc $tw/it10)/$(td_id 10) ]'
check "tidy --do: a package checkout in build output does not keep it" 'gone 24'
check "tidy --do: a link inside goes, what it points to stays" 'gone 22 && [ -f $td/precious/f ]'
check "tidy --do: a live session's folder stays (both layouts)" 'there 11 && [ -d $ts/$(td_enc $tw/it11)/$(td_id 11)/tasks ]'
check "tidy --do: no transcript → stays (both layouts)" 'there 12 && [ -d $ts/$(td_enc $tw/it11)/$(td_id 77)/tasks ]'
check "tidy --do: another project's folder stays" 'there 13'
check "tidy --do: cited in an uncommitted brief → stays" 'there 14'
check "tidy --do: cited on an unmerged branch → stays" 'there 15'
check "tidy --do: cited in master's state → stays" 'there 16'
check "tidy --do: cited in memory → stays" 'there 25'
check "tidy --do: a git checkout inside → stays, said" 'there 17 && [[ $out == *"git checkout"* ]]'
check "tidy --do: a process works in it → stays" 'there 18'
check "tidy --do: a link in the repo points to it → stays" 'there 19'
check "tidy --do: a second, live owner → stays" 'there 20'
check "tidy --do: a file newer than 7 days → stays" 'there 21'
check "tidy --do: a mention in a transcript is no ownership" 'there 23'
check "tidy --do: every removal is in state/tidy.log with size and reason" '[ $(grep -c "	scratch	" $tst/tidy.log) = 4 ] && grep "${td_n}10" $tst/tidy.log | grep -q "KB.*ended.*7 days"'
kill $td_cwd 2>/dev/null
td_fold 30; own 30; td_now= tdy --do; check "tidy --do: a session that ended today → stays" 'there 30'
mkdir -p $td/real/scratchpad; echo data > $td/real/scratchpad/f; ln -s $td/real $ts/s/${td_n}31; own 31; tdy --do
check "tidy --do: a folder that is itself a link → stays" '[ -L $ts/s/${td_n}31 ] && [ -f $td/real/scratchpad/f ]'
td_sess $(td_id 32) $tw/it32 $td/precious; td_sess $(td_id 33) $tw/it33 "$ts/s/../../precious/scratchpad"; tdy --do
check "tidy --do: a transcript that names a folder outside the scratch root removes nothing there" '[ -f $td/precious/f ]'

# --- review 30/12: owners that are not plain, links and texts elsewhere, work written meanwhile, the log
td_new; for i in 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54; do td_fold $i; own $i; done; sleep 0.1
ln -s $ts/s/${td_n}40/scratchpad $ts/s/${td_n}54/scratchpad/to40; ln -s f $ts/s/${td_n}54/scratchpad/own         # another folder links to 40
print -r -- "{\"type\":\"attachment\",\"cwd\":\"$tw/q\",\"attachment\":{\"snapshot\":{\"scratchpadDirectory\":\"$ts/s/${td_n}42/scratchpad\"" > $tt/$(td_enc $tw/it42)/$(td_id 92).jsonl   # cut off
td_sess $(td_id 93) $td/other $ts/s/${td_n}43/scratchpad
mkdir -p $tt/$(td_enc $tw/f); print -r -- "{\"type\":\"user\",\"cwd\":\"$tw/f\",\"text\":\"ls $ts/s/${td_n}44/scratchpad\"}" > $tt/$(td_enc $tw/f)/$(td_id 94).jsonl; td_live $PPID $(td_id 94) $tw/f f
mkdir -p $tp/fixtures; echo "{\"src\": \"$ts/s/${td_n}45/scratchpad/a\"}" > $tp/fixtures/a.json; tg $tp add fixtures; tg $tp commit -q -m fix
echo "cp $ts/s/${td_n}46/scratchpad/x ." > $tst/launch-x.sh
echo "$ts/s/${td_n}47/" >> $tp/docs/briefs/a.md; tg $tp stash push -q -m probe-tidy
echo "$ts/s/${td_n}53/" > $tp/new.txt; tg $tp stash push -q -u -m probe-tidy2
mkdir -p $tp/web; ln -s $ts/s/${td_n}41/scratchpad $tp/web/node_modules   # after the stash: it would take the link along
mkdir -p $ts/s/${td_n}48/scratchpad/node_modules; git clone -q $td/origin.git $ts/s/${td_n}48/scratchpad/node_modules/lib
mkdir -p $ts/s/${td_n}49/scratchpad/SourcePackages/checkouts; git clone -q $td/origin.git $ts/s/${td_n}49/scratchpad/SourcePackages/checkouts/lib; tg $ts/s/${td_n}49/scratchpad/SourcePackages/checkouts/lib commit -q --allow-empty -m mine
mv $tr_ $td/away; mkdir $tr_; tdy --do; check "tidy: no live session in the registry at all → nothing removed, exit 1" '[ $rc = 1 ] && there 50 && [[ $out == *registry* ]]'; rmdir "${tr_:?}"; mv $td/away $tr_
: > $tst/tidy.log; chmod 400 $tst/tidy.log; tdy --do; check "tidy --do: the log cannot be written → nothing removed, exit 1" '[ $rc = 1 ] && there 50 && there 51'; chmod 600 $tst/tidy.log
# the first rm writes into one folder that is still to go
mkdir $td/bin; printf '#!/bin/zsh\nfor i in 50 51; do f=%s/s/%s$i/scratchpad; [[ "$*" == *%s$i* ]] || { [ -d $f ] && [ ! -e %s/once ] && { echo late > $f/late; touch -t %s $f/late; touch %s/once; } }; done\nexec /bin/rm "$@"\n' $ts $td_n $td_n $td $(date -j -f %s $((td_later - 60)) +%Y%m%d%H%M) $td > $td/bin/rm; chmod +x $td/bin/rm
PATH=$td/bin:$PATH tdy --do
check "tidy --do: written into after the check → stays" '[ $(ls -d $ts/s/${td_n}5[01]/scratchpad/late 2>/dev/null | wc -l) -eq 1 ]'
check "tidy --do: another scratch folder links to it → stays" 'there 40'
check "tidy --do: a node_modules link in a worktree leads to it → stays" 'there 41'
check "tidy --do: a cut-off owner line → stays" 'there 42'
check "tidy --do: another project's session owns it too → stays" 'there 43'
check "tidy --do: a live session names it (a fork) → stays" 'there 44'
check "tidy --do: cited in a fixture, a state script, a stash (also its untracked part) → stays" 'there 45 && there 46 && there 47 && there 53'
check "tidy --do: a clone in node_modules, a package checkout with own commits → stays" 'there 48 && there 49'
check "tidy --do: a folder with only its own links goes" 'gone 54 && gone 52'
td_free=100000000 td_now= tdy; check "tidy: disk short → the GB of our own newer folders too" '[ $(print -r -- "$out" | grep -c "ended less than 7 days ago: .* KB") = 1 ]'

# second review: chains of links, links in node_modules, subagents, second owners of the old layout, stashes in a package checkout
td_new; for i in 55 56 57 58 59 60; do td_fold $i; own $i; done
mkdir $td/away; ln -s $td/away $ts/s/${td_n}55/scratchpad/hop; ln -s $ts/s/${td_n}55/scratchpad/hop $tp/chain
mkdir -p $tp/web/node_modules/@a; ln -s $ts/s/${td_n}56/scratchpad $tp/web/node_modules/@a/pkg
td_sess $(td_id 96) $tw/g $td/none; td_live $PPID $(td_id 96) $tw/g g; mkdir -p $tt/$(td_enc $tw/g)/$(td_id 96)/subagents; echo "$ts/s/${td_n}57/" > $tt/$(td_enc $tw/g)/$(td_id 96)/subagents/agent-1.jsonl
co=$ts/s/${td_n}58/scratchpad/SourcePackages/checkouts; mkdir -p $co; git clone -q $td/origin.git $co/lib; echo mine >> $co/lib/.gitignore; tg $co/lib stash push -q -m mine
for i in 97 98; do old=$ts/$(td_enc $tw/h)/$(td_id $i); mkdir -p $old/scratchpad; echo x > $old/scratchpad/f; td_sess $(td_id $i) $tw/h $old/scratchpad; done
td_sess $(td_id 89) $tw/h2 $ts/$(td_enc $tw/h)/$(td_id 97)/scratchpad; touch -t $(date -j -f %s $((td_later - 3600)) +%Y%m%d%H%M) $tt/$(td_enc $tw/h2)/$(td_id 89).jsonl   # ended an hour ago
mkdir $ts/s/shut; chmod 000 $ts/s/shut; tdy --do; check "tidy: a scratch folder whose links cannot be read → nothing removed, exit 1" '[ $rc = 1 ] && there 59 && there 60'; chmod 700 $ts/s/shut
# the first rm starts a process in the folder that is next
mkdir $td/bin; printf '#!/bin/zsh\nfor i in 59 60; do f=%s/s/%s$i/scratchpad; [[ "$*" == *%s$i* ]] || { [ -d $f ] && [ ! -e %s/once ] && { touch %s/once; cd $f; sleep 300 >/dev/null 2>&1 </dev/null & echo $! >> %s/td-pids; cd /; }; }; done\nexec /bin/rm "$@"\n' $ts $td_n $td_n $td $td $tmp > $td/bin/rm; chmod +x $td/bin/rm
PATH=$td/bin:$PATH tdy --do
check "tidy --do: a process that starts in it after the check → stays" '[ -e $td/once ] && [ $(ls -d $ts/s/${td_n}{59,60} 2>/dev/null | wc -l) -eq 1 ]'
check "tidy --do: a link that only passes through it → stays" 'there 55'
check "tidy --do: a package link in node_modules leads to it → stays" 'there 56'
check "tidy --do: a live session's subagent names it → stays" 'there 57'
check "tidy --do: a package checkout with a stash → stays" 'there 58'
check "tidy --do: old layout: goes; a second owner that just ended → stays" '[ ! -e $ts/$(td_enc $tw/h)/$(td_id 98) ] && [ -f $ts/$(td_enc $tw/h)/$(td_id 97)/scratchpad/f ]'

# third review: find that dies without a word, the same session id in another project, a link made during the run, edits in a package checkout
td_new; for i in 62 63 64 65 66 69; do td_fold $i; own $i; done
ln -s $ts/s/${td_n}62/scratchpad $ts/s/${td_n}63/scratchpad/to62
mkdir -p $tt/$(td_enc $td/other); print -r -- "{\"type\":\"attachment\",\"cwd\":\"$td/other\",\"attachment\":{\"snapshot\":{\"scratchpadDirectory\":\"$ts/s/${td_n}64/scratchpad\"}}}" > $tt/$(td_enc $td/other)/$(td_id 64).jsonl
co=$ts/s/${td_n}66/scratchpad/SourcePackages/checkouts; mkdir -p $co; git clone -q $td/origin.git $co/lib; echo mine >> $co/lib/.gitignore
co=$ts/s/${td_n}69/scratchpad/SourcePackages/checkouts; mkdir -p $co; git clone -q $td/origin.git $co/lib; echo mine > $co/lib/new; git -C $co/lib config status.showUntrackedFiles no
mkdir $td/bin; printf '#!/bin/zsh\nexit 1\n' > $td/bin/find; chmod +x $td/bin/find
PATH=$td/bin:$PATH tdy --do; check "tidy: find fails without a word → nothing removed, exit 1" '[ $rc = 1 ] && there 62 && there 65'
printf '#!/bin/zsh\nkill -9 $$\n' > $td/bin/find
PATH=$td/bin:$PATH tdy --do; check "tidy: find is killed → nothing removed, exit 1" '[ $rc = 1 ] && there 62 && there 65'
tdy --do
check "tidy --do: the same session id in another project → stays" 'there 64'
check "tidy --do: a package checkout with uncommitted edits or an untracked file → stays" 'there 66 && there 69'
check "tidy --do: the others of these go or stay as before" 'there 62 && gone 63 && gone 65'
td_new; for i in 67 68; do td_fold $i; own $i; done; mkdir $td/bin   # the first rm makes a link to the folder that is next
printf '#!/bin/zsh\nfor i in 67 68; do f=%s/s/%s$i/scratchpad; [[ "$*" == *%s$i* ]] || { [ -d $f ] && [ ! -e %s/once ] && { touch %s/once; ln -s $f %s/late-link; }; }; done\nexec /bin/rm "$@"\n' $ts $td_n $td_n $td $td $tp > $td/bin/rm; chmod +x $td/bin/rm
td_look=0; PATH=$td/bin:$PATH tdy --do; unset td_look
check "tidy --do: a link made during the run, looked at again → stays" '[ -e $tp/late-link/f ]'

# --- browser profiles in scratch folders that stay (31/12: 113 of them held 16 of the 18 GB)
td_new; for i in 70 71 72 73 74 75 76 77 78 79 81; do td_fold $i; own $i; done
prof() {  # prof <path below the scratch root>: what Chrome leaves
  mkdir -p "$ts/s/$1/Default/Cache" "$ts/s/$1/component_crx_cache"; echo '{}' > "$ts/s/$1/Local State"; echo c > "$ts/s/$1/Default/Cache/f"
}
P=$td_n
prof ${P}70/scratchpad/walk/any-name; echo png > $ts/s/${P}70/scratchpad/walk/shot.png                          # plain, with a neighbour
prof ${P}71/scratchpad/chrome; td_live $$ $(td_id 71) $tw/it71 it71                                             # live session
prof ${P}72/scratchpad/chrome; echo mine > $ts/s/${P}72/scratchpad/chrome/report.csv                            # holds something else
prof ${P}73/scratchpad/chrome; echo "profile $ts/s/${P}73/scratchpad/chrome/Default" > $tp/docs/briefs/p.md      # named itself
prof ${P}74/scratchpad/chrome; echo "see $ts/s/${P}74/scratchpad/shot.png" > $tp/docs/briefs/q.md                # only its neighbour is named
prof ${P}75/scratchpad/chrome; (cd $ts/s/${P}75/scratchpad/chrome && exec -a "probe-tidyprof-$$" sleep 300) & echo $! >> $tmp/td-pids; td_pp=$!
prof ${P}76/scratchpad/chrome; ln -s $ts/s/${P}76/scratchpad/chrome/Default $tp/to-prof
prof ${P}77/scratchpad/chrome; git init -q $ts/s/${P}77/scratchpad/chrome/Default/clone
mkdir -p $ts/s/${P}78/scratchpad/chrome-profile/Default; echo x > $ts/s/${P}78/scratchpad/chrome-profile/f       # only the name of one
prof ${P}79/scratchpad; prof ${P}80/scratchpad/chrome; td_sess $(td_id 80) $td/other $ts/s/${P}80/scratchpad     # the scratchpad itself; another project
prof ${P}81/scratchpad/chrome; ln -s some-host-$$ $ts/s/${P}81/scratchpad/chrome/SingletonLock                   # the pid in Chrome's own lock still runs
for x in AbCd12 ZzZz99 Full01; do mkdir $td/tmp/com.google.Chrome.$x; echo s > $td/tmp/com.google.Chrome.$x/SingletonSocket; ln -s 123 $td/tmp/com.google.Chrome.$x/SingletonCookie; done
ln -s $td/tmp/com.google.Chrome.AbCd12/SingletonSocket $ts/s/${P}70/scratchpad/walk/any-name/SingletonSocket
echo mine > $td/tmp/com.google.Chrome.Full01/notes; ln -s $td/tmp/com.google.Chrome.Full01/SingletonSocket $ts/s/${P}74/scratchpad/chrome/SingletonSocket
td_ago() { touch -t $(date -j -f %s $((td_later - $1)) +%Y%m%d%H%M) "${@:2}"; }                                  # td_ago <seconds> <file>…
td_ago 7200 $tt/*/*.jsonl                                                                                       # ended two hours ago: the folders stay
is() { [ -e "$ts/s/${P}$1/Local State" ]; }
sleep 0.3; tdy
check "tidy: browser profiles in the report by item, no path, nothing removed" '[ $rc = 0 ] && [[ $out == *"browser profiles left by ended sessions: 2 may go ("*"it70 1 ("* ]] && [[ $out != *any-name* ]] && is 70/scratchpad/walk/any-name && [ ! -e $tst/tidy.log ]'
td_lsof=/usr/bin/false tdy --do; check "tidy: no list of open files → no profile removed" '[ $rc = 1 ] && is 70/scratchpad/walk/any-name'
tdy --do
check "tidy --do: a Chrome profile goes by what is in it, its neighbours and its folder stay" '! is 70/scratchpad/walk/any-name && [ -f $ts/s/${P}70/scratchpad/walk/shot.png ] && there 70 && grep -q "	browser profile	.*any-name	.*$(td_id 70)" $tst/tidy.log'
check "tidy --do: a live session's profile, another project's → stay" 'is 71/scratchpad/chrome && is 80/scratchpad/chrome'
check "tidy --do: a profile that holds something else → stays, counted" '[ -f $ts/s/${P}72/scratchpad/chrome/report.csv ] && [[ $out == *"holds more than a profile"* ]]'
check "tidy --do: a text names the profile → stays; one that names only its neighbour does not keep it" 'is 73/scratchpad/chrome && ! is 74/scratchpad/chrome && there 74'
check "tidy --do: a process works in the profile, a link leads into it, a git checkout is in it → stay" 'is 75/scratchpad/chrome && is 76/scratchpad/chrome && is 77/scratchpad/chrome'
check "tidy --do: a folder that is only named like a profile, the scratchpad itself → stay" '[ -f $ts/s/${P}78/scratchpad/chrome-profile/f ] && is 79/scratchpad'
check "tidy --do: the process in Chrome's own lock still runs → stays" 'is 81/scratchpad/chrome && [[ $out == *"its Chrome still runs"* ]]'
check "tidy --do: the small Chrome folder in the temp folder goes with its profile, one nothing names or with a file more stays" '[ ! -e $td/tmp/com.google.Chrome.AbCd12 ] && [ -d $td/tmp/com.google.Chrome.ZzZz99 ] && [ -f $td/tmp/com.google.Chrome.Full01/notes ] && [[ $out == *"small Chrome folders in the temp folder: 2 "* ]]'
kill $td_pp 2>/dev/null
td_new_prof=$ts/s/${P}70/scratchpad/new; td_t70=$tt/$(td_enc $tw/it70)/$(td_id 70).jsonl
prof ${P}70/scratchpad/new; td_ago 600 $td_t70; tdy --do
check "tidy --do: a session that ended ten minutes ago keeps its profile" 'is 70/scratchpad/new && [[ $out == *"less than 60 minutes ago"* ]]'
td_ago 7200 $td_t70; td_ago 600 $td_new_prof/Default/Cache/f; tdy --do
check "tidy --do: a profile written ten minutes ago stays" 'is 70/scratchpad/new'
prof ${P}70/scratchpad/new; td_ago 7200 $td_t70
for x in "$td it70" "$tw/it70/web any"; do
  td_live $PPID $(td_id 89) ${=x}; tdy; td_rep=$out; tdy --do
  check "tidy: a newer live session works on the same item (${x##* }) → what its ended session left stays, and is not listed" 'is 70/scratchpad/new && [[ $td_rep == *"a live session works on the same item"* && $td_rep != *"it70 1 ("* ]]'
done
tdy --do --item it70; check "tidy --item: a live session still works on it → its profile stays" 'is 70/scratchpad/new'
td_now=$((td_later + 9*86400)) tdy --do; check "tidy --do: ... its scratch folder too, however old" 'there 70 && is 70/scratchpad/new'
td_live $PPID $(td_id 89) $tw/it700 it700; tdy; check "tidy: a live session of an item with a longer name keeps nothing of it" '[[ $out == *"it70 1 ("* ]]'
mkdir -p $tt/$(td_enc $tw/v); print -r -- "{\"type\":\"user\",\"cwd\":\"$tw/v\",\"text\":\"$td_new_prof\"}" > $tt/$(td_enc $tw/v)/$(td_id 88).jsonl; td_live $PPID $(td_id 88) $tw/v v
tdy --do --item it70; check "tidy --item: a live session names the profile → stays" 'is 70/scratchpad/new'
rm "${tr_:?}/${PPID:?}.json"; tdy --do --item it70
check "tidy --item: that item's profiles go at once, one line for all" '! is 70/scratchpad/new && there 70 && [[ $out == *"tidy: 1 browser profile of it70 removed ("* ]] && [[ $out != *"$ts"* ]]'

# --- worktrees and branches
td_new
twt() { tg $tp worktree add -q $1 -b $2; tg $1 commit -q --allow-empty -m "$2"; }
land() { tg $tp merge -q --no-ff -m m $1; }
D=andy-2026-12-01
twt $tw/done1 $D-done1; land $D-done1
twt $tw/dirty $D-dirty; land $D-dirty; echo x > $tw/dirty/new
twt $tw/open $D-open
twt $tw/liv $D-liv; land $D-liv; td_live $$ $(td_id 40) $tp liv
twt $td/review-t1 $D-t1; land $D-t1
mkdir -p $td/schuco-keep; twt $td/schuco-keep/w $D-k; land $D-k
for b in $D-old $D-liv2 feature-x; do tg $tp branch $b $D-done1; done; td_live $PPID $(td_id 41) $tp liv2
tg $tp branch $D-wip $D-open; tg $tp push -q origin main $D-old; tg $tp fetch -q
sha=$(git -C $tp rev-parse $D-old); tdy
check "tidy: worktrees and branches in the report, nothing done" '[ -d $tw/done1 ] && [[ $out == *"worktrees: 1 may go"*done1* && $out == *"merged branches: 1 may go"* ]] && git -C $tp rev-parse -q --verify $D-old >/dev/null'
tdy --do; has() { git -C $tp show-ref -q --verify refs/heads/$1; }
check "tidy --do: a landed worktree goes, logged" '[ ! -e $tw/done1 ] && grep -q "	worktree	$tw/done1	.*KB" $tst/tidy.log'
check "tidy --do: uncommitted, not landed, a live session's → stay" '[ -f $tw/dirty/new ] && [ -d $tw/open ] && [ -d $tw/liv ]'
check "tidy --do: a worktree outside <repo>-wt stays (review trees, schuco-keep)" '[ -d $td/review-t1 ] && [ -d $td/schuco-keep/w ]'
check "tidy --do: a merged branch goes, its commit in the log" '! has $D-old && grep -q "	branch	$D-old	.*$sha" $tst/tidy.log'
check "tidy --do: the branch of the worktree just removed goes too" '! has $D-done1'
check "tidy --do: unmerged, checked out, a live item's, main → stay" 'has $D-wip && has $D-open && has $D-dirty && has $D-liv2 && has main'
check "tidy --do: a merged branch this skill did not name → stays, owner unknown" 'has feature-x && [[ $out == *"owner unknown"*feature-x* ]]'
check "tidy --do: origin's branches stay" 'git -C $td/origin.git show-ref -q --verify refs/heads/$D-old'
kept_ref() { [ -n "$1" ] && [ -n "$(git -C $tp for-each-ref --contains $1 refs/tidy)" ]; }   # still reachable
tg $tp worktree add -q --detach $tw/refl main; tg $tw/refl commit -q --allow-empty -m base2; echo w > $tw/refl/w; tg $tw/refl add w; tg $tw/refl commit -q -m lost; refl=$(git -C $tw/refl rev-parse HEAD); tg $tw/refl checkout -q --detach origin/main
twt $tw/rev $D-rev; echo v > $tw/rev/v; tg $tw/rev add v; tg $tw/rev commit -q -m v; tg $tw/rev revert --no-edit HEAD >/dev/null; rev=$(git -C $tw/rev rev-parse HEAD); tg $tw/rev reset -q --hard main; tg $tw/rev commit -q --allow-empty -m v2; land $D-rev
tg $tp branch $D-moved main; moved=$(tg $tp commit-tree -p main -m moved "main^{tree}"); tg $tp branch -q -f $D-moved $moved; tg $tp branch -q -f $D-moved main   # only the branch's own reflog has it
twt $tw/plain $D-plain; plain=$(tg $tw/plain rev-parse HEAD); tg $tw/plain reset -q --hard main; tg $tp update-ref refs/tidy main
out=$($skill/worktree-done.sh $tw/plain 2>&1); rc=$?; check "worktree-done: a commit that cannot be kept → the worktree stays" '[ $rc = 3 ] && [ -d $tw/plain ] && [[ $out == *"reflog"* ]]'
out=$($skill/worktree-done.sh $tw/plain --careful --dry 2>&1); check "worktree-done --dry: writes no ref" '[ $(git -C $tp for-each-ref refs/tidy | wc -l) -eq 1 ]'
tg $tp push -q origin main; tg $tp fetch -q; tdy --do; check "tidy --do: a branch whose left commits cannot be kept → stays" 'has $D-moved && [ -d $tw/rev ] && [[ $out == *"$D-moved not removed"*reflog* ]]'; tg $tp update-ref -d refs/tidy
$skill/worktree-done.sh $tw/plain >/dev/null; check "worktree-done, plain form: a commit left by reset is kept under refs/tidy" '[ ! -e $tw/plain ] && kept_ref $plain'
twt $tw/reb $D-reb; echo r > $tw/reb/r; tg $tw/reb add r; tg $tw/reb commit -q -m r; tg $tp commit -q --allow-empty -m later; tg $tw/reb rebase -q main; land $D-reb
twt $tw/squ $D-squ; echo s > $tw/squ/s; tg $tw/squ add s; tg $tw/squ commit -q -m s; tg $tw/squ reset -q --soft main; tg $tw/squ commit -q -m s2; land $D-squ; tg $tp push -q origin main; tg $tp fetch -q; tdy --do
check "tidy --do: commits only the reflog of a worktree or a branch knows → kept under refs/tidy" '[ ! -e $tw/refl ] && [ ! -e $tw/rev ] && ! has $D-moved && ! has $D-rev && kept_ref $refl && kept_ref $rev && kept_ref $moved'
check "tidy --do: rebased or squashed, then landed → goes" '[ ! -e $tw/reb ] && [ ! -e $tw/squ ]'
# third review: a stopped rebase with an autostash, refs only the worktree has, a worktree whose folder was moved
twt $tw/stop $D-stop; echo a > $tw/stop/a; tg $tw/stop add a; tg $tw/stop commit -q -m a; land $D-stop; tg $tp push -q origin main; tg $tp fetch -q
echo mine >> $tw/stop/a; GIT_SEQUENCE_EDITOR='f() { echo break > "$1"; }; f' tg $tw/stop rebase -q -i --autostash HEAD >/dev/null 2>&1
out=$($skill/worktree-done.sh $tw/stop 2>&1); rc=$?
check "worktree-done: a rebase stopped halfway holds an autostash → stays, said" '[ -f "$(git -C $tw/stop rev-parse --absolute-git-dir)/rebase-merge/autostash" ] && [ $rc = 3 ] && [[ $out == *"halfway"* ]]'
tdy --do; check "tidy --do: a rebase stopped halfway → stays" '[ -d $tw/stop ]'
tg $tw/stop rebase --abort >/dev/null 2>&1; tg $tw/stop checkout -q -- a
twt $tw/wref $D-wref; land $D-wref; wref=$(tg $tp commit-tree -p main -m wref "main^{tree}"); tg $tw/wref update-ref refs/worktree/save $wref
$skill/worktree-done.sh $tw/wref >/dev/null; check "worktree-done: a commit only refs/worktree has → kept under refs/tidy" '[ ! -e $tw/wref ] && kept_ref $wref'
tg $tp worktree add -q --detach $tw/away main; tg $tw/away commit -q --allow-empty -m only-here; away=$(git -C $tw/away rev-parse HEAD); mv $tw/away $td/moved
$skill/worktree-done.sh --sweep $tp >/dev/null; check "worktree-done --sweep: a moved worktree keeps its entry and its commit" '[ "$(git -C $td/moved rev-parse HEAD 2>/dev/null)" = $away ]'
tdy --do; tdy --do; check "tidy --do: a second run finds nothing more" '[ $rc = 0 ] && [[ $out == *"merged branches: 0 "* && $out == *"worktrees: 0 "* ]]'

# --- processes
td_new; td_sess $(td_id 50) $tw/a $ts/s/${td_n}50/scratchpad; td_sess $(td_id 51) $tw/b $ts/s/${td_n}51/scratchpad
td_sess $(td_id 52) $td/other $ts/s/${td_n}52/scratchpad; td_live $$ $(td_id 51) $tw/b b
# node, because macOS hides the environment of its own programs (sleep) from ps
orphan() {  # orphan <key> <argv0> <session id> [<starter pid>]: a process whose parent is gone
  (cd $td && CLAUDE_CODE_SESSION_ID=$3 CLAUDE_PID=${4:-999999} zsh -c "exec -a '$2 probe-tidy$1-$$' node -e 'setTimeout(()=>{},300000)'" & echo $! > $td/pid-$1; echo $! >> $tmp/td-pids)
}
alive() { kill -0 $(cat $td/pid-$1) 2>/dev/null; }
orphan srv "node vite dev" $(td_id 50); orphan live "node vite dev" $(td_id 51); orphan oth "node vite dev" $(td_id 52); orphan none "node vite dev" ""
orphan watch "node zalo-watch.mjs vite dev" $(td_id 50); orphan job "node long-job.mjs" $(td_id 50); orphan cl "claude vite dev" $(td_id 50); orphan scr "SCREEN vite dev" $(td_id 50); orphan start "node vite dev" $(td_id 50) $$
orphan dep "node wrangler deploy" $(td_id 50); orphan r2 "/x/node_modules/.bin/wrangler r2 object put" $(td_id 50); orphan vb "node /x/node_modules/vite/bin/vite.js build" $(td_id 50); orphan vc "node vite --mode x build" $(td_id 50)
orphan dirn "node export.mjs --out /x/jest/out" $(td_id 50); orphan cfg "node migrate.mjs --config /x/wrangler.toml" $(td_id 50); orphan chr 'node shot.mjs --browser "Chrome" --headless --user-data-dir=/x' $(td_id 50)
touch "$td/Google Chrome"; orphan chg "$td/Google Chrome --headless --user-data-dir=/x" $(td_id 50); orphan cha "node shot.mjs $td/Google Chrome --headless --user-data-dir=/x" $(td_id 50)
orphan imp "node --import /x/vite migrate.mjs" $(td_id 50); orphan unk "node --some-flag vite migrate.mjs" $(td_id 50); orphan tst "node --import tsx --test a.test.ts" $(td_id 50)
(cd $tp && exec -a "SCREEN probe-tidywin-$$" node -e 'const c=require("child_process").spawn("/bin/sleep",["300"]);require("fs").writeFileSync(process.argv[1],String(c.pid));setTimeout(()=>{},300000)' $td/win-child & echo $! > $td/pid-win; echo $! >> $tmp/td-pids) 
sleep 1; cat $td/win-child >> $tmp/td-pids; td_live $(cat $td/win-child) $(td_id 95) $tp win; tdy
check "tidy: the window of a live session is no leftover" 'alive win && [[ $out != *" $(cat $td/pid-win) "* ]]'
td_min=3600 tdy; check "tidy: a process younger than an hour is not listed" '[[ $out != *"$(cat $td/pid-job) node"* ]]'; tdy
check "tidy: orphan processes in the report, none stopped" '[[ $out == *"processes whose session ended: 3 may go"* ]] && alive srv'
td_min=3600 tdy --do; check "tidy --do: a process younger than an hour stays" 'alive srv'
tdy --do; sleep 0.5
check "tidy --do: the server of an ended session is stopped, by pid, logged" '! alive srv && grep -q "	process	$(cat $td/pid-srv)	" $tst/tidy.log'
check "tidy --do: a live session's, another project's, an unmarked one stay" 'alive live && alive oth && alive none'
check "tidy --do: a deploy, an upload, a build, a job with a server's name in its arguments → stay, listed" 'alive dep && alive r2 && alive vb && alive vc && alive dirn && alive cfg && alive chr && [[ $out == *"look by hand:"*"$(cat $td/pid-dep) node"* ]]'
check "tidy --do: headless Chrome itself and node's test runner are stopped; a script that is given Chrome's path or a flag's value named like a server → stays" '! alive chg && ! alive tst && alive cha && alive imp && alive unk'
check "tidy --do: watchers, claude and screen stay" 'alive watch && alive cl && alive scr'
check "tidy --do: a job that is no known server → stays, listed" 'alive job && [[ $out == *"look by hand:"*"$(cat $td/pid-job) node"* ]]'
check "tidy --do: its starter still runs → stays" 'alive start'
check "tidy: no environment value is printed or logged" '[[ $out != *CLAUDE_* ]] && ! grep -q CLAUDE_ $tst/tidy.log'

# --- one item only (item-close.sh)
done_item() { twt $td/w-$1 $D-$1; land $D-$1; tg $tp worktree remove $td/w-$1; tg $tp push -q origin main; tg $tp fetch -q; }   # done_item <item>: a commit of its own, landed
td_sess $(td_id 60) $tw/it-a $ts/s/${td_n}60/scratchpad; td_sess $(td_id 61) $tw/it-b $ts/s/${td_n}61/scratchpad; td_fold 60; td_fold 61
orphan ia "node vite dev" $(td_id 60); orphan ib "node vite dev" $(td_id 61); done_item it-a; for b in $D-it-b $D-x-it-a; do tg $tp branch $b main; done; sleep 1
td_imin=600 tdy --do --item it-a; check "tidy --item: a process younger than ten minutes stays" 'alive ia'; done_item it-a; td_fold 60
td_min=3600 tdy --do --item it-a; sleep 0.5
check "tidy --item: that item's branch, process and scratch folder, no other's" '! has $D-it-a && has $D-it-b && has $D-x-it-a && ! alive ia && alive ib && gone 60 && there 61'
check "tidy --item: only what was done is printed, and what came free" '[ $(print -r -- "$out" | wc -l) -eq 4 ] && [[ $out == *"tidy: it-a gave back "* ]]'
kill ${(f)"$(cat $td/pid-*)"} 2>/dev/null

# --- the end of an item takes its scratch folder at once, when the item is in main (31/12: 18 GB of one day)
td_new; D=andy-2026-12-01
isess() { td_sess $(td_id $1) $tw/$2 $ts/s/${td_n}$1/scratchpad; td_fold $1; }   # isess NN <item>
isess 62 i-done; isess 63 i-open; isess 64 i-wt; isess 65 i-none; isess 66 i-cite; isess 67 i-live; isess 68 i-far; isess 69 i-git
for i in i-done i-wt i-cite i-live i-git; do done_item $i; done
tg $tp branch $D-i-open $(tg $tp commit-tree -p main -m open "main^{tree}")
tg $tp branch $D-i-far $(tg $tp commit-tree -p main -m far "main^{tree}"); tg $tp push -q origin $D-i-far; tg $tp branch -q -f $D-i-far main; tg $tp fetch -q
tg $tp worktree add -q $tw/i-wt $D-i-wt; echo "see $ts/s/${td_n}66/scratchpad/x.png" > $tp/docs/briefs/i-cite.done.md
td_live $$ $(td_id 67) $tw/i-live i-live; git init -q $ts/s/${td_n}69/scratchpad/clone
td_now=$(date +%s); tdy --item i-done; check "tidy --item without --do: the scratch folder stays" 'there 62'
for i in i-done i-open i-wt i-none i-cite i-live i-far i-git; do tdy --do --item $i; print -r -- "$i: $out" >> $td/iout; done; unset td_now
check "tidy --item: landed, worktree gone → its scratch folder goes the same day, logged" 'gone 62 && grep -q "	scratch	$ts/s/${td_n}62	" $tst/tidy.log'
check "tidy --item: its branch is not in main → stays" 'there 63'
check "tidy --item: its worktree is still there → stays" 'there 64'
check "tidy --item: no branch says that it landed → stays" 'there 65'
check "tidy --item: a text names it → stays, said" 'there 66 && grep -q "^i-cite: .*cited in a text" $td/iout'
check "tidy --item: its session lives → stays" 'there 67'
check "tidy --item: the branch on origin has more → stays" 'there 68'
check "tidy --item: a git checkout in it → stays, said" 'there 69 && grep -q "^i-git: .*holds a git checkout" $td/iout'

# --- a worktree that stays gives back what a build writes again
td_new; printf 'node_modules/\nnode_modules\ndist/\n.wrangler/\n__pycache__/\nwork/\nbuild/\n*.png\n' > $tp/.gitignore
mkdir -p $tp/web/app $tp/tools/cad-import $tp/docs/evidence/x; echo '{}' | tee $tp/web/app/package.json $tp/web/app/package-lock.json $tp/tools/package.json > /dev/null
tg $tp add -A; tg $tp commit -q -m pk; tg $tp push -q origin main; tg $tp fetch -q
heavy_wt() {   # heavy_wt <name>: a worktree not in main, with build folders
  local w=$tw/$1 x; tg $tp worktree add -q $w -b $D-$1; tg $w commit -q --allow-empty -m "$1"
  for x in web/app/node_modules/a web/app/dist tools/node_modules/b .wrangler/state web/app/.wrangler/state tools/cad-import/work/dist tools/cad-import/work/__pycache__ tools/cad-import/__pycache__ docs/evidence/x/dist web/build; do mkdir -p $w/$x; echo data > $w/$x/f; done
  echo mine > $w/notes.txt; echo pic > $w/docs/evidence/x/p.png
}
for i in h-old h-live h-new h-proc h-link h-user; do heavy_wt $i; done
mkdir -p $tp/web/app/node_modules/a; echo shared > $tp/web/app/node_modules/a/f; heavy_wt h-user2; rm -r "${tw:?}/h-user2/web/app/node_modules"; ln -s $tp/web/app/node_modules $tw/h-user2/web/app/node_modules
rm -r "${tw:?}/h-user/web/app/node_modules"; ln -s $tw/h-link/web/app/node_modules $tw/h-user/web/app/node_modules
heavy_wt h-keep; mkdir -p $td/x-keep; tg $tp worktree move $tw/h-keep $td/x-keep/h-keep
td_live $$ $(td_id 70) $tw/h-live h-live
td_sess $(td_id 71) $tw/h-new $ts/s/${td_n}71/scratchpad; touch -t $(date -j -f %s $((td_later - 7200)) +%Y%m%d%H%M) $tt/$(td_enc $tw/h-new)/$(td_id 71).jsonl
(cd $tw/h-proc && exec -a "probe-slim-$$" sleep 300) & echo $! >> $tmp/td-pids; sp=$!; sleep 0.3
nm() { [ -f $tw/$1/web/app/node_modules/a/f ]; }
tdy; check "tidy: the report names the build folders that may go, removes none" 'nm h-old && [[ $out == *"build folders in worktrees that stay: "*" may go ("*h-old* && $out != *"h-live "[0-9]* ]]'
td_lsof=/usr/bin/false tdy --do; check "tidy: lsof gives nothing → no build folder goes" 'nm h-old'
tdy --do; w=$tw/h-old
check "tidy --do: node_modules, dist, .wrangler beside their package, python caches → go, the worktree stays" '[ ! -e $w/web/app/node_modules ] && [ ! -e $w/web/app/dist ] && [ ! -e $w/web/app/.wrangler ] && [ ! -e $w/tools/cad-import/__pycache__ ] && [ -f $w/notes.txt ]'
check "tidy --do: each in the log as slim" 'grep -q "	slim	$w/web/app/node_modules	" $tst/tidy.log'
check "tidy --do: node_modules without a lockfile, .wrangler without a package → stay" '[ -f $w/tools/node_modules/b/f ] && [ -f $w/.wrangler/state/f ]'
check "tidy --do: test inputs, evidence and unlisted folders → stay" '[ -f $w/tools/cad-import/work/dist/f ] && [ -f $w/tools/cad-import/work/__pycache__/f ] && [ -f $w/docs/evidence/x/dist/f ] && [ -f $w/docs/evidence/x/p.png ] && [ -f $w/web/build/f ]'
check "tidy --do: a live session, one that ended an hour ago, a process in it → nothing goes" 'nm h-live && nm h-new && nm h-proc'
check "tidy --do: a link leads to it → stays; the link and what it leads to → stay" 'nm h-link && [ -L $tw/h-user/web/app/node_modules ] && [ -L $tw/h-user2/web/app/node_modules ] && [ -f $tp/web/app/node_modules/a/f ]'
check "tidy --do: another worktree of a *-keep folder → untouched" '[ -f $td/x-keep/h-keep/web/app/node_modules/a/f ]'
kill $sp; tdy --do --item h-new; check "tidy --item: a worktree that stayed gives them back at once" '! nm h-new && nm h-live && [[ $out == *"gave back "* ]]'
echo x > $tw/h-live/web/app/dist/kept; tg $tw/h-live add -f web/app/dist/kept; rm "${tr_:?}/$$.json"; tdy --do
check "tidy --do: a build folder with a file git knows → stays" '[ -f $tw/h-live/web/app/dist/kept ] && ! nm h-live'

# --- "not in main": the same work is in main by another commit, or only a file a build writes differs
td_new; mkdir -p $tp/gen; echo 1 > $tp/gen/pack.ts; echo 1 | tee $tp/docs/idx-c-{same,older,nopush,ahead,more,gone} > $tp/docs/idx; printf 'x\n- Generated files: `gen/pack.ts`, gen/other.ts\n' > $tp/.claude/master-profile.md; tg $tp add -A; tg $tp commit -q -m g; tg $tp push -q origin main; tg $tp fetch -q
cw() { twt $tw/$1 $D-$1; echo "$1" > $tw/$1/docs/$1.md; echo "idx $1" > $tw/$1/docs/idx-$1; tg $tw/$1 add -A; tg $tw/$1 commit -q -m "docs $1"; }   # two files changed
same() { cp $tw/$1/docs/$1.md $tp/docs/; cp $tw/$1/docs/idx-$1 $tp/docs/; tg $tp add -A; tg $tp commit -q -m "same as $1"; }
for i in c-same c-older c-nopush c-ahead c-more c-gone; do cw $i; done
for i in c-same c-older c-nopush c-ahead; do same $i; done; echo newer >> $tp/docs/c-older.md; tg $tp commit -q -am newer
cp $tw/c-more/docs/idx-c-more $tp/docs/; tg $tp commit -q -am "only one of its files"
same c-gone; tg $tw/c-gone rm -q docs/briefs/a.md; tg $tw/c-gone commit -q -m "main still has it"
for i in c-same c-older c-ahead c-more c-gone; do tg $tw/$i push -q origin $D-$i; done; echo z > $tw/c-ahead/docs/c-ahead.md; tg $tw/c-ahead commit -q -am local
twt $tw/c-gen $D-c-gen; land $D-c-gen; echo 2 > $tw/c-gen/gen/pack.ts
twt $tw/c-gen2 $D-c-gen2; land $D-c-gen2; echo 2 > $tw/c-gen2/gen/pack.ts; echo 2 > $tw/c-gen2/docs/idx
twt $tw/c-gen3 $D-c-gen3; land $D-c-gen3; echo new > $tw/c-gen3/gen/other.ts
tg $tp push -q origin main; tg $tp fetch -q
out=$($skill/worktree-done.sh $tw/c-gen --dry 2>&1); check "worktree-done --dry: a generated file does not keep it and is not put back" '[[ $out == *"would remove"* ]] && [ "$(cat $tw/c-gen/gen/pack.ts)" = 2 ]'
csha=$(git -C $tw/c-same rev-parse HEAD); tdy --do
check "tidy --do: pushed, every file it changed is in main with this content → its worktree goes" '[ ! -e $tw/c-same ]'
check "tidy --do: the same when main added to the file since" '[ ! -e $tw/c-older ]'
check "tidy --do: its branch stays, here and on origin" 'has $D-c-same && [ "$(git -C $td/origin.git rev-parse $D-c-same)" = $csha ]'
check "tidy --do: not pushed, or a commit more than origin → stays" '[ -d $tw/c-nopush ] && [ -d $tw/c-ahead ]'
check "tidy --do: one file main never had, or one it deleted that main still has → stays" '[ -d $tw/c-more ] && [ -d $tw/c-gone ]'
check "tidy --do: only a generated file differs → goes" '[ ! -e $tw/c-gen ]'
check "tidy --do: a generated file and another one → stays; a generated name git does not know → stays" '[ -d $tw/c-gen2 ] && [ "$(cat $tw/c-gen2/gen/pack.ts)" = 2 ] && [ -d $tw/c-gen3 ]'

# --- our own names in the temp folder, old caches, and the last line
td_new; mkdir -p $td/tmp $td/cache/our-old/x $td/cache/our-new $td/cache/else; printf 'x\n- Temp names: probe-kind-, ab-, /etc/\n- Cache names: our-\n' > $tp/.claude/master-profile.md
for i in probe-kind-1 probe-kind-new probe-kind-git probe-kind-open other-1 ab-1; do mkdir $td/tmp/$i; echo d > $td/tmp/$i/f; done; echo d > $td/tmp/probe-kind-file
git init -q $td/tmp/probe-kind-git/c; mkdir $td/real; echo d > $td/real/f; ln -s $td/real $td/tmp/probe-kind-link; touch -t $(date -j -f %s $((td_later - 3600)) +%Y%m%d%H%M) $td/tmp/probe-kind-new/f $td/cache/our-new
(cd $td/tmp/probe-kind-open && exec -a "probe-tmp-$$" sleep 300) & echo $! >> $tmp/td-pids; sp=$!; sleep 0.3
tdy; check "tidy: our own names in the temp folder are counted, none removed" '[[ $out == *"temp folder, names of this project: 2 may go ("* ]] && [ -e $td/tmp/probe-kind-1 ]'
check "tidy: old caches are named for a decision, new and other ones are not" '[[ $out == *"For Andy to decide: "*our-old* && $out != *our-new* && $out != *else* ]]'
tdy --do; check "tidy --do: they go, folder and file, logged" '[ ! -e $td/tmp/probe-kind-1 ] && [ ! -e $td/tmp/probe-kind-file ] && grep -q "	temp	$td/tmp/probe-kind-1	" $tst/tidy.log'
check "tidy --do: changed today, a git checkout, in use, a link → stay" '[ -e $td/tmp/probe-kind-new ] && [ -e $td/tmp/probe-kind-git ] && [ -e $td/tmp/probe-kind-open ] && [ -L $td/tmp/probe-kind-link ] && [ -f $td/real/f ]'
check "tidy --do: another name, a name of two letters → stay" '[ -e $td/tmp/other-1 ] && [ -e $td/tmp/ab-1 ]'
check "tidy --do: an old cache is only named" '[ -d $td/cache/our-old/x ]'
check "tidy --do: the last lines say what came free, what stays and what is to decide" '[[ $out == *"Freed "*"Stays: "* && $out == *"For Andy to decide: "* ]]'
kill $sp

# --- --list: the report with paths, for the one who decides. Reading it must not protect what it lists
td_new; D=andy-2026-12-01; P=${td_n}
printf 'x\n- Temp names: probe-kind-\n- Cache names: our-\n' > $tp/.claude/master-profile.md; tg $tp add -A; tg $tp commit -q -m p; tg $tp push -q origin main; tg $tp fetch -q
td_sess $(td_id 30) $tw/l-old $ts/s/${P}30/scratchpad; td_fold 30; td_sess $(td_id 31) $tw/l-prof $ts/s/${P}31/scratchpad; td_fold 31
prof ${P}31/scratchpad/chrome-x; dd if=/dev/zero of=$ts/s/${P}31/scratchpad/chrome-x/Default/big bs=1024 count=3000 2>/dev/null; echo "see $ts/s/${P}31/scratchpad/f" > $tp/docs/briefs/l.md
td_fold 32; td_sess $(td_id 33) $td/other $ts/s/${P}33/scratchpad; td_fold 33                # nobody's; another project's
twt $tw/l-done $D-l-done; land $D-l-done; tg $tp push -q origin main; tg $tp fetch -q; twt $td/l-out $D-l-out
mkdir -p $td/tmp/probe-kind-1 $td/cache/our-old $td/tmp/com.google.Chrome.ZzZz99; echo d > $td/tmp/probe-kind-1/f
tdy --list $td/list.txt; lst=$(cat $td/list.txt 2>/dev/null)
tied=${lst%%"Not tied"*}; loose=${lst#*"Not tied"}
check "tidy --list: path, size, whose and why of what may go, the largest first" '[ $rc = 0 ] && [[ $tied == *"chrome-x"*"l-prof"*"$tw/l-done"* && $tied == *"l-old"* ]] && print -r -- "$tied" | grep -q "^ *[0-9]* MB	.*chrome-x	l-prof, session .*	.*ended"'
check "tidy --list: what no finished session owns stands in its own part" '[[ $loose == *"$td/l-out"* && $loose == *"our-old"* && $loose == *"pro be-kind-1"* && $loose == *"small Chrome folder"* && $loose == *"${P[1,4]} ${P[5,-1]}32"* && $tied != *l-out* && $tied != *our-old* && $tied != *probe-kind* ]]'
check "tidy --list: another project's folder is only counted" '[[ $lst != *"${P[5,-1]}33"* && $loose == *"1 scratch folder"*"other project"* ]]'
check "tidy --list: no id stands in it whole, no path in the output" '! grep -qE "[0-9]{12}|-[0-9a-f]{4}-[0-9a-f]{12}" $td/list.txt && [[ $out != *chrome-x* ]]'
check "tidy --list: nothing is removed" 'there 30 && [ -d $ts/s/${P}31/scratchpad/chrome-x ] && [ -d $tw/l-done ] && [ -e $td/tmp/probe-kind-1 ]'
tdy --list $td/list.txt; check "tidy --list: an existing file is not written over" '[ $rc = 2 ] && [[ $out == *"exists"* ]] && [ "$(cat $td/list.txt)" = "$lst" ]'
tdy --do --list $td/l2.txt; check "tidy --list with --do → usage, nothing removed" '[ $rc = 2 ] && [ ! -e $td/l2.txt ] && there 30'
mkdir -p $tt/$(td_enc $tw/r); { print -r -- "{\"type\":\"user\",\"cwd\":\"$tw/r\"}"; cat $td/list.txt; } > $tt/$(td_enc $tw/r)/$(td_id 34).jsonl; td_live $PPID $(td_id 34) $tw/r r; cp $td/list.txt $tp/docs/briefs/list.md
tdy --do; check "tidy --do: a live session that read the list and a text that holds it protect nothing" 'gone 30 && [ ! -e $ts/s/${P}31/scratchpad/chrome-x ] && there 31'

# --- review of 31/12: nothing goes that a text, a live session or a *-keep folder still holds
td_new; D=andy-2026-12-01; P=${td_n}
td_item() { td_now=$(date +%s) tdy --do --item $1; }
isess 62 research; echo findings > $ts/s/${P}62/scratchpad/report.md; tg $tp branch $D-research main; td_item research
check "tidy --item: an item without a commit of its own in main (a research) → its folder stays, said" 'there 62 && [[ $out == *"scratch folder of research stays"*"no commit of its own"* ]]'
twt $td/w-thrown $D-thrown; echo t > $td/w-thrown/t; tg $td/w-thrown add t; tg $td/w-thrown commit -q -m thrown-away; tg $td/w-thrown reset -q --hard main~0; tg $td/w-thrown reset -q --hard origin/main; tg $tp worktree remove $td/w-thrown; isess 63 thrown; td_item thrown
check "tidy --item: its only commits were thrown away → its folder stays" 'there 63'
done_item part; twt $td/w-part2 $D-part-2; isess 64 part; td_item part
check "tidy --item: a second branch of the item is not in main → its folder stays, said" 'there 64 && [[ $out == *"$D-part-2 is not in main"* ]]'
twt $td/w-reb $D-rebased; echo r > $td/w-reb/r; tg $td/w-reb add r; tg $td/w-reb commit -q -m r; tg $tp commit -q --allow-empty -m later; tg $td/w-reb rebase -q main; land $D-rebased; tg $tp push -q origin main; tg $tp fetch -q; tg $tp worktree remove $td/w-reb; isess 65 rebased; td_item rebased
check "tidy --item: rebased, then landed → its folder goes at once" 'gone 65'
sq() { tg $tp merge -q --squash $D-$1 >/dev/null; tg $tp commit -q -m "squash $1"; tg $tp push -q origin main $D-$1; tg $tp fetch -q; }
twt $td/w-squ $D-squashed; echo q > $td/w-squ/q; tg $td/w-squ add q; tg $td/w-squ commit -q -m q; sq squashed; tg $tp worktree remove $td/w-squ; isess 66 squashed; td_item squashed
check "tidy --item: squashed into main → its folder goes at once" 'gone 66'

own 10; td_fold 10; mkdir $ts/s/${P}10/scratchpad/shots-keep; echo x > $ts/s/${P}10/scratchpad/shots-keep/a.png
own 11; td_fold 11; prof ${P}11/scratchpad/login-keep; prof ${P}11/scratchpad/set-keep/chrome; prof ${P}11/scratchpad/plain; echo "see /s/${P}11/scratchpad/f" > $tp/docs/briefs/c.md
own 12; td_fold 12; git init -q $ts/s/${P}12/scratchpad/clone
tdy --do; check "tidy --do: a *-keep folder in a scratch folder keeps it, said" '[ -f $ts/s/${P}10/scratchpad/shots-keep/a.png ] && [[ $out == *"holds a *-keep folder"* ]]'
check "tidy --do: a profile named *-keep or below such a folder → stays, the one beside it goes" 'is 11/scratchpad/login-keep && is 11/scratchpad/set-keep/chrome && ! is 11/scratchpad/plain'
check "tidy: a scratch folder that stays is not printed with its whole id (it would then be named)" '[[ $out == *"look by hand, holds a git checkout: "* && $out != *"${P}12"* ]]'

# build folders: named by a text, memory or a live session; just written; locked; *-keep; written into right before the removal
td_new; printf 'node_modules/\ndist/\ncoverage/\n' > $tp/.gitignore; mkdir -p $tp/web $td/memory; echo '{}' | tee $tp/web/package.json > $tp/web/package-lock.json; tg $tp add -A; tg $tp commit -q -m p; tg $tp push -q origin main; tg $tp fetch -q
bwt() { twt $tw/$1 $D-$1; mkdir -p $tw/$1/web/dist $tw/$1/web/coverage $tw/$1/web/node_modules/a; echo d | tee $tw/$1/web/dist/f $tw/$1/web/coverage/f > $tw/$1/web/node_modules/a/f; }
bf() { [ -f $tw/$1/web/$2/f ]; }
for i in b-named b-keep b-lock b-now b-late; do bwt $i; done; tg $tp worktree lock $tw/b-lock
echo "proof: $tw/b-named/web/dist/f" > $tp/docs/briefs/b.done.md; echo "schuco-wt/b-named/web/coverage/f" > $td/memory/m.md
mkdir -p $tt/$(td_enc $tw/f); print -r -- "{\"type\":\"user\",\"cwd\":\"$tw/f\",\"text\":\"node $tw/b-now/web/node_modules/a/f\"}" > $tt/$(td_enc $tw/f)/$(td_id 94).jsonl; td_live $PPID $(td_id 94) $tw/f f
td_now=$(date +%s) tdy --do --item b-late; check "tidy --item: a build folder written a moment ago stays, whoever wrote it" 'bf b-late dist && bf b-late node_modules/a'
mkdir $td/bin; printf '#!/bin/zsh\nfor x in dist coverage node_modules/a; do f=%s/b-late/web/$x; [[ "$*" == *b-late/web/${x%%%%/*}* ]] || { [ -d $f ] && [ ! -e %s/once ] && { echo late > $f/late; touch -t %s $f/late; touch %s/once; } }; done\nexec /bin/rm "$@"\n' $tw $td $(date -j -f %s $((td_later - 60)) +%Y%m%d%H%M) $td > $td/bin/rm; chmod +x $td/bin/rm
PATH=$td/bin:$PATH tdy --do
check "tidy --do: a build folder a text or memory names → stays; the one beside them goes" 'bf b-named dist && bf b-named coverage && ! bf b-named node_modules/a'
check "tidy --do: a build folder a live session names → stays; the ones beside it go" 'bf b-now node_modules/a && ! bf b-now dist && [[ $out == *"a live session names it"* ]]'
check "tidy --do: build folders of a locked worktree or one named *-keep → stay" 'bf b-lock dist && bf b-keep dist && bf b-keep node_modules/a'
check "tidy --do: a build folder written into after the check → stays" '[ -e $td/once ] && [ $(ls $tw/b-late/web/{dist,coverage,node_modules/a}/late 2>/dev/null | wc -l) -eq 1 ]'

# the temp folder: named, *-keep, copied with its old date; names lsof and ps write another way
td_new; printf 'x\n- Temp names: probe-kind-\n' > $tp/.claude/master-profile.md; mkdir -p $td/memory
for i in cited memo live x-keep plain; do mkdir $td/tmp/probe-kind-$i; echo d > $td/tmp/probe-kind-$i/f; done
echo "evidence: \$TMPDIR/probe-kind-cited/f" > $tp/docs/briefs/x.done.md; echo "$td/tmp/probe-kind-memo" > $td/memory/m.md
mkdir -p $tt/$(td_enc $tw/f); print -r -- "{\"type\":\"user\",\"cwd\":\"$tw/f\",\"text\":\"$td/tmp/probe-kind-live\"}" > $tt/$(td_enc $tw/f)/$(td_id 94).jsonl; td_live $PPID $(td_id 94) $tw/f f
mkdir $td/srcd; echo a > $td/srcd/a; touch -t 202612010000 $td/srcd/a $td/srcd; cp -Rp $td/srcd $td/tmp/probe-kind-copied; cp -p $td/srcd/a $td/tmp/probe-kind-copied.dat
td_now=$(date +%s) tdy --do; check "tidy --do: copied into the temp folder just now with its old date → stays" '[ -f $td/tmp/probe-kind-copied/a ] && [ -f $td/tmp/probe-kind-copied.dat ]'
tdy --do; tk() { [ -f $td/tmp/probe-kind-$1/f ]; }
check "tidy --do: a temp folder a text, memory or a live session names, or named *-keep → stays; another goes" 'tk cited && tk memo && tk live && tk x-keep && ! tk plain'
rm "${tr_:?}/${PPID:?}.json"; odd=(probe-kind-ảnh $'probe-kind-a\nb' "probe-kind-a b" 'probe-kind-b\c'); for i in $odd; do mkdir "$td/tmp/$i"; (cd "$td/tmp/$i" && exec sleep 300) & echo $! >> $tmp/td-pids; done
own 12; td_fold 12; echo "see /s/${td_n}12/scratchpad/f" > $tp/docs/briefs/c.md; prof "${td_n}12/scratchpad/hồ sơ"; (cd "$ts/s/${td_n}12/scratchpad/hồ sơ" && exec sleep 300) & echo $! >> $tmp/td-pids; sleep 0.4
LC_ALL=C tdy --do; check "tidy --do: in use under a name with other letters, a space, a backslash or a line break → stays, in any locale" 'for i in $odd; do [ -d "$td/tmp/$i" ] || return 1; done; is "12/scratchpad/hồ sơ"'

# worktree-done.sh: edits git was told not to show, a clone in a build folder, work main took back
td_new; printf 'dist/\n.build/\n' > $tp/.gitignore; echo 1 > $tp/a.txt; tg $tp add -A; tg $tp commit -q -m p; tg $tp push -q origin main; tg $tp fetch -q
for i in v-skip v-assume v-sparse v-clone v-pkg; do twt $tw/$i $D-$i; land $D-$i; done; tg $tp push -q origin main; tg $tp fetch -q
tg $tw/v-skip update-index --skip-worktree a.txt; tg $tw/v-assume update-index --assume-unchanged a.txt; echo mine | tee $tw/v-skip/a.txt > $tw/v-assume/a.txt
tg $tw/v-sparse update-index --skip-worktree a.txt; rm "${tw:?}/v-sparse/a.txt"
mkdir -p $tw/v-clone/dist $tw/v-pkg/.build/checkouts; git clone -q $td/origin.git $tw/v-clone/dist/c; tg $tw/v-clone/dist/c commit -q --allow-empty -m only-here; git clone -q $td/origin.git $tw/v-pkg/.build/checkouts/lib
for i in v-skip v-assume v-sparse v-clone v-pkg; do print -r -- "$i: $($skill/worktree-done.sh $tw/$i 2>&1)" >> $td/vout; done
check "worktree-done: an edit git was told not to show (skip-worktree, assume-unchanged) → stays, said" '[ "$(cat $tw/v-skip/a.txt $tw/v-assume/a.txt)" = $'"'mine\nmine'"' ] && [ $(grep -c "^v-[sa][ks].*does not show" $td/vout) = 2 ]'
check "worktree-done: a file a sparse checkout left out does not keep it" '[ ! -e $tw/v-sparse ]'
check "worktree-done: a git clone in a build folder → stays, said; a fetched package without own work does not keep it" '[ -d $tw/v-clone/dist/c ] && grep -q "^v-clone: .*git checkout" $td/vout && [ ! -e $tw/v-pkg ]'
twt $tw/v-back $D-v-back; echo 2 > $tw/v-back/a.txt; tg $tw/v-back commit -q -am e; sq v-back; tg $tp revert --no-edit HEAD >/dev/null; tg $tp push -q origin main; tg $tp fetch -q
$skill/worktree-done.sh $tw/v-back >/dev/null; check "worktree-done: squashed into main and taken back there → not in main, stays" '[ -d $tw/v-back ]'

# what a review found (31/12): a look into the build folders that failed, work taken back in other ways, an old copy of main
td_new; printf 'dist/\n*.pyc\n' > $tp/.gitignore; seq 1 30 | tee $tp/a.txt > $tp/b.txt; echo 1 | tee "$tp/gen a.ts" > $tp/gen.ts; printf 'x\n- Generated files: `gen a.ts`, `gen.ts`\n' > $tp/.claude/master-profile.md
tg $tp add -A; tg $tp commit -q -m p; tg $tp push -q origin main; tg $tp fetch -q
wv() { $skill/worktree-done.sh $tw/$1 2>&1; }; oc() { git clone -q ${2:+--bare} $td/origin.git "$1"; }; own1() { tg "$1" update-ref refs/heads/mine $(tg "$1" commit-tree -m only-here 'HEAD^{tree}'); }
for i in w-args w-many w-quote w-bare w-shut w-mirror w-gen w-sub w-inkeep w-pkgown w-pkgedit; do twt $tw/$i $D-$i; land $D-$i; done; tg $tp push -q origin main; tg $tp fetch -q
oc $tw/w-args/dist/c; own1 $tw/w-args/dist/c; long=${(l:150::x:)}; mkdir $tw/w-args/$long; : > $tw/w-args/$long/{1..9000}.pyc
mkdir -p $tw/w-many/{100..320}/dist; for i in $tw/w-many/*/dist; do : > $i/f; done; oc $tw/w-many/320/dist/c; own1 $tw/w-many/320/dist/c
mkdir -p "$tw/w-quote/q\"x/dist"; oc "$tw/w-quote/q\"x/dist/c"; own1 "$tw/w-quote/q\"x/dist/c"
mkdir $tw/w-bare/dist; oc $tw/w-bare/dist/c.git bare; own1 $tw/w-bare/dist/c.git
mkdir -p $tw/w-shut/dist/in; echo x > $tw/w-shut/dist/f; chmod 000 $tw/w-shut/dist/in
mkdir -p $tw/w-mirror/dist/SourcePackages/repositories; oc $tw/w-mirror/dist/SourcePackages/repositories/lib-1 bare
mkdir -p $tw/w-inkeep/dist/pics-keep $tw/w-pkg{own,edit}/dist/SourcePackages/checkouts; echo p > $tw/w-inkeep/dist/pics-keep/p
for i in own edit; do oc $tw/w-pkg$i/dist/SourcePackages/checkouts/lib; done; tg $tw/w-pkgown/dist/SourcePackages/checkouts/lib commit -q --allow-empty -m only-here; echo e >> $tw/w-pkgedit/dist/SourcePackages/checkouts/lib/a.txt
for i in w-inkeep w-pkgown w-pkgedit; do wv $i >/dev/null; check "worktree-done: a *-keep folder, a fetched package with own work in a build folder → stays ($i)" '[ -d $tw/$i/dist ]'; done
for i in w-args w-many w-quote w-bare; do out=$(wv $i); check "worktree-done: a clone with its own commit in a build folder → stays, said ($i)" '[ -d $tw/$i ] && [[ $out == *"git checkout"* ]]'; done
out=$(wv w-shut); check "worktree-done: a build folder that cannot be read → stays, said" '[ -d $tw/w-shut ] && [[ $out == *"cannot be read"* ]]'; chmod 755 $tw/w-shut/dist/in
wv w-mirror >/dev/null; check "worktree-done: SwiftPM's own copy of a package does not keep it" '[ ! -e $tw/w-mirror ]'
echo 2 > "$tw/w-gen/gen a.ts"; wv w-gen >/dev/null; check "worktree-done: a generated file with a space in its name does not keep it" '[ ! -e $tw/w-gen ]'
echo 2 > $tw/w-sub/gen.ts; mkdir $td/bin2; printf '#!/bin/zsh\n[[ "$*" == *"worktree remove"* ]] && exit 128\nexec %s "$@"\n' $(whence -p git) > $td/bin2/git; chmod +x $td/bin2/git
PATH=$td/bin2:$PATH wv w-sub >/dev/null; check "worktree-done: git does not remove it → the generated file is as it was" '[ "$(cat $tw/w-sub/gen.ts)" = 2 ]'
edit() { sed -i '' "$2" $1/${4-a}.txt; tg $1 commit -q -am "$3"; }
for i in w-later w-part w-ours w-stale w-mode w-modeback; do twt $tw/$i $D-$i; done
edit $tw/w-later 's/^5$/five/' e; sq w-later; edit $tp 's/^25$/later/' n
edit $tw/w-part 's/^9$/nine/' e b; sq w-part; edit $tp 's/^20$/later/' n b; tg $tp revert --no-edit HEAD^ >/dev/null
echo ours > $tw/w-ours/o.txt; tg $tw/w-ours add o.txt; tg $tw/w-ours commit -q -m o; tg $tw/w-ours push -q origin $D-w-ours
tg $tp checkout -q -b side; echo ours > $tp/o.txt; tg $tp add o.txt; tg $tp commit -q -m side; tg $tp checkout -q main; echo other > $tp/o.txt; tg $tp add o.txt; tg $tp commit -q -m other; tg $tp merge -q -s ours -m m side
printf 'm\n' | tee $tp/m1 > $tp/m2; tg $tp add m1 m2; tg $tp commit -q -m m; for i in 1:w-mode 2:w-modeback; do tg $tw/${i#*:} reset -q --hard main; chmod +x $tw/${i#*:}/m${i%:*}; tg $tw/${i#*:} commit -q -am x; sq ${i#*:}; done; tg $tp revert --no-edit HEAD >/dev/null
echo s > $tw/w-stale/s.txt; tg $tw/w-stale add s.txt; tg $tw/w-stale commit -q -m s; sq w-stale
out=$(wv w-later); check "worktree-done: squashed into main, another line changed there since → goes" '[ ! -e $tw/w-later ]'
out=$(wv w-part); check "worktree-done: squashed, another line changed, then taken back → stays" '[ -d $tw/w-part ] && [[ $out == *"not in main"* ]]'
out=$(wv w-ours); check "worktree-done: main only ever had other content (merged with -s ours) → stays" '[ -d $tw/w-ours ] && [[ $out == *"not in main"* ]]'
wv w-mode >/dev/null; wv w-modeback >/dev/null; check "worktree-done: a branch that only made a file executable: squashed → goes, taken back → stays" '[ ! -e $tw/w-mode ] && [ -d $tw/w-modeback ]'
out=$($skill/worktree-done.sh $tw/w-stale --dry); check "worktree-done: squashed, main here as on origin → would go" '[[ $out == "would remove"* ]]'
git clone -q $td/origin.git $td/else; tg $td/else revert --no-edit HEAD >/dev/null; tg $td/else push -q origin main
out=$(wv w-stale); check "worktree-done: taken back on origin, not fetched here → stays" '[ -d $tw/w-stale ] && [[ $out == *"not in main"* ]]'
twt $tw/w-ask $D-w-ask; land $D-w-ask; out=$($skill/worktree-done.sh --same $tw/w-ask "" 2>&1); rc=$?; check "worktree-done --same without a branch: usage, removes nothing" '[ $rc = 2 ] && [ -d $tw/w-ask ]'

# second look (31/12): only a part taken back, a neighbour line changed too; what is still there goes; links and several generated files
td_new; for i in 1 2 3 4 5 6 7 8; do seq 1 30 > $tp/r$i.txt; done; for i in 1 2 3 4; do print -l "f$i() {" "  b$i" "}" ""; done > $tp/r9.txt
echo 1 | tee $tp/gen.ts > $tp/gen2.ts; echo OUT > $td/out; ln -s $td/out $tp/gen-link; printf 'x\n- Generated files: gen.ts, gen-link, gen2.ts\n' > $tp/.claude/master-profile.md
tg $tp add -A; tg $tp commit -q -m p; tg $tp push -q origin main; tg $tp fetch -q
wv() { $skill/worktree-done.sh $tw/$1 2>&1; }; ed() { sed -i '' "$3" $1/$2.txt; tg $1 commit -q -am "$3"; }
for i in y-near y-half y-adapt y-stay y-mode y-ins y-add y-addcut y-rewr y-new; do twt $tw/$i $D-$i; done
ed $tw/y-near r1 's/^5$/WORK/'; sq y-near; ed $tp r1 's/^6$/six/'; ed $tp r1 's/^WORK$/5/'
ed $tw/y-half r2 's/^5$/WORKA/;s/^20$/WORKB/'; sq y-half; ed $tp r2 's/^WORKB$/20/'
ed $tw/y-adapt r3 's/^5$/WORKA/;s/^20$/WORKB/'; sq y-adapt; ed $tp r3 's/^WORKA$/5/;s/^WORKB$/20/;s/^21$/x/'
ed $tw/y-stay r4 's/^5$/WORKA/;s/^20$/WORKB/'; sq y-stay; ed $tp r4 's/^12$/x/'
chmod +x $tw/y-mode/r5.txt; tg $tw/y-mode commit -q -am x; sq y-mode; ed $tp r5 's/^9$/nine/'
awk '{print} /^}$/ && ++n==2 {print "# WORK"}' $tp/r9.txt > $tw/y-ins/r9.txt; tg $tw/y-ins commit -q -am w; sq y-ins; ed $tp r9 's/^  b1$/  bb/'
for i in y-add y-addcut; do seq 1 9 > $tw/$i/$i.txt; tg $tw/$i add -A; tg $tw/$i commit -q -m a; sq $i; done; echo more >> $tp/y-add.txt; tg $tp commit -q -am more; ed $tp y-addcut '/^4$/d'
ed $tw/y-rewr r6 's/^5$/WORK/'; sq y-rewr; echo all-new > $tp/r6.txt; tg $tp commit -q -am rewritten
tg $tp push -q origin main; tg $tp fetch -q
for i in near half adapt addcut rewr; do out=$(wv y-$i); check "worktree-done: squashed, then taken back beside another change or in part, or written new → stays ($i)" '[ -d $tw/y-$i ] && [[ $out == *"not in main ("* ]]'; done
for i in stay mode ins add; do wv y-$i >/dev/null; check "worktree-done: squashed, still whole in main though the file went on → goes ($i)" '[ ! -e $tw/y-$i ]'; done
echo n > $tw/y-new/n.txt; tg $tw/y-new add n.txt; tg $tw/y-new commit -q -m n; tg $tw/y-new push -q origin $D-y-new; tg $tp fetch -q; oldmain=$(git -C $tp rev-parse origin/main)
git clone -q $td/origin.git $td/else; echo n > $td/else/n.txt; tg $td/else add n.txt; tg $td/else commit -q -m "landed elsewhere"; tg $td/else push -q origin main
out=$(wv y-new); check "worktree-done: origin's main is newer than here → stays, says to fetch" '[ -d $tw/y-new ] && [[ $out == *"fetch first"* ]]'
MASTER_WT_MIN_AGE_H=0 $skill/worktree-done.sh --sweep $tp >/dev/null; check "worktree-done --sweep: fetches first, so what landed elsewhere goes" '[ ! -e $tw/y-new ] && [ "$(git -C $tp rev-parse origin/main)" != $oldmain ]'
for i in g-link g-save; do twt $tw/$i $D-$i; land $D-$i; done; tg $tp pull -q --rebase origin main; for i in g-link g-save; do tg $tp merge-base --is-ancestor $D-$i main || tg $tp merge -q -m again $D-$i; done; tg $tp push -q origin main; tg $tp fetch -q
mkdir $td/bin3; printf '#!/bin/zsh\n[[ "$*" == *"worktree remove"* ]] && exit 128\nexec %s "$@"\n' $(whence -p git) > $td/bin3/git; chmod +x $td/bin3/git
echo OTHER > $td/out2; ln -sfn $td/out2 $tw/g-link/gen-link; echo 2 > $tw/g-link/gen.ts
PATH=$td/bin3:$PATH wv g-link >/dev/null; check "worktree-done: not removed, a generated file that is a link → the link is as it was, nothing written where it leads" '[ "$(readlink $tw/g-link/gen-link)" = $td/out2 ] && [ "$(cat $td/out $td/out2 $tw/g-link/gen.ts)" = $'"'OUT\nOTHER\n2'"' ]'
echo 2 | tee $tw/g-save/gen.ts > $tw/g-save/gen2.ts; mkdir $td/bin4; printf '#!/bin/zsh\n[[ "$*" == *g-save/gen2.ts* ]] && exit 1\nexec /bin/cp "$@"\n' > $td/bin4/cp; chmod +x $td/bin4/cp
PATH=$td/bin4:$PATH wv g-save >/dev/null 2>&1; check "worktree-done: one generated file cannot be saved → stays, the others as they were" '[ "$(cat $tw/g-save/gen.ts $tw/g-save/gen2.ts)" = $'"'2\n2'"' ]'

# third look (31/12): the same lines stand in several places; main went on right below; origin does not answer
stanzas() { for i in 1 2 3 4; do print -l -- "- job:" "    os: mac" "    run: test" "    keep: no" "    end: yes" ""; done; }
stanzas | awk '{print} /run: test/ && ++n==1 {print "    timeout: 5"}' > $tp/r10.txt; stanzas | awk '/keep: no/ && ++n==1 {next} {print}' > $tp/r11.txt; seq 1 30 > $tp/r12.txt
for i in 10 11; do echo tail >> $tp/r$i.txt; done; tg $tp add -A; tg $tp commit -q -m stanzas; tg $tp push -q origin main; tg $tp fetch -q
for i in z-add z-cut z-end; do twt $tw/$i $D-$i; done
awk '{print} /run: test/ && ++n==3 {print "    timeout: 5"}' $tp/r10.txt > $tw/z-add/r10.txt; tg $tw/z-add commit -q -am w; sq z-add; zadd=$(git -C $tp rev-parse HEAD)
awk '/keep: no/ && ++n==2 {next} {print}' $tp/r11.txt > $tw/z-cut/r11.txt; tg $tw/z-cut commit -q -am w; sq z-cut; zcut=$(git -C $tp rev-parse HEAD)
echo WORK >> $tw/z-end/r12.txt; tg $tw/z-end commit -q -am w; sq z-end; echo next >> $tp/r12.txt; tg $tp commit -q -am next
ed $tp r10 's/^tail$/tail2/'; ed $tp r11 's/^tail$/tail2/'; tg $tp revert --no-edit $zadd >/dev/null; tg $tp revert --no-edit $zcut >/dev/null
twt $tw/z-whole $D-z-whole; awk '{print} /run: test/ && ++n==4 {print "    WORK: 1"}' $tw/z-whole/r10.txt > $td/r10; cp $td/r10 $tw/z-whole/r10.txt; tg $tw/z-whole commit -q -am w; sq z-whole; ed $tp r10 's/^tail2$/tail3/'
tg $tp push -q origin main; tg $tp fetch -q
for i in add cut; do out=$(wv z-$i); check "worktree-done: taken back, but the same lines stand elsewhere in the file → stays ($i)" '[ -d $tw/z-$i ] && [[ $out == *"not in main ("* ]]'; done
for i in whole end; do wv z-$i >/dev/null; check "worktree-done: still in main, among like lines or with main's own lines right below → goes ($i)" '[ ! -e $tw/z-$i ]'; done
printf '#!/bin/zsh\nprint -r -- "$*" >> %s\nexit 255\n' $td/ssh.log > $td/ssh; chmod +x $td/ssh; zurl=$(git -C $tp remote get-url origin); tg $tp remote set-url origin ssh://nobody.invalid/x
: > $td/ssh.log; GIT_SSH_COMMAND=$td/ssh $skill/worktree-done.sh $tw/z-add >/dev/null; check "worktree-done: asking origin has a time limit and never asks for a password" '[ $(grep -c "BatchMode=yes.*ConnectTimeout=15" $td/ssh.log) = 1 ]'
: > $td/ssh.log; GIT_SSH_COMMAND=$td/ssh $skill/worktree-done.sh --sweep $tp >/dev/null; check "worktree-done --sweep: origin does not answer → asked once, not once per worktree; they stay" '[ $(grep -c "ConnectTimeout=15" $td/ssh.log) = 1 ] && [ $(wc -l < $td/ssh.log) -eq 1 ] && [ -d $tw/z-add ]'
: > $td/ssh.log; GIT_SSH_COMMAND=$td/ssh tdy; check "tidy: origin does not answer → asked once, with a time limit" '[ $(grep -c "ConnectTimeout=15" $td/ssh.log) = 1 ] && [ $(wc -l < $td/ssh.log) -eq 1 ]'
tg $tp remote set-url origin $zurl

# fourth look (31/12): an item name used twice, a link in other letters, a command that waits, a session that works there by cd
web() { printf 'node_modules/\ndist/\n' > $tp/.gitignore; mkdir -p $tp/web; echo '{}' | tee $tp/web/package.json > $tp/web/package-lock.json; tg $tp add -A; tg $tp commit -q -m p; tg $tp push -q origin main; tg $tp fetch -q; }
bwt() { twt $tw/$1 $D-$1; mkdir -p $tw/$1/web/dist $tw/$1/web/node_modules/a; echo d | tee $tw/$1/web/dist/f > $tw/$1/web/node_modules/a/f; }
nb() { [ -f $tw/$1/web/node_modules/a/f ] && [ -f $tw/$1/web/dist/f ]; }
# lead <line>…: a live session of the main checkout with these lines in its transcript
lead() { mkdir -p $tt/$(td_enc $tp); { print -r -- "{\"type\":\"user\",\"cwd\":\"$tp\"}"; print -rl -- "$@"; } > $tt/$(td_enc $tp)/$(td_id 94).jsonl; td_live $PPID $(td_id 94) $tp lead; }
utc() { date -u -r $((td_later - $1)) +%Y-%m-%dT%H:%M:%S.000Z; }   # utc <seconds before "now">
td_new; twt $td/w $D-audit; land $D-audit; tg $tp worktree remove $td/w; tg $tp push -q origin main; tg $tp fetch -q; tg $tp branch andy-2026-12-31-audit main
own 40 $tw/audit; td_fold 40; td_now=$(date +%s) tdy --do --item audit
check "tidy --item: the name was used before and landed, the new branch has no commit → stays, said" 'there 40 && [[ $out == *"no commit of its own"* ]]'
twt $td/w2 andy-2026-12-30-audit2; land andy-2026-12-30-audit2; tg $tp worktree remove $td/w2; tg $tp branch $D-audit2 "main^"; tg $tp push -q origin main; tg $tp fetch -q
own 41 $tw/audit2; td_fold 41; td_now=$(date +%s) tdy --do --item audit2; check "tidy --item: the name was used before, the newest branch landed → goes" 'gone 41'
# rs <n>: the old branch of item rs landed and is still on origin, the new one has no commit, its session left a report
rs() { td_new; twt $td/w $D-rs; echo x > $td/w/rs.txt; tg $td/w add -A; tg $td/w commit -q -m x; tg $td/w push -q origin $D-rs; tg $td/w push -q origin HEAD:main; tg $tp worktree remove $td/w; tg $tp fetch -q; tg $tp branch andy-2026-12-31-rs origin/main; own $1 $tw/rs; td_fold $1; }
has() { tg $tp rev-parse -q --verify refs/heads/andy-2026-12-31-rs >/dev/null; }
rs 42; td_now=$(date +%s) tdy --do --item rs; td_now=$(date +%s) tdy --do --item rs
check "tidy --item: … run a second time → the folder and the branch that tells it stay" 'there 42 && has && [[ $out == *"no commit of its own"* ]]'
rs 43; td_now=$(date +%s) tdy --do; dly=$out; td_now=$(date +%s) tdy --do --item rs
check "tidy --item: … after a daily run → both stay, the daily run says so" 'there 43 && has && [[ $dly == *"1 without a commit of its own"* ]]'
mkdir -p $td/bin; printf '#!/bin/zsh\n[[ "$*" == *%s* ]] && exit 1\nexec /bin/rm "$@"\n' ${td_n}43 > $td/bin/rm; chmod +x $td/bin/rm; PATH=$td/bin:$PATH tdy --do
check "tidy --do: … its folder should go but cannot be removed → the branch stays too" 'there 43 && has && [[ $out == *"not removed"* ]]'
tdy --do; tdy --do; check "tidy --do: … a week later both go" 'gone 43 && ! has'

td_new; web; for i in f-to f-from f-up f-semi f-quote f-and f-like f-likex f-cd f-cdq f-rel f-var f-cwd f-old f-named f-notime f-nl f-tab f-pushd f-npm; do bwt $i; done
rm -r "${tw:?}/f-from/web/node_modules"
ln -s ${td:h}/${(U)td:t}/PROJ-WT/F-TO/web/node_modules $tw/f-from/web/node_modules
rm -r "${tw:?}/f-up/web/node_modules"
ln -s /System/Volumes/Data$tw/f-from/web/dist $tw/f-up/web/node_modules
(cd / && exec -a "zsh -c cd $tw/f-semi; npx vitest" sleep 300) & echo $! >> $tmp/td-pids
(cd / && exec -a "zsh -c cd '$tw/f-quote' && npx vitest" sleep 300) & echo $! >> $tmp/td-pids
(cd / && exec -a "zsh -c cd $tw/f-and&& npx vitest" sleep 300) & echo $! >> $tmp/td-pids
(cd / && exec -a "zsh -c cd $tw/f-likex; npx vitest" sleep 300) & echo $! >> $tmp/td-pids; sleep 0.4
lead "{\"input\":\"cd $tw/f-cd/web && npx tsc\",\"timestamp\":\"$(utc 7200)\"}" "{\"input\":\"cd \\\"$tw/f-cdq\\\" && npx tsc\",\"timestamp\":\"$(utc 7200)\"}" \
  "{\"input\":\"cd ../${tw:t}/f-rel && npx tsc\",\"timestamp\":\"$(utc 7200)\"}" "{\"input\":\"W=$tw/f-var; cd \$W\",\"timestamp\":\"$(utc 7200)\"}" "{\"cwd\":\"$tw/f-cwd/web\",\"timestamp\":\"$(utc 7200)\"}" \
  "{\"input\":\"cd $tw/f-old && npx tsc\",\"timestamp\":\"$(utc 200000)\"}" "{\"input\":\"git -C $tw/f-named log\",\"timestamp\":\"$(utc 7200)\"}" "{\"input\":\"cd $tw/f-notime\"}" \
  "{\"input\":\"set -e\\ncd $tw/f-nl/web\\nnpx tsc\",\"timestamp\":\"$(utc 7200)\"}" "{\"input\":\"if true; then\\n\\tcd $tw/f-tab/web\",\"timestamp\":\"$(utc 7200)\"}" \
  "{\"input\":\"set -e\\npushd $tw/f-pushd/web\",\"timestamp\":\"$(utc 7200)\"}" "{\"input\":\"set -e\\nnpm -C $tw/f-npm/web test\",\"timestamp\":\"$(utc 7200)\"}"
tdy --do
check "tidy --do: a link that writes the folder in other letters, or through /System/Volumes/Data → what it leads to stays" '[ -f $tw/f-to/web/node_modules/a/f ] && [ -f $tw/f-from/web/dist/f ] && [ ! -e $tw/f-to/web/dist ]'
check "tidy --do: a waiting command names the worktree before a ; a quote or && → its build folders stay" 'nb f-semi && nb f-quote && nb f-and'
check "tidy --do: a name that only begins like it does not keep one" 'nb f-likex && ! nb f-like'
check "tidy --do: a live session started elsewhere went into the worktree today (cd, its folder, a variable) → its build folders stay, said" 'nb f-cd && nb f-cdq && nb f-rel && nb f-var && nb f-cwd && nb f-notime && [[ $out == *"a live session works in the worktree"* ]]'
check "tidy --do: … on a line of its own in a longer command, by pushd or npm -C → they stay" 'nb f-nl && nb f-tab && nb f-pushd && nb f-npm'
check "tidy --do: … two days ago, or only named it → they go" '! nb f-old && ! nb f-named'

# names with a space the way a shell, a transcript or a link writes them; the list protects nothing it lists
td_new; web; printf 'x\n- Temp names: probe-kind-\n' > $tp/.claude/master-profile.md; own 50; td_fold 50; echo "see /s/${td_n}50/scratchpad/f" > $tp/docs/briefs/c.md
for i in "a one" "b two" "c three" "d four" "e five" "f (six)"; do prof "${td_n}50/scratchpad/$i"; done
q=$ts/s/${td_n}50/scratchpad; lead "{\"input\":\"open $q/a\\\\ one\"}" "{\"text\":\"file://$q/c%20three\"}" "{\"input\":\"open $q/f\\\\ \\\\(six\\\\)\"}"; print -r -- "open $q/b\\ two" > $tp/docs/briefs/d.md
(cd / && exec -a "zsh -c sleep 9; open $q/d\\ four" sleep 300) & echo $! >> $tmp/td-pids; sleep 0.3; tdy --do
check "tidy --do: a name with a space written with a backslash or as %20, in a text, a live session or a command → stays; another goes" '[ -d "$q/a one" ] && [ -d "$q/b two" ] && [ -d "$q/c three" ] && [ -d "$q/d four" ] && [ -d "$q/f (six)" ] && [ ! -e "$q/e five" ]'
bwt l-one; mkdir $td/tmp/probe-kind-1; echo d > $td/tmp/probe-kind-1/f; tdy --list $td/l.txt
check "tidy --list: says at the top that a path copied from it protects nothing" 'head -2 $td/l.txt | grep -q "protects nothing"'
check "tidy --list: names every path, none as it is" 'grep -q "l-one /web/dist" $td/l.txt && grep -q "pro be-kind-1" $td/l.txt && ! grep -q "l-one/web\|probe-kind-1" $td/l.txt'
lead "$(cat $td/l.txt)"; cp $td/l.txt $tp/docs/list.txt; tdy --do; check "tidy --do: a live session read the list, a text holds it → what it lists goes" '[ ! -e $tw/l-one/web/dist ] && [ ! -e $td/tmp/probe-kind-1 ]'

# a folder made a moment ago is somebody's even when it is empty; the end of an item waits for a run that is at work
td_new; web; for i in e-new e-old; do twt $tw/$i $D-$i; mkdir -p $tw/$i/web/dist; done; touch -t $(date -j -f %s $((td_later - 3600)) +%Y%m%d%H%M) $tw/e-new/web/dist
printf 'x\n- Temp names: probe-kind-\n' > $tp/.claude/master-profile.md; echo d > "$td/tmp/probe-kind-a\\b"; echo d > $td/tmp/probe-kind-ab
tdy --do; check "tidy --do: an empty build folder made an hour ago → stays, an old one goes" '[ -d $tw/e-new/web/dist ] && [ ! -e $tw/e-old/web/dist ]'
check "tidy --do: a temp file whose name lsof writes another way → stays" '[ -f "$td/tmp/probe-kind-a\\b" ] && [ ! -e $td/tmp/probe-kind-ab ]'
hold() { python3 -I -c 'import fcntl,sys,time; h=open(sys.argv[1],"w"); fcntl.flock(h,2); print("held",flush=True); time.sleep(float(sys.argv[2]))' $tst/tidy.lock $1 > $td/held-$1 & hp=$!; echo $hp >> $tmp/td-pids; until [ -s $td/held-$1 ]; do sleep 0.1; done; }
hold 3; tdy --item none; check "tidy --item: another run is at work → waits for it" '[ $rc = 0 ] && [[ $out != *"another run"* ]]'; wait $hp
hold 20; MASTER_TIDY_WAIT_S=1 tdy --item none; check "tidy --item: … not for ever, says so" '[ $rc = 1 ] && [[ $out == *"another run is at work"* ]]'; kill $hp; wait $hp 2>/dev/null

# --- sessions a tool opened elsewhere: the runner answers how many it left open
mkdir -p $tp/tools; printf '#!/bin/zsh\n[ "$1" = --open ] && echo 105\n' > $tp/tools/cloud.sh; chmod +x $tp/tools/cloud.sh
mkdir -p $tp/.claude/master; printf '# cloud: tools/cloud.sh\n' > $tp/.claude/master/gate-map.tsv; tdy
check "tidy: remote sessions a runner left open are counted" '[[ $out == *"remote sessions left open by tools/cloud.sh: 105"* ]]'
printf '#!/bin/zsh\nexit 0\n' > $tp/tools/cloud.sh; tdy; check "tidy: a runner that does not answer --open is said" '[[ $out == *"tools/cloud.sh does not say"* ]]'
check "tidy: its row, event and rule are in the ref files" 'grep -q "^| \`tidy.sh\`" $skill/ref/scripts.md && grep -q "^## §TIDY" $skill/ref/watch.md && grep -q -- "--open" $skill/ref/sessions.md && [ $(grep -c "tidy.sh" $skill/SKILL.md) -ge 1 ]'

if [ -n "$td_alone" ]; then [ $fail = 0 ] && { echo "ok $pass"; exit 0; }; echo "failed $fail of $((pass+fail))"; exit 1; fi
