#!/usr/bin/env python3
"""Small offline checks for manifest-only release staging."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('stage_frozen_packages', ROOT / 'scripts/stage-frozen-packages.py')
stage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stage)


class ReleasePackages(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='release-packages-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source, self.destination = self.root / 'source', self.root / 'dist'
        self.source.mkdir()
        self.rows = []
        for kind in ('paseo', 'omnigent-plugin', 'agent-shared-runtime'):
            name = f'woowtech-pi-{kind}-1.0.0-draft.0.tgz'
            raw = kind.encode()
            (self.source / name).write_bytes(raw)
            self.rows.append({'file': name, 'sha256': hashlib.sha256(raw).hexdigest()})
        self.save()

    def save(self):
        (self.source / 'manifest.json').write_text(json.dumps({'schema': 1, 'artifacts': self.rows}))

    def test_only_manifest_packages_are_staged_and_reuse_is_idempotent(self):
        old = self.source / 'woowtech-pi-omnigent-plugin-0.3.34.tgz'
        old.write_bytes(b'historical fixture')
        stage.stage(self.source, self.destination)
        stage.stage(self.source, self.destination)
        self.assertEqual({p.name for p in self.destination.glob('*.tgz')}, {r['file'] for r in self.rows})
        self.assertEqual(old.read_bytes(), b'historical fixture')
        self.assertEqual((self.destination / 'frozen-packages.json').read_bytes(), (self.source / 'manifest.json').read_bytes())

    def test_bad_digest_fails_before_any_payload_is_staged(self):
        (self.source / self.rows[1]['file']).write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'digest mismatch'):
            stage.stage(self.source, self.destination)
        self.assertFalse(self.destination.exists())

    def test_duplicate_kind_or_path_traversal_fails(self):
        for name in (self.rows[0]['file'], '../outside.tgz'):
            with self.subTest(name=name):
                original = self.rows[1]['file']
                self.rows[1]['file'] = name
                self.save()
                with self.assertRaises(ValueError):
                    stage.stage(self.source, self.destination)
                self.rows[1]['file'] = original

    def test_existing_unlisted_asset_is_preserved(self):
        self.destination.mkdir()
        old = self.destination / 'woowtech-pi-paseo-0.1.28.tgz'
        old.write_bytes(b'keep')
        with self.assertRaisesRegex(ValueError, 'unexpected archive'):
            stage.stage(self.source, self.destination)
        self.assertEqual(old.read_bytes(), b'keep')

    def test_conflicting_destination_is_preserved(self):
        self.destination.mkdir()
        existing = self.destination / self.rows[0]['file']
        existing.write_bytes(b'keep')
        with self.assertRaisesRegex(ValueError, 'destination conflicts'):
            stage.stage(self.source, self.destination)
        self.assertEqual(existing.read_bytes(), b'keep')

    def test_missing_source_is_rejected_before_staging(self):
        (self.source / self.rows[0]['file']).unlink()
        with self.assertRaisesRegex(ValueError, 'package missing'):
            stage.stage(self.source, self.destination)
        self.assertFalse(self.destination.exists())

    def test_symlink_source_is_rejected(self):
        source = self.source / self.rows[0]['file']
        source.unlink()
        source.symlink_to(self.source / self.rows[1]['file'])
        with self.assertRaisesRegex(ValueError, 'regular file'):
            stage.stage(self.source, self.destination)


if __name__ == '__main__':
    unittest.main(verbosity=2)
