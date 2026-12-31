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
SHELL_WORD = re.compile(r"(?:^|[\s/|;&(])(?:(?:ba|z|da|k|c|tc|fi)?sh|ssh)(?=[\s;&|)]|$)")
def strip_heredocs(s):
    out, i, n, q, pending, line_start = [], 0, len(s), None, [], 0
    while i < n:
        ch = s[i]
        if q:
            if ch == "\\" and q == '"' and i + 1 < n:
                out.append(s[i:i + 2]); i += 2; continue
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
        if ch == "\n" and pending:
            keep = bool(SHELL_WORD.search(s[line_start:i]))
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
def commands(s):
    """The simple commands of a command line, each a list of (word, holds an expansion), those inside $( ) and `` too.
    A redirection and its target are not words of the command."""
    cmds, n = [], len(s)
    def parse(i, stop):   # reads to the closing `stop` (")" or "`"), returns the index after it
        cur, w, dyn, has, skip, depth = [], [], False, False, False, 0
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
                dyn, has = True, True; i = parse(i + 2, ")")
            elif ch == "`":
                dyn, has = True, True; i = parse(i + 1, "`")
            elif ch in ";&|()\n":
                depth += 1 if ch == "(" else -1 if ch == ")" and depth else 0
                end_cmd(); i += 1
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
                        dyn = True; i = parse(i + 2, ")")
                    elif s[i] == "`":
                        dyn = True; i = parse(i + 1, "`")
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
c = strip_heredocs(c)
try:
    bare_browser = headless(c, str(d.get("cwd") or "."))
except Exception:
    bare_browser = False
raw = c   # with its quotes: the SQL of a database command stands in them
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
elif unreadable:
    print("Claude Code would stop on a permission prompt at ${(…) or a ${ inside ${ (it cannot read them) and the session would stand until somebody answers: split it: one plain command per call, edits with the Edit tool (or put the logic in a script file and run that)." + none_ran)
