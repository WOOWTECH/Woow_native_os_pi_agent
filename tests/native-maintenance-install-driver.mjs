// Real packaged installer + explicit fake SDK transport. No command is spawned here.
import { pathToFileURL } from 'node:url';
import path from 'node:path';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const [root, stateDir, mode, scenario, ambient = 'hardlink'] = process.argv.slice(2);
// What the plugin's guard accepts is what the plugin under test says it was captured from: the Omnigent release
// and the hash of the overlaid source (src/native-maintenance/source-lock.json), not a release named here.
const sourceLock = JSON.parse(readFileSync(path.join(root, 'src/native-maintenance/source-lock.json'), 'utf8'));
const coreVersion = sourceLock.capturedCoreVersion, sourceSha256 = sourceLock.files[0].afterSha256;
assert.ok(coreVersion && /^[0-9a-f]{64}$/.test(sourceSha256), 'unreadable source-lock.json');
const { installDependencies } = await import(pathToFileURL(path.join(root, 'src/installer.mjs')));
const tool = path.join(stateDir, 'uv/tools/omnigent'), python = path.join(tool, 'bin/python');
let present = mode !== 'fresh';
const events = [], installs = [], installLinkModes = [];
const discover = async () => { events.push('discover'); return {
  omnigent: present ? {available:true,path:path.join(stateDir,'bin/omnigent'),python,version:coreVersion} : {available:false},
  uv:{available:true,path:'/fixture/uv'}, python:{available:true,path:'/fixture/python',version:'3.12.14'}
}; };
const run = async (command,args,options) => {
  if(command==='/fixture/uv') { events.push('uv'); installs.push(args); installLinkModes.push(options.env.UV_LINK_MODE); present=true; return {code:0}; }
  if(command===python && args[0].endsWith('omnigent-apply-patches.py')) {
    // the one step that applies the kit's Omnigent patches (rootfs/bin/omnigent-apply-patches.py)
    events.push('patches'); if(scenario==='patches-throws')throw Error('fixture patches failure');return {code:scenario==='patches-fails'?1:0};
  }
  if(command===python && args[0]==='-I' && args[1]==='-B' && args[2].endsWith('maintenance_preservation.py')) {
    events.push('maintenance');
    if(scenario==='guard-throws')throw Error('fixture guard failure');
    if(scenario==='guard-fails')return {code:1,stdout:'fixture refusal'};
    return {code:0,stdout:JSON.stringify({schema:'plugin-native-maintenance-preservation/v2',ok:true,state:'verified',
      sourceSha256,sdkImported:false,
      purelib:path.join(tool,'lib/python3.12/site-packages'),distribution:'omnigent',coreVersion,
      consoleEntryPoint:'omnigent.cli:main',consoleScriptValidated:true,pythonExecutable:python,
      consoleScript:path.join(tool,'bin/omnigent'),consoleScriptSha256:'a'.repeat(64)})};
  }
  throw Error('Unexpected command at synthetic SDK seam');
};
const env={PATH:'/fixture/bin',HOME:stateDir,PI_AGENT_HOME:stateDir,PI_OMNIGENT_UV_CONSTRAINTS:'/fixture/reviewed-constraints',
  ...(ambient === 'unset' ? {} : {UV_LINK_MODE:ambient})};
const originalEnv = {...env};
// inUse/diskLow are the seams of plugins that replace a drifted Omnigent (older plugins ignore them): nothing runs from the
// fixture's tool and its disk is not low, so no real /proc scan or statfs decides this test.
const result=await installDependencies({home:stateDir,stateDir,env,run,discover,platform:'darwin',arch:'x64',update:mode==='force',
  inUse:async()=>({inUse:false,known:true}),diskLow:()=>false});
// Assert outside the installer's catch blocks so a copy regression cannot hide
// behind the expected failure of a separate guard/model fixture.
assert.deepEqual(installLinkModes,['copy']);
assert.deepEqual(env,originalEnv);
console.log(JSON.stringify({events,installs,installLinkModes,ambientLinkMode:env.UV_LINK_MODE ?? null,
  callerEnvUnchanged:true,ok:result.ok,maintenance:result.maintenancePreservation,issues:result.issues}));
