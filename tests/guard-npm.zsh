# Created by Andy
# session-guard: no npm install through a linked node_modules, and a hint when the shell's Node is not one the packages take
# (sourced by tests/run.sh). 31/12: `npm ci` in a worktree emptied the main checkout's folder behind the link; it was filled again
# with Node 20 and a gate turned red.
(( $+functions[sgc] )) || sgc() { python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' "$1" "$2" | $skill/session-guard.sh; }   # run alone
gn=$tmp/guard-npm; mkdir -p $gn/main/tool/node_modules $gn/wt/{tool/src,own/node_modules,fresh,bin} $gn/node20 $gn/node24
for d in main/tool wt/tool wt/own wt/fresh; do print '{"name":"x"}' > $gn/$d/package.json; done
ln -s $gn/main/tool/node_modules $gn/wt/tool/node_modules
print -l '#!/bin/sh' 'echo v20.18.1' > $gn/node20/node; print -l '#!/bin/sh' 'echo v24.22.3' > $gn/node24/node; chmod +x $gn/node2?/node
gn_g() { PATH=$gn/node${3:-24}:$PATH sgc $gn/wt/$1 "$2"; }   # folder, command, Node
gn_deny() { out=$(gn_g "$1" "$2"); check "guard npm: refused: ($1) $2" '[[ $out == *"\"deny\""*node_modules*link* ]]'; }
gn_pass() { out=$(gn_g "$1" "$2"); check "guard npm: passes: ($1) $2" '[ -z "$out" ]'; }
gn_deny tool "npm ci"
gn_deny tool "npm install"
gn_deny tool "npm i -D vitest"
gn_deny tool "npm --silent ci"
gn_deny tool "npm uninstall vitest"
gn_deny tool "npm rebuild"
gn_deny tool "pnpm install"
gn_deny tool "yarn"
gn_deny tool/src "npm ci"
gn_deny . "cd tool && npm ci"
gn_deny . "(cd tool; npm ci 2>&1 | tail -3)"
gn_deny . "npm ci --prefix tool"
gn_deny . "npm --prefix=tool ci"
gn_deny . "npm -C tool ci"
gn_deny . "W=$gn/wt; cd \$W/tool && npm ci"
gn_deny . "W=$gn/wt; cd \"\${W}/tool\" && npm ci"
gn_deny . "bash -c 'cd tool && npm ci'"
gn_deny tool "~/.claude/skills/master/heavy.sh npm ci"
gn_deny tool "NODE_ENV=test nice -n 5 npm ci"
gn_deny tool "PATH=/x/node24/bin:\$PATH npm ci"
gn_deny tool "git pull && npm ci && npm test"
gn_deny own "npm run build && cd ../tool && npm ci"
gn_pass own "npm ci"
gn_pass fresh "npm ci"
gn_pass tool "npm test"
gn_pass tool "npm run install-hooks"
gn_pass tool "npm run ci"
gn_pass tool "npx vitest run"
gn_pass tool "npm ls vitest"
gn_pass tool "npm install -g wrangler"
gn_pass tool "npm ci --dry-run"
gn_pass tool "npm install --package-lock-only"
gn_pass tool "npm install --help"
gn_pass tool "git commit -m 'npm ci through a link'"
gn_pass tool "echo npm ci"
gn_pass tool "cd ../own && npm ci"
gn_pass tool "yarn test"
gn_pass . "cd \$NOBODY_KNOWS/tool && npm ci"
out=$(gn_g tool "npm ci"); check "guard npm: the refusal names the link and what it points to" '[[ $out == *wt/tool/node_modules*main/tool/node_modules* ]]'
# the hint: said beside the command, which still runs
print '{"packages":{"":{"devDependencies":{"vitest":"4"}},"node_modules/vitest":{"engines":{"node":"^22.12.0 || ^24.0.0 || >=26.0.0"}},"node_modules/deep":{"engines":{"node":">=99"}}}}' > $gn/wt/own/package-lock.json
out=$(gn_g own "npm ci" 20)
check "guard npm: Node 20 where vitest takes 22 or 24: a hint with both versions, no refusal" '[[ $out == *additionalContext*20.18.1*vitest*22.12.0* ]] && [[ $out != *permissionDecision* ]]'
check "guard npm: … as one JSON object" 'print -r -- "$out" | python3 -I -m json.tool'
out=$(gn_g own "npm ci" 24); check "guard npm: Node 24 there: silent, also about a package of a package" '[ -z "$out" ]'
out=$(gn_g own "npm test" 20); check "guard npm: no hint for a command that installs nothing" '[ -z "$out" ]'
out=$(gn_g own "nvm use 24 && npm ci" 20); check "guard npm: no hint when the command picks its Node" '[ -z "$out" ]'
out=$(gn_g own "PATH=/x/node24/bin:\$PATH npm ci" 20); check "guard npm: … or sets the PATH" '[ -z "$out" ]'
out=$(gn_g fresh "npm ci" 20); check "guard npm: nothing says which Node: silent" '[ -z "$out" ]'
print '{"name":"x","engines":{"node":">=22"}}' > $gn/wt/fresh/package.json
out=$(gn_g fresh "npm ci" 20); check "guard npm: package.json engines count" '[[ $out == *additionalContext*package.json*22* ]]'
print v24 > $gn/wt/.nvmrc
out=$(gn_g fresh "npm ci" 20); check "guard npm: .nvmrc in a folder above counts first" '[[ $out == *additionalContext*.nvmrc*24* ]]'
print 'lts/*' > $gn/wt/.nvmrc; print '{broken' > $gn/wt/own/package-lock.json
out=$(gn_g own "npm ci" 20); check "guard npm: a need it cannot read: silent" '[ -z "$out" ]'
# what a review found (31/12): a folder changed inside ( ) or $( ), cd -, pushd, loops, other ways to write an install
mkdir -p $gn/wt/ws/{packages/a,other} $gn/wt/ws2/packages/a/node_modules; ln -s $gn/main/tool/node_modules $gn/wt/ws/node_modules; ln -s $gn/main/tool/node_modules $gn/wt/ws2/node_modules
for i in ws ws2; do print '{"name":"r","workspaces":["packages/*"]}' > $gn/wt/$i/package.json; print '{"name":"a"}' > $gn/wt/$i/packages/a/package.json; done; print '{"name":"o"}' > $gn/wt/ws/other/package.json
rm "${gn:?}/wt/.nvmrc"; print '{}' > $gn/wt/own/package-lock.json; print '{"name":"x"}' > $gn/wt/fresh/package.json
gn_deny tool "(cd ../own && npm test); npm ci"
gn_deny tool "x=\$(cd ../own && pwd); npm ci"
gn_deny tool "x=\"\$(cd ../own && pwd)\"; npm ci"
gn_deny tool "cd ../own && npm test; cd - && npm ci"
gn_deny tool "pushd ../own; npm test; popd; npm ci"
gn_deny . "pushd tool && npm ci"
gn_deny . "cd \$PWD/tool && npm ci"
gn_deny . "for d in own tool; do npm ci --prefix \$d; done"
gn_deny . "for d in own tool; do (cd \$d && npm ci); done"
gn_deny . "cd \$NOBODY_KNOWS; cd $gn/wt/tool && npm ci"
gn_deny . "cd \$NOBODY_KNOWS; bash -c 'cd $gn/wt/tool && npm ci'"
gn_deny tool "pnpm -w install"
gn_deny tool "npm --omit dev ci"
gn_deny tool "npm audit fix"
gn_deny tool "bun install"
gn_deny tool "npx npm@10 ci"
gn_deny tool "npx -y npm@10 ci"
gn_deny ws/packages/a "npm install"
gn_deny ws2/packages/a "npm install"
gn_pass own "(cd ../tool && npm test); npm ci"
gn_pass own "x=\$(cd ../tool && pwd); npm ci"
gn_pass own "pushd ../tool; npm test; popd; npm ci"
gn_pass own "cd ../tool && npm test; cd - && npm ci"
gn_pass . "for d in own fresh; do npm ci --prefix \$d; done"
gn_pass tool "npm audit"
gn_pass tool "npx vitest@4 ci"
gn_pass tool "bun test"
gn_pass ws/other "npm ci"
gn_need() { print -r -- "{\"name\":\"x\",\"engines\":{\"node\":\"$1\"}}" > $gn/wt/fresh/package.json; out=$(gn_g fresh "npm ci" $2); }
for i in "18 - 22" "^20.0.0-rc.1" "lts/-1" ">=22.0.0-0" "latest"; do gn_need "$i" 24; o24=$out; gn_need "$i" 20; check "guard npm: a range it cannot read: silent ($i)" '[ -z "$o24$out" ]'; done
for i in ">=18 <21:24" "~20.9:20" "<=18:20" ">20:20" "^20.19:20" ">=20.0 <20.18:20"; do gn_need "${i%:*}" ${i#*:}; check "guard npm: a range this Node is outside of: a hint ($i)" '[[ $out == *additionalContext* ]]'; done
for i in ">=18 <21:20" "~20.18:20" "<=20:20" ">18:20" "20.x:20" "^18 || ^20:20" "24:24"; do gn_need "${i%:*}" ${i#*:}; check "guard npm: a range this Node is in: silent ($i)" '[ -z "$out" ]'; done
print '{"name":"x","engines":["node >= 0.8"]}' > $gn/wt/fresh/package.json; print '{"name":"x","engines":["node >= 0.8"]}' > $gn/wt/tool/package.json
out=$(gn_g fresh "npm ci" 20); check "guard npm: engines written as a list: silent" '[ -z "$out" ]'; gn_deny tool "npm ci"
# a second review found (31/12): loops anywhere and many of them, options of the wrappers, a folder this command makes itself,
# text that only names an install, a test on node_modules before the install
for i in fixtures/app; do mkdir -p $gn/wt/ws/packages/a/$i; print '{"name":"f"}' > $gn/wt/ws/packages/a/$i/package.json; done
mkdir -p $gn/wt/ws3/packages/{b,c}; ln -s $gn/main/tool/node_modules $gn/wt/ws3/node_modules; print '{"name":"r","workspaces":["packages/*","!packages/b"]}' > $gn/wt/ws3/package.json
for i in b c; do print '{"name":"m"}' > $gn/wt/ws3/packages/$i/package.json; done
gn_quick() { local t=$SECONDS; python3 -I -c 'import json,sys;print(json.dumps({"tool_name":"Bash","cwd":sys.argv[1],"tool_input":{"command":sys.argv[2]}}))' $gn/wt "$1" | perl -e 'alarm 8; exec @ARGV' python3 -I $skill/session-guard.py > $gn/quick; rc=$?; out=$(cat $gn/quick); took=$((SECONDS - t)); }   # stopped after 8 s
gn_loops=""; gn_n=""; gn_w="$(print -r -- {1..19}) own"; for i in a b c d; do gn_loops+="for $i in $gn_w; do npm ci --prefix \$$i; done; "; gn_n+="for $i in $gn_w; do "; done
gn_quick $gn_loops; check "guard npm: four loops of twenty words are read in time" '[ $rc = 0 ] && [ -z "$out" ] && [ $took -lt 4 ]'
gn_quick "$gn_n npm ci --prefix \$d; done; done; done; done"; check "guard npm: … inside each other too" '[ $rc = 0 ] && [ -z "$out" ] && [ $took -lt 4 ]'
gn_quick "$gn_n npm ci --prefix \$d; done; done; done; done; npm ci --prefix tool"; check "guard npm: … and an install after them is still refused" '[[ $out == *node_modules*link* ]] && [ $took -lt 4 ]'
gn_deny . "for d in own; do ls \$d; done; for d in tool; do npm ci --prefix \$d; done"
gn_pass . "for d in tool; do ls \$d; done; for d in own; do npm ci --prefix \$d; done"
gn_deny . "if true; then for d in own tool; do npm ci --prefix \$d; done; fi"
gn_deny . "time for d in own tool; do npm ci --prefix \$d; done"
gn_deny . "for a in own tool; do for b in x y; do npm ci --prefix \$a; done; done"
gn_deny . "for d in own tool; do cd \$d; npm ci; cd ..; done"
gn_deny . "for d in too*; do (cd \$d && npm ci); done"
gn_deny tool "npx -y -p node@24 npm ci"
gn_deny tool "npx --yes --package node@24 -- npm ci"
gn_deny tool "env -u NODE_ENV npm ci"
gn_deny . "env -C tool npm ci"
gn_deny tool "volta run --node 24 npm ci"
gn_deny tool "timeout -k 5 600 npm ci"
gn_deny tool "eval 'npm ci'"
gn_pass own "for d in 1 2; do npm ci; done"
gn_pass tool $'git commit -m "$(cat <<\'EOF\'\nGuard\n\nnpm install through a link\nnpm ci\nEOF\n)"'
gn_pass tool $'gh pr create --title x --body "$(cat <<\'EOF\'\n## Test\nnpm ci && npm test\nEOF\n)"'
gn_deny tool $'git commit -m "$(cat <<\'EOF\'\ntext\nEOF\n)" && npm ci'
gn_deny tool $'bash -c "$(cat <<\'EOF\'\nnpm ci\nEOF\n)"'
gn_deny tool $'eval "$(cat <<\'EOF\'\nnpm ci\nEOF\n)"'
gn_deny tool "git commit -m \"say \`npm ci\` first\""
gn_pass tool "npm i --prefix ./probe lodash"
gn_pass tool "mkdir -p probe && cd probe && npm init -y && npm i lodash"
gn_pass tool "mkdir probe && cd probe && echo '{}' > package.json && npm i lodash"
gn_pass tool "git clone https://example.com/probe && cd probe && npm ci"
gn_deny tool "mkdir -p probe && cd probe && npm i lodash"
gn_deny tool "cd nowhere; npm ci"
gn_pass tool "cd \$(mktemp -d) && npm i lodash"
gn_pass tool "npm i --prefix \"\$(mktemp -d)\" lodash"
gn_pass tool "T=\$(mktemp -d); cd \$T && npm init -y && npm i lodash"
gn_pass tool "command -v yarn"
gn_pass tool "command -V yarn"
gn_pass tool "echo \$(command -v yarn)"
gn_deny tool "command npm ci"
gn_pass tool "[ -d node_modules ] || npm ci"
gn_pass tool "test -e node_modules || npm ci 2>&1 | tail -3"
gn_pass tool "if [ ! -d node_modules ]; then npm ci; fi"
gn_pass tool "[ -d node_modules ] || (echo none && npm ci)"
gn_pass tool "[ ! -d node_modules ] && npm ci; npm test"
gn_deny tool "[ -d node_modules ] && npm ci"
gn_deny tool "if [ -d node_modules ]; then npm ci; fi"
gn_deny tool "if [ ! -d node_modules ]; then echo none; else npm ci; fi"
gn_deny tool "[ -d node_modules ] || echo none; npm ci"
gn_deny tool "[ -d other ] || npm ci"
gn_pass tool "rm node_modules && npm ci"
gn_deny tool "rm -rf node_modules/ && npm ci"
gn_deny ws/packages/a "npm ci"
gn_pass ws/packages/a/fixtures/app "npm ci"
gn_pass ws3/packages/b "npm ci"
gn_deny ws3/packages/c "npm ci"
gn_pass tool "npm i --location global x"
gn_pass tool "npm i --global=true x"
gn_deny tool "npm i --global=false x"
# the safe form of a value, and a pipe: only its last part runs in this shell
gn_deny . "W=$gn/wt; cd \${W:?}/tool && npm ci"
gn_deny . "W=$gn/wt; cd \"\${W:?no folder}/tool\" && npm ci"
gn_pass . "cd \${NOT_HERE:?}/tool && npm ci"
gn_deny tool "cd ../own | cat; npm ci"
gn_deny tool "{ cd ../own; npm test; } | tail -3; npm ci"
gn_deny tool "if true; then cd ../own; fi | cat; npm ci"
gn_deny tool "for d in ../own; do cd \$d; done | cat; npm ci"
gn_pass tool "{ cd ../own; npm ci; } | tail -3"
gn_pass tool "{ cd ../own; npm test; }; npm ci"
gn_deny own "{ cd ../tool; npm ci; } | tail -3"
gn_deny own "echo x | { cd ../tool; npm ci; }"
gn_deny tool "(cd ../own; npm test) | tail -3; npm ci"
# a third review found (31/12): a heredoc inside quotes hid the SQL and su's command; "install only if missing"; a shell word of
# another command on the heredoc's line; a new folder with its own package.json; a link this very command makes
gn_db=$'wrangler d1 execute DB --remote --command'
out=$(sgc /Users/x/schuco-wt/it "$gn_db"$' "SELECT 1; $(cat <<\'E\'\nDELETE FROM t;\nE\n)"'); check "guard: SQL in a heredoc inside the quotes: a DELETE is refused" '[[ $out == *"\"deny\""*read-only* ]]'
mkdir -p $gn/allow; print "$(( $(date +%s) + 600 )) x" > $gn/allow/db-write.it
out=$(MASTER_ALLOW_DIR=$gn/allow sgc /Users/x/schuco-wt/it "$gn_db"$' "$(cat <<\'E\'\nUPDATE p SET a=1 WHERE id=\'9f666de8\'\nE\n)"'); check "guard: … the project left out by rule too, with a permit" '[[ $out == *"\"deny\""*9f666de8* ]]'
out=$(MASTER_ALLOW_DIR=$gn/allow sgc /Users/x/schuco-wt/it "$gn_db"$' "$(cat <<\'E\'\nUPDATE p SET a=1 WHERE id=\'77\'\nE\n)"'); check "guard: … another project with a permit passes" '[ -z "$out" ]'
out=$(MASTER_ALLOW_DIR=$gn/allow sgc /Users/x/schuco-wt/it $'cat > n.md <<\'E\'\n9f666de8 stays out\nE\n'"$gn_db"$' "SELECT 1"'); check "guard: … and a note that names it beside a SELECT passes" '[ -z "$out" ]'
gn_sh() { out=$(sgc /no "$2"); if [ $1 = deny ]; then check "guard: refused: $2" '[[ $out == *"\"deny\""* ]]'; else check "guard: passes: $2" '[ -z "$out" ]'; fi; }
gn_sh deny $'su -c "$(cat <<\'E\'\npkill -f node\nE\n)"'
gn_sh deny $'while read x; do sh -c "$x"; done <<\'E\'\npkill -f node\nE'
gn_sh deny $'cat <<\'E\' > x.sh && bash x.sh\npkill -f node\nE'
gn_sh deny $'(cd /x; cat <<\'E\') | sh\npkill -f node\nE'
gn_sh deny $'bash -c "cd /x; $(cat <<\'E\'\npkill -f node\nE\n)"'
gn_sh deny $'bash <<\'A\'; cat <<\'B\'\npkill -f node\nA\ntext\nB'
gn_sh pass $'cd eval && cat > n.md <<\'E\'\npkill -f node\nE'
gn_sh pass $'bash tests/x.sh; cat > n.md <<\'E\'\npkill -f node\nE'
gn_pass tool $'bash tests/x.sh && git commit -m "$(cat <<\'EOF\'\nGuard: `npm ci` through a link\n\nEOF\n)"'
gn_pass tool "ls node_modules >/dev/null 2>&1 || npm ci"
gn_pass tool "readlink node_modules || npm ci"
gn_pass tool "[ -d node_modules ] && [ -f package.json ] || npm ci"
gn_pass tool "[[ -d node_modules && -f package.json ]] || npm ci"
gn_deny tool "ls node_modules && npm ci"
gn_deny tool "ls node_modules | head -3; npm ci"
gn_deny tool "[[ -d node_modules && -f package.json ]] && npm ci"
gn_deny tool "[ -d node_modules ] && [ -f nothing.json ] || npm ci"
gn_pass tool "mkdir -p p2 && cp package*.json p2/ && cd p2 && npm ci"
gn_pass tool "git clone u/probe && cd probe/web && npm ci"
mkdir -p $gn/wt/tool/scratch; gn_pass tool "echo '{}' > scratch/package.json && cd scratch && npm i x"
gn_deny . "echo '{}' > tool/package.json && cd tool && npm i x"
gn_deny fresh "ln -s ../../main/tool/node_modules node_modules && npm i x"
gn_deny fresh "ln -s ../../main/tool/node_modules . && npm i x"
gn_pass fresh "ln -s ../../main/tool/node_modules node_modules && rm node_modules && npm i x"
gn_pass fresh "ln -s ../../main/tool/node_modules node_modules && npm test"
gn_deny tool "taskpolicy -b npm ci"
gn_deny tool "arch -arm64 npm ci"
gn_deny tool "script -q /dev/null npm ci"
gn_deny tool "npm --fetch-timeout 60000 ci"
gn_deny tool "corepack pnpm@9 install"
gn_deny tool "yarn workspace a add x"
# a fifth look found (31/12): a shell inside a block that a heredoc feeds; a payload without a folder; a test that may not have run
for gn_b in 'while read -r c; do sh -c "$c"; echo ok; done' '{ sh; echo x; }' 'if true; then sh; echo x; fi' 'for i in 1; do sh; echo x; done' \
  'case a in a) sh;; esac' 'f() { sh; }; f' 'function f { sh; }; f' 'if sh; then echo a; fi' 'until sh; do echo a; done' '! { sh; false; }' '{ { sh; echo a; }; echo b; }'; do
  gn_sh deny "$gn_b"$' <<\'E\'\npkill -f node\nE'
done
for gn_b in 'while read -r c; do sh -c "$c"; echo; done>&2' 'if true; then sh; echo x; fi>&2' '{ sh; echo x; }>/dev/null' 'sh>/dev/null' 'foreach i (1) sh; echo x; end'; do
  gn_sh deny "$gn_b"$' <<\'E\'\npkill -f node\nE'
done
gn_sh pass $'for i in 1; do echo $i; done>&2; cat > n.md <<\'E\'\npkill -f node\nE'
gn_sh pass $'sh -c true; cat > n.md <<\'E\'\npkill -f node\nE'
gn_sh pass $'for i in 1; do echo $i; done; cat > n.md <<\'E\'\npkill -f node\nE'
for gn_b in '' '"cwd":null,' '"cwd":7,' '"cwd":"rel",' '"cwd":"",'; do
  out=$(print -r -- "{\"tool_name\":\"Bash\",$gn_b\"tool_input\":{\"command\":\"cd x-not-here; npm ci\"}}" | perl -e 'alarm 5; exec @ARGV' python3 $skill/session-guard.py 2>&1); r=$?
  check "guard npm: a call with ${gn_b:-no folder} ends" '[ $r = 0 ]'
done
gn_deny tool '[[ -n $CI && -d node_modules ]] || npm ci'
gn_deny tool 'test -n "$X" && ls node_modules || npm ci'
gn_deny tool "git diff --quiet && ls package.json || npm ci"
gn_deny tool '[ -n "$CI" ] && [ -d node_modules ] || npm ci'
gn_deny tool '[ -n "$CI" ] || [ ! -d node_modules ] || npm ci'
gn_pass . "cd tool && [ -d node_modules ] || npm ci"
gn_pass . "cd tool && ls node_modules >/dev/null || npm ci"
gn_pass tool 'export CI=1 && [ -d node_modules ] || npm ci'
gn_pass tool '[ -n "$CI" ] || [ -d node_modules ] || npm ci'
gn_deny tool "taskpolicy -c background npm ci"
gn_deny tool "script -t 0 /dev/null npm ci"
gn_deny tool "script -qt 0 /dev/null npm ci"
gn_deny tool "mkdir -p t9 && cp package.json t9 && ln -s ../node_modules t9/node_modules && cd t9 && npm i x"
gn_deny tool "echo '{}' > /tmp/src/package.json; cd src && npm ci"
gn_deny tool "echo '{}' > other/src/package.json; cd src && npm ci"
gn_pass tool "echo '{}' > ./scratch/package.json && cd scratch && npm i x"
gn_pass tool "echo '{}' > \"$gn/wt/tool/scratch/package.json\" && cd scratch && npm i x"
# the Node version is asked once, however many folders a loop has
mkdir -p $gn/many $gn/nodelog; print -l '#!/bin/sh' "echo x >> $gn/nodelog/asked" 'echo v20.18.1' > $gn/nodelog/node; chmod +x $gn/nodelog/node
for i in {1..12}; do mkdir -p $gn/many/p$i; print '{"name":"x","engines":{"node":">=18"}}' > $gn/many/p$i/package.json; done
out=$(PATH=$gn/nodelog:$PATH sgc $gn "for d in many/*; do (cd \$d && npm ci); done"); check "guard npm: a loop over twelve folders asks for the Node version once" '[ -z "$out" ] && [ "$(grep -c x $gn/nodelog/asked)" = 1 ]'
