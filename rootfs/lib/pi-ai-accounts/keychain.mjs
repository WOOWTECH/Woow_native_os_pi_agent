// macOS: Claude Code keeps its tokens in the login keychain, not in .credentials.json. This is the store's
// `claudeCredentials` backend for that case (store.mjs, createAccountStore).
//
// What Claude Code 2.1.296 does (read from its darwin binary; the same logic for arm64 and x64):
//   service  "Claude Code-credentials", plus "-" and the first 8 hex digits of sha256(<config dir>, NFC) when
//            CLAUDE_CONFIG_DIR is set (CLAUDE_SECURESTORAGE_CONFIG_DIR, when set, takes the place of both)
//   account  $USER, else the login name; "claude-code-user" when that is not [A-Za-z0-9._-]+
//   data     the whole .credentials.json object as JSON, written with `security -i` and
//            `add-generic-password -U -a <account> -s <service> -X <hex>`, read with `find-generic-password -w`
//   fallback the keychain first, then <config dir>/.credentials.json; a write to an empty keychain item removes
//            that file, a sign-out removes both.
// So the active login of this install is the item for the install's own environment, and a login run (which
// sets CLAUDE_CONFIG_DIR to its own folder, login.mjs) leaves its tokens in an item named after that folder,
// which `discard` removes once the store has read it.
//
// Every call is given the .credentials.json path the CLI would use without a keychain; the folder of that path
// decides the item. Tokens never reach a command line while they fit `security -i` (as Claude Code does it),
// never a log or an error message: errors carry a code only.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createHash, randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';

const NOT_FOUND = 44;
const INTERACTIVE_LIMIT = 4032; // the longest line `security -i` reads, as Claude Code counts it
const LIMIT = 1024 * 1024;
const fail = code => Object.assign(new Error(code), { code });

/** The account name Claude Code uses for its keychain items. */
export function keychainAccount(env = process.env) {
  let name;
  try { name = env.USER || os.userInfo().username; } catch { name = 'claude-code-user'; }
  return /^[a-zA-Z0-9._-]+$/.test(name || '') ? name : 'claude-code-user';
}

/** The keychain item (service name) Claude Code uses for a config folder, in this environment. */
export function keychainService(folder, env = process.env) {
  const secure = env.CLAUDE_SECURESTORAGE_CONFIG_DIR;
  const own = env.CLAUDE_CONFIG_DIR || path.join(env.HOME || os.homedir(), '.claude');
  // The install's own folder keeps the item its environment names; any other folder is a login run, whose
  // CLAUDE_CONFIG_DIR is that folder.
  const [plain, dir] = path.resolve(folder) === path.resolve(own)
    ? (secure !== undefined ? [!secure, secure] : [!env.CLAUDE_CONFIG_DIR, own])
    : [false, folder];
  return `Claude Code-credentials${plain ? '' : `-${createHash('sha256').update(dir.normalize('NFC')).digest('hex').slice(0, 8)}`}`;
}

export function createKeychainCredentials({ env = process.env, security = '/usr/bin/security', keychain = null, timeoutMs = 10_000 } = {}) {
  if (keychain !== null && (typeof keychain !== 'string' || !path.isAbsolute(keychain) || /["\\\n\r]/.test(keychain))) throw fail('INVALID_INPUT');
  const account = keychainAccount(env);
  const tail = keychain ? [keychain] : [];
  const run = (args, input) => {
    const result = spawnSync(security, args, { input, encoding: 'utf8', timeout: timeoutMs, maxBuffer: 4 * LIMIT, env: { ...env }, stdio: ['pipe', 'pipe', 'pipe'] });
    if (result.error) throw fail('KEYCHAIN_UNAVAILABLE');
    return result;
  };
  const item = file => keychainService(path.dirname(file), env);
  const readFile = file => {
    let raw;
    try {
      const info = fs.statSync(file);
      if (!info.isFile()) return null;
      if (info.size > LIMIT) throw fail('CREDENTIALS_INVALID');
      raw = fs.readFileSync(file, 'utf8');
    } catch (error) { if (error.code === 'ENOENT' || error.code === 'ENOTDIR') return undefined; throw error; }
    try { const value = JSON.parse(raw); return value && typeof value === 'object' && !Array.isArray(value) ? value : null; } catch { return null; }
  };
  /** undefined: no item. null: an item that is not a JSON object. */
  function readItem(file) {
    const result = run(['find-generic-password', '-a', account, '-w', '-s', item(file), ...tail]);
    if (result.status === NOT_FOUND) return undefined;
    if (result.status !== 0) throw fail('KEYCHAIN_UNAVAILABLE');
    let text = result.stdout.replace(/\n$/, '');
    // `-w` prints a secret that is not plain text as hex.
    if (/^(?:[0-9a-f]{2})+$/i.test(text) && !text.startsWith('{')) text = Buffer.from(text, 'hex').toString('utf8');
    if (text.length > LIMIT) throw fail('CREDENTIALS_INVALID');
    try { const value = JSON.parse(text); return value && typeof value === 'object' && !Array.isArray(value) ? value : null; } catch { return null; }
  }
  function remove(file) {
    const result = run(['delete-generic-password', '-a', account, '-s', item(file), ...tail]);
    if (result.status !== 0 && result.status !== NOT_FOUND) throw fail('KEYCHAIN_UNAVAILABLE');
    fs.rmSync(file, { force: true });
  }
  return {
    /** Claude Code's own order: the keychain item, then the file. */
    read(file) { const value = readItem(file); return value === undefined ? readFile(file) : value; },
    write(file, value) {
      const hex = Buffer.from(JSON.stringify(value), 'utf8').toString('hex');
      const service = item(file);
      const quoted = [account, service, hex, ...tail].map(part => `"${part}"`);
      const line = `add-generic-password -U -a ${quoted[0]} -s ${quoted[1]} -X ${quoted[2]}${tail.length ? ` ${quoted[3]}` : ''}\n`;
      const result = line.length <= INTERACTIVE_LIMIT
        ? run(['-i'], line)
        : run(['add-generic-password', '-U', '-a', account, '-s', service, '-X', hex, ...tail]);
      if (result.status !== 0) throw fail('KEYCHAIN_UNAVAILABLE');
      // A file next to it would hide nothing (the keychain is read first) but would keep an old login on disk.
      fs.rmSync(file, { force: true });
    },
    remove,
    /** When the item last changed (the keychain's own modification date), else the file's. */
    modified(file) {
      const result = run(['find-generic-password', '-a', account, '-s', item(file), ...tail]);
      if (result.status === 0) {
        const match = /"mdat"<timedate>=(?:0x[0-9A-F]+\s+)?"(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z/.exec(result.stdout);
        if (match) return Date.UTC(+match[1], +match[2] - 1, +match[3], +match[4], +match[5], +match[6]);
        return 0;
      }
      if (result.status !== NOT_FOUND) throw fail('KEYCHAIN_UNAVAILABLE');
      try { return fs.statSync(file).mtimeMs; } catch (error) { if (error.code === 'ENOENT' || error.code === 'ENOTDIR') return 0; throw error; }
    },
    /** Changes whenever the login changes; a digest, never the tokens. */
    stamp(file) {
      const value = this.read(file);
      return value === undefined ? '-' : createHash('sha256').update(`${randomKey}:${JSON.stringify(value)}`).digest('hex').slice(0, 32);
    },
    /** A login run's item, once the store has read it (or the run failed). Never throws. */
    discard(file) { try { remove(file); } catch {} },
  };
}
const randomKey = randomBytes(16).toString('hex');
