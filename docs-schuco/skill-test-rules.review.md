<!-- Created by Andy (tools/review-runner/review.sh) -->
<!-- job 20261225-125358-code-skill-test-rules · model opus · auth subscription · verdict changes · commit a2a2faf423e16b4f475956a2bcb515774062988d · $1.35 · 94s · 0 generated files skipped (0 lines) -->

## Findings

1. **major** `docs-schuco/skill-test-rules.landings.md:10-27`: the landings table does not match the gate map in this commit. The map's globs were widened after the first review, but several rows still show the old result.
   - Row `7fcf057d9` (150 files) says `none`. Line 25 explains it: "tools/shared-projects runs nothing: that folder has no test". The map now has `tools/*` rows for the engine suite, the engine typecheck, the Python suites and the TypeScript tool tests. That landing would run E, ET, PY and TT.
   - Row `bdcc7ca8e` says `E TT`. That is impossible with this map. Every glob that triggers TT (`tools/*`, `engine-ts/*`, `viewer3d/*`, `fixtures/*`, `backend/src/*`) also triggers ET.
   - Shows when: schuco-lead uses the table to judge the map before putting it in the profile (brief, point 4). The table understates what will run.
   - Fix: recompute all 15 rows from the committed map and correct the bullets below the table.

2. **major** `docs-schuco/skill-test-rules.gate-map.tsv:4-7`: the header says "a change to anything it reads runs it", but no row matches a file in the repo root. `gates.sh` adds root files except `*.md` to every reuse key (`gates.sh`, `key_of`), so it treats them as inputs. They still trigger nothing.
   - Shows when: a commit changes only a root config such as `package.json` or a shared `tsconfig`. `needed` returns no command and the run prints `gates ok <item> (0 commands)`. `verify` accepts it too. The brief says "a changed test, fixture, config or lockfile always runs again".
   - I could not check which root files schuco has, because this tree is the skill repo.
   - Fix: add rows for each root config file a suite reads. If there are none, say so in the header.

3. **major** `gates.sh`, the `changed=$(git … diff --name-only …)` lines in both `run` and `verify`: git quotes and escapes non-ASCII paths by default (`core.quotePath`). Such a path starts with `"`, so no folder glob matches it. The code is older than this change, but the new map depends on it for `docs/zalo/*`, `docs/prices/*` and `fixtures/*`.
   - Shows when: with git's default setting, the only change is a file like `docs/zalo/Báo giá.txt`. Git prints `"docs/zalo/B\303\241o gi\303\241.txt"`. The engine suite is skipped and the run says `gates ok`. `verify` has the same gap, so it does not catch it.
   - Fix: use `git -c core.quotePath=false diff --name-only` in all three places. Add a test with a Vietnamese file name.

4. **minor** `watch.sh:233`: the "prompt is gone" marker is now written only when `asked-<session>` exists. A `prompt-<session>` file left by the old `watch.sh` has no `asked-` file.
   - Shows when: this lands while a session has a recorded prompt, and that prompt is cleared before the new watch's first check. `prompt-<session>` is then never removed while the session lives. If the same prompt comes back, line 229 sees the same hash and prints no `PROMPT` line, so master is not woken.
   - Fix: `elif [ -f $st/asked-$sname ] || [ -f $st/prompt-$sname ]; then date +%s > …miss; fi`.

5. **minor** Scope: commit a2a2faf changes `watch.sh` and `ref/watch.md`, and adds a "short single-purpose commands" rule to the launch prompt in `open-session.sh`. The brief copy asks for neither the prompt timing nor that rule.
   - `watch.sh` and `ref/watch.md` are not in its `Files:` line (`docs-schuco/skill-test-rules.brief-copy.md:17`). Neither are `checkpoint.sh`, `close-session.sh`, `heavy.sh`, `perf-log.sh`, `perf-kind.awk`, `perf-trend.awk` and `docs-schuco/*`.
   - Shows when: `done-check.sh` runs against a brief with this `Files:` line. It prints one `FAIL outside the brief's Files` line per file.
   - Fix: schuco-lead extends the `Files:` line and records the request behind a2a2faf, or that commit lands separately.

## Checked and fine
I read the code and the diff. I did not run `tests/run.sh`.
- First review, map triggers: each command now has a glob for every path in its third column. iOS is listed under "Not run by gates.sh".
- First review, labels: quoted assignment values are removed before the split, and unknown programs become `job`. The commands from that review are now in the kind test.
- First review, `hog` lines: they hold only the process name. Old ones lose their command when archived.
- First review, month compression: archives are built beside the originals and swapped in only after every month worked. A test covers a failed month.
- First review, item name: `gates.sh` passes `MASTER_ITEM=$item` to `heavy.sh`, with a test.
- `gates.sh` reuse: only exit 0 on a clean, unmoved tree is stored. A failed run deletes its stored pass. A missing path, a glob or `-` in the third column means the command runs.
- Maps with no third column: reuse stays off, so iTek and Ultra still run every command.
- `gates.sh verify` and `done-check.sh`: reused lines are accepted and printed. A failed or missing gate still fails.
- `heavy.sh`: slot, lock, signal and exit-code logic is unchanged. Only the logging lines differ.
- `perf-trend.awk`: old and new event lines are both read, and queue time is not counted twice.
- `open-session.sh`: the added prompt text has no single quote, so the launcher's quoting holds.
- No keys or secrets in the diff.

VERDICT: changes