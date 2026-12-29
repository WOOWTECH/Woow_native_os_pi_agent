#!/usr/bin/env node
/**
 * Live proof, on a REAL prebuilt Pi Web tree, that the installer's launcher closes the
 * `x-prerender-revalidate` door (docs/OPERATIONS-GOTCHAS.md section 23).
 *
 *   PIWEB_TREE=<dir that holds lib/node_modules/@agegr/pi-web> node tests/pi-web-preview-live.mjs
 *
 * First check semver as resolved by both Pi Web and the SDK in the unpacked artifact.
 * Then build a private install in a temp directory with the repo's own
 * rootfs/bin/pi-web-start.sh (+ pi-agent-env.sh and, when the repo has it,
 * pi-web-rotate-preview.mjs), the real node behind $PI_AGENT_HOME/node/bin/node, and a COPY of the
 * tree's `.next` and `bin` with everything else (node_modules, app, lib, ...) linked to the real tree --
 * and starts the real server THROUGH pi-web-start.sh on a loopback port. Then it sends requests with
 * and without `x-prerender-revalidate` and prints what came back:
 *
 *   password set    no header              -> 401
 *                   the build-time id      -> 401   (the published value; HTTP 200 = the door is open)
 *                   a random id            -> 401
 *                   the id now in the files-> 200   (positive control: the header does open the door
 *                                                    for the value the server really holds, so a 401
 *                                                    above is not a test that cannot see a bypass)
 *   second start    the previous live id   -> 401, the new live id -> 200, the build-time id -> 401
 *   no password     Host: untrusted.invalid, no header / build-time id / random id -> 403,
 *                   the live id -> 200, a trusted Host without header -> 200
 *
 * The tree itself is only read (its two preview files are fingerprinted before and after). The proof is
 * about the TREE: run it against every prebuilt tree before a release, with the repo that is to ship.
 * Point PIWEB_REPO at another checkout (for instance a worktree of the previous release) to see the same
 * requests against that launcher: with a launcher that does not rotate, the build-time id answers 200.
 *
 * D (Pi Web >= 0.25.0, whose bin/rotate-preview-secrets.js rotates the same files at its own start): the kit helper and
 * that script run one after the other on the private copy, each accepts what the other wrote, each leaves one fresh set
 * in both files, and both refuse a malformed server/preview-props.json.
 *
 * Pi Web >= 0.26.1 (upstream #2381): bin/pi-web.js starts Next through bin/next-server.js, which drops the
 * `x-prerender-revalidate` header from every request. With that tree the header opens nothing, not even with the id the
 * files hold now, so the "positive control" rows above expect 401 / 403 instead of 200, and section E checks (Linux)
 * that the server pi-web-start.sh started really is bin/next-server.js under bin/pi-web.js, and (positive control
 * of the drop) that Next started WITHOUT the launcher does let the id the files hold through. The kit's own rotation
 * stays as a second layer: the A rows that the helper rotated both files still apply.
 *
 * Not part of the pull-request checks: it needs the multi-hundred-MiB asset (the release's
 * piweb-<version>-<platform>.tar.gz, unpacked) and starts a Next.js server. release.yml runs it on each tree it has
 * just packaged, on that tree's own platform, before anything is published. tests/pi-web-rotate-preview.test.mjs and
 * tests/pi-web-start-rotation.sh are the pull-request tests; this is the check that the real artifact behaves the
 * way their fakes assume. (Without /proc, on macOS, the "left no process" checks only see the start script.)
 *
 * Environment:
 *   PIWEB_TREE       required. The unpacked asset (or the package directory itself).
 *   PIWEB_REPO       the repo whose rootfs/bin is used. Default: the repo this file is in.
 *   PIWEB_WORK       parent directory for the private install (~40 MiB). Default: the system temp directory.
 *   PIWEB_PIDS_FILE  append one line per server process started ("<unix time> <label> <pid>").
 *   PIWEB_KEEP=1     keep the private install (it holds the rotated files; it is removed otherwise).
 *   PIWEB_PUBLISHED_MANIFEST  a copy of the build's .next/prerender-manifest.json taken before any start: its preview set is
 *                    the published one (for a tree whose own files a start has already rotated).
 *   PIWEB_SERVER_LOG append what each start printed (start script + server output) to this file, for diagnosis.
 *
 * Exit: 0 all checks passed, 1 a check failed, 2 the test could not run (usage, missing files, no server).
 *
 * It prints status codes, booleans and names ONLY -- never an id, a key or the password.
 */
import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { assertPiWebSemver } from './pi-web-semver.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(process.env.PIWEB_REPO || path.join(HERE, '..'));
const KEYS = ['previewModeId', 'previewModeSigningKey', 'previewModeEncryptionKey'];
const HEADER = 'x-prerender-revalidate';
const PROBE_PATH = '/api/home'; // an API route behind the middleware (proxy.ts matches /api/:path*)
const READY_MS = 90_000;
const STOP_MS = 20_000;

/** A reason this test cannot run. Its message is a fixed phrase written here, never file content. */
class SetupError extends Error {}

// Node 22 instantiates a WebAssembly module (undici's HTTP parser) as soon as `node:http` is loaded. Where the
// address space is capped (a runaway guard, `ulimit -v`) that rejects with a RangeError nobody awaits, and Node
// ends the process on an unhandled rejection. This test never uses that parser's result, so that one rejection is
// ignored; every other unhandled rejection still ends the run.
process.on('unhandledRejection', (reason) => {
  if (reason instanceof RangeError && /WebAssembly/.test(String(reason.message))) return;
  throw reason;
});

let passed = 0;
let failed = 0;
const ok = (name, detail) => { console.log(`  PASS  ${name}${detail ? `  (${detail})` : ''}`); passed += 1; };
const no = (name, detail) => { console.log(`  FAIL  ${name}${detail ? `  (${detail})` : ''}`); failed += 1; };
const expectStatus = (name, got, want) => (got === want ? ok : no)(name, `HTTP ${got}, want ${want}`);
const expectTrue = (name, value) => (value === true ? ok : no)(name, String(value));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// ------------------------------------------------------------------ the tree ---
function findPackageDir(tree) {
  for (const dir of [path.join(tree, 'lib', 'node_modules', '@agegr', 'pi-web'), tree]) {
    if (fs.existsSync(path.join(dir, '.next', 'prerender-manifest.json')) && fs.existsSync(path.join(dir, 'bin', 'pi-web.js'))) return dir;
  }
  return null;
}

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const sha256 = (file) => (fs.existsSync(file) ? crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex') : 'absent');
const isSecretSet = (holder) => holder !== null && typeof holder === 'object' && KEYS.every((key) => typeof holder[key] === 'string' && holder[key] !== '');

/** The preview-mode sets a package directory carries: { props, manifest } (each an object or null). Never printed. */
function previewSets(pkg) {
  const read = (file, pick) => {
    try {
      const holder = pick(readJson(file));
      return isSecretSet(holder) ? holder : null;
    } catch {
      return null;
    }
  };
  return {
    props: read(path.join(pkg, '.next', 'server', 'preview-props.json'), (json) => json),
    manifest: read(path.join(pkg, '.next', 'prerender-manifest.json'), (json) => json.preview),
  };
}

// ----------------------------------------------------- the private install ---
const packageDirIn = (work) => path.join(work, 'pa', 'piweb', 'lib', 'node_modules', '@agegr', 'pi-web');

function makeInstall(work, treePkg) {
  const pa = path.join(work, 'pa');
  const pkg = packageDirIn(work);
  fs.mkdirSync(path.join(pa, 'bin'), { recursive: true });
  fs.mkdirSync(path.join(pa, 'node', 'bin'), { recursive: true });
  fs.mkdirSync(path.join(pa, 'home'), { recursive: true });
  fs.mkdirSync(path.join(work, 'realhome'), { recursive: true });
  fs.mkdirSync(pkg, { recursive: true });

  // the launcher of the repo under test
  const copied = [];
  for (const name of ['pi-web-start.sh', 'pi-agent-env.sh', 'pi-web-rotate-preview.mjs']) {
    const from = path.join(REPO, 'rootfs', 'bin', name);
    if (!fs.existsSync(from)) continue;
    fs.copyFileSync(from, path.join(pa, 'bin', name));
    fs.chmodSync(path.join(pa, 'bin', name), 0o755);
    copied.push(name);
  }
  if (!copied.includes('pi-web-start.sh') || !copied.includes('pi-agent-env.sh')) {
    throw new SetupError('the repo has no rootfs/bin/pi-web-start.sh and pi-agent-env.sh');
  }
  fs.symlinkSync(process.execPath, path.join(pa, 'node', 'bin', 'node'));

  // the package: .next (rewritten by the rotation) and bin (so that __dirname is HERE, not the real tree) are
  // real copies; everything else is linked, so the tree itself is only ever read.
  fs.cpSync(path.join(treePkg, '.next'), path.join(pkg, '.next'), { recursive: true, verbatimSymlinks: true });
  fs.cpSync(path.join(treePkg, 'bin'), path.join(pkg, 'bin'), { recursive: true, verbatimSymlinks: true });
  for (const entry of fs.readdirSync(treePkg)) {
    if (['.next', 'bin', '.git'].includes(entry)) continue;
    fs.symlinkSync(path.join(treePkg, entry), path.join(pkg, entry));
  }
  return { work, pa, pkg, helperPresent: copied.includes('pi-web-rotate-preview.mjs') };
}

/** Remove the private install without ever following a link into the real tree. */
function removeInstall(inst) {
  try {
    for (const entry of fs.readdirSync(inst.pkg)) {
      const full = path.join(inst.pkg, entry);
      if (fs.lstatSync(full).isSymbolicLink()) fs.unlinkSync(full);
    }
  } catch { /* already gone */ }
  fs.rmSync(inst.work, { recursive: true, force: true });
}

// ------------------------------------------------------------ the server ---
function freePort() {
  return new Promise((resolve, reject) => {
    const probe = net.createServer();
    probe.once('error', reject);
    probe.listen(0, '127.0.0.1', () => {
      const { port } = probe.address();
      probe.close(() => resolve(port));
    });
  });
}

/** Status code of GET <path>, or 0 when nothing answered. host overrides the Host header. */
function get(port, { host, headers = {}, pathName = PROBE_PATH } = {}) {
  return new Promise((resolve) => {
    let settled = false;
    const done = (value) => { if (!settled) { settled = true; resolve(value); } };
    const req = http.request({
      host: '127.0.0.1', port, path: pathName, method: 'GET', agent: false,
      headers: { Host: host || `127.0.0.1:${port}`, Connection: 'close', ...headers },
    }, (res) => {
      res.on('error', () => done(0));
      res.on('close', () => done(res.statusCode || 0));
      res.resume();
    });
    req.setTimeout(20_000, () => { req.destroy(); done(0); });
    req.on('error', () => done(0));
    req.end();
  });
}

// Process bookkeeping (Linux /proc). A process counts as "the same" only while its start time is unchanged, so a
// recycled pid is never mistaken for one of ours -- and never signalled.
function procStat(pid) {
  try {
    const stat = fs.readFileSync(`/proc/${pid}/stat`, 'utf8');
    const after = stat.slice(stat.lastIndexOf(')') + 2).split(' ');
    return { state: after[0], ppid: Number(after[1]), start: after[19] };
  } catch {
    return null;
  }
}
function descendants(root) {
  const byParent = new Map();
  try {
    for (const name of fs.readdirSync('/proc')) {
      if (!/^\d+$/.test(name)) continue;
      const stat = procStat(Number(name));
      if (stat) byParent.set(stat.ppid, [...(byParent.get(stat.ppid) || []), Number(name)]);
    }
  } catch { /* no /proc */ }
  const out = [];
  const queue = [root];
  while (queue.length > 0) {
    for (const pid of byParent.get(queue.shift()) || []) {
      if (!out.includes(pid)) { out.push(pid); queue.push(pid); }
    }
  }
  return out;
}
const ours = new Map(); // pid -> start time of every server process this test started
function note(label, pids) {
  const stamp = Math.floor(Date.now() / 1000);
  for (const pid of pids) {
    const stat = procStat(pid);
    if (stat) ours.set(pid, stat.start);
    if (process.env.PIWEB_PIDS_FILE) fs.appendFileSync(process.env.PIWEB_PIDS_FILE, `${stamp} ${label} ${pid}\n`);
  }
}
const stillRunning = (pid) => {
  const stat = procStat(pid);
  return stat !== null && stat.state !== 'Z' && stat.start === ours.get(pid);
};

const liveChildren = new Set();
function killLeftovers(signal) {
  for (const child of liveChildren) { try { child.kill(signal); } catch { /* gone */ } }
  for (const pid of ours.keys()) { if (stillRunning(pid)) { try { process.kill(pid, signal); } catch { /* gone */ } } }
}
process.on('exit', () => killLeftovers('SIGKILL'));
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => { killLeftovers('SIGKILL'); process.exit(130); });
}

/** Start pi-web-start.sh. Resolves once the server answers; throws a booleans-only reason if it does not. */
async function startServer(inst, label, password) {
  const port = await freePort();
  const env = {
    HOME: path.join(inst.work, 'realhome'),
    PATH: '/usr/bin:/bin',
    PI_AGENT_HOME: inst.pa,
    PI_WEB_PORT: String(port),
    PI_WEB_SKIP_VERSION_CHECK: '1',
    PI_PASEO_SKIP_STARTUP: '1',
    NEXT_TELEMETRY_DISABLED: '1',
  };
  if (password) env.PI_WEB_PASSWORD = password;
  const child = spawn('/bin/bash', [path.join(inst.pa, 'bin', 'pi-web-start.sh')], { env, stdio: ['ignore', 'pipe', 'pipe'] });
  liveChildren.add(child);
  const state = { output: '', exited: false, exitCode: null };
  const collect = (chunk) => { if (state.output.length < 200_000) state.output += chunk.toString(); };
  child.stdout.on('data', collect);
  child.stderr.on('data', collect);
  child.once('exit', (code, signal) => { state.exited = true; state.exitCode = code ?? signal; liveChildren.delete(child); });
  child.once('error', () => { state.exited = true; state.exitCode = 'spawn-error'; liveChildren.delete(child); });
  if (child.pid) note(label, [child.pid]);

  const server = { child, state, port, label };
  const deadline = Date.now() + READY_MS;
  let ready = false;
  while (Date.now() < deadline && !state.exited) {
    await sleep(300);
    if ((await get(port, { pathName: '/api/web-auth' })) > 0) { ready = true; break; }
  }
  if (!ready) {
    const why = {
      exited: state.exited,
      exitCode: state.exitCode,
      refusedToStart: state.output.includes('refusing to start'),
      helperSaidRotated: state.output.includes('pi-web-rotate-preview: rotated'),
    };
    await stopServer(server);
    throw new SetupError(`the server did not come up (${JSON.stringify(why)})`);
  }
  if (child.pid) note(`${label}-child`, descendants(child.pid));
  server.helperSaidRotated = state.output.includes('pi-web-rotate-preview: rotated');
  return server;
}

/** SIGTERM, wait, SIGKILL what is left. Only processes this test started (checked by start time). */
async function stopServer(server) {
  const { child, state } = server;
  const saveLog = () => {
    // PIWEB_SERVER_LOG=<file>: what the start script and the server printed, for diagnosing a failed run.
    // Neither prints a preview-mode value or the password; the file is the operator's to read, never this test's stdout.
    if (process.env.PIWEB_SERVER_LOG) fs.appendFileSync(process.env.PIWEB_SERVER_LOG, `==== ${server.label} (exit ${state.exitCode})\n${state.output}\n`);
  };
  if (!state.exited && child.pid) {
    note('stop', descendants(child.pid)); // children that appeared after the start
    child.kill('SIGTERM');
    const deadline = Date.now() + STOP_MS;
    while (!state.exited && Date.now() < deadline) await sleep(100);
  }
  let forced = false;
  for (const pid of ours.keys()) {
    if (stillRunning(pid)) { forced = true; try { process.kill(pid, 'SIGKILL'); } catch { /* gone */ } }
  }
  if (forced) await sleep(300);
  saveLog();
  return { forced, leftover: [...ours.keys()].filter(stillRunning).length };
}

// --------------------------------------------------------------- the run ---
async function main() {
  if (!process.env.PIWEB_TREE) {
    console.error('usage: PIWEB_TREE=<dir that holds lib/node_modules/@agegr/pi-web> [PIWEB_REPO=<repo>] [PIWEB_WORK=<dir>] [PIWEB_PIDS_FILE=<file>] node tests/pi-web-preview-live.mjs');
    return 2;
  }
  const treePkg = findPackageDir(path.resolve(process.env.PIWEB_TREE));
  if (!treePkg) throw new SetupError('PIWEB_TREE does not hold a built Pi Web (.next/prerender-manifest.json and bin/pi-web.js)');

  const semverCheck = 'Pi Web root and installed Pi SDK both load semver 7.8.6';
  try {
    await assertPiWebSemver(treePkg);
  } catch {
    no(semverCheck);
    return 1;
  }
  ok(semverCheck);

  // Pi Web >= 0.26.1 drops the header in bin/next-server.js (upstream #2381): nothing that reaches Next carries it.
  const headerDropped = fs.existsSync(path.join(treePkg, 'bin', 'next-server.js'));
  const liveAuth = headerDropped ? 401 : 200;
  const liveHost = headerDropped ? 403 : 200;
  const liveName = headerDropped ? 'refused too: the launcher drops the header (Pi Web >= 0.26.1)' : 'positive control: the header does bypass';
  console.log(`tree: bin/next-server.js present (the launcher drops ${HEADER}): ${headerDropped}`);
  let published = previewSets(treePkg); // the values every copy of this build carries
  // PIWEB_PUBLISHED_MANIFEST: a copy of .next/prerender-manifest.json taken right after the build, for a tree that has
  // been started since (each start rotates its files). Its preview set is then the published one.
  if (process.env.PIWEB_PUBLISHED_MANIFEST) {
    let set = null;
    try { set = readJson(path.resolve(process.env.PIWEB_PUBLISHED_MANIFEST)).preview; } catch { set = null; }
    if (!isSecretSet(set)) throw new SetupError('PIWEB_PUBLISHED_MANIFEST holds no preview-mode set');
    published = { props: published.props ? set : null, manifest: set };
  }
  const buildIds = []; // [where it was found, the id]: the published ids to try
  if (published.props) buildIds.push(['props file', published.props.previewModeId]);
  if (published.manifest && (!published.props || published.manifest.previewModeId !== published.props.previewModeId)) buildIds.push(['manifest', published.manifest.previewModeId]);
  if (buildIds.length === 0) throw new SetupError('the tree carries no preview-mode id to test with');
  const fingerprint = () => [sha256(path.join(treePkg, '.next', 'prerender-manifest.json')), sha256(path.join(treePkg, '.next', 'server', 'preview-props.json'))].join(' ');
  const treeBefore = fingerprint();

  const parent = process.env.PIWEB_WORK ? path.resolve(process.env.PIWEB_WORK) : os.tmpdir();
  fs.mkdirSync(parent, { recursive: true });
  const work = fs.mkdtempSync(path.join(parent, 'piweb-live-'));
  let inst = { work, pkg: packageDirIn(work) }; // enough for the clean-up if makeInstall stops half way
  try {
    inst = makeInstall(work, treePkg);
    console.log(`launcher: rootfs/bin of the repo under test, rotation helper present: ${inst.helperPresent}`);
    console.log(`tree: has server/preview-props.json: ${published.props !== null}, published ids to try: ${buildIds.length}`);

    const password = crypto.randomBytes(12).toString('hex');
    const untrusted = { host: 'untrusted.invalid' };
    const randomId = () => crypto.randomBytes(16).toString('hex');
    const withId = (id) => ({ [HEADER]: id });
    const mode = (file) => { try { return (fs.statSync(file).mode & 0o777).toString(8); } catch { return 'absent'; } };
    const changed = (before, after) => before === null ? null : after !== null && KEYS.every((key) => after[key] !== before[key]);
    const filesNow = () => {
      const now = previewSets(inst.pkg);
      const holder = now.props || now.manifest;
      return {
        id: holder ? holder.previewModeId : randomId(), // the id the server reads at its start
        propsChanged: changed(published.props, now.props),
        manifestChanged: changed(published.manifest, now.manifest),
        agree: now.props === null || now.manifest === null ? null : KEYS.every((key) => now.props[key] === now.manifest[key]),
        modes: [mode(path.join(inst.pkg, '.next', 'prerender-manifest.json')), mode(path.join(inst.pkg, '.next', 'server', 'preview-props.json'))],
      };
    };
    const stopChecks = async (label, server) => {
      const stopped = await stopServer(server);
      expectTrue(`${label} the server stopped on SIGTERM and left no process`, stopped.forced === false && stopped.leftover === 0);
    };

    // ---- A. password set: the gate must hold against the published id, and fall to the id the server holds ----
    console.log('A. password set, first start');
    let server = await startServer(inst, 'A1', password);
    let first;
    try {
      const now = filesNow();
      first = now.id;
      expectTrue('A1 the launcher ran the rotation helper (its success line is in the start output)', server.helperSaidRotated);
      if (published.props) expectTrue('A1 server/preview-props.json no longer holds the published values', now.propsChanged === true);
      expectTrue('A1 prerender-manifest.json no longer holds the published values', now.manifestChanged === true);
      if (published.props) expectTrue('A1 both files hold the same new values', now.agree === true);
      expectTrue('A1 both files are mode 600 (owner only)', now.modes.every((m) => m === '600'));
      expectStatus('A1 no header: gate closed', await get(server.port), 401);
      for (const [name, id] of buildIds) expectStatus(`A1 published id (${name}) with the header: gate closed`, await get(server.port, { headers: withId(id) }), 401);
      expectStatus('A1 random id with the header: gate closed', await get(server.port, { headers: withId(randomId()) }), 401);
      expectStatus(`A1 the id the files hold now, with the header (${liveName})`, await get(server.port, { headers: withId(first) }), liveAuth);
      if (headerDropped && process.platform === 'linux') {
        // E1: the start path. pi-web-start.sh execs node bin/pi-web.js, which spawns node bin/next-server.js.
        // Next's start-server sets process.title = "next-server (vX.Y.Z)", which on Linux overwrites the argv that
        // /proc/<pid>/cmdline shows, so the bin/next-server.js argument cannot be read back once Next is up. What
        // is left to see: a direct child of the bin/pi-web.js process that carries the environment only that spawn
        // gets (PI_WEB_LAUNCHER_IPC=1, bin/pi-web.js) and has Next's title, while the installed bin/pi-web.js
        // spawns bin/next-server.js and nothing else. (The header drop itself is proven by A1/A2 against E2.)
        const procs = descendants(server.child.pid).concat([server.child.pid]).map((pid) => {
          const read = (name) => { try { return fs.readFileSync(`/proc/${pid}/${name}`, 'utf8').split('\0'); } catch { return []; } };
          return { pid, ppid: procStat(pid)?.ppid, argv: read('cmdline'), env: read('environ') };
        });
        const piWebJs = path.join(inst.pkg, 'bin', 'pi-web.js');
        const launcher = procs.find((p) => p.argv.includes(piWebJs));
        expectTrue('E1 the server pi-web-start.sh started runs bin/pi-web.js of the installed tree', Boolean(launcher));
        const launcherSource = fs.readFileSync(piWebJs, 'utf8');
        const spawnsNextServer = /spawn\(process\.execPath,\s*getNextNodeArgs\(path\.join\(__dirname,\s*"next-server\.js"\)/.test(launcherSource)
          && (launcherSource.match(/spawn\(/g) || []).length === 1;
        const nextChild = launcher && procs.find((p) => p.ppid === launcher.pid
          && (p.argv.includes(path.join(inst.pkg, 'bin', 'next-server.js'))
            || (/^next-server \(v\d/.test(p.argv[0] || '') && p.env.includes('PI_WEB_LAUNCHER_IPC=1'))));
        console.log(`  E1 detail: launcher pid ${launcher?.pid}, Next child ${nextChild ? `${nextChild.pid} "${(nextChild.argv[0] || '').trim()}"` : 'none'}, bin/pi-web.js spawns only bin/next-server.js: ${spawnsNextServer}`);
        expectTrue('E1 ...and Next runs under bin/next-server.js (the launcher that drops the header)', Boolean(nextChild) && spawnsNextServer);
      }
    } finally {
      await stopChecks('A1', server);
    }

    console.log('A. password set, second start of the same install');
    server = await startServer(inst, 'A2', password);
    try {
      const now = filesNow();
      expectTrue('A2 the launcher ran the rotation helper again', server.helperSaidRotated);
      expectTrue('A2 the id differs from the previous start', now.id !== first);
      expectStatus('A2 no header: gate closed', await get(server.port), 401);
      expectStatus("A2 the previous start's id with the header: gate closed", await get(server.port, { headers: withId(first) }), 401);
      for (const [name, id] of buildIds) expectStatus(`A2 published id (${name}) with the header: gate closed`, await get(server.port, { headers: withId(id) }), 401);
      expectStatus(`A2 the id the files hold now, with the header (${liveName})`, await get(server.port, { headers: withId(now.id) }), liveAuth);
    } finally {
      await stopChecks('A2', server);
    }

    // ---- B. no password: the Host check is all that stands, and the id skips it ----
    console.log('B. no password, untrusted Host header');
    server = await startServer(inst, 'B1', null);
    try {
      const now = filesNow();
      expectStatus('B1 trusted Host, no header: served', await get(server.port), 200);
      expectStatus('B1 untrusted Host, no header: refused', await get(server.port, untrusted), 403);
      for (const [name, id] of buildIds) expectStatus(`B1 untrusted Host + published id (${name}): refused`, await get(server.port, { ...untrusted, headers: withId(id) }), 403);
      expectStatus('B1 untrusted Host + random id: refused', await get(server.port, { ...untrusted, headers: withId(randomId()) }), 403);
      expectStatus(`B1 untrusted Host + the id the files hold now (${liveName})`, await get(server.port, { ...untrusted, headers: withId(now.id) }), liveHost);
    } finally {
      await stopChecks('B1', server);
    }

    // ---- D. the kit's helper and Pi Web's own rotation, one after the other (Pi Web >= 0.25.0) ----
    // Pi Web 0.25.0 rotates the same two files itself (bin/rotate-preview-secrets.js, run by bin/pi-web.js before it
    // starts Next; upstream 0f36ef55) and refuses to start when it cannot. pi-web-start.sh runs the kit's helper first
    // and then starts bin/pi-web.js, so on every start both run, in that order. Neither may undo or block the other:
    // each must accept what the other wrote (the kit writes indented JSON, upstream compact JSON), each must leave both
    // files with one fresh set, and each must still refuse a file it cannot use.
    const upstreamRotate = path.join(inst.pkg, 'bin', 'rotate-preview-secrets.js');
    if (fs.existsSync(upstreamRotate) && inst.helperPresent) {
      console.log("D. the kit's helper and Pi Web's own bin/rotate-preview-secrets.js on the same files");
      const runNode = (args) => new Promise((resolve) => {
        const child = spawn(process.execPath, args, { cwd: inst.work, env: { PATH: '/usr/bin:/bin' }, stdio: ['ignore', 'pipe', 'pipe'] });
        let output = '';
        child.stdout.on('data', (chunk) => { output += chunk; });
        child.stderr.on('data', (chunk) => { output += chunk; });
        child.once('exit', (code) => resolve({ code, output }));
        child.once('error', () => resolve({ code: 'spawn-error', output: '' }));
      });
      const kit = () => runNode([path.join(inst.pa, 'bin', 'pi-web-rotate-preview.mjs'), inst.pkg]);
      const upstream = () => runNode([upstreamRotate]);
      const setNow = () => previewSets(inst.pkg);
      const fresh = (before, after) => after.props !== null && after.manifest !== null
        && KEYS.every((key) => after.props[key] === after.manifest[key])
        && (before === null || KEYS.every((key) => after.props[key] !== before.props[key]));
      let r = await kit();
      const afterKit = setNow();
      expectTrue("D1 the kit's helper rotates (exit 0, its success line)", r.code === 0 && r.output.includes('pi-web-rotate-preview: rotated'));
      expectTrue('D1 both files hold one new set', fresh(null, afterKit) && buildIds.every(([, id]) => afterKit.props.previewModeId !== id));
      r = await upstream();
      const afterUpstream = setNow();
      expectTrue("D2 Pi Web's own rotation accepts the kit's files (exit 0)", r.code === 0);
      expectTrue("D2 it replaces the kit's set with another one, the same in both files", fresh(afterKit, afterUpstream));
      r = await kit();
      const afterKit2 = setNow();
      expectTrue("D3 the kit's helper accepts Pi Web's compact files (exit 0, its success line)", r.code === 0 && r.output.includes('pi-web-rotate-preview: rotated'));
      expectTrue('D3 and replaces that set again, the same in both files', fresh(afterUpstream, afterKit2));
      expectTrue('D3 both files are mode 600 after both writers', [path.join(inst.pkg, '.next', 'prerender-manifest.json'), path.join(inst.pkg, '.next', 'server', 'preview-props.json')].every((file) => mode(file) === '600'));
      // Fail closed, both of them: a server/preview-props.json that is not JSON.
      const propsFile = path.join(inst.pkg, '.next', 'server', 'preview-props.json');
      const kept = fs.readFileSync(propsFile);
      fs.writeFileSync(propsFile, '{ not json');
      try {
        r = await upstream();
        expectTrue("D4 Pi Web's own rotation refuses a malformed server/preview-props.json (exit 1)", r.code === 1 && r.output.includes('Cannot start pi-web safely'));
        r = await kit();
        expectTrue("D4 the kit's helper refuses it too (exit 1, its failure line)", r.code === 1 && r.output.includes('pi-web-rotate-preview: server/preview-props.json is not valid JSON'));
      } finally {
        fs.writeFileSync(propsFile, kept, { mode: 0o600 });
      }
    } else {
      console.log(`D. skipped: Pi Web's own rotation script present: ${fs.existsSync(upstreamRotate)}, kit helper present: ${inst.helperPresent}`);
    }

    // ---- E2. positive control of the drop (Pi Web >= 0.26.1): the same install, Next started directly ----
    // Without bin/pi-web.js and bin/next-server.js nothing drops the header, so the id the files hold must open the
    // password gate there: a 401 for it in A1/A2 is then the launcher's doing and not a test that cannot see a bypass.
    // Not counted when Next does not come up this way (it is not how the kit starts it); counted when it does.
    if (headerDropped) {
      console.log('E2. Next started without the launcher, same install and password (positive control of the drop)');
      const nextBin = path.join(inst.pkg, 'node_modules', 'next', 'dist', 'bin', 'next');
      const port = await freePort();
      const env = { HOME: path.join(inst.work, 'realhome'), PATH: '/usr/bin:/bin', PI_AGENT_HOME: inst.pa, PI_WEB_PASSWORD: password,
        PI_WEB_HOSTNAME: '127.0.0.1', PI_WEB_SKIP_VERSION_CHECK: '1', PI_PASEO_SKIP_STARTUP: '1', NEXT_TELEMETRY_DISABLED: '1' };
      const child = spawn(process.execPath, [nextBin, 'start', '-p', String(port), '-H', '127.0.0.1'], { cwd: inst.pkg, env, stdio: ['ignore', 'pipe', 'pipe'] });
      liveChildren.add(child);
      const state = { output: '', exited: false, exitCode: null };
      const collect = (chunk) => { if (state.output.length < 200_000) state.output += chunk.toString(); };
      child.stdout.on('data', collect);
      child.stderr.on('data', collect);
      child.once('exit', (code, signal) => { state.exited = true; state.exitCode = code ?? signal; liveChildren.delete(child); });
      child.once('error', () => { state.exited = true; state.exitCode = 'spawn-error'; liveChildren.delete(child); });
      if (child.pid) note('E2', [child.pid]);
      const direct = { child, state, port, label: 'E2' };
      const deadline = Date.now() + READY_MS;
      let up = false;
      while (Date.now() < deadline && !state.exited) {
        await sleep(300);
        if ((await get(port, { pathName: '/api/web-auth' })) > 0) { up = true; break; }
      }
      try {
        if (!up) {
          console.log(`E2 not counted: Next did not come up without the launcher (exited: ${state.exited})`);
        } else {
          if (child.pid) note('E2-child', descendants(child.pid));
          const now = filesNow();
          expectStatus('E2 no header: gate closed', await get(port), 401);
          expectStatus('E2 the id the files hold now, with the header, and no launcher to drop it: the gate opens (200)', await get(port, { headers: withId(now.id) }), 200);
        }
      } finally {
        const stopped = await stopServer(direct);
        expectTrue('E2 the direct Next stopped and left no process', stopped.leftover === 0);
      }
    }

    // ---- C. the tree itself was only read ----
    expectTrue("C the tree's own preview files are unchanged (the test worked on a private copy)", fingerprint() === treeBefore);
  } finally {
    if (process.env.PIWEB_KEEP !== '1') removeInstall(inst);
  }
  expectTrue('C no server process of this test is left', [...ours.keys()].every((pid) => !stillRunning(pid)));

  console.log(`${passed} passed, ${failed} failed`);
  return failed === 0 ? 0 : 1;
}

try {
  process.exitCode = await main();
} catch (error) {
  // Only a phrase written in this file is ever printed: an error object could carry file content.
  console.error(`pi-web-preview-live: ${error instanceof SetupError ? error.message : 'the test could not run'}`);
  console.log(`${passed} passed, ${failed} failed`);
  process.exitCode = 2;
}
