#!/usr/bin/env node
// Access from other devices and the saved port, with the real Pi Web (native 0.2.26, docs/DESKTOP-CONTROLS.md).
//
//   PIWEB_TREE=<built Pi Web tree, the folder of bin/pi-web.js> node --test --test-timeout=240000 tests/remote-access-live.mjs
//
// A temporary install around that tree (rootfs/bin's start script, settings and preview helper; the AI 帳號 page files),
// started the way the service starts it (pi-web-start.sh, no PI_WEB_HOSTNAME, no PI_WEB_PASSWORD, the port from the
// saved file), then asked over HTTP:
//   remote on   every interface; this machine's network address answers 307 to /login, the login answers 401 to a
//               wrong password and 200 to the right one, the session cookie opens the page, /ai-accounts and the API,
//               Basic auth (user pi) opens the API, 127.0.0.1 needs the login too; the password is in no log line
//   remote off  127.0.0.1 only: the network address refuses the connection; 127.0.0.1 answers without a password; a
//               port saved with `pi-agent port N --no-restart` is the one Pi Web takes at its next start
//   busy port   another program on the saved port: pi-web-start.sh exits 75 with a plain message
// The server listens on every interface only in the first test: a random high port, a throwaway password, for
// seconds. Every process is started in its own process group and killed with it. Linux and macOS; the check of the
// listening address reads /proc/net/tcp and runs on Linux only.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const tree = process.env.PIWEB_TREE ? path.resolve(process.env.PIWEB_TREE) : '';
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const lan = Object.values(os.networkInterfaces()).flat().find(a => a && a.family === 'IPv4' && !a.internal)?.address;

if (!tree || !fs.existsSync(path.join(tree, 'bin/pi-web.js'))) {
  test('PIWEB_TREE names a built Pi Web tree', { skip: process.env.CI ? false : 'PIWEB_TREE is not set' }, () => {
    assert.fail('PIWEB_TREE must name a built Pi Web tree (the folder of bin/pi-web.js)');
  });
} else {
  const freePort = () => new Promise((resolve, reject) => {
    const s = net.createServer(); s.once('error', reject);
    s.listen(0, '127.0.0.1', () => { const { port } = s.address(); s.close(() => resolve(port)); });
  });

  function request(host, port, pathName, { method = 'GET', headers = {}, body } = {}) {
    return new Promise((resolve, reject) => {
      const req = http.request({ host, port, path: pathName, method, headers, timeout: 15000 }, res => {
        let text = ''; res.setEncoding('utf8');
        res.on('data', c => { if (text.length < 400000) text += c; });
        res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, text }));
      });
      req.once('timeout', () => req.destroy(new Error('timeout')));
      req.once('error', reject);
      if (body) req.write(body);
      req.end();
    });
  }

  function makeInstall(t) {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'pa-remote-live-'));
    const pa = path.join(root, 'pa');
    for (const dir of ['bin', 'node/bin', 'data', 'home', 'logs', 'piweb/lib/node_modules/@agegr', 'lib', 'share']) fs.mkdirSync(path.join(pa, dir), { recursive: true });
    for (const f of ['pi-web-start.sh', 'pi-agent-env.sh', 'pi-agent-settings.sh', 'pi-web-rotate-preview.mjs', 'pi-agent']) {
      fs.copyFileSync(path.join(repo, 'rootfs/bin', f), path.join(pa, 'bin', f)); fs.chmodSync(path.join(pa, 'bin', f), 0o755);
    }
    fs.writeFileSync(path.join(pa, 'bin/pi-agent-share-state.mjs'), '');
    fs.cpSync(path.join(repo, 'rootfs/lib/pi-ai-accounts'), path.join(pa, 'lib/pi-ai-accounts'), { recursive: true });
    fs.cpSync(path.join(repo, 'rootfs/share/pi-ai-accounts'), path.join(pa, 'share/pi-ai-accounts'), { recursive: true });
    fs.symlinkSync(process.execPath, path.join(pa, 'node/bin/node'));
    fs.symlinkSync(tree, path.join(pa, 'piweb/lib/node_modules/@agegr/pi-web'));
    t.after(() => fs.rmSync(root, { recursive: true, force: true }));
    return { root, pa };
  }

  const servers = new Set();
  process.on('exit', () => { for (const s of servers) { try { process.kill(-s.child.pid, 'SIGKILL'); } catch {} } });

  async function start(inst, port, extra = {}) {
    const env = { HOME: path.join(inst.root, 'realhome'), PATH: `${path.dirname(process.execPath)}:/usr/bin:/bin`, PI_AGENT_HOME: inst.pa,
      PI_PASEO_SKIP_STARTUP: '1', NEXT_TELEMETRY_DISABLED: '1', TMPDIR: inst.root, LANG: 'C.UTF-8', ...extra };
    const child = spawn('/bin/bash', [path.join(inst.pa, 'bin/pi-web-start.sh')], { env, detached: true, stdio: ['ignore', 'pipe', 'pipe'] });
    const s = { child, output: '', exited: null };
    servers.add(s);
    child.stdout.on('data', c => { s.output += c; });
    child.stderr.on('data', c => { s.output += c; });
    s.done = new Promise(resolve => child.once('exit', (code, signal) => { s.exited = { code, signal }; resolve(s.exited); }));
    if (extra.__expectExit) return s;
    const begun = Date.now();
    for (;;) {
      if (s.exited) throw new Error(`pi-web-start.sh exited early (${JSON.stringify(s.exited)}):\n${s.output.slice(-3000)}`);
      try { const r = await request('127.0.0.1', port, '/login'); if (r.status < 500) break; } catch {}
      if (Date.now() - begun > 90000) throw new Error(`Pi Web did not answer on ${port}:\n${s.output.slice(-3000)}`);
      await sleep(250);
    }
    return s;
  }

  async function stop(s) {
    if (!s.exited) {
      try { process.kill(-s.child.pid, 'SIGTERM'); } catch {}
      const t = setTimeout(() => { try { process.kill(-s.child.pid, 'SIGKILL'); } catch {} }, 8000);
      await s.done; clearTimeout(t);
    }
    try { process.kill(-s.child.pid, 'SIGKILL'); } catch {}
    servers.delete(s);
  }

  // Linux: the local addresses that listen on PORT, from /proc/net/tcp (00000000 is every interface, 0100007F 127.0.0.1).
  const listening = port => {
    if (process.platform !== 'linux') return null;
    const hex = port.toString(16).toUpperCase().padStart(4, '0');
    return fs.readFileSync('/proc/net/tcp', 'utf8').split('\n').slice(1).map(l => l.trim().split(/\s+/))
      .filter(f => f[3] === '0A' && f[1]?.endsWith(`:${hex}`)).map(f => f[1].split(':')[0]);
  };

  const writeSettings = (inst, { port, remote, password }) => {
    if (port) fs.writeFileSync(path.join(inst.pa, 'pi-web-port'), `${port}\n`);
    const remoteFile = path.join(inst.pa, 'remote-access');
    if (remote) fs.writeFileSync(remoteFile, 'on\n'); else fs.rmSync(remoteFile, { force: true });
    if (password) {
      const file = path.join(inst.pa, 'remote-access-password');
      fs.writeFileSync(file, password, { mode: 0o600 }); fs.chmodSync(file, 0o600);
    }
  };

  test('remote on: every interface, and every browser needs the password', { skip: lan ? false : 'no network address on this machine' }, async t => {
    const inst = makeInstall(t);
    const port = await freePort();
    const password = `throwaway-${crypto.randomBytes(9).toString('hex')}`;
    writeSettings(inst, { port, remote: true, password });
    const s = await start(inst, port);
    t.after(() => stop(s));
    assert.match(s.output, /access from other devices is on: listening on every interface/);
    const addrs = listening(port);
    if (addrs) assert.deepEqual(addrs, ['00000000'], 'Pi Web listens on 0.0.0.0 only');
    const url = `http://${lan}:${port}`;
    const page = await request(lan, port, '/');
    assert.equal(page.status, 307, 'the network address asks for the password');
    assert.match(page.headers.location, /\/login/);
    const local = await request('127.0.0.1', port, '/');
    assert.equal(local.status, 307, 'so does 127.0.0.1');
    const login = pw => request(lan, port, '/api/web-auth', { method: 'POST', body: JSON.stringify({ password: pw }),
      headers: { 'content-type': 'application/json', origin: url, 'sec-fetch-site': 'same-origin' } });
    assert.equal((await login('wrong-password-123')).status, 401, 'a wrong password: 401');
    await sleep(2000);   // as upstream's smoke test: the throttle of the login after a wrong guess
    const right = await login(password);
    assert.equal(right.status, 200, 'the right password: 200');
    const cookie = String(right.headers['set-cookie']).split(';')[0];
    assert.equal((await request(lan, port, '/', { headers: { cookie } })).status, 200, 'signed in, the page opens from the network');
    const ai = await request(lan, port, '/ai-accounts?embedded=1');
    assert.equal(ai.status, 307, 'Settings › AI 帳號 asks for the login from the network too');
    assert.match(ai.headers.location, /\/login/);
    assert.equal((await request(lan, port, '/ai-accounts?embedded=1', { headers: { cookie } })).status, 200, 'and opens with the session');
    assert.equal((await request(lan, port, '/api/ai-accounts')).status, 401, 'its API answers 401 without the login');
    assert.equal((await request(lan, port, '/api/home')).status, 401, 'an API call without the password: 401');
    const basic = `Basic ${Buffer.from(`pi:${password}`).toString('base64')}`;
    assert.equal((await request(lan, port, '/api/home', { headers: { authorization: basic } })).status, 200, 'Basic auth as pi: 200');
    assert.ok(!s.output.includes(password), 'the password is in no log line');
  });

  // tailscale serve keeps the Host the tailnet device asked for (<machine>.<tailnet>.ts.net) when it forwards to
  // 127.0.0.1:PORT, and Pi Web's proxy.ts answers 403 "Untrusted request" to a Host name that is not loopback, not an IP
  // literal, not PI_WEB_HOSTNAME and not in PI_WEB_ALLOWED_HOSTS -- before the password check. Here a listener on
  // 127.0.0.2:PORT stands in for tailscale serve (as in tests/desktop-controls.sh and macOS 1b), and a request to
  // 127.0.0.1:PORT with the ts.net Host stands in for what tailscale serve forwards.
  const TSNET = 'pi-ci-stand-in.tailnet-0000.ts.net';
  const TSIP = '100.100.100.100';
  const TSIP6 = 'fd7a:115c:a1e0::1234';   // in Tailscale's IPv6 range; a stand-in, no real device
  const holdOn = async (t, port, address) => {
    const holder = net.createServer();
    await new Promise((resolve, reject) => { holder.once('error', reject); holder.listen(port, address, resolve); });
    t.after(() => holder.close());
  };
  // A tailscale stand-in on PATH: `tailscale status --json` names this machine TSNET (with MagicDNS's trailing dot).
  const tailscaleStub = inst => {
    const dir = path.join(inst.root, 'ts-stub'); fs.mkdirSync(dir, { recursive: true });
    const json = JSON.stringify({ BackendState: 'Running', Self: { DNSName: `${TSNET}.` }, Peer: { a: { DNSName: 'peer.tailnet-0000.ts.net.' } } });
    fs.writeFileSync(path.join(dir, 'tailscale'), `#!/bin/sh\n[ "$1 $2" = "status --json" ] && printf '%s\\n' '${json}'\nexit 0\n`, { mode: 0o755 });
    return `${dir}:${path.dirname(process.execPath)}:/usr/bin:/bin`;
  };
  const statuses = async (port, host, extra = {}) => {
    const page = await request('127.0.0.1', port, '/', { headers: { host, ...extra } });
    const api = await request('127.0.0.1', port, '/api/home', { headers: { host, ...extra } });
    return { page: page.status, api: api.status, pageText: page.text.slice(0, 80), location: page.headers.location || '' };
  };

  test('tailscale serve stand-in, remote on, no tailscale CLI: a ts.net Host is still refused (403), an IP Host meets the password', async t => {
    const inst = makeInstall(t);
    const port = await freePort();
    await holdOn(t, port, '127.0.0.2');
    const password = `throwaway-${crypto.randomBytes(9).toString('hex')}`;
    writeSettings(inst, { port, remote: true, password });
    const s = await start(inst, port);
    t.after(() => stop(s));
    assert.match(s.output, /another program holds port \d+ on a network address/);
    const addrs = listening(port);
    if (addrs) assert.ok(addrs.includes('0100007F') && !addrs.includes('00000000'), `Pi Web fell back to 127.0.0.1: ${addrs}`);
    const name = await statuses(port, `${TSNET}`);
    const ip = await statuses(port, `${TSIP}:${port}`);
    console.log(`NO-CLI remote-on ts.net Host: / ${name.page} (${JSON.stringify(name.pageText)}), /api/home ${name.api}; tailnet IP Host: / ${ip.page} ${ip.location}, /api/home ${ip.api}`);
    assert.equal(name.page, 403, 'no tailscale name found: the ts.net Host is refused before the password check');
    assert.match(name.pageText, /Untrusted request/);
    assert.equal(name.api, 403);
    assert.equal(ip.page, 307, 'an IP literal Host passes the Host check and meets the password');
    assert.equal(ip.api, 401);
    assert.ok(!s.output.includes(password), 'the password is in no log line');
  });

  test('tailscale serve stand-in, remote on, tailscale names this machine: the ts.net Host meets the password (401 without, 200 with)', async t => {
    const inst = makeInstall(t);
    const port = await freePort();
    await holdOn(t, port, '127.0.0.2');
    const password = `throwaway-${crypto.randomBytes(9).toString('hex')}`;
    writeSettings(inst, { port, remote: true, password });
    const s = await start(inst, port, { PATH: tailscaleStub(inst) });
    t.after(() => stop(s));
    assert.match(s.output, new RegExp(`tailnet name is allowed as a Host \\(PI_WEB_ALLOWED_HOSTS\\): ${TSNET.replace(/\./g, '\\.')}`));
    assert.match(s.output, /its devices that open this machine's tailnet name sign in with that password/);
    const addrs = listening(port);
    if (addrs) assert.ok(addrs.includes('0100007F') && !addrs.includes('00000000'), `Pi Web fell back to 127.0.0.1: ${addrs}`);
    const name = await statuses(port, TSNET);
    const basic = `Basic ${Buffer.from(`pi:${password}`).toString('base64')}`;
    const withPw = await request('127.0.0.1', port, '/api/home', { headers: { host: TSNET, authorization: basic } });
    const wrongPw = await request('127.0.0.1', port, '/api/home', { headers: { host: TSNET, authorization: `Basic ${Buffer.from('pi:wrong-password-123').toString('base64')}` } });
    await sleep(2000);   // the login throttle after a wrong guess
    const login = await request('127.0.0.1', port, '/api/web-auth', { method: 'POST', body: JSON.stringify({ password }),
      headers: { host: TSNET, 'content-type': 'application/json', origin: `http://${TSNET}`, 'sec-fetch-site': 'same-origin' } });
    console.log(`AFTER remote-on ts.net Host: / ${name.page} ${name.location}, /api/home ${name.api} without the password, ${wrongPw.status} with a wrong one, ${withPw.status} with it (Basic); login ${login.status}`);
    assert.equal(name.page, 307, 'the ts.net Host passes the Host check and is sent to the login');
    assert.match(name.location, /\/login/);
    assert.equal(name.api, 401, 'without the password: 401');
    assert.equal(wrongPw.status, 401, 'a wrong password: 401');
    assert.equal(withPw.status, 200, 'with the password (Basic, user pi): 200');
    assert.equal(login.status, 200, 'the login form with the right password from the ts.net name: 200');
    const cookie = String(login.headers['set-cookie']).split(';')[0];
    assert.equal((await request('127.0.0.1', port, '/', { headers: { host: TSNET, cookie } })).status, 200, 'signed in, the page opens under the ts.net name');
    assert.equal((await statuses(port, 'other-machine.tailnet-0000.ts.net')).page, 403, 'another ts.net name stays refused');
    assert.ok(!s.output.includes(password), 'the password is in no log line');
  });

  // 0.2.30: with access off pi-web-start.sh sets PI_WEB_LOOPBACK_HOSTS_ONLY=1, and the combined adapter (lib/request-security.ts)
  // accepts only localhost, 127.0.0.1 and [::1] as the Host then, and no request that X-Forwarded-For says came from
  // another address (tailscale serve names the tailnet device there). 0.2.29 let a tailnet IP Host in without a password.
  test('tailscale serve stand-in, remote off, tailscale names this machine: the ts.net Host and a tailnet IP Host are refused (403); loopback Hosts get Pi Web', async t => {
    const inst = makeInstall(t);
    const port = await freePort();
    await holdOn(t, port, '127.0.0.2');
    writeSettings(inst, { port, remote: false, password: 'throwaway-unused-2' });
    const s = await start(inst, port, { PATH: tailscaleStub(inst) });
    t.after(() => stop(s));
    const name = await statuses(port, `${TSNET}`);
    const ip = await statuses(port, `${TSIP}:${port}`);
    const ipNoPort = await statuses(port, TSIP);
    const lanIp = lan ? await statuses(port, `${lan}:${port}`) : null;
    const forwarded = await statuses(port, `127.0.0.1:${port}`, { 'x-forwarded-for': TSIP });
    // More Hosts and headers that must not pass with access off (non-author review of PR #53): a tailnet IPv6 address,
    // the any-addresses, a *.localhost name (upstream lets those through), X-Forwarded-Host naming localhost while the
    // Host is the tailnet address (not read), and X-Forwarded-For with a tailnet IPv6 address or one bad hop of several.
    const more = [];
    for (const host of [`[${TSIP6}]:${port}`, `[${TSIP6}]`, `0.0.0.0:${port}`, '0.0.0.0', `[::]:${port}`, `foo.localhost:${port}`, 'pi.localhost']) {
      more.push([`Host ${host}`, await statuses(port, host)]);
    }
    more.push([`Host ${TSIP}:${port} with X-Forwarded-Host localhost:${port}`, await statuses(port, `${TSIP}:${port}`, { 'x-forwarded-host': `localhost:${port}` })]);
    more.push([`Host [${TSIP6}]:${port} with X-Forwarded-Host localhost`, await statuses(port, `[${TSIP6}]:${port}`, { 'x-forwarded-host': 'localhost' })]);
    more.push([`Host localhost:${port} with X-Forwarded-For ${TSIP6}`, await statuses(port, `localhost:${port}`, { 'x-forwarded-for': TSIP6 })]);
    more.push([`Host localhost:${port} with X-Forwarded-For 127.0.0.1, ${TSIP}`, await statuses(port, `localhost:${port}`, { 'x-forwarded-for': `127.0.0.1, ${TSIP}` })]);
    // Loopback look-alikes the docs say are not accepted (non-author review R59): an IPv4-mapped IPv6 Host, another
    // 127/8 address as the Host (only 127.0.0.1 is listed), an empty X-Forwarded-For, and an X-Forwarded-For with a port.
    for (const host of [`[::ffff:127.0.0.1]:${port}`, `127.0.0.2:${port}`]) {
      more.push([`Host ${host}`, await statuses(port, host)]);
    }
    more.push([`Host localhost:${port} with an empty X-Forwarded-For`, await statuses(port, `localhost:${port}`, { 'x-forwarded-for': '' })]);
    more.push([`Host localhost:${port} with X-Forwarded-For 127.0.0.1:5`, await statuses(port, `localhost:${port}`, { 'x-forwarded-for': '127.0.0.1:5' })]);
    const loop = {};
    for (const host of [`localhost:${port}`, `127.0.0.1:${port}`, `[::1]:${port}`, 'localhost', `LOCALHOST:${port}`]) loop[host] = await statuses(port, host);
    const viaLoopbackProxy = await statuses(port, `localhost:${port}`, { 'x-forwarded-for': '127.0.0.1' });
    const viaLoopbackProxy6 = await statuses(port, `[::1]:${port}`, { 'x-forwarded-for': '::1' });
    const loopXfh = await statuses(port, `127.0.0.1:${port}`, { 'x-forwarded-host': `localhost:${port}` });
    assert.doesNotMatch(s.output, /tailnet name is allowed/);
    if (process.platform === 'linux') assert.match(s.output, new RegExp(`WARN: another program listens on 127\\.0\\.0\\.2:${port} .*Pi Web refuses what it forwards with 403`));
    console.log(`AFTER remote-off ts.net Host: / ${name.page}, /api/home ${name.api}; tailnet IP Host: / ${ip.page}, /api/home ${ip.api}; `
      + `X-Forwarded-For tailnet: / ${forwarded.page}; loopback: ${Object.entries(loop).map(([h, r]) => `${h} ${r.page}/${r.api}`).join(', ')}`);
    console.log(`AFTER remote-off more refused: ${more.map(([l, r]) => `${l}: ${r.page}/${r.api}`).join('; ')}; `
      + `loopback with X-Forwarded-For ::1 ${viaLoopbackProxy6.page}/${viaLoopbackProxy6.api}, 127.0.0.1 with X-Forwarded-Host ${loopXfh.page}/${loopXfh.api}`);
    assert.equal(name.page, 403, 'remote off: the ts.net Host is refused (Untrusted request)');
    assert.equal(name.api, 403);
    for (const [label, r] of [['tailnet IP Host', ip], ['tailnet IP Host without a port', ipNoPort], ...(lanIp ? [['this machine\'s network address as the Host', lanIp]] : []),
      ['127.0.0.1 Host forwarded for a tailnet address', forwarded]]) {
      assert.equal(r.page, 403, `remote off: ${label}: the page is refused (0.2.30; 0.2.29 answered 200 without a password)`);
      assert.match(r.pageText, /Untrusted request/, label);
      assert.equal(r.api, 403, `remote off: ${label}: the API is refused`);
    }
    for (const [host, r] of Object.entries(loop)) {
      assert.equal(r.page, 200, `remote off: Host ${host} gets Pi Web without a password`);
      assert.equal(r.api, 200, `remote off: Host ${host}: the API answers`);
    }
    assert.equal(viaLoopbackProxy.page, 200, 'remote off: X-Forwarded-For naming 127.0.0.1 is this machine');
    for (const [label, r] of more) {
      assert.equal(r.page, 403, `remote off: ${label}: the page is refused`);
      assert.match(r.pageText, /Untrusted request/, label);
      assert.equal(r.api, 403, `remote off: ${label}: the API is refused`);
    }
    for (const [label, r] of [['[::1] Host with X-Forwarded-For ::1', viaLoopbackProxy6], ['127.0.0.1 Host with X-Forwarded-Host localhost', loopXfh]]) {
      assert.equal(r.page, 200, `remote off: ${label}: this machine gets Pi Web`);
      assert.equal(r.api, 200, `remote off: ${label}: the API answers`);
    }
  });

  test('remote off: 127.0.0.1 only, no password; a port saved by pi-agent port is used at the next start', async t => {
    const inst = makeInstall(t);
    const first = await freePort();
    writeSettings(inst, { port: first, remote: false, password: 'throwaway-unused-1' });
    let s = await start(inst, first);
    const addrs = listening(first);
    if (addrs) assert.deepEqual(addrs, ['0100007F'], 'Pi Web listens on 127.0.0.1 only');
    assert.equal((await request('127.0.0.1', first, '/')).status, 200, 'no password on this machine');
    if (lan) await assert.rejects(request(lan, first, '/'), /ECONNREFUSED/, 'the network address is refused');
    // pi-agent port N saves the port (this install has no unit or plist); the next start takes it.
    const second = await freePort();
    const set = spawnSync('/bin/bash', [path.join(inst.pa, 'bin/pi-agent'), 'port', String(second), '--no-restart'],
      { env: { HOME: path.join(inst.root, 'realhome'), PATH: `${path.dirname(process.execPath)}:/usr/bin:/bin`, PI_AGENT_HOME: inst.pa }, encoding: 'utf8' });
    assert.equal(set.status, 0, set.stdout + set.stderr);
    assert.equal(fs.readFileSync(path.join(inst.pa, 'pi-web-port'), 'utf8').trim(), String(second));
    await stop(s);
    s = await start(inst, second);
    t.after(() => stop(s));
    assert.equal((await request('127.0.0.1', second, '/')).status, 200, 'Pi Web answers on the new port');
    await assert.rejects(request('127.0.0.1', first, '/'), /ECONNREFUSED/, 'and no longer on the old one');
  });

  test('a port another program holds: pi-web-start.sh says so and exits 75 (the unit does not restart it)', async t => {
    const inst = makeInstall(t);
    const port = await freePort();
    const holder = net.createServer();
    await new Promise(resolve => holder.listen(port, '127.0.0.1', resolve));
    t.after(() => holder.close());
    writeSettings(inst, { port, remote: false });
    const s = await start(inst, port, { PI_AGENT_PORT_WAIT_S: '1', __expectExit: '1' });
    const killer = setTimeout(() => { try { process.kill(-s.child.pid, 'SIGKILL'); } catch {} }, 60000);
    const exited = await s.done; clearTimeout(killer); servers.delete(s);
    assert.equal(exited.code, 75, s.output.slice(-2000));
    assert.match(s.output, new RegExp(`refusing to start: port ${port} is already used by another program`));
  });
}
