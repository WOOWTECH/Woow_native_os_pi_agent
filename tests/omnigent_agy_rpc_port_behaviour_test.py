#!/usr/bin/env python3
"""Behaviour of the patched agy port discovery: the Python half of tests/omnigent-agy-rpc-port-patch.sh.

It loads omnigent 0.23.0's REAL rpc.py twice -- the original (the control) and the one rootfs/bin/omnigent-agy-rpc-port-patch.py
produced -- and drives the real functions through their seams: a fake /proc/net/tcp (the module's own `_PROC_FS`), a fake
`psutil`, a fake clock, and stand-ins for the Heartbeat probe and for the agy process list. No agy runs, nothing listens, no
network is used, and nothing outside a temporary directory is touched.

Two modes:

  stubbed (default)   psutil and httpx are replaced by stand-ins before rpc.py is loaded, so this runs anywhere.
  --real              the REAL psutil and httpx (when they can be imported) are used instead: the patched module must import
                      with them, and `_pane_agy_unattributable` / `_rank_loopback_listeners` are exercised against real
                      processes and the real /proc/net/tcp.

usage: python -I -B omnigent_agy_rpc_port_behaviour_test.py [--real] <original rpc.py> <patched rpc.py>

Prints one PASS/FAIL line per check and a last line `RESULT <passed> <failed>`.
"""
from __future__ import annotations

import importlib.util
import logging
import os
import random
import shutil
import socket
import subprocess
import sys
import tempfile
import time as real_time
import types
from pathlib import Path

REAL = "--real" in sys.argv
ARGS = [a for a in sys.argv[1:] if a != "--real"]
if len(ARGS) != 2:
    print(__doc__)
    sys.exit(2)
ORIGINAL, PATCHED = ARGS

passed = failed = 0


def check(name: str, ok: bool, detail: str = "") -> bool:
    global passed, failed
    if ok:
        passed += 1
        print(f"  PASS  {name}")
    else:
        failed += 1
        print(f"  FAIL  {name}" + (f"\n        {detail}" if detail else ""))
    return ok


# --------------------------------------------------------------------------------------------------------------------
# Stand-ins for psutil and httpx (stubbed mode)
# --------------------------------------------------------------------------------------------------------------------
class FakeError(Exception):
    pass


class FakeNoSuchProcess(FakeError):
    pass


class FakeAccessDenied(FakeError):
    pass


class FakeProcess:
    """psutil.Process over a registry: {pid: {"create_time": float|None, "parents": [pid, ...], "deny": bool}}."""

    registry: dict = {}

    def __init__(self, pid):
        if pid not in self.registry:
            raise FakeNoSuchProcess(pid)
        self.pid = pid
        self.info = self.registry[pid]

    def create_time(self):
        if self.info.get("deny"):
            raise FakeAccessDenied(self.pid)
        return self.info["create_time"]

    def parents(self):
        if self.info.get("deny"):
            raise FakeAccessDenied(self.pid)
        return [FakeProcess(p) for p in self.info.get("parents", [])]


class _Anything:
    def __init__(self, *args, **kwargs):
        pass


def install_stubs() -> None:
    psutil = types.ModuleType("psutil")
    psutil.Error, psutil.NoSuchProcess, psutil.AccessDenied = FakeError, FakeNoSuchProcess, FakeAccessDenied
    psutil.Process = FakeProcess
    httpx = types.ModuleType("httpx")
    httpx.HTTPError = type("HTTPError", (Exception,), {})
    httpx.__getattr__ = lambda name: _Anything  # any other attribute rpc.py touches at import time
    sys.modules["psutil"], sys.modules["httpx"] = psutil, httpx


if REAL:
    try:
        import httpx  # noqa: F401
        import psutil  # noqa: F401
    except ImportError as exc:
        print(f"  SKIP  the real psutil/httpx are not importable here ({exc})")
        print("RESULT 0 0")
        sys.exit(0)
else:
    install_stubs()


def load(path: str, name: str):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Capture(logging.Handler):
    def __init__(self):
        super().__init__(logging.DEBUG)
        self.records = []

    def emit(self, record):
        self.records.append(record)

    def text(self, level=None):
        return "\n".join(r.getMessage() for r in self.records if level is None or r.levelno == level)


_counter = [0]


def fresh(path: str):
    """A new instance of the module, with its logger captured."""
    _counter[0] += 1
    module = load(path, f"agy_rpc_under_test_{_counter[0]}")
    module._capture = Capture()
    module._logger.addHandler(module._capture)
    module._logger.setLevel(logging.DEBUG)
    module._logger.propagate = False
    return module


class FakeTime:
    """Stands in for the `time` module inside rpc.py: one clock that sleeps and probes advance."""

    def __init__(self, now: float):
        self.now = now

    def time(self):
        return self.now

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds


TMP = tempfile.mkdtemp(prefix="agy-rpc-test-")


def tcp_table(rows) -> str:
    head = "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n"
    out = [head]
    for i, row in enumerate(rows):
        port, uid, inode, state = row[:4]
        addr = row[4] if len(row) > 4 else "0100007F"
        out.append(
            f"{i:4d}: {addr}:{port:04X} 00000000:0000 {state} 00000000:00000000 00:00000000 00000000 {uid:5d}"
            f"        0 {inode} 1 0000000000000000 100 0 0 10 0\n"
        )
    return "".join(out)


def fake_proc(name: str, rows=None, raw: str | None = None) -> str:
    root = os.path.join(TMP, name)
    os.makedirs(os.path.join(root, "net"), exist_ok=True)
    with open(os.path.join(root, "net", "tcp"), "w") as handle:
        handle.write(raw if raw is not None else tcp_table(rows))
    return root


OWN = os.getuid() if hasattr(os, "getuid") else 1000
FOREIGN = OWN + 1  # a uid that is not ours, whoever runs this


def busy_host_rows():
    """233 loopback listeners as on a busy workstation; agy's two ports are the newest of this user's."""
    rng = random.Random(7)
    rows = []
    for i in range(150):  # old service listeners on low ports, any uid
        rows.append((1000 + i * 3, rng.choice([FOREIGN, OWN]), 1000 + i, "0A"))
    for i in range(80):  # older ephemeral listeners of this user (editors, dev servers)
        rows.append((rng.randrange(32768, 61000), OWN, 200000 + i, "0A"))
    agy = [41873, 41874]
    rows.append((agy[0], OWN, 900001, "0A"))
    rows.append((agy[1], OWN, 900002, "0A"))
    rows.append((50500, FOREIGN, 900010, "0A"))  # a newer listener of somebody else
    rows.append((41000, OWN, 5, "01"))  # not listening: ignored
    rows.append((41001, OWN, 6, "0A", "00000000"))  # bound to every address, not loopback: ignored
    return rows, agy


def with_agy_without_port(module, probes, answers):
    """One agy that no source attributes a port to; `answers` is the set of ports whose Heartbeat succeeds."""
    module._list_agy_pids = lambda: [100]
    module._pid_rpc_ports = lambda pid: []

    def heartbeat(port):
        probes.append(port)
        return port in answers

    module._heartbeat_ok = heartbeat


# --------------------------------------------------------------------------------------------------------------------
def section_ranking_and_cap():
    print("  -- the scan: ranking, the cap, the time budget")
    rows, agy = busy_host_rows()
    proc = fake_proc("busy", rows)
    original, patched = fresh(ORIGINAL), fresh(PATCHED)
    original._PROC_FS = patched._PROC_FS = proc
    listeners = original._list_loopback_listen_ports()
    check("fixture: 233 loopback LISTEN ports, the non-listening and the any-address rows are not among them",
          len(listeners) >= 230 and 41000 not in listeners and 41001 not in listeners, str(len(listeners)))
    check("the cap is 32 and the control keeps the LOWEST 32 -- agy's ports are not among them (the bug)",
          original._MAX_FALLBACK_PROBE_PORTS == 32 and not any(p in listeners[:32] for p in agy))

    probes: list[int] = []
    with_agy_without_port(original, probes, {agy[0]})
    found = original._candidate_agy_rpc_ports()
    check("control: the original scan probes 32 listeners and finds nothing", found == [] and len(probes) == 32,
          f"found={found} probes={len(probes)}")
    check("control: it said so ('lowest 32 only')", "probing the lowest 32 only" in original._capture.text())

    ranked = patched._rank_loopback_listeners(listeners)
    check("the ranking is a permutation of its input (nothing is filtered out)", sorted(ranked) == listeners)
    check("agy's two ports are the first two of 233", sorted(ranked[:2]) == agy, str(ranked[:5]))
    own_ports = {r[0] for r in rows if len(r) == 4 and r[3] == "0A" and r[1] == OWN}
    other_ports = {r[0] for r in rows if len(r) == 4 and r[3] == "0A" and r[1] != OWN} - own_ports
    position = {port: index for index, port in enumerate(ranked)}
    check("this user's listeners all come before everybody else's, whatever the inode",
          own_ports and other_ports and max(position[p] for p in own_ports) < min(position[p] for p in other_ports),
          f"last own {max(position[p] for p in own_ports)}, first other {min(position[p] for p in other_ports)}")

    probes = []
    with_agy_without_port(patched, probes, {agy[0]})
    found = patched._candidate_agy_rpc_ports()
    check("patched: the same host finds agy's port", found == [agy[0]], str(found))
    check("... with at most 32 probes, the first of them agy's", len(probes) <= 32 and probes[0] in agy,
          f"probes={probes[:4]}... ({len(probes)})")
    check("... and the warning says what was probed ('32 most likely')",
          "probing the 32 most likely only" in patched._capture.text(logging.WARNING))

    # The cap still holds, and below it everything is probed.
    for count, expect in ((10, 10), (32, 32), (33, 32), (200, 32)):
        sub = fake_proc(f"n{count}", [(30000 + i, OWN, 1000 + i, "0A") for i in range(count)])
        module = fresh(PATCHED)
        module._PROC_FS = sub
        probes = []
        with_agy_without_port(module, probes, set())
        module._candidate_agy_rpc_ports()
        warned = "exceed" in module._capture.text(logging.WARNING)
        check(f"{count} listeners -> {expect} probes" + (", with the cap warning" if count > 32 else ", no cap warning"),
              len(probes) == expect and warned == (count > 32), f"probes={len(probes)} warned={warned}")

    # Without uid or inode information the order falls back to the highest port first.
    sub = fake_proc("zeros", [(30000 + i, 0, 0, "0A") for i in range(50)])
    module = fresh(PATCHED)
    module._PROC_FS = sub
    order = module._rank_loopback_listeners(module._list_loopback_listen_ports())
    check("a /proc that reports uid 0 / inode 0 for everything: highest port first",
          order == sorted(order, reverse=True), str(order[:4]))
    module._PROC_FS = os.path.join(TMP, "does-not-exist")
    check("no readable /proc/net/tcp: the input comes back ordered highest port first, no error",
          module._rank_loopback_listeners([5, 90, 7]) == [90, 7, 5])
    sub = fake_proc("garbage", raw="header\nnot a row\n  0: 0100007F:ZZZZ 00000000:0000 0A x y z w NaN 0 NaNinode\n"
                    "  1: 0100007F:1F90 00000000:0000 0A 0:0 0:0 0 1000 0 77 1 0\n")
    module._PROC_FS = sub
    check("garbage rows are ignored, a good row is used", module._rank_loopback_listeners([5, 8080, 7]) == [8080, 7, 5])
    sub = fake_proc("dup", [(5000, FOREIGN, 10, "0A"), (5000, OWN, 99, "0A"), (6000, OWN, 50, "0A")])
    module._PROC_FS = sub
    check("a port listed twice gets its best rank (own uid, newest)", module._rank_loopback_listeners([6000, 5000]) == [5000, 6000])

    # The time budget: every probe silent for the full 2 s timeout.
    sub = fake_proc("slow", [(30000 + i, OWN, 1000 + i, "0A") for i in range(40)])
    module = fresh(PATCHED)
    module._PROC_FS = sub
    module.time = FakeTime(5000.0)
    probes = []

    def slow_heartbeat(port):
        probes.append(port)
        module.time.now += module._PROBE_TIMEOUT_S
        return False

    module._list_agy_pids = lambda: [100]
    module._pid_rpc_ports = lambda pid: []
    module._heartbeat_ok = slow_heartbeat
    result = module._candidate_agy_rpc_ports()
    spent = module.time.now - 5000.0
    check("a scan of silent listeners stops after the 8 s budget, not after 32 x 2 s", result == [] and spent <= 8.0 + 1e-9,
          f"spent {spent}s, {len(probes)} probes")
    check("... that is 4 probes at 2 s each", len(probes) == 4, str(len(probes)))
    check("... and it says that it ran out of budget", "probe budget is spent after 4 of 32" in module._capture.text(logging.WARNING),
          module._capture.text())
    module = fresh(PATCHED)
    module._PROC_FS = sub
    module.time = FakeTime(5000.0)
    module._FALLBACK_SCAN_BUDGET_S = 0.0
    probes = []
    module._list_agy_pids = lambda: [100]
    module._pid_rpc_ports = lambda pid: []
    module._heartbeat_ok = lambda port: probes.append(port) or False
    module._candidate_agy_rpc_ports()
    check("even with no budget at all the first (best ranked) listener is probed", len(probes) == 1, str(probes))

    # Results: every answering port, sorted -- the caller still takes the lowest.
    module = fresh(PATCHED)
    module._PROC_FS = proc
    probes = []
    with_agy_without_port(module, probes, set(agy))
    check("two answering ports come back sorted", module._candidate_agy_rpc_ports() == agy)


def section_attribution_preferred():
    print("  -- exact attribution is preferred and untouched")
    rows, agy = busy_host_rows()
    proc = fake_proc("busy2", rows)
    for label, path in (("original", ORIGINAL), ("patched", PATCHED)):
        module = fresh(path)
        module._PROC_FS = proc

        def boom():
            raise AssertionError("the host-wide listener scan must not run when a port is attributable")

        module._list_loopback_listen_ports = boom
        module._list_agy_pids = lambda: [100, 200]
        module._pid_rpc_ports = lambda pid: [4001, 4002] if pid == 100 else []
        probes: list[int] = []
        module._heartbeat_ok = lambda port: probes.append(port) or port == 4002
        try:
            result = module._candidate_agy_rpc_ports()
        except AssertionError as exc:
            check(f"{label}: an attributable port means no scan", False, str(exc))
            continue
        check(f"{label}: an attributable port is probed, only that, and found", result == [4002] and probes == [4001, 4002],
              f"{result} {probes}")
        module._list_agy_pids = lambda: []
        probes.clear()
        check(f"{label}: no agy at all: nothing is probed", module._candidate_agy_rpc_ports() == [] and probes == [])


def section_cold_start():
    print("  -- the cold start: when the host-wide scan is allowed")
    NOW = 1_000_000.0

    def scenario(path, *, age=12.0, others=(), agy_pid=100, can_attribute=False, found=True, port=None, deny_other=False,
                 log=None, pane=True):
        module = fresh(path)
        FakeProcess.registry.clear()
        FakeProcess.registry[1] = {"create_time": 0.0, "parents": []}
        FakeProcess.registry[100] = {"create_time": NOW - age, "parents": [1]}
        for pid, parents in others:
            FakeProcess.registry[pid] = {"create_time": NOW - 500, "parents": parents, "deny": deny_other}
        if hasattr(module, "_PANE_AGY_UNATTRIBUTABLE_AFTER_S"):
            module.time = FakeTime(NOW)

        def state(socket_path, target):
            if not found:
                return module.PaneAgyResolution(agy_found=False, port=None)
            if "agy_pid" in module.PaneAgyResolution._fields:
                return module.PaneAgyResolution(agy_found=True, port=port, agy_pid=agy_pid)
            return module.PaneAgyResolution(agy_found=True, port=port)

        module.resolve_pane_agy_rpc_port_state = state
        module._can_attribute_any_agy_port = lambda: can_attribute
        module._list_agy_pids = lambda: [100] + [p for p, _ in others]
        scans = []
        module._candidate_agy_rpc_ports = lambda: (scans.append(1), [4242])[1]
        args = (Path("/nonexistent/tmux.sock"), "main") if pane else (None, None)
        result = module.resolve_cold_start_agy_rpc_port(*args, log=log)
        return result, len(scans), module

    table = [
        # label, kwargs, expected (original), expected (patched)
        ("agy 3 s old, nothing attributable (an ordinary boot)", dict(age=3), (4242, 1), (None, 0)),
        ("agy 9.9 s old", dict(age=9.9), (4242, 1), (None, 0)),
        ("agy exactly 10 s old, the only agy", dict(age=10.0), (4242, 1), (4242, 1)),
        ("agy 12 s old, the only agy (a /proc that hides its sockets)", dict(age=12), (4242, 1), (4242, 1)),
        ("agy 12 s old, a foreign agy exists", dict(age=12, others=[(200, [1])]), (4242, 1), (None, 0)),
        ("agy 12 s old, the other agy is its own child", dict(age=12, others=[(200, [100, 1])]), (4242, 1), (4242, 1)),
        ("agy 12 s old, some agy's port IS attributable", dict(age=12, can_attribute=True), (None, 0), (None, 0)),
        ("the pane's agy pid is unknown", dict(age=12, agy_pid=None), (4242, 1), (None, 0)),
        ("the pane's agy is gone from psutil", dict(age=12, agy_pid=999), (4242, 1), (None, 0)),
        ("psutil denies access to the other agy", dict(age=12, others=[(200, [1])], deny_other=True), (4242, 1), (None, 0)),
        ("agy's start time is in the future (clock jump)", dict(age=-30), (4242, 1), (None, 0)),
        ("no agy found in the pane yet", dict(age=12, found=False), (None, 0), (None, 0)),
        ("the port is already resolved (state 1)", dict(age=1, port=5555), (5555, 0), (5555, 0)),
        ("no pane to scope to (remote runner)", dict(age=1, pane=False), (4242, 1), (4242, 1)),
    ]
    for label, kwargs, want_original, want_patched in table:
        got_original = scenario(ORIGINAL, **kwargs)[:2]
        got_patched = scenario(PATCHED, **kwargs)[:2]
        check(f"{label}: original {want_original}, patched {want_patched}",
              got_original == want_original and got_patched == want_patched, f"original {got_original}, patched {got_patched}")

    # What is logged. An ordinary boot must not claim a restricted /proc.
    result, scans, module = scenario(PATCHED, age=3)
    check("a young agy: no WARNING at all, a DEBUG line says it keeps polling",
          not module._capture.text(logging.WARNING) and "polling rather than scanning" in module._capture.text(logging.DEBUG),
          module._capture.text())
    log = fresh(PATCHED).ColdStartPortLog()
    result, scans, module = scenario(PATCHED, age=12, log=log)
    warning = module._capture.text(logging.WARNING)
    check("an agy that has run 10 s as the only agy: one WARNING naming the situation, scan taken",
          result == 4242 and "restricted /proc" in warning and "over 10s" in warning and "only agy" in warning, warning)
    check("... and the shared log object remembers that it was reported", log.fallback_reported is True)
    result, scans, module = scenario(PATCHED, age=12, log=log)
    check("... the next attempt logs the same fact at DEBUG only", not module._capture.text(logging.WARNING)
          and "restricted /proc" in module._capture.text(logging.DEBUG))
    result, scans, module = scenario(PATCHED, age=12, can_attribute=True)
    check("an attributable foreign port: still the INFO line and polling",
          result is None and "polling rather than binding a foreign agy" in module._capture.text(logging.INFO))

    # PaneAgyResolution and the function that fills it.
    module = fresh(PATCHED)
    pane = module.PaneAgyResolution
    check("PaneAgyResolution has a third field agy_pid, defaulting to None",
          pane._fields == ("agy_found", "port", "agy_pid") and pane(False, None).agy_pid is None
          and pane(True, 7) == (True, 7, None))
    module._pane_pid = lambda socket_path, target: 55
    module._agy_pid_in_pane_subtree = lambda pid: 77
    module.discover_language_server_port = lambda pid: 5000
    check("resolve_pane_agy_rpc_port_state names the agy it found (port resolved)",
          module.resolve_pane_agy_rpc_port_state(Path("/x"), "main") == (True, 5000, 77))
    module.discover_language_server_port = lambda pid: None
    check("... and when its port is not resolvable", module.resolve_pane_agy_rpc_port_state(Path("/x"), "main") == (True, None, 77))
    check("... and the port-only view still works", module.resolve_pane_agy_rpc_port(Path("/x"), "main") is None)
    module._agy_pid_in_pane_subtree = lambda pid: None
    check("... no agy in the pane: (False, None, None)", module.resolve_pane_agy_rpc_port_state(Path("/x"), "main") == (False, None, None))
    module._pane_pid = lambda socket_path, target: None
    check("... no pane: (False, None, None)", module.resolve_pane_agy_rpc_port_state(Path("/x"), "main") == (False, None, None))


def section_real():
    print("  -- the real psutil and the real /proc")
    module = fresh(PATCHED)
    import psutil as real_psutil

    check("the patched module imports with the real httpx and psutil", module.psutil is real_psutil)
    check("`time` is the real module again once nothing replaced it", module.time is real_time)
    children = []

    def spawn(code="import time; time.sleep(60)"):
        child = subprocess.Popen([sys.executable, "-c", code])
        children.append(child)
        return child

    try:
        parent = spawn("import subprocess, sys, time; c = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)']); time.sleep(60)")
        foreign = spawn()
        grandchild = []
        for _ in range(50):  # wait for the parent to have started its child
            grandchild = real_psutil.Process(parent.pid).children()
            if grandchild:
                break
            real_time.sleep(0.1)
        # A real process is young: the scan is not allowed.
        module._list_agy_pids = lambda: [parent.pid]
        check("a process that has just started: not unattributable yet (real psutil)", module._pane_agy_unattributable(parent.pid) is False)
        real_clock = module.time
        module.time = FakeTime(real_time.time() + 30.0)
        check("... 30 s later and the only agy: it is (real create_time)", module._pane_agy_unattributable(parent.pid) is True)
        module._list_agy_pids = lambda: [parent.pid, foreign.pid]
        check("... a second, unrelated agy exists: it is not (real parents())", module._pane_agy_unattributable(parent.pid) is False)
        if grandchild:
            module._list_agy_pids = lambda: [parent.pid, grandchild[0].pid]
            check("... the second agy is the first one's own child: it still is (real parents())",
                  module._pane_agy_unattributable(parent.pid) is True)
        else:
            print("  SKIP  the grandchild process did not start in time")
        gone = spawn("pass")
        gone.wait()
        module._list_agy_pids = lambda: [gone.pid]
        check("the pane's agy has exited: not unattributable (real NoSuchProcess is a psutil.Error)",
              module._pane_agy_unattributable(gone.pid) is False)
        module.time = real_clock
    finally:
        for child in children:  # everything started here, grandchildren first
            try:
                for descendant in real_psutil.Process(child.pid).children(recursive=True):
                    descendant.kill()
            except Exception:
                pass
            try:
                child.kill()
                child.wait(timeout=5)
            except Exception:
                pass

    if os.path.exists("/proc/net/tcp"):
        server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            server.bind(("127.0.0.1", 0))
            server.listen(1)
            port = server.getsockname()[1]
            module = fresh(PATCHED)
            ports = module._list_loopback_listen_ports()
            ranked = module._rank_loopback_listeners(ports)
            check("a listener opened just now is in the real /proc/net/tcp listing", port in ports)
            check("... and among the first five of the real ranking (own uid, newest inode)", port in ranked[:5], str(ranked[:8]))
        finally:
            server.close()
    else:
        print("  SKIP  no /proc/net/tcp on this system")


def main():
    try:
        if REAL:
            section_real()
        else:
            section_ranking_and_cap()
            section_attribution_preferred()
            section_cold_start()
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    print(f"RESULT {passed} {failed}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
