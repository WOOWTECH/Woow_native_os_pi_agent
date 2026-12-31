#!/usr/bin/env node
/**
 * Let pi-omnigent-plugin run on macOS.
 *
 * Compatibility split: the historical edits below remain for 0.3.31–0.3.34.
 * Reviewed 0.3.35 to 0.3.41 already have platform/bwrap support and a 30s default probe:
 * retain flock/no-proc/Intel constraints, skip those old edits and warm-up.
 * No maintenance/auth/identity/signal check is bypassed.
 *
 * The plugin's dependency installer refuses any platform but Linux:
 *
 *     if (platform !== 'linux' || !['x64', 'arm64'].includes(arch)) {
 *       issues.push(`This plugin requires a Linux x64 or arm64 container ...`);
 *       return result();
 *     }
 *
 * That `return` happens before discovery, so on a Mac every dependency is
 * reported missing -- omnigent, uv, python, node and all three engines -- and
 * the Omnigent settings tab can never leave DEPENDENCIES_MISSING. Measured on
 * macOS 26.4 / M2: widening this one allow-list is enough for the plugin to
 * bootstrap its own uv + omnigent and find all three engines (`ok: true`,
 * `issues: []`). Nothing else in the plugin needed changing for that path --
 * the `/proc` code the plugin also carries is not on it.
 *
 * The lock, however, is. `locked()` in src/common.mjs looks for flock(1) at
 * exactly ['/usr/bin/flock', '/bin/flock'] and throws LOCK_UNAVAILABLE when
 * neither exists -- which is every Mac, and it blocks `pi-omnigent connect`
 * outright. macOS cannot be fixed by linking one in: /usr/bin is SIP-protected.
 * So the third edit adds a PATH fallback, which finds Homebrew's flock
 * (discoteq/flock 0.4.0, `brew install flock`). That keeps the KERNEL lock the
 * comment above `locked()` promises -- same binary contract, verified on macOS
 * 26.4/M2 with the plugin's own invocation: the holder prints LOCKED and a
 * second attempt exits 75. The `/proc`-based ownership fields degrade on their
 * own: processIdentity() is already wrapped in try/catch returning {}, and
 * legacyLockAlive() falls back to an mtime window, both upstream behaviour --
 * so no security check is weakened here, and none is skipped.
 *
 * The second edit drops the bubblewrap warning on darwin: bwrap is a Linux
 * namespace tool that cannot exist on macOS, so the advice ("add it to the
 * container image") is noise on a laptop.
 *
 * The fourth edit is for Intel Macs. The plugin installs its own omnigent with
 * `uv tool install omnigent==<pin>`, resolving afresh, and at their newest
 * releases two of omnigent's dependencies publish no x86_64 macOS wheel
 * (cryptography >= 49, argon2-cffi-bindings 26). uv then builds them from
 * sdists, and the cryptography build fails even with the Command Line Tools:
 * there are no OpenSSL headers to find. The edit adds
 * `--constraints $PI_OMNIGENT_UV_CONSTRAINTS` to that command when the variable
 * is set. pi-agent-env.sh sets it to the requirements lock the omnigent stage
 * installed from, which pins wheel-backed releases for that platform. The lock
 * has hashes, but as constraints it pins versions only: uv tool install has no
 * --require-hashes and checks none.
 * Measured on an Intel Mac (macOS 13.7, uv 0.12.10) with source builds
 * forbidden: the install succeeds with the constraints and resolves
 * cryptography 48.0.1 and argon2-cffi-bindings 25.1.0. Since 0.2.19 the
 * variable is set on every platform, because the same resolution problem exists
 * everywhere (a fresh resolution takes releases that nobody ran with this
 * Omnigent), and the edit is made by omnigent-plugin-model-options-hook-patch.mjs
 * as well, which runs on Linux too. The text is identical there and the marker
 * is shared, so whichever patch runs first makes the edit and the other finds it
 * done; keep the two copies in step (tests/model-options-hook.sh compares them).
 *
 * The fifth edit is for Intel Macs too. Right after that install, discovery
 * probes the new omnigent with `--version` and a 5 s limit, and on an Intel
 * Mac the first run of a freshly installed omnigent takes 4-6 s (measured
 * twice on each of an i3 and an i5 MacBook: 4.0 to 6.1 s, then about 0.5 s on
 * every later run). Past the limit the install is reported as "uv finished, but the
 * managed Omnigent executable is unavailable" and the tab stays in
 * DEPENDENCIES_MISSING until something retries. The edit runs the new
 * omnigent once with a generous limit before that probe, on x64 only, so the
 * probe measures a warm start.
 *
 * The sixth edit is the false HOST_PROCESS_MISSING after a pi-web restart.
 * resume() in src/omnigent.py checks that its host stayed up by reading
 * /proc/<pid>, which macOS does not have, so managed_host_pid() answers None for
 * a live host too. On every restart ensure_host() therefore starts another host,
 * omnigent refuses the duplicate and that process exits, and resume() reports the
 * original, still connected host as gone: phase `error` until `pi-omnigent repair`.
 * No /proc is no evidence either way, so the edit makes the check apply only where
 * /proc exists; the server's answer, the next lines of resume(), then decides, and
 * a host that never comes back still ends in host_connect_timeout. It emulates
 * nothing (see docs/MACOS.md, "If the daemon paths are needed later"): no process
 * identity is claimed, and the checks that guard a signal are not touched.
 *
 * This belongs upstream in WOOWTECH/pi-omnigent-plugin, and is applied here
 * only until a release carries it. Same discipline as the omnigent patch in
 * Woow_k3s_pi_agent_package: version-gated, exact-anchor, idempotent, keeps a
 * .orig, and never fails the install -- a Mac without it is a degraded
 * Omnigent tab, not a broken agent.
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
// Omnigent of another version (src/upgrade.mjs and a drift block in installDependencies, which
// still builds on the one `uv tool install` call anchored below), adds the stop_host action and
// the data-directory checks, and lets the guard accept 0.23.0 plus the already guarded 0.16.0.
// No line this patch anchors on moved: each anchor was re-checked to occur exactly once in
// 0.3.45-antigravity.0, and tests/plugin-patch-coverage.mjs fails when lib/pins.sh pins a plugin
// that is missing from the two lists below, instead of letting the patch skip.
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

const GATE_OLD = "if (platform !== 'linux' || !['x64', 'arm64'].includes(arch)) {";
const GATE_NEW = "if (!['linux', 'darwin'].includes(platform) || !['x64', 'arm64'].includes(arch)) {";
const MSG_OLD = 'This plugin requires a Linux x64 or arm64 container';
const MSG_NEW = 'This plugin requires Linux or macOS on x64 or arm64';
const BWRAP_OLD = "if (!discovery.bwrap?.available) warnings.push(";
const BWRAP_NEW = "if (platform !== 'darwin' && !discovery.bwrap?.available) warnings.push(";

// src/installer.mjs: the plugin's own `uv tool install omnigent`.
const UV_MARKER = 'uv-constraints (Woow native installer)';
const UV_OLD = "if (action === 'update') args.push('--force');";
const UV_NEW = `if (action === 'update') args.push('--force');
      // ${UV_MARKER}: pi-agent-env.sh sets this, on every platform, to the kit's requirements lock (the file
      // the omnigent stage installed from). As constraints it pins versions and checks no hash. Resolved afresh,
      // the install would take the newest release of every dependency, and on an Intel Mac some with no x86_64 wheel.
      if (env.PI_OMNIGENT_UV_CONSTRAINTS) args.push('--constraints', env.PI_OMNIGENT_UV_CONSTRAINTS);`;

// src/installer.mjs: the re-discovery right after that install.
const LAUNCH_MARKER = 'first-launch (Woow native installer)';
const LAUNCH_OLD = `        discovery = { ...blankDiscovery(), ...await find(env, { fresh }) };
        if (discovery.omnigent?.available) {`;
const LAUNCH_NEW = `        // ${LAUNCH_MARKER}: on an Intel Mac the first run of a freshly
        // installed omnigent takes 4-6 s, and discovery probes it with a 5 s
        // limit. Run it once without that limit, so the probe sees a warm start.
        if (arch === 'x64') {
          try { await run(path.join(stateDir, 'bin', 'omnigent'), ['--version'], { env: installEnv, cwd: stateDir, timeoutMs: 120_000 }); } catch {}
        }
        discovery = { ...blankDiscovery(), ...await find(env, { fresh }) };
        if (discovery.omnigent?.available) {`;

// src/omnigent.py: resume()'s check that the plugin's host stayed up.
const PROCESS_MARKER = 'no-proc-no-verdict (Woow native installer)';
const PROCESS_OLD = "            if manager == 'plugin' and self.managed_host_pid(server) is None:";
const PROCESS_NEW = `            # ${PROCESS_MARKER}: managed_host_pid() reads /proc/<pid>, so
            # without /proc it answers None for a live host too. That is no evidence
            # either way: the server's answer below decides, and a host that never
            # comes back still ends in host_connect_timeout.
            if manager == 'plugin' and Path('/proc/self').exists() and self.managed_host_pid(server) is None:`;

// src/common.mjs: flock(1) lookup inside locked().
const LOCK_MARKER = 'flock-path-fallback (Woow native installer)';
const LOCK_OLD = `  const executable = ['/usr/bin/flock', '/bin/flock'].find(candidate => fs.existsSync(candidate));
  if (!executable) throw Object.assign(new Error('Linux util-linux flock is required.'), { code: 'LOCK_UNAVAILABLE' });`;
const LOCK_NEW = `  // ${LOCK_MARKER}: macOS ships no flock(1), and /usr/bin is SIP-protected so
  // Homebrew's cannot be linked into the two paths below. PATH finds it there
  // instead -- same program, same -n -E contract, so this stays a kernel lock.
  const executable = ['/usr/bin/flock', '/bin/flock'].find(candidate => fs.existsSync(candidate))
    ?? (process.env.PATH || '').split(path.delimiter).filter(Boolean)
      .map(directory => path.join(directory, 'flock'))
      .find(candidate => { try { fs.accessSync(candidate, fs.constants.X_OK); return true; } catch { return false; } });
  if (!executable) throw Object.assign(new Error('flock(1) is required: util-linux on Linux, or \`brew install flock\` on macOS.'), { code: 'LOCK_UNAVAILABLE' });`;

const log = (m) => console.log(`[omnigent-plugin-darwin-patch] ${m}`);

/** Replace anchored text in one plugin file, keeping a .orig. Never throws. */
function edit(root, relative, version, { marker, required, optional = [] }) {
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
  for (const [, anchor, replacement] of required) patched = patched.replace(anchor, replacement);
  for (const [name, anchor, replacement] of optional) {
    if (patched.split(anchor).length - 1 === 1) patched = patched.replace(anchor, replacement);
    else log(`${relative}: ${name} not found in the expected shape; leaving it (cosmetic only)`);
  }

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
  if (!root) { console.error('usage: omnigent-plugin-darwin-patch.mjs <plugin root>'); return 2; }

  let version;
  try { version = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')).version; }
  catch (error) { log(`cannot read the plugin's package.json (${error.code ?? error.message}) — skipping`); return 0; }
  if (!EXPECTED_VERSIONS.includes(version)) {
    log(`plugin ${version} is installed but this patch was validated against ${EXPECTED_VERSIONS.join(', ')} — SKIPPING. Re-check whether macOS still needs it, then widen EXPECTED_VERSIONS.`);
    return 0;
  }

  // New maintenance-aware path: platform/bwrap support is already upstream.
  // Require that reviewed shape before touching any file. Legacy paths below
  // deliberately keep their historical warm-up and platform edits.
  const maintenanceAware = MAINTENANCE_AWARE_VERSIONS.includes(version);
  if (maintenanceAware) {
    let installer, adapter;
    try {
      installer = fs.readFileSync(path.join(root, 'src/installer.mjs'), 'utf8');
      adapter = fs.readFileSync(path.join(root, 'src/omnigent.py'), 'utf8');
    } catch { log(`${version} reviewed source unavailable — SKIPPING`); return 0; }
    const unique = (text, anchor) => text.split(anchor).length === 2;
    if (!unique(installer, GATE_NEW) || !unique(installer, BWRAP_NEW)
        || !unique(installer, 'maintenancePreservation = await maintenance(discovery.omnigent, { stateDir, env, run })')
        || !unique(adapter, 'launch = self.require_maintenance_preservation()')
        || !unique(adapter, 'subprocess.Popen([launch["pythonExecutable"], "-I", "-B", launch["consoleScript"], "host"')) {
      log(`${version} reviewed maintenance/platform shape differs — SKIPPING`); return 0;
    }
  }

  // The lock blocks `connect` on macOS; the installer gate blocks dependency
  // discovery. Independent files, so one failing never blocks the other.
  edit(root, 'common.mjs', version, {
    marker: LOCK_MARKER,
    required: [['flock lookup', LOCK_OLD, LOCK_NEW]],
  });

  edit(root, 'omnigent.py', version, {
    marker: PROCESS_MARKER,
    required: [['resume host-process check', PROCESS_OLD, PROCESS_NEW]],
  });

  if (!maintenanceAware) edit(root, 'installer.mjs', version, {
    marker: GATE_NEW,
    required: [['platform gate', GATE_OLD, GATE_NEW], ['refusal message', MSG_OLD, MSG_NEW]],
    optional: [['bubblewrap warning', BWRAP_OLD, BWRAP_NEW]],
  });

  // Their own markers: each idempotent by itself, whether or not the others ran.
  edit(root, 'installer.mjs', version, {
    marker: UV_MARKER,
    required: [['uv tool install arguments', UV_OLD, UV_NEW]],
  });
  // Default probe is now 30s; omit the obsolete 5s warm-up for 0.3.35 and later.
  if (maintenanceAware) { log(`${version}: upstream platform support retained; no legacy first-launch warm-up`); return 0; }
  return edit(root, 'installer.mjs', version, {
    marker: LAUNCH_MARKER,
    required: [['re-discovery after the omnigent install', LAUNCH_OLD, LAUNCH_NEW]],
  });
}

process.exit(main());
