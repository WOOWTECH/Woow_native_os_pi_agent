#!/usr/bin/env python3
"""Behaviour of the Antigravity instructions backport: the Python half of tests/omnigent-agy-instructions-patch.sh.

Everything runs on COPIES of omnigent 0.23.0's original files (tests/fixtures/omnigent-0.23.0) in temporary directories, with
the real functions the patch writes extracted from the patched text and driven directly. No agy runs, no Omnigent host or
runner is started, nothing outside a temporary directory is read or written (HOME is pointed at a throwaway directory too).

  W  write_agent_instructions(): what is written, where, with which mode; what it can and cannot touch (symlinks, a
     directory, other files); atomicity; what a second launch, a resume and a failed spec lookup do
  R  the spec resolvers: a failed lookup never fails a launch and never leaks its message; cancellation still propagates
  S  the shape of the patched files: only insertions, in the right place, on every path that creates a terminal
  C  composition: the onboarding patch (both orders), the model-switch app.py change (both orders, by content and by line)
  P  the patch run itself: every prefix of the write order imports, a failed write is finished by the next run, a file in
     an unknown state stops everything before the first write

With --overlay <site-packages of a real omnigent 0.23.0> <its python> the same patched files are imported next to the real
package (a symlink overlay, the install is only read), and the real prepare/seed/clear/write sequence is run through two
launches and a resume. That needs the real dependencies, so it is a local check, not a CI one.

usage: python -I -B omnigent_agy_instructions_behaviour_test.py <fixture dir> <patch script> <patched site-packages>
       python -I -B omnigent_agy_instructions_behaviour_test.py --overlay <fixture dir> <patch script> <patched site-packages> <real site-packages>

Prints one PASS/FAIL line per check and a last line `RESULT <passed> <failed>`.
"""
from __future__ import annotations

import __future__
import asyncio
import ast
import dataclasses
import difflib
import errno
import hashlib
import importlib.util
import io
import logging
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import time
import types
from contextlib import redirect_stdout
from pathlib import Path

OVERLAY = "--overlay" in sys.argv
ARGS = [a for a in sys.argv[1:] if a != "--overlay"]
if len(ARGS) != (4 if OVERLAY else 3):
    print(__doc__)
    sys.exit(2)
FIXDIR, PATCH_SCRIPT, PATCHED_SP = Path(ARGS[0]), ARGS[1], Path(ARGS[2])
REAL_SP = Path(ARGS[3]) if OVERLAY else None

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


def sha(data) -> str:
    return hashlib.sha256(data if isinstance(data, bytes) else data.encode("utf-8")).hexdigest()


TMP = Path(tempfile.mkdtemp(prefix="agy-instr-test-"))
_n = [0]


def tmpdir(label: str = "t") -> Path:
    _n[0] += 1
    path = TMP / f"{label}-{_n[0]}"
    path.mkdir(parents=True)
    return path


def load_patch():
    spec = importlib.util.spec_from_file_location(f"agy_instr_patch_{_n[0]}", PATCH_SCRIPT)
    _n[0] += 1
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


P = load_patch()
FILES = {  # fixture name -> path below site-packages
    "bridge.py": P.BRIDGE_PATH,
    "orchestration.py": os.path.join("omnigent", "runner", "native", "orchestration.py"),
    "resource_routes.py": os.path.join("omnigent", "runner", "resource_routes.py"),
    "app.py": os.path.join("omnigent", "runner", "app.py"),
    "harness_plugins.py": os.path.join("omnigent", "harness_plugins.py"),
}
WRITE_ORDER = [os.path.basename(rel) for rel in [P.BRIDGE_PATH] + [rel for rel, _t, _e in P.GATED]]
PRISTINE = {name: (FIXDIR / name).read_bytes() for name in FILES}
PATCHED = {name: (PATCHED_SP / rel).read_text(encoding="utf-8") for name, rel in FILES.items()}


def mk_tree(version: str = "0.23.0", overrides: dict | None = None) -> Path:
    """A throwaway site-packages holding the five files (pristine, or what `overrides` says) and one dist-info."""
    sp = tmpdir("sp") / "lib" / "python3.12" / "site-packages"
    (sp / f"omnigent-{version}.dist-info").mkdir(parents=True)
    (sp / f"omnigent-{version}.dist-info" / "METADATA").write_text(f"Version: {version}\n")
    for name, rel in FILES.items():
        target = sp / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        data = (overrides or {}).get(name, PRISTINE[name])
        target.write_bytes(data if isinstance(data, bytes) else data.encode("utf-8"))
    return sp


def read_tree(sp: Path) -> dict:
    return {name: (sp / rel).read_bytes() for name, rel in FILES.items()}


def run_cli(script: str, sp: Path, *extra: str) -> tuple[int, str]:
    proc = subprocess.run([sys.executable, "-I", "-B", script, "--site-packages", str(sp), *extra],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
    return proc.returncode, proc.stdout


def run_inproc(module, sp: Path, *extra: str) -> tuple[int, str]:
    out = io.StringIO()
    saved = sys.argv
    sys.argv = ["patch", "--site-packages", str(sp), *extra]
    try:
        with redirect_stdout(out):
            rc = module.main()
    finally:
        sys.argv = saved
    return rc, out.getvalue()


class Capture(logging.Handler):
    def __init__(self):
        super().__init__(logging.DEBUG)
        self.records = []

    def emit(self, record):
        self.records.append(record)

    def text(self):
        return "\n".join(r.getMessage() for r in self.records)


def extract(source: str, names, namespace: dict) -> dict:
    """Compile the functions called `names` (module level or nested) out of `source` and run the defs in `namespace`."""
    tree = ast.parse(source)
    found = {}
    for node in ast.walk(tree):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.name in names:
            found[node.name] = node
    missing = set(names) - set(found)
    if missing:
        raise LookupError(f"not found: {sorted(missing)}")
    module = ast.Module(body=[found[name] for name in names], type_ignores=[])
    ast.fix_missing_locations(module)
    code = compile(module, "<extracted>", "exec", flags=__future__.annotations.compiler_flag, dont_inherit=True)
    exec(code, namespace)
    return namespace


def snapshot(root: Path) -> dict:
    out = {}
    for path in sorted(root.rglob("*")):
        key = str(path.relative_to(root))
        if path.is_symlink():
            out[key] = ("link", os.readlink(path))
        elif path.is_file():
            out[key] = ("file", sha(path.read_bytes()))
        else:
            out[key] = ("dir", None)
    return out


# --------------------------------------------------------------------------------------------------------------------
HEADER = "---\ntrigger: always_on\n---\n\n"


def bridge_ns() -> dict:
    ns = {"os": os, "tempfile": tempfile, "time": time, "Path": Path}
    return extract(PATCHED["bridge.py"], ["agy_home_dir", "agy_gemini_dir", "write_agent_instructions"], ns)


def rules_file(bridge: Path) -> Path:
    return bridge / "agy-home" / ".gemini" / "config" / "rules" / "omnigent_instructions.md"


def section_write():
    print("  -- write_agent_instructions(): what it writes, where, and what it can touch")
    ns = bridge_ns()
    write = ns["write_agent_instructions"]
    home = tmpdir("home")  # HOME is a throwaway with a trap: the real ~/.gemini is never consulted
    trap = home / ".gemini" / "config" / "rules" / "omnigent_instructions.md"
    trap.parent.mkdir(parents=True)
    trap.write_text("USER'S OWN RULE\n")
    os.environ["HOME"] = str(home)
    home_before = snapshot(home)

    bridge = tmpdir("bridge")
    result = write(bridge, "Be brief.\nUse the tools.")
    path = rules_file(bridge)
    check("the rule file is <bridge>/agy-home/.gemini/config/rules/omnigent_instructions.md", result == path and path.is_file(), str(result))
    check("its text is the always_on front matter, the instructions, one newline",
          path.read_text(encoding="utf-8") == HEADER + "Be brief.\nUse the tools." + "\n")
    check("the file is owner-only (0600)", stat.S_IMODE(path.stat().st_mode) == 0o600, oct(path.stat().st_mode))
    check("the rules directory it created is owner-only (0700)", stat.S_IMODE(path.parent.stat().st_mode) == 0o700, oct(path.parent.stat().st_mode))
    check("nothing else is in the rules directory", sorted(p.name for p in path.parent.iterdir()) == [path.name])
    check("the user's real ~/.gemini and HOME are not read or written", snapshot(home) == home_before and trap.read_text() == "USER'S OWN RULE\n")

    write(bridge, "Second launch text.")
    check("a second launch replaces the text; one file, the old text gone",
          path.read_text(encoding="utf-8") == HEADER + "Second launch text.\n" and [p.name for p in path.parent.iterdir()] == [path.name])
    write(bridge, None)
    check("None removes the rule", not path.exists())
    write(bridge, "again")
    write(bridge, "   \n\t ")
    check("blank text removes the rule too", not path.exists())
    check("... and removing a rule that is not there is not an error", write(bridge, "") is None)

    # keep_existing: what a failed spec lookup uses.
    bridge = tmpdir("bridge")
    write(bridge, "the agent's own instructions")
    write(bridge, "framework guidance only", keep_existing=True)
    check("keep_existing keeps an existing rule (a failed spec lookup cannot replace the agent's instructions)",
          rules_file(bridge).read_text(encoding="utf-8") == HEADER + "the agent's own instructions\n")
    write(bridge, "", keep_existing=True)
    check("... even when the new text is empty", rules_file(bridge).exists())
    bridge = tmpdir("bridge")
    write(bridge, "framework guidance only", keep_existing=True)
    check("... but it still writes the first one", rules_file(bridge).read_text(encoding="utf-8") == HEADER + "framework guidance only\n")
    write(bridge, "the resolved spec's text")
    check("... and the next launch that has the spec replaces it", rules_file(bridge).read_text(encoding="utf-8") == HEADER + "the resolved spec's text\n")

    # The sequence of a conversation: first launch, resume, reaped and revived (spec lookup fails), revived again.
    bridge = tmpdir("bridge")
    steps = [("first launch, spec resolved", "AGENT\n\nFRAMEWORK", False, "AGENT\n\nFRAMEWORK"),
             ("resume, spec resolved (instructions edited)", "AGENT v2\n\nFRAMEWORK", False, "AGENT v2\n\nFRAMEWORK"),
             ("revival after a reap, spec lookup failed", "FRAMEWORK", True, "AGENT v2\n\nFRAMEWORK"),
             ("revival again, spec resolved", "AGENT v2\n\nFRAMEWORK", False, "AGENT v2\n\nFRAMEWORK")]
    for label, text, keep, expect in steps:
        write(bridge, text, keep_existing=keep)
        check(f"conversation sequence: {label}", rules_file(bridge).read_text(encoding="utf-8") == HEADER + expect + "\n")

    # Symlinks that point out of the isolated dir: at every level between the bridge dir and the rules directory.
    levels = {  # which component is the link -> where the victim sits below the link's target
        "agy-home": (lambda b: b / "agy-home", Path(".gemini/config/rules/mine.md")),
        ".gemini": (lambda b: b / "agy-home" / ".gemini", Path("config/rules/mine.md")),
        "config": (lambda b: b / "agy-home" / ".gemini" / "config", Path("rules/mine.md")),
        "rules": (lambda b: b / "agy-home" / ".gemini" / "config" / "rules", Path("mine.md")),
    }
    for label, (link_at, victim_rel) in levels.items():
        root = tmpdir("escape")
        outside = root / "outside"
        victim = outside / victim_rel
        victim.parent.mkdir(parents=True)
        victim.write_text("KEEP\n")
        bridge = root / "bridge"
        link = link_at(bridge)
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(outside)
        before = snapshot(outside)
        for what, text in (("a write", "SECRET INSTRUCTIONS"), ("a removal", None)):
            try:
                write(bridge, text)
                raised = None
            except ValueError as exc:
                raised = exc
            check(f"a symlinked {label} that leaves the isolated dir: {what} is a ValueError, nothing outside is touched",
                  isinstance(raised, ValueError) and snapshot(outside) == before and victim.read_text() == "KEEP\n", repr(raised))

    # A bridge dir that is itself a symlink (~/.omnigent on another disk) is fine.
    root = tmpdir("linkedbridge")
    (root / "real").mkdir()
    (root / "link").symlink_to(root / "real")
    write(root / "link", "via a linked bridge dir")
    check("a bridge dir that is itself a symlink to a real directory works", (root / "real" / "agy-home" / ".gemini" / "config" / "rules" / "omnigent_instructions.md").is_file())

    # A symlink or a directory AT the rule file.
    bridge = tmpdir("bridge")
    write(bridge, "first")
    victim = tmpdir("victim") / "victim.txt"
    victim.write_text("VICTIM\n")
    path = rules_file(bridge)
    path.unlink()
    path.symlink_to(victim)
    write(bridge, "second")
    check("a symlink at the rule file is replaced, not followed", victim.read_text() == "VICTIM\n" and path.is_file() and not path.is_symlink()
          and path.read_text(encoding="utf-8") == HEADER + "second\n")
    path.unlink()
    dangling = tmpdir("dangling") / "never-created.txt"
    path.symlink_to(dangling)
    write(bridge, "third")
    check("a dangling symlink at the rule file is replaced and its target is not created", not dangling.exists() and not path.is_symlink())
    path.unlink()
    path.mkdir()
    (path / "keep.txt").write_text("KEEP\n")
    for text in ("fourth", None):
        try:
            write(bridge, text)
            raised = None
        except OSError as exc:
            raised = exc
        check(f"a directory at the rule file: OSError for {'text' if text else 'removal'}, its content untouched",
              isinstance(raised, OSError) and (path / "keep.txt").read_text() == "KEEP\n", repr(raised))
    check("... and no temporary file is left in the rules directory", sorted(p.name for p in path.parent.iterdir()) == [path.name])

    # Neighbours.
    bridge = tmpdir("bridge")
    rules = bridge / "agy-home" / ".gemini" / "config" / "rules"
    rules.mkdir(parents=True)
    (rules / "user_rule.md").write_text("USER\n")
    (rules / ".hidden").write_text("H\n")
    (rules / ".foo.tmp").write_text("unrelated\n")
    stale = rules / ".omnigent_instructions.stale.tmp"
    stale.write_text("half written")
    os.utime(stale, (time.time() - 3600, time.time() - 3600))
    fresh = rules / ".omnigent_instructions.fresh.tmp"
    fresh.write_text("another writer, right now")
    write(bridge, "text")
    check("files of the user next to the rule are untouched", (rules / "user_rule.md").read_text() == "USER\n" and (rules / ".hidden").read_text() == "H\n"
          and (rules / ".foo.tmp").read_text() == "unrelated\n")
    check("a temporary file a killed run left an hour ago is removed", not stale.exists())
    check("a fresh temporary file (a concurrent writer) is not", fresh.exists())
    names = []
    real_mkstemp = tempfile.mkstemp

    def recording_mkstemp(*args, **kwargs):
        fd, name = real_mkstemp(*args, **kwargs)
        names.append(os.path.basename(name))
        return fd, name

    tempfile.mkstemp = recording_mkstemp
    try:
        write(bridge, "text again")
    finally:
        tempfile.mkstemp = real_mkstemp
    check("the temporary file is a dotfile ending in .tmp, so a rules loader that reads *.md cannot take it for a rule",
          len(names) == 1 and names[0].startswith(".omnigent_instructions.") and names[0].endswith(".tmp") and not names[0].endswith(".md"), str(names))

    # Failures leave the old rule intact and no temporary file behind.
    bridge = tmpdir("bridge")
    write(bridge, "old text")
    for label, attribute, exc in (("os.replace", "replace", OSError(errno.ENOSPC, "No space left on device")),
                                  ("os.fsync", "fsync", OSError(errno.EIO, "I/O error"))):
        original = getattr(os, attribute)

        def boom(*args, _exc=exc, **kwargs):
            raise _exc

        setattr(os, attribute, boom)
        try:
            try:
                write(bridge, "new text")
                raised = None
            except OSError as caught:
                raised = caught
        finally:
            setattr(os, attribute, original)
        check(f"{label} failing: OSError, the old rule intact, no temporary file left",
              isinstance(raised, OSError) and rules_file(bridge).read_text(encoding="utf-8") == HEADER + "old text\n"
              and [p.name for p in rules_file(bridge).parent.iterdir()] == ["omnigent_instructions.md"], repr(raised))

    # Readers never see a partial file.
    bridge = tmpdir("bridge")
    texts = ["A" * 200_000, "B" * 200_000]
    write(bridge, texts[0])
    path = rules_file(bridge)
    allowed = {HEADER + t + "\n" for t in texts}
    seen, stop = [], threading.Event()

    def reader():
        while not stop.is_set():
            try:
                content = path.read_text(encoding="utf-8")
            except OSError as exc:
                seen.append(f"error {exc}")
                continue
            if content not in allowed:
                seen.append(f"partial ({len(content)} bytes)")

    watcher = threading.Thread(target=reader)
    watcher.start()
    for i in range(150):
        write(bridge, texts[i % 2])
    stop.set()
    watcher.join()
    check("150 rewrites under a reader: it only ever reads one complete text", not seen, "; ".join(sorted(set(seen)))[:200])

    # Text and permissions.
    bridge = tmpdir("bridge")
    odd = "中文指示 🚀\r\nCRLF kept\n---\ntrigger: never\n---\nend"
    write(bridge, odd)
    check("UTF-8 text, CRLF and a front-matter-looking body round-trip byte for byte, after the one header",
          rules_file(bridge).read_bytes() == (HEADER + odd + "\n").encode("utf-8"))
    big = "x" * 3_000_000
    bridge = tmpdir("bridge")
    write(bridge, big)
    check("a 3 MB text is written whole (the patch sets no size limit of its own)", rules_file(bridge).stat().st_size == len(HEADER) + len(big) + 1)
    old_umask = os.umask(0)
    try:
        bridge = tmpdir("bridge")
        write(bridge, "umask zero")
    finally:
        os.umask(old_umask)
    check("under umask 0 the file is still 0600 and the rules directory 0700",
          stat.S_IMODE(rules_file(bridge).stat().st_mode) == 0o600 and stat.S_IMODE(rules_file(bridge).parent.stat().st_mode) == 0o700)
    check("the whole tree below the bridge dir is just agy-home/.gemini/config/rules/omnigent_instructions.md",
          sorted(snapshot(bridge)) == ["agy-home", "agy-home/.gemini", "agy-home/.gemini/config", "agy-home/.gemini/config/rules",
                                       "agy-home/.gemini/config/rules/omnigent_instructions.md"])


# --------------------------------------------------------------------------------------------------------------------
def section_resolvers():
    print("  -- the spec resolvers: a failed lookup never fails a launch")
    logger = logging.getLogger("agy_instr_resolver_test")
    capture = Capture()
    logger.addHandler(capture)
    logger.setLevel(logging.DEBUG)
    logger.propagate = False
    ns = {"_logger": logger, "Callable": object, "Awaitable": object, "AgentSpec": object}
    extract(PATCHED["orchestration.py"], ["_antigravity_startup_agent_spec"], ns)
    helper = ns["_antigravity_startup_agent_spec"]
    spec = object()

    async def ok(session_id):
        return spec

    check("a resolved spec comes back as it is", asyncio.run(helper("s1", ok)) is spec)
    secret = "https://user:hunter2@server.example/spec?token=SECRET-TOKEN-123"
    for exc in (RuntimeError(f"spec_resolver: GET {secret} failed with HTTP 503"), ValueError(secret), OSError(secret),
                asyncio.TimeoutError(secret), type("HTTPError", (Exception,), {})(secret)):
        capture.records.clear()

        async def failing(session_id, _exc=exc):
            raise _exc

        result = asyncio.run(helper("s1", failing))
        text = capture.text() + " " + " ".join(str(r.__dict__) for r in capture.records)
        check(f"{type(exc).__name__} from the lookup: None, one WARNING with the type name, none of the message",
              result is None and len(capture.records) == 1 and capture.records[0].levelno == logging.WARNING
              and type(exc).__name__ in capture.text() and "SECRET-TOKEN-123" not in text and "hunter2" not in text,
              capture.text())
    check("the WARNING carries the session id for correlation", getattr(capture.records[-1], "session_id", None) == "s1")

    async def cancelled(session_id):
        raise asyncio.CancelledError()

    try:
        asyncio.run(helper("s1", cancelled))
        raised = None
    except BaseException as caught:  # CancelledError is a BaseException
        raised = caught
    check("cancellation is not swallowed", isinstance(raised, asyncio.CancelledError), repr(raised))
    for exc_type in (KeyboardInterrupt, SystemExit):
        async def interrupted(session_id, _t=exc_type):
            raise _t()

        try:
            asyncio.run(helper("s1", interrupted))
            raised = None
        except BaseException as caught:
            raised = caught
        check(f"{exc_type.__name__} is not swallowed", isinstance(raised, exc_type), repr(raised))

    # The two call sites the patch adds (ensure route and create-session): extracted from the patched files and run.
    for label, source_name, func_name, call in (
        ("the ensure route's build_context", "resource_routes.py", "_antigravity_ensure_build", "ctx"),
        ("the create-session launch's resolver", "app.py", "_antigravity_resolve_spec", None),
    ):
        results = {}

        @dataclasses.dataclass(frozen=True)
        class Ctx:
            session_id: str
            agent_spec: object = None

        calls = []

        async def resolver_ok(session_id):
            calls.append(session_id)
            return spec

        async def resolver_fail(session_id):
            raise RuntimeError(secret)

        original = Ctx("sess-9")
        for case, resolver in (("ok", resolver_ok), ("fail", resolver_fail)):
            capture.records.clear()
            orchestration = types.ModuleType("omnigent.runner.native.orchestration")
            orchestration._antigravity_startup_agent_spec = helper
            saved = {k: sys.modules.get(k) for k in ("omnigent", "omnigent.runner", "omnigent.runner.native", "omnigent.runner.native.orchestration")}
            for key in saved:
                sys.modules[key] = types.ModuleType(key)
            sys.modules["omnigent.runner.native.orchestration"] = orchestration
            try:
                local = {"session_id": "sess-9", "_resolve_session_agent_spec_or_none": resolver, "dataclasses": dataclasses,
                         "NativeLaunchContext": Ctx}
                extract(PATCHED[source_name], [func_name], local)
                func = local[func_name]
                try:
                    results[case] = asyncio.run(func(original) if call else func())
                except Exception as exc:  # a call site that lets a lookup failure through
                    results[case] = exc
            finally:
                for key, value in saved.items():
                    if value is None:
                        sys.modules.pop(key, None)
                    else:
                        sys.modules[key] = value
        def spec_of(result):
            return None if isinstance(result, Exception) else (result.agent_spec if call else result)

        check(f"{label}: gets the resolved spec for this session", spec_of(results["ok"]) is spec and calls == ["sess-9"])
        check(f"{label}: a failing lookup gives None, not an exception",
              not isinstance(results["fail"], Exception) and spec_of(results["fail"]) is None, repr(results["fail"]))
        if call and not isinstance(results["ok"], Exception):
            check(f"{label}: returns a copy of the context; the one it was given is not modified", results["ok"] is not original and original.agent_spec is None)


# --------------------------------------------------------------------------------------------------------------------
def top_level_source(source: str) -> dict:
    """{name: source} of every named top-level def/class, plus the list of the other statements' sources under ''."""
    tree = ast.parse(source)
    lines = source.splitlines(keepends=True)
    named, other = {}, []
    for node in tree.body:
        text = "".join(lines[node.lineno - 1 : node.end_lineno])
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            named[node.name] = text
        else:
            other.append(text)
    named[""] = other
    return named


def opcodes(old: str, new: str):
    matcher = difflib.SequenceMatcher(None, old.splitlines(), new.splitlines(), autojunk=False)
    return [op for op in matcher.get_opcodes() if op[0] != "equal"]


def call_line(func_node, name):
    """The first line, inside func_node, of a call to `name` -- plain, or as the first argument of asyncio.to_thread."""
    for node in ast.walk(func_node):
        if not isinstance(node, ast.Call):
            continue
        if isinstance(node.func, ast.Name) and node.func.id == name:
            return node.lineno
        if isinstance(node.func, ast.Attribute) and node.func.attr == name:
            return node.lineno
        if isinstance(node.func, ast.Attribute) and node.func.attr == "to_thread" and node.args and getattr(node.args[0], "id", None) == name:
            return node.lineno
    return None


def section_structure():
    print("  -- the shape of the patched files")
    for name in FILES:
        text = PATCHED[name]
        old = PRISTINE[name].decode("utf-8")
        ops = opcodes(old, text)
        if name == "harness_plugins.py":
            check(f"{name}: one line changed, nothing else", len(ops) == 1 and ops[0][0] == "replace" and ops[0][2] - ops[0][1] == 1 and ops[0][4] - ops[0][3] == 1, str(ops))
        else:
            check(f"{name}: only lines were added -- none removed, none changed", bool(ops) and all(op[0] == "insert" for op in ops), str(ops)[:200])
        tree = ast.parse(text)
        check(f"{name}: still starts with `from __future__ import annotations` (the new annotations are never evaluated)",
              any(isinstance(n, ast.ImportFrom) and n.module == "__future__" for n in tree.body[:3]))

    old_defs = top_level_source(PRISTINE["orchestration.py"].decode("utf-8"))
    new_defs = top_level_source(PATCHED["orchestration.py"])
    changed = sorted(n for n in old_defs if n in new_defs and old_defs[n] != new_defs[n])
    added = sorted(set(new_defs) - set(old_defs))
    check("orchestration.py: every statement that is not a function or class is the same, in the same order", old_defs[""] == new_defs[""])
    check("orchestration.py: exactly _auto_create_antigravity_terminal and _launch_antigravity changed, one helper added, no other function touched",
          changed == ["_auto_create_antigravity_terminal", "_launch_antigravity"] and added == ["_antigravity_startup_agent_spec"], f"{changed} {added}")

    tree = ast.parse(PATCHED["orchestration.py"])
    func = next(n for n in tree.body if isinstance(n, ast.AsyncFunctionDef) and n.name == "_auto_create_antigravity_terminal")
    kwonly = {a.arg: d for a, d in zip(func.args.kwonlyargs, func.args.kw_defaults)}
    check("_auto_create_antigravity_terminal takes keyword-only agent_spec defaulting to None (callers that do not pass it are unchanged)",
          "agent_spec" in kwonly and isinstance(kwonly["agent_spec"], ast.Constant) and kwonly["agent_spec"].value is None)
    imports = [n for n in ast.walk(func) if isinstance(n, ast.ImportFrom) and n.module == "omnigent.harnesses.antigravity_native.bridge"]
    check("write_agent_instructions is imported from the bridge module inside it", any("write_agent_instructions" in [a.name for a in n.names] for n in imports))
    seed = call_line(func, "seed_isolated_agy_home")  # (None below when a call is missing: the check fails instead of crashing)
    write = call_line(func, "write_agent_instructions")
    survey = call_line(func, "ensure_agy_feedback_survey_disabled")
    build = call_line(func, "launch_required_terminal")
    check("the rule is written after the isolated home is seeded and before agy's launch line and terminal are built",
          None not in (seed, write, survey, build) and seed < write < survey < build, f"{seed} {write} {survey} {build}")
    call = next((n for n in ast.walk(func) if isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) and n.func.attr == "to_thread"
                 and n.args and getattr(n.args[0], "id", None) == "write_agent_instructions"), None)
    keywords = {k.arg: ast.unparse(k.value) for k in call.keywords} if call is not None else {}
    check("a missing spec writes with keep_existing=(agent_spec is None)", keywords.get("keep_existing") == "agent_spec is None", str(keywords))
    handlers = [n for n in ast.walk(func) if isinstance(n, ast.ExceptHandler) and isinstance(n.type, ast.Tuple)
                and {getattr(e, "id", None) for e in n.type.elts} == {"OSError", "ValueError"}]
    check("a failed write is caught (OSError, ValueError): the launch goes on", len(handlers) == 1)
    warning = [n for h in handlers for n in ast.walk(h) if isinstance(n, ast.Call) and getattr(n.func, "attr", "") == "warning"]
    check("... and logged by exception type only (no message, no path, no text)",
          len(warning) == 1 and len(warning[0].args) == 2 and ast.unparse(warning[0].args[1]) == "type(error).__name__")
    launch = next(n for n in tree.body if isinstance(n, ast.AsyncFunctionDef) and n.name == "_launch_antigravity")
    passes = [k for n in ast.walk(launch) if isinstance(n, ast.Call) for k in n.keywords if k.arg == "agent_spec"]
    check("_launch_antigravity passes ctx.agent_spec on", len(passes) == 1 and ast.unparse(passes[0].value) == "ctx.agent_spec")
    module_names = set()
    for node in tree.body:
        if isinstance(node, (ast.Import, ast.ImportFrom)):
            module_names.update((a.asname or a.name).split(".")[0] for a in node.names)
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            module_names.add(node.name)
        elif isinstance(node, ast.Assign):
            module_names.update(t.id for t in node.targets if isinstance(t, ast.Name))
        elif isinstance(node, ast.AnnAssign) and isinstance(node.target, ast.Name):
            module_names.add(node.target.id)
    wanted = {"asyncio", "_logger", "_native_startup_instructions", "Callable", "Awaitable", "AgentSpec"}
    check("the names the new orchestration code uses all exist in the module", wanted <= module_names, str(wanted - module_names))

    rr = PATCHED["resource_routes.py"]
    check("resource_routes.py: the antigravity ensure branch builds the context with the resolved spec and still has its owner check and conflict text",
          rr.count("_ensure_build = _antigravity_ensure_build") == 1 and rr.count("_ensure_is_owned = _is_runner_owned_antigravity_terminal") == 1
          and "Existing antigravity terminal is not a runner-owned agy TUI" in rr)
    check("... the other branches' ensure builders are untouched (claude, codex, pi/opencode, cursor and the rest)",
          all(rr.count(f"_ensure_build = {n}") == 1 for n in ("_claude_ensure_build", "_codex_ensure_build", "_spec_ensure_build", "_spec_or_none_ensure_build")))
    app = PATCHED["app.py"]
    check("app.py: the antigravity branch sets _launch_resolve_spec once, after _launch_pre and before the next harness",
          app.count("_launch_resolve_spec = _antigravity_resolve_spec") == 1
          and app.index("_launch_pre = _antigravity_pre_launch") < app.index("_launch_resolve_spec = _antigravity_resolve_spec") < app.index('elif harness_name == "pi-native":'))
    hp = PATCHED["harness_plugins.py"]
    row_start = hp.index('"antigravity-native": _C(')
    row_end = hp.index("\n    ),\n", row_start)
    check("harness_plugins.py: the antigravity-native row says AGENT_STARTUP_ADDITIVE, and no other row changed",
          "instruction_delivery=_ID.AGENT_STARTUP_ADDITIVE" in hp[row_start:row_end]
          and hp.count("_ID.NOT_DELIVERED") == PRISTINE["harness_plugins.py"].decode().count("_ID.NOT_DELIVERED") - 1)
    bridge_defs_old = top_level_source(PRISTINE["bridge.py"].decode("utf-8"))
    bridge_defs_new = top_level_source(PATCHED["bridge.py"])
    check("bridge.py: write_agent_instructions added, nothing else touched (functions, classes and the other statements)",
          sorted(set(bridge_defs_new) - set(bridge_defs_old)) == ["write_agent_instructions"] and all(bridge_defs_new[n] == bridge_defs_old[n] for n in bridge_defs_old))
    check("bridge.py: the function is the one the patch script carries", P.function_source(PATCHED["bridge.py"], "write_agent_instructions") == P.BRIDGE_FUNCTION_SOURCE)


# --------------------------------------------------------------------------------------------------------------------
def apply_by_content(source: str, diff: str) -> str:
    """Apply the hunks of a unified diff where their old text is found (once), whatever line numbers they carry.
    A blank context line may be an empty line (the model-switch patch's own diffs write it so, and its apply_diff reads it so)."""
    hunks = re.split(r"(?m)^@@ .*@@.*\n", diff)[1:]
    out = source
    for hunk in hunks:
        old, new = [], []
        for line in hunk.splitlines(keepends=True):
            tag, rest = (line[:1], line[1:]) if line.strip("\r\n") else (" ", line)
            if tag == " ":
                old.append(rest), new.append(rest)
            elif tag == "-":
                old.append(rest)
            elif tag == "+":
                new.append(rest)
        old_text, new_text = "".join(old), "".join(new)
        if out.count(old_text) != 1:
            raise ValueError("hunk does not match exactly once")
        out = out.replace(old_text, new_text, 1)
    return out


def apply_by_line(source: str, diff: str) -> str:
    """Strictly apply a unified diff: every hunk's context must sit at the line the header says (what the model-switch patch does;
    a blank context line may be an empty line, as the patch's apply_diff reads it)."""
    lines = source.splitlines(keepends=True)
    out, cursor = [], 0
    for match in re.finditer(r"(?m)^@@ -(\d+)(?:,\d+)? \+\d+(?:,\d+)? @@.*\n((?:[ +\-\\].*\n?|\n)*)", diff):
        start = int(match.group(1)) - 1
        out.extend(lines[cursor:start])
        cursor = start
        for line in match.group(2).splitlines(keepends=True):
            tag, rest = (line[:1], line[1:]) if line.strip("\r\n") else (" ", line)
            if tag in " -":
                if cursor >= len(lines) or lines[cursor] != rest:
                    raise ValueError(f"context does not match at line {cursor + 1}")
                cursor += 1
                if tag == " ":
                    out.append(rest)
            elif tag == "+":
                out.append(rest)
    out.extend(lines[cursor:])
    return "".join(out)


def section_composition():
    print("  -- composition with the other patches that change the same files")
    ms_diff = (FIXDIR / "app.py.model-switch.diff").read_text(encoding="utf-8")
    ms_after_diff = (FIXDIR / "app.py.model-switch.after-instructions.diff").read_text(encoding="utf-8")
    pristine = PRISTINE["app.py"].decode("utf-8")
    ms_state = apply_by_line(pristine, ms_diff)
    table = dict(next(t for rel, t, e in P.GATED if rel.endswith("app.py")))
    ms_sha = sorted(set(table) - {sha(pristine)})[0] if len(table) == 2 else None
    check("the model-switch diff (a fixture) turns the original app.py into the second state the patch accepts", sha(ms_state) == ms_sha, sha(ms_state))
    modules = {}
    for label, source in (("original", pristine), ("model-switch state", ms_state)):
        modules[label] = P.apply_edits(source, P.APP_EDITS, "app.py")
    check("the patch's app.py edit lands on both states and gives the recorded results",
          sha(modules["original"]) == table[sha(pristine)] and sha(modules["model-switch state"]) == table[sha(ms_state)])
    check("model-switch first, instructions second == instructions first, model-switch second (by content)",
          apply_by_content(modules["original"], ms_diff) == modules["model-switch state"])
    try:
        apply_by_line(modules["original"], ms_diff)
        refused = False
    except ValueError:
        refused = True
    check("the model-switch patch's own diff (by line number) can NOT be applied after the instructions patch -- the order matters", refused)
    check("... the regenerated diff (fixture) can, and gives the same bytes",
          apply_by_line(modules["original"], ms_after_diff) == modules["model-switch state"])
    check("the patch's own result for the original is not the model-switch state (the two patches change different things)", modules["original"] != ms_state)

    # CLI: a tree whose app.py is in the model-switch state is patched, and gets no .orig for app.py (the .orig is for the original only).
    sp = mk_tree(overrides={"app.py": ms_state})
    rc, out = run_cli(PATCH_SCRIPT, sp)
    after = read_tree(sp)
    check("a tree whose app.py already has the model-switch change is patched", rc == 0 and sha(after["app.py"]) == table[sha(ms_state)], out[-300:])
    check("... app.py.orig is not made from a file that is not the release's own", not (sp / FILES["app.py"]).with_name("app.py.orig").exists())
    check("... the other four files got their pristine .orig", all((sp / FILES[n]).with_name(os.path.basename(FILES[n]) + ".orig").read_bytes() == PRISTINE[n]
                                                              for n in FILES if n != "app.py"))

    onboarding = Path(PATCH_SCRIPT).with_name("omnigent-agy-onboarding-patch.py")
    if onboarding.is_file():
        results = {}
        for order in ("onboarding first", "instructions first"):
            sp = mk_tree()
            steps = [("onb", str(onboarding), ["--expected-version", "0.23.0"]), ("instr", PATCH_SCRIPT, [])]
            if order == "instructions first":
                steps.reverse()
            outs = []
            for tag, script, extra in steps:
                rc, out = run_cli(script, sp, *extra)
                outs.append((tag, rc, out.strip().splitlines()[-1] if out.strip() else ""))
            results[order] = (read_tree(sp)["bridge.py"], outs, (sp / FILES["bridge.py"]).with_name("bridge.py.orig").read_bytes())
        check("the onboarding patch and this one both apply to bridge.py, in either order", all("patched" in o[2] for r in results.values() for o in r[1]),
              str([r[1] for r in results.values()]))
        check("... and the two orders give byte-identical bridge.py", results["onboarding first"][0] == results["instructions first"][0])
        check("... with the same pristine bridge.py.orig either way", results["onboarding first"][2] == results["instructions first"][2] == PRISTINE["bridge.py"])
        text = results["onboarding first"][0].decode("utf-8")
        check("... holding both functions", "def write_agent_instructions(" in text and "_real_agy_onboarding_is_complete" in text)
    else:
        print("  SKIP  the onboarding patch is not in rootfs/bin")


# --------------------------------------------------------------------------------------------------------------------
def dependency_problems(sp: Path) -> list:
    """What would break if the host imported this tree now: every new name a module refers to must be there."""
    texts = {name: (sp / rel).read_text(encoding="utf-8") for name, rel in FILES.items()}
    problems = []
    for name, text in texts.items():
        try:
            ast.parse(text)
        except SyntaxError as exc:
            problems.append(f"{name} does not parse: {exc}")
    has_bridge = "def write_agent_instructions(" in texts["bridge.py"]
    has_orch = "def _antigravity_startup_agent_spec(" in texts["orchestration.py"]
    # (pi-native's launch imports a write_agent_instructions of its own: look for the antigravity import block)
    orch_uses_bridge = "        seed_isolated_agy_home,\n        write_agent_instructions,\n" in texts["orchestration.py"]
    rr_uses_orch = "_antigravity_ensure_build" in texts["resource_routes.py"]
    app_uses_orch = "_antigravity_resolve_spec" in texts["app.py"]
    claims = P.antigravity_row_delivers(texts["harness_plugins.py"])
    if orch_uses_bridge and not has_bridge:
        problems.append("orchestration imports write_agent_instructions but bridge.py lacks it")
    if (rr_uses_orch or app_uses_orch) and not has_orch:
        problems.append("a caller imports _antigravity_startup_agent_spec but orchestration lacks it")
    if claims and not (has_bridge and has_orch and rr_uses_orch and app_uses_orch):
        problems.append("the capability table claims delivery before every launch path has it")
    return problems


def section_patch_run():
    print("  -- the patch run: a failed write, a file in an unknown state, a planted backup")
    sp = mk_tree()
    rc, out = run_cli(PATCH_SCRIPT, sp)
    expected = read_tree(sp)
    check("a full run patches five files", rc == 0 and "patched 5 file(s)" in out, out[-200:])
    check("the order of the files it writes is bridge, orchestration, resource_routes, app, harness_plugins (the capability table last)",
          WRITE_ORDER == ["bridge.py", "orchestration.py", "resource_routes.py", "app.py", "harness_plugins.py"], str(WRITE_ORDER))
    check("the result of every file is the one the SHA-256 table of the script records", all(sha(expected[n]) == sha(PATCHED[n]) for n in FILES))
    check("a full run leaves a tree in which every new name has its definition", dependency_problems(sp) == [])
    check("a second run is a no-op", run_cli(PATCH_SCRIPT, sp)[1].strip().endswith("already patched -- no change") and read_tree(sp) == expected)

    # A write that fails part way (the disk fills up): in-process, so that the failure can be injected after N good writes.
    for written in range(0, 5):
        sp = mk_tree()
        module = load_patch()
        real_write = module.write_patched
        counter = [0]

        def flaky(target, data, info, _real=real_write, _count=counter, _good=written):
            _count[0] += 1
            if _count[0] > _good:
                raise OSError(errno.ENOSPC, "No space left on device")
            return _real(target, data, info)

        module.write_patched = flaky
        rc, out = run_inproc(module, sp)
        problems = dependency_problems(sp)
        names = [n for n in WRITE_ORDER if read_tree(sp)[n] != PRISTINE[n]]
        check(f"the disk fills up after {written} of 5 files: exit 0, \"stopped part way\", exactly those {written} written, every new name still defined",
              rc == 0 and "stopped part way" in out and names == WRITE_ORDER[:written] and problems == [], f"rc={rc} names={names} problems={problems} out={out[-250:]}")
        rc, out = run_cli(PATCH_SCRIPT, sp, "--check")
        check(f"... --check then names the {5 - written} files that are left", f"({5 - written} of 5 files" in out, out[-200:])
        rc, out = run_cli(PATCH_SCRIPT, sp)
        check("... and the next run finishes the job, byte for byte like an uninterrupted one", rc == 0 and read_tree(sp) == expected, out[-200:])
        if written == 2:
            sp2 = mk_tree()
            module = load_patch()
            counter[0] = 0
            module.write_patched = flaky
            rc2, out2 = run_inproc(module, sp2, "--strict")
            check("... under --strict a part-way stop is a failure for the build", rc2 != 0 and "stopped part way" in out2, f"rc={rc2}")

    # A file in a state the patch does not know stops it before the first write, whichever file it is.
    for name in ("orchestration.py", "resource_routes.py", "app.py", "harness_plugins.py"):
        sp = mk_tree(overrides={name: PRISTINE[name] + b"\n# a local edit\n"})
        before = read_tree(sp)
        rc, out = run_cli(PATCH_SCRIPT, sp)
        check(f"{name} edited by hand: nothing is written to any of the five files, no .orig is made", rc == 0 and read_tree(sp) == before
              and not list(sp.rglob("*.orig")) and "not patched" in out, out[-250:])
    sp = mk_tree(overrides={"bridge.py": PRISTINE["bridge.py"] + b"\n# a local edit\n"})
    rc, out = run_cli(PATCH_SCRIPT, sp)
    check("bridge.py with a local edit that leaves the anchor alone is patched around it (it is anchor-based), without a bridge.py.orig",
          rc == 0 and "def write_agent_instructions(" in (sp / FILES["bridge.py"]).read_text(encoding="utf-8")
          and not (sp / FILES["bridge.py"]).with_name("bridge.py.orig").exists()
          and all((sp / FILES[n]).with_name(os.path.basename(FILES[n]) + ".orig").exists() for n in FILES if n != "bridge.py"), out[-250:])

    # bridge.py in states the anchor patch must not touch.
    def with_bridge(modify):
        return mk_tree(overrides={"bridge.py": modify(PRISTINE["bridge.py"].decode("utf-8"))})

    cases = [
        ("bridge.py already has a different write_agent_instructions (upstream's, or somebody's)",
         lambda t: t.replace("\n\n\ndef write_mcp_bridge_config(", "\n\n\ndef write_agent_instructions(bridge_dir, instructions):\n    return None\n\n\ndef write_mcp_bridge_config(", 1),
         "already has its own write_agent_instructions"),
        ("bridge.py without `import tempfile`", lambda t: t.replace("import tempfile\n", "", 1), "does not have tempfile"),
        ("bridge.py without the write_mcp_bridge_config anchor", lambda t: t.replace("def write_mcp_bridge_config(", "def write_mcp_bridge_cfg(", 1), "anchor"),
        ("bridge.py that does not parse", lambda t: t + "\ndef broken(:\n", "not patched"),
    ]
    for label, modify, message in cases:
        sp = with_bridge(modify)
        before = read_tree(sp)
        rc, out = run_cli(PATCH_SCRIPT, sp)
        check(f"{label}: nothing is written to any file (exit 0, says {message!r})", rc == 0 and read_tree(sp) == before and message in out
              and not list(sp.rglob("*.orig")), out[-250:])
    hp = PRISTINE["harness_plugins.py"].decode("utf-8").replace(P.HARNESS_PLUGINS_EDITS[0][0], P.HARNESS_PLUGINS_EDITS[0][1], 1)
    sp = mk_tree(overrides={"harness_plugins.py": hp + "\n# a later release's own change\n"})
    before = read_tree(sp)
    rc, out = run_cli(PATCH_SCRIPT, sp, "--strict")
    check("a harness table that already says antigravity-native delivers (0.24.0 or later): the patch steps aside, writes nothing, exit 0 even with --strict",
          rc == 0 and read_tree(sp) == before and "already marks antigravity-native as delivering" in out, f"rc={rc} {out[-250:]}")

    # A planted .orig for the LAST file stops everything before the first write.
    sp = mk_tree()
    before = read_tree(sp)
    outside = tmpdir("outside") / "target"
    (sp / FILES["harness_plugins.py"]).with_name("harness_plugins.py.orig").symlink_to(outside)
    rc, out = run_cli(PATCH_SCRIPT, sp)
    check("a symlink planted at harness_plugins.py.orig (the LAST file): refused before ANY file is written, nothing created at its target",
          rc == 0 and read_tree(sp) == before and not outside.exists() and "not a regular file" in out, out[-250:])
    check("... no .orig was made for the files that come first", sorted(p.name for p in sp.rglob("*.orig")) == ["harness_plugins.py.orig"])
    sp = mk_tree()
    for name in FILES:
        (sp / FILES[name]).with_name(os.path.basename(FILES[name]) + ".orig").write_text(f"an older backup of {name}\n")
    rc, out = run_cli(PATCH_SCRIPT, sp)
    check("existing regular .orig files are kept as they are, and the patch is applied", rc == 0 and read_tree(sp) == expected
          and all((sp / FILES[n]).with_name(os.path.basename(FILES[n]) + ".orig").read_text() == f"an older backup of {n}\n" for n in FILES), out[-250:])

    # A symlinked file.
    sp = mk_tree()
    target = sp / FILES["resource_routes.py"]
    keep = tmpdir("keep") / "resource_routes.py"
    shutil.move(str(target), str(keep))
    target.symlink_to(keep)
    before = read_tree_safe(sp)
    rc, out = run_cli(PATCH_SCRIPT, sp)
    check("a symlinked resource_routes.py: refused, nothing written through it, nothing else written",
          rc == 0 and "is a symlink" in out and keep.read_bytes() == PRISTINE["resource_routes.py"] and read_tree_safe(sp) == before, out[-250:])

    # Space: not enough free room is a refusal before the first write.
    import collections
    usage = collections.namedtuple("usage", "total used free")
    sp = mk_tree()
    before = read_tree(sp)
    module = load_patch()
    real_usage = shutil.disk_usage
    shutil.disk_usage = lambda directory: usage(10 ** 9, 10 ** 9 - 1000, 1000)
    try:
        rc, out = run_inproc(module, sp)
    finally:
        shutil.disk_usage = real_usage
    check("not enough free space: refused before the first write, nothing changed", rc == 0 and read_tree(sp) == before and "nothing written" in out
          and not list(sp.rglob("*.orig")), out[-250:])

    sp = mk_tree(version="0.24.0")
    before = read_tree(sp)
    rc, out = run_cli(PATCH_SCRIPT, sp)
    check("omnigent 0.24.0 (where upstream delivers the instructions itself): skipped by the version gate, nothing written", rc == 0 and "SKIPPING" in out and read_tree(sp) == before)
    check("... and --strict fails", run_cli(PATCH_SCRIPT, sp, "--strict")[0] != 0)


def read_tree_safe(sp: Path) -> dict:
    out = {}
    for name, rel in FILES.items():
        path = sp / rel
        out[name] = ("link", os.readlink(path)) if path.is_symlink() else path.read_bytes()
    return out


# --------------------------------------------------------------------------------------------------------------------
def section_overlay():
    print("  -- the patched files next to the REAL omnigent 0.23.0: imports, and the real prepare/clear/seed/write sequence")
    assert REAL_SP is not None
    overlay = tmpdir("overlay")
    replaced = {Path(rel).relative_to("omnigent") for rel in FILES.values()}
    needed_dirs = {Path()} | {parent for rel in replaced for parent in rel.parents}

    def mirror(src: Path, dst: Path, rel_dir: Path):
        dst.mkdir(parents=True, exist_ok=True)
        for entry in sorted(src.iterdir()):
            rel = rel_dir / entry.name
            if rel in replaced:
                shutil.copy2(PATCHED_SP / "omnigent" / rel, dst / entry.name)
            elif entry.is_dir() and rel in needed_dirs:
                mirror(entry, dst / entry.name, rel)
            else:
                (dst / entry.name).symlink_to(entry)

    mirror(REAL_SP / "omnigent", overlay / "omnigent", Path())
    home = tmpdir("overlay-home")
    os.environ["HOME"] = str(home)
    sys.path.insert(0, str(overlay))
    import importlib
    import inspect

    bridge = importlib.import_module("omnigent.harnesses.antigravity_native.bridge")
    orch = importlib.import_module("omnigent.runner.native.orchestration")
    resource_routes = importlib.import_module("omnigent.runner.resource_routes")
    app = importlib.import_module("omnigent.runner.app")
    plugins = importlib.import_module("omnigent.harness_plugins")
    modules = (bridge, orch, resource_routes, app, plugins)
    check("the five patched files import next to the real omnigent, from the overlay",
          all(Path(m.__file__).resolve().is_relative_to(overlay.resolve()) for m in modules))
    caps = plugins.harness_capabilities()["antigravity-native"]
    check("the capability table says antigravity-native: agent-startup-additive", caps.instruction_delivery.value == "agent-startup-additive", str(caps.instruction_delivery))
    check("the other native harnesses' deliveries are as they were",
          plugins.harness_capabilities()["cursor-native"].instruction_delivery.value == "not-delivered")
    sig = inspect.signature(orch._auto_create_antigravity_terminal)
    check("_auto_create_antigravity_terminal has agent_spec=None", "agent_spec" in sig.parameters and sig.parameters["agent_spec"].default is None)

    bridge._BRIDGE_ROOT = tmpdir("bridges")
    framework = asyncio.run(orch._native_startup_instructions(None, None, "sess-1", workspace=str(home)))
    check("with no spec the composed text is the framework guidance (not empty)", bool(framework.strip()), repr(framework[:80]))
    path, before = None, None
    launches = [("first launch, spec resolved", framework + "\n\nAGENT TEXT", False),
                ("resume, spec resolved", framework + "\n\nAGENT TEXT", False),
                ("revival after a reap, spec lookup failed", framework, True)]
    for label, text, keep in launches:
        bdir = bridge.prepare_bridge_dir("bridge-abc")
        bridge.clear_bridge_state(bdir)
        bridge.write_mcp_config(bdir)
        bridge.seed_isolated_agy_home(bdir, trusted_workspace=str(home))
        before = path.read_bytes() if path is not None and path.exists() else None
        path = bridge.write_agent_instructions(bdir, text, keep_existing=keep)
        content = path.read_text(encoding="utf-8")
        if keep:
            check(f"{label}: the real clear/seed calls did not remove the rule, keep_existing kept the agent's text",
                  before is not None and content.endswith("AGENT TEXT\n") and path.read_bytes() == before)
        else:
            check(f"{label}: after the real prepare/clear/write_mcp_config/seed calls the rule is written (0600) with the agent's text",
                  content == HEADER + text + "\n" and stat.S_IMODE(path.stat().st_mode) == 0o600)
    siblings = sorted(p.name for p in path.parent.iterdir())
    check("the rules directory holds the one rule; the real seeding put mcp_config.json next to it", siblings == ["omnigent_instructions.md"]
          and (path.parent.parent / "mcp_config.json").is_file(), str(siblings))
    check("the throwaway HOME got no .gemini/config/rules from any of this", not (home / ".gemini" / "config" / "rules").exists())
    check("the rule lives under the conversation's bridge dir and nowhere else", path.resolve().is_relative_to(bridge.bridge_dir_for_bridge_id("bridge-abc").resolve()))


def guarded(section):
    """Run a section; if the test code itself raises (a patch that is broken badly enough), that is a FAIL, not a crash."""
    try:
        section()
    except Exception as exc:  # noqa: BLE001
        import traceback

        check(f"{section.__name__}: the test itself raised {type(exc).__name__}", False, traceback.format_exc(limit=4).strip().replace("\n", " | ")[-400:])


def main():
    try:
        if OVERLAY:
            guarded(section_overlay)
        else:
            for section in (section_write, section_resolvers, section_structure, section_composition, section_patch_run):
                guarded(section)
    finally:
        shutil.rmtree(TMP, ignore_errors=True)
    print(f"RESULT {passed} {failed}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
