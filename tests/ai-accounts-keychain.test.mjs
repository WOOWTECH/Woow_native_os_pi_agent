// macOS: Claude Code's tokens are in the login keychain (rootfs/lib/pi-ai-accounts/keychain.mjs). On Linux these
// tests run keychain.mjs against tests/fixtures/fake-security.mjs. With AI_ACCOUNTS_REAL_KEYCHAIN=1 on a Mac (the
// macos-installer workflow) they run against the real /usr/bin/security and a temporary keychain made for the run,
// with synthetic items only: the login keychain of the machine is never read or written. That mode fails, never
// skips, when the temporary keychain cannot be made.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { execFileSync, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { createKeychainCredentials, keychainAccount, keychainService } from '../rootfs/lib/pi-ai-accounts/keychain.mjs';
import { createAccountStore } from '../rootfs/lib/pi-ai-accounts/store.mjs';
import { createAccountsServer } from '../rootfs/lib/pi-ai-accounts/server.mjs';
import { claudeFiles, installFakeClis } from './ai-accounts-fixtures.mjs';

const repo = path.resolve(import.meta.dirname, '..');
const REAL = process.env.AI_ACCOUNTS_REAL_KEYCHAIN === '1';
if (REAL) assert.equal(process.platform, 'darwin', 'AI_ACCOUNTS_REAL_KEYCHAIN=1 needs macOS');
const USER = 'pi-agent-test';
const consoleError = console.error;
const logged = [];
console.error = (...args) => { logged.push(args.map(String).join(' ')); };
test.after(() => {
  console.error = consoleError;
  for (const secret of ['access-', 'refresh-', '@example.test', 'GOOD-']) assert.ok(!logged.join('\n').includes(secret), `the log must not carry ${secret}`);
});

/** A keychain of the run's own: the real security with a temporary keychain file, or the stand-in with a JSON file. */
function keychain(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-keychain-'));
  const k = { dir, home: path.join(dir, 'home'), agent: path.join(dir, 'agent') };
  fs.mkdirSync(k.home, { mode: 0o700 }); fs.mkdirSync(k.agent, { mode: 0o700 });
  if (REAL) {
    k.security = '/usr/bin/security';
    k.keychain = path.join(dir, 'ai-accounts-test.keychain-db');
    execFileSync(k.security, ['create-keychain', '-p', 'pi-agent-test-only', k.keychain]);
    execFileSync(k.security, ['unlock-keychain', '-p', 'pi-agent-test-only', k.keychain]);
    execFileSync(k.security, ['set-keychain-settings', k.keychain]); // no automatic lock during the run
    t.after(() => { spawnSync(k.security, ['delete-keychain', k.keychain]); fs.rmSync(dir, { recursive: true, force: true }); });
  } else {
    k.security = path.join(dir, 'security');
    fs.writeFileSync(k.security, `#!/bin/sh\nexec ${JSON.stringify(process.execPath)} ${JSON.stringify(path.join(repo, 'tests/fixtures/fake-security.mjs'))} "$@"\n`, { mode: 0o755 });
    k.keychain = path.join(dir, 'test.keychain-db');
    k.db = path.join(dir, 'items.json'); k.log = path.join(dir, 'argv.log');
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  }
  k.env = { PATH: process.env.PATH, HOME: k.home, USER, PI_CODING_AGENT_DIR: k.agent, ...(k.db ? { FAKE_KEYCHAIN_DB: k.db, FAKE_SECURITY_LOG: k.log } : {}) };
  k.backend = () => createKeychainCredentials({ env: k.env, security: k.security, keychain: k.keychain });
  /** What the keychain holds for a service, read with security itself (not with keychain.mjs). */
  k.item = service => {
    const result = spawnSync(k.security, ['find-generic-password', '-a', USER, '-w', '-s', service, k.keychain], { encoding: 'utf8', env: k.env });
    return result.status === 0 ? JSON.parse(result.stdout.trim()) : result.status === 44 ? undefined : assert.fail(`security exited ${result.status}`);
  };
  k.put = (service, value) => execFileSync(k.security, ['add-generic-password', '-U', '-a', USER, '-s', service, '-w', JSON.stringify(value), k.keychain], { env: k.env });
  k.credentials = path.join(k.home, '.claude/.credentials.json');
  return k;
}

test('the item and account Claude Code 2.1.296 uses', () => {
  const home = '/Users/someone/.local/share/pi-agent/home';
  const env = { HOME: home, USER: 'someone' };
  assert.equal(keychainService(path.join(home, '.claude'), env), 'Claude Code-credentials');
  const sha8 = value => createHash('sha256').update(value).digest('hex').slice(0, 8);
  // A login run: CLAUDE_CONFIG_DIR is its own folder.
  const folder = '/Users/someone/.local/share/pi-agent/data/ai-accounts/.login-AbC123';
  assert.equal(keychainService(folder, env), `Claude Code-credentials-${sha8(folder)}`);
  // An install that sets CLAUDE_CONFIG_DIR, or CLAUDE_SECURESTORAGE_CONFIG_DIR, as Claude Code reads them.
  assert.equal(keychainService('/cfg', { ...env, CLAUDE_CONFIG_DIR: '/cfg' }), `Claude Code-credentials-${sha8('/cfg')}`);
  assert.equal(keychainService(path.join(home, '.claude'), { ...env, CLAUDE_SECURESTORAGE_CONFIG_DIR: '/secure' }), `Claude Code-credentials-${sha8('/secure')}`);
  assert.equal(keychainService(path.join(home, '.claude'), { ...env, CLAUDE_SECURESTORAGE_CONFIG_DIR: '' }), 'Claude Code-credentials');
  // NFC, as Claude Code normalizes the folder name before hashing it.
  assert.equal(keychainService('/Users/x/cafe\u0301', env), `Claude Code-credentials-${sha8('/Users/x/caf\u00e9')}`);
  assert.equal(keychainAccount({ USER: 'someone' }), 'someone');
  assert.equal(keychainAccount({ USER: 'some one' }), 'claude-code-user');
  assert.throws(() => createKeychainCredentials({ keychain: 'relative.keychain' }), { code: 'INVALID_INPUT' });
  assert.throws(() => createKeychainCredentials({ keychain: '/tmp/a"b.keychain' }), { code: 'INVALID_INPUT' });
});

test('read, write and remove go to the item; the file is only the fallback, as in Claude Code', t => {
  const k = keychain(t);
  const backend = k.backend();
  const service = 'Claude Code-credentials';
  assert.equal(backend.read(k.credentials), undefined);
  // No item yet: the plaintext file is read.
  fs.mkdirSync(path.dirname(k.credentials), { recursive: true });
  fs.writeFileSync(k.credentials, JSON.stringify(claudeFiles('A').credentials));
  assert.equal(backend.read(k.credentials).claudeAiOauth.refreshToken, 'refresh-A-1');
  // A write goes to the item and takes the stale file away.
  backend.write(k.credentials, { ...claudeFiles('B').credentials, mcpOAuth: { s: { accessToken: 'mcp-secret' } } });
  assert.equal(fs.existsSync(k.credentials), false);
  assert.equal(k.item(service).claudeAiOauth.refreshToken, 'refresh-B-1');
  assert.equal(backend.read(k.credentials).mcpOAuth.s.accessToken, 'mcp-secret');
  assert.ok(backend.modified(k.credentials) > Date.now() - 5 * 60_000, 'the item\'s modification date');
  const before = backend.stamp(k.credentials);
  backend.write(k.credentials, claudeFiles('A').credentials);
  assert.notEqual(backend.stamp(k.credentials), before);
  assert.doesNotMatch(backend.stamp(k.credentials), /refresh|access/);
  backend.remove(k.credentials);
  assert.equal(k.item(service), undefined);
  assert.equal(backend.read(k.credentials), undefined);
  backend.remove(k.credentials); // nothing there: not an error
  if (k.log) {
    const argv = fs.readFileSync(k.log, 'utf8');
    for (const secret of ['refresh-', 'access-', Buffer.from('refresh-').toString('hex')]) assert.ok(!argv.includes(secret), `no secret on a command line (${secret})`);
  }
});

test('a store with the keychain backend shows, saves, switches and signs out the keychain login', t => {
  const k = keychain(t);
  const store = createAccountStore({ env: k.env, claudeCredentials: k.backend(), linkPolicy: 'contain', containRoot: k.dir, stableMs: 0, now: () => new Date(Date.now() + 2000) });
  k.put('Claude Code-credentials', claudeFiles('A').credentials);
  fs.writeFileSync(path.join(k.home, '.claude.json'), JSON.stringify({ numStartups: 1, oauthAccount: claudeFiles('A').account }));
  let claude = store.status({}).find(p => p.key === 'claude');
  assert.equal(claude.active.email, 'a@example.test');
  const a = store.saveActive('claude').id;
  // Signed in as B elsewhere (a terminal `claude auth login`): the item and the account block change.
  k.put('Claude Code-credentials', claudeFiles('B').credentials);
  fs.writeFileSync(path.join(k.home, '.claude.json'), JSON.stringify({ numStartups: 1, oauthAccount: claudeFiles('B').account }));
  store.saveActive('claude');
  assert.equal(store.activate('claude', a).changed, true);
  assert.equal(k.item('Claude Code-credentials').claudeAiOauth.refreshToken, 'refresh-A-1');
  assert.equal(JSON.parse(fs.readFileSync(path.join(k.home, '.claude.json'), 'utf8')).oauthAccount.emailAddress, 'a@example.test');
  assert.equal(fs.existsSync(k.credentials), false, 'no plaintext copy of the tokens is left in the install');
  claude = store.status({}).find(p => p.key === 'claude');
  assert.deepEqual(claude.accounts.map(x => x.email).sort(), ['a@example.test', 'b@example.test']);
  assert.equal(store.deactivate('claude').changed, true);
  assert.equal(k.item('Claude Code-credentials'), undefined);
  assert.equal(store.status({}).find(p => p.key === 'claude').active, null);
});

// Claude Code's `auth login` with CLAUDE_CONFIG_DIR=<folder>, as far as the keychain goes: it saves the tokens in the
// item named after that folder (never a file) and the account block in <folder>/.claude.json.
function installKeychainClaude(bin, k) {
  const script = `#!/usr/bin/env node
import fs from 'node:fs'; import path from 'node:path'; import readline from 'node:readline';
import { createHash } from 'node:crypto'; import { execFileSync } from 'node:child_process';
const dir = process.env.CLAUDE_CONFIG_DIR;
const files = ${JSON.stringify({ A: claudeFiles('A'), B: claudeFiles('B') })};
fs.writeFileSync(path.join(process.env.FAKE_LOG_DIR, 'claude-' + process.pid + '.json'), JSON.stringify({ pid: process.pid }));
process.stdout.write("If the browser didn't open, visit: https://claude.ai/oauth/authorize?abc=1&state=xyz\\nPaste code here if prompted > ");
readline.createInterface({ input: process.stdin }).on('line', line => {
  const match = /^GOOD-([AB])#state$/.exec(line);
  if (!match) { process.stdout.write('Invalid code.\\nPaste code here if prompted > '); return; }
  const service = 'Claude Code-credentials-' + createHash('sha256').update(dir.normalize('NFC')).digest('hex').slice(0, 8);
  execFileSync(${JSON.stringify(k.security)}, ['add-generic-password', '-U', '-a', process.env.USER, '-s', service, '-w', JSON.stringify(files[match[1]].credentials), ${JSON.stringify(k.keychain)}]);
  fs.writeFileSync(path.join(dir, '.claude.json'), JSON.stringify({ oauthAccount: files[match[1]].account }));
  console.log('Login successful.'); process.exit(0);
});
`;
  fs.writeFileSync(path.join(bin, 'claude'), script, { mode: 0o755 });
}

test('a Claude Code login through the page: its item is imported, made active and then removed', async t => {
  const k = keychain(t);
  const bin = path.join(k.dir, 'bin'), logs = path.join(k.dir, 'cli-log');
  fs.mkdirSync(logs);
  const bins = installFakeClis(bin);
  installKeychainClaude(bin, k);
  const env = { ...k.env, FAKE_LOG_DIR: logs, FAKE_CONTROL: k.dir };
  const accounts = createAccountsServer({ env, directory: path.join(repo, 'rootfs/share/pi-ai-accounts'), bins, watchMs: 0,
    storeOptions: { claudeCredentials: createKeychainCredentials({ env, security: k.security, keychain: k.keychain }), linkPolicy: 'contain', containRoot: k.dir, stableMs: 0, now: () => new Date(Date.now() + 2000) } });
  t.after(() => accounts.close());
  accounts.server.listen(0, '127.0.0.1'); await once(accounts.server, 'listening');
  const base = `http://127.0.0.1:${accounts.server.address().port}`;
  const token = (await (await fetch(`${base}/ai-accounts`)).text()).match(/content="([a-f0-9]{64})"/)[1];
  const api = async body => (await fetch(`${base}/api/ai-accounts`, { method: body ? 'POST' : 'GET',
    headers: { 'X-AI-Accounts-Token': token, ...(body ? { 'Content-Type': 'application/json' } : {}) }, ...(body ? { body: JSON.stringify(body) } : {}) })).json();
  const until = async (predicate, label) => {
    const started = Date.now();
    for (;;) { const json = await api(); if (predicate(json)) return json; if (Date.now() - started > 15000) throw new Error(`${label}: ${json.login?.phase} ${json.login?.code}`); await new Promise(r => setTimeout(r, 40)); }
  };
  const login = async who => {
    await api({ action: 'login', provider: 'claude' });
    await until(json => json.login?.phase === 'awaiting_code', 'waits for the code');
    await api({ action: 'code', code: `GOOD-${who}#state` });
    const done = await until(json => json.login?.phase === 'done', `login ${who}`);
    await until(json => fs.readdirSync(path.join(k.agent, 'ai-accounts')).every(name => !name.startsWith('.login-')), 'login folder removed');
    return done;
  };
  await login('A');
  assert.equal(k.item('Claude Code-credentials').claudeAiOauth.refreshToken, 'refresh-A-1');
  await login('B');
  assert.equal(k.item('Claude Code-credentials').claudeAiOauth.refreshToken, 'refresh-B-1');
  // The login runs left no item behind (their folder names are gone; any item but the active one would be theirs).
  if (k.db) assert.deepEqual(Object.keys(JSON.parse(fs.readFileSync(k.db, 'utf8'))).map(key => key.split('|')[1]), ['Claude Code-credentials']);
  else {
    const dump = execFileSync(k.security, ['dump-keychain', k.keychain], { encoding: 'utf8' });
    assert.deepEqual([...dump.matchAll(/"svce"<blob>="([^"]*)"/g)].map(match => match[1]), ['Claude Code-credentials']);
  }
  const claude = (await api()).providers.find(p => p.key === 'claude');
  assert.equal(claude.active.email, 'b@example.test');
  const a = claude.accounts.find(item => item.email === 'a@example.test');
  await api({ action: 'switch', provider: 'claude', id: a.id });
  assert.equal(k.item('Claude Code-credentials').claudeAiOauth.refreshToken, 'refresh-A-1');
  assert.equal(fs.existsSync(k.credentials), false);
});
