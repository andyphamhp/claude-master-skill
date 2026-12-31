#!/bin/zsh
# Created by Andy
# Tests for tidy.sh. run.sh sources this file; it also runs alone: zsh tests/tidy.sh
# Everything is fake: scratch root, transcripts, session registry, repo, processes (names end in -$$). The real
# /private/tmp/claude-<uid>, ~/.claude and screens are never named here; under MASTER_TEST_RUN tidy.py refuses a path left at its default.
if [ -z "$MASTER_TEST_RUN" ]; then
  td_alone=1; skill=${0:A:h:h}; tmp=$(mktemp -d) && [ -d "$tmp" ] || exit 1; unset -m 'MASTER_*'; pass=0; fail=0
  export MASTER_TEST_RUN=$$-$RANDOM MASTER_STATE_DIR=$tmp
  check() { if () { eval "$1"; } "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1"; fi; }
  trap 'kill ${(f)"$(cat $tmp/td-pids 2>/dev/null)"} 2>/dev/null; rm -rf $tmp' EXIT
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
  tp=$td/proj; tw=$td/proj-wt; ts=$td/claude-1; tt=$td/projects; tr_=$td/sessions; tst=$td/state; mkdir -p $ts/s $tt $tr_ $tst $tw
  git init -q --bare -b main $td/origin.git; git init -q -b main $tp; mkdir -p $tp/docs/briefs $tp/.claude/master
  printf 'node_modules/\n' > $tp/.gitignore; echo b > $tp/docs/briefs/a.md
  print -r -- "{\"pid\":$$,\"sessionId\":\"$(td_id 99)\",\"cwd\":\"$td\",\"name\":\"someone\"}" > $tr_/someone.json   # a registry is never empty
  tg $tp add -A; tg $tp commit -q -m base; tg $tp remote add origin $td/origin.git; tg $tp push -q origin main; tg $tp fetch -q
}
td_later=$(( $(date +%s) + 10*86400 ))   # "now" for the runs: ten days on, so what was just made is old
tdy() {
  out=$(env MASTER_STATE_DIR=$tst MASTER_TIDY_SCRATCH=$ts MASTER_TIDY_PROJECTS=$tt MASTER_TIDY_SESSIONS=$tr_ MASTER_TIDY_MEMORY=$td/memory \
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
rm -r $ts/s/${td_n}12/scratchpad/f; echo data > $ts/s/${td_n}12/scratchpad/f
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
mv $tr_ $td/away; mkdir $tr_; tdy --do; check "tidy: no live session in the registry at all → nothing removed, exit 1" '[ $rc = 1 ] && there 50 && [[ $out == *registry* ]]'; rmdir $tr_; mv $td/away $tr_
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
td_sess $(td_id 60) $tw/it-a $ts/s/${td_n}60/scratchpad; td_sess $(td_id 61) $tw/it-b $ts/s/${td_n}61/scratchpad; td_fold 60; td_fold 61
orphan ia "node vite dev" $(td_id 60); orphan ib "node vite dev" $(td_id 61); for b in $D-it-a $D-it-b $D-x-it-a; do tg $tp branch $b main; done; sleep 1
td_imin=600 tdy --do --item it-a; check "tidy --item: a process younger than ten minutes stays" 'alive ia'; tg $tp branch $D-it-a main
td_min=3600 tdy --do --item it-a; sleep 0.5
check "tidy --item: that item's branch and process, no other's" '! has $D-it-a && has $D-it-b && has $D-x-it-a && ! alive ia && alive ib && there 60 && there 61'
check "tidy --item: only what was done is printed" '[ $(print -r -- "$out" | wc -l) -eq 2 ]'
kill ${(f)"$(cat $td/pid-*)"} 2>/dev/null

# --- sessions a tool opened elsewhere: the runner answers how many it left open
mkdir -p $tp/tools; printf '#!/bin/zsh\n[ "$1" = --open ] && echo 105\n' > $tp/tools/cloud.sh; chmod +x $tp/tools/cloud.sh
printf '# cloud: tools/cloud.sh\n' > $tp/.claude/master/gate-map.tsv; tdy
check "tidy: remote sessions a runner left open are counted" '[[ $out == *"remote sessions left open by tools/cloud.sh: 105"* ]]'
printf '#!/bin/zsh\nexit 0\n' > $tp/tools/cloud.sh; tdy; check "tidy: a runner that does not answer --open is said" '[[ $out == *"tools/cloud.sh does not say"* ]]'
check "tidy: its row, event and rule are in the ref files" 'grep -q "^| \`tidy.sh\`" $skill/ref/scripts.md && grep -q "^## §TIDY" $skill/ref/watch.md && grep -q -- "--open" $skill/ref/sessions.md && [ $(grep -c "tidy.sh" $skill/SKILL.md) -ge 1 ]'

if [ -n "$td_alone" ]; then [ $fail = 0 ] && { echo "ok $pass"; exit 0; }; echo "failed $fail of $((pass+fail))"; exit 1; fi
