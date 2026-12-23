#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# The stage leaves its release directories without write permission; give it back before deleting them.
T="$(mktemp -d)"; trap 'chmod -R u+w "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
# Whatever way the stage ends, its own temporary files (430 MB with the real agy) are gone: there is nothing but what
# it is meant to install.
no_leftovers() {
  local left
  left="$( (find -H "$1/tmp" -mindepth 1 -maxdepth 1
    find "$1/bin" -mindepth 1 -maxdepth 1 ! -name agy ! -name pi-agent-agy-session.mjs
    find "$1/clis/antigravity" -mindepth 1 -maxdepth 1 ! -name 'v[0-9]*' ! -name current ! -name verified \
      ! -name agy.sha256 ! -name pi-agent-agy-session.mjs.sha256 ! -name archive.sha512) 2>/dev/null || true)"
  [ -z "$left" ] || fail "left behind: $left"
}
export HOME="$T/home" PI_AGENT_HOME="$T/install" PI_AGENT_ASSET_CACHE="$T/cache"
# Only the Node in use and the system's own tools: an agy on the PATH of whoever runs this would change the choices below.
PATH="$(dirname "$(command -v node)"):/usr/bin:/bin"; export PATH
if command -v agy >/dev/null; then fail "an agy next to node or in /usr/bin makes these cases meaningless"; fi
mkdir -p "$HOME" "$T/cache" "$T/fixture" "$PI_AGENT_HOME/node/bin"
ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
# The stand-in follows what agy 1.5.25 was measured to do: at launch it replaces its own file when it can write
# the directory, unless AGY_CLI_DISABLE_AUTO_UPDATE is exactly `true`; `update` does not look at that variable.
cat > "$T/fixture/antigravity" <<'BIN'
#!/bin/sh
dir="$(dirname "$0")"
printf '%s\n' 'fake-agy' "$HOME" "updates-off=${AGY_CLI_DISABLE_AUTO_UPDATE-unset}" "$@"
if [ "${1-}" = update ] || [ "${AGY_CLI_DISABLE_AUTO_UPDATE-}" != true ]; then
  if [ -w "$dir" ]; then mv "$0" "$0.old" && printf '#!/bin/sh\necho newer-agy\n' > "$0" && chmod 755 "$0"
  elif [ "${1-}" = update ]; then echo "directory is not fully accessible" >&2; exit 1; fi
fi
BIN
chmod +x "$T/fixture/antigravity"
tar -czf "$T/cache/cli_linux_x64.tar.gz" -C "$T/fixture" antigravity
cp "$T/cache/cli_linux_x64.tar.gz" "$T/cache/cli_mac_x64.tar.gz"
sha="$(shasum -a 512 "$T/cache/cli_linux_x64.tar.gz" | awk '{print $1}')"
# Run the actual stage against a pinned, offline fixture.
(cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "$sha")
first="$(readlink "$PI_AGENT_HOME/clis/antigravity/current")"
out="$("$PI_AGENT_HOME/bin/agy" --help)"
[[ "$out" == *fake-agy* && "$out" == *"$HOME"* && "$out" == *--help* ]]
# The pin survives agy's own updater. Root ignores directory permissions, so the cases that depend on them
# run only as an ordinary user, which is how the installer is meant to be run.
release="$PI_AGENT_HOME/clis/antigravity/$first"
stage_again() { (cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "$sha"); }
unchanged() { [ "$(shasum -a 256 "$release/agy" | awk '{print $1}')" = "$(cat "$release/sha256")" ] && [ ! -e "$release/agy.old" ]; }
[ "$(mode_of "$release")" = 555 ]
[[ "$out" == *updates-off=true* ]]
out="$(AGY_CLI_DISABLE_AUTO_UPDATE=1 "$PI_AGENT_HOME/bin/agy" --help)"; [[ "$out" == *updates-off=true* ]]
if [ "$(id -u)" != 0 ]; then
  # Read-only directory alone: neither a direct launch nor an explicit update replaces the file.
  env -u AGY_CLI_DISABLE_AUTO_UPDATE "$release/agy" --version >/dev/null; unchanged
  if "$PI_AGENT_HOME/bin/agy" update >/dev/null 2>&1; then echo 'agy update replaced the pinned binary' >&2; exit 1; fi
  unchanged
  # A directory left writable (earlier installer): the wrapper's variable alone stops the launch-time update.
  chmod 755 "$release"; "$PI_AGENT_HOME/bin/agy" --version >/dev/null; unchanged
  # Installing again closes that directory and keeps the same release.
  stage_again >/dev/null; [ "$(mode_of "$release")" = 555 ]
  [ "$(readlink "$PI_AGENT_HOME/clis/antigravity/current")" = "$first" ]
  # Control: with neither protection the stand-in does replace itself, and the wrapper refuses the result.
  cp -R "$release" "$T/control"; chmod 755 "$T/control"
  env -u AGY_CLI_DISABLE_AUTO_UPDATE "$T/control/agy" --version >/dev/null
  [ -e "$T/control/agy.old" ] && [ "$("$T/control/agy")" = newer-agy ]
fi
# A failed checksum during reinstall leaves the old pointer and launch intact.
printf corrupted > "$T/cache/cli_linux_x64.tar.gz"
# Without its receipt, or with another pin, the stage fetches the archive again; with it, an intact release is reused.
receipt="$PI_AGENT_HOME/clis/antigravity/archive.sha512"
[ "$(cat "$receipt")" = "$sha $first" ]
stage_again >/dev/null || fail 'an intact release was fetched again'
if (cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "${sha//[0-9a-f]/0}" 2>"$T/log"); then fail 'a release of another pin was reused'; fi
grep -q 'SHA-512 mismatch' "$T/log"
mv "$receipt" "$T/receipt"
if stage_again 2>"$T/log"; then fail 'bad digest accepted'; fi
grep -q 'SHA-512 mismatch' "$T/log"
no_leftovers "$PI_AGENT_HOME"
[ "$(readlink "$PI_AGENT_HOME/clis/antigravity/current")" = "$first" ]
"$PI_AGENT_HOME/bin/agy" --version >/dev/null
mv "$T/receipt" "$receipt"
# Reusing the release still brings the wrapper up to date. An older managed wrapper is replaced, and so is one whose
# receipt was not written yet because the last run was interrupted right there.
printf '#!/bin/sh\necho older wrapper\n' > "$PI_AGENT_HOME/bin/agy"
shasum -a 256 "$PI_AGENT_HOME/bin/agy" | awk '{print $1}' > "$PI_AGENT_HOME/clis/antigravity/agy.sha256"
stage_again >/dev/null; cmp "$ROOT/rootfs/bin/agy" "$PI_AGENT_HOME/bin/agy"
echo 0000 > "$PI_AGENT_HOME/clis/antigravity/agy.sha256"
stage_again >/dev/null || fail 'an interrupted wrapper update blocks every later run'
printf '#!/bin/sh\necho edited by the user\n' > "$PI_AGENT_HOME/bin/agy"
if stage_again 2>"$T/log"; then fail 'user-modified wrapper replaced'; fi
grep -q 'user-modified' "$T/log"; grep -q 'edited by the user' "$PI_AGENT_HOME/bin/agy"
cp "$ROOT/rootfs/bin/agy" "$PI_AGENT_HOME/bin/agy"; stage_again >/dev/null
# Hash guard detects a changed binary before execution.
chmod u+w "$PI_AGENT_HOME/clis/antigravity/$first/agy"
printf 'bad\n' >> "$PI_AGENT_HOME/clis/antigravity/$first/agy"
if "$PI_AGENT_HOME/bin/agy" --version; then echo 'changed binary accepted' >&2; exit 1; fi
# A verified reinstall recovers from drift and retains the old copy.
cp "$T/cache/cli_mac_x64.tar.gz" "$T/cache/cli_linux_x64.tar.gz"
(cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "$sha")
[ "$(readlink "$PI_AGENT_HOME/clis/antigravity/current")" != "$first" ]
[ -f "$PI_AGENT_HOME/clis/antigravity/$first/agy" ]
# The repaired copy is reused from then on, not joined by another one at every run.
repaired="$(readlink "$PI_AGENT_HOME/clis/antigravity/current")"; stage_again >/dev/null
[ "$(readlink "$PI_AGENT_HOME/clis/antigravity/current")" = "$repaired" ]
[ "$(find "$PI_AGENT_HOME/clis/antigravity" -maxdepth 1 -type d -name 'v*' | wc -l | tr -d ' ')" = 2 ]
[ "$(mode_of "$PI_AGENT_HOME/clis/antigravity/$(readlink "$PI_AGENT_HOME/clis/antigravity/current")")" = 555 ]
"$PI_AGENT_HOME/bin/agy" --version >/dev/null
# Each `mv` of the stage fails once. Nothing staged stays behind, and what was in use is still in use.
export PI_AGENT_HOME="$T/steps"; mkdir -p "$PI_AGENT_HOME/node/bin"; ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
stage_with() { (cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; '"$1"'; stage_antigravity' _ "$sha" 2>"$T/log"); }
for at in 1 2; do
  if stage_with 'n=0; mv() { n=$((n + 1)); [ "$n" != '"$at"' ] || return 1; command mv "$@"; }'; then fail "a failed move went unnoticed: $at"; fi
  no_leftovers "$PI_AGENT_HOME"; [ ! -e "$PI_AGENT_HOME/bin/agy" ] || fail "switched on after a failed move: $at"
done
# A run that was killed outright cleans nothing up. The next one does, once that is more than a day or two ago:
# a younger directory may belong to a run that is still at work. tmp may be a link to another disk, and what an editor
# or the user left next to the wrapper is not the installer's. The stage's three names and the wrapper's one:
names="$(grep -oh '/\.pi-agent-agy\.[X$]*"' "$ROOT/install.sh" "$ROOT/rootfs/bin/agy" | tr -d '\n')"
[ "$names" = '/.pi-agent-agy.XXXXXXXX"/.pi-agent-agy.XXXXXXXX"/.pi-agent-agy.XXXXXXXX"/.pi-agent-agy.$$"' ] || fail "temporary names: $names"
mv "$PI_AGENT_HOME/tmp" "$T/larger-disk"; ln -s "$T/larger-disk" "$PI_AGENT_HOME/tmp"
killed=("$PI_AGENT_HOME/tmp/.pi-agent-agy.killed00" "$PI_AGENT_HOME/clis/antigravity/.pi-agent-agy.killed00" "$PI_AGENT_HOME/bin/.pi-agent-agy.killed00" "$PI_AGENT_HOME/clis/antigravity/.pi-agent-agy.4242")
theirs=("$PI_AGENT_HOME/bin/.agy.swp" "$PI_AGENT_HOME/bin/.agy.original" "$PI_AGENT_HOME/bin/.install.notes000" "$PI_AGENT_HOME/tmp/agy.notes000" "$PI_AGENT_HOME/tmp/not-ours")
mkdir -p "${killed[0]}" "${killed[1]}" "$PI_AGENT_HOME/tmp/.pi-agent-agy.atwork00"
touch "${killed[0]}/archive.tgz" "${killed[2]}" "${killed[3]}" "${theirs[@]}"; touch -t 202601010000 "${killed[@]}" "${theirs[@]}"
stage_with :; rmdir "$PI_AGENT_HOME/tmp/.pi-agent-agy.atwork00" || fail 'the staging of a run that is at work was deleted'
for item in "${theirs[@]}"; do [ -e "$item" ] || fail "something else was deleted: $item"; done
rm "${theirs[@]}"; no_leftovers "$PI_AGENT_HOME"
# Another run put the same release there first: this one uses it. A rename that fails for another reason says which.
export PI_AGENT_HOME="$T/race"; mkdir -p "$PI_AGENT_HOME/node/bin"; ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
stage_with 'PA_NODE() { case "$*" in *renameSync\(process.argv\[1\]*) cp -R "$3" "$4" ;; esac; "$PA_NODE_DIR/bin/node" "$@"; }' || { cat "$T/log" >&2; fail 'the slower of two runs failed'; }
no_leftovers "$PI_AGENT_HOME"; "$PI_AGENT_HOME/bin/agy" --version >/dev/null
[ "$(find "$PI_AGENT_HOME/clis/antigravity" -name agy | wc -l | tr -d ' ')" = 1 ] || fail 'one run ended up inside the other'
export PI_AGENT_HOME="$T/race2"; mkdir -p "$PI_AGENT_HOME/node/bin"; ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
if stage_with 'PA_NODE() { case "$*" in *renameSync\(process.argv\[1\]*) mkdir "$4"; echo other > "$4/agy" ;; esac; "$PA_NODE_DIR/bin/node" "$@"; }'; then fail 'a foreign release directory was accepted'; fi
grep -q 'ENOTEMPTY' "$T/log"; grep -q 'cannot put Antigravity in place' "$T/log"
[ "$(grep -vcF '[pi-agent]' "$T/log")" = 0 ] || { cat "$T/log" >&2; fail 'a stack trace instead of one line'; }
no_leftovers "$PI_AGENT_HOME"
# Refuse an unrelated command already present in Pi's bin.
export PI_AGENT_HOME="$T/conflict"
mkdir -p "$PI_AGENT_HOME/node/bin" "$PI_AGENT_HOME/bin"
ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
printf '#!/bin/sh\necho personal\n' > "$PI_AGENT_HOME/bin/agy"
chmod +x "$PI_AGENT_HOME/bin/agy"
cp "$T/cache/cli_mac_x64.tar.gz" "$T/cache/cli_linux_x64.tar.gz"
if (cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "$sha"); then echo 'user command overwritten' >&2; exit 1; fi
[ "$("$PI_AGENT_HOME/bin/agy")" = personal ]
[ ! -e "$PI_AGENT_HOME/clis/antigravity/current" ] && no_leftovers "$PI_AGENT_HOME"
# Simulate the macOS shasum-only branch (no coreutils hash programs).
export PI_AGENT_HOME="$T/mac"
mkdir -p "$PI_AGENT_HOME/node/bin"; ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
(cd "$ROOT" && bash -c 'source ./install.sh; OS=macos; ARCH=x64; PIN_AGY_MACOS_X64_SHA512="$1"; have() { [ "$1" != sha512sum ] && command -v "$1" >/dev/null 2>&1; }; stage_antigravity' _ "$sha")
"$PI_AGENT_HOME/bin/agy" --version >/dev/null
# The download: a stand-in curl that notes how it was called and serves the archive, breaks off, or is interrupted.
mkdir -p "$T/fakebin"
cat > "$T/fakebin/curl" <<'CURL'
#!/bin/bash
printf '%s\n' "$*" >> "$T/curl.log"
out=""; while [ $# -gt 0 ]; do if [ "$1" = -o ]; then out="$2"; shift; fi; shift; done
case "${FAKE_CURL:-}" in
  serve) cp "$T/cache/cli_mac_x64.tar.gz" "$out" ;;
  interrupt) printf 'partial' > "$out"; kill -INT 0; sleep 5 ;;
  *) printf 'partial' > "$out"; echo 'curl: (56) Recv failure: Connection reset by peer' >&2; exit 56 ;;
esac
CURL
chmod +x "$T/fakebin/curl"; export T
# main() with every stage replaced by its name, except the real antigravity stage.
default_install() {
  (cd "$ROOT" && env -u PI_AGENT_ASSET_CACHE NODE_STAGE= PATH="$T/fakebin:$PATH" "$@" \
    perl -e 'setpgrp(0, 0); $SIG{INT} = "DEFAULT"; exec @ARGV' \
    bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; run_stage() { if [ "$1" = antigravity ]; then stage_antigravity; elif [ "$1$NODE_STAGE" = node1 ]; then mkdir -p "$PA_NODE_DIR/bin"; ln -s "$(command -v node)" "$PA_NODE_DIR/bin/node"; fi; echo "$1"; }; main' _ "$sha" 2>"$T/log" | tr '\n' ' ')
}
new_home() { export PI_AGENT_HOME="$T/$1" PI_AGENT_ANTIGRAVITY="$2"; mkdir -p "$PI_AGENT_HOME/logs"; }
with_node() { mkdir -p "$PI_AGENT_HOME/node/bin"; ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"; }
base='preflight node fetch piweb clis shared paseo omnigent wire'
# Nobody asked for agy on a fresh install, so Google being out of reach costs agy and nothing else. The next run tries
# again, although the home is not a fresh one any more by then: the first run leaves a note. Its node stage makes Node.
new_home offline auto; : > "$T/curl.log"
[ "$(default_install NODE_STAGE=1)" = "$base service " ] || fail 'a failed optional download stopped the installation'
grep -q 'WARN.*Antigravity was not installed' "$T/log"; grep -q 'PI_AGENT_ANTIGRAVITY=skip' "$T/log"
grep -q 'cli_linux_x64.tar.gz in a directory and set PI_AGENT_ASSET_CACHE' "$T/log"
for flag in '--retry-all-errors' '--retry-max-time' '--connect-timeout' '--speed-time'; do grep -q -- "$flag" "$T/curl.log"; done
[ -e "$PI_AGENT_HOME/.antigravity-default-pending" ] && [ ! -e "$PI_AGENT_HOME/bin/agy" ] && no_leftovers "$PI_AGENT_HOME"
[ "$(default_install FAKE_CURL=serve)" = "$base antigravity service " ] || fail 'the next run did not try again'
[ ! -e "$PI_AGENT_HOME/.antigravity-default-pending" ]; "$PI_AGENT_HOME/bin/agy" --version >/dev/null; no_leftovers "$PI_AGENT_HOME"
# Removed the way docs/ANTIGRAVITY.md says, it stays away until somebody asks for it.
(cd "$PI_AGENT_HOME" && chmod -R u+w clis/antigravity && rm -rf clis/antigravity bin/agy bin/pi-agent-agy-session.mjs)
[ "$(default_install FAKE_CURL=serve)" = "$base service " ] || fail 'a default run brought a removed agy back'
[ "$(default_install FAKE_CURL=serve PI_AGENT_ANTIGRAVITY=install)" = "$base antigravity service " ] || fail 'a removed agy cannot be installed again'
"$PI_AGENT_HOME/bin/agy" --version >/dev/null
# Asked for by name, a failure is a failure.
new_home asked install; with_node
[ "$(default_install)" = "$base " ] || fail 'a requested Antigravity failed silently'
# Ctrl-C during the optional download ends the installer, it does not count as "no Antigravity, go on".
new_home interrupted auto; touch "$PI_AGENT_HOME/.antigravity-default-pending"; with_node
[ "$(default_install FAKE_CURL=interrupt)" = "$base " ] || fail 'the installer went on after an interruption'
no_leftovers "$PI_AGENT_HOME"
if [ "$(id -u)" != 0 ]; then
  # A step that fails in the middle of the optional stage ends that stage there: nothing half installed is switched on.
  new_home halfway auto; touch "$PI_AGENT_HOME/.antigravity-default-pending"; with_node
  mkdir -p "$PI_AGENT_HOME/bin"; chmod 555 "$PI_AGENT_HOME/bin"
  [ "$(default_install FAKE_CURL=serve)" = "$base service " ] || fail 'a failing step stopped the installation'
  [ ! -e "$PI_AGENT_HOME/clis/antigravity/current" ] || fail 'a half-finished stage was switched on'
  chmod 755 "$PI_AGENT_HOME/bin"; no_leftovers "$PI_AGENT_HOME"
fi
# Which stages a default run selects, in order, without running any.
selector() { (cd "$ROOT" && env "$@" bash -c 'source ./install.sh; run_stage() { echo "$1"; }; main' 2>"$T/log" | tr '\n' ' '); }
with="$base antigravity service "; without="$base service "
export PI_AGENT_HOME="$T/new" PI_AGENT_ANTIGRAVITY=auto
[ "$(selector)" = "$with" ] || fail 'fresh install without agy'
mkdir -p "$T/new/logs"; touch "$T/new/.macos-setup.lock" "$T/new/.macos-pkg-incomplete"
[ "$(selector)" = "$with" ] || fail 'the macOS launcher files count as an existing install'
mkdir -p "$T/new/data"
[ "$(selector)" = "$without" ] || fail 'upgrade auto-enabled agy'
grep -q 'PI_AGENT_ANTIGRAVITY=install to opt in' "$T/log"
# An interrupted fresh install keeps its choice; skip cancels it for good.
touch "$T/new/.antigravity-default-pending"
[ "$(selector)" = "$with" ] || fail 'a pending choice was dropped'
[ ! -e "$T/new/.antigravity-default-pending" ] || fail 'the marker outlived a successful run'
touch "$T/new/.antigravity-default-pending"
[ "$(selector PI_AGENT_ANTIGRAVITY=skip)" = "$without" ] || fail 'skip ignored'
[ "$(selector)" = "$without" ] || fail 'skip did not cancel the pending choice'
# A managed copy is never touched by a default run, and the log says how to update it.
mkdir -p "$T/new/clis/antigravity"; ln -s v1 "$T/new/clis/antigravity/current"
[ "$(selector)" = "$without" ] || fail 'a default run updated the managed agy'
grep -q 'install.sh antigravity updates it' "$T/log"
# An agy of the user's, on PATH or where Google's own installer puts it, keeps priority.
export PI_AGENT_HOME="$T/new2"
mkdir -p "$T/ownbin" "$HOME/.local/bin"; printf '#!/bin/sh\nexit 0\n' > "$T/ownbin/agy"; chmod +x "$T/ownbin/agy"
[ "$(selector PATH="$T/ownbin:$PATH")" = "$without" ] || fail 'an agy on PATH was shadowed'
cp "$T/ownbin/agy" "$HOME/.local/bin/agy"
[ "$(selector)" = "$without" ] || fail 'existing user agy shadowed'
original="$(shasum -a 256 "$HOME/.local/bin/agy")"
[ "$(selector PI_AGENT_ANTIGRAVITY=install)" = "$with" ] || fail 'an explicit choice was ignored'
[ "$(shasum -a 256 "$HOME/.local/bin/agy")" = "$original" ]
[ "$(selector PI_AGENT_ANTIGRAVITY=skip)" = "$without" ] || fail 'skip ignored on a fresh install'
if selector PI_AGENT_ANTIGRAVITY=maybe >/dev/null && ! grep -q 'must be auto, install, or skip' "$T/log"; then fail 'an unknown choice was accepted'; fi
# The shared stage of a default (Antigravity) install puts the Runtime's dependencies into the installation's own npm
# cache, as the official channel does (lib/shared-runtime.mjs): never the user's ~/.npm, and not an npm_config_cache
# that the caller's environment names (0.2.22 used whatever npm would). npm itself is a stand-in that notes its cache.
export PI_AGENT_HOME="$T/shared-npm"
sdk="$PI_AGENT_HOME/piweb/lib/node_modules/@agegr/pi-web/node_modules/@earendil-works/pi-coding-agent"
mkdir -p "$PI_AGENT_HOME/node/bin" "$sdk"; echo '{"name":"@earendil-works/pi-coding-agent"}' > "$sdk/package.json"
ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
(cd "$ROOT" && env -u PI_AGENT_SHARED_CHANNEL NPM_SEEN="$T/npm-seen" npm_config_cache="$HOME/.npm" NPM_CONFIG_CACHE="$HOME/.npm" \
  bash -c 'source ./install.sh
    PA_NPM() { env | LC_ALL=C grep -i "^npm_config_cache=" | LC_ALL=C sort > "$NPM_SEEN"; [ "$1 $2" != "ci --prefix" ] || mkdir -p "$3/node_modules"; }
    stage_shared') > "$T/log" 2>&1 || { cat "$T/log" >&2; fail 'the shared stage of a default install failed'; }
[ "$(cat "$T/npm-seen")" = "npm_config_cache=$PI_AGENT_HOME/tmp/npm-cache" ] \
  || fail "the shared stage ran npm with the cache: $(tr '\n' ' ' < "$T/npm-seen")"
[ -d "$PI_AGENT_HOME/tmp/npm-cache" ] && [ ! -e "$HOME/.npm" ] || fail 'the npm cache is not the installation'"'"'s own'
. "$ROOT/lib/pins.sh"
[ "$(node -p 'require(process.argv[1]).version' "$PI_AGENT_HOME/shared-runtime/package.json")" = "$PIN_SHARED_RUNTIME_VERSION" ] \
  || fail 'the bundled Runtime was not installed'
# A prepared cache is named with PI_AGENT_NPM_CACHE, as for the official channel; a relative one is refused.
rm -rf "$PI_AGENT_HOME/shared-runtime"
(cd "$ROOT" && env -u PI_AGENT_SHARED_CHANNEL NPM_SEEN="$T/npm-seen" npm_config_cache="$HOME/.npm" PI_AGENT_NPM_CACHE="$T/prepared-cache" \
  bash -c 'source ./install.sh
    PA_NPM() { env | LC_ALL=C grep -i "^npm_config_cache=" | LC_ALL=C sort > "$NPM_SEEN"; [ "$1 $2" != "ci --prefix" ] || mkdir -p "$3/node_modules"; }
    stage_shared') > "$T/log" 2>&1 || { cat "$T/log" >&2; fail 'the shared stage with a prepared npm cache failed'; }
[ "$(cat "$T/npm-seen")" = "npm_config_cache=$T/prepared-cache" ] \
  || fail "with PI_AGENT_NPM_CACHE the shared stage ran npm with the cache: $(tr '\n' ' ' < "$T/npm-seen")"
rm -rf "$PI_AGENT_HOME/shared-runtime"
if (cd "$ROOT" && env -u PI_AGENT_SHARED_CHANNEL PI_AGENT_NPM_CACHE=relative-cache \
  bash -c 'source ./install.sh; PA_NPM() { mkdir -p "$3/node_modules"; }; stage_shared') > "$T/log" 2>&1 \
  || ! grep -q 'PI_AGENT_NPM_CACHE must be an absolute path' "$T/log"; then fail 'a relative PI_AGENT_NPM_CACHE was accepted'; fi
printf 'antigravity installer tests passed\n'
