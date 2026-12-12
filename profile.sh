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
#   The host is `scutil --get LocalHostName` (MASTER_HOST overrides it, tests); the role is the first word of the row's Role cell.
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
