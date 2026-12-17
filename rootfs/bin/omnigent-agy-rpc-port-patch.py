#!/usr/bin/env python3
"""Make Omnigent 0.23.0 find the Antigravity (agy) connect-RPC port of the right conversation.

What goes wrong without it. Omnigent finds the loopback port of a conversation's agy in two ways. The
exact way asks the process itself: its own sockets (psutil, then lsof) and the private launch log
Omnigent makes agy write. When none of them can name a port for ANY agy, 0.23.0 concludes the host has a
restricted /proc and scans every loopback listener for one that answers agy's Heartbeat. Three things
are wrong with that scan:

  * It fires too early. A cold start runs a fraction of a second after agy is launched and agy needs
    seconds to bind. In that window nobody has a port yet, which looks exactly like a restricted /proc,
    so the scan runs on every ordinary start and logs "(restricted /proc)". When two conversations start
    close together it can answer with the OTHER conversation's agy.
  * Its cap keeps the wrong listeners. At most 32 listeners are probed and they are the LOWEST 32. agy
    binds random high ports, so on a busy host ("48 loopback listeners exceed the 32-probe cap") its
    port is never among them.
  * The cap bounds the number of probes, not the time: 32 silent listeners cost 32 x 2 s.

What the patch changes, all in omnigent/harnesses/antigravity_native/rpc.py and only on the scan path;
a port that psutil, lsof or the launch log can attribute is found exactly as before and stays preferred:

  * a cold start uses the scan for the pane's own agy only after that agy has run 10 s, no other agy
    exists (one that is a descendant of it does not count) and no source has a port for it. Before that
    it keeps polling, as it already does when another agy has an attributable port. Anything that cannot
    be inspected counts as "keep polling": a skipped scan costs a timeout, a wrong one cross-binds two
    conversations;
  * the scan probes the listeners most likely to be a fresh agy first -- owned by this user, newest
    socket first, then the highest port -- keeps the first 32 of that order, and stops after 8 s in
    total (the first listener is always probed). The order uses the uid and inode columns of
    /proc/net/tcp; on a /proc that reports neither it falls back to the highest port first;
  * the warning says what was actually established.

What that means for the user. A host whose /proc really hides agy's sockets, with no usable launch log,
waits about 10 s longer for the first connection than before (the cold start allows 20 s in all). A host
that was only ever hitting the early scan no longer logs the misleading warning and no longer risks
binding another conversation's agy. Nothing else changes.

Why a runtime patch: the code lives in the omnigent venv the Omnigent plugin installs and upstream
exposes no hook for it. A running host and its runners keep the code they already imported, and
changing installed sources under a running host makes its zygote refuse new conversations
(docs/OPERATIONS-GOTCHAS.md section 24), so run this BEFORE the host starts: the start script applies it
at every start and the plugin hook applies it after a reinstall.

Guards:

  * a version gate -- only omnigent 0.23.0 is patched (--expected-version replaces the list); anything
    else is reported and skipped. 0.24.0 carries the same rpc.py, but nothing here was read against it;
  * the file must be byte-for-byte the 0.23.0 original (SHA-256) and the patched text must have the
    recorded SHA-256 and parse, otherwise nothing is written; a file that is neither is left alone;
  * the pristine file is kept as rpc.py.orig on the first run, created exclusively from the bytes that
    were checked; a symlink in its place makes the patch refuse, and an existing file is kept as it is;
  * the new file goes to a uniquely named temporary file in the same directory (mode copied), is
    flushed and synced and is renamed over the old one. The file is replaced, never written in place, so
    a hard link into uv's cache is not touched. The temporary file is removed on every failure path;
  * a symlinked target, or a symlink on the way to it, is refused;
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

NAME = "omnigent-agy-rpc-port-patch"

# Releases this was written against. 0.24.0 has the same rpc.py (same SHA-256) but nothing here was read
# or run against it, so it is not in the list; --expected-version 0.24.0 widens the gate if wanted.
EXPECTED_VERSIONS = ["0.23.0"]

MODULE_PATH = os.path.join("omnigent", "harnesses", "antigravity_native", "rpc.py")
PRISTINE_SHA256 = "7a796a827e14374648241993ab2eb16778761bb69a86f0d1785f2e0200c27344"
PATCHED_SHA256 = "d709fa95cb01ad1574c6012c7f390d3294fe4e91022cb0e38fe1161317d50797"

# (old, new) pairs, applied in order to the pristine text; every `old` must occur exactly once.
EDITS = [
    # 1. `time` is new to this module.
    (
        "import subprocess\nimport threading\nfrom collections import OrderedDict\n",
        "import subprocess\nimport threading\nimport time\nfrom collections import OrderedDict\n",
    ),
    # 2. The pane resolution also says WHICH agy it found.
    (
        r'''    :param port: That agy's validated connect-RPC port, or ``None`` when agy was
        found but its port is not yet resolvable (or no agy was found).
    """

    agy_found: bool
    port: int | None
''',
        r'''    :param port: That agy's validated connect-RPC port, or ``None`` when agy was
        found but its port is not yet resolvable (or no agy was found).
    :param agy_pid: The pid of the agy that was found, or ``None`` when none was.
    """

    agy_found: bool
    port: int | None
    agy_pid: int | None = None
''',
    ),
    (
        "    return PaneAgyResolution(agy_found=True, port=port)\n",
        "    return PaneAgyResolution(agy_found=True, port=port, agy_pid=agy_pid)\n",
    ),
    # 3. The cold start keeps polling until that agy has been up long enough.
    (
        r'''       :func:`_can_attribute_any_agy_port`. When lsof cannot attribute a port
       for any agy (restricted ``/proc``, one agy per pod) the lone candidate is
''',
        r'''       :func:`_can_attribute_any_agy_port`. When lsof cannot attribute a port
       for any agy (restricted ``/proc``, one agy per pod) and this agy has been
       up for :data:`_PANE_AGY_UNATTRIBUTABLE_AFTER_S` seconds as the only agy on
       the host (:func:`_pane_agy_unattributable`; before that it is a plain boot,
       so keep polling) the lone candidate is
''',
    ),
    (
        "            return None\n"
        "        _logger.log(\n"
        "            logging.DEBUG if log is not None and log.fallback_reported else logging.WARNING,\n"
        '            "agy cold-start: pane agy found for target=%s but no source attributes a "\n'
        '            "port for ANY agy (restricted /proc); falling back to the host-wide "\n'
        '            "candidate scan — safe only while this host runs a single agy",\n'
        "            tmux_target,\n"
        "        )\n",
        r'''            return None
        if not _pane_agy_unattributable(resolution.agy_pid):
            _logger.debug(
                "agy cold-start: pane agy for target=%s has no port yet and is too new, "
                "not the only agy, or not inspectable; polling rather than scanning the host",
                tmux_target,
            )
            return None
        _logger.log(
            logging.DEBUG if log is not None and log.fallback_reported else logging.WARNING,
            "agy cold-start: pane agy for target=%s has run for over %.0fs as the only agy "
            "and no source (psutil, lsof, private launch log) attributes a port to it "
            "(restricted /proc); falling back to the host-wide candidate scan",
            tmux_target,
            _PANE_AGY_UNATTRIBUTABLE_AFTER_S,
        )
''',
    ),
    # 4. The three helpers, and the scan moves into one of them.
    (
        "\n\ndef _candidate_agy_rpc_ports() -> list[int]:\n",
        r'''

# Pi Agent patch. How long the pane's own agy must have run, with no port from any source, before
# the cold start believes "restricted /proc" instead of "agy has not bound yet". agy needs a few
# seconds to bind (about 3 s on a fast host); the cold start allows 20 s in all.
_PANE_AGY_UNATTRIBUTABLE_AFTER_S = 10.0

# Pi Agent patch. The whole /proc/net/tcp scan gets this long however many listeners it probes (each
# silent listener costs up to _PROBE_TIMEOUT_S, so the count cap alone is not a time bound).
_FALLBACK_SCAN_BUDGET_S = 8.0


def _pane_agy_unattributable(agy_pid: int | None) -> bool:
    """
    Whether the host-wide candidate scan is safe for this pane's own agy.

    True only when that agy has run for :data:`_PANE_AGY_UNATTRIBUTABLE_AFTER_S` and no other
    agy exists (one that is a descendant of it does not count). Before that, "no port from any
    source" is just agy not having bound yet, and with a second agy around the scan could pick
    the other conversation's. Anything that cannot be inspected counts as "no": a scan that is
    skipped costs a timeout, a scan that picks the wrong agy cross-binds two conversations.

    :param agy_pid: The pane's agy pid, or ``None`` when it is not known.
    :returns: ``True`` when the scan may be used.
    """
    if agy_pid is None:
        return False
    try:
        if time.time() - psutil.Process(agy_pid).create_time() < _PANE_AGY_UNATTRIBUTABLE_AFTER_S:
            return False
        for pid in _list_agy_pids():
            if pid != agy_pid and agy_pid not in {p.pid for p in psutil.Process(pid).parents()}:
                return False
    except (psutil.Error, OSError):
        return False
    return True


def _rank_loopback_listeners(ports: list[int]) -> list[int]:
    """
    Order loopback listener *ports* so the ones most likely to be a fresh agy come first.

    agy binds random ephemeral ports when it starts, so the listener we want is usually the
    newest one on the host and belongs to this user. ``/proc/net/tcp`` has both facts: the uid
    column and the socket inode (the kernel hands inodes out in increasing order, in batches).
    The order is own uid first, then newest inode first, then the higher port. All of it is a
    heuristic, never a filter: a sandboxed /proc may report uid 0 or inode 0 for everything,
    and then the order falls back to the highest port first (ephemeral ports sit above service
    ports). Every port that came in goes out; the caller applies the cap.

    :param ports: Loopback LISTEN ports, e.g. from :func:`_list_loopback_listen_ports`.
    :returns: The same ports, most likely first.
    """
    keyed: dict[int, tuple[int, int]] = {}
    try:
        own_uid = os.getuid()
        with open(os.path.join(_PROC_FS, "net", "tcp"), "rb") as handle:
            raw = handle.read().decode("ascii", "replace")
    except (OSError, AttributeError):  # no /proc, or a platform without getuid
        raw, own_uid = "", -1
    for line in raw.splitlines()[1:]:
        fields = line.split()
        if len(fields) < 10 or fields[3] != "0A":  # 0A == TCP_LISTEN
            continue
        addr_hex, _sep, port_hex = fields[1].partition(":")
        if not _is_loopback_hex_addr(addr_hex):
            continue
        try:
            port = int(port_hex, 16)
            rank = (0 if int(fields[7]) == own_uid else 1, -int(fields[9]))
        except ValueError:
            continue
        if port not in keyed or rank < keyed[port]:
            keyed[port] = rank
    return sorted(ports, key=lambda port: (*keyed.get(port, (2, 0)), -port))


def _scan_loopback_agy_rpc_ports() -> list[int]:
    """
    Probe the loopback LISTEN sockets for agy connect-RPC ports, within a count and a time bound.

    The last resort of :func:`_candidate_agy_rpc_ports`, used only when no source attributes a
    port to any agy. At most :data:`_MAX_FALLBACK_PROBE_PORTS` listeners are probed, the ones
    :func:`_rank_loopback_listeners` puts first, and the scan stops after
    :data:`_FALLBACK_SCAN_BUDGET_S` (the first listener is always probed).

    :returns: Sorted connect-RPC ports that answer ``Heartbeat`` with HTTP 200.
    """
    loopback = _rank_loopback_listeners(_list_loopback_listen_ports())
    if len(loopback) > _MAX_FALLBACK_PROBE_PORTS:
        _logger.warning(
            "agy port discovery fallback: %d loopback listeners exceed the "
            "%d-probe cap; probing the %d most likely only (own uid, newest first)",
            len(loopback),
            _MAX_FALLBACK_PROBE_PORTS,
            _MAX_FALLBACK_PROBE_PORTS,
        )
        loopback = loopback[:_MAX_FALLBACK_PROBE_PORTS]
    found: list[int] = []
    deadline = time.monotonic() + _FALLBACK_SCAN_BUDGET_S
    for probed, port in enumerate(loopback):
        if probed and time.monotonic() >= deadline:
            _logger.warning(
                "agy port discovery fallback: the %.0fs probe budget is spent after %d of %d listeners",
                _FALLBACK_SCAN_BUDGET_S,
                probed,
                len(loopback),
            )
            break
        if _heartbeat_ok(port):
            found.append(port)
    return sorted(found)


def _candidate_agy_rpc_ports() -> list[int]:
''',
    ),
    (
        r'''    if agy_pids and not ports:
        loopback = _list_loopback_listen_ports()
        if len(loopback) > _MAX_FALLBACK_PROBE_PORTS:
            _logger.warning(
                "agy port discovery fallback: %d loopback listeners exceed the "
                "%d-probe cap; probing the lowest %d only",
                len(loopback),
                _MAX_FALLBACK_PROBE_PORTS,
                _MAX_FALLBACK_PROBE_PORTS,
            )
            loopback = loopback[:_MAX_FALLBACK_PROBE_PORTS]
        ports.update(loopback)
    return [port for port in sorted(ports) if _heartbeat_ok(port)]
''',
        r'''    if agy_pids and not ports:
        return _scan_loopback_agy_rpc_ports()
    return [port for port in sorted(ports) if _heartbeat_ok(port)]
''',
    ),
]

# Roots to search when --tool-dir is not given: the uv tool install and the native installer's bundled copy.
DEFAULT_ROOTS = (
    os.path.expanduser("~/.local/share/uv/tools/omnigent"),
    os.path.expanduser("~/.local/share/pi-agent/data/omnigent-plugin/uv/tools/omnigent"),
)

# Room to leave on the disk besides the new file and its backup.
FREE_SPACE_MARGIN = 1024 * 1024


class Refuse(Exception):
    """Something about the install makes writing unsafe; the message says what."""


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


def apply_edits(source: str) -> str:
    out = source
    for number, (old, new) in enumerate(EDITS, start=1):
        if out.count(old) != 1:
            raise Refuse(f"edit {number} does not match exactly once -- this is not the 0.23.0 file")
        out = out.replace(old, new, 1)
    return out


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

    # At runtime an unapplied patch means the old, noisier port discovery, never a dead service, so every
    # path exits 0. A build must fail loudly instead: --strict.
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
            f"Check whether Antigravity conversations still log '(restricted /proc)' or the 32-probe cap "
            f"warning, then update EXPECTED_VERSIONS and the hashes in this file."
        )

    try:
        target, raw, info = read_regular(site_packages, MODULE_PATH)
    except (Refuse, OSError) as exc:
        return give_up(f"cannot read {MODULE_PATH}: {exc}")
    digest = sha256(raw)
    if digest == PATCHED_SHA256:
        log("already patched -- no change")
        return 0
    if digest != PRISTINE_SHA256:
        return give_up(
            f"{target} is neither the {', '.join(expected)} original nor this patch's result "
            f"(SHA-256 {digest[:12]}...) -- leaving it alone"
        )
    try:
        patched = apply_edits(raw.decode("utf-8"))
        patched_bytes = patched.encode("utf-8")
        if sha256(patched_bytes) != PATCHED_SHA256:
            raise Refuse("the patched text does not have the recorded SHA-256")
        ast.parse(patched, filename=target)
    except (Refuse, UnicodeDecodeError, SyntaxError) as exc:
        return give_up(f"patched text rejected ({exc}) -- original left in place")
    if args.check:
        log(f"{target} needs the patch (omnigent {version}) -- --check, nothing written")
        return 0

    # Everything that can be checked before the first write is checked here: a read-only or full install
    # has nothing to do at runtime and must not take the service down.
    backup = target + ".orig"
    directory = os.path.dirname(target)
    try:
        need_backup = check_backup_slot(backup)
        if not os.access(directory, os.W_OK):
            raise OSError(f"{directory} is not writable")
        try:
            free = shutil.disk_usage(directory).free
        except OSError:
            free = None
        needed = len(patched_bytes) + (len(raw) if need_backup else 0) + FREE_SPACE_MARGIN
        if free is not None and free < needed:
            raise Refuse(f"only {free // 1024} KiB free in {directory}, {needed // 1024} KiB needed -- nothing written")
        if need_backup and keep_pristine(backup, raw, info):
            log(f"kept the pristine file as {os.path.basename(backup)}")
        write_patched(target, patched_bytes, info)
    except Refuse as exc:
        return give_up(str(exc))
    except OSError as exc:
        return give_up(f"cannot write beside {target} ({exc}) -- read-only or full install, original left in place")

    # A stale .pyc would keep serving the old body. mtime invalidation already covers this; dropping the
    # cache makes it certain and costs one import.
    stem = os.path.splitext(os.path.basename(target))[0]
    for cached in glob.glob(os.path.join(directory, "__pycache__", f"{stem}.*.pyc")):
        try:
            os.unlink(cached)
        except OSError:
            pass

    log(f"patched {target} (omnigent {version})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
