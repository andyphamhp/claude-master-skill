# Created by Andy
"""tidy.sh's work. Why (30/12): 105 finished cloud sessions filled Andy's sidebar, 592 scratch folders took 50 GB.

What --do removes; ALL conditions of a kind must hold, and anything that cannot be read counts as "keep":
  scratch    <root>/s/<12 digits> or <root>/<encoded cwd>/<session id>. The owner is the session whose transcript records the
             folder as its own scratchpad (attachment.snapshot.scratchpadDirectory; a mention is no ownership), or whose id is
             the folder's name. Every owner worked in this repo or its <repo>-wt, has ended, and neither its transcript nor any
             file inside changed for 7 days; no session of another project records it, no live session names it; no process has a
             file open there or names it; no link of a worktree or of another scratch folder leads there; no text of the repo
             (all worktrees, unmerged branches, stashes), of master's state or memory holds its id; it holds no mount and no git
             checkout (a build's package checkout without commits or edits of its own does not count). Sessions, processes and the
             folder itself are looked at again right before each removal; links, texts and what live sessions name again when
             that look is 5 minutes old: one written since is missed.
             NOT seen: a text that names a file there without the folder's id ("$scratchpad/x").
  worktree   directly under <repo>-wt, no live session named like it or working in it, and worktree-done.sh --careful agrees.
  branch     local, merged into origin's main, named andy-<date>-<item> (item-open.sh's name), not checked out, no live session of
             that item. Its commit is logged: `git branch <name> <sha>` brings it back.
             Commits only the reflog of a worktree or branch has are first kept under refs/tidy/<name>/<sha>, or it stays.
  process    parent gone, an hour old (10 minutes for --item), a program that only serves or runs unit tests (see server()) or
             headless Chrome, any other job is only listed; started by an ended session of this project (its environment says
             which) whose own process is gone. Stopped by exact pid. Never claude, screen or a watcher.
Never: origin branches, another project's or unknown owner's things (counted as "owner unknown"), *-keep folders."""
import collections, fcntl, json, mmap, os, re, shutil, stat, subprocess, sys, time

HOME = os.path.expanduser("~")
UID = os.getuid()
UUID = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
BRANCH = re.compile(r"andy-\d{4}-\d\d-\d\d-(.+)")
PACKAGES = re.compile(r"/(SourcePackages|\.build)/(checkouts|repositories)/[^/]+$")
PAD = re.compile(rb'"scratchpadDirectory"\s*:\s*"([^"]*)')
UUID_TAIL = re.compile(rb"-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")  # starts with a fixed character: fast
DIGITS = bytes(48 if 48 <= i <= 57 else 32 for i in range(256))
NOT_TEXT = re.compile(r"\.(png|jpe?g|gif|webp|pdf|dxf|dwg|zip|gz|mp4|mov|m4a|ico|woff2?|glb|ipa|bin|wasm)$", re.I)
CHROME = ("Google Chrome", "Google Chrome for Testing", "Chromium", "chrome-headless-shell")
NEVER = re.compile(r"claude|screen|tmux|watch|daemon", re.I)


class Unsure(Exception):
    """Something could not be read, so nothing that depends on it is removed."""


def setting(name, default):
    value = os.environ.get("MASTER_TIDY_" + name)
    if not value and os.environ.get("MASTER_TEST_RUN"):
        sys.exit(f"tidy: a test run must set MASTER_TIDY_{name}")  # a test never reaches the real folders
    return os.path.realpath(value or default)


def number(name, default):
    return int(os.environ.get("MASTER_TIDY_" + name) or default)


def run(*args, ok=(0,), data=None):
    try:
        r = subprocess.run(args, capture_output=True, input=data, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise Unsure(f"{os.path.basename(args[0])} did not work ({type(e).__name__})")
    if r.returncode not in ok:
        raise Unsure(f"{os.path.basename(args[0])} {args[3] if args[0] == 'git' else ''} exit {r.returncode}")
    return r.stdout


def text(*args, **kw):
    return run(*args, **kw).decode(errors="replace")


def encoded(path):
    return re.sub(r"[^A-Za-z0-9]", "-", path)


def under(path, folder):
    return path == folder or path.startswith(folder + "/")


def hops(link):
    """Every link on the way and the place it ends: removing any of them breaks it."""
    way, at, rest = [], "", link.split("/")
    while rest:
        part = rest.pop(0)
        if part in ("", "."):
            continue
        if part == "..":
            at = os.path.dirname(at.rstrip("/")).rstrip("/")
            continue
        step = f"{at}/{part}"
        if len(way) < 64 and os.path.islink(step):
            way.append(step)
            to = os.readlink(step)
            rest = to.split("/") + rest
            at = "" if to.startswith("/") else at
        else:
            at = step
    return way + [at]


def packages(folder):
    """The links directly in a node_modules and in its @scopes."""
    links, todo = [], [folder]
    while todo:
        at = todo.pop()
        try:
            for e in os.scandir(at):
                if e.is_symlink():
                    links.append(e.path)
                elif at == folder and e.name.startswith("@") and e.is_dir():
                    todo.append(e.path)
        except FileNotFoundError:
            pass  # that one is gone
        except OSError:
            raise Unsure("a node_modules cannot be read, so not every link is known")
    return links


def alive(pid):
    try:
        os.kill(int(pid), 0)
    except ProcessLookupError:
        return False
    except (PermissionError, OverflowError):
        pass
    return True


def server(command):
    """Is it a program that only serves or runs unit tests, by the program and its subcommand, never by a word further on: a deploy,
    an upload, a build or a script stopped halfway is a loss."""
    program = command.split(" --", 1)[0]
    if os.path.basename(program) in CHROME and os.path.isfile(program):  # not a script that is given Chrome's path
        return "--headless" in command and "--user-data-dir=" in command
    tool, *args = command.split()
    tool = os.path.basename(tool)
    if re.fullmatch(r"python[\d.]*", tool, re.I):
        return args[:2] == ["-m", "http.server"]
    if tool == "node":
        while args and args[0].startswith("-"):
            flag = args.pop(0)
            if flag == "--test":
                return True
            if flag in ("--import", "--require", "-r", "--loader", "--env-file", "--conditions", "-C"):
                args = args[1:]
            elif "=" not in flag and flag not in ("--no-warnings", "--enable-source-maps", "--expose-gc"):
                return False  # it may take the next word
        if not args:
            return False
        script = args.pop(0)
        package = re.findall(r"/node_modules/(?:\.bin/)?((?:@[^/]+/)?[^/]+)", script)
        tool = package[-1] if package else re.sub(r"\.[cm]?js$", "", os.path.basename(script))
    if tool == "vite":
        return args[:1] in (["dev"], ["serve"], ["preview"]) or not (args and not args[0].startswith("-") or {"build", "optimize"} & set(args))
    return (tool in ("vitest", "jest") or tool == "wrangler" and (args[:1] == ["dev"] or args[:2] == ["pages", "dev"])
            or tool in ("workerd", "webpack") and args[:1] == ["serve"]
            or tool == "esbuild" and any(re.match(r"--(serve|service)\b", a) for a in args)
            or tool in ("playwright", "@playwright/test") and args[:1] in (["test-server"], ["show-report"]))


def ids_in(data):
    """Every folder id (12 digits, or a session id) in some bytes. One too many does no harm: a found id only protects."""
    found = set()
    for start in range(0, len(data), 64 << 20):
        part = data[max(0, start - 64):start + (64 << 20)]
        digits = part.translate(DIGITS)
        at = digits.find(b"0" * 12)
        while at >= 0:
            end = digits.find(b" ", at)
            end = len(part) if end < 0 else end
            if end - at == 12 or end == len(part) or at == 0:
                found.update((part[at:at + 12].decode(), part[end - 12:end].decode()))
            at = digits.find(b"0" * 12, end)
        for m in UUID_TAIL.finditer(part):
            found.add(part[max(0, m.start() - 8):m.end()].decode("ascii", "replace"))
    return found


def matches(path, look):
    """What look finds in a file, read without loading it."""
    with open(path, "rb") as h:
        if not os.fstat(h.fileno()).st_size:
            return []
        with mmap.mmap(h.fileno(), 0, access=mmap.ACCESS_READ) as m:
            return look(m)


def size(kb):
    return f"{kb / 1048576:.1f} GB" if kb >= 1048576 else f"{kb // 1024} MB" if kb >= 1024 else f"{kb} KB"


def du(*paths):
    """KB. du's exit code is not used: a file that disappears meanwhile must not hide the size."""
    r = subprocess.run(["du", "-skxc", *paths], capture_output=True, text=True).stdout.split("\n")
    return next((int(line.split("\t")[0]) for line in reversed(r) if line.endswith("\ttotal")), 0)


class Tidy:
    def __init__(self, master, repo, do, item):
        self.master, self.do, self.item = master, do, item
        self.repo = os.path.realpath(repo)
        self.wt = self.repo + "-wt"
        self.now = number("NOW", time.time())
        self.days = number("DAYS", 7)
        self.root = setting("SCRATCH", f"/private/tmp/claude-{UID}")
        self.projects = setting("PROJECTS", HOME + "/.claude/projects")
        self.registry = setting("SESSIONS", HOME + "/.claude/sessions")
        self.memory = setting("MEMORY", f"{HOME}/.claude/projects/{encoded(self.repo)}/memory")
        self.here = os.path.dirname(os.path.realpath(__file__))
        self.state = os.environ.get("MASTER_STATE_DIR") or self.here + "/state"
        self.bad, self.freed, self.done = 0, 0, 0

    # ---- what is known

    def live_sessions(self):
        """session id -> (name, cwd) of every live session, any project (their ids only protect). Read again before a removal."""
        found, self.live_pids = {}, set()
        try:
            files = [f for f in os.listdir(self.registry) if f.endswith(".json")]
        except OSError:
            raise Unsure("the session registry cannot be read")
        for f in files:
            for attempt in (1, 2):
                try:
                    with open(f"{self.registry}/{f}", encoding="utf-8") as h:
                        row = json.load(h)
                    if alive(row["pid"]):
                        self.live_pids.add(int(row["pid"]))
                        found[row["sessionId"]] = (row.get("name") or "", row.get("cwd") or "")
                    break
                except FileNotFoundError:
                    break  # the session ended just now
                except (OSError, ValueError, KeyError, TypeError):
                    if attempt == 2:
                        raise Unsure(f"the session registry has a file that cannot be read ({f})")
                    time.sleep(0.3)  # it was being written
        if not found:  # the one that runs this is alive: an empty registry is a moved one
            raise Unsure("the session registry shows no live session")
        return found

    def read_transcripts(self):
        """self.sessions: id -> {file, cwd, pad} for this project; by the cwd in the transcript, the folder name only narrows."""
        self.sessions, self.unclear, self.read = {}, set(), set()
        start = encoded(self.wt + "/" + self.item) if self.item else encoded(self.repo)
        try:
            dirs = [d for d in os.listdir(self.projects) if d == start or d.startswith(start + "-")]
        except OSError:
            raise Unsure("the transcripts cannot be read")
        for d in dirs:
            for f in os.listdir(f"{self.projects}/{d}"):
                if not re.fullmatch(UUID + r"\.jsonl", f):
                    continue
                path, cwd, pads = f"{self.projects}/{d}/{f}", None, set()
                with open(path, "rb") as h:
                    for line in h:
                        if (cwd is None and b'"cwd"' in line) or b'"scratchpadDirectory"' in line:
                            try:
                                row = json.loads(line)
                            except ValueError:  # cut off: whose folder it is cannot be told
                                self.unclear.update(ids_in(line))
                                continue
                            cwd = cwd or row.get("cwd")
                            if row.get("type") == "attachment":
                                snapshot = (row.get("attachment") or {}).get("snapshot")
                                pad = snapshot.get("scratchpadDirectory") if isinstance(snapshot, dict) else None
                                if pad:
                                    pads.add(pad)
                if cwd and (under(cwd, self.wt + "/" + self.item) if self.item else under(cwd, self.repo) or cwd.startswith(self.wt + "/")):
                    self.read.add(path)
                    twin = self.sessions.get(f[:-6])  # the same session in two folders: the newer file, the scratchpads of both
                    if twin:
                        pads |= twin["pads"]
                        path = max(path, twin["file"], key=lambda p: os.stat(p).st_mtime)
                    self.sessions[f[:-6]] = {"file": path, "cwd": cwd, "pads": pads}

    def others(self, live):
        """(ids of folders that sessions of other projects record as theirs, ids that a live session names). They only protect."""
        foreign, named = set(), set()
        for d in os.listdir(self.projects):
            if not os.path.isdir(f"{self.projects}/{d}"):
                continue
            for f in os.listdir(f"{self.projects}/{d}"):
                if f.endswith(".jsonl"):
                    path, sid = f"{self.projects}/{d}/{f}", f[:-6]
                    if path not in self.read:
                        for pad in matches(path, PAD.findall):
                            foreign.update(ids_in(pad))
                        if sid in self.sessions:  # the same session also worked elsewhere
                            foreign.update({sid}, *(ids_in(pad.encode()) for pad in self.sessions[sid]["pads"]))
                    if sid in live:
                        named.update(matches(path, ids_in))
                        for folder, _, names in os.walk(f"{self.projects}/{d}/{sid}"):  # its subagents
                            for name in names:
                                if name.endswith(".jsonl"):
                                    named.update(matches(f"{folder}/{name}", ids_in))
        return foreign, named

    def open_files(self):
        """[(pid, kind, path)] of this user's processes, once."""
        tool = os.environ.get("MASTER_TIDY_LSOF") or "/usr/sbin/lsof"
        out = text(tool, "-n", "-P", "-w", "-u", str(UID), "-F", "pfn", ok=(0, 1))
        rows, pid, kind = [], 0, ""
        for line in out.splitlines():
            if line[:1] == "p":
                pid = int(line[1:])
            elif line[:1] == "f":
                kind = line[1:]
            elif line[:1] == "n":
                rows.append((pid, kind, line[1:]))
        if not any(p == os.getpid() for p, _, _ in rows):
            raise Unsure("lsof does not list the open files")
        return rows

    def worktrees(self):
        out = text("git", "-C", self.repo, "worktree", "list", "--porcelain")
        return [line[9:] for line in out.splitlines() if line.startswith("worktree ")]

    def main_ref(self):
        for b in ("main", "master"):
            ref = f"refs/remotes/origin/{b}"
            if subprocess.run(["git", "-C", self.repo, "rev-parse", "-q", "--verify", ref], capture_output=True).returncode == 0:
                return ref
        raise Unsure("no origin/main")

    def cited(self, ids):
        """Which of these ids stand in a text of the project. Each distinct file version is read once, however many branches hold it."""
        hits = set()
        scan = lambda data: hits.update(ids_in(data))
        main, trees = self.main_ref(), [w for w in self.worktrees() if os.path.isdir(w)]
        refs = text("git", "-C", self.repo, "for-each-ref", "--format=%(objectname)", "--no-merged", main, "refs/heads", "refs/remotes").split()
        refs += [text("git", "-C", w, "rev-parse", "HEAD").strip() for w in trees] + [main]
        for stash in text("git", "-C", self.repo, "stash", "list", "--format=%H").split():
            refs += text("git", "-C", self.repo, "rev-parse", stash, stash + "^@").split()  # the third parent holds untracked files
        blobs = set()
        for ref in dict.fromkeys(refs):
            for line in text("git", "-C", self.repo, "ls-tree", "-r", "-z", ref).split("\0"):
                if line:
                    meta, name = line.split("\t", 1)
                    if meta.split()[1] == "blob" and not NOT_TEXT.search(name):
                        blobs.add(meta.split()[2])
        blobs = sorted(blobs)
        for i in range(0, len(blobs), 1000):
            scan(run("git", "-C", self.repo, "cat-file", "--batch", data="\n".join(blobs[i:i + 1000]).encode() + b"\n"))
        files = []
        for w in trees:  # what is not committed
            for more in ([], ["--ignored", "--", "docs", ".claude"]):
                for line in text("git", "-C", w, "status", "--porcelain", "-z", "--no-renames", "-uall", *more).split("\0"):
                    if line:
                        files.append(f"{w}/{line[3:]}")
        for folder in (self.state, self.memory):  # not what runs wrote: gate logs, and this script's own log
            if os.path.isdir(folder):
                files += [f"{folder}/{f}" for f in os.listdir(folder) if f not in ("gates-logs", "gates-cache", "tidy.log")]
        while files:
            f = files.pop()
            if os.path.isdir(f):
                if not os.path.islink(f):
                    files += [os.path.join(f, x) for x in os.listdir(f)]
            elif os.path.isfile(f) and not NOT_TEXT.search(f):
                with open(f, "rb") as h:
                    scan(h.read())
        return hits & ids

    def linked(self):
        """[(link, every path it passes)] in the first levels of every worktree and of the scratch folders (any owner's: it only
        protects). In a node_modules only the packages themselves are looked at."""
        pairs = []
        for folder, depth in [(w, "6") for w in self.worktrees() if os.path.isdir(w)] + [(self.root, "9")]:
            r = subprocess.run(["find", "-x", folder, "-maxdepth", depth, "(", "-type", "d", "(", "-name", "node_modules", "-o", "-name", ".git", ")",
                                "-prune", "-o", "-type", "l", ")", "-print0"], capture_output=True, env={**os.environ, "LC_ALL": "C"})
            # folders come and go while it looks; anything else it could not read may hide a link
            if r.returncode < 0 or r.returncode and not r.stderr.strip() or r.returncode and not all(line.endswith(b": No such file or directory") for line in r.stderr.splitlines()):
                raise Unsure("find did not read every folder, so not every link is known")
            for p in r.stdout.decode(errors="surrogateescape").split("\0"):
                if os.path.islink(p):
                    pairs.append((p, hops(p)))
                elif os.path.basename(p) == "node_modules":
                    pairs += [(q, hops(q)) for q in packages(p)]
        return pairs

    # ---- doing

    def log(self, kind, what, kb, why):
        os.makedirs(self.state, exist_ok=True)
        with open(self.state + "/tidy.log", "a", encoding="utf-8") as h:
            h.write("\t".join((time.strftime("%F %T"), self.master, kind, what, size(kb), why)) + "\n")

    def removed(self, kind, what, kb, why):
        """Its line is in the log already: written before the removal, so that a log that cannot be written stops it."""
        self.done += 1
        self.freed += kb
        if self.item:
            print(f"tidy: {kind} {what} removed ({why})")

    def failed(self, kind, what, why):
        self.log(kind, what, 0, "NOT removed: " + why)
        self.bad = 1
        print(f"tidy: {kind} {what} not removed: {why}")

    def part(self, name, work):
        try:
            work()
        except Unsure as e:
            self.bad = 1
            print(f"{name}: not checked to the end, nothing more removed: {e}")
        except OSError as e:
            self.bad = 1
            print(f"{name}: not checked, nothing more removed: {type(e).__name__} {e.filename or ''}")

    # ---- scratch folders

    def look_inside(self, folder):
        """(KB, reason to keep or "")."""
        limit, device, blocks, why = self.now - self.days * 86400, os.lstat(folder).st_dev, 0, ""
        todo = [folder]
        while todo:
            path = todo.pop()
            with os.scandir(path) as entries:
                names = []
                for e in entries:
                    s = e.stat(follow_symlinks=False)
                    names.append(e.name)
                    blocks += s.st_blocks
                    if max(s.st_mtime, s.st_ctime) > limit:
                        return blocks // 2, f"changed in the last {self.days} days"
                    if s.st_dev != device:
                        return blocks // 2, "holds a mount"
                    if stat.S_ISDIR(s.st_mode):
                        todo.append(e.path)
            if (".git" in names or {"HEAD", "objects", "refs"} <= set(names)) and not self.package(path):
                why = "holds a git checkout"
        return blocks // 2, why

    def package(self, path):
        """A package a build fetched, with no commit that only this copy has."""
        path = path.removesuffix("/.git")
        m = PACKAGES.search(path)
        if not m or m[2] == "repositories":
            return bool(m)
        edits = subprocess.run(["git", "--no-optional-locks", "-C", path, "status", "--porcelain", "--untracked-files=all"], capture_output=True)
        if edits.returncode or edits.stdout:
            return False
        # also a stash, a tag of its own, a commit only its reflog has
        r = subprocess.run(["git", "--git-dir", path + "/.git", "rev-list", "-1", "HEAD", "--all", "--reflog", "--not", "--remotes"], capture_output=True)
        return r.returncode == 0 and not r.stdout

    def in_use(self, folder):
        """Read anew: a process that works in the folder or names it."""
        return os.path.basename(folder) in text("ps", "-axww", "-o", "command=") or any(under(p, folder) for _, _, p in self.open_files())

    def owned_folders(self):
        """folder -> ids of its owners in this project, for both layouts; and how many folders have no owner here."""
        owners, unknown = collections.defaultdict(set), []
        for sid, s in self.sessions.items():
            for pad in s["pads"]:
                m = re.fullmatch(re.escape(self.root) + r"/(s/\d{12}|[^/]+/" + UUID + ")/scratchpad", pad)
                if m:
                    owners[os.path.dirname(pad)].add(sid)
        shared = self.root + "/s"
        for f in os.listdir(shared) if os.path.isdir(shared) else []:
            if f"{shared}/{f}" not in owners:
                unknown.append(f"{shared}/{f}")
        for d in os.listdir(self.root):
            if d == "s" or not os.path.isdir(f"{self.root}/{d}") or os.path.islink(f"{self.root}/{d}"):
                continue
            if d != encoded(self.repo) and not d.startswith(encoded(self.repo) + "-"):
                unknown.append(f"{self.root}/{d}")
                continue
            for f in os.listdir(f"{self.root}/{d}"):
                if f in self.sessions:
                    owners[f"{self.root}/{d}/{f}"].add(f)
                else:
                    owners.pop(f"{self.root}/{d}/{f}", None)
                    unknown.append(f"{self.root}/{d}/{f}")
        for folder in list(owners):  # under another project's name: counted there
            name = os.path.basename(os.path.dirname(folder))
            if name not in ("s", encoded(self.repo)) and not name.startswith(encoded(self.repo) + "-"):
                del owners[folder]
        return {f: ids for f, ids in owners.items() if os.path.lexists(f)}, unknown

    def session_busy(self, ids, live):
        for sid in ids:
            if sid in live:
                return "session alive"
            if os.stat(self.sessions[sid]["file"]).st_mtime > self.now - self.days * 86400:
                return f"session ended less than {self.days} days ago"
        return ""

    def referred(self, folders, live):
        """A function: why something elsewhere still needs a folder, or "". What it knows is as old as this call."""
        foreign, named = self.others(live)
        links, cited = self.linked(), self.cited({os.path.basename(f) for f in folders})

        def why(folder):
            name = os.path.basename(folder)
            return ("owner not clear" if name in self.unclear or name in foreign else "a live session names it" if name in named
                    else "cited in a text" if name in cited
                    else "a link leads to it" if any(not under(link, folder) and any(under(to, folder) for to in way) for link, way in links) else "")
        return why

    def scratch(self):
        if not os.path.isdir(self.root):
            return print("scratch folders of ended sessions: 0 may go")
        owners, unknown = self.owned_folders()
        live, keep, left = self.live_sessions(), collections.Counter(), {}
        for folder, ids in owners.items():
            s = os.lstat(folder)
            why = self.session_busy(ids, live)
            if not stat.S_ISDIR(s.st_mode) or s.st_uid != UID or os.path.realpath(folder) != folder:
                why = "not a plain folder of ours"
            if why:
                keep[why] += 1
            else:
                left[folder] = ids
        if left:
            looked, referred = time.monotonic(), self.referred(left, live)
            opened, commands = [p for _, _, p in self.open_files() if p.startswith(self.root)], text("ps", "-axww", "-o", "command=")
        go, checkouts = [], []
        for folder, ids in left.items():
            why, kb = referred(folder), 0
            if not why and (os.path.basename(folder) in commands or any(under(p, folder) for p in opened)):
                why = "in use by a process"
            if not why:
                try:
                    kb, why = self.look_inside(folder)
                except OSError:
                    why, kb = "cannot be read", 0
            if why:
                keep[why] += 1
                if "git" in why:
                    checkouts.append((kb, folder))
            else:
                go.append((folder, ids, kb, max(os.stat(self.sessions[i]["file"]).st_mtime for i in ids)))
        oldest = f", oldest {int((self.now - min(g[3] for g in go)) / 86400)} days" if go else ""
        print(f"scratch folders of ended sessions: {len(go)} may go ({size(sum(g[2] for g in go))}{oldest})"
              + (f"; kept {sum(keep.values())}: " + ", ".join(f"{n} {w}" for w, n in keep.most_common()) if keep else ""))
        for kb, folder in sorted(checkouts, reverse=True)[:3]:
            print(f"  look by hand, holds a git checkout: {folder} ({size(kb)})")
        short = shutil.disk_usage(self.root).free < number("FREE_GB", 30) << 30
        recent = [f for f, ids in owners.items() if self.session_busy(ids, live).startswith("session ended")] if short else []
        if recent:
            print(f"  of sessions ended less than {self.days} days ago: {size(du(*recent))}")
        if unknown:
            print(f"scratch folders of other projects or owner unknown: {len(unknown)}, left alone")
            if short:
                print(f"other projects: {size(du(*unknown))}")
        for folder, ids, kb, _ in go if self.do else []:
            if time.monotonic() - looked >= number("LOOK_S", 300):
                looked, referred = time.monotonic(), self.referred(left, self.live_sessions())
            try:  # again, right before
                why = referred(folder) or self.session_busy(ids, self.live_sessions()) or self.in_use(folder) and "in use by a process" or self.look_inside(folder)[1]
            except FileNotFoundError:
                why = "it changed"
            if why or os.path.realpath(folder) != folder:
                self.failed("scratch", folder, why or "it changed")
                continue
            why = f"session {' '.join(sorted(ids))} ended, nothing changed for {self.days} days, not cited, not in use"
            self.log("scratch", folder, kb, why)
            r = subprocess.run(["rm", "-rfx", folder], capture_output=True, text=True)
            if r.returncode or os.path.lexists(folder):
                self.failed("scratch", folder, "rm did not remove all of it")
            else:
                self.removed("scratch", folder, kb, why)

    # ---- worktrees, branches

    def worktree(self):
        live, go, kept = self.live_sessions(), [], []
        for w in self.worktrees():
            name = os.path.basename(w)
            if os.path.realpath(w) == self.repo or not os.path.isdir(w):
                continue
            if os.path.dirname(os.path.realpath(w)) != self.wt:
                kept.append(f"{name}: outside {os.path.basename(self.wt)}, owner unknown")
            elif any(n == name or under(c, w) for n, c in live.values()):
                kept.append(f"{name}: session alive")
            else:
                out = text(self.here + "/worktree-done.sh", w, "--careful", "--dry", ok=(0, 1, 3)).strip()
                if out.startswith("would remove "):
                    go.append((w, du(w)))
                else:
                    kept.append(f"{name}: {out.split(': ', 1)[-1]}")
        print(f"worktrees: {len(go)} may go ({size(sum(k for _, k in go))})" + "".join(f" {os.path.basename(w)}" for w, _ in go)
              + (f"; kept {len(kept)} ({'; '.join(kept)})" if kept else ""))
        for w, kb in go if self.do else []:
            if any(n == os.path.basename(w) or under(c, w) for n, c in self.live_sessions().values()):
                self.failed("worktree", w, "session alive")
                continue
            why = "worktree-done.sh: landed, clean, not in use"
            self.log("worktree", w, kb, why)
            out = text(self.here + "/worktree-done.sh", w, "--careful", ok=(0, 1, 3)).strip()
            if out.startswith("removed "):
                self.removed("worktree", w, kb, why)
            else:
                self.failed("worktree", w, out.split(": ", 1)[-1])

    def keep_commits(self, name):
        """A branch's reflog goes with it: as keep_commits in worktree-done.sh, for the commits only that reflog has."""
        git = lambda *a: subprocess.run(["git", "-C", self.repo, *a], capture_output=True, text=True)
        log = git("log", "-g", "--format=%H", "refs/heads/" + name, "--")
        for sha in dict.fromkeys(log.stdout.split()):
            new = git("rev-list", "-1", sha, "--not", "--branches", "--remotes", "--tags", "--glob=refs/tidy")
            if new.returncode or new.stdout and git("update-ref", f"refs/tidy/{name}/{sha}", sha).returncode:
                return False
        return log.returncode == 0

    def branch(self):
        ref, live = self.main_ref(), {n for n, _ in self.live_sessions().values()}
        out = text("git", "-C", self.repo, "for-each-ref", "--merged", ref, "--format=%(refname:short)%09%(objectname)%09%(committerdate:unix)%09%(worktreepath)", "refs/heads")
        go, unknown = [], []
        for line in out.splitlines():
            name, sha, when, tree = line.split("\t")
            m = BRANCH.fullmatch(name)
            if tree or name in ("main", "master"):
                continue
            if not m:
                unknown.append(name)
            elif m[1] not in live and (not self.item or m[1] == self.item):
                go.append((name, sha, int(when)))
        if not self.item:
            oldest = f" (oldest {int((self.now - min(g[2] for g in go)) / 86400)} days)" if go else ""
            print(f"merged branches: {len(go)} may go{oldest}" + (f"; owner unknown, left: {', '.join(unknown)}" if unknown else ""))
        for name, sha, _ in go if self.do else []:
            now = text("git", "-C", self.repo, "for-each-ref", "--merged", ref, "--format=%(objectname)%(worktreepath)", "refs/heads/" + name).strip()
            why = f"merged into {ref[13:]}, was {sha}"
            self.log("branch", name, 0, why)
            if now != sha:
                self.failed("branch", name, "it moved")
            elif not self.keep_commits(name):
                self.failed("branch", name, "a commit only its reflog has could not be kept under refs/tidy")
            elif subprocess.run(["git", "-C", self.repo, "branch", "-q", "-D", "--", name], capture_output=True).returncode:
                self.failed("branch", name, "git refused")
            else:
                self.removed("branch", name, 0, why)

    # ---- processes

    def orphans(self):
        """pid -> (start time, seconds, command, environment), without the windows that hold a live session. The environment stays in memory: it holds keys."""
        def table(*flags):
            rows = {}
            for line in text("ps", *flags, "-U", str(UID), "-o", "pid=,ppid=,etime=,lstart=,command=").splitlines():
                f = line.split(None, 8)
                if len(f) == 9 and f[1] == "1":
                    rows[int(f[0])] = (" ".join(f[3:8]), f[2], f[8])
            return rows
        plain, full = table("-xww"), table("-xwwE")
        parent = dict(map(int, line.split()) for line in text("ps", "-axo", "pid=,ppid=").splitlines())
        holds = set()
        for pid in self.live_pids:
            while pid > 1 and pid not in holds:
                holds.add(pid)
                pid = parent.get(pid, 0)
        found = {}
        for pid, (start, etime, command) in plain.items():
            other = full.get(pid)
            if pid not in holds and other and other[0] == start and other[2].startswith(command):
                days, _, clock = etime.rpartition("-")
                seconds = int(days or 0) * 86400 + sum(int(x) * 60 ** i for i, x in enumerate(reversed(clock.split(":"))))
                found[pid] = (start, seconds, command, other[2][len(command):])
        return found

    def process(self):
        live, rows = self.live_sessions(), self.orphans()
        go, other = [], []
        cwd = {} if self.item else {p: path for p, kind, path in self.open_files() if kind == "cwd"}
        for pid, (start, seconds, command, env) in rows.items():
            ids = set(re.findall(rf"(?:^|\s)CLAUDE_CODE_SESSION_ID=({UUID})(?=\s|$)", env))
            starter = re.findall(r"(?:^|\s)CLAUDE_PID=(\d+)(?=\s|$)", env)
            words = [os.path.basename(w) for w in command.split()[:3]]
            ours = len(ids) == 1 and ids <= set(self.sessions)
            ended = ours and not ids & set(live) and starter and not any(alive(p) for p in starter)
            if seconds < (number("ITEM_MIN_S", 600) if self.item else number("PROC_MIN_S", 3600)):
                continue
            if ended and server(command) and not any(NEVER.search(w) for w in words):
                go.append((pid, start, seconds, words[0], ids.pop()))
            elif ours and ended or under(cwd.get(pid, ""), self.repo) or cwd.get(pid, "").startswith(self.wt + "/"):
                other.append(f"{pid} {words[0]}")
        if not self.item:
            oldest = f" (oldest {max(g[2] for g in go) // 3600} h)" if go else ""
            print(f"processes whose session ended: {len(go)} may go{oldest}" + "".join(f" {g[0]} {g[3]}" for g in go)
                  + (f"; left, look by hand: {', '.join(other)}" if other else ""))
        for pid, start, _, name, sid in go if self.do else []:
            now = " ".join(text("ps", "-o", "ppid=,lstart=", "-p", str(pid), ok=(0, 1)).split())
            if now != "1 " + start:
                continue  # it ended, or the pid is another process now
            why = f"{name} of ended session {sid}"
            self.log("process", str(pid), 0, why)
            try:
                os.kill(pid, 15)
            except ProcessLookupError:
                pass
            for _ in range(50):
                if not alive(pid):
                    break
                time.sleep(0.1)
            if alive(pid):
                self.failed("process", str(pid), f"{name} did not end")
            else:
                self.removed("process", str(pid), 0, why)

    # ---- only reported

    def rest(self):
        names = {}
        try:
            with open(self.state + "/session-masters.log", encoding="utf-8") as h:
                names = {f[0] for f in (line.split() for line in h) if len(f) > 1 and f[1] == self.master}
        except FileNotFoundError:
            pass
        lost = sorted(n for n, c in self.live_sessions().values() if n in names and c and not os.path.isdir(c))
        print(f"sessions of {self.master} open without their folder: {len(lost)}" + (f" ({', '.join(lost)}): close-session.sh" if lost else ""))
        sims = len(re.findall(r"^\S*launchd_sim\b", text("ps", "-axww", "-o", "command="), re.M))
        if sims:
            print(f"simulators booted: {sims}, owner unknown")
        logs = [f"{self.state}/gates-logs/{f}" for f in os.listdir(self.state + "/gates-logs")] if os.path.isdir(self.state + "/gates-logs") else []
        old = [os.lstat(f) for f in logs if os.lstat(f).st_mtime < self.now - 30 * 86400]
        if old:
            print(f"gate logs older than 30 days: {len(old)} ({size(sum(s.st_blocks for s in old) // 2)})")
        try:
            with open(self.repo + "/.claude/master/gate-map.tsv", encoding="utf-8") as h:
                runner = next((line.split(":", 1)[1].strip() for line in h if line.startswith("# cloud:")), "")
        except FileNotFoundError:
            runner = ""
        if runner and not runner.startswith("/") and ".." not in runner:
            try:
                r = subprocess.run(["./" + runner, "--open"], cwd=self.repo, capture_output=True, text=True, timeout=60)
                count = r.stdout.strip() if r.returncode == 0 else ""
            except (OSError, subprocess.TimeoutExpired):
                count = ""
            print(f"remote sessions left open by {runner}: {count}" if count.isdecimal()
                  else f"{runner} does not say how many remote sessions it left open (--open)")

    def all(self):
        try:
            self.read_transcripts()
        except (Unsure, OSError) as e:
            sys.exit(f"tidy: nothing checked or removed: {e}")
        if not self.item:
            self.part("scratch folders", self.scratch)
            self.part("worktrees", self.worktree)
        self.part("merged branches", self.branch)
        self.part("processes", self.process)
        if not self.item:
            self.part("other", self.rest)
            if self.do:
                print(f"removed {self.done} ({size(self.freed)}), each in {self.state}/tidy.log")
        return self.bad


def main():
    usage = "usage: tidy.sh <master> --repo <repo> [--do] [--item <item>]"
    args, values, do = sys.argv[1:], {}, False
    master = args.pop(0) if args and not args[0].startswith("-") else ""
    while args:
        a = args.pop(0)
        if a == "--do":
            do = True
        elif a in ("--repo", "--item") and args:
            values[a] = args.pop(0)
        else:
            sys.exit(print(usage) or 2)
    repo, item = values.get("--repo", ""), values.get("--item", "")
    if not master or not os.path.isdir(repo) or ("--item" in values and not re.fullmatch(r"[A-Za-z0-9_-]+", item)):
        sys.exit(print(usage) or 2)
    if not os.path.isdir(os.path.realpath(repo) + "/.git"):
        sys.exit(print("tidy: --repo takes the main checkout") or 2)
    tidy = Tidy(master, repo, do, item)
    os.makedirs(tidy.state, exist_ok=True)
    with open(tidy.state + "/tidy.lock", "w", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            sys.exit("tidy: another run is at work")
        sys.exit(tidy.all())


main()
