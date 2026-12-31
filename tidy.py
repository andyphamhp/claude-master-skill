# Created by Andy
"""tidy.sh's work. Why (30/12): 105 finished cloud sessions filled Andy's sidebar, 592 scratch folders took 50 GB.

What --do removes; ALL conditions of a kind must hold, and anything that cannot be read counts as "keep":
  scratch    <root>/s/<12 digits> or <root>/<encoded cwd>/<session id>. The owner is the session whose transcript records the
             folder as its own scratchpad (attachment.snapshot.scratchpadDirectory; a mention is no ownership), or whose id is
             the folder's name. Every owner worked in this repo or its <repo>-wt, has ended, no live session is named like its item or works in that worktree, and neither its transcript nor any
             file inside changed for 7 days (a copy that brought its old date along counts from the copy); it holds no *-keep folder; no session of another project records it, no live session names it; no process has a
             file open there or names it; no link of a worktree or of another scratch folder leads there; no text of the repo
             (all worktrees, unmerged branches, stashes), of master's state or memory holds its id; it holds no mount and no git
             checkout (a build's package checkout without commits or edits of its own does not count). Sessions, processes and the
             folder itself are looked at again right before each removal; links, texts and what live sessions name again when
             that look is 5 minutes old: one written since is missed.
             NOT seen: a text that names a file there without the folder's id ("$scratchpad/x").
             --item: at once, not after 7 days, when the item has landed: its worktree is gone, and every branch andy-<date>-<item>,
             here and on origin, and every andy-<date>-<item>-<more>, is in origin's main, as commits or squashed (worktree-done.sh
             --same); and at least one commit made on it is there: a research without one may have its only result in this folder.
             A name used twice: that commit must be on the branch with the newest date.
             All else as above; it says why a folder stays.
  browser profile   a folder below such a scratch folder with Chrome's "Local State" file beside its "Default" folder (never by its
             name), whose top level holds only what Chrome writes there. An hour after its session ended is enough (--item: at once):
             owners, their item, links, open files and git checkouts as above, but a text, a process or a live session keeps it only when it
             names the profile itself, not just the scratch folder around it. What lies next to it (pictures, logs, downloads)
             stays. The small com.google.Chrome.* folder in the temp folder that its SingletonSocket link names goes with it.
  worktree   directly under <repo>-wt, no live session named like it or working in it, and worktree-done.sh --careful agrees.
  slim       build folders in a worktree under <repo>-wt that stays: node_modules beside a tracked lockfile; dist, dist-demo, .wrangler,
             .vite, .turbo, .next, .cache, coverage beside a tracked package.json; .build beside a tracked Package.swift; __pycache__,
             .pytest_cache. Only what git ignores and holds no tracked file; never a link or what a link leads to, never under
             docs/evidence or tools/cad-import/work, no locked worktree. No live session named like the worktree or working in it, no
             process works in it or names it, its sessions, commits, open changes and the folder itself unchanged for 24 hours
             (--item: the folder itself for 10 minutes); no text, memory or live session names it from the worktree's name on (NOT seen:
             "web/dist/x" alone, a cd in two steps, in a loop or to a variable and a path); no live session started elsewhere went into the worktree in that time (cd, npm -C, --prefix, a variable, its
             own folder; naming it is not enough: master's session names nearly all). .wrangler holds the local test database.
  temp       top level of the temp folder, ours, named with a prefix from the profile's "Temp names" (6 characters or more), unchanged
             for a day, not in use, no link leads there, no git checkout, no text, memory or live session names it.
  branch     local, merged into origin's main, named andy-<date>-<item> (item-open.sh's name), not checked out, no live session of
             that item; one without a commit of its own only after the item's scratch folder. Its commit is logged: `git branch <name> <sha>` brings it back.
             Commits only the reflog of a worktree or branch has are first kept under refs/tidy/<name>/<sha>, or it stays.
  process    parent gone, an hour old (10 minutes for --item), a program that only serves or runs unit tests (see server()) or
             headless Chrome, any other job is only listed; started by an ended session of this project (its environment says
             which) whose own process is gone. Stopped by exact pid. Never claude, screen or a watcher.
--list <file>: the same report with every path, its size, whose it is and why, the largest first; no removal. Each path in it has a space
inside, so neither a session that reads the list nor a text that holds it names, and so keeps, what is listed.
NOT seen, of any kind: a name written in other letters (A for a) in a text or a command (a link is seen); a live session's saved
tool results; a link that itself lies in the temp folder or deeper than linked() looks.
Only named, never removed: old folders in ~/.cache with a prefix from the profile's "Cache names".
Never: origin branches, another project's or unknown owner's things (counted as "owner unknown"), *-keep folders."""
import collections, fcntl, json, mmap, os, re, shutil, stat, subprocess, sys, time, unicodedata, urllib.parse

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
# what Chrome writes at the top of a profile (117 real ones of 31/12, and the usual others); anything else there keeps the folder
PROFILE = re.compile(r"""Local\ State|Default|(Guest|System)\ Profile|Last\ (Version|Browser)|First\ Run|Variations.*|Safe\ Browsing.*|DevToolsActivePort
    |Singleton(Lock|Cookie|Socket)|RunningChromeVersion|BrowserMetrics.*|Crashpad|CrashpadMetrics.*|chrome_debug\.log|\.DS_Store|(Gr|Graphite(Dawn)?)?ShaderCache
    |GraphiteDawnCache|GPUPersistentCache|segmentation_platform|extensions_crx_cache|component_crx_cache|optimization_guide_model_store
    |OptimizationGuideModelsManifest|OptGuidePredictionModels|OptGuideOnDeviceModel|OptGuideOnDeviceClassifierModel|OptimizationHints|OnDeviceHeadSuggestModel|NativeMessagingHosts
    |ChromeFeatureState|ZxcvbnData|WidevineCdm|WasmTtsEngine|TrustTokenKeyCommitments|Subresource\ Filter|SafetyTips|SSLErrorAssistant
    |RecoveryImproved|PKIMetadata|OriginTrials|MEIPreload|FileTypePolicies|Crowd\ Deny|CertificateRevocation|CaptchaProviders
    |AmountExtractionHeuristicRegexes|ActorSafetyLists|FirstPartySetsPreloaded|hyphen-data|Webstore\ Downloads|Consent\ To\ Send\ Stats""", re.X)
SOCKETS = re.compile(r"(com\.google\.Chrome|org\.chromium\.Chromium)\.[A-Za-z0-9]{6}")
LOCKS = ("package-lock.json", "yarn.lock", "pnpm-lock.yaml")
BUILT = {"node_modules": LOCKS, ".build": ("Package.swift",), "__pycache__": (), ".pytest_cache": (),
         **dict.fromkeys(("dist", "dist-demo", ".wrangler", ".vite", ".turbo", ".next", ".cache", "coverage"), ("package.json",))}
INPUTS = ("docs/evidence", "tools/cad-import/work")  # what lies there cannot be built again (03/12: test inputs lost)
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
        # in another locale lsof and ps write a name with other letters as \\x.., and it would not be found
        env = {**{k: v for k, v in os.environ.items() if k != "LC_ALL"}, "LC_CTYPE": "en_US.UTF-8"}
        r = subprocess.run(args, capture_output=True, input=data, timeout=300, env=env)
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


def fold(path):
    """One spelling for all that lead to the same place on this disk: capital or not, an accent as one letter or two, Data's own path."""
    path = unicodedata.normalize("NFC", unicodedata.normalize("NFC", path).casefold())
    return path.removeprefix("/system/volumes/data") if path.startswith("/system/volumes/data/") else path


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


def needle(path, folder):
    """How any text names a place in a scratch folder: from the folder's id on."""
    return os.path.basename(folder) + path[len(folder):]


def forms(name):
    """The ways a text, a command or a transcript writes a name: as it is, for a shell, that again inside JSON, in a link."""
    found = set()
    for form in ("NFC", "NFD"):
        n = unicodedata.normalize(form, name)
        shell = re.sub(r"([^\w/.@%+=:,-])", r"\\\1", n)
        found |= {n, shell, shell.replace("\\", "\\\\"), urllib.parse.quote(n), n.replace(" ", "%20"), json.dumps(n)[1:-1]}
    return found


def odd(path):
    """lsof and ps write a backslash or a control character another way, so whether it is in use cannot be told."""
    return "\\" in path or not path.isprintable()


def set_aside(path, folder):
    """Is it, or lies it in, a *-keep folder below this one?"""
    return any(p.endswith("-keep") for p in path[len(folder):].split("/"))


def looker(parts):
    """ids_in, and which of these places the bytes name (path -> its scratch folder or worktree, or itself in the temp folder)."""
    by = collections.defaultdict(list)
    for path, folder in parts.items():
        for name in forms(needle(path, folder)):
            by[name.split("/")[0]].append((name.encode(), path))
    plain = {k for k in by if not re.fullmatch(r"\d{12}|" + UUID, k)}  # ids_in does not know these

    def look(data):
        found, places = ids_in(data), set()
        for i in found & by.keys() | plain:
            at, longest = data.find(i.encode()), max(len(name) for name, _ in by[i])
            while at >= 0:
                there = data[at:at + longest]
                places.update(path for name, path in by[i] if there.startswith(name))
                at = data.find(i.encode(), at + 1)
        return found | places
    return look


def matches(path, look):
    """What look finds in a file, read without loading it."""
    with open(path, "rb") as h:
        if not os.fstat(h.fileno()).st_size:
            return []
        with mmap.mmap(h.fileno(), 0, access=mmap.ACCESS_READ) as m:
            return look(m)


def size(kb):
    return f"{kb / 1048576:.1f} GB" if kb >= 1048576 else f"{kb // 1024} MB" if kb >= 1024 else f"{kb} KB"


WENT = re.compile(rb"""(?:(?:\b|\\[nrt])(?:cd|pushd|p?npm\ +-C)\ +|--prefix[ =]|\w=|"cwd":\s*)\\*["']?[^\s"';&|]{0,200}$""", re.X)
STAMP = re.compile(rb'"timestamp":"([^"]*)"')


def visited(data, base, names, since):
    """Which of these folders of <base> a transcript goes into (cd, --prefix, a variable, its own folder), in a line not older than
    since (UTC, as the transcript writes it); a line without a time counts."""
    found, line, young = set(), (0, 0), False
    for m in re.finditer(re.escape(base.encode()) + rb"/([A-Za-z0-9._-]+)", data):
        name = m[1].decode()
        if name not in names or name in found or not WENT.search(data[max(0, m.start() - 260):m.start()]):
            continue
        if not line[0] <= m.start() < line[1]:
            end = data.find(b"\n", m.end())
            line = (data.rfind(b"\n", 0, m.start()) + 1, len(data) if end < 0 else end)
            young = max(STAMP.findall(data[line[0]:line[1]]), default=b"9") >= since
        if young:
            found.add(name)
    return found


def du(*paths):
    """KB. du's exit code is not used: a file that disappears meanwhile must not hide the size."""
    r = subprocess.run(["du", "-skxc", *paths], capture_output=True, text=True).stdout.split("\n")
    return next((int(line.split("\t")[0]) for line in reversed(r) if line.endswith("\ttotal")), 0)


class Tidy:
    def __init__(self, master, repo, do, item, listing=""):
        self.master, self.do, self.item, self.listing = master, do, item, listing
        self.repo = os.path.realpath(repo)
        self.wt = self.repo + "-wt"
        self.now = number("NOW", time.time())
        self.days = number("DAYS", 7)
        self.root = setting("SCRATCH", f"/private/tmp/claude-{UID}")
        self.projects = setting("PROJECTS", HOME + "/.claude/projects")
        self.registry = setting("SESSIONS", HOME + "/.claude/sessions")
        self.memory = setting("MEMORY", f"{HOME}/.claude/projects/{encoded(self.repo)}/memory")
        self.cache = setting("CACHE", HOME + "/.cache")
        self.tmp = setting("TMP", os.environ.get("TMPDIR") or "/tmp")
        self.here = os.path.dirname(os.path.realpath(__file__))
        self.state = os.environ.get("MASTER_STATE_DIR") or self.here + "/state"
        self.bad, self.freed, self.done, self.going = 0, 0, 0, set()
        self.may, self.stays, self.decide, self.leaving = 0, [], [], set()  # for the last lines
        self.rows, self.loose = [], []  # for --list: (KB, path, whose, why); what no finished session owns

    def shown(self, path):
        """A path to print: a space in each id, after a worktree's name and in a name in the temp folder, so that looker finds nothing in it."""
        path = re.sub(rf"({re.escape(self.wt)}/[^/\s]+)/", r"\1 /", path)  # before the ids: these two know the path as it is
        path = re.sub(rf"({re.escape(self.tmp)}/[^/]{{3}})", r"\1 ", path)
        return re.sub(r"(\d{4})(\d{8})(?!\d)", r"\1 \2", re.sub(UUID, lambda m: m[0][:-12] + " " + m[0][-12:], path))

    def whose(self, ids):
        return f"{self.item_of(ids)}, session {' '.join(i[:8] for i in sorted(ids))}"

    def ended(self, ids):
        last = max(os.stat(self.sessions[i]["file"]).st_mtime for i in ids)
        return "session ended " + time.strftime("%d/%m %H:%M", time.localtime(last))

    def write_list(self, path):
        lines = [f"Clean-up list, {time.strftime('%d/%m/%Y %H:%M', time.localtime(self.now))}. Nothing was removed. Each path has a space inside: "
                 "copied as it is it protects nothing; to keep something, take the space out first.",
                 "", f"May go, a finished session or item of ours ({size(sum(r[0] for r in self.rows))}): size, path, whose, why"]
        table = lambda rows: ["\t".join((f"{size(r[0]):>8}", *map(self.shown, r[1:]))) for r in sorted(rows, key=lambda r: (-r[0], r[1]))] or ["nothing"]
        lines += table(self.rows)
        lines += ["", "Not tied to a finished session: size, path, whose, why"] + table(self.loose)
        with open(path, "x", encoding="utf-8") as h:
            h.write("\n".join(lines) + "\n")

    # ---- what is known

    def profile_list(self, key):
        """The comma separated values of a line of the project's profile; [] without one."""
        r = subprocess.run([self.here + "/profile.sh", self.repo], capture_output=True, text=True)
        try:
            with open(r.stdout.strip(), encoding="utf-8") as h:
                line = next((m[1] for m in (re.match(rf"[-*\s]*{key}\**:(.*)", line) for line in h) if m), "")
        except OSError:
            return []
        return [v for v in (re.sub(r"[`*]", "", v).strip() for v in line.split(",")) if v]

    def landed(self):
        """Why this item cannot be told to have landed, or ""."""
        if os.path.lexists(f"{self.wt}/{self.item}"):
            return "its worktree is still there"
        def mine(*more):
            refs = text("git", "-C", self.repo, "for-each-ref", *more, "--format=%(refname)", "refs/heads", "refs/remotes/origin").split("\n")
            names = ((r, BRANCH.fullmatch(re.sub(r"^refs/(heads|remotes/origin)/", "", r))) for r in refs)
            return {r: m[1] for r, m in names if m and (m[1] == self.item or m[1].startswith(self.item + "-"))}  # also <item>-part-2
        main = self.main_ref()
        found, squashed = mine(), False
        day = lambda ref: re.search(r"/andy-(\d{4}-\d\d-\d\d)-", ref)[1]
        named = [r for r, name in found.items() if name == self.item]
        if not named:
            return "no branch of it is left to tell"
        newest = {r for r in named if day(r) == max(map(day, named))}  # the name was used before: that one's work tells nothing
        for ref in sorted(found.keys() - mine("--merged", main).keys()):
            branch = re.sub(r"^refs/(heads|remotes/origin)/", "", ref)
            if subprocess.run([self.here + "/worktree-done.sh", "--same", self.repo, ref], capture_output=True).returncode:
                return f"{branch} is not in main"
            squashed = squashed or ref in newest
        return "" if squashed or any(self.own_commit(r, main) for r in newest) else "no commit of its own is in main"

    def own_commit(self, ref, main):
        """Did this branch make a commit that is in main, as it was or rebased? A branch that never had one is "in main" too."""
        if not ref.startswith("refs/heads/"):
            return False  # only the local branch knows what was committed on it
        for line in text("git", "-C", self.repo, "log", "-g", "--format=%H %gs", ref, "--").splitlines():
            sha, what = line.split(" ", 1)
            if re.match(r"(commit( \((amend|initial)\))?|cherry-pick):", what):
                rest = text("git", "-C", self.repo, "cherry", main, sha, sha + "^" if " (initial)" not in what else main).split("\n")
                if not any(line.startswith("+") for line in rest):
                    return True
        return False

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

    def others(self, live, parts, visit=0):
        """(ids of folders that sessions of other projects record as theirs, ids and parts that a live session names). They only protect.
        visit: also "cd <worktree>" for each worktree of the parts that a live session went into in the last so many seconds."""
        foreign, named, see = set(), set(), looker(parts)
        trees = {os.path.basename(w) for w in parts.values()} if visit else set()
        since = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(self.now - visit)).encode()

        def look(data):
            went = visited(data, os.path.basename(self.wt), trees, since) if trees else ()
            return see(data) | {f"cd {self.wt}/{name}" for name in went}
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
                        named.update(matches(path, look))
                        for folder, _, names in os.walk(f"{self.projects}/{d}/{sid}"):  # its subagents
                            for name in names:
                                if name.endswith(".jsonl"):
                                    named.update(matches(f"{folder}/{name}", look))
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

    def cited(self, ids, parts):
        """Which of these ids and parts stand in a text of the project. Each distinct file version is read once, however many branches hold it."""
        hits, look = set(), looker(parts)
        scan = lambda data: hits.update(look(data))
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
        return hits & (ids | set(parts))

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
        if self.item and kind != "slim" and not kind.startswith("browser "):  # dozens of those: one line at their end
            print(f"tidy: {kind} {what} removed ({why})")

    def failed(self, kind, what, why):
        self.log(kind, what, 0, "NOT removed: " + why)
        self.bad = 1
        print(f"tidy: {kind} {self.shown(what)} not removed: {why}")

    def part(self, name, work):
        try:
            work()
        except Unsure as e:
            self.bad = 1
            print(f"{name}: not checked to the end, nothing more removed: {e}")
        except OSError as e:
            self.bad = 1
            print(f"{name}: not checked, nothing more removed: {type(e).__name__} {self.shown(str(e.filename or ''))}")

    # ---- scratch folders

    def look_inside(self, folder, quiet=None):
        """(KB, reason to keep or ""). quiet: the seconds nothing in it may have changed, 0 = any; default the days of a scratch folder."""
        span = f"{self.days} days" if quiet is None else f"{quiet // 60} minutes"
        limit, top, blocks, why = self.now - (self.days * 86400 if quiet is None else quiet), os.lstat(folder), 0, ""
        if quiet != 0 and max(top.st_mtime, top.st_ctime) > limit:  # an empty one just made, or something in it just removed
            return 0, f"changed in the last {span}"
        todo = [folder]
        while todo:
            path = todo.pop()
            with os.scandir(path) as entries:
                names = []
                for e in entries:
                    s = e.stat(follow_symlinks=False)
                    names.append(e.name)
                    blocks += s.st_blocks
                    if quiet != 0 and max(s.st_mtime, s.st_ctime) > limit:
                        return blocks // 2, f"changed in the last {span}"
                    if s.st_dev != top.st_dev:
                        return blocks // 2, "holds a mount"
                    if stat.S_ISDIR(s.st_mode):
                        todo.append(e.path)
                        if e.name.endswith("-keep"):
                            why = "holds a *-keep folder"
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

    def in_use(self, folder, name=""):
        """Read anew: a process that works in the folder or names it."""
        commands = text("ps", "-axww", "-o", "command=")
        return any(n in commands for n in forms(name or os.path.basename(folder))) or any(under(p, folder) for _, _, p in self.open_files())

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

    def session_busy(self, ids, live, quiet=None):
        """quiet: the seconds since it ended that are enough; default the days of a scratch folder."""
        for sid in ids:
            if sid in live:
                return "session alive"
            cwd = self.sessions[sid]["cwd"]
            item = cwd[len(self.wt) + 1:].split("/")[0] if cwd.startswith(self.wt + "/") else ""
            if item and any(n == item or under(c, self.wt + "/" + item) for n, c in live.values()):
                return "a live session works on the same item"  # an item goes on in a new session: what the first one left is its source
            if quiet != 0 and os.stat(self.sessions[sid]["file"]).st_mtime > self.now - (self.days * 86400 if quiet is None else quiet):
                return f"session ended less than {f'{self.days} days' if quiet is None else f'{quiet // 60} minutes'} ago"
        return ""

    def referred(self, folders, live, parts={}, visit=0):
        """A function: why something elsewhere still needs a folder, or a part of one (path -> its folder), or "". What it knows is
        as old as this call."""
        foreign, named = self.others(live, parts, visit)
        links, cited = [(fold(link), list(map(fold, way))) for link, way in self.linked()], self.cited({os.path.basename(f) for f in folders}, parts)

        def why(folder):
            name = os.path.basename(parts.get(folder, folder))
            key, at = folder if folder in parts else name, fold(folder)
            return ("owner not clear" if name in self.unclear or name in foreign else "a live session names it" if key in named
                    else "a live session works in the worktree" if f"cd {parts.get(folder)}" in named
                    else "cited in a text" if key in cited
                    else "a link leads to it" if any(not under(link, at) and any(under(to, at) for to in way) for link, way in links) else "")
        return why

    def scratch(self):
        if not os.path.isdir(self.root):
            return None if self.item else print("scratch folders of ended sessions: 0 may go")
        quiet = 0 if self.item else None
        owners, unknown = self.owned_folders()
        stays = self.item and owners and self.landed()
        if stays:
            return print(f"tidy: scratch folder of {self.item} stays until {self.days} days after its session: {stays}")
        live, keep, left = self.live_sessions(), collections.Counter(), {}
        for folder, ids in owners.items():
            s = os.lstat(folder)
            why = self.session_busy(ids, live, quiet)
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
                    kb, why = self.look_inside(folder, quiet)
                except OSError:
                    why, kb = "cannot be read", 0
            if why:
                keep[why] += 1
                if "git" in why:
                    checkouts.append((kb, folder))
            else:
                self.going.add(folder)
                go.append((folder, ids, kb, max(os.stat(self.sessions[i]["file"]).st_mtime for i in ids)))
        self.may += sum(g[2] for g in go)
        self.rows += [(kb, folder, self.whose(ids), f"{self.ended(ids)}; nothing changed for {self.days} days, not cited, not in use") for folder, ids, kb, _ in go]
        if self.item:
            for why, n in keep.items():
                print(f"tidy: {n} scratch folder{'s' if n > 1 else ''} of {self.item} left: {why}")
            return self.scratch_go(go, left, looked, referred, quiet) if self.do and go else None
        if keep:
            self.stays.append(f"{sum(keep.values())} scratch folders ({keep.most_common(1)[0][0]}{', ...' if len(keep) > 1 else ''})")
        if checkouts:
            self.decide.append(f"{len(checkouts)} scratch folders with a git copy in them ({size(sum(kb for kb, _ in checkouts))}), listed above")
        oldest = f", oldest {int((self.now - min(g[3] for g in go)) / 86400)} days" if go else ""
        print(f"scratch folders of ended sessions: {len(go)} may go ({size(sum(g[2] for g in go))}{oldest})"
              + (f"; kept {sum(keep.values())}: " + ", ".join(f"{n} {w}" for w, n in keep.most_common()) if keep else ""))
        for kb, folder in sorted(checkouts, reverse=True)[:3]:
            print(f"  look by hand, holds a git checkout: {self.shown(folder)} ({size(kb)})")
        short = shutil.disk_usage(self.root).free < number("FREE_GB", 30) << 30
        recent = [f for f, ids in owners.items() if self.session_busy(ids, live).startswith("session ended")] if short else []
        if recent:
            print(f"  of sessions ended less than {self.days} days ago: {size(du(*recent))}")
        if unknown and self.listing:
            foreign = self.others(live, {})[0]
            theirs = [f for f in unknown if os.path.basename(f) in foreign or os.path.dirname(f) == self.root]
            self.loose += [(du(f), f, "nobody", "no transcript says whose scratch folder it is; stays") for f in unknown if f not in theirs]
            if theirs:
                self.loose.append((du(*theirs), f"{len(theirs)} scratch folder{'s' if len(theirs) > 1 else ''}", "other projects", "not looked into; stays"))
        if unknown:
            print(f"scratch folders of other projects or owner unknown: {len(unknown)}, left alone")
            if short:
                print(f"other projects: {size(du(*unknown))}")
        if self.do and go:
            self.scratch_go(go, left, looked, referred, quiet)
        return None

    def scratch_go(self, go, left, looked, referred, quiet):
        for folder, ids, kb, _ in go:
            if time.monotonic() - looked >= number("LOOK_S", 300):
                looked, referred = time.monotonic(), self.referred(left, self.live_sessions())
            try:  # again, right before
                why = (referred(folder) or self.session_busy(ids, self.live_sessions(), quiet) or self.in_use(folder) and "in use by a process"
                       or self.look_inside(folder, quiet)[1])
            except FileNotFoundError:
                why = "it changed"
            if why or os.path.realpath(folder) != folder:
                self.failed("scratch", folder, why or "it changed")
                continue
            since = f"{self.item} is in main" if self.item else f"nothing changed for {self.days} days"
            why = f"session {' '.join(sorted(ids))} ended, {since}, not cited, not in use"
            self.drop("scratch", folder, kb, why)

    def drop(self, kind, folder, kb, why):
        self.log(kind, folder, kb, why)
        r = subprocess.run(["rm", "-rfx", "--", folder], capture_output=True, text=True)
        if r.returncode or os.path.lexists(folder):
            self.failed(kind, folder, "rm did not remove all of it")
            return False
        self.removed(kind, folder, kb, why)
        return True

    # ---- browser profiles in scratch folders that stay

    def find_profiles(self, folder):
        """The profiles below a scratch folder; no link is followed, the folder and its scratchpad are never one themselves."""
        found, todo = [], [folder]
        while todo:
            path = todo.pop()
            try:
                entries = {e.name: e for e in os.scandir(path)}
            except OSError:
                continue  # it cannot be read: nothing in it goes
            state, default = entries.get("Local State"), entries.get("Default")
            if (state and default and state.is_file(follow_symlinks=False) and default.is_dir(follow_symlinks=False)
                    and path not in (folder, folder + "/scratchpad")):
                found.append(path)
            else:
                todo += [e.path for e in entries.values() if e.is_dir(follow_symlinks=False) and e.name not in ("node_modules", ".git")]
        return found

    def sockets(self, profile):
        """The folder in the temp folder that this profile's SingletonSocket link names, when it holds nothing but Chrome's two entries."""
        try:
            folder = os.path.dirname(os.readlink(profile + "/SingletonSocket"))
            real = os.path.realpath(folder)
            if (SOCKETS.fullmatch(os.path.basename(folder)) and os.path.dirname(real) == self.tmp and not os.path.islink(folder)
                    and os.lstat(real).st_uid == UID and set(os.listdir(real)) <= {"SingletonCookie", "SingletonSocket"}):
                return real
        except OSError:
            pass
        return ""

    def profile_why(self, path, folder, ids, live, quiet):
        """(why this profile stays, by itself and its session, or "", its KB)."""
        why = ("in a *-keep folder" if set_aside(path, folder) else "its name cannot be looked up among the open files" if odd(path)
               else self.session_busy(ids, live, quiet))
        if why:
            return why, 0
        names = os.listdir(path)
        lock = path + "/SingletonLock"  # a link "<host>-<pid>"
        pid = os.readlink(lock).rpartition("-")[2] if os.path.islink(lock) else ""
        if any(not PROFILE.fullmatch(n) for n in names):
            return "holds more than a profile", 0
        if pid.isdecimal() and alive(pid):
            return "its Chrome still runs", 0
        if os.lstat(path).st_uid != UID or os.path.realpath(path) != path:
            return "not a plain folder of ours", 0
        kb, why = self.look_inside(path, quiet)
        return why, kb

    def item_of(self, ids):
        """The item a session worked on, by its folder."""
        cwd = self.sessions[sorted(ids)[0]]["cwd"]
        return cwd[len(self.wt) + 1:].split("/")[0] if cwd.startswith(self.wt + "/") else os.path.basename(self.repo)

    def browser(self):
        if not os.path.isdir(self.root):
            return
        quiet = 0 if self.item else number("PROFILE_MIN_S", 3600)
        live, keep, parts, sizes = self.live_sessions(), collections.Counter(), {}, {}
        owners = {f: ids for f, ids in self.owned_folders()[0].items()
                  if f not in self.going and stat.S_ISDIR(os.lstat(f).st_mode) and os.lstat(f).st_uid == UID and os.path.realpath(f) == f}
        for folder, ids in owners.items():
            for path in self.find_profiles(folder):
                try:
                    why, sizes[path] = self.profile_why(path, folder, ids, live, quiet)
                except OSError:
                    why = "cannot be read"
                if why:
                    keep[why] += 1
                else:
                    parts[path] = folder
        looked, referred = time.monotonic(), self.referred(set(parts.values()), live, parts) if parts else None
        commands, opened = (text("ps", "-axww", "-o", "command="), [p for _, _, p in self.open_files()]) if parts else ("", [])
        go = []
        for path, folder in parts.items():
            why = referred(path) or (any(n in commands for n in forms(needle(path, folder))) or any(under(p, path) for p in opened)) and "in use by a process"
            if why:
                keep[why] += 1
            else:
                go.append(path)
        self.may += sum(sizes[p] for p in go)
        self.rows += [(sizes[p], p, self.whose(owners[parts[p]]), f"Chrome profile, {self.ended(owners[parts[p]])}; not in use, no text names it") for p in go]
        by = collections.defaultdict(list)
        for path in go:
            by[self.item_of(owners[parts[path]])].append(sizes[path])
        # no path is printed: a live session that reads one in this report would then "name it"
        if not self.item:
            most = sorted(by.items(), key=lambda b: -sum(b[1]))
            print(f"browser profiles left by ended sessions: {len(go)} may go ({size(sum(sizes[p] for p in go))})"
                  + (": " + ", ".join(f"{name} {len(kbs)} ({size(sum(kbs))})" for name, kbs in most) if most else "")
                  + (f"; kept {sum(keep.values())}: " + ", ".join(f"{n} {w}" for w, n in keep.most_common()) if keep else ""))
        done = freed = 0
        for path in go if self.do else []:
            folder = parts[path]
            if time.monotonic() - looked >= number("LOOK_S", 300):
                looked, referred = time.monotonic(), self.referred(set(parts.values()), self.live_sessions(), parts)
            try:  # again, right before
                why = (referred(path) or self.in_use(path, needle(path, folder)) and "in use by a process"
                       or self.profile_why(path, folder, owners[folder], self.live_sessions(), quiet)[0])
            except FileNotFoundError:
                why = "it changed"
            if why:
                self.failed("browser profile", path, why)
                continue
            sockets = self.sockets(path)
            why = f"Chrome profile of ended session {' '.join(sorted(owners[folder]))}, not in use, no text names it"
            if self.drop("browser profile", path, sizes[path], why):
                done, freed = done + 1, freed + sizes[path]
                if sockets and not self.in_use(sockets):
                    self.drop("browser socket", sockets, 0, "of the profile just removed")
        if self.item and done:
            print(f"tidy: {done} browser profile{'s' if done > 1 else ''} of {self.item} removed ({size(freed)})")

    # ---- worktrees, branches

    def worktree(self):
        live, go, kept = self.live_sessions(), [], []
        for w in self.worktrees():
            name = os.path.basename(w)
            if os.path.realpath(w) == self.repo or not os.path.isdir(w):
                continue
            if os.path.dirname(os.path.realpath(w)) != self.wt:
                kept.append(f"{name}: outside {os.path.basename(self.wt)}, owner unknown")
                self.loose += [(du(w), w, "nobody", f"a worktree outside {os.path.basename(self.wt)}; stays")] if self.listing else []
            elif any(n == name or under(c, w) for n, c in live.values()):
                kept.append(f"{name}: session alive")
            else:
                out = text(self.here + "/worktree-done.sh", w, "--careful", "--dry", ok=(0, 1, 3)).strip()
                if out.startswith("would remove "):
                    go.append((w, du(w)))
                    self.rows.append((*reversed(go[-1]), name, "worktree: its work is in main, nothing uncommitted, no live session or process in it"))
                else:
                    kept.append(f"{name}: {out.split(': ', 1)[-1]}")
        self.may, self.leaving = self.may + sum(k for _, k in go), {w for w, _ in go}
        if kept:
            self.stays.append(f"{len(kept)} worktrees (reasons above)")
        open_work = [k.split(":")[0] for k in kept if re.search(r": (not in |uncommitted)", k)]
        if open_work:
            self.decide.append(f"is the unfinished work in {len(open_work)} worktrees still wanted: {', '.join(open_work)}")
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

    # ---- build folders in worktrees that stay

    def built(self, w):
        """The folders in a worktree that a build or an install writes again; and the files git calls changed or new."""
        git = lambda *a: text("git", "--no-optional-locks", "-C", w, *a).split("\0")
        tracked, found, changed = set(git("ls-files", "-z")), [], []
        for line in git("status", "--porcelain", "-z", "--no-renames", "--untracked-files=all", "--ignored=matching"):
            at = line[3:].rstrip("/")
            if line[:2] != "!!":
                changed += [f"{w}/{at}"] if at else []
                continue
            beside, path = BUILT.get(os.path.basename(at)), f"{w}/{at}"
            if (beside is None or not line.endswith("/") or any(under(at, i) for i in INPUTS) or os.path.realpath(path) != path
                    or beside and not any(os.path.join(os.path.dirname(at), b) in tracked for b in beside)
                    or any(t.startswith(at + "/") for t in tracked)):
                continue
            found.append(path)
        return found, changed

    def tree_busy(self, w, quiet, changed):
        """Why nothing may be taken from this worktree now, or ""."""
        if any(n == os.path.basename(w) or under(c, w) for n, c in self.live_sessions().values()):
            return "session alive"
        if re.search(re.escape(w) + r"(?![A-Za-z0-9._-])", text("ps", "-axww", "-o", "command="), re.I) or any(under(p, w) for _, _, p in self.open_files()):
            return "in use by a process"
        used = [s["file"] for s in self.sessions.values() if under(s["cwd"], w)]
        used += [text("git", "-C", w, "rev-parse", "--absolute-git-dir").strip() + "/logs/HEAD", *changed]
        if quiet and any(os.lstat(f).st_mtime > self.now - quiet for f in used if os.path.lexists(f)):
            return f"used in the last {quiet // 3600} hours"
        return ""

    def slim(self):
        quiet = 0 if self.item else number("SLIM_H", 24) * 3600
        fresh = quiet or number("ITEM_SLIM_S", 600)  # one written a moment ago is somebody's, also when its item is done
        listed = text("git", "-C", self.repo, "worktree", "list", "--porcelain")
        locked = {b.split("\n")[0][9:] for b in listed.split("\n\n") if re.search(r"^locked", b, re.M)}
        keep, go, parts = collections.Counter(), {}, {}
        for w in self.worktrees():
            name = os.path.basename(w)
            if (w in locked | self.leaving or os.path.dirname(w) != self.wt or name.endswith("-keep") or not os.path.isdir(w)
                    or os.path.realpath(w) != w or self.item and name != self.item):
                continue
            if self.item and text(self.here + "/worktree-done.sh", w, "--dry", ok=(0, 1, 3)).startswith("would remove "):
                return  # item-close.sh removes all of it next
            found, changed = self.built(w)
            why = found and self.tree_busy(w, quiet, changed)
            if why:
                keep[why] += len(found)
                continue
            parts.update(dict.fromkeys(found, w))
        looked, referred = time.monotonic(), self.referred((), self.live_sessions(), parts, fresh) if parts else None
        for path, w in parts.items():
            kb, why = self.built_why(path, w, fresh, referred)
            if why:
                keep[why] += 1
            else:
                go.setdefault(w, []).append((path, kb))
        total = {w: sum(kb for _, kb in rows) for w, rows in go.items()}
        self.may += sum(total.values())
        self.rows += [(kb, path, os.path.basename(w), "build folder, written again by an install or a build; the worktree stays") for w, rows in go.items() for path, kb in rows]
        if not self.item:
            print(f"build folders in worktrees that stay: {sum(map(len, go.values()))} may go ({size(sum(total.values()))})"
                  + (": " + ", ".join(f"{os.path.basename(w)} {len(go[w])} ({size(total[w])})" for w in sorted(go, key=lambda w: -total[w])) if go else "")
                  + (f"; kept {sum(keep.values())}: " + ", ".join(f"{n} {w}" for w, n in keep.most_common()) if keep else ""))
        for w, rows in go.items() if self.do else []:
            for path, kb in rows:
                if time.monotonic() - looked >= number("LOOK_S", 300):
                    looked, referred = time.monotonic(), self.referred((), self.live_sessions(), parts, fresh)
                try:  # again, right before
                    found, changed = self.built(w)
                    why = "it changed" if path not in found else self.tree_busy(w, quiet, changed) or self.built_why(path, w, fresh, referred)[1]
                except FileNotFoundError:
                    why = "it changed"
                if why:
                    self.failed("slim", path, why)
                else:
                    self.drop("slim", path, kb, "git ignores it and a build or an install writes it again; the worktree stays")

    def built_why(self, path, folder, quiet, referred):
        why = ("in a *-keep folder" if set_aside(path, folder) else "its name cannot be looked up among the open files" if odd(path)
               else referred(path))
        if why:
            return 0, why
        try:
            return self.look_inside(path, quiet)
        except OSError:
            return 0, "cannot be read"

    # ---- our own names in the temp folder, old caches

    def temp_why(self, path, referred):
        s = os.lstat(path)
        if s.st_uid != UID or not (stat.S_ISDIR(s.st_mode) or stat.S_ISREG(s.st_mode)):
            return 0, "not a plain file or folder of ours"
        if max(s.st_mtime, s.st_ctime) > self.now - 86400:  # a copy may bring its old date along
            return 0, "changed in the last day"
        if odd(path):
            return 0, "its name cannot be looked up among the open files"
        kb, why = self.built_why(path, self.tmp, 86400, referred) if stat.S_ISDIR(s.st_mode) else (s.st_blocks // 2, referred(path))
        return kb, why or self.in_use(path) and "in use by a process" or ""

    def temp(self):
        names = tuple(n for n in self.profile_list("Temp names") if re.fullmatch(r"[A-Za-z0-9][\w.-]{5,}", n))
        found = [f"{self.tmp}/{f}" for f in sorted(os.listdir(self.tmp)) if f.startswith(names)] if names and os.path.isdir(self.tmp) else []
        if not found:
            return
        parts = {path: path for path in found}
        looked, referred, keep, go = time.monotonic(), self.referred((), self.live_sessions(), parts), collections.Counter(), []
        for path in found:
            try:
                kb, why = self.temp_why(path, referred)
            except FileNotFoundError:
                continue
            if why:
                keep[why] += 1
            else:
                go.append((path, kb))
        self.may += sum(kb for _, kb in go)
        self.loose += [(kb, path, "this project, by its name", "in the temp folder, unchanged for a day, not in use; may go") for path, kb in go]
        if keep:
            self.stays.append(f"{sum(keep.values())} of our folders in the temp folder (in use or new)")
        print(f"temp folder, names of this project: {len(go)} may go ({size(sum(kb for _, kb in go))})"
              + (f"; kept {sum(keep.values())}: " + ", ".join(f"{n} {w}" for w, n in keep.most_common()) if keep else ""))
        for path, kb in go if self.do else []:
            if time.monotonic() - looked >= number("LOOK_S", 300):
                looked, referred = time.monotonic(), self.referred((), self.live_sessions(), parts)
            try:
                why = self.temp_why(path, referred)[1]
            except FileNotFoundError:
                continue  # its own program removed it
            if why:
                self.failed("temp", path, why)
            else:
                self.drop("temp", path, kb, "a name of this project, unchanged for a day, not in use")

    def caches(self):
        names = tuple(n for n in self.profile_list("Cache names") if re.fullmatch(r"[A-Za-z0-9][\w.-]{2,}", n))
        if not names or not os.path.isdir(self.cache):
            return
        old, trees, limit = [], [os.path.realpath(w) for w in self.worktrees()], self.now - self.days * 86400
        for f in sorted(os.listdir(self.cache)):
            path = f"{self.cache}/{f}"
            if f.startswith(names) and os.path.isdir(path) and not os.path.islink(path) and not any(under(w, path) for w in trees):
                if max(os.lstat(p).st_mtime for p in [path] + [f"{path}/{x}" for x in os.listdir(path)]) < limit:
                    old.append(path)
        self.loose += [(du(path), path, "this project, by its name", f"cache, unchanged for {self.days} days; stays until Andy decides") for path in old] if self.listing else []
        if old:
            self.decide.append(f"may these old caches go ({size(du(*old))}): " + ", ".join(old))

    def last_lines(self):
        print(f"Freed {size(self.freed)}." if self.do else f"{size(self.may)} may go, nothing removed.")
        print("Stays: " + ("; ".join(self.stays) or "nothing of this project") + ".")
        if self.decide:
            print("For Andy to decide: " + "; ".join(self.decide) + ".")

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
        go, unknown, tells = [], [], 0
        folders = self.owned_folders()[0] if os.path.isdir(self.root) else {}
        waits = {self.item_of([i]) for f, ids in folders.items() if self.do or f not in self.going for i in ids}  # --do: what is still there
        for line in out.splitlines():
            name, sha, when, tree = line.split("\t")
            m = BRANCH.fullmatch(name)
            if tree or name in ("main", "master"):
                continue
            if not m:
                unknown.append(name)
            elif m[1] in live or self.item and m[1] != self.item:
                continue
            elif m[1] in waits and not self.own_commit("refs/heads/" + name, ref):
                tells += 1  # without it an older branch of that name would say: landed
            else:
                go.append((name, sha, int(when)))
        self.rows += [(0, "branch " + name, BRANCH.fullmatch(name)[1], f"merged into main, was {sha[:9]}") for name, sha, _ in go]
        self.loose += [(0, "branch " + name, "nobody", "merged, but not a name of ours; stays") for name in unknown]
        if not self.item:
            oldest = f" (oldest {int((self.now - min(g[2] for g in go)) / 86400)} days)" if go else ""
            print(f"merged branches: {len(go)} may go{oldest}" + (f"; {tells} without a commit of its own, its scratch folder is still there" if tells else "")
                  + (f"; owner unknown, left: {', '.join(unknown)}" if unknown else ""))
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
        self.rows += [(0, f"process {pid} {name}", self.whose({sid}), "a server or test run whose session ended") for pid, _, _, name, sid in go]
        self.loose += [(0, "process " + o, "nobody", "no known server, or its session is not clear; stays") for o in other]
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
        loose = [d for d in os.listdir(self.tmp) if SOCKETS.fullmatch(d)] if os.path.isdir(self.tmp) else []
        if loose:  # nothing in one says whose it is; Andy's own Chrome has one too
            kb = du(*(f"{self.tmp}/{d}" for d in loose))
            self.loose.append((kb, f"{len(loose)} small Chrome folder{'s' if len(loose) > 1 else ''} in {self.tmp}", "nobody", "one goes only with the profile that names it"))
            print(f"small Chrome folders in the temp folder: {len(loose)} ({size(kb)}), those no profile names stay: owner unknown")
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
        self.part("scratch folders", self.scratch)  # before the branch goes: it tells that the item landed
        self.part("browser profiles", self.browser)
        if not self.item:
            self.part("worktrees", self.worktree)
        self.part("merged branches", self.branch)
        self.part("processes", self.process)
        self.part("build folders", self.slim)
        if self.item:
            if self.freed:
                print(f"tidy: {self.item} gave back {size(self.freed)}")
        else:
            self.part("temp folder", self.temp)
            self.part("caches", self.caches)
            self.part("other", self.rest)
            if self.do:
                print(f"removed {self.done} ({size(self.freed)}), each in {self.state}/tidy.log")
            self.last_lines()
        if self.listing:
            self.write_list(self.listing)
            print(f"the list with paths: {self.listing}")
        return self.bad


def main():
    usage = "usage: tidy.sh <master> --repo <repo> [--do] [--item <item>] | --list <new file>"
    args, values, do = sys.argv[1:], {}, False
    master = args.pop(0) if args and not args[0].startswith("-") else ""
    while args:
        a = args.pop(0)
        if a == "--do":
            do = True
        elif a in ("--repo", "--item", "--list") and args:
            values[a] = args.pop(0)
        else:
            sys.exit(print(usage) or 2)
    repo, item = values.get("--repo", ""), values.get("--item", "")
    if not master or not os.path.isdir(repo) or ("--item" in values and not re.fullmatch(r"[A-Za-z0-9_-]+", item)):
        sys.exit(print(usage) or 2)
    listing = os.path.abspath(values["--list"]) if values.get("--list") else ""
    if "--list" in values and (do or item or not os.path.isdir(os.path.dirname(listing))):
        sys.exit(print(usage) or 2)
    if listing and os.path.lexists(listing):
        sys.exit(print(f"tidy: {listing} exists: give a new file") or 2)
    if not os.path.isdir(os.path.realpath(repo) + "/.git"):
        sys.exit(print("tidy: --repo takes the main checkout") or 2)
    tidy = Tidy(master, repo, do, item, listing)
    os.makedirs(tidy.state, exist_ok=True)
    with open(tidy.state + "/tidy.lock", "w", encoding="utf-8") as lock:
        until = time.monotonic() + (number("WAIT_S", 45) if item else 0)  # the end of an item comes once: it waits for the daily run
        while True:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                if time.monotonic() >= until:
                    sys.exit("tidy: another run is at work")
                time.sleep(0.5)
        if not item:   # what landed from elsewhere is only known after a fetch (item-close.sh has just made one)
            try:
                ssh = os.environ.get("GIT_SSH_COMMAND") or subprocess.run(["git", "-C", repo, "config", "core.sshCommand"],
                                                                          capture_output=True, text=True).stdout.strip() or "ssh"
                ssh += " -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=15"
                bad = subprocess.run(["git", "-C", repo, "-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=15", "fetch", "-q", "origin"],
                                     stdin=subprocess.DEVNULL, capture_output=True, timeout=120,
                                     env={**os.environ, "GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": ssh}).returncode
            except (OSError, subprocess.TimeoutExpired):
                bad = 1
            if bad:
                os.environ["MASTER_NO_ORIGIN"] = "1"   # worktree-done.sh: do not wait for it once more per worktree and branch
        sys.exit(tidy.all())


main()
