#!/usr/bin/env node
// `pi-agent doctor` -- is this install's Omnigent host able to give its conversations their tools?
//
// WHY. Omnigent 0.23.0 (kit 0.2.19) keeps the working files of every Codex, Pi and Antigravity conversation in a
// "bridge folder" below its data directory: <OMNIGENT_DATA_DIR>/<engine>-native/<conversation id>/. Two files
// there decide whether the conversation has Omnigent's own tools (comments, sub-agents, the sys_* tools):
//   tool_relay.json   written by the runner when the conversation starts, with owner-only permissions: the address
//                     and the bearer token of the relay that the engine's MCP server `omnigent` talks to. The runner
//                     removes it when the conversation ends.
//   mcp_startup.json  Codex only: what Codex reported about each MCP server it started
//                     ({"servers": {"omnigent": {"status": "ready", ...}}}).
// Omnigent 0.16.0 built these folders from $HOME/.omnigent. On an install that lets its sessions run with the
// owner's real HOME that path is a LINK to the install's own folder (docs/SESSION-HOME.md), and Omnigent refuses a
// link ("refusing to use ...: is a symlink"): the conversation started without the relay and nothing said so.
// 0.23.0 builds the folders from OMNIGENT_DATA_DIR, which the plugin sets for the host it starts to a real folder.
// This command checks that this is so, on the running host, and that a conversation opened since then has what it
// needs. It is the check that docs/OPERATIONS-GOTCHAS.md section 28 asks for after the one restart of each host.
//
// WHAT IT READS. The checks are read-only throughout; they stop and write nothing (the separate, opt-in mode
// `prune-speech-models` is the only part of this file that removes anything; see USAGE). It starts two programs: the patch step of this kit
// with --check, which writes nothing either (see "the patches of this kit" below), and `getconf CLK_TCK`.
//   - whether the Omnigent patches of this kit are in place (asked of omnigent-apply-patches.py --check under the
//     Omnigent tool's own interpreter), and the newest time at which one of them wrote a file of that Omnigent,
//     against the start of the host: a patch that a running host loads is left by Pi Web for a start at which
//     nothing runs from this Omnigent, so a restart does not by itself put it in place.
//   - the environment of this install's Omnigent host, from /proc/<pid>/environ (Linux): ONLY the variables
//     OMNIGENT_DATA_DIR, OMNIGENT_CONFIG_HOME and HOME are picked out of it, nothing else is kept or printed.
//     The host is the process whose OMNIGENT_CONFIG_HOME is this install's. macOS has no /proc: there the
//     install's own folder is checked instead, and the output says so.
//     TEST-ONLY OVERRIDE: PI_AGENT_DOCTOR_PROC_ROOT=DIR makes it look for the host in DIR instead of /proc, with the
//     same layout (DIR/<pid>/cmdline|environ|stat and DIR/stat). It exists so that tests/pi-agent-doctor.test.mjs can
//     exercise on Linux what a Mac does (no /proc: a DIR that does not exist) and what it does with a host (a planted
//     tree), and so that macOS CI can run the same file. Nothing in an installation sets it; when it is set, the
//     output says so in a NOTE, so that a value left in somebody's environment cannot pass for a real check.
//   - metadata of folders and files (lstat: kind, owner, permissions, size, time).
//   - owner.pid of a bridge folder: the pid of the runner that owns it, to tell a conversation that is open from
//     one that has ended (a number; the runner is alive or it is not). Omnigent writes it in the same step that makes
//     the folder (0.16.0 and 0.23.0 alike, for every engine), so a folder WITHOUT one is not an open conversation:
//     it is what is left of one that ended (an engine can make part of its folder again after the runner removed
//     it, e.g. agy's cache below agy-home) or, for a moment, one being made. Kit 0.2.19 took such a folder that had
//     changed in the last 15 minutes to be open, and reported its missing tool_relay.json as a failure. Such a folder
//     is never judged, and it is the one looked at only when no folder of that engine since the host started has an
//     owner.pid: a newer one does not hide an older conversation that has one. An owner.pid that holds no pid is
//     treated the same way (whether that conversation is open cannot be told; Omnigent keeps such a folder and never
//     removes it). Omnigent 0.23.0 writes owner.pid again, in place, every time it prepares the folder for a turn,
//     which does not move the folder's own time: the time of owner.pid counts as activity of the conversation.
//   - only folders named the way Omnigent names a conversation folder: the first 32 hex digits of a SHA-256. The
//     other entries of an engine folder are Omnigent's own (.locks, and in codex-native process-owners and
//     process-registry.json); kit 0.2.19 judged codex-native/process-owners as a conversation.
//   - mcp_startup.json, parsed; of it only servers.omnigent.status is used (one of four fixed words) and the number
//     of servers. Error texts in it are dropped, they are not printed.
//   - tool_relay.json is NEVER OPENED. It holds a bearer token. Existence, kind, permissions, size and time are all
//     this command says about it (tests/pi-agent-doctor.test.mjs plants a token in one and watches for any open).
//
//   - (0.2.24) whether <data>/pi-paseo/daemon/models/local-speech is there while voice dictation is off: a NOTE that
//     names its size and `pi-agent prune-speech-models`. Paseo's config.json is read for that (only its dictation and
//     voice mode switches are used); nothing is removed by the checks.
//
// USAGE  pi-agent doctor [--json] [--data-dir DIR] [--no-host]
//        pi-agent prune-speech-models [--dry-run] [--yes]   (pi-agent-doctor.mjs prune-speech-models ...): the ONLY mode
//                       of this file that writes; it removes that one folder, see "leftover speech models" below
//   --data-dir D   check this folder instead of the host's OMNIGENT_DATA_DIR (and do not look for the host)
//   --no-host      do not look for the host process; check the install's own folder
//   --recent N     accepted, so that a command line written for kit 0.2.19 still runs, and ignored (a NOTE says so):
//                  it set how recent a folder without owner.pid had to be to count as open, and no such folder does
// EXIT   0 nothing wrong (including: nothing to check yet), 1 a failure was found, 2 wrong usage.
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const SCHEMA = 'pi-agent-doctor/v1';
const ENGINES = [
  { id: 'codex', label: 'Codex', dir: 'codex-native', mcp: true },
  { id: 'pi', label: 'Pi', dir: 'pi-native', mcp: false },
  { id: 'antigravity', label: 'Antigravity', dir: 'antigravity-native', mcp: false },
];
const MCP_WORDS = new Set(['starting', 'ready', 'failed', 'cancelled']);
const HOST_PATTERN = /omnigent( host |\.host\.service_entry)/;   // the same match as pi-agent-session-home's host_pids
const STARTUP_GRACE_MS = 60_000;       // the runner writes the relay, Codex reports its MCP servers, a moment after the start
const BRIDGE_NAME = /^[0-9a-f]{32}$/;  // sha256(id).hexdigest()[:32]: how Omnigent names a conversation folder (see the header)
const USAGE = 'usage: pi-agent doctor [--json] [--data-dir DIR] [--no-host]';
const DEFAULT_PROC_ROOT = '/proc';
const PROC_ROOT_ENV = 'PI_AGENT_DOCTOR_PROC_ROOT';   // TEST ONLY: where the host is looked for instead of /proc (see the header)

export function parseArgs(argv) {
  const opts = { json: false, recentGiven: false, dataDir: '', noHost: false, help: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--json') opts.json = true;
    else if (a === '--no-host') opts.noHost = true;
    else if (a === '-h' || a === '--help') opts.help = true;
    else if (a === '--recent' || a === '--data-dir') {
      const v = argv[++i];
      if (v === undefined || v === '') throw new Error(`${a} needs a value`);
      if (a === '--data-dir') opts.dataDir = v;
      else {
        const n = Number(v);
        if (!Number.isFinite(n) || n < 0) throw new Error('--recent needs a number of minutes');
        opts.recentGiven = true;                   // ignored now (see USAGE in the header)
      }
    } else throw new Error(`unknown argument: ${a}`);
  }
  return opts;
}

const lstatOrNull = p => {
  try { return fs.lstatSync(p); }
  catch (error) { if (error.code === 'ENOENT' || error.code === 'ENOTDIR') return null; return { error: error.code || 'ERR' }; }
};
const octal = mode => '0' + (mode & 0o777).toString(8).padStart(3, '0');
const kindOf = st => st.isSymbolicLink() ? 'link' : st.isDirectory() ? 'directory' : st.isFile() ? 'file'
  : st.isFIFO() ? 'named pipe' : st.isSocket() ? 'socket' : 'special file';
const ago = (ms, now) => {
  const s = Math.max(0, Math.round((now - ms) / 1000));
  return s < 90 ? `${s} s ago` : s < 5400 ? `${Math.round(s / 60)} min ago` : s < 129600 ? `${Math.round(s / 3600)} h ago` : `${Math.round(s / 86400)} days ago`;
};
const stamp = ms => new Date(ms).toISOString().replace('T', ' ').replace(/\..*$/, ' UTC');
const sizeText = n => n < 1024 ? `${n} B` : `${(n / 1024).toFixed(1)} KiB`;

// ---------------------------------------------------------------- the host (Linux: /proc) --------------------
function clockTicks() {
  try { const n = Number(execFileSync('getconf', ['CLK_TCK'], { encoding: 'utf8', timeout: 3000 }).trim()); if (n > 0) return n; } catch {}
  return 100;
}

// Only these three are ever picked out of a process's environment; everything else is dropped as it is read.
function pickEnv(procRoot, pid) {
  const wanted = { OMNIGENT_DATA_DIR: undefined, OMNIGENT_CONFIG_HOME: undefined, HOME: undefined };
  const raw = fs.readFileSync(path.join(procRoot, String(pid), 'environ'));
  let start = 0;
  for (let i = 0; i <= raw.length; i++) {
    if (i === raw.length || raw[i] === 0) {
      if (i > start) {
        const eq = raw.indexOf(0x3d, start);
        if (eq > start && eq < i) {
          const name = raw.toString('latin1', start, eq);
          if (name in wanted && wanted[name] === undefined) wanted[name] = raw.toString('utf8', eq + 1, i);
        }
      }
      start = i + 1;
    }
  }
  return wanted;
}

function startMsOf(procRoot, pid, btime, hz) {
  const stat = fs.readFileSync(path.join(procRoot, String(pid), 'stat'), 'latin1');
  const fields = stat.slice(stat.lastIndexOf(')') + 2).split(' ');   // fields[0] is field 3 (state); starttime is field 22
  const ticks = Number(fields[19]);
  return Number.isFinite(ticks) ? Math.round((btime + ticks / hz) * 1000) : null;
}

const same = (a, b) => { try { return fs.realpathSync(a) === fs.realpathSync(b); } catch { return false; } };

// This install's host: the process "omnigent host" / "omnigent.host.service_entry" whose OMNIGENT_CONFIG_HOME is the
// install's own Omnigent folder. Returns { supported, hosts: [{ pid, startMs, dataDir, home }] }, the newest first.
export function findHosts(piHome, procRoot = DEFAULT_PROC_ROOT) {
  let names;
  try { names = fs.readdirSync(procRoot).filter(n => /^\d+$/.test(n)); }
  catch { return { supported: false, hosts: [] }; }
  let btime = 0;
  try { btime = Number(/^btime (\d+)$/m.exec(fs.readFileSync(path.join(procRoot, 'stat'), 'utf8'))?.[1]); } catch {}
  const hz = clockTicks();
  const ours = path.join(piHome, 'home', '.omnigent');
  const hosts = [];
  for (const pid of names) {
    if (Number(pid) === process.pid) continue;
    try {
      const cmd = fs.readFileSync(path.join(procRoot, pid, 'cmdline')).toString('utf8').replace(/\0/g, ' ');
      if (!HOST_PATTERN.test(cmd)) continue;
      const env = pickEnv(procRoot, pid);
      const cfg = env.OMNIGENT_CONFIG_HOME || (env.HOME ? path.join(env.HOME, '.omnigent') : '');
      if (!cfg || !same(cfg, ours)) continue;
      hosts.push({ pid: Number(pid), startMs: btime ? startMsOf(procRoot, pid, btime, hz) : null, dataDir: env.OMNIGENT_DATA_DIR, home: env.HOME });
    } catch { /* gone, or not ours to read */ }
  }
  hosts.sort((a, b) => (b.startMs ?? 0) - (a.startMs ?? 0));
  return { supported: true, hosts };
}

// ---------------------------------------------------------------- what the plugin installed ------------------
function installedOmnigent(dataRoot) {
  const lib = path.join(dataRoot, 'omnigent-plugin', 'uv', 'tools', 'omnigent', 'lib');
  try {
    for (const py of fs.readdirSync(lib).filter(n => /^python3/.test(n))) {
      const site = path.join(lib, py, 'site-packages');
      for (const name of fs.readdirSync(site)) {
        const m = /^omnigent-(\d[0-9A-Za-z.+!_-]*)\.dist-info$/.exec(name);
        if (m) return { version: m[1], installedMs: fs.statSync(path.join(site, name)).mtimeMs, site };
      }
    }
  } catch {}
  return null;
}

// ---------------------------------------------------------------- the patches of this kit --------------------
// Pi Web writes the patches of this kit (docs/OMNIGENT-PATCHES.md) at its start, before the host starts, and leaves a patch
// that a running host loads for a start at which nothing runs from this Omnigent: a conversation of a native terminal that
// is still open keeps a process of it running across a restart (its MCP relay). (Kit 0.2.19 also let the Linux connection
// service start the host before Pi Web came to the step; the unit now runs the step first, as its ExecStartPre=.)
// Whether the patches are in place is asked of the step itself: --check writes
// nothing and never waits for a host. It runs under the Omnigent tool's own interpreter, as at the start of Pi Web, with -I,
// -B (no bytecode is written; the step runs every patch with -I -B too) and a bare environment. Of its output only the lines
// of the form "[patch] ..." are read: patch names, the problems that the step reports, and of each patch its last line of
// its own, which is added to a problem that the step reports with that patch (a patch that does not apply says why in one
// such line, the contract in the header of the step).
const PATCH_CHECK_TIMEOUT_MS = 60_000;
const PATCH_LINE = /^\[([a-z0-9-]+)\] (.*)$/;
function omnigentPatches(piHome, toolDir) {
  const step = path.join(piHome, 'bin', 'omnigent-apply-patches.py');
  const python = path.join(toolDir, 'bin', 'python');
  if (!fs.existsSync(step)) return { checked: false, why: `the patch step of this kit is not installed (${step})` };
  if (!fs.existsSync(python)) return { checked: false, why: `the Omnigent of the plugin has no interpreter at ${python}` };
  const run = spawnSync(python, ['-I', '-B', step, '--tool-dir', toolDir, '--check', '--strict', '--total-timeout', '45'], {
    encoding: 'utf8', timeout: PATCH_CHECK_TIMEOUT_MS, maxBuffer: 1 << 20,
    env: { PATH: '/usr/bin:/bin', LANG: 'C.UTF-8', LC_ALL: 'C.UTF-8', PYTHONDONTWRITEBYTECODE: '1' } });   // -B: no __pycache__ either
  if (run.error) return { checked: false, why: `the patch step could not be run (${run.error.code || 'error'})` };
  const inPlace = new Set(), missing = new Set(), problems = [], lastWord = new Map();
  for (const line of `${run.stdout || ''}\n${run.stderr || ''}`.split('\n')) {
    const m = PATCH_LINE.exec(line.trim());
    if (!m) continue;
    const [, who, text] = m;
    if (/-- --check, nothing written$/.test(text)) missing.add(who);           // what every patch says when it would write
    else if (/already patched -- no change$/.test(text)) inPlace.add(who);
    else if (who === 'omnigent-apply-patches') {
      if (!/^not everything was applied/.test(text) && !/ has no --check/.test(text)) problems.push(text);
    } else lastWord.set(who, text);                                            // a patch's own line; the last one is kept
  }
  // "omnigent-agy-rpc-port-patch.py: exit status 1" says that the patch did not apply, not why: its own last line does
  // (a version it was not written for, a file it refuses), and the step has passed it on just above. After a crash that
  // line can be an earlier one ("found omnigent ..."), so it is given as its last line, not as the reason.
  const told = problems.map(text => {
    const named = /^([a-z0-9-]+)\.py: /.exec(text);
    const last = named && lastWord.get(named[1]);
    return last ? `${text} (its last line: ${last.length > 240 ? `${last.slice(0, 239)}\u2026` : last})` : text;
  });
  if (run.status !== 0 && told.length === 0) told.push(run.signal ? `it was stopped (${run.signal})` : `it ended with exit status ${run.status}`);
  return { checked: true, inPlace: [...inPlace].sort(), missing: [...missing].sort(), problems: told };
}

// When a patch of this kit last wrote a file of the Omnigent tool: the newest time of the files beside which a patch keeps
// the original as NAME.orig (a function that 0.2.19 inserted and 0.2.20 replaced in place keeps the .orig of 0.2.19).
function newestPatchedMs(site) {
  let newest = 0;
  const walk = dir => {
    let entries = [];
    try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
    for (const entry of entries) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.isFile() && entry.name.endsWith('.orig')) {
        const st = lstatOrNull(full.slice(0, -'.orig'.length));
        if (st && !st.error && st.isFile()) newest = Math.max(newest, st.mtimeMs);
      }
    }
  };
  walk(path.join(site, 'omnigent'));
  return newest;
}

// The runner that owns a bridge folder, from its owner.pid (a number): { pid, alive, writtenMs }; { unusable, writtenMs }
// when there is an owner.pid that names no pid (unusable says why); null when there is no owner.pid.
function ownerOf(dir) {
  const file = path.join(dir, 'owner.pid');
  const st = lstatOrNull(file);
  if (st === null) return null;
  if (st.error) return { unusable: `cannot be examined (${st.error})`, writtenMs: 0 };
  if (!st.isFile()) return { unusable: `is a ${kindOf(st)}, not a file`, writtenMs: st.mtimeMs };
  if (st.size > 32) return { unusable: `holds ${st.size} bytes, more than a pid`, writtenMs: st.mtimeMs };
  let text;
  try { text = fs.readFileSync(file, 'utf8').trim(); }
  catch (error) { return { unusable: `cannot be read (${error.code || 'ERR'})`, writtenMs: st.mtimeMs }; }
  const pid = Number(text);
  if (text === '' || !Number.isInteger(pid) || pid <= 0) return { unusable: text === '' ? 'is empty' : 'holds no pid', writtenMs: st.mtimeMs };
  let alive;
  try { process.kill(pid, 0); alive = true; }
  catch (error) { alive = error.code === 'EPERM'; }   // EPERM: it exists, it is not ours; ESRCH (or a number no pid can be): it is gone
  return { pid, alive, writtenMs: st.mtimeMs };
}

// ---------------------------------------------------------------- the checks -----------------------------------
export function diagnose({ piHome, dataRoot, opts, now = Date.now(), procRoot = DEFAULT_PROC_ROOT, env = process.env }) {
  const checks = [];
  const add = (level, id, text) => checks.push({ level, id, text });
  const uid = typeof process.getuid === 'function' ? process.getuid() : null;
  const report = { schema: SCHEMA, piHome, host: null, dataDir: null, engines: {}, checks, ok: true };

  // --- the host and its OMNIGENT_DATA_DIR
  let hostStartMs = null;
  let dataDir = '';
  let dataDirFrom = 'the install\'s own folder';
  const conventional = path.join(piHome, 'home', '.omnigent');
  if (opts.dataDir) { dataDir = path.resolve(opts.dataDir); dataDirFrom = '--data-dir'; }
  else if (opts.noHost) dataDir = conventional;
  else {
    const found = findHosts(piHome, procRoot);
    if (procRoot !== DEFAULT_PROC_ROOT) add('note', 'proc-root', `${PROC_ROOT_ENV} is set: the host is looked for below ${procRoot}, not in /proc. That setting is for tests only; unset it for a real check.`);
    if (!found.supported) {
      dataDir = conventional;
      add('note', 'host', 'this system has no /proc, so the host process cannot be inspected; the install\'s own folder is checked instead');
    } else if (found.hosts.length === 0) {
      dataDir = conventional;
      add('warn', 'host', 'no Omnigent host of this install is running (is pi-web up? see `pi-agent status`); the install\'s own folder is checked instead, and no conversation can be judged');
    } else {
      const host = found.hosts[0];
      hostStartMs = host.startMs;
      report.host = { pid: host.pid, startedAt: host.startMs ? new Date(host.startMs).toISOString() : null, count: found.hosts.length };
      add('pass', 'host', `the host of this install is running (pid ${host.pid}${host.startMs ? `, started ${ago(host.startMs, now)}` : ''})`);
      if (!host.dataDir) {
        add('fail', 'data-dir-set', 'the host has no OMNIGENT_DATA_DIR: Omnigent then builds its conversation folders below $HOME/.omnigent, which is a link on an install that uses the owner\'s HOME (docs/SESSION-HOME.md), and 0.23.0 refuses a link. Restart pi-web so that the plugin starts the host with the variable set.');
        dataDir = host.home ? path.join(host.home, '.omnigent') : conventional;
        dataDirFrom = 'HOME of the host';
      } else if (!path.isAbsolute(host.dataDir)) {
        add('fail', 'data-dir-set', `OMNIGENT_DATA_DIR of the host is not an absolute path (${host.dataDir})`);
        dataDir = path.resolve(host.dataDir);
        dataDirFrom = 'OMNIGENT_DATA_DIR of the host';
      } else {
        dataDir = host.dataDir;
        dataDirFrom = 'OMNIGENT_DATA_DIR of the host';
        add('pass', 'data-dir-set', 'the host has OMNIGENT_DATA_DIR set, to an absolute path');
      }
    }
  }
  report.dataDir = { path: dataDir, from: dataDirFrom };

  // --- the folder itself: a real directory, ours
  const st = lstatOrNull(dataDir);
  let problem = '';
  if (st === null) problem = 'does not exist';
  else if (st.error) problem = `cannot be examined (${st.error})`;
  else if (st.isSymbolicLink()) {
    let target = '';
    try { target = ` to ${fs.readlinkSync(dataDir)}`; } catch {}
    problem = `is a link${target}: Omnigent 0.23.0 refuses to build conversation folders below a link ("refusing to use ...: is a symlink")`;
  } else if (!st.isDirectory()) problem = `is a ${kindOf(st)}, not a directory`;
  else if (uid !== null && st.uid !== uid) problem = `belongs to uid ${st.uid}, not to this user (${uid}); Omnigent refuses a folder of another user`;
  if (problem) add(st === null && !report.host ? 'warn' : 'fail', 'data-dir', `${dataDir} ${problem}`);
  else {
    add('pass', 'data-dir', `${dataDir} is a real directory of this user (mode ${octal(st.mode)})`);
    if ((st.mode & 0o077) !== 0) add('warn', 'data-dir-mode', `${dataDir} is open to group/others (mode ${octal(st.mode)}); Omnigent sets its conversation folders to 0700 itself, but the folder above them should not be shared`);
  }

  // --- is the host older than the Omnigent that is installed now?
  const installed = installedOmnigent(dataRoot);
  if (installed) {
    report.installed = { version: installed.version, installedAt: new Date(installed.installedMs).toISOString() };
    if (hostStartMs && hostStartMs + 5000 < installed.installedMs) {
      add('warn', 'host-age', `the host started (${stamp(hostStartMs)}) before the plugin's Omnigent ${installed.version} was installed (${stamp(installed.installedMs)}): it still runs what it loaded then. Restart it once: \`pi-agent restart\` (docs/OPERATIONS-GOTCHAS.md section 28).`);
    } else if (hostStartMs) add('pass', 'host-age', `the host started after the plugin's Omnigent ${installed.version} was installed`);
    else add('note', 'installed', `the plugin's own Omnigent is ${installed.version}`);
  } else add('note', 'installed', `no Omnigent of the plugin's own was found below ${path.join(dataRoot, 'omnigent-plugin')}`);

  // --- the patches of this kit: in place, and written before the host started?
  if (installed) {
    const toolDir = path.join(dataRoot, 'omnigent-plugin', 'uv', 'tools', 'omnigent');
    const patches = omnigentPatches(piHome, toolDir);
    report.patches = { checked: patches.checked, inPlace: patches.inPlace ?? [], notInPlace: patches.missing ?? [], problems: patches.problems ?? [] };
    const restart = 'docs/OPERATIONS-GOTCHAS.md section 28, "The one restart"';
    if (!patches.checked) add('note', 'patches', `the Omnigent patches of this kit were not checked: ${patches.why}`);
    else {
      const n = patches.missing.length;
      if (patches.problems.length) add('warn', 'patches', `asked whether the Omnigent patches of this kit are in place, the patch step reported a problem: ${patches.problems.slice(0, 2).join('; ')}`);
      if (n) {
        add('warn', 'patches', `${n === 1 ? 'an Omnigent patch' : `${n} Omnigent patches`} of this kit ${n === 1 ? 'is' : 'are'} not in place yet (${patches.missing.join(', ')}): `
          + 'Pi Web writes them at a start at which nothing runs from this Omnigent. A conversation of a native terminal (Claude, Codex, Antigravity) that is '
          + 'still open keeps a process of it running across a restart; Pi Web\'s log then says '
          + `"NOT applied now". Close those conversations, then restart (${restart})`);
      } else if (!patches.problems.length) {
        add('pass', 'patches', `the Omnigent patches of this kit are in place (${patches.inPlace.length})`);
        const newest = newestPatchedMs(installed.site);
        if (newest) report.patches.writtenAt = new Date(newest).toISOString();
        if (newest && hostStartMs && hostStartMs + 5000 < newest) {
          add('warn', 'patches-age', `the host started (${stamp(hostStartMs)}) before the Omnigent patches were last written (${stamp(newest)}): it runs what it loaded at its start until it is restarted (${restart})`);
        } else if (newest && hostStartMs) add('pass', 'patches-age', 'the host started after the Omnigent patches were written');
      }
    }
  }

  // --- the newest conversation of each engine
  if (opts.recentGiven) add('note', 'recent', '--recent is ignored: whether a conversation is open is read from the runner named in its owner.pid, which Omnigent writes in every conversation folder it makes');
  for (const engine of ENGINES) {
    const root = path.join(dataDir, engine.dir);
    const info = { root, conversation: null };
    report.engines[engine.id] = info;
    const again = `Open one in ${engine.label} and run this again while it is open.`;
    const rs = lstatOrNull(root);
    if (rs === null) { add('note', `${engine.id}-none`, `${engine.label}: no conversation yet (there is no ${engine.dir} folder). ${again}`); continue; }
    if (rs.error || rs.isSymbolicLink() || !rs.isDirectory() || (uid !== null && rs.uid !== uid)) {
      add('fail', `${engine.id}-root`, `${engine.label}: ${root} ${rs.error ? `cannot be examined (${rs.error})` : rs.isSymbolicLink() ? 'is a link' : !rs.isDirectory() ? `is a ${kindOf(rs)}` : `belongs to uid ${rs.uid}`}: Omnigent refuses to use it`);
      continue;
    }
    let names = [];
    try { names = fs.readdirSync(root); } catch (error) { add('fail', `${engine.id}-root`, `${engine.label}: ${root} cannot be listed (${error.code})`); continue; }
    const rows = [];
    for (const name of names) {
      if (!BRIDGE_NAME.test(name)) continue;            // Omnigent's own: .locks, process-owners, process-registry.json
      const dir = path.join(root, name);
      const ds = lstatOrNull(dir);
      if (!ds || ds.error || !ds.isDirectory()) continue;
      const relay = lstatOrNull(path.join(dir, 'tool_relay.json'));
      const relayMs = relay && !relay.error && relay.isFile() ? relay.mtimeMs : 0;
      const owner = ownerOf(dir);
      // its last activity: the folder, its relay, and its owner.pid, which Omnigent writes again in place at every turn (the
      // folder's own time does not move then): a conversation resumed since the host started is one of the current ones
      rows.push({ name, dir, dirStat: ds, relay, owner, activityMs: Math.max(ds.mtimeMs, relayMs, owner?.writtenMs ?? 0) });
    }
    const current = rows.filter(r => hostStartMs === null || r.activityMs >= hostStartMs);
    const older = rows.length - current.length;
    if (current.length === 0) {
      add('note', `${engine.id}-none`, `${engine.label}: no conversation ${hostStartMs ? `since the host started${older ? ` (${older} older ${older === 1 ? 'one is' : 'ones are'} not judged)` : ''}` : 'yet'}. ${again}`);
      continue;
    }
    // the one that is open and newest; failing that, the newest one whose owner.pid names a runner (it has ended); a folder
    // without a usable owner.pid only when there is no other: it is never open, and it is not judged (see the header)
    const known = r => Boolean(r.owner && !r.owner.unusable);
    const rank = r => (r.owner?.alive === true ? 2 : known(r) ? 1 : 0);
    current.sort((a, b) => (rank(b) - rank(a)) || (b.activityMs - a.activityMs));
    const row = current[0];
    // open: the runner named in its owner.pid is alive
    const open = Boolean(row.owner?.alive);
    const idText = row.name.length > 8 ? `${row.name.slice(0, 8)}...` : row.name;
    const state = open ? 'open' : known(row) ? 'ended' : row.owner ? 'owner.pid unusable' : 'no owner.pid';
    const where = `${engine.label} conversation ${idText} (${state}, active ${ago(row.activityMs, now)})`;
    info.conversation = { id: row.name.slice(0, 8), lastActivity: new Date(row.activityMs).toISOString(), open, ownerKnown: known(row), considered: current.length };
    if (!known(row)) {
      add('note', `${engine.id}-owner`, row.owner
        ? `${where}: its owner.pid ${row.owner.unusable}, so whether this conversation is open cannot be told; it is not judged (Omnigent keeps such a folder and never removes it). ${again}`
        : `${where} has no owner.pid. Omnigent writes one when it makes a conversation folder, so this is what is left of a conversation that ended (an engine can make part of its folder again afterwards), or one being made at this moment; it is not judged. ${again}`);
      continue;
    }
    const newer = current.filter(r => !known(r) && r.activityMs > row.activityMs).length;
    if (newer) add('note', `${engine.id}-unowned`, `${engine.label}: ${newer} newer folder${newer === 1 ? '' : 's'} without a usable owner.pid ${newer === 1 ? 'is' : 'are'} not judged: what is left of a conversation that ended, or one being made at this moment`);
    const starting = open && now - row.owner.writtenMs < STARTUP_GRACE_MS;

    // tool_relay.json: look at it, never open it
    const rel = row.relay;
    const relayInfo = { present: false };
    info.relay = relayInfo;
    if (rel === null) {
      if (!open) add('note', `${engine.id}-relay`, `${where} has no tool_relay.json; the runner removes it when a conversation ends. ${again}`);
      else if (starting) add('note', `${engine.id}-relay`, `${where} has no tool_relay.json yet; it is only a moment old. Run this again.`);
      else add('fail', `${engine.id}-relay`, `${where} has no tool_relay.json: this conversation's engine has no Omnigent tools. The usual cause is that the runner could not build its folder (its log, below the data directory, says "refusing to use ...").`);
    } else if (rel.error) {
      add('fail', `${engine.id}-relay`, `${where}: tool_relay.json cannot be examined (${rel.error})`);
    } else if (!rel.isFile()) {
      add('fail', `${engine.id}-relay`, `${where}: tool_relay.json is a ${kindOf(rel)}, not a file that the runner wrote`);
    } else {
      Object.assign(relayInfo, { present: true, mode: octal(rel.mode), bytes: rel.size, modifiedAt: new Date(rel.mtimeMs).toISOString() });
      if (rel.size === 0) add('fail', `${engine.id}-relay`, `${where}: tool_relay.json is empty`);
      else {
        add('pass', `${engine.id}-relay`, `${where} has tool_relay.json (mode ${octal(rel.mode)}, ${sizeText(rel.size)}, written ${ago(rel.mtimeMs, now)})`);
        if ((rel.mode & 0o077) !== 0) add('warn', `${engine.id}-relay-mode`, `${engine.label}: tool_relay.json is open to group/others (mode ${octal(rel.mode)}); Omnigent writes it with 0600 and it holds a token`);
        if (uid !== null && rel.uid !== uid) add('warn', `${engine.id}-relay-owner`, `${engine.label}: tool_relay.json belongs to uid ${rel.uid}, not to this user`);
      }
    }

    // mcp_startup.json (Codex): the status word of the server `omnigent`, nothing else
    if (engine.mcp) {
      const mp = path.join(row.dir, 'mcp_startup.json');
      const ms = lstatOrNull(mp);
      const mcpInfo = { present: false };
      info.mcpStartup = mcpInfo;
      if (ms === null) {
        if (open && !starting) add('fail', 'codex-mcp', `${where} has no mcp_startup.json: Codex has not reported that the MCP server omnigent started`);
        else add('note', 'codex-mcp', `${where} has no mcp_startup.json${open ? ' yet (Codex reports it a moment after the start); run this again' : ''}`);
      } else if (ms.error || !ms.isFile()) {
        add('fail', 'codex-mcp', `${where}: mcp_startup.json ${ms.error ? `cannot be examined (${ms.error})` : `is a ${kindOf(ms)}, not a file`}`);
      } else {
        let servers = null;
        try { servers = ms.size <= 1_000_000 ? JSON.parse(fs.readFileSync(mp, 'utf8'))?.servers : null; } catch { servers = null; }
        if (!servers || typeof servers !== 'object' || Array.isArray(servers)) {
          add('fail', 'codex-mcp', `${where}: mcp_startup.json cannot be read as Codex's MCP startup record`);
        } else {
          const count = Object.keys(servers).length;
          const word = servers.omnigent && typeof servers.omnigent === 'object' ? servers.omnigent.status : undefined;
          Object.assign(mcpInfo, { present: true, servers: count, omnigent: MCP_WORDS.has(word) ? word : (word === undefined ? null : 'unknown') });
          const plural = `${count} server${count === 1 ? '' : 's'}`;
          if (word === 'ready') add('pass', 'codex-mcp', `${where}: the MCP server omnigent is ready (mcp_startup.json, ${plural} reported)`);
          else if (word === 'starting') add(open && !starting ? 'fail' : 'warn', 'codex-mcp', open && !starting ? `${where}: the MCP server omnigent is still "starting"` : `${where}: the MCP server omnigent is still starting; run this again in a moment`);
          else if (word === 'failed') add('fail', 'codex-mcp', `${where}: the MCP server omnigent failed to start (the reason is in mcp_startup.json and the runner log; it is not printed here)`);
          else if (word === 'cancelled') add('warn', 'codex-mcp', `${where}: the start of the MCP server omnigent was cancelled (the conversation was stopped early?); open a new one`);
          else if (word === undefined) add(open && !starting ? 'fail' : 'warn', 'codex-mcp', `${where}: mcp_startup.json does not list the MCP server omnigent (${plural} listed)`);
          else add('fail', 'codex-mcp', `${where}: mcp_startup.json gives the MCP server omnigent a status that Omnigent does not define`);
        }
      }
    }
  }

  // --- speech models that an earlier Agent Connect downloaded and nothing reads now (a hint, never removed here)
  const speech = scanSpeechModels(dataRoot);
  if (speech.exists && !speech.problem) {
    const state = dictationState(path.join(dataRoot, 'pi-paseo', 'daemon'), env);
    report.speechModels = { path: speech.path, bytes: speech.bytes, files: speech.files, dictationOff: state.off };
    if (state.off && !state.voiceOn) add('note', 'speech-models', `${speech.path} holds ${bytesText(speech.bytes)} of Paseo speech models that an earlier Agent Connect downloaded; voice dictation is off, so nothing reads them. To free the space, run \`pi-agent prune-speech-models\` (it shows the size and asks first; README "語音聽寫").`);
  }

  report.ok = !checks.some(c => c.level === 'fail');
  return report;
}

// ---------------------------------------------------------------- leftover speech models (0.2.24) ---------------
// Paseo 0.18.1 turns voice dictation on unless told otherwise and its first start downloads the local speech model
// (about 630 MB) into <PASEO_HOME>/models/local-speech; PASEO_HOME is <data>/pi-paseo/daemon. Agent Connect
// 0.1.32-antigravity.0 (native 0.2.23) writes features.dictation.enabled=false when the owner set no value, but it
// does not remove models that an earlier Agent Connect downloaded. `pi-agent prune-speech-models` removes that one
// folder, only when the owner asks, and only when dictation is off; the doctor's checks above stay read-only and
// only point to it (a NOTE, when the folder is there and dictation is off).
//
// What decides "off" is what Paseo itself reads (speech-config-resolver.js of 0.18.1): PASEO_DICTATION_ENABLED in the
// environment first, then features.dictation.enabled of <PASEO_HOME>/config.json; a value that is not one of its
// boolean words, or no value at all, means ON (Paseo's default). The environment looked at is this command's own (the
// daemon of a native install gets no such variable from the kit). Voice mode reads the same models: an explicit
// PASEO_VOICE_MODE_ENABLED or features.voiceMode.enabled that turns it on refuses as well.
//
// What it touches: <data>/pi-paseo/daemon/models/local-speech and what is in it, nothing else (not models/ itself,
// not a folder that PASEO_LOCAL_MODELS_DIR or providers.local.modelsDir names). Every folder on the way from <data>
// must be a real folder of this user, not a link; everything inside must belong to this user and be on the same file
// system; a link inside is removed as a link, never followed. It shows the size first and removes only after the
// owner types "yes" (or gave --yes); --dry-run shows and removes nothing.
const SPEECH_PARTS = ['pi-paseo', 'daemon', 'models', 'local-speech'];
const PASEO_TRUE = new Set(['1', 'true', 'yes', 'y', 'on']);     // OptionalBooleanFlagSchema of Paseo 0.18.1
const PASEO_FALSE = new Set(['0', 'false', 'no', 'n', 'off']);
const PRUNE_USAGE = 'usage: pi-agent prune-speech-models [--dry-run] [--yes]';
const paseoFlag = value => {
  if (typeof value === 'boolean') return value;
  if (typeof value !== 'string') return undefined;
  const v = value.trim().toLowerCase();
  return PASEO_TRUE.has(v) ? true : PASEO_FALSE.has(v) ? false : undefined;
};
const defined = value => value !== undefined && value !== null;
export const bytesText = n => n >= 1e9 ? `${(n / 1e9).toFixed(2)} GB` : n >= 1e6 ? `${(n / 1e6).toFixed(1)} MB` : n >= 1e3 ? `${(n / 1e3).toFixed(1)} kB` : `${n} B`;

// Is dictation off for this install's Paseo? { off: boolean, why: string, voiceOn: boolean }
export function dictationState(paseoHome, env = process.env) {
  const file = path.join(paseoHome, 'config.json');
  let config = null;
  const st = lstatOrNull(file);
  if (st && !st.error && st.isFile()) {
    try { config = st.size <= 4_000_000 ? JSON.parse(fs.readFileSync(file, 'utf8')) : null; } catch { config = null; }
    if (!config || typeof config !== 'object' || Array.isArray(config)) return { off: false, why: `${file} cannot be read as Paseo's settings, so whether dictation is off cannot be told` };
  } else if (st !== null) return { off: false, why: `${file} is not a regular file, so whether dictation is off cannot be told` };
  const features = config && typeof config.features === 'object' && config.features ? config.features : {};
  const voiceEnv = env.PASEO_VOICE_MODE_ENABLED;
  const voiceValue = defined(voiceEnv) ? voiceEnv : features.voiceMode?.enabled;
  const voiceOn = paseoFlag(voiceValue) === true;
  const envValue = env.PASEO_DICTATION_ENABLED;
  if (defined(envValue)) {
    const flag = paseoFlag(envValue);
    if (flag === false) return { off: true, why: 'PASEO_DICTATION_ENABLED turns voice dictation off', voiceOn };
    return { off: false, why: `PASEO_DICTATION_ENABLED is set${flag === true ? ' to on' : ' to a value Paseo does not read as off'}, so voice dictation is on`, voiceOn };
  }
  if (!config) return { off: false, why: `there is no ${file} yet, and Paseo's default is dictation on (start Agent Connect once: it writes features.dictation.enabled=false when no value is set)`, voiceOn };
  const value = features.dictation?.enabled;
  const flag = paseoFlag(value);
  if (flag === false) return { off: true, why: 'features.dictation.enabled is false in Paseo\'s settings', voiceOn };
  if (flag === true) return { off: false, why: 'voice dictation is on (features.dictation.enabled is true in Paseo\'s settings): the models are in use', voiceOn };
  return { off: false, why: `features.dictation.enabled is ${defined(value) ? 'not a value Paseo reads as off' : 'not set'} in Paseo's settings, and Paseo's default is dictation on`, voiceOn };
}

// The folder and what is in it. { path, exists, problem, files, bytes, dirs }
export function scanSpeechModels(dataRoot) {
  const uid = typeof process.getuid === 'function' ? process.getuid() : null;
  const target = path.join(dataRoot, ...SPEECH_PARTS);
  const result = { path: target, exists: false, problem: '', files: 0, dirs: 0, bytes: 0 };
  let ds;
  try { ds = fs.statSync(dataRoot); } catch (error) { if (error.code === 'ENOENT') return result; result.problem = `${dataRoot} cannot be examined (${error.code})`; return result; }
  if (!ds.isDirectory()) { result.problem = `${dataRoot} is not a directory`; return result; }
  let at = dataRoot;
  let rootStat = null;
  for (const part of SPEECH_PARTS) {
    at = path.join(at, part);
    const st = lstatOrNull(at);
    if (st === null) return result;                                  // not there: nothing to remove
    if (st.error) { result.problem = `${at} cannot be examined (${st.error})`; return result; }
    if (st.isSymbolicLink()) { result.problem = `${at} is a link; nothing below a link is removed`; result.exists = true; return result; }
    if (!st.isDirectory()) { result.problem = `${at} is a ${kindOf(st)}, not a directory`; result.exists = part === 'local-speech'; return result; }
    if (uid !== null && st.uid !== uid) { result.problem = `${at} belongs to uid ${st.uid}, not to this user`; result.exists = part === 'local-speech'; return result; }
    rootStat = st;
  }
  result.exists = true;
  const stack = [target];
  while (stack.length) {
    const dir = stack.pop();
    let names;
    try { names = fs.readdirSync(dir); } catch (error) { result.problem = `${dir} cannot be listed (${error.code})`; return result; }
    for (const name of names) {
      const p = path.join(dir, name);
      const st = lstatOrNull(p);
      if (st === null) continue;
      if (st.error) { result.problem = `${p} cannot be examined (${st.error})`; return result; }
      if (uid !== null && st.uid !== uid) { result.problem = `${p} belongs to uid ${st.uid}, not to this user`; return result; }
      if (st.dev !== rootStat.dev) { result.problem = `${p} is on another file system (a mount point)`; return result; }
      if (st.isDirectory()) { result.dirs++; stack.push(p); }
      else { result.files++; result.bytes += st.isSymbolicLink() ? 0 : st.size; }
    }
  }
  return result;
}

function readConfirmation() {
  const buf = Buffer.alloc(256);
  let text = '';
  for (;;) {
    let n;
    try { n = fs.readSync(0, buf, 0, buf.length, null); }
    catch (error) {
      if (error.code === 'EAGAIN') { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 50); continue; }
      if (error.code === 'EOF') return text;
      return null;
    }
    if (n === 0) return text;
    text += buf.toString('utf8', 0, n);
    if (text.includes('\n') || text.length > 64) return text;
  }
}

export function pruneSpeechModels(argv, env = process.env, out = process.stdout, err = process.stderr, confirm = readConfirmation) {
  const opts = { dryRun: false, yes: false };
  for (const a of argv) {
    if (a === '--dry-run') opts.dryRun = true;
    else if (a === '--yes' || a === '-y') opts.yes = true;
    else if (a === '-h' || a === '--help') {
      out.write(`${PRUNE_USAGE}\n`
        + 'Removes the Paseo speech models that an earlier Agent Connect downloaded ($PI_AGENT_HOME/data/pi-paseo/daemon/models/local-speech),\n'
        + 'and nothing else, when voice dictation is off. It shows the size first and asks you to type yes (--yes: do not ask;\n'
        + '--dry-run: only show). Turning dictation on again later downloads them again. Exit 0: removed, nothing to remove or\n'
        + 'only shown; 1: refused or not confirmed; 2: wrong usage.\n');
      return 0;
    } else { err.write(`pi-agent prune-speech-models: unknown argument: ${a}\n${PRUNE_USAGE}\n`); return 2; }
  }
  if (!env.PI_AGENT_HOME || !fs.existsSync(env.PI_AGENT_HOME)) { err.write('pi-agent prune-speech-models: PI_AGENT_HOME is not set or does not exist (run it as `pi-agent prune-speech-models`)\n'); return 2; }
  const dataRoot = env.PI_AGENT_DATA_DIR || path.join(env.PI_AGENT_HOME, 'data');
  const scan = scanSpeechModels(dataRoot);
  if (!scan.exists && !scan.problem) { out.write(`Nothing to remove: there is no ${scan.path}.\n`); return 0; }
  if (scan.problem) { err.write(`pi-agent prune-speech-models: refused, nothing removed: ${scan.problem}.\n`); return 1; }
  const state = dictationState(path.join(dataRoot, 'pi-paseo', 'daemon'), env);
  if (!state.off) { err.write(`pi-agent prune-speech-models: refused, nothing removed: ${state.why}. Turn voice dictation off first if you want the space back.\n`); return 1; }
  if (state.voiceOn) { err.write('pi-agent prune-speech-models: refused, nothing removed: Paseo\'s voice mode is turned on (PASEO_VOICE_MODE_ENABLED or features.voiceMode.enabled) and uses the same models.\n'); return 1; }
  out.write(`${scan.path}\n  ${bytesText(scan.bytes)} (${scan.bytes} bytes) in ${scan.files} file${scan.files === 1 ? '' : 's'}: Paseo speech models that an earlier Agent Connect downloaded.\n`
    + `  Voice dictation is off (${state.why}), so nothing reads them. If you turn it on again, Paseo downloads them again (about 630 MB).\n`);
  if (opts.dryRun) { out.write('--dry-run: nothing removed.\n'); return 0; }
  if (!opts.yes) {
    out.write('Type yes to remove this folder: ');
    const answer = confirm();
    let tty = false;
    try { tty = fs.isatty(0); } catch {}
    if (!tty) out.write('\n');                     // a terminal has echoed the Enter already; a pipe has not
    if (answer === null || answer.trim() !== 'yes') { out.write('Not confirmed; nothing removed.\n'); return 1; }
  }
  // look again right before: the same folder, still ours, still off
  const again = scanSpeechModels(dataRoot);
  const stillOff = dictationState(path.join(dataRoot, 'pi-paseo', 'daemon'), env);
  if (!again.exists || again.problem || !stillOff.off || stillOff.voiceOn) { err.write(`pi-agent prune-speech-models: refused, nothing removed: the folder or the dictation setting changed while waiting${again.problem ? ` (${again.problem})` : ''}.\n`); return 1; }
  try { fs.rmSync(again.path, { recursive: true }); }
  catch (error) { err.write(`pi-agent prune-speech-models: removing ${again.path} failed part way (${error.code || error.message}); run it again.\n`); return 1; }
  out.write(`Removed ${again.path} (${bytesText(again.bytes)}).\n`);
  return 0;
}

const GLYPH = { pass: 'PASS', warn: 'WARN', fail: 'FAIL', note: 'NOTE' };

export function render(report) {
  const lines = ['pi-agent doctor: Omnigent conversation folders and their tool relay'];
  if (report.dataDir) lines.push(`  data directory: ${report.dataDir.path} (${report.dataDir.from})`);
  for (const c of report.checks) lines.push(`  ${GLYPH[c.level]}  ${c.text}`);
  const fails = report.checks.filter(c => c.level === 'fail').length;
  const judged = report.checks.some(c => /-relay$/.test(c.id) && c.level === 'pass');
  lines.push('');
  if (fails) lines.push(`RESULT: ${fails} problem${fails === 1 ? '' : 's'} found. What it means and what to do: docs/OPERATIONS-GOTCHAS.md section 28.`);
  else if (report.checks.some(c => c.level === 'warn')) lines.push('RESULT: nothing failed, but see the WARN lines.');
  else if (!judged) lines.push('RESULT: nothing to judge yet. Open a conversation in each engine and run this again while it is open.');
  else lines.push('RESULT: ok');
  return lines.join('\n') + '\n';
}

export function main(argv = process.argv.slice(2), env = process.env, out = process.stdout, err = process.stderr) {
  if (argv[0] === 'prune-speech-models') return pruneSpeechModels(argv.slice(1), env, out, err);   // the one mode that writes
  let opts;
  try { opts = parseArgs(argv); }
  catch (error) { err.write(`pi-agent-doctor: ${error.message}\n${USAGE}\n`); return 2; }
  if (opts.help) {
    out.write(`${USAGE}\n`
      + 'Checks that the Omnigent host of this install builds its conversation folders in a real directory and that\n'
      + 'the newest Codex, Pi and Antigravity conversation has tool_relay.json (and Codex: the MCP server omnigent\n'
      + 'ready). Read-only; tool_relay.json is never opened. Exit 0: nothing wrong, 1: a failure, 2: wrong usage.\n');
    return 0;
  }
  if (!env.PI_AGENT_HOME || !fs.existsSync(env.PI_AGENT_HOME)) { err.write('pi-agent-doctor: PI_AGENT_HOME is not set or does not exist (run it as `pi-agent doctor`)\n'); return 2; }
  const piHome = env.PI_AGENT_HOME;
  const dataRoot = env.PI_AGENT_DATA_DIR || path.join(piHome, 'data');
  const procRoot = env[PROC_ROOT_ENV] ? path.resolve(env[PROC_ROOT_ENV]) : DEFAULT_PROC_ROOT;
  const report = diagnose({ piHome, dataRoot, opts, procRoot, env });
  out.write(opts.json ? JSON.stringify(report, null, 2) + '\n' : render(report));
  return report.ok ? 0 : 1;
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url))) {
  process.exitCode = main();
}
