#!/bin/zsh
# Created by Andy
# Compact plain-text report of the machine-health log written by perf-log.sh and the events written by open-session.sh /
# close-session.sh / heavy.sh (both in $STATE/perf/, STATE = $MASTER_STATE_DIR or <skill>/state).
# Usage: perf-report.sh [days=1]     (1 = today only)
#        perf-report.sh --line [days]  one line: full suites, their hours, reused passes, queue hours, against the days before
#        perf-report.sh --cloud [day]  at most 10 lines: did the test runs in Claude cloud pay off that day, and what they cost
# Why: master tunes MASTER_MACHINE_MAX / MASTER_HEAVY_SLOTS / "Max sessions" from these numbers, not from guesses (Andy 04/12: iTerm froze).
# Per day: samples, load1 max/avg, minutes cpu_idle<10, minutes memory pressure>=2, max claude, max swap, stalls, diag reports,
# heavy jobs, sessions opened/queued; then top-5 processes, a load/idle table by claude_count, and "Suggestions:" from simple rules.
# One sample = one minute at the default interval; minutes = samples x $MASTER_PERF_INTERVAL/60 (default 1).
skill=${0:A:h}; P=${MASTER_STATE_DIR:-$skill/state}/perf
# cloud (30/12 cloud-tests): from the events gates.sh writes (gate-cloud, cloud-session, cloud-fallback) and heavy-end
if [ "$1" = --cloud ]; then
  day=${2:-$(date +%F)}; [[ $day = <2000->-<->-<-> ]] || { echo "usage: perf-report.sh --cloud [YYYY-MM-DD]"; exit 2; }
  exec python3 -I - $P $day <<'PY'
import collections, datetime, gzip, pathlib, sys

P, day = pathlib.Path(sys.argv[1]), sys.argv[2]
first = (datetime.date.fromisoformat(day) - datetime.timedelta(days=5)).isoformat()
rows = []
for f in sorted(P.glob("events-*.log.gz")) + [P / "events.log"]:
    if not f.exists():
        continue
    with (gzip.open if f.suffix == ".gz" else open)(f, "rt", errors="replace") as h:
        for line in h:
            x = line.rstrip("\n").split("\t")
            if len(x) >= 4 and first <= x[0][:10] <= day:
                rows.append(x[:4])

def kv(detail):
    return dict(w.split("=", 1) for w in detail.split() if "=" in w)

def secs(detail):
    w = detail.split()
    return int(w[0][:-1]) if w and w[0].endswith("s") and w[0][:-1].isdigit() else None

def median(v):
    v = sorted(v)
    return v[len(v) // 2] if len(v) % 2 else (v[len(v) // 2 - 1] + v[len(v) // 2]) / 2

def span(v):
    return "median %.1f min, longest %.1f min" % (median(v) / 60, max(v) / 60) if v else "none"

# (label, long) -> what that command took here on the days before; "long" splits a whole suite from a small one
before, before_secs, before_all, here, here_red = collections.defaultdict(list), collections.defaultdict(list), [], [], 0
cloud, fallbacks, sessions = collections.defaultdict(list), [], []
for ts, event, name, detail in rows:
    d, k = ts[:10], kv(detail)
    s = secs(detail)
    if event == "heavy-end" and k.get("kind") == "suite" and s is not None:
        total = s + int(k.get("wait", "0") or 0)
        if d == day:
            here.append(total)
            here_red += " exit 0 " not in detail + " "
        else:
            before[name, s >= 60].append(total)
            before_secs[name, s >= 60].append(s)
            before_all.append(total)
    elif d != day:
        continue
    elif event == "gate-cloud" and s is not None:
        cloud[k.get("run", "?")].append((name, k.get("kind"), s, int(k.get("wall", s) or s), " exit 0 " not in detail + " "))
    elif event == "cloud-fallback":
        fallbacks.append(detail.split("why=", 1)[-1])
    elif event == "cloud-session":
        sessions.append((name, k))

suites = {r: [c for c in v if c[1] == "suite"] for r, v in cloud.items()}
suites = {r: v for r, v in suites.items() if v}
walls = [max(c[3] for c in v) for v in suites.values()]
red = sum(any(c[4] for c in v) for v in cloud.values())
out = ["cloud tests %s: runs cloud %d (%d suite commands), suite runs here %d | red cloud %d, here %d | fallbacks to this Mac %d"
       % (day, len(cloud), sum(map(len, suites.values())), len(here), red, here_red, len(fallbacks)),
       "asked->verdict cloud: %s | here: %s" % (span(walls), span(here)),
       "days before (%s on, full suites on this Mac): %s" % (first, span(before_all))]

# what the same commands would have cost here: only runs whose commands all have a figure from before
freed, unknown, same = 0, 0, []
for v in suites.values():
    total, whole = 0, True
    for name, _, s, _, _ in v:
        key = (name, s >= 60)
        if key in before:
            freed += median(before_secs[key])
            total += median(before[key])
        else:
            unknown, whole = unknown + 1, False
    if whole:
        same.append((max(c[3] for c in v), total))
if suites:
    out.append("Mac time freed: %.1f h (estimate: Mac median of the same command before%s)"
               % (freed / 3600, ", %d command(s) without one" % unknown if unknown else ""))

if sessions:
    per_run, unread = collections.defaultdict(list), 0
    parts = collections.Counter()
    for run, k in sessions:
        v = [k.get(f, "unknown") for f in ("in", "out", "cache_write", "cache_read")]
        if all(x.isdigit() for x in v):
            per_run[run].append(sum(map(int, v)))
            parts.update(dict(zip(("in", "out", "cache write", "cache read"), map(int, v))))
        else:
            unread += 1
            per_run[run].append(None)
    known = [sum(v) for v in per_run.values() if None not in v]
    line = "tokens: per run median %d, highest %d" % (median(known), max(known)) if known else "tokens: per run unknown"
    line += "; day %d (%s); sessions %d" % (sum(parts.values()), ", ".join("%s %d" % i for i in parts.items()) or "nothing readable",
                                            len(sessions))
    out.append(line + (", tokens unknown for %d" % unread if unread else ""))
    weeks = [w for _, k in sessions for w in k.get("week", "").replace("%", "").split("->") if w.isdigit()]
    out.append("weekly plan: %s" % ("%s%% at the first run -> %s%% at the last (whole account, not only tests)" % (weeks[0], weeks[-1])
                                    if weeks else "unknown"))
if fallbacks:
    top = collections.Counter(fallbacks).most_common(2)
    out.append("fallbacks: " + "; ".join("%dx %s" % (n, w[:70]) for w, n in top))

if same:
    now, mac = median([a for a, _ in same]), median([b for _, b in same])
    word = "better" if now < 0.8 * mac else "worse" if now > 1.2 * mac else "same"
    out.append("%s: cloud median %.1f min asked->verdict, the same commands on this Mac before %.1f min"
               % (word, now / 60, mac / 60))
elif cloud:
    out.append("same: nothing to compare the cloud runs with (no earlier figure for these commands)")
else:
    out.append("same: no cloud result that day, every test ran on this Mac" if here or fallbacks else "same: no test run that day")
# the tests that ran out of time in the cloud and were run again here: rows of the runner's own list (run.py keep_timeouts); the verdict stays the last line
try:
    with open(pathlib.Path.home() / ".cache/schuco-cloud-tests/timeouts.tsv", errors="replace") as h:
        late = [x for x in (line.split("\t") for line in h) if x[0] == day]
    out.insert(-1, "timed out in the cloud, run here: %d test(s) in %d run(s)" % (len(late), len({x[2] for x in late if len(x) > 2})))
except FileNotFoundError:
    out.insert(-1, "timed out in the cloud, run here: 0 test(s) in 0 run(s)")
print("\n".join(out))
PY
fi
line=""; [ "$1" = --line ] && { line=1; shift; }
n=${1:-1}; [[ $n = <-> ]] || { echo "usage: perf-report.sh [--line] [days=1]"; exit 2; }
# what the tests cost (perf-trend.awk): this period against the same number of days before; old months come from the .gz files
trend() {
  local cur=() prev=() i
  for i in {0..$((n-1))}; do cur+=($(date -v-${i}d +%F)); prev+=($(date -v-$((i+n))d +%F)); done
  { for i in $P/events-*.log.gz(N); do gzip -dc $i; done; [ -f $P/events.log ] && cat $P/events.log; } 2>/dev/null \
    | PT_DAYS="$cur" PT_PREV="$prev" PT_LINE=$line awk -f $skill/perf-kind.awk -f $skill/perf-trend.awk
}
[ -n "$line" ] && { trend; exit 0; }
days=(); for i in {0..$((n-1))}; do days+=($(date -v-${i}d +%F)); done
files=(); for d in ${(Oa)days}; do [ -f $P/$d.tsv ] && files+=($P/$d.tsv); done
[ ${#files} -eq 0 ] && { echo "perf-report: no samples in $P for the last $n day(s) (is perf-log.sh --install done?)"; trend; exit 0; }
[ -f $P/events.log ] && files+=($P/events.log)
awk -F'\t' -v days="${(Oj: :)days}" -v ncpu=${MASTER_NCPU:-$(sysctl -n hw.ncpu 2>/dev/null || echo 10)} -v step=${MASTER_PERF_INTERVAL:-60} '
function num(x) { return x ~ /^[0-9.]+$/ }
BEGIN { nd=split(days, dl, " "); for (i=1;i<=nd;i++) isday[dl[i]]=1; mins=step/60 }
FILENAME ~ /events\.log$/ {
  d=substr($1,1,10); if (!(d in isday)) next
  if ($2=="diag") dg[d]=dg[d] (dg[d]==""?"":", ") $3
  if ($2=="hog") { hg[$3]++; allhg++ }
  if ($2=="mark") { mk[d]=mk[d] (mk[d]==""?"":"; ") substr($1,12,5) " " $4; allmk++ }
  else if ($2=="heavy-end") { hn[d]++; ds=$4+0; ht[d]+=ds; if (ds>hm[d]) hm[d]=ds }
  else if ($2=="opened") op[d]++
  else if ($2=="queued") qu[d]++
  next }
FNR==1 { ph=0 }
$1=="ts" { next }
{ d=substr($1,1,10); if (!(d in isday)) next
  ns[d]++; tot++
  if (num($3)) { l=$3+0; ls[d]+=l; nl[d]++; if (l>lm[d]) lm[d]=l }
  if (num($5) && $5+0<10) lo[d]++
  if (num($7) && $7+0>=2) pr[d]++
  if (num($9) && $9+0>mc[d]) mc[d]=$9+0
  if (num($8) && $8+0>sw[d]) sw[d]=$8+0
  if (num($14)) { ic+=$14; nic++ }
  if ($20=="stall") { st[d]++; if ($19+0>sl[d]) sl[d]=$19+0; if ((num($13) && $13+0>0) || ph>0) sh++ }
  ph=(num($13)?$13+0:0)
  if (num($9)) { k=$9+0; kn[k]++; if (num($3)) { kl[k]+=$3; b=int($3*10); if (b>1999) b=1999; hist[k,b]++; kln[k]++ } if (num($5)) { ki[k]+=$5; kin[k]++ } }
  m=split($21, t3, ","); for (i=1;i<=m;i++) { nm=t3[i]; sub(/:[0-9.]+$/,"",nm); if (nm!="") tc[nm]++ }
}
END {
  for (i=nd;i>=1;i--) { d=dl[i]; if (!ns[d]) continue
    printf "%s  samples %d | load1 max %.1f avg %.1f | idle<10%%: %d min | mem pressure>=2: %d min | claude max %d | swap max %dMB\n", d, ns[d], lm[d], (nl[d]?ls[d]/nl[d]:0), lo[d]*mins, pr[d]*mins, mc[d], sw[d]
    printf "            stalls %d (longest %ds) | diag: %s | heavy jobs %d (%.0f min total, longest %.1f min) | sessions opened %d, queued %d\n", st[d], sl[d], (dg[d]==""?"none":dg[d]), hn[d], ht[d]/60, hm[d]/60, op[d], qu[d]
    if (mk[d]!="") printf "            Andy marks: %s\n", mk[d]
    allst+=st[d]; allpr+=pr[d]; alllo+=lo[d]; alldg+=(dg[d]!="") }
  printf "Top processes (samples in top3):"; for (r=1;r<=5;r++) { best=""; bc=0; for (nm in tc) if (tc[nm]>bc) { bc=tc[nm]; best=nm } if (best=="") break; printf "%s %s %d", (r>1?",":""), best, bc; delete tc[best] } print ""
  print "By claude_count:  count  samples  load1 avg  load1 p95  idle avg"
  for (k=0;k<=40;k++) if (kn[k]>0) {
    p95=""; if (kln[k]>0) { need=kln[k]*0.95; c=0; for (b=0;b<2000;b++) { c+=hist[k,b]; if (c>=need) { p95=b/10; break } } }
    printf "                  %5d  %7d  %9.1f  %9s  %8s\n", k, kn[k], (kln[k]?kl[k]/kln[k]:0), (p95==""?"-":sprintf("%.1f",p95)), (kin[k]?sprintf("%.0f%%",ki[k]/kin[k]):"-")
    if (!sug && kln[k]>=5 && p95>ncpu && k>1) { sug=1; s1=sprintf("p95 load1 %.1f at claude_count=%d exceeds %d cores: set MASTER_MACHINE_MAX=%d", p95, k, ncpu, k-1) } }
  print "Suggestions:"; any=0
  if (s1!="") { print "  - " s1; any=1 }
  if (allhg>0) { printf "  - CPU hogs (>150%%) by session:"; for (o in hg) printf " %s %d", o, hg[o]; print "  (events.log \"hog\" lines name the process)"; any=1 }
  if (allmk>0) { print "  - Andy marked lag: compare each mark time with that minute in the tsv (load, iterm_cpu, heavy_busy)"; any=1 }
  if (allst>0) { printf "  - %d stall(s) (machine froze, not slept)%s\n", allst, (sh>0?"; "sh" overlapped heavy jobs: lower MASTER_HEAVY_SLOTS by 1":""); any=1 }
  if (alldg>0) { print "  - macOS wrote diagnostic reports (see diag lines): check them against the stall times"; any=1 }
  if (nic>0 && ic/nic>30) { printf "  - iTerm avg CPU %.0f%% (>30): keep sessions in screen (MASTER_UI=screen), close extra iTerm windows\n", ic/nic; any=1 }
  if (allpr>0) { printf "  - memory pressure >=2 for %d min: lower Max sessions or MASTER_MACHINE_MAX\n", allpr*mins; any=1 }
  if (alllo>0 && tot>0 && alllo/tot>0.1) { printf "  - CPU idle <10%% in %d%% of samples: lower MASTER_HEAVY_SLOTS\n", alllo*100/tot; any=1 }
  if (!any) print "  - none: machine stayed within limits"
}' $files
trend
