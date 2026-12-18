#!/usr/bin/env python3
"""Resume an authorized Omnigent connection after a cold boot or Pi Web restart.

A loopback HTTP server is ready once it answers /health; an HTTPS server once it
accepts a TCP connection (the network may come up after Pi Web). Then the
plugin's supported `boot` lifecycle resumes the recorded host. No login,
password copying, host replacement, or model conversation is performed.
"""
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import time
import urllib.parse
import urllib.request

STOP_REASONS = {'fresh-login-required', 'NEEDS_LOGIN', 'UNAUTHORIZED', 'HTTP_401',
                'CONNECTION_IDENTITY_MISMATCH', 'inactive', 'superseded',
                # What boot() puts in initialization.phase / the top-level error when nobody has signed in.
                'needs-login', 'FRESH_LOGIN_REQUIRED'}
# A remote server is shared: retry only what clears up by itself (the plugin's
# own retryable set without NEEDS_LOGIN/409, plus its lock and host-online
# waits), so a persistent refusal never becomes a signed-in call every few
# seconds. Anything else stops with needs-attention.
# DEPENDENCIES_MISSING and OMNIGENT_UPGRADE_PENDING are what the other boot's Omnigent replacement looks like from
# here: while it runs, the tool folder the adapter needs is not there (resumption.error.code), and a replacement
# that did not finish says so in its issues. Both clear up when the replacement ends.
REMOTE_RETRY_REASONS = {'SERVER_UNREACHABLE', 'HOST_CONNECT_TIMEOUT', 'host_connect_timeout', 'HOST_OFFLINE',
                        'LOCK_UNAVAILABLE', 'OPERATION_BUSY', 'ETIMEDOUT', 'TIMEOUT', 'HTTP_408', 'HTTP_425',
                        'HTTP_429', 'HTTP_500', 'HTTP_502', 'HTTP_503', 'HTTP_504',
                        'DEPENDENCIES_MISSING', 'OMNIGENT_UPGRADE_PENDING'}
# Refusals that a later boot does not change, wherever the plugin reports them. They keep a failed initialization
# from being retried as "an install that did not finish": the maintenance guard refusing the Omnigent it found is
# not cured by asking again every minute.
PERSISTENT_REASONS = {'MAINTENANCE_PRESERVATION_REQUIRED', 'HOST_NAME_COLLISION', 'DATA_DIR_UNSAFE'}
REMOTE_BACKOFF = 60
# One `pi-omnigent boot` is normally over in seconds. It takes minutes when the plugin has to replace the Omnigent it
# manages in that very boot (0.2.19: the plugin installs the release this kit pins when the one it holds differs and
# nothing runs from it; uv fetches what changed and copies about 565 MB). A boot that is killed in the middle of that
# leaves uv running on its own and the lock free, and the next boot starts a second install on the same folder: the
# two take the environment away from each other and both fail (docs/OPERATIONS-GOTCHAS.md section 27). So while a
# replacement is due, the boot may use the whole budget of the service; otherwise the old limit stands.
BOOT_TIMEOUT = 180
BOOT_TIMEOUT_REPLACING = 780
TOOL_DIR = ('data', 'omnigent-plugin', 'uv', 'tools', 'omnigent')


def local_health_url(proof):
    url = urllib.parse.urlsplit(proof.get('server', ''))
    if (url.scheme != 'http' or url.hostname not in ('127.0.0.1', 'localhost', '::1')
            or url.username or url.password or url.query or url.fragment or url.path not in ('', '/')):
        return None
    _ = url.port  # Reject malformed ports before running any command.
    return urllib.parse.urlunsplit((url.scheme, url.netloc, '/health', '', ''))


def remote_address(proof):
    url = urllib.parse.urlsplit(proof.get('server', ''))
    if (url.scheme != 'https' or not url.hostname or url.hostname in ('127.0.0.1', 'localhost', '::1')
            or url.username or url.password or url.query or url.fragment or url.path not in ('', '/')):
        return None
    try:
        port = url.port
    except ValueError:
        return None
    return None if port == 0 else (url.hostname, 443 if port is None else port)


def field(value, *keys):
    """Nested lookup that tolerates the CLI's string error form."""
    for key in keys:
        value = value.get(key) if isinstance(value, dict) else None
    return value


def health(url):
    with urllib.request.urlopen(url, timeout=10) as response:
        return response.status == 200


def reachable(address):
    with socket.create_connection(address, timeout=10):
        return True


def pinned_omnigent(root):
    """The release this install pins: the `omnigent==` line of the requirements lock that the omnigent stage of
    install.sh keeps (the plugin installs its own copy with those versions as constraints, which checks no hash),
    or None."""
    try:
        text = (root / 'omnigent/requirements.lock').read_text(encoding='utf-8', errors='replace')
    except OSError:
        return None
    found = re.search(r'^omnigent==([0-9][0-9A-Za-z.+-]*)', text, re.MULTILINE)
    return found.group(1) if found else None


def managed_omnigent(root):
    """The release of the Omnigent the plugin manages (data/omnigent-plugin/uv/tools/omnigent), or None when there is
    none. Read from the name of its dist-info folder; nothing is opened."""
    found = sorted(path.name for path in root.joinpath(*TOOL_DIR).glob('lib/python3*/site-packages/omnigent-*.dist-info'))
    if len(found) != 1:
        return None
    return found[0][len('omnigent-'):-len('.dist-info')] or None


def boot_timeout(root):
    """How long one boot may run: the whole budget while the plugin has to install or replace its Omnigent, else the
    old limit. Unknown pin: the old limit."""
    pinned = pinned_omnigent(root)
    if pinned is None or managed_omnigent(root) == pinned:
        return BOOT_TIMEOUT
    return BOOT_TIMEOUT_REPLACING


def boot(root, limit=None):
    """Run one `pi-omnigent boot`. `limit` is what is left of the service's own budget: a boot that is retried late
    must not run past it, or systemd (TimeoutStartSec) ends the unit in the middle of the boot and the restart
    starts another one."""
    timeout = boot_timeout(root)
    if limit is not None:
        timeout = max(1, min(timeout, limit))
    result = subprocess.run([root / 'bin/pi-omnigent', 'boot'], capture_output=True,
                            text=True, timeout=timeout)
    # The CLI can return useful structured failures with a nonzero exit code.
    return json.loads(result.stdout) if result.stdout.strip() else {}


# Where the plugin's boot answer (src/web.mjs boot()) carries what went wrong. Three places, and they do not
# overlap: resumption exists only when the initialization before it went well.
#   data['resumption']      resumeAuthorizedHost(): {ok, resumed, reason | error: {code}}
#   data['initialization']  prepare(), before any host is asked to resume:
#                             lock held by the other boot  {ok: false, busy: true, phase: 'busy', error: {code: 'OPERATION_BUSY'}}
#                             install or replacement that did not finish  {ok: false, phase: 'error', issues: [text, ...]}
#                             prepare() threw  {phase: 'error', reason: 'Omnigent initialization needs attention ...'}
#                             {phase: 'disabled' | 'inactive' | 'superseded' | 'needs-login' | ...}
#   data['error']           the CLI's own failure: {phase: 'error', error: 'Operation failed (CODE).'}
# `issues` are sentences, not codes; the plugin writes a code into a sentence as "(CODE)" or "(reason: token)".
CODE_IN_TEXT = re.compile(r'\(([A-Z][A-Z0-9_]{2,63})\)')
REASON_IN_TEXT = re.compile(r'\(reason: ([A-Za-z0-9_.-]{1,80})\)')
MAINTENANCE_IN_TEXT = re.compile(r'maintenance preservation', re.IGNORECASE)


def labels(data):
    """Every reason, code and phase that a boot answer carries, in the order they are looked up: resumption first
    (the most specific), then initialization, then the CLI's own error."""
    found = []

    def add(value):
        if isinstance(value, dict):
            add(value.get('code'))
            add(value.get('message'))
        elif isinstance(value, list):
            for item in value:
                add(item)
        elif isinstance(value, str) and value:
            found.append(value)
            found.extend(CODE_IN_TEXT.findall(value))
            found.extend(REASON_IN_TEXT.findall(value))
            if MAINTENANCE_IN_TEXT.search(value):
                found.append('MAINTENANCE_PRESERVATION_REQUIRED')

    for place in ('resumption', 'initialization'):
        node = field(data, place)
        add(field(node, 'reason'))
        add(field(node, 'error'))
        add(field(node, 'issues'))
        if place == 'initialization':
            add(field(node, 'phase'))
    add(field(data, 'reason'))
    add(field(data, 'error'))
    add(field(data, 'phase'))
    return found


def initialization_unfinished(data):
    """prepare() stopped the boot before any host was asked to resume: the other boot holds the lock, or the install
    or replacement did not finish, or prepare() itself threw. Nothing was signed in to a server."""
    node = field(data, 'initialization')
    return (isinstance(node, dict) and node.get('ok') is not True
            and (node.get('busy') is True or node.get('phase') in ('busy', 'error')))


def judge(data):
    """What to do about a boot that did not resume the host: 'stop' (a person has to sign in again), 'retry'
    (it clears up by itself) or 'attention' (it does not). The first label that decides wins; when none does, an
    initialization that did not finish is retried, because asking again costs one local boot and no call to the
    server, and anything else is not."""
    for label in labels(data):
        if label in STOP_REASONS:
            return 'stop'
        if label in PERSISTENT_REASONS:
            return 'attention'
        if label in REMOTE_RETRY_REASONS:
            return 'retry'
    return 'retry' if initialization_unfinished(data) else 'attention'


def resume(root, *, ready=None, launch=boot, clock=time.monotonic, sleep=time.sleep, budget=780):
    receipt = root / 'data/omnigent-plugin/connection.json'
    if not receipt.is_file():
        return 'no-recorded-connection'
    proof = json.loads(receipt.read_text())
    if not isinstance(proof, dict) or not isinstance(proof.get('server'), str):
        return 'unsupported-server'
    target, check, remote = local_health_url(proof), health, False
    if not target:
        target, check, remote = remote_address(proof), reachable, True
    if not target:
        return 'unsupported-server'
    check = ready or check
    host_id = field(proof, 'host', 'id')
    if not host_id:
        return 'identity-needs-setup'
    deadline = clock() + budget
    if launch is boot:
        # The real boot never runs past what is left of the budget (see boot()). A stand-in keeps its one argument.
        def launch(root):
            return boot(root, limit=deadline - clock())
    while clock() < deadline:
        # A user can disconnect or change servers while the local stack starts.
        if not receipt.is_file() or json.loads(receipt.read_text()) != proof:
            return 'connection-changed'
        pause = 10
        try:
            if check(target):
                # Every boot can reach the server; a remote one waits longer after any failure.
                pause = REMOTE_BACKOFF if remote else 10
                data = launch(root)
                result = field(data, 'resumption')
                if field(result, 'resumed'):
                    return 'resumed' if field(result, 'host', 'id') == host_id else 'identity-needs-setup'
                verdict = judge(data)
                if verdict == 'stop':
                    return 'authorization-needs-setup'
                if remote and verdict != 'retry':
                    return 'needs-attention'
        except (OSError, ValueError, subprocess.TimeoutExpired):
            pass
        sleep(pause)
    if remote:
        # Exit cleanly: Restart=on-failure must not loop against a shared server.
        return 'remote-not-resumed'
    raise TimeoutError('Omnigent did not resume within the cold-start budget')


if __name__ == '__main__':
    root = Path(os.environ.get('PI_AGENT_HOME', Path.home() / '.local/share/pi-agent'))
    print('Omnigent recovery: ' + resume(root))
