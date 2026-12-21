#!/usr/bin/env python3
"""v0.2.21 Windows controller for the repository's unchanged, isolated WSL2 scenario."""
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import secrets
import subprocess
import sys
import tempfile

COMMIT = '615cab77932f1669be8c0599e5b41a8f3925c81b'
TREE = 'fac043fde9b966086b01e0e072821aa24e3ac581'
CONTROLLER = '860a092838637e8c0bdbb3508ad008ca40d626c3e22662cc1536b21a6feb2a3e'
AUTHORITY = 'a99f675c8fcef1b4efa137e59fde46788fb82777b86263ab6f50232f393e64ce'
ART = 'c11ebcfcfbfda4825a34220328734d5bc1e829a8705872d9bb1cca53455097d9'
MODE = 'owned-subreaper'
CHECKS = ['install-' + name for name in 'node fetch piweb clis shared paseo omnigent wire'.split()] + [
    'immutable-installed-package-members', 'plugin-installs-its-own-omnigent',
    'owned-http-plugin-0.3.47-antigravity.0', 'current-bridge-add-remove-and-unrelated-sentinels',
    'owned-http-plugin-0.3.47-antigravity.0', 'owned-restart-sentinel-preservation']
ENV = dict(PATH='/usr/bin:/bin', LANG='C.UTF-8', HOME='/nonexistent', GIT_OPTIONAL_LOCKS='0',
           GIT_TERMINAL_PROMPT='0')


def require(value, code):
    if not value:
        raise SystemExit(code)


def kernel_check():
    require(sys.platform == 'linux' and 'microsoft-standard-wsl2' in os.uname().release.lower(),
            'WSL2_KERNEL_REQUIRED')
    require(os.geteuid() != 0 and os.uname().machine == 'x86_64', 'WSL_NORMAL_USER_X64_REQUIRED')
    release = Path('/etc/os-release').read_text().splitlines()
    require(any(line in ('ID=ubuntu', 'ID="ubuntu"') for line in release), 'WSL_UBUNTU_REQUIRED')


def inputs(root, artifact):
    require(root.is_absolute() and artifact.is_absolute() and artifact.is_file()
            and not artifact.is_symlink(), 'EXPECTED_LOCAL_INPUTS')
    with artifact.open('rb') as f:
        require(hashlib.file_digest(f, 'sha256').hexdigest() == ART, 'PI_WEB_DIGEST')
    script = root / 'scripts/owned-ubuntu-acceptance-ci.py'
    raw = script.read_bytes()
    require(hashlib.sha256(raw).hexdigest() == CONTROLLER, 'CONTROLLER_PIN')
    ctrl = runpy.run_path(str(script))
    bound = ctrl['source_identity'](COMMIT, source=root)
    authority = bound['sourceAuthority']
    require(bound['candidateTree'] == TREE and authority['authoritySha256'] == AUTHORITY
            and authority['custodyMode'] == MODE, 'AUTHORITY_BINDING')
    return ctrl, authority


def run_owned(root, artifact):
    kernel_check()
    ctrl, authority = inputs(root, artifact)
    parent = Path(tempfile.mkdtemp(prefix='pa-wsl-', dir='/tmp'))
    token = secrets.token_hex(32)
    command = ['/usr/bin/python3', '-B', str(root / authority['roles']['driver'][0]),
               '--mode', 'acceptance', '--platform', 'wsl2', '--supervisor', MODE,
               '--parent', str(parent), '--piweb-artifact', str(artifact),
               '--piweb-artifact-sha256', ART, '--source-authority-sha256', AUTHORITY,
               '--run-token', token]
    # Let the driver enforce its own deadline and complete bounded teardown.
    result = subprocess.run(command, cwd=root, env=ENV, capture_output=True, stdin=subprocess.DEVNULL)
    if result.returncode:
        # Only bounded reason codes and progress may leave the distro.
        reason, count = 'DRIVER_FAILED', 0
        try:
            files = list(parent.glob('*.receipt.json'))
            if len(files) == 1 and not files[0].is_symlink() and files[0].stat().st_size <= 65536:
                failed = ctrl['strict_json'](files[0].read_bytes())
                count = min(len(failed.get('checks', [])), len(CHECKS))
                code = failed.get('failure', 'TEARDOWN')
            else:
                code = json.loads(result.stderr).get('code')
            if isinstance(code, str) and re.fullmatch('[A-Z][A-Z0-9_]{1,62}', code):
                reason = code
        except (OSError, TypeError, ValueError, AttributeError):
            pass
        raise SystemExit(f'HOLD_{count}_{reason}')
    (path,) = parent.glob('*.receipt.json')
    require(path.is_file() and not path.is_symlink() and path.stat().st_size <= 65536, 'RECEIPT_FILE')
    receipt = path.read_bytes()
    report = ctrl['strict_json'](receipt)
    fields = ctrl['receipt_values'](receipt, authority)
    require(fields['scope'] == 'owned-platform-scenario' and type(fields['schema']) is int
            and fields['schema'] == 1 and fields['status'] == 'OWNED_SCENARIO_COMPLETED'
            and fields['supervisor'] == MODE and fields['runToken'] == token
            and fields['piwebArtifactSha256'] == ART and fields['sourceAuthoritySha256'] == AUTHORITY
            and fields['sourceLockSha256'] == ctrl['INSTALLER']['sha256']
            and fields['baseSourceReference'] == ctrl['BASE_COMMIT']
            and fields['pluginSha256'] == ctrl['PLUGIN_SHA'], 'RECEIPT_BINDING')
    platform = report['platform']
    require(platform['ubuntuVersion'] == '24.04' and platform['requested'] == 'wsl2' and platform['kernel'] == os.uname().release
            and platform['wsl2KernelObserved'] is True and platform['supervisor'] == MODE,
            'RECEIPT_PLATFORM')
    require(report['checks'] == CHECKS and report['providerTurns'] == 0
            and all(report[k] is False for k in ('providerAcceptance', 'modelCredentialsAdopted',
                'persistentServiceTested', 'rebootAcceptance', 'realUbuntuAcceptance', 'realWSL2Acceptance'))
            and report['uncertainProcesses'] == [] and fields['teardownVerified'] is True
            and fields['privateRootRetained'] is False, 'INCOMPLETE_OR_UNCLEAN')
    inputs(root, artifact)
    # Keep the private raw receipt inside the disposable distro. Export only the digest.
    return dict(outcome='OWNED_WSL2_SCENARIO', commit=COMMIT, checks=len(CHECKS),
                receiptSha256=hashlib.sha256(receipt).hexdigest(), teardown=True,
                providerTurns=0, rebootTested=False, productionAdmission=False,
                kernel=platform['kernel'], ubuntu=platform['ubuntuVersion'], tree=TREE,
                realWSL2Acceptance=False, piWebSha256=ART, authoritySha256=AUTHORITY)


def check_distribution(data, distro):
    listing = data.decode('utf-16-le' if b'\0' in data else 'utf-8-sig')
    rows = [line.lstrip('\ufeff').lstrip(' *\t').split() for line in listing.splitlines()]
    require(sum(len(row) >= 3 and row[0] == distro and row[-1] == '2' for row in rows) == 1,
            'DISTRO_VERSION_2_REQUIRED')


if __name__ == '__main__':
    try:
        print(json.dumps(run_owned(Path('/home/tester/kit'), Path('/home/tester/web.tar.gz'))))
    except Exception as exc:
        raise SystemExit('HOLD_' + type(exc).__name__) from None
