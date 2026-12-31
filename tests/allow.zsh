# Created by Andy
# allow.sh: a permit is written for the folder session-guard.py reads, never for a name no folder has (sourced by tests/run.sh).
# 31/12: `allow.sh land frozen-tab-saves` said yes, the session worked in local-save-full, its push was refused.
(( $+functions[sgc] )) || sgc() { python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' "$1" "$2" | $skill/session-guard.sh; }   # run alone
aw=$tmp/allow-names; mkdir -p $aw/schuco-wt/{local-save-full,deploy-20,open-loading,skill-1} $aw/reg $aw/permits
aw_s() { print -r -- "{\"pid\":$1,\"name\":\"$2\",\"cwd\":\"$3\"}" > $aw/reg/$1.json; }   # pid, name, cwd
aw_s $$ frozen-tab-saves $aw/schuco-wt/local-save-full/web
aw_s 1 schuco-lead $aw/schuco
aw_r() { out=$(MASTER_ALLOW_DIR=$aw/permits MASTER_ALLOW_WT=$aw/schuco-wt MASTER_TIDY_SESSIONS=$aw/reg $skill/allow.sh "$@" 2>&1); rc=$?; }
aw_g() { MASTER_ALLOW_DIR=$aw/permits sgc $aw/schuco-wt/$1 "$2"; }
aw_db='npx wrangler d1 migrations apply x --remote'
aw_r land open-loading; check "allow names: a folder's own name opens as before" '[ $rc = 0 ] && [ "$out" = "lander: open-loading" ] && [ "$(<$aw/permits/lander)" = open-loading ]'
aw_r land --clear
aw_r land frozen-tab-saves; check "allow names: a session's name opens for the folder it works in, and says so" '[ $rc = 0 ] && [ "$(<$aw/permits/lander)" = local-save-full ] && [[ $out == "lander: local-save-full"*frozen-tab-saves* ]]'
check "allow names: … and that session may push to main" '[ -z "$(aw_g local-save-full "git push origin HEAD:main")" ]'
aw_r land frozen-tab-saves; check "allow names: the same item again is no second lander" '[ $rc = 0 ]'
aw_r land local-save-full; check "allow names: … under its folder's name neither" '[ $rc = 0 ]'
aw_r land deploy-20; check "allow names: another one is still refused" '[ $rc = 1 ] && [[ $out == "FAILED local-save-full is the lander"* ]] && [ "$(<$aw/permits/lander)" = local-save-full ]'
aw_r land --clear
aw_r land open-loding; check "allow names: a name nobody has opens nothing and names the near one" '[ $rc = 1 ] && [[ $out == FAILED*open-loading* ]] && [ ! -e $aw/permits/lander ]'
aw_r land zzz; check "allow names: … with nothing near it lists the folders and who works there" '[ $rc = 1 ] && [[ $out == FAILED*deploy-20*"local-save-full (frozen-tab-saves)"* ]]'
aw_r land schuco-lead; check "allow names: a session outside the worktrees gets no permit" '[ $rc = 1 ] && [[ $out == FAILED* ]] && [ ! -e $aw/permits/lander ]'
# the registry keeps files of sessions that died: their name must not decide
sleep 0 & aw_dead=$!; wait $aw_dead; aw_s $aw_dead gone $aw/schuco-wt/deploy-20
aw_r land gone; check "allow names: a dead session's name opens nothing" '[ $rc = 1 ] && [ ! -e $aw/permits/lander ]'
# a folder and a live session of the same name that works elsewhere: the guard reads where the session is
aw_s 1 skill-1 $aw/schuco-wt/deploy-20
aw_r land skill-1; check "allow names: a folder and a session elsewhere under one name: refused with both, not guessed" '[ $rc = 1 ] && [[ $out == FAILED*skill-1*deploy-20* ]] && [ ! -e $aw/permits/lander ]'
# the permit for the database reads the folder too
aw_r db-write frozen-tab-saves 60 "deploy brief"; check "allow names: db-write opens for the folder" '[ $rc = 0 ] && [ -e $aw/permits/db-write.local-save-full ] && [ -z "$(aw_g local-save-full $aw_db)" ]'
aw_r db-write nobody 60 "deploy brief"; check "allow names: db-write for a name nobody has fails" '[ $rc = 1 ] && [ ! -e $aw/permits/db-write.nobody ]'
aw_r db-write frozen-tab-saves --clear; check "allow names: db-write --clear closes it under the session's name" '[ $rc = 0 ] && [ ! -e $aw/permits/db-write.local-save-full ]'
print "9999999999 x" > $aw/permits/db-write.removed; aw_r db-write removed --clear; check "allow names: a permit whose folder is gone can still be closed" '[ $rc = 0 ] && [ ! -e $aw/permits/db-write.removed ]'
print "9999999999 x" > $aw/permits/db-write.deploy-20; aw_r db-write deploy-2 --clear; check "allow names: --clear for a wrong name says that a permit is still open" '[ $rc = 1 ] && [[ $out == FAILED*deploy-20* ]] && [ -e $aw/permits/db-write.deploy-20 ]'
# the session moved on: its name closes the permit it was given, never the one of the folder it is in now
aw_r db-write frozen-tab-saves 60 "deploy brief"; aw_s $$ frozen-tab-saves $aw/schuco-wt/open-loading; print "9999999999 x" > $aw/permits/db-write.open-loading
aw_r db-write frozen-tab-saves --clear; check "allow names: --clear by a session's name closes the permit that was opened for it, though it moved" '[ $rc = 0 ] && [ ! -e $aw/permits/db-write.local-save-full ] && [ -e $aw/permits/db-write.open-loading ]'
aw_r db-write open-loading --clear; aw_r db-write open-loading 60 "deploy brief"; aw_r list
check "allow names: the list shows the reason alone" '[[ $out == *"db-write open-loading: "*"min left, deploy brief" ]]'
aw_r db-write open-loading --clear; print -l "9999999999 x" other-session > $aw/permits/db-write.open-loading
aw_r db-write frozen-tab-saves --clear; check "allow names: … and never one that was opened for another session" '[ $rc = 1 ] && [[ $out == FAILED*open-loading* ]] && [ -e $aw/permits/db-write.open-loading ]'
# 31/12: `land <item> --clear` ignored --clear and opened the permit again
aw_s $$ frozen-tab-saves $aw/schuco-wt/local-save-full
aw_r land open-loading; aw_r land open-loading --clear
check "allow land --clear: under the lander's name it closes" '[ $rc = 0 ] && [ "$out" = "lander: nobody" ] && [ ! -e $aw/permits/lander ]'
check "allow land --clear: … and that session may no longer push to main" '[ -n "$(aw_g open-loading "git push origin HEAD:main")" ]'
aw_r land frozen-tab-saves; aw_r land frozen-tab-saves --clear
check "allow land --clear: the session's name closes the permit of its folder" '[ $rc = 0 ] && [ ! -e $aw/permits/lander ]'
aw_r land open-loading; aw_r land deploy-20 --clear
check "allow land --clear: somebody else is the lander: fails, says who, stays open" '[ $rc = 1 ] && [[ $out == FAILED*open-loading*deploy-20* ]] && [ "$(<$aw/permits/lander)" = open-loading ]'
aw_r land nobody-here --clear
check "allow land --clear: a name nobody has fails and leaves the lander" '[ $rc = 1 ] && [[ $out == FAILED*open-loading* ]] && [ "$(<$aw/permits/lander)" = open-loading ]'
print removed > $aw/permits/lander; aw_r land removed --clear
check "allow land --clear: a lander whose folder is gone can still be closed" '[ $rc = 0 ] && [ ! -e $aw/permits/lander ]'
aw_r land open-loading --clear; check "allow land --clear: nobody is the lander: says so, no failure" '[ $rc = 0 ] && [ "$out" = "lander: nobody" ]'
# an argument it does not know changes nothing
aw_r land open-loading --close; check "allow: land with an unknown extra argument fails and opens nothing" '[ $rc = 2 ] && [[ $out == *"--close"* ]] && [ ! -e $aw/permits/lander ]'
aw_r land open-loading; aw_r land --clear open-loading; check "allow: land --clear with a name behind it fails and closes nothing" '[ $rc = 2 ] && [ -e $aw/permits/lander ]'
aw_r land open-loading --clear now; check "allow: a word after land <item> --clear fails too" '[ $rc = 2 ] && [ -e $aw/permits/lander ]'
aw_r land --clear
aw_r db-write deploy-20 60 deploy brief; check "allow: db-write with a reason that is not quoted fails and opens nothing" '[ $rc = 2 ] && [[ $out == *"brief"* ]] && [[ "$(<$aw/permits/db-write.deploy-20)" == "9999999999 x"* ]]'
aw_r db-write deploy-20 --clear now; check "allow: db-write --clear with a word behind it fails and closes nothing" '[ $rc = 2 ] && [ -e $aw/permits/db-write.deploy-20 ]'
aw_r list all; check "allow: list with an argument fails" '[ $rc = 2 ]'
