#!/usr/bin/env python3
"""Helper of tests/upgrade-rehearsal.sh, scenario K: a parent that kills its child and does not collect it.

It starts a command as its own child, in a session of its own. When the file WATCH exists it waits DELAY seconds, sends SIGKILL to the
whole process group of the command, and then does NOT collect the killed child for HOLD seconds, so that the killed process stays a
zombie (state Z in /proc) for as long as a busy parent would leave it. That is the state in which the lock owner of a killed
`pi-omnigent install-dependencies` is found by the next run: a process that `kill(pid, 0)` still reports as there.

    upgrade_rehearsal_zombie_parent.py --watch PATH --delay SECONDS --hold SECONDS --status FILE --out FILE --err FILE -- COMMAND [ARGS ...]

STATUS gets one JSON line when the kill has been sent: {"pid": N, "killed_after_watch_s": ..., "state_after_kill": "Z"|"gone"|...}
and, when the hold ends, a second line {"hold_over": true, "pid": N, "state": ...}. If the command ends by itself before WATCH exists,
STATUS gets {"pid": N, "ended_before_watch": true, "state": ...} and nothing is killed; if WATCH never appears (--give-up seconds, 600)
the group is killed and STATUS gets {"pid": N, "gave_up": true}. The command's stdout and stderr go to OUT and ERR.

Python never calls wait()/poll() on the child here: the zombie is collected by init (or the nearest subreaper) when this process exits.
SIGTERM and SIGINT (the rehearsal's clean-up) kill the command's group, if it still runs, and end this process.
"""
import argparse
import json
import os
import signal
import subprocess
import sys
import time


def state_of(pid):
    """The one-letter state of the process in /proc/PID/stat (Z = killed, not collected), or 'gone'."""
    try:
        with open('/proc/%d/stat' % pid, encoding='utf-8') as handle:
            text = handle.read()
        return text[text.rindex(')') + 2:].split(' ')[0]
    except OSError:
        return 'gone'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--watch', required=True)
    ap.add_argument('--delay', type=float, default=0.0)
    ap.add_argument('--hold', type=float, default=30.0)
    ap.add_argument('--status', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--err', required=True)
    ap.add_argument('--give-up', type=float, default=600.0)
    ap.add_argument('command', nargs=argparse.REMAINDER)
    args = ap.parse_args()
    cmd = args.command[1:] if args.command and args.command[0] == '--' else args.command
    if not cmd:
        ap.error('no command')
    with open(args.out, 'wb') as out, open(args.err, 'wb') as err:
        child = subprocess.Popen(cmd, stdout=out, stderr=err, stdin=subprocess.DEVNULL, start_new_session=True)

    def kill_group():
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except OSError:
            pass

    def on_signal(signum, _frame):
        kill_group()
        sys.exit(128 + signum)

    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)

    def note(obj):
        with open(args.status, 'a', encoding='utf-8') as handle:
            handle.write(json.dumps(obj) + '\n')

    started = time.time()
    seen = None
    while time.time() - started < args.give_up:
        if os.path.exists(args.watch):
            seen = time.time()
            break
        if state_of(child.pid) in ('Z', 'gone'):
            # the command ended on its own before the watched path appeared (it is not collected here either)
            note({'pid': child.pid, 'ended_before_watch': True, 'state': state_of(child.pid)})
            return 0
        time.sleep(0.02)
    if seen is None:
        kill_group()
        note({'pid': child.pid, 'gave_up': True})
        time.sleep(args.hold)
        return 0
    time.sleep(args.delay)
    kill_group()
    t_kill = time.time()
    time.sleep(0.05)
    note({'pid': child.pid, 'killed_after_watch_s': round(t_kill - seen, 3), 'state_after_kill': state_of(child.pid)})
    while time.time() - t_kill < args.hold:
        time.sleep(0.1)
    note({'hold_over': True, 'pid': child.pid, 'state': state_of(child.pid)})
    return 0      # no wait(): the zombie goes to init when this process ends


if __name__ == '__main__':
    sys.exit(main())
