# Created by Andy
# The rules of session-guard.sh (kept apart so its quotes need no shell escaping). Prints the deny reason, or nothing.
import json, re, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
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
c = strip_heredocs(c)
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
none_ran = " Nothing in this command ran, not even what was chained before it (a commit, a push): run the rest again without this part."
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
if killer:
    print("Do not use pkill / killall / pgrep | xargs kill: this Mac is shared and they killed other sessions processes three times (03-06/12). Kill only the exact pid of a process you started yourself (kill <pid>; your last background job: kill $!)." + none_ran)
elif re.search(wt_rm, c, re.M) and not (wt_targets and all(scratch.search(t) and ".." not in t.split("/") and not re.search(r"[$`]", t) for t in wt_targets)):
    print("Do not remove worktrees yourself: git-ignored test inputs were lost that way (03/12). Report done; master removes the worktree after checking its ignored files. (A scratch worktree of your own under /private/tmp or the scratchpad may go: give its literal path.)" + none_ran)
elif rm_var:
    print('rm with a bare variable: if it is empty the path becomes /… . Write "${VAR:?}"/name (stops when VAR is empty) or a literal absolute path, and keep the rm in its own call.' + none_ran)
