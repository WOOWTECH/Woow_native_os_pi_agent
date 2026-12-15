// Unit tests for rootfs/bin/pi-web-rotate-preview.mjs: the helper that gives Pi Web fresh
// preview-mode secrets before every start (docs/OPERATIONS-GOTCHAS.md section 23).
//
//   node --test tests/pi-web-rotate-preview.test.mjs
//
// Hermetic: temp trees under os.tmpdir(), no network, no server. What a real Next server does with
// the rotated files is tests/pi-web-preview-live.mjs (needs a built Pi Web tree; release.yml runs it, the pull-request CI does not).
//
// Values are never printed: a failing assertion names the key or the file, not its content.
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { test } from 'node:test';

const repo = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');
const helper = path.join(repo, 'rootfs/bin/pi-web-rotate-preview.mjs');
const { rotatePreviewSecrets, formatFailure, main } = await import(pathToFileURL(helper).href);

const KEYS = ['previewModeId', 'previewModeSigningKey', 'previewModeEncryptionKey'];
const LENGTHS = { previewModeId: 32, previewModeSigningKey: 64, previewModeEncryptionKey: 64 };
const isRoot = typeof process.getuid === 'function' && process.getuid() === 0;
const hex = (bytes) => crypto.randomBytes(bytes).toString('hex');
const buildTimeSecrets = () => ({ previewModeId: hex(16), previewModeSigningKey: hex(32), previewModeEncryptionKey: hex(32) });

const rewrite = (file, value, style = 2) => fs.writeFileSync(file, JSON.stringify(value, null, style));
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const modeOf = (file) => fs.statSync(file).mode & 0o777;

const tempDirs = [];
function scratch(prefix = 'pwrot-') {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), prefix));
  tempDirs.push(dir);
  return dir;
}
function unlock(dir) {
  let entries = [];
  try { fs.chmodSync(dir, 0o700); entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isSymbolicLink()) continue;
    if (entry.isDirectory()) unlock(full);
    else { try { fs.chmodSync(full, 0o600); } catch { /* gone */ } }
  }
}
test.after(() => {
  for (const dir of tempDirs) { unlock(dir); fs.rmSync(dir, { recursive: true, force: true }); }
});

/**
 * A Pi Web package with the two files, carrying build-time values.
 * Returns the paths and the build-time secrets (which the tests look for after the rotation).
 */
function build({ props = true, style = 2, mode = 0o644, extra = true } = {}) {
  const root = scratch();
  const pkg = path.join(root, 'pkg');
  const next = path.join(pkg, '.next');
  const server = path.join(next, 'server');
  fs.mkdirSync(server, { recursive: true });
  const built = buildTimeSecrets();
  const manifest = path.join(next, 'prerender-manifest.json');
  const propsFile = path.join(server, 'preview-props.json');
  const body = {
    version: 4,
    routes: { '/': { initialRevalidateSeconds: false, srcRoute: null }, '/api/home': { a: [1, 2, { b: null }] } },
    dynamicRoutes: {},
    notFoundRoutes: [],
    preview: extra ? { ...built, unrelatedPreviewKey: 'kept' } : { ...built },
  };
  rewrite(manifest, body, style);
  fs.chmodSync(manifest, mode);
  if (props) {
    rewrite(propsFile, extra ? { leadingPropsKey: 'kept', ...built, trailingPropsKey: { n: [1, 2] } } : { ...built }, style);
    fs.chmodSync(propsFile, mode);
  }
  return { root, pkg, next, server, manifest, propsFile, built, body };
}

const secretsOf = (file, { manifest = false } = {}) => {
  const data = readJson(file);
  const holder = manifest ? data.preview : data;
  return Object.fromEntries(KEYS.map((key) => [key, holder[key]]));
};
const tmpLeftovers = (...dirs) => dirs.flatMap((dir) => fs.readdirSync(dir).filter((name) => name.endsWith('.tmp')));
const snapshot = (...files) => files.map((file) => (fs.existsSync(file) ? fs.readFileSync(file).toString('base64') : null));
const cli = (...args) => spawnSync(process.execPath, [helper, ...args], { encoding: 'utf8', timeout: 20000 });
const contains = (text, secrets) => KEYS.filter((key) => text.includes(secrets[key]));

test('happy path: both files get the same fresh secrets, in the format Next generates', () => {
  const t = build();
  const result = rotatePreviewSecrets(t.pkg);
  assert.deepEqual(result, { ok: true, files: ['prerender-manifest.json', 'server/preview-props.json'] });
  const fromManifest = secretsOf(t.manifest, { manifest: true });
  const fromProps = secretsOf(t.propsFile);
  for (const key of KEYS) {
    assert.match(fromProps[key], new RegExp(`^[0-9a-f]{${LENGTHS[key]}}$`), `${key} must be ${LENGTHS[key]} lowercase hex characters`);
    assert.equal(fromManifest[key], fromProps[key], `${key} differs between the manifest and server/preview-props.json`);
    assert.notEqual(fromProps[key], t.built[key], `${key} is still the build-time value`);
  }
  assert.equal(new Set(KEYS.map((key) => fromProps[key])).size, 3, 'the three secrets must differ from each other');
  assert.deepEqual(tmpLeftovers(t.next, t.server), [], 'no temp file may be left behind');
});

test('the build-time values are gone from both files, and everything else is kept', () => {
  const t = build();
  const before = fs.readFileSync(t.manifest, 'utf8');
  assert.equal(rotatePreviewSecrets(t.pkg).ok, true);
  for (const file of [t.manifest, t.propsFile]) {
    assert.deepEqual(contains(fs.readFileSync(file, 'utf8'), t.built), [], `${path.basename(file)} still holds a build-time value`);
  }
  const manifest = readJson(t.manifest);
  assert.deepEqual({ ...manifest, preview: null }, { ...t.body, preview: null }, 'every other top-level key must be kept as it was');
  assert.equal(manifest.preview.unrelatedPreviewKey, 'kept', 'an unrelated key inside "preview" must be kept');
  assert.deepEqual(Object.keys(manifest), Object.keys(t.body), 'top-level key order is kept');
  assert.deepEqual(Object.keys(manifest.preview), [...KEYS, 'unrelatedPreviewKey'], 'key order inside "preview" is kept');
  const props = readJson(t.propsFile);
  assert.deepEqual(Object.keys(props), ['leadingPropsKey', ...KEYS, 'trailingPropsKey'], 'other keys in server/preview-props.json stay, in their places');
  assert.equal(props.leadingPropsKey, 'kept');
  assert.deepEqual(props.trailingPropsKey, { n: [1, 2] });
  // The values have the same lengths as before, so a file in Next's own style keeps its exact size.
  assert.equal(Buffer.byteLength(fs.readFileSync(t.manifest)), Buffer.byteLength(before));
});

test('a file keeps the style it had (Next writes 2-space JSON; a compact file stays compact)', () => {
  for (const style of [2, 0]) {
    const t = build({ style });
    assert.equal(rotatePreviewSecrets(t.pkg).ok, true);
    for (const file of [t.manifest, t.propsFile]) {
      const text = fs.readFileSync(file, 'utf8');
      assert.equal(text, JSON.stringify(JSON.parse(text), null, style), `${path.basename(file)} changed its style (style ${style})`);
      assert.equal(text.endsWith('\n'), false, 'no trailing newline is added');
    }
  }
});

test('repeated runs give new secrets every time', () => {
  const t = build();
  const seen = [t.built.previewModeId];
  for (let round = 0; round < 4; round += 1) {
    const before = secretsOf(t.propsFile);
    assert.equal(rotatePreviewSecrets(t.pkg).ok, true);
    const after = secretsOf(t.propsFile);
    for (const key of KEYS) assert.notEqual(after[key], before[key], `${key} did not change in round ${round + 1}`);
    assert.equal(seen.includes(after.previewModeId), false, 'an earlier id came back');
    seen.push(after.previewModeId);
    assert.deepEqual(secretsOf(t.manifest, { manifest: true }), after, 'the two files must agree after every run');
  }
});

test('the secrets come from the system CSPRNG: with Math.random forbidden and every clock frozen the helper still works, and two runs still differ', () => {
  const preload = path.join(scratch(), 'freeze.cjs');
  fs.writeFileSync(preload, [
    "Math.random = () => { throw new Error('Math.random was used'); };",
    'const FIXED = 1700000000000;',
    'const RealDate = Date;',
    'class FrozenDate extends RealDate {',
    '  constructor(...args) { super(...(args.length ? args : [FIXED])); }',
    '  static now() { return FIXED; }',
    '}',
    'globalThis.Date = FrozenDate;',
    "try { Object.defineProperty(performance, 'now', { value: () => 1234.5, configurable: true }); } catch { /* not replaceable here */ }",
    'process.hrtime = Object.assign(() => [1, 2], { bigint: () => 12345n });',
    '',
  ].join('\n'));
  const once = () => {
    const t = build();
    const run = spawnSync(process.execPath, ['--require', preload, helper, t.pkg], { encoding: 'utf8', timeout: 20000 });
    assert.equal(run.status, 0, `the helper must not depend on Math.random or a clock: ${run.stderr.slice(0, 200)}`);
    return { secrets: secretsOf(t.propsFile), built: t.built };
  };
  const first = once();
  const second = once();
  for (const key of KEYS) {
    assert.match(first.secrets[key], new RegExp(`^[0-9a-f]{${LENGTHS[key]}}$`));
    assert.notEqual(first.secrets[key], first.built[key], `${key} is still the build-time value`);
    assert.notEqual(first.secrets[key], second.secrets[key], `${key} repeats across runs when the clocks are frozen: it does not come from a CSPRNG`);
  }
});

test('both files are owner-only afterwards: an old 0644 file ends 0600, whatever the umask', () => {
  for (const umask of [0o000, 0o022, 0o077, 0o277]) {
    const t = build({ mode: 0o644 });
    assert.equal(modeOf(t.manifest), 0o644);
    const previous = process.umask(umask);
    try {
      assert.equal(rotatePreviewSecrets(t.pkg).ok, true);
    } finally {
      process.umask(previous);
    }
    assert.equal(modeOf(t.manifest).toString(8), '600', `manifest mode with umask ${umask.toString(8)}`);
    assert.equal(modeOf(t.propsFile).toString(8), '600', `preview-props mode with umask ${umask.toString(8)}`);
  }
});

test('a read-only file in a writable directory is replaced (rename), and ends 0600', () => {
  const t = build({ mode: 0o444 });
  assert.equal(rotatePreviewSecrets(t.pkg).ok, true);
  assert.equal(modeOf(t.manifest).toString(8), '600');
  assert.equal(modeOf(t.propsFile).toString(8), '600');
  assert.notEqual(secretsOf(t.propsFile).previewModeId, t.built.previewModeId);
});

test('a build without server/preview-props.json (Next 16.3) rotates the manifest alone and creates nothing', () => {
  const t = build({ props: false });
  const result = rotatePreviewSecrets(t.pkg);
  assert.deepEqual(result, { ok: true, files: ['prerender-manifest.json'] });
  assert.equal(fs.existsSync(t.propsFile), false, 'the helper must not invent server/preview-props.json');
  assert.notEqual(secretsOf(t.manifest, { manifest: true }).previewModeId, t.built.previewModeId);
  assert.deepEqual(tmpLeftovers(t.next, t.server), []);
  const run = cli(t.pkg);
  assert.equal(run.status, 0, run.stderr);
  assert.match(run.stdout, /^pi-web-rotate-preview: rotated prerender-manifest\.json \(no server\/preview-props\.json in this build\)\n$/);
});

test('symlinked files: the targets are rotated beside themselves, the links stay links, the private directory stays tidy', () => {
  const t = build({ props: false });
  const priv = scratch('pwrot-private-');
  fs.chmodSync(priv, 0o700);
  const built = t.built;
  const manifestTarget = path.join(priv, 'prerender-manifest.json');
  const propsTarget = path.join(priv, 'preview-props.json');
  fs.renameSync(t.manifest, manifestTarget);
  rewrite(propsTarget, { ...built });
  fs.symlinkSync(manifestTarget, t.manifest);
  fs.symlinkSync(propsTarget, t.propsFile);
  // The image layout this is meant for: a read-only .next whose two secret files point into a private directory.
  fs.chmodSync(t.server, 0o555);
  fs.chmodSync(t.next, 0o555);
  const result = rotatePreviewSecrets(t.pkg);
  assert.equal(result.ok, true, JSON.stringify(result));
  assert.ok(fs.lstatSync(t.manifest).isSymbolicLink() && fs.lstatSync(t.propsFile).isSymbolicLink(), 'the links must stay links');
  assert.equal(fs.readlinkSync(t.manifest), manifestTarget);
  assert.deepEqual(fs.readdirSync(priv).sort(), ['preview-props.json', 'prerender-manifest.json'].sort(), 'no temp file in the private directory');
  assert.deepEqual(fs.readdirSync(t.next).sort(), ['prerender-manifest.json', 'server'], 'nothing was created beside the links');
  assert.deepEqual(fs.readdirSync(t.server), ['preview-props.json']);
  for (const key of KEYS) {
    assert.notEqual(secretsOf(propsTarget)[key], built[key], `${key} was not rotated through the link`);
    assert.equal(secretsOf(propsTarget)[key], secretsOf(manifestTarget, { manifest: true })[key]);
  }
  assert.equal(modeOf(manifestTarget).toString(8), '600');
  assert.equal(modeOf(propsTarget).toString(8), '600');
});

test('a symlinked .next directory is followed', () => {
  const t = build();
  const moved = path.join(t.root, 'elsewhere');
  fs.renameSync(t.next, moved);
  fs.symlinkSync(moved, t.next);
  assert.equal(rotatePreviewSecrets(t.pkg).ok, true);
  assert.notEqual(secretsOf(path.join(moved, 'server/preview-props.json')).previewModeId, t.built.previewModeId);
  assert.ok(fs.lstatSync(t.next).isSymbolicLink());
});

// ------------------------------------------------------------------------------------------------
// Failures: each one must leave BOTH files exactly as they were (validate everything, then write).
// ------------------------------------------------------------------------------------------------

function expectFailure(t, reason, file, code) {
  const before = snapshot(t.manifest, t.propsFile);
  const result = rotatePreviewSecrets(t.pkg);
  assert.equal(result.ok, false, 'must fail');
  assert.equal(result.reason, reason);
  assert.equal(result.file, file);
  if (code) assert.equal(result.code, code);
  assert.match(result.code, /^E[A-Z]+$/);
  assert.deepEqual(Object.keys(result).sort(), ['code', 'file', 'ok', 'reason'], 'a failure carries nothing but those four fields');
  return { result, before };
}

test('a missing manifest fails, and server/preview-props.json is not touched', () => {
  const t = build();
  fs.rmSync(t.manifest);
  const { before } = expectFailure(t, 'missing', 'prerender-manifest.json', 'ENOENT');
  assert.deepEqual(snapshot(t.manifest, t.propsFile), before, 'preview-props.json must be left alone when the manifest cannot be rotated');
  assert.equal(fs.existsSync(t.manifest), false, 'a missing manifest must not be created');
  assert.deepEqual(tmpLeftovers(t.next, t.server), []);
});

test('a package without a .next directory fails like a missing manifest', () => {
  const root = scratch();
  fs.mkdirSync(path.join(root, 'pkg'));
  const result = rotatePreviewSecrets(path.join(root, 'pkg'));
  assert.deepEqual({ ok: result.ok, reason: result.reason, file: result.file, code: result.code }, { ok: false, reason: 'missing', file: 'prerender-manifest.json', code: 'ENOENT' });
});

// case 5 is a byte-order mark in front of valid JSON: JSON.parse refuses it, so the file counts as malformed and fails closed
const BAD_JSON = ['{"preview": {"previewModeId": "x", oops', '', 'not json', '{"a":1}}', '\uFEFF{"a":1}'];
for (const [index, text] of BAD_JSON.entries()) {
  test(`a malformed manifest fails (case ${index + 1}) and changes nothing`, () => {
    const t = build();
    fs.writeFileSync(t.manifest, text);
    const { before } = expectFailure(t, 'malformed', 'prerender-manifest.json', 'EINVAL');
    assert.deepEqual(snapshot(t.manifest, t.propsFile), before);
  });
  test(`a malformed server/preview-props.json fails (case ${index + 1}), and the manifest is not rotated either`, () => {
    const t = build();
    fs.writeFileSync(t.propsFile, text);
    const { before } = expectFailure(t, 'malformed', 'server/preview-props.json', 'EINVAL');
    assert.deepEqual(snapshot(t.manifest, t.propsFile), before, 'a failure on the second file must not leave the first one rotated');
    assert.deepEqual(tmpLeftovers(t.next, t.server), []);
  });
}

const wrongManifests = {
  'a top-level array': () => [],
  'null': () => null,
  'no "preview"': (t) => ({ ...t.body, preview: undefined }),
  '"preview" is null': (t) => ({ ...t.body, preview: null }),
  '"preview" is an array': (t) => ({ ...t.body, preview: [] }),
  '"preview" is a string': (t) => ({ ...t.body, preview: 'x' }),
  'one key missing': (t) => ({ ...t.body, preview: { previewModeId: 'a', previewModeSigningKey: 'b' } }),
  'a key that is a number': (t) => ({ ...t.body, preview: { ...t.built, previewModeSigningKey: 7 } }),
  'a key that is null': (t) => ({ ...t.body, preview: { ...t.built, previewModeEncryptionKey: null } }),
};
for (const [name, make] of Object.entries(wrongManifests)) {
  test(`an unexpected manifest shape fails: ${name}`, () => {
    const t = build();
    fs.writeFileSync(t.manifest, JSON.stringify(make(t)));
    const { before } = expectFailure(t, 'unexpected-shape', 'prerender-manifest.json', 'EINVAL');
    assert.deepEqual(snapshot(t.manifest, t.propsFile), before);
  });
}
const wrongProps = {
  'a top-level array': () => [],
  'null': () => null,
  'a string': () => 'x',
  'one key missing': (t) => ({ previewModeId: t.built.previewModeId, previewModeSigningKey: t.built.previewModeSigningKey }),
  'a key that is a number': (t) => ({ ...t.built, previewModeId: 1 }),
  'the keys sit under "preview" like in the manifest': (t) => ({ preview: t.built }),
};
for (const [name, make] of Object.entries(wrongProps)) {
  test(`an unexpected server/preview-props.json shape fails: ${name}`, () => {
    const t = build();
    fs.writeFileSync(t.propsFile, JSON.stringify(make(t)));
    const { before } = expectFailure(t, 'unexpected-shape', 'server/preview-props.json', 'EINVAL');
    assert.deepEqual(snapshot(t.manifest, t.propsFile), before, 'the manifest must not be rotated when preview-props.json is unusable');
  });
}

test('a server/preview-props.json that is a directory fails', () => {
  const t = build();
  fs.rmSync(t.propsFile);
  fs.mkdirSync(t.propsFile);
  const before = snapshot(t.manifest);
  const result = rotatePreviewSecrets(t.pkg);
  assert.deepEqual({ ok: result.ok, reason: result.reason, file: result.file, code: result.code }, { ok: false, reason: 'unreadable', file: 'server/preview-props.json', code: 'EISDIR' });
  assert.deepEqual(snapshot(t.manifest), before);
});

test('a dangling server/preview-props.json link fails (a file Next reads must not be skipped)', () => {
  const t = build();
  fs.rmSync(t.propsFile);
  fs.symlinkSync(path.join(t.root, 'does-not-exist.json'), t.propsFile);
  const before = snapshot(t.manifest);
  const result = rotatePreviewSecrets(t.pkg);
  assert.deepEqual({ ok: result.ok, reason: result.reason, file: result.file, code: result.code }, { ok: false, reason: 'missing', file: 'server/preview-props.json', code: 'ENOENT' });
  assert.deepEqual(snapshot(t.manifest), before);
});

test('a dangling manifest link fails', () => {
  const t = build();
  fs.rmSync(t.manifest);
  fs.symlinkSync(path.join(t.root, 'does-not-exist.json'), t.manifest);
  const result = rotatePreviewSecrets(t.pkg);
  assert.deepEqual({ ok: result.ok, reason: result.reason, file: result.file }, { ok: false, reason: 'missing', file: 'prerender-manifest.json' });
});

test('an unreadable manifest fails with EACCES', { skip: isRoot && 'root reads any file' }, () => {
  const t = build();
  fs.chmodSync(t.manifest, 0o000);
  const before = snapshot(t.propsFile);
  const result = rotatePreviewSecrets(t.pkg);
  assert.deepEqual({ ok: result.ok, reason: result.reason, file: result.file, code: result.code }, { ok: false, reason: 'unreadable', file: 'prerender-manifest.json', code: 'EACCES' });
  assert.deepEqual(snapshot(t.propsFile), before);
});

test('an unreadable server/preview-props.json fails with EACCES, and the manifest is not rotated', { skip: isRoot && 'root reads any file' }, () => {
  const t = build();
  fs.chmodSync(t.propsFile, 0o000);
  const before = snapshot(t.manifest);
  const result = rotatePreviewSecrets(t.pkg);
  assert.deepEqual({ ok: result.ok, reason: result.reason, file: result.file, code: result.code }, { ok: false, reason: 'unreadable', file: 'server/preview-props.json', code: 'EACCES' });
  assert.deepEqual(snapshot(t.manifest), before);
});

test('when .next cannot be written the manifest cannot be replaced: fails, nothing changes, no temp file', { skip: isRoot && 'root ignores directory modes' }, () => {
  const t = build();
  fs.chmodSync(t.next, 0o555);
  const { result, before } = expectFailure(t, 'unwritable', 'prerender-manifest.json');
  assert.match(result.code, /^(EACCES|EPERM|EROFS)$/);
  assert.deepEqual(snapshot(t.manifest, t.propsFile), before);
  assert.deepEqual(tmpLeftovers(t.next, t.server), []);
});

test('when only .next/server cannot be written: all-or-nothing, the staged manifest is thrown away', { skip: isRoot && 'root ignores directory modes' }, () => {
  const t = build();
  fs.chmodSync(t.server, 0o555);
  const { result, before } = expectFailure(t, 'unwritable', 'server/preview-props.json');
  assert.match(result.code, /^(EACCES|EPERM|EROFS)$/);
  assert.deepEqual(snapshot(t.manifest, t.propsFile), before, 'the manifest must still carry the old values: the second file could not be staged');
  assert.deepEqual(tmpLeftovers(t.next, t.server), [], 'the temp file staged for the manifest must be removed');
});

test('when the private directory behind a link cannot be written the rotation fails and leaves nothing behind', { skip: isRoot && 'root ignores directory modes' }, () => {
  const t = build({ props: false });
  const priv = scratch('pwrot-private-');
  const target = path.join(priv, 'prerender-manifest.json');
  fs.renameSync(t.manifest, target);
  fs.symlinkSync(target, t.manifest);
  fs.chmodSync(priv, 0o500);
  const before = snapshot(target);
  const result = rotatePreviewSecrets(t.pkg);
  assert.equal(result.ok, false);
  assert.equal(result.reason, 'unwritable');
  assert.deepEqual(snapshot(target), before);
  assert.deepEqual(fs.readdirSync(priv), ['prerender-manifest.json']);
});

test('a broken random source cannot leave a half-rotated tree', () => {
  const t = build();
  for (const bad of [() => null, () => ({}), () => ({ previewModeId: 'a', previewModeSigningKey: 'b', previewModeEncryptionKey: '' }), () => ({ previewModeId: 'a', previewModeSigningKey: 'b', previewModeEncryptionKey: 3 })]) {
    const before = snapshot(t.manifest, t.propsFile);
    const result = rotatePreviewSecrets(t.pkg, { generate: bad });
    assert.deepEqual({ ok: result.ok, reason: result.reason }, { ok: false, reason: 'internal' });
    assert.deepEqual(snapshot(t.manifest, t.propsFile), before);
  }
});

// ------------------------------------------------------------------------------------------------
// Launchers that overlap
// ------------------------------------------------------------------------------------------------

// Starts the helper's main() in `count` processes at the same instant (a gate file all of them wait for) on one tree.
// Returns every process' exit code and output.
async function overlapping(t, { count = 6 } = {}) {
  const driver = path.join(t.root, 'driver.mjs');
  fs.writeFileSync(driver, [
    "import fs from 'node:fs';",
    `import { main } from ${JSON.stringify(pathToFileURL(helper).href)};`,
    'const [pkg, gate, ready] = process.argv.slice(2);',
    "fs.writeFileSync(ready, '');",
    'const giveUp = Date.now() + 30000;',
    'while (!fs.existsSync(gate)) { if (Date.now() > giveUp) process.exit(3); /* every process waits here for the others */ }',
    'process.exitCode = main([pkg]);',
    '',
  ].join('\n'));
  const gate = path.join(t.root, `go-${crypto.randomBytes(4).toString('hex')}`);
  const children = Array.from({ length: count }, (_, index) => {
    const ready = `${gate}.ready-${index}`;
    const child = spawn(process.execPath, [driver, t.pkg, gate, ready], { stdio: ['ignore', 'pipe', 'pipe'] });
    const result = { ready, out: '', err: '', code: null };
    child.stdout.on('data', (chunk) => { result.out += chunk; });
    child.stderr.on('data', (chunk) => { result.err += chunk; });
    result.done = new Promise((resolve) => child.on('close', (code) => { result.code = code; resolve(); }));
    result.kill = () => child.kill('SIGKILL');
    return result;
  });
  try {
    const deadline = Date.now() + 15000;
    while (!children.every((child) => fs.existsSync(child.ready))) {
      assert.ok(Date.now() < deadline, 'the launchers did not all come up');
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    fs.writeFileSync(gate, '');
    await Promise.all(children.map((child) => child.done));
  } finally {
    for (const child of children) child.kill();
  }
  return children.map(({ code, out, err }) => ({ code, out, err }));
}

test('six launchers at once: all succeed, both files stay whole, fresh and owner-only, no temp file is left behind', async () => {
  const t = build();
  const runs = [];
  for (let round = 0; round < 3; round += 1) runs.push(...await overlapping(t));
  for (const run of runs) {
    assert.equal(run.code, 0, `a launcher failed: ${run.err.slice(0, 200)}`);
    assert.match(run.out, /^pi-web-rotate-preview: rotated prerender-manifest\.json, server\/preview-props\.json\n$/);
    assert.equal(run.err, '');
  }
  // Each file is replaced as a whole, so each holds ONE run's values. The two files can come from different runs when
  // launchers overlap (the manifest from one, server/preview-props.json from another); neither holds a published value.
  const files = [secretsOf(t.manifest, { manifest: true }), secretsOf(t.propsFile)];
  for (const holder of files) {
    for (const key of KEYS) {
      assert.equal(holder[key].length, LENGTHS[key], `${key} keeps its length`);
      assert.match(holder[key], /^[0-9a-f]+$/);
      assert.notEqual(holder[key], t.built[key], `${key} is not the build-time value`);
    }
    assert.deepEqual(runs.flatMap((run) => contains(run.out + run.err, holder)), [], 'no output carries a value');
  }
  assert.equal(readJson(t.manifest).preview.unrelatedPreviewKey, 'kept');
  assert.deepEqual(readJson(t.manifest).routes, t.body.routes);
  assert.deepEqual(tmpLeftovers(t.next, t.server), []);
  assert.equal(modeOf(t.manifest), 0o600);
  assert.equal(modeOf(t.propsFile), 0o600);
});

// ------------------------------------------------------------------------------------------------
// Nothing secret in any output
// ------------------------------------------------------------------------------------------------

test('no secret value reaches stdout, stderr, a result or a failure message', () => {
  // success, through the command line: the new values are only in the files
  const ok = build();
  const run = cli(ok.pkg);
  assert.equal(run.status, 0, run.stderr);
  const fresh = secretsOf(ok.propsFile);
  assert.deepEqual(contains(run.stdout + run.stderr, fresh), [], 'a new secret was printed');
  assert.deepEqual(contains(run.stdout + run.stderr, ok.built), [], 'a build-time secret was printed');
  assert.equal(run.stderr, '', 'nothing on stderr when it works');
  assert.match(run.stdout, /^pi-web-rotate-preview: rotated prerender-manifest\.json, server\/preview-props\.json\n$/, 'one short line');
  assert.deepEqual(contains(JSON.stringify(rotatePreviewSecrets(ok.pkg)), secretsOf(ok.propsFile)), [], 'a result carries a secret');

  // failure paths with known values: a stand-in random source, so the values are known even though nothing is written
  const canary = { previewModeId: `canary-id-${hex(8)}`, previewModeSigningKey: `canary-sign-${hex(8)}`, previewModeEncryptionKey: `canary-enc-${hex(8)}` };
  const cases = [];
  if (!isRoot) {
    const a = build(); fs.chmodSync(a.next, 0o555); cases.push(['unwritable .next', a]);
    const b = build(); fs.chmodSync(b.server, 0o555); cases.push(['unwritable .next/server', b]);
  }
  const c = build(); fs.writeFileSync(c.propsFile, '{"previewModeId": "'.concat(canary.previewModeId, '", ')); cases.push(['truncated props holding a canary', c]);
  const d = build(); fs.writeFileSync(d.manifest, `{"preview": {"previewModeId": "${canary.previewModeId}", "previewModeSigningKey": ${canary.previewModeSigningKey}`); cases.push(['truncated manifest holding a canary', d]);
  for (const [name, t] of cases) {
    const result = rotatePreviewSecrets(t.pkg, { generate: () => canary });
    assert.equal(result.ok, false, name);
    const everything = [JSON.stringify(result), formatFailure(result)].join('\n');
    assert.deepEqual(contains(everything, canary), [], `${name}: a secret is in the failure result`);
    // the same through the command line, where a SyntaxError message would quote the file's text
    const failed = cli(t.pkg);
    assert.equal(failed.status, 1, name);
    assert.deepEqual(contains(failed.stdout + failed.stderr, canary), [], `${name}: a secret reached the output`);
    assert.deepEqual(contains(failed.stdout + failed.stderr, t.built), [], `${name}: file content reached the output`);
    assert.equal(failed.stdout, '', `${name}: nothing on stdout when it fails`);
  }
});

test('the failure line is one fixed phrase and an allow-listed code: no path, no message', () => {
  const t = build();
  fs.writeFileSync(t.propsFile, '{ "previewModeId": ');
  const run = cli(t.pkg);
  assert.equal(run.status, 1);
  assert.equal(run.stdout, '');
  assert.match(run.stderr, /^pi-web-rotate-preview: server\/preview-props\.json is not valid JSON \(EINVAL\)\n$/);
  for (const needle of [t.root, os.tmpdir(), 'SyntaxError', 'Unexpected', '    at ']) {
    assert.equal(run.stderr.includes(needle), false, `the failure line carries ${JSON.stringify(needle)}`);
  }

  // a code that is not on the allow-list is never printed
  for (const code of ['EVIL\nforged line', 'lower', 'E', 'E'.repeat(40), 42, undefined, 'ERR_INVALID_ARG_TYPE']) {
    const line = formatFailure({ ok: false, reason: 'unreadable', file: 'prerender-manifest.json', code });
    assert.equal(line, 'pi-web-rotate-preview: prerender-manifest.json cannot be read (EUNKNOWN)', `code ${JSON.stringify(code)}`);
  }
  assert.equal(formatFailure({ ok: false, reason: 'unreadable', file: 'prerender-manifest.json', code: 'EACCES' }),
    'pi-web-rotate-preview: prerender-manifest.json cannot be read (EACCES)');
});

test('an error code of the kernel survives: the unreadable and unwritable lines name EACCES', { skip: isRoot && 'root ignores modes' }, () => {
  const a = build();
  fs.chmodSync(a.manifest, 0o000);
  assert.match(cli(a.pkg).stderr, /^pi-web-rotate-preview: prerender-manifest\.json cannot be read \(EACCES\)\n$/);
  const b = build();
  fs.chmodSync(b.server, 0o555);
  assert.match(cli(b.pkg).stderr, /^pi-web-rotate-preview: server\/preview-props\.json cannot be replaced \((EACCES|EPERM|EROFS)\)\n$/);
});

// ------------------------------------------------------------------------------------------------
// The command line
// ------------------------------------------------------------------------------------------------

test('the command line: usage errors exit 1 with one line on stderr and nothing on stdout', () => {
  for (const args of [[], ['a', 'b'], ['']]) {
    const run = cli(...args);
    assert.equal(run.status, 1, JSON.stringify(args));
    assert.equal(run.stdout, '');
    assert.equal(run.stderr, 'pi-web-rotate-preview: usage: pi-web-rotate-preview.mjs <pi-web package root> (EINVAL)\n');
  }
});

test('the command line runs when started through a symlink, from another directory, with a relative path', () => {
  const t = build();
  const link = path.join(t.root, 'linked-helper.mjs');
  fs.symlinkSync(helper, link);
  const run = spawnSync(process.execPath, [link, 'pkg'], { cwd: t.root, encoding: 'utf8', timeout: 20000 });
  assert.equal(run.status, 0, run.stderr);
  assert.match(run.stdout, /^pi-web-rotate-preview: rotated /);
  assert.notEqual(secretsOf(t.propsFile).previewModeId, t.built.previewModeId, 'started through a link, the helper must still do its job');
});

test('a package root with spaces and non-ASCII characters works, on the command line and through the function', () => {
  const t = build();
  const odd = path.join(t.root, 'pi web 測試 ünï', 'lib', 'pkg');
  fs.mkdirSync(path.dirname(odd), { recursive: true });
  fs.renameSync(t.pkg, odd);
  const run = cli(odd);
  assert.equal(run.status, 0, run.stderr);
  assert.match(run.stdout, /^pi-web-rotate-preview: rotated prerender-manifest\.json, server\/preview-props\.json\n$/);
  assert.equal(run.stdout.includes('測試'), false, 'the success line names no path');
  const props = path.join(odd, '.next/server/preview-props.json');
  assert.notEqual(secretsOf(props).previewModeId, t.built.previewModeId);
  assert.deepEqual(secretsOf(props), secretsOf(path.join(odd, '.next/prerender-manifest.json'), { manifest: true }));
  assert.equal(rotatePreviewSecrets(odd).ok, true);
});

test('a large manifest (tens of thousands of routes, a few MiB) is rotated whole, and its content is kept', () => {
  const t = build();
  const routes = {};
  for (let index = 0; index < 20000; index += 1) {
    routes[`/blog/post-${index}`] = { initialRevalidateSeconds: 60, srcRoute: '/blog/[slug]', dataRoute: `/_next/data/build/blog/post-${index}.json` };
  }
  rewrite(t.manifest, { ...t.body, routes });
  assert.ok(fs.statSync(t.manifest).size > 3 * 1024 * 1024, 'the fixture is a few MiB');
  assert.equal(rotatePreviewSecrets(t.pkg).ok, true);
  const after = readJson(t.manifest);
  assert.deepEqual(after.routes, routes);
  assert.notEqual(after.preview.previewModeId, t.built.previewModeId);
  assert.equal(after.preview.unrelatedPreviewKey, 'kept');
  assert.deepEqual(tmpLeftovers(t.next, t.server), []);
});

test('importing the module runs nothing and prints nothing', () => {
  const run = spawnSync(process.execPath, ['--input-type=module', '-e', `await import(${JSON.stringify(pathToFileURL(helper).href)})`], { encoding: 'utf8', timeout: 20000 });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout + run.stderr, '');
});

test('main() writes exactly one line to the stream it is given and returns the exit code', () => {
  const t = build();
  const out = []; const err = [];
  const streams = { out: { write: (x) => out.push(x) }, err: { write: (x) => err.push(x) } };
  assert.equal(main([t.pkg], streams), 0);
  assert.equal(out.length, 1); assert.equal(err.length, 0);
  fs.rmSync(t.manifest);
  assert.equal(main([t.pkg], streams), 1);
  assert.equal(out.length, 1); assert.equal(err.length, 1);
  assert.match(err[0], /^pi-web-rotate-preview: prerender-manifest\.json is missing \(ENOENT\)\n$/);
});
