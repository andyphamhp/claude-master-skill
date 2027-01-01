<!-- Created by Andy -->
# Scripts and their tests

All in `~/.claude/skills/master/`. They keep their state in `state/` (`windows.log`, launchers; per machine, never in git);
`MASTER_STATE_DIR` overrides it (tests use a temp dir).

| Script | What it does |
|---|---|
| `profile.sh` | which profile to read; `--lint` (naming / launch rules); `--load` (role and the files to read at Step 0; after a restart of the Mac one RESTART line: dead sessions, unsaved work, crash report) |
| `master` | Andy's one command: `master` [project] / `master --list`; name from the Machines row, screen `m-<project>`, re-attach if running |
| `start-master.sh` | starts master: `claude -n <name> --autocompact 534k --settings master-settings.json` (ref/checkpoint.md §3) |
| `watch.sh` | the silent heartbeat (ref/watch.md); `--rebaseline` absorbs events already handled, `--ack` the same while a watch runs |
| `item-open.sh` / `item-close.sh` | an item's worktree, profile links and session: start and end (ref/sessions.md §open, §close) |
| `board-row.sh` | one row of the board's Sessions / Queued tables, and the `Updated:` line (§board-row) |
| `usage.sh` | weekly and 5-hour use and reset times; `STOP` at or above the given limit |
| `board-commit.sh` | master's commits: only the given paths, `Master: ` subject, pull --rebase + push with retries, one line, exit code; `secret-scan.py` first reads the added lines; HELD while an item lands and a gate reads a changed path (`--now` = all the same) |
| `since.sh` | "what has been done since …": items landed on main, master's accept / deploy lines, board rows, open client files |
| `worktree-done.sh` | removes a landed worktree only when nothing would be lost; `--sweep <repo>` for all |
| `tidy.sh` | what this project's finished work left on this Mac: scratch folders of ended sessions, landed worktrees, build folders of worktrees that stay, browser profiles, our names in the temp folder, merged local branches, servers without a session, remote sessions. Reports; `--do` removes what is provably ours, finished and lost by nothing (`state/tidy.log`); `--item <item>` = that item's part (item-close.sh runs it); `--list <new file>` = every path with size, owner and reason, largest first, nothing removed; each path has a space inside, so the list protects nothing it lists. Tests: `tests/tidy.sh` |
| `gates.sh` | run / verify the gates receipt for an exact tree; called directly, without heavy.sh (exit 2 under a live one); stops before any suite when a folder one of them needs has no `node_modules` (prints the `npm ci` line); reuses a pass on the same content (3rd map column; `--fresh`); `verify` also accepts a later head when what changed is a document no gate reads, or every gate that reads it passed on the new content (ref/sessions.md "Main moved"); output of each command in `state/gates-logs/`, failing names printed on red, each then run once alone ("red again alone" / "green alone"; the gate stays red); with a `# cloud: <runner>` line in the map, runs what the runner covers in Claude cloud (ref/sessions.md §cloud; `--no-cloud` turns it off) |
| `secret-scan.py` | keys, tokens, passwords in added lines: file:line and kind, never the value; false hit → `.claude/master/secret-allow.tsv` in the repo (`<file glob><TAB><regex>`); `--history <n>` counts hits in past commits |
| `done-check.sh` | the paperwork check of a done report |
| `review-cover.py` | its part for the reviews: all of an item's review files together, which commits they showed |
| `pmlog.sh` | add / check rows of the metrics log (ref/metrics.md) |
| `allow.sh` | master only: names the one session that may push to main (`land`), opens a dated permit for a write to the live database (`db-write`); session-guard.py reads them in state/allow by the worktree folder, so a name that is neither a folder nor a live session in one is `FAILED` with the names that would work; the permit keeps the session's name, so `--clear` finds it after the session moved |
| `session-guard.sh` / `.py` + `session-settings.json` | the implementer sessions' hook (no pkill / killall, no `git worktree remove` except a scratch one, no `rm` on a bare `$VAR`, no npm / pnpm / yarn install through a `node_modules` that is a link; it hints when the shell's Node is not one that .nvmrc, package.json or the lock file takes; in schuco also: no `security`, no forced push, push to main only by the named lander, live D1 only SELECT without a permit, never project 9f666de8) and their compaction env |
| `guard_watch.py` | the new blocks of session-guard.py, which watch first: `list` (each rule and its mode), `report [YYYY-MM-DD]` (what each would have stopped, why, the reasons given, and which hits ran no suite after all), `enforce <rule>` / `observe <rule>` (master only). Log: state/guard-watch.log; it holds known words and flags only, everything else is `…`. Way out: `MASTER_WHY="reason"` directly before the command that starts the suite, 8 letters or more, no client name or secret (it is logged as written) (ref/sessions.md) |
| `master-settings.json` | master's own settings file (compaction env), loaded by start-master.sh |
| `open-session.sh` / `close-session.sh` | start / close implementer sessions; `close-session.sh --sweep --master <master>` (ref/sessions.md) |
| `heavy.sh` | heavy jobs through the machine's slots, worker fan-out capped; a nested one never waits for its parent (ref/sessions.md §heavy) |
| `mem-guard.py` | memory: room before a heavy job, the cap while it runs, jobs outside heavy.sh (agent `com.andy.master-mem`) (ref/sessions.md §heavy, ref/machine.md) |
| `checkpoint.sh` | tick / path / board / done (`done … site` for a site master) (ref/checkpoint.md) |
| `on-compact.sh` | SessionStart hook (matcher compact): checkpoint, the rest of SKILL.md, the role files |
| `perf-log.sh` / `perf-report.sh` / `perf-event.sh` | machine health (ref/machine.md) and what the tests cost (ref/sessions.md §heavy); perf-event.sh is the event helper, and `perf-event.sh landed\|review <item>` |
| `perf-kind.awk` / `perf-trend.awk` | used by the above: a command's kind and short label; the per-project trend and suggestions |
| `lib.sh` | sourced helpers (boot time, the state lock, `profile_key`: one value from the profile) |
| `ledger-add.sh` | one ledger line: Andy's words (`--andy "<date time>"`, or `-` = the time of the newest transcript message holding the text) or a client message (`--client "<date time sender>"`), gate run, `h` read back; one line (§ledger-add) |
| `channel-like.sh` | master's 👍 on channel messages: `channel-like.sh <repo> <ids,comma>` runs the profile's `Like command` |

After changing a script, a script command in SKILL.md or a file in `ref/` / `role/`, run `~/.claude/skills/master/tests/run.sh`
(syntax, usage, sweep on a fake registry, every script command and skill path quoted in SKILL.md, ref/ and role/ exists). It prints
`ok <n>` or the failures and exits non-zero on any failure. The run cleans up every process it starts (open / osascript / screen are
stubs; leftovers are killed by pid at the end and a survivor fails the run), so it never leaves sessions or windows behind.

## board-row

`board-row.sh <board> set <name> <cell2> … <cellN>` adds the Sessions row of that name or replaces it (`=` keeps a cell as it
is); `del <name>` removes it; `queue <priority> <item> <brief or what> <why it waits>` adds a Queued row stamped with the clock;
`unqueue <item>` removes the one Queued row with that Item cell; `updated "<text>"` rewrites the `Updated:` line. A name is the
first cell; only when no cell is exactly that, the part before ` (`. Tables are found by their header. A name that matches no row
(for `del`, `unqueue`) or two rows prints `FAILED …` and nothing is written.

The secret scan of `board-commit.sh` is an extra net, not a proof. Limits: it reads added lines one at a time, knows a password
only by its label (at most 3 words between the label and `:`, `=` or `là`), and needs a digit or a symbol in the value.

## ledger-add

`ledger-add.sh <repo> --andy "<YYYY-MM-DD HH:MM:SS>"|- [--transcript F] --text "<verbatim>" --info "<class → action>"`, or
`--client "<YYYY-MM-DD HH:MM:SS sender>"` in place of `--andy`. The time is never invented: `--andy -` takes it from the newest
user message in `--transcript <session.jsonl>` whose text holds `--text`, and fails when there is none. The script adds the
Andy line under its `## YYYY-MM-DD` header in time order, writes the ledger entry (a new day file gets `[]` lists, never `{}`), runs
the gate, reads `h` back and prints `added <key> h=<h> gate=0` (exit 0), `added … gate=N: <first problem>` (exit 1) or `FAILED …`
(exit 2). A key already in the day file, or the same Andy line twice, is refused.

Profile keys (`- Key: \`value\`` lines in the project's master profile, read by `profile_key` in lib.sh):

| Key | Used by | Value |
|---|---|---|
| `Ledger Andy file` | ledger-add.sh | the markdown file of Andy's words (`## YYYY-MM-DD` headers, `- HH:MM:SS **Andy**: text` lines) |
| `Ledger Andy day file` | ledger-add.sh | the JSON day file for Andy's lines, `{date}` = YYYY-MM-DD |
| `Ledger client day file` | ledger-add.sh | the JSON day file for client messages, `{date}` = YYYY-MM-DD |
| `Ledger Andy key` | ledger-add.sh | optional, the key pattern of an Andy entry (default `andy {date} {time} Andy`) |
| `Ledger gate` | ledger-add.sh | the command that checks the ledger and fills `h` (prints `gate=0` when green) |
| `Channel self` | watch.sh `--channel-self` | a regex for the channel lines that are our own sends and reactions (never wake master) |
| `Like command` | channel-like.sh | the command that likes messages; `{ids}` = the comma-separated ids |
| `QA key file` | briefs (ref/sessions.md §open) | path only to the live QA account's key file; never print the key |
| `Worktree links` | item-open.sh, item-close.sh | comma list of repo-relative paths a new worktree links to the main checkout's own |
| `Generated files` | worktree-done.sh | comma list of tracked files (exact names, no `*`) a build writes again: such a change alone keeps no worktree |
| `Temp names` | tidy.sh | comma list of name starts (6 characters or more) of this project's own files in the temp folder |
| `Cache names` | tidy.sh | comma list of name starts in `~/.cache`: old ones are named for Andy, never removed |
