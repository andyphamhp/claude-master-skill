<!-- Created by Andy (tools/review-runner/review.sh) -->
<!-- job 20261225-141255-code-skill-test-rules · model opus · auth subscription · verdict changes · commit e5dd3c5d0385ac8592eaf7ba9a3eef3142c2a62b · $1.33 · 73s · 0 generated files skipped (0 lines) -->

## Findings

1. **major** `gates.sh:103`, and both `diff --name-only` lines in the verify part: rename detection hides the old path of a moved file.
   - `git diff` detects renames by default, and `--name-only` then prints only the new path. So `needed` never sees that a file left a watched folder.
   - Shows when: the only change is `git mv fixtures/a.json docs/evidence/a.json`. The changed list is just `docs/evidence/a.json`, and no glob in the schuco map matches it. The run prints `gates ok <item> (0 commands)`. `verify` builds the same list and accepts it. The engine, web, backend and Python suites that read `fixtures` never run.
   - This breaks the brief ("a changed test, fixture, config or lockfile always runs again") and the map header ("a change to anything it reads runs it", `docs-schuco/skill-test-rules.gate-map.tsv:4`).
   - The `git diff` call is older than this change, but the new map relies on it. No `--no-renames` exists anywhere in the repo.
   - Fix: add `--no-renames` to the three `diff --name-only` calls. Add a test that moves a file out of a mapped folder and expects the command to run.

2. **minor** `done-check.sh`, section 1 (`changed=$(git -C $repo diff --name-only $base...$hash …)`) and `files_of`: the path fixes from review 2 went only into `gates.sh`.
   - Shows when: an item changes `docs/zalo/Báo giá.txt` and the brief says `Files: docs/*`. Git prints the path quoted and escaped, starting with `"`. The glob does not match, so done-check prints a false `FAIL outside the brief's Files`. The file also counts as code in the "docs only" test.
   - The `git diff` call here also hides the old path of a rename. A file moved out of a folder the brief does not allow is not reported.
   - Fix: use `git -c core.quotePath=false` in both places, and `--no-renames` on the `diff` call.

3. **minor** `docs-schuco/skill-test-rules.landings.md:6`: the legend names 8 commands, but the map has 11.
   - Missing are the assistant relay test, the pm-metrics test and the pm-worker suite. The table does not say whether they would run, or whether "all" includes them.
   - Shows when: a landing changes `engine-ts/*`. The map also runs the pm-metrics test (`engine-ts/*` row), but the table has no code for it.
   - Fix: add the three codes to the rows, or add one line saying they are left out.

4. **minor** Scope: the `Files:` line in the brief copy (`docs-schuco/skill-test-rules.brief-copy.md:17`) still does not cover this change. This is finding 5 of the last review, still open.
   - Not listed: `checkpoint.sh`, `close-session.sh`, `heavy.sh`, `perf-log.sh`, `perf-kind.awk`, `perf-trend.awk`, `watch.sh`, `ref/watch.md`. The brief's text does ask for the `checkpoint.sh` line and the tracking log.
   - The last commit adds one more item the brief does not ask for: the launcher keeps and logs `CLAUDE_CONFIG_DIR` (`open-session.sh:123` and `:136`).
   - Shows when: `done-check.sh` runs with this brief. It prints one FAIL line for each unlisted file.
   - Fix: schuco-lead extends the `Files:` line and records the requests for the prompt timing, the short-command rule and the config dir.

## Checked and fine
I read the code and the diff. I did not run `tests/run.sh`.
- Review 2, root files: a changed root file (not `*.md`) now runs every command with a third column, in both `run` and `verify`. A test covers `run`.
- Review 2, non-ASCII names: all three `diff` calls in `gates.sh` turn path quoting off. Tests cover `run` and `verify`.
- Review 2, old prompt files: `watch.sh` now clears a `prompt-` file that has no `asked-` file. A test covers it.
- Review 2, landings table: the two rows named in that review now fit the map, and the 8 + 3 + 1 + 3 split matches the rows. I could not replay the landings, because schuco is not in this tree.
- Reuse: only exit 0 on a clean tree with an unmoved HEAD is stored. A failure removes the stored pass. A missing path, a glob or `-` in the third column means the command runs.
- Maps with no third column: reuse and the root-file rule both stay off, so iTek and Ultra keep running as before.
- `heavy.sh`: the diff touches only the logging lines and the logging fallback. Slots, locks, signals and exit codes are unchanged.
- `open-session.sh`: `CLAUDE_CONFIG_DIR` is written after the unset and shell-quoted. Nothing is written when it is not set. The new prompt text has no single quote.
- `perf-log.sh`: month archives are built beside the originals and swapped in only after every month worked. Hog lines hold the process name only.
- `perf-trend.awk`: old and new event lines are both read, and wait time is not counted twice.
- No keys or secrets in the diff.

VERDICT: changes