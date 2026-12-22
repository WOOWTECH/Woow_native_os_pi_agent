#!/usr/bin/env node
// A stand-in for macOS /usr/bin/security, for the keychain tests on Linux (tests/ai-accounts-keychain.test.mjs; on a
// Mac the same tests run against the real one with a temporary keychain). Only what Claude Code and keychain.mjs use:
//   find-generic-password -a <account> -s <service> [-w] [keychain]     exit 44 when there is no such item
//   add-generic-password [-U] -a <account> -s <service> (-w <text> | -X <hex>) [keychain]
//   delete-generic-password -a <account> -s <service> [keychain]        exit 44 when there is no such item
//   -i                                                                   the same commands, one per stdin line
// Items live in $FAKE_KEYCHAIN_DB (JSON). Every argv is appended to $FAKE_SECURITY_LOG, so a test can check that no
// secret was ever on a command line.
import fs from 'node:fs';

const db = process.env.FAKE_KEYCHAIN_DB;
if (process.env.FAKE_SECURITY_LOG) fs.appendFileSync(process.env.FAKE_SECURITY_LOG, `${JSON.stringify(process.argv.slice(2))}\n`);
const load = () => { try { return JSON.parse(fs.readFileSync(db, 'utf8')); } catch { return {}; } };
const save = items => fs.writeFileSync(db, JSON.stringify(items));
const stamp = () => new Date().toISOString().replace(/[-:T]/g, '').slice(0, 14);

function run(args, out) {
  const [command, ...rest] = args;
  const options = {}; const positional = [];
  for (let i = 0; i < rest.length; i++) {
    const arg = rest[i];
    if (arg === '-U') options.U = true;
    else if (arg === '-w' && command === 'find-generic-password') options.print = true;
    else if (/^-[asXwlD]$/.test(arg)) options[arg.slice(1)] = rest[++i];
    else positional.push(arg);
  }
  const key = `${positional[0] || 'default'}|${options.s}|${options.a}`;
  const items = load();
  if (command === 'find-generic-password') {
    const item = items[key];
    if (!item) { process.stderr.write('security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain.\n'); return 44; }
    if (options.print) out.push(`${Buffer.from(item.hex, 'hex').toString('utf8')}\n`);
    else out.push(`keychain: "${positional[0] || 'default'}"\nattributes:\n    "acct"<blob>="${options.a}"\n    "mdat"<timedate>=0x00 "${item.mdat}Z\\000"\n    "svce"<blob>="${options.s}"\n`);
    return 0;
  }
  if (command === 'add-generic-password') {
    if (items[key] && !options.U) { process.stderr.write('security: SecKeychainItemCreateFromContent: The specified item already exists in the keychain.\n'); return 45; }
    const hex = options.X ?? Buffer.from(options.w ?? '', 'utf8').toString('hex');
    items[key] = { hex, mdat: stamp() }; save(items); return 0;
  }
  if (command === 'delete-generic-password') {
    if (!items[key]) { process.stderr.write('security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain.\n'); return 44; }
    delete items[key]; save(items); return 0;
  }
  process.stderr.write(`fake security: unsupported ${command}\n`); return 2;
}

const out = [];
let status;
if (process.argv[2] === '-i') {
  status = 0;
  for (const line of fs.readFileSync(0, 'utf8').split('\n').filter(Boolean)) {
    const args = [...line.matchAll(/"([^"]*)"|(\S+)/g)].map(match => match[1] ?? match[2]);
    status = run(args, out) || status;
  }
} else status = run(process.argv.slice(2), out);
process.stdout.write(out.join(''));
process.exit(status);
