<!-- Created by Andy -->
# Implementer sessions — full reference

SKILL.md "Coordinating implementer sessions" holds the rules; this file holds the mechanics. `open-session.sh` prints a pointer
here when a launch fails; `heavy.sh` when no slot frees.

## §open — how a session starts
Trust first (30/12): a folder Claude Code does not trust stops a new session at the folder-trust question, with no transcript.
`open-session.sh` reads `hasTrustDialogAccepted` (only that key) for the folder, its parents and, for a git worktree, the main
repository; none → `FAILED <name>: Claude Code does not trust <folder>…`. Andy runs `claude` there and accepts it himself, once;
never set the flag or answer the question by script. A session that still writes no transcript → watch `NOT STARTED` (ref/watch.md).

Andy 03/12: "dùng iterm để đỡ phải xin cấp quyền, các session vẫn phải giao tiếp được với nhau" (nested `start_session` sessions
kept stopping on permission prompts Andy had to approve). Andy 04/12 15:03: "sau khi dùng hay có dấu hiệu quá tải máy, iterminal
session hay bị đơ" (macOS reports showed iTerm's one main thread at 99 % CPU redrawing every Claude window, hangs on AppleScript and
on quit). Default now: `open-session.sh` runs the session in a **detached GNU `screen`**: no window, nothing drawn, no AppleScript,
no "close window?" dialog; still `bypassPermissions`, still in `ListAgents`, still answers `SendMessage`. Andy watches one with
`screen -r <item>` (leave it again: Ctrl-A then D; `screen -ls` lists them). `MASTER_UI=iterm` brings back the iTerm window.

    ~/.claude/skills/master/open-session.sh <item> <model> <brief> <repo> <master id>

An item with its own worktree, from the main checkout:

    ~/.claude/skills/master/item-open.sh <item> <model> <brief> <master id> [--from <ref>]

It makes `../<repo>-wt/<item>` on branch `andy-<date>-<item>` from origin's main (after a fetch), or from `<ref>`, links each
path of the profile's `Worktree links` to the main checkout's own, and opens the session on the brief inside the worktree. It
refuses before making anything: brief not in that commit, folder exists, link target missing.

- `<item>` is the session name ([a-z0-9-], ≤ 24), `<model>` by the model rule, `<repo>` the folder it works in.
- `<master id>` is master's own **`claude -n` name** (fixed: `<project>-lead`, `<project>-site`, or for a single-machine project
  `<project>-master`; never a `local_…` id or a title: those change when master restarts and the session's `done:` goes to a dead
  address).
- The session runs `claude -n <item> --permission-mode bypassPermissions --autocompact 200k --settings session-settings.json` in
  its own screen; its prompt tells it to ask master by that id and to ask sibling sessions by name (`ListAgents`).
- The script prints one line: `opened <item> (screen screen, /dev/ttys…)` / `QUEUED <item> (n/max running in <project>)` /
  `QUEUED <item> (machine busy: …)` / `QUEUED <item> (repo held by <other>)` / `FAILED …`.
  - `QUEUED` → a row in the board's Queued table.
  - `FAILED` → `close-session.sh --sweep --master <master>` and tell Andy.
  - iTerm not answering AppleScript (a modal dialog, `MASTER_UI=iterm` only) is handled by the script: every osascript call times
    out and the session opens in Terminal.app instead (`opened … (Terminal.app …)`).
- Never stop a session by pid while its iTerm window is open and then close the window: that raises the "close window?" dialog
  that froze iTerm on 04/12; never a hand-written osascript (Andy 02/12: "có mấy terminal tôi thấy mở lên mà không làm gì").
- **Push, and land before any deploy** (15-19/12: a session deployed from a branch that was never on main; others left commits
  unpushed, so master accepted work that existed only on one disk). The launch prompt says it and briefs repeat it: push right
  after each commit; before any deploy, land on main first (rebase on origin/main, fast-forward, push; never `--force`); never
  deploy a branch that is not on main. `done-check.sh` FAILs a done commit that is not an ancestor of origin/<main>.
- **Live QA login** (19/12). A profile may name a QA key file (`QA key file:`, a path, never its content). When it does, a brief
  for a live check quotes that path, and the session may sign in on the live site with that QA account only (never Andy's or a
  client's account, never a key it finds elsewhere; it never prints the key). A session keeps the right to refuse a step it judges
  unsafe; master never hands a refused step to another session: it records the refusal and asks Andy.
- Nested `start_session` only when Andy asks for it. An iTerm session has no `local_…` link; name it in the digest. Its end of turn
  does NOT reach master by itself: it reports by `SendMessage` ("done: …"), so the heartbeat is what notices a silent one.

## §andy-word — a session needs Andy's yes
Andy 30/12 08:32: "Sắp tới tôi đi nước ngoài 1 tháng, tôi k muốn phải gõ lệnh này 1 lần nào nữa". He is never sent to
`screen -r` to type a word, and master types none into a session's screen for him (30/12: a session stood five hours on that).
A session stands at a permission prompt, or wants Andy's own word for a step:
1. Master asks him in your own chat (master's chat; he reads it on his phone): what the step does, in Vietnamese, one word to
   answer. Every step the yes should cover is written out there.
2. With his yes: keep a quote of it with the time. Make sure the paused session's work is pushed, or saved as a patch, then close
   it (`close-session.sh`) and open a new one on the same branch with that quote in its brief.
3. No yes = the step waits. It is not given to another session and master does not do it.
A yes in master's chat covers exactly the steps he was shown, nothing that came up afterwards: ask again.

## §limits — sessions per project, machine check, queue
Andy 02/12: "nếu quá nhiều việc thì cần có max task, vượt quá max thì cho vào queue"; Andy 03/12: "Mỗi dự án phải có tối thiểu 1
session chứ. Tối đa 4. Check hiệu năng của máy trước khi cho phép mở session". The limit is **per project** (project = the repo,
all its worktrees together), never global: one project's sessions never take another project's slot.
- **Min 1:** a project with no running session may always open one, unless the machine is critical.
- **Max 4:** at most `Max sessions: N` per project (from the profile; default 4) → `QUEUED <item> (n/max running in <project>)`.
- **Machine check** before the 2nd..4th session of a project: CPU idle ≥ 25 %, memory free ≥ 20 %, swap free ≥ 512 MB, macOS
  memory pressure normal, and fewer than `MASTER_MACHINE_MAX` (default 6) BUSY `claude` processes on the whole Mac (CPU ≥
  `MASTER_BUSY_CPU`, default 5 %: an idle claude tab sits at 1–4 %; idle sessions do not count — Andy 05/12: "thế này mà lại không
  cho mở thêm session", a project was queued on a light Mac, 81 % RAM free, because idle sessions of other projects filled the
  count), else `QUEUED <item> (machine busy: …)`. Critical (blocks even the 1st session and `--force`): memory free < 10 %, swap
  free < 256 MB or memory pressure critical. `open-session.sh` does all checks itself. (macOS load average is not used: Spotlight
  and I/O inflate it.)
- Count = this project's screen / iTerm sessions still running `claude -n` + any old nested session of this project still live
  and not done.
- Blocked → start nothing; write the brief anyway and put a row in the board's **Queued** table (priority · item · brief · why it
  waits · queued at). Order: P0 first, then P1, then by age. When a session closes, or on a heartbeat for `machine busy`, start the
  top Queued row in the same turn. Before writing `QUEUED … (machine busy)`, first close this project's finished or idle sessions
  and retry `open-session.sh` once.
- Answering a live session's question, or sending a live session an add-on that fits its files, is not a new session and needs no
  slot. Only Andy's explicit P0 may go over the project max or a busy machine (`--force`, 6th argument; it never overrides the
  critical check or the one-session-per-repo lock). Say in the digest how many are running and queued.

## §heavy — heavy jobs share the machine's slots
24/11: parallel suites pushed the load past 200. Every brief says: run full test suites, `xcodebuild` / simulator runs, bundle
builds and headless-Chrome walks as `~/.claude/skills/master/heavy.sh <command>` (at most `MASTER_HEAVY_SLOTS`, default 2, at once
on the Mac across all projects, `nice 10`; exit code = the command's; waits up to 1 h, then exit 75 "no slot"). Each job's worker
fan-out is capped at cores / slots − 1 and never above half the cores (VITEST_MAX_WORKERS, *_NUM_THREADS, xcodebuild -jobs and
-parallel-testing-worker-count); a caller may lower it, never raise it (10/12: 9 workers on a 10-core Mac froze it for 194 s).
Quick single test files run directly. `heavy.sh --status` prints one line (`heavy <busy>/<slots>: …`, then
`[kept <project>:<n>]` when a reservation is set).
**Kept slot** (23/12 Andy: "schuco luôn luôn được 1 slot việc nặng"): with `MASTER_HEAVY_RESERVE=<project>:<n>` in machine.env, jobs
of all other projects together hold at most slots − n slots (they wait even when a slot is free); the named project takes the kept
slot first, then any free one. A job's project = the main checkout's folder name of its working directory, lower case (a worktree
counts as its main checkout); `MASTER_PROJECT` overrides it (open-session.sh exports it, so scratch-folder jobs are counted right;
set it by hand in a session started another way). One limit left: a running `xcodebuild test` / archive holds the machine's xcode
lock, so the kept slot does not let a second one run beside it.
Exit 75 (no slot after an hour): the slots are held by something long; `heavy.sh --status` names it. Tell the session to wait, or
ask the holder's session what it runs; never kill another session's job.

**Memory** (31/12: a walk grew to 55 GB, the Mac panicked). Before the start: under 15 % free, pressure above normal, more than 12 GB of
swap in use or under 10 GB of disk for swap to grow → the job waits and says why; after an hour (`MASTER_MEM_WAIT`) exit **77**,
nothing ran, and a MEMORY line for master. While it runs `mem-guard.py` adds up the memory of its whole tree every second, detached children too. Over the cap of
its kind, or the Mac near its limit and this job the largest → the tree is stopped by pid (TERM, 3 s, KILL): one line with the
numbers and the largest process, a `mem-stop` event, exit **76**. In `gates.sh` both are a red gate, the line is in the log.
Exit 76: do not run it again unchanged. Find what grows. A job that truly needs more: `MASTER_MEM_CAP=<MB> heavy.sh …`, said in the
report; a kind that needs more for good: `MASTER_MEM_CAP_<KIND>` in machine.env (`mem-guard.py cap <kind>` prints the one in force).
The measure is the footprint (what Activity Monitor calls Memory): resident size falls when macOS compresses a process, so a
growing one looks small. `heavy-end` carries `mem_peak=<MB>`: set caps from that, not from a guess.

**`gates.sh run` is called directly, without heavy.sh** (30/12: two sessions ran `heavy.sh gates.sh run …`, both slots were held
by the outer jobs and nothing ran for 79 minutes). It takes a slot per command itself and stops with exit 2 under a live heavy.sh.
Where a repo has them, saved-count and the review runner are also called directly: the runner queues by itself and saved-count is
one process.
**A heavy.sh inside a heavy.sh** (a suite that calls it) takes a free slot when it may, else runs under its parent's slot: it never
waits for its own parent, and the machine limit holds because the parent only waits for it (the same for the xcode lock).
**A slot whose job only waits is lent** (31/12): the job's whole tree below 5 % of a core for `MASTER_HEAVY_LEND_MIN` (5; 0 = never)
minutes → the next waiting job runs in the same slot beside it, one loan per slot. The idle job is never stopped, goes on when it wakes
(then up to one job more than there are slots works, until the loan ends) and is told on stderr; master gets `HEAVY-IDLE`. The memory
check counts both, the kept slot stays kept, and a job with the xcode lock never counts as idle (its simulator works outside its tree).
`watch.sh` wakes the master with `HEAVY-STUCK` when every slot is held, a job waits and nothing moves (ref/watch.md §HEAVY-STUCK).

**Fewer runs, same gates** (25/12: 393 test runs, 24 h of them, about 25 h of queue in one day). While working: the named or
related tests. Full suites: once, on the exact head that lands; again only when a merge brings code; never on a commit of docs or
evidence only. Two items share a landing only with no shared file, no shared rule, each reviewed by itself (a red shared run →
test them apart). `gates.sh` reuses a pass when the command, node version and content are the same (its header says what content
means; a third column in the gate map turns it on, `-` there = never, `--fresh` = run all). Doubt → it runs. A row that names a
path the commit does not have is never reused; the run prints `runs every time: …` (31/12: the ledger row named a folder that was gone).
**Main moved under a landing item** (31/12: a third run asked for master's own board commits). `gates.sh verify` takes the receipt of
an earlier head when every path changed since is (a) read by gates that each have a pass on the new content (≤ 7 days, so run
`gates.sh run` again: only those gates run), or (b) read by no gate, added or changed, and a document by its name: `*.md`,
`docs/*.gates.json`, `R2-INDEX.tsv`, the review cost log, `docs/briefs/*.(patch|txt|log)`, pictures under docs/. Red: a deleted or
renamed file, a link, code or a drawing no row names, a needed command that does not name its deps or whose row starts for the path
(1st column) but does not hold it (3rd). `board-commit.sh` holds a commit (exit 1, nothing staged) while the item in `allow.sh land`
has a worktree of this repo and a gate reads a changed path, also one of an earlier commit not pushed yet; `--now`
commits all the same. While only a gates run is going it commits and names the gate that must run again.
**Red gate → read the log, do not rerun to see why.** `gates.sh run` prints the failing test names and the path of the command's
log (`state/gates-logs/<item>/`, last 5 MB, 7 days, private); the receipt names it (relative to `state/gates-logs/`), with the load at start and end.
**Browser walks and replays** belong in the gate map as commands with their own globs: the globs already run them only when a
matching file changed (no other mechanism).
**Tracking** (`state/perf/events.log`): heavy.sh writes project, item, kind, wait, run time, exit, workers and load; gates.sh each
reused pass; open / close the session and model; done-check.sh the done report; `perf-event.sh landed|review <item>` what no
script sees. No command arguments beyond a short label. About 5 MB a month; older lines are compressed per month, never deleted.
`perf-report.sh <days>` reads it (per project and kind, reused, hours saved, costly items, stalls, suggestions); checkpoint.sh
prints one line of it.

## §cloud — full test runs in Claude cloud (30/12, tests only)

- Switch: a gate-map line `# cloud: <runner in the repo>`. `gates.sh run` then asks the runner which of the needed commands it
  takes (`--covers`), runs those on the pushed commit in cloud sessions beside the local ones, and records them in the same
  receipt. No verdict in time (cloud did not start, no answer) → that command runs on this Mac and the run says so in one line.
  `--no-cloud` keeps everything here.
- A cloud result counts only for the same tree and the same command. `gates.sh` keeps a green verdict for reuse like a pass on
  this Mac (same command, node version, content; 7 days), marked "reused from cloud run <id>" in the receipt; it is taken only
  while the runner (its file and same-named folder, so its local list too) is unchanged and without `--no-cloud`; a red run here
  or there drops it; `--fresh` runs everything again. A test command that skipped tests there, or whose test numbers
  cannot be read, gets no verdict and runs here.
- One heavy slot per gate run: the runner starts no heavy work on this Mac until the local commands are done
  (`MASTER_CLOUD_TURN`). It ends itself when the gate run is gone (`MASTER_CLOUD_PARENT`).
- Time limits, then the commands run here: `--covers` 60 s (`MASTER_CLOUD_COVERS_WAIT`), the answer 1800 s after the local
  commands (`MASTER_CLOUD_WAIT`).
- Only the full gate run of a head that lands goes there. Related tests and retries stay local.
- Never on the cloud: code still being written, deploys, keys, customer data.
- **A tool that opens sessions elsewhere closes them itself** (30/12: 105 finished ones filled Andy's sidebar): deleted at the end
  of the run, also a failed or stopped one. `<runner> --open` prints how many of its ended runs are still open; unless it answers
  `0`, `gates.sh` sends nothing there and says so, and `tidy.sh` reports the number.
- Report: `perf-report.sh --cloud [day]` (runs, times against this Mac, tokens per run, weekly plan, better / same / worse);
  watch.sh raises `DAILY <date>` at 21:00 (ref/watch.md §DAILY).

## §locks — no collisions, the details
Andy 03/12: "đảm bảo các session không bị xung đột với nhau". Three locks, all checked before a launch:
1. **One session per repo folder.** `open-session.sh` refuses a repo whose holder still runs (`QUEUED <item> (repo held by
   <other>)`, state in `state/repos.log`), because two sessions in one checkout switch branches and commit under each other. Only a
   project whose sessions each make their own `git worktree add` (the profile says so) sets `MASTER_SHARED_REPO=1`.
2. **One owner per file.** Before briefing, check the board's Sessions "files held": if another session holds the same files
   (generated bundles, shared data files, lockfiles, a shared rules file, a mirror folder), queue the brief. The brief lists the
   files the session may touch and says "do not edit files another session holds; ask it instead".
3. **One owner per shared target.** Two sessions never deploy to, migrate or seed the same environment (same cloud project, same
   server folder, same simulator) at once: the brief names the session's simulator / dev account / test data prefix, and the
   second waits in Queued.
A collision that happens anyway: stop the later session, tell Andy, record it on the board.

## §close — closing sessions, sweeping, worktrees
- An item in its own worktree, from the main checkout: `~/.claude/skills/master/item-close.sh <item> <master id>`. In order:
  close-session.sh; remove the profile's `Worktree links`, each only when it is a symlink (never by hand); fast-forward to
  origin's main when the tree is clean and its HEAD is already in it; worktree-done.sh; `tidy.sh --item` (its merged local branch,
  the servers its sessions left, at once its scratch folder when it has landed and no done file, brief or evidence names a path
  in it, and what can be built again in a worktree that stays: details in ref/watch.md §TIDY). It deletes nothing else and
  prints one line for each step that did not go through. The single steps below are for other sessions.
- A screen or iTerm session: `~/.claude/skills/master/close-session.sh <name>` (sends `/exit`, waits; a screen that will not exit is
  quit, an iTerm one is left and Andy told).
  After closing (also when the session was already gone) it looks at what still works inside that session's worktree: headless
  Chrome with a temp profile → `stopped headless Chrome pid <n>`; anything else → one line `left running in <wt>: …`, left
  alone (master names it in the digest, or asks its owner). Never a main checkout, never a shared worktree; while any `claude`
  process still works in the worktree, nothing is stopped, only named. item-close.sh shows
  the same lines. `--sweep` does the same for each dead session it closes; the watch adds the lines to its `SWEPT closed:`.
- Then `close-session.sh --sweep --master <master>`: prints `swept <n>, orphans <m>`: ended screens / windows, plus orphaned
  headless Chrome and vitest workers of this user whose parent is gone, plus a scratchpad python job older than every live `claude`
  process, whose session is therefore gone for sure; a python job that a live session may still own is never killed: the line ends
  with `, suspects <k> (<pid> <age>s <cwd>; …)` and master names them to Andy in one line. Also at the end of every master turn
  that opened or closed a window (the sweep also frees the repo locks of sessions that ended).
- The item's worktree: `~/.claude/skills/master/worktree-done.sh <worktree>` once the item is accepted (lone master / lead) or has
  landed (site). It removes the worktree only when its HEAD is in main (or the branch stands on origin at the same commit and
  main has, or had since, each of its changed files with the same content and did not take it back; main here must be origin's
  newest, else fetch first; the branch on origin stays), nothing is uncommitted or untracked (a changed file of the profile's
  `Generated files`, exact names only, does not count: a build writes it again), git hides no edit (skip-worktree), every
  git-ignored file is disposable (node_modules, build output, caches) with no git clone inside, and no process works in it; otherwise it prints `kept <wt>: <why>` and master
  copies out what matters (evidence, test inputs) or names it in the digest. `worktree-done.sh --sweep <repo>` at every checkpoint
  removes the rest (review 08-12/12: 19 worktrees of landed items left, disk down to 8 GB).
- **DerivedData** (19/12: xcodebuild runs in session scratchpads left GBs of DerivedData each, the disk went under 10 GB). Chosen
  fix: the session deletes the DerivedData it made under its own scratchpad (`-derivedDataPath <scratchpad>/…`) before it reports
  done, and says so in the done file; master's §DISK step (ref/watch.md) clears what ended sessions left. Not done in heavy.sh:
  rewriting xcodebuild's arguments there would change other projects' builds and caches (a cold DerivedData costs a full rebuild).
- An old nested session: archive it right away with `mcp__ccd_session_mgmt__archive_session` (Andy 03/12: "nested session nào xong
  rồi thì đóng nhé" — standing say-so), one line in the digest. Not while it still holds a follow-up master sent (merge, deploy, a
  fix) or its uncommitted work.
- Sessions of other projects or Andy's own terminal tabs: never close them; name the idle ones to Andy (project, age) in one line.

## §done-check — checking a done report, the full rule
On a done report master runs
  `~/.claude/skills/master/done-check.sh <worktree> <item> <hash> --briefs <briefs dir>` (plus `--map <gate map>` when the profile has
  one) and reads its last line. It checks: every changed file is in the brief's `Files:` line; all review files of the item are read together (`<item>.review.md`, `.run<n>.review.md`, `.fixes.review.md`, …; review-cover.py; a file named by a word counts for code only when the runner wrote it, and its ok clears an earlier no only when it saw code written after that no): the last one's verdict says ok (write it as `VERDICT: ok` or `APPROVED`: only a plain ok counts, optionally with a reason in brackets or a next sentence; an ok with a condition, "not ok", "rejected", "changes needed" (with or without a reason) is a no; an ok inside a quote, comment or code block does not count; an older pass quoted as history is written "(verdict then: not ok)") and
  nothing but docs changed after it (after the `head <hash>` the review names, or else after the review file's time), and every code
  commit of the item was shown to a review: it is inside a reviewed range (the runner's job folder names it), or the same change was
  read before a rebase, or a later range starts from the file as it was before that commit. A gap between two ranges is `FAIL in no
  review: <file> (<commit>)`: review that commit; the gates receipt
  is for this exact tree, or holds for it (what changed since is read by no gate, or its gates passed on it: "Main moved" above) and covers every suite the map asks for; the done file has `evidence: <path>` lines (or `evidence: none
  (<why>)`) whose files exist; the worktree is clean; the done commit is on origin/<main> (it fetches origin first; FAIL when not landed or not pushed). Not scope: commits whose subject names another item (`TICKET-1 other-item:`, or `other-item:` / `other-item review N:` when that item has a brief) and the review cost log (`MASTER_SCOPE_IGNORE`, default `cost-log.jsonl`); the newest review is the highest run number; a bare evidence name after a comma is in the previous path's folder; a file outside `Files:` is named with its closest glob. `done-check ok` → accept; any `FAIL` → send the lines back and log a bounce.
  (01-06/12 schuco: 7 of 8 bounces were items accepted without a re-review or re-run after their last fix; about 11 broken mains came
  from suites not run, or not run on the code that landed.) The landing session runs `gates.sh verify` on the commit it pushes.
  Master does NOT re-run suites or review code itself. Implementer sessions run with `session-guard.sh` (open-session.sh loads it):
  `pkill` / `killall` and `git worktree remove` are refused (03-06/12: three sessions killed other sessions' processes by name).
  **saved-projects** (02/01/2027, guard_watch.py): a query of one's own that brings documents of `projects` out of the live
  database must leave out project 9f666de8 in the query itself; also seen in a script file the command names. Committed scripts:
  the repo's `engine-ts/test/saved-projects-guard.test.ts`. No MASTER_WHY way out.
  **A new block watches before it refuses** (suite-cap, 01/01/2027): it goes into guard_watch.py as a rule, returned through
  `watched()`. In `observe`, the default, the command runs and state/guard-watch.log gets a line with what would have been stopped
  and why. After a week master reads `guard_watch.py report`, sorts out the false hits, then `guard_watch.py enforce <rule>`.
  Watching now: `suite-by-hand` (a full suite of the gate map started outside gates.sh) and `suite-third` (gates.sh run for an item
  that has two full runs of one suite already, green or red, finished, in the last 3 days; the lander is free). A session that needs
  it says so: `MASTER_WHY="reason"` directly before the command that starts the suite (not before a `cd`), 8 letters or more. The
  reason is logged as written, so no client name or secret in it; of the command only known words are kept. Both read `cmd=` in state/perf/events.log, which heavy.sh writes
  since this change, so earlier runs do not count.
