"""Run only on the public repository's disposable hosted Windows VM."""
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import runpy
import secrets
import subprocess as sp
import tempfile
import time

HERE = Path(__file__).resolve().parent
OWNED = HERE / 'owned.py'
pins = runpy.run_path(str(OWNED))
require = pins['require']
IMAGE = 'https://releases.ubuntu.com/24.04.5/ubuntu-24.04.5-wsl-amd64.wsl'
IMAGE_SHA = 'bb415d824822c4b878125729af451a5d18fb13d1cf5cbed9a7393ad64ac6039e'
ROUTES = ('/', '/api/home', '/omnigent', '/api/omnigent')


def windows_http():
    for route in ROUTES:
        conn = http.client.HTTPConnection('127.0.0.1', 30141, timeout=4)
        try:
            conn.request('GET', route)
            resp = conn.getresponse()
            body = resp.read(4 * 1024 * 1024)
            if resp.status != 200 or not body:
                return False
            if route == '/api/omnigent':
                plugin = json.loads(body)
                if plugin.get('active') is not True or plugin.get('version') != '0.3.47-antigravity.0':
                    return False
        except (OSError, http.client.HTTPException, ValueError):
            return False
        finally:
            conn.close()
    return True


def run(wsl, name, work):
    def guest(user):
        home = '/root' if user == 'root' else '/home/tester'
        return [wsl, '--distribution', name, '--user', user, '--cd', '/', '--exec',
                '/usr/bin/env', '-i', 'PATH=/usr/sbin:/usr/bin:/sbin:/bin', 'LANG=C.UTF-8',
                'HOME=' + home, 'USER=' + user, 'GIT_TERMINAL_PROMPT=0']

    shell = (HERE / 'guest.sh').read_bytes().replace(b'\r\n', b'\n')
    script = ['/bin/bash', '-s', '--']
    tester = guest('tester')
    listing = sp.check_output([wsl, '--list', '--verbose'], timeout=30)
    pins['check_distribution'](listing, name)
    print('WSL2 confirmed by Windows. Preparing Ubuntu prerequisites.')
    sp.run(guest('root') + script + ['prepare'], input=shell, timeout=600, check=True)
    sp.run(tester + script + ['inputs', pins['COMMIT'], pins['TREE'], pins['ART']],
           input=shell, timeout=420, check=True)

    print('Running the unmodified v0.2.21 owned scenario as an ordinary user.')
    child = sp.run(tester + ['/usr/bin/python3', '-I', '-B', '-'],
                   input=OWNED.read_bytes(), capture_output=True, timeout=1950)
    if child.returncode:
        for line in child.stderr.decode(errors='ignore').splitlines():
            if re.fullmatch(r'[A-Z][A-Za-z0-9_]{1,90}', line):
                print(line)
        raise SystemExit('WSL_SCENARIO_HOLD')
    result = json.loads(child.stdout)
    require(result['outcome'] == 'OWNED_WSL2_SCENARIO' and result['commit'] == pins['COMMIT']
            and result['checks'] == 14 and result['teardown'] is True
            and re.fullmatch('[0-9a-f]{64}', result['receiptSha256']), 'WSL_SUMMARY')
    print('Owned result', json.dumps(result, sort_keys=True))

    print('Installing a separate instance for the Windows HTTP checks.')
    sp.run(tester + script + ['install'], input=shell, timeout=1300, check=True)
    for attempt in (1, 2):
        require(not windows_http(), 'UNEXPECTED_EXISTING_SERVICE')
        server = sp.Popen(tester + script + ['start'], stdin=sp.PIPE, stdout=sp.DEVNULL)
        server.stdin.write(shell)
        server.stdin.close()
        try:
            for _ in range(90):
                require(server.poll() is None, 'WEB_START_FAILED')
                if windows_http():
                    break
                time.sleep(1)
            else:
                raise SystemExit('WINDOWS_LOOPBACK_FAILED')
            print(f'Windows HTTP round {attempt} passed', *ROUTES)
            edge = Path(os.environ['ProgramFiles(x86)']) / 'Microsoft/Edge/Application/msedge.exe'
            dom = sp.run([edge, '--headless', '--disable-gpu', '--no-first-run',
                          '--user-data-dir=' + str(work / f'edge-{attempt}'), '--dump-dom',
                          'http://127.0.0.1:30141/'], capture_output=True, timeout=70)
            require(dom.returncode == 0 and b'<html' in dom.stdout.lower()
                    and b'<script' in dom.stdout.lower() and b'chrome-error://' not in dom.stdout
                    and b'ERR_CONNECTION_' not in dom.stdout, 'EDGE_DOM')
            print(f'Edge loaded Pi Web in round {attempt}')
        finally:
            sp.run([wsl, '--terminate', name], stdout=sp.DEVNULL, timeout=50, check=True)
            server.wait(timeout=30)
        require(not windows_http(), 'SERVICE_SURVIVED_TERMINATE')
    # The separately installed application must also survive a distro restart
    # via its own service units. Keep only a root sleep process open for WSL.
    setup = (HERE / 'services.sh').read_bytes().replace(b'\r\n', b'\n')
    root = guest('root')
    sp.run(root + script + ['configure'], input=setup, timeout=90, check=True)
    sp.run([wsl, '--terminate', name], stdout=sp.DEVNULL, timeout=50, check=True)
    for phase in ('provision', 'observe'):
        print('Testing systemd services', phase)
        holder = sp.Popen(root + ['/bin/sleep', '360'], stdin=sp.DEVNULL)
        try:
            sp.run(root + script + [phase], input=setup, timeout=310, check=True)
            require(holder.poll() is None, 'HOLDER_EXITED')
            require(windows_http(), 'SYSTEMD_WINDOWS_HTTP')
            print('Windows verified systemd service', phase, *ROUTES)
        finally:
            sp.run([wsl, '--terminate', name], stdout=sp.DEVNULL, timeout=50, check=True)
            holder.wait(timeout=30)
        require(not windows_http(), 'SERVICE_SURVIVED_TERMINATE')
    # Preserve the scope of the original receipt, which covers only the owned scenario.
    result['separateInstall'] = dict(antigravityVersion='1.5.25', installStages=11,
                                     systemdAutoStartAfterDistroRestart=True,
                                     units=['pi-web.service', 'woow-native-connection.service'],
                                     restartCounts=[0, 0], windowsHttpRounds=4)
    result.update(windowsWslVersion=2, windowsHttpRoutes=list(ROUTES), edgeLoads=2,
                  distroRestart=True, persistentServiceTested=False, ubuntuImageSha256=IMAGE_SHA)
    return result


def main():
    require(os.name == 'nt' and os.environ.get('TEST_RUNNER') == 'github-hosted'
            and os.environ.get('GITHUB_REPOSITORY') == 'WOOWTECH/Woow_native_os_pi_agent',
            'HOSTED_WINDOWS_REQUIRED')
    system = Path(os.environ['SystemRoot']) / 'System32'
    wsl = system / 'wsl.exe'
    name = 'NativeTest-' + secrets.token_hex(8)
    with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as folder:
        work = Path(folder)
        image = work / 'ubuntu.wsl'
        sp.run([system / 'curl.exe', '-qfsSL', '--proto', '=https', '--retry', '3',
                '--max-time', '360', IMAGE, '-o', image], timeout=600, check=True)
        with image.open('rb') as stream:
            require(hashlib.file_digest(stream, 'sha256').hexdigest() == IMAGE_SHA, 'IMAGE_DIGEST')
        print('Verified Ubuntu 24.04.5 WSL x64 image.')
        sp.run([wsl, '--import', name, work / 'ubuntu', image, '--version', '2'],
               timeout=240, check=True)
        try:
            result = run(wsl, name, work)
        finally:
            # Never touch any other distro or the global WSL VM.
            sp.run([wsl, '--unregister', name], stdout=sp.DEVNULL, timeout=90, check=True)
    result['distroRemoved'] = True
    receipt = json.dumps(result, sort_keys=True)
    print('WSL2_RESULT', receipt)
    Path(os.environ['GITHUB_STEP_SUMMARY']).write_text(
        '### Native v0.2.21 on Windows WSL2\n\n    ' + receipt + '\n', encoding='utf-8')


if __name__ == '__main__':
    main()
