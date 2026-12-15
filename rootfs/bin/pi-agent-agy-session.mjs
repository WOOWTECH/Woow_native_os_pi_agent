#!/usr/bin/env node
// Called before agy starts. Only global settings or a verified Omnigent session may
// be synchronized; arbitrary caller-provided Gemini dirs are never modified.
// agy starts whatever happens here, so a refusal is one line, not a stack trace.
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const args = process.argv.slice(2);
// What starts no conversation needs nothing shared and must not initialize user state:
// questions about agy, and its commands except `acp` and `remote-control`. On a Mac where
// nobody signed in, Omnigent asks `agy models` several times a minute.
const QUESTIONS = ['--version', '-v', '-V', '--help', '-h'];
const COMMANDS = ['agent', 'agents', 'changelog', 'conversations', 'help', 'install', 'mcp',
  'mic-serve', 'models', 'plugin', 'plugins', 'update', 'usage'];
if (COMMANDS.includes(args[0]) || (args.length && args.every(a => QUESTIONS.includes(a)))) process.exit(0);
const flags = args.filter(a => a.startsWith('--gemini_dir='));
if (flags.length > 1 || args.some(a => a === '--gemini_dir')) process.exit(0);
const home = process.env.HOME;
const install = process.env.PI_AGENT_HOME;
if (!home || !install || !path.isAbsolute(home)) process.exit(0);
function ownDir(p) {
  const s = fs.lstatSync(p);
  return s.isDirectory() && !s.isSymbolicLink() && (process.getuid === undefined || s.uid === process.getuid());
}
function ownFile(p) {
  const s = fs.lstatSync(p);
  return s.isFile() && !s.isSymbolicLink() && s.nlink === 1 && (process.getuid === undefined || s.uid === process.getuid());
}
const read = p => fs.readFileSync(p, 'utf8');
let session;
if (flags.length) {
  const root = path.join(home, '.omnigent', 'antigravity-native');
  const dir = flags[0].slice('--gemini_dir='.length);
  if (!path.isAbsolute(dir) || path.normalize(dir) !== dir) process.exit(0);
  const relative = path.relative(root, dir).split(path.sep);
  if (relative.length !== 3 || !/^[a-f0-9]{32}$/.test(relative[0]) || relative[1] !== 'agy-home' || relative[2] !== '.gemini') process.exit(0);
  const bridge = path.join(root, relative[0]), configDir = path.join(dir, 'config');
  const file = path.join(configDir, 'mcp_config.json');
  const dirs = [root, bridge, path.join(bridge, 'agy-home'), dir, configDir];
  try {
    if (!dirs.every(ownDir) || !ownFile(file) || !ownFile(path.join(bridge, 'bridge.json'))) process.exit(0);
  } catch { process.exit(0); }
  const before = read(file);
  let relay;
  try { relay = JSON.parse(before)?.mcpServers?.omnigent; } catch { process.exit(0); }
  if (!relay || !Array.isArray(relay.args) || relay.args.length !== 6 ||
      relay.args[0] !== '-I' || relay.args[1] !== '-m' || relay.args[2] !== 'omnigent.harnesses.claude_native.bridge' ||
      relay.args[3] !== 'serve-mcp' || relay.args[4] !== '--bridge-dir' || path.resolve(relay.args[5]) !== path.resolve(bridge) ||
      relay.env?.HOME !== home || typeof relay.command !== 'string' || !path.isAbsolute(relay.command)) process.exit(0);
  session = { dir, file, before, dirs };
}
// Loading the Pi SDK takes some 3 s on a laptop and several times that on a small board,
// and Agent Connect gives `agy acp` 10 s in all. An Omnigent conversation waits for it: only
// this launch puts the shared tools into its private settings folder. Any other launch
// leaves the work to a second process (IN_BACKGROUND) and waits 3 s at most, for that and
// for other launches together, and only where ~/.gemini does not have the shared tools yet.
const IN_BACKGROUND = process.env.PI_AGENT_AGY_SHARING === 'background';
let patience = 3_000;
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
async function unlessBusy(step) {
  if (session || IN_BACKGROUND) patience = 10_000; // at every step
  for (;; patience -= 250) {
    const result = await step();
    if (!result?.busy) return result;
    if (patience <= 0) throw Error('another launch is updating the shared skills and MCP at this moment');
    await pause(250);
  }
}
// Detached, because Agent Connect ends a start that takes too long, and silent once agy is
// there: the terminal is agy's then.
async function inBackground(shared) {
  const child = spawn(process.execPath, ['--no-warnings', fileURLToPath(import.meta.url)], { cwd: '/', detached: true,
    env: { ...process.env, PI_AGENT_AGY_SHARING: 'background' }, stdio: ['ignore', 'ignore', shared ? 'ignore' : 'pipe'] });
  const end = once(child, 'close');
  end.catch(() => {}); // the same failure as in the next line
  await once(child, 'spawn');
  if (shared) return;
  let said = '';
  child.stderr.on('data', chunk => { said += chunk; });
  const [code] = await Promise.race([end, pause(patience).then(() => ['late'])]);
  if (said) console.error(said.trimEnd());
  if (code === 'late') console.error('pi-agent: Pi\'s skills and MCP servers are still being prepared; agy should have them the next time it starts');
  else if (code !== 0) process.exit(1);
}
// The shared runtime edits this file but reads only plain JSON. agy itself can
// leave it empty (seen on three hosts): that holds nothing of anybody's, so it
// becomes {}, and a missing one is made here, before agy can. Anything else the
// runtime cannot read stays as it is, and is named here, because its own error
// does not say which file it means and would come from the second process.
const isObject = value => typeof value === 'object' && value !== null && !Array.isArray(value);
function plainJson(file) {
  let text = '';
  try { text = read(file); }
  catch (e) {
    if (e.code !== 'ENOENT') throw e;
    fs.mkdirSync(path.dirname(file), { recursive: true });
  }
  if (!text.trim()) { fs.writeFileSync(file, '{}\n', { mode: 0o600 }); return {}; }
  let data;
  try { data = JSON.parse(text); }
  catch { throw Error(`${file} is not plain JSON (comments or trailing commas?), so it was left alone`); }
  if (isObject(data) && (data.mcpServers === undefined || isObject(data.mcpServers))) return data;
  throw Error(`${file} has no usable "mcpServers" object, so it was left alone`);
}
async function share() {
  // Never write through a symlink for the global root, config directory or file.
  // Omnigent's own optional symlinks to global skill directories remain intact.
  const globalDir = path.join(home, '.gemini'), globalConfig = path.join(globalDir, 'config', 'mcp_config.json');
  for (const [p, own] of [[globalDir, ownDir], [path.join(globalDir, 'config'), ownDir], [globalConfig, ownFile]]) {
    let safe = true;
    try { safe = own(p); } catch (e) { if (e.code !== 'ENOENT') throw e; }
    if (!safe) throw Error(`${p} is a link or not yours, so it was left alone`);
  }
  const bundle = path.join(install, 'shared-runtime');
  if (!fs.existsSync(path.join(bundle, 'src/distribution.mjs'))) return;
  if (!fs.existsSync(path.join(bundle, 'src/antigravity.mjs'))) {
    console.error('pi-agent: shared runtime lacks Antigravity support; install the coordinated shared-runtime candidate');
    return;
  }
  const moduleAt = p => import(pathToFileURL(path.join(bundle, p)).href);
  const { seedDistribution } = await moduleAt('src/distribution.mjs');
  const { syncAntigravity } = await moduleAt('src/antigravity.mjs');
  const data = process.env.PI_AGENT_DATA_DIR || path.join(install, 'data');
  const loc = { home, data, state: path.join(data, 'shared-runtime') };
  process.env.PI_SHARED_BRIDGE = '1';
  process.env.PI_SHARED_SDK_ROOT ||= path.join(install, 'piweb/lib/node_modules/@agegr/pi-web');
  // A launch uses the packages that are there; installing one that is missing is Pi's business.
  process.env.PI_OFFLINE = '1';
  const registration = await unlessBusy(() => seedDistribution(loc));
  const remove = registration.status !== 'enabled' || process.env.PI_SHARED_AGY === '0';
  async function sync(dir) {
    const result = await unlessBusy(() => syncAntigravity({ loc, geminiDir: dir, cwd: home, remove }));
    if (result?.conflicts?.length) console.error('pi-agent: Antigravity shared state has conflicts; existing items preserved');
  }
  if (!remove) {
    // Not in the background: agy may be writing that file by then.
    const settings = IN_BACKGROUND ? undefined : plainJson(globalConfig);
    if (!session && !IN_BACKGROUND) return inBackground(settings?.mcpServers?.pi_shared_runtime !== undefined);
    // The largest part of the work, before taking the lock that other launches wait for.
    await (await moduleAt('src/pi.mjs')).sdk();
  }
  await sync(globalDir);
  if (session) {
    if (!session.dirs.every(ownDir) || !ownFile(session.file) || read(session.file) !== session.before) throw Error('the conversation\'s settings changed while they were being prepared');
    await sync(session.dir);
  }
}
if (IN_BACKGROUND) {
  process.stderr.on('error', () => {}); // whoever started this may be gone
  setTimeout(() => process.exit(1), 120_000).unref(); // the lock is not held for ever
}
try { await share(); process.exit(0); }
catch (error) {
  console.error(`pi-agent: ${error?.message ?? error}`);
  process.exit(1);
}
