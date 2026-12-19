#!/usr/bin/env python3
"""rootfs/bin/omnigent-model-options-patch.py on omnigent 0.16.0 and 0.23.0 (docs/OPERATIONS-GOTCHAS.md section 21).

Everything here runs offline, with no omnigent, Pi or Node installed, against files committed in tests/fixtures:

  * omnigent-0.16.0 / 0.23.0-pi_native-credentials.py: the unmodified file of each wheel (omnigent-fixtures.NOTICE.txt
    has the provenance; the SHA-256 and the wheel's RECORD hash are checked below);
  * pi-1.4.0-list-models-*.txt: what `pi --list-models` of Pi 1.4.0 really printed in three situations.

Layers, in the order of the classes:

  A  the fixtures are what the wheels contain
  B  the script: applies, is idempotent, keeps the pristine file, and writes only what hashes to the recorded value
  C  the guards: version gate, anchors, scope, .orig, symlinks, read-only, failed writes, concurrent runs
  D  the 0.23.0 picker as patched, run in a stand-in for the module's globals: upstream's own functions plus the new
     helpers, with `subprocess.run` replaced, so no process is ever started
  E  wiring: the callers still pass what the script takes, and it patches a tree set up the way they set it up
  F  (opt in) the REAL omnigent 0.23.0 package, read only, with config files and a stub `pi`:
         OMNIGENT_023_SITE_PACKAGES=<site-packages of an omnigent 0.23.0 install> OMNIGENT_023_PYTHON=<its python>
  G  (opt in) the same with the REAL Pi CLI, offline, in throwaway directories:
         W0219_PI_NODE=<node> W0219_PI_CLI_JS=<the file that bin.pi names in the package.json of
         @earendil-works/pi-coding-agent, dist/bundle/cli.js for Pi 1.4.0>   (and F's variables)

    python3 -B tests/test_omnigent_model_options_patch.py

F and G are skipped on a machine that has neither. Where CI is set (CI=true or 1), or PA_TEST_REQUIRE_REAL=1, a missing
prerequisite is a FAILURE instead: a skipped layer would let the real Omnigent drift from what these tests assume and the run
would still be green. PA_TEST_REQUIRE_REAL=0 skips them on purpose. tests/ci-real-environment.sh builds the environment
(docs/TESTING.md, "Counts per environment").

Nothing outside the temporary directories is touched: HOME is a temporary directory for every run of the script, and
no run can reach an omnigent install of the machine (the default roots are replaced or never searched).
"""
from __future__ import annotations

import __future__
import ast
import base64
import collections.abc
import dataclasses
import difflib
import errno
import fnmatch
import functools
import hashlib
import importlib.util
import io
import json
import logging
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import textwrap
import types
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
FIX = HERE / 'fixtures'
SCRIPT = ROOT / 'rootfs' / 'bin' / 'omnigent-model-options-patch.py'

# What the wheels contain: SHA-256 of omnigent/harnesses/pi_native/credentials.py, its RECORD entry (urlsafe base64
# without padding) and its size. Pinned here, apart from the script's own table, so that changing one needs changing
# the other.
WHEEL = {
    '0.16.0': ('371b3d604a26d5e1e64bb75fcc99d29b10a1c601edc596ea48ee32e6198d23c5',
               'Nxs9YEom1eHmS7dfzJnSmxChxgHtxZbqSO4y5hmNI8U', 96227),
    '0.23.0': ('7bb4a38dcd4885bc6fd8dce1d7f3788fda5adcb95d7f3a76850715d8b11fd450',
               'e7Sjjc1Ihbxv2Nzh1_N4j9pa3Lldfzp2hQcV2LEf1FA', 96933),
}
# What the script must produce. 0.16.0: the file the fleet's hosts already have (the edition before this one made it).
PATCHED = {
    '0.16.0': '4905f708ae41feb8a12714ea88d36e59a2e2b4a922aacd84ee662f1db0b5ce80',
    '0.23.0': 'b202f315d3535c43f201727134fb4d8c895f3cc02a23ad3cd0d6f89d18b7a9ae',
}
# omnigent 0.23.0's own budget around the ask: the host route's limit, and the node call of enabledModels curation
ROUTE_S, SCOPE_MODELS_S = 15, 3
HELPERS_023 = ('_pi_cli_for_listing', '_pi_keyless_declared_providers', '_pi_listed_models',
               '_pi_with_keyless_declared_models')
VERSIONS = ('0.16.0', '0.23.0')


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_script():
    spec = importlib.util.spec_from_file_location('omnigent_model_options_patch', SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    # The default roots name the machine's own installs; nothing here may ever search them.
    module.DEFAULT_ROOTS = ()
    return module


MOD = load_script()
PRISTINE = {v: (FIX / f'omnigent-{v}-pi_native-credentials.py').read_bytes() for v in VERSIONS}
TABLE_KEYED = (FIX / 'pi-1.4.0-list-models-keyed-only.txt').read_text()
TABLE_OPENAI = (FIX / 'pi-1.4.0-list-models-openai-override.txt').read_text()
TABLE_NONE = (FIX / 'pi-1.4.0-list-models-none.txt').read_text()


class Case(unittest.TestCase):
    """A temporary directory per test, and helpers that build omnigent installs in it."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='momp-'))
        self.addCleanup(self.cleanup)
        self.home = self.tmp / 'home'
        self.home.mkdir()

    def cleanup(self):
        for path, dirs, _files in os.walk(self.tmp):
            for name in dirs:
                try:
                    os.chmod(os.path.join(path, name), 0o755)
                except OSError:
                    pass
        shutil.rmtree(self.tmp, ignore_errors=True)

    def site(self, name: str, version: str, source: bytes | None = None, mode: int = 0o644):
        """A site-packages with omnigent's dist-info (and omnigent_client's, which must not be mistaken for it)."""
        site = self.tmp / name / 'lib' / 'python3.12' / 'site-packages'
        module = site / 'omnigent' / 'harnesses' / 'pi_native' / 'credentials.py'
        module.parent.mkdir(parents=True)
        module.write_bytes(PRISTINE[version] if source is None else source)
        module.chmod(mode)
        (site / f'omnigent-{version}.dist-info').mkdir()
        (site / f'omnigent_client-{version}.dist-info').mkdir()
        return site, module

    def run_cli(self, *args, env=None):
        """The script as the callers run it: a separate process, a temporary HOME, no bytecode."""
        full = {'PATH': os.environ.get('PATH', '/usr/bin:/bin'), 'HOME': str(self.home),
                'PYTHONDONTWRITEBYTECODE': '1'}
        full.update(env or {})
        proc = subprocess.run([sys.executable, '-B', str(SCRIPT), *args], capture_output=True, text=True,
                              env=full, timeout=120)
        return proc.returncode, proc.stdout + proc.stderr

    def run_main(self, *args, env=None):
        """The same in this process, where a failure can be injected. Returns (exit code, output)."""
        out = io.StringIO()
        # A scope inherited from the machine that runs the tests (a Pi Agent host has one) must not leak in.
        with mock.patch.dict(os.environ, {'PI_AGENT_HOME': '', **(env or {})}), redirect_stdout(out):
            code = MOD.main(list(args))
        return code, out.getvalue()

    @staticmethod
    def leftovers(directory: Path):
        return sorted(p.name for p in directory.iterdir() if p.name not in ('credentials.py', 'credentials.py.orig'))


# ---------------------------------------------------------------------------------------------------------------
class A_Fixtures(unittest.TestCase):
    def test_fixtures_are_the_unmodified_wheel_files(self):
        for version, (digest, record, size) in WHEEL.items():
            with self.subTest(version=version):
                data = PRISTINE[version]
                self.assertEqual(len(data), size)
                self.assertEqual(sha(data), digest)
                self.assertEqual(base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b'=').decode(), record)

    def test_the_script_table_agrees_with_the_wheels_and_the_recorded_results(self):
        self.assertEqual(sorted(MOD.RECIPES), sorted(VERSIONS))
        for version in VERSIONS:
            with self.subTest(version=version):
                self.assertEqual(MOD.RECIPES[version].original, WHEEL[version][0])
                self.assertEqual(MOD.RECIPES[version].patched, PATCHED[version])

    def test_real_pi_samples_have_the_shape_the_parser_reads(self):
        self.assertTrue(TABLE_KEYED.startswith('provider  model'))
        self.assertTrue(TABLE_OPENAI.startswith('provider  model'))
        self.assertNotIn('provider  model', TABLE_NONE)
        self.assertEqual({len(line.split()) for line in TABLE_OPENAI.splitlines()}, {6})
        self.assertNotIn('keyless', TABLE_OPENAI + TABLE_KEYED)  # what Pi 1.4.0 does with a provider that has no key


# ---------------------------------------------------------------------------------------------------------------
class B_Apply(Case):
    def test_applies_to_the_pristine_file_of_each_release_and_hashes_to_the_recorded_value(self):
        for version in VERSIONS:
            with self.subTest(version=version):
                site, module = self.site(f'a-{version}', version, mode=0o640)
                module.parent.joinpath('__pycache__').mkdir()
                stale = module.parent / '__pycache__' / 'credentials.cpython-312.pyc'
                stale.write_bytes(b'stale')
                os.utime(module, ns=(1_700_000_000_000_000_000, 1_700_000_000_000_000_000))
                code, out = self.run_cli('--site-packages', str(site))
                self.assertEqual(code, 0, out)
                self.assertEqual(sha(module.read_bytes()), PATCHED[version], out)
                self.assertIn('patched', out)
                backup = module.with_name('credentials.py.orig')
                self.assertEqual(backup.read_bytes(), PRISTINE[version])
                self.assertEqual(stat.S_IMODE(module.stat().st_mode), 0o640)
                self.assertEqual(stat.S_IMODE(backup.stat().st_mode), 0o640)
                self.assertEqual(backup.stat().st_mtime_ns, 1_700_000_000_000_000_000)
                self.assertFalse(stale.exists(), 'the stale bytecode is dropped')
                self.assertEqual(self.leftovers(module.parent), ['__pycache__'])
                source = module.read_text()
                ast.parse(source)
                compile(source, str(module), 'exec')

    def test_the_patched_file_still_has_what_the_acceptance_checks_look_for(self):
        for version in VERSIONS:
            with self.subTest(version=version):
                lines_with = lambda text: sum('list-models' in line for line in text.splitlines())
                self.assertEqual(lines_with(PRISTINE[version].decode()), 0)
                # tests/owned_native_acceptance.py and tests/macos-installer.mjs look for this string, and
                # docs/OPERATIONS-GOTCHAS.md section 21 says `grep -c` is 0 for an unpatched file and 4 for a patched one.
                self.assertEqual(lines_with(MOD.RECIPES[version].build(PRISTINE[version].decode())), 4)

    def test_a_second_run_changes_nothing(self):
        for version in VERSIONS:
            with self.subTest(version=version):
                site, module = self.site(f'b-{version}', version)
                self.assertEqual(self.run_cli('--site-packages', str(site))[0], 0)
                before = (module.read_bytes(), module.stat().st_mtime_ns, module.stat().st_ino)
                pycache = module.parent / '__pycache__'
                pycache.mkdir()
                kept = pycache / 'credentials.cpython-312.pyc'
                kept.write_bytes(b'compiled from the patched file')
                code, out = self.run_cli('--site-packages', str(site))
                self.assertEqual(code, 0)
                self.assertIn('already patched -- no change', out)
                self.assertEqual((module.read_bytes(), module.stat().st_mtime_ns, module.stat().st_ino), before)
                self.assertTrue(kept.exists(), 'nothing was written, so nothing is dropped')

    def test_check_writes_nothing(self):
        for version in VERSIONS:
            with self.subTest(version=version):
                site, module = self.site(f'c-{version}', version)
                before = (module.read_bytes(), module.stat().st_mtime_ns)
                code, out = self.run_cli('--site-packages', str(site), '--check')
                self.assertEqual(code, 0)
                self.assertIn('needs the patch', out)
                self.assertIn('nothing written', out)
                self.assertEqual((module.read_bytes(), module.stat().st_mtime_ns), before)
                self.assertEqual(self.leftovers(module.parent), [])
                self.assertFalse(module.with_name('credentials.py.orig').exists())
                self.assertEqual(self.run_cli('--site-packages', str(site))[0], 0)
                code, out = self.run_cli('--site-packages', str(site), '--check', '--strict')
                self.assertEqual(code, 0)
                self.assertIn('already patched', out)

    def test_both_releases_through_the_tool_dir_the_way_the_start_script_gives_it(self):
        for version in VERSIONS:
            with self.subTest(version=version):
                pa = self.tmp / f'pa-{version}'
                tool = pa / 'data' / 'omnigent-plugin' / 'uv' / 'tools' / 'omnigent'
                site = tool / 'lib' / 'python3.12' / 'site-packages'
                module = site / 'omnigent' / 'harnesses' / 'pi_native' / 'credentials.py'
                module.parent.mkdir(parents=True)
                module.write_bytes(PRISTINE[version])
                (site / f'omnigent-{version}.dist-info').mkdir()
                code, out = self.run_cli('--tool-dir', str(tool), env={'PI_AGENT_HOME': str(pa)})
                self.assertEqual(code, 0, out)
                self.assertIn(f'found omnigent under {tool}', out)
                self.assertEqual(sha(module.read_bytes()), PATCHED[version])

    def test_the_0_16_0_result_is_what_the_fleet_runs_and_a_file_an_earlier_edition_left_converges(self):
        patched = MOD.RECIPES['0.16.0'].build(PRISTINE['0.16.0'].decode())
        self.assertEqual(sha(patched.encode()), PATCHED['0.16.0'])
        self.assertEqual(MOD.RECIPES['0.16.0'].build(patched), patched, 'the recipe is a fixed point')
        earlier = patched.replace('timeout=12,', 'timeout=30,')  # an edition that gave the CLI 30 seconds
        self.assertNotEqual(earlier, patched)
        lines = patched.splitlines()
        spans = {n.name: (n.lineno - 1, n.end_lineno) for n in ast.parse(patched).body
                 if isinstance(n, ast.FunctionDef) and n.name in MOD.TARGETS_016}
        (p0, p1), (a0, a1) = spans['pi_own_login_model_options'], spans['_ambient_pi_model_options']
        swapped = '\n'.join([*lines[:p0], *lines[a0:a1], '', '', *lines[p0:p1], *lines[a1:]]) + '\n'
        self.assertNotEqual(swapped, patched)
        ast.parse(swapped)
        for label, text in (('30 seconds', earlier), ('helper first', swapped)):
            with self.subTest(label=label):
                site, module = self.site('d-' + label.split()[0], '0.16.0', text.encode())
                code, out = self.run_cli('--site-packages', str(site))
                self.assertEqual(code, 0, out)
                self.assertEqual(sha(module.read_bytes()), PATCHED['0.16.0'], out)
                self.assertFalse(module.with_name('credentials.py.orig').exists(),
                                 'a file that is not the pristine release is never kept as the backup')

    def test_check_on_a_file_an_earlier_edition_left_says_it_would_converge_and_writes_nothing(self):
        # The step runs this script with --check (has_check is True); the second wording of --check is the one for a file
        # that an earlier edition of the script patched. Both write nothing: bytes, mtime and inode stay, no .orig, no
        # temporary file, and with --strict the exit status is still 0 (the step reads the output, not the status).
        patched = MOD.RECIPES['0.16.0'].build(PRISTINE['0.16.0'].decode())
        earlier = patched.replace('timeout=12,', 'timeout=30,').encode()
        self.assertNotEqual(earlier, patched.encode())
        site, module = self.site('d-check', '0.16.0', earlier)
        before = (module.read_bytes(), module.stat().st_mtime_ns, module.stat().st_ino)
        for extra in ((), ('--strict',)):
            with self.subTest(extra=extra):
                code, out = self.run_cli('--site-packages', str(site), '--check', *extra)
                self.assertEqual(code, 0, out)
                self.assertIn('would be converged to the current edition', out)
                self.assertIn('--check, nothing written', out)
                self.assertNotIn('needs the patch', out, 'that wording is for a pristine file')
                self.assertEqual((module.read_bytes(), module.stat().st_mtime_ns, module.stat().st_ino), before)
                self.assertEqual(self.leftovers(module.parent), [])
                self.assertFalse(module.with_name('credentials.py.orig').exists())
        code, out = self.run_cli('--site-packages', str(site))
        self.assertEqual(code, 0, out)
        self.assertEqual(sha(module.read_bytes()), PATCHED['0.16.0'])
        code, out = self.run_cli('--site-packages', str(site), '--check', '--strict')
        self.assertEqual(code, 0, out)
        self.assertIn('already patched', out)

    def test_converging_keeps_an_existing_backup_and_refuses_what_is_not_only_the_two_functions(self):
        site, module = self.site('e-keep', '0.16.0', MOD.RECIPES['0.16.0'].build(PRISTINE['0.16.0'].decode())
                                 .replace('timeout=12,', 'timeout=30,').encode())
        backup = module.with_name('credentials.py.orig')
        backup.write_bytes(PRISTINE['0.16.0'])
        self.assertEqual(self.run_cli('--site-packages', str(site))[0], 0)
        self.assertEqual(sha(module.read_bytes()), PATCHED['0.16.0'])
        self.assertEqual(backup.read_bytes(), PRISTINE['0.16.0'])
        # an unrelated edit outside the two functions: the result would not be the validated file
        edited = PRISTINE['0.16.0'] + b'\n# a hand edit\n'
        site, module = self.site('e-edit', '0.16.0', edited)
        code, out = self.run_cli('--site-packages', str(site))
        self.assertEqual(code, 0)
        self.assertIn('would not hash to the recorded', out)
        self.assertEqual(module.read_bytes(), edited)
        self.assertEqual(self.run_cli('--site-packages', str(site), '--strict')[0], 1)


# ---------------------------------------------------------------------------------------------------------------
class C_Guards(Case):
    def refused(self, site, module, *args, snippet, env=None):
        before = module.read_bytes()
        code, out = self.run_cli('--site-packages', str(site), *args, env=env)
        self.assertEqual(code, 0, out)
        self.assertIn(snippet, out)
        self.assertEqual(module.read_bytes(), before, 'nothing may be written')
        self.assertEqual(self.leftovers(module.parent), [])
        self.assertFalse(module.with_name('credentials.py.orig').exists())
        code, _ = self.run_cli('--site-packages', str(site), *args, '--strict', env=env)
        self.assertEqual(code, 1, '--strict turns every refusal into a failure')

    def test_a_release_it_was_not_validated_against_is_skipped_and_named(self):
        for version in ('0.15.9', '0.24.0', '0.26.0', '1.0.0'):
            with self.subTest(version=version):
                site, module = self.site(f'g-{version}', '0.23.0')
                (site / 'omnigent-0.23.0.dist-info').rename(site / f'omnigent-{version}.dist-info')
                self.refused(site, module, snippet=f"omnigent {version} is installed but this patch was validated "
                                                   f"against ['0.16.0', '0.23.0'] -- SKIPPING")

    def test_no_dist_info_is_unknown(self):
        site, module = self.site('g-none', '0.23.0')
        (site / 'omnigent-0.23.0.dist-info').rmdir()
        self.refused(site, module, snippet='omnigent unknown is installed')

    def test_two_dist_infos_are_ambiguous(self):
        site, module = self.site('g-two', '0.23.0')
        (site / 'omnigent-0.16.0.dist-info').mkdir()
        self.refused(site, module, snippet='more than one omnigent dist-info')

    def test_expected_version_narrows_and_never_widens(self):
        site, module = self.site('h-narrow', '0.23.0')
        self.refused(site, module, '--expected-version', '0.16.0', snippet="validated against ['0.16.0']")
        site, module = self.site('h-widen', '0.23.0')
        (site / 'omnigent-0.23.0.dist-info').rename(site / 'omnigent-0.99.0.dist-info')
        self.refused(site, module, '--expected-version', '0.99.0', snippet='validated against []')
        site, module = self.site('h-same', '0.23.0')
        code, out = self.run_cli('--site-packages', str(site), '--expected-version', '0.23.0')
        self.assertEqual(code, 0)
        self.assertEqual(sha(module.read_bytes()), PATCHED['0.23.0'])

    def test_a_file_that_is_not_the_release_it_claims_to_be_is_left_alone(self):
        one_byte = bytearray(PRISTINE['0.23.0'])
        one_byte[5000] ^= 0x01
        cases = {
            'one byte changed': ('0.23.0', bytes(one_byte)),
            'truncated': ('0.23.0', PRISTINE['0.23.0'][:-1000]),
            'a trailing comment': ('0.23.0', PRISTINE['0.23.0'] + b'# hand edit\n'),
            'the 0.16.0 file under a 0.23.0 dist-info': ('0.23.0', PRISTINE['0.16.0']),
            'the 0.23.0 file under a 0.16.0 dist-info': ('0.16.0', PRISTINE['0.23.0']),
            'not UTF-8': ('0.23.0', b'\xff\xfe\x00 not python'),
            'empty': ('0.23.0', b''),
            'does not parse': ('0.16.0', b'def pi_own_login_model_options(:\n'),
            'no picker': ('0.16.0', b'x = 1\n'),
        }
        for label, (version, data) in cases.items():
            with self.subTest(label=label):
                site, module = self.site('i-' + re.sub(r'\W+', '-', label), version, data)
                self.refused(site, module, snippet='leaving it alone')

    def test_a_message_names_both_hashes(self):
        site, module = self.site('i-msg', '0.23.0', PRISTINE['0.23.0'] + b'#\n')
        _, out = self.run_cli('--site-packages', str(site))
        self.assertIn('neither the pristine omnigent 0.23.0 file (7bb4a38dcd48...) nor the patched one (b202f315d353...)',
                      out)

    def test_there_is_nothing_to_patch(self):
        code, out = self.run_cli('--site-packages', str(self.tmp / 'missing'))
        self.assertEqual((code, 'is not a directory' in out), (0, True))
        site, module = self.site('j-gone', '0.23.0')
        module.unlink()
        code, out = self.run_cli('--site-packages', str(site))
        self.assertEqual((code, 'not found under' in out), (0, True))
        self.assertEqual(self.run_cli('--site-packages', str(site), '--strict')[0], 1)
        code, out = self.run_main('--tool-dir', str(self.tmp / 'no-venv'))
        self.assertEqual((code, 'no omnigent install under any of' in out), (0, True))
        self.assertEqual(self.run_main('--tool-dir', str(self.tmp / 'no-venv'), '--strict')[0], 1)

    def test_scope_guard(self):
        pa = self.tmp / 'pa'
        inside = pa / 'tools' / 'omnigent'
        outside = self.tmp / 'owner' / 'omnigent'
        for tool in (inside, outside):
            site = tool / 'lib' / 'python3.12' / 'site-packages'
            (site / 'omnigent' / 'harnesses' / 'pi_native').mkdir(parents=True)
            (site / 'omnigent' / 'harnesses' / 'pi_native' / 'credentials.py').write_bytes(PRISTINE['0.23.0'])
            (site / 'omnigent-0.23.0.dist-info').mkdir()
        module_of = lambda tool: tool / 'lib/python3.12/site-packages/omnigent/harnesses/pi_native/credentials.py'
        # another install is never patched while PI_AGENT_HOME says this one is scoped
        code, out = self.run_main('--tool-dir', str(outside), env={'PI_AGENT_HOME': str(pa)})
        self.assertEqual(code, 0)
        self.assertIn('outside PI_AGENT_HOME', out)
        self.assertEqual(module_of(outside).read_bytes(), PRISTINE['0.23.0'])
        # the first root that qualifies wins, and a root outside is skipped on the way
        code, out = self.run_main('--tool-dir', str(outside), '--tool-dir', str(inside), env={'PI_AGENT_HOME': str(pa)})
        self.assertEqual(sha(module_of(inside).read_bytes()), PATCHED['0.23.0'])
        self.assertEqual(module_of(outside).read_bytes(), PRISTINE['0.23.0'])
        # without a scope the tool dir is simply used
        code, out = self.run_main('--tool-dir', str(outside), env={'PI_AGENT_HOME': ''})
        self.assertEqual(sha(module_of(outside).read_bytes()), PATCHED['0.23.0'])
        # --site-packages names a directory and bypasses the guard (tests and builds)
        other = self.site('k-bypass', '0.23.0')[0]
        code, out = self.run_main('--site-packages', str(other), env={'PI_AGENT_HOME': str(pa)})
        self.assertEqual(sha((other / 'omnigent/harnesses/pi_native/credentials.py').read_bytes()), PATCHED['0.23.0'])

    def test_the_site_packages_of_any_python_3_minor_is_found(self):
        tool = self.tmp / 'minor' / 'omnigent'
        site = tool / 'lib' / 'python3.13' / 'site-packages'
        module = site / 'omnigent' / 'harnesses' / 'pi_native' / 'credentials.py'
        module.parent.mkdir(parents=True)
        module.write_bytes(PRISTINE['0.23.0'])
        (site / 'omnigent-0.23.0.dist-info').mkdir()
        self.assertEqual(self.run_main('--tool-dir', str(tool))[0], 0)
        self.assertEqual(sha(module.read_bytes()), PATCHED['0.23.0'])

    def test_backup_names_that_are_not_a_regular_file_refuse(self):
        for kind in ('dangling symlink', 'symlink to a file', 'directory'):
            with self.subTest(kind=kind):
                site, module = self.site('l-' + kind.split()[0], '0.23.0')
                backup = module.with_name('credentials.py.orig')
                elsewhere = self.tmp / ('elsewhere-' + kind.split()[0])
                if kind == 'dangling symlink':
                    backup.symlink_to(elsewhere)
                elif kind == 'symlink to a file':
                    elsewhere.write_bytes(b'somebody else\'s file')
                    backup.symlink_to(elsewhere)
                else:
                    backup.mkdir()
                code, out = self.run_cli('--site-packages', str(site))
                self.assertEqual(code, 0)
                self.assertIn('is not a regular file', out)
                self.assertEqual(module.read_bytes(), PRISTINE['0.23.0'])
                self.assertEqual(self.leftovers(module.parent), [])
                if kind == 'dangling symlink':
                    self.assertFalse(elsewhere.exists(), 'nothing is written through the symlink')
                elif kind == 'symlink to a file':
                    self.assertEqual(elsewhere.read_bytes(), b"somebody else's file")
                self.assertEqual(self.run_cli('--site-packages', str(site), '--strict')[0], 1)

    def test_a_backup_left_by_another_release_is_replaced_and_a_right_one_is_kept(self):
        site, module = self.site('m-stale', '0.23.0')
        backup = module.with_name('credentials.py.orig')
        backup.write_bytes(PRISTINE['0.16.0'])  # what an in-place upgrade from 0.16.0 leaves behind
        code, out = self.run_cli('--site-packages', str(site))
        self.assertEqual(code, 0, out)
        self.assertIn('replaced a credentials.py.orig left by another release', out)
        self.assertEqual(backup.read_bytes(), PRISTINE['0.23.0'])
        self.assertEqual(sha(module.read_bytes()), PATCHED['0.23.0'])
        self.assertEqual(self.leftovers(module.parent), [])
        site, module = self.site('m-right', '0.23.0')
        backup = module.with_name('credentials.py.orig')
        backup.write_bytes(PRISTINE['0.23.0'])
        os.utime(backup, ns=(1_600_000_000_000_000_000, 1_600_000_000_000_000_000))
        code, out = self.run_cli('--site-packages', str(site))
        self.assertNotIn('replaced', out)
        self.assertNotIn('kept the pristine file', out)
        self.assertEqual(backup.stat().st_mtime_ns, 1_600_000_000_000_000_000, 'a right backup is not rewritten')

    def test_a_module_that_is_a_symlink_is_left_alone(self):
        site, module = self.site('n-link', '0.23.0')
        real = self.tmp / 'real-credentials.py'
        real.write_bytes(module.read_bytes())
        module.unlink()
        module.symlink_to(real)
        code, out = self.run_cli('--site-packages', str(site))
        self.assertEqual(code, 0)
        self.assertIn('is a symlink', out)
        self.assertEqual(real.read_bytes(), PRISTINE['0.23.0'])
        self.assertTrue(module.is_symlink())
        self.assertFalse(module.with_name('credentials.py.orig').exists())

    @unittest.skipIf(os.geteuid() == 0, 'root ignores directory permissions')
    def test_a_read_only_install_is_reported_not_fatal(self):
        site, module = self.site('o-ro', '0.23.0')
        os.chmod(module.parent, 0o555)
        code, out = self.run_cli('--site-packages', str(site))
        self.assertEqual(code, 0)
        self.assertIn('read-only install, patch it at build time', out)
        self.assertEqual(module.read_bytes(), PRISTINE['0.23.0'])
        self.assertEqual(self.run_cli('--site-packages', str(site), '--strict')[0], 1)
        os.chmod(module.parent, 0o755)
        self.assertEqual(self.leftovers(module.parent), [])

    def test_a_failed_replace_leaves_the_original_and_no_temporary_file(self):
        site, module = self.site('p-fail', '0.23.0')
        real_replace = os.replace
        with mock.patch.object(os, 'replace', side_effect=OSError(errno.EIO, 'injected')):
            code, out = self.run_main('--site-packages', str(site))
        self.assertIs(os.replace, real_replace)
        self.assertEqual(code, 0)
        self.assertIn('cannot replace', out)
        self.assertIn('original left in place', out)
        self.assertEqual(module.read_bytes(), PRISTINE['0.23.0'])
        self.assertEqual(self.leftovers(module.parent), [], 'the temporary file is removed on the failure path')
        self.assertEqual(module.with_name('credentials.py.orig').read_bytes(), PRISTINE['0.23.0'])
        with mock.patch.object(os, 'replace', side_effect=OSError(errno.EIO, 'injected')):
            self.assertEqual(self.run_main('--site-packages', str(site), '--strict')[0], 1)
        self.assertEqual(self.run_main('--site-packages', str(site))[0], 0)  # the next run completes it
        self.assertEqual(sha(module.read_bytes()), PATCHED['0.23.0'])

    def test_a_failed_write_of_the_backup_writes_nothing_else(self):
        site, module = self.site('q-fail', '0.23.0')
        with mock.patch.object(MOD, 'ensure_backup', side_effect=OSError(errno.ENOSPC, 'injected')):
            code, out = self.run_main('--site-packages', str(site))
        self.assertEqual(code, 0)
        self.assertIn('cannot prepare', out)
        self.assertEqual(module.read_bytes(), PRISTINE['0.23.0'])
        self.assertEqual(self.leftovers(module.parent), [])

    def test_four_runs_at_once_end_in_one_consistent_state(self):
        for round_ in range(4):
            version = VERSIONS[round_ % 2]
            site, module = self.site(f'r-{round_}', version)
            env = {'PATH': os.environ.get('PATH', '/usr/bin:/bin'), 'HOME': str(self.home), 'PYTHONDONTWRITEBYTECODE': '1'}
            procs = [subprocess.Popen([sys.executable, '-B', str(SCRIPT), '--site-packages', str(site)], env=env,
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) for _ in range(4)]
            outs = [(p.communicate(timeout=120)[0], p.returncode) for p in procs]
            self.assertEqual({rc for _, rc in outs}, {0}, outs)
            self.assertEqual(sha(module.read_bytes()), PATCHED[version], outs)
            self.assertEqual(module.with_name('credentials.py.orig').read_bytes(), PRISTINE[version])
            self.assertEqual(self.leftovers(module.parent), [])


# ---------------------------------------------------------------------------------------------------------------
@dataclasses.dataclass(frozen=True)
class ScopableModel:
    """The same shape as omnigent/harnesses/pi_native/model_scope.py's (checked against the real one in F)."""

    provider: str
    model_id: str
    name: str | None = None

    @property
    def reference(self) -> str:
        return f'{self.provider}/{self.model_id}'


class FakePi:
    """Stands in for subprocess.run: records every call, answers with what it was given."""

    def __init__(self, stdout='', returncode=0, raises=None):
        self.stdout, self.returncode, self.raises, self.calls = stdout, returncode, raises, []

    def __call__(self, argv, **kwargs):
        self.calls.append((list(argv), kwargs))
        if self.raises is not None:
            raise self.raises
        return subprocess.CompletedProcess(argv, self.returncode, self.stdout, '')


class Standin:
    """The picker functions of a credentials.py, executed in a stand-in for that module's globals.

    The functions are the ones in the file (the pristine release's own, and in the patched file the new helpers),
    compiled from their source; the globals they use are the real `json`, `os`, `subprocess`, ... plus a
    ScopableModel, a `scope_models` that the test sets, and the module's own string constants.
    """

    FUNCTIONS = {'_is_str_object_dict', 'global_pi_agent_dir', '_read_json_object', '_pi_enabled_model_patterns',
                 '_pi_own_login_models', 'pi_own_login_model_options', 'pi_own_login_serves_reference', *HELPERS_023}
    CONSTANTS = ('PI_CODING_AGENT_DIR_ENV_VAR', '_PI_PROVIDER_ID', '_PI_OPENAI_PROVIDER_ID',
                 '_PI_COMPLETIONS_PROVIDER_ID', '_PI_MLFLOW_PROVIDER_ID')

    def __init__(self, source: str):
        tree = ast.parse(source)
        self.log = logging.getLogger(f'standin.{id(self)}')
        self.scope_calls = []
        self.scope_impl = lambda patterns, models: []  # Pi and Node are not there: upstream keeps the full inventory
        names = {}
        parts = []
        for node in tree.body:
            if isinstance(node, ast.Assign) and len(node.targets) == 1 and getattr(node.targets[0], 'id', '') in self.CONSTANTS:
                names[node.targets[0].id] = ast.literal_eval(node.value)
            elif isinstance(node, ast.FunctionDef) and node.name in self.FUNCTIONS:
                parts.append(ast.get_source_segment(source, node))
        self.ns = {
            '__name__': 'credentials_standin', 'json': json, 'os': os, 'subprocess': subprocess, 'Path': Path,
            'Mapping': collections.abc.Mapping, 'ScopableModel': ScopableModel,
            '_LOGGER': self.log, 'scope_models': self.scope, **names,
        }
        self.ns['_PI_MANAGED_PROVIDER_IDS'] = frozenset({names['_PI_PROVIDER_ID'], names['_PI_OPENAI_PROVIDER_ID'],
                                                         names['_PI_COMPLETIONS_PROVIDER_ID'], names['_PI_MLFLOW_PROVIDER_ID']})
        code = compile('\n\n\n'.join(parts), 'credentials_standin.py', 'exec', flags=__future__.annotations.compiler_flag,
                       dont_inherit=True)
        exec(code, self.ns)

    def scope(self, patterns, models):
        self.scope_calls.append((list(patterns), list(models)))
        return self.scope_impl(list(patterns), list(models))

    def options(self, root: Path):
        return [(o['id'], o['displayName']) for o in self.ns['pi_own_login_model_options'](root)]


PATCHED_023 = MOD.RECIPES['0.23.0'].build(PRISTINE['0.23.0'].decode())


def write_agent(base: Path, name: str = 'agent', *, auth=None, store=None, models=None, settings=None, raw=None) -> Path:
    root = base / name
    root.mkdir(parents=True, exist_ok=True)
    for file, value in (('auth.json', auth), ('models-store.json', store), ('models.json', models),
                        ('settings.json', settings)):
        if value is not None:
            (root / file).write_text(json.dumps(value))
    for file, text in (raw or {}).items():
        (root / file).write_text(text)
    return root


def provider(models, *, api_key=None):
    spec = {'baseUrl': 'http://127.0.0.1:9/v1', 'api': 'openai-completions',
            'models': [m if isinstance(m, dict) else {'id': m} for m in models]}
    if api_key is not None:
        spec['apiKey'] = api_key
    return spec


class D_PatchedPicker(Case):
    @classmethod
    def setUpClass(cls):
        cls.upstream_source = PRISTINE['0.23.0'].decode()
        cls.patched_source = PATCHED_023

    def pair(self):
        return Standin(self.upstream_source), Standin(self.patched_source)

    def run_picker(self, root, *, stdout='', returncode=0, raises=None, patched=True):
        standin = Standin(self.patched_source if patched else self.upstream_source)
        fake = FakePi(stdout, returncode, raises)
        with mock.patch.object(subprocess, 'run', fake):
            return standin.options(root), fake, standin

    def assert_same_as_upstream(self, root, *, calls, stdout='', returncode=0, raises=None):
        expected, _, _ = self.run_picker(root, patched=False)
        got, fake, _ = self.run_picker(root, stdout=stdout, returncode=returncode, raises=raises)
        self.assertEqual(got, expected)
        self.assertEqual(len(fake.calls), calls)
        return got, fake

    # -- what the patch must not do -----------------------------------------------------------------------------
    def test_the_diff_is_one_line_of_the_picker_and_the_helpers_in_front_of_it(self):
        upstream, patched = ast.parse(self.upstream_source), ast.parse(self.patched_source)
        def key(source, node):
            text = ast.get_source_segment(source, node)
            return (node.name if isinstance(node, (ast.FunctionDef, ast.ClassDef)) else text), text

        before = dict(key(self.upstream_source, n) for n in upstream.body)
        after = dict(key(self.patched_source, n) for n in patched.body)
        self.assertEqual([name for name in after if name not in before], list(HELPERS_023))
        self.assertEqual([name for name in before if name not in after], [])
        self.assertEqual([name for name in before if before[name] != after[name]], ['pi_own_login_model_options'])
        diff = [line for line in difflib.unified_diff(before['pi_own_login_model_options'].splitlines(),
                                                     after['pi_own_login_model_options'].splitlines(), lineterm='', n=0)
                if line.startswith(('+', '-')) and not line.startswith(('+++', '---'))]
        self.assertEqual(diff, ['-    entries = _pi_own_login_models(root)',
                                '+    entries = _pi_with_keyless_declared_models(root, _pi_own_login_models(root))'])
        order = [n.name for n in patched.body if isinstance(n, ast.FunctionDef)]
        self.assertEqual(order[order.index('_pi_cli_for_listing'):order.index('pi_own_login_model_options') + 1],
                         [*HELPERS_023, 'pi_own_login_model_options'])
        self.assertEqual(len(order), len(set(order)), 'no function is defined twice')
        # the launch side and the inventory are upstream's, byte for byte
        for name in ('pi_own_login_serves_reference', '_pi_own_login_models', '_pi_enabled_model_patterns',
                     'global_pi_agent_dir', '_read_json_object'):
            self.assertEqual(before[name], after[name], name)

    def test_nothing_is_started_when_no_provider_is_skipped(self):
        cases = {
            'nothing at all': dict(),
            'only a login and its catalog': dict(auth={'anthropic': {}}, store={'anthropic': {'models': [
                {'id': 'claude-x', 'name': 'Claude X'}]}}),
            'a LiteLLM block, as pi-agent-litellm writes it': dict(models={'providers': {'litellm': provider(
                [{'id': 'api-gateway/gpt-6-sol', 'name': 'GPT six'}, 'qwen3-4b'], api_key='${LITELLM_API_KEY}')}}),
            'the documented dummy key for Ollama': dict(models={'providers': {'ollama': provider(
                ['llama3.2'], api_key='ollama')}}),
            'a !command key': dict(models={'providers': {'vault': provider(['m'], api_key='!cat /secret')}}),
            'a blank-but-not-empty key counts as a key, as upstream counts it': dict(models={'providers': {
                'p': provider(['m'], api_key=' ')}}),
            'a declared provider with a login and no key': dict(auth={'gw': {}}, models={'providers': {
                'gw': provider(['m'])}}),
            'a managed provider id is never ours to list': dict(models={'providers': {'omnigent': provider(['m'])}}),
            'models.json is not JSON': dict(raw={'models.json': '{not json'}),
            'models.json has no providers': dict(models={'other': 1}),
            'providers is a list': dict(models={'providers': [1, 2]}),
            'a provider that is not an object': dict(models={'providers': {'x': 'text', 'y': None, 'z': 3}}),
        }
        for label, config in cases.items():
            with self.subTest(label=label):
                root = write_agent(self.tmp, re.sub(r'\W+', '-', label), **config)
                got, fake = self.assert_same_as_upstream(root, calls=0)
                self.assertEqual(fake.calls, [])

    def test_the_launch_side_does_not_know_what_the_picker_adds(self):
        # pi_own_login_serves_reference() is upstream's and reads the inventory only. That is harmless while Pi runs on
        # its own login (the launch then passes the reference to Pi as it is); it matters only next to an
        # omnigent-managed default provider. Pinned so that a change here is a decision, not a surprise.
        root = write_agent(self.tmp, models={'providers': {'openai': provider([{'id': 'my-local-model', 'name': 'My Local'}])}})
        options, fake, standin = self.run_picker(root, stdout=TABLE_OPENAI)
        self.assertEqual(options, [('openai/my-local-model', 'My Local')])
        self.assertFalse(standin.ns['pi_own_login_serves_reference']('openai/my-local-model', root))

    # -- what it adds -------------------------------------------------------------------------------------------
    def test_a_keyless_provider_makes_one_call_that_names_the_cli_the_dir_and_the_limits(self):
        root = write_agent(self.tmp, models={'providers': {'ollama': provider(['llama3.2'])}})
        stubs = {'omnigent': types.ModuleType('omnigent'), 'omnigent._platform': types.ModuleType('omnigent._platform'),
                 'omnigent.harness_startup_config': types.ModuleType('omnigent.harness_startup_config')}
        stubs['omnigent._platform'].resolve_cli_binary = lambda name: None
        stubs['omnigent.harness_startup_config'].resolve_harness_path = lambda canonical: None
        with mock.patch.dict(sys.modules, stubs):
            got, fake = self.assert_same_as_upstream(root, calls=1, stdout=TABLE_NONE)
        self.assertEqual(got, [])
        argv, kwargs = fake.calls[0]
        self.assertEqual(argv, ['pi', '--list-models'])
        self.assertEqual(kwargs['timeout'], 9)
        # the host route gives up at 15 s and upstream's curation (scope_models, 3 s) runs after the ask when
        # enabledModels is set; layer F reads both numbers from the real package
        self.assertLessEqual(kwargs['timeout'] + SCOPE_MODELS_S + 2, ROUTE_S)
        self.assertIs(kwargs['stdin'], subprocess.DEVNULL)
        self.assertIs(kwargs['check'], False)
        self.assertIs(kwargs['capture_output'], True)
        self.assertEqual(kwargs['env']['PI_CODING_AGENT_DIR'], str(root))
        self.assertEqual({k: v for k, v in kwargs['env'].items() if k != 'PI_CODING_AGENT_DIR'},
                         {k: v for k, v in os.environ.items() if k != 'PI_CODING_AGENT_DIR'})

    def test_the_cli_is_found_the_way_upstream_finds_it_with_pi_as_the_fallback(self):
        root = write_agent(self.tmp, models={'providers': {'ollama': provider(['m'])}})
        standin = Standin(self.patched_source)
        platform, startup = types.ModuleType('omnigent._platform'), types.ModuleType('omnigent.harness_startup_config')
        stubs = {'omnigent': types.ModuleType('omnigent'), 'omnigent._platform': platform,
                 'omnigent.harness_startup_config': startup}
        seen = []
        platform.resolve_cli_binary = lambda name: seen.append(name) or '/opt/pi/bin/pi'
        startup.resolve_harness_path = lambda canonical: seen.append(canonical) or None
        with mock.patch.dict(sys.modules, stubs):
            self.assertEqual(standin.ns['_pi_cli_for_listing'](), '/opt/pi/bin/pi')
            self.assertEqual(seen, ['pi-native', 'pi'])
            startup.resolve_harness_path = lambda canonical: '/custom/pi'
            platform.resolve_cli_binary = lambda name: name
            self.assertEqual(standin.ns['_pi_cli_for_listing'](), '/custom/pi')
            platform.resolve_cli_binary = lambda name: None
            self.assertEqual(standin.ns['_pi_cli_for_listing'](), 'pi')

            def boom(name):
                raise RuntimeError('boom')
            platform.resolve_cli_binary = boom
            self.assertEqual(standin.ns['_pi_cli_for_listing'](), 'pi')
        with mock.patch.dict(sys.modules, {'omnigent': None, 'omnigent._platform': None}):
            self.assertEqual(standin.ns['_pi_cli_for_listing'](), 'pi', 'omnigent not importable: bare pi')

    def test_it_adds_the_declared_models_pi_reports_and_nothing_pi_merely_lists(self):
        # models.json as in the real run behind the sample table: openai (a built-in provider) overridden with its own
        # model and no apiKey, with OPENAI_API_KEY in the environment; a provider with no key at all; one with a key.
        root = write_agent(self.tmp, models={'providers': {
            'openai': provider([{'id': 'my-local-model', 'name': 'My Local'}]),
            'keyless': provider(['m-keyless', {'id': 'm-keyless-2', 'name': 'Keyless Two'}]),
            'keyed': provider(['m-keyed'], api_key='dummy')}})
        table = TABLE_OPENAI + 'keyed     m-keyed                   128K     16.4K    no        no    \n'
        expected, _, _ = self.run_picker(root, patched=False)
        options, fake, _ = self.run_picker(root, stdout=table)
        self.assertEqual(expected, [('keyed/m-keyed', 'm-keyed')])
        self.assertEqual(options, [('keyed/m-keyed', 'm-keyed'), ('openai/my-local-model', 'My Local')])
        self.assertEqual(len(fake.calls), 1)
        self.assertNotIn('openai/gpt-4', [o[0] for o in options], "Pi's built-in catalog is not what models.json declares")

    def test_several_skipped_providers_share_one_call_and_keep_declared_names(self):
        root = write_agent(self.tmp, models={'providers': {
            'a': provider([{'id': 'a1', 'name': 'A One'}, 'a2']), 'b': provider(['b1']), 'c': provider(['c1'])}})
        table = ('provider  model  context  max-out  thinking  images\n'
                 'a         a1     128K     16.4K    no        no\n'
                 'a         a2     128K     16.4K    no        no\n'
                 'b         b-undeclared  128K  16.4K  no  no\n'
                 'c         c1     128K     16.4K    no        no\n')
        options, fake, _ = self.run_picker(root, stdout=table)
        self.assertEqual(options, [('a/a1', 'A One'), ('a/a2', 'a2'), ('c/c1', 'c1')])
        self.assertEqual(len(fake.calls), 1)

    def test_a_row_listed_twice_or_declared_twice_is_added_once(self):
        root = write_agent(self.tmp, models={'providers': {'a': provider(['a1', 'a1'])}})
        table = 'provider  model  x  y  z  w\na  a1  1  2  3  4\na  a1  1  2  3  4\n'
        options, _, _ = self.run_picker(root, stdout=table)
        self.assertEqual(options, [('a/a1', 'a1')])

    def test_only_the_rows_under_the_header_are_models(self):
        root = write_agent(self.tmp, models={'providers': {'a': provider(['a1', 'No', 'models'])}})
        cases = {
            'the notice Pi prints with nothing configured': TABLE_NONE,
            'nothing': '',
            'only the header': 'provider  model  context  max-out  thinking  images\n',
            'rows before the header': 'a  a1  1  2  3  4\nprovider  model  context  max-out  thinking  images\n',
            'rows of another width': 'provider  model  context  max-out  thinking  images\na  a1\na  a1  1  2  3  4  5\n',
            'a header that is not Pi\'s': 'name  model  context\na  a1  1\n',
            'the notice as a model called No/models': 'No models available. Use /login to log in.\n',
            'ANSI-looking noise': '\x1b[2Jprovider\n',
        }
        for label, stdout in cases.items():
            with self.subTest(label=label):
                options, fake, _ = self.run_picker(root, stdout=stdout)
                self.assertEqual(options, [], label)
                self.assertEqual(len(fake.calls), 1)

    def test_every_failure_of_the_cli_leaves_upstreams_list_and_logs_no_output(self):
        root = write_agent(self.tmp, auth={'anthropic': {}}, store={'anthropic': {'models': [{'id': 'c', 'name': 'C'}]}},
                           models={'providers': {'ollama': provider(['llama3.2'])}})
        table = 'provider  model  context  max-out  thinking  images\nollama  llama3.2  1  2  3  4\nSECRET-MARKER\n'
        failures = {
            'a non-zero exit, even with a table': dict(stdout=table, returncode=1),
            'a timeout': dict(raises=subprocess.TimeoutExpired(['pi'], 9)),
            'no such file': dict(raises=FileNotFoundError(errno.ENOENT, 'SECRET-MARKER')),
            'not executable': dict(raises=PermissionError(errno.EACCES, 'SECRET-MARKER')),
            'a subprocess error': dict(raises=subprocess.SubprocessError('SECRET-MARKER')),
            'something unexpected': dict(raises=RuntimeError('SECRET-MARKER')),
        }
        for label, kwargs in failures.items():
            with self.subTest(label=label):
                standin = Standin(self.patched_source)
                with mock.patch.object(subprocess, 'run', FakePi(**kwargs)), self.assertLogs(standin.log, 'DEBUG') as logs:
                    got = standin.options(root)
                self.assertEqual(got, [('anthropic/c', 'C')], label)
                self.assertNotIn('SECRET-MARKER', '\n'.join(logs.output))
        with mock.patch.object(subprocess, 'run', FakePi(stdout=table)):
            ok = Standin(self.patched_source).options(root)
        self.assertEqual(ok, [('anthropic/c', 'C'), ('ollama/llama3.2', 'llama3.2')])

    def test_odd_shapes_in_models_json_never_raise(self):
        weird = {'providers': {
            'str': 'text', 'none': None, 'list': [], 'num': 0,
            'nomodels': {'baseUrl': 'x'}, 'modelsnotlist': {'models': {'id': 'a'}},
            'badentries': {'models': [1, None, 'x', [], {'id': 5}, {'id': ''}, {'name': 'n'}, {'id': 'ok', 'name': 7}]},
            'zero': {'apiKey': 0, 'models': [{'id': 'z1'}]}, 'null': {'apiKey': None, 'models': [{'id': 'n1'}]},
            'empty': {'apiKey': '', 'models': [{'id': 'e1'}]}}}
        root = write_agent(self.tmp, models=weird)
        table = ('provider  model  c  m  t  i\nbadentries  ok  1  2  3  4\nzero  z1  1  2  3  4\nnull  n1  1  2  3  4\n'
                 'empty  e1  1  2  3  4\nnomodels  anything  1  2  3  4\n')
        options, fake, _ = self.run_picker(root, stdout=table)
        self.assertEqual(options, [('badentries/ok', 'ok'), ('empty/e1', 'e1'), ('null/n1', 'n1'), ('zero/z1', 'z1')])
        self.assertEqual(len(fake.calls), 1)

    def test_enabled_models_curation_sees_the_added_rows(self):
        root = write_agent(self.tmp, models={'providers': {'openai': provider([{'id': 'my-local-model', 'name': 'My Local'}])}},
                           settings={'enabledModels': ['openai/my-*']})
        standin = Standin(self.patched_source)
        standin.scope_impl = lambda patterns, models: [m for m in models if any(fnmatch.fnmatch(m.reference, p) for p in patterns)]
        with mock.patch.object(subprocess, 'run', FakePi(TABLE_OPENAI)):
            self.assertEqual(standin.options(root), [('openai/my-local-model', 'My Local')])
        self.assertEqual([m.reference for m in standin.scope_calls[0][1]], ['openai/my-local-model'])
        self.assertEqual(standin.scope_calls[0][0], ['openai/my-*'])
        # a curation that matches nothing (or cannot run) keeps the full inventory, the added rows included
        for impl in (lambda patterns, models: [], lambda patterns, models: [m for m in models if m.provider == 'none']):
            standin = Standin(self.patched_source)
            standin.scope_impl = impl
            with mock.patch.object(subprocess, 'run', FakePi(TABLE_OPENAI)):
                self.assertEqual(standin.options(root), [('openai/my-local-model', 'My Local')])
        # no patterns: the curation is not asked at all
        root = write_agent(self.tmp, 'nocuration', models={'providers': {'openai': provider(['my-local-model'])}})
        standin = Standin(self.patched_source)
        with mock.patch.object(subprocess, 'run', FakePi(TABLE_OPENAI)):
            self.assertEqual(standin.options(root), [('openai/my-local-model', 'my-local-model')])
        self.assertEqual(standin.scope_calls, [])

    def test_the_sample_of_a_real_pi_1_4_0_run_with_a_keyless_provider(self):
        # keyed + an unset ${ENV} + no key at all, as in tests/fixtures/pi-1.4.0-list-models-keyed-only.txt
        root = write_agent(self.tmp, models={'providers': {
            'keyed': provider(['m-keyed'], api_key='dummy'), 'envkey': provider(['m-envkey-unset'], api_key='${NO_SUCH_VAR}'),
            'keyless': provider(['m-keyless', {'id': 'm-keyless-2', 'name': 'Keyless Two'}])}})
        got, fake = self.assert_same_as_upstream(root, calls=1, stdout=TABLE_KEYED)
        self.assertEqual(got, [('envkey/m-envkey-unset', 'm-envkey-unset'), ('keyed/m-keyed', 'm-keyed')])
        # upstream lists the unset-env one although Pi cannot use it; the patch adds nothing for `keyless`, as Pi lists none

    def test_the_default_agent_dir_follows_pi_coding_agent_dir_as_upstream_does(self):
        root = write_agent(self.tmp, 'envdir', models={'providers': {'ollama': provider(['m'])}})
        standin = Standin(self.patched_source)
        fake = FakePi('provider  model  a  b  c  d\nollama  m  1  2  3  4\n')
        with mock.patch.object(subprocess, 'run', fake), mock.patch.dict(os.environ, {'PI_CODING_AGENT_DIR': str(root)}):
            got = [(o['id'], o['displayName']) for o in standin.ns['pi_own_login_model_options']()]
        self.assertEqual(got, [('ollama/m', 'm')])
        self.assertEqual(fake.calls[0][1]['env']['PI_CODING_AGENT_DIR'], str(root))


# ---------------------------------------------------------------------------------------------------------------
class E_Wiring(Case):
    """How the script is reached. Since 0.2.19 the callers are not this script but the one step that applies all of the
    kit's Omnigent patches (rootfs/bin/omnigent-apply-patches.py); these pin that the step reaches it, first, the way
    it was reached before: by the tool's own Python, with a tool dir, and without an option it does not take."""

    def read(self, relative):
        return (ROOT / relative).read_text(encoding='utf-8')

    def test_install_sh_wire_copies_the_script(self):
        self.assertRegex(self.read('install.sh'), r'for f in [^\n]*\bomnigent-model-options-patch\.py\b')

    def test_the_start_script_runs_the_step_with_the_tools_own_python_and_only_a_tool_dir(self):
        text = self.read('rootfs/bin/pi-web-start.sh')
        self.assertRegex(text, r'"\$PY" "\$\{PI_AGENT_HOME\}/bin/omnigent-apply-patches\.py" \\\n\s+--tool-dir '
                               r'"\$\{PI_AGENT_HOME\}/data/omnigent-plugin/uv/tools/omnigent"')

    def test_the_plugin_hook_runs_the_step_with_a_tool_dir_and_a_limit(self):
        text = self.read('rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs')
        self.assertIn("'omnigent-apply-patches.py'", text)
        self.assertIn("'--tool-dir'", text)
        self.assertIn('timeoutMs: 120_000', text)

    def test_the_step_runs_this_script_first_and_hands_it_check(self):
        # has_check is True since 0.2.19: the script reports "needs the patch" / "would be converged ..." under --check
        # and writes nothing (class B pins both wordings), so the step may run it in --check mode. It is not host-loaded.
        step = self.read('rootfs/bin/omnigent-apply-patches.py')
        self.assertRegex(step, r'PATCHES = \(\s*\("omnigent-model-options-patch\.py", False, True,')

    def test_the_callers_arguments_are_all_this_script_takes(self):
        code, out = self.run_cli('--help')
        self.assertEqual(code, 0)
        for flag in ('--tool-dir', '--site-packages', '--expected-version', '--check', '--strict'):
            self.assertIn(flag, out)


# ---------------------------------------------------------------------------------------------------------------
PROBE = r'''
import importlib.util, json, sys
from pathlib import Path
sys.dont_write_bytecode = True
out = {}
for label, path in (("upstream", sys.argv[1]), ("patched", sys.argv[2])):
    spec = importlib.util.spec_from_file_location("omnigent.harnesses.pi_native.credentials_" + label, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    out[label] = {"managed": sorted(module._PI_MANAGED_PROVIDER_IDS)}
    for root in sys.argv[3:]:
        out[label][root] = [[o["id"], o["displayName"]] for o in module.pi_own_login_model_options(Path(root))]
    if label == "patched":
        import dataclasses
        from omnigent.harnesses.pi_native.model_scope import ScopableModel
        out["scopable"] = [[f.name for f in dataclasses.fields(ScopableModel)], ScopableModel("p", "m").reference]
print(json.dumps(out))
'''

STUB_PI = '''#!/bin/sh
# a stand-in for `pi`: logs how it was called and prints the table it was given
echo "argv=$* dir=$PI_CODING_AGENT_DIR" >> "$STUB_LOG"
if [ -n "$STUB_TABLE" ]; then cat "$STUB_TABLE"; fi
exit "${STUB_RC:-0}"
'''


def reference_install():
    site, python = os.environ.get('OMNIGENT_023_SITE_PACKAGES'), os.environ.get('OMNIGENT_023_PYTHON')
    if site and python and Path(site, 'omnigent-0.23.0.dist-info').is_dir() and os.access(python, os.X_OK):
        return Path(site), python
    return None


def real_layers_required():
    """True where a layer that needs a real library must run. The same rule as the shell suites: the value of
    PA_TEST_REQUIRE_REAL when it is not empty, else the value of CI; 1 and true require it, anything else (0) does not."""
    return (os.environ.get('PA_TEST_REQUIRE_REAL') or os.environ.get('CI', '')) in ('1', 'true')


def real_layer(available, reason):
    """unittest.skipUnless for a layer that needs a real library, except where those layers are required: then a test
    whose prerequisite is missing FAILS with the reason instead of being skipped."""
    if available or not real_layers_required():
        return unittest.skipUnless(available, reason)

    def decorate(test):
        @functools.wraps(test)
        def missing(self, *args, **kwargs):
            self.fail(f'{reason}: this layer is required here (PA_TEST_REQUIRE_REAL=1 or CI is set), build the environment with '
                      'tests/ci-real-environment.sh or set PA_TEST_REQUIRE_REAL=0 to skip it on purpose')
        return missing
    return decorate


class RealPackage(Case):
    """The real omnigent 0.23.0, read only: the patched copy of its module is loaded under another name."""

    def build(self):
        site, python = reference_install()
        real = site / 'omnigent' / 'harnesses' / 'pi_native' / 'credentials.py'
        self.assertEqual(sha(real.read_bytes()), WHEEL['0.23.0'][0], 'the reference install is the pristine 0.23.0')
        copy, module = self.site('real', '0.23.0', real.read_bytes())
        self.assertEqual(self.run_cli('--site-packages', str(copy))[0], 0)
        self.assertEqual(sha(module.read_bytes()), PATCHED['0.23.0'])
        probe = self.tmp / 'probe.py'
        probe.write_text(PROBE)
        stub = self.tmp / 'stubbin'
        stub.mkdir()
        (stub / 'pi').write_text(STUB_PI)
        (stub / 'pi').chmod(0o755)
        return python, real, module, probe, stub

    def probe(self, python, real, module, probe, roots, *, path_dirs, extra_env=None):
        env = {'HOME': str(self.home), 'PATH': ':'.join([*path_dirs, '/usr/bin', '/bin']), 'PYTHONDONTWRITEBYTECODE': '1',
               **(extra_env or {})}
        proc = subprocess.run([python, '-B', '-I', str(probe), str(real), str(module), *map(str, roots)],
                              capture_output=True, text=True, env=env, timeout=180)
        self.assertEqual(proc.returncode, 0, proc.stderr[-2000:])
        return json.loads(proc.stdout)

    def configs(self):
        return {
            'keyed': write_agent(self.tmp, 'cfg-keyed', models={'providers': {'litellm': provider(
                [{'id': 'api-gateway/gpt-6-sol', 'name': 'GPT six'}, 'qwen3-4b'], api_key='${LITELLM_API_KEY}')}}),
            'keyless': write_agent(self.tmp, 'cfg-keyless', models={'providers': {'ollama': provider(['llama3.2'])}}),
            'override': write_agent(self.tmp, 'cfg-override', models={'providers': {
                'openai': provider([{'id': 'my-local-model', 'name': 'My Local'}]), 'keyless': provider(['m-keyless'])}}),
        }

    @real_layer(reference_install(), 'set OMNIGENT_023_SITE_PACKAGES and OMNIGENT_023_PYTHON (layer F)')
    def test_the_limit_of_the_ask_fits_the_real_packages_budget(self):
        site, _python = reference_install()
        hosts = (site / 'omnigent' / 'server' / 'routes' / 'hosts.py').read_text(encoding='utf-8')
        scope = (site / 'omnigent' / 'harnesses' / 'pi_native' / 'model_scope.py').read_text(encoding='utf-8')
        route = float(re.search(r'^_MODEL_OPTIONS_TIMEOUT_S = ([0-9.]+)$', hosts, re.M).group(1))
        scoped = [float(n) for n in re.findall(r'^\s+timeout=([0-9.]+),$', scope, re.M)]
        self.assertEqual((route, scoped), (float(ROUTE_S), [float(SCOPE_MODELS_S)]), 'the numbers this test file assumes')
        cap = int(re.search(r'timeout=(\d+),', MOD.HELPERS_023).group(1))
        self.assertLessEqual(cap + SCOPE_MODELS_S + 2, ROUTE_S)

    @real_layer(reference_install(), 'set OMNIGENT_023_SITE_PACKAGES and OMNIGENT_023_PYTHON (layer F)')
    def test_real_module_with_config_files_and_a_stub_pi(self):
        python, real, module, probe, stub = self.build()
        configs = self.configs()
        log = self.tmp / 'stub.log'
        table = self.tmp / 'table.txt'
        roots = list(configs.values())
        for label, text in (('Pi lists nothing', 'provider  model  context  max-out  thinking  images\n'),
                            ('Pi lists the openai override', TABLE_OPENAI),
                            ('the notice, as when nothing is configured', TABLE_NONE)):
            with self.subTest(label=label):
                table.write_text(text)
                log.write_text('')
                out = self.probe(python, real, module, probe, roots, path_dirs=[str(stub)],
                                 extra_env={'STUB_LOG': str(log), 'STUB_TABLE': str(table)})
                self.assertEqual(out['upstream']['managed'], out['patched']['managed'])
                self.assertEqual(out['upstream']['managed'], sorted(Standin(PATCHED_023).ns['_PI_MANAGED_PROVIDER_IDS']))
                self.assertEqual(out['scopable'], [[f.name for f in dataclasses.fields(ScopableModel)], 'p/m'],
                                 "the stand-in ScopableModel has the real one's shape")
                for key, root in configs.items():
                    up, pa = out['upstream'][str(root)], out['patched'][str(root)]
                    adds = [['openai/my-local-model', 'My Local']] if key == 'override' and text is TABLE_OPENAI else []
                    self.assertEqual([row for row in up if row not in pa], [], key)
                    self.assertEqual([row for row in pa if row not in up], adds, key)
                    self.assertEqual(len(up), 2 if key == 'keyed' else 0, key)
                calls = log.read_text().splitlines()
                self.assertEqual(len(calls), 2, 'one call per config that has a keyless provider, none for the keyed one')
                self.assertEqual(sorted(c.split(' dir=')[1] for c in calls), sorted(str(configs[k]) for k in ('keyless', 'override')))
                self.assertTrue(all(c.startswith('argv=--list-models dir=') for c in calls))

    @real_layer(reference_install(), 'set OMNIGENT_023_SITE_PACKAGES and OMNIGENT_023_PYTHON (layer F)')
    def test_real_module_when_pi_fails_or_is_missing(self):
        python, real, module, probe, stub = self.build()
        configs = self.configs()
        roots = list(configs.values())
        log = self.tmp / 'stub.log'
        for label, extra, dirs in (('pi exits 3', {'STUB_RC': '3', 'STUB_LOG': str(log)}, [str(stub)]),
                                   ('no pi on PATH', {}, [])):
            with self.subTest(label=label):
                out = self.probe(python, real, module, probe, roots, path_dirs=dirs, extra_env=extra)
                for root in roots:
                    self.assertEqual(out['patched'][str(root)], out['upstream'][str(root)])

    @real_layer(reference_install() and os.environ.get('W0219_PI_NODE') and os.environ.get('W0219_PI_CLI_JS'),
                'set W0219_PI_NODE and W0219_PI_CLI_JS as well (layer G)')
    def test_real_module_with_the_real_pi_cli_offline(self):
        python, real, module, probe, stub = self.build()
        node, cli = os.environ['W0219_PI_NODE'], os.environ['W0219_PI_CLI_JS']
        bin_dir = self.tmp / 'realpibin'
        bin_dir.mkdir()
        (bin_dir / 'pi').write_text(f'#!/bin/sh\nexec "{node}" "{cli}" "$@"\n')
        (bin_dir / 'pi').chmod(0o755)
        configs = self.configs()
        roots = [configs['keyless'], configs['override']]
        out = self.probe(python, real, module, probe, roots, path_dirs=[str(bin_dir)],
                         extra_env={'PI_OFFLINE': '1', 'PI_TELEMETRY': '0', 'OPENAI_API_KEY': 'dummy-not-a-real-key'})
        keyless, override = (out['patched'][str(r)] for r in roots)
        self.assertEqual(keyless, [], 'Pi 1.4.0 does not list a provider declared without a key, so nothing is added')
        self.assertEqual(override, [['openai/my-local-model', 'My Local']], 'a declared model of a provider Pi serves is added')
        self.assertEqual(out['upstream'][str(roots[1])], [])
        # and without the environment key Pi serves neither provider: nothing is added
        out = self.probe(python, real, module, probe, roots, path_dirs=[str(bin_dir)],
                         extra_env={'PI_OFFLINE': '1', 'PI_TELEMETRY': '0'})
        self.assertEqual([out['patched'][str(r)] for r in roots], [[], []])


if __name__ == '__main__':
    unittest.main(verbosity=2)
