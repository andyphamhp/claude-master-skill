# Created by Andy
# Sourced by run.sh (needs $tmp, $skill, check). Memory guard (31/12: kernel panic, one walk took 55 GB). Every cap here is a few hundred
# MB and the test process stops growing by itself at 900 MB: a guard that fails must not fill the Mac.
h=$skill/heavy.sh; mg=$skill/mem-guard.py; w=$skill/watch.sh; rm -rf "${tmp:?}"/heavy; mkdir -p $tmp/mem $tmp/heavy
cat > $tmp/mem/grow.py <<'PY'
import os, subprocess, sys, time
# grow.py <MB to reach> <pid file> [detach | orphan]: grows 20 MB every 0.05 s, then stays for 60 s
top, pidfile, how = int(sys.argv[1]), sys.argv[2], (sys.argv[3:] or [''])[0]
if how:
    c = subprocess.Popen([sys.executable, __file__, str(top), pidfile], start_new_session=True)
    sys.exit(0 if how == 'orphan' else c.wait())
open(pidfile, 'w').write(str(os.getpid()))
keep = []
time.sleep(float(os.environ.get('GROW_AFTER', 0)))
while len(keep) * 20 < min(top, 900):
    keep.append(bytearray(os.urandom(1048576) * 20))
    time.sleep(0.05)
time.sleep(float(os.environ.get("GROW_STAY", 60)))
PY
grow="/usr/bin/python3 $tmp/mem/grow.py"
fake() { print -l free=${1:-90} pressure=${2:-1} swap=${3:-0} segments=${4:-0} disk=${5:-100000} > $tmp/mem.fake.new; mv $tmp/mem.fake.new $tmp/mem.fake; }
alive() { local p=$(cat $1 2>/dev/null); [ -n "$p" ] && kill -0 $p 2>/dev/null; }
until_file() { local i; for i in {1..100}; do [ -s $1 ] && return 0; sleep 0.1; done; return 1; }

# --- one heavy.sh job
GROW_STAY=600 ${=grow} 100 $tmp/mem/by.pid & by=$!          # same program, not part of any job
t1=$SECONDS; out=$(MASTER_MEM_CAP=300 $h ${=grow} 900 $tmp/mem/a.pid detach 2>&1); rc=$?
check "mem: a detached child that grows is stopped at the cap → exit 76, one line with numbers and the largest process" \
  '[ $rc = 76 ] && [[ $out == *"over the cap of 300 MB"*"largest "*"(pid $(<$tmp/mem/a.pid)"* ]] && [ "$(print -r -- "$out" | grep -c .)" = 1 ] && [ $((SECONDS-t1)) -lt 20 ]'
check "mem: its whole tree is gone, a same-named process of nobody's job lives" '! alive $tmp/mem/a.pid && kill -0 $by'
check "mem: the stop is in events.log with the peak" 'grep -q "	mem-stop	.*exit 76 mem_peak=[0-9]" $tmp/perf/events.log'
check "mem: the stop is an alert for the watch" 'grep -q "over the cap of 300 MB" $tmp/heavy/mem-alerts'
check "mem: slot and readings are cleared after a stop" '[ ! -d $tmp/heavy/slot-1 ] && [ -z "$(print $tmp/heavy/mem-*.json(N))" ]'
out=$(MASTER_MEM_CAP=300 $h zsh -c "$grow 900 $tmp/mem/b.pid orphan; sleep 40" 2>&1); rc=$?
check "mem: a child whose parent has ended is still counted" '[ $rc = 76 ] && ! alive $tmp/mem/b.pid'
out=$(MASTER_MEM_CAP=300 $h /usr/bin/python3 -c 'import time; a = bytearray(120000000); time.sleep(2.5); raise SystemExit(7)' 2>&1); rc=$?
check "mem: a job under its cap runs to its own end, exit code kept, nothing said" '[ $rc = 7 ] && [ -z "$out" ]'
check "mem: heavy-end carries the peak" 'tail -1 $tmp/perf/events.log | grep -Eq "heavy-end.*exit 7 .* mem_peak=1[0-9][0-9]$"'
out=$(MASTER_MEM_CAP=300 $h zsh -c "$grow 900 $tmp/mem/c.pid orphan" 2>&1); rc=$?
for i in {1..100}; do alive $tmp/mem/c.pid || break; sleep 0.1; done
check "mem: what a finished job leaves behind stays guarded" '[ $rc = 0 ] && [ -s $tmp/mem/c.pid ] && ! alive $tmp/mem/c.pid'
out=$(MASTER_MEM_CAP=300 $h $h ${=grow} 900 $tmp/mem/n.pid 2>&1); rc=$?
check "mem: a nested job is stopped too, and no slot stays taken" '[ $rc = 76 ] && ! alive $tmp/mem/n.pid && MASTER_HEAVY_WAIT=0 $h true'
mkdir -p $tmp/mem/broken; cp $skill/*.sh $skill/*.awk $tmp/mem/broken/; echo 'raise SystemExit(3)' > $tmp/mem/broken/mem-guard.py
out=$($tmp/mem/broken/heavy.sh zsh -c 'exit 5' 2>&1); rc=$?
check "mem: a guard that does not work never stops a job" '[ $rc = 5 ]'
check "mem: caps per kind, machine.env and the caller win" '[ "$($mg cap suite)" = 12000 ] && [ "$(MASTER_MEM_CAP_SUITE=9000 $mg cap suite)" = 9000 ] && [ "$($mg cap nosuch)" = "$($mg cap other)" ] && [ "$(MASTER_MEM_CAP_OTHER=0 $mg cap other)" = 12000 ]'

# macOS hides the environment of zsh and perl (and of Chrome): ownership has to come from somewhere else
cat > $tmp/mem/let-go.py <<'PY'
import subprocess, sys, time
# let-go.py <seconds> <command…>: starts it in a session of its own and ends after that many seconds
subprocess.Popen(sys.argv[2:], start_new_session=True); time.sleep(float(sys.argv[1]))
PY
printf 'open F, ">", $ARGV[1]; print F $$; close F; sleep $ARGV[2]; my @a; for (1..$ARGV[0]/20) { push @a, "x" x 20971520; select undef, undef, undef, 0.05 } sleep 60;\n' > $tmp/mem/grow.pl
letgo="/usr/bin/python3 $tmp/mem/let-go.py"
out=$(MASTER_MEM_CAP=300 $h zsh -c "$letgo 0 /bin/zsh -c '$grow 900 $tmp/mem/z.pid; :'; sleep 40" 2>&1); rc=$?
check "mem: a shell that was let go at once, with the grower below it, is still the job's" '[ $rc = 76 ] && ! alive $tmp/mem/z.pid'
out=$(MASTER_MEM_CAP=300 $h zsh -c "$letgo 2 /usr/bin/perl $tmp/mem/grow.pl 700 $tmp/mem/p.pid 4; sleep 40" 2>&1); rc=$?
check "mem: an orphan whose environment macOS hides is still the job's" '[ $rc = 76 ] && ! alive $tmp/mem/p.pid'
out=$(MASTER_MEM_CAP=300 $h zsh -c "$letgo 0 /usr/bin/perl $tmp/mem/grow.pl 700 $tmp/mem/p0.pid 1; sleep 40" 2>&1); rc=$?
check "mem: an orphan with a hidden environment let go by the job's first process at once is still the job's" '[ $rc = 76 ] && ! alive $tmp/mem/p0.pid'
out=$(MASTER_MEM_CAP=300 $h zsh -c "sleep 5.4; $letgo 0 /usr/bin/perl $tmp/mem/grow.pl 700 $tmp/mem/p5.pid 1; sleep 40" 2>&1); rc=$?
check "mem: the same between two looks, seconds later" '[ $rc = 76 ] && ! alive $tmp/mem/p5.pid'
# a session opened from inside a job (a program called screen starts it) is no part of the job
printf '#include <unistd.h>\n#include <sys/wait.h>\nint main(int c,char**v){setsid();if(!fork())execv(v[1],v+1);wait(0);return 0;}\n' > $tmp/mem/screen.c
clang -O0 -o $tmp/mem/screen $tmp/mem/screen.c
MASTER_MEM_CAP=200 $h zsh -c "$tmp/mem/screen ${grow} 400 $tmp/mem/sc.pid & sleep 6" 2>$tmp/mem/sc.err; rc=$?; sleep 1
check "mem: what a session opened from inside a job does is not counted to the job" '[ $rc = 0 ] && alive $tmp/mem/sc.pid'
kill $(<$tmp/mem/sc.pid) 2>/dev/null
# a full disk: the readings cannot be written (a folder stands in their place; exec keeps the pid)
out=$(MASTER_MEM_CAP=300 zsh -c "mkdir -p $tmp/heavy/mem-\$\$.json/x; exec $h ${grow} 900 $tmp/mem/d.pid" 2>&1); rc=$?
check "mem: a stop is explained also when the readings cannot be written" '[ $rc = 76 ] && [[ $out == *"over the cap of 300 MB"* ]] && ! alive $tmp/mem/d.pid'
for i in {1..20}; do [ -z "$(print $tmp/heavy/mem-*.json.*(N))" ] && break; sleep 0.1; done      # another guard may be writing right now
check "mem: readings that could not be written leave no half file" '[ -z "$(print $tmp/heavy/mem-*.json.*(N))" ]'
rm -rf "${tmp:?}"/heavy/mem-<->.json(N/)
out=$(MASTER_MEM_EVERY=abc MASTER_MEM_CAP=300 $h ${=grow} 900 $tmp/mem/e.pid 2>&1); rc=$?
check "mem: a setting that is no number does not remove the guard" '[ $rc = 76 ] && ! alive $tmp/mem/e.pid'
# the guard itself is killed
guard_of() { /usr/bin/python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["guard"])' $tmp/heavy/mem-$1.json 2>/dev/null; }   # <pid of heavy.sh>
GROW_AFTER=4 MASTER_MEM_CAP=300 $h ${=grow} 900 $tmp/mem/k.pid 2>$tmp/mem/k.err & jk=$!
until_file $tmp/mem/k.pid; sleep 1; kg=$(guard_of $jk); kill -9 $kg; sleep 1.5; kg2=$(guard_of $jk)
wait $jk; rc=$?
check "mem: a guard that is killed starts again and still stops the job" '[ -n "$kg" ] && [ -n "$kg2" ] && [ "$kg" != "$kg2" ] && [ $rc = 76 ] && ! alive $tmp/mem/k.pid'
check "mem: an app window is told at any depth, a tool inside an app is not" '/usr/bin/python3 - $mg <<"PY"
import importlib.util, sys
s = importlib.util.spec_from_file_location("mg", sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
yes = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/Applications/Adobe Photoshop 2026/Adobe Photoshop 2026.app/Contents/MacOS/x",
       "/Applications/Setapp/A.app/Contents/MacOS/A", "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator",
       "/Users/a/Applications/B.app/Contents/MacOS/B", "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal",
       "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/H.app/Contents/MacOS/H"]
no = ["/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python",
      "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild", "/opt/homebrew/bin/node", "/Users/a/x/Applications/C.app/Contents/MacOS/C"]
raise SystemExit(0 if all(m.APP.match(p) for p in yes) and not any(m.APP.match(p) for p in no) else 1)
PY'

# --- the machine near its limit while jobs run: only the largest goes
export MASTER_MEM_EDGE_JOB=80
$h ${=grow} 60 $tmp/mem/s.pid 2>$tmp/mem/s.err & js=$!; $h ${=grow} 260 $tmp/mem/l.pid 2>$tmp/mem/l.err & jl=$!
until_file $tmp/mem/s.pid; until_file $tmp/mem/l.pid; sleep 3; fake 80 1 25000
wait $jl; rc=$?; sleep 3
check "mem: near the edge the largest job is stopped, with the reason" '[ $rc = 76 ] && grep -q "close to its memory limit: 25.0 GB swap" $tmp/mem/l.err && ! alive $tmp/mem/l.pid'
check "mem: near the edge the smaller job runs on" 'alive $tmp/mem/s.pid'
fake; kill -TERM $js; wait $js 2>/dev/null; unset MASTER_MEM_EDGE_JOB

# --- before the start
for c in "10:1:0:0:100000:memory free" "90:2:0:0:100000:pressure is high" "90:1:13000:0:100000:swap in use" "90:1:0:0:6000:disk free"; do
  a=(${(s.:.)c}); fake $a[1,5]; rm -f $tmp/mem/ran
  out=$(MASTER_MEM_WAIT=0 $h touch $tmp/mem/ran 2>&1); rc=$?
  check "mem: too little room ($a[6]) → exit 77, says why, nothing ran" '[ $rc = 77 ] && [[ $out == *"$a[6]"* ]] && [ ! -e $tmp/mem/ran ] && [ ! -d $tmp/heavy/slot-1 ]'
done
check "mem: a job that never got room is an alert for the watch" 'grep -q "did not run, no room in memory after 0s: .*disk free" $tmp/heavy/mem-alerts'
fake 90 1 13000; MASTER_MEM_STEP=1 $h touch $tmp/mem/ran 2>$tmp/mem/w.err & jw=$!; sleep 2.5
check "mem: a job that waits for memory holds no slot and is no slot waiter" '[ ! -d $tmp/heavy/slot-1 ] && [ -z "$(print $tmp/heavy/wait-*(N))" ] && [ ! -e $tmp/mem/ran ]'
fake; wait $jw; rc=$?
check "mem: it starts when there is room again, said once" '[ $rc = 0 ] && [ -e $tmp/mem/ran ] && [ "$(grep -c "waiting for memory" $tmp/mem/w.err)" = 1 ]'
out=$(MASTER_MEM_WAIT=0 $h zsh -c "printf 'swap=13000\n' > $tmp/mem.fake; $h echo inner" 2>&1); rc=$?; fake
check "mem: a job nested in a running one does not wait for memory its parent holds" '[ $rc = 0 ] && [[ $out == *inner* ]]'

# --- jobs outside heavy.sh. MASTER_MEM_ITEMS (run.sh) keeps the sweep off the real sessions of this Mac.
mi=probe-mem-$$; export MASTER_MEM_CAP_OUTSIDE=150
MASTER_ITEM=$mi ${=grow} 260 $tmp/mem/o.pid detach & jo=$!
MASTER_ITEM=other-$mi ${=grow} 260 $tmp/mem/x.pid & jx=$!
MASTER_ITEM=$mi MASTER_MEM_CAP=900 $h ${=grow} 260 $tmp/mem/g.pid 2>/dev/null & jg=$!
# a program that is really called claude, 260 MB, no part of any job
printf '#include <stdlib.h>\n#include <string.h>\n#include <unistd.h>\nint main(void){char*p=malloc(260u<<20);memset(p,1,260u<<20);sleep(60);return p[5];}\n' > $tmp/mem/claude.c
clang -O0 -o $tmp/mem/claude $tmp/mem/claude.c
MASTER_ITEM=$mi $tmp/mem/claude & jc=$!
for i in o x g; do until_file $tmp/mem/$i.pid; done; sleep 4
: > $tmp/heavy/mem-alerts; rm -f $tmp/heavy/mem-edge-hold; before=$(print $tmp/heavy/mem-<->.json(N) $tmp/heavy/mem-edge-hold(N)); ev=$(grep -c "" $tmp/perf/events.log)
out=$(MASTER_MEM_REPORT=100000 $mg sweep --dry 2>&1)
check "mem: sweep --dry says what it would stop, stops nothing and writes nothing" \
  '[[ $out == *"would stop a job of session $mi outside heavy.sh"* ]] && alive $tmp/mem/o.pid && [ ! -s $tmp/heavy/mem-alerts ] && [ "$(print $tmp/heavy/mem-<->.json(N) $tmp/heavy/mem-edge-hold(N))" = "$before" ] && [ "$(grep -c "" $tmp/perf/events.log)" = "$ev" ]'
MASTER_MEM_REPORT=100000 $mg sweep 2>$tmp/mem/sweep.err
check "mem: a session's job outside heavy.sh over the cap is stopped, with an alert and an event" \
  '! alive $tmp/mem/o.pid && grep -q "job of session $mi outside heavy.sh" $tmp/heavy/mem-alerts && grep -q "	mem-stop	$mi	outside" $tmp/perf/events.log'
check "mem: the sweep leaves a job of heavy.sh, claude itself and a process of nobody's session alone" 'alive $tmp/mem/g.pid && kill -0 $jc && alive $tmp/mem/x.pid && kill -0 $by'
check "mem: the sweep ran without an error" '[ ! -s $tmp/mem/sweep.err ]'
kill $jx $jc 2>/dev/null; kill -TERM $jg; wait $jo $jx $jc $jg 2>/dev/null
# its parent is gone, so nothing links it to a session (a child of this test is a child of the session that runs it)
# the agent: a child whose own environment does not name the session (Chrome hides it) and whose parent ends before it grows
MASTER_MEM_ITEMS="^(probe-mem-$$|unknown)\$" MASTER_MEM_AGENT_EVERY=0.5 MASTER_MEM_REPORT=100000 $mg agent & ja=$!
MASTER_ITEM=$mi GROW_AFTER=6 /usr/bin/python3 -c 'import os, subprocess, sys, time; e = dict(os.environ); e.pop("MASTER_ITEM"); subprocess.Popen(sys.argv[1:], env=e, start_new_session=True); time.sleep(4)' ${=grow} 260 $tmp/mem/h.pid
alive $tmp/mem/h.pid && was=1 || was=0; for i in {1..80}; do alive $tmp/mem/h.pid || break; sleep 0.1; done
check "mem: the agent remembers whose job it was after the parent has ended" '[ $was = 1 ] && ! alive $tmp/mem/h.pid'
# the guard of a heavy.sh job and the process that restarts it are both killed: the agent takes the job over
env -u MASTER_ITEM MASTER_MEM_CAP=200 $h /usr/bin/perl $tmp/mem/grow.pl 300 $tmp/mem/t.pid 5 2>$tmp/mem/t.err & jt=$!      # (a job of master: no item)
until_file $tmp/mem/t.pid; sleep 1.5
g=$(guard_of $jt); up=$(ps -o ppid= -p $g | tr -d ' '); kill -9 $up $g
was=0; sleep 1; alive $tmp/mem/t.pid && was=1; for i in {1..100}; do alive $tmp/mem/t.pid || break; sleep 0.1; done
[ $was = 1 ] && ! alive $tmp/mem/t.pid || kill -TERM $jt 2>/dev/null
wait $jt 2>/dev/null; rc=$?
check "mem: guard and its keeper killed → the agent stops the job at its own cap, heavy.sh says why" '[ $was = 1 ] && [ $rc = 76 ] && ! alive $tmp/mem/t.pid && grep -q "over the cap of 200 MB" $tmp/mem/t.err'
kill $ja; wait $ja 2>/dev/null
# a guard that stands still is no part of its job, and the agent waits three looks before it takes over
MASTER_ITEM=$mi GROW_STAY=30 MASTER_MEM_CAP=400 $h ${=grow} 220 $tmp/mem/v.pid 2>$tmp/mem/v.err & jv=$!
until_file $tmp/mem/v.pid; sleep 2; gv=$(guard_of $jv)
out=$(MASTER_MEM_ITEMS="^probe-mem-$$\$" MASTER_MEM_REPORT=100000 /usr/bin/python3 - $mg $tmp/heavy/mem-$jv.json $gv $(<$tmp/mem/v.pid) <<'PY'
import importlib.util, json, os, signal, sys
spec = importlib.util.spec_from_file_location('mg', sys.argv[1]); mg = importlib.util.module_from_spec(spec); spec.loader.exec_module(mg)
f, guard, job = sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
s = mg.Sweep()
for _ in range(5):
    s.look()
os.kill(guard, signal.SIGSTOP)
d = json.load(open(f)); d['at'] -= 100; d['cap'] = 100
mg.write(f, d)
print(' '.join((s.look(), 'alive' if mg.info(job) else 'gone')[1] for _ in range(3)), 'guard', 'alive' if mg.info(guard) else 'gone')
PY
)
kill -CONT $gv; wait $jv; rc=$?
check "mem: a guard that stands still: its job is taken over at the third look, not before; the guard itself lives" '[ "$out" = "alive alive gone guard alive" ] && [ $rc = 76 ]'
# two jobs of one parent whose guards are gone: each has its own cap
MASTER_MEM_ITEMS="^(probe-mem-$$|unknown)\$" MASTER_MEM_AGENT_EVERY=0.3 MASTER_MEM_REPORT=100000 $mg agent & ja=$!
MASTER_ITEM=$mi GROW_STAY=6 MASTER_MEM_CAP=300 $h ${=grow} 200 $tmp/mem/m1.pid 2>/dev/null & j1=$!
MASTER_ITEM=$mi GROW_STAY=6 MASTER_MEM_CAP=300 MASTER_HEAVY_MAX=2 $h ${=grow} 200 $tmp/mem/m2.pid 2>/dev/null & j2=$!
until_file $tmp/mem/m1.pid; until_file $tmp/mem/m2.pid; both=0; alive $tmp/mem/m1.pid && alive $tmp/mem/m2.pid && both=1; sleep 1
for j in $j1 $j2; do g=$(guard_of $j); kill -9 $(ps -o ppid= -p $g | tr -d ' ') $g; done
wait $j1; r1=$?; wait $j2; r2=$?; kill $ja; wait $ja 2>/dev/null
check "mem: two jobs without guards are not added together (at once: $both)" '[ $both = 1 ] && [ $r1 = 0 ] && [ $r2 = 0 ]'
# a job inside a job, all guards gone: one tree with the cap of the outer one, as a living guard counts it
cat > $tmp/mem/nest.zsh <<'ZSH'
# nest.zsh <heavy.sh> <grow.py> <folder> <inner MB>: 140 MB of its own, and a nested job
/usr/bin/python3 $2 140 $3/o.pid & o=$!
GROW_AFTER=4 $1 /usr/bin/python3 $2 $4 $3/i.pid; wait $o; exit 0
ZSH
# two jobs side by side; the shell that started the first turns into the heavy.sh of the second
cat > $tmp/mem/pair.zsh <<'ZSH'
$1 /usr/bin/python3 $2 140 $3/o.pid &
while [ ! -s $3/o.pid ]; do sleep 0.1; done
MASTER_HEAVY_MAX=2 exec $1 /usr/bin/python3 $2 $4 $3/i.pid
ZSH
nested() { # <MB of the inner job> [script] → $rc, $out
  rm -f $tmp/mem/o.pid $tmp/mem/i.pid; local f
  MASTER_ITEM=$mi GROW_STAY=9 MASTER_MEM_CAP=320 ${=2:-$h zsh $tmp/mem/nest.zsh} $h $tmp/mem/grow.py $tmp/mem $1 2>$tmp/mem/nest.err & jo=$!
  until_file $tmp/mem/o.pid; until_file $tmp/mem/i.pid; sleep 1; files=0
  for f in $tmp/heavy/mem-<->.json(N); do
    g=$(/usr/bin/python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print(d["guard"] if "cap" in d else "")' $f)
    [[ -n $g && $(ps -o command= -p $g) == *$mg\ job\ * ]] || continue       # old readings: that pid may be anybody's now
    kill -9 $(ps -o ppid= -p $g | tr -d ' ') $g; files=$((files+1))
  done
  export MASTER_MEM_CAP_OUTSIDE=10000; MASTER_MEM_ITEMS="^(probe-mem-$$|unknown)\$" MASTER_MEM_AGENT_EVERY=0.3 MASTER_MEM_REPORT=100000 $mg agent & ja=$!
  wait $jo; rc=$?; kill $ja; wait $ja 2>/dev/null; out=$(<$tmp/mem/nest.err); rm -f $tmp/heavy/mem-*.json(N)
}
keep_out=$MASTER_MEM_CAP_OUTSIDE
nested 100; check "mem: nested jobs without guards, together under the cap, end by themselves ($files guards killed)" '[ $files = 2 ] && [ $rc = 0 ] && [[ $out != *"heavy: "* ]]'
nested 240; check "mem: nested jobs without guards are added up: over the cap the whole tree goes, and the outer job says why" \
  '[ $files = 2 ] && [ $rc = 76 ] && [[ $out == *"over the cap of 320 MB"* ]] && ! alive $tmp/mem/o.pid && ! alive $tmp/mem/i.pid'
nested 240 "zsh $tmp/mem/pair.zsh"; check "mem: two jobs side by side are not one, also when the shell of the first became the second" \
  '[ $files = 2 ] && [ $rc = 0 ] && [[ $out != *"heavy: "* ]]'
export MASTER_MEM_CAP_OUTSIDE=$keep_out
# the agent must not end a healthy job by the smaller cap for jobs outside heavy.sh. It looks all the time here, to be there first.
MASTER_MEM_ITEMS="^(probe-mem-$$|unknown)\$" MASTER_MEM_AGENT_EVERY=0.05 MASTER_MEM_REPORT=100000 $mg agent & ja=$!
MASTER_ITEM=$mi GROW_STAY=5 MASTER_MEM_CAP=400 $h ${=grow} 220 $tmp/mem/q.pid 2>$tmp/mem/q.err & jq=$!
until_file $tmp/mem/q.pid; sleep 2; kill -9 $(guard_of $jq); wait $jq; rc=$?
check "mem: a guard killed once → the agent leaves the healthy job to the next guard" '[ $rc = 0 ] && [ ! -s $tmp/mem/q.err ]'
MASTER_ITEM=$mi GROW_STAY=9 MASTER_MEM_CAP=400 $h ${=grow} 220 $tmp/mem/r.pid 2>$tmp/mem/r.err & jr=$!
until_file $tmp/mem/r.pid; sleep 2; g=$(guard_of $jr); kill -STOP $g
/usr/bin/python3 -c 'import json, os, sys; f = sys.argv[1]; d = json.load(open(f)); d["at"] -= 100; json.dump(d, open(f + ".x", "w")); os.replace(f + ".x", f)' $tmp/heavy/mem-$jr.json
sleep 4; kill -CONT $g; wait $jr; rc=$?
check "mem: old readings of a guard that stood still (the Mac slept) do not end a healthy job" '[ $rc = 0 ] && [ ! -s $tmp/mem/r.err ]'
MASTER_ITEM=$mi MASTER_MEM_CAP=400 $h zsh -c "$grow 220 $tmp/mem/y.pid orphan" 2>/dev/null & jy=$!; wait $jy; until_file $tmp/mem/y.pid; sleep 4
check "mem: what a finished job left behind keeps the cap of that job" 'alive $tmp/mem/y.pid && [ -s $tmp/heavy/mem-$jy.json ]'
kill $(<$tmp/mem/y.pid) 2>/dev/null; sleep 5
check "mem: its readings are cleared when the last of it is gone" '[ ! -e $tmp/heavy/mem-$jy.json ]'
kill $ja; wait $ja 2>/dev/null
env -u MASTER_ITEM ${=grow} 260 $tmp/mem/f.pid orphan; until_file $tmp/mem/f.pid; jf=$(<$tmp/mem/f.pid); sleep 2
: > $tmp/heavy/mem-alerts; MASTER_MEM_REPORT=200 $mg sweep
check "mem: a large process that is not ours is reported and lives" 'grep -q "(pid $jf) holds .* nothing was stopped" $tmp/heavy/mem-alerts && kill -0 $jf'
kill $jf $by 2>/dev/null; wait $by 2>/dev/null; unset MASTER_MEM_CAP_OUTSIDE

# --- watch.sh: MEMORY
: > $tmp/heavy/mem-alerts; fake; $w probe-mm --once >/dev/null
fake 80 1 13000; out=$($w probe-mm --once); check "watch: short of memory → one MEMORY line with the numbers" '[[ $out == "MEMORY low: "*"swap 13.0 GB"*"largest "* ]]'
out=$($w probe-mm --once); check "watch: MEMORY once per crossing" '[ -z "$out" ]'
fake 80 1 10000; $w probe-mm --once >/dev/null; fake 80 1 13000; out=$($w probe-mm --once); check "watch: just under the limit and over again → no second MEMORY" '[ -z "$out" ]'
fake; $w probe-mm --once >/dev/null; fake 5; out=$($w probe-mm --once); check "watch: back to normal, then short again → MEMORY again" '[[ $out == "MEMORY low: free 5%"* ]]'
fake; $w probe-mm --once >/dev/null; printf '2026-12-31T01:44:00\tstopped "walk": why\n' >> $tmp/heavy/mem-alerts
out=$($w probe-mm --once); check "watch: a stop by the guard wakes master once" '[ "$out" = "MEMORY stopped \"walk\": why" ] && [ -z "$($w probe-mm --once)" ]'

check "watch: MEMORY has its section in ref/watch.md" 'grep -q "^## §MEMORY" $skill/ref/watch.md'

# --- session-guard: a script that starts a headless browser, told by its text
printf 'spawn(CHROME, ["--headless=new"], { detached: true })\n' > $tmp/mem/look.mjs; printf 'console.log(1)\n' > $tmp/mem/plain.mjs
check "guard: a script that starts headless Chrome is refused outside heavy.sh" '[ -n "$(sgc $tmp/mem "node look.mjs")" ] && [ -n "$(sgc / "cd $tmp/mem && node look.mjs")" ]'
check "guard: the same through heavy.sh, and a plain script, pass" '[ -z "$(sgc $tmp/mem "~/.claude/skills/master/heavy.sh node look.mjs")" ] && [ -z "$(sgc $tmp/mem "node plain.mjs")" ]'
printf 'import { p } from "./b.mjs";\nawait p.launch({ headless: true });\n' > $tmp/mem/imp.mjs
printf '// not through heavy.sh yet\nspawn(CHROME, ["--headless=new"]);\n' > $tmp/mem/note.mjs
printf 'const words = ["--headless"];\nconsole.log(words.length);\n' > $tmp/mem/text.mjs
check "guard: launch({ headless }) of an imported browser, and heavy.sh only in a comment, are refused" '[ -n "$(sgc $tmp/mem "node imp.mjs")" ] && [ -n "$(sgc $tmp/mem "node note.mjs")" ]'
check "guard: -h and --list of the script itself do not let it through" '[ -n "$(sgc $tmp/mem "node look.mjs -h 900")" ] && [ -n "$(sgc $tmp/mem "node look.mjs --list")" ]'
printf 'o.add_argument("--headless=new")\nd = webdriver.Chrome(options=o)\n' > $tmp/mem/sel.py
printf 'import os\nos.system(CHROME + " --headless=new")\n' > $tmp/mem/sys.py
printf 'startChrome(["--headless=new"]);\n' > $tmp/mem/help.mjs
printf 'class A {\n  #p = spawn(CHROME, ["--headless=new"]);\n}\n' > $tmp/mem/priv.mjs
for x in "python3 sel.py" "python3 sys.py" "node help.mjs" "node priv.mjs"; do check "guard: refused: $x" '[ -n "$(sgc $tmp/mem "$x")" ]'; done
printf 'args=("--headless=new")\n"$CHROME" "${args[@]}"\n' > $tmp/mem/arr.sh
printf '$CHROME_BIN --headless=new about:blank\n' > $tmp/mem/bin.sh
for x in "zsh arr.sh" "bash bin.sh"; do check "guard: refused: $x" '[ -n "$(sgc $tmp/mem "$x")" ]'; done
check "guard: a script that only holds the word passes" '[ -z "$(sgc $tmp/mem "node text.mjs")" ]'
rm -rf "${tmp:?}"/heavy "${tmp:?}"/mem
