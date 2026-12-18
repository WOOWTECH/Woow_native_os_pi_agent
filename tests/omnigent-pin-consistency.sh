#!/bin/bash
# One Omnigent release must be named in every place that names one.
#
# Why this exists. Since 0.2.19 the Omnigent that the plugin installs for itself is installed with
# `uv tool install omnigent==<the plugin's pin> --constraints <vendor/omnigent-requirements.lock>` on every
# platform (before: Intel Macs only). The lock pins omnigent itself, so a plugin whose own pin is another
# release makes uv answer "Because you require omnigent==0.16.0 and omnigent==0.23.0, your requirements are
# unsatisfiable", and the plugin's Omnigent is never installed -- on every machine, not just an Intel Mac.
# Three more places must agree with it, or something else fails further on:
#   - lib/pins.sh PIN_OMNIGENT_VERSION: what the omnigent stage installs and asserts, and what the tests expect;
#   - the lock's three Omnigent packages (omnigent, omnigent-client, omnigent-ui-sdk are released together);
#   - the plugin's maintenance guard (src/maintenance.mjs, src/native-maintenance/source-lock.json): it
#     accepts only the core version that its overlay of Omnigent's bridge code was captured from, and the host
#     does not start for any other (MAINTENANCE_PRESERVATION_REQUIRED).
# A plugin build that was made for the previous Omnigent therefore cannot be pinned next to a lock for the
# new one, and the other way round. This suite says which pair is wrong, in words, before anyone installs.
#
# It also holds the three numbers that the kit copies from the plugin's own source to the plugin's: the free space the plugin
# wants before it replaces its Omnigent (the floor and the estimate of a new copy, src/upgrade.mjs, which lib/common.sh counts
# in its disk check) and the uv release (src/installer.mjs, which lib/pins.sh pins). Nothing but a comment kept them equal.
#
#   tests/omnigent-pin-consistency.sh
#
# Hermetic: reads lib/pins.sh, the lock and the pinned plugin tarball (verified against lib/pins.sh).
#
# Environment (all optional):
#   PA_TEST_NODE          node to use (default: node on PATH, else the install's scoped node)
#   PA_TEST_PLUGIN_TGZ    a local copy of the pinned plugin tarball, for offline runs (still verified)
#   PA_TEST_CACHE         where downloads are kept (default $TMPDIR/pi-agent-test-cache)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/pins.sh
. "$HERE/lib/pins.sh"
pass=0; fail=0
ok()   { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()   { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
die()  { printf 'omnigent-pin-consistency tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}

INSTALL_HOME="${PA_TEST_INSTALL_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}"
NODE="${PA_TEST_NODE:-$(command -v node || true)}"
[ -x "$NODE" ] || NODE="$INSTALL_HOME/node/bin/node"
[ -x "$NODE" ] || die "no node found (set PA_TEST_NODE)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-pins-test.XXXXXX")" || die "cannot create a work directory"
trap 'rm -rf "${WORK:?}"' EXIT
CACHE="${PA_TEST_CACHE:-${TMPDIR:-/tmp}/pi-agent-test-cache}"; mkdir -p "$CACHE"

# --- the pinned plugin, verified before use (the same way the other suites do) -----------
TGZ="${PA_TEST_PLUGIN_TGZ:-$CACHE/woowtech-pi-omnigent-plugin-$PIN_OMNIGENT_PLUGIN_VERSION.tgz}"
if [ ! -f "$TGZ" ] || [ "$(sha256_file "$TGZ")" != "$PIN_OMNIGENT_PLUGIN_SHA256" ]; then
  [ -z "${PA_TEST_PLUGIN_TGZ:-}" ] || die "PA_TEST_PLUGIN_TGZ does not match the pinned sha256 $PIN_OMNIGENT_PLUGIN_SHA256"
  case "$PIN_OMNIGENT_PLUGIN_TGZ" in
    file://*) cp "${PIN_OMNIGENT_PLUGIN_TGZ#file://}" "$TGZ.part" || die "cannot copy ${PIN_OMNIGENT_PLUGIN_TGZ#file://}" ;;
    *) curl -fsSL --retry 3 -o "$TGZ.part" "$PIN_OMNIGENT_PLUGIN_TGZ" || die "cannot download the pinned plugin" ;;
  esac
  [ "$(sha256_file "$TGZ.part")" = "$PIN_OMNIGENT_PLUGIN_SHA256" ] || { rm -f "$TGZ.part"; die "sha256 of the plugin differs from lib/pins.sh -- refusing to use it"; }
  mv "$TGZ.part" "$TGZ"
fi
PLUGIN="$WORK/plugin"; mkdir -p "$PLUGIN"
tar xzf "$TGZ" --strip-components=1 -C "$PLUGIN" || die "cannot unpack the plugin"

LOCK="$HERE/vendor/omnigent-requirements.lock"
echo "== the release that each place names"
KIT="$PIN_OMNIGENT_VERSION"
PLUGIN_PIN="$(sed -n "s/^  omnigent: '\\([^']*\\)',\$/\\1/p" "$PLUGIN/src/installer.mjs" | head -1)"
# The guard names the core it accepts as a constant (plugin 0.3.45 and later: `export const MAINTENANCE_CORE_VERSION`) or
# in the comparison itself (`value.coreVersion !== '<release>'`, plugins before that).
GUARD_CORE="$(sed -n "s/^export const MAINTENANCE_CORE_VERSION = '\\([^']*\\)'.*/\\1/p" "$PLUGIN/src/maintenance.mjs" | head -1)"
[ -n "$GUARD_CORE" ] || GUARD_CORE="$(sed -n "s/.*value\\.coreVersion !== '\\([^']*\\)'.*/\\1/p" "$PLUGIN/src/maintenance.mjs" | head -1)"
GUARD_LOCK="$("$NODE" -e 'process.stdout.write(String(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).capturedCoreVersion || ""))' "$PLUGIN/src/native-maintenance/source-lock.json" 2>/dev/null)"
lock_pin() {  # lock_pin <package> -> the version the lock pins it to (unmarked pin), empty when none or more than one
  "$NODE" -e '
    const hits = [];
    for (const l of require("fs").readFileSync(process.argv[1], "utf8").split("\n")) {
      const m = /^([A-Za-z0-9._-]+)==([^\s;\\]+)(?: ; ([^\\]*?))?\s*(?:\\)?$/.exec(l);
      if (m && m[1].toLowerCase() === process.argv[2] && !m[3]) hits.push(m[2]);
    }
    process.stdout.write(hits.length === 1 ? hits[0] : "");' "$LOCK" "$1"
}
LOCK_CORE="$(lock_pin omnigent)"; LOCK_CLIENT="$(lock_pin omnigent-client)"; LOCK_UI="$(lock_pin omnigent-ui-sdk)"
printf '        lib/pins.sh PIN_OMNIGENT_VERSION                    %s\n' "$KIT"
printf '        vendor/omnigent-requirements.lock omnigent          %s\n' "${LOCK_CORE:-?}"
printf '        ...omnigent-client / omnigent-ui-sdk                %s / %s\n' "${LOCK_CLIENT:-?}" "${LOCK_UI:-?}"
printf '        plugin %s DEPENDENCY_VERSIONS.omnigent  %s\n' "$PIN_OMNIGENT_PLUGIN_VERSION" "${PLUGIN_PIN:-?}"
printf '        ...its guard (maintenance.mjs / source-lock.json)    %s / %s\n' "${GUARD_CORE:-?}" "${GUARD_LOCK:-?}"

echo "== they are one release"
case "$KIT" in [0-9]*.[0-9]*.[0-9]*) ok "lib/pins.sh pins an exact release ($KIT)" ;; *) no "lib/pins.sh pins an exact release" "PIN_OMNIGENT_VERSION='$KIT'" ;; esac
if [ -n "$LOCK_CORE" ] && [ "$LOCK_CORE" = "$KIT" ]; then ok "the lock pins omnigent $KIT, as lib/pins.sh does"
else no "the lock pins omnigent as lib/pins.sh does" "lib/pins.sh pins $KIT, the lock pins ${LOCK_CORE:-nothing (or more than one)}: recompute vendor/omnigent-requirements.lock (see its header), or move PIN_OMNIGENT_VERSION"; fi
if [ "$LOCK_CLIENT" = "$KIT" ] && [ "$LOCK_UI" = "$KIT" ]; then ok "omnigent-client and omnigent-ui-sdk are pinned to $KIT too (the three are released together)"
else no "omnigent-client and omnigent-ui-sdk are pinned to the same release" "omnigent-client ${LOCK_CLIENT:-?}, omnigent-ui-sdk ${LOCK_UI:-?}, omnigent $KIT"; fi
if [ -n "$PLUGIN_PIN" ] && [ "$PLUGIN_PIN" = "$KIT" ]; then ok "the pinned plugin installs omnigent $KIT for itself, as lib/pins.sh does"
else no "the pinned plugin installs the Omnigent that lib/pins.sh pins" "lib/pins.sh pins $KIT; plugin $PIN_OMNIGENT_PLUGIN_VERSION installs ${PLUGIN_PIN:-?} for itself (DEPENDENCY_VERSIONS.omnigent in its src/installer.mjs), and with the lock as constraints that install ends in uv's 'no solution' on every platform. Pin a plugin build for $KIT (PIN_OMNIGENT_PLUGIN_* in lib/pins.sh and candidate-packages/), or do not release this tree."; fi
if [ -n "$GUARD_CORE" ] && [ "$GUARD_CORE" = "$KIT" ] && [ "$GUARD_LOCK" = "$KIT" ]; then ok "the plugin's maintenance guard accepts core $KIT (and its overlay was captured from it)"
else no "the plugin's maintenance guard accepts the Omnigent that lib/pins.sh pins" "the guard of plugin $PIN_OMNIGENT_PLUGIN_VERSION accepts core ${GUARD_CORE:-?} (source-lock.json: ${GUARD_LOCK:-?}), lib/pins.sh pins $KIT: the host would not start (MAINTENANCE_PRESERVATION_REQUIRED)"; fi

echo "== the lock itself names Omnigent once"
n="$(grep -c '^omnigent==' "$LOCK")"
[ "$n" = 1 ] && ok "exactly one 'omnigent==' line in the lock (the constraint the plugin's requirement is resolved against)" || no "exactly one 'omnigent==' line in the lock" "found $n"
head1="$(head -1 "$LOCK")"
case "$head1" in *"Omnigent $KIT runtime"*) ok "the lock's own header says Omnigent $KIT" ;; *) no "the lock's own header says Omnigent $KIT" "first line: $head1" ;; esac

echo "== the numbers that the kit copies from the plugin's own source"
# The plugin decides whether a replacement of its Omnigent may start (src/upgrade.mjs replacementDisk: the old copy, the
# larger of the old copy and ENV_ESTIMATE_BYTES, the copy that an earlier replacement still keeps as the way back, and
# UPGRADE_MIN_FREE_BYTES, all free before it begins) and which uv it
# installs with (src/installer.mjs DEPENDENCY_VERSIONS.uv). The kit counts the same room in its disk check before the plugin
# is ever started (lib/common.sh PA_PLUGIN_FLOOR_MIB and PA_PLUGIN_NEW_ENV_MIB) and pins the same uv (lib/pins.sh PIN_UV_VERSION).
# A plugin build that moves its floor or its estimate leaves a kit that counts less than the plugin wants (the replacement then
# waits, OMNIGENT_UPGRADE_PENDING, low-disk); one that moves its uv puts the kit and the plugin on two uv releases.
is_number() { case "${1:-}" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac; }
js_number() {  # js_number FILE NAME -> `export const NAME = <numbers, * and **>;` of the file, as a number; nothing when it is not there
  "$NODE" -e '
    const m = new RegExp("^export const " + process.argv[2] + " = ([0-9 *]+);", "m").exec(require("fs").readFileSync(process.argv[1], "utf8"));
    process.stdout.write(m ? String(eval(m[1])) : "");' "$1" "$2"
}
sh_number() {  # sh_number NAME -> the number that lib/common.sh assigns to NAME (NAME=1024), nothing when there is none
  awk -F= -v name="$1" '$1 == name { value = $2; sub(/[^0-9].*$/, "", value); print value; exit }' "$HERE/lib/common.sh"
}
MIB=1048576
KIT_FLOOR="$(sh_number PA_PLUGIN_FLOOR_MIB)"; KIT_ESTIMATE="$(sh_number PA_PLUGIN_NEW_ENV_MIB)"; KIT_ENV="$(sh_number PA_PLUGIN_ENV_MIB)"
PLUGIN_FLOOR="$(js_number "$PLUGIN/src/upgrade.mjs" UPGRADE_MIN_FREE_BYTES)"; PLUGIN_ESTIMATE="$(js_number "$PLUGIN/src/upgrade.mjs" ENV_ESTIMATE_BYTES)"
PLUGIN_UV="$(sed -n "s/^  uv: '\\([^']*\\)',\$/\\1/p" "$PLUGIN/src/installer.mjs" | head -1)"
printf '        lib/common.sh PA_PLUGIN_FLOOR_MIB / PA_PLUGIN_NEW_ENV_MIB / PA_PLUGIN_ENV_MIB   %s / %s / %s MiB\n' "${KIT_FLOOR:-?}" "${KIT_ESTIMATE:-?}" "${KIT_ENV:-?}"
printf '        plugin src/upgrade.mjs UPGRADE_MIN_FREE_BYTES / ENV_ESTIMATE_BYTES             %s / %s bytes\n' "${PLUGIN_FLOOR:-?}" "${PLUGIN_ESTIMATE:-?}"
printf '        lib/pins.sh PIN_UV_VERSION / plugin DEPENDENCY_VERSIONS.uv                     %s / %s\n' "$PIN_UV_VERSION" "${PLUGIN_UV:-?}"
if is_number "$KIT_FLOOR" && is_number "$PLUGIN_FLOOR" && [ "$((KIT_FLOOR * MIB))" = "$PLUGIN_FLOOR" ]; then
  ok "the floor the kit's disk check keeps free beside the plugin's old and new copy is the plugin's (${KIT_FLOOR} MiB = UPGRADE_MIN_FREE_BYTES)"
else no "lib/common.sh PA_PLUGIN_FLOOR_MIB is the plugin's UPGRADE_MIN_FREE_BYTES" "the kit says ${KIT_FLOOR:-nothing} MiB, the plugin's src/upgrade.mjs says ${PLUGIN_FLOOR:-nothing} bytes ($(is_number "$PLUGIN_FLOOR" && echo "$((PLUGIN_FLOOR / MIB)) MiB" || echo 'not read')): the kit would count less (or more) room than the plugin wants before it replaces its Omnigent"; fi
if is_number "$KIT_ESTIMATE" && is_number "$PLUGIN_ESTIMATE" && [ "$((KIT_ESTIMATE * MIB))" = "$PLUGIN_ESTIMATE" ]; then
  ok "the least that the kit takes a new copy to need is the plugin's (${KIT_ESTIMATE} MiB = ENV_ESTIMATE_BYTES)"
else no "lib/common.sh PA_PLUGIN_NEW_ENV_MIB is the plugin's ENV_ESTIMATE_BYTES" "the kit says ${KIT_ESTIMATE:-nothing} MiB, the plugin's src/upgrade.mjs says ${PLUGIN_ESTIMATE:-nothing} bytes ($(is_number "$PLUGIN_ESTIMATE" && echo "$((PLUGIN_ESTIMATE / MIB)) MiB" || echo 'not read'))"; fi
if is_number "$KIT_ENV" && is_number "$KIT_ESTIMATE" && [ "$KIT_ENV" -le "$KIT_ESTIMATE" ]; then
  ok "what the kit measured for the new environment (${KIT_ENV} MiB) is not above the estimate that the plugin asks room for (${KIT_ESTIMATE} MiB)"
else no "the new environment as the kit measured it is within the plugin's estimate" "PA_PLUGIN_ENV_MIB ${KIT_ENV:-?} MiB, PA_PLUGIN_NEW_ENV_MIB ${KIT_ESTIMATE:-?} MiB: the plugin would ask for less room than the environment takes"; fi
# The sum itself: what lib/common.sh pa_disk_plugin_omnigent adds up is the old copy, the larger of that and the estimate, the
# copy that an earlier replacement still keeps (pa_plugin_kept_mib), and the floor.
if grep -q 'const needed = envBytes + Math.max(envBytes, ENV_ESTIMATE_BYTES) + keptBytes + UPGRADE_MIN_FREE_BYTES;' "$PLUGIN/src/upgrade.mjs"; then
  ok "the plugin's rule is still the old copy, the larger of the old copy and the estimate, the copy kept before and the floor: the sum that pa_disk_plugin_omnigent counts"
else no "the plugin's disk rule is the sum that lib/common.sh counts" "src/upgrade.mjs replacementDisk no longer has 'needed = envBytes + Math.max(envBytes, ENV_ESTIMATE_BYTES) + keptBytes + UPGRADE_MIN_FREE_BYTES': read it again and change pa_disk_plugin_omnigent (lib/common.sh) to count what it asks"; fi
# The copy it keeps lives in one folder, and the kit measures that folder: a plugin that keeps it elsewhere leaves the kit counting nothing.
if grep -q "path.join(stateDir, 'uv', 'tools', 'omnigent.previous')" "$PLUGIN/src/upgrade.mjs" && grep -q 'omnigent-plugin/uv/tools/omnigent.previous' "$HERE/lib/common.sh"; then
  ok "the folder in which the plugin keeps the copy it replaced (uv/tools/omnigent.previous of its state directory) is the one that pa_plugin_kept_mib measures"
else no "the folder of the kept copy is the one the kit measures" "previousToolDir in the plugin's src/upgrade.mjs is not path.join(stateDir, 'uv', 'tools', 'omnigent.previous'), or lib/common.sh pa_plugin_kept_mib does not look at <data>/omnigent-plugin/uv/tools/omnigent.previous"; fi
if [ -n "$PLUGIN_UV" ] && [ "$PLUGIN_UV" = "$PIN_UV_VERSION" ]; then ok "the uv that the kit pins is the plugin's ($PIN_UV_VERSION)"
else no "lib/pins.sh PIN_UV_VERSION is the uv that the plugin installs with" "lib/pins.sh pins uv $PIN_UV_VERSION, plugin $PIN_OMNIGENT_PLUGIN_VERSION pins ${PLUGIN_UV:-?} (DEPENDENCY_VERSIONS.uv in its src/installer.mjs)"; fi

echo
printf 'omnigent pin consistency: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
