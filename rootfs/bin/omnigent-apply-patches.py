#!/usr/bin/env python3
"""Apply the kit's patches to the Omnigent the plugin installed -- one step, a fixed order.

Why one step. The kit changes Omnigent in a few places where the release lacks something (a Pi model list,
a first-run marker for Antigravity, the Antigravity model menu and port detection, an agent's instructions for
Antigravity, ...). Each change is a standalone patch file
(`omnigent-*-patch.py`). They have to be applied in the same way at three moments, so those three call this
step and nothing else knows the list of patches:

  * pi-web-start.sh, at every service start;
  * the plugin hook (omnigent-plugin-model-options-hook-patch.mjs), right after the plugin's own
    `uv tool install` of Omnigent and before anything can start a host from it;
  * the install and upgrade of the kit puts the files in place (install.sh, stage_wire); both of the above
    then do the applying -- the install itself patches nothing, because the Omnigent a host runs is the one
    the plugin installs under data/omnigent-plugin/uv/tools/omnigent.

It runs under the omnigent tool's OWN interpreter (`<tool>/bin/python omnigent-apply-patches.py --tool-dir
<tool>`), not `python3`: on a Mac without the Command Line Tools /usr/bin/python3 is an installer stub, and
this runs at every start. Standard library only.

    omnigent-apply-patches.py [--tool-dir DIR ...] [--site-packages DIR] [--expected-version V ...]
                              [--check] [--strict] [--running-host {check,ignore}] [--list]
                              [--patch-timeout SECONDS] [--total-timeout SECONDS]

The options before --running-host are handed to every patch as they are (see the contract below).
--running-host and the two timeouts are the step's own; --list prints the table and exits.

It never fails the service. A patch that is missing, fails, hangs or is skipped is reported on stdout and the
next one runs; the exit status is 0 -- except with --strict (a build: every patch must have applied, so a
missing, failing, timed out or deferred patch gives exit 1; --strict is also handed to the patches, which then
exit non-zero when they do not apply). A line of the patches' output is passed on unchanged, with their own
`[omnigent-...-patch]` prefix; the step adds `[omnigent-apply-patches]` lines only for what it did itself.

THE CONTRACT OF A PATCH

A patch is one standalone file in rootfs/bin/ (installed as $PI_AGENT_HOME/bin/<name>), written with the
Python standard library only, and run by this step as `python -I -B <file> <arguments>`. It must:

  1. Take these arguments (the step passes only those it was given):
       --tool-dir DIR        the omnigent uv-tool venv; repeatable. The patch's own DEFAULT_ROOTS are tried
                             after them, and when PI_AGENT_HOME is set only roots under it are eligible --
                             a scoped install never patches the machine owner's own Omnigent
       --site-packages DIR   patch this site-packages directly (tests, build time); bypasses that guard
       --expected-version V  repeatable; replaces the list of Omnigent versions the patch was made for
       --check               report what it would do and write NOTHING. When it WOULD write it says so with
                             the words "needs the patch" (the step relies on that wording, see host_loaded)
       --strict              exit non-zero when the patch is not applicable (build time)
  2. Be version-gated: change only releases it was written for, and say so on stdout when it skips another.
  3. Be anchored: change a file only when it is exactly the file that was read (SHA-256 or exact text), and
     parse the result, so a release that differs is left alone instead of half-patched.
  4. Be idempotent: a second run writes nothing and says "already patched".
  5. Be all or nothing: check every file before the first is written, write each one atomically (a unique
     temporary file in the same directory, then a rename: never through a hard link into uv's cache), in an
     order in which every intermediate state still imports, and keep the pristine file as `<name>.orig`.
  6. Step aside by itself once the Omnigent release has the feature (the version gate and the anchors do it).
  7. Exit 0 whenever it does not apply (other release, no Omnigent yet, refused, already patched), saying why
     in one line that starts with its own `[<file name without .py>]` prefix on stdout; non-zero only with
     --strict. It must not need a network, a login, a host, or more than a few seconds (the step stops one
     after --patch-timeout, 25 s).

HOW TO ADD THE NEXT PATCH (nothing else has to be edited, not even pi-web-start.sh or the plugin hook)

  1. Put the patch in rootfs/bin/ with the contract above, mode 0755, and give it an offline test
     (tests/<name>.sh, on fixtures of the release's own files, like tests/omnigent-agy-model-switch-patch.sh).
  2. Add one row to PATCHES below: (file name, host_loaded, has_check, what it is for). Rows run top to bottom.
     host_loaded: True when the files it changes are loaded by a running Omnigent host or runner, so a change
     under a running host does nothing until the host restarts and, worse, makes the host's runner zygote
     refuse its next fork (it fingerprints every *.py of the package: docs/OPERATIONS-GOTCHAS.md section 24).
     Such a patch is deferred while a host of this install is running and applied at the next start. A patch
     whose code runs in per-session processes (the onboarding patch) takes effect at once, without a restart:
     it is not deferred, and the zygote cost of writing it under a running host is the one section 24
     accepts. The port and instructions patches are host_loaded although their code runs in the runner: they
     change files of the runner graph that the zygote has loaded (runner/app.py, harness_plugins.py,
     resource_routes.py, runner/native/orchestration.py; rpc.py is imported by the harness processes the zygote
     forks), and both say in their own header that they are to be written before the host starts. has_check: False only for a patch that has no --check (all five have it now); the step then does not run it in
     --check mode, because it could not promise to write nothing.
  3. Add the file name to the `for f in ...` list of stage_wire in install.sh, before pi-web-rotate-preview.mjs
     (tests/omnigent-apply-patches.sh fails when a row is not installed or comes after pi-web-start.sh).
  4. Add the test to .github/workflows/deployment-ci.yml and describe the patch in docs/OMNIGENT-PATCHES.md.

THE ORDER. The fixed order is the table's: first the patches that were already there, then newer ones. Patches
that change the same file (bridge.py: the onboarding, model-switch and instructions patches; runner/app.py: the
model-switch and instructions patches) are written so that they give the same bytes in any order, and
tests/omnigent-patch-composition.sh pins that on the complete 0.23.0 files, so the order is not load-bearing for
the result. It still matters for what is said: the instructions patch comes after the model-switch patch because
it replaces the capability table last and because the model-switch patch is the one that has to know the app.py
that the instructions patch leaves (it is run on every start, and a file in a state it does not know is
reported at every start). A patch that depends on another one must be listed after it.

A RUNNING HOST. For a host_loaded patch the step first looks for processes, other than itself, that run
something from the Omnigent being patched (the interpreter or the script of the process is inside the tool
dir; on Linux read from /proc, elsewhere from `ps`; nothing is printed or kept except their pids). If there
are some and the patch would write (--check says "needs the patch"), it is NOT applied: the step says so
and leaves it for the next start, which on Linux follows the host's death (a Pi Web restart stops the host
with it) and on macOS follows `omnigent host stop` (the host survives a Pi Web restart; docs/OPERATIONS-
GOTCHAS.md section 5). A patch that has nothing to write is simply run and says "already patched".

CANNOT TELL MEANS RUNNING. When the look gives no answer (there is no /proc and no working `ps`, /proc cannot
be read or does not list this very process, `ps` fails, hangs or does not list it) the step does not guess
that nothing runs: it treats the Omnigent as running, the rule the plugin's own toolInUse uses (unknown = in
use). The patch that would write is deferred with one plain line, the summary line says deferred, and
--strict counts it as a problem. A patch that has nothing to write is still just run. A normal Mac is not
caught by this: it has no /proc, and `ps` is looked for by its absolute path first (/bin/ps, /usr/bin/ps, then
the PATH), so a service PATH without those directories does not hide it. Where nothing can tell, the
patch is written by `--running-host ignore` after the host has been stopped, and by the plugin hook, which
runs right after its own `uv tool install` (no host runs from a venv that was just built).

--running-host ignore skips the look: the plugin hook uses it right after `uv tool install`, where the venv is
new and whatever host ran from the old one is not running from these files; --check never defers (it writes
nothing); --site-packages is a test/build switch and never looks for hosts either.

NO LOCK. Two runs at once (the plugin hook and the start script) cannot corrupt anything: every patch writes
atomically and every intermediate state imports. A run that loses the race can only leave one patch's piece
missing until the next run, which completes it.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time

STEP = "omnigent-apply-patches.py"

# (file name, host_loaded, has_check, what it is for) -- applied top to bottom. See "HOW TO ADD THE NEXT PATCH".
PATCHES = (
    ("omnigent-model-options-patch.py", False, True,
     "Pi: models a gateway declares in models.json (LiteLLM, Ollama, vLLM) appear in Omnigent's picker"),
    ("omnigent-agy-onboarding-patch.py", False, True,
     "Antigravity: an unfinished agy first run no longer stops every conversation at agy's wizard"),
    ("omnigent-agy-model-switch-patch.py", True, True,
     "Antigravity: the host lists agy's models and switches a conversation's model (the page needs a server change)"),
    ("omnigent-agy-rpc-port-patch.py", True, True,
     "Antigravity: a conversation finds its own agy port; no early scan of the host's listeners, no wrong 32 of them"),
    ("omnigent-agy-instructions-patch.py", True, True,
     "Antigravity: an agent's instructions reach agy, as an always-on rule in the conversation's own agy home"),
)

# Where the patches look for an Omnigent when no --tool-dir matches; the same list as theirs, used here only
# to know which processes belong to the Omnigent that is about to be patched.
DEFAULT_ROOTS = (
    os.path.expanduser("~/.local/share/uv/tools/omnigent"),
    os.path.expanduser("~/.local/share/pi-agent/data/omnigent-plugin/uv/tools/omnigent"),
)

PATCH_TIMEOUT_S = 25.0   # one patch takes well under a second; this only ends a hung one
TOTAL_TIMEOUT_S = 90.0   # all of them; the plugin hook gives the whole step 120 s
PS_TIMEOUT_S = 15.0      # the look at the process list; a `ps` that takes longer is as good as none

# Where `ps` is looked for where there is no /proc (macOS), in this order. The absolute paths come first: a service
# (launchd) may run the step with a PATH that has neither directory, and a `ps` that is not found would make every
# start of a normal Mac look like "cannot tell".
PS_COMMANDS = ("/bin/ps", "/usr/bin/ps", "ps")


def log(message: str) -> None:
    print(f"[omnigent-apply-patches] {message}", flush=True)


def relay(text: str) -> None:
    for line in text.splitlines():
        print(line, flush=True)


def run_patch(path: str, arguments: list[str], timeout: float) -> tuple[int | None, str]:
    """Run one patch; return (exit status or None, its output). None means it could not run or was stopped."""
    # -B: no bytecode is written, of the standard library either (an interpreter that ships no .pyc would get them
    # written beside its modules), so that --check, which pi-agent doctor runs beside a running host, writes nothing.
    command = [sys.executable or "python3", "-I", "-B", path, *arguments]
    try:
        done = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              timeout=timeout)
    except subprocess.TimeoutExpired as error:
        return None, (error.stdout or b"").decode("utf-8", "replace") + f"stopped after {timeout:g} s\n"
    except OSError as error:
        return None, f"cannot run it: {error}\n"
    return done.returncode, done.stdout.decode("utf-8", "replace")


def roots_to_watch(tool_dirs: list[str]) -> list[str]:
    """The tool dirs the patches may change: --tool-dir first, then the defaults; a scoped install only its own."""
    scope = os.environ.get("PI_AGENT_HOME")
    scope = os.path.realpath(scope) if scope else None
    roots = []
    for root in [*tool_dirs, *DEFAULT_ROOTS]:
        if scope and not (os.path.realpath(root) + os.sep).startswith(scope + os.sep):
            continue
        roots.append(root)
    return roots


def processes_using(roots: list[str], own_names: set[str]) -> list[int] | None:
    """Pids of other processes that run something from one of `roots`; None when this platform cannot tell.

    Only the interpreter and the script of a process are looked at (the first two words of its command line;
    on `ps` output, where words cannot be told apart, the whole line), so a program that merely has a path
    from the tool dir among its arguments does not count. This step, its parent and the patches it runs are
    left out. Command lines are read and dropped, never printed.

    None -- "cannot tell" -- is also the answer when the list that was read cannot be the process table of
    this system: /proc that cannot be listed or does not list this very process, `ps` that is not found, hangs,
    fails, or does not list this process. A list that leaves out the process that is asking could leave out a
    host as well, and an empty answer from it would read "no host".
    """
    needles = set()
    for root in roots:
        for form in (os.path.abspath(root), os.path.realpath(root)):
            needles.add(form.rstrip(os.sep) + os.sep)
    if not needles:
        return []
    mine = os.getpid()
    skip = {mine, os.getppid()}

    def counts(argv: list[str]) -> bool:
        if any(name in " ".join(argv) for name in own_names):
            return False
        return any(needle in word for word in argv[:2] for needle in needles)

    found: list[int] = []
    if os.path.isdir("/proc/self"):
        try:
            names = os.listdir("/proc")
        except OSError:
            return None
        if str(mine) not in names:
            return None
        for name in names:
            if not name.isdigit() or int(name) in skip:
                continue
            try:
                with open(f"/proc/{name}/cmdline", "rb") as handle:
                    raw = handle.read()
            except OSError:
                continue  # gone already, or not ours to read
            argv = [word.decode("utf-8", "replace") for word in raw.split(b"\0") if word]
            if argv and counts(argv):
                found.append(int(name))
        return sorted(found)
    listing = None
    for command in PS_COMMANDS:
        try:
            done = subprocess.run([command, "-axww", "-o", "pid=,command="], stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=PS_TIMEOUT_S)
        except OSError:
            continue  # not there, or not executable: the next place
        except subprocess.SubprocessError:
            return None  # hung (the timeout) or broken: asking again would only wait again
        if done.returncode == 0:
            listing = done.stdout
            break
    if listing is None:
        return None
    seen_self = False
    for line in listing.decode("utf-8", "replace").splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and parts[0].isdigit():
            pid = int(parts[0])
            seen_self = seen_self or pid == mine
            if pid not in skip and counts([parts[1]]):
                found.append(pid)
    return sorted(found) if seen_self else None


def describe(pids: list[int]) -> str:
    shown = ", ".join(str(pid) for pid in pids[:5])
    return f"pid {shown}" + (f" and {len(pids) - 5} more" if len(pids) > 5 else "")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
                                     allow_abbrev=False)
    parser.add_argument("--tool-dir", action="append", default=[],
                        help="omnigent venv root; repeatable (handed to every patch)")
    parser.add_argument("--site-packages", help="patch this site-packages directly (tests, build time)")
    parser.add_argument("--expected-version", action="append", default=[],
                        help="only patch these omnigent versions (handed to every patch)")
    parser.add_argument("--check", action="store_true", help="report only; nothing is written")
    parser.add_argument("--strict", action="store_true",
                        help="exit non-zero when a patch is missing, fails, hangs, is deferred or does not apply")
    parser.add_argument("--running-host", choices=("check", "ignore"), default="check",
                        help="check (default): defer a host_loaded patch while a process of this omnigent runs, or "
                             "when the process list cannot be read (unknown counts as running); "
                             "ignore: apply it anyway (the plugin hook, on a freshly installed venv)")
    parser.add_argument("--patch-timeout", type=float, default=PATCH_TIMEOUT_S, help="seconds one patch may take")
    parser.add_argument("--total-timeout", type=float, default=TOTAL_TIMEOUT_S, help="seconds all patches may take")
    parser.add_argument("--list", action="store_true", help="print the table of patches and exit")
    args = parser.parse_args(argv)

    if args.list:
        for name, host_loaded, has_check, purpose in PATCHES:
            print(f"{name}\thost_loaded={'yes' if host_loaded else 'no'}\tcheck={'yes' if has_check else 'no'}\t{purpose}")
        return 0

    here = os.path.dirname(os.path.realpath(__file__))
    own_names = {STEP, *(row[0] for row in PATCHES)}
    given: list[str] = []
    for directory in args.tool_dir:
        given += ["--tool-dir", directory]
    if args.site_packages:
        given += ["--site-packages", args.site_packages]
    for version in args.expected_version:
        given += ["--expected-version", version]
    strict = ["--strict"] if args.strict else []

    started = time.monotonic()
    pids_cache: list[list[int] | None] = []
    problems: list[str] = []

    def hosts() -> list[int] | None:
        if not pids_cache:
            pids_cache.append(processes_using(roots_to_watch(args.tool_dir), own_names))
        return pids_cache[0]

    for name, host_loaded, has_check, _purpose in PATCHES:
        path = os.path.join(here, name)
        if not os.path.isfile(path):
            log(f"{name} is not installed -- skipped")
            problems.append(f"{name}: missing")
            continue
        if args.check and not has_check:
            log(f"{name} has no --check, so it is not run in --check mode")
            continue
        left = args.total_timeout - (time.monotonic() - started)
        if left < 1:
            log(f"{name}: the {args.total_timeout:g} s of the whole step are used up -- skipped")
            problems.append(f"{name}: out of time")
            continue
        timeout = min(args.patch_timeout, left)

        # A host_loaded patch is not written under a running host, nor when it cannot be told whether one runs (unknown
        # counts as running, like the plugin's toolInUse); one that has nothing to write is just run.
        check_first = host_loaded and has_check and not args.check and not args.site_packages \
            and args.running_host == "check"
        pids = hosts() if check_first else []
        if pids or pids is None:
            code, text = run_patch(path, [*given, "--check", *strict], timeout)
            if code == 0 and "needs the patch" in text:
                if pids is None:
                    log(f"{name}: NOT applied now -- cannot tell whether Omnigent is running from this install (the "
                        "process list of this system could not be read), so it is treated as running. It is applied at "
                        "the next start where the list can be read, or by running this step with --running-host ignore "
                        "once the host has been stopped (the plugin's own install of Omnigent does that by itself).")
                else:
                    log(f"{name}: NOT applied now -- Omnigent is running from this install ({describe(pids)}). Changing "
                        "its files under a running host makes the host's runner zygote refuse to fork (docs/"
                        "OPERATIONS-GOTCHAS.md section 24) and the host would not use the patch before it restarts "
                        "anyway. It is applied at the next start of Pi Web after the host has been stopped.")
                problems.append(f"{name}: deferred")
                continue
        else:
            code, text = run_patch(path, [*given, *(["--check"] if args.check else []), *strict], timeout)
        relay(text)
        if code is None:
            log(f"{name}: did not finish")
            problems.append(f"{name}: did not finish")
        elif code != 0:
            log(f"{name}: exit status {code}")
            problems.append(f"{name}: exit {code}")

    if problems:
        log("not everything was applied: " + "; ".join(problems))
    return 1 if (args.strict and problems) else 0


if __name__ == "__main__":
    sys.exit(main())
