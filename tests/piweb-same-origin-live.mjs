#!/usr/bin/env node
// Pi Web 0.26.1 (upstream #2328) refuses a browser API request whose Sec-Fetch-Site is anything but same-origin or none,
// and the combined adapter (the Omnigent plugin's since 0.3.53; the kit's own copy in the earlier 0.2.30 drafts;
// lib/request-security.ts) also refuses an
// Origin header that is present but empty or not an origin. This checks, on the real built tree, that both together still
// let the kit's own pages and API through when they are used the way a browser uses them, and that the published preview
// id opens nothing through the kit's start path.
//
//   PIWEB_TREE=<built Pi Web tree, the folder of bin/pi-web.js> node --test --test-timeout=240000 tests/piweb-same-origin-live.mjs
//
// A temporary install around that tree (rootfs/bin's start script, settings and preview helper; the AI 帳號 page files),
// started with pi-web-start.sh with access from other devices on and a password, the way tailscale serve meets it (a
// listener on 127.0.0.2:PORT stands in for tailscale serve, a tailscale stand-in on PATH names this machine, and a request
// to 127.0.0.1:PORT with the ts.net Host stands in for what tailscale serve forwards; as in tests/remote-access-live.mjs).
// Then, with the session cookie:
//   same origin  127.0.0.1:PORT and the ts.net Host (http and https Origin): /api/home, /api/ai-accounts, /api/omnigent,
//                the login, the page and /ai-accounts are not refused (no 403); Basic auth without browser headers works
//   refused      Sec-Fetch-Site same-site (another port of 127.0.0.1, another ts.net name), cross-site, an empty Origin,
//                Origin "null", and a foreign Origin without Fetch Metadata: 403
//   preview      the build-time previewModeId (PIWEB_PUBLISHED_MANIFEST, a copy of .next/prerender-manifest.json taken
//                right after the build) and the id the files hold now: x-prerender-revalidate opens nothing (401)
// Linux and macOS. Every process is started in its own process group and killed with it. It prints status codes only.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const tree = process.env.PIWEB_TREE ? path.resolve(process.env.PIWEB_TREE) : '';
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

if (!tree || !fs.existsSync(path.join(tree, 'bin/pi-web.js'))) {
  test('PIWEB_TREE names a built Pi Web tree', { skip: process.env.CI ? false : 'PIWEB_TREE is not set' }, () => {
    assert.fail('PIWEB_TREE must name a built Pi Web tree (the folder of bin/pi-web.js)');
  });
} else {
  const freePort = () => new Promise((resolve, reject) => {
    const s = net.createServer(); s.once('error', reject);
    s.listen(0, '127.0.0.1', () => { const { port } = s.address(); s.close(() => resolve(port)); });
  });

  function request(port, pathName, { method = 'GET', headers = {}, body } = {}) {
    return new Promise((resolve, reject) => {
      const req = http.request({ host: '127.0.0.1', port, path: pathName, method, headers, timeout: 15000 }, res => {
        let text = ''; res.setEncoding('utf8');
        res.on('data', c => { if (text.length < 100000) text += c; });
        res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, text }));
      });
      req.once('timeout', () => req.destroy(new Error('timeout')));
      req.once('error', reject);
      if (body) req.write(body);
      req.end();
    });
  }

  function makeInstall(t) {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'pa-same-origin-'));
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
    const begun = Date.now();
    for (;;) {
      if (s.exited) throw new Error(`pi-web-start.sh exited early (${JSON.stringify(s.exited)}):\n${s.output.slice(-3000)}`);
      try { const r = await request(port, '/login'); if (r.status < 500) break; } catch {}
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

  const TSNET = 'pi-ci-stand-in.tailnet-0000.ts.net';
  const holdOn = async (t, port, address) => {
    const holder = net.createServer();
    await new Promise((resolve, reject) => { holder.once('error', reject); holder.listen(port, address, resolve); });
    t.after(() => holder.close());
  };
  const tailscaleStub = inst => {
    const dir = path.join(inst.root, 'ts-stub'); fs.mkdirSync(dir, { recursive: true });
    const json = JSON.stringify({ BackendState: 'Running', Self: { DNSName: `${TSNET}.` }, Peer: { a: { DNSName: 'peer.tailnet-0000.ts.net.' } } });
    fs.writeFileSync(path.join(dir, 'tailscale'), `#!/bin/sh\n[ "$1 $2" = "status --json" ] && printf '%s\\n' '${json}'\nexit 0\n`, { mode: 0o755 });
    return `${dir}:${path.dirname(process.execPath)}:/usr/bin:/bin`;
  };
  const previewId = file => {
    try { const id = JSON.parse(fs.readFileSync(file, 'utf8')).preview?.previewModeId; return typeof id === 'string' && id ? id : null; } catch { return null; }
  };

  test('remote on behind a tailscale serve stand-in: same-origin use of the kit pages and API passes, same-site / cross-site / empty Origin is refused, the preview id opens nothing', async t => {
    const inst = makeInstall(t);
    const port = await freePort();
    await holdOn(t, port, '127.0.0.2');
    const password = `throwaway-${crypto.randomBytes(9).toString('hex')}`;
    fs.writeFileSync(path.join(inst.pa, 'pi-web-port'), `${port}\n`);
    fs.writeFileSync(path.join(inst.pa, 'remote-access'), 'on\n');
    fs.writeFileSync(path.join(inst.pa, 'remote-access-password'), password, { mode: 0o600 });
    const publishedFile = process.env.PIWEB_PUBLISHED_MANIFEST || '';
    const published = publishedFile ? previewId(publishedFile) : null;
    if (process.env.CI) assert.ok(published, 'PIWEB_PUBLISHED_MANIFEST names a copy of the build-time .next/prerender-manifest.json');
    const s = await start(inst, port, { PATH: tailscaleStub(inst) });
    t.after(() => stop(s));
    assert.match(s.output, /tailnet name is allowed as a Host \(PI_WEB_ALLOWED_HOSTS\)/);
    assert.ok(!s.output.includes(password), 'the password is in no log line');

    const o127 = `http://127.0.0.1:${port}`;
    const h127 = `127.0.0.1:${port}`;
    const login = await request(port, '/api/web-auth', { method: 'POST', body: JSON.stringify({ password }),
      headers: { host: h127, 'content-type': 'application/json', origin: o127, 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'cors' } });
    assert.equal(login.status, 200, 'the login from 127.0.0.1, same-origin: 200');
    const cookie = String(login.headers['set-cookie']).split(';')[0];
    const tsLogin = await request(port, '/api/web-auth', { method: 'POST', body: JSON.stringify({ password }),
      headers: { host: TSNET, 'content-type': 'application/json', origin: `https://${TSNET}`, 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'cors' } });
    assert.equal(tsLogin.status, 200, 'the login from the ts.net name (https Origin, as tailscale serve gives the browser): 200');

    const rows = [];
    const check = async (label, host, pathName, headers, want) => {
      const r = await request(port, pathName, { headers: { host, cookie, ...headers } });
      rows.push(`${label}: ${r.status}`);
      if (want === 'not403') assert.notEqual(r.status, 403, `${label}: not refused (got ${r.status} ${r.text.slice(0, 80)})`);
      else assert.equal(r.status, want, `${label}: want ${want}, got ${r.status} ${r.text.slice(0, 80)}`);
      // A refusal must be Pi Web's own (proxy.ts), not a later check of the route.
      if (want === 403) assert.match(r.text, /Untrusted API request/, `${label}: refused by Pi Web's origin check`);
    };
    // The AI 帳號 API also wants the page's own token (rootfs/lib/pi-ai-accounts/server.mjs); the page carries it.
    const page = await request(port, '/ai-accounts?embedded=1', { headers: { host: h127, cookie, 'sec-fetch-site': 'same-origin', 'sec-fetch-dest': 'iframe' } });
    const aiToken = page.text.match(/name="ai-accounts-token" content="([a-f0-9]{64})"/)?.[1];
    assert.ok(aiToken, 'the AI 帳號 page carries its token');
    const tok = { 'x-ai-accounts-token': aiToken };
    const same = origin => ({ origin, 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'cors' });
    const nav = { 'sec-fetch-site': 'none', 'sec-fetch-mode': 'navigate' };
    // Same origin, 127.0.0.1.
    await check('127 /api/home same-origin', h127, '/api/home', same(o127), 200);
    await check('127 /api/home GET without Origin, same-origin', h127, '/api/home', { 'sec-fetch-site': 'same-origin' }, 200);
    await check('127 /api/ai-accounts same-origin, with the page token', h127, '/api/ai-accounts', { ...same(o127), ...tok }, 200);
    await check('127 /api/omnigent same-origin', h127, '/api/omnigent', same(o127), 'not403');
    await check('127 / navigate', h127, '/', nav, 200);
    await check('127 /ai-accounts?embedded=1 same-origin (the Settings iframe)', h127, '/ai-accounts?embedded=1', { 'sec-fetch-site': 'same-origin', 'sec-fetch-dest': 'iframe' }, 200);
    // Same origin, the ts.net name (tailscale serve keeps the Host; the browser's Origin is https).
    for (const scheme of ['https', 'http']) {
      const o = `${scheme}://${TSNET}`;
      await check(`ts.net /api/home same-origin (${scheme} Origin)`, TSNET, '/api/home', same(o), 200);
      await check(`ts.net /api/ai-accounts same-origin, with the page token (${scheme} Origin)`, TSNET, '/api/ai-accounts', { ...same(o), ...tok }, 200);
      await check(`ts.net /api/omnigent same-origin (${scheme} Origin)`, TSNET, '/api/omnigent', same(o), 'not403');
    }
    await check('ts.net / navigate', TSNET, '/', nav, 200);
    await check('ts.net /ai-accounts?embedded=1 same-origin', TSNET, '/ai-accounts?embedded=1', { 'sec-fetch-site': 'same-origin', 'sec-fetch-dest': 'iframe' }, 200);
    // Not a browser: Basic auth and no Fetch Metadata / Origin.
    const basic = `Basic ${Buffer.from(`pi:${password}`).toString('base64')}`;
    const cli = await request(port, '/api/home', { headers: { host: h127, authorization: basic } });
    rows.push(`127 /api/home Basic, no browser headers: ${cli.status}`);
    assert.equal(cli.status, 200, 'a non-browser client with Basic auth: 200');
    // Refused: upstream #2328 (same-site is not same-origin), cross-site, and the kit's empty / malformed Origin.
    await check('127 same-site from another port of 127.0.0.1', h127, '/api/home', { origin: `http://127.0.0.1:${port + 1}`, 'sec-fetch-site': 'same-site' }, 403);
    await check('127 same-site, GET without Origin', h127, '/api/home', { 'sec-fetch-site': 'same-site' }, 403);
    await check('ts.net same-site from another ts.net name', TSNET, '/api/home', { origin: 'https://other.tailnet-0000.ts.net', 'sec-fetch-site': 'same-site' }, 403);
    await check('127 cross-site', h127, '/api/home', { origin: 'https://example.invalid', 'sec-fetch-site': 'cross-site' }, 403);
    await check('127 /api/ai-accounts same-site with the page token', h127, '/api/ai-accounts', { origin: `http://127.0.0.1:${port + 1}`, 'sec-fetch-site': 'same-site', ...tok }, 403);
    await check('127 empty Origin, same-origin', h127, '/api/home', { origin: '', 'sec-fetch-site': 'same-origin' }, 403);
    await check('127 Origin "null"', h127, '/api/home', { origin: 'null' }, 403);
    await check('127 foreign Origin without Fetch Metadata', h127, '/api/home', { origin: 'https://example.invalid' }, 403);
    await check('ts.net foreign Origin without Fetch Metadata', TSNET, '/api/home', { origin: 'https://example.invalid' }, 403);

    // The preview-mode id through the kit's start path: no cookie, the password gate must hold (401) for the build-time id
    // and for the id the files hold now (rotated by pi-web-rotate-preview.mjs; bin/next-server.js drops the header anyway).
    const live = previewId(path.join(tree, '.next/prerender-manifest.json'));
    assert.ok(live, 'the tree carries a preview-mode id');
    const probe = async (label, id) => {
      const r = await request(port, '/api/home', { headers: { host: h127, 'x-prerender-revalidate': id } });
      rows.push(`${label}: ${r.status}`);
      assert.equal(r.status, 401, `${label}: the password gate holds`);
    };
    await probe('preview: a random id', crypto.randomBytes(16).toString('hex'));
    if (published) {
      await probe('preview: the published (build-time) previewModeId', published);
      rows.push(`preview: the published id differs from the id the files hold now: ${published !== live}`);
    }
    await probe('preview: the id the files hold now', live);
    if (fs.existsSync(path.join(tree, 'bin/next-server.js'))) rows.push('tree: bin/next-server.js present (Pi Web drops x-prerender-revalidate, #2381)');
    console.log(rows.map(r => `  ${r}`).join('\n'));
  });
}
