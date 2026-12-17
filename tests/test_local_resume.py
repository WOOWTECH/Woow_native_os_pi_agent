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


class RecoveryTests(unittest.TestCase):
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

    def write(self):
        self.receipt.write_text(json.dumps(self.proof))

    def sleep(self, duration):
        self.now += duration

    def run_resume(self, **kwargs):
        return module.resume(self.root, clock=lambda: self.now, sleep=self.sleep, budget=30, **kwargs)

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

    def remote(self):
        self.proof['server'] = 'https://omnigent.example.invalid'
        self.write()

    def test_remote_persistent_failures_stop_after_one_boot(self):
        # Host-name collisions, a refused SDK, a disabled plugin or the CLI's
        # string error must not become a signed-in retry every few seconds.
        self.remote()
        for data in ({'resumption': {'ok': False, 'error': {'code': 'HOST_NAME_COLLISION'}}},
                     {'resumption': {'ok': False, 'error': {'code': 'MAINTENANCE_PRESERVATION_REQUIRED'}}},
                     {'initialization': {'phase': 'disabled'}, 'startup': {'status': 'disabled'}},
                     {'initialization': {'ok': False, 'phase': 'error'}, 'startup': {'status': 'settings-required'}},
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
        text = (self.HERE / 'install.sh').read_text()
        started = int(re.search(r'^TimeoutStartSec=(\d+)', text, re.MULTILINE).group(1))
        budget = module.resume.__kwdefaults__['budget']
        self.assertLessEqual(module.BOOT_TIMEOUT_REPLACING, budget)
        self.assertLess(budget, started)


if __name__ == '__main__':
    unittest.main()
