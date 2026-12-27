<!-- Created by Andy -->
# Log review 27/12: master's hand steps

Measured in one master's transcript, 27/12 00:00-08:06: 152 Bash calls, 60 session messages, 15 watch wakes.

| Done by hand | Times | Now |
|---|---|---|
| mask the chat archive | 39 | the project's read script and gate run the mask themselves |
| edit the board with a Python heredoc | 22 | `board-row.sh` |
| restart the watch | 25 | `watch.sh --ack` |
| read the weekly usage | 19 | `usage.sh` |
| remove worktree links | 15 | `item-close.sh` |
| count saved positions | 15 | one project command, named in its profile |
| make a worktree | 12 | `item-open.sh` |

One command was refused by Claude Code's removal check (`rm -f $W/$l`); three helper scripts lived only in a session's scratchpad.

## Compared with master-agent-app (github.com/trmquang93/master-agent-app)

Read as text only, nothing installed or run. Ideas adapted from master-agent-app, MIT © Quang Tran Minh.

Taken:
- secrets are looked for before a commit (`board-commit.sh`, `secret-scan.py`);
- a red gate runs each failing test once alone (`gates.sh`).

Left:
- the window app, its phone app and hub: another person's program that can type into sessions running without permission prompts;
- pull-request tracking: we land on main;
- notes budget and quoted rules: `checkpoint.sh` has both;
- master guard: no incident in our log.
