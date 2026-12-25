// pi-agent doctor (rootfs/bin/pi-agent-doctor.mjs): does it say the right thing, and does it keep quiet about
// everything it must not say? Hermetic: temp directories, planted files, and (Linux) stand-in processes of its own
// that look like an Omnigent host. Nothing of a real install, no network, no real host.
//
//   node --test tests/pi-agent-doctor.test.mjs
//
// The planted secrets. Every run of the command below goes through run(), which fails the test when ANY of these
// appears in what the command printed, whatever the test was about, with or without --json:
//   RELAY    the token inside a planted tool_relay.json
//   MCP      the error text inside a planted mcp_startup.json
//   ENV      a variable of the stand-in host's environment that the command has no business with
//   ARGV     an argument of the stand-in host's command line
import test, { describe, it, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync, execFileSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const BIN = path.join(HERE, '..', 'rootfs', 'bin');
const DOCTOR = path.join(BIN, 'pi-agent-doctor.mjs');
const RELAY_SECRET = 'DOCTOR-TEST-RELAY-TOKEN-7f3a9c1e5b2d4086';
const MCP_SECRET = 'DOCTOR-TEST-MCP-ERROR-TEXT-b81d04e9';
const ENV_SECRET = 'DOCTOR-TEST-ENV-SECRET-c4e2a7f1';
const ARGV_SECRET = 'DOCTOR-TEST-ARGV-SECRET-91afd3b7';
const SECRETS = [RELAY_SECRET, MCP_SECRET, ENV_SECRET, ARGV_SECRET];
const isLinux = process.platform === 'linux';

const TMP = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'pa-doctor-')));
const children = [];
after(() => {
  for (const child of children) { try { process.kill(child.pid, 'SIGKILL'); } catch {} }    // only the ones this file started, by pid
  fs.rmSync(TMP, { recursive: true, force: true });
});

let counter = 0;
// An install: PI_AGENT_HOME with home/.omnigent (the data directory the doctor expects without a host).
function install() {
  const pa = path.join(TMP, `pa${++counter}`);
  const data = path.join(pa, 'home', '.omnigent');
  fs.mkdirSync(data, { recursive: true, mode: 0o700 });
  fs.chmodSync(data, 0o700);
  fs.mkdirSync(path.join(pa, 'data'), { recursive: true });
  return { pa, data };
}

// One conversation folder, as Omnigent would have left it. ageMs: the time of its last activity.
function conversation(data, engine, id, o = {}) {
  const root = path.join(data, `${engine}-native`);
  fs.mkdirSync(root, { recursive: true, mode: 0o700 });
  fs.chmodSync(root, 0o700);
  const dir = path.join(root, id);
  fs.mkdirSync(dir, { mode: 0o700 });
  fs.chmodSync(dir, 0o700);
  const when = ms => new Date(Date.now() - ms);
  const age = o.ageMs ?? 1000;
  if (o.owner !== undefined) {
    const f = path.join(dir, 'owner.pid');
    fs.writeFileSync(f, String(o.owner));
    fs.utimesSync(f, when(o.ownerAgeMs ?? age), when(o.ownerAgeMs ?? age));
  }
  if (o.relay) {
    const f = path.join(dir, 'tool_relay.json');
    const body = JSON.stringify({ url: 'http://127.0.0.1:9/relay', token: RELAY_SECRET, session_id: id, tools: [] });
    if (o.relay === 'ok' || o.relay === 'wide') { fs.writeFileSync(f, body); fs.chmodSync(f, o.relay === 'wide' ? 0o644 : 0o600); }
    else if (o.relay === 'empty') { fs.writeFileSync(f, ''); fs.chmodSync(f, 0o600); }
    else if (o.relay === 'link') { const real = path.join(TMP, `relay-target-${counter}-${id}`); fs.writeFileSync(real, body); fs.symlinkSync(real, f); }
    else if (o.relay === 'fifo') execFileSync('mkfifo', [f]);
    else if (o.relay === 'dir') fs.mkdirSync(f);
    if (o.relay !== 'link') { try { fs.utimesSync(f, when(age), when(age)); } catch {} }
  }
  if (o.mcp !== undefined) {
    const f = path.join(dir, 'mcp_startup.json');
    fs.writeFileSync(f, typeof o.mcp === 'string' ? o.mcp : JSON.stringify({ servers: o.mcp }));
    fs.chmodSync(f, 0o600);
    fs.utimesSync(f, when(age), when(age));
  }
  fs.utimesSync(dir, when(age), when(age));     // last: writing the files above moved it
  return dir;
}
const MCP_READY = { omnigent: { status: 'ready', error: null }, other: { status: 'failed', error: MCP_SECRET } };

// Run the command. Any planted secret in its output fails the test, whatever the test is about.
function run(args, env = {}) {
  const r = spawnSync(process.execPath, [DOCTOR, ...args], { env: { PATH: process.env.PATH, ...env }, encoding: 'utf8', timeout: 30_000 });
  assert.equal(r.signal, null, `the command did not finish (${r.signal})`);
  for (const secret of SECRETS) {
    assert.ok(!r.stdout.includes(secret) && !r.stderr.includes(secret), `the output contains a planted secret (${secret.slice(0, 18)}...)`);
  }
  return r;
}
const doctor = (pa, args = ['--no-host'], env = {}) => run(args, { PI_AGENT_HOME: pa, ...env });
const levels = r => [...r.stdout.matchAll(/^  (PASS|WARN|FAIL|NOTE)  (.*)$/gm)].map(m => ({ level: m[1], text: m[2] }));
const has = (r, level, re) => levels(r).some(l => l.level === level && re.test(l.text));
const failText = r => levels(r).filter(l => l.level === 'FAIL').map(l => l.text).join(' | ');

describe('usage', () => {
  it('--help prints the usage and exits 0; no PI_AGENT_HOME is a usage error', () => {
    const r = run(['--help'], {});
    assert.equal(r.status, 0);
    assert.match(r.stdout, /usage: pi-agent doctor/);
    const none = run(['--no-host'], {});
    assert.equal(none.status, 2);
    assert.match(none.stderr, /PI_AGENT_HOME/);
  });
  it('unknown and malformed arguments exit 2, with the usage', () => {
    const { pa } = install();
    for (const args of [['--bogus'], ['--recent'], ['--recent', 'x'], ['--data-dir']]) {
      const r = doctor(pa, args);
      assert.equal(r.status, 2, args.join(' '));
      assert.match(r.stderr, /usage: pi-agent doctor/);
    }
  });
  it('is reachable as `pi-agent doctor` and as pi-agent-doctor, and is listed in the usage of pi-agent', () => {
    const { pa } = install();
    const env = { PATH: process.env.PATH, PI_AGENT_HOME: pa };
    const viaCli = spawnSync('bash', [path.join(BIN, 'pi-agent'), 'doctor', '--help'], { env, encoding: 'utf8', timeout: 30_000 });
    assert.equal(viaCli.status, 0, viaCli.stderr);
    assert.match(viaCli.stdout, /usage: pi-agent doctor/);
    const direct = spawnSync('bash', [path.join(BIN, 'pi-agent-doctor'), '--no-host'], { env, encoding: 'utf8', timeout: 30_000 });
    assert.equal(direct.status, 0, direct.stderr);
    assert.match(direct.stdout, /pi-agent doctor: Omnigent conversation folders/);
    const usage = spawnSync('bash', [path.join(BIN, 'pi-agent'), 'nonsense'], { env, encoding: 'utf8', timeout: 30_000 });
    assert.equal(usage.status, 1);
    assert.match(usage.stdout, /\|doctor\|prune-speech-models\}/);
  });
  it('is installed by the wire stage of install.sh, next to the other commands', () => {
    const installSh = fs.readFileSync(path.join(HERE, '..', 'install.sh'), 'utf8');
    assert.match(installSh, /pi-agent-host-name pi-agent-host-name\.mjs pi-agent-doctor pi-agent-doctor\.mjs /);
  });
});

describe('the data directory', () => {
  it('a real directory of this user: PASS, and with no conversation there is nothing to judge', () => {
    const { pa, data } = install();
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'PASS', new RegExp(`${data.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')} is a real directory of this user \\(mode 0700\\)`)), r.stdout);
    assert.equal(levels(r).filter(l => l.level === 'NOTE' && /no conversation yet/.test(l.text)).length, 3);
    assert.match(r.stdout, /RESULT: nothing to judge yet/);
  });
  it('a link: FAIL, with the reason that Omnigent 0.23.0 gives', () => {
    const { pa, data } = install();
    const real = path.join(TMP, `real-data-${counter}`);
    fs.mkdirSync(real, { mode: 0o700 });
    fs.rmSync(data, { recursive: true });
    fs.symlinkSync(real, data);
    const r = doctor(pa);
    assert.equal(r.status, 1);
    assert.match(failText(r), /is a link to .*refusing to use/);
    assert.match(r.stdout, /RESULT: 1 problem found/);
  });
  it('missing, with no host to say otherwise (a new install): WARN, not a failure; a file or an engine folder that is a link: FAIL', () => {
    const { pa, data } = install();
    fs.rmSync(data, { recursive: true });
    const missing = doctor(pa);
    assert.equal(missing.status, 0);
    assert.ok(has(missing, 'WARN', /does not exist/));
    fs.writeFileSync(data, 'not a directory');
    const file = doctor(pa);
    assert.equal(file.status, 1);
    assert.match(failText(file), /is a file, not a directory/);
    fs.rmSync(data);
    fs.mkdirSync(data, { mode: 0o700 });
    fs.symlinkSync(path.join(TMP, 'elsewhere'), path.join(data, 'codex-native'));
    const root = doctor(pa);
    assert.equal(root.status, 1);
    assert.match(failText(root), /Codex: .*codex-native is a link: Omnigent refuses to use it/);
  });
  it('open to group/others: WARN only (Omnigent sets its own folders to 0700)', () => {
    const { pa, data } = install();
    fs.chmodSync(data, 0o775);
    const r = doctor(pa);
    assert.equal(r.status, 0);
    assert.ok(has(r, 'WARN', /open to group\/others \(mode 0775\)/));
  });
  it('--data-dir checks that folder instead', () => {
    const { pa } = install();
    const other = path.join(TMP, `other-data-${counter}`);
    fs.mkdirSync(other, { mode: 0o700 });
    conversation(other, 'pi', 'aaaaaaaa000000000000000000001111', { owner: process.pid, relay: 'ok' });
    const r = doctor(pa, ['--data-dir', other]);
    assert.equal(r.status, 0, r.stdout);
    assert.match(r.stdout, new RegExp(`data directory: ${other.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')} \\(--data-dir\\)`));
    assert.ok(has(r, 'PASS', /Pi conversation aaaaaaaa\.\.\. \(open/));
  });
});

describe('the conversations', () => {
  it('open, with its relay and Codex with omnigent ready: PASS in all three engines', () => {
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, relay: 'ok', mcp: MCP_READY });
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, relay: 'ok' });
    conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000003', { owner: process.pid, relay: 'ok' });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    for (const label of ['Codex', 'Pi', 'Antigravity']) assert.ok(has(r, 'PASS', new RegExp(`${label} conversation .*has tool_relay\\.json \\(mode 0600, \\d+ B`)), `${label}\n${r.stdout}`);
    assert.ok(has(r, 'PASS', /Codex conversation .*the MCP server omnigent is ready \(mcp_startup\.json, 2 servers reported\)/));
    assert.match(r.stdout, /RESULT: ok/);
    assert.equal(levels(r).filter(l => l.level === 'FAIL').length, 0);
  });
  it('open for minutes, no relay: FAIL in each engine; a conversation that only just started: NOTE', () => {
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, ownerAgeMs: 300_000, ageMs: 200_000, mcp: MCP_READY });
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, ownerAgeMs: 300_000, ageMs: 200_000 });
    conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000003', { owner: process.pid, ownerAgeMs: 5_000, ageMs: 4_000 });
    const r = doctor(pa);
    assert.equal(r.status, 1);
    assert.ok(has(r, 'FAIL', /Codex conversation .* has no tool_relay\.json/), r.stdout);
    assert.ok(has(r, 'FAIL', /Pi conversation .* has no tool_relay\.json/), r.stdout);
    assert.ok(has(r, 'NOTE', /Antigravity conversation .* has no tool_relay\.json yet; it is only a moment old/), r.stdout);
    assert.match(r.stdout, /RESULT: 2 problems found/);
  });
  it('ended (its runner is gone): no relay is expected, so NOTE; the relay of the runner that is alive is judged', () => {
    const { pa, data } = install();
    const gone = spawnSync(process.execPath, ['-e', ''], { encoding: 'utf8' });     // a pid that is certainly free now
    conversation(data, 'codex', 'eeeeeeee0000000000000000000000e0', { owner: gone.pid ?? 999999, ageMs: 60_000, mcp: MCP_READY });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'NOTE', /Codex conversation eeeeeeee\.\.\. \(ended, active .*has no tool_relay\.json; the runner removes it when a conversation ends/), r.stdout);
    conversation(data, 'codex', 'bbbbbbbb0000000000000000000000b0', { owner: process.pid, ageMs: 90_000, ownerAgeMs: 400_000, relay: 'ok', mcp: MCP_READY });
    const both = doctor(pa);
    assert.equal(both.status, 0, both.stdout);
    assert.ok(has(both, 'PASS', /Codex conversation bbbbbbbb\.\.\. \(open/), both.stdout);
    assert.ok(!both.stdout.includes('eeeeeeee'), 'the ended one is not the one judged while another is open');
  });
  it('without owner.pid: never open, however recent (Omnigent writes owner.pid in the step that makes the folder), so a NOTE and not judged', () => {
    const { pa, data } = install();
    // what kit 0.2.19 failed on: the folder of an Antigravity conversation that ended, made again by agy (its cache below agy-home)
    const left = conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000003', { ageMs: 2 * 60_000 });
    fs.mkdirSync(path.join(left, 'agy-home', '.gemini', 'antigravity-cli', 'cache'), { recursive: true });
    fs.utimesSync(left, new Date(Date.now() - 2 * 60_000), new Date(Date.now() - 2 * 60_000));
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'NOTE', /^Antigravity conversation a9a9a9a9\.\.\. \(no owner\.pid, active 2 min ago\) has no owner\.pid\. Omnigent writes one when it makes a conversation folder, .* it is not judged\. Open one in Antigravity/), r.stdout);
    assert.equal(levels(r).filter(l => l.level === 'FAIL').length, 0, r.stdout);
    assert.ok(!/Antigravity conversation .*tool_relay/.test(r.stdout), 'its relay is not judged');
    assert.match(r.stdout, /RESULT: nothing to judge yet/);
    const json = JSON.parse(doctor(pa, ['--no-host', '--json']).stdout);
    assert.deepEqual([json.engines.antigravity.conversation.open, json.engines.antigravity.conversation.ownerKnown], [false, false]);
    assert.equal(json.engines.antigravity.relay, undefined);
    // a moment old, and Codex: the same, and no word about mcp_startup.json either
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { ageMs: 1000 });
    conversation(data, 'codex', 'c0dec0de000000000000000000000001', { ageMs: 1000 });
    const young = doctor(pa);
    assert.equal(young.status, 0, young.stdout);
    assert.ok(has(young, 'NOTE', /^Pi conversation f1f1f1f1\.\.\. \(no owner\.pid, active \d+ s ago\) has no owner\.pid\./), young.stdout);
    assert.ok(has(young, 'NOTE', /^Codex conversation c0dec0de\.\.\. \(no owner\.pid, .* has no owner\.pid\./), young.stdout);
    assert.ok(!/mcp_startup/.test(young.stdout), young.stdout);
  });
  it('--recent (it set how recent a folder without owner.pid had to be, in kit 0.2.19) is accepted, ignored, and said to be', () => {
    const { pa, data } = install();
    conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000003', { ageMs: 2 * 60_000 });
    for (const n of ['0', '30']) {
      const r = doctor(pa, ['--no-host', '--recent', n]);
      assert.equal(r.status, 0, `${n}\n${r.stdout}`);
      assert.ok(has(r, 'NOTE', /^--recent is ignored: whether a conversation is open is read from the runner named in its owner\.pid/), r.stdout);
      assert.ok(has(r, 'NOTE', /Antigravity conversation a9a9a9a9\.\.\. .* has no owner\.pid/), r.stdout);
    }
    assert.ok(!has(doctor(pa), 'NOTE', /--recent/), 'no word about --recent when it is not given');
    assert.doesNotMatch(run(['--help'], {}).stdout, /--recent/, 'not in the usage');
  });
  it('a newer folder without owner.pid next to an open conversation: the open one is judged', () => {
    const { pa, data } = install();
    conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000003', { owner: process.pid, ownerAgeMs: 600_000, ageMs: 500_000, relay: 'ok' });
    conversation(data, 'antigravity', 'b0b0b0b0000000000000000000000004', { ageMs: 30_000 });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'PASS', /^Antigravity conversation a9a9a9a9\.\.\. \(open, .* has tool_relay\.json/), r.stdout);
    assert.ok(has(r, 'NOTE', /^Antigravity: 1 newer folder without a usable owner\.pid is not judged: what is left of a conversation that ended, or one being made at this moment$/), r.stdout);
    assert.ok(!r.stdout.includes('b0b0b0b0'), r.stdout);
  });
  it('a newer folder without owner.pid does not hide an older conversation that has one and has ended: that one is judged', () => {
    const { pa, data } = install();
    // what a review of 0.2.20 found: the newest folder alone was looked at, so a leftover hid the last real conversation
    const gone = spawnSync(process.execPath, ['-e', ''], { encoding: 'utf8' });     // a pid that is certainly free now
    conversation(data, 'codex', 'aaaaaaaa0000000000000000000000a1', { owner: gone.pid ?? 999999, ageMs: 30 * 60_000, mcp: { omnigent: { status: 'failed', error: MCP_SECRET } } });
    conversation(data, 'codex', 'bbbbbbbb0000000000000000000000b1', { ageMs: 60_000 });
    conversation(data, 'codex', 'cccccccc0000000000000000000000c1', { ageMs: 120_000 });
    const r = doctor(pa);
    assert.equal(r.status, 1, r.stdout);
    assert.match(failText(r), /^Codex conversation aaaaaaaa\.\.\. \(ended, active 30 min ago\): the MCP server omnigent failed to start/);
    assert.ok(has(r, 'NOTE', /^Codex conversation aaaaaaaa\.\.\. \(ended, .*has no tool_relay\.json; the runner removes it when a conversation ends/), r.stdout);
    assert.ok(has(r, 'NOTE', /^Codex: 2 newer folders without a usable owner\.pid are not judged: /), r.stdout);
    assert.ok(!r.stdout.includes('bbbbbbbb') && !r.stdout.includes('cccccccc'), r.stdout);
    const json = JSON.parse(doctor(pa, ['--no-host', '--json']).stdout);
    assert.deepEqual([json.engines.codex.conversation.id, json.engines.codex.conversation.open, json.engines.codex.conversation.ownerKnown, json.engines.codex.conversation.considered], ['aaaaaaaa', false, true, 3]);
  });
  it('an owner.pid that holds no pid, is empty or cannot be read: not judged, said why, never taken for one that names a runner, and the command goes on', () => {
    const { pa, data } = install();
    const cases = [['abc', /holds no pid/], ['', /is empty/]];
    for (const [i, [content, reason]] of cases.entries()) {
      const id = `d${i}d${i}d${i}d${i}0000000000000000000000d${i}`;
      conversation(data, 'antigravity', id, { owner: content, ageMs: 2 * 60_000 });
      const r = doctor(pa);
      assert.equal(r.status, 0, r.stdout);
      assert.ok(has(r, 'NOTE', new RegExp(`^Antigravity conversation ${id.slice(0, 8)}\\.\\.\\. \\(owner\\.pid unusable, active 2 min ago\\): its owner\\.pid ${reason.source}, so whether this conversation is open cannot be told; it is not judged \\(Omnigent keeps such a folder and never removes it\\)\\. Open one in Antigravity`)), r.stdout);
      assert.ok(!/Antigravity conversation .*tool_relay/.test(r.stdout), r.stdout);
      const json = JSON.parse(doctor(pa, ['--no-host', '--json']).stdout);
      assert.deepEqual([json.engines.antigravity.conversation.open, json.engines.antigravity.conversation.ownerKnown], [false, false]);
      fs.rmSync(path.join(data, 'antigravity-native', id), { recursive: true });
    }
    if (typeof process.getuid === 'function' && process.getuid() !== 0) {    // root reads a file of mode 000 all the same
      const id = 'e0e0e0e0000000000000000000000ee1';
      const dir = conversation(data, 'antigravity', id, { owner: process.pid, ageMs: 60_000 });
      fs.chmodSync(path.join(dir, 'owner.pid'), 0o000);
      const r = doctor(pa);
      fs.chmodSync(path.join(dir, 'owner.pid'), 0o600);
      assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
      assert.ok(has(r, 'NOTE', /^Antigravity conversation e0e0e0e0\.\.\. \(owner\.pid unusable, .*\): its owner\.pid cannot be read \(EACCES\), so whether this conversation is open cannot be told/), r.stdout);
      fs.rmSync(dir, { recursive: true });
    }
    // a newer folder whose owner.pid holds no pid next to an older open conversation: the open one is judged
    conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000003', { owner: process.pid, ownerAgeMs: 600_000, ageMs: 500_000, relay: 'ok' });
    conversation(data, 'antigravity', 'f0f0f0f0000000000000000000000ff1', { owner: 'not-a-pid', ageMs: 10_000 });
    const both = doctor(pa);
    assert.equal(both.status, 0, both.stdout);
    assert.ok(has(both, 'PASS', /^Antigravity conversation a9a9a9a9\.\.\. \(open, /), both.stdout);
    assert.ok(has(both, 'NOTE', /^Antigravity: 1 newer folder without a usable owner\.pid is not judged/), both.stdout);
  });
  it('only folders named the way Omnigent names them (32 hex digits) are conversations: process-owners, .locks and the rest are not', () => {
    const { pa, data } = install();
    const root = path.join(data, 'codex-native');
    fs.mkdirSync(path.join(root, 'process-owners'), { recursive: true, mode: 0o700 });     // kit 0.2.19 judged it a Codex conversation: two FAILs
    fs.mkdirSync(path.join(root, '.locks'), { mode: 0o700 });
    fs.writeFileSync(path.join(root, 'process-registry.json'), '{}');
    // capitals: Omnigent writes lower case. Not the conversation's id below in capitals: a file system that ignores case
    // (macOS's by default) takes the two for one name, and making the conversation's folder would fail.
    fs.mkdirSync(path.join(root, 'C0DEC0DE000000000000000000000009'), { mode: 0o700 });
    fs.mkdirSync(path.join(root, 'c0dec0de00000000000000000000001'), { mode: 0o700 });     // 31 digits
    fs.mkdirSync(path.join(root, 'c0dec0de0000000000000000000000001'), { mode: 0o700 });   // 33 digits
    const none = doctor(pa);
    assert.equal(none.status, 0, none.stdout);
    assert.ok(has(none, 'NOTE', /^Codex: no conversation yet\. Open one in Codex and run this again while it is open\.$/), none.stdout);
    assert.equal(levels(none).filter(l => l.level === 'FAIL').length, 0, none.stdout);
    conversation(data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 300_000, relay: 'ok', mcp: MCP_READY });
    const now = new Date();
    fs.utimesSync(path.join(root, 'process-owners'), now, now);                                 // the newest entry
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'PASS', /^Codex conversation c0dec0de\.\.\. \(open, /), r.stdout);
    assert.ok(!/process-|C0DEC0DE/.test(r.stdout), r.stdout);
    assert.equal(JSON.parse(doctor(pa, ['--no-host', '--json']).stdout).engines.codex.conversation.considered, 1);
  });
  it('a relay that is not what the runner writes: link, named pipe, directory, empty file; a wide mode is a WARN', () => {
    const cases = { link: /is a link, not a file/, fifo: /is a named pipe, not a file/, dir: /is a directory, not a file/, empty: /is empty/ };
    for (const [kind, expected] of Object.entries(cases)) {
      const { pa, data } = install();
      conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, relay: kind });
      const r = doctor(pa);      // a named pipe would hang the command if it were opened: run() ends it with a failure after 30 s
      assert.equal(r.status, 1, `${kind}\n${r.stdout}`);
      assert.match(failText(r), expected, kind);
    }
    const { pa, data } = install();
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, relay: 'wide' });
    const wide = doctor(pa);
    assert.equal(wide.status, 0);
    assert.ok(has(wide, 'PASS', /has tool_relay\.json \(mode 0644/));
    assert.ok(has(wide, 'WARN', /tool_relay\.json is open to group\/others \(mode 0644\)/));
  });
  it('Codex mcp_startup.json: only the status word of omnigent counts, and no error text is ever printed', () => {
    const word = (status, extra = {}) => ({ servers: { omnigent: { status, error: status === 'failed' ? MCP_SECRET : null }, ...extra } });
    const cases = [
      ['failed', JSON.stringify(word('failed')), 1, /FAIL.*omnigent failed to start \(the reason is in mcp_startup\.json and the runner log; it is not printed here\)/],
      ['starting, long ago', JSON.stringify(word('starting')), 1, /FAIL.*omnigent is still "starting"/],
      ['cancelled', JSON.stringify(word('cancelled')), 0, /WARN.*was cancelled/],
      ['not listed', JSON.stringify({ servers: { other: { status: 'ready', error: null } } }), 1, /FAIL.*does not list the MCP server omnigent \(1 server listed\)/],
      ['not Codex\'s record', '{"servers": 3}', 1, /FAIL.*cannot be read as Codex's MCP startup record/],
      ['broken JSON', `{"servers": {"omnigent": ${MCP_SECRET}`, 1, /FAIL.*cannot be read as Codex's MCP startup record/],
      ['a word nobody defined', JSON.stringify(word('exploded')), 1, /FAIL.*a status that Omnigent does not define/],
    ];
    for (const [name, mcp, status, re] of cases) {
      const { pa, data } = install();
      conversation(data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 300_000, relay: 'ok', mcp });
      const r = doctor(pa);
      assert.equal(r.status, status, `${name}\n${r.stdout}`);
      assert.match(r.stdout.split('\n').filter(l => /codex|Codex/.test(l) && /mcp|MCP/.test(l)).join('\n'), re, name);
    }
    // young: still starting is not yet a failure
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, ownerAgeMs: 4_000, ageMs: 3_000, relay: 'ok', mcp: { omnigent: { status: 'starting', error: null } } });
    const young = doctor(pa);
    assert.equal(young.status, 0, young.stdout);
    assert.ok(has(young, 'WARN', /omnigent is still starting; run this again in a moment/));
    // no mcp_startup.json at all: FAIL once the conversation is old enough, and only for Codex (Pi and Antigravity have none)
    const none = install();
    conversation(none.data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 300_000, relay: 'ok' });
    conversation(none.data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 300_000, relay: 'ok' });
    const missing = doctor(none.pa);
    assert.equal(missing.status, 1);
    assert.match(failText(missing), /Codex conversation .* has no mcp_startup\.json/);
    assert.ok(!/Pi conversation .*mcp_startup/.test(missing.stdout));
  });
  it('judges the newest conversation that is open, not an older one, and ignores the .locks folder', () => {
    const { pa, data } = install();
    conversation(data, 'pi', 'f1f1f1f10000000000000000000000a0', { owner: process.pid, ownerAgeMs: 900_000, ageMs: 800_000, relay: 'ok' });
    conversation(data, 'pi', 'f1f1f1f10000000000000000000000b0', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 100_000 });     // newer, open, no relay
    fs.mkdirSync(path.join(data, 'pi-native', '.locks'), { mode: 0o700 });
    const r = doctor(pa);
    assert.equal(r.status, 1);
    assert.ok(has(r, 'FAIL', /Pi conversation f1f1f1f1\.\.\. .* has no tool_relay\.json/), r.stdout);
    const json = JSON.parse(doctor(pa, ['--no-host', '--json']).stdout);
    assert.equal(json.engines.pi.conversation.considered, 2);
  });
});

describe('what it never says, and never opens', () => {
  it('--json: exactly the documented fields, and no planted secret', () => {
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, relay: 'ok', mcp: MCP_READY });
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, relay: 'ok' });
    const r = doctor(pa, ['--no-host', '--json']);
    assert.equal(r.status, 0, r.stdout);
    const j = JSON.parse(r.stdout);
    assert.equal(j.schema, 'pi-agent-doctor/v1');
    assert.equal(j.ok, true);
    const subset = (o, allowed, name) => assert.deepEqual(Object.keys(o).filter(k => !allowed.includes(k)), [], name);
    subset(j, ['schema', 'piHome', 'host', 'dataDir', 'engines', 'checks', 'ok', 'installed', 'patches'], 'top level');
    if (j.patches) subset(j.patches, ['checked', 'inPlace', 'notInPlace', 'problems', 'writtenAt'], 'patches');
    subset(j.engines.codex, ['root', 'conversation', 'relay', 'mcpStartup'], 'codex');
    subset(j.engines.codex.conversation, ['id', 'lastActivity', 'open', 'ownerKnown', 'considered'], 'conversation');
    subset(j.engines.codex.relay, ['present', 'mode', 'bytes', 'modifiedAt'], 'relay');
    subset(j.engines.codex.mcpStartup, ['present', 'servers', 'omnigent'], 'mcpStartup');
    assert.equal(j.engines.codex.relay.mode, '0600');
    assert.equal(j.engines.codex.mcpStartup.omnigent, 'ready');
    assert.equal(j.engines.codex.conversation.id.length, 8);
    for (const c of j.checks) subset(c, ['level', 'id', 'text'], 'check');
  });
  it('tool_relay.json is never opened: no open, read or copy of it reaches the file system (a spy on node:fs, with a control)', () => {
    const spy = path.join(TMP, 'spy.mjs');
    const log = path.join(TMP, 'spy.log');
    fs.writeFileSync(spy, `
import fs from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';
const log = process.env.SPY_LOG;
const note = (name, args) => { if (String(args[0]).includes('tool_relay')) fs.appendFileSync(log, name + ' ' + args[0] + '\\n'); };
const wrap = (target, names, prefix) => { for (const name of names) { const original = target[name]; if (typeof original !== 'function') continue;
  target[name] = function (...args) { note(prefix + name, args); return original.apply(this, args); }; } };
wrap(fs, ['openSync', 'readFileSync', 'createReadStream', 'copyFileSync', 'cpSync', 'open', 'readFile', 'opendirSync'], '');
wrap(fs.promises, ['open', 'readFile', 'copyFile', 'cp'], 'promises.');
syncBuiltinESMExports();
`);
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, relay: 'ok', mcp: MCP_READY });
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, relay: 'ok' });
    conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000003', { owner: process.pid, relay: 'wide' });
    const env = { PATH: process.env.PATH, PI_AGENT_HOME: pa, SPY_LOG: log };
    for (const args of [['--no-host'], ['--no-host', '--json']]) {
      const r = spawnSync(process.execPath, ['--import', pathToFileURL(spy).href, DOCTOR, ...args], { env, encoding: 'utf8', timeout: 30_000 });
      assert.equal(r.status, 0, r.stderr + r.stdout);
      assert.ok(r.stdout.includes('tool_relay.json'), 'the run did look at the relay files');
      for (const secret of SECRETS) assert.ok(!r.stdout.includes(secret) && !r.stderr.includes(secret));
    }
    assert.ok(!fs.existsSync(log) || fs.readFileSync(log, 'utf8') === '', `the command opened a relay file:\n${fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : ''}`);
    // the control: the same spy sees a plain read of such a file
    const target = path.join(data, 'pi-native', 'f1f1f1f1000000000000000000000002', 'tool_relay.json');
    spawnSync(process.execPath, ['--import', pathToFileURL(spy).href, '-e', `require('node:fs').readFileSync(${JSON.stringify(target)}, 'utf8')`], { env, encoding: 'utf8', timeout: 30_000 });
    assert.match(fs.readFileSync(log, 'utf8'), /readFileSync .*tool_relay\.json/, 'the spy sees a read');
  });
});

// A stand-in for an Omnigent host: a node process that does nothing, whose command line contains "omnigent host " (what
// the command looks for) and whose environment carries the three variables it may read and one it must never print.
function standIn(env, extraArgs = []) {
  const child = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)', 'omnigent', 'host', '--probe', ARGV_SECRET, ...extraArgs],
    { env: { PATH: process.env.PATH, LITELLM_API_KEY: ENV_SECRET, ...env }, stdio: 'ignore' });
  children.push(child);
  return child;
}
const waitFor = async (predicate, what) => {
  for (let i = 0; i < 100; i++) { if (predicate()) return; await new Promise(r => setTimeout(r, 50)); }
  throw new Error(`timed out waiting for ${what}`);
};
const hostEnv = ({ pa, data, config = path.join(pa, 'home', '.omnigent'), home = path.join(pa, 'home') }) =>
  ({ HOME: home, OMNIGENT_CONFIG_HOME: config, ...(data ? { OMNIGENT_DATA_DIR: data } : {}) });

describe('the host process (Linux: /proc)', { skip: !isLinux }, () => {
  it('finds this install\'s host, takes OMNIGENT_DATA_DIR from it, and judges only conversations since it started', async () => {
    const { pa, data } = install();
    const hostData = path.join(TMP, `host-data-${counter}`);       // not the conventional folder: it must be the host's variable that counts
    fs.mkdirSync(hostData, { mode: 0o700 });
    const host = standIn(hostEnv({ pa, data: hostData }));
    await waitFor(() => fs.existsSync(`/proc/${host.pid}/environ`), 'the stand-in host');
    await new Promise(r => setTimeout(r, 300));                    // the exec has happened
    conversation(hostData, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, relay: 'ok', ageMs: 100 });            // since the host started
    conversation(hostData, 'codex', 'c0dec0de000000000000000000000001', { owner: process.pid, relay: 'ok', mcp: MCP_READY, ageMs: 3 * 3600_000 });   // before it
    const r = doctor(pa, []);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'PASS', new RegExp(`the host of this install is running \\(pid ${host.pid}, started`)), r.stdout);
    assert.ok(has(r, 'PASS', /the host has OMNIGENT_DATA_DIR set, to an absolute path/));
    assert.match(r.stdout, new RegExp(`data directory: ${hostData.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')} \\(OMNIGENT_DATA_DIR of the host\\)`));
    assert.ok(has(r, 'PASS', /Pi conversation f1f1f1f1\.\.\. /), r.stdout);
    assert.ok(has(r, 'NOTE', /Codex: no conversation since the host started \(1 older one is not judged\)/), r.stdout);
    const j = JSON.parse(doctor(pa, ['--json']).stdout);
    assert.equal(j.host.pid, host.pid);
    assert.equal(j.dataDir.from, 'OMNIGENT_DATA_DIR of the host');
  });
  it('a host without OMNIGENT_DATA_DIR, with the owner\'s HOME where .omnigent is a link: FAIL (the 0.16.0 situation)', async () => {
    const { pa, data } = install();
    const realHome = path.join(TMP, `real-home-${counter}`);
    fs.mkdirSync(realHome);
    fs.symlinkSync(data, path.join(realHome, '.omnigent'));
    const host = standIn(hostEnv({ pa, data: '', home: realHome }));
    await waitFor(() => fs.existsSync(`/proc/${host.pid}/environ`), 'the stand-in host');
    await new Promise(r => setTimeout(r, 300));
    const r = doctor(pa, []);
    assert.equal(r.status, 1, r.stdout);
    assert.match(failText(r), /the host has no OMNIGENT_DATA_DIR: .*refuses a link/);
    assert.match(failText(r), /is a link to .*refusing to use/);
  });
  it('a host whose OMNIGENT_DATA_DIR is a link or is not absolute: FAIL', async () => {
    const { pa, data } = install();
    const link = path.join(TMP, `link-data-${counter}`);
    fs.symlinkSync(data, link);
    const host = standIn(hostEnv({ pa, data: link }));
    await waitFor(() => fs.existsSync(`/proc/${host.pid}/environ`), 'the stand-in host');
    await new Promise(r => setTimeout(r, 300));
    const r = doctor(pa, []);
    assert.equal(r.status, 1);
    assert.match(failText(r), /is a link to/);
    host.kill('SIGKILL');
    const relative = standIn(hostEnv({ pa, data: 'relative/.omnigent' }));
    await waitFor(() => fs.existsSync(`/proc/${relative.pid}/environ`), 'the second stand-in host');
    await new Promise(r2 => setTimeout(r2, 300));
    const rel = doctor(pa, []);
    assert.equal(rel.status, 1);
    assert.match(failText(rel), /OMNIGENT_DATA_DIR of the host is not an absolute path/);
  });
  it('a host of another install is not this install\'s: no host, a WARN, and its environment stays unread', async () => {
    const { pa } = install();
    const other = install();
    const host = standIn(hostEnv({ pa: other.pa, data: other.data }));
    await waitFor(() => fs.existsSync(`/proc/${host.pid}/environ`), 'the stand-in host');
    await new Promise(r => setTimeout(r, 300));
    const r = doctor(pa, []);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'WARN', /no Omnigent host of this install is running/), r.stdout);
    assert.ok(!r.stdout.includes(other.pa), 'nothing of the other install is printed');
  });
  it('the host started before the Omnigent that is installed now: WARN with the one restart; after it: PASS', async () => {
    const { pa, data } = install();
    const site = path.join(pa, 'data', 'omnigent-plugin', 'uv', 'tools', 'omnigent', 'lib', 'python3.12', 'site-packages');
    const distInfo = path.join(site, 'omnigent-0.23.0.dist-info');
    fs.mkdirSync(distInfo, { recursive: true });
    const host = standIn(hostEnv({ pa, data }));
    await waitFor(() => fs.existsSync(`/proc/${host.pid}/environ`), 'the stand-in host');
    await new Promise(r => setTimeout(r, 300));
    const later = new Date(Date.now() + 60_000);
    fs.utimesSync(distInfo, later, later);                                  // installed after the host started
    const stale = doctor(pa, []);
    assert.equal(stale.status, 0, stale.stdout);
    assert.ok(has(stale, 'WARN', /started .* before the plugin's Omnigent 0\.23\.0 was installed .*`pi-agent restart`.*section 28/), stale.stdout);
    const earlier = new Date(Date.now() - 3600_000);
    fs.utimesSync(distInfo, earlier, earlier);                              // installed before it
    const fresh = doctor(pa, []);
    assert.ok(has(fresh, 'PASS', /the host started after the plugin's Omnigent 0\.23\.0 was installed/), fresh.stdout);
    assert.match(JSON.parse(doctor(pa, ['--json']).stdout).installed.version, /^0\.23\.0$/);
  });
  it('nothing of the host\'s environment or command line is printed (planted: an API key variable and an argument)', async () => {
    const { pa, data } = install();
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000002', { owner: process.pid, relay: 'ok' });
    const host = standIn(hostEnv({ pa, data }));
    await waitFor(() => fs.existsSync(`/proc/${host.pid}/environ`), 'the stand-in host');
    // run() fails the test if ENV_SECRET or ARGV_SECRET appear in the output; make sure the host really carries them
    const environ = fs.readFileSync(`/proc/${host.pid}/environ`, 'latin1');
    assert.ok(environ.includes(ENV_SECRET));
    assert.ok(fs.readFileSync(`/proc/${host.pid}/cmdline`, 'latin1').includes(ARGV_SECRET));
    for (const args of [[], ['--json']]) {
      const r = doctor(pa, args);
      assert.equal(r.status, 0, r.stdout);
    }
  });
});

// PI_AGENT_DOCTOR_PROC_ROOT (test only) replaces /proc. With it, what a Mac does -- there is no /proc -- and what the
// command does with a host can be checked on any platform, and the macOS job runs this same file.
const PROC_ROOT = 'PI_AGENT_DOCTOR_PROC_ROOT';
const FAKE_PID = 9_000_001;                 // above any pid_max (4194304 at most), so it cannot be the pid of the command itself
// A /proc as the command reads it: <root>/stat with btime, and per process <pid>/cmdline, environ and stat. Each host
// is { pid, env, ticks, argv }; "ticks" is the start time in clock ticks after boot (field 22 of <pid>/stat).
function fakeProc(hosts = [], { btime = 1_700_000_000, extra = [] } = {}) {
  const root = path.join(TMP, `proc${++counter}`);
  fs.mkdirSync(root);
  if (btime !== null) fs.writeFileSync(path.join(root, 'stat'), `cpu  1 2 3 4 5 6 7 8\nbtime ${btime}\nprocesses 99\n`);
  for (const { pid, env, ticks = 0, argv = ['python3', '-m', 'omnigent.host.service_entry', '--probe', ARGV_SECRET], comm = 'python3' } of [...hosts, ...extra]) {
    const dir = path.join(root, String(pid));
    fs.mkdirSync(dir);
    fs.writeFileSync(path.join(dir, 'cmdline'), `${argv.join('\0')}\0`);
    fs.writeFileSync(path.join(dir, 'environ'), `${Object.entries({ LITELLM_API_KEY: ENV_SECRET, ...env }).map(([k, v]) => `${k}=${v}`).join('\0')}\0`);
    fs.writeFileSync(path.join(dir, 'stat'), `${pid} (${comm}) S ${Array(18).fill('0').join(' ')} ${ticks} 0 0 0\n`);   // field 3 is the state, 22 the start
  }
  fs.mkdirSync(path.join(root, 'self'));    // /proc has entries that are not numbers
  return root;
}

describe('the host process without /proc, and with a planted one (PI_AGENT_DOCTOR_PROC_ROOT; every platform)', () => {
  it('no /proc at all, as on a Mac (a folder that is not there, or a file): a NOTE, the install\'s own folder is checked, exit 0, no host', () => {
    const { pa, data } = install();
    const notAFolder = path.join(TMP, `proc-is-a-file-${counter}`);
    fs.writeFileSync(notAFolder, 'not a directory');
    for (const root of [path.join(TMP, `no-such-proc-${counter}`), notAFolder]) {
      const r = doctor(pa, [], { [PROC_ROOT]: root });
      assert.equal(r.status, 0, r.stdout);
      assert.ok(has(r, 'NOTE', /^this system has no \/proc, so the host process cannot be inspected; the install's own folder is checked instead$/), r.stdout);
      assert.ok(has(r, 'NOTE', new RegExp(`^${PROC_ROOT} is set: the host is looked for below ${root.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}, not in /proc\\. .*for tests only`)), r.stdout);
      assert.ok(!has(r, 'WARN', /no Omnigent host/), 'no /proc is not the same as "no host is running"');
      assert.ok(!levels(r).some(l => l.level === 'FAIL'), r.stdout);
      assert.match(r.stdout, new RegExp(`data directory: ${data.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')} \\(the install's own folder\\)`));
      const j = JSON.parse(doctor(pa, ['--json'], { [PROC_ROOT]: root }).stdout);
      assert.equal(j.host, null);
      assert.equal(j.ok, true);
      assert.equal(j.dataDir.from, 'the install\'s own folder');
      assert.deepEqual(j.checks.filter(c => c.id === 'host').map(c => c.level), ['note']);
    }
  });
  it('the install\'s own folder is what it then judges: a conversation there without its relay is a FAIL even with no /proc', () => {
    const { pa, data } = install();
    conversation(data, 'pi', 'f1f1f1f1000000000000000000000003', { owner: process.pid, relay: 'ok' });
    conversation(data, 'antigravity', 'a9a9a9a9000000000000000000000004', { owner: process.pid, ageMs: 5 * 60_000 });      // open, five minutes old, no relay
    const r = doctor(pa, [], { [PROC_ROOT]: path.join(TMP, `no-such-proc-${counter}`) });
    assert.equal(r.status, 1, r.stdout);
    assert.ok(has(r, 'PASS', /Pi conversation f1f1f1f1\.\.\. /), r.stdout);
    assert.match(failText(r), /Antigravity conversation a9a9a9a9\.\.\./);
  });
  it('a /proc with no process of an Omnigent host in it (empty, or others only): that is a WARN that no host runs, not the Mac NOTE', () => {
    const { pa } = install();
    const other = install();
    const rootEmpty = fakeProc([], { btime: null });
    const rootOthers = fakeProc([{ pid: FAKE_PID, env: { HOME: '/x' }, argv: ['sleep', '60'] },                                  // not a host
      { pid: FAKE_PID + 1, env: { OMNIGENT_CONFIG_HOME: path.join(other.pa, 'home', '.omnigent'), OMNIGENT_DATA_DIR: other.data } }]);   // another install's
    for (const root of [rootEmpty, rootOthers]) {
      const r = doctor(pa, [], { [PROC_ROOT]: root });
      assert.equal(r.status, 0, r.stdout);
      assert.ok(has(r, 'WARN', /no Omnigent host of this install is running/), r.stdout);
      assert.ok(!has(r, 'NOTE', /this system has no \/proc/), r.stdout);
      assert.ok(!r.stdout.includes(other.pa), 'nothing of the other install is printed');
      assert.equal(JSON.parse(doctor(pa, ['--json'], { [PROC_ROOT]: root }).stdout).host, null);
    }
  });
  it('a planted host of this install is found: its OMNIGENT_DATA_DIR counts, its start time is btime plus its ticks, the newest host leads', () => {
    const { pa, data } = install();
    const hostData = path.join(TMP, `planted-host-data-${counter}`);
    fs.mkdirSync(hostData, { mode: 0o700 });
    const config = path.join(pa, 'home', '.omnigent');
    const btime = Math.floor(Date.now() / 1000) - 3 * 86_400;              // booted three days ago
    const older = { pid: FAKE_PID, ticks: 0, env: { HOME: path.join(pa, 'home'), OMNIGENT_CONFIG_HOME: config, OMNIGENT_DATA_DIR: data } };
    const newer = { pid: FAKE_PID + 1, ticks: 1000, env: { HOME: path.join(pa, 'home'), OMNIGENT_CONFIG_HOME: config, OMNIGENT_DATA_DIR: hostData } };   // 1000 ticks after boot: 10 s at 100 ticks/s, 1 s at 1000
    const root = fakeProc([older, newer], { btime });
    conversation(hostData, 'pi', 'f1f1f1f1000000000000000000000005', { owner: process.pid, relay: 'ok', ageMs: 100 });
    const r = doctor(pa, [], { [PROC_ROOT]: root });
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'PASS', new RegExp(`the host of this install is running \\(pid ${FAKE_PID + 1}, started `)), r.stdout);
    assert.ok(has(r, 'PASS', /the host has OMNIGENT_DATA_DIR set, to an absolute path/), r.stdout);
    assert.ok(has(r, 'PASS', /Pi conversation f1f1f1f1\.\.\. /), r.stdout);
    assert.ok(has(r, 'NOTE', /PI_AGENT_DOCTOR_PROC_ROOT is set/), r.stdout);
    assert.ok(!has(r, 'NOTE', /this system has no \/proc/), r.stdout);
    const j = JSON.parse(doctor(pa, ['--json'], { [PROC_ROOT]: root }).stdout);
    assert.equal(j.host.pid, FAKE_PID + 1);
    assert.equal(j.host.count, 2);
    assert.equal(j.dataDir.path, hostData);
    assert.ok(Date.parse(j.host.startedAt) >= (btime + 1) * 1000 && Date.parse(j.host.startedAt) <= (btime + 10) * 1000, `startedAt ${j.host.startedAt}`);
    // only the older host: its start is exactly btime (0 ticks), whatever the clock rate of this machine is
    const solo = JSON.parse(doctor(pa, ['--json'], { [PROC_ROOT]: fakeProc([older], { btime }) }).stdout);
    assert.equal(solo.host.pid, FAKE_PID);
    assert.equal(solo.host.startedAt, new Date(btime * 1000).toISOString());
  });
  it('a conversation resumed since the host started counts: Omnigent writes its owner.pid again at every turn, in place, and the folder\'s own time does not move', () => {
    const btime = Math.floor(Date.now() / 1000) - 10 * 60;                  // the host started ten minutes ago (0 ticks after boot)
    const planted = (pa, data) => fakeProc([{ pid: FAKE_PID, ticks: 0, env: { HOME: path.join(pa, 'home'), OMNIGENT_CONFIG_HOME: path.join(pa, 'home', '.omnigent'), OMNIGENT_DATA_DIR: data } }], { btime });
    // made an hour ago, before the host started; its runner prepared it again two minutes ago and built no relay
    const resumed = install();
    conversation(resumed.data, 'antigravity', 'a1a1a1a1000000000000000000000001', { owner: process.pid, ownerAgeMs: 2 * 60_000, ageMs: 60 * 60_000 });
    const r = doctor(resumed.pa, [], { [PROC_ROOT]: planted(resumed.pa, resumed.data) });
    assert.equal(r.status, 1, r.stdout);
    assert.match(failText(r), /Antigravity conversation a1a1a1a1\.\.\. \(open, active 2 min ago\) has no tool_relay\.json: this conversation's engine has no Omnigent tools/);
    // the control: its owner.pid was written before the host started too, so it is older than the host and not judged
    const stale = install();
    conversation(stale.data, 'antigravity', 'a1a1a1a1000000000000000000000001', { owner: process.pid, ownerAgeMs: 60 * 60_000, ageMs: 60 * 60_000 });
    const old = doctor(stale.pa, [], { [PROC_ROOT]: planted(stale.pa, stale.data) });
    assert.equal(old.status, 0, old.stdout);
    assert.ok(has(old, 'NOTE', /^Antigravity: no conversation since the host started \(1 older one is not judged\)/), old.stdout);
  });
  it('a planted host with no OMNIGENT_DATA_DIR, on the owner\'s HOME where .omnigent is a link: FAIL, as on a real host; and nothing of its environment is printed', () => {
    const { pa, data } = install();
    const realHome = path.join(TMP, `planted-real-home-${counter}`);
    fs.mkdirSync(realHome);
    fs.symlinkSync(data, path.join(realHome, '.omnigent'));
    const root = fakeProc([{ pid: FAKE_PID, env: { HOME: realHome } }]);    // no OMNIGENT_CONFIG_HOME: the host is found through HOME/.omnigent, which is the install's
    for (const args of [[], ['--json']]) {
      const r = doctor(pa, args, { [PROC_ROOT]: root });
      assert.equal(r.status, 1, r.stdout);
    }
    const r = doctor(pa, [], { [PROC_ROOT]: root });
    assert.match(failText(r), /the host has no OMNIGENT_DATA_DIR: .*refuses a link/);
    assert.match(failText(r), /is a link to .*refusing to use/);
  });
  it('without the override the command does not look below any folder but /proc (the NOTE about the setting is absent)', () => {
    const { pa } = install();
    const r = doctor(pa, ['--no-host']);
    assert.ok(!has(r, 'NOTE', /PI_AGENT_DOCTOR_PROC_ROOT/), r.stdout);
    const hostLookup = doctor(pa, []);       // the real /proc of this machine: Linux finds no host of this temporary install
    assert.ok(!has(hostLookup, 'NOTE', /PI_AGENT_DOCTOR_PROC_ROOT/), hostLookup.stdout);
  });
  it('an empty PI_AGENT_DOCTOR_PROC_ROOT is the same as none; with --no-host or --data-dir the setting is not used, so it is not mentioned', () => {
    const { pa, data } = install();
    const empty = doctor(pa, [], { [PROC_ROOT]: '' });
    assert.ok(!has(empty, 'NOTE', /PI_AGENT_DOCTOR_PROC_ROOT/), empty.stdout);
    for (const args of [['--no-host'], ['--data-dir', data]]) {
      const r = doctor(pa, args, { [PROC_ROOT]: path.join(TMP, 'never-read') });
      assert.equal(r.status, 0, r.stdout);
      assert.ok(!has(r, 'NOTE', /PI_AGENT_DOCTOR_PROC_ROOT|\/proc/), r.stdout);
    }
  });
});

// The real thing, on the one platform that has no /proc: no override, no --no-host. Skipped on Linux, where the tests above
// stand in for it; the macOS job runs it.
describe('macOS itself: no /proc', { skip: process.platform !== 'darwin' }, () => {
  it('the host lookup says there is no /proc, checks the install\'s own folder, and exits 0', () => {
    const { pa, data } = install();
    const r = doctor(pa, [], {});
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'NOTE', /^this system has no \/proc, so the host process cannot be inspected; the install's own folder is checked instead$/), r.stdout);
    assert.ok(!has(r, 'NOTE', /PI_AGENT_DOCTOR_PROC_ROOT/), r.stdout);
    const j = JSON.parse(doctor(pa, ['--json'], {}).stdout);
    assert.equal(j.host, null);
    assert.equal(j.dataDir.path, data);
    assert.equal(j.dataDir.from, 'the install\'s own folder');
  });
});

test('the documentation of this command is where it says it is', () => {
  const doc = fs.readFileSync(path.join(HERE, '..', 'docs', 'OPERATIONS-GOTCHAS.md'), 'utf8');
  assert.match(doc, /^## 28\. /m, 'section 28 exists');
});

// The Omnigent tool of the plugin as the patch check sees it: lib/.../omnigent-0.23.0.dist-info, and bin/python, a shell script that
// stands in for the tool's interpreter running the patch step: it writes its arguments to args.txt, prints out.txt and exits with the
// number in code.txt. The step (PI_AGENT_HOME/bin/omnigent-apply-patches.py) only has to be there. Every platform: /bin/sh.
const FIVE = ['omnigent-model-options-patch', 'omnigent-agy-onboarding-patch', 'omnigent-agy-model-switch-patch', 'omnigent-agy-rpc-port-patch', 'omnigent-agy-instructions-patch'];
const said = (name, text) => `[${name}] found omnigent under /somewhere\n[${name}] ${text}\n`;
const IN_PLACE = name => said(name, 'already patched -- no change');
function tool(pa, { out = FIVE.map(IN_PLACE).join(''), code = 0, step = true, installedAgoMs = 2 * 3600_000 } = {}) {
  const toolDir = path.join(pa, 'data', 'omnigent-plugin', 'uv', 'tools', 'omnigent');
  const site = path.join(toolDir, 'lib', 'python3.12', 'site-packages');
  const distInfo = path.join(site, 'omnigent-0.23.0.dist-info');
  fs.mkdirSync(distInfo, { recursive: true });
  const old = new Date(Date.now() - installedAgoMs);
  fs.utimesSync(distInfo, old, old);
  fs.mkdirSync(path.join(toolDir, 'bin'), { recursive: true });
  // code.txt "KILL": the stand-in kills itself with SIGKILL, as a step stopped by a signal ends
  fs.writeFileSync(path.join(toolDir, 'bin', 'python'), '#!/bin/sh\nd=$(dirname "$0")\nprintf \'%s\\n\' "$@" > "$d/args.txt"\ncat "$d/out.txt"\nc=$(cat "$d/code.txt")\n[ "$c" = KILL ] && kill -KILL $$\nexit "$c"\n', { mode: 0o755 });
  fs.writeFileSync(path.join(toolDir, 'bin', 'out.txt'), out);
  fs.writeFileSync(path.join(toolDir, 'bin', 'code.txt'), String(code));
  if (step) {
    fs.mkdirSync(path.join(pa, 'bin'), { recursive: true });
    fs.writeFileSync(path.join(pa, 'bin', 'omnigent-apply-patches.py'), '# a stand-in: the interpreter above never runs it\n');
  }
  const args = () => fs.readFileSync(path.join(toolDir, 'bin', 'args.txt'), 'utf8').trim().split('\n');
  return { toolDir, site, args };
}

describe('the Omnigent patches of this kit: in place, and written before the host started (asked of the patch step with --check)', () => {
  it('all five in place: PASS; the step was asked with --check under the tool\'s own interpreter, and with nothing that writes', () => {
    const { pa } = install();
    const t = tool(pa);
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'PASS', /^the Omnigent patches of this kit are in place \(5\)$/), r.stdout);
    const args = t.args();
    assert.deepEqual(args.slice(0, 3), ['-I', '-B', path.join(pa, 'bin', 'omnigent-apply-patches.py')]);   // isolated, and no bytecode written
    assert.ok(args.includes('--check') && args.includes('--strict'), args.join(' '));
    assert.equal(args[args.indexOf('--tool-dir') + 1], t.toolDir);
    assert.equal(args[args.indexOf('--total-timeout') + 1], '45');          // the step ends within the 60 s that the doctor gives it
    assert.ok(!args.some(a => /running-host|ignore/.test(a)), `nothing that writes or skips the look for a host: ${args.join(' ')}`);
    const j = JSON.parse(doctor(pa, ['--no-host', '--json']).stdout);
    assert.deepEqual(j.patches, { checked: true, inPlace: [...FIVE].sort(), notInPlace: [], problems: [] });
  });
  it('one not in place: WARN that names it and what keeps it out, exit 0, and the RESULT points to the WARN lines', () => {
    const { pa } = install();
    tool(pa, { out: FIVE.map(n => n === 'omnigent-agy-model-switch-patch'
      ? said(n, 'omnigent 0.23.0 needs the patch (1 files: omnigent/harnesses/antigravity_native/bridge.py) -- --check, nothing written') : IN_PLACE(n)).join('') });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'WARN', /^an Omnigent patch of this kit is not in place yet \(omnigent-agy-model-switch-patch\): Pi Web writes them at a start at which nothing runs from this Omnigent\. A conversation of a native terminal \(Claude, Codex, Antigravity\) that is still open keeps a process of it running across a restart; Pi Web's log then says "NOT applied now"\. Close those conversations, then restart \(docs\/OPERATIONS-GOTCHAS\.md section 28, "The one restart"\)$/), r.stdout);
    assert.ok(!has(r, 'PASS', /patches of this kit are in place/), r.stdout);
    // the Linux unit runs the patch step as its ExecStartPre= (0.2.20), so the host is no longer named as started before it
    assert.doesNotMatch(r.stdout, /started again before Pi Web/);
    assert.match(r.stdout, /RESULT: nothing failed, but see the WARN lines\./);
    assert.deepEqual(JSON.parse(doctor(pa, ['--no-host', '--json']).stdout).patches.notInPlace, ['omnigent-agy-model-switch-patch']);
    const two = install();
    tool(two.pa, { out: FIVE.map(n => /onboarding|rpc-port/.test(n) ? said(n, '/x/bridge.py needs the patch (omnigent 0.23.0) -- --check, nothing written') : IN_PLACE(n)).join('') });
    assert.ok(has(doctor(two.pa), 'WARN', /^2 Omnigent patches of this kit are not in place yet \(omnigent-agy-onboarding-patch, omnigent-agy-rpc-port-patch\): /));
  });
  it('a problem of the step: WARN with its own line; and when it cannot be asked (no step, no interpreter): a NOTE, not checked; no Omnigent of the plugin: no word at all', () => {
    const { pa } = install();
    tool(pa, { code: 1, out: FIVE.filter(n => !/rpc-port/.test(n)).map(IN_PLACE).join('')
      + '[omnigent-apply-patches] omnigent-agy-rpc-port-patch.py: exit status 1\n[omnigent-apply-patches] not everything was applied: omnigent-agy-rpc-port-patch.py: exit 1\n' });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'WARN', /^asked whether the Omnigent patches of this kit are in place, the patch step reported a problem: omnigent-agy-rpc-port-patch\.py: exit status 1$/), r.stdout);
    assert.ok(!has(r, 'PASS', /patches of this kit are in place/), r.stdout);
    const bare = install();
    tool(bare.pa, { code: 1, out: '' });
    assert.ok(has(doctor(bare.pa), 'WARN', /reported a problem: it ended with exit status 1$/));
    // the patch said why (another Omnigent): its own last line follows the step's word; a long one is cut at 240 characters
    const why = install();
    const skip = "omnigent 0.24.0 is installed but this patch was validated against ['0.23.0'] -- SKIPPING. Check whether Antigravity conversations still log '(restricted /proc)'";
    tool(why.pa, { code: 1, out: FIVE.filter(n => !/rpc-port/.test(n)).map(IN_PLACE).join('') + said('omnigent-agy-rpc-port-patch', skip)
      + '[omnigent-apply-patches] omnigent-agy-rpc-port-patch.py: exit status 1\n[omnigent-apply-patches] not everything was applied: omnigent-agy-rpc-port-patch.py: exit 1\n' });
    const w = doctor(why.pa);
    const esc = text => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    assert.ok(has(w, 'WARN', new RegExp('reported a problem: omnigent-agy-rpc-port-patch\\.py: exit status 1 \\(its last line: ' + esc(skip) + '\\)$')), w.stdout);
    assert.deepEqual(JSON.parse(doctor(why.pa, ['--no-host', '--json']).stdout).patches.problems, [`omnigent-agy-rpc-port-patch.py: exit status 1 (its last line: ${skip})`]);
    const long = install();
    tool(long.pa, { code: 1, out: said('omnigent-agy-rpc-port-patch', 'x'.repeat(300)) + '[omnigent-apply-patches] omnigent-agy-rpc-port-patch.py: exit status 1\n' });
    assert.ok(has(doctor(long.pa), 'WARN', new RegExp(`exit status 1 \\(its last line: x{239}\u2026\\)$`)));
    // stopped by a signal, and an output beyond what the doctor reads (1 MiB): said so, not taken for an answer
    const killed = install();
    tool(killed.pa, { code: 'KILL', out: '' });
    assert.ok(has(doctor(killed.pa), 'WARN', /reported a problem: it was stopped \(SIGKILL\)$/));
    const flood = install();
    tool(flood.pa, { out: `${'y'.repeat(1023)}\n`.repeat(1100) });
    const fl = doctor(flood.pa);
    assert.ok(has(fl, 'NOTE', /^the Omnigent patches of this kit were not checked: the patch step could not be run \(ENOBUFS\)$/), fl.stdout);
    assert.ok(!has(fl, 'PASS', /patches of this kit are in place/), fl.stdout);
    const noStep = install();
    tool(noStep.pa, { step: false });
    assert.ok(has(doctor(noStep.pa), 'NOTE', /^the Omnigent patches of this kit were not checked: the patch step of this kit is not installed \(/));
    const noPython = install();
    const t = tool(noPython.pa);
    fs.rmSync(path.join(t.toolDir, 'bin', 'python'));
    const np = doctor(noPython.pa);
    assert.ok(has(np, 'NOTE', /^the Omnigent patches of this kit were not checked: the Omnigent of the plugin has no interpreter at /), np.stdout);
    assert.equal(JSON.parse(doctor(noPython.pa, ['--no-host', '--json']).stdout).patches.checked, false);
    const none = install();
    const plain = doctor(none.pa);
    assert.ok(!levels(plain).some(l => /patches/.test(l.text)), plain.stdout);
    assert.equal(JSON.parse(doctor(none.pa, ['--no-host', '--json']).stdout).patches, undefined);
  });
  it('the host started before a patch last wrote a file of the tool: WARN, it runs the code it loaded; started after: PASS; a file without .orig beside it does not count', () => {
    const btime = Math.floor(Date.now() / 1000) - 10 * 60;                  // the host started ten minutes ago (0 ticks after boot)
    const make = (writtenAgoMs, atMs = null) => {
      const { pa, data } = install();
      const t = tool(pa);
      const dir = path.join(t.site, 'omnigent', 'harnesses', 'antigravity_native');
      fs.mkdirSync(dir, { recursive: true });
      const patched = path.join(dir, 'bridge.py');
      fs.writeFileSync(patched, '# patched\n');
      fs.writeFileSync(`${patched}.orig`, '# as shipped\n');
      const at = new Date(atMs ?? Math.floor((Date.now() - writtenAgoMs) / 1000) * 1000);   // whole seconds: a file time keeps them exactly
      fs.utimesSync(patched, at, at);
      const other = path.join(dir, 'models.py');                               // newer, but no patch wrote it (no .orig)
      fs.writeFileSync(other, '# not patched\n');
      const root = fakeProc([{ pid: FAKE_PID, ticks: 0, env: { HOME: path.join(pa, 'home'), OMNIGENT_CONFIG_HOME: path.join(pa, 'home', '.omnigent'), OMNIGENT_DATA_DIR: data } }], { btime });
      return { pa, root, at };
    };
    const stale = make(2 * 60_000);
    const r = doctor(stale.pa, [], { [PROC_ROOT]: stale.root });
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'WARN', /^the host started \(.* UTC\) before the Omnigent patches were last written \(.* UTC\): it runs what it loaded at its start until it is restarted \(docs\/OPERATIONS-GOTCHAS\.md section 28, "The one restart"\)$/), r.stdout);
    assert.ok(has(r, 'PASS', /the host started after the plugin's Omnigent 0\.23\.0 was installed/), 'the Omnigent itself is older than the host');
    const fresh = make(60 * 60_000);
    const f = doctor(fresh.pa, [], { [PROC_ROOT]: fresh.root });
    assert.ok(has(f, 'PASS', /^the host started after the Omnigent patches were written$/), f.stdout);
    assert.ok(!has(f, 'WARN', /patches were last written/), f.stdout);
    const j = JSON.parse(doctor(fresh.pa, ['--json'], { [PROC_ROOT]: fresh.root }).stdout);
    assert.equal(j.patches.writtenAt, fresh.at.toISOString());
    // the 5 s that a host may take to start after Pi Web wrote: written 4 s after the host started is still PASS, 6 s is WARN
    const near = make(0, (btime + 4) * 1000);
    assert.ok(has(doctor(near.pa, [], { [PROC_ROOT]: near.root }), 'PASS', /^the host started after the Omnigent patches were written$/));
    const past = make(0, (btime + 6) * 1000);
    assert.ok(has(doctor(past.pa, [], { [PROC_ROOT]: past.root }), 'WARN', /before the Omnigent patches were last written/));
  });
});

// 0.2.24: `pi-agent prune-speech-models` and the doctor's hint. A stand-in PASEO_HOME (<data>/pi-paseo/daemon) with the
// files Paseo keeps next to the models, and a stand-in models folder as an earlier Agent Connect left it.
describe('leftover speech models: the doctor\'s hint and `pi-agent prune-speech-models` (0.2.24)', () => {
  const MODEL_BYTES = 300_000 + 200_000 + 1234;
  function paseo(o = {}) {
    const { pa } = install();
    const daemon = path.join(pa, 'data', 'pi-paseo', 'daemon');
    fs.mkdirSync(daemon, { recursive: true, mode: 0o700 });
    if (o.config !== undefined) fs.writeFileSync(path.join(daemon, 'config.json'), typeof o.config === 'string' ? o.config : JSON.stringify(o.config), { mode: 0o600 });
    for (const keep of ['server-id', 'daemon-keypair.json', 'daemon.log']) fs.writeFileSync(path.join(daemon, keep), `keep ${keep}\n`, { mode: 0o600 });
    const models = path.join(daemon, 'models');
    fs.mkdirSync(models);
    fs.writeFileSync(path.join(models, 'other-file'), 'not a speech model folder\n');
    const speech = path.join(models, 'local-speech');
    if (o.models !== false) {
      fs.mkdirSync(path.join(speech, '.downloads'), { recursive: true });
      fs.mkdirSync(path.join(speech, 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8'));
      fs.writeFileSync(path.join(speech, '.downloads', 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8.tar.bz2'), Buffer.alloc(300_000, 1));
      fs.writeFileSync(path.join(speech, 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8', 'encoder.int8.onnx'), Buffer.alloc(200_000, 2));
      fs.writeFileSync(path.join(speech, 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8', 'tokens.txt'), Buffer.alloc(1234, 3));
    }
    return { pa, daemon, models, speech };
  }
  const OFF = { features: { dictation: { enabled: false } } };
  function prune(pa, args = [], o = {}) {
    const r = spawnSync(process.execPath, [DOCTOR, 'prune-speech-models', ...args], { env: { PATH: process.env.PATH, PI_AGENT_HOME: pa, ...(o.env || {}) }, input: o.input ?? '', encoding: 'utf8', timeout: 30_000 });
    assert.equal(r.signal, null, `the command did not finish (${r.signal})`);
    return r;
  }
  // everything of the stand-in PASEO_HOME except the speech folder, with its bytes: none of it may change
  function others(daemon) {
    const seen = {};
    const walk = dir => {
      for (const name of fs.readdirSync(dir)) {
        const p = path.join(dir, name);
        if (p === path.join(daemon, 'models', 'local-speech')) continue;
        const st = fs.lstatSync(p);
        if (st.isDirectory()) walk(p);
        else seen[path.relative(daemon, p)] = st.isSymbolicLink() ? `link:${fs.readlinkSync(p)}` : fs.readFileSync(p, 'utf8');
      }
    };
    walk(daemon);
    return seen;
  }

  it('dictation off and the folder there: the doctor gives a NOTE with the size and the command, and exits as before', () => {
    const { pa } = paseo({ config: OFF });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'NOTE', /local-speech holds 501\.2 kB of Paseo speech models that an earlier Agent Connect downloaded; voice dictation is off, so nothing reads them\. To free the space, run `pi-agent prune-speech-models`/), r.stdout);
    const j = JSON.parse(doctor(pa, ['--no-host', '--json']).stdout);
    assert.equal(j.speechModels.bytes, MODEL_BYTES);
    assert.equal(j.speechModels.dictationOff, true);
  });
  it('no hint when dictation is on, not set, or the folder is not there', () => {
    for (const config of [{ features: { dictation: { enabled: true } } }, {}, undefined]) {
      const { pa } = paseo({ config });
      const r = doctor(pa);
      assert.ok(!has(r, 'NOTE', /speech models/), JSON.stringify(config) + r.stdout);
    }
    const { pa } = paseo({ config: OFF, models: false });
    assert.ok(!has(doctor(pa), 'NOTE', /speech models/));
  });
  it('shows the size first; --dry-run, no answer and any answer but "yes" remove nothing', () => {
    const { pa, daemon, speech } = paseo({ config: OFF });
    const before = others(daemon);
    const dry = prune(pa, ['--dry-run']);
    assert.equal(dry.status, 0, dry.stderr);
    assert.match(dry.stdout, /501\.2 kB \(501234 bytes\) in 3 files: Paseo speech models/);
    assert.match(dry.stdout, /--dry-run: nothing removed\./);
    for (const input of ['', 'no\n', 'y\n', 'YES please\n']) {
      const r = prune(pa, [], { input });
      assert.equal(r.status, 1, JSON.stringify(input));
      assert.match(r.stdout, /501\.2 kB[\s\S]*Type yes to remove this folder: [\s\S]*Not confirmed; nothing removed\./);
      assert.ok(fs.existsSync(path.join(speech, '.downloads', 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8.tar.bz2')));
    }
    assert.deepEqual(others(daemon), before);
  });
  it('"yes" removes the folder and nothing else; --yes does without asking; then there is nothing to remove', () => {
    for (const how of [{ input: 'yes\n' }, { args: ['--yes'] }]) {
      const { pa, daemon, models, speech } = paseo({ config: OFF });
      const before = others(daemon);
      const r = prune(pa, how.args || [], { input: how.input });
      assert.equal(r.status, 0, r.stderr + r.stdout);
      assert.match(r.stdout, /Removed .*local-speech \(501\.2 kB\)\./);
      assert.equal(fs.existsSync(speech), false);
      assert.ok(fs.statSync(models).isDirectory(), 'models/ itself stays');
      assert.deepEqual(others(daemon), before, 'config.json, the identity files, the log and models/other-file are unchanged');
      const again = prune(pa, ['--yes']);
      assert.equal(again.status, 0);
      assert.match(again.stdout, /^Nothing to remove: there is no .*local-speech\.\n$/);
      assert.ok(!has(doctor(pa), 'NOTE', /speech models/));
    }
  });
  it('refuses, and removes nothing, when dictation is on or cannot be shown to be off', () => {
    const cases = [
      [{ features: { dictation: { enabled: true } } }, {}, /voice dictation is on \(features\.dictation\.enabled is true/],
      [{ features: { dictation: { enabled: 'on' } } }, {}, /voice dictation is on/],
      [{ features: { dictation: { enabled: 'maybe' } } }, {}, /not a value Paseo reads as off/],
      [{ features: {} }, {}, /not set in Paseo's settings, and Paseo's default is dictation on/],
      [undefined, {}, /there is no .*config\.json yet, and Paseo's default is dictation on/],
      ['{ not json', {}, /cannot be read as Paseo's settings/],
      [OFF, { PASEO_DICTATION_ENABLED: 'true' }, /PASEO_DICTATION_ENABLED is set to on/],
      [OFF, { PASEO_DICTATION_ENABLED: 'later' }, /PASEO_DICTATION_ENABLED is set to a value Paseo does not read as off/],
      [{ features: { dictation: { enabled: false }, voiceMode: { enabled: true } } }, {}, /voice mode is turned on/],
      [OFF, { PASEO_VOICE_MODE_ENABLED: '1' }, /voice mode is turned on/],
    ];
    for (const [config, env, why] of cases) {
      const { pa, daemon, speech } = paseo({ config });
      const before = others(daemon);
      const r = prune(pa, ['--yes'], { env });
      assert.equal(r.status, 1, `${JSON.stringify(config)} ${JSON.stringify(env)}: ${r.stdout}`);
      assert.match(r.stderr, /refused, nothing removed/);
      assert.match(r.stderr, why);
      assert.equal(fs.readdirSync(speech).length, 2, 'the models are all still there');
      assert.deepEqual(others(daemon), before);
    }
    // what Paseo reads first decides: the environment turning it off wins over the file, as in Paseo
    const { pa, speech } = paseo({ config: { features: { dictation: { enabled: true } } } });
    const r = prune(pa, ['--yes'], { env: { PASEO_DICTATION_ENABLED: '0' } });
    assert.equal(r.status, 0, r.stderr);
    assert.equal(fs.existsSync(speech), false);
  });
  it('never goes through a link: a link on the way is refused, a link inside is removed as a link and its target stays', () => {
    const outside = path.join(TMP, `outside-${++counter}`);
    fs.mkdirSync(outside);
    fs.writeFileSync(path.join(outside, 'precious'), 'keep me\n');
    // local-speech itself a link
    const a = paseo({ config: OFF, models: false });
    fs.symlinkSync(outside, a.speech);
    const ra = prune(a.pa, ['--yes']);
    assert.equal(ra.status, 1);
    assert.match(ra.stderr, /local-speech is a link; nothing below a link is removed/);
    assert.ok(!has(doctor(a.pa), 'NOTE', /speech models/));
    // models a link
    const b = paseo({ config: OFF, models: false });
    fs.rmSync(b.models, { recursive: true });
    fs.mkdirSync(path.join(outside, 'local-speech'));
    fs.symlinkSync(outside, b.models);
    const rb = prune(b.pa, ['--yes']);
    assert.equal(rb.status, 1);
    assert.match(rb.stderr, /models is a link/);
    assert.ok(fs.existsSync(path.join(outside, 'local-speech')));
    // links inside the folder: to a folder and to a file outside
    const c = paseo({ config: OFF });
    fs.symlinkSync(outside, path.join(c.speech, 'to-outside-dir'));
    fs.symlinkSync(path.join(outside, 'precious'), path.join(c.speech, 'to-outside-file'));
    const rc = prune(c.pa, ['--yes']);
    assert.equal(rc.status, 0, rc.stderr);
    assert.equal(fs.existsSync(c.speech), false);
    assert.equal(fs.readFileSync(path.join(outside, 'precious'), 'utf8'), 'keep me\n');
    assert.ok(fs.existsSync(path.join(outside, 'local-speech')));
  });
  it('a folder of another kind in its place is refused; a wrong argument is a usage error; it is reachable as `pi-agent prune-speech-models`', () => {
    const f = paseo({ config: OFF, models: false });
    fs.writeFileSync(f.speech, 'a file, not the folder');
    const rf = prune(f.pa, ['--yes']);
    assert.equal(rf.status, 1);
    assert.match(rf.stderr, /local-speech is a file, not a directory/);
    assert.equal(fs.readFileSync(f.speech, 'utf8'), 'a file, not the folder');
    const bad = prune(f.pa, ['--force']);
    assert.equal(bad.status, 2);
    assert.match(bad.stderr, /usage: pi-agent prune-speech-models \[--dry-run\] \[--yes\]/);
    const none = spawnSync(process.execPath, [DOCTOR, 'prune-speech-models'], { env: { PATH: process.env.PATH }, encoding: 'utf8', timeout: 30_000 });
    assert.equal(none.status, 2);
    const { pa, speech } = paseo({ config: OFF });
    const env = { PATH: process.env.PATH, PI_AGENT_HOME: pa };
    const help = spawnSync('bash', [path.join(BIN, 'pi-agent'), 'prune-speech-models', '--help'], { env, encoding: 'utf8', timeout: 30_000 });
    assert.equal(help.status, 0, help.stderr);
    assert.match(help.stdout, /usage: pi-agent prune-speech-models/);
    const dry = spawnSync('bash', [path.join(BIN, 'pi-agent'), 'prune-speech-models', '--dry-run'], { env, encoding: 'utf8', timeout: 30_000 });
    assert.equal(dry.status, 0, dry.stderr);
    assert.match(dry.stdout, /nothing removed/);
    assert.ok(fs.existsSync(speech));
    const yes = spawnSync('bash', [path.join(BIN, 'pi-agent-doctor'), 'prune-speech-models', '--yes'], { env, encoding: 'utf8', timeout: 30_000 });
    assert.equal(yes.status, 0, yes.stderr);
    assert.equal(fs.existsSync(speech), false);
  });
});
