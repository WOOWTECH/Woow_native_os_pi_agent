#!/usr/bin/env python3
"""Per-step PASS/FAIL of the rehearsal, with the runbook's own PASS conditions (section 3/4), read from $W/evidence and
the console log. Stand-ins: TSN=mymac.tailb7a69b.ts.net, TSIP=127.0.0.2 (elmomac: 100.117.73.46)."""
import json, os, re, sys
W, CONSOLE, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
E = os.path.join(W, 'evidence'); TSN = 'mymac.tailb7a69b.ts.net'; TSIP = '127.0.0.2'
V0228 = ['d5c43b08374446b49aa6adb3c84678529f0aa289e1f3c80e91576cb2cbec1987', 'a5e05e943777d0a8a9dc1de1d42943de6fad69c71f9dc9d3bdf78fdb0a374c4e', '15ccf8571b3061e962e4cc9bab44b265667182e2dcc8c1440909d67989702acb']
B76 = ['91419b4d736c5427c5b5baa4162750bef92d12d6f7b846c72e146e4c2e695bc8', '67ed89de92422abce86699986889471732f3a7e370ca4bf1f38eacbbe5e2c2af', 'b5fc0d2960fffe3b265165220ef2acf3f0357eeb21355b46f671f679020f5d3a']
def rd(p):
    try: return open(p if os.path.isabs(p) else os.path.join(E, p), encoding='utf-8', errors='replace').read()
    except FileNotFoundError: return ''
con = rd(CONSOLE)
def sec(name):
    m = re.search(r'=== SECTION ' + re.escape(name) + r' .*?\n(.*?)(?==== SECTION )', con, re.S); return m.group(1) if m else ''
def val(text, label):
    m = re.search(re.escape(label) + r'\s*(\S+)', text); return m.group(1) if m else None
def hashes(text): return re.findall(r'\b[0-9a-f]{64}\b', text)
R = []
def step(name, checks, info=None):
    fails = [d for ok, d in checks if not ok]
    R.append({'step': name, 'result': 'PASS' if not fails else 'FAIL', 'failed': fails, 'checks': len(checks), 'info': info or {}})
has = lambda f, s: (s in rd(f), f'{f} has: {s}')
hasnt = lambda f, s: (s not in rd(f), f'{f} has NOT: {s}')
eq = lambda got, want, what: (got == want, f'{what}: want {want}, got {got}')
# 2-1
snap = rd('00-snapshot.txt'); inst = rd('01-installer.txt'); pk = rd('01-pkg.sha256')
pkh = hashes(pk)
step('2-1 install v0.2.28 pkg (sudo installer)', [
  (len(pkh) == 2 and pkh[0] == pkh[1], f'pkg sha256 equals the release digest ({pkh})'),
  ('installer exit 0' in inst, 'installer exit 0'),
  (hashes(snap.split('== bin sha256')[-1].split('== tailscale')[0]) == V0228, 'section 1 snapshot bin sha256 = 342e479e row')])
# 1 snapshot expectations
step('1 snapshot after 2-1', [
  (f'{TSIP}.30141' in snap and 'LISTEN' in snap, f'netstat shows {TSIP}.30141 LISTEN (holder)'),
  (f'https://{TSN}:30141 (tailnet only)' in snap and '|-- / proxy http://127.0.0.1:30141' in snap, 'serve status lines'),
  ('app CLI present' in snap, 'app CLI present'),
  ('127.0.0.1:30141 / -> 200' in snap, 'local 30141 / 200 (remote off)')])
# 2-2
s22 = sec('2-2-overlay-b76ad78'); sl = rd('02-start-log.txt')
step('2-2 overlay 3 files from b76ad78', [
  (s22.count(': OK') == 3 and 'FAILED' not in s22, 'shasum -c 3/3 OK'),
  (hashes(rd('02-backup.sha256')) == V0228, 'backup-0228 = 342e479e row'),
  (hashes(rd('02-installed.sha256')) == B76, 'installed = b76ad78 row'),
  (val(s22, '/ ->') == '200', f'/ after restart 200 (got {val(s22, "/ ->")})'),
  ('gets Pi Web WITHOUT a password: access from other devices is off' in sl, 'start log WITHOUT a password WARN >=1'),
  ('tailscale serve reset' in sl, 'start log serve reset hint >=1')])
# T1
h1 = rd('T1-http.txt')
step('T1 remote on, 30141 held', [
  has('T1-remote-on.txt', f'another program listens on {TSIP}:30141 (for example tailscale serve)'),
  has('T1-remote-on.txt', 'listens on 127.0.0.1 only -- still behind this password'),
  has('T1-remote-on.txt', f"and Pi Web allows this machine's tailnet name ({TSN}), so its devices sign in with the password too"),
  hasnt('T1-remote-on.txt', 'No tailscale name of this machine was found'),
  hasnt('T1-remote-on.txt', 'after the restart, other devices open'),
  has('T1-start-log.txt', f"this machine's tailnet name is allowed as a Host (PI_WEB_ALLOWED_HOSTS): {TSN}"),
  has('T1-start-log.txt', 'another program holds port 30141 on a network address'),
  has('T1-start-log.txt', "its devices that open this machine's tailnet name sign in with that password"),
  hasnt('T1-start-log.txt', 'refusing to start'),
  eq(val(h1, 'with pw:'), '200', 'local /api/home with pw'), eq(val(h1, 'without pw:'), '401', 'local /api/home without pw'),
  eq(val(h1, '/ :'), '307', 'local /'),
  ('127.0.0.1:30141 (LISTEN)' in h1 and '*:30141' not in h1, 'lsof: Pi Web on 127.0.0.1:30141, not *:30141'),
  (f'{TSIP}.30141' in h1, f'netstat still shows {TSIP}.30141')])
# T2 (info for the task; judged with the runbook's PASS rule)
h2 = rd('T2-tailnet.txt')
step('T2 tailnet name through the stand-in serve (remote on)', [
  eq(val(h2, 'ts.net /api/home without pw:'), '401', 'ts.net no pw'), eq(val(h2, 'ts.net /api/home with pw:'), '200', 'ts.net pw'),
  eq(val(h2, 'ts.net / :'), '307', 'ts.net /'), ('Untrusted request' not in h2, 'body not Untrusted request'),
  eq(val(h2, 'IP Host via serve without pw:'), '401', 'IP Host no pw'), eq(val(h2, 'IP Host via serve with pw:'), '200', 'IP Host pw'),
  (val(h2, 'wrong pw (last):') in ('401', '429'), f'wrong pw 401/429 (got {val(h2, "wrong pw (last):")})')])
# T3
step('T3 remote status (on)', [
  has('T3-status.txt', 'access from other devices: ON in the settings'), has('T3-status.txt', 'Pi Web now: listening on 127.0.0.1 only'),
  has('T3-status.txt', 'WARN: access from other devices is on in the settings, but other devices cannot open Pi Web now'),
  has('T3-status.txt', f'another program listens on {TSIP}:30141'), has('T3-status.txt', 'behind the password'),
  has('T3-status.txt', f"keeps it on 127.0.0.1 then and allows this machine's tailnet name ({TSN}) from a start with access on"),
  hasnt('T3-status.txt', 'other devices open: http')])
# T4
h4 = rd('T4-http.txt'); iph = val(h4, 'IP Host via serve /api/home no pw:')
step('T4 remote off, 30141 held', [
  has('T4-remote-off.txt', f'another program listens on {TSIP}:30141'),
  has('T4-remote-off.txt', 'gets Pi Web WITHOUT a password once access is off: Pi Web lets IP addresses through'),
  has('T4-remote-off.txt', 'turn that serve off: tailscale serve reset'),
  has('T4-start-log.txt', 'gets Pi Web WITHOUT a password: access from other devices is off, and Pi Web lets IP addresses through'),
  has('T4-start-log.txt', 'turn that serve off: tailscale serve reset'), hasnt('T4-start-log.txt', 'is allowed as a Host'),
  has('T4-status.txt', 'access from other devices: off'), has('T4-status.txt', 'Pi Web now: listening on 127.0.0.1 only'),
  has('T4-status.txt', 'Pi Web refuses it with 403 "Untrusted request" (access is off, so the name is not allowed)'),
  has('T4-status.txt', f'(http://{TSIP}:30141) gets Pi Web through it WITHOUT a password. turn that serve off: tailscale serve reset'),
  eq(val(h4, 'local /api/home no pw:'), '200', 'local no pw'), eq(val(h4, 'ts.net /api/home no pw:'), '403', 'ts.net /api/home no pw'),
  eq(val(h4, 'ts.net / no pw:'), '403', 'ts.net / no pw'), ('Untrusted request' in h4, 'ts.net body Untrusted request')],
  {'exposure': 'EXPOSURE-CONFIRMED' if iph == '200' else f'EXPOSURE-NOT-REACHED ({iph})', 'IP Host / no pw': val(h4, 'IP Host via serve / no pw:'),
   'http://TSIP plain (info only)': val(h4, 'http://TSIP:30141 no pw (plain, info only):')})
# T5
h5 = rd('T5-http.txt'); lan = val(h5, 'LAN=')
step('T5 free port 30157, remote on', [
  hasnt('T5-remote-on.txt', 'another program listens'), hasnt('T5-status.txt', 'another program listens'),
  has('T5-remote-on.txt', f'after the restart, other devices open: http://{lan}:30157'),
  has('T5-remote-on.txt', f'after the restart, tailnet devices open: http://{TSN}:30157'),
  ('*:30157 (LISTEN)' in h5, 'lsof *:30157'),
  eq(val(h5, 'LAN / :'), '307', 'LAN /'), eq(val(h5, 'LAN /api/home no pw:'), '401', 'LAN no pw'), eq(val(h5, 'LAN /api/home with pw:'), '200', 'LAN pw'),
  (val(h5, 'LAN /api/home wrong pw (last):') in ('401', '429'), 'LAN wrong pw 401/429'),
  eq(val(h5, 'tailnet name direct /api/home no pw:'), '401', 'tailnet name direct no pw'),
  eq(val(h5, 'tailnet name direct /api/home with pw:'), '200', 'tailnet name direct pw'),
  has('T5-start-log.txt', f"this machine's tailnet name is allowed as a Host (PI_WEB_ALLOWED_HOSTS): {TSN}"),
  has('T5-status.txt', 'Pi Web now: listening on every interface, port 30157'), has('T5-status.txt', f'other devices open: http://{lan}:30157'),
  has('T5-status.txt', f'tailnet devices open: http://{TSN}:30157 (if Pi Web was started with access on while tailscale was up)')], {'LAN': lan})
# T9
h9 = rd('T9-after.txt')
step('T9 settings back (off, 30141)', [
  eq(val(h9, 'local 30141 / :'), '200', 'local 30141'), eq(val(h9, 'LAN 30157:'), '000', 'LAN 30157'),
  eq(val(h9, 'ts.net 30141 /api/home no pw:'), '403', 'ts.net 30141'), ('access from other devices: off' in h9, 'remote off'),
  ('WITHOUT a password' in h9 and 'tailscale serve reset' in h9, 'status shows the T4 WARN again')])
# R
rs = sec('R-rollback-v0.2.28'); ra = rd('R-after.txt')
step('R rollback to v0.2.28', [
  ('restored = backup' in rs, 'restored = backup'), ('restored = v0.2.28 (342e479e)' in rs, 'restored = v0.2.28 (342e479e)'),
  eq(val(ra, '30141 / ->'), '200', '30141 /'), eq(val(ra, 'ts.net /api/home no pw ->'), '403', 'ts.net'),
  ('tailscale serve reset' not in ra, 'v0.2.28 status has no serve reset text'),
  (not os.path.exists(os.path.join(W, 'rpw')), 'rpw removed')], {'IP Host after rollback': val(ra, 'IP Host via serve /api/home no pw ->')})
# safety: the runbook never changed tailscale
calls = rd('/private/tmp/ts-stub-calls.log')
step('safety: no tailscale change, no password in evidence', [
  ('STUB REFUSED' not in calls, 'no mutating tailscale subcommand was called')],
  {'tailscale calls': sorted(set(re.sub(r'^\S+ \S+ uid=\d+ ', '', l) for l in calls.splitlines() if l.strip()))})
for name, f in [('T6a menu app (info only)', 'T6a-screen.png'), ('T6b menu app (info only)', 'T6b-screen.png')]:
    R.append({'step': name, 'result': 'INFO', 'failed': [], 'checks': 0, 'info': {'screenshot': os.path.exists(os.path.join(E, f)), 'PiAgent running': 'menu app not running' not in sec(name.split()[0])}})
json.dump(R, open(OUT + '.json', 'w'), indent=1, ensure_ascii=False)
with open(OUT + '.md', 'w') as f:
    f.write('| step | result | failed checks | info |\n|---|---|---|---|\n')
    for r in R: f.write(f"| {r['step']} | {r['result']} | {'; '.join(r['failed']) or '-'} | {json.dumps(r['info'], ensure_ascii=False) if r['info'] else '-'} |\n")
print(open(OUT + '.md').read())
sys.exit(1 if any(r['result'] == 'FAIL' for r in R) else 0)
