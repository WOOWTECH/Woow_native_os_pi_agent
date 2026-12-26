#!/bin/bash
# pi-web-start.sh and Pi Web's preview-mode secrets (docs/OPERATIONS-GOTCHAS.md section 23).
#
# Why this exists. A request carrying `x-prerender-revalidate: <previewModeId>` skips all of pi-web's middleware (the
# password gate, the Host/Origin checks), and the id is baked into every published Pi Web tree. pi-web 0.10.0 never
# rotated it, so the install's own launcher does, before EVERY start, on both launch paths, and refuses to start
# when it cannot. Pi Web 0.25.0 (native 0.2.25) rotates it itself as well, inside bin/pi-web.js; the launcher's
# helper stays as a second guard, and tests/pi-web-preview-live.mjs (section D) runs both on a real tree. Here the
# fake bin/pi-web.js does not rotate, so what is seen is the launcher's own part. The helper's own behaviour is
# tests/pi-web-rotate-preview.test.mjs; this suite is about the script.
#
#   A  the helper runs, with the install's own node, BEFORE the server; the server sees new secrets in both files,
#      owner-only, and the output carries no secret      (direct launch, and through the Omnigent launcher shim);
#      only the helper's own line reaches the log -- a Node warning next to it does not stop the start or get logged;
#      an install root with spaces and non-ASCII characters in its path works on both paths
#   B  a build without server/preview-props.json (Next 16.3) still starts: the launcher's helper accepts it (Pi Web
#      0.25.0's own rotation would then refuse at its start; that is Pi Web's check, not this script's)
#   C  every start rotates again
#   D  it refuses to start -- the server and the shim never run, exit 1, "[pi-web] refusing to start:" -- when
#      server/preview-props.json cannot be rotated (unwritable directory, malformed), when the helper is missing,
#      when it fails after saying it worked, when it exits 0 without saying it did its job, or when node is missing;
#      the refusal line carries the exit code and the helper's own line, never a path of the install or other output;
#      no environment variable turns the refusal off (a set of guessable "skip" names changes nothing)
#   E  what it does not change: a tree that cannot be found is still exit 127 (now with the launcher shim too: the
#      tree is looked for before either launch path); `set -euo pipefail` is still on; nothing newer than bash 3.2
#      (macOS) is used
#   F  the installer ships the helper: the wire stage (run in a temp install root) installs it, executable, before
#      the start script that needs it; an installer tree without it stops there; and the installed start script
#      finds the installed helper (the same two files, end to end)
#
#   tests/pi-web-start-rotation.sh
#
# Hermetic: a fake PI_AGENT_HOME in a temp directory (a fake `.next`, a fake bin/pi-web.js that only records what it
# sees and exits, the real node behind a logging wrapper), the real start script, the real helper, and env -i. The
# other things the script does at a start (shared sync, the plugin patches) find nothing to work on and are skipped.
# Nothing is started that listens; nothing outside the temp directory is touched. Values are never printed.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$HERE/rootfs/bin"
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
check() { # check DESCRIPTION CONDITION-EXIT-STATUS [DETAIL]
  if [ "$2" = 0 ]; then ok "$1"; else no "$1" "${3:-}"; fi
}

REAL_NODE="$(command -v node 2>/dev/null || true)"
[ -n "$REAL_NODE" ] || { echo "SKIP: needs node on PATH"; exit 0; }
AM_ROOT=0; [ "$(id -u)" = 0 ] && AM_ROOT=1

W="$(mktemp -d "${TMPDIR:-/tmp}/pa-start-rotation.XXXXXX")" || exit 2
trap 'chmod -R u+rwx "$W" 2>/dev/null; rm -rf "$W"' EXIT

# ---------------------------------------------------------------- fixtures ---
# The fake pi-web: records booleans about what it finds in .next, never a value, and exits.
cat > "$W/fake-pi-web.js" <<'EOF'
'use strict';
const fs = require('fs');
const path = require('path');
const K = ['previewModeId', 'previewModeSigningKey', 'previewModeEncryptionKey'];
const read = (file) => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; } };
const pkg = path.join(__dirname, '..');
const build = read(process.env.FAKE_BUILD);
const manifest = read(path.join(pkg, '.next/prerender-manifest.json'));
const props = read(path.join(pkg, '.next/server/preview-props.json'));
const fresh = (holder) => holder !== null && typeof holder === 'object' && K.every((k) => typeof holder[k] === 'string' && holder[k] !== build[k]);
const mode = (file) => { try { return (fs.statSync(file).mode & 0o777).toString(8); } catch { return 'absent'; } };
fs.appendFileSync(process.env.FAKE_SEEN + '.runs', 'run\n');
fs.writeFileSync(process.env.FAKE_SEEN, JSON.stringify({
  manifestRotated: manifest !== null && fresh(manifest.preview),
  propsRotated: props === null ? 'absent' : fresh(props),
  agree: props === null ? 'n/a' : (manifest !== null && K.every((k) => manifest.preview[k] === props[k])),
  modeManifest: mode(path.join(pkg, '.next/prerender-manifest.json')),
  modeProps: mode(path.join(pkg, '.next/server/preview-props.json')),
}));
process.exit(0);
EOF

# Helper for the assertions; prints booleans and names, never a value.
cat > "$W/probe.js" <<'EOF'
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const K = ['previewModeId', 'previewModeSigningKey', 'previewModeEncryptionKey'];
const [cmd, a, b, c] = process.argv.slice(2);
const read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
if (cmd === 'make') { // make PKG BUILDFILE [no-props]
  const build = { previewModeId: crypto.randomBytes(16).toString('hex'), previewModeSigningKey: crypto.randomBytes(32).toString('hex'), previewModeEncryptionKey: crypto.randomBytes(32).toString('hex') };
  fs.writeFileSync(b, JSON.stringify(build));
  fs.writeFileSync(path.join(a, '.next/prerender-manifest.json'), JSON.stringify({ version: 4, routes: { '/': {} }, dynamicRoutes: {}, notFoundRoutes: [], preview: build }, null, 2));
  if (c !== 'no-props') fs.writeFileSync(path.join(a, '.next/server/preview-props.json'), JSON.stringify(build, null, 2));
} else if (cmd === 'untouched') { // untouched PKG BUILDFILE: both files still hold the build-time values
  const build = read(b);
  const holders = [read(path.join(a, '.next/prerender-manifest.json')).preview];
  if (fs.existsSync(path.join(a, '.next/server/preview-props.json'))) holders.push(read(path.join(a, '.next/server/preview-props.json')));
  console.log(holders.every((h) => K.every((k) => h[k] === build[k])) ? 'yes' : 'no');
} else if (cmd === 'fingerprint') { // fingerprint PKG: a hash of the live props file
  console.log(crypto.createHash('sha256').update(fs.readFileSync(path.join(a, '.next/server/preview-props.json'))).digest('hex'));
} else if (cmd === 'leak') { // leak OUTFILE PKG BUILDFILE: which secrets (current or build-time) appear in the output
  const text = fs.readFileSync(a, 'utf8');
  const found = [];
  const sources = { props: read(path.join(b, '.next/server/preview-props.json')), manifest: read(path.join(b, '.next/prerender-manifest.json')).preview, build: read(c) };
  for (const [name, holder] of Object.entries(sources)) for (const k of K) if (text.includes(holder[k])) found.push(`${name}.${k}`);
  console.log(found.length ? found.join(',') : 'none');
} else if (cmd === 'seen') { // seen FILE KEY
  console.log(String(read(a)[b]));
}
EOF

# fake_home NAME [no-props]: a bare install root; sets PA PKG SEEN BUILD NODE_LOG OUTF
fake_home() {
  PA="$W/$1"; PKG="$PA/piweb/lib/node_modules/@agegr/pi-web"
  SEEN="$PA/seen"; BUILD="$PA/build-time.json"; NODE_LOG="$PA/node.log"; OUTF="$PA/out.txt"
  mkdir -p "$PA/bin" "$PA/node/bin" "$PA/home" "$PA/data" "$PA/logs" "$PKG/bin" "$PKG/.next/server"
  cp "$BIN/pi-web-start.sh" "$BIN/pi-agent-env.sh" "$BIN/pi-web-rotate-preview.mjs" "$PA/bin/"
  chmod 755 "$PA/bin/pi-web-start.sh" "$PA/bin/pi-web-rotate-preview.mjs"
  : > "$NODE_LOG"
  # the install's own node: the real one behind a wrapper that notes which script it is asked to run
  cat > "$PA/node/bin/node" <<EOF
#!/bin/bash
printf '%s\n' "\$1" >> "$NODE_LOG"
exec "$REAL_NODE" "\$@"
EOF
  chmod 755 "$PA/node/bin/node"
  cp "$W/fake-pi-web.js" "$PKG/bin/pi-web.js"
  "$REAL_NODE" "$W/probe.js" make "$PKG" "$BUILD" "${2:-}"
}
# add_shim: the Omnigent launcher shim, as the wire stage's `pi-web` wrapper does: node on the pi-web.js of the install
add_shim() {
  mkdir -p "$PA/home/.local/bin"
  cat > "$PA/home/.local/bin/pi-web" <<EOF
#!/bin/bash
echo shim >> "$SEEN.shim"
exec "$PA/node/bin/node" "$PKG/bin/pi-web.js" "\$@"
EOF
  chmod 755 "$PA/home/.local/bin/pi-web"
}
# A free port of this machine for every start (PI_WEB_PORT), not 30141: since 0.2.26 an installed start script checks the
# port first and exits 75 when another program holds it, as a machine that runs its own Pi Agent or the Pi Web desktop
# app does with 30141. Nothing listens on it here: the fake Pi Web only records and exits.
TEST_PORT="$("$REAL_NODE" -e 'const s=require("net").createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close()})')"
case "$TEST_PORT" in ''|*[!0-9]*) echo "could not find a free port"; exit 2 ;; esac
# run_start [VAR=value ...]: the start script under env -i (plus the given variables); sets rc and out (and keeps the output in $OUTF)
run_start() {
  rm -f "$SEEN" "$SEEN.runs" "$SEEN.shim"; : > "$NODE_LOG"
  out="$(env -i HOME="$W/realhome" PATH=/usr/bin:/bin PI_AGENT_HOME="$PA" PI_WEB_PORT="$TEST_PORT" FAKE_SEEN="$SEEN" FAKE_BUILD="$BUILD" "$@" /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"; rc=$?
  printf '%s\n' "$out" > "$OUTF"
}
seen() { "$REAL_NODE" "$W/probe.js" seen "$SEEN" "$1" 2>/dev/null || echo "no-record"; }
runs() { [ -f "$SEEN.runs" ] && wc -l < "$SEEN.runs" | tr -d ' ' || echo 0; }
shim_runs() { [ -f "$SEEN.shim" ] && wc -l < "$SEEN.shim" | tr -d ' ' || echo 0; }
line_of() { printf '%s\n' "$out" | grep -n -- "$1" | head -1 | cut -d: -f1; }
has() { printf '%s\n' "$out" | grep -q -- "$1"; }
never_started() { # the server and the shim must not have run
  [ "$(runs)" = 0 ] && [ "$(shim_runs)" = 0 ] && [ ! -f "$SEEN" ]
}
node_order() { # what the install's node was asked to run, in order: helper before server
  local h s
  h="$(grep -n 'pi-web-rotate-preview.mjs$' "$NODE_LOG" | head -1 | cut -d: -f1)"
  s="$(grep -n 'pi-web.js$' "$NODE_LOG" | head -1 | cut -d: -f1)"
  [ -n "$h" ] && [ -n "$s" ] && [ "$h" -lt "$s" ]
}

echo "== A. a start rotates before the server, on both launch paths"
fake_home direct
run_start
check "direct launch (no shim): exit 0" "$([ "$rc" = 0 ]; echo $?)" "rc=$rc $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
check "...the server ran once" "$([ "$(runs)" = 1 ]; echo $?)" "runs=$(runs)"
check "...and found NEW secrets in the manifest and in server/preview-props.json, the same in both" \
  "$([ "$(seen manifestRotated)" = true ] && [ "$(seen propsRotated)" = true ] && [ "$(seen agree)" = true ]; echo $?)" \
  "manifest=$(seen manifestRotated) props=$(seen propsRotated) agree=$(seen agree)"
check "...both files owner-only (600)" "$([ "$(seen modeManifest)" = 600 ] && [ "$(seen modeProps)" = 600 ]; echo $?)" "manifest=$(seen modeManifest) props=$(seen modeProps)"
check "...the install's own node ran the helper, and then the server" "$(node_order; echo $?)" "$(tr '\n' ' ' < "$NODE_LOG")"
check "...the log says so before it says it starts pi-web" \
  "$([ -n "$(line_of 'pi-web-rotate-preview: rotated')" ] && [ "$(line_of 'pi-web-rotate-preview: rotated')" -lt "$(line_of 'starting pi-web')" ]; echo $?)" "$(printf '%s' "$out" | tail -4 | tr '\n' ' ')"
check "...the direct path was used (no shim here)" "$(has 'starting pi-web directly'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
check "...no secret, current or build-time, in what the script printed" \
  "$([ "$("$REAL_NODE" "$W/probe.js" leak "$OUTF" "$PKG" "$BUILD")" = none ]; echo $?)" "leaked: $("$REAL_NODE" "$W/probe.js" leak "$OUTF" "$PKG" "$BUILD")"

fake_home shim
add_shim
run_start
check "through the Omnigent launcher shim: exit 0, the shim ran once" "$([ "$rc" = 0 ] && [ "$(shim_runs)" = 1 ]; echo $?)" "rc=$rc shim=$(shim_runs) $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
check "...the shim path was used, not the direct one" "$(has 'starting pi-web via Omnigent launcher' && ! has 'starting pi-web directly'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
check "...and the server it started found NEW secrets in both files, the same in both, owner-only" \
  "$([ "$(seen manifestRotated)" = true ] && [ "$(seen propsRotated)" = true ] && [ "$(seen agree)" = true ] && [ "$(seen modeProps)" = 600 ]; echo $?)" \
  "manifest=$(seen manifestRotated) props=$(seen propsRotated) agree=$(seen agree) mode=$(seen modeProps)"
check "...the helper ran before the shim started the server" "$(node_order; echo $?)" "$(tr '\n' ' ' < "$NODE_LOG")"

fake_home noisy
mv "$PA/bin/pi-web-rotate-preview.mjs" "$PA/bin/real-rotate-preview.mjs"
cat > "$PA/bin/pi-web-rotate-preview.mjs" <<'EOF'
import { main } from './real-rotate-preview.mjs';
process.stderr.write('NOISE-CANARY (node:1) Warning naming /some/private/path\n');
process.exitCode = main();
EOF
run_start
check "a Node warning next to the helper's line does not stop the start (exit 0, the server ran, the tree is rotated)" \
  "$([ "$rc" = 0 ] && [ "$(runs)" = 1 ] && [ "$(seen manifestRotated)" = true ] && [ "$(seen propsRotated)" = true ]; echo $?)" "rc=$rc runs=$(runs) $(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
check "...and only the helper's own line is in the log, not the warning" "$(has 'pi-web-rotate-preview: rotated' && ! has 'NOISE-CANARY'; echo $?)" "$(printf '%s' "$out" | tail -3 | tr '\n' ' ')"

fake_home "install root 測試 ünï"
run_start
check "an install root with spaces and non-ASCII characters in its path: direct launch exits 0, the server ran, the tree is rotated" \
  "$([ "$rc" = 0 ] && [ "$(runs)" = 1 ] && [ "$(seen manifestRotated)" = true ] && [ "$(seen propsRotated)" = true ] && [ "$(seen agree)" = true ]; echo $?)" \
  "rc=$rc runs=$(runs) $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
add_shim
run_start
check "...and through the Omnigent launcher shim too (the shim ran once, the tree is rotated)" \
  "$([ "$rc" = 0 ] && [ "$(shim_runs)" = 1 ] && [ "$(seen manifestRotated)" = true ] && [ "$(seen propsRotated)" = true ]; echo $?)" \
  "rc=$rc shim=$(shim_runs) $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"

echo "== B. a build without server/preview-props.json (Next 16.3) still starts"
fake_home next163 no-props
run_start
check "exit 0, the server ran, the manifest is rotated, no preview-props.json was invented" \
  "$([ "$rc" = 0 ] && [ "$(runs)" = 1 ] && [ "$(seen manifestRotated)" = true ] && [ "$(seen propsRotated)" = absent ] && [ ! -e "$PKG/.next/server/preview-props.json" ]; echo $?)" \
  "rc=$rc runs=$(runs) manifest=$(seen manifestRotated) props=$(seen propsRotated) $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"

echo "== C. every start rotates again"
fake_home twice
run_start; first="$("$REAL_NODE" "$W/probe.js" fingerprint "$PKG")"; run_start; second="$("$REAL_NODE" "$W/probe.js" fingerprint "$PKG")"
check "two starts, two different sets of secrets, and the server ran each time" \
  "$([ "$rc" = 0 ] && [ "$(runs)" = 1 ] && [ -n "$first" ] && [ "$first" != "$second" ] && [ "$(seen propsRotated)" = true ]; echo $?)" "rc=$rc runs=$(runs) differ=$([ "$first" != "$second" ] && echo yes || echo no)"

echo "== D. it refuses to start when it cannot rotate"
refused() { # refused LABEL: exit 1, "refusing to start", nothing started
  check "$1: exit 1" "$([ "$rc" = 1 ]; echo $?)" "rc=$rc"
  check "...says \"[pi-web] refusing to start:\"" "$(has '^\[pi-web\] refusing to start:'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
  check "...once: it stops at the first reason" "$([ "$(printf '%s\n' "$out" | grep -c '^\[pi-web\] refusing to start:')" = 1 ]; echo $?)" "lines=$(printf '%s\n' "$out" | grep -c '^\[pi-web\] refusing to start:')"
  check "...and neither the server nor the shim ran" "$(never_started; echo $?)" "runs=$(runs) shim=$(shim_runs)"
  check "...and the log names no path of the install" "$(! has "$PA"; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
}
if [ "$AM_ROOT" = 0 ]; then
  fake_home ro-server; add_shim
  chmod 555 "$PKG/.next/server"
  run_start
  refused "server/preview-props.json cannot be replaced (unwritable directory), shim installed"
  check "...the log names the file and an error code, and no path of the install" \
    "$(has 'server/preview-props.json cannot be replaced (E[A-Z]*)' && ! has "$PA"; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
  check "...and the manifest was not rotated either (all or nothing)" "$([ "$("$REAL_NODE" "$W/probe.js" untouched "$PKG" "$BUILD")" = yes ]; echo $?)"
  chmod 755 "$PKG/.next/server"
else
  echo "  SKIP  unwritable directory: running as root ignores directory modes"
fi

fake_home bad-props
printf '{ "previewModeId": ' > "$PKG/.next/server/preview-props.json"
run_start
refused "server/preview-props.json is malformed"
check "...the log says why" "$(has 'server/preview-props.json is not valid JSON (EINVAL)'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

fake_home bad-props-shim; add_shim
printf '{ "previewModeId": ' > "$PKG/.next/server/preview-props.json"
run_start
refused "server/preview-props.json is malformed, shim installed"

fake_home no-escape-hatch; add_shim
printf '{ "previewModeId": ' > "$PKG/.next/server/preview-props.json"
run_start PI_WEB_SKIP_ROTATE=1 PI_AGENT_SKIP_ROTATE=1 PI_WEB_NO_ROTATE=1 PI_AGENT_NO_ROTATE=1 PI_WEB_ROTATE_PREVIEW=0 \
  PI_AGENT_ROTATE_PREVIEW=0 SKIP_PREVIEW_ROTATION=1 PI_WEB_ALLOW_UNROTATED=1 PI_AGENT_INSECURE=1 FORCE=1 CI=1 DEBUG=1
refused "server/preview-props.json is malformed, with every 'skip it' switch one could guess set in the environment"

fake_home no-manifest
rm -f "$PKG/.next/prerender-manifest.json"
run_start
refused "prerender-manifest.json is missing"

fake_home no-helper; add_shim
rm -f "$PA/bin/pi-web-rotate-preview.mjs"
run_start
refused "the helper is not installed, shim installed"
check "...the log says which file is missing and how to fix it" "$(has 'pi-web-rotate-preview.mjs is missing' && has 'run the installer again'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

fake_home no-helper-direct
rm -f "$PA/bin/pi-web-rotate-preview.mjs"
run_start
refused "the helper is not installed, direct launch"

fake_home failing-helper
cat > "$PA/bin/pi-web-rotate-preview.mjs" <<'EOF'
process.stdout.write('pi-web-rotate-preview: rotated prerender-manifest.json, server/preview-props.json\n'); process.exit(3);
EOF
run_start
refused "the helper says it rotated but exits 3 (an exit code that is not 0 always wins)"
check "...the log carries the helper's exit code" "$(has 'helper exit 3'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

fake_home silent-helper
printf 'process.exit(0);\n' > "$PA/bin/pi-web-rotate-preview.mjs"
run_start
refused "the helper exits 0 and says nothing (a no-op is not a success)"
check "...the log says there was no message" "$(has 'helper exit 0): no message from the helper'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

fake_home noisy-failing
cat > "$PA/bin/pi-web-rotate-preview.mjs" <<'EOF'
process.stderr.write('NOISE-CANARY /some/private/path\n');
process.exit(4);
EOF
run_start
refused "the helper exits 4 with only a noise line on stderr"
check "...the log has the exit code and no message, not the noise" "$(has 'helper exit 4): no message from the helper' && ! has 'NOISE-CANARY'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

fake_home no-node
rm -f "$PA/node/bin/node"
run_start
refused "the install's node is missing"
check "...the log has the exit code, and the shell's own message naming the node is left out" "$(has 'helper exit 127): no message from the helper'; echo $?)" "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

echo "== E. what stays as it was"
fake_home no-tree
rm -rf "$PA/piweb"
run_start
check "no pi-web tree at all: exit 127 and the old message, nothing started" "$([ "$rc" = 127 ] && has 'pi-web: cannot find pi-web.js under' && never_started; echo $?)" "rc=$rc $(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

fake_home no-tree-shim
add_shim
rm -rf "$PA/piweb"
run_start
check "no pi-web tree, launcher shim installed: exit 127 as well, and the shim never ran (before the rotation step existed, the shim path went ahead; it could serve a tree this script has not rotated)" \
  "$([ "$rc" = 127 ] && has 'pi-web: cannot find pi-web.js under' && never_started; echo $?)" "rc=$rc shim=$(shim_runs) $(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

START="$BIN/pi-web-start.sh"
check "set -euo pipefail is still the script's mode" "$(grep -q '^set -euo pipefail$' "$START"; echo $?)"
check "the script still parses (bash -n)" "$(/bin/bash -n "$START"; echo $?)"
# What bash 3.2 (macOS /bin/bash) does not have. A static check; it does not replace a run on a Mac.
bad="$(grep -nE 'mapfile|readarray|declare -A|local -A|coproc|&>>|\|&|\[\[ +-v|wait -n|read -[a-zA-Z]*[Ni] |\$\{[A-Za-z_0-9]+(,,|\^\^|@[QEPAaU])\}|EPOCHSECONDS|EPOCHREALTIME' "$START" || true)"
check "nothing newer than bash 3.2 in the script (static check)" "$([ -z "$bad" ]; echo $?)" "$bad"

echo "== F. the installer ships the helper"
INSTALL="$HERE/install.sh"
# the wire stage's file list: the helper is in it, and ahead of the start script (an install that stops half way
# must leave the old start script with the new helper, never the new start script without its helper)
list="$(grep -E '^  for f in .* pi-web-start\.sh ' "$INSTALL" | head -1)"
before="${list%% pi-web-start.sh *}"
check "install.sh lists pi-web-rotate-preview.mjs in the wire stage, ahead of pi-web-start.sh" \
  "$([ -n "$list" ] && case " $before " in *" pi-web-rotate-preview.mjs "*) true ;; *) false ;; esac; echo $?)" "list found: $([ -n "$list" ] && echo yes || echo no)"
check "install.sh stops the wire stage when the helper was not installed (it must not be skipped like a missing optional file)" \
  "$(grep -qF '[ -x "$PA_BIN_DIR/pi-web-rotate-preview.mjs" ]' "$INSTALL" && grep -q 'pi-web-rotate-preview.mjs was not installed' "$INSTALL"; echo $?)"

mk_tree() { # mk_tree NAME [without-helper]: the installer's own files, as a source tree
  mkdir -p "$W/$1"
  cp -R "$HERE/install.sh" "$HERE/lib" "$HERE/rootfs" "$W/$1/"
  [ "${2:-}" != without-helper ] || rm -f "$W/$1/rootfs/bin/pi-web-rotate-preview.mjs"
}
run_wire() { # run_wire TREE INSTALL-ROOT: the wire stage alone, env -i, nothing outside INSTALL-ROOT and the temp HOME
  wout="$(cd / && env -i PATH=/usr/bin:/bin HOME="$W/wire-realhome" PI_AGENT_HOME="$2" /bin/bash "$W/$1/install.sh" wire 2>&1)"; wrc=$?
}
mkdir -p "$W/wire-realhome"
mk_tree src-with
run_wire src-with "$W/wire1"
check "install.sh wire with the helper in the tree: exit 0" "$([ "$wrc" = 0 ]; echo $?)" "rc=$wrc $(printf '%s' "$wout" | tail -2 | tr '\n' ' ')"
check "...the helper is installed next to the start script, executable" \
  "$([ -f "$W/wire1/bin/pi-web-rotate-preview.mjs" ] && [ -x "$W/wire1/bin/pi-web-rotate-preview.mjs" ] && [ -x "$W/wire1/bin/pi-web-start.sh" ]; echo $?)"
check "...and it is the helper of the tree, byte for byte" "$(cmp -s "$HERE/rootfs/bin/pi-web-rotate-preview.mjs" "$W/wire1/bin/pi-web-rotate-preview.mjs"; echo $?)"
run_wire src-with "$W/wire1"
check "...a second run over the same install converges (exit 0)" "$([ "$wrc" = 0 ]; echo $?)" "rc=$wrc"
check "...the helper has mode 0755 exactly, and so has the start script" \
  "$([ -n "$(find "$W/wire1/bin/pi-web-rotate-preview.mjs" -perm 755 -print)" ] && [ -n "$(find "$W/wire1/bin/pi-web-start.sh" -perm 755 -print)" ]; echo $?)"

# an upgrade: an older install has its old start script and no helper; the wire stage brings both up to the tree's
mk_tree src-upgrade
mkdir -p "$W/wire3/bin"
printf '#!/bin/bash\n# the start script of an older release\nexit 0\n' > "$W/wire3/bin/pi-web-start.sh"; chmod 755 "$W/wire3/bin/pi-web-start.sh"
run_wire src-upgrade "$W/wire3"
check "an upgrade over an older install (old start script, no helper): exit 0" "$([ "$wrc" = 0 ]; echo $?)" "rc=$wrc $(printf '%s' "$wout" | tail -2 | tr '\n' ' ')"
check "...it now has the tree's start script and the tree's helper, both with mode 0755" \
  "$(cmp -s "$HERE/rootfs/bin/pi-web-start.sh" "$W/wire3/bin/pi-web-start.sh" && cmp -s "$HERE/rootfs/bin/pi-web-rotate-preview.mjs" "$W/wire3/bin/pi-web-rotate-preview.mjs" \
     && [ -n "$(find "$W/wire3/bin/pi-web-rotate-preview.mjs" -perm 755 -print)" ] && [ -n "$(find "$W/wire3/bin/pi-web-start.sh" -perm 755 -print)" ]; echo $?)"

# what the wire stage installed is what runs: its start script finds its helper and rotates a tree
PA="$W/wire1"; PKG="$PA/piweb/lib/node_modules/@agegr/pi-web"; SEEN="$PA/seen"; BUILD="$PA/build-time.json"; NODE_LOG="$PA/node.log"; OUTF="$PA/out.txt"
mkdir -p "$PKG/bin" "$PKG/.next/server" "$PA/node/bin" "$PA/home" "$PA/data" "$PA/logs"
ln -s "$REAL_NODE" "$PA/node/bin/node"
cp "$W/fake-pi-web.js" "$PKG/bin/pi-web.js"
"$REAL_NODE" "$W/probe.js" make "$PKG" "$BUILD"
run_start
check "an install the wire stage made starts, and its start script rotated the tree with its own helper" \
  "$([ "$rc" = 0 ] && [ "$(runs)" = 1 ] && [ "$(seen manifestRotated)" = true ] && [ "$(seen propsRotated)" = true ] && [ "$(seen agree)" = true ]; echo $?)" \
  "rc=$rc runs=$(runs) manifest=$(seen manifestRotated) props=$(seen propsRotated) $(printf '%s' "$out" | tail -2 | tr '\n' ' ')"

mk_tree src-without without-helper
run_wire src-without "$W/wire2"
check "install.sh wire from a tree that lacks the helper: stops with a non-zero exit" "$([ "$wrc" != 0 ]; echo $?)" "rc=$wrc"
check "...and says which file is missing and where to read about it" \
  "$(printf '%s' "$wout" | grep -q 'pi-web-rotate-preview.mjs was not installed' && printf '%s' "$wout" | grep -q 'section 23'; echo $?)" "$(printf '%s' "$wout" | tail -2 | tr '\n' ' ')"
check "...and installed no helper" "$([ ! -e "$W/wire2/bin/pi-web-rotate-preview.mjs" ]; echo $?)"

echo
printf 'pi-web-start.sh preview rotation: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
