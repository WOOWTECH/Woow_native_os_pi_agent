// A process that dies, for tests/upgrade-rehearsal.sh (scenario R1): loaded with NODE_OPTIONS=--import=<this file> into the
// plugin's own command (pi-omnigent), and nowhere else. It counts the changes that the process makes to the file system below
// REHEARSAL_CRASH_ROOT and, when REHEARSAL_CRASH_AT=N is a positive number, sends the process SIGKILL just before change number N:
// a process that dies there leaves exactly what the N-1 changes before it made, and no `finally` or `catch` of the plugin runs
// afterwards. REHEARSAL_CRASH_AT=0 only counts. Dying just before change N is dying just after change N-1, so one run for each
// N from 1 to the count covers every boundary between two changes, among them the temporary file that an atomic write leaves
// behind when the process dies before the rename.
//
// REHEARSAL_CRASH_LOG gets one line per change, written as it is made ("<pid> <n> <call> <path below the root>", n counting the changes
// of that process); the last line of a killed run is the change that did not happen. What is counted is what the plugin's own helper (tests/helpers/crash-fs.mjs of
// its repository, which does the same on fakes inside one process) counts: mkdir, rename, unlink, rm, rmdir, symlink, link, copy,
// truncate, chmod, utimes, write (to a path, or to a descriptor that was opened below the root for writing) and an open for
// writing. Reads, and what other programs do (uv, the Python adapter, the guard), are not counted. Only paths below the root
// count, so the process's own output and logs are left alone.
import fs from 'node:fs';
import path from 'node:path';
import { syncBuiltinESMExports } from 'node:module';

const root = process.env.REHEARSAL_CRASH_ROOT ? path.resolve(process.env.REHEARSAL_CRASH_ROOT) : '';
const at = Number.parseInt(process.env.REHEARSAL_CRASH_AT ?? '', 10);
const logFile = process.env.REHEARSAL_CRASH_LOG ?? '';

if (root && Number.isInteger(at) && at >= 0 && logFile) {
  const { openSync, writeSync, closeSync, constants } = fs;
  const log = openSync(logFile, 'a', 0o600);          // opened (and used) before anything is patched: the log counts nothing
  const written = new Set();                          // descriptors opened below the root for writing
  let count = 0;

  const SYNC = ['mkdirSync', 'writeFileSync', 'appendFileSync', 'renameSync', 'unlinkSync', 'rmSync', 'rmdirSync', 'symlinkSync', 'linkSync',
    'copyFileSync', 'truncateSync', 'chmodSync', 'utimesSync'];
  const PROMISES = ['mkdir', 'writeFile', 'appendFile', 'rename', 'unlink', 'rm', 'rmdir', 'symlink', 'link', 'copyFile', 'truncate', 'chmod', 'utimes'];
  const TWO_PATHS = new Set(['renameSync', 'symlinkSync', 'linkSync', 'copyFileSync', 'rename', 'symlink', 'link', 'copyFile']);

  const inside = value => {
    if (!(typeof value === 'string' || value instanceof URL || Buffer.isBuffer(value))) return false;
    const target = path.resolve(String(value instanceof URL ? value.pathname : value));
    return target === root || target.startsWith(root + path.sep);
  };
  const opensForWriting = flags => (typeof flags === 'number'
    ? (flags & (constants.O_WRONLY | constants.O_RDWR | constants.O_CREAT | constants.O_APPEND)) !== 0
    : /[wa+]/.test(String(flags ?? 'r')));
  const counts = (name, args) => {
    if (name === 'openSync') return opensForWriting(args[1]) && inside(args[0]);
    if (typeof args[0] === 'number') return written.has(args[0]) && (name === 'writeFileSync' || name === 'appendFileSync' || name === 'writeSync');
    return inside(args[0]) || (TWO_PATHS.has(name) && inside(args[1]));
  };
  const relative = value => {
    const text = typeof value === 'string' ? value : Buffer.isBuffer(value) ? value.toString() : value instanceof URL ? value.pathname : null;
    return text === null ? typeof value : (path.relative(root, path.resolve(text)) || '.');
  };
  const tick = (name, args) => {
    count += 1;
    writeSync(log, `${process.pid} ${count} ${name} ${relative(args[0])}${TWO_PATHS.has(name) && typeof args[1] === 'string' ? ` -> ${relative(args[1])}` : ''}\n`);
    if (at > 0 && count >= at) process.kill(process.pid, 'SIGKILL');
  };

  for (const name of [...SYNC, 'writeSync']) {
    const original = fs[name];
    if (typeof original !== 'function') continue;
    fs[name] = function (...args) { if (counts(name, args)) tick(name, args); return original.apply(this, args); };
  }
  const originalOpen = fs.openSync;
  fs.openSync = function (...args) {
    const counted = counts('openSync', args);
    if (counted) tick('openSync', args);
    const descriptor = originalOpen.apply(this, args);
    if (counted) written.add(descriptor);
    return descriptor;
  };
  const originalClose = fs.closeSync;
  fs.closeSync = function (descriptor, ...rest) { written.delete(descriptor); return originalClose.call(this, descriptor, ...rest); };
  for (const name of PROMISES) {
    const original = fs.promises[name];
    if (typeof original !== 'function') continue;
    fs.promises[name] = async function (...args) { if (counts(name, args)) tick(name, args); return original.apply(this, args); };
  }
  syncBuiltinESMExports();       // a module that imports { renameSync } from 'node:fs' gets the counting one, too
  process.on('exit', () => { try { writeSync(log, `${process.pid} end ${count}\n`); closeSync(log); } catch { /* the log is gone with the world */ } });
}
