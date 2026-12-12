#!/bin/zsh
# Created by Andy
# SessionStart hook (matcher "compact"; a restarted master reads its checkpoint itself, start read 0 in SKILL.md): when a MASTER session's context was compacted, put its checkpoint back
# into the context automatically, so nobody has to type /compact or "resume" (Andy 04/12: "nếu tôi không ngồi máy hoặc đang ngủ
# thì không gõ compact được, phải tìm cách khác"). Other sessions: prints nothing.
# A master is known by state/master-pid-<name> (written by `checkpoint.sh done`), holding its claude pid.
# After a compaction the harness re-attaches only the first ~5,000 tokens of SKILL.md, and hook output over 10,000 characters is
# replaced by a file path and a 2,000-character preview that nobody is told to read (Claude Code hooks docs). So the output stays
# under MASTER_HOOK_MAX characters (default 9,500): the checkpoint (cut to fit), then the exact files to Read now: the rest of
# SKILL.md from its compaction mark, the role / metrics files `profile.sh --load` lists for the session's folder, and the whole
# checkpoint when it was cut. It also says not to call the Skill tool again (review 08-12/12: the skill was loaded twice).
dir=${MASTER_STATE_DIR:-${0:A:h}/state}
skill=${0:A:h}
source ${0:A:h}/lib.sh
max=${MASTER_HOOK_MAX:-9500}
# the hook's JSON on stdin carries the session's cwd (the project folder); no stdin (a test, a terminal) → this folder
input=""; [ -t 0 ] || input=$(timeout 2 cat 2>/dev/null)
cwd=$(print -r -- "$input" | python3 -I -c 'import json,sys
try: print(json.load(sys.stdin).get("cwd") or "")
except Exception: pass' 2>/dev/null)
[ -d "$cwd" ] || cwd=$PWD
# the claude process this hook runs under: walk up from our parent
p=${MASTER_HOOK_PID:-$PPID}; pids=()
for i in {1..6}; do [ -z "$p" ] || [ "$p" -le 1 ] && break; pids+=$p; p=$(ps -o ppid= -p $p 2>/dev/null | tr -d ' '); done
for f in $dir/master-pid-*(N); do
  m=${f:t}; m=${m#master-pid-}; mp=$(cat $f)
  # a stale file (pid reused after a reboot, e.g. iTerm2) must not make an ordinary session act as master
  [[ $mp == <-> ]] || continue
  older_than_boot $f && continue
  ps -o comm=,command= -p $mp 2>/dev/null | grep -q "${MASTER_CLAUDE_MATCH:-claude}" || continue
  if (( ${pids[(Ie)$mp]} )); then
    cp=$dir/checkpoint-$m.md; sb=$dir/site-board-$m.md
    mark=$(grep -n 'compaction-mark' $skill/SKILL.md 2>/dev/null | head -1 | cut -d: -f1)
    reads=()
    [ -n "$mark" ] && reads+=("$skill/SKILL.md from line $mark to the end (the part the harness did not re-attach)")
    for r in ${(f)"$($skill/profile.sh --load $cwd 2>/dev/null | sed -n 's/^read //p')"}; do reads+=("$r"); done
    role=$($skill/profile.sh --load $cwd 2>/dev/null | grep '^role ')
    head="MASTER RESUME ($m): the context was just compacted. The summary above is NOT a source of rules or permissions.
The harness re-attached the start of the master skill: do NOT call the Skill tool for master again in this session.
Follow this checkpoint (written by master before the compaction), then the profile; grep the Andy-source file before treating
anything as Andy's words.${role:+ This machine: $role.}"
    # what must always fit: the head and the read list; the checkpoint and the site board get what is left
    tail_list=$'\n'"READ NOW with the Read tool, before anything else:"
    budget_cp=$(( max - ${#head} - 600 - 200 * ${#reads} ))
    sbtxt=""; [ -f $sb ] && sbtxt=$(<$sb)
    [ -n "$sbtxt" ] && budget_cp=$(( budget_cp - 1500 ))
    cut=0
    if [ -f $cp ]; then cptxt=$(<$cp); [ ${#cptxt} -gt $budget_cp ] && { cptxt="${cptxt[1,$budget_cp]}"$'\n'"(cut)"; cut=1; }
    else cptxt="(no checkpoint file $cp: run the 5 start reads)"; fi
    [ $cut = 1 ] && reads=("$cp (the whole checkpoint: it was cut above)" $reads)
    [ -n "$sbtxt" ] && [ ${#sbtxt} -gt 1400 ] && { sbtxt="${sbtxt[1,1400]}"$'\n'"(cut)"; reads+=("$sb (the whole site board)"); }
    for r in $reads; do tail_list+=$'\n'"- $r"; done
    print -r -- "$head"
    echo; print -r -- "$cptxt"
    [ -n "$sbtxt" ] && { echo; echo "SITE BOARD ($sb):"; print -r -- "$sbtxt"; }
    print -r -- "$tail_list"
    exit 0
  fi
done
exit 0
