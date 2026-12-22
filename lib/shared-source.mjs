// The installer checkout is the trust root. Cache metadata can only corroborate it.
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';

const catalog = JSON.parse(fs.readFileSync(new URL('./shared-releases.json', import.meta.url)));
const name = '@woowtech/pi-agent-shared-runtime';
const stable = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
const hash = /^[a-f0-9]{64}$/;
const sha = data => createHash('sha256').update(data).digest('hex');
const platform = process.platform + '-' + process.arch;
export const exists = file => !!fs.lstatSync(file, { throwIfNoEntry: false });
export function requireMatch(ok) {
  if (!ok) throw new Error('shared runtime source mismatch');
}
function read(file) {
  requireMatch(fs.lstatSync(file).isFile());
  return fs.readFileSync(file);
}
export const json = file => JSON.parse(read(file));

function pin(version, releaseOnly = false) {
  requireMatch(catalog.schema === 1 && typeof version === 'string' && stable.test(version));
  const rows = [...catalog.releases, ...catalog.candidates];
  const matches = rows.filter(row => row.version === version);
  if (releaseOnly && !catalog.releases.some(row => row.version === version))
    throw new Error('no reviewed official shared runtime release for requested version');
  requireMatch(matches.length === 1);
  const row = matches[0], released = catalog.releases.includes(row);
  requireMatch(hash.test(row.sha256) && hash.test(row.treeSha256) && /^[a-f0-9]{40}$/.test(row.sourceCommit));
  requireMatch(rows.every(other => other === row || (other.sha256 !== row.sha256 && other.treeSha256 !== row.treeSha256)));
  const deps = (released ? row.dependencies : catalog.candidateDependencies)?.[platform];
  requireMatch(deps === undefined || hash.test(deps));
  return { ...row, released, deps, file: 'woowtech-pi-agent-shared-runtime-' + version + '.tgz' };
}

// A version listed in the checkout's catalog. Anything else (the bundled
// Antigravity candidate) is not an official-channel runtime.
export const catalogVersion = version =>
  [...catalog.releases, ...catalog.candidates].some(row => row.version === version);

// The reviewed release row alone, for read-only verification of an installed
// runtime when no archive is needed.
export const releaseRow = version => pin(version, true);

export function input(root, mode, version, [bundled, digest, url], cache) {
  const row = pin(version, mode === 'release');
  const dir = path.join(root, 'candidate-packages');
  if (mode === 'bundled') {
    requireMatch(version === bundled && digest === row.sha256 && url === 'file://' + path.join(dir, row.file));
  } else {
    requireMatch(mode === 'release' && cache && path.isAbsolute(cache));
  }
  const manifest = json(path.join(mode === 'release' ? cache : dir, 'manifest.json'));
  requireMatch(manifest.schema === 1 && Array.isArray(manifest.artifacts));
  const found = manifest.artifacts.filter(r => r.file === row.file);
  requireMatch(found.length === 1);
  const [item] = found;
  requireMatch(item.sha256 === row.sha256 && item.sourceCommit === row.sourceCommit &&
    (item.name === undefined || item.name === name) && (item.version === undefined || item.version === version));
  if (row.released) {
    requireMatch(item.status === 'verified GitHub release asset' &&
      item.releaseURL === 'https://github.com/WOOWTECH/pi-agent-shared-runtime/releases/download/v' + version + '/' + row.file &&
      (item.published === undefined || item.published === true));
  } else {
    requireMatch(item.status === 'unpublished candidate; not a registry/release asset' &&
      item.releaseURL === undefined && (item.published === undefined || item.published === false));
  }
  const cached = cache && [row.file, 'shared-runtime.tgz'].map(f => path.join(cache, f)).find(exists);
  const file = cached || path.join(dir, row.file);
  requireMatch(mode !== 'release' || cached === path.join(cache, row.file));
  const bytes = read(file);
  requireMatch(sha(bytes) === row.sha256);
  return { row, bytes };
}

// Bind all shipped bytes, including the loader and shrinkwrap. Two real versions
// have the same bridge script. Validate the dependency tree separately.
export function fingerprint(dir, source = false, excludePeer = false) {
  const files = [];
  function visit(folder, prefix) {
    for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
      const key = prefix + entry.name, target = path.join(folder, entry.name);
      if (excludePeer && key === '@earendil-works/pi-coding-agent') continue;
      if (source && key === '.pi-shared-deps.json') { requireMatch(entry.isFile()); continue; }
      if (source && key === 'node_modules') { requireMatch(entry.isDirectory()); continue; }
      if (entry.isDirectory()) visit(target, key + '/');
      else if (!source && entry.isSymbolicLink()) files.push([key, 'link:' + fs.readlinkSync(target)]);
      else files.push([key, sha(read(target))]);
    }
  }
  visit(dir, '');
  files.sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
  return sha(JSON.stringify(files));
}

export function identify(dir, expected) {
  requireMatch(fs.lstatSync(dir).isDirectory());
  const pkg = json(path.join(dir, 'package.json'));
  const row = pin(pkg.version);
  requireMatch(pkg.name === name && (!expected || expected.sha256 === row.sha256));
  requireMatch(fingerprint(dir, true) === row.treeSha256);
  const lock = json(path.join(dir, 'npm-shrinkwrap.json'));
  for (const meta of [lock, lock.packages['']])
    requireMatch(meta.name === name && meta.version === row.version);
  return row;
}
