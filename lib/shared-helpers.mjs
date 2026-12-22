// Old installs run 'shared' before 'wire'. Guard those helpers while the public
// bundle path still exists. Both native candidate trees shipped the same bytes.
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { inventory, retainUpdate, ownedInventory, changed, rememberFile, rememberPartial } from './shared-inventory.mjs';
import { checkSpace, writeFailure } from './shared-space.mjs';
import { exists, requireMatch } from './shared-source.mjs';

const guarded = {
  'pi-agent-share-state.mjs': '806825acdf8a791bc29d1c1398023ffd0bcf9da207938dc0f15e46e1191c890e',
  'pi-agent-shared-session.mjs': 'aeed85417aa2ca8c7be539f4c91250e4b56cda66c452abd0056450ff3e02e90d',
};
const stock = {
  'pi-agent-share-state.mjs': '8ff9356da7037fa9a66e99721a897c38fe2dd27508ba9755228d5bbc8183ad6e',
  'pi-agent-shared-session.mjs': '1092ecb2330542175dfd700b8a2c9c219fbdc8c8825a00a1113e259decab6001',
};
const conflict = () => { throw new Error('concurrent shared helper change, inspect .shared-helper-history'); };
const identity = stat => stat.dev + '/' + stat.ino;
function snapshot(file) {
  const before = fs.lstatSync(file, { throwIfNoEntry: false, bigint: true });
  if (!before) return null;
  if (!before.isFile()) conflict();
  const fd = fs.openSync(file, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK);
  try {
    const content = createHash('sha256').update(fs.readFileSync(fd)).digest('hex');
    const after = fs.fstatSync(fd, { bigint: true });
    if (identity(before) !== identity(after) || before.ctimeNs !== after.ctimeNs ||
        identity(fs.lstatSync(file, { bigint: true })) !== identity(after)) conflict();
    return { id: identity(after), content, mtime: String(after.mtimeNs), mode: Number(after.mode) };
  } finally { fs.closeSync(fd); }
}

function check(file, expected) {
  const current = snapshot(file);
  if (expected === null ? current !== null : current?.id !== expected.id ||
      current.content !== expected.content || current.mtime !== expected.mtime || current.mode !== expected.mode)
    conflict();
}

// Move the actual occupant into a unique, retained directory. A final hash
// check followed by rename(new, dest) would discard an intervening save.
// link() is a no-replace publish on both Linux and macOS. A competing creator
// wins. Never delete the displaced inode: an editor may still hold it open.
function take(dest, held, expected) {
  check(dest, expected);
  // Reserve the public history name without replacement. Capture the
  // actual occupant in a fresh private directory too, since it may have
  // changed between the exclusive link and the move.
  fs.linkSync(dest, held);
  check(held, expected);
  finishTake(dest, held, expected, null);
}

// The rest of take() after the history name is reserved. Recovery resumes
// here when a stop left the occupant in place: with no receipt yet, or with
// a receipt whose capture is still empty (dir).
function finishTake(dest, held, expected, dir) {
  let capture = dir && path.join(path.dirname(held), dir);
  if (!capture) {
    capture = fs.mkdtempSync(path.join(path.dirname(held), 'move-'));
    record(held + '.move', JSON.stringify({ dir: path.basename(capture),
      id: identity(fs.lstatSync(capture, { bigint: true })) }));
  }
  const moved = path.join(capture, path.basename(held));
  check(dest, expected);
  fs.renameSync(dest, moved);
  try { check(moved, expected); check(held, expected); }
  catch (error) {
    if (!exists(dest)) fs.linkSync(moved, dest);
    throw error;
  }
}

// Capture state before dependency work or a potentially slow MCP probe.
function captureHelpers(home) {
  const bin = path.join(home, 'bin');
  const dir = fs.lstatSync(bin, { throwIfNoEntry: false, bigint: true });
  if (dir && !dir.isDirectory()) conflict();
  const files = Object.keys(stock).map(name => path.join(bin, name));
  const prior = files.map(snapshot);
  const verify = () => {
    const current = fs.lstatSync(bin, { throwIfNoEntry: false, bigint: true });
    if ((current && identity(current)) !== (dir && identity(dir))) conflict();
    files.forEach((file, i) => check(file, prior[i]));
  };
  return { prior, verify };
}

export function observeHelpers(home) {
  return captureHelpers(home).verify;
}

// Keep a single observation across the decision and the protected path.
// Shared alone leaves each missing helper absent. Wire must supply both.
export function inspectHelpers(home, wire) {
  const { prior, verify } = captureHelpers(home);
  const current = prior.every((file, i) => file ? file.content === guarded[names[i]] : !wire);
  if (!current) return { observed: verify };
  const sources = names.map(name => snapshot(sourcePath(name)));
  if (!sources.every((file, i) => file?.content === guarded[names[i]]))
    return { observed: verify };
  return { observed: verify, unchanged() {
    names.forEach((name, i) => check(sourcePath(name), sources[i]));
    verify();
  } };
}

export function guardHelpers(home, work, undo, installMissing = false, observed = observeHelpers(home)) {
  const bin = path.join(home, 'bin');
  const binId = () => {
    const st = fs.lstatSync(bin, { throwIfNoEntry: false, bigint: true });
    if (st && !st.isDirectory()) conflict();
    return st && identity(st);
  };
  const originalBin = binId();
  if (installMissing && !originalBin) conflict();
  const pending = [], checks = [], restore = [], files = {};
  const checkBin = () => { if (binId() !== originalBin) conflict(); };
  for (const [name, previous] of Object.entries(stock)) {
    const dest = path.join(bin, name), before = snapshot(dest);
    files[name] = { before };
    if (!before && !installMissing) {
      checks.push(() => check(dest, null));
      continue;
    }
    const src = sourcePath(name);
    requireMatch(snapshot(src)?.content === guarded[name]);
    if (before?.content === guarded[name]) {
      checks.push(() => check(dest, before));
      continue;
    }
    // The shared stage replaces only the reviewed stock bytes. Wire installs
    // the helpers, as every earlier installer did: a regular file from
    // v0.2.0-v0.2.7 or a local edit is retained in history, then replaced.
    if (before && before.content !== previous && !installMissing) throw new Error('unrecognized installed shared helper');
    const staged = path.join(work, 'new-' + name);
    fs.copyFileSync(src, staged, fs.constants.COPYFILE_EXCL);
    rememberFile(staged);
    const next = snapshot(staged);
    requireMatch(next?.content === guarded[name]);
    files[name].next = next;
    pending.push({ name, dest, before, staged, next });
  }

  observed();
  const verify = () => { checkBin(); for (const checkOne of checks) checkOne(); };
  if (!pending.length) return verify;
  const history = path.join(home, '.shared-helper-history');
  if (!exists(history)) fs.mkdirSync(history, { mode: 0o700 });
  const st = fs.lstatSync(history);
  if (!st.isDirectory() || (st.mode & 0o077) !== 0 || st.uid !== process.getuid()) conflict();
  const archive = fs.mkdtempSync(path.join(history, 'change-'));
  const archiveId = identity(fs.lstatSync(archive, { bigint: true }));
  const checkPaths = () => {
    checkBin();
    if (identity(fs.lstatSync(archive, { bigint: true })) !== archiveId) conflict();
  };
  // Prepare the entire pair before displacing anything. A durable second
  // copy prevents a damaged journal from authorizing a different history.
  for (const { name, staged, next } of pending) {
    const published = path.join(archive, 'published-' + name);
    fs.linkSync(staged, published);
    check(published, next);
  }
  // Bind the recovery destination before displacing either helper. An
  // interrupted first progress write cannot leave an unrecognized directory.
  const resume = fs.mkdtempSync(path.join(archive, 'resumed-'));
  const plan = JSON.stringify({ schema: 2, installMissing, archive: path.basename(archive),
    resume: { dir: path.basename(resume), id: identity(fs.lstatSync(resume, { bigint: true })) },
    roots: roots(home, work, archive), files,
    inventory: ownedInventory(work),
    sources: names.map(name => snapshot(sourcePath(name))) });
  record(path.join(archive, 'plan.json'), plan);
  record(path.join(work, 'helpers.json'), plan);
  checkSpace(work);
  observed();
  // One helper conflict must not prevent restoration of its sibling.
  undo.push(() => {
    let failed = false;
    try { record(path.join(work, 'helpers-aborted')); } catch { failed = true; }
    for (const revert of restore.reverse()) {
      try { revert(); } catch { failed = true; }
    }
    if (failed) conflict();
  });
  for (const { name, dest, before, next } of pending) {
    checkPaths();
    const held = path.join(archive, 'before-' + name);
    // Keep the published inode too, including after an unlink or a late
    // write through a descriptor that predates a concurrent replacement.
    const publishedFile = path.join(archive, 'published-' + name);
    check(publishedFile, next);
    if (before) take(dest, held, before);
    let published = false;
    restore.push(() => {
      checkPaths();
      if (published) take(dest, path.join(archive, 'withdrawn-' + name), next);
      // Never restore on top of an independent creator or an intentional removal.
      if (before && !exists(dest)) {
        verifyCapture(held, before);
        fs.linkSync(held, dest);
      }
    });
    // Missing after this point could mean an intentional deletion.
    record(path.join(archive, 'claim-' + name));
    try { fs.linkSync(publishedFile, dest); }
    catch (error) { if (error.code === 'EEXIST') conflict(); throw error; }
    published = true;
    checks.push(() => {
      checkPaths();
      check(dest, next);
      check(publishedFile, next);
      if (before) check(held, before);
    });
    verify();
  }
  record(path.join(work, 'helpers-complete'));
  return verify;
}

const record = (file, text = '1\n') => {
  try { fs.writeFileSync(file, text, { mode: 0o600, flag: 'wx' }); }
  catch (error) {
    if (writeFailure(error)) rememberPartial(file, text);
    throw error;
  }
  rememberFile(file);
};
const names = Object.keys(stock);
const sourcePath = name => path.join(import.meta.dirname, '../rootfs/bin', name);
function roots(home, work, archive) {
  function dir(p, optional = false, privateDir = false) {
    const st = fs.lstatSync(p, { bigint: true, throwIfNoEntry: false });
    if (!st && optional) return null;
    if (!st?.isDirectory() || (privateDir &&
        (Number(st.uid) !== process.getuid() || (Number(st.mode) & 0o077)))) conflict();
    return identity(st);
  }
  function runtime(folder) {
    const id = dir(folder, true);
    return id && [id, ...['package.json', 'npm-shrinkwrap.json', '.pi-shared-deps.json']
      .map(name => snapshot(path.join(folder, name)))];
  }
  // Never open/close the SQLite file outside SQLite while its lock is held.
  const lock = fs.lstatSync(path.join(work, 'owner.sqlite'), { bigint: true, throwIfNoEntry: false });
  return [dir(home), dir(path.join(home, 'bin')), dir(work), lock ? identity(lock) : null,
    dir(path.dirname(archive), false, true), dir(archive, false, true),
    runtime(path.join(home, 'shared-runtime')), runtime(path.join(home, '.shared-runtime-previous')),
    runtime(path.join(work, 'staged'))];
}

function readRecord(file) {
  const st = fs.lstatSync(file);
  if (!st.isFile() || st.uid !== process.getuid() || st.nlink !== 1 ||
      (st.mode & 0o077) || st.size > 8192) conflict();
  const fd = fs.openSync(file, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK);
  try {
    if (identity(fs.fstatSync(fd)) !== identity(st)) conflict();
    const text = fs.readFileSync(fd, 'utf8');
    const after = fs.lstatSync(file);
    if (identity(after) !== identity(st) || after.ctimeMs !== st.ctimeMs) conflict();
    return text;
  } finally { fs.closeSync(fd); }
}

function parseRecord(text) {
  try { return JSON.parse(text); }
  catch { conflict(); }
}

function verifyCapture(held, expected, empty = false) {
  const receipt = parseRecord(readRecord(held + '.move'));
  if (typeof receipt.dir !== 'string' || !/^move-[a-zA-Z0-9]{6}$/.test(receipt.dir)) conflict();
  const folder = path.join(path.dirname(held), receipt.dir);
  const st = fs.lstatSync(folder, { bigint: true });
  if (!st.isDirectory() || identity(st) !== receipt.id ||
      Number(st.uid) !== process.getuid() || (Number(st.mode) & 0o077)) conflict();
  if (fs.readdirSync(folder).length !== (empty ? 0 : 1)) changed();
  if (!empty) check(path.join(folder, path.basename(held)), expected);
  check(held, expected);
  return receipt.dir;
}

// An empty private capture directory that no receipt names: a stop between
// creating it and recording its receipt. It holds nothing to preserve.
function strayCapture(archive, name) {
  if (!/^move-[a-zA-Z0-9]{6}$/.test(name)) return false;
  const st = fs.lstatSync(path.join(archive, name), { bigint: true });
  return st.isDirectory() && Number(st.uid) === process.getuid() && !(Number(st.mode) & 0o077) &&
    !fs.readdirSync(path.join(archive, name)).length;
}

// For shared-recover, after a stop before the helper journal (helpers.json)
// was written: no helper has moved yet. An archive bound to this marker that
// already shows a moved helper means the journal is missing, not unwritten.
export function checkUnjournaled(home, work) {
  const id = identity(fs.lstatSync(work, { bigint: true }));
  const history = path.join(home, '.shared-helper-history');
  if (!exists(history)) return;
  for (const name of fs.readdirSync(history)) {
    const plan = path.join(history, name, 'plan.json');
    if (!/^change-[a-zA-Z0-9]{6}$/.test(name) || !exists(plan)) continue;
    // An empty plan: a stop while it was being written. Its marker is not
    // known, but no helper can have moved through that archive either.
    const text = readRecord(plan);
    if (text !== '' && parseRecord(text).roots?.[2] !== id) continue;
    for (const entry of fs.readdirSync(path.join(history, name)))
      if (entry !== 'plan.json' && !/^(published-.*|resumed-[a-zA-Z0-9]{6})$/.test(entry)) conflict();
  }
}

// For shared-recover, after a stop between the last helper publication and
// the archive of the marker: every helper must be exactly as journaled.
export function checkJournaledResult(home, work) {
  const journal = path.join(work, 'helpers.json');
  const text = readRecord(journal), plan = parseRecord(text);
  if (plan.schema !== 2 || typeof plan.archive !== 'string' || !/^change-[a-zA-Z0-9]{6}$/.test(plan.archive))
    conflict();
  const archive = path.join(home, '.shared-helper-history', plan.archive);
  // helpers-complete is written after the last publication; empty means a
  // stop while it was being written, with every helper already published.
  if (readRecord(path.join(archive, 'plan.json')) !== text ||
      !['1\n', ''].includes(readRecord(path.join(work, 'helpers-complete'))) ||
      JSON.stringify(roots(home, work, archive)) !== JSON.stringify(plan.roots)) conflict();
  for (const name of names) {
    const { before, next } = plan.files[name] ?? conflict();
    check(path.join(home, 'bin', name), next ?? before);
    if (next) check(path.join(archive, 'published-' + name), next);
  }
}

// Exclusively owned by shared-recover. Only continue the helper transaction,
// never promote a staged runtime or replay provider configuration.
export function recoverHelpers(home, work, verifyRuntime) {
  const journal = path.join(work, 'helpers.json');
  const text = readRecord(journal), plan = parseRecord(text);
  if (plan.schema !== 2 || typeof plan.archive !== 'string' || !/^change-[a-zA-Z0-9]{6}$/.test(plan.archive))
    conflict();
  const archive = path.join(home, '.shared-helper-history', plan.archive);
  const entries = names.map(name => ({
    name, before: plan.files[name].before, next: plan.files[name].next, dest: path.join(home, 'bin', name),
    held: path.join(archive, 'before-' + name), prepared: path.join(archive, 'published-' + name),
    claim: path.join(archive, 'claim-' + name),
  }));
  const started = path.join(archive, 'recovering');
  let start = exists(started) ? parseRecord(readRecord(started)) : null;
  const target = plan.resume;
  if (!target || typeof target.dir !== 'string' || !/^resumed-[a-zA-Z0-9]{6}$/.test(target.dir)) conflict();
  const retiring = path.join(archive, target.dir);
  function verify(inFlight) {
    const expectedNames = new Set(['plan.json', target.dir]);
    const st = fs.lstatSync(retiring, { bigint: true });
    if (!st.isDirectory() || identity(st) !== target.id || Number(st.uid) !== process.getuid() ||
        (Number(st.mode) & 0o077)) conflict();
    if (start) {
      if (readRecord(started) !== JSON.stringify(start)) conflict();
      expectedNames.add('recovering');
    }
    if (inventory(work, ['helpers.json']) !== plan.inventory) changed();
    if (JSON.stringify(roots(home, work, archive)) !== JSON.stringify(plan.roots) ||
        readRecord(journal) !== text || readRecord(path.join(archive, 'plan.json')) !== text ||
        ['before.json', 'outgoing', 'retired', 'helpers-aborted', 'helpers-complete'].some(n => exists(path.join(work, n))) ||
        ['.shared-runtime-old', '.shared-runtime-new'].some(n => exists(path.join(home, n)))) conflict();
    let pending = false, gap = false, done = 0, partial = null;
    for (const { name, before, next, dest, held, prepared, claim } of entries) {
      const source = plan.sources[names.indexOf(name)];
      if (source?.content !== guarded[name] || exists(path.join(archive, 'withdrawn-' + name))) conflict();
      check(sourcePath(name), source);
      // A stop inside take() before its rename: the journaled occupant is
      // still in place and also reachable through the reserved history name.
      let started = null;
      if (exists(held)) {
        if (!before) conflict();
        expectedNames.add(path.basename(held));
        if (snapshot(dest)?.id === before.id) {
          check(dest, before);
          check(held, before);
          started = { dir: null };
          if (exists(held + '.move')) {
            expectedNames.add(path.basename(held) + '.move');
            started.dir = verifyCapture(held, before, true);
            expectedNames.add(started.dir);
          }
        } else {
          expectedNames.add(path.basename(held) + '.move');
          expectedNames.add(verifyCapture(held, before));
        }
      } else if (exists(held + '.move')) conflict();
      if (!next) {
        if (before !== null && before.content !== guarded[name]) conflict();
        check(dest, before);
        if (exists(held) || exists(prepared) || exists(claim)) conflict();
        continue;
      }
      if (next.content !== guarded[name] ||
          (before !== null && before.content !== stock[name] && plan.installMissing !== true)) conflict();
      expectedNames.add(path.basename(prepared));
      if (exists(claim)) expectedNames.add(path.basename(claim));
      check(prepared, next);
      check(path.join(work, 'new-' + name), next);
      if (claim === inFlight && readRecord(claim) !== '1\n') conflict();
      if (claim !== inFlight && exists(claim)) {
        if (pending || started || readRecord(claim) !== '1\n') conflict();
        check(held, before);
        check(dest, next); // Never revive a deletion after publication.
        done++;
      } else if (started) {
        if (pending) conflict();
        pending = true;
        partial = started;
      } else if (exists(held)) {
        if (pending || !before) conflict();
        check(held, before);
        check(dest, null);
        pending = gap = true;
      } else {
        check(dest, before);
        pending = true;
      }
    }
    const listed = fs.readdirSync(archive);
    for (const n of listed) if (!expectedNames.has(n) && strayCapture(archive, n)) expectedNames.add(n);
    if (listed.length !== expectedNames.size || listed.some(n => !expectedNames.has(n))) changed();
    if (fs.readdirSync(retiring).length) changed();
    return { done, gap, partial };
  }

  const changes = entries.filter(entry => entry.next);
  // Verify the original runtime identities and contents on every entry,
  // even when the process died during an earlier recovery attempt.
  const first = verify();
  verifyRuntime();
  const state = verify();
  if (state.done !== first.done || state.gap !== first.gap || !state.partial !== !first.partial) conflict();
  // An installer stopped between two steps: with a helper moved out (gap),
  // or with every helper exactly as journaled, published or not (no gap).
  // Record which, so a later attempt can tell a restored original apart.
  if (!start && state.done < changes.length) {
    start = { archive: plan.archive, index: state.done };
    if (!state.gap) start.gap = false;
    record(started, JSON.stringify(start));
  }
  if (start && (start.archive !== plan.archive || !Number.isInteger(start.index) ||
      start.index < 0 || start.index >= changes.length || state.done < start.index ||
      (state.done === start.index && !state.gap && start.gap !== false))) conflict();
  for (let i = state.done; i < changes.length; i++) {
    const { dest, held, before, prepared, claim } = changes[i];
    checkSpace(work);
    const current = verify();
    if (current.done !== i) conflict();
    if (!current.gap && before) {
      if (current.partial) finishTake(dest, held, before, current.partial.dir);
      else take(dest, held, before);
    }
    const ready = verify();
    if (ready.done !== i || ready.gap !== !!before) conflict();
    record(claim);
    const committed = verify(claim);
    if (committed.done !== i || committed.gap !== ready.gap) conflict();
    fs.linkSync(prepared, dest); // EEXIST preserves an independent creator.
    if (verify().done !== i + 1) conflict();
  }
  verifyRuntime();
  retainUpdate(work, retiring, () => {
    if (!changes.length || verify().done !== changes.length) conflict();
  });
}
