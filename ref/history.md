<!-- Created by Andy -->
# Why the rules exist — dated incidents

Not rules: the rules are in SKILL.md, ref/ and role/. This file keeps the incidents behind them, so the core stays short and a
reader can still see why a rule is there. Dates are DD/MM; "review 08-12/12" is the review of the 4-day schuco master session.

## Profile and start
- 08/12: about 35 schuco worktrees each carried an old copy of the profile, Machines table included → the main checkout's
  profile wins (`profile.sh`).
- 08/12: schuco still named its lead `schuco-6e` and called nested `start_session` the default; another project still passed an
  old `local_…` id as master's address → `profile.sh --lint`.
- Review 08-12/12: after each compaction the harness re-attached the skill and master also called the Skill tool again: the skill
  was in the context twice. The harness keeps only the first ~5,000 tokens of a re-attached skill, so the old 9,054-word SKILL.md
  lost its tail anyway → the core was split, the compaction mark added, and on-compact.sh prints the rest.
- Review 08-12/12: master's context averaged ~312k tokens per call (~923M cache-read tokens over 2,553 calls) because the global
  `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=60` compacts near ~588k on a 1M window → start-master.sh / open-session.sh compact at ~150k.

## Limits and approvals
- 04/12: a made-up "money waits for Andy" (from a compaction summary) froze deploys for 5 h → "No invented limits", standing
  words only as quotes from the Andy-source file.
- 09/12: master told Mac 2 "Andy approved deletion" when he had not → an approval quotes his words.
- 09/12: a Mac 2-only app rename leaked into shared code and took four rounds to undo → scope = Andy's words.
- 09/12 (~11:5x): master told Andy that serving the client assistant on his subscription "violates terms"; it was a guess, later
  retracted, and Andy nearly moved the assistant to the DeepSeek API → legal / policy claims quote the source or say unverified.

## Verify with the source
- 09/12: a comparison used a January-2025 FP copy and missed the K0001/K0004 prices; it had reported "matched".
- Review 08-12/12: a comparison session invented 6 test sizes instead of taking them from the source.
- 09/12: G0503 was priced per metre from FP's 555,000, which is per 10 m.
- 10/12: a 9.5 / 11.5 mm sash-gap finding was reversed because the engineer had already answered on 13/11 ("Đúng là 9,5 nhé").

## Talking to Andy
- 09/12: "Đâu bản nháp đâu?" — master mentioned a draft without pasting it. "Deploy cho a Tiến là sao", "Là sao? Cần phải gửi
  tiếp cái gì nữa?" — questions that leaned on earlier lines → every message stands alone.
- 08-12/12: Andy asked "từ đêm qua đã làm gì", "xong hết chưa", "tất cả file a Tiến gửi xử lý hết chưa" again and again → since.sh
  and the intake tracker.
- 09/12 and 12/12: Andy's three ways of stopping ("Nốt công việc hiện tại rồi dừng", "tôi phải mang máy đi, dừng công việc lại",
  "Đừng làm việc. Cho tôi plan tiếp theo"); 12/12 "Bắt đầu đi" right after a context clear, a minute later "Đừng làm việc" →
  the three stop levels and the one-line "starting …" reply.

## Git and the watch
- Review 08-12/12: 29 git errors, all in master's own Bash; half were hidden inside command chains that returned success; 2 real
  rebase conflicts in append-only files (cost-log.jsonl, DECISIONS.md) → board-commit.sh, `merge=union` for append-only files.
- Review 08-12/12: ~96 master replies were "already handled in the previous turn": its own commits titled "Andy 09/12: …" passed
  the watch's `--skip '^Master'` → board-commit.sh prefixes `Master: `; `watch.sh --rebaseline`.
- 05/12: 119 master bookkeeping commits in one day → the watch skips `^Master` subjects.
- 04-08/12: publishing metrics failed 487 times in a background hook and nobody saw it for 3.5 days → watch `METRICS`.
- 08/12: Zalo went unread for 35 hours → watch `CHANNEL`.
- 10/12: a session's subagent sat 1 h on "Do you want to proceed?" while master said "đang làm" → watch `PROMPT`.

## Sessions, checks, cleanup
- 01-06/12 schuco: 7 of 8 bounces were items accepted without a re-review or re-run after their last fix; about 11 broken mains came
  from suites not run, or not run on the code that landed → done-check.sh, gates.sh.
- 03-06/12: three sessions killed other sessions' processes by name (`pkill vitest`, `pkill -f mcpbridge`, `pkill heavy.sh`) →
  session-guard.sh.
- 03/12: `git worktree remove` lost git-ignored test inputs (tools/cad-import/work/dw70) → worktree-done.sh keeps a worktree with
  non-disposable ignored files.
- 05/12: a finished research session's screen stayed alive while the next item sat QUEUED → close what is finished, same turn.
- 09-10/12: the skill's own tests left 4 real `claude -n probe-scr-…` sessions idle for 32 h in Terminal.app windows → the test
  harness stubs open / osascript / screen and kills every process it started.
- 10/12 20:16: one suite ran 9 workers on a 10-core Mac (heavy.sh's formula with one slot); load ~254, a 194 s freeze → heavy.sh
  caps workers at half the cores and lowers a caller's higher count.
- Review 08-12/12: 19 worktrees of landed items were never removed; disk down to 8 GB free → worktree-done.sh on accept and at
  every checkpoint.
- 24/11, 04/12: parallel suites pushed the load past 200 / 440 → heavy.sh slots and the xcode lock.
- Log review 15-16/12 (ref/log-review-2026-12-16.md): done-check failed 57 times against 5 passes, mostly over other sessions'
  and master's commits in the range, a landed item's base, a .tsbuildinfo read as the review, comma-joined evidence →
  done-check counts only the item's own commits and finds a landed item's base. 22 sessions got a relative brief path; 34
  dyld failures of the default node → open-session gives an absolute brief path and falls back to the newest nvm node. The
  prompt said 2 heavy jobs on a 1-slot Mac → it says the machine's number. 197 old launchers were never pruned (the sweep's
  state dir was empty) → fixed. 11 worktree-done refusals over release .work and xcuserdata → disposable. board-commit: husky
  hook ×3, a git-rm'd brief ×3 → HUSKY=0, deleted/missing paths handled. session-guard: 4 scratch worktrees and 1 heredoc
  denied by mistake, a chained commit lost, rm $VAR/* prompts declined 4 times → scratch paths allowed, heredocs skipped, bare
  $VAR in rm denied, every deny says nothing ran. Review: a heredoc fed to a shell (bash <<EOF, | sh), an unterminated one,
  `<<` in quotes or $(( )) and `..` in a scratch path got past the guard → only real heredocs are skipped, `..` is refused,
  `${D:-}` counts as bare, redirects and quoted `; rm` text are not rm arguments.
- 25/12: 393 test runs (24.1 h) and about 25 h of queue in a day, the same content tested again and no log that said for which
  project or item → related tests while working, full suites once on the landing head, gates.sh reuses a pass on the same content,
  events.log names project / item / kind and perf-report.sh shows the trend.
