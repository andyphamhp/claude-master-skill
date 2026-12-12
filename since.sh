#!/bin/zsh
# Created by Andy
# "What has been done since …?" as one short report, from what really landed: git log of the main branch + the board
# (+ the client-file intake tracker, when the profile has one). Not from pmlog (metrics) and not from master's memory.
# Why (review 08-12/12): Andy kept asking "từ đêm qua đã làm gì", "xong hết chưa", "tất cả file a Tiến gửi xử lý hết chưa",
# and each answer was rebuilt by hand from the conversation.
#
# usage: since.sh <repo> <since> [--branch B] [--fetch] [--skip RE] [--board FILE] [--tracker FILE]
#   <since>        anything `git log --since` reads: "2026-12-11 22:00", "yesterday 18:00", "10 hours ago"
#   --branch B     the main branch (default main, else master); --fetch reads origin/B after a fetch (a lead with a site)
#   --skip RE      master's own commits (default '^Master'): counted apart; only those that accept / land / deploy are listed
#   --board FILE   the board: count the rows of its Sessions, Queued and Waiting tables
#   --tracker FILE the client-file intake tracker (a markdown table with a "File" and a "Status" column): files still open
# Prints (data in English; master writes the Vietnamese message for Andy from it):
#   since <since> · <branch> @<head>: <n> commits, <k> items, <m> by master
#   - <item> (<id>, <n> commits, last <hash> <dd/mm HH:MM>): <newest subject>      one line per item, newest first, at most
#   - +<n> more items: <names>                                   MASTER_SINCE_ITEMS (default 15); the rest by name only
#   - other: <n> commits (<newest subject>)                    commits with neither "<id> <item>:" nor "<item>:" in front
#   master: <hash> <subject>                                                         accept / land / deploy lines (max 8)
#   board: sessions <n> (<names>) · queued <n> · waiting <n>
#   tracker: <n> files, <open> open — <file> (<status>); …
# Exit 0; 2 on bad usage; 1 when the repo or branch cannot be read.
usage="usage: since.sh <repo> <since> [--branch B] [--fetch] [--skip RE] [--board FILE] [--tracker FILE]"
repo=$1; since=$2
[ -z "$repo" ] || [ -z "$since" ] && { echo $usage; exit 2; }
shift 2
branch=""; fetch=0; skip='^Master'; board=""; tracker=""
while [ $# -gt 0 ]; do
  case $1 in
    --branch) [ $# -ge 2 ] || { echo $usage; exit 2; }; branch=$2; shift 2 ;;
    --fetch) fetch=1; shift ;;
    --skip) [ $# -ge 2 ] || { echo $usage; exit 2; }; skip=$2; shift 2 ;;
    --board) [ $# -ge 2 ] || { echo $usage; exit 2; }; board=$2; shift 2 ;;
    --tracker) [ $# -ge 2 ] || { echo $usage; exit 2; }; tracker=$2; shift 2 ;;
    *) echo $usage; exit 2 ;;
  esac
done
git -C $repo rev-parse --git-dir >/dev/null 2>&1 || { echo "since: $repo is not a git repo"; exit 1; }
if [ -z "$branch" ]; then git -C $repo show-ref -q --verify refs/heads/main && branch=main || branch=master; fi
ref=refs/heads/$branch
if [ $fetch = 1 ]; then timeout 60 git -C $repo fetch -q origin 2>/dev/null; ref=refs/remotes/origin/$branch; fi
head=$(git -C $repo rev-parse -q --short --verify $ref) || { echo "since: no branch $ref in $repo"; exit 1; }
log=$(git -C $repo log --first-parent --since="$since" --format='%h%x09%ad%x09%s' --date=format:'%d/%m %H:%M' $ref)
# split master's bookkeeping from the work; group the work by its "<id> <item>:" subject
print -r -- "$log" | awk -F'\t' -v cap="${MASTER_SINCE_ITEMS:-15}" -v skip="$skip" -v since="$since" -v br="$branch" -v head="$head" '
  NF < 3 { next }
  {
    total++
    if (skip != "" && $3 ~ skip) {
      m++
      if ($3 ~ /[Aa]ccept|ACCEPT|[Ll]anded|LANDED|[Dd]eploy|[Ll]ive([^a-z]|$)/ && nm < 8) ml[++nm] = $1 " " substr($3, 1, 110)
      next
    }
    # "<id> <item>: …" (a ledger id: has a digit or a capital) or a bare "<item>: …"
    it = ""
    if (match($3, /^[^ ]*[0-9A-Z][^ ]* [a-z0-9][a-z0-9-]*: /)) { split($3, w, " "); id = w[1]; it = w[2] }
    else if (match($3, /^[a-z0-9][a-z0-9-]*: /)) { split($3, w, " "); id = "-"; it = w[1] }
    if (it != "") {
      sub(/:$/, "", it)
      if (!(it in n)) { order[++k] = it; ids[it] = id; last[it] = $1 " " $2; subj[it] = substr($3, RLENGTH + 1, 100) }
      n[it]++
    } else { o++; if (o == 1) osubj = substr($3, 1, 80) }
  }
  END {
    printf "since %s · %s @%s: %d commits, %d items, %d by master\n", since, br, head, total, k, m
    # a long window would print dozens of lines (a 2-day report: 71 lines / 7,700 chars): the newest `cap` items, then a count
    for (i = 1; i <= k && i <= cap; i++) { it = order[i]; printf "- %s (%s, %d commits, last %s): %s\n", it, ids[it], n[it], last[it], subj[it] }
    if (k > cap) { more = ""; for (i = cap + 1; i <= k && i <= cap + 12; i++) more = more (more == "" ? "" : ", ") order[i]; printf "- +%d more items: %s%s\n", k - cap, more, (k > cap + 12 ? ", …" : "") }
    if (o) printf "- other: %d commits (%s)\n", o, osubj
    for (i = 1; i <= nm; i++) print "master: " ml[i]
  }'
# rows of a markdown table under "## <name>" (header and separator lines left out)
# (a placeholder row whose first cell is "—", "-" or empty is not a row)
rows() { awk -F'|' -v h="^## $2" '$0 ~ h {s=1; next} /^## /{s=0} s && /^\|/ && !/^\|[-:| ]+\|[[:space:]]*$/ {n++; if (n == 1) next; c = $2; gsub(/^ +| +$/, "", c); if (c != "" && c != "—" && c != "-") print}' $1; }
if [ -n "$board" ]; then
  if [ -f $board ]; then
    ses=$(rows $board Sessions); names=$(print -r -- "$ses" | awk -F'|' 'NF > 2 {gsub(/^ +| +$/, "", $2); printf "%s%s", (c++ ? ", " : ""), substr($2, 1, 40)}')
    cnt() { [ -z "$1" ] && echo 0 || print -r -- "$1" | grep -c .; }
    echo "board: sessions $(cnt "$ses")${names:+ ($names)} · queued $(cnt "$(rows $board Queued)") · waiting $(cnt "$(rows $board Waiting)")"
  else echo "board: no file $board"; fi
fi
if [ -n "$tracker" ]; then
  if [ -f $tracker ]; then
    awk -F'|' '
      /^\|/ && !/^\|[-:| ]+\|[[:space:]]*$/ {
        if (!hdr) { for (i = 2; i < NF; i++) { c = tolower($i); gsub(/^ +| +$/, "", c); if (c == "file") fc = i; if (c == "status") sc = i }; hdr = 1; next }
        if (!fc || !sc) next
        f = $fc; s = $sc; gsub(/^ +| +$/, "", f); gsub(/^ +| +$/, "", s); total++
        if (tolower(s) !~ /^(done|answered|not needed|dropped)/) { open++; if (open <= 10) lst = lst (open > 1 ? "; " : "") substr(f, 1, 50) " (" substr(s, 1, 40) ")" }
      }
      END {
        if (!fc || !sc) { print "tracker: no File / Status columns"; exit }
        printf "tracker: %d files, %d open%s\n", total, open, (open ? " — " lst (open > 10 ? "; …" : "") : "")
      }' $tracker
  else echo "tracker: no file $tracker (create it: see the profile's intake tracker)"; fi
fi
exit 0
