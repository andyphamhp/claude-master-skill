<!-- Created by Andy -->
# Machine health, iTerm freezes, where master runs

Rare: read when Andy says the Mac is slow or frozen, when perf-log is not loaded, or before changing per-machine limits.

## Run master itself in screen
Master runs in a detached screen, never as a live iTerm pane for days (04/12 23:25 + 23:32: the Mac froze 151 s and 387 s while iTerm2 sat at ~199 % CPU redrawing long Claude tabs, master's 8-hour tab among them, even when idle). Start it with `master` in the project folder (screen `m-<project>` running start-master.sh, which adds the compaction settings, ref/checkpoint.md §3, and sends `/master`); detach (Ctrl-A D) and attach only to talk. A long-running Claude tab in iTerm is a CPU cost by itself: when perf-log shows iTerm2 as a hog for minutes, tell Andy which tabs to move into screen or close.

## Machine health log
A launchd agent (`com.andy.master-perf`, installed with `perf-log.sh --install`, check with `perf-log.sh --status`) takes one cheap sample a minute into `state/perf/YYYY-MM-DD.tsv`: load, CPU idle, memory and pressure level, swap, claude count / CPU / RSS, screen sessions, heavy slots busy, iTerm and WindowServer CPU, thermal limit, battery, top-3 processes, and a `gap_kind` (sleep or stall) when samples are more than 150 s apart (a stall = the Mac froze). `state/perf/events.log` holds sessions opened / queued / closed / failed, heavy-start / heavy-end, new macOS hang / jetsam / panic reports and stalls. Files older than 30 days are pruned.
- When Andy says the machine is slow / frozen, first run `perf-log.sh --mark "<his words>"`, then `perf-report.sh 1`. Run `perf-report.sh 1` at every checkpoint too; put the 2-3 key numbers (max load1, stalls, minutes of memory pressure) in the digest.
- Per-machine limits live in `state/machine.env` (one `MASTER_X=value` per line, not in git; heavy.sh and open-session.sh read it; an env var set by the caller wins). heavy.sh runs one `xcodebuild` test / archive at a time per machine (xcode lock; 04/12 21:26 two at once → load 440) and caps `xcodebuild` (`-jobs` = the worker cap, `test` → `-parallel-testing-worker-count ${MASTER_HEAVY_SIMS:-2}`) unless the command sets them.
- `MASTER_HEAVY_RESERVE=<project>:<n>` (e.g. `schuco:1`) keeps n of the heavy slots for one project (ref/sessions.md §heavy). n is lowered to slots − 1; unset or malformed = no reservation. Waiting jobs read the limits once, at start: a change applies to jobs started after it. open-session.sh passes neither it nor `MASTER_HEAVY_SLOTS` on to sessions, so the file is what every new job reads; a session opened before 23/12 keeps the slot count it was launched with until it is reopened.
- Propose changes to `MASTER_MACHINE_MAX`, `MASTER_HEAVY_SLOTS` or Max sessions from the report's table and "Suggestions:" with the numbers, never from a guess. `perf-report.sh 7` for a week.


## iTerm freeze: the two causes (measured 05/12)
- **iTerm agent hooks.** iTerm's Claude integration adds `~/.config/iterm2/cc-status` (`it2 handle-agent-hook`) to every hook event in `~/.claude/settings.json`, Pre/PostToolUse included, for every claude session on the Mac (screen ones too). Each tool call spawns an `it2` that talks to iTerm's main thread; with several busy sessions they pile up and iTerm sits at 200 % CPU. Keep those hooks OUT of settings.json (backup of the old file: `settings.json.bak-20261205-iterm`). If iTerm re-adds them, remove them again.
- **Redraw.** Long-running Claude panes in iTerm (fullscreen TUI) keep iTerm's main thread in Metal redraws. Master itself runs in a detached screen or the Claude app, never as a live iTerm pane for days.
