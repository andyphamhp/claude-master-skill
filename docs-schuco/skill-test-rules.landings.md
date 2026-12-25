<!-- Created by Andy -->
# skill-test-rules: the gate map against the last 15 landings on main (25/12, replayed with the committed map)

A landing = the code between two "Master:" commits. E engine suite, ET engine tsc, W web suite, WB web build (tsc), B backend suite, BT backend tsc, PY python tool suites, TT TypeScript tool tests (fp-str, same-job), PM pm-metrics test, AR assistant relay test, PW pm-worker suite and typecheck. "all" = PM E ET W WB B BT PY TT; AR and PW would have run in none of these 15.

| Landed | Item | Head | Files | Would run |
|---|---|---|---|---|
| 23/12 23:59 | fp-shape-flags+review-runner-worktree | a2543eca0 | 14 | E ET PY TT |
| 24/12 00:18 | sf136-stage3 | 6c042c43d | 4 | E W WB B |
| 24/12 01:02 | s31-flyscreen-s3a | 753d80756 | 73 | all |
| 24/12 01:22 | fp-shape-flags | bdcc7ca8e | 11 | E ET PY TT |
| 24/12 01:27 | sf136-stage3 | 7fcf057d9 | 150 | E ET PY TT |
| 24/12 01:48 | note-ref-rename+deploy-blank-page+eds-pivot-4 | 47c1ba8ce | 40 | E W WB B |
| 24/12 03:57 | sf136-stage3 | 0f495c16a | 109 | E W WB B |
| 24/12 01:27 | sf136-stage3 | e48f6f846 | 4 | W B BT |
| 24/12 07:42 | eds-pivot-4-cells+account-log-minors+project- | 3a3eb32d0 | 253 | all |
| 24/12 13:58 | steel-beam-build | 05133c913 | 369 | all |
| 24/12 20:06 | no-min-width+four-leaf-door-build | 8914668a1 | 699 | all |
| 24/12 22:54 | four-leaf-finish | 24f7b7035 | 311 | all |
| 25/12 00:48 | flat-arch-pair+open-old-fp-job | 0a4319146 | 125 | all |
| 25/12 09:54 | fp-job-reader+fp-job-reader-fixes | 07f5ee0ff | 666 | all |
| 25/12 12:36 | hinge-hand | e628b0ae3 | 218 | all |

- 8 of 15 run every suite (engine, fixtures and more changed). 3 are web-only landings (E W WB B), 1 is a backend config change (W B BT), 3 are tool-only (E ET PY TT). The saving is mainly reuse on a repeated head and on docs or evidence commits, less so skipped suites.
- The engine suite runs on most changes because its tests read web, backend, iOS and tool files.
- No full run of the skipped suites was done on those heads, so "nothing missed" is checked against the dependency paths only.
- Upload replays, FP sweeps and the iOS suite are not commands in the map (live backend, QA account, FP drive, xcodebuild): the brief names them.
- Commands were not executed from the map in schuco.
