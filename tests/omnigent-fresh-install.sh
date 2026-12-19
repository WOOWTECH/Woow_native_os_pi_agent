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
#   D  a root with a blank in its path: the stage omnigent is refused there, before anything is created, and the REAL stages
#      fetch, wire and service run (service writes quoted unit files; systemd-analyze reads them where it is at hand)
#
#   tests/omnigent-fresh-install.sh
#
# Hermetic: temp directories, the pinned plugin packages (verified against lib/pins.sh) and stand-ins for uv, systemctl and loginctl.
# The real Omnigent and the plugin's real guard run in tests/macos-installer.mjs and in the Ubuntu acceptance
# (there the path of the install root must be short and without a space: section 27 again; install.sh refuses the stage omnigent
# over a root with a blank, tests/disk-preflight.sh section K, and section D below runs the stages that go on there).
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
skip() { printf '  SKIP  %s\n' "$1"; }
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
# The path of an install root is the user's choice: one with a quote. (Sections A to C do not take one with a blank, because the
# Omnigent that the plugin installs cannot run there: install.sh refuses the stage omnigent over such a root, tests/disk-preflight.sh
# section K. Section D is the one for a root with a blank, and for the stages that work in it.)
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

echo "== D. a root with a blank in its path: everything but Omnigent works there"
# The Omnigent that the plugin installs cannot run in such a folder (uv splits the constraints path at the blank, and the plugin
# refuses the launcher that uv writes there: docs/OPERATIONS-GOTCHAS.md section 27), so install.sh refuses the stage omnigent over
# it, before it creates anything, and no other stage. The first candidate of this release refused every run over such a root, and
# a person who never uses Omnigent could not update at all. The stages below are the real ones, over the real plugin packages;
# systemctl and loginctl are stand-ins that only log. (Linux: the service stage writes launchd files on a Mac.)
BL="$W/with a blank/pi-agent"; BH="$W/blank-home"; SB="$W/sbin"
bl_stage() {   # bl_stage ROOT STAGE... : the real install.sh over ROOT, under env -i; what it printed is in $W/blank.log
  local root="$1"; shift
  env -i HOME="$BH" USER=blanktest LOGNAME=blanktest PATH="$SB:/usr/bin:/bin:/usr/sbin:/sbin" STUB_LOG="$W/stub.log" \
    PI_AGENT_HOME="$root" PI_AGENT_MIN_FREE_MB=0 /bin/bash "$HERE/install.sh" "$@" > "$W/blank.log" 2>&1
}
brief() { tail -4 "$W/blank.log" | tr '\n' ' ' | cut -c1-300; }
mkdir -p "$BH" "$SB"
bl_stage "$BL" omnigent; rc=$?
{ [ "$rc" -ne 0 ] && grep -q 'stage omnigent cannot run in this install location' "$W/blank.log" && [ ! -e "$W/with a blank" ]; } \
  && ok "the stage omnigent over that root is refused, and nothing is created (not even the root)" || no "the stage omnigent over a root with a blank is refused" "rc=$rc $(brief)"
grep -q "PI_AGENT_HOME is '$BL'" "$W/blank.log" && grep -q 'This run has no other stage' "$W/blank.log" \
  && ok "...naming the path, and that this run has nothing else to run" || no "the refusal names the path" "$(brief)"
if [ "$(uname -s)" != Linux ]; then
  skip "fetch, wire and service over a root with a blank (they are run on Linux: the service stage writes launchd files on a Mac)"
else
  mkdir -p "$BL/node/bin" "$W/plain-root/node/bin" "$W/plain-home"
  ln -s "$NODE" "$BL/node/bin/node"; ln -s "$NODE" "$W/plain-root/node/bin/node"      # the scoped Node that the stages run their helpers with
  printf '#!/bin/sh\necho "systemctl $*" >> "${STUB_LOG:?}"\ncase "$*" in *is-active*) exit 3 ;; esac\nexit 0\n' > "$SB/systemctl"
  printf '#!/bin/sh\necho "loginctl $*" >> "${STUB_LOG:?}"\nexit 0\n' > "$SB/loginctl"
  chmod 755 "$SB/systemctl" "$SB/loginctl"; : > "$W/stub.log"
  if bl_stage "$BL" fetch; then
    if [ -f "$BL/plugins/pi-omnigent-plugin/package.json" ] && [ -f "$BL/plugins/pi-paseo-plugin/package.json" ] \
       && [ -f "$BL/plugins/pi-omnigent-plugin/integrations/pi-web/combined.adapter.patch" ]; then
      ok "fetch: both plugin packages are in place, verified against their sha256 (the stage exits 0)"
    else no "fetch over a root with a blank puts the plugins in place" "$(ls "$BL/plugins" 2>&1 | tr '\n' ' ')"; fi
  else no "fetch over a root with a blank exits 0" "$(brief)"; fi
  grep -q 'WARN.*the install location has a blank' "$W/blank.log" && ok "...with a warning that the install location has a blank" || no "fetch warns about the blank" "$(head -3 "$W/blank.log" | cut -c1-200)"
  if bl_stage "$BL" wire; then
    if [ -x "$BL/bin/pi-agent-env.sh" ] && [ -x "$BL/bin/pi-omnigent" ] && [ -x "$BL/bin/pi-web-start.sh" ] && [ -x "$BL/bin/pi-agent-resume.py" ]; then
      ok "wire: the scripts are in place and the stage exits 0 (the root check ended it with exit 1 on every root with a blank in the first candidate of 0.2.19)"
    else no "wire over a root with a blank puts its scripts in place" "$(ls "$BL/bin" 2>&1 | head -5 | tr '\n' ' ')"; fi
  else no "wire over a root with a blank exits 0" "$(brief)"; fi
  env -i HOME="$BH" PATH=/usr/bin:/bin PI_AGENT_HOME="$BL" /bin/bash -c '. "$PI_AGENT_HOME/bin/pi-agent-env.sh"; [ "$PI_AGENT_HOME" = "$1" ] && [ -z "${PI_OMNIGENT_UV_CONSTRAINTS-}" ]' _ "$BL" \
    && ok "...and pi-agent-env.sh over it sources, and has no constraints file to hand to uv (the stage omnigent never ran)" || no "pi-agent-env.sh over a root with a blank" ""
  if bl_stage "$BL" service; then ok "service: exits 0 over the same root"; else no "service over a root with a blank exits 0" "$(brief)"; fi
  UNITS="$BH/.config/systemd/user"
  want_env="Environment=\"PI_AGENT_HOME=$BL\""
  if grep -q -x "$want_env" "$UNITS/pi-web.service" && grep -q -x "$want_env" "$UNITS/woow-native-connection.service" \
     && grep -q -x "ExecStart=\"$BL/bin/pi-web-start.sh\" --no-omnigent-patches" "$UNITS/pi-web.service" \
     && grep -q -x "ExecStartPre=-\"$BL/bin/pi-web-start.sh\" --omnigent-patches" "$UNITS/pi-web.service" \
     && grep -q -x "ExecStart=/usr/bin/python3 \"$BL/bin/pi-agent-resume.py\"" "$UNITS/woow-native-connection.service"; then
    ok "...and its unit files hold the root in quotes, which systemd needs: it splits ExecStart= and Environment= at blanks (ExecStartPre= too, after its \"-\")"
  else no "the unit files quote the root" "$(grep -h -E '^(Environment|ExecStart|ExecStartPre)=' "$UNITS"/*.service 2>&1 | tr '\n' '|')"; fi
  # The patch step before the host (0.2.20): systemd counts the Type=simple pi-web.service as started once ExecStart= is
  # forked, which is after ExecStartPre= has ended, and starts the connection service, which starts the host, after it.
  if grep -q -x 'Type=simple' "$UNITS/pi-web.service" && grep -q -x 'TimeoutStartSec=180' "$UNITS/pi-web.service" \
     && [ "$(grep -c -E '^ExecStartPre=' "$UNITS/pi-web.service")" = 1 ] \
     && [ "$(grep -n -E '^ExecStartPre=' "$UNITS/pi-web.service" | cut -d: -f1)" -lt "$(grep -n -E '^ExecStart=' "$UNITS/pi-web.service" | cut -d: -f1)" ] \
     && grep -q -x 'After=pi-web.service omnigent-server.service' "$UNITS/woow-native-connection.service" \
     && grep -q -x 'PartOf=pi-web.service' "$UNITS/woow-native-connection.service" \
     && ! grep -q -E '^ExecStartPre=' "$UNITS/woow-native-connection.service"; then
    ok "...and pi-web.service runs the patch step as its one ExecStartPre= (with 180 s to start) and the rest as ExecStart=, and the connection service, ordered after pi-web.service, waits for both"
  else no "the patch step before the host" "$(grep -h -E '^(Type|TimeoutStartSec|ExecStartPre|ExecStart|After|PartOf)=' "$UNITS"/*.service 2>&1 | tr '\n' '|')"; fi
  grep -q 'systemctl --user enable --now pi-web.service' "$W/stub.log" && ok "...and the service is enabled and started as it is over any root" || no "the service is enabled and started" "$(tr '\n' '|' < "$W/stub.log")"
  if command -v systemd-analyze > /dev/null 2>&1; then
    vcheck() { env -i HOME="$BH" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$W" systemd-analyze --user verify "$@" 2>&1; }
    complaint='Invalid environment assignment|is not executable|Neither a valid executable name|Failed to parse|is not absolute'
    mkdir -p "$W/unquoted"
    for unit in pi-web woow-native-connection; do   # the same files, as they were written before this change: no quotes
      sed -e 's/^Environment="\(.*\)"$/Environment=\1/' -e 's/^ExecStart="\(.*\)" --no-omnigent-patches$/ExecStart=\1 --no-omnigent-patches/' -e 's#^\(ExecStart=/usr/bin/python3 \)"\(.*\)"$#\1\2#' \
          -e 's/^ExecStartPre=-"\(.*\)" --omnigent-patches$/ExecStartPre=-\1 --omnigent-patches/' "$UNITS/$unit.service" > "$W/unquoted/$unit.service"
    done
    # (read into variables, not piped to grep -q: with pipefail an early exit of grep ends systemd-analyze with SIGPIPE)
    out_unquoted="$(vcheck "$W/unquoted/pi-web.service" "$W/unquoted/woow-native-connection.service")"
    out_quoted="$(vcheck "$UNITS/pi-web.service" "$UNITS/woow-native-connection.service")"
    # Only a line that names one of these two unit files counts. `systemd-analyze --user verify` loads the system's own user
    # units too, and when the runtime directory above has a long path (a socket's path may not be longer than 108 bytes),
    # units such as gnome-keyring-daemon.socket print "Failed to parse address value ..., ignoring: File name too long",
    # which says nothing about these files: a run under a long TMPDIR failed here on those lines alone.
    ours() { grep -E 'pi-web\.service|woow-native-connection\.service' <<< "$1" | grep -E "$complaint"; }
    if [ -n "$(ours "$out_unquoted")" ]; then
      if [ -n "$(ours "$out_quoted")" ]; then no "systemd-analyze reads the quoted unit files with no complaint about a path" "$(ours "$out_quoted" | head -3 | tr '\n' '|')"
      else ok "...and systemd-analyze reads them with no complaint about a path (the same files without the quotes it does complain about: the control)"; fi
    else skip "systemd-analyze reads the unit files of a root with a blank (here it does not complain about the unquoted ones either, so it proves nothing)"; fi
  else skip "systemd-analyze reads the unit files of a root with a blank (no systemd-analyze here)"; fi
  # the control: over a root without a blank the unit files are what they always were
  if env -i HOME="$W/plain-home" USER=blanktest LOGNAME=blanktest PATH="$SB:/usr/bin:/bin:/usr/sbin:/sbin" STUB_LOG="$W/stub.log" PI_AGENT_HOME="$W/plain-root" PI_AGENT_MIN_FREE_MB=0 \
       /bin/bash "$HERE/install.sh" service > "$W/blank.log" 2>&1 \
     && grep -q -x "Environment=PI_AGENT_HOME=$W/plain-root" "$W/plain-home/.config/systemd/user/pi-web.service" \
     && grep -q -x "ExecStart=$W/plain-root/bin/pi-web-start.sh --no-omnigent-patches" "$W/plain-home/.config/systemd/user/pi-web.service" \
     && grep -q -x "ExecStartPre=-$W/plain-root/bin/pi-web-start.sh --omnigent-patches" "$W/plain-home/.config/systemd/user/pi-web.service" \
     && grep -q -x "ExecStart=/usr/bin/python3 $W/plain-root/bin/pi-agent-resume.py" "$W/plain-home/.config/systemd/user/woow-native-connection.service" \
     && ! grep -q 'the install location has a blank' "$W/blank.log"; then
    ok "the control: over a root without a blank the unit files have no quotes, as in every release before, and there is no warning"
  else no "the control: the unit files over a root without a blank" "$(grep -h -E '^(Environment|ExecStart|ExecStartPre)=' "$W/plain-home/.config/systemd/user/"*.service 2>&1 | tr '\n' '|') $(brief)"; fi
  # A start script of an older kit (it ignores --omnigent-patches) under the unit of this installer would run all of Pi
  # Web as ExecStartPre=: the stage service refuses that pair before it writes anything.
  mkdir -p "$W/old-root/bin" "$W/old-home"
  printf '#!/bin/bash\necho "the start script of an older kit"\n' > "$W/old-root/bin/pi-web-start.sh"; chmod 755 "$W/old-root/bin/pi-web-start.sh"
  : > "$W/stub-old.log"
  if env -i HOME="$W/old-home" USER=blanktest LOGNAME=blanktest PATH="$SB:/usr/bin:/bin:/usr/sbin:/sbin" STUB_LOG="$W/stub-old.log" PI_AGENT_HOME="$W/old-root" PI_AGENT_MIN_FREE_MB=0 \
       /bin/bash "$HERE/install.sh" service > "$W/old.log" 2>&1; then
    no "service over an older start script is refused" "it exited 0: $(tail -3 "$W/old.log" | tr '\n' '|')"
  elif grep -q 'is the start script of an older kit (it has no --omnigent-patches)' "$W/old.log" && grep -q 'run ./install.sh wire service' "$W/old.log" \
       && [ ! -e "$W/old-home/.config/systemd/user/pi-web.service" ] && ! grep -q 'enable' "$W/stub-old.log"; then
    ok "service over an install whose start script is older (no --omnigent-patches) refuses, says to run wire service, and writes or enables no unit"
  else no "the refusal of an older start script" "$(tail -3 "$W/old.log" | tr '\n' '|') units: $(ls "$W/old-home/.config/systemd/user" 2>&1) stub: $(tr '\n' '|' < "$W/stub-old.log")"; fi
  # ...and the script of this kit passes the same check (the control): the root with a blank above has it, and got its units
  grep -q -e '--no-omnigent-patches)' "$BL/bin/pi-web-start.sh" && [ -f "$UNITS/pi-web.service" ] \
    && ok "...the control: the start script of this kit has the argument, and service over it wrote the units (above)" || no "the control of the start-script check" "$(ls "$BL/bin" 2>&1 | head -3)"
fi

echo
printf 'omnigent fresh install: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
