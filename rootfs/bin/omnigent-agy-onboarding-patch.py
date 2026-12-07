#!/usr/bin/env python3
"""Keep an unfinished agy first run from blocking Omnigent's Antigravity sessions.

What goes wrong without it. Omnigent starts every Antigravity conversation with its own isolated
Gemini dir and seeds that dir so agy's first-run wizard (colour scheme, then Terms of Service & Data
Use) does not open: nothing can answer a wizard on a host-spawned launch. Upstream seeds the onboarding
marker (`antigravity-cli/cache/onboarding.json`) from the user's REAL marker when one exists, and only
falls back to a synthetic "complete" marker when there is none.

agy writes the real marker as soon as its wizard STARTS, with every flag false, and flips the flags only
when the wizard is finished. A first run that stopped early -- a login abandoned at the colour-scheme
screen, or any non-interactive `agy` run before the first interactive one -- therefore leaves a marker
that exists, parses, and says "not onboarded". Upstream copies it, every isolated dir inherits it, agy
opens its wizard in each of them, and the turn never reaches the TUI:

    Could not deliver the turn to the agy TUI: agy did not render the pasted message in its input box

The patch changes one condition in `_seed_isolated_agy_onboarding_marker()`: the real marker is reused
only when agy itself recorded onboarding as complete (`onboardingComplete` is true). Otherwise the
synthetic marker is written, exactly as when the file is absent. It does not touch the user's own files,
and it does not answer the wizard for anyone: Terms of Service and the data-use choice (stored on the
Google account, not in a file) stay the user's to make when they run `agy` themselves.

Why a runtime patch: the code lives in the omnigent venv the Omnigent plugin installs, and upstream
exposes no hook for it. The seeding runs in a per-session process, so the patched file is picked up by
the next conversation without restarting the host. Applying it at every pi-web start keeps it from being
lost when the plugin reinstalls omnigent.

Guards, like omnigent-model-options-patch.py:

  * a version gate -- only the omnigent releases this was validated against are patched; anything else
    is reported and skipped;
  * an exact anchor -- the function and the one condition must be there in exactly that shape;
  * the pristine file is kept as `bridge.py.orig` on the first run;
  * the result must parse and must still define both functions, or the original is put back;
  * a scoped install (PI_AGENT_HOME) never patches an omnigent outside it.

It never fails the service: every abnormal path logs and exits 0 (use --strict to fail a build).
"""

from __future__ import annotations

import argparse
import ast
import glob
import os
import shutil
import sys

MODULE_PATH = os.path.join("omnigent", "harnesses", "antigravity_native", "bridge.py")
FUNCTION = "_seed_isolated_agy_onboarding_marker"
HELPER = "_real_agy_onboarding_is_complete"

# The one condition that changes, with the indentation it has inside the function's `with` block.
OLD_CONDITION = "        if real_onboarding.is_file():"
NEW_CONDITION = f"        if {HELPER}(real_onboarding):"

# Releases whose code was read (and, for 0.16.0, run) with this patch. The helper only needs the module's
# own `json`, which the function it replaces already uses.
EXPECTED_VERSIONS = ["0.16.0", "0.24.0"]

HELPER_SOURCE = '''\
def _real_agy_onboarding_is_complete(path) -> bool:
    """Pi Agent patch: whether the user's real marker may seed an isolated Gemini dir.

    agy writes this file when its first-run wizard STARTS, every flag false, and flips the flags only
    when the wizard is finished. A first run that stopped early (a login abandoned at the colour-scheme
    screen, or a non-interactive ``agy`` run before the first interactive one) leaves a marker that is
    present, valid and says "not onboarded". Copying it makes agy open its wizard in every session's
    isolated dir, and a host-spawned launch cannot answer it. Reuse the real marker only when agy itself
    recorded onboarding as complete; otherwise the caller writes the synthetic marker, exactly as when
    the file is absent. This decides which of two marker files a session starts from; it accepts no
    terms and no data-use choice for anyone.
    """
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    return isinstance(data, dict) and data.get("onboardingComplete") is True
'''

# Roots to search when --tool-dir is not given: the uv tool install and the native installer's bundled copy.
DEFAULT_ROOTS = (
    os.path.expanduser("~/.local/share/uv/tools/omnigent"),
    os.path.expanduser("~/.local/share/pi-agent/data/omnigent-plugin/uv/tools/omnigent"),
)


def log(msg: str) -> None:
    print(f"[omnigent-agy-onboarding-patch] {msg}", flush=True)


def find_site_packages(root: str) -> str | None:
    """Return omnigent's site-packages, whichever CPython built the env."""
    hits = sorted(glob.glob(os.path.join(root, "lib", "python3.*", "site-packages")))
    return hits[-1] if hits else None


def installed_version(site_packages: str) -> str | None:
    for path in glob.glob(os.path.join(site_packages, "omnigent-*.dist-info")):
        name = os.path.basename(path)
        return name[len("omnigent-") : -len(".dist-info")]
    return None


def analyse(source: str) -> tuple[str, str]:
    """Classify a module as ``("patched", "")``, ``("patchable", "")`` or ``("unexpected", reason)``."""
    try:
        tree = ast.parse(source)
    except SyntaxError as exc:
        return "unexpected", f"does not parse ({exc})"
    functions = {n.name: n for n in tree.body if isinstance(n, ast.FunctionDef)}
    imports_json = any(isinstance(n, ast.Import) and any(a.name == "json" for a in n.names) for n in tree.body)
    target = functions.get(FUNCTION)
    if target is None:
        return "unexpected", f"{FUNCTION}() is gone from this build"
    lines = source.splitlines()
    span = "\n".join(lines[target.lineno - 1 : target.end_lineno])
    if HELPER in functions:
        if f"{HELPER}(" in span and OLD_CONDITION not in span:
            return "patched", ""
        return "unexpected", f"{HELPER}() is present but {FUNCTION}() does not use it"
    if target.decorator_list:
        return "unexpected", f"{FUNCTION}() is decorated"
    if not imports_json:
        return "unexpected", "the module does not import json"
    if span.splitlines().count(OLD_CONDITION) != 1:
        return "unexpected", f"the condition `{OLD_CONDITION.strip()}` is not in {FUNCTION}() exactly once"
    return "patchable", ""


def rewrite(source: str) -> str:
    """Return the patched source. Call only when analyse() said "patchable"."""
    tree = ast.parse(source)
    target = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == FUNCTION)
    lines = source.splitlines()
    start, end = target.lineno - 1, target.end_lineno
    body = [NEW_CONDITION if line == OLD_CONDITION else line for line in lines[start:end]]
    helper = HELPER_SOURCE.rstrip("\n").splitlines()
    patched = lines[:start] + helper + ["", ""] + body + lines[end:]
    return "\n".join(patched) + ("\n" if source.endswith("\n") else "")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tool-dir", action="append", default=[],
                        help="omnigent venv root; repeatable. Defaults are searched when omitted or unmatched.")
    parser.add_argument("--site-packages", help="patch the omnigent in this site-packages directly (tests, build time)")
    parser.add_argument("--expected-version", action="append", default=[],
                        help="only patch these omnigent versions; anything else is reported and skipped")
    parser.add_argument("--check", action="store_true", help="report the state and change nothing")
    parser.add_argument("--strict", action="store_true", help="exit non-zero when the patch does not apply (build time)")
    args = parser.parse_args()

    # At runtime an unapplied patch means Antigravity conversations keep stopping at agy's wizard, never a
    # dead service, so every path exits 0. A build must fail loudly instead: --strict.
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

    version = installed_version(site_packages)
    if version not in expected:
        return give_up(
            f"omnigent {version or 'unknown'} is installed but this patch was validated against {expected} -- "
            f"SKIPPING. Check whether Antigravity conversations still stop at agy's first-run wizard, then "
            f"update EXPECTED_VERSIONS in this file."
        )

    target = os.path.join(site_packages, MODULE_PATH)
    if not os.path.isfile(target):
        return give_up(f"{MODULE_PATH} not found under {site_packages}")
    try:
        original = open(target, encoding="utf-8").read()
    except OSError as exc:
        return give_up(f"cannot read {target}: {exc}")

    state, reason = analyse(original)
    if state == "patched":
        log("already patched -- no change")
        return 0
    if state == "unexpected":
        return give_up(f"{target}: {reason} -- leaving it alone")
    if args.check:
        log(f"{target} needs the patch (omnigent {version}) -- --check, nothing written")
        return 0

    patched = rewrite(original)
    new_state, new_reason = analyse(patched)
    if new_state != "patched":
        return give_up(f"patched text rejected ({new_state}: {new_reason}) -- original left in place")

    # A read-only install (a baked venv) has nothing to do at runtime and must not take the service down.
    backup = target + ".orig"
    try:
        if not os.path.exists(backup):
            shutil.copy2(target, backup)
            log(f"kept the pristine file as {os.path.basename(backup)}")
    except OSError as exc:
        return give_up(f"cannot write beside {target} ({exc}) -- read-only install")

    tmp = target + ".patch-tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as handle:
            handle.write(patched)
        os.replace(tmp, target)
    except OSError as exc:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        return give_up(f"cannot replace {target} ({exc}) -- original left in place")

    # A stale .pyc would keep serving the old body. mtime invalidation already covers this; dropping the
    # cache makes it certain and costs one import.
    stem = os.path.splitext(os.path.basename(target))[0]
    for cached in glob.glob(os.path.join(os.path.dirname(target), "__pycache__", f"{stem}.*.pyc")):
        try:
            os.unlink(cached)
        except OSError:
            pass

    log(f"patched {target} (omnigent {version})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
