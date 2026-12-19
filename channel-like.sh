#!/bin/zsh
# Created by Andy
# channel-like.sh — react "like" to channel messages through the profile's "Like command", one call for a batch.
# 19/12: master built the react call by hand each time (the working one was
#   node ~/Workplace/zalo/bin/zalo.mjs react --group <id> --msg <ids,comma> --icon like ); a wrong flag cost a turn.
# usage: channel-like.sh <repo> <msgId>[,<msgId>…]
#   The profile line "Like command: `<command with {ids}>`" names the command; {ids} becomes the comma list. Ids must be digits
#   only (they go into a shell command). Our own reaction comes back as a channel event: the profile's "Channel self" regex,
#   given to watch.sh as --channel-self, drops it (ref/watch.md).
# Prints one line: "liked <n> (<ids>)" (exit 0) | "FAILED <why>" (exit 2 bad input / no key; exit 1 the command failed, with its
#   last output line).
source ${0:A:h}/lib.sh
repo=$1; ids=$2
[ -d "$repo" ] && [ -n "$ids" ] || { echo "FAILED usage: channel-like.sh <repo> <msgId>[,<msgId>…]"; exit 2; }
[[ $ids =~ '^[0-9]+(,[0-9]+)*$' ]] || { echo "FAILED message ids must be digits separated by commas: $ids"; exit 2; }
prof=$(${0:A:h}/profile.sh $repo 2>/dev/null) || { echo "FAILED no master profile for $repo"; exit 2; }
cmd=$(profile_key $prof "Like command")
[[ $cmd == *'{ids}'* ]] || { echo "FAILED the profile has no \"Like command:\" line with {ids}"; exit 2; }
out=$(cd $repo && zsh -c "${cmd//\{ids\}/$ids}" 2>&1); rc=$?
n=${#${(s:,:)ids}}
[ $rc = 0 ] && { echo "liked $n ($ids)"; exit 0; }
echo "FAILED like rc=$rc: $(print -r -- "$out" | grep -E '[^[:space:]]' | tail -1)"; exit 1
