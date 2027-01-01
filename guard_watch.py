# Created by Andy
# The observe / enforce switch of session-guard.py, and the first two rules behind it: suite-by-hand and suite-third.
# Every block added to the guard from 01/01/2027 on goes through watched(): it starts by observing (state/guard-watch.log says what it
# would have stopped and why, the command runs), and master turns it on when the list shows no false hits. tests/guard-suites.zsh
# turns red when a new refusal is written straight into the chain of session-guard.py.
# For master:  python3 -I guard_watch.py list                  every rule and its mode
#              python3 -I guard_watch.py report [YYYY-MM-DD]   what was seen since then (the last 7 days without a date)
#              python3 -I guard_watch.py enforce|observe <rule>
# The way out, in the command itself:  MASTER_WHY="reason" <command>
# A log line: time, rule, mode, would-stop | stopped | passed: <reason>, item, why, the command as shown() tells it: known words and
# flags only, every value, path and unknown word is "…". The reason is kept as written: no names of clients and no secrets in it.
import fcntl, functools, hashlib, os, re, sys, time
RULES = {"suite-by-hand": "a full suite started outside gates.sh",
         "suite-third": "gates.sh run for an item that already has two full runs of one suite",
         "saved-projects": "saved projects of the live database read without leaving out project 9f666de8"}
LONG = 60      # seconds: a suite that is always shorter is not what the hours go to
DAYS = 3       # a third run is one of the same piece of work, not of the one a week ago
TAIL = 8 << 20   # bytes of events.log that are read: weeks of it, and the hook has 10 s
HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.environ.get("MASTER_STATE_DIR") or os.path.join(HERE, "state")
MODES, LOG = os.path.join(STATE, "guard-mode.tsv"), os.path.join(STATE, "guard-watch.log")
EVENTS = os.path.join(STATE, "perf", "events.log")
def lines(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read().splitlines()
    except OSError:
        return []
def mode(rule):
    return "enforce" if [rule, "enforce"] in [l.split("\t")[:2] for l in lines(MODES)] else "observe"
def watched(rule, item, why, command, reason="", way_out=True):
    """Logs what the rule sees. Returns the refusal, or "" when the command may run."""
    how = mode(rule)
    said = "passed: " + reason if reason else "stopped" if how == "enforce" else "would-stop"
    row = [time.strftime("%Y-%m-%dT%H:%M:%S"), rule, how, said, item or "-", why, command]
    try:
        os.makedirs(STATE, exist_ok=True)
        with open(LOG, "a", encoding="utf-8") as f:
            f.write("\t".join(re.sub(r"\s+", " ", x) for x in row) + "\n")
    except OSError:
        pass
    if reason or how == "observe":
        return ""
    return why if not way_out else why + ' If it must run all the same, put the reason (8 letters or more) directly before the command that starts it, not before a cd: MASTER_WHY="reason" npm test.'

# What a command line starts, as the shell would: folders followed, values this command holds filled in, `sh -c` and heavy.sh looked
# through. Not told: a folder or program in a value the command does not hold, and what a script file starts.
NPM_VALUE = {"-w", "--workspace", "--loglevel", "--script-shell", "-p", "--package", "--filter", "-F"}
NPM_DIR = {"--prefix", "-C", "--dir", "--cwd"}
VITEST_VALUE = {"--exclude", "--reporter", "--config", "-c", "--outputFile", "--maxWorkers", "--minWorkers", "--pool", "--retry", "--bail",
                "--environment", "--testTimeout", "--hookTimeout", "--teardownTimeout", "--mode", "--maxConcurrency"}
VITEST_PART = {"-t", "--testNamePattern", "--changed", "--shard", "--related", "--project", "--help", "-h", "--version", "-v", "--standalone"}
PYTEST_VALUE = {"-n", "-c", "-p", "-o", "-W", "--rootdir", "--maxfail", "--tb", "--junitxml", "--durations", "--ignore"}
PYTEST_PART = {"-k", "-m", "--lf", "--last-failed", "--co", "--collect-only", "-h", "--help", "--version", "--pyargs", "--deselect"}
NODE_VALUE = {"-r", "--require", "--import", "--loader", "--env-file", "-C", "--conditions"}
WRAP_MORE = {"caffeinate": {"-t", "-w"}, "taskpolicy": {"-c", "-d", "-g", "-t", "-l", "-p", "-m"}}
KNOWN = (NPM_VALUE | NPM_DIR | VITEST_VALUE | VITEST_PART | PYTEST_VALUE | PYTEST_PART | NODE_VALUE
         | {"run", "run-script", "test", "t", "tst", "exec", "dlx", "watch", "dev", "vitest", "-m", "unittest", "pytest", "discover", "run_tests.py",
            "-s", "--start-directory", "--pattern", "-t", "--root", "--fresh", "--jobs", "--silent", "--run", "--coverage", "--map", "--out", "--base", "--"})
def shown(prog, words):   # the command for the log, without what a word of it may give away
    out = []
    for w in words:
        name, eq, _ = w.partition("=")
        base = os.path.basename(w)
        out.append(base if base in ("vitest.mjs", "vitest", "run_tests.py") else w if w in KNOWN else name + "=…" if eq and name in KNOWN
                   else "--…" if w.startswith("--") else "…")
    return " ".join([prog] + out)[:200]
@functools.cache
def holds_all(to, folder):   # no test file of the package lies outside this folder of it
    if not os.path.isdir(to):
        return False
    to = os.path.realpath(to)
    for at, dirs, files in os.walk(os.path.realpath(folder)):
        dirs[:] = [d for d in dirs if d not in ("node_modules", "dist") and not d.startswith(".") and os.path.join(at, d) != to]
        if at != to and any(re.search(r"\.(?:test|spec)\.[cm]?[jt]sx?$", f) for f in files):
            return False
    return True
def above(folder, name):   # the nearest folder from here up that holds `name`, or None
    while folder and not os.path.exists(os.path.join(folder, name)):
        folder = None if folder == os.path.dirname(folder) else os.path.dirname(folder)
    return folder or None
class Found:
    def __init__(self, kind, what, text, reason):   # kind "suite": what = (js|py, folder); kind "gates": what = (repo, item, map)
        self.kind, self.what, self.text, self.reason = kind, what, text, reason
class Walk:
    def __init__(self, guard):
        self.commands, self.wrappers, self.wrap_value, self.out = guard["commands"], (*guard["WRAPPERS"], *WRAP_MORE), {**guard["WRAP_VALUE"], **WRAP_MORE}, []
        self.steps = 2000      # what all loops together may cost
    def run(self, s, at, depth=0):
        if depth < 5:
            self.walk([[w for w, _ in t] if isinstance(t, list) else t for t in self.commands(s, True)], at, depth)
        return self.out
    def walk(self, toks, at, depth):
        stack, subs, k = [], [], 0      # subs: what the $( ) of the next command print, where that is known
        while k < len(toks) and self.steps > 0:
            t, k, self.steps = toks[k], k + 1, self.steps - 1
            if t is None or t == "$(":
                stack.append((at, subs, t, k)); at, subs = at.copy(), []
            elif t is False:
                if stack:
                    inner, start = at, stack[-1][3]
                    at, subs, kind, _ = stack.pop()
                    if kind:
                        subs = subs + [{("git", "rev-parse", "--show-toplevel"): above(inner.cwd, ".git"), ("pwd",): inner.cwd}.get(
                            tuple(toks[start]) if k - start == 2 and isinstance(toks[start], list) else ())]
            elif isinstance(t, list):
                if len(subs) == sum(w.count("\0") for w in t):
                    left = iter(subs)
                    t = [re.sub("\0", lambda _: next(left) or "\0", w) for w in t]
                subs = []
                while t[:1] and t[0] in ("do", "then", "else", "{") and t[1:2] == ["for"]:
                    t = t[1:]
                if t[0] == "for" and t[2:3] == ["in"]:
                    end, open_loops = k, 1
                    while end < len(toks):
                        words = [w for w in toks[end][:3] if w not in ("do", "then", "else", "{")] if isinstance(toks[end], list) else []
                        open_loops += words[:1] in (["for"], ["while"], ["until"], ["select"])
                        open_loops -= words[:1] == ["done"]
                        if not open_loops:
                            break
                        end += 1
                    for w in t[3:]:
                        at.known[t[1]] = at.value(w) or "\0"
                        self.walk(toks[k:end], at, depth)
                    k = end
                else:
                    self.one(t, at, depth)
    def one(self, raw, at, depth):
        env, wrap, k = {}, "", 0
        while k < len(raw):
            w = raw[k]
            m = re.match(r"([A-Za-z_]\w*)=(.*)", w, re.S)
            if m:
                env[m.group(1)] = at.value(m.group(2)); k += 1
            elif os.path.basename(w) in self.wrappers or w in ("}", "fi", "done"):
                wrap = os.path.basename(w); k += 1
            elif wrap == "env" and w.split("=")[0] in ("-C", "--chdir"):
                at = at.copy()
                at.cwd = at.path(w.split("=", 1)[1] if "=" in w else raw[k + 1] if k + 1 < len(raw) else "\0"); k += 1 if "=" in w else 2
            elif wrap and re.fullmatch(r"-\S*|\d+[smhd]?", w):
                k += 2 if w in self.wrap_value.get(wrap, ()) else 1
            elif (at.value(w) or "").endswith("/heavy.sh"):
                wrap = "heavy.sh"; k += 1
            else:
                break
        def keep(new, exported):
            for name, value in new.items():
                at.known[name] = "\0" if value is None else value
                if exported:
                    at.known["export " + name] = at.known[name]
        if k == len(raw):
            keep(env, False); return
        words = [at.value(w) for w in raw[k:]]      # None: holds a value that is not in this command
        prog, rest, rest_raw = os.path.basename(words[0] or ""), words[1:], raw[k + 1:]
        if "xargs" in [os.path.basename(w) for w in raw[:k]]:
            return      # what it runs gets names from elsewhere: a part
        if prog == "pushd" and rest_raw:
            at.stack.append(at.cwd); at.cwd = at.path(rest_raw[-1])
        elif prog == "popd":
            at.cwd = at.stack.pop() if at.stack else None
        elif prog == "cd":
            at.cwd = at.path(rest_raw[-1]) if rest_raw and rest_raw[-1] != "-" else None
        elif prog == "export":
            keep({m.group(1): at.value(m.group(2)) for m in (re.match(r"([A-Za-z_]\w*)=(.*)", w, re.S) for w in rest_raw) if m}, True)
        elif wrap == "eval":
            self.run(" ".join(raw[k:]), at, depth + 1)
        elif prog in ("sh", "bash", "zsh"):
            f = next((j for j, w in enumerate(rest_raw) if not w.startswith("-") or re.fullmatch(r"-[a-zA-Z]*c", w)), None)
            if f is not None and rest_raw[f].startswith("-"):
                if f + 1 < len(rest_raw):
                    inner = at.copy()
                    keep_why = env.get("MASTER_WHY")
                    if keep_why:
                        inner.known["export MASTER_WHY"] = keep_why
                    self.run(rest_raw[f + 1], inner, depth + 1)
            elif f is not None:      # zsh script.sh args
                self.one([w + "=" + ("$\0" if v is None else v) for w, v in env.items()] + rest_raw[f:], at, depth + 1)
        elif prog:
            why = env.get("MASTER_WHY") or at.known.get("export MASTER_WHY") or ""
            why = re.sub(r"\s+", " ", why)[:120] if sum(ch.isalpha() for ch in why) >= 8 else ""
            text = shown(prog, rest_raw)
            if prog == "gates.sh":
                self.gates(rest, rest_raw, at, text, why)
            elif at.cwd is not None:
                for what in self.suite(prog, rest, rest_raw, at) or ():
                    self.out.append(Found("suite", what, text, why))
    def gates(self, rest, raw, at, text, why):
        if raw[:1] != ["run"]:
            return
        names, where, k = [], None, 1
        while k < len(raw):
            if raw[k] in ("--map", "--out", "--base"):
                if raw[k] == "--map" and k + 1 < len(raw):
                    where = rest[k + 1]
                k += 2; continue
            if not raw[k].startswith("-"):
                names.append(k)
            k += 1
        repo = at.path(raw[names[0]]) if names else None
        if repo:
            self.out.append(Found("gates", (repo, rest[names[1]] if len(names) > 1 else None, where), text, why))
    def suite(self, prog, rest, raw, at):
        """The folders whose full suite this runs, or None."""
        folder = at.cwd
        if re.fullmatch(r"python[\d.]*", prog):
            return self.python(rest, raw, at)
        if prog in ("pytest", "py.test"):
            return self.pytest(raw, at)
        if prog == "node":
            while raw and raw[0].startswith("-"):
                raw = raw[2 if raw[0] in NODE_VALUE else 1:]
            if raw and re.search(r"/vitest(?:\.mjs)?$", raw[0]):
                prog, raw = "vitest", raw[1:]
        if prog in ("npm", "pnpm", "yarn", "npx", "bunx"):
            words, runner = [], prog in ("npx", "bunx")
            while raw:
                w, raw = raw[0], raw[1:]
                if w in NPM_DIR or w.split("=")[0] in NPM_DIR:
                    to, raw = (w.split("=", 1)[1], raw) if "=" in w else (raw[0] if raw else "", raw[1:])
                    to = at.path(to)
                    if to is None:
                        return None
                    folder = to
                elif w in NPM_VALUE:
                    raw = raw[1:]
                elif w == "--":
                    if words or runner:
                        break
                elif not w.startswith("-"):
                    words.append(w)
                    if runner or (words[0] in ("exec", "dlx") and len(words) == 2):
                        break
                    if words[0] not in ("exec", "dlx") and (words[0] not in ("run", "run-script") or len(words) == 2):
                        if raw[:1] == ["--"]:
                            raw = raw[1:]
                        break
                elif w in ("--help", "-h", "--version", "-v"):
                    return None
            if runner or words[:1] in (["exec"], ["dlx"]):
                if not words or re.sub(r"(?<=.)@.*", "", words[-1]) != "vitest":
                    return None
            elif words not in (["test"], ["t"], ["tst"], ["run", "test"], ["run-script", "test"]):
                return None
            else:
                if prog == "npm":      # its own folder flag may also follow the script's name
                    own = raw.index("--") if "--" in raw else len(raw)
                    for j, w in enumerate(raw[:own]):
                        if w.split("=")[0] in ("--prefix", "-C"):
                            folder = at.path(w.split("=", 1)[1] if "=" in w else raw[j + 1] if j + 1 < own else "\0")
                            raw = raw[:j] + raw[j + (1 if "=" in w else 2):]
                            break
                folder = above(folder, "package.json") or folder
                if folder is None:
                    return None
        elif prog == "vitest":
            raw = raw[1:] if raw[:1] in (["run"], ["watch"], ["dev"]) else raw
        else:
            return None
        if prog in ("npx", "bunx") or (prog != "vitest" and words[0] in ("exec", "dlx")):
            raw = raw[1:] if raw[:1] in (["run"], ["watch"], ["dev"]) else raw
        while raw:
            w, raw = raw[0], raw[1:]
            if w.split("=")[0] in VITEST_PART:
                return None
            if w.split("=")[0] in ("--root", "-r", "--dir"):
                to = at.path(w.split("=", 1)[1] if "=" in w else raw[0] if raw else "\0")
                raw = raw if "=" in w else raw[1:]
                if to is None:
                    return None
                folder = os.path.join(folder, to)
            elif w in ("--config", "-c") or w.startswith("--config="):
                to = at.value(w.split("=", 1)[1] if "=" in w else raw[0] if raw else "\0")
                raw = raw if "=" in w else raw[1:]
                if to is None or os.path.normpath(os.path.dirname(os.path.join(folder, to))).startswith(os.path.normpath(folder) + os.sep):
                    return None      # one from a folder inside the package is for a set of its own; a changed copy from elsewhere runs all
            elif w in VITEST_VALUE:
                raw = raw[1:]
            elif w != "--" and not w.startswith("-") and not holds_all(os.path.join(folder, at.value(w) or "\1"), folder):
                return None      # a file, or a value that may hold one
        return [("js", os.path.realpath(folder))]
    def pytest(self, raw, at):
        folders = []
        while raw:
            w, raw = raw[0], raw[1:]
            if w.split("=")[0] in PYTEST_PART:
                return None
            if w in PYTEST_VALUE:
                raw = raw[1:]
            elif not w.startswith("-"):
                to = at.path(w)
                if not to or not os.path.isdir(to):
                    return None      # a file, a test, or a value that may hold one
                folders.append(to)
        return [("py", os.path.realpath(f)) for f in folders or [at.cwd]]
    def python(self, rest, raw, at):
        k = 0
        while k < len(raw) and raw[k].startswith("-") and raw[k] != "-m":
            k += 2 if raw[k] in ("-X", "-W") else 1
        if raw[k:k + 2] == ["-m", "unittest"]:
            raw, start, found, pattern = raw[k + 2:], ".", False, "test*.py"
            while raw:
                w, raw = raw[0], raw[1:]
                name, eq, value = w.partition("=")
                if name in ("-s", "--start-directory", "-p", "--pattern", "-t", "--top-level-directory"):
                    if not eq:
                        value, raw = (raw[0] if raw else "."), raw[1:]
                    if name in ("-s", "--start-directory"):
                        start = value
                    elif name in ("-p", "--pattern"):
                        pattern = value
                elif w.startswith(("-k", "-h", "--help")):
                    return None
                elif not w.startswith("-"):
                    if not found and w == "discover":
                        found = True
                    elif found:
                        start = w
                    else:
                        return None      # one module, class or test
            to = at.path(start)
            return [("py", os.path.realpath(to))] if to and pattern in ("test*.py", "test_*.py") else None
        if raw[k:k + 2] == ["-m", "pytest"]:
            return self.pytest(raw[k + 2:], at)
        if k < len(raw) and os.path.basename(raw[k]) == "run_tests.py":
            folders, raw = [], raw[k + 1:]
            while raw:
                w, raw = raw[0], raw[1:]
                if w in ("--list", "--child", "--help", "-h"):
                    return None
                if w in ("--jobs", "--ids", "--trace"):
                    raw = raw[1:]
                elif not w.startswith("-"):
                    folders.append(at.path(w))
            return [("py", os.path.realpath(f)) for f in folders if f]
        return None

def mark(command):   # how heavy.sh names a command in events.log (cmd=)
    return hashlib.sha1(command.encode()).hexdigest()[:8]
def map_commands(path):
    return {c[1].strip() for c in (l.split("\t") for l in lines(path) if not l.startswith("#")) if len(c) > 1 and c[1].strip()}
@functools.cache
def runs():
    """The last finished heavy jobs that say which command they were: (time, item, cmd, seconds, exit code, kind)."""
    out = []
    try:
        with open(EVENTS, "rb") as f:
            skip = max(0, os.path.getsize(EVENTS) - TAIL)
            f.seek(skip)
            tail = f.read().decode(errors="replace").splitlines()[1 if skip else 0:]      # the first one may be cut
    except OSError:
        tail = []
    for l in tail:
        if "\theavy-end\t" in l and " cmd=" in l:
            ts, _, _, detail = (l.split("\t") + [""] * 4)[:4]
            m = re.match(r"(\d+)s exit (\d+) ", detail)
            f = dict(x.split("=", 1) for x in detail.split() if "=" in x)
            if m:
                out.append((ts, f.get("item"), f["cmd"], int(m.group(1)), int(m.group(2)), f.get("kind")))
    return out
def root_of(folder):   # the project above it that has a gate map
    while True:
        if os.path.isfile(os.path.join(folder, ".claude/master/gate-map.tsv")):
            return folder
        if folder == os.path.dirname(folder):
            return None
        folder = os.path.dirname(folder)
def by_hand(found, guard):
    place, maps, done = guard["Place"], {}, None
    for f in found:
        root = root_of(f.what[1])
        if not root:
            continue
        if root not in maps:
            maps[root] = {}
            for c in map_commands(os.path.join(root, ".claude/master/gate-map.tsv")):
                for g in Walk(guard).run(c, place(root)):
                    if g.kind == "suite":
                        maps[root].setdefault(g.what, set()).add(mark(c))
        marks = maps[root].get(f.what)
        if not marks:
            continue
        done = runs() if done is None else done
        took = [r[3] for r in done if r[2] in marks]
        if took and max(took) < LONG:
            continue
        name = os.path.relpath(f.what[1], root)
        quick = " While working: node tools/related/related.mjs (the tests near the change)." if os.path.isfile(os.path.join(root, "tools/related/related.mjs")) \
            else " While working run the tests of the files you changed."
        yield os.path.basename(root), "The full suite of " + name + " by hand: gates.sh runs it once, on the head that lands." + quick, f
def third(found, lander):
    for f in found:
        repo, item, where = f.what
        folder = os.path.basename(os.path.realpath(repo))      # the work goes by both names: a second round often gets a new item name
        item = item or folder
        if lander and lander in (item, folder):
            continue
        paths = [os.path.join(repo, os.path.expanduser(where or ".claude/master/gate-map.tsv")), os.path.join(repo, ".claude/master/gate-map.tsv")]
        known = {mark(c): c for c in map_commands(next((p for p in paths if os.path.isfile(p)), paths[0]))}
        had, since = {}, time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(time.time() - DAYS * 86400))
        for r in runs():
            # exit 0 or 1: it ran to its end; 143, 65, 76 and the like were stopped and say nothing about the code
            if r[0] >= since and r[1] in (item, folder) and r[2] in known and r[3] >= LONG and r[4] in (0, 1) and r[5] == "suite":
                had.setdefault(r[2], []).append(r)
        if not had:
            continue
        cmd, most = max(had.items(), key=lambda x: len(x[1]))
        if len(most) >= 2:
            yield item, (f"{item} already has {len(most)} full runs of one suite ({known[cmd][:60]}: {', '.join(str(r[3]) + ' s' for r in most[-4:])}; "
                         f"{sum(r[4] != 0 for r in most)} red). Finish the review and the merge of main first, then one run on the head that lands."), f
# Documents of saved projects read from the live database by a query of one's own (01/01/2027: deploys 30 and 31 each read project
# 9f666de8 so, the first by dealer, in a wrapper's argument, the second from a script file). Seen: the command, and the script files
# it names, without what those import (the repo's test saved-projects-guard.test.ts follows imports, for committed files).
# Passed: a query with the left-out condition, one by project id, one that returns no document (counts, ids), the named readers,
# and the repo's own guard test, which holds such queries as samples (02/01: it was refused to the deploy session).
READERS = re.compile(r"tools/(?:web-deploy/|saved-count/|shared-projects/|own-projects/|db-copy/)[\w.-]+$|engine-ts/test/saved-projects-guard\.test\.ts$")
def asks(text):
    d1 = re.search(r"""\bd1\b["'`\s,]+(execute|export)\b""", text)
    if not (d1 and "--remote" in text):
        return False
    if d1.group(1) == "export":
        return not re.search(r"--table[=\s]+(?!projects\b)", text)
    for m in re.finditer(r"\bselect\b(.*?)\bfrom\s+([^;]*)", text, re.I | re.S):
        cols, rest = m.groups()
        rest = re.split(r"--command\b|\bd1\b", rest)[0]
        if not re.search(r"(?:^|\bjoin\s+|,\s*)[\\\"'`\[]*projects\b", rest, re.I):
            continue
        # what only counts or tests inside the database brings no document out
        cols = re.sub(r"count\s*\(\s*\*\s*\)|\b(?:length|json_valid|json_type|json_array_length|instr)\s*\(\s*(?:\w+\.)?json\b|(?:\b\w+\.)?\bjson\s+like\b", "", cols, flags=re.I)
        if not re.search(r"\bjson\b|\*", cols, re.I):
            continue
        if re.search(r"(?:!=|<>|not\s+(?:like|in))[^;]{0,40}9f666de8|keepSql|left-out|\$\{?keep", rest, re.I):
            continue
        if re.search(r"(?<![\w])id\s*(?:=|in\b|like\b)", rest, re.I):
            continue
        return True
    return False
def saved(raw, cwd, item):
    """Called by session-guard.py for a command in this project. Returns the refusal or ""."""
    where = "in the command" if asks(raw) else ""
    if not where:
        dirs = [cwd] + [os.path.join(cwd, x.strip("\"'")) for x in re.findall(r"(?:^|[;&|(]\s*)cd\s+([^\s;&|)]+)", raw)]
        for name in re.findall(r"[^\s\"'();&|<>=]+\.(?:z?sh|bash|[cm]?[jt]s|py)(?![\w.])", raw)[:20]:
            for d in dirs:
                path = os.path.realpath(os.path.join(d, os.path.expanduser(name)))
                if READERS.search(path) or "/skills/master/" in path or not os.path.isfile(path):
                    continue
                with open(path, errors="replace") as f:
                    if asks(f.read(400000)):
                        where = "in " + os.path.basename(path)
            if where:
                break
    if not where:
        return ""
    return watched("saved-projects", item, "This reads saved projects of the live database without leaving out project 9f666de8 (" + where
                   + "). Use tools/web-deploy/saved-projects.mjs, or put AND id NOT LIKE '9f666de8%' into the query itself.",
                   "d1 read of projects " + where, way_out=False)

def suites(command, cwd, lander, guard):
    """Called by session-guard.py for a command that no older block refused. Returns the refusal or ""."""
    found = Walk(guard).run(command, guard["Place"](cwd))
    for rule, hits in (("suite-by-hand", by_hand([f for f in found if f.kind == "suite"], guard)),
                       ("suite-third", third([f for f in found if f.kind == "gates"], lander))):
        hits = list(hits)
        if hits:      # one line for a command, the one without a reason first
            item, why, f = min(hits, key=lambda h: bool(h[2].reason))
            stop = watched(rule, item, why, f.text, f.reason)
            if stop:
                return stop
    return ""

def report(since):
    rows = [r for r in (l.split("\t") for l in lines(LOG)) if len(r) == 7 and r[0] >= since
            and re.fullmatch(r"\d{4}-[01]\d-[0-3]\dT[0-2]\d:[0-5]\d:[0-5]\d", r[0])]
    ended = [(r[0], r[1]) for r in runs() if r[5] == "suite" and r[3] >= LONG]
    def empty(r):      # a third run of gates.sh that started no long suite: all of it was reused
        nxt = min([x[0] for x in rows if x[1] == r[1] and x[4] == r[4] and x[0] > r[0]], default="9")
        t = time.mktime(time.strptime(r[0], "%Y-%m-%dT%H:%M:%S"))
        nxt = min(nxt, time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(t + 6 * 3600)))
        return not any(i == r[4] and r[0] < ts < nxt for ts, i in ended)
    for rule in RULES:
        mine = [r for r in rows if r[1] == rule]
        count = lambda s: sum(r[3].startswith(s) for r in mine)
        idle = [r for r in mine if rule == "suite-third" and r[3] == "would-stop" and empty(r)]
        print(f"{rule}\t{mode(rule)}\twould-stop {count('would-stop')}\tstopped {count('stopped')}\tpassed {count('passed')}"
              + (f"\tran no suite after all: {len(idle)} (false hits)" if rule == "suite-third" else ""))
        for r in mine:
            print("  " + "  ".join([r[0], r[3], r[4], r[6]]) + ("  (ran no suite)" if r in idle else ""))
def main(a):
    if a == ["list"]:
        for rule, what in RULES.items():
            print(f"{rule}\t{mode(rule)}\t{what}")
    elif len(a) == 2 and a[0] in ("observe", "enforce"):
        if a[1] not in RULES:
            print("FAILED no rule " + a[1] + "; the rules: " + ", ".join(RULES)); return 1
        os.makedirs(STATE, exist_ok=True)
        with open(MODES + ".lock", "w") as lock:      # one at a time, or the second writes back what the first changed
            fcntl.flock(lock, fcntl.LOCK_EX)
            rest = [l for l in lines(MODES) if l.split("\t")[0] != a[1]]
            with open(MODES + ".new", "w") as f:
                f.write("\n".join(rest + [a[1] + "\t" + a[0]]) + "\n")
            os.replace(MODES + ".new", MODES)
        print(a[1] + " now: " + a[0])
    elif a[:1] == ["report"] and len(a) <= 2:
        report(a[1] if len(a) == 2 else time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(time.time() - 7 * 86400)))
    else:
        print("usage: guard_watch.py list | report [YYYY-MM-DD] | observe <rule> | enforce <rule>"); return 2
    return 0
if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
