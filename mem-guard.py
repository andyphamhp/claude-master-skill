#!/usr/bin/python3
# Created by Andy
"""One job can never take the whole Mac down again (kernel panic of 31/12 01:50: a walk's six Chrome renderers grew to 55 GB on a
34 GB Mac, 40 swap files, the disk full, watchdog timeout). heavy.sh, watch.sh and a small launchd agent use this file.

  mem-guard.py ready                      before a job starts: exit 0 = room, exit 1 + one line = why it must wait
  mem-guard.py cap <kind>                 the memory cap of that kind of job, in MB
  mem-guard.py job <pid> <pgid|-> <kind> <label> <file>
                                          watch one heavy.sh job: sums its whole tree every second, stops it over its cap or when the
                                          machine is near the edge. <file> gets the readings (json); $MASTER_MEM_TOKEN = its token
  mem-guard.py verdict <file>             why that job was stopped
  mem-guard.py sweep                      one look at the jobs of our sessions that run outside heavy.sh (what the agent repeats)
  mem-guard.py agent                      the same every 5 s, for launchd (com.andy.master-mem)
  mem-guard.py machine                    "low|mid|ok<TAB>numbers" for watch.sh (MEMORY event)
  mem-guard.py --install | --uninstall | --status      the launchd agent

MEASURE: phys_footprint (proc_pid_rusage), what Activity Monitor calls Memory. It counts compressed and swapped pages; the resident
size of `ps` does not, so it goes DOWN while a job eats the machine.
WHOSE PROCESS: a heavy.sh job = what descends from it, also when it made its own process group or lost its parent: macOS keeps the
unique number of the process that started another one, also after that one has ended, and never uses it twice. The token in the
environment tells the rest (macOS shows the environment of node and python, not of zsh, perl or Chrome). Outside heavy.sh only a
process that carries $MASTER_ITEM in its own or an ancestor's environment is ours (open-session.sh sets it). Everything else is only
ever reported. An app window (/Applications, not headless, no profile folder of its own) and a session's `claude` are never stopped; a
`claude -p` that a heavy.sh job started is part of that job.
WHO WATCHES THE GUARD: `job` runs its work in a child and starts it again when it dies; when both are gone the agent takes the job over,
with the cap of that job, after three looks.
Every stop is by exact pid, checked against its start time just before the signal: TERM, 3 s, KILL.
Settings (machine.env or the caller; MB unless said): see LIMITS. Test hook: MASTER_MEM_FAKE=<file> of key=value lines (free, pressure,
swap, segments, disk) in place of the machine's readings, read again at every look; MASTER_MEM_ITEMS=<regex>: `sweep` and the agent stop
only jobs of sessions whose name matches it (the tests look at a Mac where real sessions work)."""
import ctypes
import json
import os
import re
import select
import signal
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
STATE = os.environ.get('MASTER_STATE_DIR') or os.path.join(HERE, 'state')
DIR = os.path.join(STATE, 'heavy')
ALERTS = os.path.join(DIR, 'mem-alerts')
LABEL = 'com.andy.master-mem'
MB = 1048576

LIMITS = {
    # a job may start only with at least this much free memory (%), free disk for swap to grow, and at most this much swap in use
    'MASTER_MEM_MIN_FREE': 15, 'MASTER_MEM_MIN_DISK': 10000, 'MASTER_MEM_MAX_SWAP': 12000,
    # the edge: past one of these the largest job we may stop is stopped, whatever its cap
    'MASTER_MEM_EDGE_SWAP': 20000, 'MASTER_MEM_EDGE_SEGMENTS': 60, 'MASTER_MEM_EDGE_DISK': 5000,
    'MASTER_MEM_EDGE_JOB': 2000,   # a job smaller than this is not worth stopping at the edge
    'MASTER_MEM_EDGE_HOLD': 20,    # seconds between two stops at the edge: the first one must show its effect
    # caps per kind of job (perf-kind.awk)
    'MASTER_MEM_CAP_BROWSER': 8000, 'MASTER_MEM_CAP_REPLAY': 8000, 'MASTER_MEM_CAP_SWEEP': 8000, 'MASTER_MEM_CAP_SUITE': 12000,
    'MASTER_MEM_CAP_RELATED': 12000, 'MASTER_MEM_CAP_TYPECHECK': 8000, 'MASTER_MEM_CAP_BUILD': 12000, 'MASTER_MEM_CAP_OTHER': 12000,
    'MASTER_MEM_CAP_OUTSIDE': 8000,  # one job of our sessions outside heavy.sh
    'MASTER_MEM_REPORT': 10000,      # one process that is not ours: report it
    'MASTER_MEM_EVERY': 1, 'MASTER_MEM_AGENT_EVERY': 5,     # seconds between two looks
    'MASTER_HEAVY_IDLE_JOB_CPU': 5,     # % of one core: a job whose whole tree stays below it is idle (heavy.sh lends its slot)
}


def read_machine_env():
    try:
        with open(os.path.join(STATE, 'machine.env')) as f:
            for line in f:
                k, sep, v = line.rstrip('\n').partition('=')
                if sep and re.match(r'MASTER_[A-Z_]+$', k) and not os.environ.get(k):
                    os.environ[k] = v
    except OSError:
        pass


def number(name):
    """The setting as a number, or None when it is unset or no use as a limit (text, nan, inf, below 0)."""
    try:
        v = float(os.environ.get(name) or 'nan')
    except ValueError:
        return None
    return v if 0 <= v < float('inf') else None


def limit(name):
    v = number(name)
    return float(LIMITS[name]) if v is None or (v == 0 and '_CAP_' in name) else v     # a cap of 0 would stop everything


def cap_of(kind):
    v = number('MASTER_MEM_CAP')
    if v:
        return v
    name = 'MASTER_MEM_CAP_' + kind.upper()
    return limit(name if name in LIMITS else 'MASTER_MEM_CAP_OTHER')


# --- processes ----------------------------------------------------------------------------------------------------------------
libproc = ctypes.CDLL('/usr/lib/libproc.dylib', use_errno=True)
libc = ctypes.CDLL('/usr/lib/libSystem.B.dylib', use_errno=True)


class BSD(ctypes.Structure):    # struct proc_bsdinfo
    _fields_ = [(n, ctypes.c_uint32) for n in ('flags', 'status', 'xstatus', 'pid', 'ppid', 'uid', 'gid', 'ruid', 'rgid', 'svuid',
                                               'svgid', 'rfu')] + \
               [('comm', ctypes.c_char * 16), ('name', ctypes.c_char * 32)] + \
               [(n, ctypes.c_uint32) for n in ('nfiles', 'pgid', 'pjobc', 'tdev', 'tpgid')] + \
               [('nice', ctypes.c_int32), ('sec', ctypes.c_uint64), ('usec', ctypes.c_uint64)]


class Usage(ctypes.Structure):  # struct rusage_info_v2
    _fields_ = [('uuid', ctypes.c_uint8 * 16)] + [('f%d' % i, ctypes.c_uint64) for i in range(18)]


class Unique(ctypes.Structure):    # struct proc_uniqidentifierinfo
    _fields_ = [('uuid', ctypes.c_uint8 * 16), ('own', ctypes.c_uint64), ('parent', ctypes.c_uint64), ('ver', ctypes.c_int32),
                ('over', ctypes.c_int32), ('r2', ctypes.c_uint64), ('r3', ctypes.c_uint64)]


class P:
    __slots__ = ('pid', 'ppid', 'pgid', 'uid', 'start', 'name', 'uniq', 'puniq')

    def __init__(self, pid, b):
        self.pid, self.ppid, self.pgid, self.uid = pid, b.ppid, b.pgid, b.uid
        self.start = b.sec * 1000000 + b.usec
        self.name = (b.name or b.comm).decode('utf-8', 'replace')
        # its own number and that of the process that started it; 0 = not known (1 is launchd, never one of ours)
        u = Unique()
        ok = libproc.proc_pidinfo(pid, 17, ctypes.c_uint64(0), ctypes.byref(u), ctypes.sizeof(u)) == ctypes.sizeof(u)
        self.uniq, self.puniq = (u.own, u.parent) if ok else (0, 0)

    @property
    def key(self):
        return self.pid, self.start


def info(pid):
    b = BSD()
    if libproc.proc_pidinfo(pid, 3, ctypes.c_uint64(0), ctypes.byref(b), ctypes.sizeof(b)) != ctypes.sizeof(b) or b.status == 5:
        return None             # gone, a zombie, or another user's
    return P(pid, b)


def processes():
    """{pid: P} of this user's living processes. Other users' processes cannot be read, and are never ours to stop."""
    buf = (ctypes.c_int * 8192)()
    n = libproc.proc_listallpids(buf, ctypes.sizeof(buf))
    out = {}
    for pid in buf[:max(n, 0)]:
        p = info(pid) if pid > 1 else None
        if p and p.uid == os.getuid():
            out[pid] = p
    return out


def children(pid):
    buf = (ctypes.c_int * 1024)()
    n = libproc.proc_listchildpids(pid, buf, ctypes.sizeof(buf))
    return [c for c in buf[:max(min(n, 1024), 0)] if c > 1]


def mb(pid):
    u = Usage()
    if libproc.proc_pid_rusage(pid, 2, ctypes.byref(u)) != 0:
        return 0.0
    return u.f7 / MB            # phys_footprint


class Timebase(ctypes.Structure):
    _fields_ = [('numer', ctypes.c_uint32), ('denom', ctypes.c_uint32)]


_tb = Timebase()
libc.mach_timebase_info(ctypes.byref(_tb))
TICK = _tb.numer / max(_tb.denom, 1) / 1e9      # seconds in one unit of the CPU times below


def cpu(pid):
    """CPU seconds of a process so far, with those of its children that have ended."""
    u = Usage()
    if libproc.proc_pid_rusage(pid, 2, ctypes.byref(u)) != 0:
        return 0.0
    return (u.f0 + u.f1 + u.f10 + u.f11) * TICK


class Idle:
    """Since when a job has done next to nothing: the last time its whole tree used more than the limit within a minute."""
    SPAN = 60

    def __init__(self, since=0):
        now = time.time()
        self.since, self.last, self.at, self.began, self.used = since or now, None, now, now, 0.0

    def look(self, procs):
        now, new = time.time(), {p.key: cpu(p.pid) for p in procs.values()}
        if now - self.at > 30:                  # the Mac slept, or this guard stood still: nobody looked, so it does not count
            self.since = min(self.since + now - self.at, now)
        if self.last is not None:               # one that is new since the last look counts whole
            self.used += sum(max(c - self.last.get(k, 0.0), 0.0) for k, c in new.items())
        self.last, self.at = new, now
        if self.used >= max(limit('MASTER_HEAVY_IDLE_JOB_CPU'), 0.1) / 100 * self.SPAN:
            self.since, self.began, self.used = now, now, 0.0
        elif now - self.began >= self.SPAN:
            self.began, self.used = now, 0.0
        return int(self.since)


def args_env(pid):
    """(executable path, arguments, environment dict) of a process, or ('', [], {}) when macOS does not show them."""
    mib = (ctypes.c_int * 3)(1, 49, pid)    # CTL_KERN, KERN_PROCARGS2
    size = ctypes.c_size_t(1048576)
    buf = ctypes.create_string_buffer(size.value)
    if libc.sysctl(mib, 3, buf, ctypes.byref(size), None, ctypes.c_size_t(0)) != 0 or size.value < 5:
        return '', [], {}
    raw = buf.raw[:size.value]
    argc = int.from_bytes(raw[:4], sys.byteorder)
    end = raw.find(b'\0', 4)
    path = raw[4:end].decode('utf-8', 'replace')
    while end < len(raw) and raw[end] == 0:
        end += 1
    words = [w.decode('utf-8', 'replace') for w in raw[end:].split(b'\0')]
    env = {}
    for w in words[argc:]:
        k, sep, v = w.partition('=')
        if sep:
            env.setdefault(k, v)
    return path, words[:argc], env


# --- the machine ----------------------------------------------------------------------------------------------------------------
def sysctl(name, ctype=ctypes.c_uint32):
    v, size = ctype(), ctypes.c_size_t(ctypes.sizeof(ctype))
    return v if libc.sysctlbyname(name.encode(), ctypes.byref(v), ctypes.byref(size), None, ctypes.c_size_t(0)) == 0 else None


class Swap(ctypes.Structure):
    _fields_ = [('total', ctypes.c_uint64), ('avail', ctypes.c_uint64), ('used', ctypes.c_uint64), ('page', ctypes.c_uint32),
                ('enc', ctypes.c_uint32)]


def readings():
    """free %, pressure 1 / 2 / 4, swap used MB, compressor segments in % of the limit, free disk MB. A reading we cannot take is left at its
    harmless value: a broken reading must not stop a job."""
    r = {'free': 100.0, 'pressure': 1.0, 'swap': 0.0, 'segments': 0.0, 'disk': 1e9}
    v = sysctl('kern.memorystatus_level')
    if v is not None:
        r['free'] = float(v.value)
    v = sysctl('kern.memorystatus_vm_pressure_level')
    if v is not None:
        r['pressure'] = float(v.value)
    v = sysctl('vm.swapusage', Swap)
    if v is not None:
        r['swap'] = v.used / MB
    total, top = sysctl('vm.compressor.segment.total'), sysctl('vm.compressor.segment.limit')
    if total is not None and top is not None and top.value:
        r['segments'] = 100.0 * total.value / top.value
    try:
        s = os.statvfs('/System/Volumes/VM')
        r['disk'] = s.f_bavail * s.f_frsize / MB
    except OSError:
        pass
    fake = os.environ.get('MASTER_MEM_FAKE')
    if fake:
        try:
            with open(fake) as f:
                for line in f:
                    k, sep, val = line.strip().partition('=')
                    if sep and k in r:
                        r[k] = float(val)
        except (OSError, ValueError):
            pass
    return r


def numbers(r):
    return 'free %.0f%%, pressure %.0f, swap %.1f GB, disk free %.0f GB' % (r['free'], r['pressure'], r['swap'] / 1000, r['disk'] / 1000)


def not_ready(r):
    why = []
    if r['free'] < limit('MASTER_MEM_MIN_FREE'):
        why.append('only %.0f%% memory free (needs %.0f%%)' % (r['free'], limit('MASTER_MEM_MIN_FREE')))
    if r['pressure'] >= 2:
        why.append('memory pressure is %s' % ('critical' if r['pressure'] >= 4 else 'high'))
    if r['swap'] > limit('MASTER_MEM_MAX_SWAP'):
        why.append('%.1f GB swap in use (limit %.0f GB)' % (r['swap'] / 1000, limit('MASTER_MEM_MAX_SWAP') / 1000))
    if r['disk'] < limit('MASTER_MEM_MIN_DISK'):
        why.append('only %.1f GB disk free for swap to grow (needs %.0f GB)' % (r['disk'] / 1000, limit('MASTER_MEM_MIN_DISK') / 1000))
    return ', '.join(why)


def edge(r):
    """Why the machine is close to the point where macOS stops answering, or ''. Free memory in % is not used: on 31/12 01:37 it read 80 %
    with 33 GB in swap."""
    if r['swap'] >= limit('MASTER_MEM_EDGE_SWAP'):
        return '%.1f GB swap in use' % (r['swap'] / 1000)
    if r['segments'] >= limit('MASTER_MEM_EDGE_SEGMENTS'):
        return 'the memory compressor is %.0f%% full' % r['segments']
    if r['disk'] < limit('MASTER_MEM_EDGE_DISK') and r['swap'] > 2000:
        return 'only %.1f GB disk left while swapping' % (r['disk'] / 1000)
    if r['pressure'] >= 4:
        return 'memory pressure is critical'
    return ''


class Edge:
    """The edge counts when it is seen three looks in a row."""

    def __init__(self):
        self.seen = 0

    def look(self):
        r = readings()
        why = edge(r)
        self.seen = self.seen + 1 if why else 0
        return '%s (%s)' % (why, numbers(r)) if self.seen >= 3 else ''


# --- files ----------------------------------------------------------------------------------------------------------------------
def write(path, data):
    tmp = '%s.%d' % (path, os.getpid())
    try:
        with open(tmp, 'w') as f:
            json.dump(data, f)
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass


def reports(living=True):
    """What the guards (one per heavy.sh job, one agent) saw last: fresh ones of living guards, or those of guards that are gone."""
    out = []
    try:
        names = [n for n in os.listdir(DIR) if re.match(r'mem-\d+\.json$', n)]
    except OSError:
        return out
    for n in names:
        path = os.path.join(DIR, n)
        try:
            with open(path) as f:
                d = json.load(f)
            d['file'] = path
            fresh = info(int(d['guard'])) is not None and time.time() - d['at'] < 60
            if fresh == living:
                out.append(d)
            if not fresh and time.time() - d['at'] > 86400:
                os.unlink(path)
        except (OSError, ValueError, KeyError, TypeError):
            pass
    return out


def tell(text):
    """To heavy.sh through the pipe it gave us: a stop is explained also when the disk is full."""
    try:
        fd = int(os.environ['MASTER_MEM_TELL'])
        os.set_blocking(fd, False)
        os.write(fd, (re.sub(r'\s+', ' ', text) + '\n').encode()[-4000:])
    except (KeyError, ValueError, OSError):
        pass


def alert(text):
    try:
        with open(ALERTS, 'a') as f:
            f.write('%s\t%s\n' % (time.strftime('%Y-%m-%dT%H:%M:%S'), re.sub(r'\s+', ' ', text)))
    except OSError:
        pass


def event(name, item, detail):
    try:
        os.makedirs(os.path.join(STATE, 'perf'), exist_ok=True)
        with open(os.path.join(STATE, 'perf', 'events.log'), 'a') as f:
            f.write('%s\t%s\t%s\t%s\n' % (time.strftime('%Y-%m-%dT%H:%M:%S'), name, item, detail))
    except OSError:
        pass


def my_turn(total, act=True):
    """At the edge one job is stopped at a time, the largest: is that mine? Then hold the others for a while."""
    if total < limit('MASTER_MEM_EDGE_JOB'):
        return False
    hold = os.path.join(DIR, 'mem-edge-hold')
    try:
        if time.time() - os.stat(hold).st_mtime < limit('MASTER_MEM_EDGE_HOLD'):
            return False
    except OSError:
        pass
    for d in reports():
        if d['guard'] != os.getpid() and not d.get('done') and (d.get('mb', 0), d['guard']) > (total, os.getpid()):
            return False
    if act:
        write(hold, {})
    return True


# --- a tree of processes ----------------------------------------------------------------------------------------------------------
def biggest(sizes, procs):
    pid = max(sizes, key=sizes.get)
    return '%s (pid %d, %.0f MB)' % (procs[pid].name, pid, sizes[pid])


def send(p, sig):
    """Signal exactly this process: the pid must still belong to the process we looked at."""
    now = info(p.pid)
    if now is None or now.key != p.key or p.pid in (os.getpid(), 1):
        return
    try:
        os.kill(p.pid, sig)
    except OSError:
        pass


def stop(members):
    """members() → {pid: P} of what is alive now. TERM, up to 3 s, then KILL, also for what was born meanwhile."""
    for p in members().values():
        send(p, signal.SIGTERM)
    end = time.time() + 3
    while time.time() < end and members():
        time.sleep(0.2)
    for _ in range(20):
        left = members()
        if not left:
            break
        for p in left.values():
            send(p, signal.SIGKILL)
        time.sleep(0.1)
    return not members()


# A session opened from inside a job (open-session.sh: screen → login → claude) is not part of that job.
SESSION = ('SCREEN', 'screen', 'login', 'tmux')
# An app of the user, at any depth below an Applications folder (Simulator lives inside Xcode.app). Not the Python.app of a framework.
APP = re.compile(r'(/System)?(/Users/[^/]+)?/Applications/(?:(?!\.framework/).)+?\.app/Contents/(MacOS|Frameworks)/')


class Facts:
    """What the arguments and the environment of a process say, read once per process and program (an exec changes both)."""

    def __init__(self):
        self.seen = {}

    def of(self, p):
        """(session item or '', is claude, app window, tokens of the heavy.sh jobs it was started in)"""
        k = p.key + (p.name,)
        if k not in self.seen:
            path, args, env = args_env(p.pid)
            words = ' '.join(args)
            base = os.path.basename(args[0]) if args else p.name
            window = bool(APP.match(path)) and '--headless' not in words and '--user-data-dir' not in words
            self.seen[k] = (env.get('MASTER_ITEM', ''), 'claude' in (base, os.path.basename(path), p.name), window,
                            env.get('MASTER_MEM_TOKENS', '').split(','))
        return self.seen[k]

    def forget(self, procs):
        alive = {p.key + (p.name,) for p in procs.values()}
        self.seen = {k: v for k, v in self.seen.items() if k in alive}


class Job:
    """The processes of one heavy.sh job."""

    def __init__(self, root, pgid, token, since=0):
        self.token = token
        self.groups = {pgid} if pgid else set()     # process groups the job made
        first = info(root)
        self.known = {first.key} if first else set()
        self.uniqs = {first.uniq: 1} if first and first.uniq else {}    # every process it ever had, in order: they own their orphans
        self.since = since or (first.start if first else int(time.time() * 1e6) - 5000000)
        self.facts = Facts()
        self.never = set()          # what is not part of it, whatever its parent says
        self.first = True

    def save(self):
        return {'groups': sorted(self.groups), 'uniqs': list(self.uniqs)[-500:]}

    def load(self, d, runner):
        """Go on where a guard that died left off."""
        self.known |= {tuple(k) for k in d.get('pids', []) if k not in runner}
        self.uniqs.update((u, 1) for u in d.get('uniqs', []))
        self.groups = set(d.get('groups', []))
        self.first = False

    def adopt(self, p):
        """A process just forked by one of ours. The next look drops it again when it turns into a session (screen, tmux)."""
        if p.pid == os.getpid() or p.start < self.since or p.key in self.never or p.name in SESSION:
            return False
        self.known.add(p.key)
        if p.uniq:
            self.uniqs[p.uniq] = 1
        return True

    def by_token(self, p, procs, mine):
        """The processes that p brings in: p carries our token, so what stands between it and the job (a shell whose own starter has
        ended) is ours too. Nothing when p belongs to a session or to an app window that was opened from inside the job."""
        if not self.token or self.token not in self.facts.of(p)[3]:
            return []
        chain = []
        while p is not None and p.pid not in mine and p.start >= self.since and p.pid not in {c.pid for c in chain}:
            _, is_claude, window, _ = self.facts.of(p)
            if is_claude or window or p.name in SESSION or p.key in self.never or p.pid == os.getpid():
                return []
            chain.append(p)
            p = procs.get(p.ppid)
        if p is not None and p.pid not in mine and (p.name in SESSION or self.facts.of(p)[1]):
            return []
        return chain

    def members(self):
        procs = processes()
        self.facts.forget(procs)
        for p in procs.values():
            if p.name in SESSION:               # seen between its fork and its exec
                self.known.discard(p.key)
                self.uniqs.pop(p.uniq, None)
        mine = {pid for pid, p in procs.items() if p.key in self.known}
        # A group counts while a process we know is in it: only then can its number not have gone to somebody else. (The first look
        # takes the group heavy.sh has just made as it is: its first process may be gone already.)
        groups = self.groups if self.first else {procs[pid].pgid for pid in mine} & self.groups
        groups = groups | {pid for pid in mine if procs[pid].pgid == pid}
        self.first = False
        more = True
        while more:
            more = False
            for pid, p in procs.items():
                if pid in mine or p.start < self.since or pid == os.getpid() or p.key in self.never or p.name in SESSION:
                    continue
                if p.ppid in mine or p.pgid in groups or p.puniq in self.uniqs:
                    new = [p]
                else:
                    new = self.by_token(p, procs, mine)
                for n in new:
                    mine.add(n.pid)
                    if n.uniq:
                        self.uniqs[n.uniq] = 1
                    if n.pgid == n.pid:
                        groups.add(n.pid)
                    more = True
        mine.discard(os.getpid())
        self.known = {procs[pid].key for pid in mine}
        self.groups = groups
        return {pid: procs[pid] for pid in mine}


class Forks:
    """The kernel tells of every fork in the job (kqueue), so a launcher that lives for some milliseconds is written down while it
    lives and what it lets go of is known by its parent's unique number, also when macOS hides the environment. Between two looks
    alone such a process would be lost."""

    def __init__(self, job):
        self.job, self.seen, self.kq = job, set(), select.kqueue()

    def watch(self, p):
        """False when p is watched already, or has ended."""
        if p.key in self.seen:
            return False
        self.seen.add(p.key)
        try:
            self.kq.control([select.kevent(p.pid, select.KQ_FILTER_PROC, select.KQ_EV_ADD | select.KQ_EV_CLEAR, select.KQ_NOTE_FORK)], 0)
        except OSError:
            return False
        return True

    def forked(self, pid):
        """Write down the children of a process of the job, and theirs: they may have forked before we watched them."""
        parent = info(pid)
        if parent is None or parent.key not in self.job.known or parent.name in SESSION:
            return
        for c in children(pid):
            p = info(c)
            if p and p.puniq == parent.uniq and p.key not in self.seen and self.job.adopt(p) and self.watch(p):
                self.forked(c)

    def wait(self, procs, seconds):
        """Sleep that long, but write down each new process at once."""
        self.seen &= self.job.known
        for p in procs.values():
            if self.watch(p):
                self.forked(p.pid)
        until = time.monotonic() + seconds
        while True:
            left = until - time.monotonic()
            for e in self.kq.control(None, 256, max(left, 0)):
                self.forked(e.ident)
            if left <= 0:
                return


def leave(path, parent):
    """The last readings are for heavy.sh. It may have ended before they were complete: then nobody else removes them."""
    for _ in range(100):
        now = info(parent.pid) if parent else None
        if now is None or now.key != parent.key:
            try:
                os.unlink(path)
            except OSError:
                pass
            return
        time.sleep(0.2)


def guard_job(root, *rest):
    """Runs the guard in a child and starts it again when it dies (killed, or an error): a job without its guard is what 31/12 was."""
    parent = info(os.getppid())
    try:
        os.setpgid(0, 0)        # Ctrl-C on the job must not end its guard
    except OSError:
        pass
    me = info(os.getpid())
    runner = [list(p.key) for p in (parent, me) if p]       # heavy.sh and this process: the agent leaves them alone too
    for again in range(20):
        pid = os.fork()
        if pid == 0:
            code = 1
            try:
                run_job(root, *rest, parent, runner, again)
                code = 0
            except Exception as e:
                print('%s %r' % (time.strftime('%FT%T'), e), file=sys.stderr, flush=True)
            finally:
                os._exit(code)
        if os.waitpid(pid, 0)[1] == 0:
            return
        time.sleep(min(0.1 * (again + 1), 1))


def run_job(root, pgid, kind, label, path, parent, runner, again):
    try:
        since = int(os.environ.get('MASTER_MEM_SINCE') or 0) * 1000000
    except ValueError:
        since = 0
    job, cap, near = Job(root, pgid, os.environ.get('MASTER_MEM_TOKEN', ''), since), cap_of(kind), Edge()
    every = max(limit('MASTER_MEM_EVERY'), 0.05)
    peak, empty, state, began = 0.0, 0, {}, time.time()
    old, forks = {}, Forks(job)
    runner = runner + [list(info(os.getpid()).key)]     # this process too: when it stands still it is no part of the job
    if again:
        try:
            with open(path) as f:
                old = json.load(f)
        except (OSError, ValueError):
            pass
        job.load(old, runner)
        peak = float(old.get('peak', 0))
    idle = Idle(old.get('idle_since', 0))
    while empty < 2:
        procs = job.members()
        forks.wait(procs, 0)            # before the first readings are written: heavy.sh lets the job begin when they are there
        sizes = {pid: mb(pid) for pid in procs}
        total = sum(sizes.values())
        peak = max(peak, total)
        empty = 0 if procs else empty + 1
        state = {'guard': os.getpid(), 'at': time.time(), 'mb': round(total), 'peak': round(peak), 'cap': cap, 'kind': kind,
                 'label': label, 'item': os.environ.get('MASTER_ITEM', ''), 'pids': [list(p.key) for p in procs.values()] + runner,
                 'runner': runner, 'token': os.environ.get('MASTER_MEM_TOKEN', ''), 'idle_since': idle.look(procs)}
        state.update(job.save())
        text = old.get('stopped', '')           # the guard before this one died while it was stopping the job
        if not text:
            write(path, state)
        if procs and not text:
            at_edge, why = near.look(), ''
            if total > cap:
                why = 'its memory went over the cap of %.0f MB (kind: %s)' % (cap, kind)
            elif at_edge and my_turn(total):
                why = 'the Mac is close to its memory limit: %s, and this job is the largest' % at_edge
            if why:
                text = 'stopped "%s": %s. It held %.0f MB in %d processes, largest %s' % (
                    label, why, total, len(procs), biggest(sizes, procs))
        if text:
            tell(text)                                   # first the verdict: heavy.sh reads it as soon as the job is gone
            write(path, dict(state, stopped=text))
            if not stop(job.members):
                text += '. Some of its processes are STILL ALIVE: ' + ' '.join(str(p) for p in job.members())
            alert(text)
            write(path, dict(state, stopped=text, done=True))
            tell('done ' + text)
            return leave(path, parent)
        # quick at first (what starts and lets go of its children at once), slow for what a finished job left behind
        forks.wait(procs, min(every, 0.2) if time.time() - began < 3 else every if info(root) or not procs else every * 3)
    write(path, dict(state, mb=0, pids=[], done=True))
    leave(path, parent)


# --- jobs outside heavy.sh -----------------------------------------------------------------------------------------------------------

class Sweep:
    """Jobs of our sessions that did not go through heavy.sh. State is kept between looks, so each thing is reported once."""

    def __init__(self):
        self.said = set()
        self.facts = Facts()
        self.owned = {}         # (pid, start) → item. macOS hides the environment of Chrome: one that outlives its walk is known only from here
        self.uniqs = {}         # unique number → item, also of processes that have ended: their orphans are ours too
        self.near = Edge()
        # a heavy.sh job keeps its own cap when its guard is gone; (pid, start) → (cap, file of its readings, its token) and unique
        # number → the same. File and token tell two jobs of one parent apart. A job inside a job counts as part of the outer one, as
        # it does for a living guard: the outer one lists the most processes and stands higher in the tree
        self.caps, self.ucaps = {}, {}
        self.lost = {}          # (pid, start) → looks in a row without a guard. Its keeper may be starting a new one, or the Mac just woke up
        self.patience = 3

    def look(self, act=True):
        procs = processes()
        self.facts.forget(procs)
        living, gone = reports(), reports(living=False)
        runners, caps = set(), {}
        for d in living + gone:
            if 'cap' in d:
                runners |= {tuple(k) for k in d.get('runner', [])}
                for k in d.get('pids', []):
                    caps[tuple(k)] = max((len(d['pids']), (d['cap'], d['file'], d.get('token', ''))), caps.get(tuple(k), (0, ())))
        self.caps.update((k, own) for k, (_, own) in caps.items())
        # what a guard that is gone knew: a heavy.sh job whose guard was killed, or the agent before this one
        for d in gone:
            for k in d.get('pids', []) if not d.get('done') else []:       # (master's own jobs have no item)
                self.owned.setdefault(tuple(k), d.get('item') or 'unknown')
            for pid, start, item in d.get('owned', []):
                self.owned.setdefault((pid, start), item)
        alive = {p.key for p in procs.values()}
        self.owned = {k: v for k, v in self.owned.items() if k in alive}
        self.caps = {k: v for k, v in self.caps.items() if k in alive}
        guarded = {(pid, start) for d in living if d['guard'] != os.getpid() for pid, start in d.get('pids', [])}
        self.lost = {k: self.lost.get(k, 0) + 1 for k in alive - guarded}
        guards = {d['guard'] for d in living} | {os.getpid()}
        groups, items, sizes, foreign = {}, {}, {}, []
        for p in procs.values():
            sizes[p.pid] = mb(p.pid)
            if p.pid in guards or p.key in runners:         # heavy.sh itself stays: it says why its job was stopped
                continue
            # climb to the session: the job is the topmost process below `claude`, or below launchd when its parent is gone
            chain, q, item, own = [], p, '', None
            window = False
            while q is not None and q.pid not in {c.pid for c in chain}:
                name, is_claude, win, _ = self.facts.of(q)
                if is_claude:
                    item = item or name
                    break
                chain.append(q)
                item = item or name or self.owned.get(q.key, '') or self.uniqs.get(q.puniq, '')
                known = self.caps.get(q.key) or self.ucaps.get(q.puniq)
                # a heavy.sh in the chain only when nothing below it is known: the shell that started one job may have become it (exec)
                own = (own or known) if q.key in runners else (known or own)
                # a helper of an app window is part of that window; its own arguments do not tell
                window = window or (win and ('Helper' not in q.name or (procs.get(q.ppid) is None and q.key not in self.owned)))
                q = procs.get(q.ppid)
            if item and not re.search(os.environ.get('MASTER_MEM_ITEMS') or '', item):
                continue
            if item and chain and not window:
                # an orphan of ours may hang below something that is not ours: only the part that carries the item
                while not (q is not None and self.facts.of(q)[1]) and len(chain) > 1 and not (
                        self.facts.of(chain[-1])[0] or chain[-1].key in self.owned or chain[-1].puniq in self.uniqs):
                    chain.pop()
                self.owned[p.key] = item        # also of a guarded job: its guard may die
                if p.uniq and p.name not in SESSION:
                    self.uniqs[p.uniq] = item
                    if own:
                        self.ucaps[p.uniq] = own
                if own:
                    self.caps[p.key] = own
                if p.key not in guarded:
                    key = (None if own else chain[-1].key, '' if own else item, own)      # also the orphans of a heavy.sh job
                    groups.setdefault(key, {})[p.pid] = p
                    if items.get(key, 'unknown') == 'unknown':
                        items[key] = item
            elif sizes[p.pid] > limit('MASTER_MEM_REPORT') and p.key not in guarded:
                foreign.append(p)
        for u in list(self.uniqs)[:-5000]:
            del self.uniqs[u]
            self.ucaps.pop(u, None)
        for p in foreign:
            if p.key not in self.said:
                self.said.add(p.key)
                text = '%s (pid %d) holds %.0f MB. It is not a job of our sessions, so nothing was stopped' % (p.name, p.pid, sizes[p.pid])
                alert(text) if act else print(text)
        self.said = {k for k in self.said if k in alive and sizes.get(k[0], 0) > limit('MASTER_MEM_REPORT') * 0.8}

        def waited(g):      # by what the guard had listed: what was born after its last readings never had a guard
            listed = [p.key for p in g.values() if p.key in caps] or [p.key for p in g.values()]
            return max(self.lost.get(k, 0) for k in listed)
        big = sorted(((sum(sizes[i] for i in g), k, g) for k, g in groups.items()
                      if not k[2] or waited(g) >= self.patience), key=lambda x: -x[0])
        top = big[0][0] if big else 0
        if act:
            write(os.path.join(DIR, 'mem-%d.json' % os.getpid()),
                  {'guard': os.getpid(), 'at': time.time(), 'mb': round(top), 'kind': 'outside', 'label': 'agent', 'pids': [],
                   'owned': [[pid, start, item] for (pid, start), item in self.owned.items()]})
        at_edge = self.near.look()
        for total, key, g in big:
            item, own = items[key], key[2]
            cap = own[0] if own else limit('MASTER_MEM_CAP_OUTSIDE')
            if total > cap:
                why = 'its memory went over the cap of %.0f MB' % cap + ('' if own else ' for a job outside heavy.sh')
            elif at_edge and total == top and my_turn(total, act):
                why = 'the Mac is close to its memory limit: %s, and this job is the largest' % at_edge
            else:
                continue
            where = 'whose memory guard is gone' if own else 'outside heavy.sh'
            text = ('stopped' if act else 'would stop') + ' a job of session %s %s: %s. It held %.0f MB in %d processes, largest %s' % (
                item, where, why, total, len(g), biggest({i: sizes[i] for i in g}, procs))
            if not act:
                print(text)
                continue
            keys = {p.key for p in g.values()}
            # the job itself, and a job inside it that goes with it
            told = [d for d in gone if own and not d.get('done') and ((d['file'], d.get('token', '')) == own[1:] or 'cap' in d and
                    keys >= ({tuple(k) for k in d['pids']} - runners) & alive != set())]
            for d in told:                      # heavy.sh reads it there
                write(d['file'], dict(d, stopped=text))
            self.end(g, alive - keys)
            for d in told:
                write(d['file'], dict(d, stopped=text, done=True))
            alert(text)
            event('mem-stop', re.sub(r'\s', '_', item), '%s mem=%.0f' % (where, total))

    @staticmethod
    def end(g, others):
        job = Job(0, 0, '')
        job.never = others                      # a heavy.sh job, a session or an app window below one of them stays
        job.known = {p.key for p in g.values()}
        job.uniqs = {p.uniq: 1 for p in g.values() if p.uniq}
        job.since = min(p.start for p in g.values())
        stop(job.members)


def agent():
    me, sweep = os.stat(__file__).st_mtime, Sweep()
    while os.stat(__file__).st_mtime == me:     # a new version: end, launchd starts it again
        read_machine_env()
        try:
            sweep.look()
        except Exception as e:                  # one bad look must not end the guard
            print('%s %r' % (time.strftime('%FT%T'), e), file=sys.stderr, flush=True)
        time.sleep(max(limit('MASTER_MEM_AGENT_EVERY'), 0.05))


def machine():
    r = readings()
    low = r['free'] < limit('MASTER_MEM_MIN_FREE') or r['pressure'] >= 4 or r['swap'] > limit('MASTER_MEM_MAX_SWAP')
    fine = r['free'] >= limit('MASTER_MEM_MIN_FREE') + 5 and r['pressure'] < 4 and r['swap'] < limit('MASTER_MEM_MAX_SWAP') * 0.75
    procs = processes()
    sizes = {pid: mb(pid) for pid in procs}
    print('%s\t%s, largest %s' % ('low' if low else 'ok' if fine else 'mid', numbers(r), biggest(sizes, procs) if sizes else '-'))


def launchd(what):
    plist = os.path.expanduser('~/Library/LaunchAgents/%s.plist' % LABEL)
    target = 'gui/%d' % os.getuid()

    def ctl(*a):
        return subprocess.run(['launchctl', *a], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    if what == '--status':
        print('mem-guard %s' % ('loaded' if ctl('print', '%s/%s' % (target, LABEL)) else 'not loaded'))
        return
    ctl('bootout', '%s/%s' % (target, LABEL))
    if what == '--uninstall':
        if os.path.exists(plist):
            os.unlink(plist)
        print('uninstalled ' + LABEL)
        return
    import plistlib
    os.makedirs(os.path.dirname(plist), exist_ok=True)
    with open(plist, 'wb') as f:
        # not a Background process: those are held back exactly when the machine is short of memory
        plistlib.dump({'Label': LABEL, 'ProgramArguments': ['/usr/bin/python3', os.path.realpath(__file__), 'agent'], 'RunAtLoad': True,
                       'KeepAlive': True, 'ProcessType': 'Interactive', 'StandardOutPath': '/dev/null',
                       'StandardErrorPath': os.path.join(DIR, 'mem-guard.err')}, f)
    time.sleep(1)
    print('installed ' + LABEL if ctl('bootstrap', target, plist) else 'FAILED to load ' + LABEL)


def main(a):
    read_machine_env()
    os.makedirs(DIR, exist_ok=True)
    what = a[0] if a else ''
    if what == 'ready':
        why = not_ready(readings())
        if why:
            print(why)
        return 1 if why else 0
    if what == 'cap' and len(a) == 2:
        print('%.0f' % cap_of(a[1]))
    elif what == 'job' and len(a) == 6:
        guard_job(int(a[1]), int(a[2]) if a[2].isdigit() else 0, a[3], a[4], a[5])
    elif what == 'verdict' and len(a) == 2:
        try:
            with open(a[1]) as f:
                print(json.load(f)['stopped'])
        except (OSError, ValueError, KeyError):
            print('stopped: too much memory')
    elif what == 'sweep':
        s = Sweep()
        s.near.seen, s.patience = 2, 1          # one look decides: nobody comes back for a second one
        s.look(act='--dry' not in a)
    elif what == 'agent':
        agent()
    elif what == 'machine':
        machine()
    elif what in ('--install', '--uninstall', '--status'):
        launchd(what)
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
