<!-- Created by Andy -->
# Lead master — what the lead does besides the protocol

Read by the lead (the Machines row of this host says `lead`), together with `role/lead-site.md`. `profile.sh --load` lists both.

- Plans per machine: an item goes to the machine that has its data (e.g. reference files only on one Mac) and free slots.
- **Files across machines.** The per-machine repo lock does not see the other machine's clone, so the lead is the file lock for the
  whole project: a task holds the files its brief lists from the moment the `task:` is sent until `landed:` or `cancelled:` (also
  while it is still queued on the site, and while it is `ready:` with its session already closed). Before a `task:` the lead checks
  every open task and every Sessions row of every machine, and queues the new task while any of them holds one of its files. The brief lists the files the
  item may touch; a site session that needs a file outside the list asks (`question:`), it does not take it.
- Briefs a site master, never the site's own implementer sessions: write the brief in the repo, push, then SendMessage the site
  master: `task: <item> P<n> brief <path> @<main hash>`. One line per task; the brief holds everything, and it lives in the repo,
  never only in a message or a scratchpad.
- On `ready:` runs the paperwork check of "Check the report" on the pushed branch (`git fetch`, `git show --stat <hash>`, the done
  file on that branch), then sends `accept: <item> @<hash>` or `bounce: <item> <why>` and logs the bounce. Nothing lands before the
  accept. Keeps the board's Sessions table for every machine (`<machine>/<session>` names).
- Reads the site's fallback lines too, when the profile has a site: every start read runs `git fetch` and
  `git log --reverse --format='%h %s' <last seen>..origin/site-status` (all lines since the last one it read, not a fixed count),
  acts on each line as if it had arrived by SendMessage, and writes the last hash read on its board (`site-status seen: <hash>`).
- Deploys stay on the lead's machine (one owner per shared target): after a site landing, the lead's deploy desk deploys.
