# Created by Andy
# Sourced by run.sh (needs $tmp, $skill, check). Point 2 of 31/12: master's own board commits moved main and a session was asked for
# a third gates run. Two halves: gates.sh verify judges what changed since the gated head by the gate map, and board-commit.sh
# holds a commit that a gate reads while an item lands.
gs_r=$tmp/gs-r; gs_o=$tmp/gs-o; mkdir -p $gs_o; git init -q -b main $gs_r
gs_g() { git -C $gs_r -c user.email=t@t -c user.name=t "$@"; }
gs_w() { local f; for f in "$@"; do mkdir -p $gs_r/${f:h}; print -r -- "line $RANDOM$RANDOM" >> $gs_r/$f; done; gs_g add -A; gs_g commit -q -m "x: ${1:t}"; }
gs_w src/a.ts fixtures/f.json fixtures/requirements/l.json docs/briefs/old.md docs/PLAN.md docs/evidence/x/pic.png package.json
gs_g checkout -q -b gsit
# the suite reads fixtures without the ledger's folder; the ledger gate reads that folder. Both write down that they ran.
printf '%s\t%s\t%s\n' 'src/*' "echo suite >> $gs_o/ran" 'src fixtures !fixtures/requirements' 'fixtures/*' "echo suite >> $gs_o/ran" 'src fixtures !fixtures/requirements' \
  'fixtures/requirements/*' "echo ledger >> $gs_o/ran" 'fixtures/requirements' 'other/*' "echo other >> $gs_o/ran" 'fixtures/requirements other' > $gs_o/map.tsv
gs_run() { MASTER_STATE_DIR=$gs_o/state $skill/gates.sh run $gs_r ${1:-gsit} --map $gs_o/map.tsv --out ${2:-$gs_o} --no-heavy "${@:3}" 2>&1; }
gs_v() { out=$(MASTER_STATE_DIR=$gs_o/state $skill/gates.sh verify $gs_o/gsit.gates.json $gs_r $(git -C $gs_r rev-parse HEAD) --map ${1:-$gs_o/map.tsv} --base main 2>&1); rc=$?; }
gs_w src/a.ts; gs_w other/o.txt; gs_run > /dev/null; gs_h=$(git -C $gs_r rev-parse HEAD); gs_cache=$gs_o/state/gates-cache
gs_at() { gs_g checkout -q -B gst $gs_h; }
# <name> <ok|red> <text the answer holds> <path>…
gs_t() { gs_at; gs_w "${@:4}"; gs_v; gs_x=$3   # check evaluates its text where $3 is another one
  if [ $2 = ok ]; then check "gates since: $1" '[ $rc = 0 ] && [[ $out == *"no gate reads what changed since the gated head"*"$gs_x"*"gates verified gsit @"* ]]'
  else check "gates since: $1" '[ $rc = 1 ] && [[ $out == *"another tree"*"$gs_x"* ]] && [[ $out != *"gates verified"* ]]'; fi; }
gs_v; check "gates since: the gated head itself is verified, nothing said about a change" '[ $rc = 0 ] && [[ $out != *"since the gated"* ]]'
gs_t "board files no gate reads pass, and are named" ok "docs/PLAN.md" docs/PLAN.md docs/briefs/new.md docs/review-runner/cost-log.jsonl
gs_t "an evidence picture passes" ok "docs/evidence/x/pic2.png" docs/evidence/x/pic2.png
gs_t "an evidence drawing is red: a suite may read it" red "docs/evidence/x/a.dxf" docs/evidence/x/a.dxf
gs_t "code that no row of the map names is red" red "scripts/new.mjs" scripts/new.mjs
gs_t "a script under docs is red" red "docs/briefs/t.py" docs/briefs/t.py
gs_t "a picture outside docs is red" red "web/a.png" web/a.png
gs_t "a root file is read by every gate, so red" red "package.json" package.json
gs_t "a lockfile anywhere is red" red "x/package-lock.json" x/package-lock.json
gs_t "code a gate reads is red and names the gate" red "echo suite" src/a.ts
gs_t "one document does not carry the code beside it" red "src/b.ts" docs/PLAN.md src/b.ts
gs_t "a ledger file whose gate has not run on it is red and names the gate" red "echo ledger" fixtures/requirements/l.json
check "gates since: … and does not name the suite, which leaves that folder out" '[[ $out != *"echo suite"* ]]'
# the ledger gate alone on the new content: another item's run, or this one's, leaves its pass in the cache
gs_at; gs_w fixtures/requirements/l.json docs/PLAN.md; : > $gs_o/ran; mkdir -p $gs_o/o2; gs_run gsit $gs_o/o2 > /dev/null
check "gates since: a new run on that head runs only the gates that read the change" '[ "$(sort $gs_o/ran | tr "\n" " ")" = "ledger other " ]'
gs_v; check "gates since: … then the old receipt holds, and each pass it leans on is named" '[ $rc = 0 ] && [[ $out == *"passed on the new content: echo ledger"* ]] && [[ $out == *"passed on the new content: echo other"*"gates verified gsit @"* ]]'
gs_w docs/briefs/after.md; gs_v; check "gates since: … also with a document on top" '[ $rc = 0 ]'
for f in $gs_cache/*(N.); do python3 -I -c 'import sys;p=sys.argv[1];a=open(p).read().split("\t");a[0]=str(int(a[0])-8*86400);open(p,"w").write("\t".join(a))' $f; done
gs_v; check "gates since: a pass older than 7 days does not count" '[ $rc = 1 ] && [[ $out == *"another tree"*"echo ledger"* ]]'
rm -f $gs_cache/*(N.); gs_v; check "gates since: no pass at all is red" '[ $rc = 1 ]'
# a red ledger run on the new content must not leave a pass
gs_at; gs_w fixtures/requirements/l.json; sed "s|echo ledger >> $gs_o/ran|false|" $gs_o/map.tsv > $gs_o/red.tsv
MASTER_STATE_DIR=$gs_o/state $skill/gates.sh run $gs_r gsit --map $gs_o/red.tsv --out $gs_o/o2 --no-heavy > /dev/null 2>&1
gs_v $gs_o/red.tsv; check "gates since: a gate that is red on the new content keeps it red" '[ $rc = 1 ] && [[ $out == *"another tree"* ]]'
# deletions: a gate may check that a file it does not name exists (the ledger gate does so for documents WORKING-RULES.md names)
gs_at; gs_g rm -q docs/PLAN.md; gs_g commit -q -m del; gs_v
check "gates since: a deleted document is red" '[ $rc = 1 ] && [[ $out == *"another tree"*"docs/PLAN.md"* ]]'
gs_at; gs_g mv docs/PLAN.md docs/PLAN2.md; gs_g commit -q -m mv; gs_v; check "gates since: a renamed document is red" '[ $rc = 1 ]'
gs_at; rm $gs_r/docs/PLAN.md; ln -s ../src/a.ts $gs_r/docs/PLAN.md; gs_g add -A; gs_g commit -q -m link; gs_v
check "gates since: a document turned into a link is red" '[ $rc = 1 ]'
gs_at; ln -s ../src/a.ts $gs_r/docs/new.md; gs_g add -A; gs_g commit -q -m link; gs_v; check "gates since: a new link is red" '[ $rc = 1 ]'
gs_at; gs_w docs/PLAN.md; print -r -- "$(<$gs_o/map.tsv)"$'\n'$'docs/never/*\ttrue x\t-' > $gs_o/dash.tsv
gs_v $gs_o/dash.tsv; check "gates since: a never-reuse row the item does not need is no reason" '[ $rc = 0 ]'
printf 'src/*\ttrue y\t-\n' >> $gs_o/dash.tsv; gs_v $gs_o/dash.tsv; check "gates since: … one it needs is" '[ $rc = 1 ] && [[ $out == *"another tree"*"true y"* ]]'
# 31/12, the real map: the ledger row still named a folder that had left the repo. Its pass was never kept, and nobody was told.
sed $'s|\tfixtures/requirements$|\tfixtures/requirements gone/dir|' $gs_o/map.tsv > $gs_o/gone.tsv
gs_at; gs_w fixtures/requirements/l.json; mkdir -p $gs_o/o3; out=$(MASTER_STATE_DIR=$gs_o/state $skill/gates.sh run $gs_r gsit --map $gs_o/gone.tsv --out $gs_o/o3 --no-heavy 2>&1); rc=$?
check "gates run: a row that names a path the commit does not have is told, with the path; the run counts" '[ $rc = 0 ] && [[ $out == *"runs every time: echo ledger"*"gone/dir"*"gates ok gsit"* ]]'
check "gates run: … and only that row" '[[ $out != *"runs every time: echo suite"* && $out != *"runs every time: echo other"* ]]'
gs_v $gs_o/gone.tsv; check "gates since: … verify stays red and names the path, not only a missing pass" '[ $rc = 1 ] && [[ $out == *"another tree"*"echo ledger"*"gone/dir"* ]]'
out=$(MASTER_STATE_DIR=$gs_o/state $skill/gates.sh run $gs_r gsit --map $gs_o/map.tsv --out $gs_o/o3 --no-heavy 2>&1); check "gates run: a map without such a row says nothing" '[[ $out != *"never reused"* ]]'
# a row whose glob names a file its third column does not hold: the kept pass says nothing about that file
printf 'lib/*\techo lib\tsrc\n' | cat $gs_o/map.tsv - > $gs_o/glob.tsv
gs_at; gs_w src/a.ts; gs_w lib/x.ts; mkdir -p $gs_o/o4; MASTER_STATE_DIR=$gs_o/state $skill/gates.sh run $gs_r gsit --map $gs_o/glob.tsv --out $gs_o/o4 --no-heavy > /dev/null 2>&1; gs_w lib/x.ts
out=$(MASTER_STATE_DIR=$gs_o/state $skill/gates.sh verify $gs_o/o4/gsit.gates.json $gs_r $(git -C $gs_r rev-parse HEAD) --map $gs_o/glob.tsv --base main 2>&1); rc=$?
check "gates since: a file that only the glob of a row names, not what the gate reads, is red" '[ $rc = 1 ] && [[ $out == *"another tree"*"lib/x.ts"*"echo lib"* ]]'
# a receipt with a red gate stays red whatever changed
python3 -I - $gs_o/gsit.gates.json <<'PY'
import json, sys
r = json.load(open(sys.argv[1])); r["commands"][0]["exit"] = 1; json.dump(r, open(sys.argv[1], "w"))
PY
gs_v; check "gates since: a red gate in the receipt stays red" '[ $rc = 1 ] && [[ $out == *"FAIL gate failed"* ]]'

# --- board-commit.sh while an item lands
gs_b=$tmp/gs-b.git; git init -q --bare -b main $gs_b; gs_m=$tmp/gs-m; git clone -q $gs_b $gs_m 2>/dev/null
gs_a() { git -C $gs_m -c user.email=t@t -c user.name=t "$@"; }
mkdir -p $gs_m/.claude/master $gs_m/docs $gs_m/fixtures/requirements; cp $gs_o/map.tsv $gs_m/.claude/master/gate-map.tsv
echo p > $gs_m/docs/PLAN.md; echo l > $gs_m/fixtures/requirements/l.json; gs_a add -A; gs_a commit -q -m base; gs_a push -q -u origin main 2>/dev/null
gs_a worktree add -q $tmp/gs-land -b gs-land 2>/dev/null
gs_s=$tmp/gs-state; mkdir -p $gs_s/allow
gs_c() { out=$(GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t MASTER_STATE_DIR=$gs_s MASTER_ALLOW_DIR=$gs_s/allow $skill/board-commit.sh $gs_m -m "board" "$@" 2>&1); rc=$?; }
gs_n() { print -r -- "$RANDOM$RANDOM" >> $gs_m/$1; }
gs_n fixtures/requirements/l.json; gs_c fixtures/requirements/l.json
check "board-commit: no lander → a ledger file goes through" '[ $rc = 0 ] && [[ $out == "board-commit ok "*pushed* ]]'
echo gs-land > $gs_s/allow/lander; gs_n docs/PLAN.md; gs_c docs/PLAN.md; gs_nl=$'\n'
check "board-commit: while an item lands a file no gate reads goes through, without a word" '[ $rc = 0 ] && [[ $out == "board-commit ok "*pushed* && $out != *$gs_nl* ]]'
gs_n fixtures/requirements/l.json; gs_hd=$(git -C $gs_m rev-parse HEAD); gs_c docs/PLAN.md fixtures/requirements
check "board-commit: … a ledger file is held: lander, file and gate named, nothing committed or staged" \
  '[ $rc = 1 ] && [[ $out == "board-commit HELD: gs-land is landing"*"fixtures/requirements/l.json"*"echo ledger"*"--now"* ]] && [ "$(git -C $gs_m rev-parse HEAD)" = $gs_hd ] && git -C $gs_m diff --cached --quiet'
gs_c --now fixtures/requirements/l.json; check "board-commit: --now commits it all the same" '[ $rc = 0 ] && [[ $out == *"board-commit ok "*pushed* ]]'
gs_c fixtures/requirements/l.json; check "board-commit: a listed file without a change is no reason to hold" '[ $rc = 0 ] && [[ $out == "board-commit nothing to commit"* ]]'
gs_n fixtures/requirements/new.json; gs_c fixtures/requirements/new.json; check "board-commit: a new file counts" '[ $rc = 1 ] && [[ $out == *HELD*new.json* ]]'
rm $gs_m/fixtures/requirements/new.json
# a held file committed before without a push goes out with the next push: looked at too
gs_n fixtures/requirements/l.json; gs_c --no-push fixtures/requirements/l.json; check "board-commit: --no-push commits a held file, nothing leaves" '[ $rc = 0 ] && [[ $out == *"not pushed"* ]]'
gs_n docs/PLAN.md; gs_hd=$(git -C $gs_m rev-parse HEAD); gs_c docs/PLAN.md
check "board-commit: … the next commit would push it: held, with the file named" '[ $rc = 1 ] && [[ $out == *"HELD: gs-land is landing"*"fixtures/requirements/l.json"* ]] && [ "$(git -C $gs_m rev-parse HEAD)" = $gs_hd ]'
gs_c nowhere.md; check "board-commit: … also when nothing new is listed" '[ $rc = 1 ] && [[ $out == *HELD*l.json* ]]'
gs_c --now docs/PLAN.md; check "board-commit: … --now pushes both" '[ $rc = 0 ] && [[ $out == *"pushed (1 files, 1 earlier"* ]]'
echo other-project > $gs_s/allow/lander; gs_n fixtures/requirements/l.json; gs_c fixtures/requirements/l.json
check "board-commit: the lander of another project holds nothing here" '[ $rc = 0 ]'
rm -f $gs_s/allow/lander
# a gates run that is going: a note, no hold
cat > $gs_o/slow.tsv <<EOF
fixtures/*	while [ ! -e $gs_o/go ]; do sleep 0.1; done	fixtures
EOF
echo z >> $tmp/gs-land/fixtures/requirements/l.json; git -C $tmp/gs-land -c user.email=t@t -c user.name=t commit -q -am "x: work"
MASTER_STATE_DIR=$gs_s $skill/gates.sh run $tmp/gs-land gs-land --map $gs_o/slow.tsv --out $gs_o/o2 --no-heavy --base main > $gs_o/slow.log 2>&1 & gs_p=$!
for i in {1..100}; do [ -n "$(print $gs_s/gates-running/*(N))" ] && break; sleep 0.1; done
gs_n fixtures/requirements/l.json; gs_c fixtures/requirements/l.json
check "board-commit: a gates run in the same repo → committed, and the line says which gate must run again" '[ $rc = 0 ] && [[ $out == *"board-commit ok "* ]] && [[ $out == *"gs-land"*"echo ledger"* ]]'
touch $gs_o/go; wait $gs_p
check "gates run: its mark is gone after the run" '[ -z "$(print $gs_s/gates-running/*(N))" ]'
mkdir -p $gs_s/gates-running; print -r -- "$gs_m/.git"$'\t'"dead-item"$'\t'"x" > $gs_s/gates-running/99999999
gs_n fixtures/requirements/l.json; gs_c fixtures/requirements/l.json; check "board-commit: the mark of a run that is dead says nothing" '[ $rc = 0 ] && [[ $out != *dead-item* ]]'
gs_a worktree remove --force $tmp/gs-land
