#!/usr/bin/env node
// Called before exec. Only global settings or a verified Omnigent session may
// be synchronized; arbitrary caller-provided Gemini dirs are never modified.
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const args = process.argv.slice(2);
// Pure discovery probes should be fast and must not initialize user state.
if (args.length && args.every(a => ['--version', '-v', '-V', '--help', '-h'].includes(a))) process.exit(0);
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
  const before = read(file), relay = JSON.parse(before)?.mcpServers?.omnigent;
  if (!relay || !Array.isArray(relay.args) || relay.args.length !== 6 ||
      relay.args[0] !== '-I' || relay.args[1] !== '-m' || relay.args[2] !== 'omnigent.harnesses.claude_native.bridge' ||
      relay.args[3] !== 'serve-mcp' || relay.args[4] !== '--bridge-dir' || path.resolve(relay.args[5]) !== path.resolve(bridge) ||
      relay.env?.HOME !== home || typeof relay.command !== 'string' || !path.isAbsolute(relay.command)) process.exit(0);
  session = { dir, file, before, dirs };
}
// Never write through a symlink for the global root, config directory or file.
// Omnigent's own optional symlinks to global skill directories remain intact.
const globalDir = path.join(home, '.gemini');
for (const p of [globalDir, path.join(globalDir, 'config')]) {
  try { if (!ownDir(p)) throw Error('unsafe global directory'); }
  catch (e) { if (e.code !== 'ENOENT') throw e; }
}
const globalConfig = path.join(globalDir, 'config', 'mcp_config.json');
try { if (!ownFile(globalConfig)) throw Error('unsafe global MCP config'); }
catch (e) { if (e.code !== 'ENOENT') throw e; }
const bundle = path.join(install, 'shared-runtime');
if (!fs.existsSync(path.join(bundle, 'src/distribution.mjs'))) process.exit(0);
if (!fs.existsSync(path.join(bundle, 'src/antigravity.mjs'))) {
  console.error('pi-agent: shared runtime lacks Antigravity support; install the coordinated shared-runtime candidate');
  process.exit(0);
}
const moduleAt = p => import(pathToFileURL(path.join(bundle, p)).href);
const { seedDistribution } = await moduleAt('src/distribution.mjs');
const { syncAntigravity } = await moduleAt('src/antigravity.mjs');
const data = process.env.PI_AGENT_DATA_DIR || path.join(install, 'data');
const loc = { home, data, state: path.join(data, 'shared-runtime') };
process.env.PI_SHARED_BRIDGE = '1';
process.env.PI_SHARED_SDK_ROOT ||= path.join(install, 'piweb/lib/node_modules/@agegr/pi-web');
const registration = await seedDistribution(loc);
if (registration.busy) throw Error('shared registration busy');
const remove = registration.status !== 'enabled' || process.env.PI_SHARED_AGY === '0';
async function sync(dir) {
  const result = await syncAntigravity({ loc, geminiDir: dir, cwd: home, remove });
  if (result?.busy) throw Error('sharing busy');
  if (result?.conflicts?.length) console.error('pi-agent: Antigravity shared state has conflicts; existing items preserved');
}
await sync(globalDir);
if (session) {
  if (!session.dirs.every(ownDir) || !ownFile(session.file) || read(session.file) !== session.before) throw Error('session changed');
  await sync(session.dir);
}
