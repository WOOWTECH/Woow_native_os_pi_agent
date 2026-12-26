#!/usr/bin/env python3
"""Source-only controller contracts; synthetic metadata, no SDK or installer."""
import contextlib
import importlib.util
import io
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import tracemalloc
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('owned_ci_controller', ROOT / 'scripts/owned-ubuntu-acceptance-ci.py')
controller = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(controller)


def raw_json(value):
    return (json.dumps(value, sort_keys=True, indent=2) + '\n').encode()


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def row(root, name):
    raw = (root / name).read_bytes()
    mode = (root / name).stat().st_mode & 0o777
    return dict(path=name, sha256=digest(raw), bytes=len(raw), mode=mode,
                gitMode='100755' if mode == 0o755 else '100644',
                gitBlob=hashlib.sha1(b'blob ' + str(len(raw)).encode() + b'\0' + raw).hexdigest())


class SyntheticAuthority:
    """Independent temp-only documents. Never final authority or a real driver."""
    def __init__(self, root):
        self.root = root
        root.chmod(0o700)  # Clear a temporary parent's inherited setgid bit; do not weaken private().
        self.lock = json.loads((ROOT / controller.LOCK).read_text())
        installer = json.loads((ROOT / 'tests/owned-native-acceptance.lock.json').read_text())
        names = [r['path'] for r in installer['files']]
        names += ['tests/owned-native-acceptance.lock.json', 'scripts/build-piweb-artifact.sh']
        for name in names:
            self.copy(name)
        roles = {
            'driver': ['tests/owned_native_acceptance.py'],
            'supervisor': ['tests/owned_acceptance_supervisor.py'],
            'controller': ['scripts/owned-ubuntu-acceptance-ci.py'],
            'procHelpers': ['tests/synthetic_proc.py'],
            'custodyHelpers': ['tests/synthetic_custody.py'],
            'fixtures': ['tests/fixtures/owned_acceptance_child.py'],
            'safetySuites': ['tests/build-macos-pkg.sh', 'tests/node-sha256.sh', 'tests/test_owned_native_acceptance.py', 'tests/test_owned_ci_authority.py'],
            'workflows': ['.github/workflows/deployment-ci.yml', '.github/workflows/macos-installer.yml', '.github/workflows/owned-ubuntu-acceptance.yml', '.github/workflows/release.yml'],
            'packaging': ['scripts/build-macos-pkg.sh'],
            'docs': ['docs/NODE-INSTALL-RECOVERY.md', 'docs/OWNED-NATIVE-ACCEPTANCE.md', 'docs/OWNED-UBUNTU-GENUINE-CI.md',
                     'docs/TESTING.md', 'docs/plans/2026-11-22-owned-native-acceptance.md',
                     'docs/plans/2026-11-22-owned-ubuntu-genuine-ci.md'],
            'compatibilityEntries': ['tests/smoke.sh'],
        }
        roles = {key: sorted(value) for key, value in roles.items()}
        for name in sorted({n for names in roles.values() for n in names}):
            if name.startswith('tests/synthetic_'):
                self.write(name, b'# SYNTHETIC temp-only source; never executed.\n')
            else:
                self.copy(name)
        fields = {k: '/' + k for k in (
            'schema', 'scope', 'status', 'piwebArtifactSha256', 'runToken',
            'sourceAuthoritySha256', 'supervisor', 'teardownVerified', 'privateRootRetained',
            'realUbuntuAcceptance', 'realWSL2Acceptance', 'providerAcceptance', 'rebootAcceptance',
            'baseSourceReference', 'sourceLockSha256', 'pluginSha256')}
        self.invocation = {
            'schema': 'owned-driver-invocation/v1', 'custodyMode': 'synthetic-custody',
            'argv': ['{python}', '-B', '{driver}', '--mode', 'acceptance', '--platform', 'ubuntu',
                     '--supervisor', '{custody_mode}', '--parent', '{parent}',
                     '--piweb-artifact', '{artifact}', '--piweb-artifact-sha256', '{artifact_sha256}',
                     '--deadline-seconds', '1800', '--fixture-run-token', '{run_token}',
                     '--fixture-source-authority', '{authority_sha256}'],
            'receiptContract': {'schema': 'owned-driver-receipt-contract/v1', 'schemaValue': 1,
                                'scopeValue': 'owned-platform-scenario',
                                'completedStatus': 'OWNED_SCENARIO_COMPLETED',
                                'filePattern': 'native-acceptance-*.receipt.json', 'fields': fields},
        }
        self.freeze = {'schema': 'owned-component-source/v1', 'classification': 'SYNTHETIC_FIXTURE',
                       'files': [], 'roles': roles, 'sourceRowsSha256': ''}
        self.refresh()

    def write(self, name, raw, mode=0o644):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
        path.chmod(mode)

    def copy(self, name):
        path = ROOT / name
        self.write(name, path.read_bytes(), path.stat().st_mode & 0o777)

    def refresh(self):
        names = sorted({n for names in self.freeze['roles'].values() for n in names})
        self.freeze['files'] = [row(self.root, n) for n in names]
        self.freeze['sourceRowsSha256'] = digest(json.dumps(
            self.freeze['files'], sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode())
        fraw = raw_json(self.freeze)
        # A real in-memory source tar of these synthetic fixture inputs. Never final authority.
        stream = io.BytesIO()
        with tarfile.open(fileobj=stream, mode='w:gz') as tar:
            for item in self.freeze['files']:
                raw = (self.root / item['path']).read_bytes()
                member = tarfile.TarInfo(item['path'])
                member.size, member.mode, member.mtime = len(raw), item['mode'], 0
                tar.addfile(member, io.BytesIO(raw))
        self.synthetic_archive = stream.getvalue()
        archive = {'sha256': digest(self.synthetic_archive), 'bytes': len(self.synthetic_archive),
                   'memberCount': len(names), 'sourceRowsSha256': self.freeze['sourceRowsSha256']}
        self.handoff = {'schema': 'owned-component-handoff/v1', 'classification': 'SYNTHETIC_FIXTURE',
                        'freezeSha256': digest(fraw), 'archive': archive, 'roles': self.freeze['roles'],
                        'closure': names, 'invocation': self.invocation}
        self.publish()

    def publish(self):
        """Re-pin mutated temp documents, without repairing their semantic disagreements."""
        names = [r['path'] for r in self.freeze['files']]
        fraw = raw_json(self.freeze)
        self.handoff['freezeSha256'] = digest(fraw)
        self.write('tests/owned-acceptance-component-source.json', fraw)
        self.write('tests/owned-acceptance-component-handoff.json', raw_json(self.handoff))
        pin = lambda name: {k: v for k, v in row(self.root, name).items() if k in ('path', 'sha256', 'bytes', 'mode')}
        self.lock.update(status='COMPOSED', componentSource={
            'freeze': pin('tests/owned-acceptance-component-source.json'),
            'handoff': pin('tests/owned-acceptance-component-handoff.json'),
            'files': self.freeze['files'], 'fileCount': len(names),
            'sourceRowsSha256': self.freeze['sourceRowsSha256'], 'roles': self.freeze['roles'],
            'archive': self.handoff['archive']})
        self.write(controller.LOCK, raw_json(self.lock))

    def state_and_receipt(self):
        authority = controller.verify_authority(self.root)
        state = {'sourceAuthority': authority, 'candidateCommit': 'a' * 40, 'candidateTree': 'b' * 40,
                 'runToken': 'c' * 64,
                 'runner': {'CI_REPOSITORY': 'synthetic/fixture', 'CI_RUN_ID': '123', 'CI_RUN_ATTEMPT': '1'}}
        receipt = {'schema': 1, 'scope': 'owned-platform-scenario', 'status': 'OWNED_SCENARIO_COMPLETED',
                   'piwebArtifactSha256': 'd' * 64, 'runToken': state['runToken'],
                   'sourceAuthoritySha256': authority['authoritySha256'], 'supervisor': 'synthetic-custody',
                   'teardownVerified': True, 'privateRootRetained': False,
                   'realUbuntuAcceptance': False, 'realWSL2Acceptance': False,
                   'providerAcceptance': False, 'rebootAcceptance': False,
                   'baseSourceReference': controller.BASE_COMMIT,
                   'sourceLockSha256': controller.INSTALLER['sha256'],
                   # Match the driver's reviewed installer inputs, independently of
                   # the receipt consumer's version constant.
                   'pluginSha256': json.loads((ROOT / 'tests/owned-native-acceptance.lock.json').read_text())['pluginSha256']}
        return state, receipt


class AuthorityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.fixture = SyntheticAuthority(Path(self.temp.name))

    def test_uncomposed_interim_cannot_admit_a_target(self):
        self.fixture.lock['status'] = 'COMPOSITION_PENDING'
        self.fixture.write(controller.LOCK, raw_json(self.fixture.lock))
        with self.assertRaisesRegex(controller.Hold, 'COMPOSITION_PENDING'):
            controller.verify_authority(self.fixture.root)

    def test_the_review_record_says_what_the_label_says(self):
        # The label opens the release. The only explanation of it is this page, which no other check reads.
        label = controller.verify_authority(ROOT)['classification']
        page = (ROOT / 'docs/OWNED-DRAFT-AUTHORITY-REVIEW.md').read_text(encoding='utf-8')
        record = page.split('\n## Review record\n', 1)[1].split('\n## ', 1)[0].strip()
        pending = 'Not complete at this commit: the recorded classification is still `DRAFT_SOURCE_ONLY`.'
        self.assertIn('**No person has reviewed the source changes in this release.**', page)
        if label == 'DRAFT_SOURCE_ONLY':
            self.assertEqual(record, pending)
        else:
            self.assertEqual(label, 'AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY', 'the page says that no person reviewed it')
            self.assertNotIn('Not complete', record)
            # The controller compares this commit with the one that is released. It reads the whole page, not only the record.
            for text in (record, page):
                self.assertEqual(len(re.findall('^Last reviewed commit: `[a-f0-9]{40}`$', text, re.M)), 1)
            self.assertEqual(len(re.findall('^Accepted by the repository owner on 20[0-9]{2}-[0-9]{2}-[0-9]{2}', record, re.M)), 1)

    def test_the_review_page_is_about_the_release_that_version_names(self):
        """What `release` asks of the real page on the day of the tag. It fails while the page describes an earlier release."""
        version = (ROOT / 'VERSION').read_text().strip()
        problems = controller.review_page_problems((ROOT / controller.REVIEW).read_text(encoding='utf-8'), version)
        self.assertEqual(problems, [], '%s is not about %s, the release that VERSION names: %s. It was written for another release. Rewrite its '
                         'title and its "Accepted by the repository owner" sentence for %s; `release` refuses the tag until it does.'
                         % (controller.REVIEW, version, '; '.join(problems), version))

    def test_current_composition_binds_the_release_source(self):
        proof = controller.verify_authority(ROOT)
        self.assertEqual(proof['custodyMode'], 'owned-subreaper')
        self.assertIn('tests/test_owned_custody_runtime_p2.py', proof['roles']['safetySuites'])
        for name in ('tests/antigravity-installer.sh', 'tests/antigravity-session.test.mjs', 'tests/artifact-manifest.test.mjs',
                     'tests/pi-web-preview-live.mjs', 'tests/pi-web-semver.mjs', 'tests/cli-wrappers.sh', 'tests/node-sha256.sh', 'tests/build-macos-pkg.sh'):
            self.assertIn(name, proof['roles']['safetySuites'])
        self.assertIn('docs/NODE-INSTALL-RECOVERY.md', proof['roles']['docs'])
        self.assertEqual(proof['roles']['packaging'], ['scripts/build-macos-pkg.sh'])
        self.assertIn('.github/workflows/macos-installer.yml', proof['roles']['workflows'])
        self.assertIn('.github/workflows/release.yml', proof['roles']['workflows'])

    def classify(self, freeze, handoff=None):
        self.fixture.freeze['classification'] = freeze
        self.fixture.handoff['classification'] = handoff or freeze
        self.fixture.publish()

    def test_draft_source_cannot_authorize_a_target(self):
        self.classify('DRAFT_SOURCE_ONLY')
        with mock.patch.object(controller, 'git', side_effect=AssertionError('must refuse before Git/target')):
            with self.assertRaisesRegex(controller.Hold, 'DRAFT_AUTHORITY_NOT_REVIEWED'):
                controller.source_identity('a' * 40, source=self.fixture.root)

    def test_operational_classifications_pass_the_gate_and_stay_visible(self):
        for name in ('REVIEWED_SOURCE_ONLY', 'AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY'):
            with self.subTest(name):
                self.classify(name)
                self.assertEqual(controller.verify_authority(self.fixture.root)['classification'], name)
                with mock.patch.object(controller, 'git', side_effect=AssertionError('reached the head probe')):
                    with self.assertRaisesRegex(AssertionError, 'reached the head probe'):
                        controller.source_identity('a' * 40, source=self.fixture.root)

    def test_unknown_or_disagreeing_classification_is_refused(self):
        for pair in (('AI_REVIEWED_SOURCE_ONLY', None), ('OWNER_ACCEPTED_SOURCE_ONLY', None), ('', None),
                     ('AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY', 'REVIEWED_SOURCE_ONLY'),
                     ('DRAFT_SOURCE_ONLY', 'AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY')):
            with self.subTest(pair):
                self.classify(*pair)
                with self.assertRaisesRegex(controller.Hold, 'COMPONENT_SCHEMA'):
                    controller.verify_authority(self.fixture.root)

    def git(self, *args):
        return subprocess.run(['/usr/bin/git', '-C', str(self.fixture.root), '-c', 'user.name=fixture', '-c', 'user.email=fixture@example.invalid',
                               '-c', 'commit.gpgsign=false', *args], env=controller.MINIMAL, check=True, capture_output=True, text=True).stdout.strip()

    def commit(self):
        if not (self.fixture.root / '.git').exists():
            self.git('init', '-q')
        self.git('add', '-A')
        self.git('commit', '-q', '--allow-empty', '-m', 'fixture')
        return self.git('rev-parse', 'HEAD')

    def record(self, *commits, line='Last reviewed commit: `%s`\n', title=None, accepted=None):
        """The synthetic review page: a title and the owner's acceptance that name the version in VERSION, then the commits."""
        version = (self.fixture.root / 'VERSION').read_text().strip()
        title = '# Source authority of %s: who reviewed it\n\n' % version if title is None else title
        accepted = ('Accepted by the repository owner on 2026-01-02: to merge this change and publish it as\n'
                    '%s if every check passes.\n' % version) if accepted is None else accepted
        self.fixture.write(controller.REVIEW, (title + ''.join(line % name for name in commits) + '\n' + accepted).encode())

    def release_answer(self):
        """`release` as release.yml runs it, on the synthetic checkout as it is now (committed first): exit code and output."""
        result = subprocess.run(['/usr/bin/python3', '-I', '-S', '-B', 'scripts/owned-ubuntu-acceptance-ci.py', 'release', self.commit()],
                                cwd=self.fixture.root, capture_output=True, text=True)
        return result.returncode, result.stdout + result.stderr

    def test_release_tag_is_built_only_with_the_controllers_own_consent(self):
        """The real first step of release.yml, with the real controller, in a checkout of synthetic documents."""
        import yaml
        steps = yaml.safe_load((ROOT / '.github/workflows/release.yml').read_text())['jobs']['artifact']['steps']
        guard, = [step['run'] for step in steps if step.get('name') == 'Require the source release version']
        version = (ROOT / 'VERSION').read_text().strip()

        def passes(ref='v' + version, kind='tag', head=None, says=''):
            result = subprocess.run(['/bin/bash', '-e', '-c', guard], cwd=self.fixture.root, capture_output=True, text=True, env={
                'PATH': '/usr/bin:/bin', 'REQUESTED_VERSION': '', 'GITHUB_REF_TYPE': kind, 'GITHUB_REF_NAME': ref,
                'GITHUB_SHA': head or self.commit()})
            self.assertIn(says, result.stdout + result.stderr)
            return result.returncode == 0

        for label in controller.OPERATIONAL:
            reviewed = self.commit()
            self.record(reviewed)
            self.classify(label)
            self.assertTrue(passes(says=label), label)
            self.assertFalse(passes(ref='v0.0.1'), 'a tag that is not this version')
            self.assertFalse(passes(head='a' * 40, says='CHECKOUT_NOT_PR_HEAD'))
        head = self.commit()
        self.fixture.write('left-over', b'x')
        self.assertFalse(passes(head=head, says='DIRTY_CHECKOUT'))
        (self.fixture.root / 'left-over').unlink()
        # A commit after the freeze that touches a bound file: the label alone would still say yes.
        for name, code in (('install.sh', 'IMMUTABLE_SOURCE_DRIFT'), ('docs/TESTING.md', 'SOURCE_PIN_DRIFT')):
            original, mode = (self.fixture.root / name).read_bytes(), (ROOT / name).stat().st_mode & 0o777
            self.fixture.write(name, original + b'\n', mode)
            self.assertFalse(passes(says=code), name)
            self.fixture.write(name, original, mode)
        self.assertTrue(passes(), 'back to the frozen bytes')
        freeze = (self.fixture.root / controller.FREEZE).read_bytes()
        self.classify('DRAFT_SOURCE_ONLY')
        self.assertFalse(passes(says='DRAFT_AUTHORITY_NOT_REVIEWED'))
        self.assertTrue(passes(kind='branch', ref='a-branch', says='DRAFT_AUTHORITY_NOT_REVIEWED'), 'trial builds stay possible')
        self.fixture.write(controller.FREEZE, freeze)
        self.assertFalse(passes(says='METADATA_PIN_DRIFT'), 'only the label was changed')
        self.classify('SYNTHETIC_FIXTURE')
        self.assertFalse(passes(says='SYNTHETIC_AUTHORITY_NOT_OPERATIONAL'))

    def test_release_differs_from_the_last_reviewed_commit_only_in_the_record_of_the_review(self):
        """What no hash binds (most documents and suites, some packaging scripts) could change without a new freeze."""
        archive, unbound = 'tests/owned-acceptance-component-source.tar.gz', 'scripts/unbound.py'
        self.classify(controller.OPERATIONAL[0])
        self.fixture.write(unbound, b'# reviewed, and bound by no hash\n' * 20)
        before = self.commit()
        self.fixture.write(archive, b'the archive at the review')
        reviewed = self.commit()

        def answer(says):
            result = subprocess.run(['/usr/bin/python3', '-I', '-S', '-B', 'scripts/owned-ubuntu-acceptance-ci.py', 'release', self.commit()],
                                    cwd=self.fixture.root, capture_output=True, text=True)
            self.assertEqual((result.returncode, result.stdout + result.stderr), (0 if says in controller.OPERATIONAL else 1, mock.ANY))
            self.assertIn(says, result.stdout + result.stderr)

        # All five files of the record may change, and only those.
        self.record(reviewed)
        self.classify(controller.OPERATIONAL[1])
        self.fixture.write(archive, b'the archive of the release')
        answer(controller.OPERATIONAL[1])
        self.assertEqual(set(self.git('diff', '--name-only', reviewed, 'HEAD').splitlines()), controller.REVIEW_FILES)
        original = (self.fixture.root / unbound).read_bytes()
        for raw, mode in ((original + b'# one line more\n', 0o644), (original, 0o755)):
            self.fixture.write(unbound, raw, mode)
            answer('CHANGED_AFTER_REVIEW')
        self.fixture.write(unbound, original)
        answer(controller.OPERATIONAL[1])
        # Renamed to one of the five that was not there before: Git would list only the new name.
        self.record(before)
        (self.fixture.root / unbound).rename(self.fixture.root / archive)
        answer('CHANGED_AFTER_REVIEW')
        self.fixture.write(unbound, original)
        # Added under a name that is one of the five after trimming, or two of them when read line by line.
        self.record(reviewed)
        for name in (' ' + controller.REVIEW, archive + ' ', controller.LOCK + '\n' + archive):
            self.fixture.write(name, b'')
            answer('CHANGED_AFTER_REVIEW')
            (self.fixture.root / name).unlink()
        answer(controller.OPERATIONAL[1])
        # The page has to name exactly one commit, in full, and it has to be part of what is released.
        beside = self.git('commit-tree', reviewed + '^{tree}', '-p', before, '-m', 'never merged')
        for commits, says in (((), 'REVIEWED_COMMIT_NOT_NAMED'), ((reviewed, before), 'REVIEWED_COMMIT_NOT_NAMED'), ((reviewed[:12],), 'REVIEWED_COMMIT_NOT_NAMED'),
                              ((beside,), 'REVIEWED_COMMIT_NOT_IN_HISTORY'), (('0' * 40,), 'GIT_IDENTITY')):
            self.record(*commits)
            answer(says)
        self.record(reviewed)
        answer(controller.OPERATIONAL[1])

    def many_files(self, count=116):
        """Paths of 53 bytes: 116 of them, with the NUL after each, are 6264 bytes of `git diff -z --name-only` (git() once took 4096)."""
        return ['scripts/unbound-%03d-%s.py' % (number, 'x' * 30) for number in range(count)]

    def test_release_names_the_cause_when_more_files_changed_than_4096_bytes_of_names(self):
        """The release candidate of 0.2.19 changed 116 files since the last review. The hold read GIT_IDENTITY, not CHANGED_AFTER_REVIEW."""
        self.classify(controller.OPERATIONAL[1])
        reviewed = self.commit()
        self.record(reviewed)
        self.assertEqual(self.release_answer()[0], 0, 'only the record of the review changed')
        names = self.many_files()
        for name in names:
            self.fixture.write(name, b'# changed after the review\n')
        code, output = self.release_answer()
        listing = self.git('diff', '-z', '--name-only', '--no-renames', reviewed, 'HEAD')
        self.assertGreater(len(listing), 4096, 'the list that Git printed is longer than the old limit')
        self.assertEqual(listing.count('\0'), len(names) + 1)
        self.assertEqual((code, 'HOLD: release: CHANGED_AFTER_REVIEW' in output, 'GIT_IDENTITY' in output), (1, True, False), output)
        # With the other files of the record changed as well, the answer is the same: the files outside the record decide.
        self.classify(controller.OPERATIONAL[0])
        self.fixture.write('tests/owned-acceptance-component-source.tar.gz', b'the archive of the release')
        code, output = self.release_answer()
        self.assertEqual((code, 'HOLD: release: CHANGED_AFTER_REVIEW' in output, 'GIT_IDENTITY' in output), (1, True, False), output)
        # One file that is not in the record is enough, and when the long list is gone only the record has changed.
        for name in names[1:]:
            (self.fixture.root / name).unlink()
        code, output = self.release_answer()
        self.assertEqual((code, 'HOLD: release: CHANGED_AFTER_REVIEW' in output), (1, True), output)
        (self.fixture.root / names[0]).unlink()
        code, output = self.release_answer()
        self.assertEqual((code, output.startswith('release: ' + controller.OPERATIONAL[0] + ' ')), (0, True), output)

    def test_a_long_list_of_dirty_files_is_a_dirty_checkout(self):
        """`git status --porcelain` is as long as the number of files: the cause is DIRTY_CHECKOUT, whatever its size."""
        self.classify(controller.OPERATIONAL[1])
        head = self.commit()
        for name in self.many_files():
            self.fixture.write(name, b'# not committed\n')
        status = self.git('status', '--porcelain', '--untracked-files=normal')
        self.assertGreater(len(status), 4096)
        result = subprocess.run(['/usr/bin/python3', '-I', '-S', '-B', 'scripts/owned-ubuntu-acceptance-ci.py', 'release', head],
                                cwd=self.fixture.root, capture_output=True, text=True)
        self.assertEqual((result.returncode, 'HOLD: release: DIRTY_CHECKOUT' in result.stderr, 'GIT_IDENTITY' in result.stderr), (1, True, False), result.stderr)

    def test_git_is_read_up_to_the_bound_and_a_longer_answer_is_a_hold_of_its_own(self):
        head = self.commit()
        root = self.fixture.root
        self.assertGreaterEqual(controller.GIT_OUTPUT_MAXIMUM, 1 << 20, 'a few MiB, not the 4 KiB of before')
        self.assertLessEqual(controller.GIT_OUTPUT_MAXIMUM, 16 << 20, 'still a bound')
        written = len(head) + 1  # `git rev-parse HEAD` prints the name and a newline
        with mock.patch.object(controller, 'GIT_OUTPUT_MAXIMUM', written):
            self.assertEqual(controller.git('rev-parse', 'HEAD', source=root), head, 'exactly the bound is accepted')
        with mock.patch.object(controller, 'GIT_OUTPUT_MAXIMUM', written - 1):
            with self.assertRaises(controller.Hold) as caught:
                controller.git('rev-parse', 'HEAD', source=root)
        self.assertEqual(str(caught.exception), 'GIT_OUTPUT_TOO_LARGE: `git rev-parse` printed more than 40 bytes; this check accepts at most 40 and stops reading there.')
        # Git failing is still GIT_IDENTITY, whatever it printed, and an answer longer than 4096 bytes is no longer one.
        with self.assertRaises(controller.Hold) as caught:
            controller.git('merge-base', '0' * 40, head, source=root)
        self.assertEqual(str(caught.exception), 'GIT_IDENTITY')
        for name in self.many_files():
            self.fixture.write(name, b'x\n')
        self.git('add', '-A')
        self.assertGreater(len(controller.git('diff', '--cached', '--name-only', source=root)), 4096)
        with mock.patch.object(controller, 'GIT_OUTPUT_MAXIMUM', 4096):
            with self.assertRaises(controller.Hold) as caught:
                controller.git('diff', '--cached', '--name-only', source=root)
        self.assertRegex(str(caught.exception), r'^GIT_OUTPUT_TOO_LARGE: `git diff` printed more than 4096 bytes; this check accepts at most 4096 and stops reading there\.$')

    def test_release_holds_with_the_code_of_the_bound_when_the_change_list_is_longer_than_it(self):
        """The whole route, `release`, with the bound set below the list: a hold that says what was too long, not GIT_IDENTITY."""
        self.classify(controller.OPERATIONAL[1])
        reviewed = self.commit()
        self.record(reviewed)
        for name in self.many_files():
            self.fixture.write(name, b'# changed after the review\n')
        head = self.commit()
        with mock.patch.object(controller, 'SOURCE', self.fixture.root), mock.patch.object(controller, 'GIT_OUTPUT_MAXIMUM', 4096), \
             contextlib.redirect_stderr(io.StringIO()) as err:
            self.assertEqual(controller.release(head), 1)
        self.assertRegex(err.getvalue(), r'^HOLD: release: GIT_OUTPUT_TOO_LARGE: `git diff` printed more than 4096 bytes; this check accepts at most 4096 and stops reading there\.\n$')
        with mock.patch.object(controller, 'SOURCE', self.fixture.root), contextlib.redirect_stderr(io.StringIO()) as err:
            self.assertEqual(controller.release(head), 1)
        self.assertEqual(err.getvalue(), 'HOLD: release: CHANGED_AFTER_REVIEW\n')

    def test_git_reads_no_more_than_one_byte_past_the_bound_and_leaves_no_git_running(self):
        """The hold says the check "accepts at most" so many bytes "and stops reading there": it does, and Git is ended."""
        self.commit()
        root = self.fixture.root
        self.fixture.write('big.bin', b'x' * (3 << 20))
        self.git('add', 'big.bin')
        real_read, real_popen, started, got = os.read, subprocess.Popen, [], []

        def counting(fd, size):
            data = real_read(fd, size)
            if started and fd == started[0].stdout.fileno():
                got.append(len(data))
            return data

        def tracking(*args, **kwargs):
            started.append(real_popen(*args, **kwargs))
            return started[-1]

        began = time.monotonic()
        with mock.patch.object(controller, 'GIT_OUTPUT_MAXIMUM', 1000), mock.patch.object(controller.os, 'read', side_effect=counting), \
             mock.patch.object(controller.subprocess, 'Popen', side_effect=tracking):
            with self.assertRaises(controller.Hold) as caught:
                controller.git('cat-file', 'blob', ':big.bin', source=root)
        self.assertEqual(str(caught.exception), 'GIT_OUTPUT_TOO_LARGE: `git cat-file` printed more than 1000 bytes; this check accepts at most 1000 and stops reading there.')
        self.assertEqual(sum(got), 1001, 'the bound and one byte, of three MiB that Git was going to print')
        self.assertIsNotNone(started[0].poll(), 'Git was ended and collected')
        self.assertLess(time.monotonic() - began, 5)
        # The same file, with room: all of it is read, and a bound that is exactly the length accepts it.
        size = 3 << 20
        with mock.patch.object(controller, 'GIT_OUTPUT_MAXIMUM', size):
            self.assertEqual(len(controller.git('cat-file', 'blob', ':big.bin', source=root)), size)
        with mock.patch.object(controller, 'GIT_OUTPUT_MAXIMUM', size - 1):
            with self.assertRaisesRegex(controller.Hold, 'GIT_OUTPUT_TOO_LARGE'):
                controller.git('cat-file', 'blob', ':big.bin', source=root)

    def test_a_git_command_that_hangs_is_ended_after_the_time_it_is_given(self):
        """Not `git` itself, which would leave a child behind: a process that prints one line and then sleeps, standing in for it."""
        real_popen, started = subprocess.Popen, []

        def hangs(argv, **kwargs):
            started.append(real_popen([sys.executable, '-I', '-S', '-B', '-c', 'import time; print("started", flush=True); time.sleep(60)'], **kwargs))
            return started[-1]

        began = time.monotonic()
        with mock.patch.object(controller, 'GIT_SECONDS', 0.5), mock.patch.object(controller.subprocess, 'Popen', side_effect=hangs):
            with self.assertRaises(subprocess.TimeoutExpired):
                controller.git('rev-parse', 'HEAD', source=self.fixture.root)
        self.assertIsNotNone(started[0].poll(), 'the process was ended and collected')
        self.assertLess(time.monotonic() - began, 10)
        # One that has printed everything and does not exit is ended the same way.
        started.clear()

        def lingers(argv, **kwargs):
            started.append(real_popen([sys.executable, '-I', '-S', '-B', '-c', 'import sys, time; sys.stdout.write("done\\n"); sys.stdout.close(); time.sleep(60)'], **kwargs))
            return started[-1]

        with mock.patch.object(controller, 'GIT_SECONDS', 1.5), mock.patch.object(controller.subprocess, 'Popen', side_effect=lingers):
            with self.assertRaises(subprocess.TimeoutExpired):
                controller.git('rev-parse', 'HEAD', source=self.fixture.root)
        self.assertIsNotNone(started[0].poll())

    def test_release_wants_the_review_page_to_name_the_version_of_the_release(self):
        """A page left over from the release before must not open a tag: its title and the owner's acceptance name VERSION."""
        version = (self.fixture.root / 'VERSION').read_text().strip()
        self.classify(controller.OPERATIONAL[1])
        reviewed = self.commit()
        self.record(reviewed)
        self.assertEqual(self.release_answer()[0], 0, 'a page of this release')
        older = '0.0.1' if version != '0.0.1' else '0.0.2'
        old_title = '# Source authority of %s: who reviewed it\n\n' % older
        old_accepted = 'Accepted by the repository owner on 2026-12-15: to merge this change and publish it as\n%s if every check passes.\n' % older
        title_says = 'its title "Source authority of %s: who reviewed it" does not name %s' % (older, version)
        sentence_says = 'its "Accepted by the repository owner on 2026-12-15" sentence does not name %s' % version
        for what, kwargs, says in (('the title only', dict(title=old_title), (title_says,)),
                                   ('the sentence only', dict(accepted=old_accepted), (sentence_says,)),
                                   ('both', dict(title=old_title, accepted=old_accepted), (title_says, sentence_says))):
            self.record(reviewed, **kwargs)
            code, output = self.release_answer()
            self.assertEqual(code, 1, what)
            # The message is plain: what is wrong, in which file, against which version, and what to do.
            for text in ('HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION', controller.REVIEW + ' is not about ' + version + ', the release that VERSION names',
                         'It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for ' + version, *says):
                self.assertIn(text, output, what)
            if len(says) == 1:
                self.assertNotIn(title_says if says == (sentence_says,) else sentence_says, output, what)
        # An acceptance that names another release as well is the acceptance of that release too, however it is put.
        start = 'Accepted by the repository owner on 2026-12-15: to merge this change and publish it as\n'
        for what, accepted, other in (
                ('this release and the one before', start + '%s and %s if every check passes.\n' % (older, version), older),
                ('the one before, with this one to follow', start + '%s (%s to follow).\n' % (older, version), older),
                ('this release and the next', start + '%s, then 99.0.0, if every check passes.\n' % version, '99.0.0'),
                ('this release and its candidate', start + '%s (not %s-rc.1) if every check passes.\n' % (version, version), version + '-rc.1')):
            self.record(reviewed, accepted=accepted)
            code, output = self.release_answer()
            self.assertEqual((code, 'HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION' in output, 'also names ' + other in output), (1, True, True), (what, output))
            self.assertNotIn('does not name', output, what)
        # Other releases are fine anywhere else on the page: what changed since the one before, what a later release replaces.
        self.record(reviewed, accepted=start + '%s if every check passes.\n\nSince %s this page says more, and %s replaces it.\n' % (version, older, '99.0.0'))
        self.assertEqual(self.release_answer()[0], 0)
        # The version in the next release's page is not enough either when it is only part of a longer one.
        for other in (version + '0', version + '.1', version + '-rc.1', '1' + version):
            self.record(reviewed, title='# Source authority of %s\n\n' % other)
            code, output = self.release_answer()
            self.assertEqual((code, 'does not name ' + version in output), (1, True), other)
        self.record(reviewed, title='# Source authority of v%s: who reviewed it\n\n' % version)
        self.assertEqual(self.release_answer()[0], 0, 'the tag name is a name too')
        # The other refusals are still there, and a right page does not stand in for them.
        self.record(reviewed)
        self.assertEqual(self.release_answer()[0], 0)
        self.record()
        code, output = self.release_answer()
        self.assertEqual((code, 'REVIEWED_COMMIT_NOT_NAMED' in output), (1, True))

    def test_what_makes_a_review_page_the_page_of_a_release(self):
        right = ('# Source authority of 0.2.19: who reviewed it\n\nSome words.\n\nAccepted by the repository owner on 2026-01-02: to merge this\n'
                 'change and publish it as\n0.2.19 if every check passes.\n\nMore words about 0.2.18.\n')
        self.assertEqual(controller.review_page_problems(right, '0.2.19'), [])
        self.assertEqual(controller.review_page_problems(right.replace('0.2.19:', '0.2.18:'), '0.2.19'),
                         ['its title "Source authority of 0.2.18: who reviewed it" does not name 0.2.19'])
        # Anywhere in the title will do, and anywhere in the sentence, on either of its lines.
        self.assertEqual(controller.review_page_problems(right.replace('Source authority of 0.2.19: who reviewed it', 'Reviews: the source of 0.2.19'), '0.2.19'), [])
        self.assertEqual(controller.review_page_problems(right.replace('\n0.2.19 if every', '\nif every').replace('publish it as', 'publish 0.2.19 as'), '0.2.19'), [])
        for name, text, says in (
                ('no title', right.replace('# Source', 'Source'), 'it does not start with a title line'),
                ('a second-level heading first', right.replace('# Source', '## Source'), 'it does not start with a title line'),
                ('nothing at all', '', 'it does not start with a title line'),
                ('no acceptance', right.replace('Accepted by', 'Taken by'), 'it has no sentence that starts "Accepted by the repository owner on DATE"'),
                ('no date', right.replace('on 2026-01-02', 'on a Friday'), 'it has no sentence that starts "Accepted by the repository owner on DATE"'),
                ('an indented acceptance', right.replace('\nAccepted', '\n Accepted'), 'it has no sentence that starts'),
                ('two acceptances', right + '\nAccepted by the repository owner on 2026-01-03: again 0.2.19.\n',
                 'it has 2 sentences that start "Accepted by the repository owner on DATE", and needs exactly one'),
                ('the version after the sentence, in the next paragraph', right.replace('\n0.2.19 if every', '\nif every').replace('passes.\n\nMore words about 0.2.18.',
                                                                                                'passes.\n\nMore words about 0.2.19.'),
                 'its "Accepted by the repository owner on 2026-01-02" sentence does not name 0.2.19'),
                ('the version in the title only, the sentence for the release before', right.replace('\n0.2.19 if every', '\n0.2.18 if every'),
                 'its "Accepted by the repository owner on 2026-01-02" sentence does not name 0.2.19'),
                ('another release in the same sentence', right.replace('\n0.2.19 if every', '\n0.2.18 and 0.2.19 if every'),
                 'its "Accepted by the repository owner on 2026-01-02" sentence also names 0.2.18, and it has to be the acceptance of 0.2.19'),
                ('the release before, this one "to follow"', right.replace('publish it as\n0.2.19 if every', 'publish it as\n0.2.18 (0.2.19 to follow) if every'),
                 'sentence also names 0.2.18'),
                ('this release and the next, on the next line', right.replace('\n0.2.19 if every', '\n0.2.19\nand 0.2.20 if every'), 'sentence also names 0.2.20'),
                ('a longer number that starts like this release, beside it', right.replace('\n0.2.19 if every', '\n0.2.19 and 0.2.19.1 if every'), 'sentence also names 0.2.19.1'),
                ('a candidate of this release, beside it', right.replace('\n0.2.19 if every', '\n0.2.19 and v0.2.19-rc.1 if every'), 'sentence also names 0.2.19-rc.1'),
                ('two other releases', right.replace('\n0.2.19 if every', '\n0.2.19, 0.2.18 and 0.2.17 if every'), 'also names 0.2.18 and 0.2.17')):
            with self.subTest(name):
                problems = controller.review_page_problems(text, '0.2.19')
                self.assertTrue(any(says in problem for problem in problems), problems)
        # What is not another release: the date, a commit, and the version again, with or without the v of the tag.
        self.assertEqual(controller.review_page_problems(right.replace('\n0.2.19 if every', '\nv0.2.19 (0.2.19; commit 0123456789abcdef, 2026-01-02) if every'), '0.2.19'), [])
        self.assertEqual(controller.releases_named('0.2.18 and v0.2.19, then 0.2.190x, 2026-12-18, 0.12.10-rc.1.'), ['0.2.18', '0.2.19', '0.12.10-rc.1'])
        self.assertEqual(controller.releases_named('10.2, 1.2, 0.2.19x, a0.2.19 and 2026-12-18 0123456789abcdef'), [])
        # A release with a suffix is named as a whole, and by that suffix alone it is another one.
        self.assertEqual(controller.review_page_problems(right.replace('0.2.19', '0.3.0-rc.1'), '0.3.0-rc.1'), [])
        self.assertEqual(controller.review_page_problems(right.replace('0.2.19', '0.3.0-rc.1').replace('\n0.3.0-rc.1 if', '\n0.3.0-rc.1 and 0.3.0 if'), '0.3.0-rc.1'),
                         ['its "Accepted by the repository owner on 2026-01-02" sentence also names 0.3.0, and it has to be the acceptance of 0.3.0-rc.1 and of no other release'])
        # A sentence at the end of the page, without a blank line after it, and one that runs on the next line.
        self.assertEqual(controller.review_page_problems('# For 0.2.19\nAccepted by the repository owner on 2026-01-02: yes,\n0.2.19', '0.2.19'), [])
        # Whole words only: a release that merely starts or ends like this one is another release.
        for text in ('0.2.19', '# Source authority of 0.2.19: who', 'v0.2.19', '(0.2.19)', 'as 0.2.19.', 'as\n0.2.19 if', '0.2.19, then 0.2.20', '0.2.19-'):
            self.assertTrue(controller.names_version(text, '0.2.19'), text)
        for text in ('10.2.19', '0.2.190', '0.2.19.1', '0.2.19-rc.1', '0.2.1', 'x0.2.19', '0.2.19x', '1.0.2.19', '0.2.19_1', '0x2y19', 'vv0.2.19'):
            self.assertFalse(controller.names_version(text, '0.2.19'), text)

    def test_release_refuses_a_version_file_that_is_not_a_version(self):
        """VERSION is bound by the installer lock, so this is reached with a doctored lock only; the check does not trust it."""
        for text in ('latest\n', '', '0.2\n', '0.2.19\n0.2.20\n', '../0.2.19\n', '0.2.19 \n# x\n'):
            files = {controller.REVIEW: b'# 0.2.19\n', 'VERSION': text.encode()}
            with mock.patch.object(controller, 'source_identity', return_value={'sourceAuthority': {'classification': controller.OPERATIONAL[0]}}), \
                 mock.patch.object(controller, 'read', side_effect=lambda path, maximum=65536: files[Path(path).relative_to(controller.SOURCE).as_posix()]), \
                 contextlib.redirect_stderr(io.StringIO()) as err:
                self.assertEqual(controller.release('a' * 40), 1, repr(text))
            self.assertIn('HOLD: release: VERSION_NOT_A_VERSION', err.getvalue(), repr(text))

    def test_checked_in_source_archive_matches_freeze_and_handoff(self):
        freeze = json.loads((ROOT / controller.FREEZE).read_text())
        handoff = json.loads((ROOT / controller.HANDOFF).read_text())
        archive_path = ROOT / 'tests/owned-acceptance-component-source.tar.gz'
        raw = archive_path.read_bytes()
        self.assertEqual(digest(raw), handoff['archive']['sha256'])
        self.assertEqual(len(raw), handoff['archive']['bytes'])
        with tarfile.open(fileobj=io.BytesIO(raw), mode='r:gz') as archive:
            members = archive.getmembers()
            self.assertEqual([m.name for m in members], [r['path'] for r in freeze['files']])
            self.assertEqual(len(members), handoff['archive']['memberCount'])
            for member, expected in zip(members, freeze['files']):
                self.assertTrue(member.isfile())
                self.assertEqual(member.mode, expected['mode'])
                content = archive.extractfile(member).read()
                self.assertEqual(len(content), expected['bytes'])
                self.assertEqual(digest(content), expected['sha256'])
                self.assertEqual(content, (ROOT / member.name).read_bytes())

    def test_complete_synthetic_closure_is_verified_but_not_production_authority(self):
        with tempfile.TemporaryDirectory() as tmp:
            fixture = SyntheticAuthority(Path(tmp))
            proof = controller.verify_authority(fixture.root)
            self.assertEqual(proof['classification'], 'SYNTHETIC_FIXTURE')
            self.assertEqual(proof['custodyMode'], 'synthetic-custody')
            self.assertEqual(len(proof['files']), 22)

    def test_legacy_v4_cannot_authorize_changed_controller(self):
        fixture = self.fixture
        legacy = dict(fixture.lock, schema='owned-ubuntu-genuine-ci-inputs/v1')
        fixture.write(controller.LOCK, raw_json(legacy))
        with self.assertRaisesRegex(controller.Hold, 'AUTHORITY_SCHEMA'):
            controller.verify_authority(fixture.root)

    def test_synthetic_authority_never_reaches_operational_head_or_target_probe(self):
        with mock.patch.object(controller, 'git', side_effect=AssertionError('must refuse before Git/target')):
            with self.assertRaisesRegex(controller.Hold, 'SYNTHETIC_AUTHORITY_NOT_OPERATIONAL'):
                controller.source_identity('a' * 40, source=self.fixture.root)

    def test_prepared_authority_rejects_new_valid_but_different_component(self):
        fixture = self.fixture
        prepared = controller.verify_authority(fixture.root)
        fixture.write('tests/synthetic_proc.py', b'# Different SYNTHETIC source\n')
        fixture.refresh()
        self.assertNotEqual(prepared, controller.verify_authority(fixture.root))
        with self.assertRaisesRegex(controller.Hold, 'PREPARED_AUTHORITY_CHANGED'):
            controller.check_prepared_authority(prepared, fixture.root)

    def test_source_drift_after_preparation_is_rejected(self):
        fixture = self.fixture
        prepared = controller.verify_authority(fixture.root)
        fixture.write('tests/synthetic_custody.py', b'# changed without a new freeze\n')
        with self.assertRaisesRegex(controller.Hold, 'SOURCE_PIN_DRIFT'):
            controller.check_prepared_authority(prepared, fixture.root)

    def test_new_row_under_old_freeze_is_rejected(self):
        fixture = self.fixture
        lock = json.loads((fixture.root / controller.LOCK).read_text())
        lock['componentSource']['files'][0]['sha256'] = '0' * 64
        fixture.write(controller.LOCK, raw_json(lock))
        with self.assertRaisesRegex(controller.Hold, 'COMPONENT_BINDING'):
            controller.verify_authority(fixture.root)

    def test_immutable_packager_and_installer_inputs_cannot_be_rebased(self):
        fixture = self.fixture
        name = 'tests/owned-native-acceptance.lock.json'
        listed = (fixture.root / name).read_bytes()
        inputs = [item['path'] for item in json.loads(listed)['files']]
        self.assertEqual(len(inputs), 68)
        for path in ['scripts/build-piweb-artifact.sh', *inputs]:
            with self.subTest(path=path):
                original, mode = (fixture.root / path).read_bytes(), (ROOT / path).stat().st_mode & 0o777
                # Longer; as long as before; only another mode.
                for raw, changed in ((original + b'\n', mode), (bytes([original[0] ^ 1]) + original[1:], mode), (original, mode ^ 0o111)):
                    fixture.write(path, raw, changed)
                    with self.assertRaisesRegex(controller.Hold, 'IMMUTABLE_SOURCE_DRIFT'):
                        controller.verify_authority(fixture.root)
                fixture.write(path, original, mode)
        controller.verify_authority(fixture.root)
        # The list of those inputs and their hashes: one digit of one hash; only another mode.
        pin = json.loads(listed)['files'][0]['sha256'].encode()
        for raw, mode in ((listed.replace(pin, pin[:-1] + (b'0' if pin[-1:] != b'0' else b'1'), 1), 0o644), (listed, 0o755)):
            fixture.write(name, raw, mode)
            with self.assertRaisesRegex(controller.Hold, 'INSTALLER_LOCK_DRIFT'):
                controller.verify_authority(fixture.root)

    def test_lock_and_documents_have_their_own_mode_and_the_base_of_the_controller(self):
        fixture = self.fixture
        for key in ('baseCommit', 'baseTree', 'installerInputLock', 'packager'):
            with self.subTest(key):
                fixture.write(controller.LOCK, raw_json(dict(fixture.lock, **{key: controller.BASE_TREE if key == 'baseCommit' else controller.BASE_COMMIT})))
                with self.assertRaisesRegex(controller.Hold, 'IMMUTABLE_AUTHORITY'):
                    controller.verify_authority(fixture.root)
        fixture.write(controller.LOCK, raw_json(fixture.lock), 0o755)
        with self.assertRaisesRegex(controller.Hold, 'AUTHORITY_LOCK_MODE'):
            controller.verify_authority(fixture.root)
        for key, name in (('freeze', controller.FREEZE), ('handoff', controller.HANDOFF)):
            with self.subTest(name):
                fixture.publish()
                fixture.lock['componentSource'][key]['mode'] = 0o755  # pinned as what it is, but not what it may be
                fixture.write(controller.LOCK, raw_json(fixture.lock))
                (fixture.root / name).chmod(0o755)
                with self.assertRaisesRegex(controller.Hold, 'METADATA_PIN$'):
                    controller.verify_authority(fixture.root)

    def test_rows_are_source_files_that_a_role_names(self):
        for name in (controller.LOCK, controller.FREEZE, controller.HANDOFF, controller.INSTALLER['path'], controller.PACKAGER['path']):
            with self.subTest(name), tempfile.TemporaryDirectory() as tmp:
                fixture = SyntheticAuthority(Path(tmp))
                fixture.freeze['roles']['docs'] = sorted([*fixture.freeze['roles']['docs'], name])
                fixture.refresh()
                with self.assertRaisesRegex(controller.Hold, 'CIRCULAR_OR_IMMUTABLE_ROW'):
                    controller.verify_authority(fixture.root)
        fixture = self.fixture
        fixture.write('tests/nobodys.py', b'# a row that no role names\n')
        fixture.freeze['files'] = sorted([*fixture.freeze['files'], row(fixture.root, 'tests/nobodys.py')], key=lambda item: item['path'])
        fixture.publish()
        with self.assertRaisesRegex(controller.Hold, 'SOURCE_CLOSURE'):
            controller.verify_authority(fixture.root)

    def test_duplicate_json_key_is_not_last_writer_wins(self):
        fixture = self.fixture
        raw = (fixture.root / controller.LOCK).read_bytes()
        fixture.write(controller.LOCK, raw.replace(b'{', b'{"status":"COMPOSED",', 1))
        with self.assertRaisesRegex(controller.Hold, 'DUPLICATE_JSON_KEY'):
            controller.verify_authority(fixture.root)

    def test_metadata_raw_reformat_requires_new_pin(self):
        fixture = self.fixture
        path = fixture.root / controller.FREEZE
        fixture.write(controller.FREEZE, path.read_bytes() + b'\n')
        with self.assertRaisesRegex(controller.Hold, 'METADATA_PIN_DRIFT'):
            controller.verify_authority(fixture.root)

    def test_linked_and_hardlinked_component_files_are_rejected(self):
        fixture = self.fixture
        path = fixture.root / 'tests/synthetic_proc.py'
        original = path.read_bytes()
        path.unlink()
        path.symlink_to(ROOT / 'tests/owned_native_acceptance.py')
        with self.assertRaisesRegex(controller.Hold, 'LINKED_PATH'):
            controller.verify_authority(fixture.root)
        path.unlink()
        fixture.write('tests/original.py', original)
        os.link(fixture.root / 'tests/original.py', path)
        with self.assertRaisesRegex(controller.Hold, 'FILE_TYPE_OR_BOUND'):
            controller.verify_authority(fixture.root)

    def test_raw_receipt_binding_does_not_reformat_original(self):
        state, receipt = self.fixture.state_and_receipt()
        raw = json.dumps(receipt, separators=(', ', ': ')).encode() + b'\n\n'
        proof = controller.bind_receipt(raw, state, 'd' * 64)
        self.assertEqual(proof['rawReceiptSha256'], digest(raw))
        self.assertEqual(proof['classification'], 'SYNTHETIC_FIXTURE')
        self.assertFalse(proof['productionAdmission'])
        self.assertEqual(proof['receiptStatus'], 'OWNED_SCENARIO_COMPLETED')

    def test_receipt_replay_or_narrowed_admission_cannot_get_new_envelope(self):
        state, receipt = self.fixture.state_and_receipt()
        mutations = {'runToken': '0' * 64, 'sourceAuthoritySha256': '0' * 64,
                     'supervisor': 'owned-pgid', 'piwebArtifactSha256': '0' * 64,
                     'baseSourceReference': '0' * 40, 'scope': 'safety-fixture',
                     'sourceLockSha256': '0' * 64, 'pluginSha256': '0' * 64,
                     'providerAcceptance': True, 'realUbuntuAcceptance': True}
        for field, value in mutations.items():
            with self.subTest(field=field):
                altered = dict(receipt, **{field: value})
                with self.assertRaises(controller.Hold):
                    controller.bind_receipt(raw_json(altered), state, 'd' * 64)

    def test_failure_and_uncertain_private_root_are_preserved_as_hold(self):
        state, receipt = self.fixture.state_and_receipt()
        receipt.update(status='HOLD', teardownVerified=False, privateRootRetained=True)
        proof = controller.bind_receipt(raw_json(receipt), state, 'd' * 64)
        self.assertEqual(proof['receiptStatus'], 'HOLD')
        self.assertFalse(proof['teardownVerified'])
        self.assertTrue(proof['privateRootRetained'])
        self.assertEqual(proof['bindingOutcome'], 'HOLD')

    def test_collection_preserves_raw_bytes_with_no_twelfth_artifact(self):
        fixture = self.fixture
        state, receipt = fixture.state_and_receipt()
        raw = raw_json(receipt) + b'\n'
        acceptance = fixture.root / 'acceptance'
        acceptance.mkdir(mode=0o700)
        path = acceptance / 'native-acceptance-synthetic.receipt.json'
        path.write_bytes(raw)
        path.chmod(0o600)
        evidence = fixture.root / 'evidence'
        evidence.mkdir(mode=0o700)
        result = controller.collect_bound_receipt(state, fixture.root, evidence, 'd' * 64)
        self.assertEqual((evidence / 'driver-receipt.json').read_bytes(), raw)
        self.assertEqual(sorted(x.name for x in evidence.iterdir()), ['driver-receipt.json'])
        self.assertEqual(result['sourceRunReceiptBinding']['rawReceiptSha256'], digest(raw))

    def test_invocation_comes_from_handoff_with_explicit_nonce_and_authority(self):
        fixture = self.fixture
        state, _ = fixture.state_and_receipt()
        recorded = {'path': str(fixture.root / 'artifact.tar.gz'), 'sha256': 'd' * 64}
        argv = controller.render_invocation(state, fixture.root, recorded)
        self.assertEqual(argv[:3], ['/usr/bin/python3', '-B', str(ROOT / state['sourceAuthority']['roles']['driver'][0])])
        self.assertIn('synthetic-custody', argv)
        self.assertIn(state['runToken'], argv)
        self.assertIn(state['sourceAuthority']['authoritySha256'], argv)
        self.assertNotIn('owned-pgid', argv)

    def test_target_guard_denies_pending_source_before_any_target_spawn(self):
        marker = self.fixture.root / 'SHOULD_NOT_EXIST'
        self.fixture.lock['status'] = 'COMPOSITION_PENDING'
        self.fixture.write(controller.LOCK, raw_json(self.fixture.lock))
        with mock.patch.object(controller, 'SOURCE', self.fixture.root):
            with self.assertRaisesRegex(controller.Hold, 'COMPOSITION_PENDING'):
                controller.command({'candidateCommit': 'a' * 40, 'sourceAuthority': {}}, self.fixture.root, 'not-started',
                                   [sys.executable, '-c', 'open(' + repr(str(marker)) + ',"w").write("bad")'], {}, 1)
        self.assertFalse(marker.exists())

    def test_metadata_mutations_fail_even_with_refreshed_outer_document_pins(self):
        mutations = [
            ('missing_helper_role', lambda f: f.freeze['roles']['procHelpers'].clear()),
            ('unknown_role', lambda f: f.freeze['roles'].update(provider=['tests/synthetic_proc.py'])),
            ('omitted_source', lambda f: f.freeze['files'].pop()),
            ('duplicate_row', lambda f: f.freeze['files'].append(dict(f.freeze['files'][0]))),
            ('outside_path', lambda f: f.freeze['files'][0].update(path='../outside.py')),
            ('boolean_size', lambda f: f.freeze['files'][0].update(bytes=True)),
            ('git_mode', lambda f: f.freeze['files'][0].update(gitMode='120000')),
            ('special_mode', lambda f: f.freeze['files'][0].update(mode=0o4755)),
            ('self_pinning_lock', lambda f: f.freeze['files'][0].update(path=controller.LOCK)),
            ('missing_closure', lambda f: f.handoff['closure'].pop()),
            ('archive_count', lambda f: f.handoff['archive'].update(memberCount=1)),
            ('unknown_invocation', lambda f: f.invocation.update(schema='unknown/v99')),
            ('missing_mode', lambda f: f.invocation.pop('custodyMode')),
            ('missing_run_token', lambda f: f.invocation['argv'].remove('{run_token}')),
            ('unknown_token', lambda f: f.invocation['argv'].append('{ambient_home}')),
            ('python_command_injection', lambda f: f.invocation['argv'].insert(1, '-c')),
            ('source_plan_substitution', lambda f: f.invocation['argv'].__setitem__(
                f.invocation['argv'].index('acceptance'), 'source-plan')),
            ('receipt_pointer_escape', lambda f: f.invocation['receiptContract']['fields'].update(runToken='/../secret')),
        ]
        for name, mutate in mutations:
            with self.subTest(case=name), tempfile.TemporaryDirectory() as tmp:
                fixture = SyntheticAuthority(Path(tmp))
                mutate(fixture)
                fixture.publish()
                with self.assertRaises(controller.Hold):
                    controller.verify_authority(fixture.root)

    def test_security_and_packaging_inputs_cannot_be_omitted_from_refreshed_closure(self):
        for role, name in [('safetySuites', 'tests/node-sha256.sh'),
                           ('safetySuites', 'tests/build-macos-pkg.sh'),
                           ('workflows', '.github/workflows/macos-installer.yml'),
                           ('workflows', '.github/workflows/release.yml'),
                           ('packaging', 'scripts/build-macos-pkg.sh'),
                           ('docs', 'docs/NODE-INSTALL-RECOVERY.md')]:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as tmp:
                fixture = SyntheticAuthority(Path(tmp))
                fixture.freeze['roles'][role].remove(name)
                fixture.refresh()
                with self.assertRaises(controller.Hold):
                    controller.verify_authority(fixture.root)

    def test_handoff_cannot_substitute_roles_from_another_component(self):
        fixture = self.fixture
        fixture.handoff['roles'] = json.loads(json.dumps(fixture.handoff['roles']))
        fixture.handoff['roles']['driver'] = ['tests/synthetic_proc.py']
        fixture.publish()
        with self.assertRaisesRegex(controller.Hold, 'COMPONENT_BINDING'):
            controller.verify_authority(fixture.root)

    def test_source_mode_drift_cannot_be_hidden_by_identical_bytes(self):
        path = self.fixture.root / 'tests/synthetic_proc.py'
        path.chmod(0o755)
        with self.assertRaisesRegex(controller.Hold, 'SOURCE_PIN_DRIFT'):
            controller.verify_authority(self.fixture.root)

    def test_missing_component_metadata_is_not_an_old_v4_fallback(self):
        (self.fixture.root / controller.HANDOFF).unlink()
        with self.assertRaisesRegex(controller.Hold, 'AUTHORITY_UNREADABLE'):
            controller.verify_authority(self.fixture.root)

    def test_oversized_component_metadata_is_bounded(self):
        self.fixture.write(controller.FREEZE, b' ' * 65537)
        with self.assertRaisesRegex(controller.Hold, 'FILE_TYPE_OR_BOUND'):
            controller.verify_authority(self.fixture.root)

    def test_ambiguous_receipts_never_select_the_newest(self):
        fixture = self.fixture
        state, receipt = fixture.state_and_receipt()
        acceptance = fixture.root / 'acceptance'
        acceptance.mkdir(mode=0o700)
        for tag in ('first', 'second'):
            path = acceptance / ('native-acceptance-' + tag + '.receipt.json')
            path.write_bytes(raw_json(receipt))
            path.chmod(0o600)
        evidence = fixture.root / 'evidence'
        evidence.mkdir(mode=0o700)
        with self.assertRaisesRegex(controller.Hold, 'MISSING_OR_AMBIGUOUS'):
            controller.collect_bound_receipt(state, fixture.root, evidence, 'd' * 64)
        self.assertEqual(list(evidence.iterdir()), [])

    def test_rejected_identity_still_preserves_raw_receipt_without_a_success_envelope(self):
        fixture = self.fixture
        state, receipt = fixture.state_and_receipt()
        receipt['runToken'] = '0' * 64
        raw = raw_json(receipt)
        acceptance = fixture.root / 'acceptance'
        acceptance.mkdir(mode=0o700)
        path = acceptance / 'native-acceptance-wrong.receipt.json'
        path.write_bytes(raw)
        path.chmod(0o600)
        evidence = fixture.root / 'evidence'
        evidence.mkdir(mode=0o700)
        with self.assertRaisesRegex(controller.Hold, 'RECEIPT_IDENTITY'):
            controller.collect_bound_receipt(state, fixture.root, evidence, 'd' * 64)
        self.assertEqual((evidence / 'driver-receipt.json').read_bytes(), raw)

    def test_nonsecret_envelope_does_not_forward_unknown_control_state_fields(self):
        state, receipt = self.fixture.state_and_receipt()
        state['runner']['UNKNOWN_PRIVATE_VALUE'] = 'MUST_NOT_BE_COPIED'
        envelope = controller.bind_receipt(raw_json(receipt), state, 'd' * 64)
        self.assertNotIn('MUST_NOT_BE_COPIED', json.dumps(envelope))

    def test_completed_label_cannot_hide_failed_teardown(self):
        state, receipt = self.fixture.state_and_receipt()
        receipt['teardownVerified'] = False
        envelope = controller.bind_receipt(raw_json(receipt), state, 'd' * 64)
        self.assertEqual(envelope['bindingOutcome'], 'HOLD')

    def test_receipt_pointer_contract_may_bind_nested_final_identity_without_relabeling(self):
        fixture = self.fixture
        fixture.invocation['receiptContract']['fields']['runToken'] = '/identity/runToken'
        fixture.publish()
        state, receipt = fixture.state_and_receipt()
        receipt['identity'] = {'runToken': receipt.pop('runToken')}
        envelope = controller.bind_receipt(raw_json(receipt), state, 'd' * 64)
        self.assertEqual(envelope['bindingOutcome'], 'SOURCE_BOUND_RECEIPT')


    def test_l_copied_rows_and_archive_reject_float_and_boolean_scalars_independently(self):
        fixture = self.fixture
        # One byte makes True numerically equal to the valid F row size. Keep
        # F/H and their raw pins untouched while mutating only L's copied data.
        fixture.write('tests/synthetic_custody.py', b'x')
        fixture.refresh()
        baseline = json.loads((fixture.root / controller.LOCK).read_text())
        index = next(i for i, r in enumerate(baseline['componentSource']['files'])
                     if r['path'] == 'tests/synthetic_custody.py')
        for owner, key in [('row', 'mode'), ('row', 'bytes'),
                           ('archive', 'bytes'), ('archive', 'memberCount')]:
            for cast in (float, bool):
                with self.subTest(owner=owner, field=key, cast=cast.__name__):
                    changed = json.loads(json.dumps(baseline))
                    target = (changed['componentSource']['files'][index] if owner == 'row'
                              else changed['componentSource']['archive'])
                    target[key] = cast(target[key])
                    fixture.write(controller.LOCK, raw_json(changed))
                    expected = 'SOURCE_ROW_VALUE' if owner == 'row' else 'ARCHIVE_BINDING'
                    with self.assertRaisesRegex(controller.Hold, expected):
                        controller.verify_authority(fixture.root)
        fixture.write(controller.LOCK, raw_json(baseline))
        self.assertEqual(controller.verify_authority(fixture.root)['classification'], 'SYNTHETIC_FIXTURE')

    def test_lock_cannot_name_another_archive_than_the_handoff(self):
        fixture = self.fixture
        for key, value in (('sha256', '0' * 64), ('bytes', 1)):
            with self.subTest(key):
                fixture.publish()
                changed = json.loads((fixture.root / controller.LOCK).read_text())
                changed['componentSource']['archive'][key] = value
                fixture.write(controller.LOCK, raw_json(changed))
                with self.assertRaisesRegex(controller.Hold, 'ARCHIVE_BINDING'):
                    controller.verify_authority(fixture.root)

    def test_both_hashes_of_a_row_are_recomputed_from_the_bytes(self):
        fixture = self.fixture
        for key, wrong in (('gitBlob', '0' * 40), ('sha256', '0' * 64)):
            with self.subTest(key):
                fixture.refresh()
                fixture.freeze['files'][0][key] = wrong
                rows = digest(controller.canonical(fixture.freeze['files']))
                fixture.freeze['sourceRowsSha256'] = fixture.handoff['archive']['sourceRowsSha256'] = rows
                fixture.publish()
                with self.assertRaisesRegex(controller.Hold, 'SOURCE_PIN_DRIFT'):
                    controller.verify_authority(fixture.root)

    def test_reserved_scenario_alternate_spellings_refuse_before_any_target_or_git_probe(self):
        fixture = self.fixture
        state, _ = fixture.state_and_receipt()
        baseline = list(fixture.invocation['argv'])
        alternatives = [
            ['--mode=source-plan'], ['--mode=acceptance'],
            ['--platform=wsl2'], ['--platform=ubuntu'],
            ['--mode', 'source-plan'], ['--platform', 'wsl2'], ['--'],
            ['--m=source-plan'], ['--plat=windows'],
            *[[name, 'source-plan'] for name in ('--m', '--mo', '--mod')],
            *[[name, 'wsl2'] for name in ('--p', '--pl', '--pla', '--plat', '--platf', '--platfo', '--platfor')],
        ]
        for extra in alternatives:
            with self.subTest(extra=extra):
                fixture.invocation['argv'] = baseline + extra
                fixture.publish()
                with mock.patch.object(controller, 'SOURCE', fixture.root), \
                     mock.patch.object(controller, 'git', side_effect=AssertionError('no Git probe')) as git_probe, \
                     mock.patch.object(controller.subprocess, 'run', side_effect=AssertionError('no target')) as target:
                    with self.assertRaisesRegex(controller.Hold, 'INVOCATION_SCENARIO'):
                        controller.command(state, fixture.root, 'not-started', ['NEVER_SPAWN'], {}, 1)
                    git_probe.assert_not_called()
                    target.assert_not_called()
        self.assertFalse((fixture.root / 'not-started.json').exists())

    def test_authority_raw_and_fingerprint_consumers_use_one_descriptor_per_path(self):
        fixture = self.fixture
        real_open = os.open
        with mock.patch.object(controller.os, 'open', wraps=real_open) as opened, \
             mock.patch.object(Path, 'read_bytes', side_effect=AssertionError('unbounded reopen')):
            proof = controller.verify_authority(fixture.root)
        self.assertEqual(proof['classification'], 'SYNTHETIC_FIXTURE')
        for name in (controller.LOCK, controller.FREEZE, controller.HANDOFF,
                     controller.INSTALLER['path'], 'scripts/owned-ubuntu-acceptance-ci.py'):
            self.assertEqual(sum(Path(call.args[0]) == fixture.root / name
                                 for call in opened.call_args_list), 1, name)


class FileObservationTests(unittest.TestCase):
    """Real owned files; mutation hooks change only these temporary fixtures."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.root.chmod(0o700)
        self.path = self.root / 'input'
        self.path.write_bytes(b'original bytes')
        self.path.chmod(0o600)

    def during_read(self, mutation):
        real_read = os.read
        invoked = False

        def read_and_mutate(fd, size):
            nonlocal invoked
            block = real_read(fd, size)
            if not invoked:
                invoked = True
                mutation()
            return block

        return mock.patch.object(controller.os, 'read', side_effect=read_and_mutate)

    def test_exact_limit_raw_hash_mode_and_single_open_without_path_read_bytes(self):
        raw = b'x' * 65536
        self.path.write_bytes(raw)
        real_open = os.open
        with mock.patch.object(controller.os, 'open', wraps=real_open) as opened, \
             mock.patch.object(Path, 'read_bytes', side_effect=AssertionError('unbounded reopen')):
            observed_raw, observed = controller.read_with_fingerprint(self.path)
        self.assertEqual(observed_raw, raw)
        self.assertEqual(observed, {'sha256': digest(raw), 'bytes': len(raw), 'mode': 0o600})
        opened.assert_called_once()
        flags = opened.call_args.args[1]
        self.assertTrue(flags & os.O_NOFOLLOW)
        self.assertTrue(flags & os.O_NONBLOCK)

    def test_raw_read_wrapper_never_calls_fingerprint_then_reopens(self):
        with mock.patch.object(controller, 'fingerprint', side_effect=AssertionError('separate observation')), \
             mock.patch.object(Path, 'read_bytes', side_effect=AssertionError('unbounded reopen')):
            self.assertEqual(controller.read(self.path), b'original bytes')

    def test_one_byte_over_limit_refused_before_read(self):
        self.path.write_bytes(b'x' * 65537)
        with mock.patch.object(controller.os, 'read', side_effect=AssertionError('must reject before read')):
            with self.assertRaisesRegex(controller.Hold, 'FILE_TYPE_OR_BOUND'):
                controller.read(self.path)

    def test_actual_fifo_refuses_without_open_or_read_hang_in_bounded_child(self):
        fifo = self.root / 'fifo'
        os.mkfifo(fifo, 0o600)
        script = '''import importlib.util,sys
from pathlib import Path
s=importlib.util.spec_from_file_location('controller',sys.argv[1])
c=importlib.util.module_from_spec(s);s.loader.exec_module(c)
try:c.read(Path(sys.argv[2]))
except c.Hold as e:
 print(str(e));sys.exit(0)
raise SystemExit('FIFO wrongly admitted')
'''
        result = subprocess.run([sys.executable, '-B', '-c', script,
                                 str(ROOT / 'scripts/owned-ubuntu-acceptance-ci.py'), str(fifo)],
                                env={'PATH': os.environ['PATH'], 'PYTHONNOUSERSITE': '1'},
                                stdin=subprocess.DEVNULL, capture_output=True, timeout=3, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), b'FILE_TYPE_OR_BOUND')
        self.assertLessEqual(len(result.stdout) + len(result.stderr), 1024)

    def test_owned_symlink_refused_before_reading_target(self):
        link = self.root / 'link'
        link.symlink_to(self.path.name)
        with mock.patch.object(controller.os, 'read', side_effect=AssertionError('linked target read')):
            with self.assertRaisesRegex(controller.Hold, 'LINKED_PATH'):
                controller.read(link)
        self.assertEqual(self.path.read_bytes(), b'original bytes')

    def test_symlink_substitution_between_path_check_and_open_refuses(self):
        target = self.root / 'sentinel'
        target.write_bytes(b'UNRELATED SYNTHETIC sentinel')
        real_open = os.open

        def substitute(path, flags):
            self.path.unlink()
            self.path.symlink_to(target.name)
            return real_open(path, flags)

        with mock.patch.object(controller.os, 'open', side_effect=substitute), \
             mock.patch.object(controller.os, 'read', side_effect=AssertionError('replacement read')):
            with self.assertRaises(OSError):
                controller.read(self.path)
        self.assertEqual(target.read_bytes(), b'UNRELATED SYNTHETIC sentinel')

    def test_regular_substitution_before_open_rejects_inode_change(self):
        replacement = self.root / 'replacement'
        replacement.write_bytes(b'original bytes')
        replacement.chmod(0o600)
        real_open = os.open

        def substitute(path, flags):
            replacement.replace(self.path)
            return real_open(path, flags)

        with mock.patch.object(controller.os, 'open', side_effect=substitute):
            with self.assertRaisesRegex(controller.Hold, 'FILE_CHANGED'):
                controller.read(self.path)

    def test_regular_replacement_during_read_rejects_even_identical_content_and_mode(self):
        replacement = self.root / 'replacement'
        replacement.write_bytes(b'original bytes')
        replacement.chmod(0o600)
        with self.during_read(lambda: replacement.replace(self.path)):
            with self.assertRaisesRegex(controller.Hold, 'FILE_CHANGED'):
                controller.read(self.path)

    def test_growth_within_cap_refuses_changed_size(self):
        def grow():
            with self.path.open('ab') as out:
                out.write(b'+')
        with self.during_read(grow):
            with self.assertRaisesRegex(controller.Hold, 'FILE_CHANGED'):
                controller.read(self.path)

    def test_growth_past_cap_is_bounded_during_read_and_closes_descriptor(self):
        descriptors, requests = [], []
        real_read = os.read

        def grow(fd, size):
            descriptors.append(fd)
            requests.append(size)
            block = real_read(fd, size)
            if len(requests) == 1:
                with self.path.open('ab') as out:
                    out.write(b'x' * 1024)
            return block

        with mock.patch.object(controller.os, 'read', side_effect=grow):
            with self.assertRaisesRegex(controller.Hold, 'FILE_BOUND'):
                controller.read(self.path, 32)
        self.assertLessEqual(sum(requests), 33 + 33)
        self.assertEqual(len(requests), 2)
        self.assertEqual(requests[-1], 32 - len(b'original bytes') + 1)
        with self.assertRaises(OSError):
            os.fstat(descriptors[0])

    def test_truncation_during_read_refuses(self):
        with self.during_read(lambda: self.path.write_bytes(b'x')):
            with self.assertRaisesRegex(controller.Hold, 'FILE_CHANGED'):
                controller.read(self.path)

    def test_mode_change_during_read_refuses(self):
        with self.during_read(lambda: self.path.chmod(0o644)):
            with self.assertRaisesRegex(controller.Hold, 'FILE_CHANGED'):
                controller.read(self.path)

    def test_hardlink_created_during_read_refuses(self):
        with self.during_read(lambda: os.link(self.path, self.root / 'alias')):
            with self.assertRaisesRegex(controller.Hold, 'FILE_CHANGED'):
                controller.read(self.path)

    def test_preexisting_hardlink_refused_before_read(self):
        os.link(self.path, self.root / 'alias')
        with mock.patch.object(controller.os, 'read', side_effect=AssertionError('linked read')):
            with self.assertRaisesRegex(controller.Hold, 'FILE_TYPE_OR_BOUND'):
                controller.read(self.path)

    def test_artifact_fingerprint_streams_without_accumulating_raw_bytes(self):
        size = 8 * 1024 * 1024
        with self.path.open('wb') as out:
            out.truncate(size)
        expected = hashlib.sha256()
        for _ in range(size // 65536):
            expected.update(b'\0' * 65536)
        tracemalloc.start()
        try:
            observed = controller.fingerprint(self.path, 512 * 1024 * 1024)
            _, peak = tracemalloc.get_traced_memory()
        finally:
            tracemalloc.stop()
        self.assertEqual(observed['bytes'], size)
        self.assertEqual(observed['sha256'], expected.hexdigest())
        self.assertLess(peak, 1024 * 1024, 'artifact bytes must not accumulate')

    def test_artifact_512_mib_cap_rejects_sparse_oversize_before_read(self):
        with self.path.open('wb') as out:
            out.truncate(512 * 1024 * 1024 + 1)
        with mock.patch.object(controller.os, 'read', side_effect=AssertionError('oversize artifact read')):
            with self.assertRaisesRegex(controller.Hold, 'FILE_TYPE_OR_BOUND'):
                controller.fingerprint(self.path, 512 * 1024 * 1024)

    def receipt(self):
        directory = self.root / 'acceptance'
        directory.mkdir(mode=0o700)
        path = directory / 'native-acceptance-synthetic.receipt.json'
        path.write_bytes(b' {"schema":1}\n\n')
        path.chmod(0o600)
        authority = {'invocation': {'receiptContract': {'filePattern': 'native-acceptance-*.receipt.json'}}}
        return path, authority

    def test_receipt_mode_and_raw_bytes_are_one_observation_without_fingerprint_reopen(self):
        path, authority = self.receipt()
        real_open = os.open
        with mock.patch.object(controller.os, 'open', wraps=real_open) as opened, \
             mock.patch.object(controller, 'fingerprint', side_effect=AssertionError('separate mode observation')), \
             mock.patch.object(Path, 'read_bytes', side_effect=AssertionError('unbounded reopen')):
            raw = controller.raw_driver_receipt(self.root, authority)
        self.assertEqual(raw, b' {"schema":1}\n\n')
        opened.assert_called_once()
        self.assertEqual(Path(opened.call_args.args[0]), path)

    def test_receipt_initial_wrong_mode_refuses(self):
        path, authority = self.receipt()
        path.chmod(0o644)
        with self.assertRaisesRegex(controller.Hold, 'DRIVER_RECEIPT_MODE'):
            controller.raw_driver_receipt(self.root, authority)

    def test_receipt_mode_change_during_same_descriptor_read_refuses(self):
        path, authority = self.receipt()
        with self.during_read(lambda: path.chmod(0o644)):
            with self.assertRaisesRegex(controller.Hold, 'FILE_CHANGED'):
                controller.raw_driver_receipt(self.root, authority)


class WorkflowTests(unittest.TestCase):
    def test_build_accepts_exactly_the_manifest_keys_the_installer_writes(self):
        # The owned build step checks the Pi Web artifact manifest's key set; it has to follow
        # lib/artifact-manifest.mjs, or the first owned run after a manifest change holds at build.
        source = (ROOT / 'lib/artifact-manifest.mjs').read_text()
        returned = re.search(r'return \{ (schema: 1, [^}]*packages) \};', source)
        self.assertIsNotNone(returned, 'expectedManifest() return statement not found')
        keys = {part.split(':')[0].strip() for part in returned.group(1).split(',')}
        self.assertEqual(set(controller.ARTIFACT_MANIFEST_KEYS), keys)

    def test_build_checks_the_manifest_with_the_shared_key_set_and_strict_json(self):
        # The constant alone is not enough: build() has to use it, through the strict parser (two LOW notes of the
        # non-author review of 71f5b80). The check build() calls accepts exactly the installer's keys and refuses one
        # key more or less and a duplicated key.
        import inspect
        self.assertIn('check_artifact_manifest(manifest)', inspect.getsource(controller.build))
        self.assertNotIn('json.loads', inspect.getsource(controller.build))
        self.assertIn('ARTIFACT_MANIFEST_KEYS', inspect.getsource(controller.check_artifact_manifest))
        self.assertIn('strict_json(raw)', inspect.getsource(controller.check_artifact_manifest))
        good = {key: 1 for key in sorted(controller.ARTIFACT_MANIFEST_KEYS)}
        self.assertEqual(controller.check_artifact_manifest(json.dumps(good).encode()), good)
        missing = dict(good)
        missing.pop('aiAccountsPatchSha256')
        for value in (missing, {**good, 'extra': 1}, [good]):
            with self.assertRaisesRegex(controller.Hold, 'ARTIFACT_MANIFEST_SHAPE'):
                controller.check_artifact_manifest(json.dumps(value).encode())
        duplicated = json.dumps(good)[:-1].encode() + b', "version": 2}'
        with self.assertRaisesRegex(controller.Hold, 'DUPLICATE_JSON_KEY'):
            controller.check_artifact_manifest(duplicated)
        with self.assertRaisesRegex(controller.Hold, 'JSON_INVALID'):
            controller.check_artifact_manifest(b'{')

    def test_authority_suite_is_unconditional_under_actual_target_toolchains(self):
        import yaml
        workflow = yaml.safe_load((ROOT / '.github/workflows/deployment-ci.yml').read_text())
        job = workflow['jobs']['recovery-and-plugin']
        steps = job['steps']
        selected = [i for i, s in enumerate(steps) if s.get('run') == 'python3 -B tests/test_owned_ci_authority.py']
        self.assertEqual(len(selected), 1)
        step = steps[selected[0]]
        for object_ in (job, step):
            self.assertNotIn('if', object_)
            self.assertNotIn('continue-on-error', object_)
        for action, key, value in [('actions/setup-python@v5', 'python-version', '3.12'),
                                   ('actions/setup-node@v4', 'node-version', '22')]:
            setup = [(i, s) for i, s in enumerate(steps) if s.get('uses') == action]
            self.assertEqual(len(setup), 1)
            self.assertLess(setup[0][0], selected[0])
            self.assertEqual(str(setup[0][1]['with'][key]), value)
        for command in ('python3 -B tests/test_owned_native_acceptance.py',
                        'python3 -B tests/native-maintenance-consumers.test.py'):
            self.assertEqual(sum(s.get('run') == command for s in steps), 1)
        events = workflow.get('on', workflow.get(True))
        for event in ('pull_request', 'push'):
            self.assertNotIn('paths', events[event] or {})
            self.assertNotIn('paths-ignore', events[event] or {})

    def test_genuine_workflow_retains_exact_eleven_file_evidence_boundary(self):
        import yaml
        workflow = yaml.safe_load((ROOT / '.github/workflows/owned-ubuntu-acceptance.yml').read_text())
        job = workflow['jobs']['genuine-owned-ubuntu']
        self.assertEqual(job['runs-on'], 'ubuntu-24.04')
        self.assertEqual(job['permissions'], {'contents': 'read'})
        checkout = next(s for s in job['steps'] if s.get('uses') == 'actions/checkout@v4')
        self.assertEqual(checkout['with']['ref'], '${{ github.event.pull_request.head.sha }}')
        self.assertFalse(checkout['with']['persist-credentials'])
        upload = next(s for s in job['steps'] if s.get('uses') == 'actions/upload-artifact@v4')
        names = [line.rsplit('/', 1)[-1] for line in upload['with']['path'].splitlines()]
        self.assertEqual(len(names), 11)
        self.assertEqual(set(names), {'identity.json', 'prepare-result.json', 'build-command.json',
            'package-command.json', 'build-result.json', 'artifact.sha256', 'artifact-manifest.json',
            'acceptance-command.json', 'accept-result.json', 'driver-receipt.json', 'collect-result.json'})
        for step in job['steps']:
            self.assertNotIn('continue-on-error', step)
        runs = '\n'.join(s.get('run', '') for s in job['steps'])
        self.assertLess(runs.index('prepare '), runs.index('build '))
        self.assertLess(runs.index('build '), runs.index('accept '))
        self.assertNotIn('--supervisor owned-pgid', runs)

    def test_release_workflow_publishes_only_from_a_guarded_tag(self):
        """How the guard is wired: every leg of the build passes it, and only a pushed version tag may write."""
        import yaml
        workflow = yaml.safe_load((ROOT / '.github/workflows/release.yml').read_text())
        self.assertEqual(workflow.get('on', workflow.get(True)), {'push': {'tags': ['v*']}, 'workflow_dispatch': {
            'inputs': {'version': {'description': 'Version to stamp when run manually, e.g. 0.1.0', 'required': True}}}})
        jobs = workflow['jobs']
        self.assertEqual(set(jobs), {'artifact', 'review-candidate', 'release'})
        self.assertEqual(workflow['permissions'], {'contents': 'read'})
        self.assertEqual({name: job.get('permissions') for name, job in jobs.items()},
                         {'artifact': None, 'review-candidate': None, 'release': {'contents': 'write'}})
        for name, needs, condition in (('artifact', None, None), ('review-candidate', 'artifact', None),
                                       ('release', 'review-candidate', "github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v')")):
            self.assertEqual((jobs[name].get('needs'), jobs[name].get('if')), (needs, condition), name)
            for part in (jobs[name], *jobs[name]['steps']):
                self.assertNotIn('continue-on-error', part, name)
        # The guard needs the checkout as it was committed, so nothing runs in between.
        checkout, guard = jobs['artifact']['steps'][:2]
        self.assertEqual(checkout, {'uses': 'actions/checkout@v4', 'with': {'persist-credentials': False, 'fetch-depth': 0}})
        self.assertEqual(set(guard), {'name', 'env', 'run'})
        self.assertEqual(guard['env'], {'REQUESTED_VERSION': '${{ inputs.version }}'})
        self.assertIn('/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release "$GITHUB_SHA" || [ "$GITHUB_REF_TYPE" != tag ]',
                      guard['run'].splitlines())
        # The tree that was just packaged is started and asked once more, and nothing softens the answer.
        steps = jobs['artifact']['steps']
        live = [step.get('name') for step in steps].index('Package artifact') + 1
        self.assertEqual(steps[live], {'name': 'The packaged tree refuses its own published preview id', 'run':
            'mkdir "$RUNNER_TEMP/piweb-live"\n'
            'tar xzf dist/piweb-*.tar.gz -C "$RUNNER_TEMP/piweb-live"\n'
            'PIWEB_TREE="$RUNNER_TEMP/piweb-live" "${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}/node/bin/node" tests/pi-web-preview-live.mjs\n'})
        # What becomes public: these files and no others, in particular no unsigned package.
        published, = [(name, step) for name, job in jobs.items() for step in job['steps'] if 'gh-release' in step.get('uses', '')]
        self.assertEqual((published[0], set(published[1]), set(published[1]['with'])), ('release', {'name', 'uses', 'with'}, {'files', 'fail_on_unmatched_files', 'body'}))
        self.assertEqual(published[1]['with']['files'].split(), ['dist/*.tar.gz', 'dist/*.sha256', 'dist/*.tgz', 'dist/frozen-packages.json', 'dist/release-assets.json'])
        self.assertIs(published[1]['with']['fail_on_unmatched_files'], True)

    def test_public_assets_are_the_bytes_of_this_build_of_this_commit(self):
        """The two scripts between the build and the release, run on small files."""
        import yaml
        jobs = yaml.safe_load((ROOT / '.github/workflows/release.yml').read_text())['jobs']
        record, bind = [next(step['run'] for step in jobs[job]['steps'] if step.get('shell') == 'python') for job in ('review-candidate', 'release')]

        def attempt(at=None, meddle=lambda dist: None, recorded={}, bound={}):
            """Runs both; `meddle` changes the files before the first or the second of them."""
            with tempfile.TemporaryDirectory() as tmp:
                root, dist = Path(tmp), Path(tmp) / 'dist'
                (dist / 'unsigned').mkdir(parents=True)
                (root / 'VERSION').write_text('0.0.9\n')
                git = lambda *args: subprocess.run(['/usr/bin/git', '-C', tmp, '-c', 'user.name=fixture', '-c', 'user.email=fixture@example.invalid', '-c',
                    'commit.gpgsign=false', *args], env=controller.MINIMAL, check=True, capture_output=True, text=True).stdout.strip()
                git('init', '-q'), git('add', 'VERSION'), git('commit', '-q', '-m', 'fixture')
                trees = ['piweb-0.25.0-' + platform for platform in ('linux-x64', 'macos-arm64', 'macos-x64')]
                for name in (*trees, 'tools-macos-arm64', 'tools-macos-x64'):
                    (dist / (name + '.tar.gz')).write_text(name)
                    (dist / (name + '.tar.gz.sha256')).write_text(digest(name.encode()) + '\n')
                for name in ('one.tgz', 'two.tgz', 'three.tgz'):
                    (dist / name).write_text(name)
                (dist / 'frozen-packages.json').write_text(json.dumps({'artifacts': [
                    {'file': name, 'sha256': digest(name.encode())} for name in ('one.tgz', 'two.tgz', 'three.tgz')]}))
                (dist / 'unsigned/candidate.pkg').write_text('unsigned')
                env = {'PATH': '/usr/bin:/bin', 'GITHUB_SHA': git('rev-parse', 'HEAD'), 'GITHUB_RUN_ID': '42', 'GITHUB_REF_NAME': 'v0.0.9'}
                for name, script, change in (('record', record, recorded), ('bind', bind, bound)):
                    if at == name:
                        meddle(dist)
                    if subprocess.run([sys.executable, '-c', script], cwd=tmp, env={**env, **change}, capture_output=True).returncode:
                        return name
                return json.loads((dist / 'release-assets.json').read_text())

        done = attempt()
        self.assertEqual((done['version'], done['tag'], done['runId'], len(done['files'])), ('0.0.9', 'v0.0.9', '42', 14))
        self.assertFalse([name for name in done['files'] if 'pkg' in name])
        rewrite = lambda name: lambda dist: (dist / name).write_text('other bytes')
        remove = lambda name: lambda dist: (dist / name).unlink()
        for stopped, case in (
                ('record', dict(recorded={'GITHUB_SHA': 'a' * 40})),
                ('record', dict(at='record', meddle=rewrite('one.tgz'))),
                ('record', dict(at='record', meddle=rewrite('four.tgz'))),
                ('record', dict(at='record', meddle=remove('two.tgz'))),
                ('bind', dict(bound={'GITHUB_SHA': 'a' * 40})),
                ('bind', dict(bound={'GITHUB_REF_NAME': 'v0.0.8'})),
                ('bind', dict(bound={'GITHUB_RUN_ID': '41'})),
                ('bind', dict(at='record', meddle=remove('piweb-0.25.0-macos-x64.tar.gz'))),
                ('bind', dict(at='record', meddle=remove('piweb-0.25.0-linux-x64.tar.gz.sha256'))),
                ('bind', dict(at='record', meddle=rewrite('piweb-0.26.0-linux-x64.tar.gz'))),
                ('bind', dict(at='bind', meddle=rewrite('piweb-0.25.0-macos-arm64.tar.gz'))),
                ('bind', dict(at='bind', meddle=rewrite('piweb-0.25.0-macos-arm64.tar.gz.sha256'))),
                ('bind', dict(at='bind', meddle=rewrite('three.tgz'))),
                ('bind', dict(at='bind', meddle=remove('three.tgz'))),
                ('bind', dict(at='bind', meddle=rewrite('late.tar.gz')))):
            with self.subTest(stopped=stopped, case=str(case)[:80]):
                self.assertEqual(attempt(**case), stopped)

    def test_the_launch_and_installer_suites_run_on_both_systems(self):
        import yaml
        for name in ('deployment-ci', 'macos-installer'):
            jobs = yaml.safe_load((ROOT / f'.github/workflows/{name}.yml').read_text())['jobs']
            lines = [line.strip() for job in jobs.values() for step in job['steps'] for line in step.get('run', '').splitlines()]
            for suite in ('node --test tests/agy-session-helper.test.mjs', 'tests/antigravity-installer.sh', 'tests/node-sha256.sh',
                          'tests/cli-wrappers.sh'):
                self.assertTrue([line for line in lines if line.endswith(suite)], (name, suite))

    def test_fixture_node_is_the_provisioned_node22(self):
        search = os.environ.get('PATH')
        self.assertIsNotNone(search)
        self.assertTrue(search)
        node = shutil.which('node', path=search)
        self.assertIsNotNone(node)
        result = subprocess.run([str(Path(node).resolve()), '--version'], capture_output=True, timeout=3, check=True)
        self.assertLessEqual(len(result.stdout), 128)
        self.assertRegex(result.stdout.decode().strip(), r'^v22\.[0-9]+\.[0-9]+$')


if __name__ == '__main__':
    unittest.main(verbosity=2)
