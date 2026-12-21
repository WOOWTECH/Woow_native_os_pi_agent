// Native: start the "AI 帳號" page server inside the Pi Web process (instrumentation-node.ts of the
// native-ai-accounts Pi Web patch calls startNativeAccounts at server start), so it lives and stops with
// Pi Web and needs no process of its own. The six page files and disabled.mjs are the k3s/Podman ones,
// unchanged in behaviour; this file only says where things are in a native install:
//
//   page files    $PI_AGENT_HOME/share/pi-ai-accounts
//   CLIs          $PI_AGENT_HOME/clis/<claude|codex>/node_modules/.bin/<claude|codex>
//   HOME          the install's own ($PI_AGENT_HOME/home, set by pi-agent-env.sh)
//   saved logins  $PI_AGENT_DATA_DIR/ai-accounts (the store's default under PI_CODING_AGENT_DIR)
//   socket        $PI_AGENT_DATA_DIR/ai-accounts.sock, owner-only (0600); Pi Web's Next routes
//                 /ai-accounts and /api/ai-accounts forward to it after proxy.ts has checked Host,
//                 Origin and the Pi Web password
//   links         linkPolicy 'contain' with containRoot $PI_AGENT_HOME: a login file that
//                 pi-agent-adopt-logins linked to the user's real home is replaced by a regular file of
//                 this install, never written through
//   macOS         Claude Code's tokens are in the login keychain (keychain.mjs), in this install's own item:
//                 "Claude Code-credentials-<sha256(<real PI_AGENT_HOME>/home/.claude)[0:8]>", the item that
//                 pi-agent-env.sh makes every Claude Code of the install use (CLAUDE_SECURESTORAGE_CONFIG_DIR).
//                 The Mac user's own item "Claude Code-credentials" is refused outright (ownItemOnly), and
//                 the plaintext file a write removes must be inside the install (containRoots).
//   login runs    never get CLAUDE_SECURESTORAGE_CONFIG_DIR: with it, Claude Code would save the new login in
//                 the install's item instead of the item of the run's own CLAUDE_CONFIG_DIR (login.mjs)
//
// PI_AI_ACCOUNTS_ENABLED: unset or exactly "true" serves the page; any other value serves the fixed notice of
// disabled.mjs (no store, no login, no home directory). Nothing here may stop Pi Web from starting: every
// failure is logged as a code and returns null.
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';

const logCode = error => [error?.code, error?.name].find(value => typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_]{0,63}$/.test(value)) || 'unknown';
// sockaddr_un.sun_path: 104 bytes on macOS, 108 on Linux, each with its terminating NUL.
const SOCKET_PATH_MAX = { darwin: 103, linux: 107 };
const fail = code => Object.assign(new Error(code), { code });

/**
 * The folder whose name gives this install's own Claude Code keychain item: what pi-agent-env.sh exports as
 * CLAUDE_SECURESTORAGE_CONFIG_DIR on a Mac (`cd -P "$PI_AGENT_HOME" && pwd`, then /home/.claude).
 */
export function claudeItemFolder(home) {
  let real = home;
  try { real = fs.realpathSync(home); } catch {}
  return path.join(real, 'home', '.claude');
}

/** Where the pieces of a native install are, from Pi Web's environment. */
export function nativeLayout(env = process.env) {
  const home = env.PI_AGENT_HOME;
  if (!home || !path.isAbsolute(home)) throw fail('PI_AGENT_HOME_MISSING');
  const data = env.PI_AGENT_DATA_DIR || path.join(home, 'data');
  return {
    home, data,
    directory: path.join(home, 'share', 'pi-ai-accounts'),
    socket: path.join(data, 'ai-accounts.sock'),
    bins: Object.fromEntries(['claude', 'codex'].map(name => [name, path.join(home, 'clis', name, 'node_modules', '.bin', name)])),
  };
}

export const accountsEnabled = env => (env.PI_AI_ACCOUNTS_ENABLED ?? 'true') === 'true';

/** Is something answering on this socket path? (A second Pi Web of the same install, for one.) */
function answering(socket, timeoutMs = 1000) {
  return new Promise(resolve => {
    const client = net.connect(socket);
    const done = value => { clearTimeout(timer); client.destroy(); resolve(value); };
    const timer = setTimeout(() => done(true), timeoutMs);
    client.once('connect', () => done(true));
    client.once('error', () => done(false));
  });
}

/** Listen on a Unix socket only this user can open; a stale socket file of a stopped server is replaced. */
async function listenPrivately(server, socket, platform) {
  if (Buffer.byteLength(socket) > (SOCKET_PATH_MAX[platform] ?? 103)) throw fail('SOCKET_PATH_TOO_LONG');
  let info = null;
  try { info = fs.lstatSync(socket); } catch (error) { if (error.code !== 'ENOENT') throw error; }
  if (info) {
    if (!info.isSocket()) throw fail('SOCKET_PATH_OCCUPIED');
    if (await answering(socket)) throw fail('SOCKET_IN_USE');
    fs.unlinkSync(socket);
  }
  // The socket file is created by bind() inside listen(), synchronously, with the umask applied: a umask that
  // drops group and other means the file is never, even for an instant, open to another user.
  const previous = process.umask(0o077);
  try { server.listen(socket); } finally { process.umask(previous); }
  await new Promise((resolve, reject) => {
    if (server.listening) return resolve();
    server.once('listening', resolve); server.once('error', reject);
  });
  fs.chmodSync(socket, 0o600);
  return fs.statSync(socket).ino;
}

/**
 * Start the page server for this install. Resolves to { socket, enabled, close() } or null when it could not
 * start (Pi Web goes on without the page). `modules` lets tests load the files from the repository.
 */
export async function startNativeAccounts({ env = process.env, platform = process.platform, modules = null, storeOptions = {}, watchMs, bins = null } = {}) {
  let accounts = null;
  try {
    const layout = nativeLayout(env);
    const enabled = accountsEnabled(env);
    const load = name => modules?.[name] ? modules[name]() : import(new URL(`./${name}`, import.meta.url).href);
    if (enabled) {
      const { createAccountsServer } = await load('server.mjs');
      const options = { linkPolicy: 'contain', containRoot: layout.home, ...storeOptions };
      if (platform === 'darwin' && !options.claudeCredentials) {
        const { createKeychainCredentials } = await load('keychain.mjs');
        // PI_AI_ACCOUNTS_TEST_KEYCHAIN: tests only (a temporary keychain file instead of the login keychain). Claude
        // Code itself always uses the default keychain, so a real install must not set it.
        const keychain = env.PI_AI_ACCOUNTS_TEST_KEYCHAIN;
        options.claudeCredentials = createKeychainCredentials({
          env: { ...env, CLAUDE_SECURESTORAGE_CONFIG_DIR: claudeItemFolder(layout.home) },
          ownItemOnly: true, containRoots: [layout.home, layout.data], ...(keychain ? { keychain } : {}) });
      }
      // The store reads no CLAUDE_SECURESTORAGE_CONFIG_DIR, and a login run must not see it (above).
      const pageEnv = { ...env };
      delete pageEnv.CLAUDE_SECURESTORAGE_CONFIG_DIR;
      // bins: tests only (a stand-in login CLI next to an installed install).
      accounts = createAccountsServer({ env: pageEnv, directory: layout.directory, bins: bins || layout.bins, storeOptions: options, ...(watchMs === undefined ? {} : { watchMs }) });
    } else {
      const { createAccountsServer } = await load('disabled.mjs');
      accounts = createAccountsServer({ directory: layout.directory });
    }
    accounts.server.on('error', error => console.error(`AI accounts: socket error (${logCode(error)}).`));
    fs.mkdirSync(layout.data, { recursive: true, mode: 0o700 });
    const inode = await listenPrivately(accounts.server, layout.socket, platform);
    let closed = false;
    const removeSocket = () => {
      // Only the file this server made: a later server of the same install may own the path by now.
      try { if (fs.lstatSync(layout.socket).ino === inode) fs.unlinkSync(layout.socket); } catch {}
    };
    process.once('exit', removeSocket);
    console.error(`AI accounts: page ${enabled ? 'ready' : 'turned off (PI_AI_ACCOUNTS_ENABLED)'}.`);
    return {
      socket: layout.socket, enabled,
      close() {
        if (closed) return; closed = true;
        process.removeListener('exit', removeSocket);
        try { accounts.close(); } finally { removeSocket(); }
      },
    };
  } catch (error) {
    try { accounts?.close(); } catch {}
    console.error(`AI accounts: page unavailable (${logCode(error)}); Pi Web remains available.`);
    return null;
  }
}
