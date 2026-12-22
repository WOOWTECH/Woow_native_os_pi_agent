import fs from 'node:fs';
import path from 'node:path';
import { rememberFile, rememberPartial, changed } from './shared-inventory.mjs';

// The old versions are already on this volume. A rename saves their inodes,
// so never count them as free space or budget a second copy. Keep room for
// both load checks, SQLite, the helper receipts and directory metadata.
const MiB = 1024n * 1024n;
const entries = 64n;
export function checkSpace(dir, initialBytes = 0n) {
  let info;
  try { info = fs.statfsSync(dir, { bigint: true }); }
  catch (cause) { throw new Error('SHARED_SPACE_UNAVAILABLE ' + (cause.code || 'statfs'), { cause }); }
  const { bsize, bavail, files, ffree } = info;
  if (![bsize, bavail, files, ffree].every(v => typeof v === 'bigint' && v >= 0n) || !bsize)
    throw new Error('SHARED_SPACE_UNAVAILABLE');
  const required = initialBytes + 2n * MiB + entries * bsize;
  // Some filesystems allocate inodes dynamically and report no fixed limit.
  if (bavail * bsize < required || (files > 0n && ffree < entries))
    throw new Error('SHARED_SPACE_LOW available=' + bavail * bsize + ' required=' + required + ' freeInodes=' + ffree);
  return { available: String(bavail * bsize), required: String(required), freeInodes: String(ffree) };
}

export function checkInitialSpace(home, archive) {
  // A pinned gzip trailer gives a lower bound, not the installed dependency
  // footprint. Recheck the real volume after extraction and provisioning.
  const payload = archive ? BigInt(archive.readUInt32LE(archive.length - 4)) : 0n;
  checkSpace(home, payload);
}

// Do not truncate a reservation after checking it. An editor can append
// through another descriptor between the check and truncation. Verify a
// small real write, then continue to enforce headroom on the volume.
export function recordSpace(work) {
  const file = path.join(work, 'rollback-space');
  const bytes = Buffer.from(JSON.stringify({ schema: 1, ...checkSpace(work) }));
  const fd = fs.openSync(file, 'wx+', 0o600);
  try {
    try {
      if (fs.writeSync(fd, bytes) !== bytes.length) throw new Error('SHARED_SPACE_SHORT_WRITE');
      fs.fsyncSync(fd);
    } catch (error) {
      if (writeFailure(error) || error.message === 'SHARED_SPACE_SHORT_WRITE') rememberPartial(file, bytes);
      throw error;
    }
    const made = fs.fstatSync(fd), named = fs.lstatSync(file, { throwIfNoEntry: false });
    const actual = Buffer.alloc(bytes.length);
    if (!named || made.dev !== named.dev || made.ino !== named.ino || made.nlink !== 1 ||
        made.size !== bytes.length || fs.readSync(fd, actual, 0, bytes.length, 0) !== bytes.length ||
        !bytes.equals(actual)) changed();
    rememberFile(file);
  } finally { fs.closeSync(fd); }
}

export const writeFailure = error => ['ENOSPC', 'EDQUOT', 'EIO', 'EFBIG'].includes(error.code) ||
  (error.code === 'ERR_SQLITE_ERROR' && error.errcode === 13);
