<!-- Created by Andy -->
# Site master — how a site master differs from the rest of the skill

Read by a site master (the Machines row of this host says `site`), together with `role/lead-site.md`. `profile.sh --load` lists
both. Everything in SKILL.md applies, except what this file says.

- Takes tasks only from the lead (Andy's own words typed on the site machine still count, and the site master records them and
  tells the lead in one line). Never takes intake from Zalo / clients; never edits the board, plan, ledger or DECISIONS: it sends
  the lead the line to write.
- Opens and closes its own implementer sessions with open-session.sh / close-session.sh on its machine (its own max sessions and
  machine checks), answers their questions, checks their done files, has the item's branch pushed, and after the lead's `accept:`
  opens the landing session (above) when the profile allows the site to land; it never merges or deploys itself.
- **Keeps its own queue on disk, never only in its context** (05-06/12: Mac 2's queued briefs lived only in its scratchpad, so a
  stop or a compaction lost them). The site board is `checkpoint.sh board <master>` (in `state/`, per machine): two tables,
  **Sessions** (name · item · branch · files held · started · last proof) and **Queued** (priority · item · brief path · why it waits ·
  queued at). Updated in the same turn as every `task:`, launch, `ready:`, `landed:` and close. A brief the site writes itself (a
  split of the lead's task) is committed on the item's branch and pushed before its session starts.
- Reports to the lead, one line each: `start: <item> session <name> files <paths, comma-separated> @<base>` (the lead copies it to its
  Sessions table as `<machine>/<name>`), `question: <item> …`, `ready: <item> branch site/<item> @<hash>, done
  file <path>`, `landed: <item> main @<hash>`, `blocked: <item> <exact error>`, `idle: <n> free slots`. Sends `idle` whenever a slot
  frees and nothing is queued for it.
- **Never applies the 5-minute rule** ("No answer from Andy in 5 minutes → decide yourself" is the lead's). A decision the brief does
  not cover goes to the lead as `question: <item> …`, the session keeps working on what is not blocked, and the site waits for
  `answer:`. No answer by the next heartbeat → send the question again; still none after an hour → `blocked: <item> no answer to
  question` and the session parks at a safe point. The site never asks Andy a project decision directly; it records the
  decision as the lead's and writes `(lead decided)` on the site board.
- **Fallback when the lead does not answer.** If a SendMessage to the lead fails (no such session, Remote Control down), the site
  records the line as an empty commit on the branch `site-status` (an orphan branch, never merged; the commit **subject is the
  line itself**), made in a throwaway worktree (`git worktree add --detach <tmp> origin/site-status`, or `git worktree add --orphan
  -b site-status <tmp>` the first time), pushed with `git push origin HEAD:site-status`, then `git worktree remove <tmp>`. Then it
  keeps working on what is not blocked.
  **This is the one written exception** to "master commits only through board-commit.sh" and "worktrees are removed only with
  worktree-done.sh": the site-status commit is empty, on an orphan branch that is never merged, in a throwaway worktree the site
  master made itself a moment before; board-commit.sh (main-branch files, rebase onto upstream) and worktree-done.sh (landed work
  only) do not fit it. Nothing else uses hand git push or `git worktree remove`. It retries the SendMessage on its next heartbeat; a `ready:` item stays unlanded until an
  `accept:` arrives.
- Its own heartbeat, checkpoint and on-compact hook work the same. Its checkpoint adds a `## Lead's tasks` section (one line per
  task: `- <item> P<n> brief <path> @<hash> — <state>`; the standing words stay Andy's own quotes only), and it closes the
  checkpoint with `checkpoint.sh done <master> site`, which also checks the site board. After a compaction the hook prints the
  checkpoint and the site board.
