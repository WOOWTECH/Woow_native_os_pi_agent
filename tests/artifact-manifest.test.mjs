import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { pathToFileURL } from 'node:url';
import { assertPiWebSemver } from './pi-web-semver.mjs';
import { expectedManifest, receiptName, verifyManifest, writeManifest } from '../lib/artifact-manifest.mjs';

const repo = path.resolve(import.meta.dirname, '..');
const pins = Object.fromEntries(execFileSync('bash', ['-c',
  '. "$1/lib/pins.sh"; printf "%s\\n" "$PIN_PI_WEB_VERSION" "$PIN_PI_WEB_REF" "$PIN_OMNIGENT_UI_SHA256" "$PIN_OMNIGENT_PLUGIN_VERSION" "$PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT" "$PIN_PASEO_PLUGIN_VERSION" "$PIN_PASEO_PLUGIN_SHA256"', '_', repo],
{ encoding: 'utf8' }).trim().split('\n').map((value, i) => [['version', 'ref', 'adapter', 'pluginVersion', 'pluginCommit', 'paseoVersion', 'paseoSha256'][i], value]));
// The Omnigent plugin that is bundled: the package, and the commit of the plugin's repository that it was built from, are the ones that
// lib/pins.sh pins. The manifest has to agree with them (it is the other place that names them, so a build vendored again by changing one
// and not the other fails here); neither is written out in this file.
const pluginFile = `woowtech-pi-omnigent-plugin-${pins.pluginVersion}.tgz`;
const paseoFile = `woowtech-pi-paseo-${pins.paseoVersion}.tgz`;
// The receipt names the adapter the piweb stage applies: the plugin's combined adapter (PIN_OMNIGENT_UI_SHA256). From
// 0.2.30 with Omnigent plugin 0.3.53 it is made on the pinned Pi Web 0.26.1 again, so the kit no longer carries its own
// copy (rootfs/pi-web/combined-0.26.1.adapter.patch, PIN_PIWEB_ADAPTER_PATCH, of the earlier 0.2.30 drafts).
const expected = () => expectedManifest(repo, 'linux', 'x64', pins.version, pins.ref, pins.adapter);
test("the kit carries no combined adapter of its own: the plugin's is made on the pinned Pi Web", () => {
  assert.doesNotMatch(fs.readFileSync(path.join(repo, 'lib/pins.sh'), 'utf8'), /^PIN_PIWEB_ADAPTER_/m);
  assert.equal(fs.existsSync(path.join(repo, 'rootfs/pi-web/combined-0.26.1.adapter.patch')), false);
  const meta = JSON.parse(execFileSync('tar', ['-xOzf', path.join(repo, 'candidate-packages', pluginFile), 'package/integrations/pi-web/combined.adapter-meta.json']));
  assert.equal(meta.baseCommit, pins.ref);
  assert.equal(meta.piWebVersion, pins.version);
});
function fixture(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'native-artifact-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const tree = path.join(dir, 'tree'), pkg = path.join(tree, 'lib/node_modules/@agegr/pi-web');
  fs.mkdirSync(pkg, { recursive: true });
  fs.writeFileSync(path.join(pkg, 'package.json'), JSON.stringify({ version: pins.version }));
  for (const name of ['.next/BUILD_ID', '.next/server/app/omnigent/page.js', '.next/server/app/paseo/setup/page.js',
    '.next/server/app/ai-accounts/route.js', '.next/server/app/api/ai-accounts/route.js']) {
    fs.mkdirSync(path.dirname(path.join(pkg, name)), { recursive: true });
    fs.writeFileSync(path.join(pkg, name), 'fixture');
  }
  const manifest = expected();
  const save = () => fs.writeFileSync(path.join(tree, receiptName), JSON.stringify(manifest));
  save(); return { dir, tree, pkg, manifest, save };
}
test('matching release, platform and exact frozen archives are accepted', t => {
  const f = fixture(t); verifyManifest(f.tree, expected());
});
for (const [name, mutate] of [
  ['old native version', m => { m.version = '0.2.7'; }],
  ['the preceding 0.2.20 release', m => { m.version = '0.2.20'; }],
  ['wrong architecture', m => { m.arch = 'arm64'; }],
  ['wrong platform', m => { m.os = 'macos'; }],
  ['stale combined adapter', m => { m.adapterSha256 = '0'.repeat(64); }],
  ['stale AI accounts patch', m => { m.aiAccountsPatchSha256 = '0'.repeat(64); }],
  ['a build without the AI accounts patch', m => { delete m.aiAccountsPatchSha256; }],
  ['stale Pi Web source', m => { m.piWebRef = '0'.repeat(40); }],
  ['changed packaged bytes', m => { m.packages[0].sha256 = '0'.repeat(64); }],
  ['missing shared package', m => { m.packages.pop(); }],
]) test(`rejects ${name}`, t => {
  const f = fixture(t); mutate(f.manifest); f.save();
  assert.throws(() => verifyManifest(f.tree, expected()), /does not match/);
});
test('legacy artifact without provenance cannot satisfy the current release', t => {
  const f = fixture(t); fs.unlinkSync(path.join(f.tree, receiptName));
  assert.throws(() => verifyManifest(f.tree, expected()), /ENOENT/);
});
test('a receipt cannot hide missing compiled Agent Connect routes', t => {
  const f = fixture(t); fs.unlinkSync(path.join(f.pkg, '.next/server/app/paseo/setup/page.js'));
  assert.throws(() => verifyManifest(f.tree, expected()), /ENOENT/);
});
test('a receipt cannot hide missing compiled AI accounts routes', t => {
  for (const route of ['.next/server/app/ai-accounts/route.js', '.next/server/app/api/ai-accounts/route.js']) {
    const f = fixture(t); fs.unlinkSync(path.join(f.pkg, route));
    assert.throws(() => verifyManifest(f.tree, expected()), /ENOENT/, route);
  }
});
test('the receipt records the AI accounts patch that lib/pins.sh pins', () => {
  const pinned = execFileSync('bash', ['-c', '. "$1/lib/pins.sh"; printf %s "$PIN_AI_ACCOUNTS_PATCH_SHA256"', '_', repo], { encoding: 'utf8' });
  assert.match(pinned, /^[a-f0-9]{64}$/);
  assert.equal(expected().aiAccountsPatchSha256, pinned);
});
// Exercise Node's resolution order in a small artifact fixture. The preview test repeats
// the check on the actual build, including any nested copies left by npm prune.
function semverFixture(t, rootVersion, sdkVersion) {
  const { pkg, tree } = fixture(t);
  const name = '@earendil-works/pi-coding-agent';
  const sdk = path.join(pkg, 'node_modules', name);
  const manager = path.join(sdk, 'dist/core/package-manager.js');
  fs.mkdirSync(path.dirname(manager), { recursive: true });
  fs.writeFileSync(manager, 'export class DefaultPackageManager {}');
  const checker = path.join(sdk, 'dist/utils/version-check.js');
  fs.mkdirSync(path.dirname(checker), { recursive: true });
  fs.writeFileSync(checker, 'import { valid } from "semver";');
  fs.writeFileSync(path.join(sdk, 'package.json'), JSON.stringify({ name, version: '1.4.0', type: 'module' }));
  fs.writeFileSync(path.join(pkg, 'package.json'), JSON.stringify({
    version: pins.version, dependencies: { [name]: '1.4.0', semver: '7.8.6' },
  }));
  for (const [base, version] of [[pkg, rootVersion], [sdk, sdkVersion]]) {
    if (!version) continue;
    const dir = path.join(base, 'node_modules/semver');
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'package.json'), JSON.stringify({ name: 'semver', version }));
    fs.writeFileSync(path.join(dir, 'index.js'), "exports.maxSatisfying = () => '1.2.3';\n");
  }
  return { pkg, manager, checker, sdk, tree };
}
test('Pi Web and the installed SDK can share the root semver 7.8.6', async t => {
  await assertPiWebSemver(semverFixture(t, '7.8.6').pkg);
});
test('a current SDK copy cannot hide the old Pi Web root semver', async t => {
  const { pkg } = semverFixture(t, '7.8.5', '7.8.6');
  await assert.rejects(assertPiWebSemver(pkg), /Pi Web root installed semver/);
});
test('a current Pi Web root cannot hide stale semver under the SDK', async t => {
  const { pkg } = semverFixture(t, '7.8.6', '7.8.5');
  await assert.rejects(assertPiWebSemver(pkg), /Pi SDK installed semver/);
});
test('a current package manager cannot hide a stale copy used only by the SDK version checker', async t => {
  const { pkg, checker } = semverFixture(t, '7.8.6');
  const shadow = path.join(path.dirname(checker), 'node_modules/semver');
  fs.mkdirSync(shadow, { recursive: true });
  fs.writeFileSync(path.join(shadow, 'package.json'), JSON.stringify({ name: 'semver', version: '7.8.5' }));
  fs.writeFileSync(path.join(shadow, 'index.js'), 'exports.maxSatisfying = () => "1.2.3";');
  await assert.rejects(assertPiWebSemver(pkg), /Pi SDK version checker resolved semver outside/);
});
test('a missing SDK version checker cannot pass by resolving root semver', async t => {
  const { pkg, checker } = semverFixture(t, '7.8.6');
  fs.unlinkSync(checker);
  await assert.rejects(assertPiWebSemver(pkg), /ENOENT.*version-check\.js/);
});
test('an SDK manifest with the fixed version cannot hide different JavaScript', async t => {
  const { pkg, sdk } = semverFixture(t, '7.8.6', '7.8.6');
  fs.appendFileSync(path.join(sdk, 'node_modules/semver/index.js'), '// divergent code');
  await assert.rejects(assertPiWebSemver(pkg), /semver content/);
});
test('an ancestor semver installation cannot stand in for the Pi Web root', async t => {
  const { pkg, tree } = semverFixture(t, '7.8.6');
  fs.renameSync(path.join(pkg, 'node_modules/semver'), path.join(tree, 'lib/node_modules/semver'));
  await assert.rejects(assertPiWebSemver(pkg), /Pi Web root resolved semver outside/);
});
test('a missing SDK package manager cannot pass by resolving root semver', async t => {
  const { pkg, manager } = semverFixture(t, '7.8.6');
  fs.unlinkSync(manager);
  await assert.rejects(assertPiWebSemver(pkg), /ENOENT.*package-manager\.js/);
});
test('the preview check rejects stale SDK semver before starting a server', t => {
  const { pkg, tree } = semverFixture(t, '7.8.6', '7.8.5');
  fs.mkdirSync(path.join(pkg, 'bin'));
  fs.writeFileSync(path.join(pkg, 'bin/pi-web.js'), '');
  // No preview keys. Even if the semver check goes missing, the fixture cannot start a server.
  fs.writeFileSync(path.join(pkg, '.next/prerender-manifest.json'), '{}');
  const result = spawnSync(process.execPath, [path.join(repo, 'tests/pi-web-preview-live.mjs')], {
    encoding: 'utf8', env: { HOME: tree, PATH: process.env.PATH, TMPDIR: tree, PIWEB_TREE: tree },
  });
  assert.equal(result.status, 1, result.stderr);
  assert.match(result.stdout, /FAIL .*semver 7\.8\.6/);
});

test('source writer binds the actual checked-out source commit', t => {
  const f = fixture(t);
  const git = args => execFileSync('git', ['-C', f.pkg, ...args], { encoding: 'utf8' }).trim();
  git(['init', '-q']); git(['add', '.']);
  git(['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'fixture']);
  assert.throws(() => writeManifest(f.tree, expected()), /source build ref/);
  f.manifest.piWebRef = git(['rev-parse', 'HEAD']);
  writeManifest(f.tree, f.manifest); verifyManifest(f.tree, f.manifest);
});
test('real installer rejects an old tree without deleting the existing installation', t => {
  const f = fixture(t), install = path.join(f.dir, 'install');
  fs.mkdirSync(path.join(install, 'node/bin'), { recursive: true });
  fs.symlinkSync(process.execPath, path.join(install, 'node/bin/node'));
  fs.mkdirSync(path.join(install, 'piweb'), { recursive: true });
  const retained = path.join(install, 'piweb/existing.txt'); fs.writeFileSync(retained, 'retain');
  f.manifest.version = '0.2.7'; f.save();
  const archive = path.join(f.dir, 'piweb-stale-linux-x64.tar.gz');
  execFileSync('tar', ['czf', archive, '-C', f.tree, '.']);
  const result = spawnSync('bash', [path.join(repo, 'install.sh'), 'piweb'], {
    cwd: repo, encoding: 'utf8', env: { HOME: f.dir, PATH: process.env.PATH,
      PI_AGENT_HOME: install, PI_AGENT_PIWEB_ARTIFACT: archive },
  });
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /release binding failed/);
  assert.equal(fs.readFileSync(retained, 'utf8'), 'retain');
});

test('every frozen candidate binds the source commit it was packed from', () => {
  for (const row of expected().packages) {
    assert.match(row.sourceCommit, /^[a-f0-9]{40}$/, row.file);
    assert.equal(row.sourceFreezeSha256, undefined, row.file);
    assert.equal(row.releaseHandoffSha256, undefined, row.file);
  }
  // Candidate source, not yet reviewed (docs/OWNED-DRAFT-AUTHORITY-REVIEW.md records no review of this commit): the
  // archive was reproduced from it by hand with git archive and npm pack, and this test does not repeat that.
  assert.match(pins.pluginCommit, /^[a-f0-9]{40}$/, 'PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT in lib/pins.sh');
  assert.equal(expected().packages.find(x => x.file === pluginFile).sourceCommit, pins.pluginCommit);
});
// A reviewed candidate frozen before it had a commit (as 0.3.35 was) keeps its
// freeze and handoff identity instead; never both kinds of provenance.
const freezeOnly = row => { delete row.sourceCommit; row.sourceFreezeSha256 = 'b'.repeat(64); row.releaseHandoffSha256 = 'c'.repeat(64); };
function withPluginRow(t, mutate) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'candidate-provenance-'));
  t.after(() => fs.rmSync(dir, { recursive:true, force:true }));
  fs.copyFileSync(path.join(repo,'VERSION'),path.join(dir,'VERSION'));
  fs.cpSync(path.join(repo,'candidate-packages'),path.join(dir,'candidate-packages'),{recursive:true});
  fs.mkdirSync(path.join(dir,'rootfs'),{recursive:true}); fs.cpSync(path.join(repo,'rootfs/pi-web'),path.join(dir,'rootfs/pi-web'),{recursive:true});
  const file=path.join(dir,'candidate-packages/manifest.json');
  const value=JSON.parse(fs.readFileSync(file));
  mutate(value.artifacts.find(x => x.file === pluginFile));
  fs.writeFileSync(file,JSON.stringify(value));
  return dir;
}
test('a pre-commit candidate retains exact freeze and handoff provenance', t => {
  const dir = withPluginRow(t, freezeOnly);
  const row = expectedManifest(dir,'linux','x64',pins.version,pins.ref,pins.adapter).packages.find(x => x.file === pluginFile);
  assert.equal(row.sourceCommit, undefined);
  assert.equal(row.sourceFreezeSha256, 'b'.repeat(64));
  assert.equal(row.releaseHandoffSha256, 'c'.repeat(64));
});
for (const [label, mutate] of [
  ['missing freeze', row => { freezeOnly(row); delete row.sourceFreezeSha256; }],
  ['malformed freeze', row => { freezeOnly(row); row.sourceFreezeSha256 = 'not-a-pin'; }],
  ['missing handoff', row => { freezeOnly(row); delete row.releaseHandoffSha256; }],
  ['ambiguous commit and freeze', row => { row.sourceFreezeSha256 = 'b'.repeat(64); }],
  ['malformed commit', row => { row.sourceCommit = 'not-a-commit'; }],
]) test(`source candidate rejects ${label}`, t => {
  const dir = withPluginRow(t, mutate);
  assert.throws(() => expectedManifest(dir,'linux','x64',pins.version,pins.ref,pins.adapter));
});

test('paired archives bind exact source and runtime provenance', () => {
  const rows = JSON.parse(fs.readFileSync(path.join(repo, 'candidate-packages/manifest.json'))).artifacts;
  assert.equal(pins.paseoVersion, '0.1.35-antigravity.0');
  const paseo = rows.find(x => x.file === paseoFile);
  assert.equal(paseo.sha256, pins.paseoSha256);
  const omni = rows.find(x => x.file === pluginFile);
  // DRAFT: the head of draft WOOWTECH/pi-paseo-plugin#39; the main commit replaces it after the merge.
  assert.equal(paseo.sourceCommit, '911ad26c6cc458c0541303ae2b048cda6807e2b6');
  // 0.1.35-antigravity.0: the Paseo runtime's ws 8.23.0 -> 8.23.4 (the 2026-12-30/31 advisories) moves the runtime revision.
  assert.equal(paseo.runtimeRevision, '0.18.1-r1-379bf00e0178');
  assert.equal(paseo.runtimeLockSha256, '379bf00e01786bf06aa1bedf9181b78d1ae88d157a07fdd007d84da557213319');
  assert.equal(omni.sourceCommit, pins.pluginCommit);
  for (const row of [paseo, omni]) {
    assert.match(row.status, /not released separately/);
    assert.equal(row.releaseURL, undefined);
  }
});

test('actual paired archives agree on adapter, runtime lock and provenance', () => {
  const rows = JSON.parse(fs.readFileSync(path.join(repo, 'candidate-packages/manifest.json'))).artifacts;
  const paseo = rows.find(x => x.file.startsWith('woowtech-pi-paseo-'));
  const omni = rows.find(x => x.file.startsWith('woowtech-pi-omnigent-plugin-'));
  const member = (row, name) => execFileSync('tar', ['-xOzf', path.join(repo, 'candidate-packages', row.file), `package/${name}`]);
  const sha = data => createHash('sha256').update(data).digest('hex');
  const meta = JSON.parse(member(omni, 'integrations/pi-web/combined.adapter-meta.json'));
  const ac = JSON.parse(member(paseo, 'package.json'));
  assert.equal(paseo.file, paseoFile);
  assert.equal(omni.file, pluginFile);
  assert.equal(ac.version, pins.paseoVersion);
  assert.equal(ac.dependencies.semver, '7.8.6');
  assert.equal(meta.paseo.packageVersion, pins.paseoVersion);
  assert.equal(meta.omnigent.packageVersion, pins.pluginVersion);
  const lock = member(paseo, 'runtime/package-lock.json');
  assert.equal(sha(lock), paseo.runtimeLockSha256);
  // ws 8.0.0-8.23.3: four high advisories (2026-12-30/31), fixed in 8.23.4. The Paseo daemon is a WebSocket server
  // (127.0.0.1:6769 and the relay); Agent Connect's own ws and Pi Web's (the combined adapter's override) are clients.
  const wsAtLeast = version => { const [a, b, c] = version.split('.').map(Number); return a > 8 || (a === 8 && (b > 23 || (b === 23 && c >= 4))); };
  const runtimeWs = Object.entries(JSON.parse(lock).packages).filter(([key]) => key.endsWith('node_modules/ws')).map(([, row]) => row.version);
  assert.ok(runtimeWs.length >= 1 && runtimeWs.every(wsAtLeast), `Paseo runtime ws ${runtimeWs}`);
  assert.ok(wsAtLeast(ac.dependencies.ws), `Agent Connect ws ${ac.dependencies.ws}`);
  assert.match(String(member(omni, 'integrations/pi-web/combined.adapter.patch')), /^\+    "ws": "8\.23\.4",$/m);
  assert.equal(paseo.runtimeRevision, `0.18.1-r1-${sha(lock).slice(0, 12)}`);
  assert.equal(sha(member(omni, 'integrations/pi-web/combined.adapter.patch')), pins.adapter);
  assert.equal(meta.patchSha256, pins.adapter);
  assert.equal(meta.paseo.adapterPatchSha256, sha(member(paseo, 'host/adapter.patch')));
  assert.equal(meta.draftProvenance.sourceCommit, paseo.sourceCommit);
  assert.equal(meta.draftProvenance.archiveSha256, paseo.sha256);
  assert.equal(meta.draftProvenance.runtimeRevision, paseo.runtimeRevision);
  assert.equal(meta.draftProvenance.runtimeLockSha256, paseo.runtimeLockSha256);
});

// Pi SDK 1.11's resource loader (Pi Web 0.25.0) warns about every extension package whose package.json lists one of the
// packages that the host provides under "dependencies", once for each new conversation ("Host-provided extension packages
// must be declared in peerDependencies with a "*" range, not dependencies: ..."). Agent Connect 0.1.33-antigravity.0 (native
// 0.2.25 and 0.2.26) listed @earendil-works/pi-coding-agent there; 0.1.34-antigravity.0 declares it as a peer only. The
// list is the SDK's own (HOST_PROVIDED_EXTENSION_PACKAGES in dist/core/resource-loader.js of 1.11.0).
const HOST_PROVIDED = ['@earendil-works/pi-agent-core', '@earendil-works/pi-ai', '@earendil-works/pi-coding-agent', '@earendil-works/pi-tui',
  '@mariozechner/pi-agent-core', '@mariozechner/pi-ai', '@mariozechner/pi-coding-agent', '@mariozechner/pi-tui', '@sinclair/typebox', 'typebox'];
function hostProvidedDependencies(archive) {
  const manifest = JSON.parse(execFileSync('tar', ['-xOzf', archive, 'package/package.json']));
  const found = [];
  for (const field of ['dependencies', 'optionalDependencies']) {
    const listed = manifest[field];
    if (listed && typeof listed === 'object' && !Array.isArray(listed)) {
      for (const name of Object.keys(listed)) if (HOST_PROVIDED.includes(name)) found.push(`${field}.${name}`);
    }
  }
  for (const field of ['bundleDependencies', 'bundledDependencies']) {
    for (const name of Array.isArray(manifest[field]) ? manifest[field] : []) if (HOST_PROVIDED.includes(name)) found.push(`${field}.${name}`);
  }
  return { manifest, found };
}

test('no vendored package lists a package the Pi host provides under dependencies', () => {
  const rows = JSON.parse(fs.readFileSync(path.join(repo, 'candidate-packages/manifest.json'))).artifacts;
  assert.ok(rows.length >= 3);
  for (const row of rows) {
    const { manifest, found } = hostProvidedDependencies(path.join(repo, 'candidate-packages', row.file));
    assert.deepEqual(found, [], `${row.file} lists ${found.join(', ')}: Pi SDK 1.11 warns about it in every new conversation`);
    if (manifest.pi?.extensions) {
      assert.ok(manifest.peerDependencies?.['@earendil-works/pi-coding-agent'], `${row.file} is a Pi extension and declares no Pi SDK peer`);
    }
  }
  const paseo = rows.find(x => x.file === paseoFile);
  const { manifest } = hostProvidedDependencies(path.join(repo, 'candidate-packages', paseo.file));
  assert.equal(manifest.peerDependencies['@earendil-works/pi-coding-agent'], '*');
});

test('the host-provided dependency check finds a package like Agent Connect 0.1.33-antigravity.0', t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'native-host-provided-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  fs.mkdirSync(path.join(dir, 'package'));
  fs.writeFileSync(path.join(dir, 'package/package.json'), JSON.stringify({ name: '@woowtech/pi-paseo', version: '0.1.33-antigravity.0',
    pi: { extensions: ['./extensions/index.ts'] }, peerDependencies: { '@earendil-works/pi-coding-agent': '>=1.0.0' },
    dependencies: { '@earendil-works/pi-coding-agent': '>=1.0.0', semver: '7.8.6' } }));
  execFileSync('tar', ['-czf', path.join(dir, 'old.tgz'), '-C', dir, 'package']);
  assert.deepEqual(hostProvidedDependencies(path.join(dir, 'old.tgz')).found, ['dependencies.@earendil-works/pi-coding-agent']);
});

test('native Pi policy blocks missing fallback and preserves existing launchers and explicit opt-out', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'native-provider-boundary-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const ac = path.join(dir, 'ac'), install = path.join(dir, 'install'), bin = path.join(install, 'bin');
  fs.mkdirSync(ac); fs.mkdirSync(bin, { recursive: true });
  execFileSync('tar', ['-xzf', path.join(repo, 'candidate-packages', paseoFile), '--strip-components=1', '-C', ac]);
  const { resolveProviderLaunchers } = await import(pathToFileURL(path.join(ac, 'src/provider-launchers.mjs')).href);
  const node = path.join(install, 'node/bin/node');
  fs.mkdirSync(path.dirname(node), { recursive: true }); fs.symlinkSync(process.execPath, node);
  for (const file of ['pi', 'pi-agent-env.sh']) fs.copyFileSync(path.join(repo, 'rootfs/bin', file), path.join(bin, file));
  fs.chmodSync(path.join(bin, 'pi'), 0o755);
  for (const name of ['npm', 'claude', 'codex']) fs.writeFileSync(path.join(bin, name), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  const cli = path.join(install, 'piweb/lib/node_modules/@agegr/pi-web/node_modules/@earendil-works/pi-coding-agent/dist/cli.js');
  fs.mkdirSync(path.dirname(cli), { recursive: true }); fs.writeFileSync(cli, "console.log('1.4.0')\n");
  const loc = { home: path.join(dir, 'home'), agentDir: path.join(dir, 'data') };
  fs.mkdirSync(loc.home); fs.mkdirSync(loc.agentDir);
  const env = { HOME: loc.home, PI_AGENT_HOME: install, PATH: `${bin}:/usr/bin:/bin`, PI_PASEO_BLOCK_LEGACY_PI_INSTALL: '1' };
  const npmCalls = [];
  const run = async (command, args, options) => {
    if (path.basename(command) === 'npm') { npmCalls.push(args); throw Object.assign(new Error('offline fixture'), { code: 'COMMAND_FAILED' }); }
    if (path.basename(command) === 'pi') {
      try { return execFileSync(command, args, { env: options.env, encoding: 'utf8' }); }
      catch { throw Object.assign(new Error('wrapper failed'), { code: 'COMMAND_FAILED' }); }
    }
    return '1.4.0\n';
  };
  let result = await resolveProviderLaunchers(loc, { installMissing: true, env, run });
  assert.equal(result.pi.command, path.join(bin, 'pi')); assert.equal(result.pi.version, '1.4.0');
  assert.deepEqual(npmCalls, []);
  fs.unlinkSync(cli);
  result = await resolveProviderLaunchers(loc, { installMissing: true, env, run });
  assert.equal(result.pi.startup, 'COMMAND_FAILED'); assert.deepEqual(npmCalls, []);
  fs.unlinkSync(path.join(bin, 'pi'));
  result = await resolveProviderLaunchers(loc, { installMissing: true, env, run });
  assert.equal(result.pi.startup, 'PI_LEGACY_INSTALL_BLOCKED');
  assert.match(result.pi.message, /legacy Pi 1\.0\.0/);
  assert.equal(result.claude.startup, 'ready'); assert.equal(result.codex.startup, 'ready');
  assert.deepEqual(npmCalls, []);
  const existingPi = path.join(loc.home, '.local/share/pi-paseo/providers/node_modules/.bin/pi');
  fs.mkdirSync(path.dirname(existingPi), { recursive: true });
  fs.writeFileSync(existingPi, '#!/bin/sh\necho 1.0.0\n', { mode: 0o755 });
  result = await resolveProviderLaunchers(loc, { installMissing: true, env, run });
  assert.equal(result.pi.command, existingPi); assert.equal(result.pi.version, '1.0.0');
  assert.deepEqual(npmCalls, []);
  fs.unlinkSync(existingPi);
  result = await resolveProviderLaunchers(loc, { installMissing: true, env: { ...env, PI_PASEO_BLOCK_LEGACY_PI_INSTALL: '0' }, run });
  assert.equal(result.pi.startup, 'PROVIDER_INSTALL_FAILED');
  assert.equal(npmCalls.length, 1);
  assert.ok(npmCalls[0].includes('@earendil-works/pi-coding-agent@1.0.0'));
});

// A prerelease native build is exercised with the shipped archive presented under a valid SemVer prerelease
// filename: identical bytes, so the manifest digest still binds the file.
function prereleaseFixture(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'native-prerelease-manifest-'));
  t.after(() => fs.rmSync(dir, { recursive:true, force:true }));
  fs.writeFileSync(path.join(dir, 'VERSION'), '0.2.18-rc.1\n');
  fs.cpSync(path.join(repo, 'candidate-packages'), path.join(dir, 'candidate-packages'), { recursive:true });
  fs.mkdirSync(path.join(dir, 'rootfs'), { recursive:true }); fs.cpSync(path.join(repo, 'rootfs/pi-web'), path.join(dir, 'rootfs/pi-web'), { recursive:true });
  const file = path.join(dir, 'candidate-packages/manifest.json');
  const value = JSON.parse(fs.readFileSync(file));
  const row = value.artifacts.find(x => x.file.includes('paseo-'));
  const prerelease = 'woowtech-pi-paseo-0.1.28-rc.1.tgz';
  fs.renameSync(path.join(dir, 'candidate-packages', row.file), path.join(dir, 'candidate-packages', prerelease));
  row.file = prerelease;
  fs.writeFileSync(file, JSON.stringify(value, null, 2) + '\n');
  return dir;
}
test('native prerelease accepts a package archive with a valid SemVer prerelease filename', t => {
  const dir = prereleaseFixture(t);
  const expected = expectedManifest(dir, 'linux', 'x64', pins.version, pins.ref, pins.adapter);
  assert.equal(expected.version, '0.2.18-rc.1');
  assert.ok(expected.packages.some(x => x.file === 'woowtech-pi-paseo-0.1.28-rc.1.tgz'));
});
for (const invalid of [
  '../woowtech-pi-paseo-0.1.28-rc.1.tgz',
  'woowtech-pi-paseo-0.1.28-rc.01.tgz',
  'woowtech-pi-paseo-0.1.28-.tgz',
]) test(`native prerelease refuses unsafe or invalid archive filename ${invalid}`, t => {
  const dir = prereleaseFixture(t);
  const manifestPath = path.join(dir, 'candidate-packages/manifest.json');
  const value = JSON.parse(fs.readFileSync(manifestPath));
  value.artifacts.find(x => x.file.includes('paseo-')).file = invalid;
  fs.writeFileSync(manifestPath, JSON.stringify(value, null, 2) + '\n');
  assert.throws(() => expectedManifest(dir, 'linux', 'x64', pins.version, pins.ref, pins.adapter));
});
