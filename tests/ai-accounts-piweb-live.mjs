// Settings › AI 帳號 in a real Pi Web 0.25.0 built with the combined adapter and rootfs/pi-web/native-ai-accounts.patch.
//   PIWEB_TREE=<built @agegr/pi-web package folder> node --test tests/ai-accounts-piweb-live.mjs
// Each test starts that build on a free loopback port with an install folder of its own (tests/ai-accounts-piweb-harness.mjs)
// and stops it again. Without PIWEB_TREE the run fails: CI builds the tree first (deployment-ci, job ai-accounts).
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { codexAuth } from './ai-accounts-fixtures.mjs';
import { alive, get, piweb, sleep, tree } from './ai-accounts-piweb-harness.mjs';

test('the AI 帳號 tab is compiled into the settings panel, framing the page', () => {
  const chunks = fs.readdirSync(path.join(tree, '.next/static'), { recursive: true }).filter(name => name.endsWith('.js'))
    .map(name => fs.readFileSync(path.join(tree, '.next/static', name), 'utf8'));
  const panel = chunks.filter(text => text.includes('/ai-accounts?embedded=1'));
  assert.equal(panel.length >= 1, true, 'a client chunk frames /ai-accounts?embedded=1');
  assert.ok(panel.some(text => /AI \\u5e33\\u865f|AI 帳號/.test(text) && text.includes('aiaccounts') && text.includes('"paseo"')), 'the tab sits with the Omnigent and Agent Connect tabs');
  for (const route of ['ai-accounts/route.js', 'ai-accounts/[file]/route.js', 'api/ai-accounts/route.js']) assert.ok(fs.existsSync(path.join(tree, '.next/server/app', route)), route);
});

test('page and API through Pi Web: Host, Origin and token are checked; logins save and switch; the socket is owner-only', async t => {
  const f = await piweb(t, { prepare: f => {
    // An adopted login (pi-agent-adopt-logins): the install's auth.json links to the user's real one.
    fs.mkdirSync(path.join(f.real, '.codex'), { recursive: true }); fs.writeFileSync(path.join(f.real, '.codex/auth.json'), JSON.stringify(codexAuth('Y')));
    fs.mkdirSync(path.join(f.scoped, '.codex'), { recursive: true }); fs.symlinkSync(path.join(f.real, '.codex/auth.json'), path.join(f.scoped, '.codex/auth.json'));
  } });
  const info = fs.lstatSync(f.socket);
  assert.ok(info.isSocket()); assert.equal(info.mode & 0o777, 0o600);
  const page = await get(f.port, '/ai-accounts?embedded=1');
  assert.equal(page.status, 200, f.output);
  assert.equal(page.headers['content-type'], 'text/html; charset=utf-8');
  assert.equal(page.headers['cache-control'], 'no-store');
  assert.match(page.headers['content-security-policy'], /default-src 'none'; script-src 'self'.*frame-ancestors 'self'/);
  assert.match(page.text, /<script src="\/ai-accounts\/app\.js" defer>/);
  for (const file of ['app.js', 'style.css']) assert.equal((await get(f.port, `/ai-accounts/${file}`)).status, 200, file);
  assert.equal((await get(f.port, '/ai-accounts/index.html')).status, 404);
  // A name that is not loopback, an IP or configured: refused by proxy.ts before anything is forwarded.
  const refused = await get(f.port, '/ai-accounts', { headers: { host: 'attacker.example' } });
  assert.equal(refused.status, 403);
  // Pi Web >= 0.19 frames its page answers (proxy.ts, lib/frame-ancestors.ts). A refusal still gets that; the page
  // itself (above) keeps the page server's own, stricter policy, which a header set by proxy.ts would replace.
  assert.equal(refused.headers['content-security-policy'], "frame-ancestors 'self'");
  assert.equal(refused.headers['x-frame-options'], 'SAMEORIGIN');
  assert.equal(page.headers['x-frame-options'], undefined);
  assert.equal((await get(f.port, '/api/ai-accounts', { headers: { host: 'attacker.example' } })).status, 403);
  // No token: 403 from the page server. Cross-site: 403 from Pi Web.
  const bare = await get(f.port, '/api/ai-accounts');
  assert.equal(bare.status, 403); assert.deepEqual(JSON.parse(bare.text), { error: { code: 'UNTRUSTED_REQUEST' } });
  const token = await f.token();
  assert.equal((await get(f.port, '/api/ai-accounts', { headers: { 'x-ai-accounts-token': token, origin: 'http://attacker.example', 'sec-fetch-site': 'cross-site' } })).status, 403);
  assert.equal((await get(f.port, '/api/ai-accounts', { headers: { 'x-ai-accounts-token': token, 'sec-fetch-site': 'same-site' } })).status, 403);
  const status = await f.api();
  assert.equal(status.status, 200);
  assert.deepEqual(status.json.providers.map(p => [p.key, p.available]), [['claude', true], ['codex', true]]);
  assert.equal(status.json.providers.find(p => p.key === 'codex').active.email, 'y@example.test');
  // Codex device login: saved, made active, the user's own file untouched.
  const realBefore = fs.readFileSync(path.join(f.real, '.codex/auth.json'));
  assert.equal((await f.api({ action: 'login', provider: 'codex' })).status, 200);
  const waiting = await f.until(json => json.login?.phase === 'awaiting_device', 'device code');
  assert.equal(waiting.login.deviceCode, 'ABCD-12345');
  assert.equal(waiting.login.url, 'https://auth.openai.com/codex/device');
  fs.writeFileSync(path.join(f.control, 'approve-Z'), '');
  await f.until(json => json.login?.phase === 'done', 'Codex done');
  assert.deepEqual(fs.readFileSync(path.join(f.real, '.codex/auth.json')), realBefore, 'contain: the real home is not written');
  assert.equal(fs.lstatSync(path.join(f.scoped, '.codex/auth.json')).isSymbolicLink(), false);
  // Claude Code login with the code from the page.
  await f.until(json => !json.login || json.login.phase === 'done', 'idle');
  for (let i = 0; i < 50 && fs.readdirSync(f.logs).some(n => alive(JSON.parse(fs.readFileSync(path.join(f.logs, n), 'utf8')).pid)); i++) await sleep(100);
  assert.equal((await f.api({ action: 'login', provider: 'claude' })).status, 200);
  const claudeWaiting = await f.until(json => json.login?.phase === 'awaiting_code', 'Claude code');
  assert.match(claudeWaiting.login.url, /^https:\/\/claude\.ai\/oauth\/authorize/);
  assert.equal((await f.api({ action: 'code', code: 'GOOD-A#state' })).status, 200);
  await f.until(json => json.login?.phase === 'done', 'Claude done');
  const after = await f.api();
  const codex = after.json.providers.find(p => p.key === 'codex');
  assert.equal(after.json.providers.find(p => p.key === 'claude').active.email, 'a@example.test');
  assert.deepEqual(codex.accounts.map(a => a.email).sort(), ['y@example.test', 'z@example.test']);
  const y = codex.accounts.find(a => a.email === 'y@example.test');
  const switched = await f.api({ action: 'switch', provider: 'codex', id: y.id });
  assert.equal(switched.status, 200); assert.equal(switched.json.operation.ok, true);
  assert.equal(JSON.parse(fs.readFileSync(path.join(f.scoped, '.codex/auth.json'), 'utf8')).tokens.account_id, 'acct-Y');
  assert.deepEqual(fs.readFileSync(path.join(f.real, '.codex/auth.json')), realBefore);
});

test('stopping Pi Web stops the page server and a login in progress; the socket goes with it', async t => {
  const f = await piweb(t);
  assert.equal((await f.api({ action: 'login', provider: 'codex' })).status, 200);
  await f.until(json => json.login?.phase === 'awaiting_device', 'device code');
  const cli = JSON.parse(fs.readFileSync(path.join(f.logs, fs.readdirSync(f.logs).find(n => n.startsWith('codex-'))), 'utf8')).pid;
  assert.ok(alive(cli));
  // SIGTERM to the pi-web launcher only, as launchd or `kill` would send it (systemd signals the whole unit).
  process.kill(f.child.pid, 'SIGTERM');
  const exit = await Promise.race([f.exited, sleep(15_000).then(() => 'timeout')]);
  assert.notEqual(exit, 'timeout', 'Pi Web stopped');
  for (let i = 0; i < 50 && alive(cli); i++) await sleep(100);
  assert.equal(alive(cli), false, 'the login CLI (its own process group) was stopped with Pi Web');
  assert.equal(fs.existsSync(f.socket), false, 'the socket file was removed');
  // login.mjs: a login stopped at shutdown leaves its private folder (0700, inside the store) for the next start.
  const store = path.join(f.data, 'ai-accounts');
  assert.equal(fs.statSync(store).mode & 0o777, 0o700);
  assert.equal(fs.readdirSync(store).filter(n => n.startsWith('.login-')).length, 1);
  const { startNativeAccounts } = await import('../rootfs/lib/pi-ai-accounts/native.mjs');
  const next = await startNativeAccounts({ env: { PATH: process.env.PATH, PI_AGENT_HOME: f.home, PI_AGENT_DATA_DIR: f.data, PI_CODING_AGENT_DIR: f.data, HOME: f.scoped }, watchMs: 0 });
  assert.ok(next, 'the next start takes over the stale socket path');
  next.close();
  assert.equal(fs.readdirSync(store).some(n => n.startsWith('.login-')), false, 'and removes the folder of the stopped login');
});

test('with PI_WEB_PASSWORD: the page needs the Pi Web login, the API answers 401, and the CLIs never see the password', async t => {
  const password = 'web-password-secret';
  const f = await piweb(t, { env: { PI_WEB_PASSWORD: password } });
  const page = await get(f.port, '/ai-accounts?embedded=1');
  assert.equal(page.status, 307); assert.match(page.headers.location, /\/login\?next=%2Fai-accounts%3Fembedded%3D1$/);
  assert.equal((await get(f.port, '/ai-accounts/app.js')).status, 307);
  const api = await get(f.port, '/api/ai-accounts');
  assert.equal(api.status, 401); assert.match(api.headers['www-authenticate'], /^Basic/);
  // Signed in to Pi Web (its own session cookie, from its login API).
  const signIn = await get(f.port, '/api/web-auth', { method: 'POST', headers: { 'content-type': 'application/json', origin: `http://127.0.0.1:${f.port}`, 'sec-fetch-site': 'same-origin' }, body: JSON.stringify({ password }) });
  assert.equal(signIn.status < 300, true, signIn.text);
  const cookie = String(signIn.headers['set-cookie']).split(';')[0];
  assert.equal((await get(f.port, '/ai-accounts?embedded=1', { headers: { cookie } })).status, 200);
  assert.equal((await f.api(undefined, { cookie })).status, 200);
  assert.equal((await f.api({ action: 'login', provider: 'claude' }, { cookie })).status, 200);
  await f.until(json => json.login?.phase === 'awaiting_code', 'Claude code', { cookie });
  await f.api({ action: 'cancel' }, { cookie });
  const run = JSON.parse(fs.readFileSync(path.join(f.logs, fs.readdirSync(f.logs).find(n => n.startsWith('claude-'))), 'utf8'));
  assert.equal(run.webPassword, null, 'PI_WEB_PASSWORD is not passed to a login');
  assert.ok(!f.output.includes(password), 'nor printed');
});

test('PI_AI_ACCOUNTS_ENABLED=false: the tab shows the fixed notice', async t => {
  const f = await piweb(t, { env: { PI_AI_ACCOUNTS_ENABLED: 'false' } });
  const page = await get(f.port, '/ai-accounts?embedded=1');
  assert.equal(page.status, 200); assert.match(page.text, /這個環境沒有開啟「AI 帳號」頁面/);
  const api = await get(f.port, '/api/ai-accounts');
  assert.equal(api.status, 404); assert.deepEqual(JSON.parse(api.text), { error: { code: 'AI_ACCOUNTS_DISABLED' } });
});

test('when the page server cannot start, Pi Web still serves and the tab says the page is unavailable', async t => {
  const f = await piweb(t, { env: { __noSocketWait: '1' }, prepare: f => fs.rmSync(path.join(f.home, 'lib/pi-ai-accounts/native.mjs')) });
  assert.equal((await get(f.port, '/login')).status, 307, 'Pi Web answers (no password: /login sends you home)');
  assert.equal((await get(f.port, '/')).status, 200);
  const page = await get(f.port, '/ai-accounts');
  assert.equal(page.status, 503); assert.deepEqual(JSON.parse(page.text), { error: { code: 'AI_ACCOUNTS_UNAVAILABLE' } });
  assert.match(f.output, /AI accounts: page unavailable \((ERR_MODULE_NOT_FOUND|unknown)\); Pi Web remains available\./);
});
