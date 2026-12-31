#!/usr/bin/env python3
# Created by Andy
"""Which of an item's code commits no review has seen (done-check.sh, part 2).

usage: review-cover.py <repo> <item> <hash> <base> <briefs> <skip-regex>   (the commits to judge on stdin, one sha a line)
Prints "last<TAB><file>" (the newest review; missing when there is none), "FAIL …" lines, "note …" lines, and for each review in
order "review<TAB><file>[<TAB><earlier file>…]": the earlier reviews it cannot answer for. A numbered run answers for all before it;
one named by a word only for those after which new code was written that it saw (an ok for a document is no ok for refused code).

31/12: frozen-tab-saves had five reviews (name.review.md, name.fixes.review.md, …), done-check read the first: 12 false FAILs.
All reviews count together. A commit is seen when it lies in the range one of them was given:
  - head: "head <sha>" in the review's first lines, or the runner's "commit <sha>"
  - base: the "Range: `a..b`" the runner keeps in jobs/<job>/prompt.md; unknown → where the review before it stopped
  - no head this repo has → every commit authored before the review ran (the rule before 31/12)
A rebase makes new commits: the same diff by the same author at the same time counts as seen. Under a runner header so does the same
author, time and subject with another diff (a conflict solved in the rebase cannot be told from an amend): it is named in a note.
Neither holds while the reviewed commit is itself still in the branch: then this one is a second one (refused code brought back).
"""
import glob
import os
import re
import subprocess
import sys
import time

repo, item, head, base, briefs, skip = sys.argv[1:7]
mine = sys.stdin.read().split()
cache = os.environ.get("REVIEW_CACHE") or os.path.expanduser("~/.cache/aluman-review")


def git(*a):
    r = subprocess.run(["git", "-C", repo, "-c", "core.quotePath=false", *a], capture_output=True, text=True, errors="replace")
    return r.stdout if r.returncode == 0 else ""


def commit(sha):
    return git("rev-parse", "-q", "--verify", sha + "^{commit}").strip() if sha else ""


def is_doc(f):
    return f.endswith(".md") or f.startswith("docs/") or bool(re.search(skip, f))


class Review:
    def __init__(self, path):
        self.path, self.name = path, os.path.basename(path)
        with open(path, encoding="utf-8", errors="replace") as fh:
            top = "".join(fh.readlines()[:5])
        m = re.search(r"\.run(\d+)\.review\.md$|\.review[-.]?(\d+)\.md$", self.name)
        self.word = not re.match(re.escape(item) + r"\.(run\d+\.)?review", self.name)   # <item>.fixes.review.md: no number to go by
        self.got = set()
        self.run = int(m[1] or m[2]) if m else 1
        self.job = next(iter(re.findall(r"\bjob (\d{8}-\d{6}-[\w.-]+)", top)), "")
        self.stamped, self.time = False, os.stat(path).st_mtime
        for rx, form in ((r"\d{8}-\d{6}", "%Y%m%d-%H%M%S"), (r"\d{4}-\d\d-\d\d \d\d:\d\d", "%Y-%m-%d %H:%M")):
            m = re.search(rx, top)
            try:
                if m:
                    self.stamped, self.time = True, time.mktime(time.strptime(m[0], form))
                    break
            except ValueError:
                pass
        named = re.search(r"head[ =:]+([0-9a-f]{7,40})", top)
        ran = re.search(r"\bcommit ([0-9a-f]{40})\b", top)
        self.named = bool(named)
        self.head = commit(named[1] if named else ran[1] if ran else "")
        if not self.head:
            self.named = False
        self.base = ""
        if self.head and self.job:
            try:
                with open(os.path.join(cache, "jobs", self.job, "prompt.md"), encoding="utf-8", errors="replace") as fh:
                    m = re.search(r"^Range: `([0-9a-f]{7,40})\.\.([0-9a-f]{7,40})`", fh.read(), re.M)
                if m and commit(m[2]) == self.head:
                    self.base = commit(m[1])
            except OSError:
                pass

    def is_code(self):
        """a file named by a word counts only when the runner wrote it, as a code review: a note by hand is none"""
        return bool(re.match(r"\d{8}-\d{6}-code-", self.job))


def reviews():
    esc = os.path.join(glob.escape(briefs), glob.escape(item))
    old = set(glob.glob(esc + ".review*.md")) | set(glob.glob(esc + ".run*.review.md"))
    found = []
    for p in old | set(glob.glob(esc + ".*.review.md")):
        n = os.path.basename(p)
        if n.endswith("-question.md") or not os.path.isfile(p):
            continue
        if p not in old and glob.glob(os.path.join(glob.escape(briefs), "[0-9]*-" + glob.escape(n[:-len(".review.md")]) + ".md")):
            continue                                            # <item>.<word> is an item of its own
        r = Review(p)
        if p in old or r.is_code():
            found.append(r)
    if all(r.stamped for r in found):
        return sorted(found, key=lambda r: (r.time, r.run, r.name))
    # a checkout gives every file the same time, so the run number leads; a word goes behind the last number not later than it
    for r in found:
        if r.word:
            r.run = max([o.run for o in found if not o.word and o.time <= r.time] or [1])
    return sorted(found, key=lambda r: (r.run, r.time, r.name))


def diffs(shas, ctx=3):
    """sha → its diff without line numbers and blob names; a merge has none"""
    if not shas:
        return {}
    out = subprocess.run(["git", "-C", repo, "log", "--no-walk=unsorted", "--stdin", "--format=%x00%H", "-p", f"-U{ctx}", "--binary",
                          "--no-merges", "--no-ext-diff",
                          "--no-textconv", "--no-color", "--no-renames"], input="\n".join(shas).encode(), capture_output=True).stdout
    d = {}
    for part in re.split(rb"\x00(?=[0-9a-f]{40}\n)", out)[1:]:
        body = re.sub(rb"^@@ .*$", b"@@", re.sub(rb"^index .*\n", b"", part[41:], flags=re.M), flags=re.M).strip()
        if body:
            d[part[:40].decode()] = body
    return d


def who(shas):
    if not shas:
        return {}
    out = subprocess.run(["git", "-C", repo, "log", "--no-walk=unsorted", "--stdin", "--format=%H%x00%at%x00%ae%x00%s"], input="\n".join(shas),
                         capture_output=True, text=True, errors="replace").stdout
    return {l.split("\0")[0]: tuple(l.split("\0")[1:]) for l in out.splitlines() if l}


def blob(sha, f):
    return git("rev-parse", "-q", "--verify", f"{sha}:{f}").strip()


def inside(old, new):
    return subprocess.run(["git", "-C", repo, "merge-base", "--is-ancestor", old, new], capture_output=True).returncode == 0


def shown(c, f):
    """The text decides, not the order of commits: a review whose base has f as it was before c, and whose head holds c, showed
    what c did to f (31/12: a base made for the review, "the head without what no review has seen")."""
    for r in rs:
        if r.base and inside(c, r.head):
            had = blob(r.base, f)
            if any(blob(p + "^", f) == had for p in mine if p == c or (f in files_of(p) and inside(p, c))):
                return True
    return False


def answers(r, a):
    """Did r see code that was written after review a? The same lines again are not new: a rebase, also one where main changed a
    line beside them (so the diffs are taken without context)."""
    if a.head and r.head:
        held = set(diffs(git("rev-list", a.head, "--not", base).split(), 0).values())
        new = [c for c in r.got if c not in foreign and not inside(c, a.head) and files_of(c)]
        d = diffs(new, 0)
        return any(c not in d or d[c] not in held for c in new)
    if not a.stamped:
        return False
    pool = who([c for c in (r.got if r.head else mine) if c not in foreign])
    return any(a.time < int(i[0]) and (r.head or int(i[0]) <= r.time) and files_of(c) for c, i in pool.items())


def files_of(sha):
    merge = len(git("rev-list", "--parents", "-n", "1", sha).split()) > 2
    out = git("diff-tree", *(["--cc"] if merge else []), "--name-only", "-r", "--no-commit-id", sha)
    return [f for f in out.splitlines() if f and not is_doc(f)]


rs = reviews()
if not rs:
    sys.exit(0)
last = rs[-1]
print("last\t" + last.path)
info = who(mine)
branch = set(git("rev-list", head, "--not", base).split())
foreign = branch - set(mine)
seen_exact, seen_run, until, prev = set(), set(), None, None
for r in rs:
    if r.head:
        # without its own base a review goes on where the one before it stopped; the first one starts at the item's base
        start = r.base or (prev.head if prev and prev.head else "")
        got = set(git("rev-list", r.head, "--not", base, *([start] if start else [])).split())
        r.got = got
        seen_exact |= got
        if not r.named:
            seen_run |= got
    elif r is last or r.stamped:
        # only a time the review itself gives; the last one may fall back on its file's time, as before 31/12
        t = min(r.time, last.time)
        until = t if until is None else max(until, t)
    prev = r
for i, r in enumerate(rs):
    print("\t".join(["review", r.path] + [a.path for a in rs[:i] if r.word and not answers(r, a)]))
left = [c for c in mine if c not in seen_exact and not (until is not None and int(info[c][0]) <= until)]
left = [(c, fs) for c in left for fs in [files_of(c)] if fs]
notes, after, gaps = [], set(), {}
if left:
    gone = list(seen_exact - branch)                            # reviewed, and no longer in the branch: a rebase made them anew
    ours, winfo = diffs([c for c, _ in left]), who(gone)
    theirs = {(d, *winfo[s][:2]) for s, d in diffs(gone).items()}
    names = {winfo[s] for s in gone if s in seen_run}
    if last.head:                                               # taken out before the last review: it did not see it standing
        still = git("rev-list", last.head, "--not", base).split()
        sinfo = who(still)
        theirs &= {(d, *sinfo[s][:2]) for s, d in diffs(still).items()}
        names &= set(sinfo.values())
    for c, fs in left:
        if c in ours and (ours[c], *info[c][:2]) in theirs:
            continue
        if info[c] in names:
            notes.append(f"note not the text that was reviewed: {c[:9]} {info[c][2]} (same author, time and subject as a reviewed commit)")
            continue
        fs = [f for f in fs if not shown(c, f)]
        old = bool(last.head) and inside(c, last.head)
        if not old and (last.named or int(info[c][0]) > last.time):
            after.update(fs)
        else:
            for f in fs:
                gaps.setdefault(f, f"{c[:9]} {info[c][2]}")
for f in sorted(after):
    print(f"FAIL changed after the review ({last.name}): {f} — review again")
for f in sorted(set(gaps) - after):
    print(f"FAIL in no review: {f} ({gaps[f]}) — review that commit")
print("\n".join(notes), end="\n" if notes else "")
