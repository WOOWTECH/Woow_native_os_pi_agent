// k3s: the "AI 帳號" tab when PI_AI_ACCOUNTS_ENABLED is not exactly "true" (root chart default).
// The page is a fixed notice: no account store, no login, no home directory, no input accepted.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { once } from 'node:events';
import { createAccountsServer } from '../rootfs/lib/pi-ai-accounts/disabled.mjs';

const lib = 'rootfs/lib/pi-ai-accounts/disabled.mjs';
const request = (socketPath, route, { method = 'GET', headers = {}, body } = {}) => new Promise((resolve, reject) => {
  const req = http.request({ socketPath, path: route, method, headers }, res => {
    const chunks = []; res.on('data', chunk => chunks.push(chunk));
    res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, text: Buffer.concat(chunks).toString('utf8') }));
  });
  req.on('error', reject); req.end(body);
});
async function serve(t, options) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-off-'));
  const accounts = createAccountsServer(options);
  const socket = path.join(dir, 'ai-accounts-ha.sock');
  accounts.server.listen(socket); await once(accounts.server, 'listening');
  t.after(() => { accounts.close(); fs.rmSync(dir, { recursive: true, force: true }); });
  return socket;
}

test('the page answers with a script-free notice, under the same headers as the real page', async t => {
  const socket = await serve(t, { directory: path.resolve('rootfs/share/pi-ai-accounts') });
  for (const route of ['/ai-accounts', '/ai-accounts/', '/ai-accounts?embedded=1']) {
    const page = await request(socket, route);
    assert.equal(page.status, 200, route);
    assert.equal(page.headers['content-type'], 'text/html; charset=utf-8');
    assert.equal(page.headers['cache-control'], 'no-store');
    assert.equal(page.headers['x-content-type-options'], 'nosniff');
    assert.equal(page.headers['referrer-policy'], 'no-referrer');
    const csp = page.headers['content-security-policy'];
    assert.match(csp, /default-src 'none'/); assert.match(csp, /frame-ancestors 'self'/); assert.match(csp, /form-action 'none'/);
    assert.doesNotMatch(csp, /script-src/, 'nothing on this page may run');
    assert.doesNotMatch(page.text, /<script|<form|<input|<iframe|token/i);
    assert.match(page.text, /這個環境沒有開啟「AI 帳號」頁面/);
    assert.match(page.text, /PI_AI_ACCOUNTS_ENABLED=true/);
  }
  const css = await request(socket, '/ai-accounts/style.css');
  assert.equal(css.status, 200); assert.equal(css.headers['content-type'], 'text/css; charset=utf-8');
  assert.equal(css.text, fs.readFileSync('rootfs/share/pi-ai-accounts/style.css', 'utf8'));
  assert.equal((await request(socket, '/ai-accounts', { method: 'HEAD' })).status, 200);
});

test('the account API and every other path are refused without touching anything', async t => {
  const socket = await serve(t);
  for (const [method, headers, body] of [['GET', {}, undefined], ['POST', { 'content-type': 'application/json' }, JSON.stringify({ action: 'login', provider: 'claude' })],
    ['DELETE', {}, undefined]]) {
    const api = await request(socket, '/api/ai-accounts', { method, headers, body });
    assert.equal(api.status, 404, method);
    assert.deepEqual(JSON.parse(api.text), { error: { code: 'AI_ACCOUNTS_DISABLED' } }, method);
    assert.equal(api.headers['cache-control'], 'no-store');
  }
  assert.deepEqual(JSON.parse((await request(socket, '/api/ai-accounts?x=1')).text), { error: { code: 'AI_ACCOUNTS_DISABLED' } });
  for (const route of ['/ai-accounts/app.js', '/ai-accounts/index.html', '/ai-accounts/../../etc/passwd', '/ai-accountsx', '/', '/api/ai-accounts/x']) {
    const other = await request(socket, route);
    assert.equal(other.status, 404, route); assert.deepEqual(JSON.parse(other.text), { error: { code: 'NOT_FOUND' } }, route);
  }
  assert.equal((await request(socket, '/ai-accounts', { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' })).status, 404);
});

test('a missing home directory, credential folders or style sheet never break the notice', async t => {
  const empty = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-off-css-'));
  t.after(() => fs.rmSync(empty, { recursive: true, force: true }));
  const saved = { HOME: process.env.HOME, PI_CODING_AGENT_DIR: process.env.PI_CODING_AGENT_DIR };
  process.env.HOME = '/nonexistent/home'; process.env.PI_CODING_AGENT_DIR = '/nonexistent/agent';
  t.after(() => { for (const [key, value] of Object.entries(saved)) if (value === undefined) delete process.env[key]; else process.env[key] = value; });
  const socket = await serve(t, { directory: empty });
  assert.equal((await request(socket, '/ai-accounts')).status, 200);
  assert.equal((await request(socket, '/ai-accounts/style.css')).status, 404);
});

test('the module reaches no account store, login, process or credential file', () => {
  const source = fs.readFileSync(lib, 'utf8');
  const imports = [...source.matchAll(/^import .* from '([^']+)';$/gm)].map(match => match[1]).sort();
  assert.deepEqual(imports, ['node:fs', 'node:http', 'node:path']);
  for (const word of ['process.env', 'child_process', 'store.mjs', 'login.mjs', 'HOME', 'homedir', 'writeFile', 'mkdir', 'rm(']) {
    assert.equal(source.includes(word), false, `${word} must not appear in ${lib}`);
  }
});

test('Native: PI_AI_ACCOUNTS_ENABLED unset or exactly "true" loads the real page; any other value loads the notice', async () => {
  // k3s turns the page on only with PI_AI_ACCOUNTS_ENABLED=true (its chart sets it); a native install has no chart, so
  // the page is on unless the variable is set to something else. The same rule for an explicit value as k3s.
  const native = fs.readFileSync('rootfs/lib/pi-ai-accounts/native.mjs', 'utf8');
  assert.match(native, /export const accountsEnabled = env => \(env\.PI_AI_ACCOUNTS_ENABLED \?\? 'true'\) === 'true';/);
  assert.match(native, /if \(enabled\) \{\s*const \{ createAccountsServer \} = await load\('server\.mjs'\);/);
  assert.equal((native.match(/load\('server\.mjs'\)/g) || []).length, 1, 'no other path loads the real page');
  assert.match(native, /const \{ createAccountsServer \} = await load\('disabled\.mjs'\);/);
  const { accountsEnabled } = await import('../rootfs/lib/pi-ai-accounts/native.mjs');
  for (const value of ['', 'false', 'TRUE', 'True', '1', 'yes', ' true', 'true ']) assert.equal(accountsEnabled({ PI_AI_ACCOUNTS_ENABLED: value }), false, JSON.stringify(value));
  assert.equal(accountsEnabled({}), true);
  assert.equal(accountsEnabled({ PI_AI_ACCOUNTS_ENABLED: 'true' }), true);
  // Both modules answer the launcher with the same shape.
  for (const file of ['server.mjs', 'disabled.mjs']) {
    assert.match(fs.readFileSync(`rootfs/lib/pi-ai-accounts/${file}`, 'utf8'), /export function createAccountsServer\(/, file);
  }
});
