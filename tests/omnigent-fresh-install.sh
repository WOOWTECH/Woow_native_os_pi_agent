#!/bin/bash
# On a new installation the Omnigent plugin must install its own Omnigent.
#
# Why this exists. pi-agent-env.sh puts the venv of the installer's omnigent stage on PATH (since 0.2.8): Agent
# Connect reads the Omnigent config with the Python that lies next to an `omnigent` command. But the Omnigent
# plugin uses whatever `omnigent` it finds on PATH, as long as that answers `--version`, and from 0.3.35 (native
# 0.2.9) it starts nothing from a copy that it did not install itself. So on a new installation it took the
# installer's copy, never installed its own, and refused: Omnigent could not be set up, and neither
# `pi-omnigent repair` nor `repair --update` helped (docs/OPERATIONS-GOTCHAS.md section 27). An installation that
# already had the plugin's own copy kept working. Checked here:
#   A  the REAL omnigent stage of install.sh: the `omnigent` and `omni` commands it leaves in that venv hand over
#      to the plugin's copy, and while there is none they fail and say what to do
#   B  the REAL plugin, under the PATH of the real pi-agent-env.sh: it installs its own copy and has that one
#      checked -- and, as the control, with the command that uv writes it does what it did up to 0.2.17
#   C  the REAL lookup of Agent Connect still finds the Python next to that command
#
#   tests/omnigent-fresh-install.sh
#
# Hermetic: temp directories, the pinned plugin packages (verified against lib/pins.sh) and a stand-in for uv.
# The real Omnigent and the plugin's real guard run in tests/macos-installer.mjs and in the Ubuntu acceptance
# (there the path of the install root must be short and without a space: section 27 again; install.sh refuses a root with a
# blank, tests/disk-preflight.sh section K).
#
# Environment (optional):
#   PA_TEST_NODE          node to use (default: node on PATH, else the install's scoped node)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/pins.sh
. "$HERE/lib/pins.sh"
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()  { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
die() { printf 'omnigent fresh install tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
INSTALL_HOME="${PI_AGENT_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}"
unset PI_AGENT_HOME PI_AGENT_DATA_DIR PI_AGENT_SESSION_HOME PI_OMNIGENT_UV_CONSTRAINTS
NODE="${PA_TEST_NODE:-$(command -v node || true)}"
[ -x "$NODE" ] || NODE="$INSTALL_HOME/node/bin/node"
[ -x "$NODE" ] || die "no node found (set PA_TEST_NODE)"

W="$(mktemp -d "${TMPDIR:-/tmp}/pa-fresh.XXXXXX")" || die "cannot create a work directory"
W="$(cd "$W" && pwd -P)"
trap 'rm -rf "${W:?}"' EXIT
# The path of an install root is the user's choice: one with a quote. (Not one with a blank: install.sh refuses it before it
# changes anything, tests/disk-preflight.sh section K, because the Omnigent that the plugin installs cannot run there.)
PA="$W/somebody's-home"; VENV="$PA/omnigent/venv/bin"; OWN="$PA/data/omnigent-plugin/bin/omnigent"
mkdir -p "$PA/bin" "$PA/plugins" "$W/home"
cp "$HERE/rootfs/bin/pi-agent-env.sh" "$PA/bin/"
unpack() {   # unpack URL SHA256 DIRECTORY
  curl -fsSL --retry 3 -o "$W/package.tgz" "$1" || die "cannot read $1"
  [ "$(sha256_file "$W/package.tgz")" = "$2" ] || die "$1 does not have the sha256 of lib/pins.sh"
  mkdir -p "$3"; tar xzf "$W/package.tgz" --strip-components=1 -C "$3" || die "cannot unpack $1"
}
unpack "$PIN_OMNIGENT_PLUGIN_TGZ" "$PIN_OMNIGENT_PLUGIN_SHA256" "$PA/plugins/pi-omnigent-plugin"
unpack "$PIN_PASEO_PLUGIN_TGZ" "$PIN_PASEO_PLUGIN_SHA256" "$PA/plugins/pi-paseo-plugin"
# The Omnigent release that the plugin under test installs for itself. That this is PIN_OMNIGENT_VERSION (the release
# that the stage installs in its own venv) is what tests/omnigent-pin-consistency.sh checks; this test is about what the
# plugin does with the release it pins, so its stand-in answers to that one.
PLUGIN_PIN="$(sed -n "s/^  omnigent: '\([^']*\)',\$/\1/p" "$PA/plugins/pi-omnigent-plugin/src/installer.mjs" | head -1)"
[ -n "$PLUGIN_PIN" ] || die "cannot read the Omnigent pin from the plugin's src/installer.mjs"

# The stand-in writes what the real uv writes where it matters here: two working commands with the interpreter
# beside them, in the venv of the stage and, for `uv tool install`, in the folders that the plugin asks for.
cat > "$PA/bin/uv" <<EOF
#!/bin/bash
commands() {   # commands DIRECTORY WHOSE VERSION
  mkdir -p "\$1"
  for name in omnigent omni; do
    printf '#!/bin/sh\n[ "\$1" = --version ] && { echo "omnigent, version %s"; exit 0; }\necho "%s:"; printf "<%%s>" "\$@"; exit 7\n' "\$3" "\$2 \$name" > "\$1/\$name"
  done
  printf '#!/bin/sh\necho "Python $PIN_PYTHON_VERSION"\n' > "\$1/python"
  chmod 755 "\$1/omnigent" "\$1/omni" "\$1/python"
}
case "\${1:-} \${2:-}" in
  "--version ") echo "uv $PIN_UV_VERSION (stand-in)" ;;
  "python install") ;;
  "venv "*)         # uv venv --clear --python <version> <directory>
    for target; do :; done
    rm -rf "\$target"; mkdir -p "\$target/bin"; printf '#!/bin/sh\nexit 0\n' > "\$target/bin/python"; chmod 755 "\$target/bin/python" ;;
  "pip sync")       # uv pip sync --python <python of the venv> --require-hashes <lock>
    commands "\$(dirname "\$4")" "the installer's" "$PIN_OMNIGENT_VERSION" ;;
  "tool install")   # uv tool install --python 3.12 omnigent==<version>
    echo "\$*" >> "$W/tool-installs"
    commands "\$UV_TOOL_DIR/omnigent/bin" "the plugin's" "$PLUGIN_PIN"; mkdir -p "\$UV_TOOL_BIN_DIR"
    for name in omnigent omni; do ln -sf "\$UV_TOOL_DIR/omnigent/bin/\$name" "\$UV_TOOL_BIN_DIR/\$name"; done ;;
  *) echo "stand-in uv: unexpected call: \$*" >&2; exit 4 ;;
esac
EOF
chmod 755 "$PA/bin/uv"
stage() { env -i HOME="$W/home" PATH=/usr/bin:/bin:/usr/sbin:/sbin PI_AGENT_HOME="$PA" /bin/bash "$HERE/install.sh" omnigent > "$W/stage.log" 2>&1; }
# in_env COMMAND...: as Pi Web and the wrappers run things, through the real pi-agent-env.sh. PI_OMNIGENT_BIN
# replaces the plugin's first guess, /usr/local/bin/omnigent, so that a copy of this computer cannot decide.
in_env() {
  env -i HOME="$W/home" PATH=/usr/bin:/bin:/usr/sbin:/sbin PI_AGENT_HOME="$PA" PI_OMNIGENT_BIN="$W/none" ${DATA:+PI_AGENT_DATA_DIR="$DATA"} \
    /bin/bash -c '. "$PI_AGENT_HOME/bin/pi-agent-env.sh"; exec "$@"' _ "$@"
}

echo "== A. the commands that the omnigent stage leaves in its venv"
if stage; then ok "the stage exits 0"; else no "the stage exits 0" "$(tail -3 "$W/stage.log" | tr '\n' ' ' | cut -c1-240)"; fi
for name in omnigent omni; do
  out="$(in_env "$name" --version 2> "$W/err")"; rc=$?
  if [ "$rc" = 69 ] && [ -z "$out" ] && grep -q "Omnigent is not installed yet.*pi-omnigent repair" "$W/err"; then ok "$name, before the plugin has its own copy: exit 69, and the next step"
  else no "$name, before the plugin has its own copy: exit 69, and the next step" "rc=$rc out=$out err=$(tr '\n' ' ' < "$W/err" | cut -c1-200)"; fi
done
own_copy() { UV_TOOL_DIR="$1/omnigent-plugin/uv/tools" UV_TOOL_BIN_DIR="$1/omnigent-plugin/bin" "$PA/bin/uv" tool install by-hand; }
own_copy "$PA/data"
for name in omnigent omni; do
  out="$(in_env "$name" run "two words" '' 2>&1)"; rc=$?
  want="$(printf "the plugin's %s:\n<run><two words><>" "$name")"
  [ "$rc" = 7 ] && [ "$out" = "$want" ] && ok "$name, with the plugin's copy: that one runs, with the same arguments and exit status" || no "$name, with the plugin's copy: that one runs, with the same arguments and exit status" "rc=$rc $out"
done
want="$(printf "the plugin's omnigent:\n<x>")"
ln -s "$VENV/omnigent" "$W/elsewhere"
out="$("$W/elsewhere" x 2>&1)"
[ "$out" = "$want" ] && ok "...also through a link in another directory, without the environment of Pi Agent" || no "...also through a link in another directory, without the environment of Pi Agent" "$out"
rm -rf "$PA/data/omnigent-plugin"; own_copy "$W/other-data"
out="$(DATA="$W/other-data" in_env omnigent x 2>&1)"
[ "$out" = "$want" ] && ok "...and where PI_AGENT_DATA_DIR puts the plugin's folder" || no "...and where PI_AGENT_DATA_DIR puts the plugin's folder" "$out"
in_env omnigent x > "$W/out" 2>&1; rc=$?
[ "$rc" = 69 ] && ok "...but not from a folder that this installation does not use" || no "...but not from a folder that this installation does not use" "rc=$rc $(cat "$W/out")"
rm -rf "$W/other-data"
if stage && ! in_env omnigent --version > /dev/null 2>&1; then ok "the stage run again leaves the same command"; else no "the stage run again leaves the same command" "$(tail -3 "$W/stage.log" | tr '\n' ' ' | cut -c1-240)"; fi

echo "== B. the plugin, on a new installation"
cat > "$W/drive.mjs" <<'JS'
import { pathToFileURL } from 'node:url';
const { discover, installDependencies } = await import(pathToFileURL(process.argv[2]));
const checked = [];
const before = await discover(process.env, { cacheMs: 0 });
const result = await installDependencies({ maintenance: async entry => { checked.push(entry.path); return { ok: true, state: 'verified' }; } });
console.log(JSON.stringify({ before: before.omnigent, after: result.omnigent, installed: result.installed, checked,
  python: before.python, uv: before.uv, issues: result.issues }));
JS
drive() { in_env "$NODE" "$W/drive.mjs" "$PA/plugins/pi-omnigent-plugin/src/installer.mjs" 2>&1; }
expect() {   # expect NAME JSON CONDITION-ON-o   (own, venv: the two commands)
  if printf '%s' "$2" | OWN="$OWN" VENV="$VENV/omnigent" "$NODE" -e "const o=JSON.parse(require('fs').readFileSync(0,'utf8')), own=process.env.OWN, venv=process.env.VENV; process.exit(($3) ? 0 : 1)" 2>/dev/null; then ok "$1"; else no "$1" "$(printf '%s' "$2" | cut -c1-700)"; fi
}
: > "$W/tool-installs"
out="$(drive)"
expect "it does not take the installer's command for an Omnigent" "$out" "o.before.path === venv && o.before.available === false"
expect "...and installs its own, which is the one it has checked" "$out" "o.installed.join() === 'omnigent' && o.after.available === true && o.after.path === own && o.checked.join() === own"
[ "$(cat "$W/tool-installs")" = "tool install --python 3.12 omnigent==$PLUGIN_PIN" ] && ok "...with one call of uv, for the version that the plugin pins" || no "...with one call of uv, for the version that the plugin pins" "$(tr '\n' '|' < "$W/tool-installs")"
out="$(drive)"
expect "asked again, it finds its own copy and installs nothing" "$out" "o.before.path === own && o.before.available === true && o.installed.length === 0 && o.checked.join() === own"
rm -rf "$PA/data/omnigent-plugin"; "$PA/bin/uv" pip sync --python "$VENV/python"
out="$(drive)"
expect "the control: the command that uv writes is taken, nothing is installed, and the copy of the installer is checked" "$out" "o.before.path === venv && o.before.available === true && o.installed.length === 0 && o.checked.join() === venv"

echo "== C. Agent Connect, which reads the Omnigent config with the Python next to that command"
stage || no "the stage, once more" "$(tail -3 "$W/stage.log" | tr '\n' ' ' | cut -c1-240)"
cat > "$W/gateway.mjs" <<'JS'
import { pathToFileURL } from 'node:url';
const { resolveClaudeGateway } = await import(pathToFileURL(process.argv[2]));
const asked = [];
const gateway = await resolveClaudeGateway({ home: process.env.HOME }, { run: async command => { asked.push(command); return '{"mode":"native"}'; } });
console.log(JSON.stringify({ gateway, asked }));
JS
mkdir -p "$PA/home/.omnigent"; echo 'server: https://example.invalid' > "$PA/home/.omnigent/config.yaml"
gateway() { in_env "$NODE" "$W/gateway.mjs" "$PA/plugins/pi-paseo-plugin/src/claude-gateway.mjs" 2>&1; }
expect "before the plugin has its own copy" "$(gateway)" "o.gateway === null && o.asked.join() === venv.replace(/omnigent\$/, 'python')"
expect "...and with it" "$(drive > /dev/null; [ -x "$OWN" ] && gateway)" "o.gateway === null && o.asked.join() === venv.replace(/omnigent\$/, 'python')"

echo
printf 'omnigent fresh install: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
