#!/usr/bin/env node
/**
 * Apply the kit's Omnigent patches (Pi model options, the first-run patch for Antigravity, the Antigravity model
 * switch, port detection and agent instructions, and whatever is added to omnigent-apply-patches.py later) to the
 * omnigent the plugin installs, at the moment it installs it; and build that omnigent anew where an interrupted
 * installation has spoiled it.
 *
 * What goes wrong without it. omnigent-model-options-patch.py teaches Omnigent's Pi model picker to ask
 * `pi --list-models`, so models a gateway (LiteLLM, Ollama, vLLM) declares in models.json show up. It must be
 * on disk BEFORE the Omnigent host starts, because the host loads the module once and keeps it for its whole
 * life -- a pi-web restart does not restart the host. pi-web-start.sh applies it at every service start, to the
 * omnigent the plugin installed under data/omnigent-plugin/uv/tools/omnigent. On a fresh install that omnigent
 * does not exist yet at the first start: the plugin installs it a few seconds later (from its boot, or from
 * `pi-omnigent connect`), and the start script has already skipped the step ("until the plugin has installed
 * omnigent there is nothing to patch"). The first host is then started from an unpatched module, Pi shows
 * `ready: false` and no models in Omnigent, and a service restart does not change that: only a restart of the
 * host does. The same happens whenever the plugin reinstalls omnigent (`uv tool install --force` builds a new
 * venv, and the patch went with the old one).
 * omnigent-agy-onboarding-patch.py (docs/OPERATIONS-GOTCHAS.md section 24) has the same gap: an Antigravity
 * conversation opened before the second start would stop at agy's first-run wizard, and applied under a running
 * host the patch makes that host slower to start conversations. omnigent-agy-model-switch-patch.py (the host
 * side of switching an Antigravity conversation's model), omnigent-agy-rpc-port-patch.py (finding the right agy
 * port) and omnigent-agy-instructions-patch.py (an agent's instructions for agy; docs/OMNIGENT-PATCHES.md) are for
 * a host that must start from patched files.
 *
 * The fix is an edit to src/installer.mjs: right after a successful `uv tool install`, before the plugin
 * looks at the result and so before anything can start a host from it, run the kit's patches with the tool's own
 * interpreter -- one command, omnigent-apply-patches.py, which holds the list and the order of the patches and is
 * the same step, run by the same interpreter, as in pi-web-start.sh (a patch added there is applied here too,
 * with no change to this file). Whatever process performs the install does it (pi-web's boot, `pi-omnigent
 * connect`, `pi-omnigent install-dependencies`), so no ordering between processes has to be won.
 *
 * It passes `--running-host ignore`: the venv `uv tool install` has just built is new, so no host runs from
 * these files, and whatever host ran from the old venv must not make the step defer the patches (the next host
 * would then start unpatched). The one case this is not true for, an install that left the venv as it was under
 * a host that runs from it, applies the patches under that host, as the plugin hook always did.
 *
 * What it needs is already in the plugin's environment: PI_AGENT_HOME (pi-agent-env.sh exports it to pi-web
 * and to the pi-omnigent wrapper). It is inert when PI_AGENT_HOME is unset or a patch file is not there --
 * the container images bake an omnigent into the image and never run this install path -- and it never fails
 * the install: the patches are a convenience, each runs whatever became of the other, and pi-web-start.sh still
 * applies them at the next start.
 *
 * The second edit is for an installation that was interrupted (docs/OPERATIONS-GOTCHAS.md section 27). The first
 * one downloads for about a minute in the background of Pi Web. Stopped in that time -- Pi Web restarted, the
 * computer switched off -- it leaves an environment without the omnigent command, and the next `uv tool install`
 * goes on in it. Measured with uv 0.12.10: stopped during the download, the commands then start with
 * `#!.../bin/python3` where a new environment gives `#!.../bin/python`, and the plugin's maintenance guard accepts
 * only the second; stopped while it copies the packages, uv fails, in some cases every time. Out of the first only
 * `pi-omnigent repair --update` leads, out of the second only deleting the folder. So where the install has
 * failed, or has left a command that the guard refuses, it is done once more with the arguments of an update:
 * with --force uv builds a new environment. Not every time, because a forced build takes the environment away from
 * another process that installs at the same moment, and then both fail (measured too). Plugins before 0.3.35
 * have no such guard and keep their installation as it is.
 *
 * The third edit is the version constraints (0.2.19). The plugin installs its own omnigent with
 * `uv tool install omnigent==<pin>`, and uv then resolves every dependency afresh, to its newest release at
 * that moment: releases nobody has run together with this Omnigent, and on an Intel Mac some that publish no
 * x86_64 wheel (docs/MACOS.md). The edit adds `--constraints $PI_OMNIGENT_UV_CONSTRAINTS` to that command
 * when the variable is set; pi-agent-env.sh sets it, on every platform, to vendor/omnigent-requirements.lock
 * as the omnigent stage kept it -- the pins of exactly the Omnigent that install.sh proved installable (the
 * lock has hashes, but as constraints uv uses its versions only and checks no hash: `uv tool install` has no
 * --require-hashes). It used to be an edit of the darwin patch alone (Intel Macs only). The text is the same in both
 * and they share a marker, so on a Mac whichever runs first does it and the other one finds it done. The
 * constraints name omnigent itself, so the plugin's pin and the lock must be the same release: otherwise uv
 * answers "no solution" and the install fails (tests/omnigent-pin-consistency.sh checks it).
 *
 * The rebuild edit also changes the message that the plugin gives when that install fails (0.2.19). It says
 * "Check container network access, uv, and registry access", which is true for a failed download and not
 * for the other usual cause: a full disk, which a first installation can hit, because the plugin's own
 * omnigent takes about 1.2 GB (565 MB environment, 550 MB uv cache) after the ten steps of install.sh have
 * taken about 4.7 GB. When less than 2 GiB are free where the plugin keeps it, the message now says so,
 * with the number.
 *
 * Like the darwin patch beside it, this belongs upstream in WOOWTECH/pi-omnigent-plugin and is applied here
 * only until a release carries it: version-gated, exact-anchor, idempotent, keeps a .orig, never fails the
 * install. It composes with the darwin patch in either order (both insert before the same anchor, each with
 * its own marker).
 */
import fs from 'node:fs';
import path from 'node:path';

// 0.3.35+ maintenance-aware layout (0.3.36 adds only refusal reasons and the
// Agent Connect 0.1.21 adapter pin, 0.3.37 only the Agent Connect 0.1.22 combined
// adapter, 0.3.38 only the Agent Connect 0.1.23 combined adapter, 0.3.39 only the
// Agent Connect 0.1.24 combined adapter, 0.3.40 only the Agent Connect 0.1.25
// combined adapter; 0.3.41 adds the Agent Connect 0.1.26 startup UI fix. The
// 0.3.42-rc.1 candidate changes only package, changelog, README and adapter metadata;
// 0.3.43 changes only the same files, pairing the adapter with Agent Connect 0.1.28.
// 0.3.44-antigravity.0 changes no plugin source either: the same files and both Pi Web
// adapter patches, pairing them with Agent Connect 0.1.29-antigravity.0.
// 0.3.45-antigravity.0 does change plugin source: it pins Omnigent 0.23.0, replaces a managed
// Omnigent of another version (a drift block in installDependencies: `uv tool install --force`,
// only while nothing runs from the managed tool), adds the stop_host action and the
// data-directory checks, and lets the guard accept 0.23.0 plus the already guarded 0.16.0. The
// two lines this patch anchors on did not move: each was re-checked to occur exactly once in
// 0.3.45-antigravity.0, and tests/plugin-patch-coverage.mjs fails when lib/pins.sh pins a plugin
// that is missing from the two lists below, instead of letting the patch skip.
// Two consequences of that drift block are NOT edits of this file. The hook below runs in the
// success branch of every `uv tool install`, so a replacement of a drifted Omnigent is patched
// exactly like a fresh install (action 'update', so the interrupted-install edit stays out of
// it: uv --force already builds anew). And the plugin's guard runs right after the hook, so what
// the two Python patches change must leave alone what the guard pins: omnigent/__init__.py,
// omnigent/cli.py, the dist-info METADATA and entry_points.txt and the console script (their
// bytes must match the RECORD), and omnigent/native/native_bridge_common.py (it must be the file
// as shipped or the one the guard's own reviewed overlay writes). The guard refuses otherwise.
// 0.3.46-antigravity.0 changes no plugin source (one comment of src/issues.mjs is reworded): its documents and
// test data no longer carry details of the maintainers' own deployments and test hosts, and its adapter metadata
// pairs it with Agent Connect 0.1.30-antigravity.0 (the same code, with the same cleanup). The anchors are those of
// 0.3.45-antigravity.0; tests/plugin-patch-coverage.mjs runs this patch on it.
// 0.3.47-antigravity.0 pairs the Pi Web semver fix with Agent Connect 0.1.31-antigravity.0.
// 0.3.48-antigravity.0 pairs Agent Connect 0.1.32-antigravity.0; its plugin source is that of 0.3.47-antigravity.0 (only
// the Pi Web adapters, their metadata and documents changed), so the anchors are the same.
// 0.3.49-antigravity.0 changes only the combined Pi Web adapter (Settings › Agent Connect); the plugin source is unchanged.
// 0.3.50-antigravity.0 moves the Pi Web adapters to Pi Web 0.25.0 and pairs Agent Connect 0.1.33-antigravity.0; of the plugin
// source only bin/install-ui.mjs and src/ui-retention.mjs (the Pi Web version they name) changed, so the anchors are the same.
// 0.3.51-antigravity.0 only pairs Agent Connect 0.1.34-antigravity.0 (the combined adapter's metadata, package.json and
// documents changed); the plugin source is that of 0.3.50-antigravity.0, so the anchors are the same.
// 0.3.53-antigravity.0 (0.3.52 was not vendored) moves the Pi Web adapters to Pi Web 0.26.1, drops the home page's Omnigent
// hint and pairs Agent Connect 0.1.35-antigravity.0; of the plugin source only bin/install-ui.mjs and src/ui-retention.mjs
// (the Pi Web version they name) changed, so the anchors are the same.
// The exact candidate archive is locked in lib/pins.sh.
const EXPECTED_VERSIONS = ['0.3.31', '0.3.32', '0.3.33', '0.3.34', '0.3.35', '0.3.36', '0.3.37', '0.3.38', '0.3.39', '0.3.40', '0.3.41', '0.3.42-rc.1', '0.3.42-rc.2', '0.3.42-rc.3', '0.3.42-rc.5', '0.3.42-rc.6', '0.3.42', '0.3.43', '0.3.44-antigravity.0', '0.3.45-antigravity.0', '0.3.46-antigravity.0', '0.3.47-antigravity.0', '0.3.48-antigravity.0', '0.3.49-antigravity.0', '0.3.50-antigravity.0', '0.3.51-antigravity.0', '0.3.53-antigravity.0'];
const MAINTENANCE_AWARE_VERSIONS = ['0.3.35', '0.3.36', '0.3.37', '0.3.38', '0.3.39', '0.3.40', '0.3.41', '0.3.42-rc.1', '0.3.42-rc.2', '0.3.42-rc.3', '0.3.42-rc.5', '0.3.42-rc.6', '0.3.42', '0.3.43', '0.3.44-antigravity.0', '0.3.45-antigravity.0', '0.3.46-antigravity.0', '0.3.47-antigravity.0', '0.3.48-antigravity.0', '0.3.49-antigravity.0', '0.3.50-antigravity.0', '0.3.51-antigravity.0', '0.3.53-antigravity.0'];

// src/installer.mjs: the re-discovery right after the plugin's own `uv tool install omnigent`.
const HOOK_MARKER = 'model-options-hook (Woow native installer)';
const HOOK_OLD = `        discovery = { ...blankDiscovery(), ...await find(env, { fresh }) };
        if (discovery.omnigent?.available) {`;
const HOOK_NEW = `        // ${HOOK_MARKER}: no host has started from this omnigent yet. Patch it now, so
        // the first one loads the patched modules -- pi-web-start.sh does the same at every
        // start, but on a fresh install the first start comes before this install.
        try {
          const step = env.PI_AGENT_HOME && path.join(env.PI_AGENT_HOME, 'bin', 'omnigent-apply-patches.py');
          const tool = path.join(stateDir, 'uv', 'tools', 'omnigent');
          if (step) {
            await access(step);
            await run(path.join(tool, 'bin', 'python'), [step, '--tool-dir', tool, '--running-host', 'ignore'], { env, cwd: stateDir, timeoutMs: 120_000 });
          }
        } catch {}
${HOOK_OLD}`;

// src/installer.mjs: what the plugin does after that `uv tool install`, before it judges the outcome.
const REBUILD_MARKER = 'interrupted-install (Woow native installer)';
const REBUILD_OLD = `      if (execution?.code !== 0) {
        issues.push('Omnigent dependency installation failed. Check container network access, uv, and registry access, then retry.');`;
// What takes its place at the end of that edit: the same two lines, except that the message names a full disk
// when the disk is nearly full. statfs() is looked up where it is used, as readFile() is above: the plugin's own
// imports stay as they are. Free space of the file system that holds the plugin's state, in bytes. Any error
// (an old Node without statfs, a missing directory) leaves the message exactly as the plugin wrote it.
const DISK_LOW_BYTES = 2 * 1024 ** 3;
const REBUILD_JUDGE = `      if (execution?.code !== 0) {
        issues.push('Omnigent dependency installation failed. Check container network access, uv, and registry access, then retry.' + await (async () => {
          // disk-hint (Woow native installer): a full disk fails this install just as a network error does.
          try {
            const { statfs } = await import('node:fs/promises');
            const fsInfo = await statfs(stateDir);
            const free = Number(fsInfo.bavail) * Number(fsInfo.bsize);
            return free < ${DISK_LOW_BYTES} ? \` The disk may be full: \${Math.floor(free / 1048576)} MiB are free where the plugin keeps its Omnigent, and installing it takes about 1.2 GB.\` : '';
          } catch { return ''; }
        })());`;
const REBUILD_NEW = `      // ${REBUILD_MARKER}: uv goes on in the environment that an installation stopped
      // halfway has left. It then fails, or its commands start with .../bin/python3, which the maintenance
      // guard refuses. In both cases have it built anew, as an update would.
      if (action === 'install') {
        let again = execution?.code !== 0;
        try {
          const { readFile } = await import('node:fs/promises');
          const refused = '#!' + path.join(stateDir, 'uv', 'tools', 'omnigent', 'bin', 'python3') + '\\n';
          again ||= (await readFile(path.join(stateDir, 'bin', 'omnigent'), 'utf8')).startsWith(refused);
        } catch {}
        if (again) {
          try { execution = await run(discovery.uv.path, [...args.slice(0, -1), '--force', ...args.slice(-1)], { env: installEnv, cwd: stateDir, timeoutMs: 600_000 }); }
          catch { execution = { code: null }; }
        }
      }
${REBUILD_JUDGE}`;

// src/installer.mjs: the arguments of the plugin's own `uv tool install omnigent==<pin>`. The same edit, byte for byte,
// as the darwin patch makes (that is how they share a marker): keep the two in step.
const UV_MARKER = 'uv-constraints (Woow native installer)';
const UV_OLD = "if (action === 'update') args.push('--force');";
const UV_NEW = `if (action === 'update') args.push('--force');
      // ${UV_MARKER}: pi-agent-env.sh sets this, on every platform, to the kit's requirements lock (the file
      // the omnigent stage installed from). As constraints it pins versions and checks no hash. Resolved afresh,
      // the install would take the newest release of every dependency, and on an Intel Mac some with no x86_64 wheel.
      if (env.PI_OMNIGENT_UV_CONSTRAINTS) args.push('--constraints', env.PI_OMNIGENT_UV_CONSTRAINTS);`;

const log = (m) => console.log(`[omnigent-plugin-model-options-hook-patch] ${m}`);

/** Replace anchored text in one plugin file, keeping a .orig. Never throws. */
function edit(root, relative, version, { marker, required }) {
  const target = path.join(root, 'src', relative);
  let source;
  try { source = fs.readFileSync(target, 'utf8'); }
  catch (error) { log(`cannot read ${target} (${error.code ?? error.message}) — skipping`); return 0; }

  if (source.includes(marker)) { log(`${relative}: already patched — no change`); return 0; }

  // Exact anchors, counted: a moved or re-spelled anchor must be re-inspected
  // rather than silently half-patched.
  for (const [name, anchor] of required) {
    const hits = source.split(anchor).length - 1;
    if (hits !== 1) { log(`${relative}: expected exactly 1 ${name}, found ${hits} — leaving this file alone`); return 0; }
  }

  let patched = source;
  for (const [, anchor, replacement] of required) patched = patched.replace(anchor, () => replacement);

  const backup = `${target}.orig`;
  try {
    if (!fs.existsSync(backup)) { fs.copyFileSync(target, backup); log(`${relative}: kept the pristine file as ${path.basename(backup)}`); }
    const tmp = `${target}.patch-tmp`;
    fs.writeFileSync(tmp, patched);
    fs.renameSync(tmp, target);
  } catch (error) {
    log(`cannot write beside ${target} (${error.code ?? error.message}) — read-only install, patch it at build time`);
    return 0;
  }
  log(`patched ${target} (plugin ${version})`);
  return 0;
}

function main() {
  const root = process.argv[2];
  if (!root) { console.error('usage: omnigent-plugin-model-options-hook-patch.mjs <plugin root>'); return 2; }

  let version;
  try { version = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')).version; }
  catch (error) { log(`cannot read the plugin's package.json (${error.code ?? error.message}) — skipping`); return 0; }
  if (!EXPECTED_VERSIONS.includes(version)) {
    log(`plugin ${version} is installed but this patch was validated against ${EXPECTED_VERSIONS.join(', ')} — SKIPPING. Re-check whether the plugin still installs omnigent without patching it, then widen EXPECTED_VERSIONS.`);
    return 0;
  }

  if (MAINTENANCE_AWARE_VERSIONS.includes(version)) {
    let source;
    try { source = fs.readFileSync(path.join(root, 'src/installer.mjs'), 'utf8'); }
    catch { log('reviewed maintenance source unavailable — SKIPPING'); return 0; }
    const anchor = 'maintenancePreservation = await maintenance(discovery.omnigent, { stateDir, env, run })';
    if (source.split(anchor).length !== 2) { log('reviewed maintenance boundary differs — SKIPPING'); return 0; }
  }

  edit(root, 'installer.mjs', version, {
    marker: HOOK_MARKER,
    required: [['re-discovery after the omnigent install', HOOK_OLD, HOOK_NEW]],
  });
  if (MAINTENANCE_AWARE_VERSIONS.includes(version)) {
    edit(root, 'installer.mjs', version, {
      marker: REBUILD_MARKER,
      required: [['judgement of the omnigent install', REBUILD_OLD, REBUILD_NEW]],
    });
  }
  edit(root, 'installer.mjs', version, {
    marker: UV_MARKER,
    required: [['uv tool install arguments', UV_OLD, UV_NEW]],
  });
  return 0;
}

process.exit(main());
