# Created by Andy
# session-guard: saved projects of the live database read without leaving out project 9f666de8 (sourced by tests/run.sh).
(( $+functions[sgc] )) || sgc() { python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' "$1" "$2" | $skill/session-guard.sh; }   # run alone
gv=$tmp/guard-saved; gvw=$gv/schuco-wt/it; gvs=$gv/state; gvl=$gvs/guard-watch.log
mkdir -p $gvw/{docs/evidence/x,tools/web-deploy} $gvs; touch $gvw/.git
gv_g() { MASTER_STATE_DIR=$gvs MASTER_ALLOW_DIR=$gv/permits sgc "$gvw" "$1"; }
gv_deny() { out=$(gv_g "$1"); check "guard saved: refused: $1" '[[ $out == *"\"deny\""*saved-projects.mjs* && $out != *MASTER_WHY* ]]'; }
gv_pass() { out=$(gv_g "$1"); check "guard saved: passes: $1" '[ -z "$out" ]'; }
gv_d='npx wrangler d1 execute fenestra-db --remote --json --command'
gv_30="zsh docs/evidence/x/deploy.sh backend d1 execute fenestra-db --remote --command \"SELECT id,json FROM projects WHERE deleted_at IS NULL AND dealer_id='dlr_x'\" --json > /tmp/a.json"
out=$(gv_g "$gv_30"); check "guard saved: watches first" '[ -z "$out" ] && grep -q "	saved-projects	observe	would-stop	" $gvl'
MASTER_STATE_DIR=$gvs python3 -I $skill/guard_watch.py enforce saved-projects >/dev/null
gv_deny "$gv_30"
gv_deny "$gv_d \"SELECT p.json FROM users u JOIN projects p ON p.owner_user_id = u.id\""
gv_deny "$gv_d 'SELECT * FROM projects'"
gv_deny "npx wrangler d1 export fenestra-db --remote --output /tmp/all.sql"
print -r -- "$gv_d \"SELECT id, json FROM projects WHERE deleted_at IS NULL\" > \$s/rest.json" > $gvw/docs/evidence/x/rest.sh
print -r -- 'run(["d1", "execute", "db", "--remote", "--command", "select json from projects"]);' > $gvw/docs/evidence/x/argv.mjs
print -r -- "$gv_d \"SELECT json FROM projects\"" > $gvw/tools/web-deploy/saved-projects.mjs
gv_deny "zsh docs/evidence/x/rest.sh"
gv_deny "cd docs/evidence && zsh x/rest.sh"
gv_deny "node docs/evidence/x/argv.mjs"
gv_pass "node tools/web-deploy/saved-projects.mjs"
gv_pass "$gv_d \"SELECT id, json FROM projects WHERE deleted_at IS NULL AND id NOT LIKE '9f666de8%'\""
gv_pass "$gv_d \"SELECT json FROM projects WHERE id = 'abc'\""
gv_pass "$gv_d \"SELECT count(*) FROM projects\""
gv_pass "$gv_d \"SELECT id, updated_at FROM projects WHERE dealer_id='dlr_x'\""
gv_pass "$gv_d \"SELECT json FROM sheets\""
gv_pass "npx wrangler d1 execute db --local --command \"SELECT json FROM projects\""
gv_pass "grep -n 'SELECT json FROM projects' docs/a.md"
gv_pass "$gv_d \"SELECT dealer_id, COUNT(*) n, SUM(json LIKE '%eds%') e, json_array_length(json,'\$.positions') p FROM projects GROUP BY dealer_id\""
gv_deny "$gv_d \"SELECT json_extract(json,'\$.positions') p FROM projects WHERE deleted_at IS NULL\""
mkdir -p $gvw/engine-ts/test; cp $gvw/docs/evidence/x/rest.sh $gvw/engine-ts/test/saved-projects-guard.test.ts; cp $gvw/docs/evidence/x/rest.sh $gvw/engine-ts/test/zz-live.test.ts
gv_pass "cd engine-ts && npx vitest run test/saved-projects-guard.test.ts"
gv_deny "cd engine-ts && npx vitest run test/zz-live.test.ts"
