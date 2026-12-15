import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import crypto from 'node:crypto';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const shared = process.env.PI_TEST_SHARED_SOURCE;
const python = process.env.PI_TEST_OMNIGENT_PYTHON;
const archive = process.env.PI_TEST_SHARED_ARCHIVE;
const sdkRoot = process.env.PI_TEST_SDK_ROOT;
const dependencies = process.env.PI_TEST_NODE_MODULES || (shared && path.join(shared, 'node_modules'));
const run = (cmd, args, env) => execFileSync(cmd, args, { env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
const probeMcp = (entry, env, cwd) => new Promise((resolve, reject) => {
  const child = spawn(entry.command, entry.args, { env: { ...env, ...entry.env }, cwd, stdio: ['pipe', 'pipe', 'pipe'] });
  let data = '', errors = '', finished = false;
  const timer = setTimeout(() => finish(new Error(`MCP probe timed out: ${errors.slice(-500)}`)), 25000);
  function finish(error, result) {
    if (finished) return;
    finished = true; clearTimeout(timer); child.kill('SIGTERM');
    error ? reject(error) : resolve(result);
  }
  child.on('error', e => finish(e));
  child.on('exit', code => { if (!finished) finish(new Error(`MCP probe exited ${code}: ${errors.slice(-500)}`)); });
  child.stderr.on('data', chunk => { errors += chunk; });
  child.stdout.on('data', chunk => {
    data += chunk;
    for (;;) {
      const end = data.indexOf('\n'); if (end < 0) break;
      const line = data.slice(0, end); data = data.slice(end + 1);
      let message; try { message = JSON.parse(line); } catch { continue; }
      if (message.id === 1) {
        if (message.error) return finish(new Error(JSON.stringify(message.error)));
        child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) + '\n');
        child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'tools/list' }) + '\n');
      } else if (message.id === 2) {
        if (message.error) return finish(new Error(JSON.stringify(message.error)));
        finish(null, message.result.tools);
      }
    }
  });
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2024-11-05', capabilities: {}, clientInfo: { name: 'native-test', version: '1' } } }) + '\n');
});

test('pi-web launcher environment resolves managed agy for real Omnigent with session HOME', { skip: !python }, () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'agy-launch-env-'));
  try {
    const pa = path.join(tmp, 'pi agent'), home = path.join(tmp, 'real home');
    const bin = path.join(pa, 'bin'), scoped = path.join(pa, 'home/.local/bin');
    const web = path.join(pa, 'piweb/lib/node_modules/@agegr/pi-web/bin');
    for (const dir of [bin, scoped, web, path.join(pa, 'node/bin'), path.join(home, '.local/bin')]) fs.mkdirSync(dir, { recursive: true });
    for (const file of ['pi-agent-env.sh', 'pi-web-start.sh', 'pi-web-rotate-preview.mjs']) fs.copyFileSync(path.join(repo, 'rootfs/bin', file), path.join(bin, file));
    // pi-web-start.sh does not start Pi Web before its preview secrets are replaced, so there has to be a build with some.
    const build = path.join(web, '../.next'), preview = { previewModeId: 'a', previewModeSigningKey: 'b', previewModeEncryptionKey: 'c' };
    fs.mkdirSync(path.join(build, 'server'), { recursive: true });
    fs.writeFileSync(path.join(build, 'prerender-manifest.json'), JSON.stringify({ preview }));
    fs.writeFileSync(path.join(build, 'server/preview-props.json'), JSON.stringify(preview));
    fs.symlinkSync(process.execPath, path.join(pa, 'node/bin/node'));
    fs.writeFileSync(path.join(bin, 'pi-agent-share-state.mjs'), '');
    const managed = path.join(bin, 'agy'), scopedAgy = path.join(scoped, 'agy'), userAgy = path.join(home, '.local/bin/agy');
    for (const [file, value] of [[managed, 'managed'], [scopedAgy, 'scoped-user'], [userAgy, 'real-user']])
      fs.writeFileSync(file, `#!/bin/sh\necho ${value}\n`, { mode: 0o755 });
    const probe = `import json,os\nfrom omnigent.harnesses.antigravity_native.launch import agy_binary_path\nprint('LAUNCH_PROBE='+json.dumps({'agy':agy_binary_path(),'home':os.environ['HOME'],'serviceHome':os.environ['SERVICE_HOME'],'path':os.environ['PATH']}))`;
    const probeScript = `#!/bin/sh\nexport SERVICE_HOME="$HOME" HOME="$PI_AGENT_SESSION_HOME"\nexec "$PI_TEST_OMNIGENT_PYTHON" -B -c "$PI_TEST_LAUNCH_PROBE"\n`;
    // Exercise both actual launcher branches without starting a service. In the
    // direct branch Node runs a tiny probe script; the shim branch execs it.
    const shim = path.join(scoped, 'pi-web');
    fs.writeFileSync(shim, probeScript, { mode: 0o755 });
    fs.writeFileSync(path.join(web, 'pi-web.js'), `const {spawnSync}=require('node:child_process'); const r=spawnSync(process.env.PI_TEST_OMNIGENT_PYTHON,['-B','-c',process.env.PI_TEST_LAUNCH_PROBE],{stdio:'inherit',env:{...process.env,SERVICE_HOME:process.env.HOME,HOME:process.env.PI_AGENT_SESSION_HOME}}); process.exit(r.status ?? 1);\n`);
    const env = { HOME: home, PATH: '/usr/bin:/bin', PI_AGENT_HOME: pa, PI_AGENT_SESSION_HOME: home,
      PI_TEST_OMNIGENT_PYTHON: python, PI_TEST_LAUNCH_PROBE: probe };
    function launch() {
      const output = run('/bin/bash', [path.join(bin, 'pi-web-start.sh')], env);
      return JSON.parse(output.split('\n').find(line => line.startsWith('LAUNCH_PROBE=')).slice('LAUNCH_PROBE='.length));
    }
    for (const mode of ['shim', 'direct']) {
      if (mode === 'direct') fs.unlinkSync(shim);
      const observed = launch();
      assert.equal(observed.agy, managed, mode);
      assert.equal(observed.home, home, mode);
      assert.equal(observed.serviceHome, path.join(pa, 'home'), mode);
      assert.ok(observed.path.split(':').includes(scoped), mode);
    }
    // Without the managed wrapper, keep the existing scoped command usable.
    fs.unlinkSync(managed);
    assert.equal(launch().agy, scopedAgy);
    assert.equal(fs.readFileSync(userAgy, 'utf8'), '#!/bin/sh\necho real-user\n');
    assert.equal(fs.readFileSync(scopedAgy, 'utf8'), '#!/bin/sh\necho scoped-user\n');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

test('managed agy and real shared API preserve native Omnigent relay, HOME, args and preferences', { skip: !dependencies || !python || (!shared && !archive) }, async () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'agy-native-test-'));
  try {
    const home = path.join(tmp, 'home'), pa = path.join(tmp, 'pi agent'), bin = path.join(pa, 'bin');
    const bundle = path.join(pa, 'shared-runtime'), source = archive ? path.join(pa, 'data/skills/sample') : path.join(tmp, 'source', 'sample');
    for (const p of [home, bin, path.join(pa, 'node/bin'), path.join(pa, 'clis/antigravity/v1'), source]) fs.mkdirSync(p, { recursive: true });
    if (archive) {
      assert.ok(sdkRoot, 'PI_TEST_SDK_ROOT is required for a real candidate test');
      fs.mkdirSync(bundle, { recursive: true });
      run('tar', ['-xzf', archive, '--strip-components=1', '-C', bundle], process.env);
    } else {
      fs.cpSync(path.join(shared, 'src'), path.join(bundle, 'src'), { recursive: true });
      fs.writeFileSync(path.join(bundle, 'src/pi.mjs'), `export async function sdk() {}\nexport async function loadResources() { return {loader:{getSkills:()=>({skills:[{name:'sample',filePath:process.env.PI_TEST_SKILL}]})}} }\n`);
    }
    fs.symlinkSync(dependencies, path.join(bundle, 'node_modules'), 'dir');
    fs.writeFileSync(path.join(source, 'SKILL.md'), '---\nname: sample\ndescription: sample\n---\n');
    fs.symlinkSync(process.execPath, path.join(pa, 'node/bin/node'));
    for (const f of ['agy', 'pi-agent-agy-session.mjs', 'pi-agent-env.sh']) fs.copyFileSync(path.join(repo, 'rootfs/bin', f), path.join(bin, f));
    fs.chmodSync(path.join(bin, 'agy'), 0o755);
    const binary = path.join(pa, 'clis/antigravity/v1/agy');
    fs.writeFileSync(binary, '#!/bin/sh\nprintf "HOME=%s\\n" "$HOME"\nprintf "ARG=%s\\n" "$@"\n', { mode: 0o755 });
    fs.writeFileSync(path.join(pa, 'clis/antigravity/v1/sha256'), crypto.createHash('sha256').update(fs.readFileSync(binary)).digest('hex') + '\n');
    fs.symlinkSync('v1', path.join(pa, 'clis/antigravity/current'));
    fs.mkdirSync(path.join(home, '.local/bin'), { recursive: true });
    const userAgy = path.join(home, '.local/bin/agy');
    fs.writeFileSync(userAgy, '#!/bin/sh\necho user-agy\n', { mode: 0o755 });
    const originalUserAgy = fs.readFileSync(userAgy, 'utf8');
    const globalConfig = path.join(home, '.gemini/config/mcp_config.json');
    fs.mkdirSync(path.dirname(globalConfig), { recursive: true });
    fs.writeFileSync(globalConfig, '{\n  "mcpServers": { "personal": { "command": "/bin/true" } },\n  "other": true\n}\n');
    const credential = path.join(home, '.gemini/oauth_creds.json'); fs.writeFileSync(credential, 'private-fixture');
    const env = { HOME: home, PATH: `/usr/bin:/bin`, PI_AGENT_HOME: pa, PI_TEST_SKILL: path.join(source, 'SKILL.md'), ...(sdkRoot ? { PI_SHARED_SDK_ROOT: sdkRoot } : {}) };
    // Source the same environment file used by pi-web and run Omnigent's actual
    // agy_binary_path under its resulting PATH (no running services involved).
    const which = run('/bin/bash', ['-c', 'source "$PI_AGENT_HOME/bin/pi-agent-env.sh"; export HOME="$1"; exec "$2" -B -c "from omnigent.harnesses.antigravity_native.launch import agy_binary_path; print(agy_binary_path())"', '_', home, python], env).trim();
    assert.equal(which, path.join(bin, 'agy'));
    assert.equal(fs.readFileSync(userAgy, 'utf8'), originalUserAgy);
    let out = run(which, ['--model', 'model with spaces'], env);
    assert.match(out, new RegExp(`HOME=${home.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}`));
    assert.match(out, /ARG=--model\nARG=model with spaces/);
    // agy starts after 3 seconds at the latest; a second process finishes the sharing behind it, however long that takes.
    const finished = () => JSON.parse(fs.readFileSync(globalConfig)).mcpServers.pi_shared_runtime && fs.existsSync(path.join(home, '.gemini/skills/sample'));
    for (let i = 0; i < 1200 && !finished(); i++) await new Promise(resolve => setTimeout(resolve, 100));
    let global = JSON.parse(fs.readFileSync(globalConfig));
    assert.ok(global.mcpServers.personal); assert.ok(global.mcpServers.pi_shared_runtime);
    assert.equal(fs.readFileSync(credential, 'utf8'), 'private-fixture');
    assert.equal(fs.realpathSync(path.join(home, '.gemini/skills/sample')), source);
    // Use real Omnigent bridge functions to construct the isolated --gemini_dir
    // including its relay, markers, copied auth fixture and global skill symlinks.
    fs.mkdirSync(path.join(home, '.gemini/antigravity-cli/skills'), { recursive: true });
    fs.writeFileSync(path.join(home, '.gemini/antigravity-cli/skills/user-marker'), 'keep');
    const py = `import json\nfrom omnigent.harnesses.antigravity_native import bridge as b\np=b.prepare_bridge_dir('native-test')\nb.write_mcp_config(p)\nb.seed_isolated_agy_home(p)\nprint(json.dumps({'bridge':str(p),'gemini':str(b.agy_gemini_dir(p))}))\n`;
    const native = JSON.parse(run(python, ['-B', '-c', py], env));
    const sessionConfig = path.join(native.gemini, 'config/mcp_config.json');
    const oldRelay = JSON.parse(fs.readFileSync(sessionConfig)).mcpServers.omnigent;
    out = run(which, [`--gemini_dir=${native.gemini}`, '--model', 'A B'], env);
    assert.match(out, /ARG=--model\nARG=A B/);
    const result = JSON.parse(fs.readFileSync(sessionConfig));
    assert.deepEqual(result.mcpServers.omnigent, oldRelay);
    assert.ok(result.mcpServers.pi_shared_runtime);
    if (archive) {
      const tools = await probeMcp(result.mcpServers.pi_shared_runtime, env, home);
      assert.ok(tools.some(tool => tool.name === 'pi_shared_status'));
      assert.ok(tools.some(tool => tool.name === 'Skill'));
    }
    assert.equal(fs.readFileSync(credential, 'utf8'), 'private-fixture');
    assert.equal(fs.realpathSync(path.join(native.gemini, 'skills/sample')), source);
    assert.ok(fs.lstatSync(path.join(native.gemini, 'skills')).isSymbolicLink());
    assert.ok(fs.lstatSync(path.join(native.gemini, 'antigravity-cli/skills')).isSymbolicLink());
    assert.equal(fs.readFileSync(path.join(home, '.gemini/antigravity-cli/skills/user-marker'), 'utf8'), 'keep');
    run(which, [`--gemini_dir=${native.gemini}`, '--model', 'x'], env);
    assert.deepEqual(JSON.parse(fs.readFileSync(sessionConfig)).mcpServers.omnigent, oldRelay);
    // Arbitrary paths and symlink escapes must never cause a global or session write.
    const snapshot = fs.readFileSync(globalConfig, 'utf8');
    const outsider = path.join(tmp, 'outside'); fs.mkdirSync(outsider);
    run(which, [`--gemini_dir=${outsider}`], env);
    assert.equal(fs.readFileSync(globalConfig, 'utf8'), snapshot);
    const evil = path.join(home, '.omnigent/antigravity-native', 'f'.repeat(32));
    fs.symlinkSync(outsider, evil); run(which, [`--gemini_dir=${evil}/agy-home/.gemini`], env);
    assert.deepEqual(fs.readdirSync(outsider), []);
    // User replacement is not owned. Removing package leaves conflicting entry.
    const cfg = JSON.parse(fs.readFileSync(sessionConfig)); cfg.mcpServers.pi_shared_runtime = { command: '/personal' };
    fs.writeFileSync(sessionConfig, JSON.stringify(cfg));
    const settingsFile = path.join(pa, 'data/settings.json');
    const settings = JSON.parse(fs.readFileSync(settingsFile)); settings.packages = []; fs.writeFileSync(settingsFile, JSON.stringify(settings));
    run(which, [`--gemini_dir=${native.gemini}`], env);
    assert.equal(JSON.parse(fs.readFileSync(sessionConfig)).mcpServers.pi_shared_runtime.command, '/personal');
    global = JSON.parse(fs.readFileSync(globalConfig)); assert.equal(global.mcpServers.pi_shared_runtime, undefined);
    assert.ok(global.mcpServers.personal);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});
