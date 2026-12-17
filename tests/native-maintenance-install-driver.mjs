// Real packaged installer + explicit fake SDK transport. No command is spawned here.
import { pathToFileURL } from 'node:url';
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const [root, stateDir, mode, scenario, ambient = 'hardlink'] = process.argv.slice(2);
const { installDependencies } = await import(pathToFileURL(path.join(root, 'src/installer.mjs')));
// The Omnigent the plugin under test installs and audits (0.16.0 for 0.3.44 and older, 0.23.0 for 0.3.45): read from its
// own source lock, so the stand-in install and the synthetic guard receipt are those of this plugin, not a fixed version.
const lock = JSON.parse(fs.readFileSync(path.join(root, 'src/native-maintenance/source-lock.json'), 'utf8'));
const coreVersion = lock.capturedCoreVersion, overlaySha256 = lock.files[0].afterSha256;
const tool = path.join(stateDir, 'uv/tools/omnigent'), python = path.join(tool, 'bin/python');
let present = mode !== 'fresh';
const events = [], installs = [], installLinkModes = [];
const discover = async () => { events.push('discover'); return {
  omnigent: present ? {available:true,path:path.join(stateDir,'bin/omnigent'),python,version:coreVersion} : {available:false},
  uv:{available:true,path:'/fixture/uv'}, python:{available:true,path:'/fixture/python',version:'3.12.14'}
}; };
const run = async (command,args,options) => {
  if(command==='/fixture/uv') { events.push('uv'); installs.push(args); installLinkModes.push(options.env.UV_LINK_MODE); present=true; return {code:0}; }
  if(command===python && args[0].endsWith('omnigent-model-options-patch.py')) {
    events.push('model'); if(scenario==='model-throws')throw Error('fixture model failure');return {code:scenario==='model-fails'?1:0};
  }
  if(command===python && args[0].endsWith('omnigent-agy-onboarding-patch.py')) {
    events.push('agy'); if(scenario==='agy-throws')throw Error('fixture agy failure');return {code:scenario==='agy-fails'?1:0};
  }
  if(command===python && args[0]==='-I' && args[1]==='-B' && args[2].endsWith('maintenance_preservation.py')) {
    events.push('maintenance');
    if(scenario==='guard-throws')throw Error('fixture guard failure');
    if(scenario==='guard-fails')return {code:1,stdout:'fixture refusal'};
    return {code:0,stdout:JSON.stringify({schema:'plugin-native-maintenance-preservation/v2',ok:true,state:'verified',
      sourceSha256:overlaySha256,sdkImported:false,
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
