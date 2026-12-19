# Log review 15/12 – 19/12 (+0700), skill-fix-1219

Created by Andy. Source: the schuco lead master's evidence in its brief (schuco docs/briefs/2026-12-19-skill-fix-1219.md),
schuco docs/DECISIONS.md ("accepted by hand") and the zalo-new.sh output format. What the 16/12 review (log-review-2026-12-16.md)
already fixed is not redone. Each test named below is in tests/run.sh and was red before its fix.

| # | incident (date, where) | fix | test (tests/run.sh) |
|---|---|---|---|
| 1 | Deploy from a branch not on main (ota-404 18–19/12, ring-split-reason 19/12): a later deploy from main would drop the fix | done-check fetches origin and FAILs "`<h8>` is not on origin/<main>: land it … before done and before any deploy"; no origin/main\|master → FAIL; no origin remote → a note only. The launch prompt (open-session.sh) and ref/sessions.md §open say: land on main (rebase, fast-forward, push, never --force) before any deploy | "done-check: a done commit not on origin/main fails", "landed on local main but not pushed fails", "landed and pushed → ok", launch-prompt test "Commit xong thì push ngay … land lên main trước … không bao giờ --force" |
| 2 | Commits on the main checkout left unpushed (next-work-2, tuan-10-readiness, dw70-nojoint-rea, 19/12): master's board-commit FAILed "unpushed commits not made by master" | the launch prompt says "commit xong thì push ngay"; done-check's origin check (row 1) also FAILs an unpushed done commit | "done-check: landed on local main but not pushed fails (19/12)", launch-prompt test |
| 3a | done-check counted other sessions' interleaved commits and docs/review-runner/cost-log.jsonl as "outside Files" (5 hand accepts) | commits tagged for another item are not scope: `TICKET-1 x:` as before, and `item: …` / `item review N` only when that item has a brief in `--briefs` (so `follow-up: …` stays the session's); `MASTER_SCOPE_IGNORE` (default `cost-log.jsonl`) is never scope | "another item's commits are not scope", "the review cost log is not scope", "\"follow-up: …\" (no such brief) counts as the item's" |
| 3b | done-check picked dw70-orientation.run5.review.md while run6 was the real last review → "changed after the review" | the review is the highest run number, then the job stamp, not the file time | "the highest run number is the review" |
| 3c | "evidence missing: numbers.json" for "evidence: `<dir>/fp-compare.md`, numbers.json" | a bare name after a comma is looked up in the previous part's folder, never a same-named top file | "a bare name after a comma is in the previous path's folder", "a bare name after a path is that folder's, not a same-named top file" |
| 3d | engine-ts/test/editor/x flagged against `engine-ts/test/editor-*.test.ts` (a brief mistake, hard to see) | the FAIL line names the closest glob: "outside the brief's Files: f (closest glob: g)" | "a file outside the globs names the closest glob" |
| 4a | Disk full 19/12 (ENOSPC, dw70-p0714 blocked): 17 landed worktrees kept only for ignored build output | worktree-done.sh default disposables + dist-demo, .wrangler, fitting-pictures, fp-pictures, viewer3d (the loss checks are unchanged: tracked or unpushed work still refuses) | "worktree-done: dist-demo / .wrangler / … are disposable" |
| 4b | nobody saw the disk fill up | watch.sh: one `DISK <n> GB free on <path>` event when free space on $TMPDIR's or a repo's volume drops under `MASTER_DISK_MIN_GB` (10), once per crossing, re-armed only 2 GB over the floor; ref/watch.md §DISK: master runs `worktree-done.sh --sweep` per repo, then tells Andy one line (GB before/after, biggest folders, ended sessions' scratchpads) | "free disk under the floor → one DISK line", "DISK once per crossing", "back over the floor, then under again → DISK again" |
| 4c | 2 × 3.9 GB Xcode DerivedData in ended sessions' scratchpads (15/12) | decision, ref/sessions.md §close: the session deletes its own scratchpad DerivedData before done and says so in the done file; master's §DISK clears ended sessions'. heavy.sh is not changed: forcing -derivedDataPath elsewhere would rebuild from zero for projects whose scripts pass their own path, and a central cache would still grow with nobody owning it | docs only (paths checked by the skill-path test) |
| 5 | Ledger intake took 4–5 long commands a message; one new day file got `{}` for questions/requirements and broke the gate | new `ledger-add.sh` (profile keys `Ledger Andy file`, `Ledger Andy day file`, `Ledger client day file`, `Ledger Andy key`, `Ledger gate`; ref/scripts.md §ledger-add): Andy line in time order under its header, day file with `[]`, gate, `h` read back, one line; never invents a time (`--andy -` needs exactly one person's message in the transcript holding the non-empty text; relayed session messages and task events do not count); every check runs before the first write; duplicates refused | 16 "ledger-add: …" tests (new day shape, time order, duplicate key, bad time, no time without a transcript, transcript time, text not in the transcript, client day file, `{}` → `[]`, non-list refused, red gate, line break refused, empty text, two matching messages, a relayed quote, a bad day file leaves andy.md untouched) |
| 6 | Watch woken by our own Zalo 👍 ("CHANNEL 2 new: reaction … Phạm Hoài Anh 👍") | watch.sh `--channel-self RE` drops our own sends and reactions (profile key `Channel self`); blank / "0 new" lines dropped; Andy's own account is a different sender and still wakes. New `channel-like.sh <repo> <ids>` runs the profile's `Like command` | "our own reactions and sends never wake", "a client message still wakes, without our line", 4 "channel-like: …" tests |
| 7 | Live QA login decided by master 19/12 (Andy 16:47:27 "tôi giao bạn toàn quyền", Cách 1) | ref/sessions.md §open + SKILL.md brief line: a profile may name `QA key file:` (path only); briefs quote it; the session may sign in on the live site with that QA account only, never prints the key, may refuse; master never reroutes a refused step to another session and asks Andy instead | docs only |
| 8 | master-agent changed since the 02/12 compare | see below | "watch prompt: the folder-trust dialog → PROMPT", "… as screen 4.00 draws it", "the held-message dialog (Deny / Deliver) → PROMPT", "the dialog words inside tool output → no PROMPT", "a quoted Deny/Deliver above an idle input box → no PROMPT", "the numbered folder-trust dialog → PROMPT" |

## master-agent (github.com/trmquang93/master-agent) since 02/12

Commits #3–#34 and the 17/12 README note ("no longer maintained"). Credit for what was taken: adapted from master-agent, MIT © 2026 Quang Tran Minh.

Taken:
- **#27 dialog detection.** A worker can sit at the folder-trust dialog ("No, exit" / "Yes, I trust this folder"; Enter picks "No, exit" and the session dies) or at a held cross-session message ("Deny" / "Deliver") with no "1. Yes" menu. watch.sh's PROMPT check now sees both. They count only as two option lines in a row (numbered or not) with no idle input box below, so quoted output stays quiet. Stability: a session stuck there was invisible to master.

Left:
- #5 hooks refactor: large, and session-guard already covers the safety hooks.
- #6 USER_MSG relay: sessions run in detached screens and Andy rarely types into them.
- #14 Away mode: the 5-minute rule (SKILL.md) already covers it.
- #15/#16 brief inlined in the launch prompt: done-check needs the brief file's `Files:` line, and a file costs fewer prompt tokens.
- #17 docs plans: we keep the plan in the profile's plan file.
- #19/#25 CLI master: already ours (`master` script, start-master.sh).
- #20 sweep without a remote: done-check and worktree-done already note "no origin remote".
- #24 CLAUDE_CONFIG_DIR transcript lookup: no script here reads ~/.claude/projects (ledger-add takes the transcript path as `--transcript`).
- #21–#23, #26, #28–#32, #34 tmux / native / termweb workers: a different architecture (we use screen + iTerm).
- #33 PR lane: we land on main, no PRs.

Proposed, not done: a watch.sh event when the iTerm it2 agent hooks come back into ~/.claude/settings.json (19/12 they froze iTerm
and the suite's settings check failed; master removed them by hand). The suite's check already fails on them; a live event is a
master decision.

## Review

An Opus subagent reviewed the diff (the schuco review runner reviews only the schuco repo). Fixed from it: the hyphenated-prefix
rule needs the other item's brief; ledger-add refuses an empty text, several matching messages and relayed quotes, and checks
everything before its first write; a bare evidence name never falls back to a top file; DISK re-arms 2 GB over the floor; the
numbered trust dialog; done-check's fetch runs with ssh BatchMode and no stdin. Kept: the new disposable names are defaults for
every project as the brief asks (they are removed only when git-ignored, and the loss checks are unchanged).
