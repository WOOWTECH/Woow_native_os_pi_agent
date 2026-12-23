// What a launch of the managed agy does before agy starts: rootfs/bin/agy and pi-agent-agy-session.mjs, with a
// stand-in for the shared runtime (its own tests cover what it writes) and for agy.
import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
// The stand-ins write down, in order, what they were asked for. agy notes itself when it starts.
// With AGY_LINGER_MS it stays that long after printing, as a real agy does while it works: whatever the launch left
// running in the background then has time to note its own first steps before the launch is over.
const AGY = '#!/bin/sh\necho "0 agy $*" >> "$LOG"\n[ -z "${ENV_LOG:-}" ] || env > "$ENV_LOG"\nprintf "AGY RAN %s\\n" "$*"\n' +
  '[ -z "${AGY_LINGER_MS:-}" ] || sleep "$(awk -v ms="$AGY_LINGER_MS" \'BEGIN { print ms / 1000 }\')"\n';
// Every call of the shared runtime notes itself. BUSY_AT is busy until BUSY_MS after the first one (or several with a
// time each); loading the SDK takes SLOW_MS, fails with FAIL, and is noisy, as it is when it runs npm. At the step MEDDLE_AT somebody else empties
// the settings file MEDDLE; the steps of the second process are called "... behind" there.
const RUNTIME = `import fs from 'node:fs';
import { execFileSync } from 'node:child_process';
const { LOG, BUSY_MS = '0', BUSY_AT = 'syncAntigravity', MEDDLE, MEDDLE_AT } = process.env;
const step = (name, detail, result) => {
  const first = fs.existsSync(LOG) ? Number(fs.readFileSync(LOG, 'utf8').split(' ')[0]) : Date.now();
  fs.appendFileSync(LOG, Date.now() + ' ' + name + ' ' + detail + '\\n');
  if (name + (process.env.PI_AGENT_AGY_SHARING ? ' behind' : '') === MEDDLE_AT) fs.writeFileSync(MEDDLE, '');
  const at = BUSY_AT.split(',').indexOf(name);
  return at >= 0 && Date.now() - first < Number(BUSY_MS.split(',')[at]) ? { busy: true } : result;
};
`;

function install(t) {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'agy-helper-')));
  t.after(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }));
  const pa = path.join(root, 'pi agent'), home = path.join(root, 'home'), log = path.join(root, 'log'), shims = path.join(root, 'shims');
  const release = path.join(pa, 'clis/antigravity/v1'), runtime = path.join(pa, 'shared-runtime/src');
  for (const dir of [path.join(pa, 'bin'), path.join(pa, 'node/bin'), release, runtime, home, shims]) fs.mkdirSync(dir, { recursive: true });
  for (const file of ['agy', 'pi-agent-agy-session.mjs']) fs.copyFileSync(path.join(repo, 'rootfs/bin', file), path.join(pa, 'bin', file));
  fs.chmodSync(path.join(pa, 'bin/agy'), 0o755);
  fs.symlinkSync(process.execPath, path.join(pa, 'node/bin/node'));
  fs.writeFileSync(path.join(release, 'agy'), AGY, { mode: 0o755 });
  fs.writeFileSync(path.join(release, 'sha256'), crypto.createHash('sha256').update(AGY).digest('hex') + '\n');
  fs.symlinkSync('v1', path.join(pa, 'clis/antigravity/current'));
  fs.writeFileSync(path.join(runtime, 'distribution.mjs'), RUNTIME + `
process.emitWarning('SQLite is an experimental feature', 'ExperimentalWarning');
export const seedDistribution = async () => step('seedDistribution', '-', { status: process.env.PACKAGE ?? 'enabled' });\n`);
  fs.writeFileSync(path.join(runtime, 'pi.mjs'), RUNTIME + `
export const sdk = async () => {
  console.log('added 1 package');
  if (process.env.FAIL) throw Error(process.env.FAIL);
  const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
  await pause(Number(process.env.SLOW_MS ?? 0));
  if (process.env.NOISE) { process.stderr.write(process.env.NOISE + '\\n'); await pause(100); }
  const group = execFileSync('ps', ['-o', 'pgid=', '-p', String(process.pid)], { encoding: 'utf8' }).trim();
  step('sdk', 'offline=' + process.env.PI_OFFLINE + ' cwd=' + process.cwd() + (group === String(process.pid) ? ' detached' : ''));
};\n`);
  fs.writeFileSync(path.join(runtime, 'antigravity.mjs'), RUNTIME + `
export const syncAntigravity = async ({ geminiDir, remove }) => step('syncAntigravity', geminiDir + (remove ? ' remove' : ''),
  { conflicts: process.env.CONFLICT ? [{}] : [] });\n`);
  const calls = () => fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').map(line => line.split(' ').slice(1).join(' ')) : [];
  // Starts agy and returns when the launch is over; what it left running in the background may still be at work.
  // Its stderr is read, or without a reader (`gone`), or redirected by a shell (`2>...`).
  const start = async (args, env = {}, stderr = 'read') => {
    fs.rmSync(log, { force: true });
    const began = Date.now(), redirect = stderr.startsWith('2>') ? stderr : '';
    const child = spawn('/bin/bash', ['-c', `exec "$0" "$@" ${redirect}`, path.join(pa, 'bin/agy'), ...args], { stdio: ['ignore', 'pipe', 'pipe'],
      cwd: root, env: { PATH: `${shims}:/usr/bin:/bin`, HOME: home, LOG: log, ...env } });
    const out = { stdout: '', stderr: '' };
    child.stdout.on('data', chunk => { out.stdout += chunk; });
    if (stderr === 'gone') child.stderr.destroy(); else child.stderr.on('data', chunk => { out.stderr += chunk; });
    const timer = setTimeout(() => child.kill('SIGKILL'), 40_000);
    const [status, signal] = await new Promise((resolve, reject) => { child.on('error', reject); child.on('close', (...end) => resolve(end)); });
    clearTimeout(timer);
    assert.equal(signal, null, 'the launch ended in time');
    return { status, stdout: out.stdout, stderr: out.stderr.split('\n').filter(Boolean), calls: calls(), ms: Date.now() - began };
  };
  const launch = async (args, env, stderr) => {
    const run = await start(args, env, stderr);
    assert.equal(run.status, 0, run.stderr.join('\n'));
    assert.equal(run.stdout, `AGY RAN ${args.join(' ')}\n`, `agy starts whatever happened before, and nothing else writes to its stdout (stderr: ${stderr ?? 'read'})`);
    return run;
  };
  return { root, pa, home, shims, release, calls, start, launch };
}

function write(file, text) { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, text); return file; }
const settings = home => path.join(home, '.gemini/config/mcp_config.json');
const alreadyShared = home => write(settings(home), JSON.stringify({ mcpServers: { pi_shared_runtime: { command: 'node' } } }));
async function until(condition, what) {
  for (let i = 0; i < 400; i++) { if (condition()) return; await new Promise(resolve => setTimeout(resolve, 50)); }
  assert.fail(`did not happen: ${what}`);
}

// The private settings folder Omnigent makes for one conversation, with its own MCP entry in it.
function conversation(home) {
  const bridge = path.join(home, '.omnigent/antigravity-native', 'a'.repeat(32)), gemini = path.join(bridge, 'agy-home/.gemini');
  write(path.join(bridge, 'bridge.json'), '{}');
  write(path.join(gemini, 'config/mcp_config.json'), JSON.stringify({ mcpServers: { omnigent: { command: '/usr/bin/python3',
    args: ['-I', '-m', 'omnigent.harnesses.claude_native.bridge', 'serve-mcp', '--bridge-dir', bridge], env: { HOME: home } } } }));
  return gemini;
}
const SDK = 'sdk offline=1 cwd=/ detached'; // Ctrl-C in agy's terminal does not reach it

test('where nothing is shared yet, agy starts once the global settings are done, and nothing of that is printed', async t => {
  const { home, launch } = install(t);
  const { calls, stderr } = await launch(['-p', 'hello']);
  assert.deepEqual(calls, ['seedDistribution -', 'seedDistribution -', SDK, `syncAntigravity ${home}/.gemini`, 'agy -p hello']);
  assert.deepEqual(stderr, [], 'no Node warning about its own experimental features either');
  assert.equal(fs.readFileSync(settings(home), 'utf8'), '{}\n', 'agy finds a settings file, so it does not leave an empty one');
  assert.equal(fs.statSync(settings(home)).mode & 0o777, 0o600);
});

test('only a launch that starts a conversation shares anything', async t => {
  const { launch } = install(t);
  const questions = [['--version'], ['-v'], ['-V'], ['--help'], ['-h'], ['--version', '--help']];
  const commands = ['agent', 'agents', 'changelog', 'conversations', 'help', 'install', 'mcp', 'mic-serve', 'models', 'plugin', 'plugins', 'update', 'usage'];
  for (const args of [...questions, ...commands.map(command => [command]), ['models', '--json'], ['mcp', 'list']]) {
    assert.deepEqual((await launch(args)).calls, [`agy ${args.join(' ')}`]);
  }
  for (const args of [[], ['acp'], ['remote-control', 'start'], ['-c'], ['-p', 'models'], ['fix the models'], ['--model', 'x', '--version']]) {
    assert.equal((await launch(args)).calls.filter(call => call.startsWith('syncAntigravity')).length, 1, args.join(' '));
  }
});

test('where they are shared already, agy does not wait for the refresh, and never sees its output', async t => {
  const { home, launch, calls } = install(t);
  alreadyShared(home);
  // The refresh in the background shares the log with agy, so its first step (seedDistribution) may be noted after agy's
  // line and before the launch is over: what counts is that agy came before the slow steps, the SDK and the sync of the
  // settings. AGY_LINGER_MS makes that interleaving certain (an assertion on the last entry failed there every time, and
  // once in the 0.2.22 acceptance harness on a loaded host).
  for (const env of [{ SLOW_MS: '2000' }, { SLOW_MS: '2000', CONFLICT: '1' }, { SLOW_MS: '2000', AGY_LINGER_MS: '300' }]) {
    const run = await launch(['acp'], env);
    assert.deepEqual(run.stderr, []);
    const at = run.calls.indexOf('agy acp');
    assert.ok(at >= 0, 'agy started: ' + JSON.stringify(run.calls));
    assert.ok(!run.calls.slice(0, at).some(call => call === SDK || call.startsWith('syncAntigravity')),
      'agy was there first: ' + JSON.stringify(run.calls));
    await until(() => calls().at(-1) === `syncAntigravity ${home}/.gemini`, 'the refresh in the background');
  }
  const broken = await launch(['acp'], { FAIL: 'no SDK' });
  assert.deepEqual(broken.stderr, []);
  // agy may be writing its settings file by now, so the second process does not repair it: the next launch does.
  const config = settings(home);
  const during = await launch(['acp'], { SLOW_MS: '1000', MEDDLE: config, MEDDLE_AT: 'seedDistribution behind' });
  assert.deepEqual(during.stderr, []);
  await until(() => calls().at(-1) === `syncAntigravity ${home}/.gemini`, 'the refresh in the background');
  assert.equal(fs.readFileSync(config, 'utf8'), '');
});

test('what runs behind agy ends by itself', async t => {
  const { home, pa, launch } = install(t);
  alreadyShared(home);
  const helper = path.join(pa, 'bin/pi-agent-agy-session.mjs'), source = fs.readFileSync(helper, 'utf8');
  fs.writeFileSync(helper, source.replace('120_000', '2_000')); // two seconds instead of two minutes
  assert.notEqual(fs.readFileSync(helper, 'utf8'), source);
  await launch(['acp'], { SLOW_MS: '3600000' });
  const left = () => spawnSync('pgrep', ['-f', helper]).status === 0;
  assert.ok(left(), 'it is still at work when agy has started');
  await until(() => !left(), 'its end');
});

test('where they are not, agy waits a moment, says so and starts; the rest is done behind it', async t => {
  const { home, launch, calls } = install(t);
  // What the second process says after that has no reader any more. It does not end it.
  for (const env of [{ SLOW_MS: '5000', NOISE: 'npm warn' }, { BUSY_MS: '5000' }]) {
    const { stderr, ms, calls: before } = await launch(['acp'], env);
    assert.equal(stderr.length, 1, stderr.join('\n'));
    assert.match(stderr[0], /^pi-agent: Pi's skills and MCP servers are still being prepared; agy should have them the next time it starts$/);
    assert.ok(ms >= 3000 && ms < 5000, `${ms} ms`);
    assert.equal(before.at(-1), 'agy acp');
    const tries = calls().length;
    await until(() => calls().length > tries && calls().at(-1) === `syncAntigravity ${home}/.gemini`, 'the rest in the background');
    if (env.BUSY_MS) await until(() => Number(fs.readFileSync(path.join(path.dirname(home), 'log'), 'utf8').trim().split('\n').at(-1).split(' ')[0]) -
      Number(fs.readFileSync(path.join(path.dirname(home), 'log'), 'utf8').split(' ')[0]) >= 5000, 'it kept trying until the lock was free');
  }
  // The 3 seconds are for other launches and for the second process together.
  const both = await launch(['acp'], { BUSY_AT: 'seedDistribution', BUSY_MS: '2750', SLOW_MS: '6000' });
  assert.equal(both.stderr.length, 1, both.stderr.join('\n'));
  assert.ok(both.ms >= 2750 && both.ms < 5500, `${both.ms} ms`);
});

test('what goes wrong is said in one line before agy starts, and agy starts', async t => {
  const { home, launch } = install(t);
  const unavailable = 'pi-agent: Antigravity session sharing unavailable; starting with existing settings';
  const failed = await launch(['chat'], { FAIL: 'Pi SDK unavailable' });
  assert.deepEqual(failed.stderr, ['pi-agent: Pi SDK unavailable', unavailable]);
  const conflict = await launch(['chat'], { CONFLICT: '1' });
  assert.deepEqual(conflict.stderr, ['pi-agent: Antigravity shared state has conflicts; existing items preserved']);
  // Nobody may be there to read it: a closed stderr, a full one, one whose reader has gone.
  fs.renameSync(path.join(home, '.gemini'), path.join(home, 'elsewhere'));
  fs.symlinkSync('elsewhere', path.join(home, '.gemini'));
  assert.equal((await launch(['chat'])).stderr.at(-1), unavailable);
  for (const stderr of ['gone', '2>&-', ...(fs.existsSync('/dev/full') ? ['2>/dev/full'] : [])]) {
    assert.equal((await launch(['chat'], {}, stderr)).calls.at(-1), 'agy chat', stderr);
  }
});

test('sharing switched off is taken back before agy starts, without loading the SDK', async t => {
  const { home, launch } = install(t);
  await launch(['chat'], { PI_SHARED_AGY: '0' });
  assert.deepEqual(fs.readdirSync(home), [], 'nothing is made for it');
  alreadyShared(home);
  const gone = ['seedDistribution -', `syncAntigravity ${home}/.gemini remove`, 'agy chat'];
  assert.deepEqual((await launch(['chat'], { PI_SHARED_AGY: '0' })).calls, gone);
  assert.deepEqual((await launch(['chat'], { PACKAGE: 'disabled' })).calls, gone);
  const busy = await launch(['chat'], { PI_SHARED_AGY: '0', BUSY_MS: '1000' });
  assert.deepEqual([busy.stderr, busy.calls.slice(-2)], [[], gone.slice(-2)], 'it waits for another launch that is just writing');
  const stuck = await launch(['chat'], { PI_SHARED_AGY: '0', BUSY_MS: '60000' });
  assert.match(stuck.stderr[0], /^pi-agent: another launch is updating the shared skills and MCP/);
  assert.ok(stuck.ms < 6000, `${stuck.ms} ms`);
});

test('settings that cannot be updated are named in one line, without a stack trace, and are left alone', async t => {
  const { root, home, launch } = install(t);
  const config = settings(home), withByteOrderMark = String.fromCharCode(0xfeff) + '{}\n';
  const notJson = ['// mine\n{}\n', '{"mcpServers": {},}\n', withByteOrderMark], notServers = ['{"mcpServers": null}\n', '{"mcpServers": []}', '[]', 'null', '3'];
  for (const text of [...notJson, ...notServers]) {
    write(config, text);
    const { stderr, calls } = await launch(['chat']);
    assert.equal(stderr.length, 2, stderr.join('\n'));
    assert.ok(stderr[0].startsWith(`pi-agent: ${config} ${notJson.includes(text) ? 'is not plain JSON' : 'has no usable "mcpServers" object'}`), stderr[0]);
    assert.equal(stderr[1], 'pi-agent: Antigravity session sharing unavailable; starting with existing settings');
    assert.deepEqual(calls, ['seedDistribution -', 'agy chat']);
    // Switching the sharing off still takes the skill links back; the shared runtime leaves such a file alone itself.
    const off = await launch(['chat'], { PI_SHARED_AGY: '0' });
    assert.deepEqual([off.stderr, off.calls], [[], ['seedDistribution -', `syncAntigravity ${home}/.gemini remove`, 'agy chat']]);
    assert.equal(fs.readFileSync(config, 'utf8'), text);
  }
  fs.rmSync(path.join(home, '.gemini'), { recursive: true });
  fs.mkdirSync(path.join(root, 'dotfiles'));
  fs.symlinkSync(path.join(root, 'dotfiles'), path.join(home, '.gemini'));
  const linked = await launch(['chat']);
  assert.equal(linked.stderr.length, 2, linked.stderr.join('\n'));
  assert.match(linked.stderr[0], /^pi-agent: .*\/\.gemini is a link or not yours/);
  assert.deepEqual(fs.readdirSync(path.join(root, 'dotfiles')), []);
});

test('an empty settings file, which agy itself leaves behind, does not switch the sharing off', async t => {
  const { home, launch } = install(t);
  for (const text of ['', ' \n']) {
    const config = write(settings(home), text);
    assert.deepEqual((await launch(['chat'], { PI_SHARED_AGY: '0' })).stderr, []);
    assert.equal(fs.readFileSync(config, 'utf8'), text, 'switched off, nothing is written');
    const { stderr, calls } = await launch(['chat']);
    assert.deepEqual([stderr, calls.at(-2)], [[], `syncAntigravity ${home}/.gemini`]);
    assert.deepEqual(JSON.parse(fs.readFileSync(config, 'utf8')), {});
  }
});

test('an Omnigent conversation waits for its own copy, also behind other launches; it does not wait for ever', async t => {
  const { root, pa, home, launch } = install(t);
  const gemini = conversation(home), args = [`--gemini_dir=${gemini}`, '--model', 'x'], done = [`syncAntigravity ${home}/.gemini`, `syncAntigravity ${gemini}`];
  alreadyShared(home); // its own folder still needs them
  const alone = await launch(args);
  assert.deepEqual([alone.stderr, alone.calls.slice(0, -1)], [[], ['seedDistribution -', `sdk offline=1 cwd=${root}`, ...done]],
    'the SDK is loaded before the lock is taken, so that other launches do not wait for that');
  const behind = await launch(args, { BUSY_MS: '1500', BUSY_AT: 'seedDistribution' });
  assert.deepEqual([behind.stderr, behind.calls.slice(-3, -1)], [[], done]);
  // A slow machine does not eat up the time for the lock.
  const slow = await launch(args, { SLOW_MS: '3000', BUSY_MS: '11500' });
  assert.deepEqual([slow.stderr, slow.calls.slice(-3, -1)], [[], done]);
  const stuck = await launch(args, { BUSY_MS: '600000' });
  assert.equal(stuck.stderr.length, 2, stuck.stderr.join('\n'));
  assert.match(stuck.stderr[0], /^pi-agent: another launch is updating the shared skills and MCP/);
  assert.ok(stuck.ms > 9000 && stuck.ms < 20000, `${stuck.ms} ms`);
  assert.ok(!stuck.calls.includes(`syncAntigravity ${gemini}`));
  // Omnigent, or agy, wrote the folder's settings in the meantime: they are left as they are.
  const meddled = await launch(args, { MEDDLE: path.join(gemini, 'config/mcp_config.json'), MEDDLE_AT: 'sdk' });
  assert.match(meddled.stderr[0], /^pi-agent: the conversation's settings changed while they were being prepared/);
  assert.ok(!meddled.calls.includes(`syncAntigravity ${gemini}`));
  // It has its 10 seconds, here 2, at every step: many conversations may start at the same time.
  conversation(home);
  const helper = path.join(pa, 'bin/pi-agent-agy-session.mjs'), source = fs.readFileSync(helper, 'utf8');
  fs.writeFileSync(helper, source.replace('patience = 10_000', 'patience = 2_000'));
  assert.notEqual(fs.readFileSync(helper, 'utf8'), source);
  const twice = await launch(args, { BUSY_AT: 'seedDistribution,syncAntigravity', BUSY_MS: '1200,2700' });
  assert.deepEqual([twice.stderr, twice.calls.slice(-3, -1)], [[], done]);
});

test('a folder that Omnigent did not make for a conversation is not touched, and neither is anything else', async t => {
  const { root, home, launch } = install(t);
  const name = 'a'.repeat(32), bridges = path.join(home, '.omnigent/antigravity-native'), bridge = path.join(bridges, name);
  const gemini = path.join(bridge, 'agy-home/.gemini'), config = path.join(gemini, 'config/mcp_config.json'), elsewhere = path.join(root, 'elsewhere');
  const relay = change => () => { const all = JSON.parse(fs.readFileSync(config, 'utf8')); change(all.mcpServers); write(config, JSON.stringify(all)); };
  const argument = (at, value) => relay(servers => { servers.omnigent.args[at] = value; });
  const linked = file => () => { fs.renameSync(file, elsewhere); fs.symlinkSync(elsewhere, file); };
  const copied = (from, to, dir) => () => { fs.cpSync(from, elsewhere, { recursive: true }); fs.renameSync(elsewhere, to); return [`--gemini_dir=${dir}`]; };
  const renamed = other => () => { // with its relay: only the name is wrong
    argument(5, path.join(bridges, other))();
    fs.renameSync(bridge, path.join(bridges, other));
    return [`--gemini_dir=${path.join(bridges, other, 'agy-home/.gemini')}`];
  };
  const cases = {
    'another folder': () => { fs.mkdirSync(elsewhere); return [`--gemini_dir=${elsewhere}`]; },
    'a relative path': () => [`--gemini_dir=${path.relative(root, gemini)}`],
    'a path with a detour': () => [`--gemini_dir=${bridges}/./${name}/agy-home/.gemini`],
    'two folders': () => [`--gemini_dir=${gemini}`, `--gemini_dir=${gemini}`],
    'the folder as an argument of its own': () => ['--gemini_dir', gemini],
    'a name that is too short': renamed(name.slice(1)),
    'a name that is not hexadecimal': renamed('x'.repeat(32)),
    'a copy under another name': copied(path.join(bridge, 'agy-home'), path.join(bridge, 'other'), `${bridge}/other/.gemini`),
    'a copy next to it': copied(gemini, path.join(bridge, 'agy-home/other'), `${bridge}/agy-home/other`),
    'a copy inside it': copied(gemini, path.join(gemini, 'deeper'), `${gemini}/deeper`),
    'a folder of all conversations that is a link': linked(bridges),
    'a folder of the conversation that is a link': linked(bridge),
    'a HOME for agy that is a link': linked(path.join(bridge, 'agy-home')),
    'a folder that is a link': linked(gemini),
    'a settings folder that is a link': linked(path.join(gemini, 'config')),
    'a settings file that is a link': linked(config),
    'a settings file with a second name': () => { fs.linkSync(config, elsewhere); },
    'settings that are not JSON': () => { write(config, '{,}'); },
    'no bridge.json': () => { fs.rmSync(path.join(bridge, 'bridge.json')); },
    'a bridge.json that is a link': linked(path.join(bridge, 'bridge.json')),
    'no relay': relay(servers => { delete servers.omnigent; }),
    'a relay without arguments': relay(servers => { delete servers.omnigent.args; }),
    'a relay with one argument more': relay(servers => { servers.omnigent.args.push('--verbose'); }),
    'a relay with another option': argument(0, '-B'),
    'a relay that runs a script': argument(1, '-c'),
    'a relay that runs another module': argument(2, 'omnigent.other'),
    'a relay with another command': argument(3, 'serve'),
    'a relay with another argument name': argument(4, '--dir'),
    'a relay of another conversation': argument(5, path.join(bridges, 'b'.repeat(32))),
    'a relay for another HOME': relay(servers => { servers.omnigent.env.HOME = root; }),
    'a relay without HOME': relay(servers => { delete servers.omnigent.env; }),
    'a relay without a command': relay(servers => { delete servers.omnigent.command; }),
    'a relay that is searched on PATH': relay(servers => { servers.omnigent.command = 'python3'; }),
  };
  for (const [what, damage] of [['nothing wrong', () => {}], ...Object.entries(cases)]) {
    for (const leftover of [path.join(home, '.omnigent'), path.join(home, '.gemini'), elsewhere]) fs.rmSync(leftover, { recursive: true, force: true });
    conversation(home);
    const args = damage() ?? [`--gemini_dir=${gemini}`], { stderr, calls } = await launch(args);
    if (what === 'nothing wrong') assert.equal(calls.at(-2), `syncAntigravity ${gemini}`);
    else assert.deepEqual([stderr, calls, fs.existsSync(path.join(home, '.gemini'))], [[], [`agy ${args.join(' ')}`], false], what);
  }
});

test('agy gets the environment of its caller, not that of the sharing', async t => {
  const { root, launch } = install(t);
  await launch(['chat'], { ENV_LOG: path.join(root, 'env') });
  const names = fs.readFileSync(path.join(root, 'env'), 'utf8').split('\n').map(line => line.split('=')[0]);
  assert.deepEqual(names.filter(name => /^(PI_|AGY_)/.test(name)).sort(), ['AGY_CLI_DISABLE_AUTO_UPDATE', 'PI_AGENT_HOME']);
});

test('the pinned file is read again only when it may have changed, and a changed one never starts', async t => {
  const { root, pa, shims, release, start, launch } = install(t);
  const bin = path.join(release, 'agy'), seen = path.join(pa, 'clis/antigravity/verified'), hashed = path.join(root, 'hashed');
  fs.writeFileSync(path.join(shims, 'sha256sum'), `#!/bin/sh\necho x >> '${hashed}'\nexec shasum -a 256 "$@"\n`, { mode: 0o755 });
  const reads = async (run = launch) => {
    fs.rmSync(hashed, { force: true });
    const { status, stderr } = await run(['--version']);
    const refused = status !== 0 && stderr.join().includes('managed agy changed') && !fs.existsSync(path.join(root, 'ran'));
    return [fs.existsSync(hashed) ? fs.readFileSync(hashed, 'utf8').length / 2 : 0, refused ? 'refused' : status];
  };
  const settle = () => new Promise(resolve => setTimeout(resolve, 3100));
  // A file changed this very second could change again without the file system showing it.
  assert.deepEqual(await reads(), [1, 0]);
  assert.ok(!fs.existsSync(seen));
  await settle();
  assert.deepEqual([await reads(), await reads(), await reads()], [[1, 0], [0, 0], [0, 0]]);
  // Same size, same modification time, in place.
  const { atime, mtime } = fs.statSync(bin);
  const patch = text => { fs.writeFileSync(bin, text); fs.utimesSync(bin, atime, mtime); };
  patch(AGY.replace('AGY RAN', 'AGY BAD'));
  assert.deepEqual([await reads(start), await reads(start)], [[1, 'refused'], [1, 'refused']]);
  patch(AGY); await settle();
  assert.deepEqual([await reads(), await reads()], [[1, 0], [0, 0]]);
  // Another file in its place, the way agy updates itself.
  fs.writeFileSync(`${bin}.new`, AGY.replace('AGY RAN', 'AGY BAD'), { mode: 0o755 });
  fs.utimesSync(`${bin}.new`, atime, mtime); fs.renameSync(`${bin}.new`, bin);
  assert.deepEqual(await reads(start), [1, 'refused']);
  fs.writeFileSync(bin, AGY); await settle();
  assert.deepEqual([await reads(), await reads()], [[1, 0], [0, 0]]);
  // The same file does not pass for another pin, and a note that says anything else counts for nothing.
  const sum = fs.readFileSync(path.join(release, 'sha256'), 'utf8');
  fs.writeFileSync(path.join(release, 'sha256'), '0'.repeat(64) + '\n');
  assert.deepEqual(await reads(start), [1, 'refused']);
  fs.writeFileSync(path.join(release, 'sha256'), sum);
  for (const note of ['', sum, 'x y z\n']) { fs.writeFileSync(seen, note); assert.deepEqual([await reads(), await reads()], [[1, 0], [0, 0]], note); }
  // Where the note cannot be written, the file is read every time, and nothing is said about it.
  if (process.getuid() !== 0) {
    fs.rmSync(seen); fs.chmodSync(path.dirname(seen), 0o555);
    try { for (let i = 0; i < 2; i++) assert.deepEqual([await reads(), (await launch(['--version'])).stderr], [[1, 0], []]); }
    finally { fs.chmodSync(path.dirname(seen), 0o755); }
  }
  fs.rmSync(seen, { force: true });
  fs.writeFileSync(path.join(shims, 'mv'), '#!/bin/sh\nexit 1\n', { mode: 0o755 });
  assert.deepEqual([await reads(), await reads()], [[1, 0], [1, 0]]);
  fs.rmSync(path.join(shims, 'mv'));
  assert.deepEqual(fs.readdirSync(path.dirname(seen)).filter(name => !['current', 'v1', 'verified'].includes(name)), [], 'no temporary file is left');
  // The same where `stat` gives no usable answer.
  for (const stat of ['exit 1', 'echo "  File: agy"']) {
    fs.writeFileSync(path.join(shims, 'stat'), `#!/bin/sh\n${stat}\n`, { mode: 0o755 });
    assert.deepEqual([await reads(), await reads()], [[1, 0], [1, 0]], stat);
  }
});
