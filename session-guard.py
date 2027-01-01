# Created by Andy
# The rules of session-guard.sh (kept apart so its quotes need no shell escaping). Prints the deny reason, or nothing.
import json, os, re, sys, time
MASTER = sys.argv[1:] == ["master"]   # master's own hook (master-settings.json): only the screen rule
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1 if MASTER else 0)   # master's hook says "not checked" on 1 and lets the command run
if d.get("tool_name") != "Bash":
    sys.exit(0)
c = (d.get("tool_input") or {}).get("command") or ""
# A heredoc body is text, not commands (15/12: a done file that quoted "git worktree remove" was denied).
# Only a real one: `<<` outside quotes and $(( )), with its terminator line found; not when the line feeds a shell
# (bash <<EOF, cat <<EOF | sh, ssh host <<EOF), whose body runs. Anything unclear keeps the body, so it is checked.
SHELL_WORD = re.compile(r"(?:^|[\s/|;&(])(?:(?:ba|z|da|k|c|tc|fi)?sh|ssh|su|eval)(?=[\s;&|)<>]|$)")
BLOCK = re.compile(r"(?:^|[\s;&|])(?:done|fi|esac|end|\})(?=[\s;&|)<>]|$)|\(\s*\)|(?:^|[\s;&|])function\s")   # what a << after it feeds stands before it on the line
def strip_heredocs(s, quoted=True):
    """quoted=False leaves those inside "$( )" of double quotes: the SQL of a database command may stand in one."""
    out, i, n, q, pending, line_start = [], 0, len(s), None, [], 0
    part, depth = 0, 0   # where the command list the heredoc belongs to starts: a shell word before it runs something else
    inside = []   # the open "$( of double quotes, each with its count of open ( : in there a heredoc is a real one again
    while i < n:
        ch = s[i]
        if q:
            if ch == "\\" and q == '"' and i + 1 < n:
                out.append(s[i:i + 2]); i += 2; continue
            if q == '"' and s.startswith("$((", i) and s.find("))", i) >= 0:
                j = s.find("))", i) + 2
                out.append(s[i:j]); i = j; continue
            if quoted and q == '"' and s.startswith("$(", i):
                inside.append(0); q = None
                out.append("$("); i += 2; continue
            if ch == q:
                q = None
            out.append(ch); i += 1; continue
        if ch == "\\" and i + 1 < n:
            out.append(s[i:i + 2]); i += 2; continue
        if ch in "'\"":
            q = ch; out.append(ch); i += 1; continue
        if ch == "#" and (i == 0 or s[i - 1] in " \t\n;&|("):
            j = s.find("\n", i); j = n if j < 0 else j
            out.append(s[i:j]); i = j; continue
        if s.startswith("((", i) or s.startswith("$((", i):
            j = s.find("))", i); j = n - 2 if j < 0 else j
            out.append(s[i:j + 2]); i = j + 2; continue
        if s.startswith("<<<", i):
            out.append("<<<"); i += 3; continue
        if s.startswith("<<", i):
            m = re.match(r"""<<(-?)[ \t]*(?:'([^'\n]*)'|"([^"\n]*)"|(\\?)([^\s;&|<>()'"]+))""", s[i:])
            if not m:
                out.append("<<"); i += 2; continue
            g = m.groups()
            term = next(x for x in (g[1], g[2], g[4]) if x is not None)
            pending.append((term, g[4] is not None and not g[3]))   # unquoted: $( ) and `` in the body run
            out.append("<<" + term); i += m.end(); continue
        if inside and ch in "()":
            inside[-1] += 1 if ch == "(" else -1
            if inside[-1] < 0:
                inside.pop(); q = '"'
            out.append(ch); i += 1; continue
        if not inside and not pending:
            if ch in "()":
                depth = max(0, depth + (1 if ch == "(" else -1))
            elif not depth and (ch == ";" or s[i:i + 2] in ("&&", "||")):
                k = i + (1 if ch == ";" else 2)
                part = k
                out.append(s[i:k]); i = k; continue
        if ch == "\n" and pending:
            line = s[line_start:i]
            keep = bool(SHELL_WORD.search(line if BLOCK.search(line[:line.rfind("<<")]) else s[max(line_start, part):i]))
            out.append("\n"); i += 1
            for term, expands in pending:
                while True:
                    if i >= n:
                        return s   # no terminator line: strip nothing
                    j = s.find("\n", i); j = n if j < 0 else j
                    ln = s[i:j]
                    if keep:
                        out.append(s[i:j + 1])
                    elif expands and ("$(" in ln or "`" in ln):   # only the substitutions, unquoted: a stray ' or " in the prose must not pair with later quotes
                        subs = re.findall(r"\$\(((?:[^()]|\([^()]*\))*)(?:\)|$)|`([^`]*)`?", ln)
                        out.append(" ".join(" ; " + re.sub(r"['\"]", " ", a or b) + " ; " for a, b in subs) + "\n")
                    i = j + 1
                    if ln.strip(" \t") == term:
                        break
            pending, line_start = [], i
            continue
        if ch == "\n":
            line_start = i + 1
        out.append(ch); i += 1
    return s if pending else "".join(out)
# Master types no key into a session's screen (30/12: it pressed Esc on a permission prompt, the session took that as Andy's no
# and stood still five hours). Text without a key in it (close-session's '/exit' on its own) passes.
WRAPPERS = {"then", "do", "else", "elif", "if", "while", "until", "!", "{", "command", "time", "exec", "nohup", "nice", "sudo",
            "env", "xargs", "timeout", "gtimeout", "eval", "noglob", "builtin"}
def ansi_c(t):   # the value of $'...'
    def one(m):
        e = m.group(1)
        if e[0] in "xu" and len(e) > 1:
            return chr(int(e[1:], 16))
        if e[0] in "01234567":
            return chr(int(e, 8))
        if e[0] == "c" and len(e) > 1:
            return chr(ord(e[1].upper()[0]) ^ 64)
        return {"e": "\x1b", "E": "\x1b", "n": "\n", "r": "\r", "t": "\t", "a": "\a", "b": "\b"}.get(e, e)
    return re.sub(r"\\(x[0-9a-fA-F]{1,2}|u[0-9a-fA-F]{1,4}|[0-7]{1,3}|c.|.)", one, t, flags=re.S)
def commands(s, marks=False):
    """The simple commands of a command line, each a list of (word, holds an expansion), those inside $( ) and `` too.
    A redirection and its target are not words of the command. marks: also None where a subshell starts, "$(" where a substitution
    does (before the command it is a word of; the word holds a \0 there), False where one ends, and what stands between commands."""
    cmds, n = [], len(s)
    def mark(what):
        if marks:
            cmds.append(what)
    def parse(i, stop):   # reads to the closing `stop` (")" or "`"), returns the index after it
        cur, w, dyn, has, skip, depth = [], [], False, False, False, 0
        def put():
            mark("$(")
            if marks:
                w.append("\0")
        def end_word():
            nonlocal w, dyn, has, skip
            if has:
                if not skip:
                    cur.append(("".join(w), dyn))
                skip = False
            w, dyn, has = [], False, False
        def end_cmd():
            nonlocal cur, skip
            end_word()
            if cur:
                cmds.append(cur)
            cur, skip = [], False
        while i < n:
            ch = s[i]
            if ch == stop and not depth:
                end_cmd(); return i + 1
            if ch in " \t":
                end_word(); i += 1
            elif ch == "#" and not has:
                j = s.find("\n", i); i = n if j < 0 else j
            elif ch in "<>" or s.startswith("&>", i):
                if has and not dyn and "".join(w).isdigit():
                    w, has = [], False   # the descriptor of 2>
                end_word()
                i = re.compile(r"&?[<>]+[&|]?").match(s, i).end(); skip = True
            elif s.startswith("$(", i):
                dyn, has = True, True; put(); i = parse(i + 2, ")"); mark(False)
            elif ch == "`":
                dyn, has = True, True; put(); i = parse(i + 1, "`"); mark(False)
            elif ch in ";&|()\n":
                end_cmd()
                op = s[i:i + 2] if s[i:i + 2] in ("&&", "||", ";;") else ch
                i += len(op)
                if ch not in "()":
                    mark(op)
                if ch == "(":
                    depth += 1; mark(None)
                elif ch == ")" and depth:
                    depth -= 1; mark(False)
            elif ch == "\\":
                if s[i + 1:i + 2] != "\n":
                    w.append(s[i + 1:i + 2]); has = True
                i += 2
            elif s.startswith("$'", i):
                m = re.compile(r"(?:\\.|[^'\\])*", re.S).match(s, i + 2)
                w.append(ansi_c(m.group(0))); has = True; i = m.end() + 1
            elif ch == "'":
                j = s.find("'", i + 1); j = n if j < 0 else j
                w.append(s[i + 1:j]); has = True; i = j + 1
            elif ch == '"':
                has = True; i += 1
                while i < n and s[i] != '"':
                    if s[i] == "\\" and i + 1 < n:
                        w.append(s[i + 1] if s[i + 1] in '$`"\\\n' else s[i:i + 2]); i += 2
                    elif s.startswith("$(", i):
                        dyn = True; put(); i = parse(i + 2, ")"); mark(False)
                    elif s[i] == "`":
                        dyn = True; put(); i = parse(i + 1, "`"); mark(False)
                    else:
                        dyn = dyn or bool(re.match(r"\$[\w{@*#?]", s[i:i + 2]))
                        w.append(s[i]); i += 1
                i += 1
            else:
                dyn = dyn or ch == "$"
                w.append(ch); has = True; i += 1
        end_cmd()
        return n
    parse(0, None)
    return cmds
def presses_key(text):
    return bool(re.search(r"[\x00-\x1f\x7f]", text)                     # Esc, Enter, any control key
                or re.search(r"\\(?:[0-7]|[enrtx]|c)|\^[@-_a-z?]", text)   # the same in screen's own spelling
                or re.search(r"[0-9yY]", text)                          # a menu takes a digit or y out of any text
                or re.fullmatch(r"\s*(?:n|no)\s*", text, re.I))
def types_into_screen(s):
    for cmd in commands(s):
        vals = [v for v, _ in cmd]
        k = 0
        while k < len(cmd) and (re.match(r"[A-Za-z_]\w*=", vals[k]) or os.path.basename(vals[k]) in WRAPPERS
                                or (k and re.fullmatch(r"-\S*|\d+[smhd]?", vals[k]))):
            k += 1
        if k == len(cmd) or os.path.basename(vals[k]) in ("echo", "printf"):
            continue
        for j in range(len(cmd) - 1):
            if os.path.basename(vals[j]) in ("sh", "bash", "zsh"):
                for f in range(j + 1, len(cmd) - 1):
                    if re.fullmatch(r"-[a-zA-Z]*c", vals[f]):
                        if types_into_screen(vals[f + 1]):
                            return True
                        break
        if "eval" in vals[:k] and types_into_screen(" ".join(vals[k:])):
            return True
        # screen anywhere in the command (env -u A screen, perl -e … screen), else a command word held in a variable
        k = next((j for j, v in enumerate(vals) if os.path.basename(v) == "screen"), k if cmd[k][1] else None)
        if k is None:
            continue
        for j in range(k, len(cmd) - 1):
            if vals[j] != "-X":
                continue
            payload = cmd[j + 2:]
            if vals[j + 1] == "eval" and any("stuff" in v for v, _ in payload):
                return True
            if vals[j + 1] == "stuff" and (not payload or any(x for _, x in payload)
                                           or presses_key("".join(v for v, _ in payload))):
                return True
    return False
# Headless Chrome and the evidence walks go through heavy.sh (31/12: a walk took 55 GB and the Mac with it; only heavy.sh has the slot,
# the memory cap and the guard over the whole tree). Told by the browser's own --headless, by the walk / replay names, or by a script file
# whose text starts a headless browser. Not told: a script that gets its browser through an import, a name in a variable,
# `eval`, `npm run walk`, `node walk` without an extension; the
# launchd agent of mem-guard.py watches those.
def headless(s, cwd):
    for cmd in commands(s):
        vals = [v for v, _ in cmd]
        k = 0
        while k < len(cmd) and (re.match(r"[A-Za-z_]\w*=", vals[k]) or os.path.basename(vals[k]) in (*WRAPPERS, "caffeinate")
                                or (k and re.fullmatch(r"-\S*|\d+[smhd]?", vals[k]))):
            k += 1
        if k == len(cmd):
            continue
        prog, rest = os.path.basename(vals[k]), vals[k + 1:]
        if prog == "cd" and rest:
            cwd = os.path.join(cwd, os.path.expanduser(rest[-1]))
            continue
        if prog in ("sh", "bash", "zsh"):
            f = next((j for j, v in enumerate(rest) if re.fullmatch(r"-[a-zA-Z]*c", v)), None)
            if f is not None:
                if f + 1 < len(rest) and headless(rest[f + 1], cwd):
                    return True
                continue
        script_run = re.fullmatch(r"node|tsx|bun|deno|(?:ba|z)?sh|python[\d.]*", prog) or re.search(r"\.(?:[cm]?js|py|sh)$", prog)
        if any(v in ("--help", "--version") or (v in ("-h", "--list") and not script_run) for v in rest):
            continue
        if prog == "open" and any(v.startswith("--headless") for v in rest):
            return True
        if prog in ("npx", "bunx", "npm", "pnpm", "yarn"):
            while rest and (rest[0] in ("exec", "dlx") or rest[0].startswith("-")):
                rest = rest[1:]
            if not rest:
                continue
            prog, rest = os.path.basename(rest[0]), rest[1:]
            if prog == "playwright" and "test" in rest:
                return True
        if re.search(r"chrom(?:e|ium)", prog, re.I):
            if "headless" in prog or any(v.startswith("--headless") for v in rest):
                return True
            continue
        if re.fullmatch(r"node|tsx|bun|deno|(?:ba|z)?sh|python[\d.]*", prog):
            if any(v in ("--check", "-n", "--version", "-c", "-e", "-m") for v in rest[:1]):
                continue
            script = next((v for v in rest if re.search(r"\.(?:[cm]?[jt]s|py|sh)$", v)), "")
        elif re.search(r"\.(?:[cm]?js|py|sh)$", prog):
            script = vals[k]
        else:
            continue
        name = os.path.basename(script)
        if not script or "/skills/master/" in script:
            continue
        if re.search(r"^walk(?:er)?(?:[-._\d][\w.-]*)?\.[cm]?[jt]s$|(?:^|[-.])replay\.[cm]?[jt]s$", name):
            return True
        try:
            with open(os.path.join(cwd, os.path.expanduser(script)), errors="replace") as f:
                body = f.read(400000)
        except OSError:
            continue
        code = re.sub(r"^\s*#.*$" if re.search(r"\.(?:py|sh)$", script) else r"^\s*(?://|\*|/\*).*$", "", body, flags=re.M)
        starts = re.search(r"[\"'`]\s*--headless\b", code) and re.search(r"spawn|exec|launch|popen|subprocess|webdriver|\brun\(|\bsystem\(|(?:chrom\w*|browser)\(", code, re.I)
        starts = starts or re.search(r"\b(?:chromium|puppeteer)\.launch\(|\.launch\(\s*\{[^}]*\bheadless\b", code)
        if script.endswith(".sh"):      # "$CHROME" "${args[@]}" with the flag further up
            starts = starts or (re.search(r"--headless\b", code) and re.search(r"\$\{?\w*(?:chrom|browser)", code, re.I))
        if starts and "heavy.sh" not in code:
            return True
    return False
# npm works on what node_modules points to: `npm ci` in a worktree whose folder is a link emptied the main checkout's (31/12).
# Told as (link or "", hint or ""). The command is walked the way the shell would run it, as far as folders, loops and tests on
# node_modules say which install runs where. Not told: a folder in a value this command does not hold ($X, $(…)), an install
# started by a script.
NPM_WRITES = {"ci", "clean-install", "ic", "install-clean", "install", "i", "in", "ins", "add", "install-test", "it", "install-ci-test", "cit",
              "update", "up", "upgrade", "uninstall", "un", "unlink", "remove", "rm", "r", "prune", "dedupe", "ddp", "rebuild", "rb",
              "link", "ln", "audit fix"}
NPM_VALUE = {"--prefix", "-C", "--dir", "--cwd", "-w", "--workspace", "--filter", "-F", "--registry", "--cache", "--loglevel", "--userconfig",
             "--omit", "--include", "--location", "--fetch-timeout", "--fetch-retries", "--maxsockets", "--tag", "--script-shell"}
NPM_NOT_HERE = {"-g", "--global", "--dry-run", "--package-lock-only", "--lockfile-only", "--help", "-h", "--version", "-v"}
RUNNERS = {"volta", "mise", "asdf", "fnm", "nvm"}   # they pick a Node, then run the rest
WRAP_VALUE = {"env": {"-u", "--unset", "-C", "--chdir"}, "timeout": {"-s", "--signal", "-k", "--kill-after"}, "sudo": {"-u", "-g"},
              "gtimeout": {"-s", "--signal", "-k", "--kill-after"}, "xargs": {"-I", "-n", "-P", "-L"}, "exec": {"-a"},
              "taskpolicy": {"-c", "-d", "-g", "-t", "-l", "-p", "-m"}, "script": {"-t", "-T"},
              **{r: {"--node", "--npm", "--using"} for r in RUNNERS}}
SHELL_KEYS = {"if", "then", "elif", "else", "fi", "while", "until", "do", "done", "{", "}", "!"}
FILE_TESTS = {"-d": os.path.isdir, "-e": os.path.exists, "-L": os.path.islink, "-h": os.path.islink, "-f": os.path.isfile, "-s": os.path.exists,
              "-r": os.path.exists, "-x": os.path.exists}
class Linked(Exception):
    pass
class Place:   # what a subshell gets a copy of
    def __init__(self, cwd, known=None, picks=False, stack=(), back=None):
        self.cwd, self.known, self.picks, self.stack, self.back = cwd, dict(known or {}), picks, list(stack), back
    def copy(self):
        return Place(self.cwd, self.known, self.picks, self.stack, self.back)
    def value(self, word):   # None: holds a value that is not in this command, or one that a loop made endless
        word = re.sub(r"\$(?:\{(\w+)(?::?\?[^}]*)?\}|(\w+))", lambda m: (self.cwd or "\0") if "PWD" in m.groups() else self.known.get(m.group(1) or m.group(2), "\0"), word)
        return None if len(word) > 65536 or re.search(r"[\0$`]", word) else os.path.expanduser(word)
    def path(self, word):
        to = self.value(word)
        return None if to is None or (self.cwd is None and not os.path.isabs(to)) else os.path.join(self.cwd or "", to)
class NpmWalk:
    def __init__(self, text):
        self.text, self.steps, self.hint, self.hints, self.read = text, 2000, "", {}, {}   # steps: what all loops together may cost
        self.gone, self.made, self.new = set(), set(), set()   # links removed, folders with an own package.json, folders made
        self.links = {}   # links to a node_modules this command makes, and where they lead
    def run(self, s, at):
        if s not in self.read:
            self.read[s] = self.tokens(s)
        toks, ends = self.read[s]
        return self.walk(toks, ends, 0, len(toks), at)
    def tokens(self, s):
        """commands() with the shell's own words apart, and for each opening one: where it ends (an `if` also: its branches)."""
        toks, ends, opened = [], {}, []
        def close(kinds, i):
            if any(k in kinds for k, _, _ in opened):
                while True:
                    k, at, parts = opened.pop()
                    ends[at] = (i, parts)
                    if k in kinds:
                        break
        for t in commands(s, True):
            if isinstance(t, list):
                while t and (t[0][0] in SHELL_KEYS or (t[0][0] == "time" and len(t) > 1 and t[1][0] in SHELL_KEYS | {"for"})):
                    w = t[0][0]; t = t[1:]
                    if w in ("fi", "done", "}"):
                        close({"fi": ("if",), "done": ("for", "while", "until"), "}": ("{",)}[w], len(toks))
                    elif w in ("if", "while", "until", "{"):
                        opened.append((w, len(toks), []))
                    elif w in ("then", "elif", "else") and opened and opened[-1][0] == "if":
                        opened[-1][2].append(len(toks))
                    toks.append(w)
                if not t:
                    continue
                if t[0][0] == "for":
                    opened.append(("for", len(toks), []))
            elif t in (None, "$("):
                opened.append(("(", len(toks), []))
            elif t is False:
                close(("(",), len(toks))
            toks.append(t)
        for _, at, parts in opened:
            ends[at] = (len(toks), parts)
        return toks, ends
    def unit(self, toks, ends, i):   # the index after the command, or the whole pipeline or block, that starts at i
        n = len(toks)
        while i < n:
            if toks[i] in ("!", "\n"):
                i += 1; continue
            if toks[i] == "$(":   # stands before the command it is a word of
                i = ends[i][0] + 1; continue
            if i not in ends and (isinstance(toks[i], str) or toks[i] is False):
                return i
            i = ends[i][0] + 1 if i in ends else i + 1
            if i >= n or toks[i] != "|":
                break
            i += 1
        return min(i, n)
    def walk(self, toks, ends, i, end, at, piped=None):
        """Returns how the last command ended: True, False, or None when that cannot be known."""
        ok, outer, piped = None, [], piped or set()
        while i < end:
            t = toks[i]
            last = ends[i][0] if i in ends else i
            if (isinstance(t, list) or t in ("{", "if", "while", "until")) and last + 1 < end and toks[last + 1] == "|" and i not in piped:
                piped.add(i)   # all but the last part of a pipe run in a shell of their own
                self.walk(toks, ends, i, last + 1, at.copy(), piped)
                i = last + 1; continue
            if t is None or t == "$(":
                outer.append((t, at, ok)); at = at.copy()
            elif t is False:
                if outer:
                    kind, at, before = outer.pop()
                    ok = before if kind else ok
            elif t in ("||", "&&"):
                j = max(self.unit(toks, ends, i + 1), i + 1)
                if ok is None:   # the right side may not have run: only `x && false` and `x || true` are sure
                    right = self.walk(toks, ends, i + 1, min(j, end), at)
                    ok = right if right is (t == "||") else None
                if ok is not (t == "&&"):
                    i = j; continue
            elif t == "|":
                ok = None
            elif t == "!":
                j = max(self.unit(toks, ends, i + 1), i + 1)
                ok = self.walk(toks, ends, i + 1, min(j, end), at)
                ok = None if ok is None else not ok
                i = j; continue
            elif t == "if":
                close, parts = ends[i]
                cuts, done, ok, test = [i, *parts, close], False, None, None
                for a, b in zip(cuts, cuts[1:]):
                    if done:
                        break
                    if toks[a] in ("if", "elif"):
                        test = self.walk(toks, ends, a + 1, b, at)
                    elif toks[a] == "else" or test is not False:
                        self.walk(toks, ends, a + 1, b, at)
                        done = test is True
                i = close
            elif isinstance(t, list) and t[0][0] == "for":
                close, ok = ends[i][0], None
                for v in self.loop_words(t, at):
                    self.steps -= close - i
                    if self.steps <= 0:
                        v = None
                    if len(t) > 1:
                        at.known[t[1][0]] = "\0" if v is None else v
                    self.walk(toks, ends, i + 1, close, at)
                    if self.steps <= 0:
                        break
                i = close
            elif isinstance(t, list):
                ok = self.command([v for v, _ in t], at)
            i += 1
        return ok
    def loop_words(self, t, at):
        import glob, itertools
        out = []
        for v in [v for v, _ in t[3:]] if len(t) > 3 and t[2][0] == "in" else []:
            to = at.path(v) if re.search(r"[*?\[]", v) else None
            found = sorted(itertools.islice(glob.iglob(to), 200)) if to else []
            out += found or [at.value(v)]
        return out or [None]
    def command(self, vals, at):
        here, picks, k, name = at.cwd, False, 0, os.path.basename(vals[0])
        if name in ("[", "[[", "test") or (name in FILE_TESTS and vals[-1] == "]]"):   # [[ a && b ]] comes in two parts
            return self.file_test(vals if name not in FILE_TESTS else ["[[", *vals], at, True)
        if name in ("ls", "readlink"):
            plain = [v for v in vals[1:] if not v.startswith("-")]
            return self.file_test(["test", "-L" if name == "readlink" else "-e", *plain], at)
        if name in ("true", ":", "echo", "printf"):
            return True
        if name == "false":
            return False
        while k < len(vals):
            m = re.match(r"([A-Za-z_]\w*)=(.*)", vals[k], re.S)
            name = os.path.basename(vals[k])
            if m:
                at.known[m.group(1)] = at.value(m.group(2)) or "\0"
                at.picks = at.picks or m.group(1) == "PATH"
            elif name == "command" and re.match(r"-\w*[vV]", (vals[k + 1:] or [""])[0]):   # only asks where it is
                return None
            elif name == "eval":
                self.run(" ".join(vals[k + 1:]), at); return None
            elif name in RUNNERS or name in WRAPPERS or name in ("caffeinate", "heavy.sh", "corepack", "taskpolicy", "arch", "script", "export", "local", "declare", "typeset", "readonly"):
                if name in ("nvm", "fnm"):
                    at.picks = True
                if name in RUNNERS:
                    picks = True
                    if (vals[k + 1:] or [""])[0] in ("run", "exec", "x"):
                        k += 1
                while k + 1 < len(vals) and vals[k + 1].startswith("-"):
                    k += 1
                    if vals[k] in WRAP_VALUE.get(name, ()) or (name == "script" and re.fullmatch(r"-[a-zA-Z]+[tT]", vals[k])):   # -qt 0
                        k += 1
                        if vals[k - 1] in ("-C", "--chdir") and k < len(vals):
                            here = at.path(vals[k])
                k += name == "script"   # its file
            elif not (k and re.fullmatch(r"-\S*|v?\d[\d.]*[smhd]?|node@\S*", vals[k])):
                break
            k += 1
        if k >= len(vals):
            return True if re.match(r"\w+=|export$", vals[0]) and not any("\0" in v for v in vals) else None
        prog, rest = os.path.basename(vals[k]), vals[k + 1:]
        plain = [v for v in rest if not v.startswith("-")]
        if prog == "popd" or (prog == "cd" and rest[-1:] == ["-"]):
            at.cwd, at.back = (at.stack.pop() if at.stack else None) if prog == "popd" else at.back, at.cwd
        elif prog in ("cd", "pushd"):
            if prog == "pushd":
                at.stack.append(at.cwd)
            at.cwd, at.back = at.path(rest[-1] if rest else "~"), at.cwd
            return True if at.cwd and (os.path.isdir(at.cwd) or os.path.normpath(at.cwd) in self.new) else None
        elif prog == "mkdir":
            for p in filter(None, map(at.path, plain)):
                p = os.path.normpath(p)
                while not os.path.lexists(p) and p not in self.new:
                    self.new.add(p); p = os.path.dirname(p)
        elif prog in ("rm", "unlink", "mv"):   # the link itself, not what `link/` points to
            for p in filter(None, map(at.path, plain[:-1] if prog == "mv" else plain)):
                p = os.path.normpath(p) if not p.endswith("/") else p
                if os.path.basename(p) == "node_modules" and (os.path.islink(p) or p in self.links):
                    self.gone.add(p); self.links.pop(p, None)
        elif prog == "ln":
            for p in filter(None, map(at.path, plain[-1:] if len(plain) > 1 else ["."])):
                p = os.path.normpath(p)
                self.gone -= {p, os.path.join(p, "node_modules")}
                if plain and os.path.basename(plain[0].rstrip("/")) == "node_modules" and any(re.match(r"-\w*s|--symbolic", v) for v in rest):
                    p = p if os.path.basename(p) == "node_modules" else os.path.join(p, "node_modules")
                    self.links[p] = os.path.normpath(os.path.join(os.path.dirname(p), plain[0]))
        elif prog in ("sh", "bash", "zsh"):
            f = next((j for j, v in enumerate(rest) if re.fullmatch(r"-[a-zA-Z]*c", v)), None)
            if f is not None and f + 1 < len(rest):
                self.run(rest[f + 1], Place(here, at.known, at.picks or picks))
        else:
            if prog in ("npx", "bunx", "pnpx"):   # npx npm@10 ci, npx -p node@24 npm ci
                j = 0
                while j < len(rest) and rest[j].startswith("-"):
                    if rest[j] in ("-c", "--call") and j + 1 < len(rest):
                        self.run(rest[j + 1], Place(here, at.known, True)); return None
                    j += 2 if rest[j] in ("-p", "--package") else 1
                picks = picks or any(re.search(r"(?:^|=)node@", v) for v in rest[:j])
                if j >= len(rest):
                    return None
                prog, rest = rest[j].split("@")[0], rest[j + 1:]
            prog = re.sub(r"^(npm|pnpm|yarn|bun)@.*", r"\1", prog)   # corepack pnpm@9
            if prog in ("npm", "pnpm", "yarn", "bun"):
                self.package_manager(prog, rest, here, at, at.picks or picks)
        return None
    def file_test(self, vals, at, parts=False):   # only one plain test on something in node_modules, or a package.json that is there
        a = vals[1:]
        if vals[0] != "test":
            if a[-1:] == [{"[": "]", "[[": "]]"}.get(vals[0])]:
                a = a[:-1]
            elif not (parts and vals[0] == "[["):
                return None
        no = a[:1] == ["!"]
        a = a[no:]
        p = at.path(a[1]) if len(a) == 2 and a[0] in FILE_TESTS else None
        if p and os.path.basename(p) == "package.json" and os.path.isfile(p) and FILE_TESTS[a[0]](p):
            return not no
        if not p or "node_modules" not in p.split("/"):
            return None
        p = os.path.normpath(p)
        return (not any(p == g or p.startswith(g + "/") for g in self.gone) and FILE_TESTS[a[0]](p)) != no
    def package_manager(self, prog, rest, here, at, picks):
        op, j, fixed, elsewhere = None, 0, False, False
        while j < len(rest):
            name, eq, val = rest[j].partition("=")
            if name in NPM_VALUE and not (prog == "pnpm" and name == "-w"):   # there it means the root
                if not eq:
                    j += 1; val = rest[j] if j < len(rest) else ""
                if name in ("--prefix", "-C", "--dir", "--cwd"):
                    here, fixed = at.path(val), prog == "npm"   # npm takes that very folder, the others look up from it
                elsewhere = elsewhere or (name, val) == ("--location", "global")
            elif name in NPM_NOT_HERE:
                elsewhere = elsewhere or val != "false"
            elif (prog, op, name) == ("yarn", None, "workspace"):
                j += 1
            elif not name.startswith("-"):
                op = rest[j] if op is None else "audit fix" if (op, rest[j]) == ("audit", "fix") else op
            j += 1
        if op is None and prog == "yarn":
            op = "install"
        if here is None or elsewhere:
            return
        up = here = os.path.normpath(here)
        if op == "init":
            self.made.add(here)
        if op not in NPM_WRITES or (not fixed and self.brought(here)):
            return
        # npm's own way up: the nearest folder with a package.json or a node_modules
        while not fixed and up not in self.made and os.path.join(up, "node_modules") not in self.links \
                and not any(os.path.lexists(os.path.join(up, n)) for n in ("package.json", "node_modules")):
            if up == os.path.dirname(up):
                up = here; break
            up = os.path.dirname(up)
        if up in self.made and not os.path.lexists(os.path.join(up, "package.json")):
            return
        for top in (up, "" if fixed else workspace_root(up)):
            link = os.path.join(top, "node_modules")
            if top and link not in self.gone and (link in self.links or os.path.islink(link)):
                raise Linked(link + " is a link to " + (self.links.get(link) or os.path.realpath(link)))
        if not picks and not self.hint:
            if up not in self.hints:
                try:
                    self.hints[up] = node_hint(up)
                except Exception:   # a hint that fails never costs the refusal
                    self.hints[up] = ""
            self.hint = self.hints[up]
    def brought(self, p):   # a folder that is not there yet and comes with its own package.json (a clone, a template, one written here)
        if os.path.join(p, "node_modules") in self.links:
            return False
        if not os.path.lexists(os.path.join(p, "node_modules")):
            for to in re.findall(r">\s*[\"']?([^\s\"'>]+)/package\.json", self.text):
                to = os.path.expanduser(to)
                if "$" in to:   # its last part must do
                    same = os.path.basename(to) == os.path.basename(p)
                elif os.path.isabs(to):
                    same = os.path.realpath(to) == os.path.realpath(p)
                else:
                    same = p.endswith("/" + re.sub(r"^(?:\.\.?/)+", "", os.path.normpath(to)))
                if same:
                    return True
        if os.path.isdir(p):
            return False
        top = p
        while os.path.dirname(top) not in ("", top) and not os.path.lexists(os.path.dirname(top)):
            top = os.path.dirname(top)
        return bool(re.search(r"package\*?\.json", self.text)) if {p, top} & self.new else self.text.count(os.path.basename(top)) > 1
def npm_install(s, cwd):
    if not re.search(r"\b(?:p?npm|p?npx|yarn|bunx?)\b", s):
        return "", ""
    w = NpmWalk(s)
    try:
        w.run(s, Place(os.path.join(os.path.sep, cwd)))   # a call without a usable folder: nothing of ours is there
    except Linked as e:
        return str(e), ""
    return "", w.hint
def workspace_has(rel, patterns):   # as npm reads them: * stays inside one folder, ** does not, a later !pattern takes away
    has = False
    for p in patterns:
        p = re.sub(r"^\./|/+$", "", p.lstrip("!")) if not p.startswith("!") else "!" + re.sub(r"^\./|/+$", "", p[1:])
        rx = "".join({"**/": "(?:.*/)?", "**": ".*", "*": "[^/]*", "?": "[^/]", "{": "(?:", "}": ")", ",": "|"}.get(x, re.escape(x))
                     for x in re.findall(r"\*\*/|\*\*|.", p.lstrip("!"), re.S))
        if re.fullmatch(rx, rel):
            has = not p.startswith("!")
    return has
def workspace_root(pkg):   # npm in a workspace member fills the node_modules of the root
    up = os.path.dirname(pkg)
    while up != os.path.dirname(up):
        try:
            with open(os.path.join(up, "package.json")) as f:
                w = json.load(f).get("workspaces")
            w = w.get("packages") if isinstance(w, dict) else w
            if workspace_has(os.path.relpath(pkg, up), w or []):
                return up
        except (OSError, ValueError, AttributeError, TypeError):
            pass
        up = os.path.dirname(up)
    return ""
def node_fits(have, want):   # True also for a range this cannot read
    for alt in want.split("||"):
        ok = True
        part = r"(\^|~|>=|>|<=|<|=)?\s*v?(\d+(?:\.\d+)*)(?:\.[xX*])*"
        if not re.fullmatch(rf"\s*{part}(?:\s+{part})*\s*", alt):   # lts/*, 18 - 22, 20.0.0-rc.1
            return True
        for op, num in re.findall(part, alt):
            w = [int(x) for x in num.split(".")]
            cut = have[:len(w)]
            ok = ok and {"<": have < w, "<=": cut <= w, ">": cut > w, "~": have >= w and have[:2][:len(w)] == w[:2]}.get(
                op, have >= w and (op == ">=" or have[0] == w[0]))
        if ok:
            return True
    return False
NODE = []   # what `node --version` said, asked once
def node_hint(pkg):
    needs, up = [], pkg
    while not needs:
        for n in (".nvmrc", ".node-version"):
            try:
                needs.append((os.path.join(up, n), open(os.path.join(up, n)).read().strip())); break
            except OSError:
                pass
        if up == os.path.dirname(up):
            break
        up = os.path.dirname(up)
    def load(name):
        try:
            return json.load(open(os.path.join(pkg, name)))
        except (OSError, ValueError):
            return {}
    if not needs:
        own = load("package.json").get("engines")
        own = own.get("node") if isinstance(own, dict) else None
        needs = [("package.json", own)] if own else []
    if not needs:   # what the packages it names itself ask for; npm only warns about it
        packs = load("package-lock.json").get("packages") or {}
        root = packs.get("") or {}
        for n in {**(root.get("dependencies") or {}), **(root.get("devDependencies") or {})}:
            e = (packs.get("node_modules/" + n) or {}).get("engines")
            if isinstance(e, dict) and e.get("node"):
                needs.append((n, e["node"]))
    if not needs:
        return ""
    import subprocess
    if not NODE:
        NODE.append("")
        NODE[0] = subprocess.run(["node", "--version"], capture_output=True, text=True, timeout=5).stdout.strip()
    v = NODE[0]
    m = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)", v)
    if not m:
        return ""
    have = [int(x) for x in m.groups()]
    bad = [f"{who} asks for {want}" for who, want in needs if not node_fits(have, want)]
    return f"This shell runs Node {v[1:]}, but {'; '.join(bad[:3])}. Installed with the wrong Node the tests can turn red later: " \
           "put the right one first in PATH (ls ~/.nvm/versions/node) and install again." if bad else ""
# Claude Code asks for permission, bypass mode or not, when its parser cannot read a command (30/12 a session stood five hours).
# The shapes seen there: a zsh flag ${(…)…} and a ${ inside ${ (${#${=F}}); probed one by one. Refused before it asks, never
# rewritten. Text the outer shell does not expand ('...', $'...', comments, a quoted heredoc) passes.
UNREADABLE = re.compile(r"\$\{(?:\(|#?\$[{(]|~\$\{)")
def unreadable_shape(s):
    i, n, stack, pending = 0, len(s), [], []
    while i < n:
        ch = s[i]
        if ch == "\\":
            i += 2; continue
        if UNREADABLE.match(s, i):
            return True
        if stack and stack[-1] == '"':
            if ch == '"':
                stack.pop()
            elif s.startswith("$((", i) and s.find("))", i) >= 0:   # arithmetic in quotes: its << is a shift
                j = s.find("))", i)
                if UNREADABLE.search(s, i, j):
                    return True
                i = j + 2; continue
            elif s.startswith("$(", i):
                stack.append("("); i += 1
            i += 1; continue
        if s.startswith("$'", i):
            i = re.compile(r"(?:\\.|[^'\\])*", re.S).match(s, i + 2).end() + 1; continue
        if ch == "'":
            j = s.find("'", i + 1); i = n if j < 0 else j + 1; continue
        if ch == "#" and (i == 0 or s[i - 1] in " \t\n;&|("):
            j = s.find("\n", i); i = n if j < 0 else j; continue
        if s.startswith("((", i):   # arithmetic: its << is a shift, not a heredoc
            j = s.find("))", i)
            if j >= 0:
                if UNREADABLE.search(s, i, j):
                    return True
                i = j + 2; continue
        if s.startswith("<<<", i):
            i += 3; continue
        if s.startswith("<<", i):
            m = re.compile(r"""<<(-?)[ \t]*(?:'([^'\n]*)'|"([^"\n]*)"|(\\?)([^\s;&|<>()'"]+))""").match(s, i)
            if m:
                g = m.groups()
                pending.append((next(x for x in (g[1], g[2], g[4]) if x is not None), g[4] is not None and not g[3]))
                i = m.end(); continue
        if ch == '"' or ch == "(":
            stack.append(ch)
        elif ch == ")" and stack and stack[-1] == "(":
            stack.pop()
        elif ch == "\n" and pending:
            i += 1
            for term, expands in pending:
                while i < n:
                    j = s.find("\n", i); j = n if j < 0 else j
                    ln = s[i:j]; i = j + 1
                    if ln.strip(" \t") == term:
                        break
                    if expands and UNREADABLE.search(re.sub(r"\\.", "", ln)):
                        return True
            pending = []
            continue
        i += 1
    return False
none_ran = " Nothing in this command ran, not even what was chained before it (a commit, a push): run the rest again without this part."
if MASTER:
    if types_into_screen(strip_heredocs(c)):
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason":
            "Do not type into a session's screen (no Esc, no Enter, no answer): a prompt there is not yours to answer. "
            "Do not press anything; ask Andy in your own chat (ref/sessions.md §andy-word)." + none_ran}}))
    sys.exit(0)
unreadable = unreadable_shape(c)
raw = strip_heredocs(c, quoted=False)   # with its quotes: the SQL of a database command stands in them
c = strip_heredocs(c)
try:
    bare_browser = headless(c, str(d.get("cwd") or "."))
except Exception:
    bare_browser = False
try:
    npm_link, npm_hint = npm_install(c, str(d.get("cwd") or "."))
except Exception:
    npm_link, npm_hint = "", ""
plain = c   # with its quotes, without heredoc bodies: what guard_watch.py reads
# Code inside `sh -c "..."` counts; any other quoted text (a commit message, a grep pattern) does not.
c = re.sub(r"""(-c\s+)(["'])(.*?)\2""", lambda m: m.group(1) + " ; " + m.group(3) + " ; ", c, flags=re.S)
# cv: as the shell sees the words, double-quoted text kept (it expands $VAR), single-quoted text dropped
cv = re.sub(r"'[^']*'", "''", c)
cv = re.sub(r'"((?:\\.|[^"\\])*)"', lambda m: re.sub(r"[;&|\n`(]", " ", m.group(1)), cv, flags=re.S).replace('"', "")
c = re.sub(r'"(?:\\.|[^"\\])*"', '""', c, flags=re.S)
c = re.sub(r"'[^']*'", "''", c)
# the start of a simple command: line or separator, then any wrappers (sudo -n, env -i X=1, nice -n 5, time, command, then, do…)
wrap = r"(?:then|do|else|!|command|time|exec|nohup|nice(?:\s+-n\s*-?\d+)?|sudo(?:\s+-\S+)*|env(?:\s+-\S+)*(?:\s+\w+=\S*)*|xargs(?:\s+-\S+)*|timeout\s+\S+)"
start = r"(?:^|[;&|(`{]|\$\()\s*(?:" + wrap + r"\s+)*"
killer = re.search(start + r"(?:/usr/bin/|/bin/)?(?:pkill|killall)\b", c, re.M) \
    or re.search(r"\bpgrep\b[^;&\n]*\|\s*xargs\s+(?:-\S+\s+)*kill\b", c) \
    or re.search(start + r"kill\b[^;&\n]*(?:\$\(|`)\s*pgrep\b", c, re.M)
# a scratch worktree under the temp folders is the session's own (15-16/12: 4 denials of $scratchpad/wt-main)
scratch = re.compile(r"^(?:/private/tmp/|/tmp/|/private/var/folders/|/var/folders/)|/scratchpad/")
wt_rm = start + r"git(?:\s+-\S+(?:\s+\S+)?)*\s+worktree\s+remove\b"
wt_targets = [m.group(1) for m in re.finditer(wt_rm + r"(?:\s+-\S+)*\s+([^\s;&|)]+)", cv, re.M)]
# rm with an unguarded variable: an empty one turns `rm -rf $D/*` into `rm -rf /*`. In bypass mode it still raised a permission
# prompt that master declined (15-16/12: 10 PROMPT wakes, 4 declined, a done file lost with one).
rm_var = any(re.search(r"\$(?:\{[A-Za-z_]\w*(?!\w)(?!:\?)|[A-Za-z_])", re.sub(r"\d*[<>]>?&?\s*\S+", "", m.group(1)))
             for m in re.finditer(start + r"(?:/bin/)?rm\b([^;&|\n]*)", cv, re.M))
# Two rules of one project (29/12), only for a session working in it: other projects may need these commands.
#   - keychain: a throwaway keychain test crashed securityd and locked every session out of GitHub for 90 min (29/12 10:22)
#   - forced push: the rule was only prose in the briefs and three sessions tried --force-with-lease in one day (28/12)
schuco = re.search(r"/schuco(?:-wt)?(?:/|$)", str(d.get("cwd") or "")) or re.search(r"/schuco(?:-wt)?(?:/|\s|$)", cv)
keychain = re.search(start + r"(?:/usr/bin/)?security\b(?!\s*\(\))", c, re.M)
push = [m.group(1) for m in re.finditer(start + r"git(?:\s+-\S+(?:\s+[^\s-]\S*)?)*\s+push\b([^;&|\n]*)", cv, re.M)]
forced = any(re.search(r"(?:^|\s)(?:--force(?:-with-lease|-if-includes)?(?:=\S*)?|-[a-zA-Z]*f[a-zA-Z]*|--mirror|\+[^\s]+)(?=\s|$)", a) for a in push)
#   - one lander: push to main only for the item master named (allow.sh land <item>); before, two sessions could race
#   - live database: only SELECT, until master opens a permit for the item (allow.sh db-write); never the project left out by rule
allow = os.environ.get("MASTER_ALLOW_DIR") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "state", "allow")
item = re.search(r"/schuco-wt/([A-Za-z0-9.-]+)", str(d.get("cwd") or "") + " ") or re.search(r"/schuco-wt/([A-Za-z0-9.-]+)", cv)
item = item.group(1) if item else ""
def text(name):
    try:
        return open(os.path.join(allow, name)).read().strip()
    except OSError:
        return ""
to_main = any(re.search(r"(?:^|\s)\+?(?:[^\s:]*:)?(?:refs/heads/)?main(?=\s|$)", a) for a in push)
lander = text("lander")
db = re.search(r"\bd1\s+(?:execute|migrations\s+apply)\b[^;|\n]*--remote\b", c)
db_bad = ""
if db:
    sql = re.findall(r"""--command[=\s]+(?:"((?:\\.|[^"\\])*)"|'([^']*)'|(\S+))""", raw, re.S)
    reads = bool(sql) and all(re.match(r"\s*(?:SELECT|WITH|EXPLAIN|PRAGMA\s+(?:table_info|table_list|index_list))\b", "".join(q), re.I) for q in sql) \
        and not re.search(r"\b(?:INSERT|UPDATE|DELETE|REPLACE\s+INTO|DROP|ALTER|CREATE|TRUNCATE)\b", " ".join("".join(q) for q in sql), re.I) \
        and not re.search(r"--file\b", c) and "migrations" not in db.group(0)
    permit = text("db-write." + item).split(" ", 1)[0] if item else ""
    if "9f666de8" in raw and not re.search(r"(?:!=|<>|NOT\s+(?:LIKE|IN))[^;]{0,40}9f666de8", raw, re.I):
        db_bad = "Project 9f666de8 is left out by rule: do not read or write it." + none_ran
    elif not reads and not (permit.isdigit() and int(permit) > time.time()):
        db_bad = "The live database is read-only for sessions: write the SQL as --command \"SELECT ...\" . A write or a migration needs master's permit for this item (ask schuco-lead; partner data also needs Andy's own yes)." + none_ran
# New blocks come after these, through watched() in guard_watch.py: they observe first, and only master turns one on (30/12).
def watch():
    try:
        sys.dont_write_bytecode = True
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import guard_watch
        stop = guard_watch.saved(raw, str(d.get("cwd") or "."), item) if schuco and not db_bad else ""
        return stop or guard_watch.suites(plain, str(d.get("cwd") or "."), lander, globals())
    except Exception:
        return ""
if schuco and db_bad:
    print(db_bad)
elif schuco and to_main and (not item or item != lander):
    print("Only one session lands at a time and it is " + (lander or "nobody") + " now. Push your own branch; ask schuco-lead for the landing." + none_ran)
elif schuco and keychain:
    print("No `security` command in this project: a keychain test crashed securityd on 29/12 and every session lost GitHub. Take a login from a 600 file under ~/Keys, or ask master." + none_ran)
elif schuco and forced:
    print("No forced push in this project. Merge origin/main into your branch and push without force; if the push is refused, fetch and merge again." + none_ran)
elif killer:
    print("Do not use pkill / killall / pgrep | xargs kill: this Mac is shared and they killed other sessions processes three times (03-06/12). Kill only the exact pid of a process you started yourself (kill <pid>; your last background job: kill $!)." + none_ran)
elif re.search(wt_rm, c, re.M) and not (wt_targets and all(scratch.search(t) and ".." not in t.split("/") and not re.search(r"[$`]", t) for t in wt_targets)):
    print("Do not remove worktrees yourself: git-ignored test inputs were lost that way (03/12). Report done; master removes the worktree after checking its ignored files. (A scratch worktree of your own under /private/tmp or the scratchpad may go: give its literal path.)" + none_ran)
elif rm_var:
    print('rm with a bare variable: if it is empty the path becomes /… . Write "${VAR:?}"/name (stops when VAR is empty) or a literal absolute path, and keep the rm in its own call.' + none_ran)
elif bare_browser:
    print("Headless Chrome and walks run only through heavy.sh: ~/.claude/skills/master/heavy.sh node walk.mjs . It holds the machine slot and stops a job that eats the memory (31/12: a walk took 55 GB and the whole Mac went down)." + none_ran)
elif npm_link:
    print(npm_link + ": npm would empty or change that folder for everybody who uses it "
          "(31/12: the main checkout lost its packages). If this branch needs its own packages, take the link away first, in its own call "
          "(rm with the literal path, no slash at the end), then run npm again; if it does not, use what is there." + none_ran)
elif unreadable:
    print("Claude Code would stop on a permission prompt at ${(…) or a ${ inside ${ (it cannot read them) and the session would stand until somebody answers: split it: one plain command per call, edits with the Edit tool (or put the logic in a script file and run that)." + none_ran)
elif stop := watch():
    print(stop + none_ran)
elif npm_hint:
    print("hint: " + npm_hint)   # session-guard.sh says it beside the command, which still runs
