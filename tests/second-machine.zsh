#!/bin/zsh
# Created by Andy
# gates.sh takes a row's verdict from the second machine (map line "# second-machine: <runner>") by the rules of a cloud verdict,
# and the two never mix. run.sh sources this file; it also runs alone: zsh tests/second-machine.zsh
if [ -z "$MASTER_TEST_RUN" ]; then
  sm_alone=1; skill=${0:A:h:h}; tmp=$(mktemp -d) && [ -d "$tmp" ] || exit 1; unset -m 'MASTER_*'; pass=0; fail=0
  export MASTER_TEST_RUN=$$-$RANDOM
  check() { if eval "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1"; fi; }
  trap 'rm -rf ${tmp:?}' EXIT
fi
sm=$tmp/second; sm_r=$sm/repo; sm_ran=$sm/ran; sm_map=$sm/map.tsv; sm_state=$sm/state; sm_cache=$sm_state/gates-cache; mkdir -p $sm_r/tools $sm_state
git init -q -b main $sm_r; sm_g() { git -C $sm_r add -A; git -C $sm_r -c user.email=t@t -c user.name=t commit -q -m "$1"; }
# one runner for both places: it writes down that it was asked, then answers as $sm/mode says
cat > $sm_r/tools/site-suites.sh <<EOF
#!/bin/zsh
mode=\$(cat $sm/mode)
case \$1 in
  --open) echo 0; exit 0 ;;
  --reds) [ \$mode != noreds ] && [ ! -e $sm/deaf ] || { echo "no such call" >&2; exit 2; }; cat $sm/reds 2>/dev/null; exit 0 ;;
  --judged) print -r -- "\$2 \$3 \$(ls $sm_cache | grep -c 'red\$')" >> $sm/judged; exit 0 ;;
  --covers) cat \$2 >> $sm/asked; [ \$mode = half ] && cat \$2 || grep big \$2; exit 0 ;;
esac
tree=\$(git rev-parse 'HEAD^{tree}'); rc=0; names='[]'
case \$mode in
  silent) echo "site-suites: no block for this commit"; exit 75 ;;
  wrongtree) tree=0000 ;;
  hang) exec sleep 30 ;;
  meanwhile|redmeanwhile) sleep 1; touch $sm_cache/\$(cat $sm/key).red; [ \$mode = meanwhile ] || rc=1 ;;
  arrives) cp $sm/arrive $sm/reds ;;
  deaf) touch $sm/deaf ;;
  red) rc=1; names='["a.test.ts > breaks"]' ;;
esac
print -r -- "{\\"run\\": \\"b1\\", \\"tree\\": \\"\$tree\\", \\"commands\\": [{\\"command\\": \\"\$(head -n 1 \$3)\\", \\"exit\\": \$rc, \\"seconds\\": 7, \\"failed\\": \$names}]}" > \$5
exit \$rc
EOF
chmod +x $sm_r/tools/site-suites.sh; echo a > $sm_r/README.md; sm_g base; git -C $sm_r checkout -q -b it; echo 1 > $sm_r/a.ts; sm_g work
sm_c1="echo big >> $sm_ran; [ ! -e $sm/broken ] || { echo 'FAIL a.test.ts > breaks'; false; }"; sm_c2="echo small >> $sm_ran; [ ! -e $sm/hook ] || zsh $sm/hook"  # the first is red here while $sm/broken exists
# sm_lines <map line>…: the map with these runner lines
sm_lines() { { print -rl -- "$@"; printf '*\t%s\ta.ts\n*\t%s\ta.ts\n' $sm_c1 $sm_c2; } > $sm_map; }
sm_run() { echo $1 > $sm/mode; : > $sm_ran; : > $sm/asked; shift
  out=$(MASTER_STATE_DIR=$sm_state $skill/gates.sh run $sm_r it --map $sm_map --out $sm --no-heavy "$@" 2>&1); rc=$?; }
sm_here() { [ "$(tr '\n' ' ' < $sm_ran)" = "$1" ]; }
sm_forget() { rm -f $sm_cache/*(N); }
sm_verify() { out=$(MASTER_STATE_DIR=$sm_state $skill/gates.sh verify $sm/it.gates.json $sm_r $(git -C $sm_r rev-parse HEAD) --map $sm_map 2>&1); rc=$?; }
sm_second="# second-machine: tools/site-suites.sh"; sm_cloud="# cloud: tools/site-suites.sh"

sm_lines $sm_second
sm_run ok; check "second machine: a verdict stands, the rest runs here" '[ $rc = 0 ] && sm_here "small " && [[ $out == "gates ok it @"*"1 on the second machine"* && $out != *cloud* ]]'
check "second machine: the receipt has its own field, not the cloud's" 'grep -q "\"second_machine\": \"b1\"" $sm/it.gates.json && ! grep -q "\"cloud\"" $sm/it.gates.json'
sm_verify; check "second machine: verify accepts the receipt and names the run" '[ $rc = 0 ] && [[ $out == *"second machine: $sm_c1 — run b1"*"gates verified it @"* ]]'
check "second machine: its events are not the cloud's" 'grep -q "	gate-second-machine	" $sm_state/perf/events.log && ! grep -q "	gate-cloud	" $sm_state/perf/events.log'
sm_run silent; check "second machine: its pass is reused and says where it was made" '[ $rc = 0 ] && sm_here "" && grep -q "reused from second machine run b1, it @" $sm/it.gates.json'
sm_run silent --no-second-machine; check "second machine: --no-second-machine asks nobody and takes no pass of it" '[ $rc = 0 ] && sm_here "big " && [ ! -s $sm/asked ]'
sm_forget; sm_run ok; sm_lines $sm_cloud
sm_run silent; check "second machine: a cloud map does not take its pass" '[ $rc = 0 ] && sm_here "big "'
sm_forget; sm_run ok; sm_lines $sm_second
sm_run silent; check "second machine: it does not take a pass of the cloud" '[ $rc = 0 ] && sm_here "big "'
sm_forget; sm_run ok --no-cloud; check "second machine: --no-cloud does not switch it off" '[ $rc = 0 ] && sm_here "small " && [[ $out == *"1 on the second machine"* ]]'
sm_run red --fresh; check "second machine: a red verdict fails the gate with the names" '[ $rc = 1 ] && [[ $out == *"red (second machine run b1)"*"a.test.ts > breaks"* ]]'
sm_run silent; check "second machine: … and drops its earlier pass" '[ $rc = 0 ] && sm_here "big "'
sm_forget; sm_run silent; check "second machine: no answer → the row runs here, said in one line" '[ $rc = 0 ] && sm_here "small big " && [[ $out == *"second machine gave no answer for 1 command(s) (site-suites: no block for this commit): run here"* ]] && ! grep -q second_machine $sm/it.gates.json'
sm_forget; sm_run wrongtree; check "second machine: a verdict for another tree does not count" '[ $rc = 0 ] && sm_here "small big "'
sm_forget; MASTER_CLOUD_WAIT=1 sm_run hang; check "second machine: no answer in time → stopped, the row runs here" '[ $rc = 0 ] && sm_here "small big " && [[ $out == *"second machine runner gave no answer in 1s: stopped"* ]]'
sm_forget; sm_run ok; echo '# changed' >> $sm_r/tools/site-suites.sh; sm_g runner; sm_run silent
check "second machine: a changed runner → its pass does not count" '[ $rc = 0 ] && sm_here "big "'
sm_forget; sm_run ok; mkdir -p $sm_r/tools/cloud-tests; echo 1 > $sm_r/tools/cloud-tests/run.py; sm_g rule; sm_run silent
check "second machine: a changed time rule of the cloud runner → its pass does not count" '[ $rc = 0 ] && sm_here "big "'
# red here → no verdict of the second machine counts for this content until it passed here
sm_red() { local f=($sm_cache/*.red(N)); echo ${#f}; }
for sm_deps in a.ts - gone.ts; do
  sm_forget; rm -f $sm/broken; sm_lines $sm_second; sed -i '' "s|a.ts\$|$sm_deps|" $sm_map
  touch $sm/broken; sm_run silent; check "second machine: ($sm_deps) red here is red" '[ $rc = 1 ] && sm_here "small big "'
  sm_run ok; check "second machine: ($sm_deps) red here → the next run does not take a green verdict of it" '[ $rc = 1 ] && [[ " $(tr "\n" " " < $sm_ran)" == *" big "* && $out != *"on the second machine"* ]]'
  sm_run ok --fresh; check "second machine: ($sm_deps) … nor with --fresh" '[ $rc = 1 ] && [[ " $(tr "\n" " " < $sm_ran)" == *" big "* && $out != *"on the second machine"* ]]'
  rm $sm/broken; sm_run ok; check "second machine: ($sm_deps) … a pass here ends that" '[ $rc = 0 ] && [[ " $(tr "\n" " " < $sm_ran)" == *" big "* ]] && [ $(sm_red) = 0 ]'
  sm_run ok --fresh; check "second machine: ($sm_deps) … then its verdict counts again" '[ $rc = 0 ] && sm_here "small " && [[ $out == *"1 on the second machine"* ]]'
done
sm_forget; sm_lines $sm_second; touch $sm/broken; sm_run ok --no-second-machine; sm_run ok
check "second machine: red here with --no-second-machine counts too" '[ $rc = 1 ] && sm_here "big "'
rm -f $sm/broken; sm_forget; sm_run ok; sm_run red --fresh; sm_run ok
check "second machine: red there → its next green verdict does not count, the row runs here" '[ $rc = 0 ] && sm_here "big " && [ $(sm_red) = 0 ]'
# the mark alone is enough, with a kept pass beside it, and a marked row is not even offered
sm_forget; sm_run ok; sm_key=($sm_cache/*.second-machine(N)); touch ${sm_key[1]%.second-machine}.red
sm_run ok; check "second machine: a mark beside a kept pass → the row runs here and is not offered" '[ $rc = 0 ] && sm_here "big " && ! grep -q big $sm/asked'
# stopped after the red run, while its red tests run again alone: this python3 waits there and leaves its pid
mkdir -p $sm/bin; printf '#!/bin/zsh\n[[ ${@[-1]} != */heavy.sh ]] || { echo $$ > %s/again; exec sleep 30; }\nexec %s "$@"\n' $sm ${commands[python3]} > $sm/bin/python3; chmod +x $sm/bin/python3
for sm_sig in TERM KILL; do
  sm_forget; rm -f $sm/again; touch $sm/broken; echo silent > $sm/mode; sm_lines $sm_second
  PATH=$sm/bin:$PATH MASTER_STATE_DIR=$sm_state $skill/gates.sh run $sm_r it --map $sm_map --out $sm --no-heavy > /dev/null 2>&1 &
  sm_pid=$!; for i in {1..150}; do [ -s $sm/again ] && break; sleep 0.1; done
  sm_was=0; [ -s $sm/again ] && sm_was=1; kill -$sm_sig $sm_pid; (( sm_was )) && kill $(cat $sm/again); wait $sm_pid 2>/dev/null
  rm -f $sm/broken; sm_run ok
  check "second machine: stopped ($sm_sig) while the red tests ran again → the row runs here" '[ $sm_was = 1 ] && [ $rc = 0 ] && [[ " $(tr "\n" " " < $sm_ran)" == *" big "* && $out != *"on the second machine"* ]]'
done
# a red answer that no run judged: the pass kept for that content does not count
sm_lines $sm_second; sm_forget; sm_run ok; sm_at=$(git -C $sm_r rev-parse HEAD); printf '%s\t%s\n' $sm_at $sm_c1 > $sm/reds
sm_run red; check "second machine: an open red answer for this commit → the kept pass goes, the runner judges" '[ $rc = 1 ] && [[ $out == *"red (second machine run b1)"* ]]'
sm_forget; rm -f $sm/reds; sm_run ok; echo x >> $sm_r/README.md; sm_g doc; printf '%s\t%s\n' $sm_at $sm_c1 > $sm/reds
sm_run ok; check "second machine: … for an earlier commit with the same content → the row runs here" '[ $rc = 0 ] && sm_here "big "'
sm_run silent; check "second machine: … and that pass stands" '[ $rc = 0 ] && sm_here "" && [ $(sm_red) = 0 ]'
sm_forget; rm -f $sm/reds; sm_run ok; printf '%s\t%s\n' $(git -C $sm_r rev-parse main) $sm_c1 > $sm/reds
sm_run silent; check "second machine: … for other content → the kept pass stands" '[ $rc = 0 ] && sm_here ""'
printf '%s\t%s\n' 0123456789012345678901234567890123456789 $sm_c1 > $sm/reds
sm_run ok; check "second machine: … for a commit that is not here → no pass and no verdict of it" '[ $rc = 0 ] && sm_here "big " && [ ! -s $sm/asked ] && [ $(print -r -- $out | grep -c "0123456789.*not in this repo") = 1 ]'
sm_forget; printf '%s\t%s\n' 0123456789012345678901234567890123456789 "no command of this map" > $sm/reds
sm_run ok; check "second machine: … such a commit and a command that is not in the map → nothing changes" '[ $rc = 0 ] && ! sm_here "big " && [ $(print -r -- $out | grep -c "not in this repo") = 0 ]'
rm -f $sm/reds; sm_run noreds; check "second machine: it cannot say which answers are red → no pass and no verdict of it" '[ $rc = 0 ] && sm_here "big " && [ ! -s $sm/asked ] && [[ $out == *"second machine"*"all commands run here"* ]]'
# a line that is not <full commit><TAB><command>: the list cannot be trusted
sm_at=$(git -C $sm_r rev-parse HEAD)
for sm_bad in nonsense "$sm_at $sm_c1" "${sm_at[1,12]}"$'\t'"$sm_c1" "${(U)sm_at}"$'\t'"$sm_c1" "$sm_at"$'\t'"$sm_c1"$'\r' "$sm_at"$'\t'; do
  sm_forget; rm -f $sm/reds; sm_run ok; print -r -- "$sm_bad" > $sm/reds; sm_run ok
  check "second machine: a broken line in its list (${(q)sm_bad[1,50]}) → no pass and no verdict of it" '[ $rc = 0 ] && sm_here "big " && [ ! -s $sm/asked ] && [[ $out == *"all commands run here"* ]]'
done
# an older pass made here does not hide an open red from a run that does not take that pass
for sm_how in fresh nodeps hidden; do
  sm_forget; rm -f $sm/reds; sm_lines $sm_second; sm_flag=()
  [ $sm_how = nodeps ] && sed -i '' $'s/\ta.ts$//' $sm_map
  sm_run silent --no-second-machine
  [ $sm_how = fresh ] && sm_flag=(--fresh); [ $sm_how = hidden ] && git -C $sm_r update-index --assume-unchanged a.ts
  printf '%s\t%s\n' $sm_at $sm_c1 > $sm/arrive; sm_run arrives $sm_flag
  check "second machine: ($sm_how) an older pass made here, not taken by this run → a red that comes meanwhile counts" '[ $rc = 0 ] && [[ " $(tr "\n" " " < $sm_ran)" == *" big "* && $out != *"on the second machine"* ]]'
  git -C $sm_r update-index --no-assume-unchanged a.ts
done
sm_lines $sm_second; sm_forget; rm -f $sm/reds; sm_run silent; echo z >> $sm_r/README.md; sm_g doc; printf '%s\t%s\n' $sm_at $sm_c1 > $sm/reds
sm_run ok --fresh; check "second machine: … nor a red of an earlier commit with the same content" '[ $rc = 0 ] && sm_here "big small " && [[ $out != *"on the second machine"* ]]'
# rows without an answer run here after the last question: a red that comes in that time counts too
sm_forget; rm -f $sm/reds; sm_run ok; sm_key=($sm_cache/*.second-machine(N)); print -r -- ${${sm_key[1]:t}%.second-machine} > $sm/key
printf '%s\t%s\n' $(git -C $sm_r rev-parse HEAD) $sm_c1 > $sm/arrive2
for sm_hook in "cp $sm/arrive2 $sm/reds" "touch $sm_cache/$(cat $sm/key).red" "touch $sm/deaf"; do
  sm_forget; rm -f $sm/reds; sm_run half; check "second machine: one answer of two → the other row runs here" '[ $rc = 0 ] && sm_here "small " && [[ $out == *"1 on the second machine"* ]]'
  sm_forget; echo $sm_hook > $sm/hook; sm_run half; rm -f $sm/hook $sm/reds $sm/deaf
  check "second machine: a red (${${sm_hook%% *}}) while the other row runs here → its green verdict is taken back" '[ $rc = 0 ] && sm_here "small big " && [[ $out != *"1 on the second machine"* ]] && ! grep -q second_machine $sm/it.gates.json && [ $(grep -c "\"command\"" $sm/it.gates.json) = 2 ]'
done
sm_forget; rm -f $sm/arrive2
# … and one that comes while the run is on: gates.sh asks once more after the runner's end
sm_forget; rm -f $sm/reds
for sm_who in $sm_at $(git -C $sm_r rev-parse HEAD); do
  sm_forget; rm -f $sm/reds; printf '%s\t%s\n' $sm_who $sm_c1 > $sm/arrive; sm_run arrives
  check "second machine: a red answer (${sm_who[1,8]}) that comes while the runner works → its green verdict does not count" '[ $rc = 0 ] && sm_here "small big " && [[ $out != *"on the second machine"* ]]'
done
sm_forget; rm -f $sm/reds; sm_run ok
for i in $sm_cache/*(N); do [[ $i == *.second-machine ]] || rm -f $i; done
printf '%s\t%s\n' $sm_at $sm_c1 > $sm/arrive2; echo "cp $sm/arrive2 $sm/reds" > $sm/hook; sm_run silent; rm -f $sm/hook
check "second machine: … that comes after its kept pass was looked at → the row runs here" '[ $rc = 0 ] && sm_here "small big " && ! grep -q "reused from second machine" $sm/it.gates.json'
sm_forget; rm -f $sm/reds; sm_run deaf; rm -f $sm/deaf
check "second machine: it cannot say so after the runner's end → its green verdict does not count" '[ $rc = 0 ] && sm_here "small big "'
sm_forget; rm -f $sm/judged; sm_run red
check "second machine: a red verdict is closed only when the mark is there" '[ $rc = 1 ] && [ "$(cat $sm/judged)" = "$(git -C $sm_r rev-parse HEAD) $sm_c1 1" ]'
sm_forget; rm -f $sm/judged; sm_run ok; check "second machine: … a green one closes nothing" '[ $rc = 0 ] && [ ! -e $sm/judged ]'
# a runner that is not there cannot be asked: unknown counts as open, at the start and after the other rows
for sm_hook in "mv $sm_r/tools/site-suites.sh $sm/away.sh" "chmod -x $sm_r/tools/site-suites.sh" "git -C $sm_r checkout -q --orphan gone; git -C $sm_r rm -q --cached tools/site-suites.sh; mv $sm_r/tools/site-suites.sh $sm/away.sh"; do
  sm_forget; rm -f $sm/reds; echo "cp $sm/arrive2 $sm/reds; $sm_hook" > $sm/hook; sm_run ok; rm -f $sm/hook $sm/reds
  check "second machine: its runner is gone when the other row is done (${sm_hook[1,8]}) → its green verdict does not count" '[[ " $(tr "\n" " " < $sm_ran)" == *" big "* ]] && ! grep -q second_machine $sm/it.gates.json'
  [ -e $sm/away.sh ] && mv $sm/away.sh $sm_r/tools/site-suites.sh; chmod +x $sm_r/tools/site-suites.sh; git -C $sm_r checkout -qf it
done
sm_forget; sm_run ok; cp $sm/arrive2 $sm/reds; git -C $sm_r config core.fileMode false; chmod -x $sm_r/tools/site-suites.sh; sm_run ok
check "second machine: its runner has no x bit at the start → no kept pass of it" '[ $rc = 0 ] && [[ " $(tr "\n" " " < $sm_ran)" == *" big "* ]] && ! grep -q "second machine" $sm/it.gates.json'
chmod +x $sm_r/tools/site-suites.sh; git -C $sm_r config --unset core.fileMode; rm -f $sm/reds
# another session passes the row here while this run is on, then a red arrives: the verdict of this run is still of the second machine
sm_forget; echo "rm -f $sm/hook; MASTER_STATE_DIR=$sm_state $skill/gates.sh run $sm_r it --map $sm_map --out $sm/other --no-heavy --no-second-machine; cp $sm/arrive2 $sm/reds" > $sm/hook
mkdir -p $sm/other; sm_run ok; rm -f $sm/hook $sm/reds
check "second machine: a pass of another session does not hide a red that comes during the run" '[ $rc = 0 ] && [ -f $sm/other/it.gates.json ] && ! grep -q second_machine $sm/it.gates.json'
# no mark can be written: nothing of the second machine counts
sm_forget; sm_run ok; chmod 555 $sm_cache; sm_run ok
check "second machine: a cache that cannot be written → no pass and no verdict of it" '[ $rc = 0 ] && [[ " $(tr "\n" " " < $sm_ran)" == *" big "* ]] && [ ! -s $sm/asked ] && [[ $out == *"all commands run here"* ]]'
chmod 755 $sm_cache
# another session finds the row red here while the verdict is on its way: its mark has the name of the row's pass
sm_forget; sm_run ok; sm_key=($sm_cache/*.second-machine(N)); print -r -- ${${sm_key[1]:t}%.second-machine} > $sm/key
sm_forget; sm_run meanwhile; check "second machine: red here meanwhile → its green verdict does not count" '[ $rc = 0 ] && sm_here "small big " && [[ $out == *"only a pass here counts"* ]]'
sm_forget; sm_run redmeanwhile; check "second machine: … its red one does" '[ $rc = 1 ] && sm_here "small "'
sm_forget; sm_lines $sm_cloud $sm_cloud; sm_run ok; check "two cloud lines: the first counts, as before" '[ $rc = 0 ] && [[ $out == *"1 in the cloud"* ]]'
sm_forget; sm_lines "$sm_second "$'\r'; sm_run ok; check "second machine: a space or CR at the end of its line is no other runner" '[ $rc = 0 ] && [[ $out == *"1 on the second machine"* ]]'
for sm_two in "$sm_cloud" "$sm_second"; do
  sm_forget; sm_lines $sm_second $sm_two; sm_run ok
  check "second machine: two runner lines ($sm_two) → exit 2, nothing runs" '[ $rc = 2 ] && sm_here "" && [ ! -s $sm/asked ] && [[ $out == *"names more than one runner"* ]]'
done
for sm_two in tools/cloud-tests.sh ../tools/site-suites.sh "tools/site-suites.sh x" ""; do
  sm_forget; sm_lines "# second-machine: $sm_two"; sm_run ok
  check "second machine: another runner ('$sm_two') → exit 2, nothing runs" '[ $rc = 2 ] && sm_here "" && [ ! -s $sm/asked ] && [[ $out == *"and no other"* ]]'
done
sm_lines "# a note"; sm_run ok; check "second machine: a map without a runner asks nobody" '[ $rc = 0 ] && sm_here "big small " && [ ! -s $sm/asked ]'
if [ -n "$sm_alone" ]; then (( fail )) && { echo "$fail failed, $pass ok"; exit 1; }; echo "ok $pass"; fi
