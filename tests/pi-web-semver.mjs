// Check the installed tree after npm ci and again after the release build and prune.
// Pi's package manager may resolve a private copy even when Pi Web has the right version.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

export async function assertPiWebSemver(packageDir) {
  const root = fs.realpathSync(packageDir);
  const sdkName = '@earendil-works/pi-coding-agent';
  const sdk = path.join(root, 'node_modules', sdkName);
  const web = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
  const installed = JSON.parse(fs.readFileSync(path.join(sdk, 'package.json'), 'utf8'));
  assert.equal(installed.name, sdkName);
  assert.match(installed.version, /^\d+\.\d+\.\d+$/);
  assert.equal(installed.version, web.dependencies[sdkName], 'installed Pi SDK version');
  const manager = path.join(sdk, 'dist/core/package-manager.js');
  const checker = path.join(sdk, 'dist/utils/version-check.js');
  // createRequire accepts a nonexistent filename and would then fall back to the root.
  assert.ok(fs.statSync(manager).isFile(), 'missing installed Pi SDK package manager');
  assert.equal(fs.realpathSync(manager), manager, 'Pi SDK package manager outside Pi Web');

  assert.ok(fs.statSync(checker).isFile(), 'missing installed Pi SDK version checker');
  assert.equal(fs.realpathSync(checker), checker, 'Pi SDK version checker outside Pi Web');

  const rootSemver = path.join(root, 'node_modules/semver');
  const sdkSemver = path.join(sdk, 'node_modules/semver');
  const webManifest = path.join(root, 'package.json');
  const imports = [['Pi Web root', webManifest], ['Pi SDK', manager], ['Pi SDK version checker', checker]];
  const javascript = dir => fs.readdirSync(dir, { recursive: true }).filter(file => file.endsWith('.js')).sort();
  for (const [label, from] of imports) {
    const load = createRequire(from);
    const dir = path.dirname(load.resolve('semver/package.json'));
    assert.ok(dir === rootSemver || (from !== webManifest && dir === sdkSemver), `${label} resolved semver outside its installation`);
    assert.equal(load.resolve('semver'), path.join(dir, 'index.js'), `${label} semver entry point`);
    assert.equal(load('semver/package.json').version, '7.8.6', `${label} installed semver`);
    if (dir !== rootSemver) {
      const reference = javascript(rootSemver);
      assert.deepEqual(javascript(dir), reference, `${label} semver contents`);
      for (const file of reference) {
        const expected = fs.readFileSync(path.join(rootSemver, file));
        assert.ok(expected.equals(fs.readFileSync(path.join(dir, file))), `${label} semver content of ${file}`);
      }
    }
    assert.equal(load('semver').maxSatisfying(['1.0.0', '1.2.3', '2.0.0'], '^1.0.0'), '1.2.3', `${label} semver.maxSatisfying`);
  }

  assert.equal(web.dependencies.semver, '7.8.6', 'Pi Web semver pin');
  const { DefaultPackageManager } = await import(pathToFileURL(manager).href);
  assert.equal(typeof DefaultPackageManager, 'function', 'installed Pi SDK package manager');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await assertPiWebSemver(process.argv[2]);
  console.log('Pi Web root and installed Pi SDK both load semver 7.8.6');
}
