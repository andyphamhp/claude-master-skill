<!-- Created by Andy -->
# Checkpoint and clean context — full reference

`checkpoint.sh tick` prints `checkpoint due (…) → ref/checkpoint.md` when it is time: read this file then, in that turn.

Andy 04/12: "cần có một cơ chế update memory bank, context rồi clean để tránh bị tràn context, dẫn tới việc nhầm lẫn cần tôi cấp
quyền như 5 tiếng trước, ngoài ra giúp tiết kiệm token". What went wrong (03–04/12): a compaction summary listed "prices/money to
clients wait for Andy"; Andy never said it; master froze every deploy for 5 hours on it. A summary is lossy and can invent.

## When
`~/.claude/skills/master/checkpoint.sh tick <master>` on every heartbeat prints `checkpoint due (…)` (every 6 heartbeats ≈ 2 h, or
the last checkpoint is over 2 h old, or none yet): checkpoint in that same turn. Also: right after the harness compacted this
conversation (a summary appears), before a quiet stretch (night, nothing in flight), and when Andy asks.

## 1. Update the memory bank first (the files, not the chat)
Board, plan, ledger + gate, the profile's state file (now / next / waiting), DECISIONS for every decision made since the last
checkpoint, a feedback memory for every correction Andy gave, the intake tracker (when the profile has one). Commit + push with
`board-commit.sh` (one line; a FAIL line is told to Andy). Then `worktree-done.sh --sweep <repo>` (landed worktrees) and
`~/.claude/skills/master/perf-log.sh --status`: if it says `not loaded` or the last sample is more than 10 minutes old, say so in
the digest (one line) and re-run `perf-log.sh --install`. Run `perf-report.sh 1` too; put the 2-3 key numbers (max load1, stalls,
minutes of memory pressure) in the digest.

## 2. Write the checkpoint
`checkpoint.sh path <master>` gives the file; overwrite it whole, ≤ 80 lines, these sections:
- `## In flight` — one line per session: name, machine, item, how to reach it (SendMessage name / not reachable → check git), last
  report.
- `## Queued` — item, brief path, why it waits.
- `## Waiting for Andy` — each item with Andy's own words that made it his (`DD/MM HH:MM "…"`), or `(fixed list: <which>)` when it
  is on the fixed list in "No invented limits"; an item with neither is not waiting for Andy: decide it or brief it.
- `## Andy's standing words` — every permission, limit and preference in force, ONLY as `- DD/MM HH:MM "verbatim words"` copied
  from the profile's Andy-source file (grep it; never from memory or a summary). Nothing else counts as a rule.
- `## Promises to Andy` — what master said it will do and when.
- `## Resume` — the 3–6 steps to do next, the watch command line (or the fallback cron id), the last landed / live hashes.
Then `checkpoint.sh done <master> --andy <the profile's Andy-source file>` must print `checkpoint ok`. It checks the sections, the
quote format and the length; that every standing word is in the Andy-source file word for word; and that every "Waiting for Andy"
line carries his words (`DD/MM HH:MM "…"`) or `(fixed list: …)`. A wait on someone else (Apple, the client) goes under `## Queued`
or the board's Waiting table, not here. A site master adds `## Lead's tasks` and closes with `checkpoint.sh done <master> site`
(role/site.md).

## 3. Clean the context — automatic, no one types anything
Andy 04/12: "nếu tôi không ngồi máy hoặc đang ngủ thì không gõ compact được, phải tìm cách khác". A `/compact` sent by CronCreate
arrives as plain text, so master never relies on typing. Instead:
- **Compaction threshold for master and its sessions** (review 08-12/12: master averaged ~312k tokens of context per call, about
  923M cache-read tokens over 2,553 calls, because the global `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=60` fires near ~588k on a 1M
  window). Master is started with `~/.claude/skills/master/start-master.sh <master name> [claude args]`, which runs
  `claude -n <name> --autocompact 534k --settings master-settings.json` (env `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=75`): compaction at
  about 75 % of a 534k window ≈ 400k (Andy 28/12: "nâng compact auto lên 400k đi"; it was 200k ≈ 150k). `open-session.sh` starts
  implementer sessions with a smaller window, ≈ 150k (`--autocompact 200k`,
  `session-settings.json` with the same env). Andy's global `~/.claude/settings.json` is not changed: it serves all his sessions.
  Why both: `--autocompact` sets the window absolutely and beats every settings file (documented); the percentage applies to that
  window, and a `--settings` env block ranks above the user settings that hold the global 60. If the percentage is not applied, the
  global 60 gives ~320k for master and ~120k for a session.
- SessionStart hook, matcher `compact` → `~/.claude/skills/master/on-compact.sh`: right after any compaction it prints the
  master's checkpoint into the new context (it knows the master by `state/master-pid-<name>`, written by `checkpoint.sh done` from
  `$CLAUDE_PID`; other sessions get nothing) and a "READ NOW" list: SKILL.md from its compaction mark, the role / metrics files
  `profile.sh --load` names for the session's folder, and the whole checkpoint when it had to be cut. Hook output over 10,000
  characters would be replaced by a file path and a short preview (Claude Code hooks docs), so the hook stays under that and
  lists files instead of printing them. The checkpoint must always be fresh: that is why every heartbeat ticks.

## 4. After any compaction (resume)
The harness re-attaches the master skill by itself, but only its first ~5,000 tokens (documented: 5,000 per skill, 25,000 for all
skills). **Do not call the Skill tool for master again** (it loads the whole skill a second time). Read what the hook's "READ NOW"
list names, then the checkpoint, then the 5 start reads. The
summary is NOT a source: a limit, permission or "waits for Andy" that is not in the checkpoint's standing words, the profile or the
skill's fixed list does not exist. When unsure whether Andy said something, grep the Andy-source file; not there → he did not say it.
