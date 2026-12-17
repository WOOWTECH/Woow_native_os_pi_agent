#!/usr/bin/env python3
"""Test-only. No process that an owned-acceptance suite starts outlives the suite, however the run ends.

Why. The six suites (test_owned_native_acceptance, test_owned_process_custody, test_owned_custody_departure,
test_owned_custody_reproof, test_owned_custody_runtime_p2, test_owned_proc_lifecycle) start fixtures: loopback servers,
sleepers, double-forking children, each behind a guardian that gives it a session of its own. A run that passes stops them
all itself. A run that is cut short did not: killed by a timeout, by a tool call that ended, or by Ctrl-C at the wrong
moment, it left them running with nobody to stop them. 62 of them (about 223 MiB, the oldest 4.6 hours old) were found
alive after one afternoon of such runs, each in the session of a guardian that was already dead.

What. The suites call `install()` from `setUpModule` and `finish()` from `tearDownModule`. From then on:

* every process that the suite starts with `subprocess.Popen` is noted with its identity (its number and its start time,
  which together are never reused), and the sessions and process groups it leads;
* at the end of each module (`finish`), at interpreter exit, and on SIGTERM and SIGHUP, the suite stops everything that
  those notes and its own descendants lead to: the noted processes, every member of a session or group that a noted
  process led (also when the leader is dead, which is what a guardian killed in the middle of a run leaves behind), and
  everything below any of them. They are all stopped with SIGSTOP first, so that nothing can start another, and killed
  with SIGKILL when a scan finds no new one;
* a janitor, started once, outside the suite's process tree and session (so a kill of the tree and of the group does not
  take it along), watches the suite through a pipe and writes down what the suite has started, every half second. When the
  pipe closes without the suite having said goodbye, which is what a SIGKILL of the suite does, it does the same
  sweep. It ignores SIGINT, SIGTERM and SIGHUP, so that a kill of the whole tree cannot take it before the suite.

What it never does: kill a process of another user, the suite itself, one of its ancestors or the janitor, expand the
session or the group that the suite itself belongs to, or stop more than MAX_TARGETS processes at once (it says so and
stops none). It does not make the suite a subreaper: the custody tests set that themselves and look at what is adopted.

What it cannot do: find a process that left its session, whose parent died before the janitor's next look (half a second) and
which no note leads to. Those belong to the custody code under test. Nor is a run that stopped being run at all (the machine
went down) any better for it.

Linux only (it reads /proc). Elsewhere `install()` does nothing, as the suites themselves cannot run. OWNED_SUITE_REAPER=0
turns it off, to look at what an interrupted run leaves behind.

    python3 -B tests/test_owned_suite_reaper.py     # runs interrupted suites of its own and looks for what they left
"""
import atexit
import os
import select
import signal
import subprocess
import sys
import threading
import time

# What this module calls is taken now, before any test replaces it: the custody tests patch os.read, os.close, os.open,
# os.fstat, os.readlink, os.scandir, os.pidfd_open, time.monotonic and select.poll for the length of a test, and a signal
# that arrives in the middle of one must still find the reaper working.
_open, _getpid, _getuid = open, os.getpid, os.getuid
_listdir, _stat, _kill, _read, _write, _close = os.listdir, os.stat, os.kill, os.read, os.write, os.close
_select, _monotonic, _sleep = select.select, time.monotonic, time.sleep

PROC = '/proc'
SWITCH = 'OWNED_SUITE_REAPER'       # '0': do nothing
TICK = 0.25                         # the janitor's look at the suite's tree
STOP_ROUNDS = 25                    # scans while stopping, each finds the new members
KILL_WAIT = 5.0                     # seconds for the killed to leave
MAX_TARGETS = 400                   # more than this is a mistake, not a leftover
HOLD_ON = (signal.SIGTERM, signal.SIGHUP)
_ORIGINAL_INIT = subprocess.Popen.__init__


# ---- what /proc says -----------------------------------------------------------------------------------------------
def read_stat(pid, proc=PROC):
    """{state, ppid, pgrp, sid, start} of a process, or None. `start` is in clock ticks since boot: with the number it is
    the identity of a process, because a number is not handed out again while any process uses it as a group or session."""
    try:
        with _open('%s/%d/stat' % (proc, pid), 'rb') as handle:
            raw = handle.read().decode('ascii', 'replace')
    except OSError:
        return None
    _, close, tail = raw.rpartition(')')          # the name may hold spaces and parentheses
    fields = tail.split()
    if not close or len(fields) < 20:
        return None
    try:
        return {'state': fields[0], 'ppid': int(fields[1]), 'pgrp': int(fields[2]), 'sid': int(fields[3]), 'start': int(fields[19])}
    except ValueError:
        return None


def table(proc=PROC):
    """Every process there is, by number."""
    found = {}
    try:
        names = _listdir(proc)
    except OSError:
        return found
    for name in names:
        if name.isdigit():
            stat = read_stat(int(name), proc)
            if stat is not None:
                found[int(name)] = stat
    return found


def command_of(pid, proc=PROC):
    try:
        with _open('%s/%d/cmdline' % (proc, pid), 'rb') as handle:
            text = handle.read(300).replace(b'\0', b' ').decode('utf-8', 'replace').strip()
    except OSError:
        return ''
    return text if len(text) <= 100 else '...' + text[-97:]      # the end says which program, the start only which Python


def children_of(pid, proc=PROC):
    """Direct children, from the kernel's per-thread lists; None when this kernel has no such list."""
    found, seen = set(), False
    try:
        threads = _listdir('%s/%d/task' % (proc, pid))
    except OSError:
        return found
    for thread in threads:
        try:
            with _open('%s/%d/task/%s/children' % (proc, pid, thread)) as handle:
                seen = True
                found.update(int(word) for word in handle.read().split())
        except (OSError, ValueError):
            continue
    return found if seen else None


def below(root, proc=PROC):
    """root's descendants, as far as they are still connected to it: by walking the kernel's children lists, or, on a kernel
    without them, by one scan of the table."""
    found, stack = set(), [root]
    while stack:
        kids = children_of(stack.pop(), proc)
        if kids is None:
            return _closure(table(proc), {root}) - {root}
        for kid in kids:
            if kid not in found:
                found.add(kid)
                stack.append(kid)
    return found


def _closure(tab, roots):
    by_parent = {}
    for pid, stat in tab.items():
        by_parent.setdefault(stat['ppid'], []).append(pid)
    found, stack = set(roots), list(roots)
    while stack:
        for kid in by_parent.get(stack.pop(), ()):
            if kid not in found:
                found.add(kid)
                stack.append(kid)
    return found


# ---- what is known about the processes the suite started ------------------------------------------------------------
class Notes:
    """pid -> (start, led_a_group, led_a_session). Only grows; a note of a process that is gone does no harm, because a
    number that is used again has another start time, and a session or group number is not used again while it has a member."""
    def __init__(self):
        # re-entrant: a signal handler runs on the thread that may be inside note() and needs the notes too
        self.items, self.lock = {}, threading.RLock()

    def note(self, pid, stat=None):
        """Records what /proc says now. Returns the message for the janitor, or None when nothing is new."""
        stat = stat or read_stat(pid)
        if stat is None:
            return None
        entry = (stat['start'], stat['pgrp'] == pid, stat['sid'] == pid)
        with self.lock:
            old = self.items.get(pid)
            if old is not None and old[0] == stat['start']:
                entry = (old[0], old[1] or entry[1], old[2] or entry[2])
                if entry == old:
                    return None
            self.items[pid] = entry
        return 'A %d %d %d %d\n' % (pid, entry[0], entry[1], entry[2])

    def parse(self, line):
        parts = line.split()
        if len(parts) == 5 and parts[0] == 'A':
            try:
                pid, start, group, session = (int(word) for word in parts[1:])
            except ValueError:
                return
            with self.lock:
                old = self.items.get(pid)
                if old is not None and old[0] == start:
                    group, session = group or old[1], session or old[2]
                self.items[pid] = (start, bool(group), bool(session))

    def copy(self):
        with self.lock:
            return dict(self.items)


def protected_from(tab, me, extra):
    """Never stopped: this process, its ancestors, and `extra` (the janitor, or the suite)."""
    keep = {me, 0, 1} | {pid for pid in extra if pid}
    pid = me
    for _ in range(64):
        stat = tab.get(pid)
        if stat is None or stat['ppid'] <= 1:
            break
        pid = stat['ppid']
        keep.add(pid)
    return keep


def find_targets(tab, items, root, protected, mine=lambda pid: True):
    """The numbers to stop: the noted processes that are still the same process, the members of every session and group that
    a noted process led (a dead leader's members too), everything below those and below `root`, minus the protected, the
    zombies and what is not ours. `tab` is table() and `items` is Notes.items."""
    own = set()
    for pid in protected:
        if pid in tab:
            own.update((tab[pid]['pgrp'], tab[pid]['sid']))
    sessions, groups, found = set(), set(), set()
    for pid, (start, group_leader, session_leader) in items.items():
        now = tab.get(pid)
        if now is not None and now['start'] != start:
            continue                    # handed out again: nobody is left in the old session or group, and the new one is not ours
        if now is not None:
            found.add(pid)
            group_leader = group_leader or now['pgrp'] == pid
            session_leader = session_leader or now['sid'] == pid
        if session_leader and pid not in own:
            sessions.add(pid)
        if group_leader and pid not in own:
            groups.add(pid)
    for pid, stat in tab.items():
        if stat['sid'] in sessions or stat['pgrp'] in groups:
            found.add(pid)
    roots = set(found)
    if root is not None and root in tab:
        roots.add(root)             # the suite itself is protected, so only what is below it is left
    found |= _closure(tab, roots)
    return {pid for pid in found - set(protected) if pid in tab and tab[pid]['state'] not in ('Z', 'X') and mine(pid)}


def _mine(pid, proc=PROC):
    try:
        return _stat('%s/%d' % (proc, pid)).st_uid == _getuid()
    except OSError:
        return False


def _signal(pid, start, number):
    """Sends `number` to the process that has this number and this start time, if it still does."""
    now = read_stat(pid)
    if now is None or now['start'] != start:
        return False
    try:
        _kill(pid, number)
    except OSError:
        return False
    return True


def sweep(notes, root, extra=()):
    """Stops everything that `notes` and `root` lead to. Returns [(pid, command)] of what it stopped (the suite's own report
    is built from it); raises RuntimeError and stops nothing when there are more than MAX_TARGETS."""
    stopped, starts = {}, {}
    for _ in range(STOP_ROUNDS):
        tab = table()
        targets = find_targets(tab, notes.copy(), root, protected_from(tab, _getpid(), extra), _mine)
        if len(targets) > MAX_TARGETS:
            raise RuntimeError('%d processes lead from the notes: not stopping any of them' % len(targets))
        fresh = sorted(targets - set(stopped))
        if not fresh:
            break
        for pid in fresh:
            starts[pid], stopped[pid] = tab[pid]['start'], command_of(pid)
            _signal(pid, starts[pid], signal.SIGSTOP)
    for pid in stopped:
        _signal(pid, starts[pid], signal.SIGKILL)
    deadline = _monotonic() + KILL_WAIT
    while stopped and _monotonic() < deadline:
        tab = table()
        if not any(pid in tab and tab[pid]['start'] == starts[pid] and tab[pid]['state'] not in ('Z', 'X') for pid in stopped):
            break
        _sleep(0.02)
    return sorted(stopped.items())


# ---- the janitor: its own session, not below the suite -------------------------------------------------------------
def _suite_is_gone(suite, start):
    now = read_stat(suite)
    return now is None or now['start'] != start or now['state'] in ('Z', 'X')


def _janitor(read_fd, ack_fd, suite, suite_start):
    """Runs until the suite says goodbye (Q), the pipe closes or the suite is gone (it is looked at every tick, because a
    process that was forked from the suite and holds the pipe open would keep it from closing), writing down what the suite
    has started; then sweeps."""
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP, signal.SIGPIPE):
        signal.signal(number, signal.SIG_IGN)
    os.chdir('/')
    notes, buffer, goodbye = Notes(), b'', False
    _write(ack_fd, b'janitor %d\n' % _getpid())
    try:
        while not goodbye:
            ready, _, _ = _select([read_fd], [], [], TICK)
            if ready:
                chunk = _read(read_fd, 65536)
                if not chunk:
                    break
                buffer += chunk
                while b'\n' in buffer:
                    line, buffer = buffer.split(b'\n', 1)
                    if line == b'Q':
                        goodbye = True
                    else:
                        notes.parse(line.decode('ascii', 'replace'))
            if _suite_is_gone(suite, suite_start):
                break
            for pid in below(suite):
                notes.note(pid)
    except BaseException:
        pass
    try:
        sweep(notes, suite, extra=(suite,))
    except BaseException:
        pass
    try:
        _write(ack_fd, b'done\n')
    except OSError:
        pass


def _launch(read_fd, ack_fd, suite, suite_start):
    """The janitor's first step: a second fork, so that it is nobody's child, and a session of its own."""
    if os.fork():
        os._exit(0)
    os.setsid()
    _janitor(read_fd, ack_fd, suite, suite_start)
    os._exit(0)


# ---- the suite's side ----------------------------------------------------------------------------------------------
class _Run:
    def __init__(self):
        self.pid = _getpid()
        self.start = read_stat(self.pid)['start']
        self.notes = Notes()
        self.pipe = None          # write end, to the janitor
        self.ack = None           # read end, from the janitor
        self.janitor = None       # its pid
        self.said_goodbye = False
        self.sweeping = threading.RLock()
        self.handlers = {}


_run = None


def janitor_pid():
    """The janitor's pid, or None (not installed, or none could be started)."""
    return None if _run is None else _run.janitor


def _hook_popen():
    def tracked(self, *args, **kwargs):
        _ORIGINAL_INIT(self, *args, **kwargs)
        run = _run
        if run is not None and run.pid == _getpid():
            try:
                _tell(run, run.notes.note(self.pid))
            except Exception:
                pass
    tracked.__wrapped__ = _ORIGINAL_INIT
    subprocess.Popen.__init__ = tracked


def _tell(run, message):
    """A note for the janitor. The pipe never blocks the suite: when it is full the note is dropped, and the janitor's own
    look at the tree finds the process anyway."""
    if message is not None and run.pipe is not None:
        try:
            _write(run.pipe, message.encode('ascii'))
        except BlockingIOError:
            pass
        except OSError:
            run.pipe = None


def _start_janitor(run):
    janitor_reads, suite_writes = os.pipe()           # the suite's notes, to the janitor
    ack_read, janitor_writes = os.pipe()              # the janitor's answers, to the suite
    os.set_blocking(suite_writes, False)
    try:
        launcher = _unnoted_popen([sys.executable, '-I', '-S', '-B', os.path.abspath(__file__), '--janitor',
                                   str(janitor_reads), str(janitor_writes), str(run.pid), str(run.start)],
                                  pass_fds=(janitor_reads, janitor_writes), close_fds=True, stdin=subprocess.DEVNULL,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    finally:
        _close(janitor_reads)
        _close(janitor_writes)
    try:
        launcher.wait(timeout=10)
        ready, _, _ = _select([ack_read], [], [], 10)
        line = _read(ack_read, 100).decode('ascii', 'replace') if ready else ''
        if line.startswith('janitor '):
            run.pipe, run.ack, run.janitor = suite_writes, ack_read, int(line.split()[1])
            return
    except Exception:
        pass
    _close(suite_writes)
    _close(ack_read)


def _unnoted_popen(*args, **kwargs):
    """A Popen that is not noted: the launcher is not a fixture."""
    process = subprocess.Popen.__new__(subprocess.Popen)
    _ORIGINAL_INIT(process, *args, **kwargs)
    return process


def _report(run, label, stopped):
    if stopped:
        sys.__stderr__.write('owned_suite_reaper: %s left %d process(es) running, now stopped: %s\n' % (
            label, len(stopped), '; '.join('%d %s' % item for item in stopped[:10]) + (' ...' if len(stopped) > 10 else '')))
        sys.__stderr__.flush()


def _sweep(run, label):
    with run.sweeping:
        try:
            for pid in below(run.pid):          # whatever hangs below the suite is noted before it is looked for
                _tell(run, run.notes.note(pid))
            stopped = sweep(run.notes, run.pid, extra=(run.janitor,) if run.janitor else ())
        except Exception as error:
            sys.__stderr__.write('owned_suite_reaper: %s: could not sweep: %s\n' % (label, error))
            return []
        _report(run, label, stopped)
        return stopped


def _on_signal(number, frame):
    run = _run
    if run is None or run.pid != _getpid():
        signal.signal(number, signal.SIG_DFL)
        _kill(_getpid(), number)
        return
    _sweep(run, 'signal %d' % number)
    _goodbye(run)
    signal.signal(number, signal.SIG_DFL)
    _kill(_getpid(), number)


def _goodbye(run):
    """Tells the janitor that this is the end, and waits for its sweep (so that nothing it stops is stopped after the exit)."""
    if run.said_goodbye or run.pipe is None or run.pid != _getpid():
        return
    run.said_goodbye = True
    try:
        _write(run.pipe, b'Q\n')
        deadline = _monotonic() + KILL_WAIT + 2
        buffer = b''
        while b'done' not in buffer and _monotonic() < deadline:
            ready, _, _ = _select([run.ack], [], [], 0.2)
            if ready:
                chunk = _read(run.ack, 100)
                if not chunk:
                    break
                buffer += chunk
    except OSError:
        pass


def _at_exit():
    run = _run
    if run is not None and run.pid == _getpid():
        _sweep(run, 'the end of the run')
        _goodbye(run)


def install():
    """Called from setUpModule, before anything is started. Idempotent; the first call does the work. Returns True when the
    reaper is running."""
    global _run
    if os.environ.get(SWITCH) == '0' or read_stat(_getpid()) is None:
        return False
    if _run is not None and _run.pid == _getpid():
        return True
    run = _run = _Run()
    _hook_popen()
    atexit.register(_at_exit)
    if threading.current_thread() is threading.main_thread():
        for number in HOLD_ON:
            try:
                # A signal that was ignored when the run started (nohup, a background job) stays ignored: the run was told to
                # outlive it, and the end of the run, the janitor and finish() still stop the fixtures.
                if signal.getsignal(number) != signal.SIG_IGN:
                    run.handlers[number] = signal.signal(number, _on_signal)
            except (ValueError, OSError):
                pass
    try:
        _start_janitor(run)
    except Exception:
        pass
    if run.janitor is None:
        sys.__stderr__.write('owned_suite_reaper: no janitor could be started, so a run that is killed outright leaves its fixtures\n')
    return True


def _name_of_the_suite():
    path = getattr(sys.modules.get('__main__'), '__file__', None)
    return os.path.basename(path) if path else 'the suite'


def finish(label=None):
    """Called from tearDownModule: whatever this module's tests left running is stopped, and said. Returns the list
    [(pid, command)]. It does not fail the run: a fixture that outlives its test is a defect of that test, and the report names
    it, but a failing teardown would hide the results of the tests behind it."""
    run = _run
    if run is None or run.pid != _getpid():
        return []
    return _sweep(run, label or _name_of_the_suite())


if __name__ == '__main__':
    if len(sys.argv) == 6 and sys.argv[1] == '--janitor':
        _launch(int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]))
    else:
        raise SystemExit('this module is imported by the owned-acceptance suites; its own test is tests/test_owned_suite_reaper.py')
