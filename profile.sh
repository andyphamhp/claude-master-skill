#!/bin/zsh
# Created by Andy
# Prints the path of the project's master profile, or "no profile" (exit 1).
# usage: profile.sh [dir]   (default: the current directory)
# The main checkout's profile wins over a worktree's copy: a worktree holds the profile as it was when it branched, so its
# Machines table and rules can be stale (08/12: about 35 schuco worktrees each carried their own copy).
# Order: the main checkout of the repo that holds <dir> (git --git-common-dir), then <dir> itself, then its git root.
# profile.sh --lint [dir]: the profile follows the skill's naming and launch rules (08/12: schuco still named its lead
#   schuco-6e and called nested start_session the default; Ultra still passed an old local_… id as master's address).
#   Prints one "LINT …" line per problem and exits 1, or "lint ok <profile>".
# profile.sh --load [dir]: what this master must read besides SKILL.md, decided by the profile, not by memory (SKILL.md Step 0;
#   on-compact.sh prints the same files after a compaction). Lines:
#     profile <path>
#     role lead|site|lone (host <h>)        lone = no Machines table: one machine, this master is its lead
#     role unknown (host <h> …)             the table lists other hosts, not this one: ask Andy once, work as nothing
#     read <file>                           one per file: role/lead-site.md + role/lead.md or role/site.md; ref/metrics.md when the
#                                           profile has a "## Metrics" section
#     RESTART: …                            this Mac started again after this master's last checkpoint (31/12: four sessions were dead,
#                                           the board said they ran): the master's sessions without a process, their worktrees with
#                                           uncommitted or unpushed work, a crash report if there is one. One line, until the next
#                                           checkpoint is written. Read only.
#   The host is `scutil --get LocalHostName` (MASTER_HOST overrides it, tests); the role is the first word of the row's Role cell.
#     LINT compaction: …                    the claude process this runs under (CLAUDE_PID, else the first claude ancestor) was not
#                                           started with --autocompact, i.e. not by start-master.sh: it compacts on the global
#                                           settings (~588k on a 1M window). Nothing enforced this before (review). MASTER_CLAUDE_CMD
#                                           gives the command line to check (tests); no claude process found → no line.
lint=0; load=0
[ "$1" = "--lint" ] && { lint=1; shift; }
[ "$1" = "--load" ] && { load=1; shift; }
d=${${1:-$PWD}:A}
[ -d $d ] || { echo "usage: profile.sh [--lint | --load] [dir]"; exit 2; }
f=.claude/master-profile.md
c=$(git -C $d rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && { c=${c:A}; [[ ${c:t} = .git ]] && main=${c:h}; }
top=$(git -C $d rev-parse --show-toplevel 2>/dev/null)
found=""
for p in ${main:+$main/$f} $d/$f ${top:+$top/$f}; do
  [ -f $p ] && { found=$p; break; }
done
[ -z "$found" ] && { echo "no profile"; exit 1; }
restarted() {  # <master name>
  local st=${MASTER_STATE_DIR:-$sk/state} c n w k b r dead=() work=() blind=() crash; typeset -U work
  c=$st/checkpoint-$1.md; . $sk/lib.sh; [ -f $c ] && older_than_boot $c || return 0
  b=$(boot_epoch); r=$(ps -axww -o command= 2>/dev/null) || return 0
  # only a claude itself, and its first -n: a later one may stand in the text it was started with
  r=$(print -r -- "$r" | awk '{i = $1 ~ /(^|\/)node$/ ? 2 : 1; if ($i ~ /(^|\/)claude$/) for (j = i + 1; j < NF; j++) if ($j == "-n") {print $(j + 1); break}}')
  while read -r n _; do
    [ -n "$n" ] || continue
    print -r -- "$r" | grep -qxF -- "$n" && continue
    dead+=($n)
    w=$(awk -v n="$n" '$1 == n {sub(/^[^ ]+ /, ""); p = $0} END {print p}' $st/repos.log 2>/dev/null)
    [ -d "$w" ] && git -C $w rev-parse --git-dir >/dev/null 2>&1 || { blind+=($n); continue; }
    k=$(GIT_OPTIONAL_LOCKS=0 git -C $w status --porcelain 2>/dev/null | grep -c .); [ $k -gt 0 ] && work+=("$w ($k file${${k:#1}:+s} not committed)")
    [ -n "$(git -C $w remote 2>/dev/null)" ] || continue
    k=$(git -C $w rev-list --count HEAD --not --remotes 2>/dev/null); [ "${k:-0}" -gt 0 ] && work+=("$w ($k commit${${k:#1}:+s} not pushed)")
  done < <(awk -v m="$1" '$2 == m && !s[$1]++' $st/session-masters.log 2>/dev/null)
  crash=$(find ${MASTER_PANIC_DIR:-/Library/Logs/DiagnosticReports} -maxdepth 2 -name '*panic*' -newer $c 2>/dev/null | sort | tail -1)
  echo "RESTART: this Mac started again $(date -r $b '+%d/%m %H:%M'), after the last checkpoint ($(date -r $c '+%d/%m %H:%M')). Sessions of the board that no longer run: ${${(j:, :)dead}:-none on record (a sweep since then took them off: read the board)}. Unsaved work in their folders (other branches and stashes not looked at): ${${(j:, :)work}:-none found}${blind:+; not checked, folder gone or not on record: ${(j:, :)blind}}. ${crash:+Crash report: $crash}${${crash:-no crash report}:#$crash}. Correct the board, then write a checkpoint."
}
if [ $load = 1 ]; then
  sk=${0:A:h}; host=${MASTER_HOST:-$(scutil --get LocalHostName 2>/dev/null || hostname -s)}
  echo "profile $found"
  rows=$(awk '/^## Machines/{s=1; next} /^## /{s=0} s && /^\|/ && !/^\|[-:| ]+\|[[:space:]]*$/ && !/Hostname/' $found)
  if [ -z "$rows" ]; then echo "role lone (host $host)"
  else
    r=$(print -r -- "$rows" | awk -F'|' -v h="$host" '{split($2, a, " "); if (a[1] == h) {split($3, b, " "); print tolower(b[1]); exit}}')
    case $r in
      lead|site) echo "role $r (host $host)"; echo "read $sk/role/lead-site.md"; echo "read $sk/role/$r.md" ;;
      *) echo "role unknown (host $host is not in the profile's Machines table: ask Andy once, work as nothing until he answers)" ;;
    esac
  fi
  grep -q '^## Metrics' $found && echo "read $sk/ref/metrics.md"
  nm=$(print -r -- "$rows" | awk -F'|' -v h="$host" '{split($2, a, " "); if (a[1] == h) print $4}' | grep -o -E '[A-Za-z0-9][A-Za-z0-9_-]*' | head -1)
  pj=${(L)${${main:-${top:-$d}}:t}}
  restarted ${nm:-$pj-lead}
  ccmd=$MASTER_CLAUDE_CMD
  if [ -z "$ccmd" ]; then
    cp=$CLAUDE_PID
    if [[ $cp != <-> ]]; then
      cp=$$
      for i in {1..12}; do
        cp=$(ps -o ppid= -p $cp 2>/dev/null | tr -d ' '); [ -z "$cp" ] || [ "$cp" -le 1 ] && { cp=""; break; }
        [[ $(ps -o command= -p $cp 2>/dev/null) =~ '^(/[^ ]*/)?claude( |$)|claude-code/cli\.js|/claude/versions/' ]] && break
      done
    fi
    [[ $cp == <-> ]] && ccmd=$(ps -o command= -p $cp 2>/dev/null)
  fi
  if [ -n "$ccmd" ] && [[ $ccmd != *" -n "* && $ccmd != *" --name "* && $ccmd != *" --name="* ]] && [[ $r != "" || -z "$rows" ]]; then
    echo "NAME: this session has no project name (started by hand). Tell Andy once: Đổi tên session: gõ /rename ${nm:-$pj-lead}"
  fi
  [ -n "$ccmd" ] && [[ $ccmd != *--autocompact* ]] && echo "LINT compaction: this claude was not started with --autocompact (not by start-master.sh): it compacts on the global settings (~588k). Restart master with ~/.claude/skills/master/start-master.sh <name> at a quiet moment (ref/checkpoint.md §3)"
  exit 0
fi
[ $lint = 0 ] && { echo $found; exit 0; }
# <project> = the main checkout's folder name, lower case (SKILL.md "Fixed names")
proj=${(L)${${main:-${top:-$d}}:t}}
out=()
while IFS= read -r row; do
  role=$(echo "$row" | awk -F'|' '{print $3}')
  name=$(echo "$row" | awk -F'|' '{print $4}' | grep -o -E '[a-z0-9][a-z0-9-]*' | head -1)
  if [[ ${(L)role} == *site* ]]; then [[ $name != $proj-site* ]] && out+=("LINT Machines: a site's master name is \"$name\", want $proj-site (or $proj-site-<host>)")
  elif [[ ${(L)role} == *lead* ]]; then [[ $name != $proj-lead ]] && out+=("LINT Machines: the lead's master name is \"$name\", want $proj-lead"); fi
done < <(awk '/^## Machines/{s=1; next} /^## /{s=0} s && /^\|/ && !/^\|[-| ]+\|$/ && !/Hostname/' $found)
grep -n -o -E 'local_[0-9a-f]{8}-[0-9a-f-]+' $found | while IFS=: read n id; do out+=("LINT line $n: an old local_… master id ($id): pass master's claude -n name"); done
grep -n 'start_session' $found | grep -v -i -E 'only|never|not ' | while IFS=: read n rest; do out+=("LINT line $n: start_session as the way to start sessions (the skill uses open-session.sh; nested only when Andy asks)"); done
[ ${#out} -eq 0 ] && { echo "lint ok $found"; exit 0; }
printf '%s\n' "${out[@]}"; exit 1
