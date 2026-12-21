// A recovery journal records a fixed-size digest rather than names or file
// contents. Never open the SQLite owner file outside the locking connection.
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';

export function changed() {
  const error = new Error('shared update inventory changed, preserve the journal and history');
  error.code = 'SHARED_INVENTORY_CHANGED';
  throw error;
}

export function inventory(root, omit = [], structureOnly = false) {
  const digest = createHash('sha256');
  const stat = p => fs.lstatSync(p, { bigint: true });
  const add = (...fields) => digest.update(JSON.stringify(fields) + '\n');
  function visit(dir, prefix, depth) {
    const before = stat(dir);
    if (!before.isDirectory()) changed();
    add(prefix, 'dir', String(before.dev), String(before.ino), Number(before.mode));
    const entries = fs.readdirSync(dir, { encoding: 'buffer' }).sort(Buffer.compare);
    for (const raw of entries) {
      const name = raw.toString('utf8');
      if (!Buffer.from(name).equals(raw)) changed();
      if (!depth && omit.includes(name)) continue;
      const file = path.join(dir, name), key = prefix + name;
      const st = stat(file);
      if (st.isDirectory()) {
        visit(file, key + '/', depth + 1);
        continue;
      }
      if (!st.isFile() && !st.isSymbolicLink()) changed();
      // The pinned runtime verifier checks contents separately. Restoring
      // known bytes there may legitimately change a file's modification time.
      const managed = key.startsWith('staged/') || key === 'owner.sqlite';
      const target = st.isSymbolicLink() ? fs.readlinkSync(file, { encoding: 'buffer' }).toString('hex') : null;
      add(key, String(st.dev), String(st.ino), Number(st.mode), structureOnly ? null : String(st.size),
        managed || structureOnly ? null : String(st.mtimeNs), target);
    }
    const after = stat(dir);
    if (!after.isDirectory() || before.dev !== after.dev || before.ino !== after.ino ||
        before.ctimeNs !== after.ctimeNs) changed();
  }
  try { visit(root, '', 0); } catch { changed(); }
  return digest.digest('hex');
}

// A probe may only create its own SDK state. Refuse to adopt a foreign file
// as the baseline just because it arrived before the journal was written.
const owned = new Map();
function fileStamp(file) {
  const st = fs.lstatSync(file, { bigint: true });
  if (!st.isFile()) changed();
  return [st.dev, st.ino, st.mode, st.size, st.mtimeNs].join('/');
}

export function rememberFile(file) {
  owned.set(file, { stamp: fileStamp, expected: fileStamp(file) });
}

// Permit an incomplete exclusive write only for archiving on failure.
// An unrelated or inconsistent file must block cleanup.
export function rememberPartial(file, text) {
  const st = fs.lstatSync(file, { throwIfNoEntry: false });
  if (!st) return;
  const bytes = Buffer.from(text);
  if (!st.isFile() || st.nlink !== 1 || st.uid !== process.getuid() || (st.mode & 0o077) ||
      st.size > bytes.length || !fs.readFileSync(file).equals(bytes.subarray(0, st.size))) changed();
  rememberFile(file);
}

// A failed probe may have damaged the staged program bytes. Only its
// original paths and inodes may be archived on rollback. For the retiring
// previous version, check file sizes and modification times as well.
export function rememberProgram(dir, { staged = false } = {}) {
  const stamp = staged ? p => inventory(p, [], true) : inventory;
  owned.set(dir, { stamp, expected: stamp(dir) });
}

export function trackMove(from, to) {
  if (!owned.has(from)) return;
  owned.set(to, owned.get(from));
  owned.delete(from);
}

export function rememberProbe(dir) {
  const expected = inventory(dir);
  const data = path.join(dir, 'data');
  const allowed = ['settings.json', 'mcp.json', 'auth.json', 'models-store.json'];
  if (fs.readdirSync(dir).length !== 1 || !fs.lstatSync(data).isDirectory()) changed();
  for (const name of fs.readdirSync(data)) {
    if (!allowed.includes(name) || !fs.lstatSync(path.join(data, name)).isFile()) changed();
  }
  owned.set(dir, { stamp: inventory, expected });
}

// Only entries registered by the current installer are allowed to become
// the baseline. A new top-level directory is never automatically trusted.
export function checkOwned(root) {
  const expected = [...owned.keys()].filter(file => path.dirname(file) === root);
  const names = fs.readdirSync(root);
  if (names.length !== expected.length) changed();
  for (const name of names) {
    const file = path.join(root, name);
    const record = owned.get(file);
    if (!record || record.stamp(file) !== record.expected) changed();
  }
}

// Recheck the installer-owned entries after taking the snapshot. A foreign
// entry arriving after the first list must never authorize its own recovery.
export function ownedInventory(root) {
  checkOwned(root);
  const snapshot = inventory(root);
  checkOwned(root);
  if (inventory(root) !== snapshot) changed();
  return snapshot;
}

// Retire the entire marker under the same exclusive lock. Do not recursively
// unlink a recovered tree. Check both sides of rename to detect late writes
// through a still-open directory or between the final check and the syscall.
export function retainUpdate(work, saved, verify) {
  const target = path.join(saved, 'update');
  const expected = inventory(work);
  verify();
  if (fs.lstatSync(target, { throwIfNoEntry: false })) changed();
  fs.renameSync(work, target);
  try {
    if (inventory(target) !== expected) changed();
  } catch {
    if (!fs.lstatSync(work, { throwIfNoEntry: false })) fs.renameSync(target, work);
    changed();
  }
}
