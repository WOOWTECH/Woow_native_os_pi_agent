#!/usr/bin/env python3
"""Stage only the exact manifest-bound archives for a release candidate."""
import hashlib
import json
from pathlib import Path
import re
import sys

PACKAGE = re.compile(r'woowtech-pi-(paseo|omnigent-plugin|agent-shared-runtime)-[0-9A-Za-z][0-9A-Za-z.-]*\.tgz\Z')
DIGEST = re.compile(r'[0-9a-f]{64}\Z')


def stage(source, destination):
    source, destination = Path(source), Path(destination)
    manifest = (source / 'manifest.json').read_bytes()
    data = json.loads(manifest)
    rows = data.get('artifacts')
    if data.get('schema') != 1 or not isinstance(rows, list) or len(rows) != 3:
        raise ValueError('expected three manifest packages')
    payloads, kinds = {}, set()
    for row in rows:
        name, expected = row.get('file'), row.get('sha256')
        match = PACKAGE.fullmatch(name) if isinstance(name, str) else None
        if not match or not isinstance(expected, str) or not DIGEST.fullmatch(expected) or match[1] in kinds:
            raise ValueError('invalid or duplicate package identity')
        kinds.add(match[1])
        file = source / name
        if file.is_symlink() or not file.is_file():
            raise ValueError('package missing or not a regular file')
        raw = file.read_bytes()
        if hashlib.sha256(raw).hexdigest() != expected:
            raise ValueError('package digest mismatch')
        payloads[name] = raw
    if kinds != {'paseo', 'omnigent-plugin', 'agent-shared-runtime'}:
        raise ValueError('incomplete package set')
    destination.mkdir(parents=True, exist_ok=True)
    if any(p.name not in payloads for p in destination.glob('*.tgz')):
        raise ValueError('unexpected archive already staged')
    payloads['frozen-packages.json'] = manifest
    for name, raw in payloads.items():
        target = destination / name
        if target.is_symlink() or (target.exists() and (not target.is_file() or target.read_bytes() != raw)):
            raise ValueError('staged destination conflicts')
    for name, raw in payloads.items():
        (destination / name).write_bytes(raw)
        if (destination / name).read_bytes() != raw:
            raise ValueError('staged bytes changed')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('usage: stage-frozen-packages.py SOURCE DESTINATION')
    stage(sys.argv[1], sys.argv[2])
