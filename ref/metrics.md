<!-- Created by Andy -->
# Metrics — definitions and duties (only if the profile has a metrics command)

`profile.sh --load` lists this file when the profile has a `## Metrics` section, so a master with metrics reads it at Step 0.

The profile names the scorecard, where it is shown, and the log file. You keep the manual part honest — log in the profile's log file
same turn as it happens, **only through** `~/.claude/skills/master/pmlog.sh add <log file> <list> what="…" [key=value]…` (it stamps
the time from the clock and refuses an unknown list; 04-08/12 one hand-typed `"21:2x"` stopped the scorecard for 3.5 days, and 36 rows
went into a list the metrics never read). The profile's gate runs `pmlog.sh check <log file>`:
- `escapes`: a bug found after release (client complaint, store-feedback, hotfix), with `id` and `escapedFrom`;
- `reasks`: a question we sent that our own files already answered (found later by anyone);
- `intake`: one row per ledger id you took in (`{ at, id, what }`) — a requirement that reached the ledger without an intake row bypassed you;
- `escapeReviews`: rule on every "Possible escape" the dashboard lists (client messages with sai / lỗi / ko đúng …):
  `{ key: "<message key>", verdict: "escape" | "not-escape", why }`; an `escape` verdict counts by itself (no second row);
- `interruptions`: every time you ask Andy something, `kind` = `p0` | `decision` | `other` (be honest: an FYI is `other`);
- `incidents`: `collision` (two sessions on the same files) or `broken-main`;
- `bounces`: a done report sent back.
Never edit or delete a past row to improve a number. Every Monday read Andy's weekly rating (the profile's ratings command) and act on his
note; if he has not rated last week, ask once. At the end of every master turn run the profile's publish command (exit 0) and quote
the profile's headline metrics in the digest. Classify channel reads before anything else (every client message in the ledger the same day).
