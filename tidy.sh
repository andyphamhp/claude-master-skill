#!/bin/zsh
# Created by Andy
# What the master's own work left behind on this Mac: report it, or remove the part that is provably ours, finished and lost by
# nothing. Only the project of --repo; other projects are neither removed nor looked into.
# usage: tidy.sh <master> --repo <repo>                     report, removes nothing (it fetches origin first)
#        tidy.sh <master> --repo <repo> --list <new file>   the report, and every path with size, whose and why in that file
#        tidy.sh <master> --repo <repo> --do                removes what the report lists as "may go"; each in state/tidy.log
#        tidy.sh <master> --repo <repo> --do --item <item>  only that item (item-close.sh): what its sessions left, its merged
#                                                            branch, its processes; a worktree that stays gives its build folders back
# Exit 0 | 1 something could not be checked (that kind is left alone) or not removed | 2 usage. The rules: top of tidy.py.
exec python3 -I ${0:A:h}/tidy.py "$@"
