#!/usr/bin/env python3
"""Hand an agent's instructions to Antigravity (agy) conversations on Omnigent 0.23.0.

What is missing. Omnigent 0.23.0 lists the antigravity-native harness as "instructions: not delivered":
whatever an agent's author wrote as its instructions, the framework guidance for the session and the
memory index never reach agy, and every launch logs "agent instructions not delivered ...
harness=antigravity-native". Omnigent 0.24.0 delivers them as an always-on agy "rule" (a markdown file
with `trigger: always_on`) in the conversation's isolated Gemini dir. This patch backports that to 0.23.0,
so that a host that runs 0.23.0 delivers the instructions without waiting for 0.24.0. From 0.24.0 on the
backport is not needed and not applied.

What the patch changes (five files, written in this order so that every intermediate state imports):

  * omnigent/harnesses/antigravity_native/bridge.py: `write_agent_instructions()`;
  * omnigent/runner/native/orchestration.py: `_auto_create_antigravity_terminal()` takes the agent spec,
    composes the startup text and writes the rule before agy starts; `_launch_antigravity()` passes the
    spec; `_antigravity_startup_agent_spec()` resolves it and never lets a failed lookup fail a launch;
  * omnigent/runner/resource_routes.py: the explicit terminal-ensure route resolves the spec too;
  * omnigent/runner/app.py: so does the create-session launch;
  * omnigent/harness_plugins.py: antigravity-native becomes AGENT_STARTUP_ADDITIVE, which silences the
    warning. Last, so the table never claims a delivery that is not wired.

Where it differs from 0.24.0, on purpose:

  * 0.24.0 catches only its new AgentSpecFetchError when it resolves the spec (and goes on with the
    framework guidance); 0.23.0 has no such error, so this backport catches any Exception from the lookup
    -- never BaseException, so a cancellation still propagates -- and logs the exception's type only;
  * like 0.24.0 it resolves the spec on the ensure route as well as on create-session. The ensure route is
    the path that matters after the first start: an idle reap, a runner restart and a turn that arrives
    for a reaped pane all re-create the terminal through it. A backport that only covered create-session
    (the first draft of this one did) would replace the rule with the framework guidance alone on every
    revival;
  * when the spec could not be resolved the rule is written only if there is none yet
    (`keep_existing`), so a lookup that fails on a resume cannot replace the agent's instructions with
    the framework guidance;
  * the temporary file next to the rule is a dotfile ending in `.tmp`, and one that a killed run left
    behind is removed on the next write, so a loader that reads every file of the rules directory cannot
    pick a half-written one up. Upstream's `omnigent_instructions.<random>` is not.
  * the CLI wrapper `omnigent antigravity` (harnesses/antigravity_native/main.py) is NOT covered. Hosts do
    not use it; upstream writes the rule there too. Through it the table's claim is untrue.

Where the text goes, and who can read it. One file per conversation:
<bridge dir>/agy-home/.gemini/config/rules/omnigent_instructions.md. The bridge dir is the runner's
private per-conversation directory (mode 0700, removed with the conversation); the file is 0600 and
holds the agent's instructions, the framework guidance and the memory index -- what agy is meant to be
told, and nothing from the user's files. It is not in the user's workspace and not in their real
~/.gemini, and it is not passed on a command line (argv is readable by every process of the user).
agy sends it to its model as part of the context, which is what delivering instructions means.

What it can and cannot overwrite. Only that one file. The bridge dir is derived from a SHA-256 of the
session id, so a session id cannot steer it elsewhere. Before anything is written the Gemini dir and the
rules dir are resolved and must still be inside the bridge dir: a `config` or `rules` that is a symlink to
somewhere else (the user's real ~/.gemini/config/rules, say) raises ValueError and nothing is created or
removed. A symlink AT the rule file is replaced, not followed, and a directory there raises OSError;
either way the launch goes on (the caller logs a warning with the exception's type, never the text or
a path). Other files in the rules directory are left alone. The write goes to a temporary file in the same
directory and is renamed over the old one, so agy never reads a half-written rule.

Resume and a second launch. Every terminal creation of the conversation passes through the same call,
before agy starts: the first start, a resume (`--conversation <id>`), a re-creation after an idle reap or a
runner restart. The file keeps its name, so launches replace it and nothing piles up; it always holds
the text of the latest launch, with the agent's current instructions and a fresh memory index. If the
spec cannot be resolved the existing file is kept (see keep_existing above); on the very first launch
without one the file holds the framework guidance only, and the next launch that resolves the spec
replaces it. A rule file is read by agy when it starts, so an agy that is still running keeps what it
read until its terminal is re-created.

NOT verified: that agy 1.5.25 really loads `<gemini_dir>/config/rules/*.md` under `--gemini_dir`, and what
size it accepts (its documentation names 24,000 bytes per rule; this patch enforces no limit of its own).
No agy was run for this patch -- only the files, their parsing and the write function were exercised.
Upstream wrote this channel for agy, so it is expected to work; check it before telling users it does:
give an agent instructions that contain a random word, start a conversation with it and ask the agent to
repeat the word.

Why a runtime patch: the code lives in the omnigent venv the Omnigent plugin installs and upstream
exposes no hook for it. A running host keeps the code it loaded and changing installed sources under it
makes its zygote refuse new conversations (docs/OPERATIONS-GOTCHAS.md section 24), so run this BEFORE
the host starts. Run it AFTER omnigent-agy-model-switch-patch.py, which SHA-gates runner/app.py and
changes it by line number: that patch cannot apply to the app.py this one leaves, and, run on every start,
it must know this patch's app.py results (c0cce42f... and c1ae1039...) or it reports app.py as unknown on
every later start. tests/fixtures/omnigent-0.23.0/app.py.model-switch.after-instructions.diff is its
diff for the second state.

Guards:

  * a version gate -- only omnigent 0.23.0 is patched; anything else is reported and skipped;
  * orchestration.py, resource_routes.py and harness_plugins.py are patched only when their SHA-256 is
    exactly that of the release's own file, and the result must have the recorded SHA-256. app.py is the
    release's own file or the one omnigent-agy-model-switch-patch.py produces (it changes that file
    too), each with its recorded result. bridge.py, which the onboarding and model-switch patches also
    change, gets the new function at one exact anchor, and it must parse and still define `os`,
    `tempfile`, `time`, `Path` and `agy_gemini_dir`; a bridge.py that already has a DIFFERENT
    write_agent_instructions stops the whole patch (the new call site would not fit it);
  * all or nothing at the checking stage: every file is read and every result computed and verified
    before the first byte is written, and a file in a state this patch does not know stops the whole
    patch. If a write then fails part way (disk full), the files written so far import and work, the
    table still says "not delivered" until the last file is in, and the next run finishes the job;
  * the pristine file is kept as `<name>.orig` on the first run when the file is the release's own
    (created exclusively from the bytes that were checked; a symlink in its place makes the patch refuse
    before anything is written; an existing file is kept as it is);
  * every file goes to a uniquely named temporary file in the same directory (mode copied), is flushed
    and synced and is renamed over the old one: replaced, never written in place, so a hard link into uv's
    cache is not touched. A symlinked target, or a symlink on the way to it, is refused. The disk must
    have room for the new files and their backups plus a margin, or nothing is written;
  * a scoped install (PI_AGENT_HOME) never patches an omnigent outside it. --site-packages names a
    directory directly and bypasses that guard (tests and build time only).

It never fails the service: every abnormal path logs and exits 0 (use --strict to fail a build).
"""

from __future__ import annotations

import argparse
import ast
import glob
import hashlib
import os
import shutil
import stat
import sys
import tempfile

NAME = "omnigent-agy-instructions-patch"
EXPECTED_VERSIONS = ["0.23.0"]

BRIDGE_PATH = os.path.join("omnigent", "harnesses", "antigravity_native", "bridge.py")
BRIDGE_PRISTINE_SHA256 = "44995e47f0e39b4a83249cf9ab3c99c553d1eaea9add67e381c4aa162c41bd54"
BRIDGE_ANCHOR = "\n\n\ndef write_mcp_bridge_config("
BRIDGE_FUNCTION = "write_agent_instructions"
BRIDGE_NEEDS_IMPORTS = ("os", "tempfile", "time")
BRIDGE_NEEDS_FUNCTIONS = ("agy_gemini_dir",)
BRIDGE_FUNCTION_SOURCE = r'''def write_agent_instructions(
    bridge_dir: Path,
    instructions: str | None,
    *,
    keep_existing: bool = False,
) -> Path | None:
    """Write composed startup text as a private, always-on agy rule.

    Pi Agent patch: a backport of what omnigent 0.24.0 does for ``antigravity-native``. The
    text goes to ``<bridge_dir>/agy-home/.gemini/config/rules/omnigent_instructions.md``, in the
    conversation's own isolated Gemini dir, which agy reads under ``--gemini_dir``. Nothing is
    written to the user's workspace or to their real ``~/.gemini``.

    The file is written to a private temporary file in the same directory and renamed over
    the old one, so agy never reads a half-written rule, and it is owner-only (``0600``) in a
    directory the runner made ``0700``. The write refuses to leave the isolated dir: the Gemini
    dir and the rules dir are resolved first, and a symlink that points anywhere else raises
    ``ValueError`` before anything is touched. A symlink AT the rule file is replaced, never
    followed, and a directory there raises ``OSError``. Files next to it are left alone.

    Every terminal launch of the conversation (first start, resume, re-creation after an idle
    reap) calls this again, so the file always holds the text of the latest launch. With
    ``keep_existing`` a rule file that is already there is kept as it is: callers pass it when
    the agent spec could not be resolved, so that a failed lookup cannot replace the agent's own
    instructions with the framework guidance alone.

    :param bridge_dir: Native Antigravity bridge directory.
    :param instructions: The composed startup text; ``None`` or blank removes the rule.
    :param keep_existing: Leave an existing rule file untouched.
    :returns: The rule file's path, or ``None`` when no rule is in place.
    :raises ValueError: When the rule path is not inside the isolated Gemini dir.
    :raises OSError: When the rule cannot be written.
    """
    gemini_dir = agy_gemini_dir(bridge_dir)
    path = gemini_dir / "config" / "rules" / "omnigent_instructions.md"
    try:
        contained = gemini_dir.resolve().is_relative_to(bridge_dir.resolve()) and (
            path.parent.resolve().is_relative_to(gemini_dir.resolve())
        )
    except RuntimeError:
        contained = False
    if not contained:
        raise ValueError("Antigravity startup rules must stay inside the isolated Gemini dir.")
    if keep_existing and os.path.lexists(path):
        return path
    if instructions is None or not instructions.strip():
        path.unlink(missing_ok=True)
        return None
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    # A temporary file left by a killed run must not linger next to the rule.
    for stale in path.parent.glob(".omnigent_instructions.*.tmp"):
        try:
            if time.time() - stale.stat().st_mtime > 60:
                stale.unlink()
        except OSError:
            pass
    fd, tmp_name = tempfile.mkstemp(
        prefix=".omnigent_instructions.", suffix=".tmp", dir=path.parent
    )
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write("---\ntrigger: always_on\n---\n\n")
            handle.write(instructions)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp_name, path)
    finally:
        Path(tmp_name).unlink(missing_ok=True)
    return path
'''

# The edits are the same for both states runner/app.py can be in, and they do not overlap the model-switch
# patch's, so the two patches give the same bytes in either order (the table below records both results).
ORCHESTRATION_EDITS = [
    (
        r'''    ensure_comment_relay: _EnsureCommentRelay | None = None,
) -> SessionResourceView:
    """
    Auto-create the native Antigravity (agy) terminal for a session.
''',
        r'''    ensure_comment_relay: _EnsureCommentRelay | None = None,
    agent_spec: AgentSpec | ResolvedSpec | None = None,
) -> SessionResourceView:
    """
    Auto-create the native Antigravity (agy) terminal for a session.
''',
    ),
    (
        r'''        (the ``_run_turn_bg`` first-turn fallback re-ensures it).
    :returns: The created terminal resource view.
    :raises RuntimeError: If the session snapshot or required runner env is
        unavailable.
    """
    from omnigent.harnesses.antigravity_native.bridge import (
        ANTIGRAVITY_NATIVE_BRIDGE_ID_LABEL_KEY,
''',
        r'''        (the ``_run_turn_bg`` first-turn fallback re-ensures it).
    :param agent_spec: The session's resolved agent spec, when the caller resolved one. Its
        authored instructions, the framework guidance and the memory index are written as an
        always-on agy rule in the isolated Gemini dir before launch (Pi Agent patch, a backport
        of omnigent 0.24.0). ``None`` (not resolved, or the lookup failed) writes the framework
        guidance only, and never replaces a rule file that is already there.
    :returns: The created terminal resource view.
    :raises RuntimeError: If the session snapshot or required runner env is
        unavailable.
    """
    from omnigent.harnesses.antigravity_native.bridge import (
        ANTIGRAVITY_NATIVE_BRIDGE_ID_LABEL_KEY,
''',
    ),
    (
        r'''        seed_isolated_agy_home,
        write_bridge_state,
        write_mcp_config,
        write_tmux_target,
    )
    from omnigent.harnesses.antigravity_native.launch import build_agy_launch''',
        r'''        seed_isolated_agy_home,
        write_agent_instructions,
        write_bridge_state,
        write_mcp_config,
        write_tmux_target,
    )
    from omnigent.harnesses.antigravity_native.launch import build_agy_launch''',
    ),
    (
        r'''            trusted_workspace=workspace,
        ),
    }
    # agy's periodic feedback survey shares its "esc to cancel" footer with the''',
        r'''            trusted_workspace=workspace,
        ),
    }
    # Pi Agent patch (backport of omnigent 0.24.0): hand the agent's instructions to agy as an
    # always-on rule in the isolated Gemini dir, before agy starts. Every launch of the session
    # comes through here (first start, resume, re-creation after an idle reap) and rewrites the
    # file. A spec that could not be resolved never replaces a rule file that is already there.
    startup_instructions = await _native_startup_instructions(
        agent_spec, server_client, session_id, workspace=workspace
    )
    try:
        await asyncio.to_thread(
            write_agent_instructions,
            bridge_dir,
            startup_instructions,
            keep_existing=agent_spec is None,
        )
    except (OSError, ValueError) as error:
        _logger.warning(
            "Could not write Antigravity startup instructions (%s); terminal launch will continue",
            type(error).__name__,
            extra={"session_id": session_id},
        )
    # agy's periodic feedback survey shares its "esc to cancel" footer with the''',
    ),
    (
        r'''        server_client=ctx.server_client,
        ensure_comment_relay=ctx.ensure_comment_relay,
    )


async def _launch_claude(''',
        r'''        server_client=ctx.server_client,
        ensure_comment_relay=ctx.ensure_comment_relay,
        agent_spec=ctx.agent_spec,
    )


async def _launch_claude(''',
    ),
    (
        "\n\n\nasync def _native_startup_instructions(",
        r'''


async def _antigravity_startup_agent_spec(
    session_id: str,
    resolve: Callable[[str], Awaitable[AgentSpec | None]],
) -> AgentSpec | None:
    """Resolve the agent spec for Antigravity's startup rule; a failure never fails the launch.

    Pi Agent patch (backport of omnigent 0.24.0, which only swallows its own
    ``AgentSpecFetchError``). 0.23.0 has no such error: its resolvers raise ``RuntimeError`` or
    an httpx error when the server cannot be reached, and a launch must not depend on the
    optional rule, so any failure falls back to the framework guidance alone.

    :param session_id: The session being launched.
    :param resolve: Async callable returning the session's agent spec.
    :returns: The spec, or ``None`` when it could not be resolved.
    """
    try:
        return await resolve(session_id)
    except Exception as error:
        _logger.warning(
            "Could not fetch Antigravity startup instructions (%s); preparing framework "
            "guidance: session=%s",
            type(error).__name__,
            session_id,
            extra={"session_id": session_id},
        )
        return None


async def _native_startup_instructions(''',
    ),
]

RESOURCE_ROUTES_EDITS = [
    (
        r'''            elif terminal_name == "antigravity":
                _ensure_is_owned = _is_runner_owned_antigravity_terminal
                _ensure_conflict = (
                    "Existing antigravity terminal is not a runner-owned agy TUI "
                    "and could not be closed."
                )
''',
        r'''            elif terminal_name == "antigravity":

                async def _antigravity_ensure_build(
                    ctx: NativeLaunchContext,
                ) -> NativeLaunchContext:
                    # Pi Agent patch (backport of omnigent 0.24.0): re-creating the terminal (idle
                    # reap, runner restart, a turn for a reaped pane) rewrites the agy rule, so
                    # the spec must be resolved here too, or every revival would replace the
                    # agent's instructions with the framework guidance alone.
                    from omnigent.runner.native.orchestration import (
                        _antigravity_startup_agent_spec,
                    )

                    return dataclasses.replace(
                        ctx,
                        agent_spec=await _antigravity_startup_agent_spec(
                            session_id, _resolve_session_agent_spec_or_none
                        ),
                    )

                _ensure_build = _antigravity_ensure_build
                _ensure_is_owned = _is_runner_owned_antigravity_terminal
                _ensure_conflict = (
                    "Existing antigravity terminal is not a runner-owned agy TUI "
                    "and could not be closed."
                )
''',
    ),
]

APP_EDITS = [
    (
        '                _launch_pre = _antigravity_pre_launch\n\n            elif harness_name == "pi-native":',
        r'''                _launch_pre = _antigravity_pre_launch

                async def _antigravity_resolve_spec():
                    # Pi Agent patch (backport of omnigent 0.24.0): the spec carries the agent's
                    # instructions, which the launch writes as an always-on agy rule. A lookup
                    # failure must not stop the terminal, so it falls back to framework guidance.
                    from omnigent.runner.native.orchestration import (
                        _antigravity_startup_agent_spec,
                    )

                    return await _antigravity_startup_agent_spec(
                        session_id, _resolve_session_agent_spec_or_none
                    )

                _launch_resolve_spec = _antigravity_resolve_spec

            elif harness_name == "pi-native":''',
    ),
]

HARNESS_PLUGINS_EDITS = [
    (
        '        shell_tool_name="run_command",\n'
        "        shell_tool_prompt=_SHELL_PROMPT,\n"
        "        instruction_delivery=_ID.NOT_DELIVERED,\n",
        '        shell_tool_name="run_command",\n'
        "        shell_tool_prompt=_SHELL_PROMPT,\n"
        "        instruction_delivery=_ID.AGENT_STARTUP_ADDITIVE,\n",
    ),
]
# What the antigravity-native row says once 0.24.0 (or this patch) has been applied.
HARNESS_PLUGINS_ROW_START = '"antigravity-native": _C('
HARNESS_PLUGINS_ROW_END = "\n    ),\n"
HARNESS_PLUGINS_DELIVERED = "instruction_delivery=_ID.AGENT_STARTUP_ADDITIVE"

# Written in this order: every prefix of it imports and works (the table is last). Each entry is
# (relative path, {SHA-256 the file may have -> SHA-256 it has afterwards}, edits). The first key is the
# release's own file; the other is that file as omnigent-agy-model-switch-patch.py leaves it.
GATED = [
    (
        os.path.join("omnigent", "runner", "native", "orchestration.py"),
        {"78d3ac516469b04e06921fee96123d87f824dcdf5f7cbdcf4a7ad30a32580c6c":
         "bd73a6d928bd14a27e89121915c01f79f427710c9fe1cf8d9055d9f855171ead"},
        ORCHESTRATION_EDITS,
    ),
    (
        os.path.join("omnigent", "runner", "resource_routes.py"),
        {"f547c713bf8c9f41847055e61405bfee7856f8fd3fcf748b5615c87603e65763":
         "f8def5a1d77c957e3ee2b7fb2e631129ebe1b0026b0ec34323ed410c6cc5d5be"},
        RESOURCE_ROUTES_EDITS,
    ),
    (
        os.path.join("omnigent", "runner", "app.py"),
        {"17ee2990872e90ddcab355899018aacc20a0a23b7cf85d6382638ac9d9148871":
         "c0cce42f5c1af54f787818c6892d63c7c186086ce846507da798cd798bcfadc9",
         "4691e67fc7f54be559b5bb5bc5c6fb731034010fd8fe9b53bb237ef33fb6ac49":
         "c1ae1039ae368640de13bc8f949c0bdce4a7a32530d43dacb08691d63fbc1690"},
        APP_EDITS,
    ),
    (
        os.path.join("omnigent", "harness_plugins.py"),
        {"55599f9b61ff057eff7379e1411da56fb29f1d6aa87ff58f120ef81861e661b4":
         "162208ab1802c363f94c0e7adbe411536d3589e0f7d32ef1ef215aaf3d239f7b"},
        HARNESS_PLUGINS_EDITS,
    ),
]
HARNESS_PLUGINS_PATH = os.path.join("omnigent", "harness_plugins.py")

# Roots to search when --tool-dir is not given: the uv tool install and the native installer's bundled copy.
DEFAULT_ROOTS = (
    os.path.expanduser("~/.local/share/uv/tools/omnigent"),
    os.path.expanduser("~/.local/share/pi-agent/data/omnigent-plugin/uv/tools/omnigent"),
)

# Room to leave on the disk besides the new files and their backups.
FREE_SPACE_MARGIN = 4 * 1024 * 1024


class Refuse(Exception):
    """Something about the install makes writing unsafe; the message says what."""


class StepAside(Exception):
    """This omnigent already does what the patch is for; nothing to do and nothing wrong."""


class Change:
    """One file to write: where, what it is now, what it becomes, and whether the old bytes are pristine."""

    def __init__(self, relative: str, target: str, raw: bytes, info: os.stat_result, new: bytes, pristine: bool):
        self.relative = relative
        self.target = target
        self.raw = raw
        self.info = info
        self.new = new
        self.pristine = pristine


def log(msg: str) -> None:
    print(f"[{NAME}] {msg}", flush=True)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def find_site_packages(root: str) -> str | None:
    """Return omnigent's site-packages, whichever CPython built the env."""
    hits = sorted(glob.glob(os.path.join(root, "lib", "python3*", "site-packages")))
    for hit in reversed(hits):
        if glob.glob(os.path.join(hit, "omnigent-*.dist-info")):
            return hit
    return hits[-1] if hits else None


def installed_versions(site_packages: str) -> set[str]:
    """Every omnigent version the dist-info directories in site-packages name (METADATA first, else the directory name)."""
    found: set[str] = set()
    for info_dir in glob.glob(os.path.join(site_packages, "omnigent-*.dist-info")):
        version = None
        try:
            with open(os.path.join(info_dir, "METADATA"), encoding="utf-8", errors="replace") as handle:
                for line in handle:
                    if line.startswith("Version:"):
                        version = line.split(":", 1)[1].strip()
                        break
        except OSError:
            pass
        found.add(version or os.path.basename(info_dir)[len("omnigent-") : -len(".dist-info")])
    return found


def read_regular(site_packages: str, relative: str) -> tuple[str, bytes, os.stat_result]:
    """Read a file below site-packages; a symlink on the way, or a file that is not regular, is refused."""
    probe = site_packages
    info = None
    for part in relative.split(os.sep):
        probe = os.path.join(probe, part)
        try:
            info = os.lstat(probe)
        except FileNotFoundError:
            raise Refuse(f"{relative} not found under {site_packages}") from None
        if stat.S_ISLNK(info.st_mode):
            raise Refuse(f"{probe} is a symlink -- refusing to patch through it")
    if info is None or not stat.S_ISREG(info.st_mode):
        raise Refuse(f"{probe} is not a regular file")
    with open(probe, "rb") as handle:
        return probe, handle.read(), info


def apply_edits(source: str, edits: list[tuple[str, str]], relative: str) -> str:
    out = source
    for number, (old, new) in enumerate(edits, start=1):
        if out.count(old) != 1:
            raise Refuse(f"{relative}: edit {number} does not match exactly once -- not the 0.23.0 file")
        out = out.replace(old, new, 1)
    return out


def function_source(source: str, name: str) -> str | None:
    """Source of the module-level function ``name``; None when absent, '<duplicate>' when defined twice."""
    tree = ast.parse(source)
    found = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == name]
    if len(found) != 1:
        return None if not found else "<duplicate>"
    lines = source.splitlines(keepends=True)
    return "".join(lines[found[0].lineno - 1 : found[0].end_lineno])


def antigravity_row_delivers(text: str) -> bool:
    """Whether the antigravity-native row of the harness table already says the instructions are delivered."""
    start = text.find(HARNESS_PLUGINS_ROW_START)
    if start < 0:
        return False
    end = text.find(HARNESS_PLUGINS_ROW_END, start)
    return HARNESS_PLUGINS_DELIVERED in text[start : end if end > 0 else len(text)]


def plan_bridge(text: str) -> str | None:
    """Return bridge.py with write_agent_instructions added, or None when it is there already."""
    present = function_source(text, BRIDGE_FUNCTION)
    if present is not None:
        if present == BRIDGE_FUNCTION_SOURCE:
            return None
        raise StepAside(
            f"{BRIDGE_PATH} already has its own {BRIDGE_FUNCTION}() -- this omnigent delivers instructions "
            f"itself (0.24.0 or later) or was changed by hand; the patch is not applied"
        )
    tree = ast.parse(text)
    imported: set[str] = set()
    for node in tree.body:
        if isinstance(node, ast.Import):
            imported.update(alias.asname or alias.name.split(".")[0] for alias in node.names)
        elif isinstance(node, ast.ImportFrom):
            imported.update(alias.asname or alias.name for alias in node.names)
    missing = [name for name in (*BRIDGE_NEEDS_IMPORTS, "Path") if name not in imported]
    defined = {n.name for n in tree.body if isinstance(n, ast.FunctionDef)}
    missing += [name for name in BRIDGE_NEEDS_FUNCTIONS if name not in defined]
    if missing:
        raise Refuse(f"{BRIDGE_PATH} does not have {', '.join(missing)} -- not the 0.23.0 file")
    if text.count(BRIDGE_ANCHOR) != 1:
        raise Refuse(f"{BRIDGE_PATH}: the anchor `def write_mcp_bridge_config(` is not there exactly once")
    patched = text.replace(BRIDGE_ANCHOR, "\n\n\n" + BRIDGE_FUNCTION_SOURCE.rstrip("\n") + BRIDGE_ANCHOR, 1)
    if function_source(patched, BRIDGE_FUNCTION) != BRIDGE_FUNCTION_SOURCE:
        raise Refuse(f"{BRIDGE_PATH}: the inserted function does not read back")
    ast.parse(patched)
    return patched


def plan(site_packages: str) -> list[Change]:
    """Read every file, compute and verify every result, and return what has to be written, in write order."""
    changes: list[Change] = []

    # 0.24.0 and later deliver the instructions themselves. Say so first, whatever else differs in their files.
    hp_table = next(table for relative, table, _edits in GATED if relative == HARNESS_PLUGINS_PATH)
    _target, hp_raw, _info = read_regular(site_packages, HARNESS_PLUGINS_PATH)
    if sha256(hp_raw) not in hp_table and sha256(hp_raw) not in hp_table.values() and antigravity_row_delivers(hp_raw.decode("utf-8", "replace")):
        raise StepAside(
            f"{HARNESS_PLUGINS_PATH} already marks antigravity-native as delivering instructions -- this omnigent "
            f"does it itself (0.24.0 or later) or was changed by hand; the patch is not applied"
        )

    target, raw, info = read_regular(site_packages, BRIDGE_PATH)
    patched = plan_bridge(raw.decode("utf-8"))
    if patched is not None:
        changes.append(Change(BRIDGE_PATH, target, raw, info, patched.encode("utf-8"),
                              sha256(raw) == BRIDGE_PRISTINE_SHA256))

    for relative, table, edits in GATED:
        target, raw, info = read_regular(site_packages, relative)
        digest = sha256(raw)
        if digest in table.values():
            continue
        if digest not in table:
            raise Refuse(
                f"{relative} is neither the 0.23.0 original, a state this patch knows, nor this patch's result "
                f"(SHA-256 {digest[:12]}...) -- nothing written"
            )
        patched_text = apply_edits(raw.decode("utf-8"), edits, relative)
        patched_bytes = patched_text.encode("utf-8")
        if sha256(patched_bytes) != table[digest]:
            raise Refuse(f"{relative}: the patched text does not have the recorded SHA-256 -- nothing written")
        ast.parse(patched_text, filename=target)
        changes.append(Change(relative, target, raw, info, patched_bytes, digest == next(iter(table))))
    return changes


def fsync_directory(directory: str) -> None:
    """Make the rename durable where the platform lets a directory be synced; never an error."""
    try:
        fd = os.open(directory, os.O_RDONLY)
    except OSError:
        return
    try:
        os.fsync(fd)
    except OSError:
        pass
    finally:
        os.close(fd)


def check_backup_slot(backup: str) -> bool:
    """Whether ``backup`` still has to be created. Refuses a name that is there but is not a plain file."""
    try:
        existing = os.lstat(backup)
    except FileNotFoundError:
        return True
    if not stat.S_ISREG(existing.st_mode):
        raise Refuse(f"{backup} is there but is not a regular file -- refusing to patch without a real backup")
    return False


def keep_pristine(backup: str, raw: bytes, info: os.stat_result) -> bool:
    """Create ``backup`` from the bytes that were checked, unless it is already there.

    Returns True when it was created. The create is exclusive (O_EXCL) and never follows a name somebody
    planted: a symlink at ``backup``, dangling or not, makes the patch refuse. A partial copy is removed.
    """
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(backup, flags, 0o600)
    except FileExistsError:
        try:
            plain = stat.S_ISREG(os.lstat(backup).st_mode)
        except OSError:
            plain = True  # gone again in the meantime: somebody else made it, which is all we wanted
        if not plain:
            raise Refuse(f"{backup} is there but is not a regular file -- refusing to patch without a real backup")
        return False
    done = False
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(raw)
            handle.flush()
            os.fchmod(handle.fileno(), stat.S_IMODE(info.st_mode))
            try:
                os.fsync(handle.fileno())
            except OSError:
                pass
        os.utime(backup, ns=(info.st_atime_ns, info.st_mtime_ns))
        done = True
    finally:
        if not done:
            try:
                os.unlink(backup)
            except OSError:
                pass
    return True


def write_patched(target: str, data: bytes, info: os.stat_result) -> None:
    """Replace ``target`` with ``data`` atomically, through a uniquely named file in the same directory."""
    directory = os.path.dirname(target)
    fd, tmp = tempfile.mkstemp(prefix="." + os.path.basename(target) + ".", suffix=".patch-tmp", dir=directory)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
            handle.flush()
            os.fchmod(handle.fileno(), stat.S_IMODE(info.st_mode))
            try:
                os.fsync(handle.fileno())
            except OSError:
                pass
        os.replace(tmp, target)
        tmp = ""
    finally:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass
    fsync_directory(directory)


def preflight(changes: list[Change]) -> dict[str, bool]:
    """Check everything that can be checked before the first write; returns {target: backup still to make}."""
    backups: dict[str, bool] = {}
    needed = FREE_SPACE_MARGIN
    for change in changes:
        directory = os.path.dirname(change.target)
        if not os.access(directory, os.W_OK):
            raise OSError(f"{directory} is not writable")
        needed += len(change.new)
        if change.pristine:
            backups[change.target] = check_backup_slot(change.target + ".orig")
            if backups[change.target]:
                needed += len(change.raw)
    try:
        free = shutil.disk_usage(os.path.dirname(changes[0].target)).free
    except OSError:
        free = None
    if free is not None and free < needed:
        raise Refuse(f"only {free // 1024} KiB free, {needed // 1024} KiB needed -- nothing written")
    return backups


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tool-dir", "--root", action="append", default=[], dest="tool_dir",
                        help="omnigent venv root; repeatable. Defaults are searched when omitted or unmatched.")
    parser.add_argument("--site-packages",
                        help="patch the omnigent in this site-packages directly (tests, build time); "
                             "this bypasses the PI_AGENT_HOME scope guard")
    parser.add_argument("--expected-version", action="append", default=[],
                        help="only patch these omnigent versions; anything else is reported and skipped")
    parser.add_argument("--check", action="store_true", help="report the state and change nothing")
    parser.add_argument("--strict", action="store_true", help="exit non-zero when the patch does not apply (build time)")
    args = parser.parse_args()

    # At runtime an unapplied patch means Antigravity conversations keep running without their agent's
    # instructions, never a dead service, so every path exits 0. A build must fail loudly: --strict.
    def give_up(message: str) -> int:
        log(message)
        return 1 if args.strict else 0

    expected = args.expected_version or EXPECTED_VERSIONS

    if args.site_packages:
        site_packages = args.site_packages if os.path.isdir(args.site_packages) else None
        if site_packages is None:
            return give_up(f"{args.site_packages} is not a directory -- nothing to patch")
    else:
        roots = [*args.tool_dir, *DEFAULT_ROOTS]
        # A scoped install must never wander into the machine owner's own omnigent: DEFAULT_ROOTS includes
        # ~/.local/share/uv/tools/omnigent, which on a workstation is their live install, not ours. When
        # PI_AGENT_HOME says we are a scoped install, only roots under it are eligible.
        scope = os.environ.get("PI_AGENT_HOME")
        scope = os.path.realpath(scope) if scope else None
        site_packages = None
        for root in roots:
            candidate = find_site_packages(root)
            if not candidate:
                continue
            if scope and not os.path.realpath(candidate).startswith(scope + os.sep):
                log(f"skipping {root}: outside PI_AGENT_HOME ({scope}) -- refusing to patch another install")
                continue
            site_packages = candidate
            log(f"found omnigent under {root}")
            break
        if site_packages is None:
            return give_up(f"no omnigent install under any of {roots} -- nothing to patch")

    versions = installed_versions(site_packages)
    if len(versions) != 1:
        return give_up(
            f"cannot tell which omnigent is installed in {site_packages} (found: {sorted(versions) or 'none'}) -- SKIPPING"
        )
    version = next(iter(versions))
    if version not in expected:
        return give_up(
            f"omnigent {version} is installed but this patch was validated against {expected} -- SKIPPING. "
            f"From 0.24.0 on Omnigent delivers agent instructions to Antigravity itself. Check whether the "
            f"warning 'agent instructions not delivered ... harness=antigravity-native' still appears, then "
            f"update EXPECTED_VERSIONS and the hashes in this file."
        )

    try:
        changes = plan(site_packages)
    except StepAside as exc:
        log(str(exc))
        return 0
    except (Refuse, OSError, UnicodeDecodeError, SyntaxError) as exc:
        return give_up(f"not patched: {exc}")
    if not changes:
        log(f"omnigent {version}: already patched -- no change")
        return 0
    names = ", ".join(os.path.basename(change.relative) for change in changes)
    if args.check:
        log(f"omnigent {version}: needs the patch ({len(changes)} of {len(GATED) + 1} files: {names}) -- --check, nothing written")
        return 0

    try:
        backups = preflight(changes)
    except Refuse as exc:
        return give_up(str(exc))
    except OSError as exc:
        return give_up(f"cannot write in the omnigent install ({exc}) -- read-only or full install, nothing written")

    done: list[str] = []
    try:
        for change in changes:
            if backups.get(change.target) and keep_pristine(change.target + ".orig", change.raw, change.info):
                log(f"kept the pristine file as {os.path.basename(change.target)}.orig")
            write_patched(change.target, change.new, change.info)
            done.append(os.path.basename(change.target))
            directory = os.path.dirname(change.target)
            stem = os.path.splitext(os.path.basename(change.target))[0]
            # A stale .pyc would keep serving the old body; dropping the cache makes the new one certain.
            for cached in glob.glob(os.path.join(directory, "__pycache__", f"{stem}.*.pyc")):
                try:
                    os.unlink(cached)
                except OSError:
                    pass
    except (Refuse, OSError) as exc:
        return give_up(
            f"stopped part way at {change.relative}: {exc}. Written so far: {', '.join(done) or 'nothing'}; every "
            f"file written imports and works and the table still says 'not delivered' until the last one is in. "
            f"The next run finishes the job."
        )

    log(f"omnigent {version}: patched {len(changes)} file(s): {', '.join(done)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
