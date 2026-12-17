#!/usr/bin/env python3
"""An interrupted owned-acceptance suite leaves no process behind (tests/owned_suite_reaper.py).

The suites start fixtures behind guardians that give each a session of its own. A run that ends early (a timeout, a kill,
Ctrl-C) used to leave them running with nobody to stop them. Here a throwaway suite of the same shape is started in a child
process, interrupted in each way a run ends, and every process it started is looked for afterwards, by number and start
time. A control run with the reaper switched off shows that the same interruption does leave them, so that a pass means
something. Everything these tests start is also killed by this file, by identity, whatever happens.

    python3 -B tests/test_owned_suite_reaper.py
"""
import ast
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import owned_suite_reaper as reaper  # noqa: E402

SUITES = ('test_owned_native_acceptance', 'test_owned_process_custody', 'test_owned_custody_departure',
          'test_owned_custody_reproof', 'test_owned_custody_runtime_p2', 'test_owned_proc_lifecycle')

# A suite of the same shape as the real ones: a module with setUpModule and tearDownModule, fixtures behind their own
# sessions, one of them with its leader gone, one that changes its session itself, one that double-forks.
THROWAWAY = textwrap.dedent('''
    import json, os, signal, subprocess, sys, time, unittest
    sys.path.insert(0, os.environ['REAPER_HERE'])
    import owned_suite_reaper as reaper
    FIXTURE = os.path.join(os.environ['REAPER_HERE'], 'fixtures', 'owned_acceptance_child.py')
    PY = [sys.executable, '-I', '-S', '-B']

    # How this process was started must not matter: a background job or nohup hands down "ignored" for SIGINT and SIGHUP.
    if not os.environ.get('REAPER_KEEP_IGNORED'):
        for number, handler in ((signal.SIGINT, signal.default_int_handler), (signal.SIGHUP, signal.SIG_DFL), (signal.SIGTERM, signal.SIG_DFL)):
            signal.signal(number, handler)

    def setUpModule():
        reaper.install()

    def tearDownModule():
        reaper.finish('throwaway')

    def fixture(*args, **kwargs):
        child = subprocess.Popen(PY + [FIXTURE, *args], stdout=subprocess.PIPE, text=True, **kwargs)
        return child, child.stdout.readline().strip()

    class Fixtures(unittest.TestCase):
        def test_run(self):
            numbers = {}
            guarded, _ = fixture('listen', start_new_session=True)               # a guardian's session
            numbers['guarded'] = guarded.pid
            plain, _ = fixture('listen')                                         # a child in the suite's own group
            numbers['plain'] = plain.pid
            forker, grandchild = fixture('doublefork', start_new_session=True)   # its parents are gone at once
            numbers['double-forked'] = int(grandchild)
            leader = subprocess.Popen(PY + ['-c', 'import subprocess, sys, time\\n'
                'child = subprocess.Popen(%r + [%r, "sleep"], stdout=subprocess.PIPE)\\nchild.stdout.readline()\\n'
                'print(child.pid, flush=True)\\ntime.sleep(60)' % (PY, FIXTURE)], stdout=subprocess.PIPE, text=True, start_new_session=True)
            orphan = int(leader.stdout.readline())                               # its leader is killed now: the shape of the leftovers
            os.kill(leader.pid, 9)
            leader.wait()
            numbers['orphan'] = orphan
            escapee = subprocess.Popen(PY + ['-c', 'import os, time\\nos.setsid()\\nprint(os.getpid(), flush=True)\\ntime.sleep(60)'],
                                       stdout=subprocess.PIPE, text=True)         # leaves its session itself, after it started
            escapee.stdout.readline()
            numbers['escapee'] = escapee.pid
            nested = subprocess.Popen(PY + ['-c', 'import subprocess, time\\n'     # its own child starts a session of its own, and
                'child = subprocess.Popen(%r + [%r, "sleep"], stdout=subprocess.PIPE, start_new_session=True)\\n'
                'child.stdout.readline()\\nprint(child.pid, flush=True)\\ntime.sleep(60)' % (PY, FIXTURE)],
                stdout=subprocess.PIPE, text=True)                               # nothing in the suite has noted that one
            numbers['nested'] = nested.pid
            numbers['nested-child'] = int(nested.stdout.readline())
            relay = subprocess.Popen(PY + ['-c', 'import subprocess, time\\n'    # starts a child that stays in the suite's own session
                'child = subprocess.Popen(%r + [%r, "sleep"], stdout=subprocess.PIPE)\\nchild.stdout.readline()\\n'
                'print(child.pid, flush=True)\\ntime.sleep(0.7)' % (PY, FIXTURE)], stdout=subprocess.PIPE, text=True)
            numbers['relayed'] = int(relay.stdout.readline())
            relay.wait()                                                         # and ends: that child has no parent below the suite now
            janitor = reaper.janitor_pid()
            if janitor:
                os.kill(janitor, signal.SIGSTOP)                                 # the janitor is busy while the next one comes and goes
            launcher = subprocess.Popen(PY + [FIXTURE, 'doublefork'], stdout=subprocess.PIPE, text=True, start_new_session=True)
            numbers['launched'] = int(launcher.stdout.readline())
            launcher.wait()                                                      # reaped: nothing below the suite shows that it led a session
            if janitor:
                os.kill(janitor, signal.SIGCONT)
            if os.environ.get('REAPER_FORK'):
                forked = os.fork()                                               # holds every descriptor of the suite, the janitor's pipe too
                if forked == 0:
                    time.sleep(120)
                    os._exit(0)
                numbers['forked'] = forked
            time.sleep(float(os.environ.get('REAPER_SETTLE', '0')))              # a few looks of the janitor
            report = {'suite': os.getpid(), 'janitor': reaper.janitor_pid(), 'names': list(numbers),
                      'processes': [[pid, reaper.read_stat(pid)['start']] for pid in numbers.values()]}
            with open(os.environ['REAPER_REPORT'] + '.tmp', 'w') as out:
                json.dump(report, out)
            os.replace(os.environ['REAPER_REPORT'] + '.tmp', os.environ['REAPER_REPORT'])
            action = os.environ['REAPER_ACTION']
            if action == 'hang':
                time.sleep(300)
            elif action == 'fail':
                self.fail('this test failed with its fixtures running')
            elif action == 'raise':
                raise RuntimeError('this test broke with its fixtures running')

    if __name__ == '__main__':
        unittest.main()
''')


def alive(pid, start):
    """True while this very process (this number with this start time) exists and is not a zombie."""
    stat = reaper.read_stat(pid)
    return stat is not None and stat['start'] == start and stat['state'] not in ('Z', 'X')


class Ended:
    def __init__(self, **values):
        self.__dict__.update(values)


class Table(unittest.TestCase):
    """The decisions, on made-up process tables."""
    def stat(self, ppid=1, pgrp=None, sid=None, start=100, state='S', pid=None):
        return {'state': state, 'ppid': ppid, 'pgrp': pgrp if pgrp is not None else pid, 'sid': sid if sid is not None else pid, 'start': start}

    def tab(self, rows):
        return {pid: self.stat(pid=pid, **row) for pid, row in rows.items()}

    def test_what_a_dead_guardian_leaves_is_found_by_its_session(self):
        # 50 is the suite, 60 was a guardian (noted as the leader of session 60) and is gone, 61 and 62 are what it left.
        tab = self.tab({50: dict(ppid=40, pgrp=50, sid=40), 61: dict(ppid=1, pgrp=60, sid=60), 62: dict(ppid=61, pgrp=60, sid=60),
                        70: dict(ppid=1, pgrp=70, sid=70)})
        found = reaper.find_targets(tab, {60: (100, True, True)}, 50, {50, 40, 1, 0})
        self.assertEqual(found, {61, 62})

    def test_a_number_that_was_handed_out_again_is_not_the_old_process_and_not_its_session(self):
        tab = self.tab({50: dict(ppid=40), 60: dict(ppid=1, start=900), 61: dict(ppid=60, pgrp=60, sid=60, start=901)})
        self.assertEqual(reaper.find_targets(tab, {60: (100, True, True)}, 50, {50, 40, 1, 0}), set())
        # the same number with the same start time is the same process
        tab[60]['start'] = 100
        self.assertEqual(reaper.find_targets(tab, {60: (100, True, True)}, 50, {50, 40, 1, 0}), {60, 61})

    def test_a_noted_child_is_stopped_with_what_is_below_it_and_nothing_else(self):
        tab = self.tab({50: dict(ppid=40, pgrp=50, sid=40), 51: dict(ppid=50, pgrp=50, sid=40), 52: dict(ppid=51, pgrp=50, sid=40),
                        53: dict(ppid=50, pgrp=50, sid=40), 90: dict(ppid=1, pgrp=50, sid=40)})
        found = reaper.find_targets(tab, {51: (100, False, False)}, None, {50, 40, 1, 0})
        self.assertEqual(found, {51, 52}, 'a sibling in the suite\'s own group is not touched, and the group is not expanded')

    def test_the_suites_own_session_and_group_are_never_expanded(self):
        tab = self.tab({50: dict(ppid=40, pgrp=50, sid=50), 51: dict(ppid=50, pgrp=50, sid=50), 99: dict(ppid=1, pgrp=50, sid=50)})
        # a noted child that leads nothing, noted as a leader by mistake: group 50 is the suite's own
        found = reaper.find_targets(tab, {50: (100, True, True), 51: (100, False, False)}, 50, {50, 40, 1, 0})
        self.assertEqual(found, {51})

    def test_everything_below_the_suite_is_stopped_but_not_the_suite_its_ancestors_or_zombies(self):
        tab = self.tab({40: dict(ppid=1), 50: dict(ppid=40), 51: dict(ppid=50), 52: dict(ppid=51, state='Z'), 53: dict(ppid=52)})
        self.assertEqual(reaper.find_targets(tab, {}, 50, {50, 40, 1, 0}), {51, 53})

    def test_what_is_not_ours_is_left_alone(self):
        tab = self.tab({50: dict(ppid=40), 51: dict(ppid=50), 52: dict(ppid=50)})
        self.assertEqual(reaper.find_targets(tab, {}, 50, {50, 40, 1, 0}, mine=lambda pid: pid != 52), {51})

    def test_the_protected_include_the_ancestors_and_the_extra(self):
        tab = self.tab({10: dict(ppid=1), 20: dict(ppid=10), 30: dict(ppid=20)})
        self.assertEqual(reaper.protected_from(tab, 30, (77,)), {30, 20, 10, 1, 0, 77})
        self.assertEqual(reaper.protected_from(tab, 30, (None,)), {30, 20, 10, 1, 0})

    def test_too_many_is_a_mistake_and_nothing_is_stopped(self):
        notes = reaper.Notes()
        crowd = {pid: dict(ppid=50) for pid in range(1000, 1000 + reaper.MAX_TARGETS + 5)}
        crowd[50] = dict(ppid=40)
        tab = self.tab(crowd)
        sent = []
        original = (reaper.table, reaper._signal, reaper._mine)
        reaper.table, reaper._signal, reaper._mine = (lambda proc=reaper.PROC: tab), (lambda *args: sent.append(args)), (lambda pid, proc=reaper.PROC: True)
        try:
            with self.assertRaisesRegex(RuntimeError, 'not stopping any'):
                reaper.sweep(notes, 50)
        finally:
            reaper.table, reaper._signal, reaper._mine = original
        self.assertEqual(sent, [], 'it stopped nothing')

    def test_a_stat_line_is_read_whatever_the_name_holds(self):
        with tempfile.TemporaryDirectory() as tmp:
            for pid, name in ((7, 'plain'), (8, 'a b) c (d'), (9, ')))')):
                Path(tmp, str(pid)).mkdir()
                Path(tmp, str(pid), 'stat').write_text('%d (%s) S 3 4 5 0 -1 4194560 1 0 0 0 0 0 0 0 20 0 1 0 6789 100 1 0\n' % (pid, name))
                self.assertEqual(reaper.read_stat(pid, tmp), {'state': 'S', 'ppid': 3, 'pgrp': 4, 'sid': 5, 'start': 6789}, name)
            self.assertIsNone(reaper.read_stat(10, tmp))
            Path(tmp, '11').mkdir()
            Path(tmp, '11', 'stat').write_text('11 (cut) S 3\n')
            self.assertIsNone(reaper.read_stat(11, tmp))

    def test_notes_only_report_what_is_new_and_keep_what_was_once_a_leader(self):
        notes = reaper.Notes()
        me = os.getpid()
        first = notes.note(me)
        self.assertTrue(first.startswith('A %d ' % me))
        self.assertIsNone(notes.note(me))
        start = reaper.read_stat(me)['start']
        notes.items[me] = (start, True, True)                 # it led a group and a session once
        self.assertIsNone(notes.note(me), 'what /proc says now does not take that back')
        self.assertEqual(notes.items[me][1:], (True, True))
        other = reaper.Notes()
        other.parse(first.strip())
        self.assertEqual(other.items[me][0], start)
        other.parse('A x y z')                                # not a note: ignored
        other.parse('B 1 2 3 4')
        self.assertEqual(set(other.items), {me})

    def test_children_are_listed_by_the_kernel_or_found_by_a_scan(self):
        child = subprocess.Popen(['/bin/sleep', '30'])
        try:
            self.assertIn(child.pid, reaper.below(os.getpid()))
            self.assertIn(child.pid, reaper._closure(reaper.table(), {os.getpid()}))
        finally:
            child.kill()
            child.wait()


class Wiring(unittest.TestCase):
    def test_every_suite_that_starts_fixtures_installs_the_reaper_and_ends_with_it(self):
        for name in SUITES:
            with self.subTest(name):
                tree = ast.parse((HERE / (name + '.py')).read_text(encoding='utf-8'))
                functions = {node.name: ast.get_source_segment((HERE / (name + '.py')).read_text(encoding='utf-8'), node)
                             for node in tree.body if isinstance(node, ast.FunctionDef)}
                self.assertIn('setUpModule', functions, name)
                self.assertIn('tearDownModule', functions, name)
                # either directly, or through the module whose setUpModule it calls (test_owned_process_custody)
                self.assertTrue('owned_suite_reaper.install(' in functions['setUpModule'] or 'fixtures.setUpModule()' in functions['setUpModule'], name)
                self.assertIn('owned_suite_reaper.finish(', functions['tearDownModule'], name)
                self.assertIn('import owned_suite_reaper', (HERE / (name + '.py')).read_text(encoding='utf-8'))
        source = (HERE / 'test_owned_process_custody.py').read_text(encoding='utf-8')
        self.assertIn('owned_suite_reaper.install(', source.split('def setUpModule', 1)[1].split('\ndef ', 1)[0])


class InterruptedRuns(unittest.TestCase):
    """Every way a run ends. After each, none of the processes that the throwaway suite started is left."""
    def run_suite(self, action, interrupt=None, *, off=False, settle=0.0, group=False, fork=False, ignored=None, then=None):
        started = []
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, 'throwaway_suite.py').write_text(THROWAWAY)
            report = Path(tmp) / 'report.json'
            env = {'PATH': '/usr/bin:/bin', 'HOME': tmp, 'TMPDIR': tmp, 'PYTHONDONTWRITEBYTECODE': '1', 'REAPER_HERE': str(HERE),
                   'REAPER_REPORT': str(report), 'REAPER_ACTION': action, 'REAPER_SETTLE': str(settle)}
            if off:
                env[reaper.SWITCH] = '0'
            if fork:
                env['REAPER_FORK'] = '1'
            if ignored:
                env['REAPER_KEEP_IGNORED'] = '1'
            # Files, not pipes: a fixture that is left running holds the suite's pipes open, which would keep this test waiting
            # for an end of output that never comes (that is the other way an interrupted run hurts: a CI step that never ends).
            with open(Path(tmp) / 'out.txt', 'wb') as out_file, open(Path(tmp) / 'err.txt', 'wb') as err_file:
                suite = subprocess.Popen([sys.executable, '-B', '-m', 'unittest', '-v', 'throwaway_suite'], cwd=tmp, env=env,
                                         stdout=out_file, stderr=err_file, start_new_session=True,
                                         preexec_fn=(lambda: signal.signal(ignored, signal.SIG_IGN)) if ignored else None)
            record = {'processes': [], 'janitor': None, 'suite': suite.pid}
            try:
                deadline = time.monotonic() + 60
                while not report.exists() and suite.poll() is None and time.monotonic() < deadline:
                    time.sleep(0.05)
                if report.exists():
                    record = json.loads(report.read_text())
                    started = [tuple(item) for item in record['processes']]
                if interrupt is not None:
                    self.assertTrue(report.exists(), 'the throwaway suite did not get as far as its fixtures')
                    if group:
                        os.killpg(suite.pid, interrupt)
                    else:
                        suite.send_signal(interrupt)
                if then is not None:
                    time.sleep(1.5)
                    self.assertIsNone(suite.poll(), 'the suite ended at the first signal')
                    suite.send_signal(then)
                suite.wait(timeout=90)
                janitor = record.get('janitor')

                def janitor_running():
                    stat = reaper.read_stat(janitor) if janitor else None
                    return stat is not None and stat['state'] not in ('Z', 'X')
                deadline = time.monotonic() + 20
                while (any(alive(*item) for item in started) or janitor_running()) and time.monotonic() < deadline:
                    time.sleep(0.1)
                left = [item for item in started if alive(*item)]
                return Ended(returncode=suite.returncode, out=Path(tmp, 'out.txt').read_text(errors='replace'),
                             err=Path(tmp, 'err.txt').read_text(errors='replace'), record=record, started=started, left=left,
                             janitor_left=janitor_running())
            finally:
                # whatever the outcome, this test leaves nothing behind either
                for pid, start in started:
                    if alive(pid, start):
                        try:
                            os.kill(pid, signal.SIGKILL)
                        except OSError:
                            pass
                for number in (record.get('janitor'), suite.pid):
                    if number and reaper.read_stat(number) is not None and (number != suite.pid or suite.poll() is None):
                        try:
                            os.kill(number, signal.SIGKILL)
                        except OSError:
                            pass
                if suite.poll() is None:
                    suite.kill()
                    suite.wait()

    def nothing_left(self, ended, what, count=9):
        self.assertEqual(len(ended.started), count, what + ': ' + ended.err[-2000:])
        self.assertEqual(ended.left, [], what + ': these were still running after the suite ended: %s\n%s' % (ended.left, ended.err[-2000:]))
        self.assertFalse(ended.janitor_left, what + ': the janitor is still running')

    def test_a_run_that_ends_with_fixtures_running_stops_them_and_says_so(self):
        ended = self.run_suite('finish')
        self.assertEqual(ended.returncode, 0, ended.err[-2000:])
        self.nothing_left(ended, 'normal end')
        self.assertIn('owned_suite_reaper: throwaway left', ended.err)
        named = dict(zip(ended.record['names'], (pid for pid, _ in ended.started)))
        for name, pid in named.items():
            if name != 'relayed':       # that one only the janitor knew of (its parent was gone before the end): stopped, not named
                self.assertIn('%d ' % pid, ended.err, 'the report names the process it stopped: ' + name)

    def test_a_test_that_fails_with_fixtures_running(self):
        ended = self.run_suite('fail')
        self.assertEqual(ended.returncode, 1, ended.err[-2000:])
        self.nothing_left(ended, 'a failing test')

    def test_a_test_that_raises_with_fixtures_running(self):
        ended = self.run_suite('raise')
        self.assertEqual(ended.returncode, 1, ended.err[-2000:])
        self.nothing_left(ended, 'an error')

    def test_sigterm(self):
        ended = self.run_suite('hang', signal.SIGTERM)
        self.assertEqual(ended.returncode, -signal.SIGTERM, 'it still ends as a process killed by SIGTERM does: ' + ended.err[-2000:])
        self.nothing_left(ended, 'SIGTERM')
        self.assertIn('signal %d left' % signal.SIGTERM, ended.err)

    def test_sighup(self):
        ended = self.run_suite('hang', signal.SIGHUP)
        self.assertEqual(ended.returncode, -signal.SIGHUP, ended.err[-2000:])
        self.nothing_left(ended, 'SIGHUP')

    def test_a_signal_that_was_ignored_when_the_run_started_stays_ignored(self):
        # nohup, a background job: the run was told to outlive the signal. The reaper does not take that back; the janitor still
        # stops the fixtures when the run ends some other way.
        ended = self.run_suite('hang', signal.SIGHUP, settle=1.0, ignored=signal.SIGHUP, then=signal.SIGKILL)
        self.assertEqual(ended.returncode, -signal.SIGKILL, 'the SIGHUP did not end it')
        self.nothing_left(ended, 'an ignored SIGHUP, then SIGKILL')

    def test_sigint(self):
        ended = self.run_suite('hang', signal.SIGINT)
        self.assertNotEqual(ended.returncode, 0)
        self.nothing_left(ended, 'SIGINT (Ctrl-C)')

    def test_sigkill_of_the_suite_is_left_to_the_janitor(self):
        # a few looks of the janitor first: the process that changes its session itself is found by them, not by a note
        ended = self.run_suite('hang', signal.SIGKILL, settle=1.5)
        self.assertEqual(ended.returncode, -signal.SIGKILL)
        self.assertIsNotNone(ended.record['janitor'], 'a janitor was running')
        self.nothing_left(ended, 'SIGKILL')

    def test_a_forked_child_that_holds_the_janitors_pipe_open_does_not_keep_it_from_seeing_the_suite_die(self):
        # the pipe does not close while any copy of its write end is open; the janitor looks at the suite itself as well
        ended = self.run_suite('hang', signal.SIGKILL, settle=1.5, fork=True)
        self.assertEqual(ended.returncode, -signal.SIGKILL)
        self.nothing_left(ended, 'SIGKILL with a forked child that holds the pipe', count=10)

    def test_a_kill_of_the_suites_whole_group_leaves_the_janitor_in_its_own_session(self):
        ended = self.run_suite('hang', signal.SIGKILL, settle=1.5, group=True)
        self.assertEqual(ended.returncode, -signal.SIGKILL)
        self.nothing_left(ended, 'SIGKILL of the whole group')

    def test_without_the_reaper_the_same_interruption_does_leave_them(self):
        """The control: the pass of the tests above only means something if a run that is interrupted really leaves them."""
        ended = self.run_suite('hang', signal.SIGTERM, off=True)
        self.assertIsNone(ended.record['janitor'])
        self.assertEqual(len(ended.started), 9)
        # the guarded one, the double-forker's grandchild, the leader's orphan, the grandchild in a session of its own, the child
        # that lost its parent, and the one that a launcher left are left with nobody to stop them
        survivors = {pid for pid, _ in ended.left}
        named = dict(zip(ended.record['names'], (pid for pid, _ in ended.started)))
        for name in ('guarded', 'double-forked', 'orphan', 'nested-child', 'relayed', 'launched'):
            self.assertIn(named[name], survivors, name + ' was left running')


if __name__ == '__main__':
    unittest.main(verbosity=2)
