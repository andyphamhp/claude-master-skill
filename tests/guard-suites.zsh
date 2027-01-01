# Created by Andy
# session-guard: a full suite by hand and a third gates run of one suite are seen (guard_watch.py), and the observe / enforce
# switch every new block goes through (sourced by tests/run.sh). 30/12/2026: 244 full suites in a day, 11.5 h; observe first.
(( $+functions[sgc] )) || sgc() { python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' "$1" "$2" | $skill/session-guard.sh; }   # run alone
gs=$tmp/guard-suites; gsw=$gs/schuco-wt/it; gss=$gs/state; gsl=$gss/guard-watch.log
mkdir -p $gsw/{.claude/master,engine-ts/src,web/app,backend,tools/cad-import,tools/fp-nod,docs} $gs/schuco-wt/nomap/engine-ts $gss/perf $gs/permits; touch $gsw/.git
gs_eng='cd engine-ts && npm test -- --exclude test/a.test.ts'
print -r -- "# a comment
engine-ts/*	$gs_eng	engine-ts
web/*	cd web/app && npm test	web
backend/*	cd backend && npm test	backend
engine-ts/*	cd engine-ts && npm run test:ledger	engine-ts
tools/*	tools/cad-import/.venv/bin/python tools/cad-import/run_tests.py tools/cad-import --fresh	tools
tools/*	tools/cad-import/.venv/bin/python tools/cad-import/run_tests.py tools/fp-nod	tools" > $gsw/.claude/master/gate-map.tsv
gs_id() { print -rn -- "$1" | shasum | cut -c1-8; }
gs_ev() { print -r -- "${5:-$(date +%FT%T)}	heavy-end	npm test	$1s exit ${4:-0} project=schuco item=$2 kind=suite wait=0 workers=3 load=3 cmd=$(gs_id "$3")" >> $gss/perf/events.log; }
gs_g() { MASTER_STATE_DIR=$gss MASTER_ALLOW_DIR=$gs/permits sgc "$1" "$2"; }   # cwd, command
gs_sees() { rm -f $gsl; out=$(gs_g "$gsw/$1" "$2"); check "guard suites: seen, not stopped: ($1) $2" '[ -z "$out" ] && [ "$(grep -c "	suite-by-hand	observe	would-stop	it	" $gsl 2>/dev/null)" = 1 ]'; }
gs_quiet() { rm -f $gsl; out=$(gs_g "$gsw/$1" "$2"); check "guard suites: nothing to see: ($1) $2" '[ -z "$out" ] && [ ! -e $gsl ]'; }
gs_h='~/.claude/skills/master/heavy.sh'
gs_sees engine-ts "npm test"
gs_sees engine-ts "$gs_h npm test > /tmp/x.log 2>&1; echo \"exit \$?\"; tail -3 /tmp/x.log"
gs_sees engine-ts "$gs_h npx vitest run --reporter=json --outputFile=/tmp/a.json"
gs_sees engine-ts "$gs_h npx vitest run --reporter json"
gs_sees engine-ts "npm test -- --exclude test/a.test.ts"
gs_sees engine-ts "npm run -s test"
gs_sees engine-ts/src "cd .. && npm t"
gs_sees . "cd engine-ts && $gs_h npm test"
gs_sees . "(cd engine-ts && npm test)"
gs_sees . "W=$gsw; H=$gs_h; cd \$W/engine-ts && \$H npm test"
gs_sees . "npm --prefix web/app test"
gs_sees . "$gs_h sh -c 'cd web/app && npm run -s sync >/dev/null && npx vitest run' > /tmp/w.log"
gs_sees . "$gs_h zsh -c \"cd engine-ts && npm test\""
gs_sees web/app "time NODE_OPTIONS=--max-old-space-size=4096 $gs_h npx vitest run"
gs_sees web/app "PROFILE_OUT=/tmp/f.tsv nice -n 5 $gs_h npx vitest run --config /tmp/c.ts"
gs_sees . "$gs_h tools/cad-import/.venv/bin/python tools/cad-import/run_tests.py tools/cad-import --fresh"
gs_sees . "$gs_h tools/cad-import/.venv/bin/python -m unittest discover -s tools/cad-import"
gs_sees tools/cad-import "$gs_h .venv/bin/python -m unittest discover -p 'test_*.py' 2>&1 | tail -5"
gs_sees backend "npm test"   # how long it takes is not known yet
mkdir -p $gsw/engine-ts/{test,test/deep,node_modules/x}; touch $gsw/engine-ts/{package.json,test/a.test.ts,test/deep/b.test.ts,node_modules/x/c.test.js} $gsw/web/app/package.json
gs_sees engine-ts "npx vitest run test/"                       # a folder that holds every test
gs_sees engine-ts "npx vitest run --config /tmp/c.ts"
gs_sees . "npm test --prefix engine-ts"
gs_sees . "cd \$(git rev-parse --show-toplevel)/engine-ts && npm test"
gs_sees engine-ts/test "R=\$(git rev-parse --show-toplevel); cd \"\$R/web/app\" && npm test"
gs_sees . "for d in docs engine-ts; do (cd \$d && npm test); done"
gs_sees . "for d in engine-ts; do cd \$d; npm test; cd ..; done"
gs_sees engine-ts "node --max-old-space-size=8192 node_modules/vitest/vitest.mjs run"
gs_sees engine-ts/test "npm test"                              # npm goes up to the package
gs_sees . "python3 -m pytest tools/cad-import"
gs_sees tools/cad-import "pytest -q"
gs_sees . "env -C engine-ts npm test"
gs_sees engine-ts "taskpolicy -b npm test"
gs_sees engine-ts "pushd ../docs && popd && npm test"
gs_sees engine-ts "pushd ../web/app && npm test"
check "guard suites: … and pushd names the folder it went to" 'grep -q "full suite of web/app " $gsl'
gs_sees engine-ts "npx vitest run --config vitest.config.ts"    # the package's own
gs_sees engine-ts "npx vitest run --config=./vitest.config.ts"
gs_quiet engine-ts "npx vitest run --config test/deep/vitest.config.ts"      # a set of its own, inside the package
gs_quiet engine-ts "npx vitest run --config=test/deep/vitest.config.ts"
gs_quiet . "cd engine-ts && npm test -- -c test/deep/vitest.config.ts"
gs_quiet engine-ts "npx vitest run --config \$C"
gs_quiet . "npm --prefix engine-ts test -- --config test/deep/vitest.config.ts"
gs_quiet engine-ts "npx vitest run test/deep"
gs_quiet engine-ts "npx vitest run --project unit"
gs_quiet engine-ts "git diff --name-only | xargs npx vitest run"
gs_quiet engine-ts "xargs npx vitest run < files"
gs_quiet . "python3 -m pytest tools/cad-import/test_x.py"
gs_quiet . "python3 -m pytest tools/cad-import -k name"
gs_quiet . "for d in docs backendx; do (cd \$d && npm test); done"
gs_quiet engine-ts "npx vitest run test/a.test.ts"
gs_quiet engine-ts "npm test -- test/a.test.ts"
gs_quiet engine-ts "npx vitest run \$F"
gs_quiet engine-ts "npx vitest related --run src/a.ts"
gs_quiet engine-ts "npx vitest run -t 'a name'"
gs_quiet engine-ts "npx vitest --version"
gs_quiet engine-ts "npm run test:ledger"
gs_quiet engine-ts "git commit -qm 'npm test is green'"
gs_quiet engine-ts "echo npm test"
gs_quiet docs "npm test"                       # no suite of the map lives here
gs_quiet . "(cd engine-ts); npm test"          # the subshell gave its folder back
gs_quiet . "node tools/related/related.mjs engine"
gs_quiet tools/cad-import ".venv/bin/python -m unittest test_x.C.test_a"
gs_quiet . "cat <<'E' > docs/n.md
cd engine-ts && npm test
E"
rm -f $gsl; out=$(gs_g $gs/schuco-wt/nomap/engine-ts "npm test"); check "guard suites: a project without a gate map is left alone" '[ -z "$out" ] && [ ! -e $gsl ]'
gs_ev 15 it "cd backend && npm test"; gs_ev 420 it "$gs_eng"
gs_quiet backend "npm test"                    # 15 s: not what costs the hours
gs_sees engine-ts "npm test"
check "guard suites: the line says why, and carries no value of a variable" '[[ "$(gs_g $gsw/engine-ts "TOKEN=abc123 npm test"; tail -1 $gsl)" == *gates.sh*"	npm test" ]] && ! grep -q abc123 $gsl'
rm -f $gsl; gs_g $gsw/engine-ts "npx vitest run --exclude=/client/Nguyen-house --api.token=sk-abcdefg --reporter Nguyen -pq9secret" >/dev/null
check "guard suites: … nor any value, unknown flag or path of the command" '[ -s $gsl ] && ! grep -qE "Nguyen|sk-abc|api|q9secret" $gsl && [[ "$(cut -f7 $gsl)" == "npx vitest run --exclude=… --… --reporter … …" ]]'

rm -f $gsl; gs_g $gsw/engine-ts "npx vitest run$(printf ' --silent%.0s' {1..200})" >/dev/null
check "guard suites: … and it is cut" '[ -s $gsl ] && [ "$(cut -f7 $gsl | wc -c)" -le 201 ]'

# the third one of one suite for one item
gs_run="~/.claude/skills/master/gates.sh run $gsw it --map .claude/master/gate-map.tsv --out /tmp/o"
gs_third() { rm -f $gsl; out=$(gs_g $gsw "$1"); grep -c "	suite-third	$2	" $gsl 2>/dev/null; }
check "guard third: one earlier run is no third" '[ "$(gs_third "$gs_run" observe)" = "" ]'
gs_ev 400 other "$gs_eng"; gs_ev 400 other "$gs_eng"
check "guard third: another item's runs do not count" '[ "$(gs_third "$gs_run" observe)" = "" ]'
gs_ev 400 it "$gs_eng" 143; gs_ev 400 it "$gs_eng" 76; gs_ev 400 it "$gs_eng" 0 "$(date -v-4d +%FT%T)"
check "guard third: a run that was stopped, or days ago, does not count" '[ "$(gs_third "$gs_run" observe)" = "" ]'
print -r -- "$(date +%FT%T)	heavy-end	npm test	400s exit 0 project=schuco item=it kind=tests wait=0 workers=3 load=3 cmd=$(gs_id "$gs_eng")" >> $gss/perf/events.log
check "guard third: only what the events call a suite counts" '[ "$(gs_third "$gs_run" observe)" = "" ]'
gs_ev 12 it "cd backend && npm test"; gs_ev 12 it "cd backend && npm test"
check "guard third: short ones do not count" '[ "$(gs_third "$gs_run" observe)" = "" ]'
gs_ev 430 it "$gs_eng" 1
check "guard third: two earlier runs: the next is seen, and runs" '[ "$(gs_third "$gs_run" observe)" = 1 ] && [ -z "$(gs_g $gsw "$gs_run")" ]'
check "guard third: … it says how many, and how many were red" 'grep -q "2 full runs.*1 red" $gsl'
check "guard third: … the same folder under a second item name" '[ "$(gs_third "${gs_run/ it / it-2 }" observe)" = 1 ]'
check "guard third: verify runs nothing" '[ "$(gs_third "~/.claude/skills/master/gates.sh verify r.json $gsw abc --map .claude/master/gate-map.tsv" observe)" = "" ]'
print it > $gs/permits/lander; check "guard third: the landing head gets its full set" '[ "$(gs_third "$gs_run" observe)" = "" ]'
check "guard third: … also under a second item name, when the permit holds the folder's" '[ "$(gs_third "${gs_run/ it / it-2 }" observe)" = "" ]'; rm $gs/permits/lander

# the switch
gs_w() { MASTER_STATE_DIR=$gss python3 -I $skill/guard_watch.py "$@" 2>&1; }
out=$(gs_w list); check "guard switch: nothing set: every rule only watches" '[[ $out == *"suite-by-hand	observe"* ]] && [[ $out == *"suite-third	observe"* ]]'
out=$(gs_w enforce suite-by-hnd); rc=$?; check "guard switch: a rule nobody knows is refused" '[ $rc != 0 ] && [[ $out == FAILED*suite-by-hand* ]] && [ ! -e $gss/guard-mode.tsv ]'
gs_w enforce suite-by-hand >/dev/null
rm -f $gsl; out=$(gs_g $gsw/engine-ts "npm test"); check "guard switch: enforce refuses, says the way out, and that nothing ran" '[[ $out == *"\"deny\""*gates.sh*MASTER_WHY*"Nothing in this command ran"* ]] && grep -q "	suite-by-hand	enforce	stopped	it	" $gsl'
check "guard switch: … the other rule still watches" '[ "$(gs_third "$gs_run" observe)" = 1 ] && [ -z "$(gs_g $gsw "$gs_run")" ]'
rm -f $gsl; out=$(gs_g $gsw/engine-ts "MASTER_WHY='measure the time of the suite' $gs_h npm test"); check "guard switch: a reason in the command lets it run and is kept" '[ -z "$out" ] && grep -q "	suite-by-hand	enforce	passed: measure the time of the suite	it	" $gsl'
out=$(gs_g $gsw/engine-ts "export MASTER_WHY='measure the time'; npm test"); check "guard switch: … exported too" '[ -z "$out" ]'
out=$(gs_g $gsw/engine-ts "MASTER_WHY=x npm test"); check "guard switch: … one letter is no reason" '[[ $out == *"\"deny\""* ]]'
check "guard switch: … and it says how long a reason is, and where it stands" '[[ $out == *"8 letters"*"directly before"* ]]'
out=$(gs_g $gsw/engine-ts "MASTER_WHY='measure the time of it' true; npm test"); check "guard switch: … and it counts for its own command" '[[ $out == *"\"deny\""* ]]'
rm -f $gsl; out=$(gs_g $gsw/engine-ts "pkill vitest; npm test"); check "guard switch: what an older block refused is not counted" '[[ $out == *"\"deny\""*pkill* ]] && [ ! -e $gsl ]'
gs_w enforce suite-third >/dev/null; out=$(gs_g $gsw "$gs_run"); check "guard switch: the third one, enforced" '[[ $out == *"\"deny\""*"2 full runs"* ]]'
gs_w observe suite-by-hand >/dev/null; gs_w observe suite-third >/dev/null
for i in 1 2 3 4 5 6; do gs_w enforce suite-by-hand >/dev/null & gs_w enforce suite-third >/dev/null & wait; [ "$(gs_w list | grep -c "^suite-.*	enforce	")" = 2 ] || break; gs_w observe suite-by-hand >/dev/null & gs_w observe suite-third >/dev/null & wait; done
check "guard switch: two switched at the same time both stay" '[ "$(gs_w list | grep -c "^suite-.*	observe	")" = 2 ]'
rm -f $gsl; out=$(gs_g $gsw/engine-ts "npm test"); check "guard switch: and back to watching" '[ -z "$out" ] && [ -s $gsl ]'
rm -rf $gsl; mkdir $gsl; out=$(gs_g $gsw/engine-ts "npm test"); check "guard switch: a log it cannot write stops nobody" '[ -z "$out" ]'; rmdir $gsl

# the list for master: what was seen, and a third that ran nothing (all reused) as a false hit
gs_old() { print -r -- "$1	suite-third	observe	would-stop	$2	why	gates.sh run" >> $gsl; }
gs_old 2026-12-20T10:00:00 a; gs_old 2026-12-20T12:00:00 b
print -r -- "2026-12-20T10:20:00	heavy-end	npm test	400s exit 0 project=schuco item=a kind=suite wait=0 workers=3 load=3 cmd=x" >> $gss/perf/events.log
out=$(gs_w report 2026-12-20); check "guard report: counts each rule, and a third that ran no suite as false" '[[ $out == *"suite-third"*"would-stop 2"*"ran no suite after all: 1"* ]] && [[ $out == *"2026-12-20T12:00:00"*b* ]]'
print -r -- "2026-12-2?broken	suite-third	observe	would-stop	a	why	gates.sh run" >> $gsl
out=$(gs_w report 2026-12-20); check "guard report: a damaged line is left out, the rest stands" '[[ $out == *"would-stop 2"* && $out != *Traceback* ]]'
mv $gss/perf/events.log $gss/perf/kept; python3 -I -c 'import sys; l="2026-12-20T10:20:00\theavy-end\tnpm test\t400s exit 0 project=schuco item=q kind=suite wait=0 workers=3 load=3 cmd=12345678\n"; open(sys.argv[1],"w").write(l*(60000000//len(l)))' $gss/perf/events.log
t=$SECONDS; gs_g $gsw "$gs_run; $gs_run; $gs_run" >/dev/null; t=$((SECONDS-t)); mv $gss/perf/kept $gss/perf/events.log
check "guard suites: a very long events.log does not hold a command up (${t}s)" '[ $t -le 3 ]'

t=$SECONDS; gs_g $gsw/engine-ts "A=xxxxxxxx; for i in $(print -r -- {a..z}); do A=\$A\$A; done; npm test" >/dev/null; t=$((SECONDS-t))
check "guard suites: a value that doubles in a loop does not hold a command up (${t}s)" '[ $t -le 2 ]'
mkdir -p $gsw/engine-ts/many/{1..1500}; t=$SECONDS; gs_g $gsw/engine-ts "for i in $(print -r -- {1..150}); do npx vitest run test; done" >/dev/null; t=$((SECONDS-t)); rm -rf $gsw/engine-ts/many
check "guard suites: many passes over one big package neither (${t}s)" '[ $t -le 2 ]'

# every later block goes through the switch: the refusals written straight into the chain are the ones of before 01/01/2027
gs_n=$(sed -n '/^if schuco and db_bad/,$p' $skill/session-guard.py | grep -cE '^ +print\(')
check "guard switch: no new refusal beside the switch ($gs_n): add it with watched() in guard_watch.py, it observes first" '[ "$gs_n" = 12 ]'
