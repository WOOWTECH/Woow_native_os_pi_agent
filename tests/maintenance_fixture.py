"""Explicit fake-SDK transport for native adapter tests ONLY.

The production require_maintenance_preservation method is executed unchanged.
Only its subprocess transport receives a labelled synthetic proof; this is not
SDK/source admission. Never installed by wire and never a production skip flag.

What the proof must say is what the plugin under test accepts: the Omnigent release its overlay was captured from
and the hash of the overlaid source. Both are read from the plugin's own src/native-maintenance/source-lock.json,
so that the fixtures follow the plugin that lib/pins.sh pins instead of naming one Omnigent release themselves.
"""
from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import sys
from unittest.mock import patch


def plugin_guard_identity(plugin_root):
    """(Omnigent release, sha256 of the overlaid bridge source) that the plugin in plugin_root accepts."""
    lock = json.loads((Path(plugin_root) / 'src/native-maintenance/source-lock.json').read_text())
    files = lock['files']
    assert len(files) == 1 and files[0]['target'] == 'omnigent/native/native_bridge_common.py', files
    core, source = lock['capturedCoreVersion'], files[0]['afterSha256']
    assert core and len(source) == 64, (core, source)
    return core, source


@contextmanager
def guard_receipt_fixture(module, binary, plugin_root):
    core_version, source_sha256 = plugin_guard_identity(plugin_root)
    calls = []
    def reply(argv, **options):
        assert argv[:3] == [sys.executable, '-I', '-B']
        assert Path(argv[3]).name == 'maintenance_preservation.py'
        assert argv[4:6] == ['--omnigent-bin', str(binary)]
        assert options['timeout'] == 30
        calls.append(argv)
        proof = dict(schema='plugin-native-maintenance-preservation/v2',ok=True,state='verified',
                     sourceSha256=source_sha256,
                     sdkImported=False,distribution='omnigent',coreVersion=core_version,
                     consoleEntryPoint='omnigent.cli:main',consoleScriptValidated=True,
                     pythonExecutable=sys.executable,consoleScript=str(Path(binary).resolve()),consoleScriptSha256='f'*64)
        return subprocess.CompletedProcess(argv,0,json.dumps(proof),'')
    with patch.object(module.subprocess,'run',reply):
        yield calls
