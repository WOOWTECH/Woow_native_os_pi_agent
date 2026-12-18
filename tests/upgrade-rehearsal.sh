#!/bin/bash
# Rehearsal of the upgrade that takes a host of v0.2.18 from Omnigent 0.16.0 to 0.23.0: the real uv, the real wheels, the plugin's
# real maintenance guard, and no Omnigent server running. Linux only. AI-written, not reviewed by a person.
#
# Why this exists. Every test of that replacement so far ran with a fake uv (review upgrade-path M3): the plugin's own suites, the
# kit's. The one step that decides whether a v0.2.18 host survives the move to 0.2.19 -- the plugin removing and rebuilding its own
# Omnigent -- was never run with the real tools before a release. This does, in a directory of its own, on a runner.
#
#   old world   what a host of v0.2.18 has: that release's bin/ files, its plugin (0.3.44, from git at $UPGRADE_OLD_COMMIT, the sha256
#               of that commit's lib/pins.sh checked) patched by that release's patches in the installer's order, and the Omnigent 0.16.0
#               that this plugin installs itself with `pi-omnigent install-dependencies` and the pinned uv (uv 0.12.10, by the
#               installer's own ensure_uv). Each scenario builds its own, in <DIR>/<scenario>/pi-agent, and deletes it afterwards.
#   new world   this checkout: its bin/ files, the plugin that lib/pins.sh pins (sha256 checked) patched in the same order,
#               omnigent/requirements.lock as install.sh keeps it, so that pi-agent-env.sh hands it to the plugin as
#               PI_OMNIGENT_UV_CONSTRAINTS exactly as on a host. What the kit's own patches add to a plugin is part of what is run.
#   upgrade     `pi-omnigent install-dependencies --update` (the same replacement a start of Pi Web does by itself when it finds the drift).
#
#   tests/upgrade-rehearsal.sh [DIRECTORY]
#
# DIRECTORY must not exist yet, or be empty (default: a new directory under ${RUNNER_TEMP:-${TMPDIR:-/tmp}}). Nothing outside it is
# touched: every command of a world runs under `env -i` with PI_AGENT_HOME, HOME and the plugin's state inside the world, and nothing
# of the caller's PI_AGENT_*, PI_OMNIGENT_*, UV_*, XDG_* or PATH reaches it. Needs git (the 0.2.18 commit must be in the clone: in
# GitHub Actions `fetch-depth: 0`), node 20 or newer on PATH, python3, curl, setsid, network access to github.com, pypi.org and
# files.pythonhosted.org, and about 2.5 GB of disk (1.4 GB of it at the peak of one scenario, more with a plugin that keeps a copy
# aside while it replaces) and 5 to 10 minutes per scenario. Progress and results go to stdout, the logs to <DIRECTORY>/logs.
#
# SCENARIOS (UPGRADE_SCENARIOS, default "A B")
#
#   A  clean replacement. Exit status 0, ok, `upgrade` says applied from 0.16.0 to 0.23.0; Omnigent 0.23.0 runs, with every pin of the
#      lock and psutil, httpx and PyYAML; the plugin's maintenance guard passes, also when run again on its own; the kit's patches are
#      in place; the old copy is KEPT as the way back (the plugin build that lib/pins.sh pins): it is the one thing beside
#      the environment, `uv/tools/omnigent.previous`, file for file as the old environment was, with `replace/previous.json` and a
#      `previousOmnigent` in `pi-omnigent status`; no omnigent 0.16.0 is left anywhere else outside uv's cache and no aside copy
#      is; a second `install-dependencies` finds nothing to do and leaves the kept copy alone.
#      Run against plugin 0.3.45-antigravity.0 (the build that lib/pins.sh pins; its source commit is in
#      candidate-packages/manifest.json) this is expected to PASS.
#
#   B  the download fails after the resolution. The index (tests/upgrade_rehearsal_index.py) serves every page and every file's
#      metadata, so uv resolves, and then refuses the wheel of omnigent 0.23.0 after UPGRADE_STALL_SECONDS (default 20): the shape of a
#      CDN that returns 404, a connection that dies, a timeout. Asserted: during the download, and after the failure, the OLD
#      environment still works (Omnigent 0.16.0, the same files, byte for byte, the same commands); the command fails, with ok false;
#      its output says why (the download failed: UPGRADE_REASON_PATTERN) and that the old Omnigent was kept (UPGRADE_KEPT_PATTERN);
#      nothing is left behind; and a retry with a healthy index ends with 0.23.0.
#      EXPECTED TO PASS against plugin 0.3.45-antigravity.0 as vendored now (source commit in candidate-packages/manifest.json): it downloads
#      first (the cache is warmed with `uv pip install --target`, hash-checked when the lock is hash-locked), sets the old
#      environment aside, installs offline, and puts the old environment back when anything fails. It FAILS against 0.3.44 and
#      against the first candidate of 0.3.45 (source commit beda9dd, sha256 916b3f2c...), which replaced with
#      `uv tool install --force`: uv removes the working environment before it downloads anything, so every failure, kill or
#      timeout of the download left a host with no Omnigent (review upgrade-path F1; measured with uv 0.12.10). Which plugin
#      versions are known to lack the restore is UPGRADE_PLUGINS_WITHOUT_RESTORE (0.3.44; a failure of B is then labelled as the
#      known gap and not as a regression); the first candidate of 0.3.45 shared its version string with the final build, so it
#      is only ever rehearsed with UPGRADE_NEW_PLUGIN_TGZ, which is never labelled. B carries assumptions about that mechanism:
#      the old environment is untouched while the download runs, and a failed run reports the cause and that the old Omnigent
#      stays. Where a wording differs, set the two patterns.
#
# NOT COVERED: SIGTERM of the command in the middle of the download or of the install, a cold cache with the network cut off
# (review upgrade-path M3 asks for both), `pi-omnigent repair --update` and the whole thing on a Mac, a running host or a process that
# runs from the old environment, and the dependency set of a real host (the old world is built from the lock of v0.2.18, so only four
# pins differ from the new one; UPGRADE_OLD_RESOLUTION=fresh resolves the old pins afresh, as a host did, 45 of 94 differed on
# 2026-12-18, but then the old world moves with PyPI).
#
# Exit status: 0 every selected scenario passed; 1 an assertion failed (the lines starting with FAIL say which); 2 the rehearsal could
# not be set up (a world could not be built, no clone of the commit, no network): that says nothing about the code under test.
#
# Settings (environment): UPGRADE_SCENARIOS, UPGRADE_OLD_COMMIT (default the commit of v0.2.18), UPGRADE_OLD_RESOLUTION (locked|fresh),
# UPGRADE_STALL_SECONDS, UPGRADE_TIMEOUT_SECONDS (per command, 900), UPGRADE_MIN_FREE_MB (the scenario does not start below it, 3000),
# UPGRADE_REASON_PATTERN, UPGRADE_KEPT_PATTERN (egrep, case-insensitive), UPGRADE_PLUGINS_WITHOUT_RESTORE, UPGRADE_KEEP=1 (keep
# the worlds of the scenarios, for a look afterwards; the logs are always kept), and UPGRADE_NEW_PLUGIN_TGZ=FILE: rehearse this
# plugin archive as the new one, before lib/pins.sh pins it (the kit's patches are applied to it as to a pinned one; its sha256 is
# printed and not compared with any pin; scenario B is then judged without the "known gap" label, whatever its version).
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

OLD_COMMIT="${UPGRADE_OLD_COMMIT:-1c49d2a32c74827979b516e4402ec728f2c28217}"
SCENARIOS="${UPGRADE_SCENARIOS:-A B}"
OLD_RESOLUTION="${UPGRADE_OLD_RESOLUTION:-locked}"
STALL_SECONDS="${UPGRADE_STALL_SECONDS:-20}"
TIMEOUT_SECONDS="${UPGRADE_TIMEOUT_SECONDS:-900}"
MIN_FREE_MB="${UPGRADE_MIN_FREE_MB:-3000}"
REASON_PATTERN="${UPGRADE_REASON_PATTERN:-download|404|not found|HTTP}"
KEPT_PATTERN="${UPGRADE_KEPT_PATTERN:-kept|keeps|restored|unchanged|still|previous|intact|in place|remains|stays|rolled back}"
WITHOUT_RESTORE="${UPGRADE_PLUGINS_WITHOUT_RESTORE:-0.3.44-antigravity.0}"
KEEP="${UPGRADE_KEEP:-0}"

say() { printf '%s\n' "$*"; }
die() { printf 'upgrade-rehearsal: %s\n' "$*" >&2; exit 2; }

[ "$(uname -s)" = Linux ] || die "Linux only"
for tool in git node python3 curl setsid timeout sha256sum tar; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is needed and not on PATH"
done
case "$OLD_RESOLUTION" in locked|fresh) ;; *) die "UPGRADE_OLD_RESOLUTION is locked or fresh" ;; esac
NODE="$(command -v node)"
NODE_MAJOR="$("$NODE" -p 'process.versions.node.split(".")[0]')"
[ "$NODE_MAJOR" -ge 20 ] 2>/dev/null || die "node 20 or newer is needed (found $("$NODE" --version))"
git -C "$REPO" cat-file -e "$OLD_COMMIT^{commit}" 2>/dev/null \
  || die "commit $OLD_COMMIT (the release that the old world is built from) is not in this clone; fetch the whole history (fetch-depth: 0)"

# ---- a directory that is ours ---------------------------------------------------------------------------------------------
WORK="${1:-}"
if [ -z "$WORK" ]; then
  WORK="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/pi-agent-upgrade-rehearsal.XXXXXX")" || die "cannot create a directory"
elif [ -e "$WORK" ]; then
  [ -d "$WORK" ] && [ -z "$(ls -A "$WORK")" ] || die "$WORK exists and is not an empty directory; give a new one"
else
  mkdir -p "$WORK" || die "cannot create $WORK"
fi
WORK="$(cd "$WORK" && pwd -P)"
LOGS="$WORK/logs"
mkdir -p "$LOGS" "$WORK/seed" "$WORK/old-kit" "$WORK/old-pins/lib" "$WORK/tmp"

PIDS=()          # process groups started here, stopped at the end
remove_tree() {  # remove_tree PATH: only below the directory of this run, and never that directory itself
  case "$1" in
    "$WORK"/?*) case "$1" in *..*) return 0 ;; esac; rm -rf -- "$1" ;;
  esac
}
cleanup() {
  local pid
  for pid in ${PIDS[@]+"${PIDS[@]}"}; do kill -TERM -- "-$pid" 2>/dev/null; done
  for pid in ${PIDS[@]+"${PIDS[@]}"}; do kill -KILL -- "-$pid" 2>/dev/null; done
  if [ "$KEEP" != 1 ]; then
    local scenario
    for scenario in A B; do remove_tree "$WORK/$scenario"; done
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ---- pins: the new ones from this checkout, the old ones from the commit ---------------------------------------------------------
# shellcheck source=../lib/pins.sh
. "$REPO/lib/pins.sh"
NEW_PLUGIN_VERSION="$PIN_OMNIGENT_PLUGIN_VERSION"; NEW_PLUGIN_SHA="$PIN_OMNIGENT_PLUGIN_SHA256"; NEW_OMNIGENT="$PIN_OMNIGENT_VERSION"
NEW_PLUGIN_TGZ="${PIN_OMNIGENT_PLUGIN_TGZ#file://}"; NEW_UV="$PIN_UV_VERSION"
git -C "$REPO" show "$OLD_COMMIT:lib/pins.sh" > "$WORK/old-pins/lib/pins.sh" || die "no lib/pins.sh at $OLD_COMMIT"
read -r OLD_PLUGIN_VERSION OLD_PLUGIN_SHA OLD_OMNIGENT OLD_UV < <(
  bash -c '. "$1"; printf "%s %s %s %s\n" "$PIN_OMNIGENT_PLUGIN_VERSION" "$PIN_OMNIGENT_PLUGIN_SHA256" "$PIN_OMNIGENT_VERSION" "$PIN_UV_VERSION"' _ "$WORK/old-pins/lib/pins.sh"
) || die "could not read the pins of $OLD_COMMIT"
[ -n "$OLD_PLUGIN_VERSION" ] && [ -n "$OLD_OMNIGENT" ] || die "the pins of $OLD_COMMIT are not readable"
[ "$OLD_UV" = "$NEW_UV" ] || say "note: the old release pinned uv $OLD_UV, this checkout $NEW_UV; both worlds use $NEW_UV"
case "$NEW_PLUGIN_TGZ" in /*) [ -f "$NEW_PLUGIN_TGZ" ] || die "no $NEW_PLUGIN_TGZ" ;; *) die "PIN_OMNIGENT_PLUGIN_TGZ is not a file: URL ($PIN_OMNIGENT_PLUGIN_TGZ)" ;; esac
CANDIDATE=0
if [ -n "${UPGRADE_NEW_PLUGIN_TGZ:-}" ]; then   # a plugin that lib/pins.sh does not pin (yet): rehearse it before it is vendored
  [ -f "$UPGRADE_NEW_PLUGIN_TGZ" ] || die "no $UPGRADE_NEW_PLUGIN_TGZ (UPGRADE_NEW_PLUGIN_TGZ)"
  NEW_PLUGIN_TGZ="$(cd "$(dirname "$UPGRADE_NEW_PLUGIN_TGZ")" && pwd -P)/$(basename "$UPGRADE_NEW_PLUGIN_TGZ")"
  NEW_PLUGIN_SHA="$(sha256sum "$NEW_PLUGIN_TGZ" | cut -d' ' -f1)"
  NEW_PLUGIN_VERSION="$(tar -xzOf "$NEW_PLUGIN_TGZ" --wildcards '*/package.json' 2>/dev/null | "$NODE" -p 'JSON.parse(require("fs").readFileSync(0, "utf8")).version')" \
    || die "$NEW_PLUGIN_TGZ has no package.json"
  CANDIDATE=1
  say "note: the plugin is $NEW_PLUGIN_TGZ (UPGRADE_NEW_PLUGIN_TGZ), version $NEW_PLUGIN_VERSION, sha256 $NEW_PLUGIN_SHA: not the one that lib/pins.sh pins"
fi
git -C "$REPO" archive "$OLD_COMMIT" rootfs/bin | tar -x -C "$WORK/old-kit" || die "could not read rootfs/bin of $OLD_COMMIT"
git -C "$REPO" show "$OLD_COMMIT:vendor/omnigent-requirements.lock" > "$WORK/old-kit/omnigent-requirements.lock" || die "no lock at $OLD_COMMIT"
git -C "$REPO" show "$OLD_COMMIT:candidate-packages/woowtech-pi-omnigent-plugin-$OLD_PLUGIN_VERSION.tgz" > "$WORK/old-kit/plugin.tgz" \
  || die "plugin $OLD_PLUGIN_VERSION is not in git at $OLD_COMMIT"
[ "$(sha256sum "$WORK/old-kit/plugin.tgz" | cut -d' ' -f1)" = "$OLD_PLUGIN_SHA" ] || die "plugin $OLD_PLUGIN_VERSION of $OLD_COMMIT does not match the sha256 of its lib/pins.sh"
[ "$(sha256sum "$NEW_PLUGIN_TGZ" | cut -d' ' -f1)" = "$NEW_PLUGIN_SHA" ] || die "$NEW_PLUGIN_TGZ does not match the sha256 of lib/pins.sh"

if [ "$CANDIDATE" = 1 ]; then NEW_LABEL="the kit of this checkout with the plugin archive $NEW_PLUGIN_TGZ (plugin $NEW_PLUGIN_VERSION, sha256 $NEW_PLUGIN_SHA, omnigent $NEW_OMNIGENT)"
else NEW_LABEL="this checkout (plugin $NEW_PLUGIN_VERSION, omnigent $NEW_OMNIGENT)"; fi
say "upgrade-rehearsal: old world $OLD_COMMIT (plugin $OLD_PLUGIN_VERSION, omnigent $OLD_OMNIGENT, $OLD_RESOLUTION), new world: $NEW_LABEL"
say "upgrade-rehearsal: node $("$NODE" --version), $(python3 --version 2>&1), directory $WORK"

# ---- the pinned uv, once: the installer's own ensure_uv, sha256 from lib/pins.sh ----------------------------------------------------
say "upgrade-rehearsal: uv $NEW_UV by ensure_uv of install.sh"
env -i PATH=/usr/bin:/bin HOME="$WORK/seed/home" PI_AGENT_HOME="$WORK/seed/pi-agent" TMPDIR="$WORK/tmp" \
  bash -c 'mkdir -p "$HOME"; . "$1"; mkdirs; ensure_uv' _ "$REPO/install.sh" > "$LOGS/uv-seed.log" 2>&1 \
  || { tail -20 "$LOGS/uv-seed.log" >&2; die "could not install uv $NEW_UV (see $LOGS/uv-seed.log)"; }
UV_SEED="$WORK/seed/pi-agent/bin/uv"
[ "$("$UV_SEED" --version | awk '{print $2}')" = "$NEW_UV" ] || die "$UV_SEED does not report $NEW_UV"

# ---- helpers -------------------------------------------------------------------------------------------------------------------
WENV=()
world_env() {   # world_env PI: the whole environment of a command in a world (env -i adds nothing else)
  WENV=(-i "PATH=$1/bin:$1/node/bin:/usr/bin:/bin" "HOME=$1/home" "TMPDIR=$1/tmp" "LANG=C.UTF-8" "PI_AGENT_HOME=$1")
}
run_in() {      # run_in PI [NAME=VALUE ...] -- COMMAND [ARGS ...]
  local pi="$1" extra=(); shift
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do extra+=("$1"); shift; done
  shift
  world_env "$pi"
  env "${WENV[@]}" ${extra[@]+"${extra[@]}"} "$@"
}
jfield() {      # jfield FILE DOTTED.PATH: the value (a string as it is, anything else as JSON), or <missing>
  python3 -I -B - "$1" "$2" <<'PYEOF'
import json, sys
try:
    value = json.load(open(sys.argv[1], encoding='utf-8'))
    for part in sys.argv[2].split('.'):
        value = value[int(part)] if isinstance(value, list) else value[part]
except Exception:
    print('<missing>')
    raise SystemExit(0)
print(value if isinstance(value, str) else json.dumps(value))
PYEOF
}
manifest() {    # manifest DIR OUTFILE: every file below DIR with mode and sha256, every link with its target (no __pycache__)
  python3 -I -B - "$1" "$2" <<'PYEOF'
import hashlib, os, stat, sys
root, out = sys.argv[1], sys.argv[2]
rows = []
for base, dirs, files in os.walk(root):
    dirs[:] = sorted(d for d in dirs if d != '__pycache__')
    for name in sorted(dirs + files):
        path = os.path.join(base, name)
        info = os.lstat(path)
        rel = os.path.relpath(path, root)
        if stat.S_ISLNK(info.st_mode):
            rows.append('%s\tlink\t%s' % (rel, os.readlink(path)))
        elif stat.S_ISDIR(info.st_mode):
            rows.append('%s\tdir' % rel)
        elif stat.S_ISREG(info.st_mode):
            digest = hashlib.sha256()
            with open(path, 'rb') as handle:
                for chunk in iter(lambda: handle.read(1 << 20), b''):
                    digest.update(chunk)
            rows.append('%s\tfile\t%o\t%s' % (rel, info.st_mode & 0o7777, digest.hexdigest()))
        else:
            rows.append('%s\tother\t%o' % (rel, info.st_mode))
rows.sort()
with open(out, 'w', encoding='utf-8') as handle:
    handle.write('\n'.join(rows) + '\n')
print(len(rows))
PYEOF
}
report_text() {   # report_text JSON ERR: what the command says to a person: the issues, the warnings, the upgrade note, and stderr
  python3 -I -B - "$1" <<'PYEOF'
import json, sys
try:
    value = json.load(open(sys.argv[1], encoding='utf-8'))
except Exception:
    value = {}
for key in ('issues', 'warnings'):
    for item in value.get(key) or []:
        print(item if isinstance(item, str) else json.dumps(item))
if value.get('upgrade'):
    print('upgrade: ' + json.dumps(value['upgrade']))
for key in ('error', 'reason', 'message'):
    if value.get(key):
        print('%s: %s' % (key, value[key] if isinstance(value[key], str) else json.dumps(value[key])))
PYEOF
  [ -f "$2" ] && cat "$2"
  return 0
}
names_in() { ls -A "$1" 2>/dev/null | sort | tr '\n' ' '; }
free_mb() { df -Pm "$WORK" | awk 'NR == 2 { print $4 }'; }

PASS=0; FAIL=0; SC=""; FAILED=()
pass() { PASS=$((PASS + 1)); SC_PASS=$((SC_PASS + 1)); printf '  ok    %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); SC_FAIL=$((SC_FAIL + 1)); FAILED+=("$SC: $*"); printf '  FAIL  %s\n' "$*"; }
check() { local what="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$what"; else fail "$what"; fi; }
expect_equal() { if [ "$2" = "$3" ]; then pass "$1 ($2)"; else fail "$1: wanted '$3', found '$2'"; fi; }
tail_of() { [ -f "$1" ] && tail -n "${2:-15}" "$1" | sed 's/^/        | /'; }

# ---- a world ---------------------------------------------------------------------------------------------------------------------
# What a host has: pi-omnigent and its environment script, the patch files, the pinned uv, node, the plugin, the lock. The
# engine wrappers (claude, codex, pi, agy) are not put there: the plugin would then want tmux for them, and they have nothing to do
# with replacing Omnigent.
put_kit_files() {   # put_kit_files PI old|new
  local pi="$1" kind="$2" source f
  if [ "$kind" = old ]; then source="$WORK/old-kit/rootfs/bin"; else source="$REPO/rootfs/bin"; fi
  mkdir -p "$pi/bin" "$pi/omnigent"
  for f in "$source/pi-omnigent" "$source/pi-agent-env.sh" "$source"/omnigent-*; do
    [ -f "$f" ] || die "no $f"
    cp -p "$f" "$pi/bin/$(basename "$f")" || die "cannot copy $f"
  done
  if [ "$kind" = old ]; then cp "$WORK/old-kit/omnigent-requirements.lock" "$pi/omnigent/requirements.lock"
  else cp "$REPO/vendor/omnigent-requirements.lock" "$pi/omnigent/requirements.lock"; fi
  chmod 0644 "$pi/omnigent/requirements.lock"
}
put_plugin() {      # put_plugin PI old|new: install.sh's stage_fetch, then the patches in its order (apply_host_name_guard, apply_model_options_hook)
  local pi="$1" kind="$2" tgz plugin="$1/plugins/pi-omnigent-plugin" patch version
  if [ "$kind" = old ]; then tgz="$WORK/old-kit/plugin.tgz"; version="$OLD_PLUGIN_VERSION"; else tgz="$NEW_PLUGIN_TGZ"; version="$NEW_PLUGIN_VERSION"; fi
  remove_tree "$plugin"
  mkdir -p "$plugin" || die "cannot create $plugin"
  tar xzf "$tgz" --strip-components=1 -C "$plugin" || die "cannot unpack $tgz"
  [ "$("$NODE" -p 'require(process.argv[1]).version' "$plugin/package.json")" = "$version" ] || die "$tgz is not plugin $version"
  for patch in omnigent-plugin-host-name-guard-patch.mjs omnigent-plugin-model-options-hook-patch.mjs; do
    run_in "$pi" -- node "$pi/bin/$patch" "$plugin" > "$LOGS/$SC-$kind-$patch.log" 2>&1 || say "  note: $patch exited non-zero (see $LOGS/$SC-$kind-$patch.log)"
  done
  grep -q 'model-options-hook (Woow native installer)' "$plugin/src/installer.mjs" \
    || die "the kit's hook patch did not apply to plugin $version (version gate? see $LOGS/$SC-$kind-omnigent-plugin-model-options-hook-patch.mjs.log)"
  if [ "$kind" = new ]; then
    grep -q 'uv-constraints (Woow native installer)' "$plugin/src/installer.mjs" \
      || die "the kit's constraints edit did not apply to plugin $version: the lock would not reach uv (see $LOGS/$SC-$kind-omnigent-plugin-model-options-hook-patch.mjs.log)"
  fi
}
make_old_world() {  # make_old_world PI
  local pi="$1"
  mkdir -p "$pi/bin" "$pi/node/bin" "$pi/plugins" "$pi/data" "$pi/home" "$pi/tmp"
  ln -sf "$NODE" "$pi/node/bin/node"
  cp -p "$UV_SEED" "$pi/bin/uv"
  put_kit_files "$pi" old
  put_plugin "$pi" old
}
upgrade_kit() {     # upgrade_kit PI: what the installer does to a host that it upgrades; uv, node, data and home stay
  put_kit_files "$1" new
  put_plugin "$1" new
}

STATE=""; TOOL=""; LAUNCHER=""
set_paths() { STATE="$1/data/omnigent-plugin"; TOOL="$STATE/uv/tools/omnigent"; LAUNCHER="$STATE/bin/omnigent"; }
in_world() { run_in "$PI" PYTHONDONTWRITEBYTECODE=1 -- "$@"; }    # a program of the world, under the world's environment and no other
tool_version() {    # the version that the tool environment reports for omnigent, or nothing
  in_world "$TOOL/bin/python" -I -B -c 'import importlib.metadata as m; print(m.version("omnigent"))' 2>/dev/null
}
launcher_version() { in_world "$LAUNCHER" --version 2>&1; }
pins_differ() {     # pins_differ LOCK: the packages of the tool environment that are not at the version the lock names
  in_world "$TOOL/bin/python" -I -B - "$1" <<'PYEOF'
import importlib.metadata as m, platform, re, sys
norm = lambda name: re.sub(r'[-_.]+', '-', name).lower()
here = {'platform_machine': platform.machine(), 'sys_platform': sys.platform}
def clause(text):       # the lock marks its two Intel-Mac pins with `platform_machine == 'x86_64' and sys_platform == 'darwin'` and its negation
    found = re.fullmatch(r"(\w+)\s*(==|!=)\s*'([^']*)'", text.strip())
    if not found or found.group(1) not in here:
        raise SystemExit('a marker of the lock is not understood: ' + text)
    return (here[found.group(1)] == found.group(3)) == (found.group(2) == '==')
def applies(marker):
    return any(all(clause(c) for c in alternative.split(' and ')) for alternative in marker.split(' or '))
want = {}
for line in open(sys.argv[1], encoding='utf-8'):
    found = re.match(r'^([A-Za-z0-9][A-Za-z0-9._-]*)==([^\s;\\]+)\s*(?:;\s*(.*?))?\s*\\?\s*$', line)
    if found and (not found.group(3) or applies(found.group(3))):
        want[norm(found.group(1))] = found.group(2)
have = {norm(d.metadata['Name']): d.version for d in m.distributions()}
differ = [(k, want[k], have.get(k)) for k in sorted(want) if have.get(k) != want[k]]
print(len(want), 'pins,', len(differ), 'not installed at the locked version', differ[:6] if differ else '')
raise SystemExit(1 if differ else 0)
PYEOF
}
guard_json() {      # guard_json OUT: the plugin's maintenance guard, run on its own, the way the plugin runs it
  in_world "$TOOL/bin/python" -I -B "$PI/plugins/pi-omnigent-plugin/src/maintenance_preservation.py" --omnigent-bin "$LAUNCHER" --state-dir "$STATE" > "$1" 2>"$1.err"
}
stray_omnigent() {  # old-version dist-info of the omnigent family anywhere in the state, except uv's cache (which keeps what it unpacked) and the copy the plugin keeps as the way back
  find "$STATE" \( -path "$STATE/uv-cache" -o -path "$STATE/uv/tools/omnigent.previous" \) -prune -o -name "omnigent*-$OLD_OMNIGENT.dist-info" -print 2>/dev/null
}
tools_with_kept() { printf '%somnigent.previous ' "$1"; }   # tools_with_kept NAMES: the listing of uv/tools after a replacement that was accepted: the environment and the old copy kept beside it

install_dependencies() {  # install_dependencies PI TAG [--update] [NAME=VALUE ...]: foreground, logs <TAG>.json/.err, sets RC
  local pi="$1" tag="$2" flag="" ; shift 2
  if [ "${1:-}" = --update ]; then flag=--update; shift; fi
  run_in "$pi" "$@" -- timeout --kill-after=15 "$TIMEOUT_SECONDS" "$pi/bin/pi-omnigent" install-dependencies $flag > "$LOGS/$tag.json" 2> "$LOGS/$tag.err"
  RC=$?
}

build_old_world() {  # build_old_world PI: the plugin of v0.2.18 installs its Omnigent 0.16.0
  local pi="$1" extra=() started=$SECONDS
  say "  building the old world (plugin $OLD_PLUGIN_VERSION installs Omnigent $OLD_OMNIGENT, $OLD_RESOLUTION) ..."
  make_old_world "$pi"
  set_paths "$pi"
  if [ "$OLD_RESOLUTION" = locked ]; then extra=("UV_CONSTRAINT=$pi/omnigent/requirements.lock"); fi
  install_dependencies "$pi" "$SC-old-install" ${extra[@]+"${extra[@]}"}
  local problem=""
  [ "$RC" = 0 ] || problem="exit status $RC"
  [ "$(jfield "$LOGS/$SC-old-install.json" ok)" = true ] || problem="${problem:+$problem; }ok is not true"
  [ "$(tool_version)" = "$OLD_OMNIGENT" ] || problem="${problem:+$problem; }the tool environment has omnigent '$(tool_version)'"
  case "$(launcher_version)" in *"$OLD_OMNIGENT"*) ;; *) problem="${problem:+$problem; }the launcher does not report $OLD_OMNIGENT" ;; esac
  if [ "$OLD_RESOLUTION" = locked ] && ! pins_differ "$pi/omnigent/requirements.lock" > "$LOGS/$SC-old-pins.txt" 2>&1; then
    problem="${problem:+$problem; }the old environment is not the old lock ($(cat "$LOGS/$SC-old-pins.txt"))"
  fi
  if [ -n "$problem" ]; then
    tail_of "$LOGS/$SC-old-install.json" 20; tail_of "$LOGS/$SC-old-install.err" 10
    die "the old world could not be built: $problem (logs $LOGS/$SC-old-install.*)"
  fi
  say "  old world ready in $((SECONDS - started)) s: omnigent $(tool_version), $(du -sm "$pi" 2>/dev/null | cut -f1) MiB, $(free_mb) MiB free"
}

start_index() {     # start_index NAME [OPTIONS ...]: sets INDEX_URL, INDEX_LOG, INDEX_PID
  local name="$1" ready="$WORK/tmp/$1.ready"; shift
  rm -f "$ready"
  INDEX_LOG="$LOGS/$name.index.jsonl"
  setsid python3 -I -B "$REPO/tests/upgrade_rehearsal_index.py" --log "$INDEX_LOG" --ready "$ready" "$@" > "$LOGS/$name.index.out" 2>&1 &
  INDEX_PID=$!; PIDS+=("$INDEX_PID")
  local waited=0
  while [ ! -s "$ready" ] && [ "$waited" -lt 100 ]; do sleep 0.2; waited=$((waited + 1)); done
  [ -s "$ready" ] || { tail_of "$LOGS/$name.index.out"; die "the index server did not start"; }
  INDEX_URL="http://127.0.0.1:$(cat "$ready")/simple/"
}
stop_index() { kill -TERM -- "-$INDEX_PID" 2>/dev/null; wait "$INDEX_PID" 2>/dev/null; }
point_uv_at() {     # point_uv_at PI URL: the user-level uv.toml of the world's HOME (the plugin's uv reads it)
  mkdir -p "$1/home/.config/uv"
  printf '[[index]]\nurl = "%s"\ndefault = true\n' "$2" > "$1/home/.config/uv/uv.toml"
}
unpoint_uv() { rm -f "$1/home/.config/uv/uv.toml"; }

begin_scenario() {  # begin_scenario LETTER TITLE
  SC="$1"; SC_PASS=0; SC_FAIL=0
  local free; free="$(free_mb)"
  [ "$free" -ge "$MIN_FREE_MB" ] || die "only $free MiB free below $WORK; scenario $SC needs about 1.5 GB and does not start below $MIN_FREE_MB MiB (UPGRADE_MIN_FREE_MB)"
  say ""
  say "== scenario $SC: $2"
  PI="$WORK/$SC/pi-agent"
  mkdir -p "$PI"
}
end_scenario() {
  [ "$KEEP" = 1 ] || remove_tree "$WORK/$SC"
  RESULT[$SC]="$SC_PASS passed, $SC_FAIL failed"
  [ "$SC_FAIL" = 0 ] && SC_OK[$SC]=1 || SC_OK[$SC]=0
}

declare -A RESULT SC_OK
without_restore() {   # the plugin that lib/pins.sh pins is known to lack the restore when its version is listed; an archive given by hand never is assumed to
  [ "$CANDIDATE" = 1 ] && return 1
  case " $WITHOUT_RESTORE " in *" $NEW_PLUGIN_VERSION "*) return 0 ;; esac
  return 1
}

# ---- scenario A ----------------------------------------------------------------------------------------------------------------
scenario_a() {
  begin_scenario A "clean replacement, Omnigent $OLD_OMNIGENT -> $NEW_OMNIGENT, plugin $NEW_PLUGIN_VERSION (expected to pass)"
  build_old_world "$PI"
  manifest "$TOOL" "$LOGS/A-old-tool.manifest" >/dev/null
  local tools_before bin_before
  tools_before="$(names_in "$STATE/uv/tools")"; bin_before="$(names_in "$STATE/bin")"
  say "  replacing: the kit of this checkout and its plugin $NEW_PLUGIN_VERSION, then pi-omnigent install-dependencies --update ..."
  upgrade_kit "$PI"
  local started=$SECONDS
  install_dependencies "$PI" A-upgrade --update
  say "  the command ended with status $RC after $((SECONDS - started)) s, $(free_mb) MiB free"
  local json="$LOGS/A-upgrade.json"

  expect_equal "exit status" "$RC" 0
  expect_equal "ok" "$(jfield "$json" ok)" true
  expect_equal "no issues" "$(jfield "$json" issues)" '[]'
  expect_equal "changed" "$(jfield "$json" changed)" true
  expect_equal "installed" "$(jfield "$json" installed)" '["omnigent"]'
  expect_equal "upgrade.state" "$(jfield "$json" upgrade.state)" applied
  expect_equal "upgrade.from" "$(jfield "$json" upgrade.from)" "$OLD_OMNIGENT"
  expect_equal "upgrade.to" "$(jfield "$json" upgrade.to)" "$NEW_OMNIGENT"
  expect_equal "maintenance guard ok (plugin's own run)" "$(jfield "$json" maintenancePreservation.ok)" true
  expect_equal "maintenance guard core version" "$(jfield "$json" maintenancePreservation.coreVersion)" "$NEW_OMNIGENT"
  case "$(jfield "$json" maintenancePreservation.state)" in applied|verified) pass "maintenance guard state ($(jfield "$json" maintenancePreservation.state))" ;; *) fail "maintenance guard state is '$(jfield "$json" maintenancePreservation.state)'" ;; esac

  expect_equal "omnigent of the tool environment" "$(tool_version)" "$NEW_OMNIGENT"
  case "$(launcher_version)" in *"$NEW_OMNIGENT"*) pass "the launcher reports $NEW_OMNIGENT" ;; *) fail "the launcher reports: $(launcher_version | head -2)" ;; esac
  if pins_differ "$PI/omnigent/requirements.lock" > "$LOGS/A-pins.txt" 2>&1; then pass "every pin of the lock is installed ($(cat "$LOGS/A-pins.txt"))"; else fail "pins: $(cat "$LOGS/A-pins.txt")"; fi
  check "omnigent, psutil, httpx and yaml import" in_world "$TOOL/bin/python" -I -B -c 'import omnigent, psutil, httpx, yaml'
  if guard_json "$LOGS/A-guard.json"; then
    expect_equal "the guard, run again on its own: ok" "$(jfield "$LOGS/A-guard.json" ok)" true
    expect_equal "the guard, run again on its own: state" "$(jfield "$LOGS/A-guard.json" state)" verified
  else fail "the guard, run again on its own, refused: $(head -c 300 "$LOGS/A-guard.json" 2>/dev/null) $(head -c 300 "$LOGS/A-guard.json.err" 2>/dev/null)"; fi
  if [ -f "$PI/bin/omnigent-apply-patches.py" ]; then
    in_world "$TOOL/bin/python" -I -B "$PI/bin/omnigent-apply-patches.py" --tool-dir "$TOOL" --check --running-host ignore > "$LOGS/A-patches.txt" 2>&1
    if grep -q 'needs the patch' "$LOGS/A-patches.txt"; then fail "the kit's patches are not all in place: $(grep 'needs the patch' "$LOGS/A-patches.txt" | head -3 | tr '\n' ';')"
    else pass "the kit's patches are in place (--check finds none outstanding)"; fi
  fi
  expect_equal "no omnigent $OLD_OMNIGENT dist-info outside uv's cache" "$(stray_omnigent | tr '\n' ' ')" ""
  expect_equal "launcher points into the tool environment" "$(readlink "$LAUNCHER" 2>/dev/null | sed "s#^$TOOL/##")" "bin/omnigent"
  expect_equal "beside the environment under uv/tools: the old copy, kept, and nothing else" "$(names_in "$STATE/uv/tools")" "$(tools_with_kept "$tools_before")"
  expect_equal "nothing new in bin" "$(names_in "$STATE/bin")" "$bin_before"
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/A-kept.manifest" >/dev/null
  if cmp -s "$LOGS/A-old-tool.manifest" "$LOGS/A-kept.manifest"; then pass "the kept copy is the old environment, file for file ($(wc -l < "$LOGS/A-old-tool.manifest") entries)"
  else fail "the kept copy is not the old environment: $(wc -l < "$LOGS/A-kept.manifest") entries, $(wc -l < "$LOGS/A-old-tool.manifest") before; $(diff "$LOGS/A-old-tool.manifest" "$LOGS/A-kept.manifest" | grep -c '^<') of them gone or changed"; fi
  expect_equal "replace/previous.json: the version it keeps" "$(jfield "$STATE/replace/previous.json" from)" "$OLD_OMNIGENT"
  expect_equal "replace/previous.json: the version that replaced it" "$(jfield "$STATE/replace/previous.json" to)" "$NEW_OMNIGENT"
  if [ -e "$STATE/uv/tools/omnigent.aside" ] || [ -e "$STATE/replace/journal.json" ]; then fail "an aside copy or a journal is left"; else pass "no aside copy and no journal are left"; fi
  in_world "$PI/bin/pi-omnigent" status > "$LOGS/A-status.json" 2> "$LOGS/A-status.err"
  expect_equal "pi-omnigent status: previousOmnigent.version" "$(jfield "$LOGS/A-status.json" previousOmnigent.version)" "$OLD_OMNIGENT"
  expect_equal "pi-omnigent status: previousOmnigent.replacedBy" "$(jfield "$LOGS/A-status.json" previousOmnigent.replacedBy)" "$NEW_OMNIGENT"
  expect_equal "pi-omnigent status: previousOmnigent.command" "$(jfield "$LOGS/A-status.json" previousOmnigent.command)" "pi-omnigent repair --rollback"

  install_dependencies "$PI" A-again
  expect_equal "a second install-dependencies: exit status" "$RC" 0
  expect_equal "a second install-dependencies: changed" "$(jfield "$LOGS/A-again.json" changed)" false
  case "$(jfield "$LOGS/A-again.json" upgrade)" in null|'<missing>') pass "a second install-dependencies: no upgrade reported" ;; *) fail "a second install-dependencies reports an upgrade: $(jfield "$LOGS/A-again.json" upgrade)" ;; esac
  expect_equal "a second install-dependencies: guard" "$(jfield "$LOGS/A-again.json" maintenancePreservation.ok)" true
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/A-kept-again.manifest" >/dev/null
  if cmp -s "$LOGS/A-old-tool.manifest" "$LOGS/A-kept-again.manifest"; then pass "a second install-dependencies: the kept copy is still there, as it was"; else fail "a second install-dependencies changed or lost the kept copy"; fi
  if [ "$SC_FAIL" != 0 ]; then tail_of "$json" 40; tail_of "$LOGS/A-upgrade.err" 10; fi
  end_scenario
}

# ---- scenario B ----------------------------------------------------------------------------------------------------------------
scenario_b() {
  begin_scenario B "the download fails after the resolution, plugin $NEW_PLUGIN_VERSION"
  if without_restore; then
    say "  EXPECTED TO FAIL: plugin $NEW_PLUGIN_VERSION replaces with 'uv tool install --force', which removes the working environment before it"
    say "  downloads anything (review upgrade-path F1). It passes only with the plugin that warms the cache, installs offline and restores."
  else
    say "  plugin $NEW_PLUGIN_VERSION is not in UPGRADE_PLUGINS_WITHOUT_RESTORE: it is expected to keep the old environment when the download fails"
  fi
  build_old_world "$PI"
  manifest "$TOOL" "$LOGS/B-old-tool.manifest" >/dev/null
  local tools_before bin_before launcher_before
  tools_before="$(names_in "$STATE/uv/tools")"; bin_before="$(names_in "$STATE/bin")"; launcher_before="$(readlink "$LAUNCHER")"
  upgrade_kit "$PI"

  start_index B-fail --fail-file "omnigent-$NEW_OMNIGENT-*.whl" --fail-status 404 --stall "$STALL_SECONDS"
  point_uv_at "$PI" "$INDEX_URL"
  say "  index $INDEX_URL: pages and metadata served, the wheel of omnigent $NEW_OMNIGENT refused with 404 after ${STALL_SECONDS} s"
  say "  pi-omnigent install-dependencies --update ..."
  local started=$SECONDS
  world_env "$PI"
  setsid env "${WENV[@]}" "UV_DEFAULT_INDEX=$INDEX_URL" timeout --kill-after=15 "$TIMEOUT_SECONDS" "$PI/bin/pi-omnigent" install-dependencies --update \
    > "$LOGS/B-upgrade.json" 2> "$LOGS/B-upgrade.err" &
  local command_pid=$!; PIDS+=("$command_pid")
  local json="$LOGS/B-upgrade.json" reached=0
  while kill -0 "$command_pid" 2>/dev/null; do
    if grep -q '"event": "stall"' "$INDEX_LOG" 2>/dev/null; then reached=1; break; fi
    sleep 0.2
  done
  if [ "$reached" = 0 ]; then
    wait "$command_pid" 2>/dev/null
    tail_of "$json" 20; tail_of "$LOGS/B-upgrade.err" 10
    stop_index
    die "scenario B: the command ended without ever asking the index for the wheel of omnigent $NEW_OMNIGENT; the failure could not be injected (does the plugin use another index, or have the packages already?)"
  fi
  say "  the download of omnigent $NEW_OMNIGENT is in flight (held back by the index) after $((SECONDS - started)) s; the old environment, now:"
  if [ -d "$TOOL" ]; then
    manifest "$TOOL" "$WORK/tmp/during.manifest" >/dev/null
    if cmp -s "$WORK/tmp/during.manifest" "$LOGS/B-old-tool.manifest"; then say "    the tool directory is there, file for file as it was"
    else say "    the tool directory is there and is NOT as it was ($(wc -l < "$WORK/tmp/during.manifest") entries, $(wc -l < "$LOGS/B-old-tool.manifest") before)"; fi
  else say "    the tool directory is gone"; fi
  expect_equal "during the download: the tool environment still reports omnigent" "$(tool_version)" "$OLD_OMNIGENT"
  expect_equal "during the download: the launcher still points where it did" "$(readlink "$LAUNCHER" 2>/dev/null)" "$launcher_before"
  wait "$command_pid" 2>/dev/null
  local rc=$?
  say "  the command ended with status $rc after $((SECONDS - started)) s"
  stop_index
  unpoint_uv "$PI"
  local failed_requests; failed_requests="$(grep -c '"failed": true' "$INDEX_LOG" 2>/dev/null)"
  [ "${failed_requests:-0}" -ge 1 ] && pass "the index refused the wheel ($failed_requests request(s))" || fail "the index never refused the wheel"

  [ "$rc" != 0 ] && pass "the command failed (status $rc)" || fail "the command did not fail (status 0)"
  expect_equal "ok" "$(jfield "$json" ok)" false
  [ "$(jfield "$json" issues)" != '[]' ] && [ "$(jfield "$json" issues)" != '<missing>' ] && pass "an issue is reported" || fail "no issue is reported"
  local text; text="$(report_text "$json" "$LOGS/B-upgrade.err")"
  say "  what the command says: $(printf '%s' "$text" | tr '\n' '|' | head -c 400)"
  if printf '%s' "$text" | grep -Eiq -- "$REASON_PATTERN"; then pass "the output says why (matches '$REASON_PATTERN')"
  else fail "the output does not say why it failed (no match for '$REASON_PATTERN'): $(jfield "$json" issues | head -c 300)"; fi
  if printf '%s' "$text" | grep -Eiq -- "$KEPT_PATTERN"; then pass "the output says that the old Omnigent was kept (matches '$KEPT_PATTERN')"
  else fail "the output does not say that the old Omnigent was kept (no match for '$KEPT_PATTERN')"; fi

  manifest "$TOOL" "$LOGS/B-after-failure.manifest" >/dev/null
  if cmp -s "$LOGS/B-old-tool.manifest" "$LOGS/B-after-failure.manifest"; then pass "after the failure the tool environment is the old one, file for file ($(wc -l < "$LOGS/B-old-tool.manifest") entries)"
  else
    fail "after the failure the tool environment is not the old one: $(wc -l < "$LOGS/B-after-failure.manifest") entries now, $(wc -l < "$LOGS/B-old-tool.manifest") before; $(diff "$LOGS/B-old-tool.manifest" "$LOGS/B-after-failure.manifest" | grep -c '^<') of them gone or changed"
  fi
  expect_equal "after the failure: omnigent of the tool environment" "$(tool_version)" "$OLD_OMNIGENT"
  case "$(launcher_version)" in *"$OLD_OMNIGENT"*) pass "after the failure: the launcher reports $OLD_OMNIGENT" ;; *) fail "after the failure: the launcher reports: $(launcher_version | head -2 | tr '\n' ' ')" ;; esac
  check "after the failure: omnigent, psutil, httpx and yaml import" in_world "$TOOL/bin/python" -I -B -c 'import omnigent, psutil, httpx, yaml'
  expect_equal "after the failure: nothing beside the environment under uv/tools" "$(names_in "$STATE/uv/tools")" "$tools_before"
  expect_equal "after the failure: nothing new in bin" "$(names_in "$STATE/bin")" "$bin_before"

  say "  retry with a healthy index (direct):"
  install_dependencies "$PI" B-retry --update
  expect_equal "retry: exit status" "$RC" 0
  expect_equal "retry: ok" "$(jfield "$LOGS/B-retry.json" ok)" true
  expect_equal "retry: omnigent of the tool environment" "$(tool_version)" "$NEW_OMNIGENT"
  expect_equal "retry: maintenance guard" "$(jfield "$LOGS/B-retry.json" maintenancePreservation.ok)" true
  expect_equal "retry: no omnigent $OLD_OMNIGENT dist-info outside uv's cache and the kept copy" "$(stray_omnigent | tr '\n' ' ')" ""
  expect_equal "retry: beside the environment under uv/tools: the old copy, kept, and nothing else" "$(names_in "$STATE/uv/tools")" "$(tools_with_kept "$tools_before")"
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/B-kept.manifest" >/dev/null
  if cmp -s "$LOGS/B-old-tool.manifest" "$LOGS/B-kept.manifest"; then pass "retry: the kept copy is the old environment, file for file ($(wc -l < "$LOGS/B-old-tool.manifest") entries)"
  else fail "retry: the kept copy is not the old environment ($(wc -l < "$LOGS/B-kept.manifest") entries, $(wc -l < "$LOGS/B-old-tool.manifest") before)"; fi
  if [ "$SC_FAIL" != 0 ]; then tail_of "$json" 30; tail_of "$LOGS/B-upgrade.err" 10; fi
  end_scenario
}

# ---- run -------------------------------------------------------------------------------------------------------------------------
RAN=""
for scenario in $SCENARIOS; do
  case "$scenario" in
    A) scenario_a; RAN="$RAN A" ;;
    B) scenario_b; RAN="$RAN B" ;;
    *) die "unknown scenario '$scenario' (A and B)" ;;
  esac
done

say ""
say "== upgrade-rehearsal: summary (plugin $NEW_PLUGIN_VERSION$([ "$CANDIDATE" = 1 ] && printf ', archive %s' "${NEW_PLUGIN_SHA:0:12}"), old world $OLD_COMMIT)"
status=0
for scenario in $RAN; do
  if [ "${SC_OK[$scenario]}" = 1 ]; then say "  scenario $scenario: PASSED (${RESULT[$scenario]})"
  else
    status=1
    if [ "$scenario" = B ] && without_restore; then
      say "  scenario $scenario: FAILED (${RESULT[$scenario]}) -- EXPECTED: plugin $NEW_PLUGIN_VERSION has no restore (review upgrade-path F1); this is the gap, not a flaw of the rehearsal"
    else
      say "  scenario $scenario: FAILED (${RESULT[$scenario]})"
    fi
  fi
done
if [ "${#FAILED[@]}" -gt 0 ]; then
  say "  failed checks:"
  for line in "${FAILED[@]}"; do say "    $line"; done
fi
say "  logs: $LOGS"
exit "$status"
