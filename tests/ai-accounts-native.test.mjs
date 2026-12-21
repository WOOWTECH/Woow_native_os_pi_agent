// rootfs/lib/pi-ai-accounts/native.mjs: the page server in a native install's layout, on its owner-only Unix socket.
// Pi Web starts it in its own process (rootfs/pi-web/native-ai-accounts.patch); tests/ai-accounts-piweb-live.mjs runs
// it inside a real Pi Web build. Here it runs in this test process, against an install folder made for each test.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { once } from 'node:events';
import { startNativeAccounts, nativeLayout } from '../rootfs/lib/pi-ai-accounts/native.mjs';
import { codexAuth, installFakeClis, installKeychainClaude } from './ai-accounts-fixtures.mjs';

const repo = path.resolve(import.meta.dirname, '..');
// AI_ACCOUNTS_REAL_KEYCHAIN=1 on a Mac (the macos-installer workflow): the macOS tests below use the real /usr/bin/security
// and a temporary keychain made for the run, with synthetic items only. Otherwise tests/fixtures/fake-security.mjs.
const REAL = process.env.AI_ACCOUNTS_REAL_KEYCHAIN === '1';
if (REAL) assert.equal(process.platform, 'darwin', 'AI_ACCOUNTS_REAL_KEYCHAIN=1 needs macOS');
const consoleError = console.error;
const logged = [];
console.error = (...args) => { logged.push(args.map(String).join(' ')); };
test.after(() => { console.error = consoleError; for (const secret of ['access-', 'refresh-', '@example.test', 'ABCD-12345']) assert.ok(!logged.join('\n').includes(secret), secret); });

/** A native install as the wire stage leaves it, with stand-in CLIs where the clis stage puts the real ones. */
export function nativeInstall(t, root = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-native-'))) {
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const home = path.join(root, 'pi-agent');
  const f = { root, home, data: path.join(home, 'data'), scoped: path.join(home, 'home'), real: path.join(root, 'real-home'), logs: path.join(root, 'cli-log'), control: path.join(root, 'control') };
  for (const folder of [f.data, f.scoped, f.real, f.logs, f.control]) fs.mkdirSync(folder, { recursive: true, mode: 0o700 });
  fs.cpSync(path.join(repo, 'rootfs/share/pi-ai-accounts'), path.join(home, 'share/pi-ai-accounts'), { recursive: true });
  const fakes = installFakeClis(path.join(root, 'fake-bin'));
  for (const name of ['claude', 'codex']) {
    const bin = path.join(home, 'clis', name, 'node_modules/.bin');
    fs.mkdirSync(bin, { recursive: true });
    fs.copyFileSync(fakes[name], path.join(bin, name)); fs.chmodSync(path.join(bin, name), 0o755);
  }
  // What pi-agent-env.sh exports for Pi Web, plus what the stand-ins need.
  f.env = { PATH: process.env.PATH, PI_AGENT_HOME: home, PI_AGENT_DATA_DIR: f.data, PI_CODING_AGENT_DIR: f.data, HOME: f.scoped,
    PI_WEB_PASSWORD: 'web-password-secret', FAKE_MODE: 'normal', FAKE_LOG_DIR: f.logs, FAKE_CONTROL: f.control };
  f.socket = path.join(f.data, 'ai-accounts.sock');
  return f;
}

export const request = (socketPath, route, { method = 'GET', headers = {}, body } = {}) => new Promise((resolve, reject) => {
  const req = http.request({ socketPath, path: route, method, headers }, res => {
    const chunks = []; res.on('data', chunk => chunks.push(chunk));
    res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, text: Buffer.concat(chunks).toString('utf8') }));
  });
  req.on('error', reject); req.end(body);
});

async function start(t, f, options = {}) {
  const started = await startNativeAccounts({ env: f.env, platform: 'linux', watchMs: 0, storeOptions: { stableMs: 0, now: () => new Date(Date.now() + 1) }, ...options });
  if (started) t.after(() => started.close());
  return started;
}
async function api(f, body) {
  const page = await request(f.socket, '/ai-accounts');
  const token = page.text.match(/name="ai-accounts-token" content="([a-f0-9]{64})"/)[1];
  const response = await request(f.socket, '/api/ai-accounts', { method: body ? 'POST' : 'GET',
    headers: { 'x-ai-accounts-token': token, ...(body ? { 'content-type': 'application/json' } : {}) }, body: body ? JSON.stringify(body) : undefined });
  return { status: response.status, json: JSON.parse(response.text) };
}

test('the layout of a native install', () => {
  const layout = nativeLayout({ PI_AGENT_HOME: '/opt/pa' });
  assert.deepEqual(layout, { home: '/opt/pa', data: '/opt/pa/data', directory: '/opt/pa/share/pi-ai-accounts', socket: '/opt/pa/data/ai-accounts.sock',
    bins: { claude: '/opt/pa/clis/claude/node_modules/.bin/claude', codex: '/opt/pa/clis/codex/node_modules/.bin/codex' } });
  assert.equal(nativeLayout({ PI_AGENT_HOME: '/opt/pa', PI_AGENT_DATA_DIR: '/srv/data' }).socket, '/srv/data/ai-accounts.sock');
  assert.throws(() => nativeLayout({}), { code: 'PI_AGENT_HOME_MISSING' });
  assert.throws(() => nativeLayout({ PI_AGENT_HOME: 'relative' }), { code: 'PI_AGENT_HOME_MISSING' });
});

test('the page answers on an owner-only socket, with the install\'s CLIs and saved logins under the data folder', async t => {
  const f = nativeInstall(t);
  const started = await start(t, f);
  assert.ok(started); assert.equal(started.enabled, true); assert.equal(started.socket, f.socket);
  const info = fs.lstatSync(f.socket);
  assert.ok(info.isSocket());
  assert.equal(info.mode & 0o777, 0o600, 'only the owner may connect');
  if (process.getuid) assert.equal(info.uid, process.getuid());
  const page = await request(f.socket, '/ai-accounts?embedded=1');
  assert.equal(page.status, 200);
  assert.match(page.headers['content-security-policy'], /frame-ancestors 'self'/);
  assert.match(page.text, /name="ai-accounts-token" content="[a-f0-9]{64}"/);
  assert.equal((await request(f.socket, '/api/ai-accounts')).status, 403, 'no token, no answer');
  const { status, json } = await api(f);
  assert.equal(status, 200);
  assert.deepEqual(json.providers.map(p => [p.key, p.available]), [['claude', true], ['codex', true]]);
  assert.equal((await api(f, { action: 'login', provider: 'codex' })).status, 200);
  for (let i = 0; i < 300 && (await api(f)).json.login?.phase !== 'awaiting_device'; i++) await new Promise(r => setTimeout(r, 30));
  fs.writeFileSync(path.join(f.control, 'approve-Y'), '');
  for (let i = 0; i < 300 && (await api(f)).json.login?.phase !== 'done'; i++) await new Promise(r => setTimeout(r, 30));
  assert.equal((await api(f)).json.login.phase, 'done');
  assert.equal(JSON.parse(fs.readFileSync(path.join(f.scoped, '.codex/auth.json'), 'utf8')).tokens.account_id, 'acct-Y');
  assert.ok(fs.readdirSync(path.join(f.data, 'ai-accounts/codex')).length === 1, 'saved under $PI_AGENT_DATA_DIR/ai-accounts');
  // The CLI ran from the install's clis folder and never saw the Pi Web password.
  const run = JSON.parse(fs.readFileSync(path.join(f.logs, fs.readdirSync(f.logs).find(n => n.startsWith('codex-'))), 'utf8'));
  assert.equal(run.webPassword, null);
});

test('native passes linkPolicy contain: a login never writes through an adopted link into the real home', async t => {
  const f = nativeInstall(t);
  const real = path.join(f.real, '.codex/auth.json');
  fs.mkdirSync(path.dirname(real), { recursive: true }); fs.writeFileSync(real, JSON.stringify(codexAuth('Y')));
  fs.mkdirSync(path.join(f.scoped, '.codex')); fs.symlinkSync(real, path.join(f.scoped, '.codex/auth.json'));
  const before = fs.readFileSync(real);
  await start(t, f);
  await api(f, { action: 'login', provider: 'codex' });
  for (let i = 0; i < 300 && (await api(f)).json.login?.phase !== 'awaiting_device'; i++) await new Promise(r => setTimeout(r, 30));
  fs.writeFileSync(path.join(f.control, 'approve-Z'), '');
  for (let i = 0; i < 300 && (await api(f)).json.login?.phase !== 'done'; i++) await new Promise(r => setTimeout(r, 30));
  assert.deepEqual(fs.readFileSync(real), before);
  assert.equal(fs.lstatSync(path.join(f.scoped, '.codex/auth.json')).isSymbolicLink(), false);
  assert.equal(JSON.parse(fs.readFileSync(path.join(f.scoped, '.codex/auth.json'), 'utf8')).tokens.account_id, 'acct-Z');
});

test('one server per install: a live socket is never taken over; a stale one is replaced; close removes it', async t => {
  const f = nativeInstall(t);
  const first = await start(t, f);
  assert.ok(first);
  assert.equal(await start(t, f), null, 'a second Pi Web of the same install gets no page instead of a second listener');
  assert.match(logged.at(-1), /SOCKET_IN_USE/);
  assert.equal((await request(f.socket, '/ai-accounts')).status, 200, 'the first one still answers');
  first.close();
  assert.equal(fs.existsSync(f.socket), false);
  // A Pi Web that was killed outright leaves its socket file behind.
  const child = spawn(process.execPath, ['-e', `require('node:net').createServer().listen(${JSON.stringify(f.socket)}, () => console.log('up'))`], { stdio: ['ignore', 'pipe', 'inherit'] });
  await once(child.stdout, 'data');
  child.kill('SIGKILL'); await once(child, 'exit');
  assert.ok(fs.lstatSync(f.socket).isSocket(), 'stale socket left behind');
  const second = await start(t, f);
  assert.ok(second);
  assert.equal(fs.lstatSync(f.socket).mode & 0o777, 0o600);
  assert.equal((await request(f.socket, '/ai-accounts')).status, 200);
});

test('nothing stops Pi Web: an occupied path, an over-long path or a missing install gives no page and a code in the log', async t => {
  const f = nativeInstall(t);
  fs.writeFileSync(f.socket, 'not a socket');
  assert.equal(await start(t, f), null);
  assert.match(logged.at(-1), /SOCKET_PATH_OCCUPIED/);
  assert.equal(fs.readFileSync(f.socket, 'utf8'), 'not a socket', 'never removed');
  fs.rmSync(f.socket);
  const deep = path.join(f.root, 'x'.repeat(120));
  assert.equal(await start(t, f, { env: { ...f.env, PI_AGENT_DATA_DIR: deep } }), null);
  assert.match(logged.at(-1), /SOCKET_PATH_TOO_LONG/);
  // 105 bytes: within Linux's 107, beyond macOS's 103.
  const n = 105 - Buffer.byteLength(path.join(f.root, '/ai-accounts.sock')) - 1;
  assert.ok(n > 0);
  const mid = { ...f.env, PI_AGENT_DATA_DIR: path.join(f.root, 'y'.repeat(n)) };
  assert.equal(Buffer.byteLength(path.join(mid.PI_AGENT_DATA_DIR, 'ai-accounts.sock')), 105);
  const stub = { read() {}, write() {}, remove() {}, modified: () => 0, stamp: () => '-' };
  assert.equal(await startNativeAccounts({ env: mid, platform: 'darwin', storeOptions: { claudeCredentials: stub } }), null);
  assert.match(logged.at(-1), /SOCKET_PATH_TOO_LONG/);
  if (process.platform === 'linux') {
    // Only a Linux kernel binds a 105-byte path; a Mac refuses it whatever native.mjs is told.
    const linux = await start(t, f, { env: mid });
    assert.ok(linux, 'the same path is fine on Linux');
    linux.close();
  }
  assert.equal(await start(t, f, { env: { ...f.env, PI_AGENT_HOME: '' } }), null);
  assert.match(logged.at(-1), /PI_AGENT_HOME_MISSING/);
});

test('PI_AI_ACCOUNTS_ENABLED other than "true" serves the fixed notice on the same socket', async t => {
  const f = nativeInstall(t);
  const started = await start(t, f, { env: { ...f.env, PI_AI_ACCOUNTS_ENABLED: 'false' } });
  assert.equal(started.enabled, false);
  const page = await request(f.socket, '/ai-accounts?embedded=1');
  assert.equal(page.status, 200);
  assert.match(page.text, /這個環境沒有開啟「AI 帳號」頁面/);
  assert.doesNotMatch(page.text, /<script/);
  const apiAnswer = await request(f.socket, '/api/ai-accounts');
  assert.equal(apiAnswer.status, 404);
  assert.deepEqual(JSON.parse(apiAnswer.text), { error: { code: 'AI_ACCOUNTS_DISABLED' } });
  assert.equal(fs.existsSync(path.join(f.data, 'ai-accounts')), false, 'no store is made');
});

test('macOS: the Claude Code backend is the login keychain unless one is given', async t => {
  const f = nativeInstall(t);
  const calls = [];
  // The keychain module, loaded as native.mjs loads it, with a stand-in for what it returns.
  const modules = { 'keychain.mjs': async () => ({ createKeychainCredentials: options => { calls.push(options.env.HOME); return { read() {}, write() {}, remove() {}, modified: () => 0, stamp: () => '-', discard() {} }; } }) };
  const started = await startNativeAccounts({ env: f.env, platform: 'darwin', watchMs: 0, modules: { ...modules, 'server.mjs': () => import('../rootfs/lib/pi-ai-accounts/server.mjs') } });
  t.after(() => started?.close());
  assert.ok(started);
  assert.deepEqual(calls, [f.scoped]);
  const status = await api(f);
  assert.equal(status.json.providers.find(p => p.key === 'claude').active, null);
});

// ------------------------------------------------------------------------------------------------------------------
// macOS, finding K1 of the 0.2.22 acceptance: the page must never change or delete the Mac user's own Claude Code login,
// the keychain item "Claude Code-credentials" of the account $USER (the one Claude Code uses without
// CLAUDE_SECURESTORAGE_CONFIG_DIR and CLAUDE_CONFIG_DIR). The install has an item of its own, named after
// <real PI_AGENT_HOME>/home/.claude; pi-agent-env.sh hands that name to every Claude Code of the install.

/** A keychain of the test's own: the real security with a temporary keychain file, or the stand-in with a JSON file. */
function testKeychain(t, root) {
  const k = { user: 'pi-agent-test' };
  if (REAL) {
    k.security = '/usr/bin/security';
    k.keychain = path.join(root, 'native-test.keychain-db');
    execFileSync(k.security, ['create-keychain', '-p', 'pi-agent-test-only', k.keychain]);
    execFileSync(k.security, ['unlock-keychain', '-p', 'pi-agent-test-only', k.keychain]);
    execFileSync(k.security, ['set-keychain-settings', k.keychain]);
    t.after(() => spawnSync(k.security, ['delete-keychain', k.keychain]));
    k.env = {};
  } else {
    k.security = path.join(root, 'security');
    fs.writeFileSync(k.security, `#!/bin/sh\nexec ${JSON.stringify(process.execPath)} ${JSON.stringify(path.join(repo, 'tests/fixtures/fake-security.mjs'))} "$@"\n`, { mode: 0o755 });
    k.keychain = path.join(root, 'test.keychain-db');
    k.env = { FAKE_KEYCHAIN_DB: path.join(root, 'items.json'), FAKE_SECURITY_LOG: path.join(root, 'argv.log') };
  }
  /** The item's bytes as security itself prints them (undefined: no such item). */
  k.raw = service => {
    const result = spawnSync(k.security, ['find-generic-password', '-a', k.user, '-w', '-s', service, k.keychain], { encoding: 'utf8', env: { ...process.env, ...k.env } });
    return result.status === 0 ? result.stdout : result.status === 44 ? undefined : assert.fail(`security exited ${result.status}`);
  };
  k.put = (service, value) => execFileSync(k.security, ['add-generic-password', '-U', '-a', k.user, '-s', service, '-w', value, k.keychain], { env: { ...process.env, ...k.env } });
  k.services = () => REAL
    ? [...execFileSync(k.security, ['dump-keychain', k.keychain], { encoding: 'utf8' }).matchAll(/"svce"<blob>="([^"]*)"/g)].map(m => m[1]).sort()
    : Object.keys(JSON.parse(fs.readFileSync(k.env.FAKE_KEYCHAIN_DB, 'utf8'))).map(key => key.split('|')[1]).sort();
  return k;
}

/** What rootfs/bin/pi-agent-env.sh exports as CLAUDE_SECURESTORAGE_CONFIG_DIR for this install on a Mac (uname says Darwin). */
function itemFolderFromEnvSh(f) {
  const sim = path.join(f.root, 'sim');
  fs.mkdirSync(sim, { recursive: true });
  fs.writeFileSync(path.join(sim, 'uname'), '#!/bin/sh\n[ "$1" = -s ] && { echo Darwin; exit 0; }\nexec /usr/bin/uname "$@"\n', { mode: 0o755 });
  const out = execFileSync('/bin/bash', ['-c', '. "$1"; printf %s "${CLAUDE_SECURESTORAGE_CONFIG_DIR-unset}"', '-', path.join(repo, 'rootfs/bin/pi-agent-env.sh')],
    { env: { PATH: `${sim}:/usr/bin:/bin`, PI_AGENT_HOME: f.home, HOME: f.real }, encoding: 'utf8' });
  return out;
}

test('macOS: login, a second account, switch and sign-out on the page never touch the user\'s own Claude Code item', async t => {
  const f = nativeInstall(t);
  const k = testKeychain(t, f.root);
  const USER_ITEM = 'Claude Code-credentials';
  const userLogin = JSON.stringify({ claudeAiOauth: { accessToken: 'sentinel-user-own-token', refreshToken: 'sentinel-user-own-renewal', expiresAt: 4102444800000, scopes: ['user:inference'] } });
  k.put(USER_ITEM, userLogin);
  const before = k.raw(USER_ITEM);
  assert.ok(before?.includes('sentinel-user-own-token'));
  // The install's Claude Code, as pi-agent-env.sh starts it: the login stand-in honours CLAUDE_SECURESTORAGE_CONFIG_DIR
  // as Claude Code does, so a login run that inherited it would save the new login in the install's item.
  installKeychainClaude(path.join(f.home, 'clis/claude/node_modules/.bin/claude'), k);
  const folder = itemFolderFromEnvSh(f);
  assert.equal(folder, path.join(fs.realpathSync(f.home), 'home/.claude'), 'pi-agent-env.sh names the install\'s own folder on a Mac');
  const own = `Claude Code-credentials-${createHash('sha256').update(folder.normalize('NFC')).digest('hex').slice(0, 8)}`;
  const env = { ...f.env, ...k.env, USER: k.user, CLAUDE_SECURESTORAGE_CONFIG_DIR: folder };
  const { createKeychainCredentials } = await import('../rootfs/lib/pi-ai-accounts/keychain.mjs');
  // keychain.mjs as native.mjs loads it, pointed at this test's keychain.
  const modules = { 'keychain.mjs': async () => ({ createKeychainCredentials: options => createKeychainCredentials({ ...options, security: k.security, keychain: k.keychain }) }),
    'server.mjs': () => import('../rootfs/lib/pi-ai-accounts/server.mjs') };
  const started = await startNativeAccounts({ env, platform: 'darwin', watchMs: 0, modules, storeOptions: { stableMs: 0, now: () => new Date(Date.now() + 2000) } });
  t.after(() => started?.close());
  assert.ok(started);
  const until = async (predicate, label) => {
    const began = Date.now();
    for (;;) { const { json } = await api(f); if (predicate(json)) return json; if (Date.now() - began > 15000) throw new Error(`${label}: ${json.login?.phase} ${json.login?.code}`); await new Promise(r => setTimeout(r, 40)); }
  };
  const login = async who => {
    assert.equal((await api(f, { action: 'login', provider: 'claude' })).status, 200);
    await until(json => json.login?.phase === 'awaiting_code', 'waits for the code');
    await api(f, { action: 'code', code: `GOOD-${who}#state` });
    return until(json => json.login?.phase === 'done' || json.login?.phase === 'error', `login ${who}`);
  };
  const claude = async () => (await api(f)).json.providers.find(p => p.key === 'claude');
  // A Mac upgraded from 0.2.21 whose Claude Code used the user's item: the install shows no login (nothing is copied).
  assert.equal((await claude()).active, null, 'the user\'s own login is not the install\'s');
  assert.equal((await login('A')).login.phase, 'done');
  assert.equal(JSON.parse(k.raw(own)).claudeAiOauth.refreshToken, 'refresh-A-1', 'the login is in the install\'s own item');
  assert.equal(k.raw(USER_ITEM), before, 'login: the user\'s item is unchanged');
  assert.equal((await login('B')).login.phase, 'done');
  assert.equal(JSON.parse(k.raw(own)).claudeAiOauth.refreshToken, 'refresh-B-1');
  assert.equal(k.raw(USER_ITEM), before, 'second account: the user\'s item is unchanged');
  const accounts = (await claude()).accounts;
  assert.deepEqual(accounts.map(a => a.email).sort(), ['a@example.test', 'b@example.test'], 'only the two page logins are saved, never the user\'s');
  assert.equal((await api(f, { action: 'switch', provider: 'claude', id: accounts.find(a => a.email === 'a@example.test').id })).status, 200);
  assert.equal(JSON.parse(k.raw(own)).claudeAiOauth.refreshToken, 'refresh-A-1');
  assert.equal(k.raw(USER_ITEM), before, 'switch: the user\'s item is unchanged');
  assert.equal((await api(f, { action: 'deactivate', provider: 'claude', confirm: true })).status, 200);
  assert.equal(k.raw(own), undefined, 'sign-out removes the install\'s own item');
  assert.equal(k.raw(USER_ITEM), before, 'sign-out: the user\'s item is still there, byte for byte');
  assert.equal((await claude()).active, null);
  // The login runs left nothing behind: only the user's item remains.
  for (let i = 0; i < 100 && fs.readdirSync(path.join(f.data, 'ai-accounts')).some(name => name.startsWith('.login-')); i++) await new Promise(r => setTimeout(r, 40));
  assert.deepEqual(k.services(), [USER_ITEM]);
  // No plaintext login was written anywhere in the install.
  assert.equal(fs.existsSync(path.join(f.scoped, '.claude/.credentials.json')), false);
});

test('macOS: the page names the install\'s own item even when Pi Web was started without it, and refuses the user\'s', async t => {
  const f = nativeInstall(t);
  const k = testKeychain(t, f.root);
  k.put('Claude Code-credentials', '{"claudeAiOauth":{"accessToken":"sentinel-user-own-token"}}');
  const before = k.raw('Claude Code-credentials');
  const seen = [];
  const { createKeychainCredentials, keychainService } = await import('../rootfs/lib/pi-ai-accounts/keychain.mjs');
  const modules = { 'keychain.mjs': async () => ({ createKeychainCredentials: options => { seen.push(options); return createKeychainCredentials({ ...options, security: k.security, keychain: k.keychain }); } }),
    'server.mjs': () => import('../rootfs/lib/pi-ai-accounts/server.mjs') };
  // A launcher that did not source the new pi-agent-env.sh: no CLAUDE_SECURESTORAGE_CONFIG_DIR at all (or an empty one).
  for (const extra of [{}, { CLAUDE_SECURESTORAGE_CONFIG_DIR: '' }]) {
    const started = await startNativeAccounts({ env: { ...f.env, ...k.env, USER: k.user, ...extra }, platform: 'darwin', watchMs: 0, modules, storeOptions: { stableMs: 0 } });
    // Registered before the assertions: a failing one must still close the socket, or the file never ends.
    let closed = false;
    const close = () => { if (!closed && started) { closed = true; started.close(); } };
    t.after(close);
    assert.ok(started);
    const options = seen.at(-1);
    assert.equal(options.env.CLAUDE_SECURESTORAGE_CONFIG_DIR, path.join(fs.realpathSync(f.home), 'home/.claude'));
    assert.notEqual(keychainService(path.join(f.scoped, '.claude'), options.env), 'Claude Code-credentials');
    assert.equal(options.ownItemOnly, true);
    assert.deepEqual(options.containRoots, [f.home, f.data]);
    assert.equal((await api(f)).json.providers.find(p => p.key === 'claude').active, null, 'the user\'s login is not shown as the install\'s');
    close();
  }
  assert.equal(k.raw('Claude Code-credentials'), before);
});

test('a login run never inherits CLAUDE_SECURESTORAGE_CONFIG_DIR', async t => {
  const f = nativeInstall(t);
  const started = await start(t, f, { env: { ...f.env, CLAUDE_SECURESTORAGE_CONFIG_DIR: path.join(f.scoped, '.claude') } });
  assert.ok(started);
  // A stand-in that records its environment and its pid, then waits like a login waiting for its code.
  const bin = path.join(f.home, 'clis/claude/node_modules/.bin/claude');
  const record = path.join(f.logs, 'env.json');
  fs.writeFileSync(bin, `#!/usr/bin/env node\nrequire('node:fs').writeFileSync(${JSON.stringify(record)}, JSON.stringify({ pid: process.pid, secure: process.env.CLAUDE_SECURESTORAGE_CONFIG_DIR ?? null, dir: process.env.CLAUDE_CONFIG_DIR ?? null }));\nsetInterval(() => {}, 1000);\n`, { mode: 0o755 });
  // Registered before the assertions: the stand-in never ends by itself, so a failing assertion must not leave it running
  // (it would keep the file from ending). The page's cancel first, then the stand-in itself.
  t.after(async () => {
    await api(f, { action: 'cancel' }).catch(() => {});
    try { process.kill(JSON.parse(fs.readFileSync(record, 'utf8')).pid, 'SIGKILL'); } catch {}
  });
  assert.equal((await api(f, { action: 'login', provider: 'claude' })).status, 200);
  for (let i = 0; i < 300 && !fs.existsSync(record); i++) await new Promise(r => setTimeout(r, 20));
  const seen = JSON.parse(fs.readFileSync(record, 'utf8'));
  await api(f, { action: 'cancel' });
  assert.equal(seen.secure, null);
  assert.match(seen.dir, /\.login-/);
});
