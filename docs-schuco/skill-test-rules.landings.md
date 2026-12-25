<!-- Created by Andy -->
# skill-test-rules: the gate map against the last 15 landings on main (25/12)

A landing = the code between two "Master:" commits. E engine suite, ET engine tsc, W web suite, WB web build (tsc), B backend suite, BT backend tsc, PY python tool suites, TT TypeScript tool tests.

| Landed | Item | Head | Files | Would run |
|---|---|---|---|---|
| 24/12 00:18 | sf136-stage3 | 6c042c43d | 4 | E W WB |
| 24/12 01:02 | s31-flyscreen-s3a | 753d80756 | 73 | E ET W WB B BT PY TT |
| 24/12 01:22 | fp-shape-flags | bdcc7ca8e | 11 | E TT |
| 24/12 01:27 | sf136-stage3 | 7fcf057d9 | 150 | none |
| 24/12 01:48 | note-ref-rename+deploy-blank-page+eds-pivot-4 | 47c1ba8ce | 40 | E W WB |
| 24/12 03:57 | sf136-stage3 | 0f495c16a | 109 | E W WB |
| 24/12 01:27 | sf136-stage3 | e48f6f846 | 4 | W B BT |
| 24/12 07:42 | eds-pivot-4-cells+account-log-minors+project- | 3a3eb32d0 | 253 | TT E ET W WB B BT PY |
| 24/12 13:58 | steel-beam-build | 05133c913 | 369 | E ET W WB B BT PY TT |
| 24/12 20:06 | no-min-width+four-leaf-door-build | 8914668a1 | 699 | E ET W WB B BT PY TT |
| 24/12 22:54 | four-leaf-finish | 24f7b7035 | 311 | E ET W WB B BT PY TT |
| 25/12 00:48 | flat-arch-pair+open-old-fp-job | 0a4319146 | 125 | E ET W WB B BT PY TT |
| 25/12 06:58 | fp-job-reader | 3a50f892b | 536 | E ET W WB B BT PY TT |
| 25/12 09:06 | eds-pivot-glass-bead | 76cc7634d | 112 | E ET W WB B BT PY TT |
| 25/12 11:35 | price-warnings | 4889caccf | 255 | E ET W WB B BT PY TT |

- 9 of 15 change the engine or fixtures: every suite runs. The saving there is reuse on a repeated head and on docs or evidence commits, not fewer suites.
- 24/12 01:27 (tools/shared-projects) runs nothing: that folder has no test.
- No suite that the map skips was found red later: searched commit subjects and briefs since 23/12 only; no full run of the skipped suites was done on those heads.
- Upload replays and FP sweeps are not commands in the map (live backend, QA account, FP drive): the brief names them.
- Commands were not executed from the map in schuco; only the globs and dependency paths were checked.
