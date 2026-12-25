# Created by Andy
# What the tests cost, from events.log (perf-report.sh runs it after perf-kind.awk). ENVIRON: PT_DAYS = the days of the period
# (newest first), PT_PREV = the same number of days before; PT_LINE=1 prints one line only (checkpoint.sh).
# Lines written before 25/12 carry only the command and the seconds: project "?", kind from the command, wait from heavy-start.
function h(s) { return sprintf("%.1f", s / 3600) }
function kv(d, k,    m, i, a) { m = split(d, a, " "); for (i = 1; i <= m; i++) if (index(a[i], k "=") == 1) return substr(a[i], length(k) + 2); return "" }
function epoch(ts,    y, m, d, era, yoe, doy) {
  y = substr(ts, 1, 4) + 0; m = substr(ts, 6, 2) + 0; d = substr(ts, 9, 2) + 0
  if (m <= 2) y--
  era = int(y / 400); yoe = y - era * 400; doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
  return (era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy) * 86400 + substr(ts, 12, 2) * 3600 + substr(ts, 15, 2) * 60 + substr(ts, 18, 2)
}
BEGIN {
  FS = "\t"; nd = split(ENVIRON["PT_DAYS"], dl, " "); for (i = 1; i <= nd; i++) per[dl[i]] = 1
  m = split(ENVIRON["PT_PREV"], pl, " "); for (i = 1; i <= m; i++) per[pl[i]] = 2
}
{ d = substr($1, 1, 10) }
# a landing may start before the period
$2 == "done-report" { if (!($3 in from)) from[$3] = $1; next }
$2 == "landed" { if (per[d] == 1 && ($3 in from)) { ln++; li[ln] = $3; lh[ln] = (epoch($1) - epoch(from[$3])) / 3600 } delete from[$3]; next }
!(d in per) { next }
{ w = per[d] }
$2 == "heavy-start" { if (index($4, " project=")) next; s = $4; sub(/^waited /, "", s); q[w] += s + 0; dq[d] += s + 0; next }
$2 == "heavy-end" || $2 == "gate-reused" {
  p = kv($4, "project"); it = kv($4, "item"); k = kv($4, "kind"); s = $4 + 0
  if (p == "") p = "?"; if (it == "") it = "-"
  if (k == "") { k = describe($3); sub(/\t.*/, "", k) }
  key = p SUBSEP k; if (w == 1) keys[key] = 1
  if ($2 == "gate-reused") { ru[w, key]++; sv[w, key] += s; if (k == "suite") { dr[d]++; ds[d] += s; R[w]++; S[w] += s } next }
  wt = kv($4, "wait") + 0
  runs[w, key]++; sec[w, key] += s; wa[w, key] += wt; q[w] += wt; dq[d] += wt; T[w] += s
  if ($4 !~ /exit 0( |$)/) { fail[w, key]++; if (w == 1) kf[k]++ }
  if (w == 1) kr[k]++
  if (k == "suite") { F[w]++; H[w] += s; df[d]++; dh[d] += s }
  if (w == 1 && it != "-") { items[it] = p; ir[it]++; is[it] += s; iw[it] += wt; if (k == "suite") isu[it]++ }
  next }
$2 == "stall" { st[w]++; next }
$2 == "review" { if (w == 1) rev[$3]++; next }
$2 == "opened" { if (w == 1) { op++; md = kv($4, "model"); if (md != "") mods[md]++ } next }
$2 == "closed" { if (w == 1) cl++; next }
END {
  single = (nd == 1)
  if (ENVIRON["PT_LINE"] != "") {
    if (F[1] + F[2] + R[1] + q[1] + q[2] == 0) exit
    printf "tests %s: full suites %d (%s h), reused %d, queue %s h; %s: full suites %d (%s h), queue %s h\n", (single ? "today" : nd " days"), F[1], h(H[1]), R[1], h(q[1]), (single ? "day before" : "the " nd " before"), F[2], h(H[2]), h(q[2])
    exit }
  any = 0; for (k in keys) any = 1
  if (!any && !ln && !op) exit
  print "Tests by day:"
  for (i = nd; i >= 1; i--) { d = dl[i]; if (df[d] + dr[d] + dq[d] == 0) continue
    printf "  %s  full suites %d (%s h), reused %d (saved %s h), queue %s h\n", d, df[d], h(dh[d]), dr[d], h(ds[d]), h(dq[d]) }
  printf "Per project and kind (%d day(s); before: full suites %d (%s h), queue %s h, all jobs %s h; now all jobs %s h):\n", nd, F[2], h(H[2]), h(q[2]), h(T[2]), h(T[1])
  n = 0; for (k in keys) { n++; ks[n] = k }
  for (i = 2; i <= n; i++) { x = ks[i]; for (j = i - 1; j >= 1 && ks[j] > x; j--) ks[j+1] = ks[j]; ks[j+1] = x }
  for (i = 1; i <= n; i++) { k = ks[i]; split(k, a, SUBSEP)
    printf "  %s  %s  runs %d  %s h  wait %s h  failed %d  reused %d  saved %s h | before: runs %d  %s h\n", a[1], a[2], runs[1,k], h(sec[1,k]), h(wa[1,k]), fail[1,k], ru[1,k], h(sv[1,k]), runs[2,k], h(sec[2,k]) }
  print "Top items (run + waiting):"
  for (r = 1; r <= 10; r++) { best = ""; bv = -1; for (it in items) if (is[it] + iw[it] > bv) { bv = is[it] + iw[it]; best = it }
    if (best == "") break
    printf "  %s  %s  runs %d  %s h  wait %s h  full suites %d  reviews %d\n", best, items[best], ir[best], h(is[best]), h(iw[best]), isu[best], rev[best]; delete items[best] }
  if (ln) { printf "Landings (done report to live):"; for (i = 1; i <= ln; i++) printf "%s %s %.1f h", (i > 1 ? "," : ""), li[i], lh[i]; print "" }
  printf "Work: sessions opened %d, closed %d", op, cl; for (md in mods) printf ", %s %d", md, mods[md]; printf "; stalls %d (before %d)\n", st[1], st[2]
  print "Suggestions (tests):"; any = 0
  if (q[1] > 3600 && q[1] * 4 > T[1]) { printf "  - jobs waited %s h for %s h of running: full suites only on the head that lands; share one run between items that do not touch\n", h(q[1]), h(T[1]); any = 1 }
  for (it in isu) if (isu[it] > 3) { printf "  - %s ran %d full suites: run named or related tests while working\n", it, isu[it]; any = 1 }
  for (k in kr) if (kr[k] >= 5 && kf[k] * 5 > kr[k]) { printf "  - %s: %d of %d runs failed: run the named test alone before the whole set\n", k, kf[k], kr[k]; any = 1 }
  if (F[1] > 5 && !R[1]) { print "  - no full suite was reused: give the gate map its third column (dependency paths)"; any = 1 }
  if (H[2] > 0 && H[1] > H[2] * 1.2) { printf "  - full-suite hours up %d%% on the days before\n", (H[1] / H[2] - 1) * 100; any = 1 }
  if (st[1] > 0) { printf "  - %d stall(s): compare their times with the jobs running then (events.log)\n", st[1]; any = 1 }
  if (!any) print "  - none"
}
