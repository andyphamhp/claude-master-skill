# Created by Andy
# Sourced by run.sh (needs $tmp, $skill, check). Point 3 of 31/12: done-check read one review file of five and gave 12 false FAIL
# lines. All reviews of the item count together: every code commit inside a reviewed range, the last verdict ok, no code after it.
rc_r=$tmp/rc-r; rc_b=$tmp/rc-b; rc_c=$tmp/rc-cache; mkdir -p $rc_b $rc_c/jobs; git init -q -b main $rc_r
rc_g() { git -C $rc_r -c user.email=t@t -c user.name=t "$@"; }
# <n> <file> [text]: one commit, authored at 10:<n>; the sha is in $rc_h
rc_w() { mkdir -p $rc_r/${2:h}; print -r -- "${3:-line $1}" >> $rc_r/$2; rc_g add -A
  GIT_AUTHOR_DATE="2026-12-31T10:$1:00" GIT_COMMITTER_DATE="2026-12-31T10:$1:00" git -C $rc_r -c user.email=t@t -c user.name=t commit -q -m "rcit: step $1"; rc_h=$(git -C $rc_r rev-parse HEAD); }
# <file> <HHMM> <verdict> <head> [<base>] [kind]: a runner review; its job folder keeps the range when a base is given
rc_v() { local id=20261231-${2}00-${6:-code}-${1%.review.md}
  printf '<!-- Created by Andy -->\n<!-- job %s · model opus · verdict %s · commit %s · $1 -->\n\nVERDICT: %s\n' $id $3 $4 $3 > $rc_b/$1
  [ -z "$5" ] || { mkdir -p $rc_c/jobs/$id; printf '# Task\nRange: `%s..%s`. The working directory is x\n' $5 $4 > $rc_c/jobs/$id/prompt.md; }; }
rc_d() { out=$(REVIEW_CACHE=$rc_c $skill/done-check.sh $rc_r rcit ${1:-HEAD} --briefs $rc_b --base ${2:-$rc_0} 2>&1); rc=$?; }
rc_reset() { rm -f $rc_b/rcit*.review*.md(N) $rc_b/rcit*-question.md(N); rm -rf "${rc_c:?}/jobs"; mkdir -p $rc_c/jobs; }
printf '# B\nFiles: src/**\n' > $rc_b/2026-12-31-rcit.md; printf 'evidence: none (test)\n' > $rc_b/rcit.done.md
rc_w 00 README.md; rc_0=$rc_h; rc_g checkout -q -b rcit
rc_w 10 src/a.ts; rc_1=$rc_h; rc_w 20 src/b.ts; rc_2=$rc_h; rc_w 30 src/c.ts; rc_3=$rc_h

# the shape of frozen-tab-saves: a first review and later ones named by a word
rc_v rcit.review.md 1015 changes $rc_1 $rc_0; rc_v rcit.fixes.review.md 1025 changes $rc_2 $rc_1; rc_v rcit.last.review.md 1035 ok $rc_3 $rc_2
print 'a question' > $rc_b/rcit.review-question.md
rc_d; check "reviews together: three ranges end to end, the last ok → ok (12 false FAILs of 31/12)" '[[ $out == "done-check ok rcit @"* ]]'
rc_v rcit.last.review.md 1035 changes $rc_3 $rc_2
rc_d; check "reviews together: the last one says changes → FAIL, and it is the one named" '[ $rc = 1 ] && [[ $out == *"review rcit.last.review.md is not verdict ok"* ]]'
rc_v rcit.last.review.md 1035 ok $rc_3 $rc_2; rm $rc_b/rcit.fixes.review.md
rc_d; check "reviews together: a commit between two ranges is a FAIL with its file and commit" '[ $rc = 1 ] && [[ $out == *"FAIL in no review: src/b.ts (${rc_2:0:9} rcit: step 20)"* && $out != *"src/a.ts"* && $out != *"src/c.ts"* ]]'
rc_v rcit.fixes.review.md 1025 changes $rc_2 $rc_1; rc_w 40 src/d.ts
rc_d; check "reviews together: code after the last review is still a FAIL" '[ $rc = 1 ] && [[ $out == *"changed after the review (rcit.last.review.md): src/d.ts"*"review again"* && $out != *"src/b.ts"* ]]'
rc_g reset -q --hard $rc_3; rc_w 41 docs/n.md
rc_d; check "reviews together: a document after the last review needs none" '[[ $out != *"n.md — review"* && $out != *"in no review"* && $out != *"after the review"* ]]'
rc_g reset -q --hard $rc_3
# code written before the review ran but not in what it was given: by the clock alone this passed
rc_reset; rc_v rcit.review.md 1055 ok $rc_2 $rc_0
rc_d; check "reviews together: a commit older than the review but outside its range is a FAIL" '[ $rc = 1 ] && [[ $out == *"in no review: src/c.ts"* ]]'
rc_reset; rc_v rcit.review.md 1055 ok $rc_3 $rc_1
rc_d; check "reviews together: the first range starts too late → the commit before it is a FAIL" '[ $rc = 1 ] && [[ $out == *"in no review: src/a.ts"* && $out != *"src/b.ts"* ]]'

# a base made for the review: "the head without what no review has seen" (frozen-tab-saves, 31/12). The reviewer saw the text.
rc_reset; rc_v rcit.review.md 1015 changes $rc_1 $rc_0; rc_g checkout -q -b rcmade $rc_2; rc_g rm -q src/b.ts; rc_g commit -q -m "without the unseen"; rc_k=$(git -C $rc_r rev-parse HEAD); rc_g checkout -q rcit
rc_v rcit.last.review.md 1035 ok $rc_3 $rc_k
rc_d; check "reviews together: a base made without the unseen commit shows that commit" '[[ $out == "done-check ok rcit @"* ]]'
rc_g checkout -q rcmade; rc_g reset -q --hard $rc_2; print x > $rc_r/src/b.ts; rc_g commit -q -a -m "half of it"; rc_k=$(git -C $rc_r rev-parse HEAD); rc_g checkout -q rcit
rc_v rcit.last.review.md 1035 ok $rc_3 $rc_k
rc_d; check "reviews together: … but not when that base has the file in another state" '[ $rc = 1 ] && [[ $out == *"in no review: src/b.ts"* ]]'

# order: the job's own time, also between a word and a run number
rc_reset; rc_v rcit.review.md 1015 changes $rc_1 $rc_0; rc_v rcit.run2.review.md 1025 ok $rc_2 $rc_1; rc_v rcit.fixes.review.md 1035 changes $rc_3 $rc_2
rc_d; check "reviews together: a later review named by a word that says changes beats run2 ok" '[ $rc = 1 ] && [[ $out == *"rcit.fixes.review.md is not verdict ok"* ]]'
rc_v rcit.fixes.review.md 1022 changes $rc_2 $rc_1; rc_v rcit.run2.review.md 1035 ok $rc_3 $rc_2
rc_d; check "reviews together: … and an earlier one does not" '[[ $out == "done-check ok rcit @"* ]]'

# what is not a review of this item's code
rc_reset; rc_v rcit.review.md 1035 ok $rc_3 $rc_0; rc_v rcit.question.review.md 1045 changes $rc_3 "" request
rc_d; check "reviews together: a later answer to a question is no code review" '[[ $out == "done-check ok rcit @"* ]]'
rc_reset; rc_v rcit.review.md 1015 ok $rc_1 $rc_0; rc_v rcit.two.review.md 1035 ok $rc_3 $rc_1; printf '# B\nFiles: x\n' > $rc_b/2026-12-31-rcit.two.md
rc_d; check "reviews together: the review of another item with a longer name is not this item's" '[ $rc = 1 ] && [[ $out == *"src/b.ts"* && $out == *"src/c.ts"* ]]'
rm $rc_b/2026-12-31-rcit.two.md
rc_reset; print 'verdict: ok' > $rc_b/rcit.review-question.md
rc_d; check "reviews together: a question file alone is no review" '[ $rc = 1 ] && [[ $out == *"no review file rcit.review"* ]]'

# the range is not known: the job folder is gone, or a review written by hand
rc_reset; rc_v rcit.review.md 1015 changes $rc_1; rc_v rcit.run2.review.md 1035 ok $rc_3
rc_d; check "reviews together: without the kept ranges each review goes on from the one before" '[[ $out == "done-check ok rcit @"* ]]'
rc_reset; rc_v rcit.review.md 1015 changes $rc_2 $rc_1; rc_v rcit.run2.review.md 1035 ok $rc_3
rc_d; check "reviews together: … and a gap before the first stays a gap" '[ $rc = 1 ] && [[ $out == *"in no review: src/a.ts"* ]]'
rc_reset; printf 'verdict: changes\n' > $rc_b/rcit.review.md; rc_v rcit.run2.review.md 1025 ok $rc_2 $rc_1
rc_d; check "reviews together: an older file with no time of its own does not cover by its file time" '[ $rc = 1 ] && [[ $out == *"src/c.ts"* ]]'
rc_reset; printf '# review, head %s\nverdict: ok\n' $rc_2 > $rc_b/rcit.review.md
rc_d; check "reviews together: a file that names its head covers up to that head and no further" '[ $rc = 1 ] && [[ $out == *"changed after the review (rcit.review.md): src/c.ts"* && $out != *"src/b.ts"* ]]'
rc_reset; rc_v rcit.review.md 1035 ok 0123456789012345678901234567890123456789
rc_d; check "reviews together: a reviewed commit this checkout does not have → the review's time decides, as before" '[[ $out == "done-check ok rcit @"* ]]'

# a rebase gives new commits: the same change was reviewed; another change under the same name is said
rc_reset; rc_v rcit.review.md 1015 changes $rc_1 $rc_0; rc_v rcit.run2.review.md 1035 ok $rc_3 $rc_1
rc_g checkout -q main; rc_w 50 other.txt; rc_m=$rc_h; rc_g checkout -q rcit; rc_g rebase -q main; rc_n=$(git -C $rc_r rev-parse HEAD)
rc_d $rc_n $rc_m; check "reviews together: rebased commits are the reviewed ones, nothing to say" '[ $rc_n != $rc_3 ] && [[ $out == "done-check ok rcit @"* && $out != *"not the text"* ]]'
print -r -- "slipped in" >> $rc_r/src/c.ts; rc_g add -A; rc_g commit -q --amend --no-edit; rc_n=$(git -C $rc_r rev-parse HEAD)
rc_d $rc_n $rc_m; check "reviews together: a rebased commit whose text differs passes as before, but is named" '[ $rc = 0 ] && [[ $out == *"not the text that was reviewed: ${rc_n:0:9} rcit: step 30"* ]]'
rc_reset; printf '# review, head %s\nverdict: ok\n' $rc_3 > $rc_b/rcit.review.md
rc_d $rc_n $rc_m; check "reviews together: … under a review that names its head it is a FAIL, as before; the untouched ones are not" '[ $rc = 1 ] && [[ $out == *"src/c.ts"* && $out != *"src/a.ts"* && $out != *"src/b.ts"* ]]'

# --- review round 1 (31/12): what must stay a no
rc_g checkout -q -B rcit $rc_3; rc_reset; rc_v rcit.review.md 1015 changes $rc_1 $rc_0; rc_v rcit.run2.review.md 1035 ok $rc_3 $rc_1
# refused code that comes back after the ok: its text was seen, and refused
rc_g rm -q src/a.ts; GIT_AUTHOR_DATE="2026-12-31T10:32:00" rc_g commit -q -m "rcit: take a out"; rc_k=$(git -C $rc_r rev-parse HEAD); rc_v rcit.run3.review.md 1036 ok $rc_k $rc_3
print -r -- "line 10" > $rc_r/src/a.ts; rc_g add -A; GIT_AUTHOR_DATE="2026-12-31T10:45:00" rc_g commit -q -m "rcit: a is back"
rc_d; check "reviews together: a refused text that comes back after the ok is new code, though a review saw the same diff" '[ $rc = 1 ] && [[ $out == *"changed after the review (rcit.run3.review.md): src/a.ts"* ]]'
# a review named by a word: its ok takes an earlier "changes" away only when it saw something new
rc_g reset -q --hard $rc_3; rc_reset; rc_v rcit.review.md 1035 changes $rc_3 $rc_0; rc_v rcit.docs.review.md 1045 ok $rc_3 $rc_2
rc_d; check "reviews together: a narrow ok named by a word on the same head leaves the \"changes\" standing" '[ $rc = 1 ] && [[ $out == *"FAIL review rcit.review.md is not verdict ok"*rcit.docs.review.md* ]]'
rc_w 46 docs/only.md; rc_v rcit.docs.review.md 1050 ok $rc_h $rc_3
rc_d; check "reviews together: … nor does one on a head with only a document more" '[ $rc = 1 ] && [[ $out == *"FAIL review rcit.review.md is not verdict ok"* ]]'
rc_g reset -q --hard $rc_3; rc_w 47 src/a.ts; rc_v rcit.docs.review.md 1050 ok $rc_h $rc_3
rc_d; check "reviews together: … one that saw a fix does" '[[ $out == "done-check ok rcit @"* ]]'
rc_v rcit.run2.review.md 1052 ok $rc_h $rc_3; rc_v rcit.docs.review.md 1055 ok $rc_h $rc_3
rc_d; check "reviews together: … and a \"changes\" that a numbered run took away does not come back" '[[ $out == "done-check ok rcit @"* ]]'
rc_g reset -q --hard $rc_3; rc_reset; rc_v rcit.review.md 1035 changes $rc_3 $rc_0; rc_g rebase -q $rc_m; rc_n=$(git -C $rc_r rev-parse HEAD); rc_v rcit.docs.review.md 1050 ok $rc_n $rc_m
rc_d $rc_n $rc_m; check "reviews together: … nor does one on the same code after a rebase" '[ $rc = 1 ] && [[ $out == *"FAIL review rcit.review.md is not verdict ok"* ]]'
rc_g reset -q --hard $rc_3; rc_reset; printf 'verdict: changes\n' > $rc_b/rcit.review.md; rc_v rcit.docs.review.md 1050 ok $rc_3 $rc_0
rc_d; check "reviews together: … nor when the \"changes\" names no head and no time" '[ $rc = 1 ] && [[ $out == *"FAIL review rcit.review.md is not verdict ok"* ]]'
# a file named by a word that no runner wrote is a note, whatever it says
rc_reset; print 'verdict: ok' > $rc_b/rcit.plan.review.md
rc_d; check "reviews together: a hand-written file named by a word is no code review" '[ $rc = 1 ] && [[ $out == *"no review file rcit.review"* ]]'
rc_v rcit.review.md 1035 changes $rc_3 $rc_0
rc_d; check "reviews together: … it takes no \"changes\" away" '[ $rc = 1 ] && [[ $out == *"rcit.review.md is not verdict ok"* ]]'
rc_v rcit.review.md 1035 ok $rc_3 $rc_0; print 'some notes' > $rc_b/rcit.note.review.md
rc_d; check "reviews together: … and turns no approved item red" '[[ $out == "done-check ok rcit @"* ]]'
# refused code the last review did not see standing: taken out before it, picked back after it with its first author time
rc_g reset -q --hard $rc_2; rc_reset; rc_v rcit.review.md 1035 changes $rc_3 $rc_0; rc_w 40 src/n.ts; rc_v rcit.run2.review.md 1045 ok $rc_h $rc_0
rc_d; check "reviews together: a refused commit that was dropped → the ok over the rest stands" '[[ $out == "done-check ok rcit @"* ]]'
rc_n=$rc_h; rc_g cherry-pick $rc_3 > /dev/null
rc_d; check "reviews together: … picked back after the ok it is a FAIL, though author, time and diff were in a review" '[ $rc = 1 ] && [[ $out == *"src/c.ts"* ]]'
printf 'verdict: changes\nhead %s\n2026-12-31 10:35\n' $rc_3 > $rc_b/rcit.review.md; printf 'verdict: ok\nhead %s\n2026-12-31 10:45\n' $rc_n > $rc_b/rcit.run2.review.md
rc_d; check "reviews together: … the same with reviews written by hand" '[ $rc = 1 ] && [[ $out == *"src/c.ts"* ]]'
# only main moved, in a line next to the refused one: the text of the diff differs, the refused line does not
rc_g checkout -q -B rcit $rc_0; mkdir -p $rc_r/src; seq 1 40 > $rc_r/src/m.ts; rc_g add -A; rc_g commit -q -m "main lines"; rc_x=$(git -C $rc_r rev-parse HEAD)
seq 1 40 | sed 's/^20$/BAD/' > $rc_r/src/m.ts; rc_g add -A; rc_g commit -q -m "rcit: bad"; rc_k=$(git -C $rc_r rev-parse HEAD)
rc_g checkout -q -B rcctx $rc_x; seq 1 40 | sed 's/^18$/18b/' > $rc_r/src/m.ts; rc_g add -A; rc_g commit -q -m "main moves"; rc_y=$(git -C $rc_r rev-parse HEAD)
rc_g checkout -q rcit; rc_g rebase -q $rc_y; rc_n=$(git -C $rc_r rev-parse HEAD)
rc_reset; rc_v rcit.review.md 1015 changes $rc_k $rc_x; rc_v rcit.docs.review.md 1050 ok $rc_n $rc_y
rc_d $rc_n $rc_y; check "reviews together: a rebase that only changed a line beside the refused one is no answer to the refusal" '[ $(git -C $rc_r show ${rc_n}:src/m.ts | grep -c "18b\|BAD") = 2 ] && [ $rc = 1 ] && [[ $out == *"FAIL review rcit.review.md is not verdict ok"*"A numbered run"* ]]'
