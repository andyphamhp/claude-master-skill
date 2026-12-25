#!/bin/zsh
# Created by Andy
# Machine-health sampler. One run = one sample line appended to $STATE/perf/YYYY-MM-DD.tsv (STATE = $MASTER_STATE_DIR or <skill>/state).
# Usage: perf-log.sh               take one sample (+ check new macOS diagnostic reports, prune old files)
#        perf-log.sh --install     install + load the launchd agent com.andy.master-perf (every $MASTER_PERF_INTERVAL s, default 60)
#        perf-log.sh --uninstall   unload + delete it
#        perf-log.sh --status      one line: loaded?, last sample, samples today
#        perf-log.sh --mark "<note>"  Andy felt lag/freeze now: log a 'mark' event + a sample, so the report lines up his words with the numbers
# Why (Andy 04/12: iTerm2 hung, main thread 99% CPU; sessions and the Mac froze): record the machine over time so master's
# thresholds (MASTER_MACHINE_MAX, MASTER_HEAVY_SLOTS, Max sessions) are tuned from data, not guesses. perf-report.sh reads it.
# Cost: ~1.1 s wall (iostat 2 x 1 s), ~0.05 s CPU, once a minute, nice 10 + low-priority IO under launchd. One ps call for everything.
# A gap > 150 s since the previous sample is logged: gap_kind=sleep (the Mac slept: kern.waketime after the previous sample)
# or stall (it did not sleep, yet launchd/we could not run = the machine was frozen or thrashing).
# Test hooks: MASTER_PERF_FAKE_PS (file in `ps -axo pid=,pcpu=,rss=,comm=` format), MASTER_PERF_NOW (epoch),
# MASTER_PERF_DIAG_DIRS (colon list instead of the two DiagnosticReports dirs).
skill=${0:A:h}; STATE=${MASTER_STATE_DIR:-$skill/state}; P=$STATE/perf; label=com.andy.master-perf
plist=$HOME/Library/LaunchAgents/$label.plist; uid=$(id -u)
mkdir -p $P 2>/dev/null
case $1 in
  --install)
    mkdir -p ${plist:h}
    cat > $plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>/bin/zsh</string><string>${0:A}</string></array>
<key>StartInterval</key><integer>${MASTER_PERF_INTERVAL:-60}</integer>
<key>RunAtLoad</key><true/>
<key>ProcessType</key><string>Background</string>
<key>Nice</key><integer>10</integer>
<key>LowPriorityIO</key><true/>
<key>StandardErrorPath</key><string>$P/perf-log.err</string>
<key>StandardOutPath</key><string>/dev/null</string>
</dict></plist>
PL
    launchctl bootout gui/$uid/$label >/dev/null 2>&1
    launchctl bootstrap gui/$uid $plist 2>&1 && echo "installed $label (every ${MASTER_PERF_INTERVAL:-60}s, log $P)" || echo "FAILED to load $label"
    exit 0;;
  --uninstall)
    launchctl bootout gui/$uid/$label >/dev/null 2>&1; rm -f $plist; echo "uninstalled $label"; exit 0;;
  --mark)
    printf '%s\tmark\t-\t%s\n' "$(date +%FT%T)" "${${*[2,-1]}//$'\t'/ }" >> $P/events.log; $0 >/dev/null 2>&1; echo "marked"; exit 0;;
  --status)
    launchctl print gui/$uid/$label >/dev/null 2>&1 && l=loaded || l="not loaded"
    f=$P/$(date +%F).tsv; last=$(ls -1 $P/*.tsv(N) 2>/dev/null | tail -1)
    echo "perf-log $l, last sample $([ -n "$last" ] && tail -1 $last | cut -f1 || echo none), samples today $([ -f $f ] && echo $(( $(wc -l < $f) - 1 )) || echo 0)"
    exit 0;;
esac

now=${MASTER_PERF_NOW:-$(date +%s)}
day=$(date -r $now +%F); ts=$(date -r $now +%FT%T); f=$P/$day.tsv
# previous sample = last line of the newest tsv (before we add ours)
prev=""; last=$(ls -1 $P/*.tsv(N) 2>/dev/null | tail -1)
[ -n "$last" ] && prev=$(tail -1 $last | cut -f2)
[[ $prev = <-> ]] || prev=""

# one ps call for everything
if [ -n "$MASTER_PERF_FAKE_PS" ]; then psout=$(<$MASTER_PERF_FAKE_PS); cpids=""
else psout=$(ps -axo pid=,pcpu=,rss=,comm= 2>/dev/null); cpids=${(j:,:)${(f)"$(pgrep -x claude 2>/dev/null)"}}; fi
# awk emits: claude_count claude_cpu claude_rss_MB iterm_cpu iterm_rss_MB ws_cpu
read ccount ccpu crss icpu irss wcpu <<< "$(print -r -- "$psout" | awk -v cp=",$cpids," '
  { pid=$1; cpu=$2; rss=$3; n=$0; sub(/^ *[0-9]+ +[0-9.]+ +[0-9]+ +/,"",n); sub(/.*\//,"",n)
    if (n=="claude" || index(cp,","pid",")) { c++; cc+=cpu; cr+=rss }
    if (n=="iTerm2") { ic+=cpu; ir+=rss }
    if (n=="WindowServer") wc+=cpu }
  END { printf "%d %.1f %d %.1f %d %.1f\n", c, cc, cr/1024, ic, ir/1024, wc }')"
[ -z "$MASTER_PERF_FAKE_PS" ] && ccount=$(pgrep -x claude 2>/dev/null | wc -l | tr -d ' ')
top3=$(print -r -- "$psout" | awk '{ n=$0; sub(/^ *[0-9]+ +[0-9.]+ +[0-9]+ +/,"",n); sub(/.*\//,"",n); gsub(/[ \t]/,"_",n); if (n!="ps" && n!="iostat" && n!="") print $2, n }' \
  | sort -rn | head -3 | awk '{ printf "%s%s:%s", (NR>1?",":""), $2, $1 }')

read load1 load5 _ <<< "$(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}')"
idle=$(iostat -c 2 -w 1 2>/dev/null | tail -1 | awk '{ print $(NF-3) }'); [[ $idle = <-> ]] || idle=""
memfree=$(memory_pressure 2>/dev/null | grep -Eo 'free percentage: [0-9]+' | grep -Eo '[0-9]+$')
level=$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null)
swap=$(sysctl -n vm.swapusage 2>/dev/null | grep -Eo 'used = [0-9.]+M' | grep -Eo '[0-9.]+' | head -1)
screens=$(${MASTER_SCREEN:-screen} -ls 2>/dev/null | grep -Ec '^[[:space:]]+[0-9]+\.')
hv=$($skill/heavy.sh --status 2>/dev/null); hv=${${(s: :)hv}[2]}; hv=${hv%%/*}; hv=${hv%:}
speed=$(pmset -g therm 2>/dev/null | grep -Eo 'CPU_Speed_Limit *= *[0-9]+' | grep -Eo '[0-9]+$')
pmset -g batt 2>/dev/null | head -1 | grep -q 'Battery Power' && batt=1 || batt=0

# gap since previous sample
gap=0; kind=""
if [ -n "$prev" ] && [ $((now - prev)) -gt 150 ]; then
  gap=$((now - prev))
  # Slept = a sleep or wake inside the gap. kern.waketime alone missed lid-closed nights: the Mac sleeps, dark-wakes for
  # maintenance and sleeps again, and the last full wake can be before the gap (08/12: 13 "stalls" of 1,028-9,172 s were sleep).
  wake=$(sysctl -n kern.waketime 2>/dev/null | grep -Eo '^\{ sec = [0-9]+' | grep -Eo '[0-9]+')
  slept=$(sysctl -n kern.sleeptime 2>/dev/null | grep -Eo '^\{ sec = [0-9]+' | grep -Eo '[0-9]+')
  inside() { [ -n "$1" ] && [ $1 -ge $((prev - 2)) ] && [ $1 -le $now ]; }
  if inside "$wake" || inside "$slept"; then kind=sleep
  else
    from=$(date -r $prev '+%Y-%m-%d %H:%M:%S'); to=$(date -r $now '+%Y-%m-%d %H:%M:%S')
    if { [ -n "$MASTER_SLEEPLOG" ] && cat $MASTER_SLEEPLOG || pmset -g log 2>/dev/null | tail -4000; } \
      | awk -v a="$from" -v b="$to" '($1" "$2) >= a && ($1" "$2) <= b && / (Sleep|DarkWake|Wake) /{f=1} END{exit !f}'; then kind=sleep
    else kind=stall; fi
  fi
fi
[ -f $f ] || printf 'ts\tepoch\tload1\tload5\tcpu_idle\tmem_free\tpressure\tswap_used_mb\tclaude_count\tclaude_cpu\tclaude_rss_mb\tscreens\theavy_busy\titerm_cpu\titerm_rss_mb\twindowserver_cpu\tcpu_speed_limit\ton_battery\tgap_s\tgap_kind\ttop3\n' >> $f
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
  $ts $now "$load1" "$load5" "$idle" "$memfree" "$level" "$swap" "$ccount" "$ccpu" "$crss" "$screens" "$hv" \
  "$icpu" "$irss" "$wcpu" "$speed" $batt $gap "$kind" "$top3" >> $f
[ $gap -gt 0 ] && [ "$kind" = stall ] && printf '%s\tstall\t-\t%ss\n' $ts $gap >> $P/events.log
# CPU hogs: a process above ${MASTER_PERF_HOG:-150}% is traced up its parents to the `claude -n <name>` session (or "none") that started
# it, so the report says WHICH session caused the load (04/12 19:38: java at 594 % and load 201, owner unknown afterwards).
# Costs nothing unless a hog exists (one ps call per parent step, at most 15).
print -r -- "$psout" | awk -v lim=${MASTER_PERF_HOG:-150} '$2+0 > lim { print $1, $2 }' | head -3 |
while read hpid hcpu; do
  owner=none; p=$hpid
  for i in {1..15}; do
    p=$(ps -o ppid= -p $p 2>/dev/null | tr -d ' '); [ -z "$p" ] || [ "$p" -le 1 ] && break
    c=$(ps -o command= -p $p 2>/dev/null); [[ $c == *"claude -n "* ]] && { owner=${${c#*claude -n }%% *}; break; }
  done
  # the process name only (ucomm: the kernel's name, not argv[0]): a command line can hold a token or a customer's name
  hname=$(ps -o ucomm= -p $hpid 2>/dev/null | sed 's/ *$//'); hname=${hname// /_}
  printf '%s\thog\t%s\t%s%% pid %s: %s\n' $ts $owner $hcpu $hpid "${hname:-ended before the trace}" >> $P/events.log
done

# new macOS diagnostic reports since the last run (first run only seeds the marker)
marker=$P/.last-diag
if [ -f $marker ]; then
  for d in ${(s,:,)${MASTER_PERF_DIAG_DIRS:-/Library/Logs/DiagnosticReports:$HOME/Library/Logs/DiagnosticReports}}; do
    find $d -maxdepth 1 -type f -newer $marker \( -name '*.hang' -o -name '*.spin' -o -name '*.cpu_resource.diag' -o -name 'JetsamEvent*' -o -name '*.panic' \) 2>/dev/null \
      | while read r; do printf '%s\tdiag\t%s\t\n' $ts ${r:t} >> $P/events.log; done
  done
fi
touch $marker
find $P -maxdepth 1 -name '*.tsv' -mtime +${MASTER_PERF_KEEP_DAYS:-30} -delete 2>/dev/null
# events.log grows forever: once a day, lines older than the keep time are compressed per month
ev=$P/events.log
if [ -f $ev ] && [ ! -f $P/.events-pruned-$day ]; then
  cutoff=$(date -r $(( now - ${MASTER_PERF_KEEP_DAYS:-30} * 86400 )) +%F)
  # lines start with an ISO timestamp, so a string compare on the date part is a date compare; lines without one are kept
  # old lines are never deleted: they move to events-<YYYY-MM>.log.gz (gzip members are appended; an old hog line loses the
  # command it used to hold). Every month is built beside its archive first: the archives and the log are replaced only when
  # all of them worked, so a failed run leaves no line twice.
  n=$ev.new; rm -f $n $n.*(N); : > $n
  if awk -F'\t' -v OFS='\t' -v c="$cutoff" -v n="$n" '
    { d=substr($1,1,10)
      if (d ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ && d < c) { if ($2 == "hog") sub(/:.*/, "", $4); print > (n "." substr(d,1,7)); next }
      print > n }' $ev; then
    ok=1
    for f in $n.*(N); do
      z=$P/events-${f#$n.}.log.gz
      { [ ! -e $z ] || cp -p $z $f.gz; } && gzip -c $f >> $f.gz || { ok=0; break; }
    done
    if (( ok )); then
      for f in $n.<->-<->(N); do mv -f $f.gz $P/events-${f#$n.}.log.gz || ok=0; done
      (( ok )) && mv $n $ev
    fi
  fi
  rm -f $n $n.*(N)
  rm -f $P/.events-pruned-*(N); touch $P/.events-pruned-$day
fi
exit 0
