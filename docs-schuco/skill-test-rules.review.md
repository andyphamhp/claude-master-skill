<!-- Created by Andy (tools/review-runner/review.sh) -->
<!-- job 20261225-142352-code-skill-test-rules · model opus · auth subscription · verdict ok · commit c5c7eba2764d646d5419335f648f0c2adc0c1726 · $0.43 · 30s · 0 generated files skipped (0 lines) -->

## Findings
No findings in this range.

## Checked and fine
I read the code. I did not run `tests/run.sh`, because I have no shell here.

- **Review 3, finding 1 (moved files):** all three `diff --name-only` calls in `gates.sh` (lines 107, 170, 172) now use `--no-renames`. A grep found no other branch-range `diff --name-only` call that builds a changed-file list, apart from the fixed one in `done-check.sh:96`.
- **Review 3, finding 2 (`done-check.sh`):** line 96 has `--no-renames` and unquoted paths. `files_of` (line 55) has unquoted paths in both branches. It needs no `--no-renames`, because `git diff-tree` does not detect renames unless asked.
- **Review 3, finding 3 (landings legend):** the legend now names all 11 commands of the map. The rows without PM fit the map: `tools/*` alone does not trigger the pm-metrics test (`docs-schuco/skill-test-rules.gate-map.tsv:11-13`). I could not check the claims that AR and PW ran in none of the 15, or that every "all" row includes PM. The schuco history is not in this tree.
- **Tests that pin the fix:** these would fail on the old code:
  - the move test for `run` (`tests/run.sh:801`)
  - the move test for `verify` (`tests/run.sh:803`)
  - the move test for `done-check` (`tests/run.sh:810`)
  - both Vietnamese-name `done-check` tests (`tests/run.sh:812` and `:814`)
- **Tests that only guard:** the deleted-file, mode-only and Vietnamese-name `gates` tests (lines 804-806) cover behaviour that already worked. The receipt-base fallback at `gates.sh:172` has no move test of its own, but it uses the same flags.
- **Test isolation:** state goes to temp folders (`MASTER_STATE_DIR` is exported at `tests/run.sh:40`), and both new temp folders are removed at line 815.
- **Side effects of `--no-renames`:** a move now lists two paths, so it can only add gates or scope failures, never hide one. A code file moved into `docs/` now counts as code and needs a review.
- **Scope and secrets:** `gates.sh`, `done-check.sh` and `tests/` are on the brief's `Files:` line, and the brief sends the landings file to `docs-schuco/`. No keys in the diff. Review 3, finding 4 (the brief's `Files:` line misses files from earlier commits) is not addressed by this commit. It is for schuco-lead to settle.

VERDICT: ok