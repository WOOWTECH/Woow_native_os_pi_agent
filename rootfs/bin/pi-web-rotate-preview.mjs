#!/usr/bin/env node
/**
 * Give Pi Web fresh preview-mode secrets before every start.
 *
 *   node pi-web-rotate-preview.mjs <pi-web package root>
 *
 * Exit 0 and one line on stdout when both files below carry new secrets; exit 1 and one
 * line on stderr (`pi-web-rotate-preview: <reason> (<ERRCODE>)`) when they could not be
 * rotated. pi-web-start.sh refuses to start the server in that case.
 *
 * WHY THIS EXISTS
 *
 * Next.js treats a request that carries `x-prerender-revalidate: <previewModeId>` as an
 * on-demand revalidation and skips ALL middleware for it. In Pi Web that middleware is
 * proxy.ts: the password gate and the Host/Origin/Fetch-Metadata checks. The id is baked
 * into the build, so it sits in plain text in every published Pi Web tree, ours included.
 * Anyone who has read the tree can send the header and walk past the gate (measured on the
 * v0.2.17 piweb-0.10.0-linux-x64 asset: HTTP 200 on /api/home with a password set, and with
 * an untrusted Host in password-less mode).
 *
 * Next reads the secrets from two places, depending on its version:
 *   - Next 16.3:  <package>/.next/prerender-manifest.json  -> "preview"
 *   - Next >= 16.4: <package>/.next/server/preview-props.json (top level), read once when the
 *     server is constructed. Pi Web 0.10.0 shipped Next 16.4.6 and had no rotation code of its
 *     own. A rotation that only rewrote the manifest would leave the id Next 16.4 really reads
 *     exactly as it was published.
 *   - Pi Web 0.25.0 (Next 16.5.1, bundled since native 0.2.25) rotates both files itself:
 *     bin/rotate-preview-secrets.js, run by bin/pi-web.js before it starts Next (upstream
 *     0f36ef55), fail closed. This helper stays for that release as a second, independent guard:
 *     pi-web-start.sh runs it first, then Pi Web's own rotation replaces the values once more.
 *     The two accept each other's files (upstream writes compact JSON, this helper keeps the
 *     style it finds; both write 0600), so neither blocks the other; tests/pi-web-preview-live.mjs
 *     section D runs them one after the other on a real tree.
 * Both files are rewritten here, with the SAME new values. The artifact is a pinned,
 * hash-bound build, so it is not changed: the installer's own launcher runs this before the
 * server starts, on every start.
 *
 * WHAT IT GUARANTEES
 *
 *   - Fresh values from crypto.randomBytes: id 16 bytes, signing key 32 bytes, encryption
 *     key 32 bytes, hex (the lengths Next generates at build time).
 *   - Everything else in both files is kept (other keys, key order, indentation style).
 *   - Nothing is written until BOTH files have been read and validated, and every new file
 *     has been staged next to its target; a failure up to that point changes nothing.
 *   - Each new file is written to a temp file in the target's own directory, created
 *     owner-only (0600, whatever the umask or the old file's mode), and renamed into place,
 *     so a concurrent reader never sees half a file. A symlink is followed (realpath) and
 *     the temp file is made beside its target, never beside the link.
 *   - A missing server/preview-props.json is fine (Next 16.3 layout). A missing, unreadable,
 *     malformed or wrongly shaped prerender-manifest.json is a failure, and so is a
 *     server/preview-props.json that exists but is dangling, unreadable, malformed,
 *     wrongly shaped or cannot be replaced: a file Next reads for the id must never be left
 *     with the published one.
 *   - It never prints, logs or returns a secret value. Failure lines carry a fixed phrase and
 *     an allow-listed errno-style token, never a path, an error message or file content
 *     (a JSON.parse message quotes the text it choked on, and that text can hold the very
 *     secrets this file exists to replace).
 *
 * A second launcher started while a server is running rewrites the files again; the running
 * server keeps the values it read at its own start.
 *
 * See docs/OPERATIONS-GOTCHAS.md section 23.
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const PREFIX = 'pi-web-rotate-preview';
const SECRET_KEYS = ['previewModeId', 'previewModeSigningKey', 'previewModeEncryptionKey'];

// The two files that carry the secrets, below <package>/.next.
const MANIFEST = { label: 'prerender-manifest.json', parts: ['prerender-manifest.json'], required: true };
const PROPS = { label: 'server/preview-props.json', parts: ['server', 'preview-props.json'], required: false };

// The only error codes that may reach a log. They come from the kernel via libuv, never from
// file content; anything else is reported as EUNKNOWN.
const ERRNO_ALLOWLIST = new Set([
  'EACCES', 'EAGAIN', 'EBADF', 'EBUSY', 'EDQUOT', 'EEXIST', 'EFBIG', 'EINTR', 'EINVAL', 'EIO',
  'EISDIR', 'ELOOP', 'EMFILE', 'EMLINK', 'ENAMETOOLONG', 'ENFILE', 'ENODEV', 'ENOENT', 'ENOMEM',
  'ENOSPC', 'ENOTDIR', 'ENOTEMPTY', 'ENOTSUP', 'ENXIO', 'EOPNOTSUPP', 'EOVERFLOW', 'EPERM',
  'EROFS', 'ESTALE', 'ETXTBSY', 'EXDEV',
]);
const safeCode = (error) => (error && typeof error.code === 'string' && ERRNO_ALLOWLIST.has(error.code) ? error.code : 'EUNKNOWN');
const failure = (reason, file, code) => ({ ok: false, reason, file: file ? file.label : null, code });

const isObject = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);

function freshPreviewSecrets() {
  return {
    previewModeId: crypto.randomBytes(16).toString('hex'),
    previewModeSigningKey: crypto.randomBytes(32).toString('hex'),
    previewModeEncryptionKey: crypto.randomBytes(32).toString('hex'),
  };
}

/** Read, parse and validate one file. { ok: true, present: false } for an optional file that is absent. */
function inspect(nextDir, target) {
  const link = path.join(nextDir, ...target.parts);
  if (!target.required) {
    try {
      fs.lstatSync(link);
    } catch (error) {
      if (error && error.code === 'ENOENT') return { ok: true, present: false };
      return failure('unreadable', target, safeCode(error));
    }
  }
  let real;
  let text;
  try {
    real = fs.realpathSync(link); // a dangling link is ENOENT here, and is a failure
    text = fs.readFileSync(real, 'utf8');
  } catch (error) {
    return failure(error && error.code === 'ENOENT' ? 'missing' : 'unreadable', target, safeCode(error));
  }
  let parsed;
  try {
    parsed = JSON.parse(text);
  } catch {
    return failure('malformed', target, 'EINVAL'); // the SyntaxError message quotes the text: never use it
  }
  const holder = target === MANIFEST ? (isObject(parsed) ? parsed.preview : undefined) : parsed;
  if (!isObject(holder) || !SECRET_KEYS.every((key) => typeof holder[key] === 'string')) {
    return failure('unexpected-shape', target, 'EINVAL');
  }
  // Next writes both files as JSON.stringify(x, null, 2); keep whatever style this one had.
  const indent = text === JSON.stringify(parsed, null, 2) ? 2 : text === JSON.stringify(parsed) ? 0 : 2;
  return { ok: true, present: true, target, real, parsed, holder, indent };
}

/** Write the new text to a private temp file beside the target. The target is not touched. */
function stage(item) {
  const suffix = `${process.pid}.${crypto.randomBytes(4).toString('hex')}.tmp`;
  const temp = path.join(path.dirname(item.real), `${path.basename(item.real)}.${suffix}`);
  let fd;
  try {
    fd = fs.openSync(temp, 'wx', 0o600); // owner-only whatever the umask, never through an existing name
    fs.writeFileSync(fd, item.text);
    try {
      fs.fchmodSync(fd, 0o600); // the creation mode is already within 0600; this makes it exactly 0600
    } catch {
      // best effort
    }
    try {
      fs.fsyncSync(fd);
    } catch (error) {
      if (!error || !['EINVAL', 'ENOTSUP', 'EOPNOTSUPP', 'ENOSYS'].includes(error.code)) throw error;
    }
    fs.closeSync(fd);
    fd = undefined;
  } catch (error) {
    if (fd !== undefined) {
      try { fs.closeSync(fd); } catch { /* already failing */ }
    }
    try { fs.rmSync(temp, { force: true }); } catch { /* best effort */ }
    return failure('unwritable', item.target, safeCode(error));
  }
  return { ok: true, temp, real: item.real, target: item.target };
}

function discard(staged) {
  for (const entry of staged) {
    try { fs.rmSync(entry.temp, { force: true }); } catch { /* best effort */ }
  }
}

/**
 * Rotate the preview-mode secrets of the Pi Web package at packageRoot.
 *
 * @param {string} packageRoot directory that holds .next (…/lib/node_modules/@agegr/pi-web)
 * @param {{ generate?: () => object }} [options] generate: a stand-in for the random source (tests)
 * @returns {{ ok: true, files: string[] } | { ok: false, reason: string, file: string | null, code: string }}
 *   Never contains a secret value.
 */
export function rotatePreviewSecrets(packageRoot, options = {}) {
  const generate = typeof options.generate === 'function' ? options.generate : freshPreviewSecrets;
  const nextDir = path.join(packageRoot, '.next');

  // 1. Read and validate everything first.
  const plan = [];
  for (const target of [MANIFEST, PROPS]) {
    const found = inspect(nextDir, target);
    if (!found.ok) return found;
    if (found.present) plan.push(found);
  }

  // 2. One new set of secrets for every file.
  const secrets = generate();
  if (!isObject(secrets) || !SECRET_KEYS.every((key) => typeof secrets[key] === 'string' && secrets[key] !== '')) {
    return { ok: false, reason: 'internal', file: null, code: 'EUNKNOWN' };
  }
  for (const item of plan) {
    for (const key of SECRET_KEYS) item.holder[key] = secrets[key];
    item.text = JSON.stringify(item.parsed, null, item.indent);
  }

  // 3. Stage every new file. Until this has worked for all of them, nothing has been replaced.
  const staged = [];
  for (const item of plan) {
    const made = stage(item);
    if (!made.ok) {
      discard(staged);
      return made;
    }
    staged.push(made);
  }

  // 4. Rename into place.
  for (let index = 0; index < staged.length; index += 1) {
    try {
      fs.renameSync(staged[index].temp, staged[index].real);
    } catch (error) {
      discard(staged.slice(index));
      return failure('unwritable', staged[index].target, safeCode(error));
    }
  }
  return { ok: true, files: plan.map((item) => item.target.label) };
}

const REASON_TEXT = {
  missing: (file) => `${file} is missing`,
  unreadable: (file) => `${file} cannot be read`,
  malformed: (file) => `${file} is not valid JSON`,
  'unexpected-shape': (file) => `${file} does not have the three preview-mode keys`,
  unwritable: (file) => `${file} cannot be replaced`,
};

/** The one-line failure message. A fixed phrase and an allow-listed code; no path, no content. */
export function formatFailure(result) {
  let what;
  if (result.reason === 'usage') what = `usage: ${PREFIX}.mjs <pi-web package root>`;
  else if (REASON_TEXT[result.reason]) what = REASON_TEXT[result.reason](result.file);
  else what = 'unexpected internal error';
  const code = ERRNO_ALLOWLIST.has(result.code) ? result.code : 'EUNKNOWN';
  return `${PREFIX}: ${what} (${code})`;
}

/** The command line. Returns the exit code; writes at most one line, to stdout on success, else stderr. */
export function main(argv = process.argv.slice(2), streams = { out: process.stdout, err: process.stderr }) {
  let result;
  try {
    result = argv.length === 1 && argv[0] !== ''
      ? rotatePreviewSecrets(path.resolve(argv[0]))
      : { ok: false, reason: 'usage', file: null, code: 'EINVAL' };
  } catch {
    result = { ok: false, reason: 'internal', file: null, code: 'EUNKNOWN' };
  }
  if (result.ok) {
    const named = result.files.length === 2
      ? result.files.join(', ')
      : `${result.files.join(', ')} (no ${PROPS.label} in this build)`;
    streams.out.write(`${PREFIX}: rotated ${named}\n`);
    return 0;
  }
  streams.err.write(`${formatFailure(result)}\n`);
  return 1;
}

// Run the command line only when this file is the program, also when it is started through a symlink.
function invokedDirectly() {
  try {
    return Boolean(process.argv[1]) && fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url));
  } catch {
    return false;
  }
}
if (invokedDirectly()) process.exitCode = main();
