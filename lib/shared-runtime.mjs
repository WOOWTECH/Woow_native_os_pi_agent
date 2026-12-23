import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { inventory, ownedInventory, retainUpdate, rememberProbe, checkOwned, changed as inventoryChanged,
  rememberFile, rememberPartial, rememberProgram, trackMove } from './shared-inventory.mjs';
import { checkSpace, checkInitialSpace, recordSpace, writeFailure } from './shared-space.mjs';
import { inspectHelpers, guardHelpers, recoverHelpers, checkUnjournaled, checkJournaledResult } from './shared-helpers.mjs';
import { catalogVersion, exists, fingerprint, identify, input, json, releaseRow, requireMatch } from './shared-source.mjs';
import { prepareValidation, validationPath, validationStamp } from './shared-validation.mjs';

const root = path.resolve(import.meta.dirname, '..');
const peer = '@earendil-works/pi-coding-agent';
const mkdir = dir => fs.mkdirSync(dir, { mode: 0o700 });
const write = (file, obj) => fs.writeFileSync(file, JSON.stringify(obj), { flag: 'wx', mode: 0o600 });
const same = (a, b) => a.dev === b.dev && a.ino === b.ino;
const sdkPath = home => path.join(home, 'piweb/lib/node_modules/@agegr/pi-web/node_modules', peer);

function dependencies(home, dir, row, work) {
  const modules = path.join(dir, 'node_modules');
  const prebuilt = row.deps && path.join(home, 'shared-runtime-deps', row.deps, 'node_modules');
  if (prebuilt && exists(prebuilt)) {
    // Provisioned by the image builder. Only a reviewed graph can skip npm.
    const target = fs.realpathSync(prebuilt);
    requireMatch(path.basename(target) === 'node_modules' && fingerprint(target) === row.deps);
    mkdir(modules);
    for (const name of fs.readdirSync(target)) {
      fs.symlinkSync(path.join(target, name), path.join(modules, name));
    }
  } else {
    const args = [path.join(home, 'node/bin/npm'), 'ci', '--prefix', dir,
      '--omit=dev', '--legacy-peer-deps', '--ignore-scripts', '--no-audit', '--no-fund'];
    // The shrinkwrap integrity of every row and checkDependencies() below bind
    // the result either way. Go offline only when asked to (PI_OFFLINE=1), or
    // when the caller brought both the archive (PI_AGENT_ASSET_CACHE) and a
    // prepared npm cache (PI_AGENT_NPM_CACHE). The npm cache belongs to this
    // installation, never the user's ~/.npm or an inherited npm_config_cache,
    // and stays outside the update marker, which holds installer entries only.
    const provided = process.env.PI_AGENT_NPM_CACHE || undefined;
    if (provided) requireMatch(path.isAbsolute(provided));
    if (process.env.PI_OFFLINE === '1' || (row.released && process.env.PI_AGENT_ASSET_CACHE && provided))
      args.push('--offline');
    const env = { ...process.env, HOME: work, NPM_CONFIG_USERCONFIG: path.join(work, 'empty.npmrc') };
    for (const key of Object.keys(env)) if (key.toLowerCase() === 'npm_config_cache') delete env[key];
    env.npm_config_cache = provided || path.join(home, 'tmp', 'npm-cache');
    env.npm_config_update_notifier = 'false';
    const result = spawnSync(process.execPath, args, { cwd: work, timeout: 180000, stdio: 'inherit', env });
    if (result.status !== 0) throw new Error('shared runtime dependency install failed');
  }
  const scope = path.join(modules, '@earendil-works');
  if (!exists(scope)) mkdir(scope);
  requireMatch(fs.lstatSync(scope).isDirectory());
  fs.symlinkSync(sdkPath(home), path.join(modules, peer));
  // npm integrity records describe the downloaded archives. Capture installed
  // bytes too, so a later edit cannot be hidden by an unchanged package version.
  const stamp = path.join(dir, '.pi-shared-deps.json');
  const receipt = { archive: row.sha256, tree: fingerprint(modules) };
  try { write(stamp, receipt); }
  catch (error) {
    if (writeFailure(error)) {
      rememberPartial(stamp, JSON.stringify(receipt));
      identify(dir, row);
      requireMatch(fingerprint(modules) === receipt.tree);
      rememberProgram(dir, { staged: true });
    }
    throw error;
  }
}

function checkDependencies(home, dir, row) {
  const modules = path.join(dir, 'node_modules');
  const stamp = path.join(dir, '.pi-shared-deps.json');
  if (exists(stamp)) {
    const receipt = json(stamp);
    requireMatch(receipt.archive === row.sha256 && receipt.tree === fingerprint(modules));
  } else {
    // Original native installations had no receipt. Accept only the reviewed
    // image graph, excluding the one install-local SDK symlink.
    requireMatch(row.deps && fingerprint(modules, false, true) === row.deps);
  }
  const lock = json(path.join(dir, 'npm-shrinkwrap.json')).packages;
  const record = path.join(modules, '.package-lock.json');
  if (fs.lstatSync(record).isSymbolicLink()) {
    const cache = path.join(home, 'shared-runtime-deps', row.deps, 'node_modules');
    const target = fs.realpathSync(cache);
    requireMatch(fingerprint(target) === row.deps);
    const names = fs.readdirSync(target);
    requireMatch(fs.readdirSync(modules).length === names.length + 1);
    for (const name of names) requireMatch(fs.readlinkSync(path.join(modules, name)) === path.join(target, name));
  }
  const installed = json(fs.realpathSync(record)).packages;
  requireMatch(Object.keys(installed).every(key => Object.hasOwn(lock, key)));
  for (const [name, meta] of Object.entries(lock)) {
    if (!name || (meta.optional && !installed[name])) continue;
    requireMatch(meta.integrity && installed[name]?.integrity === meta.integrity &&
      json(path.join(dir, name, 'package.json')).version === meta.version);
  }
  requireMatch(fs.realpathSync(path.join(modules, peer)) === fs.realpathSync(sdkPath(home)));
}

// Never run normal provider bootstrap against the caller's files during a swap.
function probe(home, dir, row, work, phase) {
  identify(dir, row);
  checkDependencies(home, dir, row);
  const sandbox = fs.mkdtempSync(path.join(work, 'check-'));
  const data = path.join(sandbox, 'data');
  try {
    mkdir(data);
    write(path.join(data, 'settings.json'), { packages: [dir] });
    write(path.join(data, 'mcp.json'), { mcpServers: {} });
  } catch (error) {
    // Only a failed scratch probe can contain partial SDK inputs. Its
    // directory may be retained, never used as an installation receipt.
    if (writeFailure(error)) {
      if (exists(data)) rememberProbe(sandbox);
      else {
        if (fs.readdirSync(sandbox).length) inventoryChanged();
        rememberProgram(sandbox);
      }
    }
    throw error;
  }
  loadBridge(dir, row, sandbox, phase);
  identify(dir, row);
  checkDependencies(home, dir, row);
  if (phase !== 'unchanged') report(row, phase);
}

function loadBridge(dir, row, sandbox, phase, stamp) {
  const data = path.join(sandbox, 'data');
  const args = [path.join(import.meta.dirname, 'shared-probe.mjs'), dir, row.version];
  if (stamp) args.push(stamp);
  const result = spawnSync(process.execPath, args, {
    cwd: sandbox, encoding: 'utf8', timeout: 30000, killSignal: 'SIGKILL', maxBuffer: 65536,
    env: { HOME: sandbox, TMPDIR: sandbox, PATH: path.dirname(process.execPath) + ':/usr/bin:/bin',
      PI_SHARED_HOME: sandbox, PI_SHARED_DATA_DIR: data, PI_CODING_AGENT_DIR: data, PI_AGENT_DATA_DIR: data,
      PI_SHARED_RUNTIME_BUNDLE_DIR: dir, PI_SHARED_INTERNAL: '1', PI_SHARED_BRIDGE: '1',
      PI_SKIP_VERSION_CHECK: '1', PI_OFFLINE: '1', PI_TELEMETRY: '0', PI_SHARED_INSTALL_MISSING_CLI: '0',
      NODE_OPTIONS: '--disable-wasm-trap-handler' },
  });
  if (!stamp) rememberProbe(sandbox);
  if (result.status !== 0 || JSON.parse(result.stdout).version !== row.version)
    throw new Error('shared runtime ' + phase + ' load failed');
}

function report(row, phase) {
  console.log(JSON.stringify({ phase, loaded: row.version, sha256: row.sha256, channel: row.released ? 'release' : 'candidate' }));
}

function requireIdle(home) {
  if (exists(path.join(home, '.shared-runtime-update')))
    throw new Error('unfinished shared runtime update, run ./install.sh shared-recover or inspect saved directories');
  if (['.shared-runtime-old', '.shared-runtime-new'].some(p => exists(path.join(home, p))))
    throw new Error('unfinished shared runtime update, inspect saved directories');
}

// Observe a read-only request across the real load. A writer still takes the
// exclusive marker. Never turn a concurrent change into a new write attempt.
function unchanged(home, live, slot, source, reload, helpers) {
  const wire = !source;
  const sandbox = validationPath(home);
  const stat = file => fs.lstatSync(file, { bigint: true, throwIfNoEntry: false });
  const stamp = file => {
    const st = stat(file);
    return st ? [st.dev, st.ino, st.ctimeNs, st.mode, st.size].join('/') : null;
  };
  const generation = stamp(home);
  requireIdle(home);
  if (!stat(home)?.isDirectory()) return false;
  if (source && (!stat(live)?.isDirectory() || json(path.join(live, 'package.json')).version !== source.row.version))
    return false;
  let active, previous;
  if (stat(path.join(home, 'data'))?.isSymbolicLink()) return false;
  const sdk = path.join(sdkPath(home), 'package.json');
  const files = [live, slot, path.join(home, 'data'), path.join(root, 'lib/pins.sh'), path.join(root, 'lib/shared-releases.json'),
    path.join(home, 'data/settings.json'), path.join(home, 'data/mcp.json')];
  if (exists(live)) files.push(sdk);
  const snapshot = () => JSON.stringify(files.map(stamp));
  const initial = snapshot();
  function validate(dir, row) {
    const verified = identify(dir, row);
    checkDependencies(home, dir, verified);
    return verified;
  }
  function steady() {
    helpers();
    requireIdle(home);
    if (snapshot() !== initial || generation !== stamp(home)) inventoryChanged();
  }
  try {
    // Wire publishes helpers only. A runtime outside the catalog (the bundled
    // Antigravity candidate) is not this transaction's to validate, and must
    // not turn every rerun into a new completed-update directory.
    const foreign = wire && exists(live) && !catalogVersion(json(path.join(live, 'package.json')).version);
    active = exists(live) && !foreign && validate(live, source?.row);
    previous = exists(slot) && validate(slot);
    if ((source || previous) && !active) inventoryChanged();
    if (active) requireMatch(json(sdk).name === peer);
  } catch (error) {
    // A standalone wire can run while Pi Web is not provisioned. In that
    // case keep the original locked helper-only transaction.
    if (!wire) throw error;
    steady();
    return false;
  }
  if (!wire) {
    if (!stat(sandbox)) {
      steady();
      return false;
    }
    // A partial or foreign probe home must not trigger repeated archives.
    const proof = validationStamp(sandbox, live);
    steady();
    loadBridge(live, active, sandbox, 'unchanged', proof);
    checkInitialSpace(home, source.bytes);
    requireMatch(reload().row.sha256 === active.sha256);
    validate(live, active);
    if (previous) validate(slot, previous);
    requireMatch(json(sdk).name === peer);
    if (validationStamp(sandbox, live) !== proof) inventoryChanged();
  } else {
    checkInitialSpace(home);
  }
  steady();
  if (!wire) report(active, 'unchanged');
  return true;
}

// Read-only check of an installed official runtime, without its archive.
// False means the caller must take the archive path (repair, helper upgrade).
function verifyInstalled(home, live, slot, version) {
  const source = { row: releaseRow(version), bytes: null };
  requireIdle(home);
  checkInitialSpace(home);
  const helpers = inspectHelpers(home, false);
  return !!helpers.unchanged && unchanged(home, live, slot, source, () => source, helpers.unchanged);
}

function installShared(home, mode, version, pins, cache) {
  const live = path.join(home, 'shared-runtime'), slot = path.join(home, '.shared-runtime-previous');
  const work = path.join(home, '.shared-runtime-update');
  if (mode === 'recover') return recoverGap(home, work, live);
  if (mode === 'prune') return prune(home, work, version);
  if (mode === 'verify') return verifyInstalled(home, live, slot, version);
  const rollback = mode === 'rollback';
  const reload = () => input(root, mode, version, pins, cache);
  const source = rollback || mode === 'wire-helpers' ? null : reload();
  requireIdle(home);
  // A rollback needs a live and a previous version, both verified. Without them it is refused here, before the
  // update folder is taken: a refusal after that would leave a .shared-runtime-recovered-* folder for each attempt.
  // The checks are read-only and the same as below, where they are made again under the update folder; the same
  // errors (0.2.22 acceptance, round 3: a previous version that failed verification still left that folder).
  if (rollback && !(exists(live) && exists(slot))) throw new Error('no verified shared runtime rollback available');
  if (rollback) {
    const current = identify(live), previous = identify(slot);
    checkDependencies(home, live, current);
    checkDependencies(home, slot, previous);
    if (current.released && !previous.released) throw new Error('cannot replace an official runtime with a candidate');
    if (json(path.join(sdkPath(home), 'package.json')).name !== peer) throw new Error('install Pi Web first');
  }
  checkInitialSpace(home, source?.bytes);
  const helpers = inspectHelpers(home, mode === 'wire-helpers');
  if (!rollback && helpers.unchanged && unchanged(home, live, slot, source, reload, helpers.unchanged)) return;
  helpers.observed();
  requireIdle(home);
  mkdir(work); // exclusive across native installer processes
  const undo = [], helperUndo = [];
  const marker = fs.lstatSync(work);
  let owner, active, retiring, preserve = false, failed = false, archived = false, untouched = false;
  function verifyWork() {
    if (!same(marker, fs.lstatSync(work))) inventoryChanged();
    checkOwned(work);
  }
  function commit(verify, history, target) {
    verifyWork();
    // Keep even a completed marker reachable. No stat/unlink sequence can
    // protect a competing replacement during per-file cleanup.
    const saved = history || fs.mkdtempSync(path.join(home, '.shared-runtime-completed-'));
    const expected = target || fs.lstatSync(saved);
    // Keep the inverse moves available until the last rename succeeds.
    retainUpdate(work, saved, () => {
      verifyWork();
      verify();
      if (!same(expected, fs.lstatSync(saved)) || fs.readdirSync(saved).length)
        inventoryChanged();
    });
    archived = true;
    undo.length = 0;
  }
  function checkpointRollback() {
    verifyWork();
    const state = rollbackState(home, work);
    verifyWork();
    write(path.join(work, 'rolled-back.json'), state);
  }
  function move(from, to) {
    const before = fs.lstatSync(from);
    requireMatch(before.isDirectory() && !exists(to));
    fs.renameSync(from, to);
    trackMove(from, to);
    undo.push(() => {
      requireMatch(!exists(from) && same(before, fs.lstatSync(to)));
      fs.renameSync(to, from);
      trackMove(to, from);
    });
  }
  try {
    owner = ownUpdate(work, true);
    rememberFile(path.join(work, 'owner.sqlite'));
    recordSpace(work);
    verifyWork();
    if (mode === 'wire-helpers') {
      const verify = guardHelpers(home, work, helperUndo, true, helpers.observed);
      commit(verify);
      return;
    }
    const observed = helpers.observed;
    active = exists(live) && identify(live);
    const saved = exists(slot) && identify(slot);
    if (active) checkDependencies(home, live, active);
    if (saved) checkDependencies(home, slot, saved);
    if (rollback && (!active || !saved)) throw new Error('no verified shared runtime rollback available');
    const row = rollback ? saved : source.row;
    if (active?.released && !row.released) throw new Error('cannot replace an official runtime with a candidate');
    if (json(path.join(sdkPath(home), 'package.json')).name !== peer) throw new Error('install Pi Web first');
    if (active && active.sha256 === row.sha256) {
      probe(home, live, row, work, 'unchanged');
      prepareValidation(home, live);
      const verify = guardHelpers(home, work, helperUndo, false, observed);
      commit(verify);
      report(row, 'unchanged');
      return;
    }
    const next = rollback ? slot : path.join(work, 'staged');
    if (!rollback) {
      mkdir(next);
      const unpack = spawnSync('tar', ['-xzf', '-', '--strip-components=1', '-C', next], {
        input: source.bytes, env: { PATH: process.env.PATH }, timeout: 30000,
      });
      if (unpack.status !== 0) throw new Error('shared runtime unpack failed');
      identify(next, row);
      rememberProgram(next, { staged: true });
      dependencies(home, next, row, work);
      rememberProgram(next, { staged: true });
    }
    probe(home, next, row, work, 'staged');
    checkSpace(work);
    // Allocate the archive before touching any public helper or program.
    const history = saved && !rollback ? fs.mkdtempSync(path.join(home, '.shared-runtime-retired-')) : null;
    const target = history && fs.lstatSync(history);
    // Keep rollback material until the bridge has actually started at its final path.
    const verify = guardHelpers(home, work, helperUndo, false, observed);
    const outgoing = path.join(work, 'outgoing');
    if (active) {
      identify(live, active);
      checkDependencies(home, live, active);
    }
    // Also on a new installation: a stop after the first move must leave
    // enough to put every program back (shared-recover, recoverSwitch).
    writeSwitchJournal(work, { live, active, next, row, rollback, slot, saved });
    verify();
    checkSpace(work);
    if (active) move(live, outgoing);
    verify();
    checkSpace(work);
    move(next, live);
    probe(home, live, row, work, 'active');
    prepareValidation(home, live);
    if (saved && !rollback) {
      rememberProgram(slot);
      identify(slot, saved);
      checkDependencies(home, slot, saved);
      retiring = path.join(work, 'retired');
      move(slot, retiring);
    }
    if (active) move(outgoing, slot);
    verify();
    // Undo is still available if an editor changed the previous version
    // through a descriptor while it was being retired.
    if (retiring) {
      checkOwned(work);
      identify(retiring, saved);
      checkDependencies(home, retiring, saved);
    }
    commit(verify, history, target);
  } catch (failure) {
    failed = true;
    // Nothing public was touched: no program moved, no helper was replaced and no switch journal was begun.
    untouched = !undo.length && !helperUndo.length &&
      !['before.json', 'before.tmp'].some(name => exists(path.join(work, name)));
    if (owner && !same(marker, fs.lstatSync(work))) {
      preserve = true;
      inventoryChanged();
    }
    if (failure.code === 'SHARED_INVENTORY_CHANGED') preserve = true;
    const changed = undo.length > 0;
    while (undo.length) {
      try { undo.at(-1)(); }
      catch { throw new Error('shared runtime recovery incomplete, preserve .shared-runtime-update'); }
      undo.pop();
    }
    let helperConflict = false;
    try { helperUndo.pop()?.(); }
    catch { preserve = true; helperConflict = true; }
    if (changed && active) {
      try { probe(home, live, active, work, 'restored'); }
      catch (error) {
        if (!preserve && writeFailure(error)) {
          preserve = true;
          checkpointRollback();
          throw error;
        }
        preserve = true;
        throw new Error('old directory restored but verification failed, preserve .shared-runtime-update');
      }
      console.error('shared runtime switch reverted');
    }
    if (helperConflict)
      throw new Error('concurrent shared helper change, inspect .shared-runtime-update and .shared-helper-history');
    throw failure;
  } finally {
    // A failed lock acquisition gives no authority to remove the marker.
    // Failed programs and rollback data stay available for inspection.
    let discard = null;
    try {
      if (owner && failed && !archived && !preserve && !undo.length) {
        verifyWork();
        try {
          const retained = fs.mkdtempSync(path.join(home, '.shared-runtime-recovered-'));
          retainUpdate(work, retained, verifyWork);
          if (rollback && untouched) discard = retained;
        } catch (error) {
          if (writeFailure(error)) checkpointRollback();
          throw error;
        }
      }
    } finally { owner?.close(); }
    if (discard) discardAttempt(discard);
  }
}

// A rollback has no version of its own to unpack: the slot is the incoming program. One that failed after its checks
// but before anything public changed (the probe of the previous version, the space check, a helper refusal) kept
// only the lock file, the space record and the scratch home of that probe, and until 0.2.23 left them in a new
// .shared-runtime-recovered-* folder at every attempt. They are removed by name once the marker is out of the way
// and the lock closed; never recursively, and anything else (or a probe file that is not one of its own) keeps the
// folder for inspection, as before.
const probeFiles = ['settings.json', 'mcp.json', 'auth.json', 'models-store.json'];
function discardAttempt(saved) {
  const update = path.join(saved, 'update');
  const kind = file => fs.lstatSync(file, { throwIfNoEntry: false });
  try {
    for (const name of fs.readdirSync(update)) {
      const file = path.join(update, name), st = kind(file);
      if (['owner.sqlite', 'rollback-space'].includes(name) && st?.isFile()) { fs.unlinkSync(file); continue; }
      requireMatch(/^check-[a-zA-Z0-9]{6}$/.test(name) && st?.isDirectory());
      const data = path.join(file, 'data');
      if (kind(data)) {
        requireMatch(kind(data).isDirectory());
        for (const entry of fs.readdirSync(data)) {
          requireMatch(probeFiles.includes(entry) && kind(path.join(data, entry)).isFile());
          fs.unlinkSync(path.join(data, entry));
        }
        fs.rmdirSync(data);
      }
      fs.rmdirSync(file);
    }
    fs.rmdirSync(update);
    fs.rmdirSync(saved);
  } catch {
    console.error('[pi-agent] the refused rollback attempt is kept in ' + saved);
  }
}

// ./install.sh shared-prune [--dry-run] (0.2.23): remove the copies that releases, rollbacks and recoveries keep
// (.shared-runtime-retired-*, a full version each; .shared-runtime-recovered-*; .shared-runtime-completed-*), which
// README told users to remove by hand. Never the live version (shared-runtime), the rollback copy
// (.shared-runtime-previous), an unfinished update (.shared-runtime-update) or .shared-helper-history: only a
// directory of this user, directly in PI_AGENT_HOME, whose name is exactly what mkdtemp made, and never through a
// symbolic link (one with such a name is reported and left). It holds the update marker and its lock while it works,
// as every installer does, so no release, rollback, recovery or wire can run at the same time.
const keptCopy = /^\.shared-runtime-(retired|recovered|completed)-[A-Za-z0-9]{6}$/;
function prune(home, work, option) {
  if (![undefined, '', '--dry-run'].includes(option)) throw new Error('usage: install.sh shared-prune [--dry-run]');
  const dryRun = option === '--dry-run';
  requireIdle(home);
  const live = fs.lstatSync(path.join(home, 'shared-runtime'), { throwIfNoEntry: false });
  const previous = fs.lstatSync(path.join(home, '.shared-runtime-previous'), { throwIfNoEntry: false });
  const size = dir => {
    let bytes = 0;
    const visit = file => {
      const st = fs.lstatSync(file);
      bytes += st.blocks * 512;
      if (st.isDirectory()) for (const name of fs.readdirSync(file)) visit(path.join(file, name));
    };
    visit(dir);
    return bytes;
  };
  // npm leaves parts of a version read-only: give each directory (never what a link points at) its write bit back.
  const writable = dir => {
    const st = fs.lstatSync(dir);
    if (!st.isDirectory() || st.uid !== process.getuid()) return;
    if ((st.mode & 0o700) !== 0o700) fs.chmodSync(dir, st.mode | 0o700);
    for (const name of fs.readdirSync(dir)) writable(path.join(dir, name));
  };
  const lock = dryRun ? null : (mkdir(work), work);
  let owner;
  try {
    if (lock) owner = ownUpdate(work, true);
    let folders = 0, total = 0;
    for (const name of fs.readdirSync(home).filter(n => keptCopy.test(n)).sort()) {
      const dir = path.join(home, name), st = fs.lstatSync(dir, { throwIfNoEntry: false });
      if (!st) continue;
      if (!st.isDirectory() || st.uid !== process.getuid() ||
          [live, previous].some(p => p && p.dev === st.dev && p.ino === st.ino)) {
        console.log(JSON.stringify({ phase: 'prune-skipped', folder: name, reason: st.isSymbolicLink() ? 'link' : 'not a folder of this user' }));
        continue;
      }
      const bytes = size(dir);
      if (!dryRun) {
        writable(dir);
        fs.rmSync(dir, { recursive: true });
      }
      folders++;
      total += bytes;
      console.log(JSON.stringify({ phase: dryRun ? 'prune-would-remove' : 'prune-removed', folder: name, bytes }));
    }
    console.log(JSON.stringify({ phase: 'pruned', dryRun, folders, bytes: total }));
  } finally {
    if (lock) {
      owner?.close();
      fs.rmSync(path.join(work, 'owner.sqlite'), { force: true });
      fs.rmdirSync(work);
    }
  }
}

// Bind each program a switch can move (the active one, the incoming one and
// the retiring previous one) to its inode and tree before the first move.
// Written whole under a private name and renamed, so a stop never leaves a
// partial journal: either before.tmp (nothing moved yet) or before.json.
function writeSwitchJournal(work, { live, active, next, row, rollback, slot, saved }) {
  const id = dir => {
    const { dev, ino } = fs.lstatSync(dir);
    return { dev, ino };
  };
  const owned = ownedInventory(work);
  const before = { schema: 3,
    ...(active ? { ...id(live), sha256: active.sha256, outgoing: inventory(live) }
      : { dev: null, ino: null, sha256: null, outgoing: null }),
    inventory: owned, entries: fs.readdirSync(work).sort(), rest: inventory(work, ['staged']),
    next: { at: rollback ? 'previous' : 'staged', ...id(next), sha256: row.sha256, tree: inventory(next, [], true) },
    previous: saved && !rollback ? { ...id(slot), sha256: saved.sha256, tree: inventory(slot) } : null };
  checkOwned(work);
  if (inventory(work) !== owned) inventoryChanged();
  const text = JSON.stringify(before);
  const temp = path.join(work, 'before.tmp'), journal = path.join(work, 'before.json');
  try { fs.writeFileSync(temp, text, { flag: 'wx', mode: 0o600 }); }
  catch (error) {
    if (writeFailure(error)) rememberPartial(temp, text);
    throw error;
  }
  requireMatch(!exists(journal));
  fs.renameSync(temp, journal);
  rememberFile(journal);
}

// An OS lock distinguishes an abandoned journal from a paused installer.
// No pid guesses, process inspection or removal of another writer's lock.
// init: shared-recover finishing an owner file that a stopped installer
// created but did not initialize yet (empty).
function ownUpdate(work, create, init = false) {
  const file = path.join(work, 'owner.sqlite');
  if (create) fs.closeSync(fs.openSync(file, 'wx', 0o600));
  const stat = fs.lstatSync(file);
  requireMatch(stat.isFile() && stat.nlink === 1);
  if (init) requireMatch(stat.size === 0 && stat.uid === process.getuid() && !(stat.mode & 0o077));
  // Initialize the database once. An empty database would cause SQLite
  // to recreate a temporary rollback journal on every exclusive lock.
  requireMatch((create || init || stat.size > 0) &&
    ['-journal', '-wal', '-shm'].every(suffix => !exists(file + suffix)));
  const db = new DatabaseSync(file, { timeout: 0 });
  try {
    if (create || init) db.exec('PRAGMA user_version = 1');
    db.exec('BEGIN EXCLUSIVE');
    return db;
  }
  catch (error) { db.close(); throw error; }
}

// This receipt can only finish archiving an already reversed installation.
// It never authorizes a program move, helper publication or provider write.
function rollbackState(home, work) {
  const tree = name => {
    const dir = path.join(home, name);
    return exists(dir) ? inventory(dir) : null;
  };
  requireMatch(!['outgoing', 'retired', 'restoring.json'].some(p => exists(path.join(work, p))));
  return { schema: 1, work: inventory(work, ['rolled-back.json']),
    live: tree('shared-runtime'), previous: tree('.shared-runtime-previous') };
}

function finishRollback(home, work, live, file) {
  const verify = () => {
    const st = fs.lstatSync(file);
    requireMatch(st.isFile() && st.nlink === 1 && st.uid === process.getuid() &&
      !(st.mode & 0o077) && st.size < 1024 &&
      fs.readFileSync(file, 'utf8') === JSON.stringify(rollbackState(home, work)));
  };
  verify();
  const previous = path.join(home, '.shared-runtime-previous');
  if (exists(previous)) checkDependencies(home, previous, identify(previous));
  const retained = fs.mkdtempSync(path.join(home, '.shared-runtime-recovered-'));
  if (exists(live)) probe(home, live, identify(live), retained, 'restored');
  retainUpdate(work, retained, () => {
    checkOwned(retained);
    verify();
  });
}

// Entries an installer makes in its marker before its first public change,
// plus the helper journal and its completion record.
// before.tmp: the switch journal was being written; no program had moved.
const privateEntry = name => ['owner.sqlite', 'rollback-space', 'staged', 'helpers.json', 'helpers-complete',
  'new-pi-agent-share-state.mjs', 'new-pi-agent-shared-session.mjs', 'before.tmp'].includes(name) ||
  /^check-[a-zA-Z0-9]{6}$/.test(name);
const publicPhase = ['before.json', 'outgoing', 'retired', 'restoring.json', 'helpers-aborted'];

// A stop that left no program moved and every helper either untouched (no
// journal yet) or exactly as journaled after its last publication. Archive
// the marker as it is, like any finished update; nothing public changes.
function releaseUnmoved(home, work, initial, complete) {
  const verify = () => {
    if (!same(initial, fs.lstatSync(work))) inventoryChanged();
    if (publicPhase.some(p => exists(path.join(work, p))) || !fs.readdirSync(work).every(privateEntry))
      inventoryChanged();
    if (complete) checkJournaledResult(home, work);
    else checkUnjournaled(home, work);
  };
  verify();
  const retained = fs.mkdtempSync(path.join(home, '.shared-runtime-recovered-'));
  retainUpdate(work, retained, verify);
  console.log(JSON.stringify({ phase: complete ? 'helpers-restored' : 'update-released' }));
}

function recoverGap(home, work, live) {
  const initial = fs.lstatSync(work, { throwIfNoEntry: false });
  // Nothing to do is a success (exit status 0), with the same message as before 0.2.23, when it was an error.
  if (!initial) return console.error('[pi-agent] no unfinished shared runtime update to recover');
  checkSpace(home);
  requireMatch(initial.isDirectory());
  // A stop right after the marker was made leaves it empty, and one right
  // after the owner file was created leaves that file empty. Finish it as
  // that installer would have: only one of the two can create the file or
  // take its exclusive SQLite lock.
  const names = fs.readdirSync(work);
  const unwritten = names.length === 1 && names[0] === 'owner.sqlite' &&
    fs.lstatSync(path.join(work, 'owner.sqlite')).size === 0;
  const owner = ownUpdate(work, names.length === 0, unwritten);
  try {
    requireMatch(same(initial, fs.lstatSync(work)));
    const rolledBack = path.join(work, 'rolled-back.json');
    if (exists(rolledBack)) return finishRollback(home, work, live, rolledBack);
    // An empty helpers.json is a stop while it was being written, before any
    // helper moved (plan.json in the archive is complete by then).
    const helperJournal = fs.lstatSync(path.join(work, 'helpers.json'), { throwIfNoEntry: false });
    const journaled = !!helperJournal && helperJournal.size > 0;
    const complete = exists(path.join(work, 'helpers-complete'));
    if (journaled && !complete) {
      recoverHelpers(home, work, () => {
        // plan.roots already binds each program directory and its package
        // files. A runtime outside the catalog (the bundled Antigravity
        // candidate) has no reviewed tree to compare against; wire never
        // touches it, so only catalog programs are checked in full.
        const staged = path.join(work, 'staged');
        for (const dir of [live, path.join(home, '.shared-runtime-previous'), staged])
          if (exists(dir) && (dir === staged || catalogVersion(json(path.join(dir, 'package.json')).version)))
            checkDependencies(home, dir, identify(dir));
      });
      console.log(JSON.stringify({ phase: 'helpers-restored' }));
      return;
    }
    if (!publicPhase.some(p => exists(path.join(work, p))) && (journaled || !complete))
      return releaseUnmoved(home, work, initial, complete);
    const journal = path.join(work, 'before.json');
    if (exists(journal)) {
      const text = readJournal(journal);
      if (JSON.parse(text).schema === 3) return recoverSwitch(home, work, live, initial, journal, text);
    }
    // Journals of schema 2 (no record of the incoming program): only a stop
    // with the active program moved aside, or a resumed restore, is undone.
    const saved = path.join(work, 'outgoing');
    const resumed = exists(live);
    const receipt = path.join(work, 'restoring.json');
    requireMatch(resumed ? !exists(saved) && exists(receipt) : exists(saved));
    const before = json(journal);
    // Old top-level-only journals cannot establish ownership of descendants.
    requireMatch(before.schema === 2 && typeof before.inventory === 'string');
    // A restored public directory alone cannot authorize a second attempt.
    // Bind the intent to this exact marker, journal and original program.
    const intent = { schema: 1, dev: initial.dev, ino: initial.ino, before,
      tree: inventory(work, ['restoring.json', 'outgoing']) };
    let recorded = exists(receipt);
    function verify(restored) {
      const dir = restored ? live : saved;
      const omit = restored ? ['before.json'] : ['before.json', 'outgoing'];
      if (recorded) {
        const st = fs.lstatSync(receipt);
        requireMatch(st.isFile() && st.nlink === 2 && st.uid === process.getuid() && !(st.mode & 0o077) &&
          fs.readFileSync(receipt, 'utf8') === JSON.stringify(intent));
        omit.push('restoring.json');
      }
      if (!same(initial, fs.lstatSync(work)) || !same(before, fs.lstatSync(dir)) ||
          JSON.stringify(json(journal)) !== JSON.stringify(before) ||
          inventory(work, omit) !== before.inventory || inventory(dir) !== before.outgoing)
        inventoryChanged();
    }
    const staged = path.join(work, 'staged');
    function verifyStaged() {
      if (exists(staged)) checkDependencies(home, staged, identify(staged));
    }
    verify(resumed);
    verifyStaged();
    const row = identify(resumed ? live : saved);
    requireMatch(row.sha256 === before.sha256);
    // Recovery probes must never become exceptions to the frozen work tree.
    const retained = fs.mkdtempSync(path.join(home, '.shared-runtime-recovered-'));
    if (!resumed) {
      probe(home, saved, row, retained, 'recovery');
      verifyStaged();
      verify(false);
      checkOwned(retained);
      if (!recorded) {
        // Publish only a complete receipt. A failed write is retained
        // outside the marker, where it cannot authorize a later retry.
        const prepared = path.join(retained, 'restoring.json');
        write(prepared, intent);
        rememberFile(prepared);
        fs.linkSync(prepared, receipt);
        recorded = true;
      }
      verify(false);
      checkSpace(work);
      requireMatch(!exists(live));
      fs.renameSync(saved, live);
    }
    verify(true);
    probe(home, live, row, retained, 'restored');
    retainUpdate(work, retained, () => {
      verifyStaged();
      checkOwned(retained);
      verify(true);
    });
  } finally { owner.close(); }
}

function readJournal(file) {
  const st = fs.lstatSync(file);
  requireMatch(st.isFile() && st.nlink === 1 && st.uid === process.getuid() && !(st.mode & 0o077) && st.size < 65536);
  return fs.readFileSync(file, 'utf8');
}

// A probe sandbox (check-*) of a probe that was stopped: scratch SDK state
// only, owned by this user, with no links or special files.
function scratchProbe(dir) {
  const st = fs.lstatSync(dir);
  if (st.uid !== process.getuid()) inventoryChanged();
  if (st.isDirectory()) for (const name of fs.readdirSync(dir)) scratchProbe(path.join(dir, name));
  else if (!st.isFile()) inventoryChanged();
}

// shared-recover after a release or rollback stopped at any point between
// its switch journal and the archive of the marker. The journal names every
// program the switch could move, by inode and tree: the active one (live,
// then outgoing, then the previous slot), the incoming one (staged, or the
// previous slot for a rollback, then live) and the previous one a release
// retires (slot, then retired). Wherever a stop left them, each one goes back
// to where it was, in the reverse order of the installer's moves, so the
// version that was active is live again. Published helpers stay published.
// Any other directory in one of those places, or any change to the marker
// apart from the moves and the probe sandboxes they make, is refused.
function recoverSwitch(home, work, live, initial, journal, text) {
  const before = JSON.parse(text);
  const places = { live, previous: path.join(home, '.shared-runtime-previous'),
    outgoing: path.join(work, 'outgoing'), retired: path.join(work, 'retired'), staged: path.join(work, 'staged') };
  const hash = /^[a-f0-9]{64}$/;
  const program = (record, origin, allowed, full) => {
    requireMatch(record && Number.isInteger(record.dev) && Number.isInteger(record.ino) &&
      hash.test(record.sha256) && hash.test(full ? record.outgoing ?? record.tree : record.tree));
    const tree = full ? record.outgoing ?? record.tree : record.tree;
    return { dev: record.dev, ino: record.ino, sha256: record.sha256, origin, allowed,
      matches: dir => inventory(dir, [], !full) === tree };
  };
  const { next, previous } = before;
  requireMatch(Array.isArray(before.entries) && hash.test(before.rest) && next &&
    ['staged', 'previous'].includes(next.at) && !(previous && next.at === 'previous'));
  const active = before.dev === null ? null : program(before, 'live', ['live', 'outgoing', 'previous'], true);
  const incoming = program(next, next.at, [next.at, 'live'], false);
  const retiring = previous ? program(previous, 'previous', ['previous', 'retired'], true) : null;
  const programs = [active, incoming, retiring].filter(Boolean);
  const omit = ['before.json', 'outgoing', 'retired', 'staged'];
  function checkWork() {
    if (!same(initial, fs.lstatSync(work)) || readJournal(journal) !== text) inventoryChanged();
    const extra = fs.readdirSync(work).filter(name => !omit.includes(name) && !before.entries.includes(name));
    for (const name of extra) {
      if (!/^check-[a-zA-Z0-9]{6}$/.test(name)) inventoryChanged();
      scratchProbe(path.join(work, name));
    }
    if (inventory(work, [...omit, ...extra]) !== before.rest) inventoryChanged();
  }
  function locate() {
    const where = new Map();
    for (const [name, dir] of Object.entries(places)) {
      const st = fs.lstatSync(dir, { throwIfNoEntry: false });
      if (!st) continue;
      const found = programs.find(p => p.dev === st.dev && p.ino === st.ino);
      if (!found || !st.isDirectory() || !found.allowed.includes(name) || where.has(found)) inventoryChanged();
      where.set(found, name);
    }
    if (where.size !== programs.length) inventoryChanged();
    return where;
  }
  function verifyPrograms() {
    checkWork();
    const where = locate();
    for (const p of programs) {
      const dir = places[where.get(p)];
      if (!p.matches(dir)) inventoryChanged();
      p.row = identify(dir);
      requireMatch(p.row.sha256 === p.sha256);
      checkDependencies(home, dir, p.row);
    }
    return where;
  }
  let where = verifyPrograms();
  const retained = fs.mkdtempSync(path.join(home, '.shared-runtime-recovered-'));
  if (active && where.get(active) !== 'live') probe(home, places[where.get(active)], active.row, retained, 'recovery');
  function back(p, to) {
    checkWork();
    where = locate();
    if (where.get(p) === to) return;
    checkSpace(work);
    requireMatch(!exists(places[to]) && same(p, fs.lstatSync(places[where.get(p)])));
    fs.renameSync(places[where.get(p)], places[to]);
    where = locate();
    requireMatch(where.get(p) === to);
  }
  if (active && where.get(active) === 'previous') back(active, 'outgoing');
  back(incoming, incoming.origin);
  if (retiring) back(retiring, 'previous');
  if (active) back(active, 'live');
  where = verifyPrograms();
  requireMatch(programs.every(p => where.get(p) === p.origin));
  if (active) probe(home, live, active.row, retained, 'restored');
  retainUpdate(work, retained, () => {
    checkWork();
    const final = locate();
    if (programs.some(p => final.get(p) !== p.origin)) inventoryChanged();
    checkOwned(retained);
  });
  // A new installation is left without a live version, as before the release.
  if (!active) console.log(JSON.stringify({ phase: 'switch-reverted' }));
}

const [mode, version, ...pins] = process.argv.slice(2);
try {
  // install.sh names the directory it downloaded the official archive into.
  // PI_AGENT_ASSET_CACHE stays the caller's own offline copy.
  const cache = process.env.PI_AGENT_SHARED_RELEASE_DIR || process.env.PI_AGENT_ASSET_CACHE;
  const done = installShared(path.resolve(process.env.PI_AGENT_HOME), mode, version, pins, cache);
  if (mode === 'verify' && !done) process.exitCode = 3;
} catch (error) {
  const text = error.code && !String(error.message).includes(error.code) ? error.code + ': ' + error.message : error.message;
  // Point a refused recovery at the documented manual steps.
  const hint = mode === 'recover' ? ' (README.md, section "Upgrade, rollback, recovery")' : '';
  console.error('[pi-agent]', text + hint);
  process.exitCode = 1;
}
