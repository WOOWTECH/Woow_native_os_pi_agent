#!/bin/bash
# The kit's patches of the plugin's omnigent (the Pi model-options patch, the first-run patch for Antigravity, the
# Antigravity model switch, ...) must be on disk before the Omnigent host starts -- including on a fresh install --
# and an installation of it that was interrupted must not spoil the next one.
#
# Why this exists. pi-web-start.sh patches the omnigent the plugin installed, at every service start, and skips
# the step while that omnigent does not exist. On a fresh install it does not exist at the first start: the plugin
# installs it a few seconds later, so the first host loaded an unpatched module and kept it (a pi-web restart does
# not restart the host): Pi showed `ready: false`, no models, in Omnigent, while `pi --list-models` listed them all
# (docs/OPERATIONS-GOTCHAS.md section 21). The Antigravity patch (section 24) had the same gap: it arrived at the
# second start. The fix has two halves, and this suite checks both and then the wiring. The hook runs ONE command,
# rootfs/bin/omnigent-apply-patches.py, which holds the list and the order of the patches (tests/omnigent-apply-
# patches.sh checks the step itself), so a patch added to its table needs no change in the plugin:
#   0  the four plugin patch scripts list the pinned plugin version and apply to it (tests/plugin-patch-coverage.mjs):
#      a version missing from a list is a FAIL here, not a script that prints SKIPPING and leaves the plugin as it was
#   A  omnigent-plugin-model-options-hook-patch.mjs: applies, is idempotent, gated, anchored, leaves no half-patch
#   B  it composes with the darwin patch, in either order -- and makes the same constraints edit as it, byte for byte
#   C  the REAL installDependencies() of the patched plugin, with stand-ins for uv and the tool's python: the
#      step runs right after the install and before the plugin looks at the result -- on install and on update,
#      not otherwise, with --running-host ignore (the venv is new), and it cannot fail the install. Where uv goes on in what an
#      interrupted installation has left, and fails or writes a command that the plugin's guard would refuse, the
#      omnigent is built anew first -- and only then (docs/OPERATIONS-GOTCHAS.md section 27; with the real uv and
#      the real guard in tests/macos-installer.mjs). On every platform the plugin's uv call carries
#      --constraints <the lock> when pi-agent-env.sh has set the variable, and a failed install names a nearly
#      full disk. A plugin that replaces a managed omnigent of another version (0.3.45 and later: uv --force, only
#      while nothing runs from it and the disk is not nearly full) goes through the same branch, so the replacement
#      is patched like a fresh install and a postponed one is not touched
#   D  install.sh: `wire` installs the file and patches the plugin tree; `fetch` (from file:// copies of the
#      pinned tarballs) patches a fresh tree again after the tree is replaced
#   E  pi-web-start.sh applies it at every start, so a re-extracted plugin tree is covered at once
#   F  the REAL omnigent-model-options-patch.py, started by the real pi-web-start.sh the way it runs on a host, on the
#      committed omnigent fixtures (tests/fixtures/omnigent-<version>-pi_native-credentials.py: the unmodified file of
#      the 0.16.0 and the 0.23.0 wheel, no download): patched to the recorded result, once, with the pristine file kept.
#      The patch's own behaviour is tests/test_omnigent_model_options_patch.py
#
#   tests/model-options-hook.sh
#
# Hermetic: temp directories, the pinned plugin tarballs (verified against lib/pins.sh) and no network
# beyond fetching those. Nothing outside the temp directories is touched.
#
# Environment (all optional):
#   PA_TEST_NODE          node to use (default: node on PATH, else the install's scoped node)
#   PA_TEST_PLUGIN_TGZ    a local copy of the pinned omnigent plugin tarball, for offline runs (still verified)
#   PA_TEST_PASEO_TGZ     the same for the paseo plugin (needed by section D's fetch)
#   PA_TEST_CACHE         where downloads are kept (default $TMPDIR/pi-agent-test-cache)
#   PA_TEST_KEEP=1        keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/pins.sh
. "$HERE/lib/pins.sh"
pass=0; fail=0
ok()   { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()   { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; }
die()  { printf 'model-options-hook tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}

INSTALL_HOME="${PA_TEST_INSTALL_HOME:-${PI_AGENT_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}}"
unset PI_AGENT_HOME PI_AGENT_DATA_DIR PI_AGENT_SESSION_HOME PI_OMNIGENT_UV_CONSTRAINTS
NODE="${PA_TEST_NODE:-$(command -v node || true)}"
[ -x "$NODE" ] || NODE="$INSTALL_HOME/node/bin/node"
[ -x "$NODE" ] || die "no node found (set PA_TEST_NODE)"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-hook-test.XXXXXX")" || die "cannot create a work directory"
cleanup() { [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }; rm -rf "${WORK:?}"; }
trap cleanup EXIT
CACHE="${PA_TEST_CACHE:-${TMPDIR:-/tmp}/pi-agent-test-cache}"; mkdir -p "$CACHE"

# fetch_pinned <url> <sha256> <env override> <file name>  -> path of the verified tarball
fetch_pinned() {
  local url="$1" want="$2" override="$3" name="$4" f
  f="${override:-$CACHE/$name}"
  if [ ! -f "$f" ] || [ "$(sha256_file "$f")" != "$want" ]; then
    [ -z "$override" ] || die "$name override does not match the pinned sha256 $want"
    echo "fetching $url" >&2
    curl -fsSL --retry 3 -o "$f.part" "$url" || die "cannot download $url"
    [ "$(sha256_file "$f.part")" = "$want" ] || { rm -f "$f.part"; die "sha256 of $name differs from lib/pins.sh -- refusing to use it"; }
    mv "$f.part" "$f"
  fi
  printf '%s' "$f"
}
OMNI_TGZ="$(fetch_pinned "$PIN_OMNIGENT_PLUGIN_TGZ" "$PIN_OMNIGENT_PLUGIN_SHA256" "${PA_TEST_PLUGIN_TGZ:-}" "woowtech-pi-omnigent-plugin-$PIN_OMNIGENT_PLUGIN_VERSION.tgz")" || exit 2
PRISTINE="$WORK/pristine"; mkdir -p "$PRISTINE"
tar xzf "$OMNI_TGZ" --strip-components=1 -C "$PRISTINE" || die "cannot unpack the plugin"

HOOK="$HERE/rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs"
DARWIN="$HERE/rootfs/bin/omnigent-plugin-darwin-patch.mjs"
MARK="model-options-hook (Woow native installer)"
MARK_REBUILD="interrupted-install (Woow native installer)"
MARK_UV="uv-constraints (Woow native installer)"
copy_plugin() { rm -rf "$1"; cp -R "$PRISTINE" "$1"; }
installer_of() { printf '%s/src/installer.mjs' "$1"; }
# The Omnigent release that the plugin under test installs for itself. What these checks compare uv's
# arguments with is the plugin's own pin; that it equals PIN_OMNIGENT_VERSION is tests/omnigent-pin-consistency.sh's job.
PLUGIN_PIN="$(sed -n "s/^  omnigent: '\([^']*\)',\$/\1/p" "$(installer_of "$PRISTINE")" | head -1)"
[ -n "$PLUGIN_PIN" ] || die "cannot read the Omnigent pin from the plugin's src/installer.mjs"

echo "== 0. every plugin patch covers the pinned plugin $PIN_OMNIGENT_PLUGIN_VERSION (a version missing from a list fails here, it is not skipped)"
# shellcheck source=plugin-patch-coverage.sh
. "$HERE/tests/plugin-patch-coverage.sh"
plugin_patch_coverage "$NODE" "$HERE" "$OMNI_TGZ" "$WORK"

echo "== A. the patch: applies, once, anchored, version-gated"
P="$WORK/a"; copy_plugin "$P"
"$NODE" "$HOOK" "$P" > "$WORK/a1.log" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -qF "$MARK" "$(installer_of "$P")" && grep -qF "$MARK_REBUILD" "$(installer_of "$P")" && grep -qF "$MARK_UV" "$(installer_of "$P")" && [ -f "$(installer_of "$P").orig" ]; then
  ok "applies to the pinned plugin $PIN_OMNIGENT_PLUGIN_VERSION (markers in src/installer.mjs, pristine kept as .orig)"
else no "applies to the pinned plugin $PIN_OMNIGENT_PLUGIN_VERSION" "rc=$rc $(tr '\n' ' ' < "$WORK/a1.log" | cut -c1-260)"; fi
"$NODE" --check "$(installer_of "$P")" 2>"$WORK/a-check.log" && ok "the patched src/installer.mjs is valid JavaScript" || no "the patched src/installer.mjs is valid JavaScript" "$(head -3 "$WORK/a-check.log")"
cmp -s "$(installer_of "$P").orig" "$(installer_of "$PRISTINE")" && ok "...and the .orig is byte for byte the pinned file" || no "the .orig is the pinned file" "differs"
before="$(sha256_file "$(installer_of "$P")")"
"$NODE" "$HOOK" "$P" > "$WORK/a2.log" 2>&1
if [ "$(sha256_file "$(installer_of "$P")")" = "$before" ] && [ "$(grep -c "already patched — no change" "$WORK/a2.log")" = 3 ]; then ok "a second run changes nothing (reports already patched)"
else no "a second run changes nothing" "$(tr '\n' ' ' < "$WORK/a2.log" | cut -c1-200)"; fi
G="$WORK/a-gate"; copy_plugin "$G"
"$NODE" -e 'const f=process.argv[1]; const p=JSON.parse(require("fs").readFileSync(f,"utf8")); p.version="9.9.9"; require("fs").writeFileSync(f, JSON.stringify(p))' "$G/package.json"
"$NODE" "$HOOK" "$G" > "$WORK/a-gate.log" 2>&1
if cmp -s "$(installer_of "$G")" "$(installer_of "$PRISTINE")" && grep -q "SKIPPING" "$WORK/a-gate.log"; then ok "a plugin version it was not validated against is left alone, loudly (SKIPPING)"
else no "a plugin version it was not validated against is left alone" "$(tr '\n' ' ' < "$WORK/a-gate.log" | cut -c1-200)"; fi
respell() {  # respell <plugin dir> patches|rebuild|uv: the anchor of that edit no longer reads the same
  "$NODE" -e 'const [f,which]=process.argv.slice(1); const s=require("fs").readFileSync(f,"utf8");
    const [a,b]=which==="patches" ? ["if (discovery.omnigent?.available) {","if (discovery.omnigent && discovery.omnigent.available) {"]
      : which==="uv" ? ["if (action === \u0027update\u0027) args.push(\u0027--force\u0027);","if (action === \u0027update\u0027) { args.push(\u0027--force\u0027); }"]
      : ["if (execution?.code !== 0) {\n        issues.push(\u0027Omnigent dependency","if (!execution || execution.code !== 0) {\n        issues.push(\u0027Omnigent dependency"];
    if(!s.includes(a)) process.exit(1); require("fs").writeFileSync(f,s.replace(a,()=>b))' "$(installer_of "$1")" "$2" || die "the plugin has no anchor for: $2"
}
M="$WORK/a-moved"; copy_plugin "$M"; respell "$M" patches; respell "$M" rebuild; respell "$M" uv
cp "$(installer_of "$M")" "$WORK/a-moved.before"
"$NODE" "$HOOK" "$M" > "$WORK/a-moved.log" 2>&1
if cmp -s "$(installer_of "$M")" "$WORK/a-moved.before" && [ "$(grep -c "expected exactly 1" "$WORK/a-moved.log")" = 3 ]; then ok "anchors that moved are not half-patched: the file stays as it was, with the reasons logged"
else no "anchors that moved are not half-patched" "$(tr '\n' ' ' < "$WORK/a-moved.log" | cut -c1-200)"; fi
for which in patches rebuild uv; do
  M="$WORK/a-moved-$which"; copy_plugin "$M"; respell "$M" "$which"
  "$NODE" "$HOOK" "$M" > "$WORK/a-moved-$which.log" 2>&1
  # exactly the marker of the edit that moved is missing; the two others are there
  present=""; for m in "$MARK" "$MARK_REBUILD" "$MARK_UV"; do grep -qF "$m" "$(installer_of "$M")" && present="$present 1" || present="$present 0"; done
  case "$which" in patches) want=" 0 1 1" ;; rebuild) want=" 1 0 1" ;; uv) want=" 1 1 0" ;; esac
  if [ "$present" = "$want" ] && [ "$(grep -c "expected exactly 1" "$WORK/a-moved-$which.log")" = 1 ]; then ok "...and one that moved ($which) does not keep the other edits away"
  else no "...and one that moved ($which) does not keep the other edits away" "present(hook rebuild uv)=$present: $(tr '\n' ' ' < "$WORK/a-moved-$which.log" | cut -c1-200)"; fi
done
OLDP="$WORK/a-old"; copy_plugin "$OLDP"
"$NODE" -e 'const f=process.argv[1]; const p=JSON.parse(require("fs").readFileSync(f,"utf8")); p.version="0.3.34"; require("fs").writeFileSync(f, JSON.stringify(p))' "$OLDP/package.json"
"$NODE" "$HOOK" "$OLDP" > "$WORK/a-old.log" 2>&1
if grep -qF "$MARK" "$(installer_of "$OLDP")" && grep -qF "$MARK_UV" "$(installer_of "$OLDP")" && ! grep -qF "$MARK_REBUILD" "$(installer_of "$OLDP")"; then ok "a plugin from before the maintenance guard (0.3.34) gets the patches and the constraints, not the rebuild"
else no "a plugin from before the maintenance guard (0.3.34) gets the patches and the constraints, not the rebuild" "$(tr '\n' ' ' < "$WORK/a-old.log" | cut -c1-200)"; fi

echo "== B. it composes with the darwin patch, in either order"
for order in "hook darwin" "darwin hook"; do
  C="$WORK/b-${order// /-}"; copy_plugin "$C"
  for which in $order; do
    if [ "$which" = hook ]; then "$NODE" "$HOOK" "$C" >/dev/null 2>&1; else "$NODE" "$DARWIN" "$C" >/dev/null 2>&1; fi
  done
  n_hook="$(grep -cF "$MARK" "$(installer_of "$C")")"; n_rebuild="$(grep -cF "$MARK_REBUILD" "$(installer_of "$C")")"; n_launch="$(grep -c "first-launch (Woow native installer)" "$(installer_of "$C")")"; n_uv="$(grep -c "uv-constraints (Woow native installer)" "$(installer_of "$C")")"
  if "$NODE" --check "$(installer_of "$C")" 2>/dev/null && [ "$n_hook" = 1 ] && [ "$n_rebuild" = 1 ] && [ "$n_launch" = 0 ] && [ "$n_uv" = 1 ]; then ok "$order: valid JavaScript, every edit exactly once"
  else no "$order: valid JavaScript, every edit exactly once" "hook=$n_hook rebuild=$n_rebuild launch=$n_launch uv=$n_uv"; fi
done

# The constraints edit is made by two patches (this one everywhere, the darwin patch on a Mac); each alone must leave
# exactly the same lines in the plugin, so that whichever runs first, the result is the same.
uvblock() { sed -n "/if (action === 'update') args.push('--force');/,/args.push('--constraints'/p" "$(installer_of "$1")"; }
H1="$WORK/b-hook-only"; copy_plugin "$H1"; "$NODE" "$HOOK" "$H1" >/dev/null 2>&1
D1="$WORK/b-darwin-only"; copy_plugin "$D1"; "$NODE" "$DARWIN" "$D1" >/dev/null 2>&1
if [ "$(uvblock "$H1" | wc -l | tr -d ' ')" = 5 ] && [ "$(uvblock "$H1")" = "$(uvblock "$D1")" ]; then ok "the constraints edit of this patch and of the darwin patch leave the same five lines (so the shared marker is true)"
else no "the constraints edit of this patch and of the darwin patch leave the same five lines" "hook: $(uvblock "$H1" | head -2 | tr '\n' ' ') darwin: $(uvblock "$D1" | head -2 | tr '\n' ' ')"; fi

echo "== C. the real installDependencies(): the step runs right after the install, before the plugin looks at the result"
cat > "$WORK/drive.mjs" <<'JS'
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import fsp from 'node:fs/promises';
import { syncBuiltinESMExports } from 'node:module';
const [installer, platform, arch, mode, scenario] = process.argv.slice(2);
// A stand-in for statfs(), which the patched installer looks up where it uses it: PA_TEST_FREE is MiB free, or "throw".
if (process.env.PA_TEST_FREE) {
  fsp.statfs = async () => { if (process.env.PA_TEST_FREE === 'throw') throw new Error('no statfs'); return { bavail: Number(process.env.PA_TEST_FREE), bsize: 1048576 }; };
  syncBuiltinESMExports();
}
const { installDependencies } = await import(pathToFileURL(installer).href);
const stateDir = process.env.PA_TEST_STATE, paHome = process.env.PA_TEST_HOME || '';
const tool = path.join(stateDir, 'uv', 'tools', 'omnigent'), managed = path.join(stateDir, 'bin', 'omnigent');
let installed = mode === 'update' || mode === 'present' || mode === 'drift', discovers = 0, replaced = false;
const events = [], patchCalls = [];
let maintenanceCalls = 0;
const maintenance = async entry => { maintenanceCalls++; events.push("maintenance"); if (!entry.available) throw Error("fixture SDK unavailable"); return {ok:true,state:"verified"}; };
const discover = async () => {
  events.push(discovers++ === 0 ? 'discover' : 'rediscover');
  return {
    uv: { available: true, path: '/stand-in/uv', version: '0.12.10' },
    python: { available: true, path: '/stand-in/python3', version: '3.12.12' },
    omnigent: installed ? { available: true, path: managed, version: mode === 'drift' && !replaced ? process.env.PA_TEST_DRIFT_FROM : process.env.PA_TEST_OMNI_VERSION } : { available: false, path: null },
  };
};
const installLinkModes = [], uvCalls = [];
const run = async (command, args, options = {}) => {
  if (args[0] === 'tool' && args[1] === 'install') {
    events.push('uv-install');
    installLinkModes.push(options.env.UV_LINK_MODE); uvCalls.push(args.join(' '));
    if (scenario === 'uv-fails') return { code: 1, stdout: '', stderr: 'boom' };
    if (scenario === 'left-broken' && !args.includes('--force')) return { code: 2, stdout: '', stderr: 'No executables are provided' };
    if (scenario === 'left-then-throws' && args.includes('--force')) throw new Error('spawn failed');
    installed = true; replaced = true;
    // The first line of the command, as uv writes it: .../bin/python in a new environment, .../bin/python3 where it
    // goes on in one that an interrupted installation has left, a shell script where the path is too long or has a space.
    const anew = args.includes('--force') || !scenario.startsWith('left');
    const line = scenario === 'shell-command' ? '#!/bin/sh' : scenario === 'elsewhere' ? '#!/usr/bin/python3' : `#!${path.join(tool, 'bin', anew ? 'python' : 'python3')}`;
    fs.mkdirSync(path.join(tool, 'bin'), { recursive: true }); fs.mkdirSync(path.dirname(managed), { recursive: true });
    fs.writeFileSync(path.join(tool, 'bin', 'omnigent'), `${line}\n# the rest\n`);
    fs.rmSync(managed, { force: true }); fs.symlinkSync(path.join(tool, 'bin', 'omnigent'), managed);
  } else if (args[0] === '--version' && command === managed) {
    events.push('first-run');
  } else if (command === path.join(tool, 'bin', 'python')) {
    events.push('patches'); patchCalls.push({ command, args, timeoutMs: options.timeoutMs });
    if (scenario === 'patches-throws') throw new Error('spawn failed');
    if (scenario === 'patches-exit1') return { code: 1, stdout: '', stderr: 'nope' };
  }
  return { code: 0, stdout: '', stderr: '' };
};
const env = { PATH: '/usr/bin:/bin', HOME: stateDir, UV_LINK_MODE: 'hardlink', ...(paHome ? { PI_AGENT_HOME: paHome } : {}),
  ...(process.env.PA_TEST_CONSTRAINTS ? { PI_OMNIGENT_UV_CONSTRAINTS: process.env.PA_TEST_CONSTRAINTS } : {}) };
// inUse/diskLow are the seams of plugins that replace a drifted Omnigent: no real /proc scan or statfs in a unit test.
const result = await installDependencies({ env, home: stateDir, stateDir, run, discover, platform, arch, update: mode === 'update', maintenance,
  inUse: async () => ({ inUse: scenario === 'in-use', known: true }), diskLow: () => scenario === 'low-disk' });
if (installLinkModes.some(mode => mode !== 'copy') || env.UV_LINK_MODE !== 'hardlink') throw Error('copy-mode/caller-env regression');
console.log(JSON.stringify({ events, patchCalls, maintenanceCalls, installLinkModes, uvCalls, ok: result.ok, issues: result.issues, installed: result.installed, upgrade: result.upgrade ?? null, tool, paHome }));
JS
PAH="$WORK/pa-home"; mkdir -p "$PAH/bin"
STEP_NAME=omnigent-apply-patches.py
[ -f "$HERE/rootfs/bin/$STEP_NAME" ] || die "rootfs/bin has no $STEP_NAME"   # the name the plugin will look for
printf '#!/usr/bin/env python3\n' > "$PAH/bin/$STEP_NAME"
PAH_NOFILE="$WORK/pa-home-nofile"; mkdir -p "$PAH_NOFILE/bin"
LINUXP="$WORK/c-linux"; copy_plugin "$LINUXP"; "$NODE" "$HOOK" "$LINUXP" >/dev/null 2>&1
DARWINP="$WORK/c-darwin"; copy_plugin "$DARWINP"; "$NODE" "$DARWIN" "$DARWINP" >/dev/null 2>&1; "$NODE" "$HOOK" "$DARWINP" >/dev/null 2>&1
DRIFT_FROM=0.0.1   # the managed omnigent of a "drift" run: another version than the pin, whichever pin that is
drive() {  # drive <plugin dir> <platform> <arch> <install|update|present|drift> <scenario> <PI_AGENT_HOME or ""> [constraints [MiB free or "throw"]]
  local state; state="$(mktemp -d "$WORK/state.XXXXXX")"
  PA_TEST_STATE="$state" PA_TEST_HOME="$6" PA_TEST_CONSTRAINTS="${7:-}" PA_TEST_FREE="${8:-}" PA_TEST_OMNI_VERSION="$PLUGIN_PIN" PA_TEST_DRIFT_FROM="$DRIFT_FROM" \
    "$NODE" "$WORK/drive.mjs" "$(installer_of "$1")" "$2" "$3" "$4" "$5" 2>&1
}
expect() {  # expect <name> <json> <js condition on o>
  if printf '%s' "$2" | "$NODE" -e "const o=JSON.parse(require('fs').readFileSync(0,'utf8')); process.exit(($3) ? 0 : 1)" 2>/dev/null; then ok "$1"
  else no "$1" "$2"; fi
}
WANT_ARGS="o.patchCalls.length === 1 && o.patchCalls[0].args.join(' ') === '$PAH/bin/$STEP_NAME --tool-dir ' + o.tool + ' --running-host ignore' && o.patchCalls[0].command === o.tool + '/bin/python' && o.patchCalls[0].timeoutMs >= 90000 && o.patchCalls[0].timeoutMs <= 180000"
out="$(drive "$LINUXP" linux x64 install ok "$PAH")"
expect "install: the tool's own python runs the step once, with --tool-dir <the tool> --running-host ignore, and a limit above the step's own budget" "$out" "$WANT_ARGS"
expect "...after the uv install and before the plugin looks at the result" "$out" "o.events.join(',') === 'discover,uv-install,patches,rediscover,maintenance' && o.ok === true && o.maintenanceCalls === 1 && o.installed.includes('omnigent')"
UV_INSTALL="tool install --python 3.12 omnigent==$PLUGIN_PIN"; UV_ANEW="tool install --python 3.12 --force omnigent==$PLUGIN_PIN"
expect "...with the plugin's own call of uv, once" "$out" "o.uvCalls.join('|') === '$UV_INSTALL'"
out="$(drive "$LINUXP" linux x64 install left-over "$PAH")"
WANT_ANEW="o.uvCalls.join('|') === '$UV_INSTALL|$UV_ANEW' && o.events.join(',') === 'discover,uv-install,uv-install,patches,rediscover,maintenance' && o.ok === true && o.installLinkModes.join() === 'copy,copy'"
expect "uv went on where an interrupted installation had stopped (.../bin/python3): built anew, then patched" "$out" "$WANT_ANEW"
out="$(drive "$LINUXP" linux x64 install left-broken "$PAH")"
expect "uv cannot go on in what an interrupted installation has left: built anew, then patched" "$out" "$WANT_ANEW"
out="$(drive "$LINUXP" linux x64 install left-then-throws "$PAH")"
expect "...and when that build cannot even start, it is a failed installation" "$out" "o.uvCalls.join('|') === '$UV_INSTALL|$UV_ANEW' && o.patchCalls.length === 0 && o.ok === false && o.issues.length === 1"
for scenario in shell-command elsewhere; do
  out="$(drive "$LINUXP" linux x64 install "$scenario" "$PAH")"
  expect "any other first line ($scenario) is left to the guard: one call of uv" "$out" "o.uvCalls.join('|') === '$UV_INSTALL'"
done
for which in "$OLDP" "$PRISTINE"; do
  out="$(drive "$which" linux x64 install left-over "$PAH")"
  expect "the control: $([ "$which" = "$OLDP" ] && echo "a plugin without the guard" || echo "the unpatched plugin") does not build anew" "$out" "o.uvCalls.join('|') === '$UV_INSTALL'"
done
out="$(drive "$LINUXP" linux arm64 update ok "$PAH")"
expect "update: one call, with the plugin's own --force" "$out" "o.uvCalls.join('|') === '$UV_ANEW'"
expect "update (--force builds a new venv, so the patches went with the old one): patched again, in the same place" "$out" "o.events.join(',') === 'discover,uv-install,patches,rediscover,maintenance' && $WANT_ARGS"
# A managed omnigent of ANOTHER version than the pin. A plugin that replaces it (0.3.45 and later: uv --force in copy mode,
# only while nothing runs from it) goes through the same install branch, so the step must run on the replacement
# exactly as on a fresh install -- before the guard. A plugin without that handling leaves it alone. Both outcomes are
# asserted, so the scenario is never skipped.
if [ -f "$LINUXP/src/upgrade.mjs" ]; then DRIFT=1; else DRIFT=0; fi
out="$(drive "$LINUXP" linux x64 drift ok "$PAH")"
if [ "$DRIFT" = 1 ]; then
  expect "drift (managed omnigent $DRIFT_FROM, pin $PLUGIN_PIN), nothing running from it: replaced once with --force in copy mode, then the step, then the guard" "$out" \
    "o.uvCalls.join('|') === '$UV_ANEW' && o.events.join(',') === 'discover,uv-install,patches,rediscover,maintenance' && o.installLinkModes.join() === 'copy' && o.ok === true && o.upgrade && o.upgrade.state === 'applied' && o.upgrade.from === '$DRIFT_FROM' && $WANT_ARGS"
  out="$(drive "$LINUXP" linux x64 drift in-use "$PAH")"
  expect "...a process still runs from it: nothing is replaced or patched, the upgrade stays pending, the install is still ok" "$out" \
    "o.uvCalls.length === 0 && o.patchCalls.length === 0 && o.events.join(',') === 'discover,maintenance' && o.ok === true && o.upgrade && o.upgrade.state === 'pending' && o.upgrade.reason === 'in-use'"
  out="$(drive "$LINUXP" linux x64 drift low-disk "$PAH")"
  expect "...the disk is nearly full: the same, with the reason low-disk" "$out" \
    "o.uvCalls.length === 0 && o.patchCalls.length === 0 && o.ok === true && o.upgrade && o.upgrade.state === 'pending' && o.upgrade.reason === 'low-disk'"
  out="$(drive "$DARWINP" darwin x64 drift ok "$PAH" /stand-in/constraints)"
  expect "...Intel Mac: the replacing uv call carries --constraints, there is no obsolete warm-up, and the step still runs" "$out" \
    "o.uvCalls.join('|') === 'tool install --python 3.12 --force --constraints /stand-in/constraints omnigent==$PLUGIN_PIN' && o.events.join(',') === 'discover,uv-install,patches,rediscover,maintenance' && o.ok === true"
else
  expect "drift (this plugin has no version drift handling): the managed omnigent is left as it is, nothing is installed or patched" "$out" \
    "o.uvCalls.length === 0 && o.patchCalls.length === 0 && o.upgrade === null"
fi
out="$(drive "$DARWINP" darwin x64 install ok "$PAH")"
expect "Intel Mac $PIN_OMNIGENT_PLUGIN_VERSION: no obsolete warm-up; the patches, then preservation" "$out" "o.events.join(',') === 'discover,uv-install,patches,rediscover,maintenance' && o.ok === true"
CONSTR=/stand-in/constraints
out="$(drive "$DARWINP" darwin x64 install left-over "$PAH" "$CONSTR")"
expect "...and its version constraints reach uv both times" "$out" "o.uvCalls.join('|') === 'tool install --python 3.12 --constraints $CONSTR omnigent==$PLUGIN_PIN|tool install --python 3.12 --constraints $CONSTR --force omnigent==$PLUGIN_PIN'"
out="$(drive "$LINUXP" linux x64 install left-over "$PAH" "$CONSTR")"
expect "Linux, PI_OMNIGENT_UV_CONSTRAINTS set: the lock reaches uv both times (the install, then the rebuild), ahead of the requirement" "$out" "o.uvCalls.join('|') === 'tool install --python 3.12 --constraints $CONSTR omnigent==$PLUGIN_PIN|tool install --python 3.12 --constraints $CONSTR --force omnigent==$PLUGIN_PIN' && o.ok === true"
out="$(drive "$LINUXP" linux arm64 update ok "$PAH" "$CONSTR")"
expect "...on an update too: --force, --constraints <the lock>, then the requirement" "$out" "o.uvCalls.join('|') === 'tool install --python 3.12 --force --constraints $CONSTR omnigent==$PLUGIN_PIN'"
out="$(drive "$LINUXP" linux x64 install ok "$PAH" "")"
expect "...and with the variable unset the command is exactly the plugin's own" "$out" "o.uvCalls.join('|') === '$UV_INSTALL'"
out="$(drive "$PRISTINE" linux x64 install ok "$PAH" "$CONSTR")"
expect "the control: the unpatched plugin ignores the variable" "$out" "o.uvCalls.join('|') === '$UV_INSTALL'"
PLUGIN_MSG="Omnigent dependency installation failed. Check container network access, uv, and registry access, then retry."
out="$(drive "$LINUXP" linux x64 install uv-fails "$PAH" "" 300)"
expect "a failed install with 300 MiB free: the message still starts as the plugin wrote it, and names the full disk with the number" "$out" "o.issues.length === 1 && o.issues[0].startsWith('$PLUGIN_MSG') && o.issues[0].includes('The disk may be full: 300 MiB are free') && o.issues[0].includes('1.2 GB')"
out="$(drive "$LINUXP" linux x64 install uv-fails "$PAH" "" 1999)"
expect "...also just under 2 GiB (1999 MiB)" "$out" "o.issues[0].includes('The disk may be full: 1999 MiB')"
out="$(drive "$LINUXP" linux x64 install uv-fails "$PAH" "" 2048)"
expect "...but not from 2 GiB up: the message is exactly the plugin's" "$out" "o.issues.length === 1 && o.issues[0] === '$PLUGIN_MSG'"
out="$(drive "$LINUXP" linux x64 install uv-fails "$PAH" "" 100000)"
expect "...nor with plenty of room" "$out" "o.issues[0] === '$PLUGIN_MSG'"
out="$(drive "$LINUXP" linux x64 install uv-fails "$PAH" "" throw)"
expect "...and where the free space cannot be read, the message is exactly the plugin's too" "$out" "o.issues.length === 1 && o.issues[0] === '$PLUGIN_MSG' && o.ok === false"
out="$(drive "$LINUXP" linux x64 install ok "$PAH" "" 10)"
expect "an install that succeeds says nothing about the disk, however little is free" "$out" "o.ok === true && o.issues.length === 0"
out="$(drive "$PRISTINE" linux x64 install uv-fails "$PAH" "" 300)"
expect "the control: the unpatched plugin never mentions the disk" "$out" "o.issues.length === 1 && o.issues[0] === '$PLUGIN_MSG'"
out="$(drive "$LINUXP" linux x64 install ok "")"
expect "PI_AGENT_HOME unset (the container images): nothing runs, the install is unchanged" "$out" "o.patchCalls.length === 0 && o.events.join(',') === 'discover,uv-install,rediscover,maintenance' && o.ok === true"
out="$(drive "$LINUXP" linux x64 install ok "$PAH_NOFILE")"
expect "the step is not there: nothing runs, the install is unchanged" "$out" "o.patchCalls.length === 0 && o.ok === true && o.events.join(',') === 'discover,uv-install,rediscover,maintenance'"
for scenario in patches-exit1 patches-throws; do
  out="$(drive "$LINUXP" linux x64 install "$scenario" "$PAH")"
  expect "the step exits non-zero or cannot even start ($scenario): the install still succeeds, and nothing else changes" "$out" "o.events.join(',') === 'discover,uv-install,patches,rediscover,maintenance' && o.ok === true && o.issues.length === 0"
done
out="$(drive "$LINUXP" linux x64 present ok "$PAH")"
expect "omnigent already installed (nothing to install): the hook does not run -- pi-web-start.sh covers restarts" "$out" "o.patchCalls.length === 0 && o.events.join(',') === 'discover,maintenance'"
out="$(drive "$LINUXP" linux x64 install uv-fails "$PAH")"
expect "uv fails both times: nothing is patched, and the failure is reported as before" "$out" "o.uvCalls.join('|') === '$UV_INSTALL|$UV_ANEW' && o.patchCalls.length === 0 && o.ok === false && o.issues.length === 1 && o.issues[0].startsWith('Omnigent dependency installation failed.')"
out="$(drive "$LINUXP" linux x64 update uv-fails "$PAH")"
expect "...and an update that fails is not repeated" "$out" "o.uvCalls.join('|') === '$UV_ANEW' && o.patchCalls.length === 0 && o.ok === false"
out="$(drive "$PRISTINE" linux x64 install ok "$PAH")"
expect "the unpatched plugin never runs them (the edit is what does)" "$out" "o.patchCalls.length === 0"

echo "== D. install.sh: wire and fetch"
mkhome() {  # mkhome <dir>: a PI_AGENT_HOME with a node and the pristine plugin
  rm -rf "$1"; mkdir -p "$1/node/bin" "$1/plugins"; ln -s "$NODE" "$1/node/bin/node"; cp -R "$PRISTINE" "$1/plugins/pi-omnigent-plugin"
}
H="$WORK/d-wire"; mkhome "$H"
env -i PATH="$PATH" HOME="$HOME" PI_AGENT_HOME="$H" PI_AGENT_HOSTNAME=testbox.local bash "$HERE/install.sh" wire > "$WORK/d-wire.log" 2>&1; rc=$?
if [ "$rc" = 0 ] && [ -x "$H/bin/omnigent-plugin-model-options-hook-patch.mjs" ] && grep -qF "$MARK" "$(installer_of "$H/plugins/pi-omnigent-plugin")" && grep -qF "$MARK_UV" "$(installer_of "$H/plugins/pi-omnigent-plugin")"; then ok "wire installs the patch script (executable) and patches the plugin tree (hook, rebuild and constraints, on Linux too)"
else no "wire installs the patch script and patches the plugin tree" "rc=$rc $(tail -4 "$WORK/d-wire.log" | tr '\n' ' ' | cut -c1-260)"; fi
if [ -x "$H/bin/pi-agent-doctor" ] && [ -x "$H/bin/pi-agent-doctor.mjs" ]; then ok "wire installs pi-agent doctor (the command and its script, executable)"
else no "wire installs pi-agent doctor" "$(ls -l "$H/bin" | grep -c doctor) files named doctor"; fi
before="$(sha256_file "$(installer_of "$H/plugins/pi-omnigent-plugin")")"
env -i PATH="$PATH" HOME="$HOME" PI_AGENT_HOME="$H" PI_AGENT_HOSTNAME=testbox.local bash "$HERE/install.sh" wire > "$WORK/d-wire2.log" 2>&1
if [ "$(sha256_file "$(installer_of "$H/plugins/pi-omnigent-plugin")")" = "$before" ] && grep -q "model-options-hook-patch\] installer.mjs: already patched" "$WORK/d-wire2.log"; then ok "wire twice: the second run changes nothing"
else no "wire twice: the second run changes nothing" "$(grep -i "model-options-hook" "$WORK/d-wire2.log" | head -2 | tr '\n' ' ')"; fi
PASEO_TGZ="$(fetch_pinned "$PIN_PASEO_PLUGIN_TGZ" "$PIN_PASEO_PLUGIN_SHA256" "${PA_TEST_PASEO_TGZ:-}" "woowtech-pi-paseo-$PIN_PASEO_PLUGIN_VERSION.tgz" 2>/dev/null)" || PASEO_TGZ=""
if [ -z "$PASEO_TGZ" ]; then skip "fetch from file:// copies of the pinned tarballs: the paseo plugin could not be fetched (set PA_TEST_PASEO_TGZ)"
else
  COPY="$WORK/d-copy"; mkdir -p "$COPY"; cp -R "$HERE/lib" "$HERE/rootfs" "$COPY/"; cp "$HERE/install.sh" "$COPY/"
  sed -i.bak -e "s#^PIN_OMNIGENT_PLUGIN_TGZ=.*#PIN_OMNIGENT_PLUGIN_TGZ=\"file://$OMNI_TGZ\"#" -e "s#^PIN_PASEO_PLUGIN_TGZ=.*#PIN_PASEO_PLUGIN_TGZ=\"file://$PASEO_TGZ\"#" "$COPY/lib/pins.sh"; rm -f "$COPY/lib/pins.sh.bak"
  F="$WORK/d-fetch"; rm -rf "$F"; mkdir -p "$F/node/bin"; ln -s "$NODE" "$F/node/bin/node"
  env -i PATH="$PATH" HOME="$HOME" PI_AGENT_HOME="$F" bash "$COPY/install.sh" fetch > "$WORK/d-fetch.log" 2>&1; rc=$?
  PI="$F/plugins/pi-omnigent-plugin"
  if [ "$rc" = 0 ] && grep -qF "$MARK" "$(installer_of "$PI")" && grep -qF "$MARK_UV" "$(installer_of "$PI")"; then ok "fetch (the real stage) patches the fresh plugin tree"
  else no "fetch (the real stage) patches the fresh plugin tree" "rc=$rc $(tail -3 "$WORK/d-fetch.log" | tr '\n' ' ' | cut -c1-240)"; fi
  printf '\n// local edit that a re-fetch must discard\n' >> "$(installer_of "$PI")"
  env -i PATH="$PATH" HOME="$HOME" PI_AGENT_HOME="$F" bash "$COPY/install.sh" fetch > "$WORK/d-fetch2.log" 2>&1
  if grep -qF "$MARK" "$(installer_of "$PI")" && ! grep -q "local edit that a re-fetch" "$(installer_of "$PI")"; then ok "...and again after the tree is replaced"
  else no "...and again after the tree is replaced" "$(tail -3 "$WORK/d-fetch2.log" | tr '\n' ' ' | cut -c1-240)"; fi
fi

echo "== E. pi-web-start.sh applies it at every start"
S="$WORK/e-start"; rm -rf "$S"; mkdir -p "$S/bin" "$S/node/bin" "$S/plugins" "$S/piweb/lib/node_modules/@agegr/pi-web/bin"
ln -s "$NODE" "$S/node/bin/node"; cp -R "$PRISTINE" "$S/plugins/pi-omnigent-plugin"
for f in pi-agent-env.sh pi-web-start.sh pi-web-rotate-preview.mjs pi-agent-share-state.mjs omnigent-plugin-model-options-hook-patch.mjs; do cp "$HERE/rootfs/bin/$f" "$S/bin/$f"; done
chmod +x "$S/bin/pi-web-start.sh"; echo 'process.exit(0)' > "$S/piweb/lib/node_modules/@agegr/pi-web/bin/pi-web.js"
# pi-web-start.sh rotates Pi Web's preview-mode secrets first and refuses to start without doing so (OPERATIONS-GOTCHAS section 23)
mkdir -p "$S/piweb/lib/node_modules/@agegr/pi-web/.next/server"
printf '{"preview":{"previewModeId":"a","previewModeSigningKey":"b","previewModeEncryptionKey":"c"}}' > "$S/piweb/lib/node_modules/@agegr/pi-web/.next/prerender-manifest.json"
printf '{"previewModeId":"a","previewModeSigningKey":"b","previewModeEncryptionKey":"c"}' > "$S/piweb/lib/node_modules/@agegr/pi-web/.next/server/preview-props.json"
start() { env -i PATH="$PATH" PI_AGENT_HOME="$S" HOME="$WORK" bash "$S/bin/pi-web-start.sh" > "$1" 2>&1; }
start "$WORK/e1.log"; rc=$?
if [ "$rc" = 0 ] && grep -qF "$MARK" "$(installer_of "$S/plugins/pi-omnigent-plugin")" && grep -q "model-options-hook-patch\] .*patched" "$WORK/e1.log"; then ok "a start patches the plugin tree (and logs it with the [pi-web] prefix)"
else no "a start patches the plugin tree" "rc=$rc $(tail -3 "$WORK/e1.log" | tr '\n' ' ' | cut -c1-240)"; fi
rm -rf "$S/plugins/pi-omnigent-plugin"; cp -R "$PRISTINE" "$S/plugins/pi-omnigent-plugin"
start "$WORK/e2.log"
grep -qF "$MARK" "$(installer_of "$S/plugins/pi-omnigent-plugin")" && grep -qF "$MARK_UV" "$(installer_of "$S/plugins/pi-omnigent-plugin")" && ok "a plugin tree re-extracted outside install.sh is covered again at the next start" || no "a plugin tree re-extracted outside install.sh is covered again at the next start" "$(tail -3 "$WORK/e2.log" | tr '\n' ' ' | cut -c1-240)"
before="$(sha256_file "$(installer_of "$S/plugins/pi-omnigent-plugin")")"; start "$WORK/e3.log"
[ "$(sha256_file "$(installer_of "$S/plugins/pi-omnigent-plugin")")" = "$before" ] && ok "...and a start over a patched tree changes nothing" || no "a start over a patched tree changes nothing" "differs"

echo "== F. the real patch, started by the real start script (through the step), on the committed omnigent fixtures"
PYBIN="$(command -v python3 || true)"
if [ -z "$PYBIN" ]; then skip "no python3 on PATH: the real patch was not run"
else
  PATCH_PY="$HERE/rootfs/bin/omnigent-model-options-patch.py"
  # The start script runs ONE step (omnigent-apply-patches.py), which runs every patch of its table: the bin directory of the
  # throwaway install gets the step and all the patch files, as install.sh's wire stage installs them. The other patches find
  # no file of theirs in these trees and say so; what is looked at here is the model-options patch's own lines.
  STEP_PY="$HERE/rootfs/bin/omnigent-apply-patches.py"
  recorded() {  # recorded <version>: the SHA-256 the script says its result has
    "$PYBIN" -B -c 'import importlib.util as u, sys
s = u.spec_from_file_location("p", sys.argv[1]); m = u.module_from_spec(s); s.loader.exec_module(m); print(m.RECIPES[sys.argv[2]].patched)' "$PATCH_PY" "$1"
  }
  start_in() { env -i PATH="$PATH" PI_AGENT_HOME="$1" HOME="$WORK" bash "$1/bin/pi-web-start.sh" > "$2" 2>&1; }
  for ver in 0.16.0 0.23.0; do
    FX="$HERE/tests/fixtures/omnigent-$ver-pi_native-credentials.py"
    if [ ! -f "$FX" ]; then no "the committed $ver fixture is there" "missing $FX"; continue; fi
    FS="$WORK/f-start-$ver"; rm -rf "$FS"; cp -R "$S" "$FS"; cp "$STEP_PY" "$HERE"/rootfs/bin/omnigent-*-patch.py "$FS/bin/"
    TOOL="$FS/data/omnigent-plugin/uv/tools/omnigent"; SITE="$TOOL/lib/python3.12/site-packages"
    mkdir -p "$TOOL/bin" "$SITE/omnigent/harnesses/pi_native" "$SITE/omnigent-$ver.dist-info" "$SITE/omnigent_client-$ver.dist-info"
    ln -s "$PYBIN" "$TOOL/bin/python"; cp "$FX" "$SITE/omnigent/harnesses/pi_native/credentials.py"
    MOD="$SITE/omnigent/harnesses/pi_native/credentials.py"; WANT="$(recorded "$ver")"
    start_in "$FS" "$WORK/f1-$ver.log"
    if [ "$(sha256_file "$MOD")" = "$WANT" ] && cmp -s "$MOD.orig" "$FX" && grep -q "omnigent-model-options-patch\] patched" "$WORK/f1-$ver.log"; then ok "omnigent $ver: a start patches the tool's module to the recorded result and keeps the pristine file as .orig"
    else no "omnigent $ver: a start patches the tool's module to the recorded result" "$(grep -i "model-options-patch" "$WORK/f1-$ver.log" | head -2 | tr '\n' ' ' | cut -c1-260)"; fi
    "$PYBIN" -B -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "$MOD" 2>/dev/null && ok "...and the result parses" || no "the patched $ver module parses" "syntax error"
    before="$(sha256_file "$MOD")"; mtime="$(stat -c %Y "$MOD" 2>/dev/null || stat -f %m "$MOD")"
    start_in "$FS" "$WORK/f2-$ver.log"
    if [ "$(sha256_file "$MOD")" = "$before" ] && [ "$(stat -c %Y "$MOD" 2>/dev/null || stat -f %m "$MOD")" = "$mtime" ] && grep -q "already patched" "$WORK/f2-$ver.log"; then ok "...and the next start changes nothing (already patched)"
    else no "...and the next start changes nothing" "$(grep -i "model-options-patch" "$WORK/f2-$ver.log" | head -2 | tr '\n' ' ' | cut -c1-260)"; fi
  done
  # a release it was not validated against is left alone, loudly, and the start still goes on
  FS="$WORK/f-start-other"; rm -rf "$FS"; cp -R "$S" "$FS"; cp "$STEP_PY" "$HERE"/rootfs/bin/omnigent-*-patch.py "$FS/bin/"
  TOOL="$FS/data/omnigent-plugin/uv/tools/omnigent"; SITE="$TOOL/lib/python3.12/site-packages"
  mkdir -p "$TOOL/bin" "$SITE/omnigent/harnesses/pi_native" "$SITE/omnigent-9.9.9.dist-info"
  ln -s "$PYBIN" "$TOOL/bin/python"; cp "$HERE/tests/fixtures/omnigent-0.23.0-pi_native-credentials.py" "$SITE/omnigent/harnesses/pi_native/credentials.py"
  start_in "$FS" "$WORK/f-other.log"; rc=$?
  if [ "$rc" = 0 ] && cmp -s "$SITE/omnigent/harnesses/pi_native/credentials.py" "$HERE/tests/fixtures/omnigent-0.23.0-pi_native-credentials.py" && grep -q "SKIPPING" "$WORK/f-other.log"; then ok "an omnigent release it was not validated against is left alone, loudly (SKIPPING), and the start still succeeds"
  else no "an omnigent release it was not validated against is left alone" "rc=$rc $(grep -i "model-options-patch" "$WORK/f-other.log" | head -2 | tr '\n' ' ' | cut -c1-260)"; fi
fi

echo
printf 'model-options hook: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
