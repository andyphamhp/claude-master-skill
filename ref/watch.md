<!-- Created by Andy -->
# The silent watch — full reference

SKILL.md "Heartbeat" holds the rule; this file holds the detail. `watch.sh` ends a wake that has a rare event with
`see ~/.claude/skills/master/ref/watch.md §<EVENT>`: read that section in the same turn.

## What it is
08/12, idea from master-agent: the old 20-minute CronCreate heartbeat cost a full model turn every time, even when nothing had
happened. While anything is in flight or queued, master keeps ONE watch running as a background job (Bash `run_in_background`):

    ~/.claude/skills/master/watch.sh <master> --repo <repo>… --briefs <briefs dir>

A lead with a site adds `--fetch-min 5`; a profile with a new-message command adds `--channel-cmd "<it>"` (checked every 30 min);
one with metrics adds `--publish-log <its publish log>`; a profile with a `Channel self` regex adds `--channel-self "<it>"`
(19/12: our own Zalo sends and 👍 reactions woke master as CHANNEL; matching lines are dropped before they count). It checks by itself, with no model turn, every minute: commits on the
**main branch only** (master's own `Master…` commits never wake it: commit through `board-commit.sh`, which puts `Master: ` in
front of every subject), new `.done.md` files, ended sessions, new site-status lines, new channel messages, a failed metrics
publish, and runs `close-session.sh --sweep --master <master>` every 10 min. It **exits only when something changed**, printing one
line per event (`COMMIT` / `SITE` / `DONE` / `ENDED` / `PROMPT` / `CHANNEL` / `METRICS` / `DISK` / `SWEPT` / `TICK` / `TIMEOUT`); that exit
wakes master. Master acts on the lines, then does the heartbeat work, then starts the watch again in the same turn.

## §rebaseline
Before starting the watch again at the end of a turn whose events were already handled (a done report that also came by
SendMessage, a commit master already read), run the same command with `--rebaseline` first. It records the current state, prints
what it absorbed as `seen <EVENT> …` lines and exits; the channel is never absorbed. A `seen` line that master had not handled is
still news: handle it in that turn. (Review 08-12/12: ~96 master replies were "already handled in the previous turn".)

## §ack
`watch.sh <master> --ack` while a watch runs: the running watch takes the commits, done files and ended sessions of this moment as
seen, keeps running, and `--ack` prints them as `seen <EVENT> …` lines (`seen nothing new` when none). Use it right after handling
something that would otherwise wake you. A channel message is never absorbed, and an event that arrives after the ack still wakes.
`no running watch for <master> (…)` (exit 1) → start the watch with `--rebaseline` first, as above. A `seen` line that master had
not handled is still news.

## §ALREADY
A second watch is refused (`ALREADY <pid>`): on `ALREADY`, master does NOT start another and does not treat it as an event; the
running watch will wake it, so master just ends the turn. A stale pid file (older than the boot, a pid that is not a watch of this
master) never causes `ALREADY`, and a watch whose master died (no claude process among its ancestors) is killed and replaced.

## §PROMPT
`PROMPT <session> <question>` (10/12: a session's subagent sat 1 h on "Do you want to proceed?" while master said "đang làm"): a
screen session this master opened sits on a Claude Code permission prompt (the watch takes a `screen -X hardcopy` of each live
screen session every check and looks in its bottom 12 lines; once per prompt, again only for a new one or the same one after it
cleared). One that says "Claude Code will automatically block this request in …" ends by itself: it wakes master only when it still
stands after 3 minutes (31/12); the folder-trust and held-message dialogs and a prompt without that line wake at once. On `PROMPT` master reads the screen the same turn (`screen -X hardcopy`), do not press Esc or answer (30/12: master
pressed Esc on one, the session took it as Andy's no and stood still five hours), and asks Andy in its own chat in that same turn,
never "đang làm": what to do with his yes is ref/sessions.md §andy-word. master-settings.json refuses a `screen -X stuff` of Esc,
Enter, `y` or a digit. The watch never answers a prompt itself.
`events.log` gets `prompt <session>` and `prompt-cleared <session> <n>s` (session and time only, never the question).

## §NOT-STARTED
`NOT STARTED <session>` (30/12: a session sat 2 h 14 min at the folder-trust question while open-session.sh had printed
"opened" and the watch said nothing): no transcript `$MASTER_START_GRACE_MIN` (default 5) minutes after it was opened. Said once per
opening. On it master looks at the screen the same turn (`screen -r <session>`, or a hardcopy), closes it with `close-session.sh` and
opens it again when the cause is fixed. A trust question is Andy's to accept; no script answers it.

## §CHANNEL-ERROR
`CHANNEL-ERROR rc=<n> …`: the channel command fails (once per distinct failure). Fix it or tell Andy once.

## §METRICS
`METRICS <line>`: the metrics publish failed. `METRICS stale …`: the publish log has not been written for `--publish-stale-h`
hours (default 6): the publisher is probably dead. Tell Andy once; re-run the profile's publish command and read its error.

## §DISK
`DISK <n> GB free on <path>` (19/12: the disk filled with worktree build output and scratchpad DerivedData; builds and git
failed): free space on `$TMPDIR` or a `--repo` dropped below `MASTER_DISK_MIN_GB` (default 10). Once per crossing; it comes again
only after the space went back above the floor. Master, the same turn: run `worktree-done.sh --sweep <repo>` for each repo (removes only worktrees
with nothing to lose; disposable build output such as dist-demo, .wrangler, DerivedData does not block it), then
tell Andy one line: GB free before/after and the biggest folders left (`du -sh` of the repo's worktrees and the scratchpads of
sessions that have ENDED, where their DerivedData sits). Never delete a live session's folder; never `rm` user data to make room.

## §MEMORY
Two lines (31/12: one walk took 55 GB in under 5 minutes and the Mac panicked).
`MEMORY low: free <n>%, …, swap <n> GB, …, largest <process>`: the Mac is short of memory (free below `MASTER_MEM_MIN_FREE`, pressure
critical, or swap over `MASTER_MEM_MAX_SWAP`). Once per crossing; again only after it was clearly normal. Master, the same turn: open no
session and start no job; look who holds the memory (the line names the largest process). A job of ours: ask its session to stop it by
its own pid. An app of Andy's: tell Andy in one line, never close it. New heavy jobs wait by themselves.
`MEMORY stopped "<job>": …` or `MEMORY stopped a job of session <item> outside heavy.sh: …` (or `whose memory guard is gone: …`): the guard has already stopped it; the numbers and
the largest process are in the line. Tell that session: do not start it again unchanged, find what grows, and run it through `heavy.sh`.
`MEMORY a job of <item> did not run, no room in memory after <n>s: …`: heavy.sh gave up waiting (exit 77). Find who holds the memory, then tell
that session to start the job again; a gate that ended with 77 did not run, it did not fail.
`MEMORY <process> (pid <n>) holds … not a job of our sessions, so nothing was stopped`: only a report. Tell Andy when it is an app of theirs.
The caps and the way to change one: ref/sessions.md §heavy.

## §HEAVY-STUCK
`HEAVY-STUCK heavy 2/2: <pid label>, …; <n> waiting, no job started or ended for <m> min, holders <c>% CPU` (30/12 04:19-05:38:
two sessions ran `heavy.sh gates.sh run …`, nothing ran for 79 minutes and "2/2" looked like work). Every slot is held, a job
waits, and the holders do next to nothing. Master, the same turn: find the sessions behind the pids in the line
(`ps -o pid=,ppid=,command= -p <pid>`) and look at what each holder runs. A job that waits for something outside this Mac (an
upload, a deploy, a simulator test whose work runs elsewhere) may be fine: leave it. A dead-locked one: tell its session to stop that one job by its own pid and to run the
command again without the outer `heavy.sh`. Never kill by name or pattern.

## §HEAVY-IDLE
`HEAVY-IDLE slot-1 <item> "<label>" (pid <p>): next to no CPU for <m> min; lent to <item> "<label>"; waiting: …` (31/12: a browser that
only waited held a slot for 89 minutes). The slot is lent to the next job by itself, so nothing is blocked: no need to stop anything.
Master: one message to the holder's session: what does the job wait for? An upload or a deploy → leave it, next time that part runs
without `heavy.sh`. It hangs → its session stops it by its own pid. `not lent` with a waiter for longer than a minute: the kept slot or
the memory check holds the waiter back (`heavy.sh --status`, the waiter's own stderr).

## §SWEPT
`SWEPT` comes only for this master's own things: the sweep closed one of its sessions, or a new suspect process sits under one of
its `--repo` / `--briefs` dirs. Name suspects to Andy in one line (pid, age, folder); never kill a suspect by name.
Under it: `stopped headless Chrome pid <n>` needs nothing; `left running in <wt>: …` → name it in the digest or ask its owner
(ref/sessions.md §close). `SWEPT leftovers:` = the same lines for a closed session with no master record.
A watch never reports another master's sessions (the `<master>` given to `watch.sh` must be the same id as open-session's 5th
argument, or its sessions are nobody's): `open-session.sh` records `<session> <master-name>` in `state/session-masters.log` and
`ENDED` uses only the watch's own master (sessions opened before that record existed are ignored); a watch idle for over 2 hours
starts from a fresh baseline. The watch's own sweep is `close-session.sh --sweep --master <master>`: it closes only that master's
dead sessions (and ones with no record); a plain `--sweep` still sweeps all. What stays machine-wide on purpose: the machine check
and critical block in `open-session.sh`, the `heavy.sh` slots, the orphan-process cleanup.

## §DAILY

`DAILY <date>`: run `~/.claude/skills/master/perf-report.sh --cloud <date>` and send its lines, as they are, to Andy's own Zalo
(never a group). Send it also when the day had no run. Add the day's row to the project's log (docs/perf/cloud-tests-log.md) from
the same lines. One event per day; a day missed while no watch ran comes at the next start.

## §TIDY

`TIDY <date>` (once a day from 08:00) or `TIDY disk <n> GB free` (under `MASTER_TIDY_FREE_GB`, default 30): run, one after the other,
1. `~/.claude/skills/master/tidy.sh <master> --repo <repo>`: the report, one line per kind of leftover. Read it.
2. the same with `--do`: removes only what the report calls "may go", each in `state/tidy.log` (what, size, why it was safe).
Only this project: other projects' folders, sessions and processes are a count, or one line of GB when the disk is short, and stay.
"owner unknown", "look by hand", simulators, sessions without their folder: look at them, close your own (close-session.sh), name
the rest to Andy in one line. Branches on origin are Andy's word. "not checked" = nothing of that kind was removed: read the reason.
Remote sessions left open → the runner's own cleaning (ref/sessions.md §cloud), never by hand one by one.
What may go, exactly: the top of `tidy.py`.
An item's folders go only when a commit of its own is in main, or a squash with the same content. A name ending in `-keep`, a path
that a text, the memory or a live session names, and a git copy all stay. To keep a folder, name its full path in a text or call it `*-keep`.
The last lines are for Andy, in Vietnamese and in one message: what came free, what stays and why, what only Andy can decide
(unfinished worktrees, scratch folders with a git copy, old caches). `tidy.py` never removes those by itself.
Not seen by any script: who booted a simulator, who downloaded a browser (`~/Library/Caches/ms-playwright`): name them, no more.
Profile lines it reads: `Temp names`, `Cache names`, and `Generated files` for worktree-done.sh (ref/scripts.md).

## §TIMEOUT
`TIMEOUT`: the watch ran `--max-hours` (default 12) without an event. Do the heartbeat work and start it again if anything is
still in flight or queued.

## §timer
Timer only when needed: `--tick-min 30` while a session is PAUSED, a Queued row waits for a busy machine, or a lead line is
unanswered; **an open question to Andy → `--tick-min 5`** (the 5-minute "decide yourself" rule has no other timer; back to the
slower timer once it is answered or decided); `--tick-min 60` while a session is in flight (the long-silence check); the
profile's channel-check interval if it has one; none otherwise.

## Heartbeat work (every wake)
Read notifications; check board sessions (alive? committed? done file?); nudge paused sessions; start Queued rows if slots are
free; channel check if due; `checkpoint.sh tick`. Nothing in flight and nothing queued → do not start the watch again. Where no
background job is available, fall back to ONE CronCreate check-in every 20 min (CronList first, never two; CronDelete when idle).
