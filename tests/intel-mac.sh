#!/bin/bash
# Intel Macs: what lets the Omnigent plugin install its own omnigent there.
#
# Why this exists. On an Intel Mac the plugin's `uv tool install omnigent==<pin>` resolves afresh and picks
# cryptography >= 49 and argon2-cffi-bindings 26, which publish no x86_64 macOS wheel. uv falls back to their
# sdists, the cryptography build fails even with the Command Line Tools (its Rust crate finds no OpenSSL
# headers), and the Omnigent tab stays in DEPENDENCIES_MISSING -- found on the first two Intel Macs installed.
# Once that install works, a second Intel-only failure follows it: the first run of the new omnigent takes
# 4-6 s there, and the plugin probes it with a 5 s limit. This suite checks each piece and then the real thing:
#   0  the four plugin patch scripts list the pinned plugin version and apply to it (tests/plugin-patch-coverage.mjs):
#      a version missing from a list is a FAIL here, not a script that prints SKIPPING and leaves the plugin as it was
#   A  vendor/omnigent-requirements.lock pins both twice: once for Intel Macs, once for everything else
#   B  the darwin patch makes the plugin pass --constraints "$PI_OMNIGENT_UV_CONSTRAINTS" to that install,
#      while reviewed 0.3.35+ keeps its longer upstream probe and final maintenance guard
#   C  pi-agent-env.sh sets the variable on every platform once the omnigent stage has kept the lock (Intel Macs
#      only, before 0.2.19), leaves a value that was set before alone, and sets nothing without the lock
#   D  with the pinned uv: the lock selects the right pins on this machine, and the Intel pins are still
#      uv's own answer to the command the lock's header documents
#   E  on an Intel Mac: the venv, a plain constrained install and the patched plugin's own install all
#      succeed with source builds forbidden
#
#   tests/intel-mac.sh
#
# A-C are hermetic: temp directories and the pinned plugin tarball (verified against lib/pins.sh), nothing
# else. D needs the pinned uv and the network; E needs an Intel Mac as well. Without them they are skipped.
#
# Environment (all optional):
#   PA_TEST_NODE          node to use (default: node on PATH, else the install's scoped node)
#   PA_TEST_UV            the pinned uv (default: the install's)
#   PA_TEST_PLUGIN_TGZ    a local copy of the pinned plugin tarball, for offline runs (still verified)
#   PA_TEST_CACHE         where downloads are kept (default $TMPDIR/pi-agent-test-cache)
#   PA_TEST_KEEP=1        keep the work directory for inspection
#   PA_TEST_OFFLINE=1     run only owned A-C fixtures; no uv discovery/network probe/D-E
#   PA_TEST_REQUIRE_REAL  1: a layer that needs a real library FAILS instead of being skipped; 0: skip on purpose; unset:
#                         required where CI is true. tests/ci-real-environment.sh builds the environment for them
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/pins.sh
. "$HERE/lib/pins.sh"
pass=0; fail=0
ok()   { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()   { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; }
# A layer that needs a real library (Omnigent 0.23.0, psutil, the pinned uv): a SKIP on a machine without it, a FAIL where
# it must run. Required when PA_TEST_REQUIRE_REAL=1, or when that is empty and CI is true (CI sets it); PA_TEST_REQUIRE_REAL=0
# skips on purpose. tests/ci-real-environment.sh builds what these layers read (docs/TESTING.md, "Counts per environment").
skip_real() {
  case "${PA_TEST_REQUIRE_REAL:-${CI:-}}" in
    1|true) no "$1" "required here (PA_TEST_REQUIRE_REAL=1 or CI=true), so it is not skipped: build the environment with tests/ci-real-environment.sh, or set PA_TEST_REQUIRE_REAL=0 to skip these layers on purpose" ;;
    *) skip "$1" ;;
  esac
}
die()  { printf 'intel-mac tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
# relay: the node checks print "ok <name>" or "no <name>\t<detail>"; count them here.
relay() {
  local line
  while IFS= read -r line; do
    case "$line" in
      ok\ *) ok "${line#ok }" ;;
      no\ *) line="${line#no }"; no "${line%%	*}" "${line#*	}" ;;
      *)     printf '        %s\n' "$line" ;;
    esac
  done
}

# Where to LOOK (read-only) for node and uv when none is given: an existing install's.
INSTALL_HOME="${PA_TEST_INSTALL_HOME:-${PI_AGENT_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}}"
unset PI_AGENT_HOME PI_AGENT_DATA_DIR PI_OMNIGENT_UV_CONSTRAINTS UV_CONSTRAINT

NODE="${PA_TEST_NODE:-$(command -v node || true)}"
[ -x "$NODE" ] || NODE="$INSTALL_HOME/node/bin/node"
[ -x "$NODE" ] || die "no node found (set PA_TEST_NODE)"

LOCK="$HERE/vendor/omnigent-requirements.lock"
INTEL="platform_machine == 'x86_64' and sys_platform == 'darwin'"
NOT_INTEL="platform_machine != 'x86_64' or sys_platform != 'darwin'"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-intel-test.XXXXXX")" || die "cannot create a work directory"
cleanup() { [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }; rm -rf "${WORK:?}"; }
trap cleanup EXIT
CACHE="${PA_TEST_CACHE:-${TMPDIR:-/tmp}/pi-agent-test-cache}"
mkdir -p "$CACHE"

# --- the pinned plugin, verified before use ---------------------------------------------
TGZ="${PA_TEST_PLUGIN_TGZ:-$CACHE/woowtech-pi-omnigent-plugin-$PIN_OMNIGENT_PLUGIN_VERSION.tgz}"
if [ ! -f "$TGZ" ] || [ "$(sha256_file "$TGZ")" != "$PIN_OMNIGENT_PLUGIN_SHA256" ]; then
  [ -z "${PA_TEST_PLUGIN_TGZ:-}" ] || die "PA_TEST_PLUGIN_TGZ does not match the pinned sha256 $PIN_OMNIGENT_PLUGIN_SHA256"
  echo "fetching $PIN_OMNIGENT_PLUGIN_TGZ"
  curl -fsSL --retry 3 -o "$TGZ.part" "$PIN_OMNIGENT_PLUGIN_TGZ" || die "cannot download the pinned plugin"
  got="$(sha256_file "$TGZ.part")"
  [ "$got" = "$PIN_OMNIGENT_PLUGIN_SHA256" ] || { rm -f "$TGZ.part"; die "sha256 of the downloaded plugin is $got, lib/pins.sh pins $PIN_OMNIGENT_PLUGIN_SHA256 -- refusing to use it"; }
  mv "$TGZ.part" "$TGZ"
fi
PRISTINE="$WORK/pristine"; mkdir -p "$PRISTINE"
tar xzf "$TGZ" --strip-components=1 -C "$PRISTINE" || die "cannot unpack the plugin"

echo "== 0. every plugin patch covers the pinned plugin $PIN_OMNIGENT_PLUGIN_VERSION (a version missing from a list fails here, it is not skipped)"
# shellcheck source=plugin-patch-coverage.sh
. "$HERE/tests/plugin-patch-coverage.sh"
plugin_patch_coverage "$NODE" "$HERE" "$TGZ" "$WORK"

echo "== A. the lock: two complementary pins for each package without an x86_64 macOS wheel, nothing else marked"
# Through a file, not a pipe: the counters must be updated in this shell (bash 3.2 has no lastpipe).
cat > "$WORK/lock-check.cjs" <<'JS'
const fs = require('fs');
const [file, INTEL, NOT_INTEL] = process.argv.slice(2);
const lines = fs.readFileSync(file, 'utf8').split('\n');
const pins = [];
lines.forEach((line, i) => {
  const m = /^([A-Za-z0-9._-]+)==([^\s;\\]+)(?: ; ([^\\]*?))?\s*(?:\\)?$/.exec(line);
  if (m) pins.push({ name: m[1].toLowerCase(), version: m[2], marker: m[3] || '',
    hashed: /^\s+--hash=sha256:[0-9a-f]{64}/.test(lines[i + 1] || '') });
});
const say = (pass, name, detail = '') => console.log(pass ? `ok ${name}` : `no ${name}\t${detail}`);
for (const name of ['cryptography', 'argon2-cffi-bindings']) {
  const mine = pins.filter(p => p.name === name);
  const intel = mine.filter(p => p.marker === INTEL), rest = mine.filter(p => p.marker === NOT_INTEL);
  say(mine.length === 2 && intel.length === 1 && rest.length === 1,
    `${name}: one pin for Intel Macs, one for every other platform`, JSON.stringify(mine));
  if (intel.length === 1 && rest.length === 1)
    say(intel[0].version !== rest[0].version, `${name}: the two pins differ (Intel ${intel[0].version}, elsewhere ${rest[0].version})`);
}
const marked = pins.filter(p => p.marker && !['cryptography', 'argon2-cffi-bindings'].includes(p.name));
say(marked.length === 0, 'no other pin carries a marker', marked.map(p => p.name).join(', '));
const unmarked = pins.filter(p => !p.marker).map(p => p.name);
const twice = unmarked.filter((n, i) => unmarked.indexOf(n) !== i);
say(twice.length === 0, 'every other package is pinned exactly once', twice.join(', '));
const bare = pins.filter(p => !p.hashed);
say(bare.length === 0, `all ${pins.length} pins carry sha256 hashes (the omnigent stage installs with --require-hashes)`, bare.map(p => p.name).join(', '));
JS
"$NODE" "$WORK/lock-check.cjs" "$LOCK" "$INTEL" "$NOT_INTEL" > "$WORK/lock-check.out" 2>&1
relay < "$WORK/lock-check.out"

echo "== B. the darwin patch: constraints retained, obsolete warm-up absent, maintenance still required"
PATCH="$HERE/rootfs/bin/omnigent-plugin-darwin-patch.mjs"
P="$WORK/patched"; cp -R "$PRISTINE" "$P"
"$NODE" "$PATCH" "$P" > "$WORK/patch1.log" 2>&1
if grep -q "uv-constraints (Woow native installer)" "$P/src/installer.mjs" \
   && grep -qF "args.push('--constraints', env.PI_OMNIGENT_UV_CONSTRAINTS)" "$P/src/installer.mjs" \
   && ! grep -q "first-launch (Woow native installer)" "$P/src/installer.mjs" \
   && grep -qF 'maintenancePreservation = await maintenance(' "$P/src/installer.mjs"; then
  ok "constraints without obsolete warm-up, final maintenance retained (plugin $PIN_OMNIGENT_PLUGIN_VERSION)"
else
  no "constraints/warm-up/maintenance shape (plugin $PIN_OMNIGENT_PLUGIN_VERSION)" "$(tr '\n' ' ' < "$WORK/patch1.log" | cut -c1-300)"
fi
before="$(sha256_file "$P/src/installer.mjs")"
"$NODE" "$PATCH" "$P" > "$WORK/patch2.log" 2>&1
if [ "$(sha256_file "$P/src/installer.mjs")" = "$before" ] && ! grep -q '\] patched ' "$WORK/patch2.log" \
   && grep -q "uv-constraints (Woow native installer)" "$P/src/installer.mjs" && ! grep -qE 'SKIPPING|WARN:' "$WORK/patch2.log"; then
  ok "a second run changes nothing (every edit reports already patched)"
else
  no "a second run changes nothing (every edit reports already patched)" "$(tr '\n' ' ' < "$WORK/patch2.log" | cut -c1-300)"
fi

# Drive the real installDependencies() with a stand-in uv: record every command it would run.
cat > "$WORK/drive.mjs" <<'JS'
import path from 'node:path';
import { pathToFileURL } from 'node:url';
const [installer, platform, arch, constraints, mode, proof] = process.argv.slice(2);
const installedVersion = process.env.PA_TEST_OMNI_VERSION;   // what the stand-in's discovery reports once omnigent is there
const { installDependencies } = await import(pathToFileURL(installer).href);
const stateDir = process.env.PA_TEST_STATE;
const managed = path.join(stateDir, 'bin', 'omnigent');
let installed = mode === 'update';
const discover = async () => ({
  uv: { available: true, path: '/stand-in/uv', version: '0.12.10' },
  python: { available: true, path: '/stand-in/python3', version: '3.12.12' },
  omnigent: installed ? { available: true, path: managed, version: installedVersion } : { available: false, path: null },
});
const calls = [];
let maintenanceCalls = 0;
// Explicit fixture at the installer's maintenance callback, never a production bypass.
// This checks orchestration only; no SDK/guard source is admitted by this synthetic result.
const maintenance = async (tool, options) => {
  if (tool.path !== managed || options.stateDir !== stateDir) throw Error('wrong fixture identity');
  maintenanceCalls++;
  return { ok: proof !== 'refuse', state: 'synthetic-fixture' };
};
const run = async (command, args, options = {}) => {
  calls.push({ command, args, timeoutMs: options.timeoutMs, linkMode: options.env?.UV_LINK_MODE });
  if (args[0] === 'tool') installed = true;
  return { code: 0, stdout: '', stderr: '' };
};
const env = { PATH: '/usr/bin:/bin', HOME: stateDir, UV_LINK_MODE: 'hardlink', ...(constraints ? { PI_OMNIGENT_UV_CONSTRAINTS: constraints } : {}) };
// inUse/diskLow: the seams of plugins that replace a drifted Omnigent (older plugins ignore them); no /proc scan or statfs here.
const result = await installDependencies({ env, home: stateDir, stateDir, run, discover, maintenance, platform, arch, update: mode === 'update',
  inUse: async () => ({ inUse: false, known: true }), diskLow: () => false });
const at = calls.findIndex(c => c.args[0] === 'tool' && c.args[1] === 'install');
if (at < 0 || calls[at].linkMode !== 'copy' || env.UV_LINK_MODE !== 'hardlink') throw Error('copy-mode/caller-env regression');
console.log(JSON.stringify({ argv: at >= 0 ? calls[at].args : null,
  firstRun: calls.slice(at + 1).filter(c => c.command === managed && c.args[0] === '--version'),
  maintenanceCalls, ok: result.ok, issues: result.issues }));
JS
# The Omnigent release that the plugin under test installs for itself (see tests/omnigent-pin-consistency.sh for
# the check that it is PIN_OMNIGENT_VERSION): what a stand-in for its discovery reports once omnigent is installed.
PLUGIN_PIN="$(sed -n "s/^  omnigent: '\([^']*\)',\$/\1/p" "$PRISTINE/src/installer.mjs" | head -1)"
[ -n "$PLUGIN_PIN" ] || die "cannot read the Omnigent pin from the plugin's src/installer.mjs"
drive() {  # drive <installer.mjs> <platform> <arch> <constraints or ""> <install|update>
  local state; state="$(mktemp -d "$WORK/state.XXXXXX")"
  PA_TEST_STATE="$state" PA_TEST_OMNI_VERSION="$PLUGIN_PIN" "$NODE" "$WORK/drive.mjs" "$@" 2>&1
}
expect() {  # expect <name> <json> <node condition on o.argv / o.firstRun>
  if printf '%s' "$2" | "$NODE" -e "const o=JSON.parse(require('fs').readFileSync(0,'utf8')); process.exit(o.argv && ($3) ? 0 : 1)" 2>/dev/null; then ok "$1"
  else no "$1" "$2"; fi
}
C="$WORK/omnigent/requirements.lock"
out="$(drive "$P/src/installer.mjs" darwin x64 "$C" install)"
expect "Intel Mac, variable set: uv tool install gets --constraints <the lock>, ahead of the omnigent requirement" "$out" \
  "o.argv.indexOf('--constraints') >= 0 && o.argv[o.argv.indexOf('--constraints') + 1] === '$C' && o.argv.indexOf('--constraints') < o.argv.findIndex(a => a.startsWith('omnigent=='))"
expect "...has no obsolete warm-up and still requires final maintenance" "$out" \
  "o.firstRun.length === 0 && o.maintenanceCalls === 1 && o.ok === true"
out="$(drive "$P/src/installer.mjs" darwin x64 "$C" update)"
expect "...and on update (--force, --constraints, no warm-up, final maintenance)" "$out" \
  "o.argv.includes('--force') && o.argv.includes('--constraints') && o.firstRun.length === 0 && o.maintenanceCalls === 1 && o.ok === true"
out="$(drive "$P/src/installer.mjs" darwin x64 "" install)"
expect "variable unset: no --constraints, final maintenance required" "$out" "!o.argv.includes('--constraints') && o.maintenanceCalls === 1 && o.ok === true"
out="$(drive "$P/src/installer.mjs" darwin arm64 "" install)"
expect "Apple silicon: no warm-up/constraints, final maintenance required" "$out" "o.firstRun.length === 0 && !o.argv.includes('--constraints') && o.maintenanceCalls === 1 && o.ok === true"
out="$(drive "$PRISTINE/src/installer.mjs" linux x64 "$C" install)"
expect "the unpatched plugin ignores the variable and does no first run (the edits are what do both)" "$out" \
  "!o.argv.includes('--constraints') && o.firstRun.length === 0 && o.maintenanceCalls === 1 && o.ok === true"
out="$(drive "$P/src/installer.mjs" darwin x64 "$C" install refuse)"
expect "a failed maintenance fixture blocks readiness after the constrained install" "$out" \
  "o.maintenanceCalls === 1 && o.ok === false"

echo "== C. pi-agent-env.sh sets PI_OMNIGENT_UV_CONSTRAINTS on every platform once the omnigent stage has kept the lock"
env_case() {  # env_case <uname -s> <uname -m> <lock present: 1|0> [value to export before sourcing: "-" for none]  -> the variable, empty when unset
  local h="$WORK/home-$1-$2-$3-${4:--}" fake="$WORK/uname-$1-$2" pre=()
  mkdir -p "$h/bin" "$h/omnigent" "$fake"
  [ "$3" = 1 ] && cp "$LOCK" "$h/omnigent/requirements.lock"
  printf '#!/bin/sh\ncase "$1" in -m) echo %s ;; *) echo %s ;; esac\n' "$2" "$1" > "$fake/uname"; chmod 755 "$fake/uname"
  [ -z "${4:-}" ] || [ "${4:-}" = "-" ] || pre=("PI_OMNIGENT_UV_CONSTRAINTS=${4#=}")
  env -i PATH="$fake:/usr/bin:/bin" PI_AGENT_HOME="$h" ${pre[@]+"${pre[@]}"} /bin/bash -c '. "$1" && printf "%s" "${PI_OMNIGENT_UV_CONSTRAINTS-<unset>}"' _ "$HERE/rootfs/bin/pi-agent-env.sh"
}
for combo in "Darwin x86_64:Intel Mac" "Darwin arm64:Apple silicon Mac" "Linux x86_64:Linux x86_64" "Linux aarch64:Linux aarch64"; do
  os="${combo%% *}"; rest="${combo#* }"; arch="${rest%%:*}"; label="${combo##*:}"
  v="$(env_case "$os" "$arch" 1)"
  [ "$v" = "$WORK/home-$os-$arch-1--/omnigent/requirements.lock" ] && ok "$label: set, to the lock the omnigent stage kept" || no "$label: set, to the lock the omnigent stage kept" "got '$v'"
  v="$(env_case "$os" "$arch" 0)"
  [ "$v" = "<unset>" ] && ok "$label before the omnigent stage ran (no lock yet): unset" || no "$label before the omnigent stage ran (no lock yet): unset" "got '$v'"
done
v="$(env_case Linux x86_64 1 /somewhere/else.txt)"
[ "$v" = "/somewhere/else.txt" ] && ok "a value exported before the file is sourced is kept" || no "a value exported before the file is sourced is kept" "got '$v'"
v="$(env_case Linux x86_64 1 =)"
[ -z "$v" ] && ok "...and so is an empty one: that is how the constraints are turned off" || no "...and so is an empty one: that is how the constraints are turned off" "got '$v'"

UV=""
NET=0
if [ "${PA_TEST_OFFLINE:-}" != 1 ]; then
for c in "${PA_TEST_UV:-}" "$INSTALL_HOME/bin/uv"; do
  [ -n "$c" ] && [ -x "$c" ] && [ "$("$c" --version 2>/dev/null | awk '{print $2}')" = "$PIN_UV_VERSION" ] && { UV="$c"; break; }
done
curl -fsS -o /dev/null --max-time 15 https://pypi.org/simple/cryptography/ 2>/dev/null && NET=1
fi
IS_INTEL=0; [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = x86_64 ] && IS_INTEL=1
pin_of() {  # pin_of <package> <marker or ""> -> its version in the lock
  "$NODE" -e '
    const [file, name, marker] = process.argv.slice(1);
    for (const l of require("fs").readFileSync(file, "utf8").split("\n")) {
      const m = /^([A-Za-z0-9._-]+)==([^\s;\\]+)(?: ; ([^\\]*?))?\s*(?:\\)?$/.exec(l);
      if (m && m[1].toLowerCase() === name && (m[3] || "") === marker) { console.log(m[2]); break; }
    }' "$LOCK" "$1" "$2"
}

echo "== D. with the pinned uv: what the lock installs here, and where the Intel pins come from"
if [ -z "$UV" ] || [ "$NET" = 0 ]; then
  if [ "${PA_TEST_OFFLINE:-}" = 1 ]; then skip "needs uv $PIN_UV_VERSION (set PA_TEST_UV) and access to pypi.org (PA_TEST_OFFLINE=1: not looked for)"
  else skip_real "needs uv $PIN_UV_VERSION (set PA_TEST_UV) and access to pypi.org"; fi
else
  export UV_CACHE_DIR="$CACHE/uv-cache" UV_PYTHON_INSTALL_DIR="$CACHE/python"
  "$UV" venv -q --python "$PIN_PYTHON_VERSION" "$WORK/venv" > "$WORK/venv.log" 2>&1 || no "a $PIN_PYTHON_VERSION venv to install into" "$(tail -2 "$WORK/venv.log")"
  if [ "$IS_INTEL" = 1 ]; then want_c="$(pin_of cryptography "$INTEL")"; want_a="$(pin_of argon2-cffi-bindings "$INTEL")"; where="this Intel Mac"
  else want_c="$(pin_of cryptography "$NOT_INTEL")"; want_a="$(pin_of argon2-cffi-bindings "$NOT_INTEL")"; where="this $(uname -s) $(uname -m) machine"; fi
  "$UV" pip sync --dry-run --python "$WORK/venv/bin/python" --require-hashes "$LOCK" > "$WORK/dry.log" 2>&1
  if grep -qx " + cryptography==$want_c" "$WORK/dry.log" && grep -qx " + argon2-cffi-bindings==$want_a" "$WORK/dry.log"; then
    ok "on $where the lock installs cryptography $want_c and argon2-cffi-bindings $want_a"
  else
    no "on $where the lock installs cryptography $want_c and argon2-cffi-bindings $want_a" "$(grep -E 'cryptography|argon2|error' "$WORK/dry.log" | tr '\n' ' ')"
  fi
  n="$("$NODE" -e 'const s=new Set(); for (const l of require("fs").readFileSync(process.argv[1],"utf8").split("\n")) { const m=/^([A-Za-z0-9._-]+)==/.exec(l); if (m) s.add(m[1].toLowerCase()); } console.log(s.size)' "$LOCK")"
  grep -q "Would install $n packages" "$WORK/dry.log" && ok "...$n packages, one pin of each" || no "...$n packages, one pin of each" "$(grep 'Would install' "$WORK/dry.log")"

  # The header's derivation, rerun: the other pins as constraints, wheels only, for an Intel Mac.
  echo "omnigent==$PIN_OMNIGENT_VERSION" > "$WORK/requirements.in"
  "$NODE" -e '
    for (const l of require("fs").readFileSync(process.argv[1], "utf8").split("\n")) {
      const m = /^([A-Za-z0-9._-]+)==([^\s;\\]+)/.exec(l);
      if (m && !["cryptography", "argon2-cffi-bindings"].includes(m[1].toLowerCase())) console.log(`${m[1]}==${m[2]}`);
    }' "$LOCK" > "$WORK/others.txt"
  MACOSX_DEPLOYMENT_TARGET=13.0 "$UV" pip compile -q "$WORK/requirements.in" -c "$WORK/others.txt" \
    --python-version 3.12 --python-platform x86_64-apple-darwin --only-binary :all: --generate-hashes \
    --no-header -o "$WORK/intel.lock" > "$WORK/compile.log" 2>&1
  hashes_of() {  # hashes_of <file> <package> <marker or ""> -> its sorted sha256 list
    "$NODE" -e '
      const [file, name, marker] = process.argv.slice(1); const lines = require("fs").readFileSync(file, "utf8").split("\n");
      const at = lines.findIndex(l => { const m = /^([A-Za-z0-9._-]+)==[^\s;\\]+(?: ; ([^\\]*?))?\s*(?:\\)?$/.exec(l); return m && m[1].toLowerCase() === name && (m[2] || "") === marker; });
      const out = []; for (let i = at + 1; at >= 0 && i < lines.length && /^\s+--hash=/.test(lines[i]); i++) out.push(lines[i].trim().replace(/ \\$/, ""));
      console.log(out.sort().join(" "));' "$1" "$2" "$3"
  }
  for p in cryptography argon2-cffi-bindings; do
    mine="$(pin_of "$p" "$INTEL")"; theirs="$("$NODE" -e '
      for (const l of require("fs").readFileSync(process.argv[1], "utf8").split("\n")) { const m = /^([A-Za-z0-9._-]+)==([^\s;\\]+)/.exec(l); if (m && m[1].toLowerCase() === process.argv[2]) { console.log(m[2]); break; } }' "$WORK/intel.lock" "$p" 2>/dev/null)"
    if [ -n "$mine" ] && [ "$mine" = "$theirs" ] && [ "$(hashes_of "$LOCK" "$p" "$INTEL")" = "$(hashes_of "$WORK/intel.lock" "$p" "")" ]; then
      ok "$p: the Intel pin ($mine) and its hashes are exactly uv's answer to the lock header's command"
    else
      no "$p: the Intel pin ($mine) and its hashes are exactly uv's answer to the lock header's command" "uv resolves ${theirs:-nothing}: $(tail -2 "$WORK/compile.log" | tr '\n' ' ')"
    fi
  done
  # The way the plugin uses the lock: `uv tool install omnigent==<pin> --constraints <lock>` resolves the pin against it. Resolved
  # here with `uv pip compile` for this platform, that must give back exactly the lock's pins for it: no conflict, nothing
  # added, nothing moved. (jeepney and secretstorage are Linux-only, so a Mac has two pins fewer.)
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) plat=x86_64-manylinux_2_36; wheels="" ;;
    Linux-aarch64|Linux-arm64) plat=aarch64-manylinux_2_36; wheels="" ;;
    Darwin-arm64) plat=aarch64-apple-darwin; wheels="" ;;
    Darwin-x86_64) plat=x86_64-apple-darwin; wheels="--only-binary :all:" ;;
    *) plat="" ;;
  esac
  if [ -z "$plat" ]; then skip "the plugin's constrained resolution: no uv target known for $(uname -s) $(uname -m)"
  else
    # shellcheck disable=SC2086
    MACOSX_DEPLOYMENT_TARGET=13.0 "$UV" pip compile -q "$WORK/requirements.in" -c "$LOCK" --python-version 3.12 --python-platform "$plat" $wheels \
      --no-header --no-annotate -o "$WORK/constrained.txt" > "$WORK/constrained.log" 2>&1
    if "$NODE" -e '
      const [lock, got, intel, darwin, INTEL, NOT_INTEL] = process.argv.slice(1); const fs = require("fs");
      const pins = text => { const o = {}; for (const l of text.split("\n")) { const m = /^([A-Za-z0-9._-]+)==([^\s;\\]+)(?: ; ([^\\]*?))?\s*(?:\\)?$/.exec(l); if (m) { const mk = m[3] || ""; if (mk === (intel === "1" ? INTEL : NOT_INTEL) || mk === "") o[m[1].toLowerCase()] = m[2]; } } return o; };
      const want = pins(fs.readFileSync(lock, "utf8")), have = pins(fs.readFileSync(got, "utf8"));
      if (darwin === "1") { delete want.jeepney; delete want.secretstorage; }
      const diff = [...new Set([...Object.keys(want), ...Object.keys(have)])].filter(n => want[n] !== have[n]).map(n => `${n}: lock ${want[n]}, resolved ${have[n]}`);
      if (diff.length) { console.log(diff.join("; ")); process.exit(1); }
      console.log(Object.keys(want).length);' "$LOCK" "$WORK/constrained.txt" "$IS_INTEL" "$([ "$(uname -s)" = Darwin ] && echo 1 || echo 0)" "$INTEL" "$NOT_INTEL" > "$WORK/constrained.out" 2>&1; then
      ok "the plugin's way: omnigent==$PIN_OMNIGENT_VERSION resolved against the lock as constraints gives back exactly the lock's $(cat "$WORK/constrained.out") pins for $plat"
    else
      no "the plugin's way: omnigent==$PIN_OMNIGENT_VERSION resolved against the lock as constraints gives back exactly the lock's pins for $plat" "$(head -c 400 "$WORK/constrained.out") $(tail -2 "$WORK/constrained.log" | tr '\n' ' ')"
    fi
  fi
  # And the premise: resolved afresh, as the unpatched plugin does, an Intel Mac gets other releases.
  MACOSX_DEPLOYMENT_TARGET=13.0 "$UV" pip compile -q "$WORK/requirements.in" --python-version 3.12 \
    --python-platform x86_64-apple-darwin --no-header -o "$WORK/fresh.txt" > "$WORK/fresh.log" 2>&1
  fresh_c="$(sed -n 's/^cryptography==\([^ ]*\).*/\1/p' "$WORK/fresh.txt")"; fresh_a="$(sed -n 's/^argon2-cffi-bindings==\([^ ]*\).*/\1/p' "$WORK/fresh.txt")"
  if [ -n "$fresh_c$fresh_a" ] && { [ "$fresh_c" != "$(pin_of cryptography "$INTEL")" ] || [ "$fresh_a" != "$(pin_of argon2-cffi-bindings "$INTEL")" ]; }; then
    ok "still needed: a fresh resolution for an Intel Mac picks cryptography $fresh_c, argon2-cffi-bindings $fresh_a (sdists there)"
  else
    no "still needed: a fresh resolution for an Intel Mac picks releases without an x86_64 wheel" "it picks cryptography ${fresh_c:-?}, argon2-cffi-bindings ${fresh_a:-?} -- if those now ship Intel wheels, the Intel pins and the patch edit can go"
  fi
fi

echo "== E. on an Intel Mac: the venv and the plugin's own install, with source builds forbidden"
if [ "$IS_INTEL" = 0 ] || [ -z "$UV" ] || [ "$NET" = 0 ]; then
  skip "needs an Intel Mac, uv $PIN_UV_VERSION and access to pypi.org"
else
  V='import importlib.metadata as m, sys; print(" ".join(m.version(p) for p in sys.argv[1:]))'
  want="$(pin_of cryptography "$INTEL") $(pin_of argon2-cffi-bindings "$INTEL") $PIN_OMNIGENT_VERSION"
  if "$UV" pip sync -q --python "$WORK/venv/bin/python" --require-hashes --no-build "$LOCK" > "$WORK/sync.log" 2>&1 \
     && [ "$("$WORK/venv/bin/python" -c "$V" cryptography argon2-cffi-bindings omnigent)" = "$want" ]; then
    ok "the omnigent stage's venv installs from wheels alone (cryptography, argon2-cffi-bindings, omnigent: $want)"
  else
    no "the omnigent stage's venv installs from wheels alone" "$(tail -3 "$WORK/sync.log" | tr '\n' ' ')"
  fi
  if UV_TOOL_DIR="$WORK/tools" UV_TOOL_BIN_DIR="$WORK/toolbin" "$UV" tool install -q --python "$PIN_PYTHON_VERSION" --no-build \
       --constraints "$LOCK" "omnigent==$PIN_OMNIGENT_VERSION" > "$WORK/tool.log" 2>&1 \
     && [ "$("$WORK/tools/omnigent/bin/python" -c "$V" cryptography argon2-cffi-bindings omnigent)" = "$want" ]; then
    ok "the plugin's own install, with the patch's --constraints, installs from wheels alone ($want)"
  else
    no "the plugin's own install, with the patch's --constraints, installs from wheels alone" "$(tail -3 "$WORK/tool.log" | tr '\n' ' ')"
  fi
  "$WORK/toolbin/omnigent" --version 2>/dev/null | grep -q "omnigent $PIN_OMNIGENT_VERSION" \
    && ok "...and the omnigent it installed runs" || no "...and the omnigent it installed runs" "$("$WORK/toolbin/omnigent" --version 2>&1 | head -1)"

  # The patched plugin itself: its installDependencies(), its own uv call and its own 5 s probe of the result.
  # Its state directory is fresh; its uv cache and Python directories are links to this suite's cache, which
  # only saves the downloads. PATH holds nothing but the pinned uv, so no installed omnigent can be found
  # instead of the one this installs.
  ST="$WORK/plugin-state"; mkdir -p "$ST" "$WORK/plugin-path" "$WORK/plugin-home"
  ln -s "$UV_CACHE_DIR" "$ST/uv-cache"; ln -s "$UV_PYTHON_INSTALL_DIR" "$ST/python"; ln -s "$UV" "$WORK/plugin-path/uv"
  cat > "$WORK/real.mjs" <<'JS'
import { pathToFileURL } from 'node:url';
const [installer, stateDir] = process.argv.slice(2);
const { installDependencies } = await import(pathToFileURL(installer).href);
const r = await installDependencies({ stateDir, home: process.env.HOME });
console.log(JSON.stringify({ ok: r.ok, issues: r.issues, installed: r.installed, version: r.omnigent && r.omnigent.version }));
JS
  out="$(env -i HOME="$WORK/plugin-home" PATH="$WORK/plugin-path:/usr/bin:/bin" PI_OMNIGENT_UV_CONSTRAINTS="$LOCK" UV_NO_BUILD=1 \
           "$NODE" "$WORK/real.mjs" "$P/src/installer.mjs" "$ST" 2>&1 | tail -1)"
  if printf '%s' "$out" | "$NODE" -e "const o=JSON.parse(require('fs').readFileSync(0,'utf8')); process.exit(o.ok === true && o.installed.includes('omnigent') && o.version === '$PIN_OMNIGENT_VERSION' ? 0 : 1)" 2>/dev/null; then
    ok "the patched plugin installs its omnigent and its own probe finds it: ok, omnigent $PIN_OMNIGENT_VERSION"
  else
    no "the patched plugin installs its omnigent and its own probe finds it" "$out"
  fi
fi

echo
printf 'intel mac: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
