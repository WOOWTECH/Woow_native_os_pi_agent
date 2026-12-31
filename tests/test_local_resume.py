import importlib.util
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('resume', Path(__file__).resolve().parents[1] / 'rootfs/bin/pi-agent-resume.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class ResumeFixture(unittest.TestCase):
    """A fake clock, a recorded connection and the way to run resume() against them."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.receipt = self.root / 'data/omnigent-plugin/connection.json'
        self.receipt.parent.mkdir(parents=True)
        self.proof = {'server': 'http://127.0.0.1:8000', 'host': {'id': 'fixture-host'}}
        self.write()
        self.now = 0
        self.calls = 0
        self.pauses = []

    def write(self):
        self.receipt.write_text(json.dumps(self.proof))

    def sleep(self, duration):
        self.pauses.append(duration)
        self.now += duration

    def run_resume(self, **kwargs):
        kwargs.setdefault('budget', 30)
        return module.resume(self.root, clock=lambda: self.now, sleep=self.sleep, **kwargs)

    def remote(self):
        self.proof['server'] = 'https://omnigent.example.invalid'
        self.write()


class RecoveryTests(ResumeFixture):

    def test_cold_start_retries_then_preserves_identity(self):
        before = self.receipt.read_bytes()
        def launch(root):
            self.assertEqual(root, self.root)
            self.calls += 1
            if self.calls == 1:
                return {'resumption': {'reason': 'host_connect_timeout'}}
            return {'resumption': {'resumed': True, 'host': {'id': 'fixture-host'}}}
        self.assertEqual(self.run_resume(ready=lambda url: self.now >= 10, launch=launch), 'resumed')
        self.assertEqual(self.calls, 2)
        self.assertEqual(before, self.receipt.read_bytes())

    def test_missing_and_unsupported_connections_do_not_launch(self):
        def fail(*args):
            self.fail('unexpected network or boot')
        for server in ('http://192.0.2.1:8000', 'http://user@localhost:8000', 'https://user@example.invalid',
                       'https://example.invalid/path', 'https://example.invalid/?q=1', 'https://example.invalid/#f',
                       'https://localhost', 'ftp://example.invalid', '', 'not a url'):
            self.proof['server'] = server
            self.write()
            self.assertEqual(self.run_resume(ready=fail, launch=fail), 'unsupported-server', server)
        self.receipt.unlink()
        self.assertEqual(self.run_resume(ready=fail, launch=fail), 'no-recorded-connection')

    def test_remote_https_waits_for_the_network_then_resumes(self):
        # Pi Web's own boot worker gives up once when the network comes up late.
        self.proof['server'] = 'https://omnigent.example.invalid'
        self.write()
        before = self.receipt.read_bytes()
        targets = []
        def ready(target):
            targets.append(target)
            if self.now < 10:
                raise OSError('network is unreachable')
            return True
        def launch(root):
            self.calls += 1
            return {'resumption': {'resumed': True, 'host': {'id': 'fixture-host'}}}
        self.assertEqual(self.run_resume(ready=ready, launch=launch), 'resumed')
        self.assertEqual(self.calls, 1)
        self.assertEqual(targets, [('omnigent.example.invalid', 443)] * 2)
        self.assertEqual(before, self.receipt.read_bytes())

    def test_remote_port_and_authorization_stop(self):
        self.proof['server'] = 'https://omnigent.example.invalid:8443/'
        self.write()
        targets = []
        self.assertEqual(self.run_resume(ready=lambda target: targets.append(target) or True,
            launch=lambda _: {'resumption': {'reason': 'fresh-login-required'}}), 'authorization-needs-setup')
        self.assertEqual(targets, [('omnigent.example.invalid', 8443)])
        self.assertEqual(self.now, 0)

    def test_remote_wrong_host_never_counts_as_recovered(self):
        self.proof['server'] = 'https://omnigent.example.invalid'
        self.write()
        self.assertEqual(self.run_resume(ready=lambda _: True,
            launch=lambda _: {'resumption': {'resumed': True, 'host': {'id': 'other'}}}), 'identity-needs-setup')

    def test_malformed_or_zero_remote_port_is_unsupported_before_any_command(self):
        for server in ('https://omnigent.example.invalid:99999', 'https://omnigent.example.invalid:0',
                       'https://omnigent.example.invalid:x'):
            self.proof['server'] = server
            self.write()
            self.assertEqual(self.run_resume(ready=lambda _: self.fail('probe'), launch=lambda _: self.fail('boot')),
                             'unsupported-server', server)

    def test_odd_receipts_do_not_crash(self):
        for proof in ([], {'server': 7, 'host': {'id': 'x'}}, {'server': 'https://omnigent.example.invalid', 'host': 'x'}):
            self.receipt.write_text(json.dumps(proof))
            self.assertIn(self.run_resume(ready=lambda _: self.fail('probe'), launch=lambda _: self.fail('boot')),
                          ('unsupported-server', 'identity-needs-setup'))

    def test_remote_persistent_failures_stop_after_one_boot(self):
        # Host-name collisions, a refused SDK, a disabled plugin or the CLI's
        # string error must not become a signed-in retry every few seconds.
        # (An initialization that failed without saying why is not in this list since 0.2.19: it is an install that
        # did not finish, and PluginAnswerTests retries it.)
        self.remote()
        for data in ({'resumption': {'ok': False, 'error': {'code': 'HOST_NAME_COLLISION'}}},
                     {'resumption': {'ok': False, 'error': {'code': 'MAINTENANCE_PRESERVATION_REQUIRED'}}},
                     {'initialization': {'phase': 'disabled'}, 'startup': {'status': 'disabled'}},
                     {'phase': 'error', 'error': 'Operation failed (ENOSPC).'}, {}, []):
            calls = []
            self.assertEqual(self.run_resume(ready=lambda _: True, launch=lambda _: calls.append(1) or data),
                             'needs-attention', data)
            self.assertEqual(len(calls), 1)
        self.assertEqual(self.now, 0)

    def test_remote_transient_failure_backs_off_then_resumes(self):
        self.remote()
        outcomes = [{'resumption': {'ok': False, 'error': {'code': 'SERVER_UNREACHABLE'}}},
                    {'resumption': {'ok': False, 'error': {'code': 'OPERATION_BUSY'}}},
                    {'resumption': {'resumed': True, 'host': {'id': 'fixture-host'}}}]
        pauses = []
        def sleep(duration):
            pauses.append(duration)
            self.now += duration
        result = module.resume(self.root, ready=lambda _: True, launch=lambda _: outcomes.pop(0),
                               clock=lambda: self.now, sleep=sleep, budget=600)
        self.assertEqual(result, 'resumed')
        self.assertEqual(pauses, [module.REMOTE_BACKOFF] * 2)

    def test_remote_budget_ends_cleanly_without_a_restart_loop(self):
        self.remote()
        self.assertEqual(self.run_resume(ready=lambda _: False, launch=lambda _: self.fail('boot')), 'remote-not-resumed')
        self.assertEqual(self.now, 30)

    def test_local_cli_string_error_keeps_retrying_without_crashing(self):
        with self.assertRaises(TimeoutError):
            self.run_resume(ready=lambda _: True, launch=lambda _: {'phase': 'error', 'error': 'Operation failed (x).'})

    def test_default_remote_probe_is_a_bounded_tcp_connect(self):
        calls = []
        class Connection:
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
        def connect(address, timeout):
            calls.append((address, timeout))
            return Connection()
        original = module.socket.create_connection
        module.socket.create_connection = connect
        try:
            self.assertTrue(module.reachable(('omnigent.example.invalid', 443)))
        finally:
            module.socket.create_connection = original
        self.assertEqual(calls, [(('omnigent.example.invalid', 443), 10)])

    def test_authorization_failures_stop_without_retry(self):
        for reason in module.STOP_REASONS:
            self.assertEqual(self.run_resume(ready=lambda _: True,
                launch=lambda _: {'resumption': {'reason': reason}}), 'authorization-needs-setup')
        self.assertEqual(self.now, 0)

    def test_wrong_host_never_counts_as_recovered(self):
        self.assertEqual(self.run_resume(ready=lambda _: True,
            launch=lambda _: {'resumption': {'resumed': True, 'host': {'id': 'other'}}}), 'identity-needs-setup')

    def test_changed_receipt_stops_retry(self):
        def launch(_):
            self.receipt.unlink()
            return {}
        self.assertEqual(self.run_resume(ready=lambda _: True, launch=launch), 'connection-changed')

    def test_offline_budget_is_bounded(self):
        with self.assertRaises(TimeoutError):
            self.run_resume(ready=lambda _: False)
        self.assertEqual(self.now, 30)


# What `pi-omnigent boot` answers, as the plugin's own code writes it. These four were captured on 2026-12-18 by
# running the real boot() of the plugin (src/web.mjs, commit beda9dd of 0.3.45-antigravity.0, the first candidate) with its
# real runtime.prepare() in a scratch home: the install step was replaced by one that fails, one that throws, and one
# that reports the maintenance guard's refusal, and for the busy answer another process held initialize.lock.flock.
# `startup` is the status() that boot() reads after the failed prepare(); it never carries a reason.
# Plugin 0.3.53-antigravity.0 changes bin/install-ui.mjs and src/ui-retention.mjs only (the Pi Web 0.26.1 they name); src/web.mjs
# and src/runtime.mjs as in 0.3.51-antigravity.0.
# Plugin 0.3.51-antigravity.0 changes no plugin source from 0.3.50-antigravity.0 (only the Agent Connect pairing and documents).
# Plugin 0.3.50-antigravity.0 changes bin/install-ui.mjs and src/ui-retention.mjs only (the Pi Web 0.25.0 they name); src/web.mjs
# and src/runtime.mjs as in 0.3.49-antigravity.0.
# Plugin 0.3.49-antigravity.0 changes only the combined Pi Web adapter; plugin source as in 0.3.48-antigravity.0.
# Plugin 0.3.48-antigravity.0 changes no plugin source from 0.3.47-antigravity.0 (only its Pi Web adapters and documents).
# Plugin 0.3.47-antigravity.0 keeps src/web.mjs and src/runtime.mjs unchanged from 0.3.46-antigravity.0.
# Kit 0.2.20 bundled 0.3.46-antigravity.0 (commit 78a7033), the source of the 0.3.45-antigravity.0 build bf82010
# with its documents, test data and adapter metadata cleaned (one comment of src/issues.mjs reworded). That build of 0.3.45
# did not touch src/web.mjs or prepare() in src/runtime.mjs, and the answers of
# its prepare() and boot() have the same shape (read from the diff of the archives, which are the same in both functions; they
# were not captured again). Since the build 0aac105 it changed src/common.mjs (the operation lock no longer counts as held when
# its owner was killed and its parent has not collected it: that changes when the busy answer below is given, not what it looks
# like), bin/install-ui.mjs and src/omnigent.py, and since the build c8213d3 the replacement and the rollback (src/replace.mjs,
# src/installer.mjs, src/upgrade.mjs, src/runtime.mjs outside prepare(); the build d23a1eb kept the old copy, the build bf82010
# records a rollback's request before anything moves and says when the old copy could not be kept). The reasons that its replacement adds
# (low-disk, in-use, download-failed, ...) are in the `upgrade` of its status and, as a sentence ending in
# (OMNIGENT_UPGRADE_PENDING), in the issues that labels() reads; the resume script judges by that code.
BUSY = {'initialization': {'ok': False, 'busy': True, 'phase': 'busy',
                           'error': {'code': 'OPERATION_BUSY', 'message': '另一個 Omnigent 操作正在執行，請稍後重試。'}},
        'startup': {'status': 'settings-required'}}
INSTALL_FAILED = {'initialization': {'ok': False, 'phase': 'error', 'issues': [
    'Omnigent dependency installation failed. Check container network access, uv, and registry access, then retry.']},
    'startup': {'status': 'settings-required'}}
PREPARE_THREW = {'initialization': {'phase': 'error', 'reason': 'Omnigent initialization needs attention in Settings.'},
                 'startup': {'status': 'settings-required'}}
MAINTENANCE_REFUSED = {'initialization': {'ok': False, 'phase': 'error', 'issues': [
    'Omnigent maintenance preservation could not be verified (reason: wrong-core-distribution-version-or-path). '
    'Use the reviewed SDK source and retry.']}, 'startup': {'status': 'settings-required'}}
RESUMED = {'initialization': {'ok': True, 'phase': 'needs-verification'},
           'resumption': {'ok': True, 'resumed': True, 'host': {'id': 'fixture-host'}}, 'startup': {'status': 'ready'}}


class PluginAnswerTests(ResumeFixture):
    """The reason a boot failed is in one of three places, and for a failed or busy initialization it is not in the
    one that 0.2.18 looked at (resumption). Every test here feeds resume() the plugin's answer as the plugin writes it."""

    def boots(self, *answers, **kwargs):
        """resume() against answers in turn (the last one repeats); returns (result, number of boots)."""
        queue = list(answers)
        def launch(root):
            self.calls += 1
            return queue.pop(0) if len(queue) > 1 else queue[0]
        result = self.run_resume(ready=lambda _: True, launch=launch, **kwargs)
        return result, self.calls

    def test_a_busy_boot_is_retried_with_the_remote_backoff_and_then_resumes(self):
        # The service lost initialize.lock to Pi Web's boot, which is replacing Omnigent. 0.2.18 gave up at once.
        self.remote()
        self.assertEqual(self.boots(BUSY, BUSY, RESUMED, budget=600), ('resumed', 3))
        self.assertEqual(self.pauses, [module.REMOTE_BACKOFF] * 2)

    def test_a_remote_server_that_stays_busy_ends_cleanly_when_the_budget_does(self):
        self.remote()
        result, calls = self.boots(BUSY, budget=300)
        self.assertEqual(result, 'remote-not-resumed')       # exit 0: Restart=on-failure must not loop on it
        self.assertEqual((calls, self.now), (5, 300))

    def test_an_install_or_replacement_that_did_not_finish_is_retried(self):
        self.remote()
        self.assertEqual(self.boots(INSTALL_FAILED, RESUMED, budget=600), ('resumed', 2))
        self.assertEqual(self.pauses, [module.REMOTE_BACKOFF])

    def test_a_prepare_that_threw_is_retried(self):
        # prepare() threw (a lock helper that is not there, an unreadable state folder): boot() writes only a phase.
        self.remote()
        self.assertEqual(self.boots(PREPARE_THREW, RESUMED, budget=600), ('resumed', 2))

    def test_a_failed_install_never_reaches_the_server(self):
        # Why a retry is safe on a shared server: nothing is signed in to it while the initialization fails.
        for answer in (BUSY, INSTALL_FAILED, PREPARE_THREW):
            self.assertNotIn('resumption', answer)

    def test_the_replacement_seen_from_the_resumption_is_retried_too(self):
        # While the other boot replaces Omnigent, the folder the adapter runs from is not there for a moment.
        self.remote()
        for code in ('DEPENDENCIES_MISSING', 'OMNIGENT_UPGRADE_PENDING', 'OPERATION_BUSY', 'LOCK_UNAVAILABLE'):
            self.calls, self.now, self.pauses[:] = 0, 0, []
            answer = {'initialization': {'ok': True, 'phase': 'needs-verification'},
                      'resumption': {'ok': False, 'resumed': False, 'error': {'code': code}}, 'startup': {'status': 'settings-required'}}
            self.assertEqual(self.boots(answer, RESUMED, budget=600), ('resumed', 2), code)

    def test_the_clis_own_failure_names_its_code_in_the_sentence(self):
        # bin/cli.mjs prints {phase: 'error', error: 'Operation failed (CODE).'} when boot() itself throws.
        self.remote()
        for code, expected in (('LOCK_UNAVAILABLE', ('resumed', 2)), ('OPERATION_BUSY', ('resumed', 2)),
                               ('ENOSPC', ('needs-attention', 1)), ('EACCES', ('needs-attention', 1))):
            self.calls, self.now, self.pauses[:] = 0, 0, []
            failure = {'phase': 'error', 'error': f'Operation failed ({code}).'}
            self.assertEqual(self.boots(failure, RESUMED, budget=600), expected, code)

    def test_the_real_terminal_cases_stay_terminal(self):
        self.remote()
        for answer, expected in (
                (MAINTENANCE_REFUSED, 'needs-attention'),     # the guard refused the Omnigent it found: asking again changes nothing
                ({'initialization': {'phase': 'disabled'}, 'startup': {'status': 'disabled'}}, 'needs-attention'),
                ({'initialization': {'ok': False, 'phase': 'disabled'}}, 'needs-attention'),
                ({'phase': 'disabled'}, 'needs-attention'),           # `pi-omnigent disable`: the CLI's own answer
                ({'initialization': {'ok': False, 'phase': 'needs-setup'}}, 'needs-attention'),
                ({'initialization': {'ok': False, 'phase': 'error', 'error': {'code': 'HOST_NAME_COLLISION'}}}, 'needs-attention'),
                ({'initialization': {'ok': False, 'phase': 'needs-login',
                                     'error': {'code': 'FRESH_LOGIN_REQUIRED', 'message': 'x'}}}, 'authorization-needs-setup'),
                ({'initialization': {'ok': True, 'phase': 'needs-login'},
                  'resumption': {'ok': True, 'resumed': False, 'reason': 'fresh-login-required'}}, 'authorization-needs-setup'),
                ({'initialization': {'phase': 'inactive'}, 'startup': {'status': 'inactive', 'reason': 'native-plugin-disabled'}},
                 'authorization-needs-setup'),
                ({'initialization': {'phase': 'superseded'}, 'startup': {'status': 'superseded', 'reason': 'loaded-copy-too-old'}},
                 'authorization-needs-setup')):
            self.calls, self.now, self.pauses[:] = 0, 0, []
            self.assertEqual(self.boots(answer, RESUMED, budget=600), (expected, 1), answer)
            self.assertEqual((self.now, self.pauses), (0, []), answer)

    def test_the_resumption_decides_when_the_initialization_went_well(self):
        # initialization.ok is true here, so what is wrong is in resumption, and a refusal there is not an unfinished install.
        self.remote()
        answer = {'initialization': {'ok': True, 'phase': 'needs-verification'},
                  'resumption': {'ok': False, 'resumed': False, 'error': {'code': 'HOST_NAME_COLLISION'}},
                  'startup': {'status': 'settings-required'}}
        self.assertEqual(self.boots(answer, RESUMED, budget=600), ('needs-attention', 1))

    def test_a_local_server_retries_every_failure_as_it_always_did(self):
        # The cold-start loop of a local server asks again after 10 s whatever the answer was (except a sign-in that is needed).
        for answer in (BUSY, INSTALL_FAILED, PREPARE_THREW, MAINTENANCE_REFUSED):
            self.calls, self.now, self.pauses[:] = 0, 0, []
            self.assertEqual(self.boots(answer, RESUMED, budget=60), ('resumed', 2), answer)
            self.assertEqual(self.pauses, [10], answer)
        for answer in ({'initialization': {'phase': 'disabled'}}, {}):
            self.calls, self.now, self.pauses[:] = 0, 0, []
            with self.assertRaises(TimeoutError):
                self.boots(answer, budget=60)

    def test_every_place_a_reason_can_be_in_is_read(self):
        self.remote()
        retried = [
            {'resumption': {'reason': 'host_connect_timeout'}},
            {'resumption': {'ok': False, 'error': {'code': 'SERVER_UNREACHABLE'}}},
            {'initialization': {'ok': False, 'phase': 'busy'}},
            {'initialization': {'busy': True}},
            {'initialization': {'ok': False, 'phase': 'error', 'error': {'code': 'OMNIGENT_UPGRADE_PENDING'}}},
            {'initialization': {'ok': False, 'phase': 'error', 'issues': [{'code': 'DEPENDENCIES_MISSING', 'message': 'x'}]}},
            {'initialization': {'ok': False, 'phase': 'error', 'issues': [
                'Omnigent 0.16.0 was not replaced because the disk has less than 1 GiB free (OMNIGENT_UPGRADE_PENDING). Free some space, then retry.']}},
            {'error': {'code': 'ETIMEDOUT'}},
        ]
        for answer in retried:
            self.calls, self.now, self.pauses[:] = 0, 0, []
            self.assertEqual(self.boots(answer, RESUMED, budget=600), ('resumed', 2), answer)

    def test_the_boot_never_runs_past_what_is_left_of_the_budget(self):
        # One boot may take 780 s while the plugin replaces Omnigent, and the budget of the service is 780 s inside
        # TimeoutStartSec=900. A retry that starts late must not take the whole 780 s again: systemd would end the
        # unit in the middle of it, and the restart would start a second boot on the same folder.
        self.remote()
        lock = self.root / 'omnigent/requirements.lock'
        lock.parent.mkdir(parents=True)
        lock.write_text('omnigent==0.23.0 \\\n    --hash=sha256:' + '1' * 64 + '\n')
        self.root.joinpath(*module.TOOL_DIR, 'lib/python3.12/site-packages/omnigent-0.16.0.dist-info').mkdir(parents=True)
        timeouts = []
        def run(command, **kwargs):
            timeouts.append(kwargs['timeout'])
            return subprocess.CompletedProcess(command, 0, stdout=json.dumps(BUSY), stderr='')
        original = module.subprocess.run
        module.subprocess.run = run
        try:
            result = module.resume(self.root, ready=lambda _: True, clock=lambda: self.now, sleep=self.sleep, budget=780)
        finally:
            module.subprocess.run = original
        self.assertEqual(result, 'remote-not-resumed')
        self.assertEqual(timeouts[0], module.BOOT_TIMEOUT_REPLACING)
        self.assertEqual(timeouts, [min(module.BOOT_TIMEOUT_REPLACING, 780 - module.REMOTE_BACKOFF * n) for n in range(len(timeouts))])
        self.assertLessEqual(self.now, 780)
        for started, timeout in zip(range(0, 780, module.REMOTE_BACKOFF), timeouts):
            self.assertLessEqual(started + timeout, 780, 'a boot started at %d s may not run past the budget' % started)

    def test_boot_keeps_its_limit_between_one_second_and_its_own_timeout(self):
        calls = []
        def run(command, **kwargs):
            calls.append(kwargs['timeout'])
            return subprocess.CompletedProcess(command, 0, stdout='{}', stderr='')
        original = module.subprocess.run
        module.subprocess.run = run
        try:
            module.boot(self.root)
            module.boot(self.root, limit=None)
            module.boot(self.root, limit=1000)
            module.boot(self.root, limit=45.5)
            module.boot(self.root, limit=0)
            module.boot(self.root, limit=-3)
        finally:
            module.subprocess.run = original
        self.assertEqual(calls, [module.BOOT_TIMEOUT] * 3 + [45.5, 1, 1])


class BootTimeoutTests(unittest.TestCase):
    """One `pi-omnigent boot` may run long only while the plugin has to install or replace its Omnigent in it: a boot
    that is killed in the middle of the install leaves uv running and the lock free (see BOOT_TIMEOUT_REPLACING)."""
    HERE = Path(__file__).resolve().parents[1]
    LOCK = 'omnigent-client==0.99.0 \\\n    --hash=sha256:' + '0' * 64 + '\nomnigent==0.23.0 \\\n    --hash=sha256:' + '1' * 64 + '\n'

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def lock(self, text=None):
        path = self.root / 'omnigent/requirements.lock'
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(self.LOCK if text is None else text)

    def installed(self, version, name='omnigent'):
        self.root.joinpath(*module.TOOL_DIR, 'lib/python3.12/site-packages', f'{name}-{version}.dist-info').mkdir(parents=True)

    def test_a_boot_that_replaces_the_omnigent_may_use_the_whole_budget(self):
        self.lock()
        self.installed('0.16.0')
        self.assertEqual(module.pinned_omnigent(self.root), '0.23.0')
        self.assertEqual(module.managed_omnigent(self.root), '0.16.0')
        self.assertEqual(module.boot_timeout(self.root), module.BOOT_TIMEOUT_REPLACING)

    def test_a_current_install_keeps_the_old_limit(self):
        self.lock()
        self.installed('0.23.0')
        self.assertEqual(module.boot_timeout(self.root), module.BOOT_TIMEOUT)

    def test_no_install_yet_is_an_install_inside_the_boot(self):
        self.lock()
        self.assertIsNone(module.managed_omnigent(self.root))
        self.assertEqual(module.boot_timeout(self.root), module.BOOT_TIMEOUT_REPLACING)

    def test_the_cores_own_dist_info_decides_and_not_the_other_distributions(self):
        self.lock()
        self.installed('0.23.0')
        self.installed('0.16.0', name='omnigent_client')
        self.installed('0.16.0', name='omnigent_ui_sdk')
        self.assertEqual(module.managed_omnigent(self.root), '0.23.0')
        self.assertEqual(module.boot_timeout(self.root), module.BOOT_TIMEOUT)

    def test_an_unreadable_pin_keeps_the_old_limit(self):
        self.installed('0.16.0')
        self.assertIsNone(module.pinned_omnigent(self.root))
        self.assertEqual(module.boot_timeout(self.root), module.BOOT_TIMEOUT)
        for text in ('', 'certifi==2026.1.1 \\\n', '# omnigent==0.23.0\n', 'omnigent-client==0.23.0\n'):
            self.lock(text)
            self.assertIsNone(module.pinned_omnigent(self.root), text)
            self.assertEqual(module.boot_timeout(self.root), module.BOOT_TIMEOUT, text)

    def test_the_pin_is_read_from_the_lock_the_kit_ships(self):
        pins = (self.HERE / 'lib/pins.sh').read_text()
        wanted = re.search(r'^PIN_OMNIGENT_VERSION=([0-9][0-9A-Za-z.+-]*)', pins, re.MULTILINE).group(1)
        self.lock((self.HERE / 'vendor/omnigent-requirements.lock').read_text())
        self.assertEqual(module.pinned_omnigent(self.root), wanted)

    def test_boot_hands_the_limit_to_the_plugin_command_and_reads_its_answer(self):
        self.lock()
        calls = []
        def run(command, **kwargs):
            calls.append((command, kwargs))
            return subprocess.CompletedProcess(command, 0, stdout='{"resumption": {"resumed": true}}\n', stderr='')
        original = module.subprocess.run
        module.subprocess.run = run
        try:
            self.installed('0.16.0')
            self.assertEqual(module.boot(self.root), {'resumption': {'resumed': True}})
            shutil.rmtree(self.root / 'data')
            self.installed('0.23.0')
            module.boot(self.root)
        finally:
            module.subprocess.run = original
        self.assertEqual([call[0] for call in calls], [[self.root / 'bin/pi-omnigent', 'boot']] * 2)
        self.assertEqual([call[1]['timeout'] for call in calls], [module.BOOT_TIMEOUT_REPLACING, module.BOOT_TIMEOUT])
        self.assertTrue(all(call[1]['capture_output'] and call[1]['text'] for call in calls))

    def test_the_longest_boot_fits_in_the_services_start_timeout(self):
        # woow-native-connection.service: TimeoutStartSec=900 (install.sh). A boot allowed longer than the loop's own
        # budget would be cut by systemd in the middle of the install, which is the case this limit is here to avoid.
        # The value is read from that unit's own text: pi-web.service, which install.sh writes first, has a
        # TimeoutStartSec= of its own (0.2.20), and the first one in the file is no longer this unit's.
        text = (self.HERE / 'install.sh').read_text()
        unit = re.search(r'^ *cat > "\$unitdir/woow-native-connection\.service" <<EOF\n(.*?)^EOF$', text, re.MULTILINE | re.DOTALL)
        self.assertIsNotNone(unit, 'install.sh writes woow-native-connection.service from a here-document')
        self.assertIn('pi-agent-resume.py', unit.group(1))
        started = int(re.search(r'^TimeoutStartSec=(\d+)$', unit.group(1), re.MULTILINE).group(1))
        budget = module.resume.__kwdefaults__['budget']
        self.assertLessEqual(module.BOOT_TIMEOUT_REPLACING, budget)
        self.assertLess(budget, started)

    def test_the_replacing_limit_is_long_and_not_only_short_enough(self):
        # The two tests around this one bound the limit from above (inside the budget, inside the unit's timeout).
        # Nothing bounded it from below: with the constant set back to 180 or to 1, every other test still passed, and
        # the service again cut the plugin's install off in the middle (uv keeps running, the lock is free, the next
        # boot starts a second install on the same folder: docs/OPERATIONS-GOTCHAS.md section 27).
        #   - longer than the ordinary limit, or there would be no reason to have a second one;
        #   - at least 600 s: the plugin gives its own `uv tool install` that long (runCommand timeoutMs in
        #     src/installer.mjs), so a boot that is cut earlier can be cut while uv still has time left;
        #   - not more than the budget of the loop, and the budget under the unit's TimeoutStartSec (the previous test).
        budget = module.resume.__kwdefaults__['budget']
        self.assertGreater(module.BOOT_TIMEOUT_REPLACING, module.BOOT_TIMEOUT)
        self.assertGreaterEqual(module.BOOT_TIMEOUT_REPLACING, 600)
        self.assertLessEqual(module.BOOT_TIMEOUT_REPLACING, budget)
        self.assertEqual(module.BOOT_TIMEOUT, 180, 'the ordinary limit is the one 0.2.18 had')


if __name__ == '__main__':
    unittest.main()
