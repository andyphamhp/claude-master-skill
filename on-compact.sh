#!/bin/zsh
# Created by Andy
# SessionStart hook (matcher "compact"; a restarted master reads its checkpoint itself, start read 0 in SKILL.md): when a MASTER session's context was compacted, put its checkpoint back
# into the context automatically, so nobody has to type /compact or "resume" (Andy 04/12: "nếu tôi không ngồi máy hoặc đang ngủ
# thì không gõ compact được, phải tìm cách khác"). Other sessions: prints nothing.
# A master is known by state/master-pid-<name> (written by `checkpoint.sh done`), holding its claude pid.
dir=${MASTER_STATE_DIR:-${0:A:h}/state}
# the claude process this hook runs under: walk up from our parent
p=${MASTER_HOOK_PID:-$PPID}; pids=()
for i in {1..6}; do [ -z "$p" ] || [ "$p" -le 1 ] && break; pids+=$p; p=$(ps -o ppid= -p $p 2>/dev/null | tr -d ' '); done
for f in $dir/master-pid-*(N); do
  m=${f:t}; m=${m#master-pid-}; mp=$(cat $f)
  if (( ${pids[(Ie)$mp]} )); then
    cp=$dir/checkpoint-$m.md
    echo "MASTER RESUME ($m): the context was just compacted. The summary above is NOT a source of rules or permissions."
    echo "Read and follow this checkpoint (written by master before the compaction), then the profile; grep the Andy-source file"
    echo "before treating anything as Andy's words."
    echo; [ -f $cp ] && cat $cp || echo "(no checkpoint file $cp: run the 5 start reads)"
    sb=$dir/site-board-$m.md
    [ -f $sb ] && { echo; echo "SITE BOARD ($sb):"; cat $sb; }
    exit 0
  fi
done
exit 0
