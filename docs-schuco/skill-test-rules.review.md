<!-- Created by Andy (tools/review-runner/review.sh) -->
<!-- job 20261225-120947-code-skill-test-rules · model opus · auth subscription · verdict changes · commit 3119683f2cc6f59d478c19614b0d40a61d8cea42 · $1.19 · 95s · 0 generated files skipped (0 lines) -->

## Findings

1. **major** `docs-schuco/skill-test-rules.gate-map.tsv:12-70` — The third column lists paths that no glob triggers on. By the map's own definition (line 5), column 3 is "every tracked path the command reads", so a change there can turn a suite red without the suite running.
   - The engine suite reads all of `backend`, `web` and `tools`. It triggers only on `backend/test/*`, `web/app/*` and three tool folders.
   - The engine typecheck reads `web tools backend`, with no glob for any of them.
   - The web suite reads `ios`, with no `ios/*` row.
   - The backend suite reads `web tools`, but only `tools/assistant/*` triggers it.
   - The backend typecheck reads `fixtures web`, with no glob for either.
   - Shows when: a change touches only `backend/src/x.ts`. The engine suite is skipped and the run prints `gates ok`. The landings table has such a case: `e48f6f846` ran `W B BT`, no `E`.
   - Fix: add a glob row for each path a command really reads, or remove the path from column 3 if it is not read. Then redo the landings table.

2. **major** `docs-schuco/skill-test-rules.gate-map.tsv:17` — No iOS suite is in the map, and the "Not run by gates.sh" list (lines 72-77) does not say so. `ios/*` triggers only the engine suite.
   - Shows when: an iOS-only change breaks the Swift tests. `gates.sh run` prints `gates ok` and `done-check.sh` accepts the receipt. `gates.sh:5` names "that session did not run the iOS suite" as a reason this script exists.
   - Fix: add an `ios/*` row with the profile's `xcodebuild test` command, or list iOS under "Not run by gates.sh" so that briefs name it.

3. **major** `perf-kind.awk:11-23` — The parser splits on spaces and ignores quotes, so part of a quoted environment value can become the logged label. The brief says no secrets and no customer names in the log.
   - Shows when: `heavy.sh zsh -c 'AUTH="Bearer abc123" node live.mjs'`. `AUTH="Bearer` is skipped as an assignment. The next word, `abc123"`, is taken as the program, so the label is `abc123`. `NOTE="Nguyen house" npm test` logs `house` and loses the kind `suite`.
   - Fix: strip quoted assignment values before splitting, and use a fixed label such as `job` when the program is not on a known list. Add both commands to the test at `tests/run.sh:266`.

4. **major** `perf-log.sh:117` with `perf-log.sh:138-142` — `hog` lines hold up to 120 characters of a process's full command line. They used to be deleted after 30 days. Now they are moved to the monthly `.gz` files and kept forever.
   - This breaks the brief's "no command arguments … no secrets". It also makes `ref/sessions.md` wrong: "No command arguments beyond a short label."
   - Shows when: a process above the hog limit has a token or a customer file path in its arguments.
   - Fix: write the `perf_describe` label in the `hog` line instead of `$args`, and drop old `hog` lines instead of archiving them.

5. **major** `perf-kind.awk:42-60` — Several test commands in the new schuco map are logged as `other`, so runs, hours and reuse per kind are wrong for them.
   - The Python suites (`for d in …; do …/python -m unittest …; done`) give kind `other`, label `for`. The words `for` and `do` are taken as programs.
   - `npx tsx --test ../tools/…/*.test.ts` and `node --test …/relay.test.mjs` also give `other`. The second one logs the test file name, which the header (line 5) says never happens.
   - Shows when: a `fixtures/*` change runs the Python suites. They are missing from "full suites" in the daily line and in the checkpoint line.
   - Fix: skip `for … in …`, `do`, `then` and `if` words. Classify `node --test` and `tsx --test` as tests, with a label like `node test`. Add these map commands to the kind test.

6. **minor** `gates.sh:133` — `heavy.sh` is called without the item. A real run is logged under `$MASTER_ITEM` or the worktree folder name, while a reused pass is logged under `$item` (line 127).
   - Shows when: `gates.sh run <worktree> foo` is started by master or from a folder with another name. Runs and reuse for one item land on two different items.
   - Fix: call it with `MASTER_ITEM=$item`.

7. **minor** `docs-schuco/skill-test-rules.gate-map.tsv:5` — The comment says root files are added to the reuse key by `gates.sh`. `gates.sh:88` leaves out root `*.md` files.
   - Shows when: a suite reads a root `.md` file that is not in its column 3. A change to that file still reuses the old pass.
   - Fix: write "root files except *.md", and list any root `.md` file a suite reads in column 3.

8. **minor** `perf-log.sh:142` — If one month's gzip fails, or writing `events.log.new` or the `mv` fails, the old log is kept, but lines already added to a `.gz` stay there. The next prune adds them again.
   - Shows when: the disk fills during the prune. `perf-report.sh` reads both the `.gz` files and the log, so it counts those lines twice.
   - Fix: write each month to a temporary file and append it only after every step worked.

9. **minor** Scope — These files changed but are not in the brief's `Files:` line: `checkpoint.sh`, `close-session.sh`, `heavy.sh`, `perf-log.sh`, `perf-kind.awk`, `perf-trend.awk`. The added point 5 names `checkpoint.sh` and needs most of the others, but `done-check.sh` will print a FAIL line for each.
   - Fix: schuco-lead extends the `Files:` line.

## Checked and fine
I read the code and tests. I did not run `tests/run.sh`.
- `gates.sh` reuse key: it covers the command, node version, dependency hashes, root files except `*.md`, and lockfiles. A missing path, a glob or `-` in column 3 means the command runs.
- `gates.sh` failures: only exit 0 is stored, a failure removes the earlier pass, and a dirty tree is refused.
- Maps with no third column: every command still runs, so iTek and Ultra keep their behaviour.
- `gates.sh verify` and `done-check.sh`: reused lines are accepted and printed, and a failed or missing gate still fails.
- `heavy.sh`: the slot, lock and exit-code logic is unchanged. Only the logging lines differ.
- `checkpoint.sh done`: still exits 0 on success, with the trend line after `checkpoint ok`.
- `perf-trend.awk`: old and new event lines are both read, and waits are not counted twice.
- Tests for reuse: each case the brief lists has a check in `tests/run.sh`.
- `SKILL.md`: the part above the compaction mark is unchanged.
- No keys or secrets in the diff.

VERDICT: changes