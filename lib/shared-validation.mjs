// The SDK needs file-backed settings and creates temporary locking directories.
// Give it a dedicated, fixed-size synthetic HOME, separate from all providers,
// program slots, receipts and history. Never repair or remove an existing one.
import fs from 'node:fs';
import path from 'node:path';
import { changed } from './shared-inventory.mjs';

const stat = file => fs.lstatSync(file, { bigint: true, throwIfNoEntry: false });
const identity = st => st && [st.dev, st.ino, st.mode, st.uid].join('/');
export const validationPath = home => path.join(home, '.shared-runtime-validation');
const inputs = live => ({
  'settings.json': JSON.stringify({ packages: [live] }),
  'mcp.json': '{"mcpServers":{}}',
  'auth.json': '{}',
  'models-store.json': '{}',
});

export function prepareValidation(home, live) {
  const dir = validationPath(home);
  if (stat(dir)) return;
  // Only a mutating transaction holding the existing owner lock may seed it.
  fs.mkdirSync(dir, { mode: 0o700 });
  const root = stat(dir), data = path.join(dir, 'data');
  if (!root?.isDirectory()) changed();
  fs.mkdirSync(data, { mode: 0o700 });
  const created = stat(data);
  if (!created?.isDirectory()) changed();
  for (const [name, text] of Object.entries(inputs(live))) {
    if (identity(stat(dir)) !== identity(root) || identity(stat(data)) !== identity(created)) changed();
    fs.writeFileSync(path.join(data, name), text, { flag: 'wx', mode: 0o600 });
  }
  validationStamp(dir, live);
}

export function validationStamp(dir, live) {
  const entries = [];
  const owned = st => st && st.uid === BigInt(process.getuid()) && !(st.mode & 0o077n);
  function directory(folder, names) {
    const st = stat(folder);
    if (!owned(st) || !st.isDirectory() ||
        JSON.stringify(fs.readdirSync(folder).sort()) !== JSON.stringify(names.sort())) changed();
    entries.push(identity(st));
  }
  const data = path.join(dir, 'data'), expected = inputs(live);
  directory(dir, ['data']);
  directory(data, Object.keys(expected));
  for (const [name, text] of Object.entries(expected)) {
    const file = path.join(data, name), st = stat(file);
    if (!owned(st) || !st.isFile() || st.nlink !== 1n || st.size !== BigInt(Buffer.byteLength(text))) changed();
    const fd = fs.openSync(file, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK);
    try {
      const opened = fs.fstatSync(fd, { bigint: true });
      if (identity(opened) !== identity(st) || opened.ctimeNs !== st.ctimeNs ||
          fs.readFileSync(fd, 'utf8') !== text) changed();
      const after = stat(file);
      if (identity(after) !== identity(st) || after.ctimeNs !== st.ctimeNs) changed();
      entries.push(identity(st), String(st.ctimeNs));
    } finally { fs.closeSync(fd); }
  }
  return JSON.stringify(entries);
}
