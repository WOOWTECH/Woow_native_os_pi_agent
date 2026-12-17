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
    assert.match(usage.stdout, /\|doctor\}/);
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
    conversation(other, 'pi', 'aaaaaaaa-1111', { owner: process.pid, relay: 'ok' });
    const r = doctor(pa, ['--data-dir', other]);
    assert.equal(r.status, 0, r.stdout);
    assert.match(r.stdout, new RegExp(`data directory: ${other.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')} \\(--data-dir\\)`));
    assert.ok(has(r, 'PASS', /Pi conversation aaaaaaaa\.\.\. \(open/));
  });
});

describe('the conversations', () => {
  it('open, with its relay and Codex with omnigent ready: PASS in all three engines', () => {
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de-0001', { owner: process.pid, relay: 'ok', mcp: MCP_READY });
    conversation(data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, relay: 'ok' });
    conversation(data, 'antigravity', 'a9a9a9a9-0003', { owner: process.pid, relay: 'ok' });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    for (const label of ['Codex', 'Pi', 'Antigravity']) assert.ok(has(r, 'PASS', new RegExp(`${label} conversation .*has tool_relay\\.json \\(mode 0600, \\d+ B`)), `${label}\n${r.stdout}`);
    assert.ok(has(r, 'PASS', /Codex conversation .*the MCP server omnigent is ready \(mcp_startup\.json, 2 servers reported\)/));
    assert.match(r.stdout, /RESULT: ok/);
    assert.equal(levels(r).filter(l => l.level === 'FAIL').length, 0);
  });
  it('open for minutes, no relay: FAIL in each engine; a conversation that only just started: NOTE', () => {
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de-0001', { owner: process.pid, ownerAgeMs: 300_000, ageMs: 200_000, mcp: MCP_READY });
    conversation(data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, ownerAgeMs: 300_000, ageMs: 200_000 });
    conversation(data, 'antigravity', 'a9a9a9a9-0003', { owner: process.pid, ownerAgeMs: 5_000, ageMs: 4_000 });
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
    conversation(data, 'codex', 'eeeeeeee-ended', { owner: gone.pid ?? 999999, ageMs: 60_000, mcp: MCP_READY });
    const r = doctor(pa);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'NOTE', /Codex conversation eeeeeeee\.\.\. \(ended, active .*has no tool_relay\.json; the runner removes it when a conversation ends/), r.stdout);
    conversation(data, 'codex', 'bbbbbbbb-open0', { owner: process.pid, ageMs: 90_000, ownerAgeMs: 400_000, relay: 'ok', mcp: MCP_READY });
    const both = doctor(pa);
    assert.equal(both.status, 0, both.stdout);
    assert.ok(has(both, 'PASS', /Codex conversation bbbbbbbb\.\.\. \(open/), both.stdout);
    assert.ok(!both.stdout.includes('eeeeeeee'), 'the ended one is not the one judged while another is open');
  });
  it('without owner.pid (an older Omnigent made the folder): recent activity counts as open, --recent moves the line', () => {
    const { pa, data } = install();
    conversation(data, 'pi', 'p1p1p1p1-0002', { ageMs: 20 * 60_000 });
    assert.equal(doctor(pa).status, 0);
    assert.equal(doctor(pa, ['--no-host', '--recent', '30']).status, 1);
    const recent = conversation(data, 'antigravity', 'a9a9a9a9-0003', { ageMs: 2 * 60_000 });
    assert.ok(fs.existsSync(recent));
    const r = doctor(pa);
    assert.equal(r.status, 1);
    assert.ok(has(r, 'FAIL', /Antigravity conversation .* has no tool_relay\.json/), r.stdout);
  });
  it('a relay that is not what the runner writes: link, named pipe, directory, empty file; a wide mode is a WARN', () => {
    const cases = { link: /is a link, not a file/, fifo: /is a named pipe, not a file/, dir: /is a directory, not a file/, empty: /is empty/ };
    for (const [kind, expected] of Object.entries(cases)) {
      const { pa, data } = install();
      conversation(data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, relay: kind });
      const r = doctor(pa);      // a named pipe would hang the command if it were opened: run() ends it with a failure after 30 s
      assert.equal(r.status, 1, `${kind}\n${r.stdout}`);
      assert.match(failText(r), expected, kind);
    }
    const { pa, data } = install();
    conversation(data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, relay: 'wide' });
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
      conversation(data, 'codex', 'c0dec0de-0001', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 300_000, relay: 'ok', mcp });
      const r = doctor(pa);
      assert.equal(r.status, status, `${name}\n${r.stdout}`);
      assert.match(r.stdout.split('\n').filter(l => /codex|Codex/.test(l) && /mcp|MCP/.test(l)).join('\n'), re, name);
    }
    // young: still starting is not yet a failure
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de-0001', { owner: process.pid, ownerAgeMs: 4_000, ageMs: 3_000, relay: 'ok', mcp: { omnigent: { status: 'starting', error: null } } });
    const young = doctor(pa);
    assert.equal(young.status, 0, young.stdout);
    assert.ok(has(young, 'WARN', /omnigent is still starting; run this again in a moment/));
    // no mcp_startup.json at all: FAIL once the conversation is old enough, and only for Codex (Pi and Antigravity have none)
    const none = install();
    conversation(none.data, 'codex', 'c0dec0de-0001', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 300_000, relay: 'ok' });
    conversation(none.data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 300_000, relay: 'ok' });
    const missing = doctor(none.pa);
    assert.equal(missing.status, 1);
    assert.match(failText(missing), /Codex conversation .* has no mcp_startup\.json/);
    assert.ok(!/Pi conversation .*mcp_startup/.test(missing.stdout));
  });
  it('judges the newest conversation that is open, not an older one, and ignores the .locks folder', () => {
    const { pa, data } = install();
    conversation(data, 'pi', 'p1p1p1p1-old0', { owner: process.pid, ownerAgeMs: 900_000, ageMs: 800_000, relay: 'ok' });
    conversation(data, 'pi', 'p1p1p1p1-new0', { owner: process.pid, ownerAgeMs: 400_000, ageMs: 100_000 });     // newer, open, no relay
    fs.mkdirSync(path.join(data, 'pi-native', '.locks'), { mode: 0o700 });
    const r = doctor(pa);
    assert.equal(r.status, 1);
    assert.ok(has(r, 'FAIL', /Pi conversation p1p1p1p1\.\.\. .* has no tool_relay\.json/), r.stdout);
    const json = JSON.parse(doctor(pa, ['--no-host', '--json']).stdout);
    assert.equal(json.engines.pi.conversation.considered, 2);
  });
});

describe('what it never says, and never opens', () => {
  it('--json: exactly the documented fields, and no planted secret', () => {
    const { pa, data } = install();
    conversation(data, 'codex', 'c0dec0de-0001', { owner: process.pid, relay: 'ok', mcp: MCP_READY });
    conversation(data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, relay: 'ok' });
    const r = doctor(pa, ['--no-host', '--json']);
    assert.equal(r.status, 0, r.stdout);
    const j = JSON.parse(r.stdout);
    assert.equal(j.schema, 'pi-agent-doctor/v1');
    assert.equal(j.ok, true);
    const subset = (o, allowed, name) => assert.deepEqual(Object.keys(o).filter(k => !allowed.includes(k)), [], name);
    subset(j, ['schema', 'piHome', 'host', 'dataDir', 'engines', 'checks', 'ok', 'installed'], 'top level');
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
    conversation(data, 'codex', 'c0dec0de-0001', { owner: process.pid, relay: 'ok', mcp: MCP_READY });
    conversation(data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, relay: 'ok' });
    conversation(data, 'antigravity', 'a9a9a9a9-0003', { owner: process.pid, relay: 'wide' });
    const env = { PATH: process.env.PATH, PI_AGENT_HOME: pa, SPY_LOG: log };
    for (const args of [['--no-host'], ['--no-host', '--json']]) {
      const r = spawnSync(process.execPath, ['--import', pathToFileURL(spy).href, DOCTOR, ...args], { env, encoding: 'utf8', timeout: 30_000 });
      assert.equal(r.status, 0, r.stderr + r.stdout);
      assert.ok(r.stdout.includes('tool_relay.json'), 'the run did look at the relay files');
      for (const secret of SECRETS) assert.ok(!r.stdout.includes(secret) && !r.stderr.includes(secret));
    }
    assert.ok(!fs.existsSync(log) || fs.readFileSync(log, 'utf8') === '', `the command opened a relay file:\n${fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : ''}`);
    // the control: the same spy sees a plain read of such a file
    const target = path.join(data, 'pi-native', 'p1p1p1p1-0002', 'tool_relay.json');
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
    conversation(hostData, 'pi', 'p1p1p1p1-0002', { owner: process.pid, relay: 'ok', ageMs: 100 });            // since the host started
    conversation(hostData, 'codex', 'c0dec0de-0001', { owner: process.pid, relay: 'ok', mcp: MCP_READY, ageMs: 3 * 3600_000 });   // before it
    const r = doctor(pa, []);
    assert.equal(r.status, 0, r.stdout);
    assert.ok(has(r, 'PASS', new RegExp(`the host of this install is running \\(pid ${host.pid}, started`)), r.stdout);
    assert.ok(has(r, 'PASS', /the host has OMNIGENT_DATA_DIR set, to an absolute path/));
    assert.match(r.stdout, new RegExp(`data directory: ${hostData.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')} \\(OMNIGENT_DATA_DIR of the host\\)`));
    assert.ok(has(r, 'PASS', /Pi conversation p1p1p1p1\.\.\. /), r.stdout);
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
    conversation(data, 'pi', 'p1p1p1p1-0002', { owner: process.pid, relay: 'ok' });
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

test('the documentation of this command is where it says it is', () => {
  const doc = fs.readFileSync(path.join(HERE, '..', 'docs', 'OPERATIONS-GOTCHAS.md'), 'utf8');
  assert.match(doc, /^## 28\. /m, 'section 28 exists');
});
