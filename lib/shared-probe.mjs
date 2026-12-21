// Executed in a short-lived process with an empty private HOME and Pi data dir.
import assert from 'node:assert/strict';
import path from 'node:path';
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';

import { validationStamp } from './shared-validation.mjs';

const [dir, version, stamp] = process.argv.slice(2);
if (stamp) assert.equal(validationStamp(process.cwd(), dir), stamp);
const load = relative => import(pathToFileURL(path.join(dir, relative)).href);
// Check the scoped peer directly. A global fallback must not mask a broken
// Pi Web installation during validation.
const sdk = 'node_modules/@earendil-works/pi-coding-agent';
const manifest = JSON.parse(fs.readFileSync(path.join(dir, sdk, 'package.json')));
const entry = manifest.exports?.['.']?.import || manifest.module || manifest.main;
const peer = await load(path.join(sdk, entry));
assert.equal(typeof peer.createAgentSession, 'function');
const adapter = await load('src/distribution.mjs');
assert.equal(typeof adapter.synchronizeDistribution, 'function');
assert.equal(typeof adapter.seedDistribution, 'function');
const clientPath = 'node_modules/@modelcontextprotocol/sdk/dist/esm/client/';
const { Client } = await load(clientPath + 'index.js');
const { StdioClientTransport } = await load(clientPath + 'stdio.js');
const client = new Client({ name: 'pi-installer', version: '1' });
const transport = new StdioClientTransport({
  command: process.execPath, args: [path.join(dir, 'bin/bridge.mjs')],
  cwd: process.cwd(), env: process.env, stderr: 'ignore',
});
try {
  if (stamp) assert.equal(validationStamp(process.cwd(), dir), stamp);
  await client.connect(transport);
  const identity = client.getServerVersion();
  assert.equal(identity.name, 'pi-agent-shared-runtime');
  assert.equal(identity.version, version);
  const { tools } = await client.listTools();
  assert.ok(tools.some(tool => tool.name === 'pi_shared_status'));
  const result = await client.callTool({ name: 'pi_shared_status', arguments: {} });
  assert.equal(result.isError, false);
  assert.deepEqual(JSON.parse(result.content.find(c => c.type === 'text').text).runtimeErrors, []);
  process.stdout.write(JSON.stringify(identity));
} finally {
  await client.close();
  await transport.close();
}
