// Shared by tests/ai-accounts-piweb-live.mjs and tests/ai-accounts-piweb-browser.mjs: a built Pi Web (PIWEB_TREE) started
// on a free loopback port with an install folder of its own -- the page server from rootfs/lib/pi-ai-accounts as the
// wire stage installs it, and stand-in CLIs (tests/ai-accounts-fixtures.mjs) where the clis stage puts the real ones.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import net from 'node:net';
import path from 'node:path';
import http from 'node:http';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { installFakeClis } from './ai-accounts-fixtures.mjs';

const repo = path.resolve(import.meta.dirname, '..');
export const tree = process.env.PIWEB_TREE;
assert.ok(tree && fs.existsSync(path.join(tree, '.next/BUILD_ID')), 'PIWEB_TREE must name a built Pi Web package folder');
export const alive = pid => { try { process.kill(pid, 0); return true; } catch { return false; } };
export const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

export function freePort() {
  return new Promise((resolve, reject) => {
    const server = net.createServer().listen(0, '127.0.0.1', () => { const { port } = server.address(); server.close(() => resolve(port)); });
    server.on('error', reject);
  });
}
/** One HTTP request to Pi Web; redirects are reported, not followed. */
export function get(port, route, { method = 'GET', headers = {}, body } = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, path: route, method, headers: { host: `127.0.0.1:${port}`, ...headers } }, res => {
      const chunks = []; res.on('data', chunk => chunks.push(chunk));
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, text: Buffer.concat(chunks).toString('utf8') }));
    });
    req.on('error', reject); req.end(body);
  });
}

/** An install folder and a running Pi Web for it. */
export async function piweb(t, { env: extra = {}, prepare } = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-piweb-'));
  const home = path.join(root, 'pi-agent');
  const f = { root, home, data: path.join(home, 'data'), scoped: path.join(home, 'home'), real: path.join(root, 'real-home'), logs: path.join(root, 'cli-log'), control: path.join(root, 'control') };
  for (const folder of [f.data, f.scoped, f.real, f.logs, f.control]) fs.mkdirSync(folder, { recursive: true, mode: 0o700 });
  // What the wire stage installs.
  fs.cpSync(path.join(repo, 'rootfs/lib/pi-ai-accounts'), path.join(home, 'lib/pi-ai-accounts'), { recursive: true });
  fs.cpSync(path.join(repo, 'rootfs/share/pi-ai-accounts'), path.join(home, 'share/pi-ai-accounts'), { recursive: true });
  const fakes = installFakeClis(path.join(root, 'fake-bin'));
  for (const name of ['claude', 'codex']) {
    const bin = path.join(home, 'clis', name, 'node_modules/.bin'); fs.mkdirSync(bin, { recursive: true });
    fs.copyFileSync(fakes[name], path.join(bin, name)); fs.chmodSync(path.join(bin, name), 0o755);
  }
  f.socket = path.join(f.data, 'ai-accounts.sock');
  // macOS: the page keeps Claude Code's tokens in a keychain; a temporary one of this test, never the login keychain.
  let keychain = {};
  if (process.platform === 'darwin') {
    const file = path.join(root, 'test.keychain-db');
    for (const args of [['create-keychain', '-p', 'pi-agent-test-only', file], ['unlock-keychain', '-p', 'pi-agent-test-only', file], ['set-keychain-settings', file]]) execFileSync('/usr/bin/security', args);
    t.after(() => spawnSync('/usr/bin/security', ['delete-keychain', file]));
    keychain = { PI_AI_ACCOUNTS_TEST_KEYCHAIN: file };
  }
  prepare?.(f);
  f.port = await freePort();
  const env = { PATH: process.env.PATH, PI_AGENT_HOME: home, PI_AGENT_DATA_DIR: f.data, PI_CODING_AGENT_DIR: f.data, HOME: f.scoped,
    PORT: String(f.port), PI_WEB_HOSTNAME: '127.0.0.1', PI_WEB_NO_OPEN: '1', PI_PASEO_SKIP_STARTUP: '1', NEXT_TELEMETRY_DISABLED: '1',
    TMPDIR: root, FAKE_MODE: 'normal', FAKE_LOG_DIR: f.logs, FAKE_CONTROL: f.control, ...keychain, ...extra };
  f.output = '';
  f.child = spawn(process.execPath, [path.join(tree, 'bin/pi-web.js')], { cwd: tree, env, detached: true, stdio: ['ignore', 'pipe', 'pipe'] });
  f.child.stdout.on('data', chunk => { f.output += chunk; });
  f.child.stderr.on('data', chunk => { f.output += chunk; });
  f.exited = new Promise(resolve => f.child.once('exit', (code, signal) => resolve({ code, signal })));
  t.after(async () => {
    if (alive(f.child.pid)) { try { process.kill(-f.child.pid, 'SIGKILL'); } catch {} await f.exited; }
    for (const run of fs.readdirSync(f.logs)) { const { pid } = JSON.parse(fs.readFileSync(path.join(f.logs, run), 'utf8')); if (alive(pid)) process.kill(pid, 'SIGKILL'); }
    fs.rmSync(root, { recursive: true, force: true });
  });
  const started = Date.now();
  for (;;) {
    if (!alive(f.child.pid)) throw new Error(`Pi Web exited early:\n${f.output}`);
    try { const answer = await get(f.port, '/login'); if (answer.status < 500) break; } catch {}
    if (Date.now() - started > 60_000) throw new Error(`Pi Web did not start:\n${f.output}`);
    await sleep(200);
  }
  // The page server starts with the server process (instrumentation), a moment after the port opens.
  if (!extra.__noSocketWait) {
    for (let i = 0; i < 100 && !fs.existsSync(f.socket); i++) await sleep(100);
    // listen() makes the socket file (0700 under the umask 077 of rootfs/lib/pi-ai-accounts/native.mjs) a moment
    // before chmod makes it 0600 and the server logs that it is ready. Wait for that line, so that a check of the
    // socket's mode does not race the chmod (seen once on a macOS arm64 runner with Pi Web 0.25.0: 0700).
    for (let i = 0; i < 100 && !/AI accounts: page (ready|turned off)/.test(f.output); i++) await sleep(100);
  }
  f.token = async (headers = {}) => (await get(f.port, '/ai-accounts', { headers })).text.match(/name="ai-accounts-token" content="([a-f0-9]{64})"/)?.[1];
  f.api = async (body, headers = {}) => {
    const token = await f.token(headers);
    const answer = await get(f.port, '/api/ai-accounts', { method: body ? 'POST' : 'GET', body: body ? JSON.stringify(body) : undefined,
      headers: { 'x-ai-accounts-token': token, origin: `http://127.0.0.1:${f.port}`, 'sec-fetch-site': 'same-origin', ...(body ? { 'content-type': 'application/json' } : {}), ...headers } });
    return { status: answer.status, json: JSON.parse(answer.text) };
  };
  f.until = async (predicate, label, headers) => {
    const begun = Date.now();
    for (;;) {
      const { json } = await f.api(undefined, headers);
      if (predicate(json)) return json;
      if (Date.now() - begun > 20_000) throw new Error(`${label}: ${JSON.stringify(json.login)}`);
      await sleep(60);
    }
  };
  return f;
}

