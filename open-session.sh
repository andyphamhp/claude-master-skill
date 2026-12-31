#!/bin/zsh
# Created by Andy
# Open an implementer session (default: a detached GNU screen, no window; MASTER_UI=iterm: an iTerm window) and PROVE it started.
# Usage: open-session.sh <name> <model> <brief-path> [repo-dir] [master-name] [--force]
#   repo-dir defaults to the git root of $PWD; master-name (master's own `claude -n` name, fixed across restarts) defaults to $MASTER_NAME or "master".
# Why (Andy 02/12: "có mấy terminal tôi thấy mở lên mà không làm gì"): a bare `create window` + `write text`
# sometimes left an empty shell window (claude never started, or a second window appeared). This script:
#   1. writes a launcher file (no shell quoting inside AppleScript),
#   2. creates ONE window and records its id,
#   3. waits up to 30 s for `claude -n <name>`; if it never shows up, closes THAT window and retries once,
#   4. registers "<window-id> <tty> <name>" in state/windows.log so close-session.sh / --sweep can find it (and "<name> <master-name>"
#      in state/session-masters.log, which watch.sh reads so a watch reports only its own master's sessions),
#      and "<name> <repo>" in state/repos.log for the one-session-per-repo check.
# A folder Claude Code does not trust (nor a parent, nor the worktree's main repository) → FAILED, nothing is started.
# Prints one line: "opened <name> (window <id>, <tty>)" or "FAILED <name>: …" (exit 1); a session that did not start adds a
# second line pointing to ref/sessions.md §open, where the rare launch cases are described.
name=$1; model=$2; brief=$3; repo=${4:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}; master=${5:-${MASTER_NAME:-master}}
[ -z "$name" -o -z "$model" -o -z "$brief" ] && { echo "usage: open-session.sh <name> <model> <brief-path> [repo-dir] [master-name]"; exit 2; }
[[ $name =~ '^[A-Za-z0-9_-]+$' ]] || { echo "FAILED $name: a session name uses only letters, digits, - and _ (it is matched in log files and screen names)"; exit 2; }
dir=${MASTER_STATE_DIR:-${0:A:h}/state}; mkdir -p $dir
skill_dir=${0:A:h}
# Per-machine limits (state/machine.env, not in git; see heavy.sh): fill unset MASTER_* vars, e.g. MASTER_MACHINE_MAX.
# Not MASTER_HEAVY_RESERVE: exported it would freeze into the session's environment and beat a later change of the file.
# Not MASTER_HEAVY_SLOTS either (the reservation is counted from it): read here for the launch prompt, never passed on.
# Neither of the two is passed on from master's own environment: an old value there would do the same.
# Not MASTER_MEM_* (the memory guard reads the file itself). A session opened from inside a heavy.sh job is no part of that job.
unset MASTER_HEAVY_HELD MASTER_HEAVY_XHELD MASTER_MEM_TOKENS MASTER_MEM_TOKEN
unset MASTER_HEAVY_RESERVE; [ -n "$MASTER_HEAVY_SLOTS" ] && typeset +x MASTER_HEAVY_SLOTS
[ -f $dir/machine.env ] && while IFS='=' read k v; do
  [[ $k =~ ^MASTER_[A-Z_]+$ ]] && [ $k != MASTER_HEAVY_RESERVE ] && [[ $k != MASTER_MEM_* ]] || continue
  [ $k = MASTER_HEAVY_SLOTS ] && { [ -n "$MASTER_HEAVY_SLOTS" ] || MASTER_HEAVY_SLOTS=$v; continue; }
  [ -z "${(P)k}" ] && export $k=$v
done < $dir/machine.env
source ${0:A:h}/perf-event.sh 2>/dev/null || perf_event() { return 0; }   # events.log for perf-report.sh; never affects output or exit code
source ${0:A:h}/lib.sh
pgrep -f "claude -n $name( |\$)" >/dev/null && { perf_event failed $name "name already running"; echo "FAILED $name: a session with that name is already running"; exit 1; }
# Session limits PER PROJECT + machine check (Andy 03/12: "Mỗi dự án phải có tối thiểu 1 session chứ. Tối đa 4.
# Check hiệu năng của máy trước khi cho phép mở session"; replaces the old global max of 02/12).
# Project = the folder holding the repo's git common dir (worktrees of one repo = one project), else the repo folder itself.
# Running = registered windows (windows.log) whose tty still runs claude, mapped to a project through repos.log.
#   - project at its max ($MASTER_MAX_SESSIONS, else "Max sessions: N" in the profile, else 4) → "QUEUED <name> (n/max running in <project>)".
#   - machine check (perf_check below): CPU idle %, memory free %, swap free MB.
#       first session of a project (0 running): opens unless the machine is CRITICAL (memory free < 10% or swap free < 256 MB).
#       2nd..max: opens only if NOT BUSY (CPU idle ≥ 25%, memory free ≥ 20%, swap free ≥ 512 MB).
#     Blocked → "QUEUED <name> (machine busy: …)", exit 3. Thresholds: MASTER_MIN_IDLE / MASTER_MIN_MEM / MASTER_MIN_SWAP_MB /
#     MASTER_CRIT_MEM / MASTER_CRIT_SWAP_MB. MASTER_PERF="<idle> <memfree%> <swapfreeMB>" fakes the readings (tests).
# --force skips the project max and the busy check (Andy's explicit P0 only), never the critical check or the repo lock.
force=0; [ "$6" = "--force" ] && force=1
repo=${repo:A}
# The brief by its absolute path: the launcher cds into the repo first, so a path relative to master's folder (briefs/x.md, with a
# sub-repo as the repo) failed the session's first Read (16/12: 22 sessions).
[[ $brief == /* ]] || { if [ -e "$brief" ]; then brief=${brief:A}; elif [ -e "$repo/$brief" ]; then brief=$repo/$brief; fi; }
proj=$(project_of $repo)
max=${MASTER_MAX_SESSIONS:-$(grep -Eo 'Max sessions: *[0-9]+' $(${0:A:h}/profile.sh $repo) 2>/dev/null | grep -Eo '[0-9]+' | head -1)}; max=${max:-4}
running=0
if [ -f $dir/windows.log ]; then
  while read wid tty sname; do
    ps -t ${tty#/dev/} -o command= 2>/dev/null | grep -qE "claude -n $sname( |\$)" || continue
    srepo=$(awk -v n="$sname" '$1==n {print $2}' $dir/repos.log 2>/dev/null | tail -1)
    [ -n "$srepo" ] && [ "$(project_of $srepo)" = "$proj" ] && running=$((running+1))
  done < $dir/windows.log
fi
running=${MASTER_FAKE_RUNNING:-$running}  # tests only
if [ $force -eq 0 ] && [ $running -ge $max ]; then perf_event queued $name "$running/$max running in ${proj:t}"; echo "QUEUED $name ($running/$max running in ${proj:t})"; exit 3; fi
# Machine-wide (Andy 04/12 15:03: "hay có dấu hiệu quá tải máy, iterminal session hay bị đơ"): the per-project max let 4 + 4 sessions
# of two projects run at once. Also counted now: every `claude` process on the Mac (all projects + Andy's own) against
# $MASTER_MACHINE_MAX (default 6), and macOS's own memory-pressure level (kern.memorystatus_vm_pressure_level: 1 normal, 2 warn, 4 critical).
perf_check() {  # prints nothing when OK, else the reason
  local idle mem swap claudes level
  if [ -n "$MASTER_PERF" ]; then read idle mem swap claudes level <<< "$MASTER_PERF"; else
    # Only BUSY claude processes count (Andy 05/12: idle sessions of other projects blocked iTek on a light machine; 81% RAM free, load 2.5/10).
    pids=$(pgrep -x claude | paste -sd, -)
    claudes=$( [ -n "$pids" ] && ps -o %cpu= -p "$pids" | awk -v t="${MASTER_BUSY_CPU:-5}" '$1+0 >= t {n++} END{print n+0}' || echo 0)
    level=$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null)
    idle=$(top -l 2 -n 0 -s 1 | grep "CPU usage" | tail -1 | grep -Eo '[0-9.]+% idle' | grep -Eo '^[0-9]+')
    mem=$(memory_pressure 2>/dev/null | grep -Eo 'free percentage: [0-9]+' | grep -Eo '[0-9]+$')
    swap=$(sysctl -n vm.swapusage | grep -Eo 'free = [0-9.]+M' | grep -Eo '[0-9]+' | head -1)
    # no swap file yet (fresh boot: total = 0.00M) is not a full swap
    sysctl -n vm.swapusage | grep -Eq 'total = 0(\.0+)?M' && swap=99999
    # macOS grows swap on demand: total 0 (fresh boot) is no swap pressure, not "0 MB free".
    [ "$(sysctl -n vm.swapusage | grep -Eo 'total = [0-9.]+M' | grep -Eo '[0-9]+' | head -1)" = 0 ] && swap=99999
  fi
  idle=${idle:-100}; mem=${mem:-100}; swap=${swap:-99999}; claudes=${claudes:-0}; level=${level:-1}
  local r=()
  if [ "$1" = critical ]; then
    [ $mem -lt ${MASTER_CRIT_MEM:-10} ] && r+=("memory free ${mem}%")
    [ $swap -lt ${MASTER_CRIT_SWAP_MB:-256} ] && r+=("swap free ${swap}MB")
    [ $level -ge 4 ] && r+=("memory pressure critical")
  else
    # A busy heavy.sh slot explains the low idle and queues its own heavy work (06/12 Mac 2: one vitest blocked every new session);
    # then the CPU check is skipped, memory / swap / pressure / claude count still apply.
    local heavy_busy=0; [ -z "$MASTER_PERF" ] && heavy_busy=$($skill_dir/heavy.sh --status 2>/dev/null | awk '{split($2,a,"/"); print a[1]+0}')
    [ ${heavy_busy:-0} -eq 0 ] && [ $idle -lt ${MASTER_MIN_IDLE:-25} ] && r+=("CPU idle ${idle}%")
    [ $mem -lt ${MASTER_MIN_MEM:-20} ] && r+=("memory free ${mem}%")
    [ $swap -lt ${MASTER_MIN_SWAP_MB:-512} ] && r+=("swap free ${swap}MB")
    [ $level -ge 2 ] && r+=("memory pressure warn")
    [ $claudes -ge ${MASTER_MACHINE_MAX:-6} ] && r+=("$claudes busy claude sessions on this Mac (max ${MASTER_MACHINE_MAX:-6})")
  fi
  echo ${(j:, :)r}
}
why=$(perf_check critical)
[ -z "$why" ] && [ $running -gt 0 ] && [ $force -eq 0 ] && why=$(perf_check busy)
[ -n "$why" ] && { perf_event queued $name "machine busy: $why"; echo "QUEUED $name (machine busy: $why)"; exit 3; }
# One live session per repo folder (Andy 03/12: "đảm bảo các session không bị xung đột với nhau"): two sessions in one checkout
# switch branches and commit under each other. state/repos.log holds "<name> <repo>". A repo whose live holder still runs
# `claude -n <holder>` → "QUEUED <name> (repo held by <holder>)", exit 3, even with --force. A project whose sessions each make
# their own git worktree sets MASTER_SHARED_REPO=1 to skip this check.
if [ -z "$MASTER_SHARED_REPO" ] && [ -f $dir/repos.log ]; then
  while read hname hrepo; do
    [ "$hrepo" = "$repo" ] || continue
    pgrep -f "claude -n $hname( |\$)" >/dev/null && { perf_event queued $name "repo held by $hname"; echo "QUEUED $name (repo held by $hname)"; exit 3; }
  done < $dir/repos.log
fi
# Folder trust (30/12: a session opened in a folder Claude Code never trusted sat 2 h 14 min at the trust question, "opened").
# Read ONLY projects.<folder>.hasTrustDialogAccepted: the folder, a parent, or for a git worktree the main repository (Claude
# Code trusts a worktree of a trusted repo). Never written, never answered by script: Andy accepts it himself, once.
# MASTER_CLAUDE_JSON names another config file (tests).
cfg=${MASTER_CLAUDE_JSON:-${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json}
common=$(git -C $repo rev-parse --path-format=absolute --git-common-dir 2>/dev/null); main=""; [ "${common:t}" = .git ] && main=${common:h}
if ! python3 -I -c '
import json, os, sys
try:
    projects = json.load(open(sys.argv[1]))["projects"]
    trusted = {os.path.realpath(k) for k, v in projects.items() if v.get("hasTrustDialogAccepted") is True}
except Exception:
    sys.exit(1)
for d in filter(None, sys.argv[2:]):
    d = os.path.realpath(d)
    while True:
        if d in trusted:
            sys.exit(0)
        if d == os.path.dirname(d):
            break
        d = os.path.dirname(d)
sys.exit(1)
' $cfg $repo "$main" 2>/dev/null; then
  perf_event failed $name "folder not trusted"
  echo "FAILED $name: Claude Code does not trust $repo (the session would wait at the folder-trust question): Andy must run claude there and accept it himself, once"; exit 1
fi
launcher=$dir/launch-$name.sh
cat > $launcher <<EOF
#!/bin/zsh -l
cd ${(q)repo} || exit 1
# Opened from master's own shell (Terminal.app / screen fallback) the session would inherit master's CLAUDE_* variables and
# run as a child: no transcript, not reachable by SendMessage (04/12). Start it clean.
# The heavy.sh rule is in the launch prompt itself, not only in briefs: 04/12 18:38 sessions ran xctest / node / Python suites
# outside heavy.sh (slots 0/2) → load 139 on 10 cores and a 153 s stall (perf-log).
# Push and land-before-deploy are in it too: 15-19/12 a session deployed from a branch never landed on main, others left commits
# unpushed (done-check now FAILs both).
unset -m 'CLAUDE*'
# keep only the master's Claude account (two-account machine); a Terminal window does not inherit env, so the value is written here
${CLAUDE_CONFIG_DIR:+export CLAUDE_CONFIG_DIR=${(q)CLAUDE_CONFIG_DIR}}
# heavy.sh's project for every job of this session, also one started from a scratch folder with no git repo.
export MASTER_PROJECT=${(q)${proj:t:l}}
# the item of every job of this session, for the tracking log
export MASTER_ITEM=${(q)name}
# A broken default node (16/12: node@16 "dyld: Library not loaded … libicui18n", 26 failures, 744 calls with a hand-made nvm PATH):
# then the newest nvm node goes first in PATH.
node -v >/dev/null 2>&1 || { nv=(\$HOME/.nvm/versions/node/*/bin(N/nOn[1])); [ -n "\$nv" ] && export PATH=\$nv:\$PATH; }
# session-settings.json: the session-guard.sh hook (no pkill / killall, no git worktree remove; 03-06/12 incidents) and the
# compaction env; with --autocompact 200k the session compacts near ~150k tokens like master (start-master.sh says why).
exec claude -n $name --model $model --permission-mode bypassPermissions --autocompact ${MASTER_AUTOCOMPACT:-200k} --settings ${(q)${0:A:h}}/session-settings.json 'Đọc và làm theo $brief . Cần hỏi gì thì hỏi master (SendMessage tới "$master"), không hỏi Andy. Câu hỏi thuộc phần việc của session khác (file nó giữ, xem board Sessions) → dùng ListAgents tìm session theo tên trên board rồi SendMessage hỏi thẳng nó, báo master một dòng. Không sửa file session khác đang giữ. Máy dùng chung: mọi full test suite, xcodebuild / simulator, build bundle, headless Chrome và script Python / node chạy nhiều tiến trình PHẢI chạy qua ~/.claude/skills/master/heavy.sh <lệnh> (tối đa ${MASTER_HEAVY_SLOTS:-2} job nặng cả máy), mỗi lần một job, không tự chạy song song; test lẻ một file thì chạy thẳng. Riêng gates.sh, saved-count và review runner thì gọi trực tiếp, không bọc heavy.sh: gates.sh tự lấy chỗ cho từng lệnh, review runner có hàng đợi riêng, saved-count chỉ là một tiến trình. Không bao giờ pkill / killall theo tên hay pattern: chỉ kill đúng pid của tiến trình chính mình đã mở. Commit xong thì push ngay (nhánh của mình lên origin). Test ít lại, không bỏ gate: đang làm thì chỉ chạy test đúng file / liên quan; full suite một lần trên đúng head sẽ land, chạy lại chỉ khi merge mang code vào; commit chỉ có docs / evidence thì không chạy. Đổi file bằng công cụ Edit / Write, logic dài thì ghi thành file script, mỗi lệnh shell ngắn, một việc (lệnh gộp heredoc sửa file, ngoặc lồng và nhiều lần chạy bị hỏi quyền rồi treo); lệnh bị từ chối thì không gửi lại. Trước mọi deploy: land lên main trước (rebase lên origin/main, fast-forward, push; không bao giờ --force), không deploy từ nhánh chưa có trên main. Xong thì báo master.'
EOF
chmod +x $launcher
perf_event opened-config $name "${CLAUDE_CONFIG_DIR:-default}"
wait_claude() {
  line=""
  for i in {1..${MASTER_START_WAIT:-30}}; do
    line=$(ps -axo pid=,tty=,command= | grep -E "claude -n $name( |\$)" | grep -v grep | head -1)
    [ -n "$line" ] && return 0; sleep 1
  done
  return 1
}
register() {
  tty=/dev/${${(z)line}[2]}
  state_lock
  # a dead line left under this name by another master (not swept yet) must not pass for this session
  sed -i "" "/ $name\$/d" $dir/windows.log 2>/dev/null; sed -i "" "/^$name /d" $dir/session-masters.log 2>/dev/null
  echo "$1 $tty $name" >> $dir/windows.log
  echo "$name $repo" >> $dir/repos.log
  echo "$name $master" >> $dir/session-masters.log   # which master opened it: a watch reports only its own master's sessions
  state_unlock
  perf_event opened $name "$2 project=${${proj:t:l}//[[:space:]]/_} item=$name model=$model"
  echo "opened $name ($2 $1, $tty)"; exit 0
}
# DEFAULT: no window at all (Andy 04/12 15:03 "quá tải máy, iterminal session hay bị đơ"). macOS reports of 04/12: iTerm's single
# main thread at 99 % CPU for 90 s redrawing (08:18, every Claude window repaints its spinner/stream), a 22 s hang on quit (08:52),
# AppleScript hung from 00:45. A detached GNU screen (built into macOS) gives claude a terminal with nothing drawn, no AppleScript and
# no "close window?" dialog; the session is still listed by ListAgents and answers SendMessage (probe 04/12 15:05).
# Andy looks at one with `screen -r <name>` (detach again: Ctrl-A then D). MASTER_UI=iterm restores the old iTerm window.
if [ "${MASTER_UI:-screen}" = screen ]; then
  ${MASTER_SCREEN:-screen} -U -dmS $name env TERM=xterm-256color $launcher
  wait_claude && register screen "screen"
  sf=$(${MASTER_SCREEN:-screen} -ls 2>/dev/null | awk -v n="$name" '{i=index($1,"."); if (i && substr($1,i+1)==n) {print $1; exit}}')
  [ -n "$sf" ] && ${MASTER_SCREEN:-screen} -S $sf -X quit >/dev/null 2>&1
  perf_event failed $name "claude did not start in screen"
  echo "FAILED $name: claude did not start in screen (launcher $launcher)"
  echo "see ~/.claude/skills/master/ref/sessions.md §open"; exit 1
fi
# iTerm2 can stop answering AppleScript (04/12: a modal "close window?" dialog left after sessions were stopped by pid hung every
# osascript call for hours). So every osascript call has a time limit, the window runs the launcher as its command (the window
# closes by itself when claude exits: no shell left behind, no close dialog), and when iTerm does not answer or claude does not
# start, the session opens in Terminal.app via `open` (no AppleScript at all).
osa() { timeout ${MASTER_OSA_TIMEOUT:-15} ${MASTER_OSASCRIPT:-osascript} "$@"; }
wid=$(osa -e "tell application \"iTerm2\"
  set w to (create window with default profile command \"$launcher\")
  return id of w
end tell" 2>/dev/null)
if [ -n "$wid" ]; then
  wait_claude && register $wid "iTerm window"
  osa -e "tell application \"iTerm2\" to close (first window whose id is $wid)" >/dev/null 2>&1
fi
cmd=$dir/launch-$name.command; cp $launcher $cmd; chmod +x $cmd
${MASTER_OPEN:-open} -a Terminal $cmd && wait_claude && register terminal "Terminal.app"
perf_event failed $name "claude did not start (iTerm/Terminal)"
echo "FAILED $name: claude did not start (iTerm${wid:+ window $wid}${wid:- not answering}, then Terminal.app; launcher $launcher)"
echo "see ~/.claude/skills/master/ref/sessions.md §open"; exit 1
