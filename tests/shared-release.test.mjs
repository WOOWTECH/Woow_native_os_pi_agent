// The official shared Runtime channel through install.sh itself: download and
// verification with no cache, release/rollback/recover, the read-only default
// install of an official home, and the helper migrations of `wire`.
//
// Real archives and Pi Web are needed for the release cases:
//   SHARED_RELEASE_ARCHIVES  directory holding the official 0.1.5 and 0.1.6 tgz
//   PI_SHARED_SDK_ROOT       a Pi Web tree with node_modules/@earendil-works/pi-coding-agent
// Dependencies come from the network into each home's own npm cache, or, with
// PI_OFFLINE=1, from the prepared cache in PI_AGENT_NPM_CACHE. An inherited
// npm_config_cache pointing at the user's ~/.npm must never be used. The download itself
// goes through a stand-in curl on PATH that serves those archives, so the
// installer's real fetch path runs without depending on GitHub here.
// With PA_TEST_REQUIRE_REAL=1 (CI) a missing input fails instead of skipping.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';

const repo = path.resolve(import.meta.dirname, '..');
const archives = process.env.SHARED_RELEASE_ARCHIVES;
const sdkRoot = process.env.PI_SHARED_SDK_ROOT;
const missing = !(archives && sdkRoot) && 'needs SHARED_RELEASE_ARCHIVES and PI_SHARED_SDK_ROOT';
if (missing && process.env.PA_TEST_REQUIRE_REAL === '1') throw new Error(missing);
const offline = process.env.PI_OFFLINE === '1';
const official = 'https://github.com/WOOWTECH/pi-agent-shared-runtime/releases/download';
const catalog = JSON.parse(fs.readFileSync(path.join(repo, 'lib/shared-releases.json')));
const pins = Object.fromEntries(catalog.releases.map(row => [row.version, row]));
const archiveName = version => 'woowtech-pi-agent-shared-runtime-' + version + '.tgz';
const guarded = {
  'pi-agent-share-state.mjs': '806825acdf8a791bc29d1c1398023ffd0bcf9da207938dc0f15e46e1191c890e',
  'pi-agent-shared-session.mjs': 'aeed85417aa2ca8c7be539f4c91250e4b56cda66c452abd0056450ff3e02e90d',
};
const fixtures = path.join(repo, 'tests/fixtures/shared-helpers');
const fixtureSha = {
  'v0.2.0/pi-agent-share-state.mjs': '458cde4906934c47a4d8fb9c25ab2e6cf538583305f75883aa0161fd91489c91',
  'v0.2.7/pi-agent-share-state.mjs': 'c071a787a1f7a1b4ff07e223b74dd297b3029a950408a5d59147040777c4b491',
  'v0.2.21/pi-agent-share-state.mjs': '8ff9356da7037fa9a66e99721a897c38fe2dd27508ba9755228d5bbc8183ad6e',
  'v0.2.21/pi-agent-shared-session.mjs': '1092ecb2330542175dfd700b8a2c9c219fbdc8c8825a00a1113e259decab6001',
};
const sha = data => createHash('sha256').update(data).digest('hex');
const digest = file => sha(fs.readFileSync(file));

const tmp = fs.mkdtempSync(path.join(process.env.TMPDIR || os.tmpdir(), 'shared-release-'));
test.after(() => {
  // Retained Runtime versions are left read-only by npm in places.
  spawnSync('chmod', ['-R', 'u+w', tmp]);
  fs.rmSync(tmp, { recursive: true, force: true });
});

// One scoped Node for every home, laid out like PI_AGENT_HOME/node.
const nodeDir = path.join(tmp, 'node');
fs.mkdirSync(path.join(nodeDir, 'bin'), { recursive: true });
fs.symlinkSync(process.execPath, path.join(nodeDir, 'bin/node'));
const npm = path.join(path.dirname(process.execPath), 'npm');
if (fs.existsSync(npm)) fs.symlinkSync(fs.realpathSync(npm), path.join(nodeDir, 'bin/npm'));

// The user's own HOME. Nothing here may be written, ~/.npm in particular.
const userHome = path.join(tmp, 'user-home');
fs.mkdirSync(userHome);

// Stand-in curl: notes each call, serves the requested official asset from
// SHARED_RELEASE_ARCHIVES, a damaged copy with FAKE_CURL=tamper, or fails with
// FAKE_CURL=refuse (a call that must not happen).
const fakebin = path.join(tmp, 'fakebin');
const curlLog = path.join(tmp, 'curl.log');
fs.mkdirSync(fakebin);
fs.writeFileSync(path.join(fakebin, 'curl'), `#!/bin/bash
printf '%s\\n' "$*" >> "$FAKE_CURL_LOG"
out=""; url=""
while [ $# -gt 0 ]; do
  case "$1" in -o) out="$2"; shift ;; https://*) url="$1" ;; esac
  shift
done
[ "\${FAKE_CURL:-serve}" != refuse ] || { echo 'curl: (6) not expected here' >&2; exit 6; }
src="$FAKE_CURL_DIR/\${url##*/}"
[ -n "$out" ] && [ -f "$src" ] || { echo "curl: (22) 404 \${url}" >&2; exit 22; }
cp "$src" "$out"
[ "\${FAKE_CURL:-serve}" != tamper ] || printf 'x' >> "$out"
`, { mode: 0o755 });

function environment(extra = {}) {
  const env = { ...process.env };
  for (const key of ['PI_AGENT_ASSET_CACHE', 'PI_AGENT_SHARED_CHANNEL', 'PI_AGENT_SHARED_RELEASE_DIR', 'PI_AGENT_ANTIGRAVITY',
    'PI_AGENT_NPM_CACHE'])
    delete env[key];
  for (const key of Object.keys(env)) if (key.toLowerCase() === 'npm_config_cache') delete env[key];
  // A user whose npm configuration names ~/.npm.
  const npmHome = path.join(userHome, '.npm');
  const prepared = offline && process.env.PI_AGENT_NPM_CACHE ? { PI_AGENT_NPM_CACHE: process.env.PI_AGENT_NPM_CACHE } : {};
  return { ...env, HOME: userHome, PATH: fakebin + ':' + process.env.PATH, FAKE_CURL_LOG: curlLog,
    FAKE_CURL_DIR: archives || '/nonexistent', PI_AGENT_MIN_FREE_MB: '0', npm_config_cache: npmHome,
    NPM_CONFIG_CACHE: npmHome, ...prepared, ...extra };
}

function makeHome(name, { piweb = true, node = true } = {}) {
  const home = path.join(tmp, name);
  fs.mkdirSync(home);
  if (node) fs.symlinkSync(nodeDir, path.join(home, 'node'));
  if (piweb) {
    const scope = path.join(home, 'piweb/lib/node_modules/@agegr');
    fs.mkdirSync(scope, { recursive: true });
    fs.symlinkSync(sdkRoot, path.join(scope, 'pi-web'));
  }
  return home;
}

function run(home, args, extra = {}) {
  const r = spawnSync('bash', [path.join(repo, 'install.sh'), ...args], {
    cwd: repo, encoding: 'utf8', timeout: 400000, env: environment({ PI_AGENT_HOME: home, ...extra }),
  });
  return { ...r, events: events(r.stdout) };
}

// The same functions main() runs, from the installer itself.
function source(home, script, extra = {}) {
  const r = spawnSync('bash', ['-c', 'source ./install.sh; ' + script], {
    cwd: repo, encoding: 'utf8', timeout: 400000, env: environment({ PI_AGENT_HOME: home, ...extra }),
  });
  return { ...r, events: events(r.stdout) };
}

function events(stdout) {
  return (stdout || '').split('\n').filter(line => line.startsWith('{"phase"')).map(line => JSON.parse(line));
}

function ok(r, label) {
  assert.equal(r.status, 0, label + ' failed: ' + (r.stderr || '').slice(-1500) + (r.stdout || '').slice(-500));
  return r;
}

function expectProbes(r, version, phases) {
  assert.deepEqual(r.events.map(e => e.phase), phases, JSON.stringify(r.events));
  for (const e of r.events)
    assert.deepEqual([e.loaded, e.channel, e.sha256], [version, 'release', pins[version].sha256]);
}

const liveVersion = home => JSON.parse(fs.readFileSync(path.join(home, 'shared-runtime/package.json'))).version;
const sharedEntries = home => fs.readdirSync(home).filter(name => name.startsWith('.shared-')).sort();
const curlCalls = () => fs.existsSync(curlLog) ? fs.readFileSync(curlLog, 'utf8').split('\n').filter(Boolean) : [];
const resetCurl = () => fs.rmSync(curlLog, { force: true });
const leftovers = home => fs.existsSync(path.join(home, 'tmp'))
  ? fs.readdirSync(path.join(home, 'tmp')).filter(name => name.startsWith('shared-release-')) : [];

function historyFiles(home) {
  const history = path.join(home, '.shared-helper-history');
  if (!fs.existsSync(history)) return [];
  const out = [];
  for (const change of fs.readdirSync(history))
    for (const name of fs.readdirSync(path.join(history, change)))
      if (fs.lstatSync(path.join(history, change, name)).isFile()) out.push(path.join(history, change, name));
  return out.sort();
}

// An Antigravity installation: the bundled candidate unpacked as the live
// Runtime. `wire` only publishes helpers, so no dependency tree is needed.
function antigravityHome(name) {
  const home = makeHome(name, { piweb: false });
  const live = path.join(home, 'shared-runtime');
  fs.mkdirSync(live);
  const tgz = path.join(repo, 'candidate-packages/woowtech-pi-agent-shared-runtime-0.1.7-antigravity.1.tgz');
  const r = spawnSync('tar', ['-xzf', tgz, '--strip-components=1', '-C', live]);
  assert.equal(r.status, 0, String(r.stderr));
  assert.equal(liveVersion(home), '0.1.7-antigravity.1');
  return home;
}

function placeHelpers(home, files) {
  const bin = path.join(home, 'bin');
  fs.mkdirSync(bin, { recursive: true });
  for (const [name, bytes] of Object.entries(files)) fs.writeFileSync(path.join(bin, name), bytes);
}

const fixture = key => {
  const bytes = fs.readFileSync(path.join(fixtures, key));
  assert.equal(sha(bytes), fixtureSha[key], key);
  return bytes;
};
const wireHelpers = (home, extra) => source(home, 'mkdirs; wire_shared_helpers', extra);

function assertGuarded(home) {
  for (const [name, expected] of Object.entries(guarded)) {
    const file = path.join(home, 'bin', name);
    assert.ok(fs.lstatSync(file).isFile(), name);
    assert.equal(digest(file), expected, name);
  }
}

// ---------------------------------------------------------------- wire ---

for (const [label, start] of [
  ['v0.2.0', { 'pi-agent-share-state.mjs': 'v0.2.0/pi-agent-share-state.mjs' }],
  ['v0.2.7', { 'pi-agent-share-state.mjs': 'v0.2.7/pi-agent-share-state.mjs' }],
  ['a locally edited v0.2.21', null],
]) {
  test('wire upgrades the helpers of ' + label + ' and retains the old bytes', () => {
    const home = antigravityHome('wire-' + label.replace(/\W+/g, '-'));
    const files = start ? Object.fromEntries(Object.entries(start).map(([name, key]) => [name, fixture(key)])) : {
      'pi-agent-share-state.mjs': Buffer.concat([fixture('v0.2.21/pi-agent-share-state.mjs'), Buffer.from('// local edit\n')]),
      'pi-agent-shared-session.mjs': fixture('v0.2.21/pi-agent-shared-session.mjs'),
    };
    placeHelpers(home, files);
    ok(wireHelpers(home), 'wire');
    assertGuarded(home);
    const kept = historyFiles(home).filter(file => /^before-[^/]+\.mjs$/.test(path.basename(file)));
    assert.equal(kept.length, Object.keys(files).length, kept.join(','));
    for (const [name, bytes] of Object.entries(files))
      assert.ok(kept.some(file => path.basename(file) === 'before-' + name && fs.readFileSync(file).equals(bytes)), name);
    assert.equal(liveVersion(home), '0.1.7-antigravity.1');
  });
}

test('repeated wire on an Antigravity installation changes nothing after the first', () => {
  const home = antigravityHome('wire-repeat');
  placeHelpers(home, {
    'pi-agent-share-state.mjs': fixture('v0.2.21/pi-agent-share-state.mjs'),
    'pi-agent-shared-session.mjs': fixture('v0.2.21/pi-agent-shared-session.mjs'),
  });
  ok(wireHelpers(home), 'first wire');
  assertGuarded(home);
  const first = sharedEntries(home);
  assert.equal(first.filter(name => name.startsWith('.shared-runtime-completed-')).length, 1, first.join(','));
  const history = historyFiles(home);
  const runtime = digest(path.join(home, 'shared-runtime/package.json'));
  for (let i = 0; i < 3; i++) {
    ok(wireHelpers(home), 'wire ' + (i + 2));
    assert.deepEqual(sharedEntries(home), first, 'wire ' + (i + 2) + ' left a new directory');
  }
  assert.deepEqual(historyFiles(home), history);
  assert.equal(digest(path.join(home, 'shared-runtime/package.json')), runtime);
  assertGuarded(home);
});

test('wire before the node stage installs the helpers and keeps the old file', () => {
  const home = makeHome('wire-no-node', { piweb: false, node: false });
  const old = fixture('v0.2.7/pi-agent-share-state.mjs');
  placeHelpers(home, { 'pi-agent-share-state.mjs': old });
  ok(wireHelpers(home), 'wire without node');
  assertGuarded(home);
  const kept = historyFiles(home);
  assert.deepEqual(kept.map(file => path.basename(file)), ['before-pi-agent-share-state.mjs']);
  assert.ok(fs.readFileSync(kept[0]).equals(old));
  const entries = fs.readdirSync(home).sort();
  ok(wireHelpers(home), 'second wire without node');
  assert.deepEqual(fs.readdirSync(home).sort(), entries);
  assert.equal(historyFiles(home).length, 1);
});

test('wire replaces a symlinked helper and keeps the link in history', () => {
  const home = antigravityHome('wire-symlink');
  const mine = path.join(home, 'my-helper.mjs');
  fs.writeFileSync(mine, '// my own copy\n');
  placeHelpers(home, { 'pi-agent-shared-session.mjs': fixture('v0.2.21/pi-agent-shared-session.mjs') });
  fs.symlinkSync(mine, path.join(home, 'bin/pi-agent-share-state.mjs'));
  ok(wireHelpers(home), 'wire over a symlink');
  assertGuarded(home);
  assert.equal(fs.readFileSync(mine, 'utf8'), '// my own copy\n');
  const history = path.join(home, '.shared-helper-history');
  const links = fs.readdirSync(history).filter(name => name.startsWith('link-'))
    .map(name => path.join(history, name, 'before-pi-agent-share-state.mjs')).filter(file => fs.existsSync(file));
  assert.equal(links.length, 1);
  assert.equal(fs.readlinkSync(links[0]), mine);
  const entries = sharedEntries(home);
  ok(wireHelpers(home), 'second wire');
  assert.deepEqual(sharedEntries(home), entries);
});

// A default installation upgraded from v0.2.21 replaces both stock helpers in
// its first wire. Stop that wire after each file-system change it makes (as
// Ctrl-C or a closed SSH session would), then recover.
const claimed = (home, name) => {
  const history = path.join(home, '.shared-helper-history');
  return fs.existsSync(history) && fs.readdirSync(history).some(id => fs.existsSync(path.join(history, id, 'claim-' + name)));
};
test('shared-recover finishes a wire stopped at any step on an Antigravity installation', t => {
  const stock = {
    'pi-agent-share-state.mjs': fixture('v0.2.21/pi-agent-share-state.mjs'),
    'pi-agent-shared-session.mjs': fixture('v0.2.21/pi-agent-shared-session.mjs'),
  };
  const hook = path.join(tmp, 'stop-after.cjs');
  fs.writeFileSync(hook, `const fs=require('node:fs');const at=Number(process.env.STOP_AFTER);let n=0;
for (const k of ['renameSync','linkSync','writeFileSync','mkdirSync','mkdtempSync','unlinkSync','rmSync','rmdirSync','symlinkSync','copyFileSync']) {
  const f=fs[k];fs[k]=function(...a){const v=f.apply(this,a);if(++n===at)process.exit(97);return v;};
}\n`);
  const options = ((process.env.NODE_OPTIONS || '') + ' --require ' + hook).trim();
  const outcomes = [];
  for (let at = 1; ; at++) {
    assert.ok(at < 100, 'wire never finished');
    const home = antigravityHome('wire-stop-' + at);
    placeHelpers(home, stock);
    const runtime = digest(path.join(home, 'shared-runtime/package.json'));
    const marker = path.join(home, '.shared-runtime-update');
    const stopped = wireHelpers(home, { NODE_OPTIONS: options, STOP_AFTER: String(at) });
    if (stopped.status === 0) break;
    assert.equal(stopped.status, 97, stopped.stderr);
    const label = 'stop ' + at;
    if (!fs.existsSync(marker)) outcomes.push('archived');
    else if (Object.keys(stock).some(name => claimed(home, name) && !fs.existsSync(path.join(home, 'bin', name)))) {
      // Recorded as published, but missing: a stop before the link, or a
      // deletion after it. Recovery cannot tell them apart and changes nothing.
      const before = sharedEntries(home);
      const r = run(home, ['shared-recover']);
      assert.equal(r.status, 1, label);
      assert.deepEqual(sharedEntries(home), before, label);
      outcomes.push('refused');
      continue;
    } else {
      const r = ok(run(home, ['shared-recover']), 'recover after ' + label);
      assert.ok(!fs.existsSync(marker), label);
      outcomes.push(r.events.at(-1)?.phase);
    }
    ok(wireHelpers(home), 'wire after ' + label);
    assertGuarded(home);
    const kept = historyFiles(home);
    for (const [name, bytes] of Object.entries(stock))
      assert.ok(kept.some(file => path.basename(file) === 'before-' + name && fs.readFileSync(file).equals(bytes)), label + ' ' + name);
    assert.equal(digest(path.join(home, 'shared-runtime/package.json')), runtime, label);
    const entries = sharedEntries(home);
    ok(wireHelpers(home), 'second wire after ' + label);
    assert.deepEqual(sharedEntries(home), entries, label);
  }
  t.diagnostic('outcomes by stop: ' + outcomes.join(','));
  const count = phase => outcomes.filter(o => o === phase).length;
  assert.ok(outcomes.length >= 20, outcomes.join(','));
  assert.ok(count('refused') <= Object.keys(stock).length, outcomes.join(','));
  assert.ok(count('update-released') && count('helpers-restored'), outcomes.join(','));
  assert.equal(count('update-released') + count('helpers-restored') + count('refused') + count('archived'), outcomes.length,
    outcomes.join(','));
});

test('shared-recover still refuses a helper gap whose journal was removed', () => {
  const home = antigravityHome('wire-stop-no-journal');
  const old = fixture('v0.2.21/pi-agent-share-state.mjs');
  placeHelpers(home, { 'pi-agent-share-state.mjs': old, 'pi-agent-shared-session.mjs': fixture('v0.2.21/pi-agent-shared-session.mjs') });
  const hook = path.join(tmp, 'stop-at-move.cjs');
  fs.writeFileSync(hook, `const fs=require('node:fs');const move=fs.renameSync;
fs.renameSync=function(a,b){const v=move(a,b);if(b.endsWith('/before-pi-agent-share-state.mjs'))process.exit(97);return v;};\n`);
  const stopped = wireHelpers(home, { NODE_OPTIONS: ((process.env.NODE_OPTIONS || '') + ' --require ' + hook).trim() });
  assert.equal(stopped.status, 97, stopped.stderr);
  const marker = path.join(home, '.shared-runtime-update');
  fs.unlinkSync(path.join(marker, 'helpers.json'));
  const r = run(home, ['shared-recover']);
  assert.equal(r.status, 1);
  assert.ok(fs.existsSync(marker));
  assert.ok(!fs.existsSync(path.join(home, 'bin/pi-agent-share-state.mjs')));
  assert.ok(historyFiles(home).some(file => path.basename(file) === 'before-pi-agent-share-state.mjs' && fs.readFileSync(file).equals(old)));
  assert.equal(wireHelpers(home).status, 1);
});

// A refused shared-rollback (there is no previous version) changes nothing: before 0.2.22 each refusal left a new
// .shared-runtime-recovered-* folder behind (0.2.22 acceptance, minor finding).
test('a refused shared-rollback leaves no folder behind', () => {
  const home = antigravityHome('refused-rollback');
  const before = sharedEntries(home);
  for (let attempt = 0; attempt < 2; attempt++) {
    const r = run(home, ['shared-rollback']);
    assert.equal(r.status, 1, r.stderr);
    assert.deepEqual(sharedEntries(home), before, 'attempt ' + (attempt + 1) + ' left a folder behind');
    assert.match(r.stderr, /no verified shared runtime rollback available/);
  }
  assert.equal(liveVersion(home), '0.1.7-antigravity.1');
});

// A previous version that is there but fails verification is refused the same way, before the update folder is taken:
// before round 3 of the 0.2.22 acceptance each such refusal still left a .shared-runtime-recovered-* folder.
test('a shared-rollback to a previous version that fails verification leaves no folder behind', () => {
  const home = antigravityHome('unverified-previous');
  const previous = path.join(home, '.shared-runtime-previous');
  fs.mkdirSync(previous);
  fs.writeFileSync(path.join(previous, 'package.json'), JSON.stringify({ name: 'x', version: '0.0.0' }));
  const before = sharedEntries(home);
  for (let attempt = 0; attempt < 2; attempt++) {
    const r = run(home, ['shared-rollback']);
    assert.equal(r.status, 1, r.stderr);
    assert.match(r.stderr, /shared runtime source mismatch/);
    assert.deepEqual(sharedEntries(home), before, 'attempt ' + (attempt + 1) + ' left a folder behind');
  }
  assert.deepEqual(fs.readdirSync(previous), ['package.json'], 'the previous folder is left as it was');
  assert.equal(liveVersion(home), '0.1.7-antigravity.1');
});

test('shared-release on an Antigravity installation names the separate home and downloads nothing', () => {
  const home = antigravityHome('antigravity-release');
  placeHelpers(home, { 'pi-agent-share-state.mjs': fixture('v0.2.7/pi-agent-share-state.mjs') });
  const before = digest(path.join(home, 'bin/pi-agent-share-state.mjs'));
  resetCurl();
  const named = run(home, ['shared-release', '0.1.6']);
  assert.equal(named.status, 1);
  assert.match(named.stderr, /separate PI_AGENT_HOME/);
  assert.deepEqual(curlCalls(), []);
  assert.deepEqual(sharedEntries(home), []);
  assert.deepEqual(leftovers(home), []);
  assert.equal(digest(path.join(home, 'bin/pi-agent-share-state.mjs')), before);
  assert.equal(liveVersion(home), '0.1.7-antigravity.1');
  // A version outside the reviewed catalog is refused before any download.
  for (const version of ['0.1.7-antigravity.1', '9.9.9']) {
    const r = run(home, ['shared-release', version]);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /no reviewed official shared runtime release/);
  }
  assert.deepEqual(curlCalls(), []);
});

// ---------------------------------------------------------------- prune ---

// ./install.sh shared-prune (0.2.23): the copies kept by releases, rollbacks and recoveries go, and
// nothing else: not the live version, the rollback copy, the helper history, a folder whose name mkdtemp did not make,
// or what a link with such a name points at.
test('shared-prune removes the kept Runtime copies and nothing else', () => {
  const home = antigravityHome('prune');
  const tree = dir => {
    const out = [];
    const visit = (file, rel) => {
      const st = fs.lstatSync(file);
      out.push(rel + ' ' + (st.isSymbolicLink() ? 'link:' + fs.readlinkSync(file) : st.isDirectory() ? 'dir' : digest(file)));
      if (st.isDirectory()) for (const name of fs.readdirSync(file).sort()) visit(path.join(file, name), rel + '/' + name);
    };
    visit(dir, '.');
    return out;
  };
  const put = (rel, text = 'x') => { fs.mkdirSync(path.dirname(path.join(home, rel)), { recursive: true }); fs.writeFileSync(path.join(home, rel), text); };
  put('.shared-runtime-previous/package.json', '{"version":"0.0.1"}');
  put('.shared-helper-history/change-aaaaaa/before-pi-agent-share-state.mjs', 'old helper');
  put('.shared-runtime-retired-Ab12Cd/package.json', '{"version":"0.1.5"}');
  put('.shared-runtime-retired-Ab12Cd/node_modules/dep/index.js', 'module.exports = 1;');
  fs.chmodSync(path.join(home, '.shared-runtime-retired-Ab12Cd/node_modules/dep'), 0o555); // npm leaves such folders
  put('.shared-runtime-retired-Ef34Gh/update/owner.sqlite', '');
  fs.mkdirSync(path.join(home, '.shared-runtime-retired-Ij56Kl'));
  put('.shared-runtime-completed-Mn78Op/update/owner.sqlite', '');
  put('.shared-runtime-completed-Qr90St/update/rollback-space', '{}');
  put('.shared-runtime-recovered-Uv12Wx/update/staged/package.json', '{}');
  put('.shared-runtime-retired-TooLong7/package.json', 'not made by mkdtemp');
  const outside = path.join(tmp, 'prune-outside');
  fs.mkdirSync(outside);
  fs.writeFileSync(path.join(outside, 'keep.txt'), 'the user\'s file');
  fs.symlinkSync(outside, path.join(home, '.shared-runtime-retired-LnkLnk'));
  const removable = ['.shared-runtime-completed-Mn78Op', '.shared-runtime-completed-Qr90St', '.shared-runtime-recovered-Uv12Wx',
    '.shared-runtime-retired-Ab12Cd', '.shared-runtime-retired-Ef34Gh', '.shared-runtime-retired-Ij56Kl'];
  const kept = ['shared-runtime', '.shared-runtime-previous', '.shared-helper-history', '.shared-runtime-retired-TooLong7'];
  const keptBefore = kept.map(name => tree(path.join(home, name)));
  const outsideBefore = tree(outside);

  const dry = ok(run(home, ['shared-prune', '--dry-run']), 'dry run');
  assert.deepEqual(dry.events.filter(e => e.phase === 'prune-would-remove').map(e => e.folder).sort(), removable);
  assert.deepEqual(dry.events.filter(e => e.phase === 'prune-skipped').map(e => e.folder), ['.shared-runtime-retired-LnkLnk']);
  assert.equal(dry.events.at(-1).phase, 'pruned');
  assert.equal(dry.events.at(-1).dryRun, true);
  for (const name of removable) assert.ok(fs.existsSync(path.join(home, name)), 'the dry run removed ' + name);
  assert.equal(dry.events.at(-1).folders, 6);
  assert.ok(dry.events.at(-1).bytes > 0);

  // Refused while an update is unfinished, and refused when it is not alone.
  const marker = path.join(home, '.shared-runtime-update');
  fs.mkdirSync(marker, { mode: 0o700 });
  const busy = run(home, ['shared-prune']);
  assert.equal(busy.status, 1);
  assert.match(busy.stderr, /unfinished shared runtime update/);
  for (const name of removable) assert.ok(fs.existsSync(path.join(home, name)), 'a busy prune removed ' + name);
  fs.rmdirSync(marker);
  assert.match(run(home, ['wire', 'shared-prune']).stderr, /shared maintenance must run alone/);
  assert.match(run(home, ['shared-prune', '--all']).stderr, /usage: install.sh shared-prune \[--dry-run\]/);

  const pruned = ok(run(home, ['shared-prune']), 'prune');
  assert.deepEqual(pruned.events.filter(e => e.phase === 'prune-removed').map(e => e.folder).sort(), removable);
  assert.deepEqual(pruned.events.filter(e => e.phase === 'prune-skipped').map(e => e.folder), ['.shared-runtime-retired-LnkLnk']);
  for (const name of removable) assert.ok(!fs.existsSync(path.join(home, name)), name + ' is still there');
  assert.deepEqual(kept.map(name => tree(path.join(home, name))), keptBefore, 'a folder that is not a kept copy changed');
  assert.deepEqual(tree(outside), outsideBefore, 'what the link points at changed');
  assert.equal(fs.readlinkSync(path.join(home, '.shared-runtime-retired-LnkLnk')), outside);
  assert.ok(!fs.existsSync(marker), 'the update marker was left');
  assert.equal(liveVersion(home), '0.1.7-antigravity.1');
  // Nothing left to do: a success that removes nothing.
  const again = ok(run(home, ['shared-prune']), 'second prune');
  assert.deepEqual([again.events.at(-1).phase, again.events.at(-1).folders], ['pruned', 0]);
  assert.deepEqual(sharedEntries(home), ['.shared-helper-history', '.shared-runtime-previous', '.shared-runtime-retired-LnkLnk',
    '.shared-runtime-retired-TooLong7']);
});

// ------------------------------------------------------------- release ---

const state = {};

test('shared-release with no cache downloads the official archive and checks it', { skip: missing }, () => {
  const home = makeHome('release');
  state.home = home;
  resetCurl();
  const r = ok(run(home, ['shared-release', '0.1.5']), 'release 0.1.5');
  expectProbes(r, '0.1.5', ['staged', 'active']);
  assert.deepEqual(curlCalls().map(line => line.split(' ').find(arg => arg.startsWith('https://'))),
    [official + '/v0.1.5/' + archiveName('0.1.5')]);
  assert.equal(liveVersion(home), '0.1.5');
  assert.deepEqual(leftovers(home), []);
  // One official version and no previous one: a rollback is refused and leaves nothing behind.
  const entries = sharedEntries(home);
  const refused = run(home, ['shared-rollback']);
  assert.equal(refused.status, 1);
  assert.match(refused.stderr, /no verified shared runtime rollback available/);
  assert.deepEqual(sharedEntries(home), entries);
  assert.ok(!fs.existsSync(path.join(userHome, '.npm')), 'the user npm cache was used');
  if (!offline) {
    // Online: the dependencies came from the network into this home's cache.
    assert.ok(fs.existsSync(path.join(home, 'tmp/npm-cache/_cacache')), 'no npm cache in the installation');
  }
  // A damaged download is refused before anything is staged.
  resetCurl();
  const bad = run(home, ['shared-release', '0.1.6'], { FAKE_CURL: 'tamper' });
  assert.equal(bad.status, 1);
  assert.match(bad.stderr, /sha256 mismatch/);
  assert.equal(liveVersion(home), '0.1.5');
  assert.ok(!fs.existsSync(path.join(home, '.shared-runtime-update')));
  assert.deepEqual(leftovers(home), []);
  // A cache laid out like the GitHub release (the tgz alone) needs no manifest
  // and no download.
  const cache = path.join(tmp, 'github-cache');
  fs.mkdirSync(cache);
  fs.copyFileSync(path.join(archives, archiveName('0.1.6')), path.join(cache, archiveName('0.1.6')));
  resetCurl();
  const cached = ok(run(home, ['shared-release', '0.1.6'], { PI_AGENT_ASSET_CACHE: cache, FAKE_CURL: 'refuse' }), 'cached 0.1.6');
  expectProbes(cached, '0.1.6', ['staged', 'active']);
  assert.deepEqual(curlCalls(), []);
  assert.equal(liveVersion(home), '0.1.6');
  assert.deepEqual(leftovers(home), []);
});

// PI_OFFLINE=1 is about dependencies; the archive comes from
// PI_AGENT_ASSET_CACHE, or is downloaded when that is not set.
test('PI_OFFLINE=1 keeps the dependency install off the network', { skip: missing }, () => {
  const home = makeHome('offline');
  const empty = path.join(tmp, 'empty-npm-cache');
  fs.mkdirSync(empty, { recursive: true });
  resetCurl();
  const r = run(home, ['shared-release', '0.1.6'], { PI_OFFLINE: '1', PI_AGENT_NPM_CACHE: empty });
  assert.equal(r.status, 1);
  assert.match(r.stdout + r.stderr, /ENOTCACHED|only-if-cached/);
  assert.ok(!fs.existsSync(path.join(home, 'shared-runtime')));
  assert.equal(curlCalls().length, 1);
  const cache = path.join(tmp, 'offline-cache');
  fs.mkdirSync(cache);
  fs.copyFileSync(path.join(archives, archiveName('0.1.6')), path.join(cache, archiveName('0.1.6')));
  resetCurl();
  const cached = run(home, ['shared-release', '0.1.6'], { PI_OFFLINE: '1', PI_AGENT_NPM_CACHE: empty,
    PI_AGENT_ASSET_CACHE: cache, FAKE_CURL: 'refuse' });
  assert.equal(cached.status, 1);
  assert.match(cached.stdout + cached.stderr, /ENOTCACHED|only-if-cached/);
  assert.deepEqual(curlCalls(), []);
  assert.ok(!fs.existsSync(path.join(home, 'shared-runtime')));
});

test('release, rollback, recover and rerun keep one verified Runtime', { skip: missing }, () => {
  const home = state.home;
  assert.equal(liveVersion(home), '0.1.6');
  expectProbes(ok(run(home, ['shared-rollback']), 'rollback'), '0.1.5', ['staged', 'active']);
  assert.equal(liveVersion(home), '0.1.5');
  const original = fs.statSync(path.join(home, 'shared-runtime')).ino;
  // Interrupt the real switch right after the old version moved aside.
  const hook = path.join(tmp, 'stop.cjs');
  fs.writeFileSync(hook, `const fs=require('node:fs');const move=fs.renameSync;
fs.renameSync=function(a,b){const value=move(a,b);if(b.endsWith('/.shared-runtime-update/outgoing'))process.exit(97);return value;};\n`);
  const options = ((process.env.NODE_OPTIONS || '') + ' --require ' + hook).trim();
  const stopped = run(home, ['shared-release', '0.1.6'], { NODE_OPTIONS: options });
  assert.equal(stopped.status, 97, stopped.stderr.slice(-800));
  assert.ok(!fs.existsSync(path.join(home, 'shared-runtime')));
  const blocked = run(home, ['shared-release', '0.1.6']);
  assert.equal(blocked.status, 1);
  assert.match(blocked.stderr, /unfinished shared runtime update/);
  expectProbes(ok(run(home, ['shared-recover']), 'recover'), '0.1.5', ['recovery', 'restored']);
  assert.equal(fs.statSync(path.join(home, 'shared-runtime')).ino, original);
  // Nothing left to recover: a success that says so (exit status 1 until 0.2.23) and changes nothing.
  const entries0 = sharedEntries(home);
  const nothing = run(home, ['shared-recover']);
  assert.equal(nothing.status, 0, nothing.stderr);
  assert.match(nothing.stderr, /no unfinished shared runtime update to recover/);
  assert.deepEqual(sharedEntries(home), entries0);
  expectProbes(ok(run(home, ['shared-release', '0.1.6']), 'release 0.1.6'), '0.1.6', ['staged', 'active']);
  // A cache whose manifest disagrees with the checkout is refused.
  const wrong = path.join(tmp, 'wrong-cache');
  fs.mkdirSync(wrong);
  fs.copyFileSync(path.join(archives, archiveName('0.1.5')), path.join(wrong, archiveName('0.1.5')));
  fs.writeFileSync(path.join(wrong, 'manifest.json'), JSON.stringify({ schema: 1, artifacts: [{
    name: '@woowtech/pi-agent-shared-runtime', file: archiveName('0.1.5'), version: '0.1.5', sha256: pins['0.1.5'].sha256,
    sourceCommit: '0'.repeat(40), status: 'verified GitHub release asset',
    releaseURL: official + '/v0.1.5/' + archiveName('0.1.5'), published: true }] }));
  const refused = run(home, ['shared-release', '0.1.5'], { PI_AGENT_ASSET_CACHE: wrong });
  assert.equal(refused.status, 1);
  assert.match(refused.stderr, /source mismatch/);
  assert.equal(liveVersion(home), '0.1.6');
  // The same version again is verified in place and allocates nothing new.
  const entries = sharedEntries(home);
  expectProbes(ok(run(home, ['shared-release', '0.1.6']), 'rerun'), '0.1.6', ['unchanged']);
  assert.deepEqual(sharedEntries(home), entries);
});

test('an official installation runs every default stage without the archive', { skip: missing }, () => {
  const home = state.home;
  const stub = 'run_stage() { case "$1" in shared) stage_shared ;; wire) mkdirs; wire_shared_helpers ;; esac; echo "STAGE $1"; }; main';
  const extra = { FAKE_CURL: 'refuse', PI_AGENT_ANTIGRAVITY: 'skip' };
  const all = ['preflight', 'node', 'fetch', 'piweb', 'clis', 'shared', 'paseo', 'omnigent', 'wire', 'service'];
  const stages = r => r.stdout.split('\n').filter(line => line.startsWith('STAGE ')).map(line => line.slice(6));
  resetCurl();
  const first = ok(source(home, stub, extra), 'first default install');
  assert.deepEqual(stages(first), all);
  expectProbes(first, '0.1.6', ['unchanged']);
  assert.match(first.stderr, /stage shared — official shared runtime 0\.1\.6/);
  assertGuarded(home);
  const entries = sharedEntries(home);
  const second = ok(source(home, stub, extra), 'second default install');
  assert.deepEqual(stages(second), all);
  expectProbes(second, '0.1.6', ['unchanged']);
  assert.deepEqual(sharedEntries(home), entries);
  assert.deepEqual(curlCalls(), []);
  assert.equal(liveVersion(home), '0.1.6');
  assert.ok(!fs.existsSync(path.join(home, 'shared-runtime/src/antigravity.mjs')));
  // An edited helper is still refused by the shared stage, after fetching the
  // verified archive for the repair path. Wire then retains and replaces it.
  const helper = path.join(home, 'bin/pi-agent-share-state.mjs');
  fs.appendFileSync(helper, '// local edit\n');
  const edited = digest(helper);
  const strict = source(home, 'stage_shared');
  assert.equal(strict.status, 1);
  assert.match(strict.stderr, /unrecognized installed shared helper/);
  assert.equal(digest(helper), edited);
  assert.equal(liveVersion(home), '0.1.6');
  ok(wireHelpers(home), 'wire after edit');
  assertGuarded(home);
  expectProbes(ok(source(home, 'stage_shared', { FAKE_CURL: 'refuse' }), 'shared after wire'), '0.1.6', ['unchanged']);
});

test('PI_AGENT_SHARED_CHANNEL=official puts a new home on the latest release', { skip: missing }, () => {
  const home = makeHome('channel');
  const latest = catalog.releases.at(-1).version;
  const r = ok(source(home, 'stage_shared', { PI_AGENT_SHARED_CHANNEL: 'official' }), 'official channel');
  expectProbes(r, latest, ['staged', 'active']);
  assert.equal(liveVersion(home), latest);
  const again = ok(source(home, 'stage_shared', { PI_AGENT_SHARED_CHANNEL: 'official', FAKE_CURL: 'refuse' }), 'again');
  expectProbes(again, latest, ['unchanged']);
});

// ------------------------------------------------- stopped switches ---

// Stop lib/shared-runtime.mjs right after the rename onto STOP_RENAME (a path
// suffix), or, with STOP_PROBE=N, press Ctrl-C while the Nth runtime probe
// runs: SIGINT reaches every process of the installer's foreground group,
// install.sh (bash), the Node installer and the probe. The test runner is
// not in that list, so no session of its own is needed.
const switchHook = path.join(tmp, 'stop-switch.cjs');
fs.writeFileSync(switchHook, `if ((process.argv[1] || '').endsWith('/lib/shared-runtime.mjs')) {
const fs=require('node:fs'),cp=require('node:child_process');const move=fs.renameSync,spawn=cp.spawnSync;
const at=process.env.STOP_RENAME,probeAt=Number(process.env.STOP_PROBE||0);let probes=0;
fs.renameSync=function(a,b){const v=move(a,b);if(at&&String(b).endsWith(at))process.exit(97);return v;};
cp.spawnSync=function(cmd,args,opts){
  if(probeAt&&String(args&&args[0]).endsWith('/shared-probe.mjs')&&++probes===probeAt)
    return spawn(cmd,['-e','for (const p of ['+process.ppid+','+process.pid+',process.pid]) process.kill(p,"SIGINT")'],opts);
  return spawn.apply(this,arguments);};
}\n`);

function stopSwitch(home, args, stop) {
  return run(home, args, { NODE_OPTIONS: ((process.env.NODE_OPTIONS || '') + ' --require ' + switchHook).trim(), ...stop });
}

const programId = dir => {
  const st = fs.statSync(dir);
  return [st.ino, JSON.parse(fs.readFileSync(path.join(dir, 'package.json'))).version].join(' ');
};
const programs = home => [programId(path.join(home, 'shared-runtime')), programId(path.join(home, '.shared-runtime-previous'))];

// Every stop between the switch journal and the archive of the marker: after
// each program move, and Ctrl-C during the probe of the new live version.
const releaseStops = [
  ['incoming moved to live', { STOP_RENAME: '/shared-runtime' }],
  ['previous version retired', { STOP_RENAME: '/.shared-runtime-update/retired' }],
  ['old version moved to the rollback slot', { STOP_RENAME: '/.shared-runtime-previous' }],
  ['Ctrl-C during the probe of the new live version', { STOP_PROBE: '2' }],
];

test('shared-recover undoes a rollback stopped after its switch', { skip: missing }, () => {
  const home = makeHome('switch');
  state.switchHome = home;
  ok(run(home, ['shared-release', '0.1.5']), 'release 0.1.5');
  ok(run(home, ['shared-release', '0.1.6']), 'release 0.1.6');
  const original = programs(home);
  for (const [label, stop] of [releaseStops[0], releaseStops[2], releaseStops[3]]) {
    const stopped = stopSwitch(home, ['shared-rollback'], stop);
    assert.notEqual(stopped.status, 0, label + ': ' + String(stopped.error || stopped.stderr).slice(-800));
    assert.ok(fs.existsSync(path.join(home, '.shared-runtime-update')), label);
    assert.match(run(home, ['shared-release', '0.1.6']).stderr, /unfinished shared runtime update/, label);
    const r = ok(run(home, ['shared-recover']), 'recover after ' + label);
    assert.deepEqual(r.events.map(e => e.phase).filter(p => p === 'restored'), ['restored'], label);
    assert.equal(r.events.at(-1).loaded, '0.1.6', label);
    assert.ok(!fs.existsSync(path.join(home, '.shared-runtime-update')), label);
    assert.deepEqual(programs(home), original, label);
  }
  expectProbes(ok(run(home, ['shared-rollback']), 'rollback'), '0.1.5', ['staged', 'active']);
  assert.deepEqual(programs(home), [original[1], original[0]]);
});

test('shared-recover undoes a release stopped after its switch', { skip: missing }, () => {
  const home = state.switchHome;
  assert.ok(home, 'needs the rollback test home');
  const original = programs(home);
  assert.match(original.join(','), /0\.1\.5,.* 0\.1\.6$/);
  for (const [label, stop] of releaseStops) {
    const stopped = stopSwitch(home, ['shared-release', '0.1.6'], stop);
    assert.notEqual(stopped.status, 0, label + ': ' + String(stopped.error || stopped.stderr).slice(-800));
    assert.ok(fs.existsSync(path.join(home, '.shared-runtime-update')), label);
    for (const blocked of [run(home, ['shared-release', '0.1.6']), source(home, 'stage_shared')])
      assert.match(blocked.stderr, /unfinished shared runtime update/, label);
    const r = ok(run(home, ['shared-recover']), 'recover after ' + label);
    assert.equal(r.events.at(-1).phase, 'restored', label);
    assert.equal(r.events.at(-1).loaded, '0.1.5', label);
    assert.ok(!fs.existsSync(path.join(home, '.shared-runtime-update')), label);
    assert.deepEqual(programs(home), original, label);
    expectProbes(ok(source(home, 'stage_shared', { FAKE_CURL: 'refuse' }), 'shared after ' + label), '0.1.5', ['unchanged']);
  }
  expectProbes(ok(run(home, ['shared-release', '0.1.6']), 'release'), '0.1.6', ['staged', 'active']);
  assert.equal(programs(home)[1], original[0]);
});

// A rollback that passes its checks and then fails before anything public changes: the probe of the previous version
// fails, the volume is found full (when the space record is written, or after the probe), or an installed helper is not
// the reviewed one. Up to 0.2.22 each attempt left a .shared-runtime-recovered-* folder (the lock file, the space record
// and the probe's scratch home); now it leaves nothing and changes nothing (0.2.23).
const failHook = path.join(tmp, 'fail-rollback.cjs');
fs.writeFileSync(failHook, `if ((process.argv[1] || '').endsWith('/lib/shared-runtime.mjs')) {
const fs=require('node:fs'),cp=require('node:child_process');const statfs=fs.statfsSync,spawn=cp.spawnSync;
const probeAt=Number(process.env.FAIL_PROBE||0),statfsAt=Number(process.env.FAIL_STATFS||0);let probes=0,calls=0;
fs.statfsSync=function(){const r=statfs.apply(this,arguments);if(statfsAt&&++calls===statfsAt)r.bavail=0n;return r;};
cp.spawnSync=function(cmd,args,opts){
  if(probeAt&&String(args&&args[0]).endsWith('/shared-probe.mjs')&&++probes===probeAt)return {status:1,stdout:'',stderr:'injected'};
  return spawn.apply(this,arguments);};
}\n`);

test('a shared-rollback that fails before anything moves leaves no folder behind', { skip: missing }, () => {
  const home = state.switchHome;
  assert.ok(home, 'needs the rollback test home');
  const original = programs(home);
  const before = sharedEntries(home);
  const helper = path.join(home, 'bin/pi-agent-share-state.mjs');
  const reviewed = fs.existsSync(helper) ? fs.readFileSync(helper) : null;
  const hooked = ((process.env.NODE_OPTIONS || '') + ' --require ' + failHook).trim();
  for (const [label, extra, expected] of [
    ['the probe of the previous version fails', { FAIL_PROBE: '1' }, /shared runtime staged load failed/],
    ['the volume is full when the space record is written', { FAIL_STATFS: '2' }, /SHARED_SPACE_LOW/],
    ['the volume is full after the probe', { FAIL_STATFS: '3' }, /SHARED_SPACE_LOW/],
    ['an installed helper is not the reviewed one', { EDIT_HELPER: '1' }, /unrecognized installed shared helper/],
  ]) {
    if (extra.EDIT_HELPER) {
      fs.mkdirSync(path.dirname(helper), { recursive: true });
      fs.appendFileSync(helper, '// local edit\n');
    }
    for (let attempt = 1; attempt <= 2; attempt++) {
      const r = run(home, ['shared-rollback'], { NODE_OPTIONS: hooked, ...extra });
      assert.equal(r.status, 1, label + ': ' + r.stderr.slice(-800));
      assert.match(r.stderr, expected, label);
      assert.deepEqual(sharedEntries(home), before, label + ', attempt ' + attempt + ' left a folder behind');
      assert.deepEqual(programs(home), original, label + ': a program moved');
    }
    if (extra.EDIT_HELPER) {
      if (reviewed) fs.writeFileSync(helper, reviewed);
      else fs.rmSync(helper);
    }
  }
  // The rollback itself still works afterwards.
  expectProbes(ok(run(home, ['shared-rollback']), 'rollback'), original[1].split(' ')[1], ['staged', 'active']);
  assert.deepEqual(programs(home), [original[1], original[0]]);
});

test('shared-recover takes back a first release stopped after its switch', { skip: missing }, () => {
  const home = makeHome('switch-new');
  const stopped = stopSwitch(home, ['shared-release', '0.1.6'], { STOP_RENAME: '/shared-runtime' });
  assert.equal(stopped.status, 97, stopped.stderr.slice(-800));
  assert.equal(liveVersion(home), '0.1.6');
  const r = ok(run(home, ['shared-recover']), 'recover');
  assert.deepEqual(r.events.map(e => e.phase), ['switch-reverted']);
  assert.ok(!fs.existsSync(path.join(home, 'shared-runtime')));
  assert.ok(!fs.existsSync(path.join(home, '.shared-runtime-update')));
  expectProbes(ok(run(home, ['shared-release', '0.1.6']), 'release'), '0.1.6', ['staged', 'active']);
});

test('shared-recover finishes an owner file left empty and names the manual steps', () => {
  const home = antigravityHome('recover-empty-owner');
  const none = run(home, ['shared-recover']);
  assert.equal(none.status, 0, 'nothing to recover is a success: ' + none.stderr);
  assert.match(none.stderr, /no unfinished shared runtime update to recover/);
  assert.doesNotMatch(none.stderr, /ENOENT|README/);
  assert.deepEqual(sharedEntries(home), []);
  placeHelpers(home, { 'pi-agent-share-state.mjs': fixture('v0.2.21/pi-agent-share-state.mjs') });
  const marker = path.join(home, '.shared-runtime-update');
  fs.mkdirSync(marker, { mode: 0o700 });
  fs.writeFileSync(path.join(marker, 'owner.sqlite'), '', { mode: 0o600 });
  assert.match(wireHelpers(home).stderr, /unfinished shared runtime update[,;] run \.\/install\.sh shared-recover/);
  assert.deepEqual(ok(run(home, ['shared-recover']), 'recover').events.map(e => e.phase), ['update-released']);
  ok(wireHelpers(home), 'wire');
  assertGuarded(home);
  // A marker recovery cannot account for: refused, with the README section named.
  fs.mkdirSync(marker, { mode: 0o700 });
  fs.writeFileSync(path.join(marker, 'owner.sqlite'), '', { mode: 0o600 });
  fs.writeFileSync(path.join(marker, 'outgoing'), 'not an installer entry');
  const refused = run(home, ['shared-recover']);
  assert.equal(refused.status, 1);
  assert.match(refused.stderr, /README\.md, section "Upgrade, rollback, recovery"/);
  assert.ok(fs.existsSync(path.join(marker, 'outgoing')));
});
