<!-- Created by Andy -->
# Scripts and their tests

All in `~/.claude/skills/master/`. They keep their state in `state/` (`windows.log`, launchers; per machine, never in git);
`MASTER_STATE_DIR` overrides it (tests use a temp dir).

| Script | What it does |
|---|---|
| `profile.sh` | which profile to read; `--lint` (naming / launch rules); `--load` (role and the files to read at Step 0) |
| `master` | Andy's one command: `master` [project] / `master --list`; name from the Machines row, screen `m-<project>`, re-attach if running |
| `start-master.sh` | starts master: `claude -n <name> --autocompact 200k --settings master-settings.json` (ref/checkpoint.md §3) |
| `watch.sh` | the silent heartbeat (ref/watch.md); `--rebaseline` absorbs events already handled |
| `board-commit.sh` | master's commits: only the given paths, `Master: ` subject, pull --rebase + push with retries, one line, exit code |
| `since.sh` | "what has been done since …": items landed on main, master's accept / deploy lines, board rows, open client files |
| `worktree-done.sh` | removes a landed worktree only when nothing would be lost; `--sweep <repo>` for all |
| `gates.sh` | run / verify the gates receipt for an exact tree |
| `done-check.sh` | the paperwork check of a done report |
| `pmlog.sh` | add / check rows of the metrics log (ref/metrics.md) |
| `session-guard.sh` / `.py` + `session-settings.json` | the implementer sessions' hook (no pkill / killall, no `git worktree remove` except a scratch one, no `rm` on a bare `$VAR`) and their compaction env |
| `master-settings.json` | master's own settings file (compaction env), loaded by start-master.sh |
| `open-session.sh` / `close-session.sh` | start / close implementer sessions; `close-session.sh --sweep --master <master>` (ref/sessions.md) |
| `heavy.sh` | heavy jobs through the machine's slots, worker fan-out capped (ref/sessions.md §heavy) |
| `checkpoint.sh` | tick / path / board / done (`done … site` for a site master) (ref/checkpoint.md) |
| `on-compact.sh` | SessionStart hook (matcher compact): checkpoint, the rest of SKILL.md, the role files |
| `perf-log.sh` / `perf-report.sh` / `perf-event.sh` | machine health (ref/machine.md); perf-event.sh is the sourced event helper |
| `lib.sh` | sourced helpers (boot time, the state lock) |

After changing a script, a script command in SKILL.md or a file in `ref/` / `role/`, run `~/.claude/skills/master/tests/run.sh`
(syntax, usage, sweep on a fake registry, every script command and skill path quoted in SKILL.md, ref/ and role/ exists). It prints
`ok <n>` or the failures and exits non-zero on any failure. The run cleans up every process it starts (open / osascript / screen are
stubs; leftovers are killed by pid at the end and a survivor fails the run), so it never leaves sessions or windows behind.
