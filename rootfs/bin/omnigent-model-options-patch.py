#!/usr/bin/env python3
"""Let Omnigent's Pi model picker list the models of the gateways Pi was given.

Omnigent's "Configure Pi" dialog asks the host which models a Pi session may start with. With no
omnigent-managed provider the launched Pi runs on its own login, and upstream answers that case from
Pi's own files, in `pi_native/credentials.py` (`pi_own_login_model_options()`). What upstream reads
differs by release, and so does what this script does about it. Each release below has a recipe with
the SHA-256 of the file it applies to and of the file it must produce.

omnigent 0.16.0. Upstream reads `auth.json` INTERSECT `models-store.json`. Pi writes `models-store.json`
only for providers whose catalog it refreshes over the network, so a gateway declared in `models.json`
(LiteLLM, Ollama, vLLM: the documented way) is in neither file, and the picker comes up empty
(`MODELS_UNAVAILABLE`). The patch replaces the picker with the build this fleet has run since 0.2.x:
when the file pair gives nothing, ask the installed Pi (`pi --list-models`). That replacement is kept,
byte for byte, because hosts that have not moved to 0.23.0 yet still run it; a file that an earlier
edition of this script patched is converged to the same result, and only when the result is exactly the
recorded one.

omnigent 0.23.0. Upstream now lists, by itself, the providers that have an `auth.json` login or a
non-empty `apiKey` in `models.json` (the LiteLLM block `pi-agent-litellm` writes has one), and applies
Pi's `enabledModels` curation. The 0.16.0 replacement is NOT applied: it would be redundant, and it calls
`_global_pi_agent_dir`, which 0.23.0 renamed `global_pi_agent_dir`. What upstream still skips is a provider
that `models.json` declares with no `apiKey` and no `auth.json` login. For exactly those providers the
patch asks `pi --list-models` and adds the models the provider declares that Pi reports as available
(names from the declaration), the same set upstream lists for a provider that has an `apiKey`. The rest
is left to upstream. The added rows go through the same `enabledModels` curation, and nothing else
changes: the launch side (`pi_own_login_serves_reference`) is not touched. The ask is skipped, with no
process started, when no such provider is declared.

What that adds, plainly. Pi decides what is available (a stored login, an `apiKey`, or the environment
variable of a built-in provider). Pi 1.4.0 does not list a declared provider it cannot authenticate, and
cannot start it either ("No API key found for <provider>"), so for the usual local gateway declared
without an apiKey Pi lists nothing and the patch adds nothing: the picker does not offer a model that
cannot start. (The dummy key Pi's own documentation gives for Ollama, `"apiKey": "ollama"`, is listed by
upstream.) Rows do appear when Pi serves the declared provider some other way, e.g. a built-in provider
whose `baseUrl` models.json overrides (with its own models) and whose key is in the environment. All of
this was seen with Pi 1.4.0, offline, in a throwaway directory, on 2026-12-17. A built-in provider that
is authenticated only by an environment variable and is NOT declared in models.json is not listed on
0.23.0 either way; 0.16.0's fallback listed it.

Two details of `pi --list-models` matter. With nothing configured it prints a "No models available"
notice on STDOUT with exit code 0 instead of a table: only the rows under the `provider  model ...` header
are models. And it is given a limit, not 30 seconds: the host RPC that asks (omnigent server/routes/hosts.py,
_MODEL_OPTIONS_TIMEOUT_S) is cut off at 15, so a slower CLI should mean no extra rows, not an HTTP 504.
That limit is 12 s on 0.16.0 (the build the fleet runs, nothing runs after it) and 9 s on 0.23.0, where
upstream's `enabledModels` curation (scope_models, up to 3 s) runs after the ask. The output is never
logged: it can carry local configuration.

Why a runtime patch and not a chart value or an image layer: omnigent lives in a venv that is either
`uv tool install`-ed into $HOME (on the PVC, so no image layer can carry it) or baked at /opt/omnigent;
upstream exposes no hook for this. Applying it on every start is what keeps it from being lost, including
after `uv tool upgrade`. The host loads the module once, so it has to be on disk before the host starts.

Guards:

  * a version gate: only the releases in RECIPES. `--expected-version` can narrow that set, never widen it;
    an unknown release is reported and skipped, so a release that fixes this upstream (or moves the code)
    is left alone instead of being patched blind;
  * SHA-256 anchors: the file is patched only when it is exactly the pristine file of that release (0.16.0
    only: or one an earlier edition of this script patched), and the result must hash to the recorded
    value, or nothing is written. A file that is neither is reported with both hashes and left alone: to
    refresh it, restore it from `credentials.py.orig` (check its hash first) and run the script again;
  * the pristine file is kept as `credentials.py.orig`, created exclusively from the very bytes that were
    checked. A name that is there as a regular file with other content (left by another release) is
    replaced; a symlink or anything else makes the patch refuse rather than write through it;
  * the new file goes to a uniquely named temporary file in the same directory (mode copied), is flushed
    and synced, and is renamed over the old one: no reader or concurrent run sees a partial file, and the
    temporary file is removed on every failure path;
  * a scoped install (PI_AGENT_HOME) never patches an omnigent outside it. --site-packages names a
    directory directly and bypasses that guard (tests and build time only);
  * more than one omnigent dist-info, a symlinked module, or a read-only install: reported, nothing written.

At runtime an unapplied patch is a degraded picker, never a dead service, so every path exits 0. A build
must fail loudly instead: --strict. --check reports what would happen and writes nothing.

Adding a release: put the pristine file's SHA-256 (it must equal the wheel's RECORD entry for
omnigent/harnesses/pi_native/credentials.py), run the recipe, record the SHA-256 of the result, commit both
the release's fixture and the tests in tests/test_omnigent_model_options_patch.py. Do not add a release
that was not read and run: the version gate exists so that nothing is patched blind.

History: the 0.12.0 edition of this patch replaced `pi_native_model_options()`, which returned [] outright.
0.16.0 added `pi_own_login_model_options()` as its own fallback, so the smaller target became that
function. 0.23.0 does most of this itself; this edition keeps only what it still lacks.
"""

from __future__ import annotations

import argparse
import ast
import glob
import hashlib
import os
import stat
import sys
import tempfile
from typing import Callable, NamedTuple

MODULE_PATH = os.path.join("omnigent", "harnesses", "pi_native", "credentials.py")
PICKER = "pi_own_login_model_options"

# --------------------------------------------------------------------------------------------------
# omnigent 0.16.0: replace the picker and add the CLI fallback. Lifted from the build proven in this
# fleet. It reuses module globals (`subprocess`, `_LOGGER`, `Path`, `_global_pi_agent_dir`,
# `_read_json_object`, `_is_str_object_dict`) that upstream is free to rename between releases, which is
# exactly what the version gate and the SHA-256 anchors protect. Do not edit it: the output must stay
# byte-identical to what the fleet already runs (RECIPES["0.16.0"].patched).
# --------------------------------------------------------------------------------------------------
CANONICAL = '''\
def pi_own_login_model_options(agent_dir: Path | None = None) -> list[dict[str, object]]:
    """Enumerate the models Pi's own login can use (the unmanaged fallback).

    Upstream reads Pi's ``models-store.json`` filtered to providers with an
    ``auth.json`` entry. Pi only writes that store for providers whose catalog
    it refreshes over the network, so a compatible endpoint declared in
    ``models.json`` -- the documented way to add a gateway -- appears in
    neither file and the picker comes up empty. When the file pair yields
    nothing, ask the installed Pi CLI, which already knows.

    :param agent_dir: Pi agent dir override (tests); defaults to the host's
        own Pi agent dir.
    :returns: Picker options shaped like :func:`pi_native_model_options`,
        qualified as ``provider/model`` -- the reference form Pi's ``--model``
        resolves natively against its own providers.
    """
    root = agent_dir if agent_dir is not None else _global_pi_agent_dir()
    logged_in = set(_read_json_object(root / "auth.json"))
    options: dict[str, dict[str, object]] = {}
    for provider_id, payload in _read_json_object(root / "models-store.json").items():
        if provider_id not in logged_in or not _is_str_object_dict(payload):
            continue
        models = payload.get("models")
        for model in models if isinstance(models, list) else []:
            if not _is_str_object_dict(model):
                continue
            model_id = model.get("id")
            if not isinstance(model_id, str) or not model_id:
                continue
            qualified = f"{provider_id}/{model_id}"
            name = model.get("name")
            options[qualified] = {
                "id": qualified,
                "model": qualified,
                "displayName": name if isinstance(name, str) and name else model_id,
            }
    if not options:
        return _ambient_pi_model_options(agent_dir)
    return [options[model_id] for model_id in sorted(options)]


def _ambient_pi_model_options(agent_dir: Path | None = None) -> list[dict[str, object]]:
    """List models exposed by Pi's own configured providers, without launching one.

    Only the rows after the ``provider  model ...`` header are models. With
    nothing configured Pi prints a "No models available" notice instead of a
    table (on stdout, exit code 0), which has no header and must not become a
    model. Total by contract: a missing CLI, a failure, a timeout or output that
    is not Pi's table yields ``[]``.
    """
    import os as _os
    import re as _re

    env = None if agent_dir is None else {**_os.environ, "PI_CODING_AGENT_DIR": str(agent_dir)}
    try:
        result = subprocess.run(
            ["pi", "--list-models"],
            capture_output=True,
            text=True,
            errors="replace",
            # `pi --list-models` measures 1-5s here. The host RPC that asks is cut
            # off at 15s (omnigent server/routes/hosts.py), so stay clear of it:
            # a slow CLI then means an empty picker, not an HTTP 504.
            timeout=12,
            check=False,
            stdin=subprocess.DEVNULL,
            env=env,
        )
    except (OSError, subprocess.SubprocessError):
        _LOGGER.info("pi-native: could not run `pi --list-models` for the model picker")
        return []
    if result.returncode != 0:
        _LOGGER.info("pi-native: `pi --list-models` failed; leaving the model picker empty")
        return []

    provider_ids = _re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")
    options: dict[str, dict[str, object]] = {}
    in_table = False
    for line in result.stdout.splitlines():
        columns = line.split()
        if not in_table:
            in_table = columns[:2] == ["provider", "model"]
            continue
        # Skips blanks, a ``-----`` separator row and any trailing diagnostics.
        if len(columns) < 2 or not provider_ids.fullmatch(columns[0]):
            continue
        qualified = f"{columns[0]}/{columns[1]}"
        options[qualified] = {
            "id": qualified,
            "model": qualified,
            "displayName": columns[1],
        }
    return [options[model_id] for model_id in sorted(options)]
'''

TARGETS_016 = (PICKER, "_ambient_pi_model_options")

# --------------------------------------------------------------------------------------------------
# omnigent 0.23.0: one changed line in the picker, and the helpers it calls, inserted just before it.
# The helpers use only names that 0.23.0's credentials.py defines at module level (`os`, `subprocess`,
# `Path`, `Mapping`, `_LOGGER`, `ScopableModel`, `PI_CODING_AGENT_DIR_ENV_VAR`, `_PI_MANAGED_PROVIDER_IDS`,
# `_read_json_object`, `_is_str_object_dict`) plus two lazy imports upstream's own model_scope.py makes.
# --------------------------------------------------------------------------------------------------
OLD_LINE_023 = "    entries = _pi_own_login_models(root)"
NEW_LINE_023 = "    entries = _pi_with_keyless_declared_models(root, _pi_own_login_models(root))"
HELPER_NAMES_023 = (
    "_pi_cli_for_listing",
    "_pi_keyless_declared_providers",
    "_pi_listed_models",
    "_pi_with_keyless_declared_models",
)

HELPERS_023 = '''\
def _pi_cli_for_listing() -> str:
    """Return the Pi CLI to ask, found the way ``scope_models`` finds it (Pi Agent patch)."""
    try:
        from omnigent._platform import resolve_cli_binary
        from omnigent.harness_startup_config import resolve_harness_path

        return resolve_cli_binary(resolve_harness_path("pi-native") or "pi") or "pi"
    except Exception:
        return "pi"


def _pi_keyless_declared_providers(root: Path) -> dict[str, dict[str, str | None]]:
    """Return the ``models.json`` providers the own-login inventory skips (Pi Agent patch).

    The inventory lists a declared provider only when ``auth.json`` holds a login for it or it
    carries a non-empty ``apiKey``. A provider with neither is skipped, although Pi may still serve
    it another way (a built-in provider whose ``baseUrl`` is overridden and whose key is in the
    environment).

    :param root: Pi agent dir.
    :returns: Provider id -> ``{declared model id: declared display name or None}``.
    """
    logged_in = set(_read_json_object(root / "auth.json"))
    declared = _read_json_object(root / "models.json").get("providers")
    found: dict[str, dict[str, str | None]] = {}
    for provider_id, payload in declared.items() if _is_str_object_dict(declared) else ():
        if provider_id in _PI_MANAGED_PROVIDER_IDS or not _is_str_object_dict(payload):
            continue
        api_key = payload.get("apiKey")
        if provider_id in logged_in or (isinstance(api_key, str) and api_key):
            continue
        names: dict[str, str | None] = {}
        models = payload.get("models")
        for model in models if isinstance(models, list) else []:
            model_id = model.get("id") if _is_str_object_dict(model) else None
            if isinstance(model_id, str) and model_id:
                name = model.get("name")
                names[model_id] = name if isinstance(name, str) and name else None
        found[provider_id] = names
    return found


def _pi_listed_models(
    root: Path, providers: Mapping[str, Mapping[str, str | None]]
) -> list[tuple[str, str]]:
    """Ask ``pi --list-models`` which declared models of *providers* Pi serves (Pi Agent patch).

    Pi lists everything it can start, built-in catalogs included; only the models a provider
    declares in ``models.json`` are kept, as upstream lists only those for a provider with a key.

    Only the rows under the ``provider  model ...`` header are models: with nothing configured Pi
    prints a "No models available" notice on stdout and exits 0, which must not become a model.
    Total by contract: a missing CLI, a failure, a timeout or output that is not Pi's table yields
    ``[]``. Never log the output: it can carry local configuration.
    """
    try:
        result = subprocess.run(
            [_pi_cli_for_listing(), "--list-models"],
            capture_output=True,
            text=True,
            errors="replace",
            # The host RPC that asks is cut off at 15 s (server/routes/hosts.py), and when
            # ``enabledModels`` is set upstream's curation (``scope_models``, up to 3 s) still runs
            # after this: stay clear of both, so a slow CLI means no extra rows, not an HTTP 504.
            timeout=9,
            check=False,
            stdin=subprocess.DEVNULL,
            env={**os.environ, PI_CODING_AGENT_DIR_ENV_VAR: str(root)},
        )
    except (OSError, subprocess.SubprocessError):
        _LOGGER.info("pi-native: could not run `pi --list-models` for declared providers")
        return []
    if result.returncode != 0:
        _LOGGER.info("pi-native: `pi --list-models` failed; adding no declared providers")
        return []
    rows: list[tuple[str, str]] = []
    width = 0
    for line in result.stdout.splitlines():
        columns = line.split()
        if not width:
            width = len(columns) if columns[:2] == ["provider", "model"] else 0
        elif len(columns) == width and columns[1] in providers.get(columns[0], ()):
            rows.append((columns[0], columns[1]))
    return rows


def _pi_with_keyless_declared_models(
    root: Path, entries: list[ScopableModel]
) -> list[ScopableModel]:
    """Add what Pi serves of the declared providers the inventory skipped (Pi Agent patch).

    Pi decides what is available, so the CLI is asked instead of listing the declared models of
    keyless providers outright: a model Pi cannot authenticate would be offered and then fail to
    start. Nothing is started when no such provider is declared. Upstream's entries win on a
    duplicate reference, and the added ones go through the same ``enabledModels`` curation as
    theirs. An extra must never cost the upstream list, so any failure returns *entries* unchanged.

    :param root: Pi agent dir.
    :param entries: The inventory :func:`_pi_own_login_models` read.
    :returns: *entries*, plus the rows Pi serves for the providers it skipped.
    """
    try:
        providers = _pi_keyless_declared_providers(root)
        if not providers:
            return entries
        seen = {entry.reference for entry in entries}
        added: list[ScopableModel] = []
        for provider_id, model_id in _pi_listed_models(root, providers):
            entry = ScopableModel(
                provider=provider_id,
                model_id=model_id,
                name=providers[provider_id].get(model_id),
            )
            if entry.reference not in seen:
                seen.add(entry.reference)
                added.append(entry)
        return [*entries, *added]
    except Exception as exc:
        _LOGGER.warning("pi-native: declared-provider models skipped (%s)", type(exc).__name__)
        return entries
'''


class Refuse(Exception):
    """Something about this install or file makes patching unsafe; the message says what."""


def log(msg: str) -> None:
    print(f"[omnigent-model-options-patch] {msg}", flush=True)


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# --------------------------------------------------------------------------------------------------
# The recipes: source text of the release's module -> source text of the patched module.
# --------------------------------------------------------------------------------------------------
def _functions(source: str) -> dict[str, list[ast.FunctionDef]]:
    """Map each top-level function name to its definitions, in file order."""
    try:
        tree = ast.parse(source)
    except SyntaxError as exc:
        raise Refuse(f"does not parse ({exc.msg})") from None
    found: dict[str, list[ast.FunctionDef]] = {}
    for node in tree.body:
        if isinstance(node, ast.FunctionDef):
            found.setdefault(node.name, []).append(node)
    return found


def build_016(source: str) -> str:
    """Replace the picker, and drop the ambient helper if an earlier edition left it, with CANONICAL."""
    functions = _functions(source)
    spans = []
    for name in TARGETS_016:
        nodes = functions.get(name, [])
        if len(nodes) > 1 or (name == PICKER and not nodes):
            raise Refuse(f"{name}() is {'defined twice' if nodes else 'gone from this build'}")
        spans += [(node.lineno, node.end_lineno or node.lineno, name) for node in nodes]
    lines = source.splitlines()
    # Bottom-up, so an edit never moves the lines of one still to come.
    for start, end, name in sorted(spans, reverse=True):
        if name == PICKER:
            lines[start - 1 : end] = CANONICAL.rstrip("\n").splitlines()
        else:
            # Eat the blank lines that used to separate the helper from its neighbour.
            while start > 1 and not lines[start - 2].strip():
                start -= 1
            del lines[start - 1 : end]
    return "\n".join(lines) + "\n"


def build_023(source: str) -> str:
    """Change one line of the picker and insert the helpers it calls just before it."""
    functions = _functions(source)
    if len(functions.get(PICKER, [])) != 1 or functions[PICKER][0].decorator_list:
        raise Refuse(f"{PICKER}() is not there exactly once, or is decorated")
    picker = functions[PICKER][0]
    clash = sorted(set(HELPER_NAMES_023) & set(functions))
    if clash:
        raise Refuse(f"{', '.join(clash)} already defined -- not this edition's file")
    if source.count(OLD_LINE_023 + "\n") != 1:
        raise Refuse(f"the line `{OLD_LINE_023.strip()}` is not in the file exactly once")
    lines = source.split("\n")
    start, end = picker.lineno - 1, picker.end_lineno or picker.lineno
    body = lines[start:end]
    if body.count(OLD_LINE_023) != 1:
        raise Refuse(f"the line `{OLD_LINE_023.strip()}` is not in {PICKER}() exactly once")
    body[body.index(OLD_LINE_023)] = NEW_LINE_023
    helpers = HELPERS_023.rstrip("\n").split("\n")
    return "\n".join(lines[:start] + helpers + ["", ""] + body + lines[end:])


class Recipe(NamedTuple):
    original: str  # SHA-256 of the pristine file of the release (the wheel's RECORD entry)
    patched: str  # SHA-256 the patched file must have
    build: Callable[[str], str]
    converge: bool  # may start from a file an earlier edition of this script patched


RECIPES: dict[str, Recipe] = {
    "0.16.0": Recipe(
        original="371b3d604a26d5e1e64bb75fcc99d29b10a1c601edc596ea48ee32e6198d23c5",
        patched="4905f708ae41feb8a12714ea88d36e59a2e2b4a922aacd84ee662f1db0b5ce80",
        build=build_016,
        converge=True,
    ),
    "0.23.0": Recipe(
        original="7bb4a38dcd4885bc6fd8dce1d7f3788fda5adcb95d7f3a76850715d8b11fd450",
        patched="b202f315d3535c43f201727134fb4d8c895f3cc02a23ad3cd0d6f89d18b7a9ae",
        build=build_023,
        converge=False,
    ),
}

# Roots to search when --tool-dir is not given (or finds nothing): the baked PaaS venv, the uv tool
# install, and the native installer's bundled copy.
DEFAULT_ROOTS = (
    "/opt/omnigent/venv",
    os.path.expanduser("~/.local/share/uv/tools/omnigent"),
    os.path.expanduser("~/.local/share/pi-agent/data/omnigent-plugin/uv/tools/omnigent"),
)


def find_site_packages(root: str) -> str | None:
    """Return omnigent's site-packages, whichever CPython built the env."""
    hits = sorted(glob.glob(os.path.join(glob.escape(root), "lib", "python3.*", "site-packages")))
    return hits[-1] if hits else None


def installed_version(site_packages: str) -> str | None:
    """Return the version of the one omnigent dist-info, None when there is none."""
    names = sorted(
        name
        for name in os.listdir(site_packages)
        if name.startswith("omnigent-") and name.endswith(".dist-info")
    )
    if len(names) > 1:
        raise Refuse(f"more than one omnigent dist-info in {site_packages} ({', '.join(names)})")
    return names[0][len("omnigent-") : -len(".dist-info")] if names else None


def plan(version: str, recipe: Recipe, raw: bytes) -> tuple[bytes, bool]:
    """Return the patched bytes and whether ``raw`` was the release's pristine file.

    Raises Refuse unless the result hashes to the recorded value.
    """
    digest = sha256_hex(raw)
    pristine = digest == recipe.original
    if not pristine and not recipe.converge:
        raise Refuse(
            f"its sha256 {digest[:12]}... is neither the pristine omnigent {version} file "
            f"({recipe.original[:12]}...) nor the patched one ({recipe.patched[:12]}...)"
        )
    try:
        result = recipe.build(raw.decode("utf-8")).encode("utf-8")
    except UnicodeDecodeError:
        raise Refuse("is not UTF-8") from None
    if sha256_hex(result) != recipe.patched:
        raise Refuse(
            f"its sha256 {digest[:12]}... is not the pristine omnigent {version} file "
            f"({recipe.original[:12]}...) and the patched text would not hash to the recorded "
            f"{recipe.patched[:12]}..."
        )
    return result, pristine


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


def write_atomic(path: str, data: bytes, info: os.stat_result) -> None:
    """Replace ``path`` with ``data`` through a uniquely named file in the same directory."""
    directory = os.path.dirname(path)
    fd, tmp = tempfile.mkstemp(prefix=f".{os.path.basename(path)}.", suffix=".patch-tmp", dir=directory)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
            handle.flush()
            os.fchmod(handle.fileno(), stat.S_IMODE(info.st_mode))
            try:
                os.fsync(handle.fileno())
            except OSError:
                pass
        os.replace(tmp, path)
        tmp = ""
    finally:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass
    fsync_directory(directory)


def keep_pristine(backup: str, raw: bytes, info: os.stat_result) -> bool:
    """Create ``backup`` from the bytes that were checked, unless it is already there.

    Returns True when it was created. The create is exclusive (O_EXCL), so there is no check-then-copy
    window, and it never follows a name somebody planted: a symlink at ``backup``, dangling or not,
    makes the patch refuse. A partial copy is removed again.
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


def ensure_backup(backup: str, raw: bytes, info: os.stat_result) -> str:
    """Make ``backup`` hold the pristine ``raw``; return "created", "kept" or "replaced"."""
    if keep_pristine(backup, raw, info):
        return "created"
    with open(backup, "rb") as handle:
        same = handle.read(len(raw) + 1) == raw
    if same:
        return "kept"
    # Left by another release (an in-place upgrade does not remove it): restoring from it would put the
    # wrong module back, so it is replaced by the file that was just checked.
    write_atomic(backup, raw, info)
    return "replaced"


def drop_bytecode(target: str) -> None:
    """A stale .pyc would keep serving the old body. mtime invalidation already covers it; this makes it certain."""
    stem = os.path.splitext(os.path.basename(target))[0]
    pattern = os.path.join(glob.escape(os.path.dirname(target)), "__pycache__", f"{glob.escape(stem)}.*.pyc")
    for cached in glob.glob(pattern):
        try:
            os.unlink(cached)
        except OSError:
            pass


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument(
        "--tool-dir",
        action="append",
        default=[],
        help="omnigent venv root; repeatable. Defaults are searched when omitted or unmatched.",
    )
    parser.add_argument(
        "--site-packages",
        help="patch the omnigent in this site-packages directly (tests, build time); "
        "this bypasses the PI_AGENT_HOME scope guard",
    )
    parser.add_argument(
        "--expected-version",
        action="append",
        default=[],
        help="only patch these omnigent versions (narrows the validated set, never widens it)",
    )
    parser.add_argument("--check", action="store_true", help="report what would happen and change nothing")
    parser.add_argument(
        "--strict", action="store_true", help="exit non-zero when the patch does not apply (build time)"
    )
    args = parser.parse_args(argv)

    # At runtime an unapplied patch is a degraded picker, never a dead service, so every path exits 0. A
    # build must fail loudly instead: --strict.
    def give_up(message: str) -> int:
        log(message)
        return 1 if args.strict else 0

    expected = args.expected_version or list(RECIPES)

    if args.site_packages:
        site_packages = args.site_packages if os.path.isdir(args.site_packages) else None
        if site_packages is None:
            return give_up(f"{args.site_packages} is not a directory -- nothing to patch")
    else:
        roots = [*args.tool_dir, *DEFAULT_ROOTS]
        # A scoped install must never wander into the machine owner's omnigent. DEFAULT_ROOTS includes
        # ~/.local/share/uv/tools/omnigent, which is the right target inside the container (HOME is the
        # data volume there) and the WRONG one on a workstation, where it is the owner's own live
        # install -- their running Omnigent, not ours. When PI_AGENT_HOME says we are a scoped install,
        # only roots under it are eligible.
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

    try:
        version = installed_version(site_packages)
    except (Refuse, OSError) as exc:
        return give_up(f"{exc} -- nothing patched")
    validated = sorted(set(expected) & set(RECIPES))
    if version not in validated:
        return give_up(
            f"omnigent {version or 'unknown'} is installed but this patch was validated against {validated} -- "
            f"SKIPPING. Check whether Pi's model picker already lists your gateways in this release (upstream "
            f"may have fixed it), then add the release to RECIPES with its hashes and tests."
        )
    recipe = RECIPES[version]

    target = os.path.join(site_packages, MODULE_PATH)
    if os.path.islink(target):
        return give_up(f"{target} is a symlink (an editable or development install) -- leaving it alone")
    if not os.path.isfile(target):
        return give_up(f"{MODULE_PATH} not found under {site_packages}")
    # One read of the bytes: they are what gets checked and, unchanged, what is kept as credentials.py.orig.
    try:
        info = os.stat(target)
        with open(target, "rb") as handle:
            raw = handle.read()
    except OSError as exc:
        return give_up(f"cannot read {target}: {exc}")

    if sha256_hex(raw) == recipe.patched:
        log("already patched -- no change")
        return 0
    try:
        patched, pristine = plan(version, recipe, raw)
    except Refuse as exc:
        return give_up(f"{target}: {exc} -- leaving it alone")
    if args.check:
        what = "needs the patch" if pristine else "would be converged to the current edition"
        log(f"{target} {what} (omnigent {version}) -- --check, nothing written")
        return 0

    # A read-only install (a baked venv) has nothing to do at runtime and must not take the service down.
    backup = target + ".orig"
    try:
        if pristine:
            outcome = ensure_backup(backup, raw, info)
            if outcome == "created":
                log(f"kept the pristine file as {os.path.basename(backup)}")
            elif outcome == "replaced":
                log(f"replaced a {os.path.basename(backup)} left by another release with the pristine file")
        elif not os.path.lexists(backup):
            log(f"no {os.path.basename(backup)} kept: the file was not the pristine release")
    except Refuse as exc:
        return give_up(str(exc))
    except OSError as exc:
        return give_up(f"cannot prepare {backup} ({exc}) -- read-only install, patch it at build time")

    try:
        write_atomic(target, patched, info)
    except OSError as exc:
        return give_up(f"cannot replace {target} ({exc}) -- original left in place")
    drop_bytecode(target)

    log(f"patched {target} (omnigent {version}{'' if pristine else ', converged from an earlier edition'})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
