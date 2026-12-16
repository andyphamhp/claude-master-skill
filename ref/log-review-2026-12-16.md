# Log review 15/12 10:40 – 16/12 (+0700), master-logs (I-247)

Scope: every master and implementer session on this Mac since 480c2aa (2026-12-15 10:40 +0700), all four projects (iTek, Ultra, schuco, InBinhLuan = IBL).
- Master transcripts: iTek 496afe49 (itek-lead), Ultra bfcea032, schuco 9f85d9a2, IBL b4e7a8fd, in `~/.claude/projects/-Users-andypham-Workplace-<proj>/`.
- Implementer transcripts: ~110 sessions in the same folders, plus done and review files in each project's briefs folder.
- Watch exits come from `/private/tmp/claude-501/<proj>/<session>/tasks/*.output`.
- Counts: greps over flattened logs (one line per tool call, result or system event). Each row's `how often` cell names its pattern.
- No secrets, client names, people's names or message content are copied here. Times are +0700 unless they end in Z.

"Fixed" names the script changed in the master-logs commit. "Left" says why it was not changed.

## Master side

| date | project | what happened | how often (source of count) | cost | source | status |
|---|---|---|---|---|---|---|
| 15–16/12 | all | `done-check.sh` "outside the brief's Files" lists the master's own board files (COORDINATION/DECISIONS/LEDGER…, cost-log) and other sessions' commits inside the base range | 57 FAIL lines; worst runs 22/38/59/19 problems (`grep -c 'FAIL\|problem'` per run) | 5–10 min a run sorting noise | itek 15/12 11:03Z, 16/12 03:00Z; ibl 15/12 06:23Z | fixed: done-check counts only the item's own commits (Master: and other items' commits excluded) |
| 15–16/12 | iTek, schuco, IBL | `done-check.sh <s>` without `--base` after landing: "no change against main… pass --base"; master builds the base by hand | 4 FAILs; 18 calls with a hand-built base (`grep done-check \| grep 'git log\|~1\|merge-base'`) | 1–3 min a run | itek 15/12 03:40Z; ibl android-usage-2 08:10Z | fixed: done-check finds a landed item's base itself |
| 15–16/12 | iTek | done-check reads non-review files as reviews ("review tsconfig.tsbuildinfo is not verdict ok"); `head: Error reading docs` noise | 5 tsbuildinfo + 8 other paths (`grep 'is not verdict ok'`) | bounce + hand check | itek-preview16 16/12 03:05Z | fixed: review lookup by array with `(N.om[1])`, files only |
| 15–16/12 | iTek, schuco | done-check "evidence missing" when one evidence line names several files joined by commas | ~12 (done-check outputs) | 2–5 min each | itek 15/12 06:16Z; schuco lock-keeper | fixed: whole path first, then each comma-split part |
| 15/12 | IBL | done-check fails a doc-only item for having no review | 3 bounces ("Add an evidence…/review" master messages) | 2–4 min each | ibl 15/12 08:10Z, 08:17Z, 13:00 | fixed: missing review fails only when a non-doc file changed |
| 15–16/12 | iTek, schuco, IBL | `worktree-done.sh` refuses on regenerable ignored files (tools/release/.work, xcuserdata); git folds them into a parent dir name so they never matched the list | 11 refusals; 7 hand `rm -rf …release/.work` (`grep 'rm -rf.*release/.work'`) | 1–2 min each, 5 min once | itek 15/12 04:16Z; schuco deploy-48…52 | fixed: `.work`, `xcuserdata` added; `--ignored=matching --untracked-files=all` |
| 15/12 | iTek | `board-commit.sh` "add: pathspec did not match" for a deleted or not-yet-created brief | 3 (itek 04:39Z ×2, 13:56Z) | ~2 min each, plain git commit by hand | itek 496afe49 04:39Z | fixed: deleted path committed as deleted; missing path skipped and named |
| 15/12 | IBL | board-commit "commit: husky - DEPRECATED" pre-commit hook; every later call carried `HUSKY=0` | 3 fails in 26 s; 7 calls with `HUSKY=0` | ~1 min + permanent prefix | ibl 15/12 07:49:34–07:50:00Z | fixed: board-commit sets `HUSKY=0` |
| 15/12 | schuco | board-commit "pull: Cannot rebase onto multiple branches" (race with a parallel pull) | 1 | bounce | schuco 15/12 15:53Z | fixed (cheap, same retry path): treated like the lock error and retried |
| 16/12 | schuco | board-commit "push: main holds unpushed commits not made by master" | 3 FAILs, 4 hand `git push` | 2–5 min each | schuco 16/12 03:11Z, 04:52Z, 05:23Z | left: policy, master never pushes another session's work |
| 15/12 | IBL | board-commit rebase conflict in a board file also edited by an implementer | 1 | ~2 min | ibl 15/12 07:50Z | left: 1 occurrence |
| 15/12 | schuco | board-commit "add: paths are ignored by .gitignore" | 1 | bounce | schuco 15/12 09:40Z | left: 1 occurrence |
| 15–16/12 | all | `watch.sh` exits on events that need no action (COMMIT-only, TICK, empty CHANNEL); master rebaselines and restarts | starts/rebaselines: itek 89/78, schuco 37/29, ibl 62/52, ultra 14/6; no-action exits itek 29, schuco 6, ibl 10 (first event line of each task output) | ~2 tool turns a cycle, ~400 calls in all | itek 15/12 03:41Z–04:16Z (7 restarts in 35 min) | left: which events wake the master is a design choice with 3 masters live; raised to master |
| 15–16/12 | iTek, schuco | duplicate watch start returns `ALREADY <pid>` exit 1 | 4 (`grep -c '^ALREADY'`) | bounce | itek 13:07, 16/12 10:01 | left: part of the watch design question above |
| 15–16/12 | iTek, schuco, IBL | watch re-reports events already handled | 9 (`grep -aiE 'already (handled\|seen…)'` on master text) | bounce each | itek 15/12 03:4xZ | left: part of the watch design question |
| 15–16/12 | Ultra | `--repo` watch tasks died without an event | 5 killed, 1 exit 144 | unknown | ultra task outputs 15/12 | left: cause unknown, no reproduction |
| 15–16/12 | schuco | cost-log.jsonl dirty, so done-check / worktree-done refuse; master restores it by hand | 10 hand restores (`grep 'checkout -- .*cost-log'`) | bounce each | schuco 16/12 03:11Z | left: review.sh that writes it lives in the project repo (out of scope) |
| 15/12 | iTek, schuco | checkpoint "waiting for Andy needs his words" refused an edit | 2 (`grep -c 'needs his words'`) | ~1 min each | schuco 15/12 17:28:32Z | left: works as designed |
| 15/12 | IBL | wrong args to open-session printed its usage | 3 | bounce | ibl 15/12 | left: usage is the right answer |
| 15/12 | all | Andy renamed every master by hand | 4 `/rename` + 3 questions | ~1 min each | itek 04:05Z, ultra 04:07Z, schuco 04:08Z, ibl 04:11Z | already fixed by 480c2aa |
| 15/12 | all | Andy corrected the master's pace (too eager ×4, too passive ×1) | 5 (Andy's own lines) | bounce each | itek 05:52Z, schuco 06:28Z, ultra 05:37Z, ibl 06:20Z, 11:34Z | left: per-project judgement, no script fix |
| 15–16/12 | all | compactions; 2 `/master` re-runs after one | 14 master compactions (`grep -c compact_boundary`) | ~1 min re-read | schuco 15/12 13:17Z | left: no failure traced to it |

## Implementer side

| date | project | what happened | how often (source of count) | cost | source | status |
|---|---|---|---|---|---|---|
| 15–16/12 | all | brief path in the launch prompt is relative; launcher cds into a sub-repo first, so the first Read fails | 22 in 22 sessions (`ERR [Read].*briefs/.*File does not exist`) | 0.1–0.5 min each | uc-494 16/12; state/launch-*.sh | fixed: open-session makes the brief path absolute |
| 15–16/12 | all | default `node` (node@16) broken: `dyld … libicui18n.73.dylib`, exit 134; sessions export an nvm PATH | 34 dyld failures (26 iTek + 8 others); 744 + 25-session PATH workarounds (`nvm/versions/node`) | 1–3 min a session, then a prefix on every call | itek-lop 15/12 11:59; deploy-48 15:56:01Z | fixed: launcher falls back to the newest nvm node when `node -v` fails |
| 15–16/12 | all | launch prompt said "tối đa 2 job nặng" on a Mac with `MASTER_HEAVY_SLOTS=1` | every launch prompt (open-session.sh) | wrong expectation, sessions read heavy.sh to learn | open-session.sh prompt line | fixed: prompt prints the real slot count |
| 15–16/12 | all | `heavy: waiting for a slot` — one slot shared by all projects | 89 + 40 waits in ~42 sessions (`waiting for a slot`) | ≥188 min iTek + ~60 min others; longest 10 min | heavy.sh:88 | left: capacity limit by design (power) |
| 15–16/12 | all | sessions read heavy.sh source to learn how it works | 66 + 37 reads (`(cat\|sed -n\|head).*heavy.sh`) | ~0.3–0.5 min each | many | left: the prompt slot fix removes the main confusion |
| 15–16/12 | iTek, IBL, schuco | `rm -f $VAR/*` on an unguarded variable raised a permission prompt; master declined; in one case the done-file write in the same call was lost | 8 declined (4 iTek + 4 others, `The user doesn't want to proceed` after `rm .*\$[A-Z]+`); 23 unguarded `rm … $VAR/` in iTek | 1–1.6 min each + master interrupted; 10 PROMPT watch exits | itek-brand 15/12 05:16; stale-print-warning 16/12 04:25:32Z | fixed: session-guard denies `rm` with a bare `$VAR`, says to write `"${VAR:?}"` |
| 15–16/12 | iTek, Ultra | session-guard blocked `git worktree remove` on the session's own scratch worktree | 4 false positives (brand 05:37, fix-render 16:35, look7 11:02, indicator 16/12 04:09) | 0.5–1 min each + scratch worktrees left | itek transcripts | fixed: allowed when every target is under the scratchpad or a temp dir |
| 15/12 | schuco | a chained `commit && pull && push && worktree remove` was denied as a whole; commit and push never ran and the session didn't notice | 1 lost commit | redo + 1–2 min | eds-door-research-fp 13:23:59Z | fixed: every deny now says "Nothing in this command ran…" |
| 15/12 | iTek | session-guard blocked a heredoc writing the done file because its text said "git worktree remove" | 1 | 1 min + rewrite | itek-fix-config 15/12 15:57 | fixed: heredoc bodies stripped before matching; only real ones (terminator found, not fed to a shell, `<<` outside quotes and `$(( ))`), after review |
| 16/12 | iTek, Ultra | guard blocked no-op `pkill -f nothing` | 3 | <0.5 min | uc-490c 05:49:41Z; itek-light 07:11 | fixed (message): pkill deny names `kill $!` |
| 15–16/12 | all | review loops past 3 rounds (one item 27 runs, another 13 with verdict flip-flop) | 50 runs in 9 iTek sessions; 27+18 in schuco (`*.run<N>.review.md`) | eds-spec ~100 min; frame ~$18 | eds-spec.done.md:16; itek-frame.run*.review.md | left: review.sh is in the project repo; the 3-round rule is already in the role file, master enforces it |
| 15–16/12 | all | worktrees have no node_modules/.venv; sessions install or symlink by hand | 45 `pnpm install` + 34 `ln -s` in ~40 sessions; 9 false suite failures | 2–6 min a session | lock-keeper.done.md:29; itek-light 16/12 07:25 | left: per-project setup, belongs in each repo's worktree recipe |
| 15–16/12 | iTek | merge into main fails because review.sh keeps cost-log.jsonl dirty in the main checkout | 4 + 3 "Not possible to fast-forward" | 3–8 min a landing | itek-opts 15/12 03:41 | left: review.sh in project repo |
| 15–16/12 | all | long commands moved to the background; sessions poll with `sleep N`, harness blocks `sleep N; cmd` | 52 moved-to-bg; 11 blocked sleeps | 0.5–2 min each | itek-frame, uc-494 06:35Z | left: harness behaviour, not the skill |
| 15–16/12 | iTek | review files named off the pattern (`I-168.run3`, `round4`) → done-check "outside Files" | 4 sessions | 1 bounce + 2–5 min | itek-opts, itek-look6, itek-stage | left: role file already gives the name; 4 is below the fix line for prose |
| 15/12 | iTek | SendMessage to a stale master name ("itek-14", old coordinator name), 2 misrouted to other projects | 3 failures, 2 misroutes | 0.5–1 min each | itek-contract 03:40, itek-look6 04:00–04:07 | left: fixed upstream by 480c2aa (stable master names) |
| 15–16/12 | iTek | no PIL / ImageMagick for screenshot diffs | 9 + 16 errors in ~30 sessions | 1–3 min a session | many | left: machine tooling, not the skill |
| 15–16/12 | iTek | 4 implementers created worktrees by hand at other paths | 4 sessions (`git worktree add`) | sweep confusion | itek-fix-3d2 16/12 03:25 | left: below the fix line |
| 16/12 | iTek | heavy job hung 90 min holding the only slot (killed at the 5400 s cap); one slot held by `sleep 2400` | 1 + 1 | ~90 + 40 min of slot time | itek-indicator 16/12 03:28; heavy.sh:139 | left: 1 each; the cap worked |
| 15–16/12 | IBL, Ultra | agent type not found (defined in the parent repo, cwd is a sub-repo) | 2 | ~1 min each | uc-494 06:46:40Z | left: project setup |
| 15–16/12 | all | tool name typos (`bash`), chrome tab-group loss, Monitor input error | ~10 | small | event logs | left: harness |

## Skill internals found on the way

| date | what | how often | source | status |
|---|---|---|---|---|
| 16/12 | `close-session.sh` launcher prune never ran: `${0:A:h}` inside a function | 197 old launchers in state/ | `ls state/launch-*.sh \| wc -l` before the fix | fixed: state dir set at the top level |
| 16/12 | `tests/run.sh` inherited heavy.sh's machine vars (MASTER_HEAVY_SLOTS=1 …), 3–6 false FAILs | 6 of 397 (itek-master-names.done.md), 3 in the baseline run | itek-master-names.done.md; baseline run | fixed: run.sh unsets them |
