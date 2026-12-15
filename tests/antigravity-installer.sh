#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# The stage leaves its release directories without write permission; give it back before deleting them.
T="$(mktemp -d)"; trap 'chmod -R u+w "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
export HOME="$T/home" PI_AGENT_HOME="$T/install" PI_AGENT_ASSET_CACHE="$T/cache"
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
if (cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "$sha"); then echo 'bad digest accepted' >&2; exit 1; fi
[ "$(readlink "$PI_AGENT_HOME/clis/antigravity/current")" = "$first" ]
"$PI_AGENT_HOME/bin/agy" --version >/dev/null
# Hash guard detects a changed binary before execution.
chmod u+w "$PI_AGENT_HOME/clis/antigravity/$first/agy"
printf 'bad\n' >> "$PI_AGENT_HOME/clis/antigravity/$first/agy"
if "$PI_AGENT_HOME/bin/agy" --version; then echo 'changed binary accepted' >&2; exit 1; fi
# A verified reinstall recovers from drift and retains the old copy.
cp "$T/cache/cli_mac_x64.tar.gz" "$T/cache/cli_linux_x64.tar.gz"
(cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "$sha")
[ "$(readlink "$PI_AGENT_HOME/clis/antigravity/current")" != "$first" ]
[ -f "$PI_AGENT_HOME/clis/antigravity/$first/agy" ]
[ "$(mode_of "$PI_AGENT_HOME/clis/antigravity/$(readlink "$PI_AGENT_HOME/clis/antigravity/current")")" = 555 ]
"$PI_AGENT_HOME/bin/agy" --version >/dev/null
# Refuse an unrelated command already present in Pi's bin.
export PI_AGENT_HOME="$T/conflict"
mkdir -p "$PI_AGENT_HOME/node/bin" "$PI_AGENT_HOME/bin"
ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
printf '#!/bin/sh\necho personal\n' > "$PI_AGENT_HOME/bin/agy"
chmod +x "$PI_AGENT_HOME/bin/agy"
cp "$T/cache/cli_mac_x64.tar.gz" "$T/cache/cli_linux_x64.tar.gz"
if (cd "$ROOT" && bash -c 'source ./install.sh; OS=linux; ARCH=x64; PIN_AGY_LINUX_X64_SHA512="$1"; stage_antigravity' _ "$sha"); then echo 'user command overwritten' >&2; exit 1; fi
[ "$("$PI_AGENT_HOME/bin/agy")" = personal ]
# Simulate the macOS shasum-only branch (no coreutils hash programs).
export PI_AGENT_HOME="$T/mac"
mkdir -p "$PI_AGENT_HOME/node/bin"; ln -s "$(command -v node)" "$PI_AGENT_HOME/node/bin/node"
(cd "$ROOT" && bash -c 'source ./install.sh; OS=macos; ARCH=x64; PIN_AGY_MACOS_X64_SHA512="$1"; have() { [ "$1" != sha512sum ] && command -v "$1" >/dev/null 2>&1; }; stage_antigravity' _ "$sha")
"$PI_AGENT_HOME/bin/agy" --version >/dev/null
# Exercise the real default-stage selector without running any stage.
selector() { (cd "$ROOT" && bash -c 'source ./install.sh; run_stage() { printf "%s\n" "$1"; }; main' 2>/dev/null); }
export PI_AGENT_HOME="$T/new" PI_AGENT_ANTIGRAVITY=auto
selector | grep -x antigravity >/dev/null
mkdir -p "$T/new/logs"
touch "$T/new/.macos-setup.lock" "$T/new/.macos-pkg-incomplete"
selector | grep -x antigravity >/dev/null
mkdir -p "$T/new/data"
if selector | grep -x antigravity >/dev/null; then echo 'upgrade auto-enabled agy' >&2; exit 1; fi
export PI_AGENT_HOME="$T/new2"
mkdir -p "$HOME/.local/bin"; printf '#!/bin/sh\nexit 0\n' > "$HOME/.local/bin/agy"; chmod +x "$HOME/.local/bin/agy"
if selector | grep -x antigravity >/dev/null; then echo 'existing user agy shadowed' >&2; exit 1; fi
original="$(shasum -a 256 "$HOME/.local/bin/agy")"
export PI_AGENT_ANTIGRAVITY=install
selector | grep -x antigravity >/dev/null
[ "$(shasum -a 256 "$HOME/.local/bin/agy")" = "$original" ]
export PI_AGENT_ANTIGRAVITY=skip
if selector | grep -x antigravity >/dev/null; then echo 'skip ignored' >&2; exit 1; fi
printf 'antigravity installer tests passed\n'
