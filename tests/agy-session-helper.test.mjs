// What a launch of the managed agy does before agy starts: rootfs/bin/agy and pi-agent-agy-session.mjs, with a
// stand-in for the shared runtime (its own tests cover what it writes) and for agy.
import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const AGY = '#!/bin/sh\nprintf "AGY RAN %s\\n" "$*"\n';
// Both calls of the shared runtime note themselves; each is busy until BUSY_MS after the first one.
const RUNTIME = `import fs from 'node:fs';
const { LOG, BUSY_MS = '0', BUSY_AT = 'syncAntigravity' } = process.env;
const step = (name, detail, result) => {
  const first = fs.existsSync(LOG) ? Number(fs.readFileSync(LOG, 'utf8').split(' ')[0]) : Date.now();
  fs.appendFileSync(LOG, Date.now() + ' ' + name + ' ' + detail + '\\n');
  return name === BUSY_AT && Date.now() - first < Number(BUSY_MS) ? { busy: true } : result;
};
`;

function install(t) {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'agy-helper-')));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const pa = path.join(root, 'pi agent'), home = path.join(root, 'home'), log = path.join(root, 'log');
  const release = path.join(pa, 'clis/antigravity/v1'), runtime = path.join(pa, 'shared-runtime/src');
  for (const dir of [path.join(pa, 'bin'), path.join(pa, 'node/bin'), release, runtime, home]) fs.mkdirSync(dir, { recursive: true });
  for (const file of ['agy', 'pi-agent-agy-session.mjs']) fs.copyFileSync(path.join(repo, 'rootfs/bin', file), path.join(pa, 'bin', file));
  fs.chmodSync(path.join(pa, 'bin/agy'), 0o755);
  fs.symlinkSync(process.execPath, path.join(pa, 'node/bin/node'));
  fs.writeFileSync(path.join(release, 'agy'), AGY, { mode: 0o755 });
  fs.writeFileSync(path.join(release, 'sha256'), crypto.createHash('sha256').update(AGY).digest('hex') + '\n');
  fs.symlinkSync('v1', path.join(pa, 'clis/antigravity/current'));
  fs.writeFileSync(path.join(runtime, 'distribution.mjs'), RUNTIME + `
process.emitWarning('SQLite is an experimental feature', 'ExperimentalWarning');
export const seedDistribution = async () => step('seedDistribution', '-', { status: 'enabled' });\n`);
  fs.writeFileSync(path.join(runtime, 'antigravity.mjs'), RUNTIME + `
export const syncAntigravity = async ({ geminiDir, remove }) => step('syncAntigravity', geminiDir + (remove ? ' remove' : ''), { conflicts: [] });\n`);
  const launch = (args, env = {}) => {
    fs.rmSync(log, { force: true });
    const began = Date.now();
    const run = spawnSync(path.join(pa, 'bin/agy'), args, { encoding: 'utf8', timeout: 30_000, killSignal: 'SIGKILL',
      env: { PATH: '/usr/bin:/bin', HOME: home, LOG: log, ...env } });
    assert.equal(run.error, undefined, 'agy was started in time');
    const calls = fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').map(line => line.split(' ').slice(1).join(' ')) : [];
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, `AGY RAN ${args.join(' ')}\n`, 'agy starts whatever happened before, and nothing else writes to stdout');
    return { stderr: run.stderr.split('\n').filter(Boolean), calls, ms: Date.now() - began };
  };
  return { root, home, launch };
}

function write(file, text) { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, text); return file; }

// The private settings folder Omnigent makes for one conversation, with its own MCP entry in it.
function conversation(home) {
  const bridge = path.join(home, '.omnigent/antigravity-native', 'a'.repeat(32)), gemini = path.join(bridge, 'agy-home/.gemini');
  write(path.join(bridge, 'bridge.json'), '{}');
  write(path.join(gemini, 'config/mcp_config.json'), JSON.stringify({ mcpServers: { omnigent: { command: '/usr/bin/python3',
    args: ['-I', '-m', 'omnigent.harnesses.claude_native.bridge', 'serve-mcp', '--bridge-dir', bridge], env: { HOME: home } } } }));
  return gemini;
}

test('a normal launch updates the global settings, quietly; asking for the version or help does not', t => {
  const { home, launch } = install(t);
  const normal = launch(['-p', 'hello']);
  assert.deepEqual(normal.calls, ['seedDistribution -', `syncAntigravity ${home}/.gemini`]);
  assert.deepEqual(normal.stderr, [], 'no Node warning about its own experimental features');
  for (const probe of ['--version', '--help']) assert.deepEqual(launch([probe]).calls, []);
});

test('settings that cannot be updated are named in one line, without a stack trace, and are left alone', t => {
  const { root, home, launch } = install(t);
  const config = path.join(home, '.gemini/config/mcp_config.json');
  const withByteOrderMark = String.fromCharCode(0xfeff) + '{}\n';
  for (const text of ['// mine\n{}\n', '{"mcpServers": {},}\n', withByteOrderMark]) {
    write(config, text);
    const { stderr, calls } = launch(['chat']);
    assert.equal(stderr.length, 2, stderr.join('\n'));
    assert.ok(stderr[0].startsWith(`pi-agent: ${config} is not plain JSON`), stderr[0]);
    assert.equal(stderr[1], 'pi-agent: Antigravity session sharing unavailable; starting with existing settings');
    assert.deepEqual(calls, ['seedDistribution -']);
    // Switching the sharing off still takes the skill links back; the shared runtime leaves such a file alone itself.
    const off = launch(['chat'], { PI_SHARED_AGY: '0' });
    assert.deepEqual([off.stderr, off.calls], [[], ['seedDistribution -', `syncAntigravity ${home}/.gemini remove`]]);
    assert.equal(fs.readFileSync(config, 'utf8'), text);
  }
  fs.rmSync(path.join(home, '.gemini'), { recursive: true });
  fs.mkdirSync(path.join(root, 'dotfiles'));
  fs.symlinkSync(path.join(root, 'dotfiles'), path.join(home, '.gemini'));
  const linked = launch(['chat']);
  assert.equal(linked.stderr.length, 2, linked.stderr.join('\n'));
  assert.match(linked.stderr[0], /^pi-agent: .*\/\.gemini is a link or not yours/);
  assert.deepEqual(fs.readdirSync(path.join(root, 'dotfiles')), []);
});

test('an empty settings file, which agy itself leaves behind, does not switch the sharing off', t => {
  const { home, launch } = install(t);
  for (const text of ['', ' \n']) {
    const config = write(path.join(home, '.gemini/config/mcp_config.json'), text);
    assert.deepEqual(launch(['chat'], { PI_SHARED_AGY: '0' }).stderr, []);
    assert.equal(fs.readFileSync(config, 'utf8'), text, 'switched off, nothing is written');
    const { stderr, calls } = launch(['chat']);
    assert.deepEqual([stderr, calls.at(-1)], [[], `syncAntigravity ${home}/.gemini`]);
    assert.deepEqual(JSON.parse(fs.readFileSync(config, 'utf8')), {});
  }
});

test('a plain launch does not wait for a busy lock: the holder writes the same global settings', t => {
  const { launch } = install(t);
  const { stderr, calls, ms } = launch(['acp'], { BUSY_MS: '60000' });
  assert.equal(calls.filter(call => call.startsWith('syncAntigravity')).length, 1);
  assert.equal(stderr.length, 2, stderr.join('\n'));
  assert.match(stderr[0], /^pi-agent: another launch is updating the shared skills and MCP/);
  assert.ok(ms < 5000, `${ms} ms`);
});

test('an Omnigent conversation waits for a busy lock, then gets its own copy; it does not wait for ever', t => {
  const { home, launch } = install(t);
  const gemini = conversation(home), args = [`--gemini_dir=${gemini}`, '--model', 'x'];
  for (const BUSY_AT of ['seedDistribution', 'syncAntigravity']) {
    const { stderr, calls } = launch(args, { BUSY_MS: '1500', BUSY_AT });
    assert.deepEqual(stderr, [], BUSY_AT);
    assert.ok(calls.filter(call => call.startsWith(BUSY_AT)).length > 2, 'it tried again');
    assert.equal(calls.at(-1), `syncAntigravity ${gemini}`, BUSY_AT);
    assert.equal(calls.at(-2), `syncAntigravity ${home}/.gemini`, BUSY_AT);
  }
  const stuck = launch(args, { BUSY_MS: '600000' });
  assert.equal(stuck.stderr.length, 2, stuck.stderr.join('\n'));
  assert.ok(stuck.ms > 9000 && stuck.ms < 20000, `${stuck.ms} ms`);
  assert.ok(!stuck.calls.includes(`syncAntigravity ${gemini}`));
});
