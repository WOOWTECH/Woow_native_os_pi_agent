#!/usr/bin/env node
/**
 * Do the four install-time plugin patches cover the plugin this kit pins? Fails loudly when they do not.
 *
 *   node tests/plugin-patch-coverage.mjs [--root <kit>] [--tgz <plugin archive>] [--pinned-only]
 *
 * Why this exists. rootfs/bin/omnigent-plugin-{darwin,host-name-guard,model-options-hook,session-home}-patch.mjs
 * each carry a list of plugin versions they were validated against. A plugin version that is not in a list is
 * SKIPPED: the script prints "SKIPPING" and exits 0, on purpose, so that a plugin the kit has not seen never
 * breaks an install. For a build that is exactly wrong: bump PIN_OMNIGENT_PLUGIN_VERSION in lib/pins.sh and forget
 * one list, and the macOS flock/constraints edits, the host-name guard, the session-home HOME or the model-options
 * hook silently stay out of the shipped plugin. Several suites even passed in that state (a second run "changes
 * nothing" just as well when the first one did nothing; tests/native-maintenance-consumers.test.py named one
 * archive and its sha256 itself and never looked at the pin).
 *
 * What it checks, for the plugin version lib/pins.sh pins, for every omnigent plugin archive vendored in
 * candidate-packages/ and for the older plugins of HISTORY below:
 *   1. the pinned archive is vendored, has the pinned sha256 and says the pinned version in package.json
 *   2. every one of the four scripts lists that version in EXPECTED_VERSIONS (and the pinned one also in
 *      MAINTENANCE_AWARE_VERSIONS), and the four lists agree with each other
 *   3. the pinned plugin installs the Omnigent the kit pins (PIN_OMNIGENT_VERSION)
 *   4. each script, run on its own on a fresh copy of the pinned plugin, exits 0, prints no skip or warning,
 *      writes the markers it owns, leaves valid JavaScript behind, and a second run changes nothing
 *   5. (unless --pinned-only) the four scripts also run clean, twice, on every older vendored archive and on every
 *      older plugin of HISTORY: an older plugin must keep working when a newer one is added
 * The lists are read from the scripts' own source, so there is no second copy to forget.
 *
 * Output: "ok <name>" / "no <name><TAB><detail>" lines (the relay format of tests/intel-mac.sh), then
 * "SUMMARY passed=N failed=M skipped=0" (the format tests/host-name.sh tallies). Exit status 1 on any "no".
 * Nothing outside a temporary directory is written; nothing is fetched. The older plugins of HISTORY are read from the
 * kit's own git history (git show), so a run without --pinned-only needs a clone with that history.
 */
import { execFileSync, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const args = process.argv.slice(2);
// An option that is given must carry a value: "--tgz ''" (an unset shell variable) must not turn into "no --tgz" and skip a check.
const value = name => {
  const at = args.indexOf(name);
  if (at < 0) return undefined;
  if (!args[at + 1] || args[at + 1].startsWith('--')) { console.error(`plugin-patch-coverage: ${name} needs a value`); process.exit(2); }
  return args[at + 1];
};
const ROOT = path.resolve(value('--root') ?? path.join(path.dirname(fileURLToPath(import.meta.url)), '..'));
const PINNED_ONLY = args.includes('--pinned-only');
const EXTRA_TGZ = value('--tgz');
const PATCHES = ['darwin', 'host-name-guard', 'model-options-hook', 'session-home'];
const script = name => `omnigent-plugin-${name}-patch.mjs`;
const PLUGIN_TGZ = /^woowtech-pi-omnigent-plugin-(.+)\.tgz$/;
// Older plugins that the four scripts still list, read from the kit's own history. Kit 0.2.20 took their archives out of
// candidate-packages/: the documents inside them carried details of the maintainers' own deployments and test hosts, and an
// install uses the pinned plugin alone. Read each archive with `git show` from the kit release that held it and check
// its recorded sha256 before use. An archive or a shallow clone needs --pinned-only. CI runs
// tests/native-maintenance-consumers.test.py with the whole history to cover the older releases.
const KIT_0219 = 'ac3c0345c992203a04c09c7ebc56b6d1d0b25a89';
const KIT_0220 = '2bb25736546c6fac5c1ab95a812b3eb5244a909b';
const KIT_0221 = '615cab77932f1669be8c0599e5b41a8f3925c81b';
const KIT_0224 = '3a55a8c10ff761af72bf2a033732cf9882eeb0ef';
const KIT_0226 = 'fe7811baeffdb60e83adb101085b833dd9eaebf8';
const KIT_0228 = '342e479e0cd289a358cb29c5685d3e145868ca2c';
const HISTORY = [
  ['0.3.34', 'e9e80783881f8a036cbf922d2f50fad860dac3bd23e170dda768ab3c56107945', KIT_0219],
  ['0.3.43', 'a6a30b4f1180ab9f4efae91bda63a2d94cda0ee60e2714e8422addef3478e420', KIT_0219],
  ['0.3.44-antigravity.0', '24e4d03b6451283dd4fdadae8adda69acaf7c8d52424af914ede5b07a7690e83', KIT_0219],
  ['0.3.45-antigravity.0', '9dedec54d9709ee0426a4cb30c66afdaecd0d3e29040cada19e2de4ca82334d2', KIT_0219],
  ['0.3.46-antigravity.0', 'a31b10f0cea355ee4dc8bf93d6529b01c5e448d11f1e162e59bb5367aad2671f', KIT_0220],
  ['0.3.47-antigravity.0', 'b053d6393f782e7f6dce7b6077cae0577cd3b25118eeac88fe94461400910a11', KIT_0221],
  ['0.3.49-antigravity.0', '881b259a311502d021e2e786906f189f72fbdba8742c1d9f2e6e3d09441fb2fd', KIT_0224],
  ['0.3.50-antigravity.0', '1af7651640c725545c8a4e543176a3b7fe1470a13fe44cbbd8eba3e85a09b6e8', KIT_0226],
  ['0.3.51-antigravity.0', '91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195', KIT_0228],
];

// What a patch writes into a maintenance-aware plugin (0.3.35 and later), by script.
const OWN_MARKERS = {
  darwin: { 'src/common.mjs': ['flock-path-fallback (Woow native installer)'],
            'src/omnigent.py': ['no-proc-no-verdict (Woow native installer)'],
            'src/installer.mjs': ['uv-constraints (Woow native installer)'] },
  'host-name-guard': { 'src/omnigent.py': ['host-name-guard (Woow native installer)'],
                       'src/issues.mjs': ['host-name-guard (Woow native installer)'] },
  'model-options-hook': { 'src/installer.mjs': ['model-options-hook (Woow native installer)', 'interrupted-install (Woow native installer)'] },
  'session-home': { 'src/omnigent.py': ['session-home (Woow native installer)'] },
};
// Anything that means "this patch did not (fully) apply". "already patched" and "retained" are normal output.
const NOT_APPLIED = /SKIPPING|skipping|WARN:|leaving (?:this file|the plugin|it)|expected exactly|not found in the expected shape|cannot (?:read|write)|differs/;

let passed = 0, failed = 0;
const say = (good, name, detail = '') => {
  if (good) { passed++; console.log(`ok ${name}`); }
  else { failed++; console.log(`no ${name}\t${String(detail).replace(/\s+/g, ' ').slice(0, 400)}`); }
};
const attempt = (name, fn) => { try { fn(); } catch (error) { say(false, name, error?.message ?? error); } };

const temporary = [];
const scratch = prefix => { const dir = fs.mkdtempSync(path.join(os.tmpdir(), prefix)); temporary.push(dir); return dir; };
process.on('exit', () => { for (const dir of temporary) fs.rmSync(dir, { recursive: true, force: true }); });

const sha256 = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
const tarText = (archive, member) => execFileSync('tar', ['-xOzf', archive, member], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 64 * 1024 * 1024 });
const versionOf = archive => JSON.parse(tarText(archive, 'package/package.json')).version;
function unpack(archive) {
  const dir = scratch('pa-cover-');
  execFileSync('tar', ['xzf', archive, '--strip-components=1', '-C', dir], { stdio: 'ignore' });
  return dir;
}
function pinsOf(file) {
  const found = {};
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const match = /^(PIN_[A-Z0-9_]+)=([^\s#"'$]+)\s*(?:#.*)?$/.exec(line);   // plain values only; the *_TGZ lines are computed
    if (match) found[match[1]] = match[2];
  }
  return found;
}
function listOf(source, name) {
  const match = new RegExp(`const ${name} = \\[([^\\]]*)\\];`).exec(source);
  return match ? [...match[1].matchAll(/'([^']+)'/g)].map(item => item[1]) : null;
}
function snapshot(dir) {
  const out = {};
  const walk = current => {
    for (const entry of fs.readdirSync(current, { withFileTypes: true })) {
      const full = path.join(current, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.isFile()) out[path.relative(dir, full)] = crypto.createHash('sha256').update(fs.readFileSync(full)).digest('hex');
    }
  };
  walk(path.join(dir, 'src'));
  return out;
}
const changed = (before, after) => [...new Set([...Object.keys(before), ...Object.keys(after)])].filter(key => before[key] !== after[key]);
function run(name, dir) {
  const done = spawnSync(process.execPath, [path.join(ROOT, 'rootfs', 'bin', script(name)), dir], { encoding: 'utf8' });
  return { code: done.status, out: `${done.stdout ?? ''}${done.stderr ?? ''}` };
}
function nodeCheck(file) {
  const done = spawnSync(process.execPath, ['--check', file], { encoding: 'utf8' });
  return done.status === 0 ? null : (done.stderr || 'syntax error').split('\n').slice(0, 3).join(' ');
}

// ---- 1. the pin and the archives ---------------------------------------------------------------------
const pins = pinsOf(path.join(ROOT, 'lib', 'pins.sh'));
const pinned = pins.PIN_OMNIGENT_PLUGIN_VERSION;
const vendoredDir = path.join(ROOT, 'candidate-packages');
if (!pinned) { say(false, 'lib/pins.sh pins an omnigent plugin version', 'PIN_OMNIGENT_PLUGIN_VERSION not found'); finish(); }
const pinnedArchive = path.join(vendoredDir, `woowtech-pi-omnigent-plugin-${pinned}.tgz`);
const vendored = [];   // { file, version }
attempt('the vendored omnigent plugin archives can be read', () => {
  for (const file of fs.existsSync(vendoredDir) ? fs.readdirSync(vendoredDir).sort() : []) {
    const named = PLUGIN_TGZ.exec(file);
    if (!named) continue;
    const version = versionOf(path.join(vendoredDir, file));
    say(version === named[1], `candidate-packages/${file} holds the plugin its name says`, `package.json says ${version}`);
    vendored.push({ file, version });
  }
});
const older = [];   // { archive, version, where }: every plugin but the pinned one that section 5 runs the scripts on
for (const { file, version } of vendored) if (version !== pinned) older.push({ archive: path.join(vendoredDir, file), version, where: 'vendored' });
if (!PINNED_ONLY) {
  for (const [version, want, commit] of HISTORY) {
    if (version === pinned || older.some(item => item.version === version)) continue;
    const member = `candidate-packages/woowtech-pi-omnigent-plugin-${version}.tgz`;
    attempt(`older plugin ${version} from the kit's history`, () => {
      const read = spawnSync('git', ['-C', ROOT, 'show', `${commit}:${member}`], { maxBuffer: 64 * 1024 * 1024 });
      if (read.status !== 0) {
        say(false, `plugin ${version} can be read from the kit's history (${commit.slice(0, 7)}:${member})`,
            `${String(read.stderr || read.error || 'git failed').trim()}; this needs a clone with the whole history, or --pinned-only`);
        return;
      }
      const archive = path.join(scratch('pa-history-'), path.basename(member));
      fs.writeFileSync(archive, read.stdout);
      const got = sha256(archive);
      say(got === want, `plugin ${version} from the kit's history has the sha256 recorded in HISTORY`, `recorded ${want}, read ${got}`);
      say(versionOf(archive) === version, `...and its package.json says ${version}`, `package.json says ${versionOf(archive)}`);
      if (got === want) older.push({ archive, version, where: 'from the history' });
    });
  }
}
say(fs.existsSync(pinnedArchive), `lib/pins.sh pins plugin ${pinned}: candidate-packages/${path.basename(pinnedArchive)} is vendored`,
    `no such file; vendor the archive when the pin is bumped`);
if (fs.existsSync(pinnedArchive)) {
  attempt('the pinned archive', () => {
    const want = pins.PIN_OMNIGENT_PLUGIN_SHA256;
    say(want === sha256(pinnedArchive), `the vendored ${pinned} archive has the sha256 lib/pins.sh pins`, `pinned ${want}, file ${sha256(pinnedArchive)}`);
    say(versionOf(pinnedArchive) === pinned, `...and its package.json says ${pinned}`, `package.json says ${versionOf(pinnedArchive)}`);
  });
}
if (EXTRA_TGZ) {
  attempt('--tgz', () => {
    if (!fs.existsSync(EXTRA_TGZ)) { say(false, `the archive under test exists (${EXTRA_TGZ})`, 'no such file'); return; }
    const got = versionOf(EXTRA_TGZ);
    say(got === pinned, `the archive under test (${path.basename(EXTRA_TGZ)}) is the pinned plugin ${pinned}`, `it holds ${got}`);
    say(fs.existsSync(pinnedArchive) && sha256(EXTRA_TGZ) === sha256(pinnedArchive), '...and is byte for byte the vendored archive', 'it differs from the one in candidate-packages');
  });
}

// ---- 2. the version lists -----------------------------------------------------------------------------
const lists = {};
for (const name of PATCHES) {
  attempt(script(name), () => {
    const source = fs.readFileSync(path.join(ROOT, 'rootfs', 'bin', script(name)), 'utf8');
    const expected = listOf(source, 'EXPECTED_VERSIONS'), aware = listOf(source, 'MAINTENANCE_AWARE_VERSIONS');
    say(expected && aware, `${script(name)} has an EXPECTED_VERSIONS and a MAINTENANCE_AWARE_VERSIONS list`, 'a list could not be read from its source');
    if (!expected || !aware) return;
    lists[name] = { expected, aware };
    say(expected.includes(pinned), `${script(name)} lists the pinned plugin ${pinned} in EXPECTED_VERSIONS`,
        `it would print SKIPPING and leave the plugin unpatched; add '${pinned}' after re-checking its anchors. Listed: ${expected.join(', ')}`);
    say(aware.includes(pinned), `${script(name)} lists the pinned plugin ${pinned} in MAINTENANCE_AWARE_VERSIONS`,
        `the plugin has the maintenance-aware layout (src/maintenance.mjs), so it needs this list too. Listed: ${aware.join(', ')}`);
    say(aware.every(version => expected.includes(version)), `${script(name)}: every maintenance-aware version is also an expected version`,
        aware.filter(version => !expected.includes(version)).join(', '));
    const olderVersions = [...new Set([...vendored.map(item => item.version), ...HISTORY.map(([version]) => version)])].filter(version => version !== pinned);
    for (const version of olderVersions) {
      say(expected.includes(version), `${script(name)} still lists the older plugin ${version}`, `an older plugin would be skipped; keep older versions working`);
    }
  });
}
attempt('the four lists agree', () => {
  const names = Object.keys(lists);
  if (names.length !== PATCHES.length) return;   // already reported above
  for (const key of ['expected', 'aware']) {
    const first = lists[names[0]][key].join('|');
    const odd = names.filter(name => lists[name][key].join('|') !== first);
    say(odd.length === 0, `the four scripts carry the same ${key === 'expected' ? 'EXPECTED_VERSIONS' : 'MAINTENANCE_AWARE_VERSIONS'}`,
        `${odd.join(', ')} differ from ${names[0]}: a version was added to some of the four only`);
  }
});

// ---- 3. the Omnigent the pinned plugin installs --------------------------------------------------------
if (fs.existsSync(pinnedArchive)) {
  attempt('the Omnigent version', () => {
    const installer = tarText(pinnedArchive, 'package/src/installer.mjs');
    const block = /DEPENDENCY_VERSIONS\s*=\s*Object\.freeze\(\{([^}]*)\}/s.exec(installer);
    const own = block && /omnigent:\s*'([^']+)'/.exec(block[1]);
    say(own && own[1] === pins.PIN_OMNIGENT_VERSION, `the pinned plugin installs the Omnigent lib/pins.sh pins (${pins.PIN_OMNIGENT_VERSION})`,
        `the plugin pins ${own ? own[1] : 'nothing readable'}; bump PIN_OMNIGENT_VERSION and vendor/omnigent-requirements.lock together with the plugin`);
  });
}

// ---- 4. each script on its own, on the pinned plugin -----------------------------------------------------
if (fs.existsSync(pinnedArchive)) {
  for (const name of PATCHES) {
    attempt(`${script(name)} applies`, () => {
      const dir = unpack(pinnedArchive);
      const first = run(name, dir);
      say(first.code === 0 && !NOT_APPLIED.test(first.out), `${script(name)} applies to the pinned plugin ${pinned} without skipping or warning`,
          `exit ${first.code}: ${first.out.split('\n').filter(line => NOT_APPLIED.test(line)).join(' | ') || first.out}`);
      const missing = [];
      let owned = 0;
      for (const [file, markers] of Object.entries(OWN_MARKERS[name])) {
        const text = fs.readFileSync(path.join(dir, file), 'utf8');
        for (const marker of markers) { owned++; if (!text.includes(marker)) missing.push(`${file}: ${marker}`); }
      }
      say(missing.length === 0, `...and writes what it owns (${owned} marker${owned === 1 ? '' : 's'})`, `missing ${missing.join('; ')}`);
      const broken = Object.keys(OWN_MARKERS[name]).filter(file => file.endsWith('.mjs')).map(file => [file, nodeCheck(path.join(dir, file))]).filter(([, bad]) => bad);
      say(broken.length === 0, '...leaving valid JavaScript behind', broken.map(([file, bad]) => `${file}: ${bad}`).join('; '));
      const before = snapshot(dir), second = run(name, dir);
      const moved = changed(before, snapshot(dir));
      say(second.code === 0 && moved.length === 0 && !/\] patched /.test(second.out), '...and a second run changes nothing',
          `exit ${second.code}, changed ${moved.join(', ') || 'nothing'}: ${second.out}`);
    });
  }
}

// ---- 5. older plugins keep working ---------------------------------------------------------------------------
if (!PINNED_ONLY) {
  for (const { archive, version, where } of older) {
    attempt(`older plugin ${version}`, () => {
      const dir = unpack(archive);
      const outputs = PATCHES.map(name => ({ name, ...run(name, dir) }));
      const bad = outputs.filter(item => item.code !== 0 || NOT_APPLIED.test(item.out));
      say(bad.length === 0, `the four scripts apply to the older plugin ${version} (${where}) without skipping or warning`,
          bad.map(item => `${script(item.name)} exit ${item.code}: ${item.out.split('\n').filter(line => NOT_APPLIED.test(line)).join(' | ')}`).join('; '));
      const before = snapshot(dir);
      const again = PATCHES.map(name => ({ name, ...run(name, dir) }));
      const moved = changed(before, snapshot(dir));
      say(again.every(item => item.code === 0) && moved.length === 0, `...and a second round changes nothing (${version})`, moved.join(', '));
    });
  }
}

finish();

function finish() {
  console.log(`SUMMARY passed=${passed} failed=${failed} skipped=0`);
  process.exit(failed === 0 ? 0 : 1);
}
