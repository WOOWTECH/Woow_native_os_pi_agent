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
// WHAT IT READS. Read-only throughout; it starts, stops and writes nothing.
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
// USAGE  pi-agent doctor [--json] [--data-dir DIR] [--no-host]
//   --data-dir D   check this folder instead of the host's OMNIGENT_DATA_DIR (and do not look for the host)
//   --no-host      do not look for the host process; check the install's own folder
//   --recent N     accepted, so that a command line written for kit 0.2.19 still runs, and ignored (a NOTE says so):
//                  it set how recent a folder without owner.pid had to be to count as open, and no such folder does
// EXIT   0 nothing wrong (including: nothing to check yet), 1 a failure was found, 2 wrong usage.
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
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
        if (m) return { version: m[1], installedMs: fs.statSync(path.join(site, name)).mtimeMs };
      }
    }
  } catch {}
  return null;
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
export function diagnose({ piHome, dataRoot, opts, now = Date.now(), procRoot = DEFAULT_PROC_ROOT }) {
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

  report.ok = !checks.some(c => c.level === 'fail');
  return report;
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
  const report = diagnose({ piHome, dataRoot, opts, procRoot });
  out.write(opts.json ? JSON.stringify(report, null, 2) + '\n' : render(report));
  return report.ok ? 0 : 1;
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url))) {
  process.exitCode = main();
}
