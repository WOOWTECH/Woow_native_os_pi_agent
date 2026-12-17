#!/bin/bash
# The environment that the real-library layers of the patch suites read, built the way the installer builds it.
#
# Why this exists. Several suites have a layer that runs against the REAL Omnigent 0.23.0 package, the real psutil and
# httpx, or the pinned uv, next to the layers that run against the committed fixtures: model-switch I, rpc-port D and E,
# instructions D and E, onboarding E, host-name K, installer-rerun and intel-mac D, and the layers F and G of
# test_omnigent_model_options_patch.py. CI used to install none of it, so each of those layers printed SKIP and the suite
# still exited 0: a change that works on the fixtures but breaks the patched module inside the real package passed.
# This script builds what they read, from the same pins the installer uses:
#
#   1. uv $PIN_UV_VERSION, by the installer's own ensure_uv: the release archive of GitHub, its sha256 taken from lib/pins.sh
#      and checked before anything is unpacked (PIN_UV_SHA256_<target>);
#   2. CPython $PIN_PYTHON_VERSION, installed by that uv;
#   3. a venv at <DIR>/pi-agent/data/omnigent-plugin/uv/tools/omnigent, where the plugin keeps its own Omnigent and where the
#      suites look for "the installed omnigent", filled by `uv pip sync --require-hashes vendor/omnigent-requirements.lock`:
#      omnigent==0.23.0 with every dependency at the hash-locked release (psutil, httpx and PyYAML among them);
#   4. a check that the venv really is that: omnigent's version, and psutil, httpx and yaml import.
#
#   tests/ci-real-environment.sh [DIRECTORY]
#
# DIRECTORY must not exist yet, or be empty (default: a new directory under ${RUNNER_TEMP:-${TMPDIR:-/tmp}}). Nothing outside it
# is touched: uv's cache and its Pythons live below it too, HOME is a directory below it, and PI_AGENT_HOME and the other
# PI_AGENT_* variables of the caller are not read. Needs network access to github.com and pypi.org, about 1 GB of disk and
# a minute or two. Progress goes to stderr.
#
# Output, on stdout: the variables that the suites read, as `export NAME=VALUE` lines that `eval` takes; and, when
# GITHUB_ENV is set (GitHub Actions), the same as NAME=VALUE lines appended to that file, for the later steps of the job:
#
#   eval "$(tests/ci-real-environment.sh /tmp/real-env)"
#   PA_TEST_REQUIRE_REAL=1 bash tests/omnigent-agy-rpc-port-patch.sh
#
#   PA_TEST_INSTALL_HOME   <DIR>/pi-agent: the install that the "installed omnigent" layers read (bin/uv, the venv above)
#   PA_TEST_OMNIGENT_PYTHON, PA_TEST_REAL_PYTHON, PA_TEST_PYTHON, PI_TEST_OMNIGENT_PYTHON, OMNIGENT_023_PYTHON
#                          the python of the venv (it has omnigent 0.23.0, psutil, httpx and PyYAML)
#   PA_TEST_OMNIGENT_SP, OMNIGENT_023_SITE_PACKAGES
#                          the site-packages of the venv
#   PA_TEST_UV, PI_TEST_UV the pinned uv
#
# Not set here: PA_TEST_REQUIRE_REAL (the workflow sets it: with it a layer that cannot run FAILS instead of printing SKIP) and
# W0219_PI_NODE / W0219_PI_CLI_JS (layer G of test_omnigent_model_options_patch.py wants the real Pi CLI: the workflow takes it
# from the Pi Web tree that an earlier step has built, see --pi-sdk below).
#
#   tests/ci-real-environment.sh --pi-sdk TREE
#
# Prints, in the same two ways, W0219_PI_NODE (node on PATH) and W0219_PI_CLI_JS (the file that bin.pi names in the package.json of
# @earendil-works/pi-coding-agent under TREE/node_modules), and builds nothing. Fails when TREE has no such package.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
say() { printf 'ci-real-environment: %s\n' "$*" >&2; }
die() { printf 'ci-real-environment: %s\n' "$*" >&2; exit 1; }

emit() {   # emit NAME VALUE: to stdout for eval, and to $GITHUB_ENV when there is one
  printf 'export %s=%q\n' "$1" "$2"
  if [ -n "${GITHUB_ENV:-}" ]; then printf '%s=%s\n' "$1" "$2" >> "$GITHUB_ENV"; fi
}

if [ "${1:-}" = --pi-sdk ]; then
  tree="${2:-}"; [ -n "$tree" ] || die "--pi-sdk needs the Pi Web tree"
  node="$(command -v node || true)"; [ -n "$node" ] || die "no node on PATH"
  package="$tree/node_modules/@earendil-works/pi-coding-agent"
  [ -f "$package/package.json" ] || die "no @earendil-works/pi-coding-agent below $tree/node_modules"
  cli="$("$node" -e 'const p = require(require("path").resolve(process.argv[1], "package.json")); const bin = typeof p.bin === "string" ? p.bin : p.bin && p.bin.pi; if (!bin) process.exit(1); console.log(require("path").resolve(process.argv[1], bin))' "$package")" \
    || die "the package.json of $package names no bin.pi"
  [ -f "$cli" ] || die "$cli (bin.pi of $package) is not a file"
  emit W0219_PI_NODE "$node"
  emit W0219_PI_CLI_JS "$cli"
  exit 0
fi

# ---- the pins, and a directory that is ours ------------------------------------------------------------------------------
# shellcheck source=../lib/pins.sh
. "$REPO/lib/pins.sh"
LOCK="$REPO/vendor/omnigent-requirements.lock"
[ -f "$LOCK" ] || die "no $LOCK"

DIR="${1:-}"
if [ -z "$DIR" ]; then
  DIR="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/pi-agent-real-env.XXXXXX")" || die "cannot create a directory"
elif [ -e "$DIR" ]; then
  [ -d "$DIR" ] && [ -z "$(ls -A "$DIR")" ] || die "$DIR exists and is not an empty directory; give a new one"
else
  mkdir -p "$DIR" || die "cannot create $DIR"
fi
DIR="$(cd "$DIR" && pwd -P)"
PI="$DIR/pi-agent"
TOOL="$PI/data/omnigent-plugin/uv/tools/omnigent"
mkdir -p "$DIR/home"

# ---- 1. the pinned uv, by the installer's own function ----------------------------------------------------------------------
say "uv $PIN_UV_VERSION: ensure_uv of install.sh, sha256 from lib/pins.sh"
(
  # nothing of the caller's install may reach it: PI_AGENT_HOME is this directory's, HOME too
  unset PI_AGENT_DATA_DIR PI_AGENT_SESSION_HOME PI_OMNIGENT_UV_CONSTRAINTS PI_AGENT_ASSET_CACHE UV_CACHE_DIR UV_PYTHON_INSTALL_DIR
  export PI_AGENT_HOME="$PI" HOME="$DIR/home"
  # shellcheck source=../install.sh
  . "$REPO/install.sh"
  mkdirs
  ensure_uv
) >&2 || die "could not install uv $PIN_UV_VERSION"
UV="$PI/bin/uv"
[ "$("$UV" --version | awk '{print $2}')" = "$PIN_UV_VERSION" ] || die "$UV does not report $PIN_UV_VERSION"

# ---- 2 and 3. CPython, and the hash-locked venv ------------------------------------------------------------------------------
# uv answers to its own variables and to XDG ones; none of the caller's may steer it away from this directory.
for name in $(compgen -e | grep -E '^(UV_|XDG_)' || true); do unset "$name"; done
unset PI_AGENT_HOME PI_AGENT_DATA_DIR VIRTUAL_ENV
export UV_CACHE_DIR="$DIR/uv-cache" UV_PYTHON_INSTALL_DIR="$DIR/python" HOME="$DIR/home"
say "CPython $PIN_PYTHON_VERSION"
"$UV" python install --no-bin "$PIN_PYTHON_VERSION" >&2 || die "uv could not install CPython $PIN_PYTHON_VERSION"
say "venv $TOOL from the lock, --require-hashes"
mkdir -p "$(dirname "$TOOL")"
"$UV" venv --python "$PIN_PYTHON_VERSION" "$TOOL" >&2 || die "uv could not create $TOOL"
PY="$TOOL/bin/python"
"$UV" pip sync --python "$PY" --require-hashes "$LOCK" >&2 || die "uv pip sync --require-hashes of the lock failed"

# ---- 4. is it what the suites expect? -------------------------------------------------------------------------------------
say "checking the venv"
SP="$("$PY" -I -B -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')"
"$PY" -I -B -c '
import importlib.metadata as m, sys
want = sys.argv[1]
assert m.version("omnigent") == want, ("omnigent", m.version("omnigent"), want)
import psutil, httpx, yaml
print("omnigent", want, "psutil", psutil.__version__, "httpx", httpx.__version__, "PyYAML", yaml.__version__, file=sys.stderr)
' "$PIN_OMNIGENT_VERSION" || die "the venv is not omnigent $PIN_OMNIGENT_VERSION with psutil, httpx and PyYAML"
[ -d "$SP/omnigent-$PIN_OMNIGENT_VERSION.dist-info" ] || die "no omnigent-$PIN_OMNIGENT_VERSION.dist-info in $SP"

emit PA_TEST_INSTALL_HOME "$PI"
for name in PA_TEST_OMNIGENT_PYTHON PA_TEST_REAL_PYTHON PA_TEST_PYTHON PI_TEST_OMNIGENT_PYTHON OMNIGENT_023_PYTHON; do emit "$name" "$PY"; done
for name in PA_TEST_OMNIGENT_SP OMNIGENT_023_SITE_PACKAGES; do emit "$name" "$SP"; done
for name in PA_TEST_UV PI_TEST_UV; do emit "$name" "$UV"; done
say "done: $DIR ($(du -sm "$DIR" 2>/dev/null | cut -f1) MiB)"
