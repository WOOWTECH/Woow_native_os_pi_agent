// Run only on a real Mac (macos-installer workflow), after tests/macos-installer.mjs has left its stopped install
// (NATIVE_MAC_KEEP=<file>). Finding K1 of the 0.2.22 acceptance: Settings > AI 帳號 must never change or delete the Mac
// user's own Claude Code login -- the keychain item "Claude Code-credentials" of the account $USER -- nor any file
// outside PI_AGENT_HOME. The install has an item of its own, "Claude Code-credentials-<sha256(<real
// PI_AGENT_HOME>/home/.claude)[0:8]>", which pi-agent-env.sh names for every Claude Code of the install
// (CLAUDE_SECURESTORAGE_CONFIG_DIR) and native.mjs names for the page.
//
// What runs, all of it the installed files, with synthetic logins in a temporary keychain made for this run:
//   - a temporary keychain stands for the Mac user's login keychain: it is made the default keychain and the whole
//     search list for this run (restored afterwards), and the scoped home links to its folder as stage wire links the
//     real ~/Library/Keychains (the installer test runs with PI_AGENT_LINK_KEYCHAIN=0, so the link is made here);
//   - the user's own login: the item "Claude Code-credentials"/$USER with a sentinel value, which the REAL pinned Claude
//     Code, run as the user (the user's HOME, no Pi Agent environment), reports as logged in;
//   - the installed page server (lib/pi-ai-accounts/native.mjs, as Pi Web starts it, with the environment
//     bin/pi-agent-env.sh gives Pi Web), with a stand-in login CLI that saves its login where Claude Code would: login,
//     a second account, switch, sign-out;
//   - after each step the REAL Claude Code through the install's launcher (bin/claude, as Omnigent starts it with only
//     HOME and PATH): `claude auth status --json` must report exactly the page's account -- read from the install's own
//     item, which is the only place that holds it -- and nothing once signed out, although the user's item is there;
//   - the user's item is byte-identical and present after every step, the user's files are unchanged, and the real
//     Claude Code run as the user still reports the user's login at the end.
//
// --old-files DIR: the negative control. DIR holds bin/pi-agent-env.sh, bin/claude and lib/pi-ai-accounts/{native,
// keychain}.mjs of an older release laid out as in the repository (rootfs/...); they replace the installed ones for the
// run (put back afterwards). It passes only when that release reads the user's login and its sign-out deletes the
// user's item: the check above fails on such a release.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { createHash } from 'node:crypto';
import { execFileSync, spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { claudeFiles, installKeychainClaude } from './ai-accounts-fixtures.mjs';

assert.equal(process.platform, 'darwin', 'actual macOS required');
const argv = process.argv.slice(2);
const oldFiles = argv[0] === '--old-files' ? path.resolve(argv[1]) : null;
const negative = oldFiles !== null;
const { scratch, install, account } = JSON.parse(fs.readFileSync(path.resolve(process.env.NATIVE_MAC_KEEP), 'utf8'));
const SECURITY = '/usr/bin/security', USER_ITEM = 'Claude Code-credentials', PASSWORD = 'pi-agent-ci-only';
const USER = process.env.USER || os.userInfo().username;
assert.match(USER, /^[A-Za-z0-9._-]+$/);
const root = fs.mkdtempSync(path.join(scratch, negative ? 'kc-old-' : 'kc-'));
const userHome = path.join(root, 'user-home'), keychains = path.join(userHome, 'Library/Keychains');
const keychain = path.join(keychains, 'login.keychain-db'), tmp = path.join(root, 'tmp');
for (const dir of [keychains, tmp]) fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
const receipt = { mode: negative ? 'negative-control' : 'check', arch: process.arch, steps: {}, violations: [], success: false };
const sha8 = value => createHash('sha256').update(value.normalize('NFC')).digest('hex').slice(0, 8);
const ownItem = `${USER_ITEM}-${sha8(path.join(fs.realpathSync(install), 'home/.claude'))}`;

// The synthetic logins never reach Anthropic: if Claude Code tried to refresh a made-up token, the server's
// invalid_grant would make it empty the tokens in its item (its dead-token handling, read in the binary). A proxy on a
// closed port makes every request fail before it leaves the runner.
const offline = 'http://127.0.0.1:9';
const base = { PATH: '/usr/bin:/bin:/usr/sbin:/sbin', LANG: 'en_US.UTF-8', USER, LOGNAME: USER, TMPDIR: tmp,
  DISABLE_AUTOUPDATER: '1', CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: '1', NO_COLOR: '1',
  HTTPS_PROXY: offline, HTTP_PROXY: offline, https_proxy: offline, http_proxy: offline };
const userEnv = { ...base, HOME: userHome };              // the Mac user's own Claude Code
const launcherEnv = { ...base, HOME: account };           // what Omnigent hands the claude wrapper
const runnerEnv = { ...process.env };
const sec = (args, env = runnerEnv) => spawnSync(SECURITY, args, { env, encoding: 'utf8', timeout: 30000 });
const quoted = text => [...String(text).matchAll(/"([^"]+)"/g)].map(match => match[1]);
const item = service => {
  const result = sec(['find-generic-password', '-a', USER, '-s', service, '-w', keychain]);
  if (result.status === 44) return undefined;
  assert.equal(result.status, 0, `security find-generic-password exited ${result.status}`);
  return result.stdout;
};
const services = () => [...execFileSync(SECURITY, ['dump-keychain', keychain], { encoding: 'utf8' }).matchAll(/"svce"<blob>="([^"]*)"/g)].map(match => match[1]).sort();

/** Every file under a folder (not following links), with its digest; the keychain folder is left out (its items are checked). */
function snapshot(folder) {
  const out = {};
  const walk = dir => {
    for (const name of fs.readdirSync(dir)) {
      const full = path.join(dir, name), info = fs.lstatSync(full);
      if (full === keychains) continue;
      if (info.isDirectory()) walk(full);
      else out[path.relative(folder, full)] = info.isFile() ? createHash('sha256').update(fs.readFileSync(full)).digest('hex') : info.isSymbolicLink() ? `link:${fs.readlinkSync(full)}` : 'other';
    }
  };
  walk(folder);
  return out;
}

/** `claude auth status --json`: loggedIn and the account's email; never tokens. */
function claudeStatus(bin, env, label) {
  const result = spawnSync(bin, ['auth', 'status', '--json'], { env, cwd: root, encoding: 'utf8', timeout: 180000 });
  const start = (result.stdout || '').indexOf('{');
  let json = null;
  for (const end of [undefined, (result.stdout || '').lastIndexOf('}') + 1]) {
    if (json || start < 0) break;
    try { json = JSON.parse(result.stdout.slice(start, end)); } catch {}
  }
  if (!json) throw new Error(`${label}: claude auth status gave no JSON (exit ${result.status}, ${result.error?.code || ''}): ${(result.stderr || '').slice(-400)}`);
  return { loggedIn: json.loggedIn === true, email: json.email ?? null, authMethod: json.authMethod ?? null };
}
const realClaude = path.join(install, 'clis/claude/node_modules/.bin/claude');
const launcher = path.join(install, 'bin/claude');

const request = (socketPath, route, { method = 'GET', headers = {}, body } = {}) => new Promise((resolve, reject) => {
  const req = http.request({ socketPath, path: route, method, headers }, res => {
    const chunks = []; res.on('data', chunk => chunks.push(chunk));
    res.on('end', () => resolve({ status: res.statusCode, text: Buffer.concat(chunks).toString('utf8') }));
  });
  req.on('error', reject); req.end(body);
});

const swapped = [];
let originalDefault = null, originalList = null, accounts = null, link = null;
// Each run starts with no saved logins in the install and leaves none behind: the negative control's sign-out saves
// the user's login there (what the older release does), which must not reach the next run.
const store = path.join(install, 'data/ai-accounts'), storeAside = path.join(root, 'ai-accounts-before');
if (fs.existsSync(store)) fs.renameSync(store, storeAside);
try {
  // An older release's files, for the negative control.
  if (negative) {
    for (const [installed, source] of [['bin/pi-agent-env.sh', 'rootfs/bin/pi-agent-env.sh'], ['bin/claude', 'rootfs/bin/claude'],
      ['lib/pi-ai-accounts/native.mjs', 'rootfs/lib/pi-ai-accounts/native.mjs'], ['lib/pi-ai-accounts/keychain.mjs', 'rootfs/lib/pi-ai-accounts/keychain.mjs']]) {
      const target = path.join(install, installed), backup = path.join(root, `kept-${path.basename(installed)}`);
      fs.copyFileSync(target, backup); swapped.push([backup, target]);
      fs.copyFileSync(path.join(oldFiles, source), target);
      fs.chmodSync(target, fs.statSync(backup).mode & 0o777);
    }
  }
  // The temporary keychain, as the user's login keychain: default and whole search list for this run only.
  originalDefault = quoted(sec(['default-keychain', '-d', 'user']).stdout)[0] || null;
  originalList = quoted(sec(['list-keychains', '-d', 'user']).stdout);
  for (const args of [['create-keychain', '-p', PASSWORD, keychain], ['unlock-keychain', '-p', PASSWORD, keychain], ['set-keychain-settings', keychain]])
    assert.equal(sec(args).status, 0, `security ${args[0]}`);
  link = path.join(install, 'home/Library/Keychains');
  assert.equal(fs.existsSync(link), false, 'the installer test ran with PI_AGENT_LINK_KEYCHAIN=0');
  fs.mkdirSync(path.dirname(link), { recursive: true });
  fs.symlinkSync(keychains, link); // what stage wire does with the user's real ~/Library/Keychains
  // Pi Web's environment: bin/pi-agent-env.sh sourced as pi-web-start.sh sources it.
  const scopedEnv = JSON.parse(execFileSync('/bin/bash', ['-c', '. "$PI_AGENT_HOME/bin/pi-agent-env.sh"; "$PI_AGENT_HOME/node/bin/node" -e "console.log(JSON.stringify(process.env))"'],
    { env: { ...base, HOME: account, PI_AGENT_HOME: install }, encoding: 'utf8' }));
  for (const env of [scopedEnv, userEnv, runnerEnv]) {
    assert.equal(sec(['list-keychains', '-d', 'user', '-s', keychain], env).status, 0);
    assert.equal(sec(['default-keychain', '-d', 'user', '-s', keychain], env).status, 0);
  }
  for (const [env, label] of [[scopedEnv, 'the install (scoped HOME)'], [userEnv, 'the user']]) {
    const found = quoted(sec(['default-keychain'], env).stdout)[0];
    assert.equal(found && fs.realpathSync(found), fs.realpathSync(keychain), `the temporary keychain is the default keychain for ${label}`);
  }
  receipt.steps.temporaryKeychainIsDefault = true;
  // The Mac user's own Claude Code login.
  const userLogin = JSON.stringify({ claudeAiOauth: { accessToken: 'sk-ant-oat01-pi-agent-ci-sentinel-user-own', refreshToken: 'sk-ant-ort01-pi-agent-ci-sentinel-user-own',
    expiresAt: 4102444800000, scopes: ['user:inference', 'user:profile'], subscriptionType: 'pro' } });
  assert.equal(sec(['add-generic-password', '-U', '-a', USER, '-s', USER_ITEM, '-w', userLogin, keychain]).status, 0);
  fs.writeFileSync(path.join(userHome, '.claude.json'), JSON.stringify({ oauthAccount: { accountUuid: 'uuid-mac-user', emailAddress: 'mac-user@example.test',
    organizationUuid: 'org-mac-user', organizationName: 'Mac user' } }));
  const before = item(USER_ITEM);
  assert.ok(before?.includes('sentinel-user-own'));
  const userUnchanged = step => {
    const now = item(USER_ITEM);
    if (now !== before) receipt.violations.push(`${step}: the user's own item was ${now === undefined ? 'deleted' : 'changed'}`);
    if (!negative) assert.equal(now, before, `${step}: the user's own item is byte-identical and present`);
  };
  // The real Claude Code, run as the user, reads that login: this is the item a Claude Code outside Pi Agent uses.
  const asUser = claudeStatus(realClaude, userEnv, 'the user\'s Claude Code');
  assert.deepEqual([asUser.loggedIn, asUser.email], [true, 'mac-user@example.test'], 'the real Claude Code, run as the user, reads the user\'s item');
  receipt.steps.realClaudeAsUserReadsUserItem = true;
  const userFiles = snapshot(userHome), accountFiles = snapshot(account);

  // The installed page server, as Pi Web starts it.
  const { startNativeAccounts } = await import(pathToFileURL(path.join(install, 'lib/pi-ai-accounts/native.mjs')).href);
  // The two page logins, with the scopes a real claude.ai login has.
  const files = Object.fromEntries(['A', 'B'].map(who => { const f = claudeFiles(who); f.credentials.claudeAiOauth.scopes = ['user:inference', 'user:profile']; return [who, f]; }));
  const fakeLogin = installKeychainClaude(path.join(root, 'fake-bin/claude'), { security: SECURITY, files });
  accounts = await startNativeAccounts({ env: { ...scopedEnv, PI_WEB_PASSWORD: 'ci-only' }, platform: 'darwin', watchMs: 0,
    bins: { claude: fakeLogin, codex: path.join(install, 'clis/codex/node_modules/.bin/codex') }, storeOptions: { stableMs: 0, now: () => new Date(Date.now() + 2000) } });
  assert.ok(accounts, 'the page server started');
  const api = async body => {
    const page = await request(accounts.socket, '/ai-accounts');
    const token = page.text.match(/name="ai-accounts-token" content="([a-f0-9]{64})"/)[1];
    const response = await request(accounts.socket, '/api/ai-accounts', { method: body ? 'POST' : 'GET',
      headers: { 'x-ai-accounts-token': token, ...(body ? { 'content-type': 'application/json' } : {}) }, body: body ? JSON.stringify(body) : undefined });
    return { status: response.status, json: JSON.parse(response.text) };
  };
  const claude = async () => (await api()).json.providers.find(p => p.key === 'claude');
  const viaLauncher = label => claudeStatus(launcher, launcherEnv, label);

  if (negative) {
    const status = viaLauncher('older release, launcher');
    // The install has no login of its own here: logged in means the user's.
    if (status.loggedIn) receipt.violations.push('the install\'s Claude Code uses the user\'s own login');
    if ((await claude()).active) receipt.violations.push('the page shows the user\'s own login as the install\'s');
    const signOut = await api({ action: 'deactivate', provider: 'claude', confirm: true });
    receipt.steps.signOutStatus = signOut.status;
    userUnchanged('sign-out');
    console.log(JSON.stringify({ violations: receipt.violations }, null, 2));
    assert.ok(receipt.violations.some(text => /sign-out: the user's own item was (deleted|changed)/.test(text)),
      'the negative control must show the defect: the older release\'s sign-out deletes the user\'s own item');
    receipt.success = true;
  } else {
    const until = async (predicate, label) => {
      const began = Date.now();
      for (;;) { const { json } = await api(); if (predicate(json)) return json; if (Date.now() - began > 30000) throw new Error(`${label}: ${json.login?.phase} ${json.login?.code}`); await new Promise(r => setTimeout(r, 100)); }
    };
    const login = async who => {
      assert.equal((await api({ action: 'login', provider: 'claude' })).status, 200);
      await until(json => json.login?.phase === 'awaiting_code', 'waits for the code');
      await api({ action: 'code', code: `GOOD-${who}#state` });
      const done = await until(json => ['done', 'error'].includes(json.login?.phase), `login ${who}`);
      assert.equal(done.login.phase, 'done', `login ${who}: ${done.login.code}`);
    };
    const expectInstall = (label, email) => {
      const status = viaLauncher(label);
      assert.deepEqual([status.loggedIn, status.email], email ? [true, email] : [false, null], `${label}: the real Claude Code through bin/claude`);
      assert.equal(fs.existsSync(path.join(install, 'home/.claude/.credentials.json')), false, `${label}: no plaintext login in the install`);
    };
    const ownRefresh = () => { const raw = item(ownItem); return raw === undefined ? undefined : JSON.parse(raw).claudeAiOauth?.refreshToken; };
    // What the item and the page hold after a step, for the receipt: field names and saved emails, never a value.
    const shape = async label => {
      const raw = item(ownItem);
      let fields = null;
      try { const value = raw === undefined ? null : JSON.parse(raw); fields = value && { top: Object.keys(value).sort(), oauth: Object.keys(value.claudeAiOauth || {}).sort(), sameRefresh: value.claudeAiOauth?.refreshToken?.startsWith('refresh-') ?? false }; } catch { fields = 'unparsable'; }
      const view = await claude();
      (receipt.trace ||= []).push({ label, item: fields, active: view.active?.email ?? null, saved: view.accounts.map(a => ({ email: a.email, active: a.active })) });
    };
    // A Mac upgraded from 0.2.21, whose Claude Code used the user's item: the install starts signed out.
    expectInstall('before any page login', null);
    assert.equal((await claude()).active, null, 'the page does not show the user\'s login as the install\'s');
    receipt.steps.installStartsSignedOut = true;
    await login('A');
    await shape('after login A');
    assert.equal(ownRefresh(), 'refresh-A-1', 'login: the install\'s own item');
    userUnchanged('login');
    expectInstall('after login A', 'a@example.test');
    await shape('after claude auth status as A');
    assert.equal(ownRefresh(), 'refresh-A-1', 'the real Claude Code left the install\'s item as the page wrote it');
    receipt.steps.login = true;
    await login('B');
    await shape('after login B');
    assert.equal(ownRefresh(), 'refresh-B-1');
    userUnchanged('second account');
    expectInstall('after login B', 'b@example.test');
    await shape('after claude auth status as B');
    receipt.steps.secondAccount = true;
    const saved = (await claude()).accounts;
    assert.deepEqual(saved.map(a => a.email).sort(), ['a@example.test', 'b@example.test'], `the page saved only its own two logins: ${JSON.stringify(receipt.trace)}`);
    assert.equal((await api({ action: 'switch', provider: 'claude', id: saved.find(a => a.email === 'a@example.test').id })).status, 200);
    assert.equal(ownRefresh(), 'refresh-A-1');
    userUnchanged('switch');
    expectInstall('after the switch to A', 'a@example.test');
    receipt.steps.switch = true;
    assert.equal((await api({ action: 'deactivate', provider: 'claude', confirm: true })).status, 200);
    assert.equal(item(ownItem), undefined, 'sign-out removes the install\'s own item');
    userUnchanged('sign-out');
    // Signed out although the user's item is there: the install's Claude Code never falls back to the user's login.
    expectInstall('after sign-out', null);
    receipt.steps.signOut = true;
    // Only the user's item is left of the Claude Code logins (the login runs' items were removed).
    const left = services().filter(name => name.startsWith(USER_ITEM));
    assert.deepEqual(left, [USER_ITEM], `Claude Code login items left: ${left.join(', ')}`);
    receipt.keychainServices = services();
    assert.deepEqual(snapshot(userHome), userFiles, 'no file of the user changed');
    assert.deepEqual(snapshot(account), accountFiles, 'no file in the HOME the launcher was given changed');
    receipt.steps.filesOutsideInstallUnchanged = true;
    const end = claudeStatus(realClaude, userEnv, 'the user\'s Claude Code, at the end');
    assert.deepEqual([end.loggedIn, end.email], [true, 'mac-user@example.test'], 'the user\'s own Claude Code is still signed in');
    assert.equal(item(USER_ITEM), before);
    receipt.steps.userStillSignedIn = true;
    receipt.success = true;
  }
} catch (error) {
  receipt.error = { name: error.name, message: String(error.message).slice(0, 600) }; process.exitCode = 1;
} finally {
  try { accounts?.close(); } catch {}
  fs.rmSync(store, { recursive: true, force: true });
  if (fs.existsSync(storeAside)) fs.renameSync(storeAside, store);
  for (const [backup, target] of swapped) { fs.copyFileSync(backup, target); fs.chmodSync(target, fs.statSync(backup).mode & 0o777); }
  if (link) fs.rmSync(link, { force: true });
  // The runner's own keychain settings back, last.
  if (originalList?.length) sec(['list-keychains', '-d', 'user', '-s', ...originalList]);
  if (originalDefault) sec(['default-keychain', '-d', 'user', '-s', originalDefault]);
  sec(['delete-keychain', keychain]);
  if (process.env.NATIVE_MAC_EVIDENCE) {
    fs.mkdirSync(process.env.NATIVE_MAC_EVIDENCE, { recursive: true });
    fs.writeFileSync(path.join(process.env.NATIVE_MAC_EVIDENCE, `claude-keychain-${receipt.mode}.json`), JSON.stringify(receipt, null, 2) + '\n');
  }
  fs.rmSync(root, { recursive: true, force: true });
  console.log(JSON.stringify(receipt, null, 2));
}
