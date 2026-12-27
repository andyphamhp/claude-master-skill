#!/usr/bin/env python3
# Created by Andy
# Looks for secrets in the lines a commit would ADD, and never prints the value found (27/12: a client chat held a password
# line that had to be masked by hand). Idea adapted from master-agent-app, MIT © Quang Tran Minh.
#
# usage: secret-scan.py <path>...            the added lines of these paths against HEAD, new files included (run in the repo)
#        secret-scan.py --message <text>     one text (a commit subject)
#        secret-scan.py --history <n>        the added lines of the last n commits of this repo (to measure false hits)
# Prints one "<file>:<line> <kind>" per hit. exit 0 none, 1 hits, 2 could not look (the caller stops too).
# .claude/master/secret-allow.tsv in the repo, for a false hit: "<file glob><TAB><regex the line matches>", # comments.
import fnmatch
import re
import subprocess
import sys

KINDS = [
    ("private key", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY[A-Z ]*-----")),
    ("GitHub token", re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})")),
    ("sk- key", re.compile(r"\bsk-(?=[A-Za-z0-9_-]*\d)[A-Za-z0-9_-]{20,}")),
    ("Slack token", re.compile(r"\bxox[abposr]-[A-Za-z0-9-]{10,}")),
    ("AWS key", re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b")),
    ("JWT", re.compile(r"\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{8,}")),
]
URL = re.compile(r"[a-z][a-z0-9+.-]*://[^/\s:@\"'`]*:([^/\s@\"'`]+)@", re.I)
# "Password: x", DB_PASSWORD=x, "api_key": "x", **Token**: `x`, "mật khẩu là x", "mật khẩu đăng nhập: x" (up to 3 words between)
NAMED = re.compile(
    r"(?<![A-Za-z0-9])[\w-]*?(passwords?|passwd|pwd|(?<![\w-])pass(?![\w-])|(?<![\w-])mk(?![\w-])|mật khẩu|mat khau"
    r"|token|secret|api[ _-]?key|access[_-]?key)[\w-]*"
    r"[\"'`*\]]*((?:[ \t]+[^\W\d_]+){0,3})(\s*[:=]\s*|\s+là\s+)[\"'`*]*([^\s\"'`]+)", re.I)
# a mask anywhere in the value, or a value that is wholly a placeholder; a real password may hold $ ( ) < > { } [ ]
MASKED = re.compile(r"…|\.\.\.|x{4,}|X{4,}|•{3,}|redacted|masked|example", re.I)
PLACEHOLDER = re.compile(r"^(?:\$\{|\$\(|\$[A-Za-z_]\w*$|[<{(\[]|[xX•*]+$)")
CALL = re.compile(r"^[A-Za-z_][\w.?]*[(\[]")


def masked(value):
    return bool(MASKED.search(value) or PLACEHOLDER.match(value))


def code(value):
    """a call or an index, cut where the line has a space, quote or comma: z.string().min(8), headers["""
    return bool(CALL.match(value) and (value[-1] in "()[]{" or value.count("(") != value.count(")")))


def real_value(name, words, separator, value):
    password = name.lower().startswith(("pass", "pwd", "mk", "mật", "mat"))
    # a password may hold , ; | *; a token or key ends there, and so does a minified list of assignments (mk=9.9,ab=1;…)
    if not password or re.search(r"[,;][A-Za-z_$][\w$]*=", value):
        value = re.split(r"[*|,;]", value)[0]
    value = value.rstrip(".:!?,;|*")
    if len(value) < 6 or masked(value) or code(value):
        return False
    if "://" in value or value.startswith(("/", "./", "../", "~")):
        return False
    # env.TOKEN, form.password2: code, not a value. "Mật khẩu: Nguyen.van2024" is a password written for a person
    if (not password or "=" in separator) and re.fullmatch(r"[A-Za-z_]\w*(\.[A-Za-z_]\w*)+", value):
        return False
    if words and re.fullmatch(r"(?=\d*[a-f])[0-9a-f]{7,40}", value):  # "gates pass at commit: 6c4cb7b"
        return False
    if value.isdigit():  # "token: 150000" is a count; a password may be digits only
        return password
    letter = re.search(r"[^\W\d_]", value)
    return bool(letter and (re.search(r"\d", value) or re.search(r"[!@#%^&]", value)))


def named_secret(line):
    """every keyword is judged: not finditer, whose match takes the words and the value after it along
    ("secret password: …", "PASSWORD=$X;API_TOKEN=…" hide the second keyword)"""
    pos = 0
    while m := NAMED.search(line, pos):
        if real_value(*m.groups()):
            return True
        pos = m.end(1)
    return False


def kinds_in(line):
    found = [kind for kind, rx in KINDS if rx.search(line)]
    if any(not masked(m.group(1)) and len(m.group(1)) >= 4 for m in URL.finditer(line)):
        found.append("password in a URL")
    if named_secret(line):
        found.append("password / token / secret value")
    return found


def git(*args):
    r = subprocess.run(["git", "-c", "core.quotepath=false", *args], capture_output=True)
    if r.returncode != 0:
        sys.exit(f"git {args[0]}: {r.stderr.decode('utf-8', 'replace').strip()[:200]}")
    return r.stdout.decode("utf-8", "replace")


def added(diff):
    """(commit, file, line number, text) of every added line of a -U0 diff; "commit " lines come from --history."""
    commit, path, number, header = "", None, 0, False
    for line in diff.split("\n"):
        if line.startswith("commit "):
            commit = line[7:] + ":"
        elif line.startswith("diff --git "):
            header, path = True, None
        elif header and line.startswith("+++ "):
            if not line.startswith("+++ b/") and line != "+++ /dev/null":
                sys.exit("secret-scan: git quotes a changed file's name, its lines cannot be read: rename the file")
            path = line[6:].rstrip("\t") if line.startswith("+++ b/") else None
        elif line.startswith("@@ "):
            header, number = False, int(re.match(r"@@ -\S+ \+(\d+)", line).group(1))
        elif not header and line.startswith("+") and path:
            yield commit, path, number, line[1:]
            number += 1


DIFF = ["-U0", "--no-color", "--no-renames", "--no-ext-diff", "--no-textconv", "--src-prefix=a/", "--dst-prefix=b/"]


def of_paths(paths):
    head = "HEAD"
    if subprocess.run(["git", "rev-parse", "-q", "--verify", "HEAD"], capture_output=True).returncode != 0:
        head = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"  # the empty tree: a repo with no commit yet
    yield from added(git("diff", *DIFF, head, "--", *paths))
    top = git("rev-parse", "--show-toplevel").strip()
    for name in git("ls-files", "--others", "--exclude-standard", "--full-name", "-z", "--", *paths).split("\0"):
        if not name:
            continue
        with open(f"{top}/{name}", "rb") as f:
            data = f.read()
        if b"\0" in data[:8000]:
            continue
        for number, line in enumerate(data.decode("utf-8", "replace").split("\n"), 1):
            yield "", name, number, line


def allow_list():
    top = git("rev-parse", "--show-toplevel").strip()
    rules = []
    try:
        with open(f"{top}/.claude/master/secret-allow.tsv", encoding="utf-8") as f:
            for row in f.read().split("\n"):
                if row and not row.startswith("#") and "\t" in row:
                    glob, pattern = row.split("\t", 1)
                    rules.append((glob, re.compile(pattern)))
    except FileNotFoundError:
        pass
    return rules


def main(argv):
    if not argv:
        print("usage: secret-scan.py <path>... | --message <text> | --history <n>", file=sys.stderr)
        return 2
    if argv[0] == "--message":
        kinds = kinds_in(argv[1])
        for kind in kinds:
            print(f"commit subject: {kind}")
        return 1 if kinds else 0
    if argv[0] == "--history":
        lines = added(git("log", "-n", argv[1], "--no-merges", "--format=commit %h", "-p", *DIFF))
    else:
        lines = of_paths(argv)
    allowed, hits = allow_list(), 0
    for commit, path, number, text in lines:
        if any(fnmatch.fnmatch(path, glob) and rx.search(text) for glob, rx in allowed):
            continue
        for kind in kinds_in(text):
            print(f"{commit}{path}:{number} {kind}")
            hits += 1
    return 1 if hits else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    try:
        sys.exit(main(sys.argv[1:]))
    except SystemExit as e:
        if isinstance(e.code, str):
            print(e.code, file=sys.stderr)
            sys.exit(2)
        raise
    except Exception as e:  # never a traceback: a message could carry the line
        print(f"secret-scan error: {type(e).__name__}", file=sys.stderr)
        sys.exit(2)
