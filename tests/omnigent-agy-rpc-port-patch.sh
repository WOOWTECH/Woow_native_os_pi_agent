#!/bin/bash
# Omnigent 0.23.0 must find the agy port of the RIGHT conversation, quickly (docs/OPERATIONS-GOTCHAS.md section 24 for why
# the patch runs before the host starts).
#
# Why this exists. When Omnigent cannot name a port for any agy it scans every loopback listener for a Heartbeat answer. In
# 0.23.0 that scan (1) runs on every ordinary start, because a cold start asks ~0.25 s after agy was launched and agy needs
# seconds to bind, and logs "(restricted /proc)" although nothing is restricted -- and with two conversations starting close
# together it can answer with the OTHER conversation's agy; (2) probes only the LOWEST 32 listeners, while agy binds random
# high ports, so on a busy host it never reaches them; (3) bounds the number of probes but not the time (32 x 2 s).
# rootfs/bin/omnigent-agy-rpc-port-patch.py fixes the three and leaves exact attribution (psutil, lsof, the private launch
# log) first and untouched.
#
#   A  the patch applies to the original 0.23.0 rpc.py (a committed copy, tests/fixtures/omnigent-0.23.0), is idempotent,
#      keeps the pristine file, and its result has the SHA-256 the script records
#   B  tests/omnigent_agy_rpc_port_behaviour_test.py: the REAL patched logic against the REAL original -- a fake
#      /proc/net/tcp with 233 listeners (the control loses agy's port, the patched scan finds it within the cap), a fake
#      clock for the time budget, the cold-start decision table, exact attribution untouched
#   C  the guards: version gate, exact SHA-256, symlinks, planted .orig, scope, read-only, no space, failing write,
#      --strict, and four concurrent runs
#   D  the same behaviour tests with the REAL psutil and httpx (needs a python that has them; skipped without)
#   E  the installed omnigent, when there is one: --check against a copy of its rpc.py
#
#   tests/omnigent-agy-rpc-port-patch.sh
#
# Hermetic: temp directories only; no network; nothing outside them is touched (E only reads the installed omnigent).
#
# Environment (all optional):
#   PA_TEST_PYTHON        python to use (default: python3); needs only the standard library
#   PA_TEST_REAL_PYTHON   a python with psutil and httpx, for section D (default: the install's omnigent tool python)
#   PA_TEST_INSTALL_HOME  the Pi Agent install whose omnigent sections D and E read (default: ~/.local/share/pi-agent)
#   PA_TEST_RACE_ROUNDS   rounds of four concurrent runs in section C (default 12)
#   PA_TEST_REQUIRE_REAL  1: a layer that needs a real library FAILS instead of being skipped; 0: skip on purpose; unset:
#                         required where CI is true. tests/ci-real-environment.sh builds the environment for them
#   PA_TEST_KEEP=1        keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH="$HERE/rootfs/bin/omnigent-agy-rpc-port-patch.py"
BEHAVE="$HERE/tests/omnigent_agy_rpc_port_behaviour_test.py"
FIXDIR="$HERE/tests/fixtures/omnigent-0.23.0"
PY="${PA_TEST_PYTHON:-python3}"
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
die()  { printf 'omnigent-agy-rpc-port-patch tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
mode_of() { "$PY" -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
# Where the installed omnigent of sections D and E lives; read before PI_AGENT_HOME is dropped for the hermetic runs below.
INSTALL_HOME="${PA_TEST_INSTALL_HOME:-${PI_AGENT_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}}"
unset PI_AGENT_HOME PI_AGENT_DATA_DIR   # a scoped environment would make the script refuse the throwaway installs below
command -v "$PY" >/dev/null 2>&1 || die "no python (set PA_TEST_PYTHON)"
[ -f "$PATCH" ] || die "missing $PATCH"
[ -f "$BEHAVE" ] && [ -f "$FIXDIR/rpc.py" ] && [ -f "$FIXDIR/SHA256SUMS.flat" ] || die "fixtures are missing"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-agy-rpc-test.XXXXXX")" || die "cannot create a work directory"
cleanup() { chmod -R u+w "$WORK" 2>/dev/null; [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }; rm -rf "${WORK:?}"; }
trap cleanup EXIT

MODULE_REL="omnigent/harnesses/antigravity_native/rpc.py"
FIX="$FIXDIR/rpc.py"
# mktree <dir> <omnigent version> <fixture file> -> prints the site-packages path of a throwaway "omnigent" install
mktree() {
  local dir="$1" version="$2" fixture="$3" sp="$1/lib/python3.12/site-packages"
  mkdir -p "$sp/omnigent-$version.dist-info" "$sp/$(dirname "$MODULE_REL")"
  printf 'Metadata-Version: 2.4\nName: omnigent\nVersion: %s\n' "$version" > "$sp/omnigent-$version.dist-info/METADATA"
  cp "$fixture" "$sp/$MODULE_REL"
  printf '%s\n' "$sp"
}
# const NAME -> the value of a quoted constant in the patch script
const() { sed -n "s/^$1 = \"\\([0-9a-f]*\\)\".*/\\1/p" "$PATCH" | head -1; }
# behave <label> <python> <args...> : runs a behaviour-test python, prints its PASS/FAIL lines, adds them to the totals
behave() {
  local label="$1" py="$2"; shift 2
  local out result p f
  out="$("$py" -I -B "$BEHAVE" "$@" 2>&1)"
  result="$(printf '%s\n' "$out" | sed -n 's/^RESULT \([0-9]*\) \([0-9]*\)$/\1 \2/p' | tail -1)"
  printf '%s\n' "$out" | grep -v '^RESULT '
  if [ -z "$result" ]; then no "$label: the test program did not finish" "$(printf '%s\n' "$out" | tail -5)"; return; fi
  p="${result% *}"; f="${result#* }"
  pass=$((pass + p)); fail=$((fail + f))
}

echo "A. applies, is idempotent, keeps the pristine file"
bad=0
while read -r want name; do
  [ -n "$name" ] || continue
  [ "$(sha256_file "$FIXDIR/$name")" = "$want" ] || { no "fixture $name does not match SHA256SUMS.flat"; bad=1; }
done < "$FIXDIR/SHA256SUMS.flat"
[ "$bad" = 0 ] && ok "the committed fixtures match SHA256SUMS.flat"
PRISTINE_SHA="$(const PRISTINE_SHA256)"; PATCHED_SHA="$(const PATCHED_SHA256)"
[ -n "$PRISTINE_SHA" ] && [ "$PRISTINE_SHA" = "$(sha256_file "$FIX")" ] && ok "the script pins the SHA-256 of the committed 0.23.0 rpc.py" || no "PRISTINE_SHA256 differs from the fixture" "$PRISTINE_SHA"
grep -q '^EXPECTED_VERSIONS = \["0.23.0"\]$' "$PATCH" && ok "the version gate is exactly 0.23.0" || no "EXPECTED_VERSIONS is not [\"0.23.0\"]"
[ -x "$PATCH" ] && ok "the patch file is executable" || no "the patch file is not executable"
"$PY" -I "$PATCH" --help >/dev/null 2>&1 && ok "--help works" || no "--help failed"

sp="$(mktree "$WORK/a" 0.23.0 "$FIX")"; mod="$sp/$MODULE_REL"; chmod 644 "$mod"
mkdir -p "$(dirname "$mod")/__pycache__"; : > "$(dirname "$mod")/__pycache__/rpc.cpython-312.pyc"; : > "$(dirname "$mod")/__pycache__/bridge.cpython-312.pyc"
out="$("$PY" -I "$PATCH" --site-packages "$sp" --check 2>&1)"
case "$out" in *"needs the patch"*) ok "--check reports that it needs the patch";; *) no "--check" "$out";; esac
[ "$(sha256_file "$mod")" = "$PRISTINE_SHA" ] && [ ! -e "$mod.orig" ] && ok "--check wrote nothing" || no "--check changed something"
out="$(umask 077; "$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"patched "*) ok "patched (exit $rc)";; *) no "the patch did not apply" "$out";; esac
[ "$rc" = 0 ] && [ "$(sha256_file "$mod")" = "$PATCHED_SHA" ] && ok "the result has the SHA-256 the script records" || no "the result's SHA-256 is not PATCHED_SHA256" "$(sha256_file "$mod") vs $PATCHED_SHA"
[ "$(sha256_file "$mod.orig")" = "$PRISTINE_SHA" ] && ok "rpc.py.orig is the pristine file" || no "rpc.py.orig is not pristine"
[ "$(mode_of "$mod")" = 0o644 ] && [ "$(mode_of "$mod.orig")" = 0o644 ] && ok "the mode (0644) of the original is kept on both files, under umask 077" || no "modes" "$(mode_of "$mod") $(mode_of "$mod.orig")"
left="$(ls -A "$(dirname "$mod")" | grep -v -E '^(rpc\.py|rpc\.py\.orig|__pycache__)$' || true)"
[ -z "$left" ] && ok "no temporary file is left behind" || no "left behind: $left"
[ ! -e "$(dirname "$mod")/__pycache__/rpc.cpython-312.pyc" ] && [ -e "$(dirname "$mod")/__pycache__/bridge.cpython-312.pyc" ] && ok "the stale rpc .pyc is dropped, other modules' caches are not" || no "pycache handling"
"$PY" -I - "$mod" <<'PYEOF' && ok "the result parses; the new helpers and the agy_pid field are there" || no "the patched file is not what was expected"
import ast, sys
text = open(sys.argv[1], encoding="utf-8").read()
tree = ast.parse(text)
funcs = {n.name for n in tree.body if isinstance(n, ast.FunctionDef)}
assert {"_pane_agy_unattributable", "_rank_loopback_listeners", "_scan_loopback_agy_rpc_ports", "_candidate_agy_rpc_ports"} <= funcs, funcs
cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "PaneAgyResolution")
fields = [n.target.id for n in cls.body if isinstance(n, ast.AnnAssign)]
assert fields == ["agy_found", "port", "agy_pid"], fields
assert "probing the lowest" not in text
PYEOF
before="$(sha256_file "$mod")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"already patched"*) ok "a second run is a no-op";; *) no "second run" "$out";; esac
[ "$(sha256_file "$mod")" = "$before" ] && ok "... and leaves the file byte-identical" || no "second run rewrote the file"
out="$("$PY" -I "$PATCH" --site-packages "$sp" --check 2>&1)"
case "$out" in *"already patched"*) ok "--check on a patched install says so";; *) no "--check on patched" "$out";; esac
"$PY" -I "$PATCH" --site-packages "$sp" --strict >/dev/null 2>&1 && ok "--strict is fine with an already patched install" || no "--strict failed on an already patched install"
# 0.24.0 carries the same rpc.py; the gate is wider only when asked to be.
sp24="$(mktree "$WORK/a24" 0.24.0 "$FIX")"
out="$("$PY" -I "$PATCH" --site-packages "$sp24" --expected-version 0.24.0 2>&1)"
case "$out" in *"patched "*) ok "--expected-version 0.24.0 widens the gate (the file is the same, so the SHA-256 gate holds)";; *) no "--expected-version" "$out";; esac

echo "B. the patched logic behaves; the original shows the bug"
behave "stubbed psutil/httpx" "$PY" "$FIX" "$mod"

echo "C. guards"
for v in 0.16.0 0.24.0 0.26.0 0.99.0; do
  sp="$(mktree "$WORK/c-v$v" "$v" "$FIX")"; mod2="$sp/$MODULE_REL"; h="$(sha256_file "$mod2")"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  case "$out" in *SKIPPING*) ok "omnigent $v is skipped (not validated)";; *) no "version gate $v" "$out";; esac
  [ "$rc" = 0 ] && [ "$(sha256_file "$mod2")" = "$h" ] && [ ! -e "$mod2.orig" ] && ok "... exit 0, file untouched, no .orig" || no "version gate $v changed something" "rc=$rc"
done
"$PY" -I "$PATCH" --site-packages "$sp" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "--strict turns a skip into a failure (exit $rc)" || no "--strict did not fail on a skip"
sp="$(mktree "$WORK/c-meta" 0.23.0 "$FIX")"; printf 'Version: 0.99.0\n' > "$sp/omnigent-0.23.0.dist-info/METADATA"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *SKIPPING*"0.99.0"*|*"0.99.0"*SKIPPING*) ok "the version comes from METADATA, not from the directory name";; *) no "METADATA version" "$out";; esac
sp="$(mktree "$WORK/c-two" 0.23.0 "$FIX")"; mkdir -p "$sp/omnigent-0.16.0.dist-info"   # the second one has no METADATA: its name counts
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"cannot tell which omnigent"*) ok "two omnigent dist-infos in one site-packages: refused, not guessed";; *) no "two versions" "$out";; esac
[ ! -e "$sp/$MODULE_REL.orig" ] && ok "... and nothing was written" || no "two versions wrote something"

# A file that is not exactly the 0.23.0 original is left alone: modified, empty, not UTF-8, missing.
sp="$(mktree "$WORK/c-mod" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; printf '# local edit\n' >> "$mod2"; h="$(sha256_file "$mod2")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"leaving it alone"*) ok "a modified rpc.py is left alone";; *) no "SHA gate" "$out";; esac
[ "$rc" = 0 ] && [ "$(sha256_file "$mod2")" = "$h" ] && [ ! -e "$mod2.orig" ] && ok "... exit 0, no write, no .orig" || no "SHA gate wrote something" "rc=$rc"
"$PY" -I "$PATCH" --site-packages "$sp" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "... and --strict fails on it (exit $rc)" || no "--strict did not fail on a modified file"
for what in "empty" "binary"; do
  sp="$(mktree "$WORK/c-$what" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"
  if [ "$what" = empty ]; then : > "$mod2"; else printf '\377\376 not utf-8\n' > "$mod2"; fi
  h="$(sha256_file "$mod2")"; out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  case "$out" in *Traceback*) no "$what rpc.py ended in a traceback" "$out";; *"leaving it alone"*) ok "an rpc.py that is $what is logged and left alone, no traceback";; *) no "$what rpc.py" "$out";; esac
  [ "$rc" = 0 ] && [ "$(sha256_file "$mod2")" = "$h" ] && ok "... exit 0, untouched" || no "$what rpc.py changed" "rc=$rc"
done
sp="$(mktree "$WORK/c-missing" 0.23.0 "$FIX")"; rm -f "$sp/$MODULE_REL"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"not found"*) ok "a site-packages without rpc.py is reported";; *) no "missing rpc.py" "$out";; esac
[ "$rc" = 0 ] && ok "... exit 0" || no "missing rpc.py: exit $rc"
out="$("$PY" -I "$PATCH" --site-packages "$WORK/does-not-exist" 2>&1)"; rc=$?
case "$out" in *"not a directory"*) ok "a --site-packages that is not a directory is reported";; *) no "bad --site-packages" "$out";; esac

# Symlinks: a link at the target or on the way to it is not followed.
sp="$(mktree "$WORK/c-link" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; cp "$FIX" "$WORK/c-link/outside-rpc.py"; rm "$mod2"; ln -s "$WORK/c-link/outside-rpc.py" "$mod2"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"is a symlink"*) ok "a symlinked rpc.py is refused";; *) no "symlinked target" "$out";; esac
[ "$(sha256_file "$WORK/c-link/outside-rpc.py")" = "$PRISTINE_SHA" ] && [ ! -e "$WORK/c-link/outside-rpc.py.orig" ] && [ -L "$mod2" ] && ok "... the file it points to is untouched" || no "the symlinked target was written"
sp="$(mktree "$WORK/c-dirlink" 0.23.0 "$FIX")"; real="$sp/omnigent/harnesses/antigravity_native"; mv "$real" "$WORK/c-dirlink/moved"; ln -s "$WORK/c-dirlink/moved" "$real"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"is a symlink"*) ok "a symlinked package directory on the way is refused";; *) no "symlinked directory" "$out";; esac
[ "$(sha256_file "$WORK/c-dirlink/moved/rpc.py")" = "$PRISTINE_SHA" ] && ok "... and nothing was written through it" || no "the symlinked directory was written through"
sp="$(mktree "$WORK/c-plant" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; h="$(sha256_file "$mod2")"
ln -s "$WORK/c-plant/outside-orig" "$mod2.orig"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"not a regular file"*) ok "a dangling symlink at rpc.py.orig makes the patch refuse";; *) no "planted .orig" "$out";; esac
[ ! -e "$WORK/c-plant/outside-orig" ] && [ "$rc" = 0 ] && [ "$(sha256_file "$mod2")" = "$h" ] && ok "... nothing was created at the link's target, rpc.py untouched, exit 0" || no "planted .orig was written through or rpc.py changed"
sp="$(mktree "$WORK/c-keep" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; printf 'an older backup\n' > "$mod2.orig"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched "*) ok "an existing regular rpc.py.orig does not stop the patch";; *) no "existing .orig" "$out";; esac
[ "$(cat "$mod2.orig")" = "an older backup" ] && ok "... and is kept as it is" || no "an existing .orig was overwritten"
sp="$(mktree "$WORK/c-tmpname" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; printf 'KEEP\n' > "$WORK/c-tmpname/outside"; ln -s "$WORK/c-tmpname/outside" "$mod2.patch-tmp"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched "*) ok "a symlink planted at a guessable temporary name does not matter";; *) no "planted tmp name" "$out";; esac
[ "$(cat "$WORK/c-tmpname/outside")" = KEEP ] && [ -f "$mod2" ] && [ ! -L "$mod2" ] && ok "... nothing was written through it" || no "the planted tmp name was written through"
sp="$(mktree "$WORK/c-mode" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; chmod 444 "$mod2"
"$PY" -I "$PATCH" --site-packages "$sp" >/dev/null 2>&1
[ "$(mode_of "$mod2")" = 0o444 ] && ok "a read-only (0444) rpc.py keeps its mode" || no "mode 0444" "$(mode_of "$mod2")"

# Scope: a scoped install must not patch an omnigent outside PI_AGENT_HOME.
OWN="$WORK/c-scope/own"; OTHER="$WORK/c-scope/other"; mkdir -p "$OWN" "$WORK/c-scope/home"
mktree "$OTHER/tool" 0.23.0 "$FIX" >/dev/null; mktree "$OWN/tool" 0.23.0 "$FIX" >/dev/null
export HOME_SAVED="$HOME"; export HOME="$WORK/c-scope/home"   # the default roots then point nowhere: nothing real can be reached
out="$(PI_AGENT_HOME="$OWN" "$PY" -I "$PATCH" --tool-dir "$OTHER/tool" 2>&1)"
case "$out" in *"outside PI_AGENT_HOME"*) ok "an omnigent outside PI_AGENT_HOME is refused";; *) no "scope guard" "$out";; esac
[ ! -e "$OTHER/tool/lib/python3.12/site-packages/$MODULE_REL.orig" ] && ok "... and was not touched" || no "scope guard patched the other install"
out="$(PI_AGENT_HOME="$OWN" "$PY" -I "$PATCH" --tool-dir "$OWN/tool" 2>&1)"
case "$out" in *"patched "*) ok "an omnigent inside PI_AGENT_HOME is patched (--tool-dir)";; *) no "scope: inside" "$out";; esac
mktree "$WORK/c-root/tool" 0.23.0 "$FIX" >/dev/null
out="$("$PY" -I "$PATCH" --root "$WORK/c-root/tool" 2>&1)"
case "$out" in *"patched "*) ok "--root is an alias of --tool-dir";; *) no "--root" "$out";; esac
out="$(PI_AGENT_HOME="$WORK/c-nohome/pi" "$PY" -I "$PATCH" --tool-dir "$WORK/c-nothing" 2>&1)"; rc=$?
case "$out" in *"nothing to patch"*) ok "no omnigent anywhere: reported, exit $rc";; *) no "no install" "$out";; esac
[ "$rc" = 0 ] && ok "... exit 0" || no "no install: exit $rc"
PI_AGENT_HOME="$WORK/c-nohome/pi" "$PY" -I "$PATCH" --tool-dir "$WORK/c-nothing" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "... and --strict fails" || no "--strict on no install"
export HOME="$HOME_SAVED"

# A read-only install, no room on the disk, and a write that fails: reported, never fatal, nothing half-written.
if [ "$(id -u)" != 0 ]; then
  sp="$(mktree "$WORK/c-ro" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; h="$(sha256_file "$mod2")"; chmod 555 "$(dirname "$mod2")"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  chmod 755 "$(dirname "$mod2")"
  case "$out" in *"read-only"*|*"cannot write"*) ok "a read-only install is reported, not fatal (exit $rc)";; *) no "read-only guard" "$out";; esac
  [ "$rc" = 0 ] && [ "$(sha256_file "$mod2")" = "$h" ] && [ ! -e "$mod2.orig" ] && ok "... exit 0, file untouched, no .orig" || no "read-only guard changed something" "rc=$rc"
else
  skip "read-only install (running as root)"
fi
cat > "$WORK/inject.py" <<'PYEOF'
import collections, errno, importlib.util, os, shutil, sys
patch, sp, mode = sys.argv[1:4]
spec = importlib.util.spec_from_file_location("agy_rpc_patch_under_test", patch)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
sys.argv = [patch, "--site-packages", sp]
if mode == "nospace":
    usage = collections.namedtuple("usage", "total used free")
    module.shutil.disk_usage = lambda directory: usage(10 ** 9, 10 ** 9 - 1000, 1000)
elif mode == "replace-fails":
    def refuse(src, dst):
        raise OSError(errno.ENOSPC, "No space left on device")
    module.os.replace = refuse
sys.exit(module.main())
PYEOF
sp="$(mktree "$WORK/c-nospace" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; h="$(sha256_file "$mod2")"
out="$("$PY" -I -B "$WORK/inject.py" "$PATCH" "$sp" nospace 2>&1)"; rc=$?
case "$out" in *"free"*"nothing written"*) ok "not enough free space: reported before anything is written";; *) no "no-space guard" "$out";; esac
[ "$rc" = 0 ] && [ "$(sha256_file "$mod2")" = "$h" ] && [ ! -e "$mod2.orig" ] && ok "... exit 0, rpc.py untouched, no .orig" || no "no-space guard changed something" "rc=$rc"
sp="$(mktree "$WORK/c-failwrite" 0.23.0 "$FIX")"; mod2="$sp/$MODULE_REL"; h="$(sha256_file "$mod2")"
out="$("$PY" -I -B "$WORK/inject.py" "$PATCH" "$sp" replace-fails 2>&1)"; rc=$?
case "$out" in *"cannot write"*) ok "a write that fails at the last step is reported";; *) no "failing write" "$out";; esac
left="$(ls -A "$(dirname "$mod2")" | grep -v -E '^(rpc\.py|rpc\.py\.orig|__pycache__)$' || true)"
[ "$rc" = 0 ] && [ "$(sha256_file "$mod2")" = "$h" ] && [ -z "$left" ] && ok "... exit 0, rpc.py intact, the temporary file removed" || no "failing write left something" "rc=$rc left=$left"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched "*) ok "... and the next run completes the job";; *) no "run after a failed write" "$out";; esac

# Four runs at once (the start script and a person, or two hosts of one install) leave one valid file.
cat > "$WORK/race.py" <<'PYEOF'
import ast, os, subprocess, sys, tempfile, threading
py, patch, fixture, work, patched_sha = sys.argv[1:6]
import hashlib
rounds = int(os.environ.get("PA_TEST_RACE_ROUNDS", "12"))
rel = os.path.join("omnigent", "harnesses", "antigravity_native", "rpc.py")
pristine = open(fixture, "rb").read()
problems = []
for n in range(rounds):
    root = tempfile.mkdtemp(prefix="race-", dir=work)
    sp = os.path.join(root, "lib", "python3.12", "site-packages")
    os.makedirs(os.path.join(sp, "omnigent-0.23.0.dist-info"))
    mod = os.path.join(sp, rel)
    os.makedirs(os.path.dirname(mod))
    with open(mod, "wb") as handle:
        handle.write(pristine)
    stop, seen = threading.Event(), []

    def reader():
        # A reader must only ever see the pristine file or the complete patched one.
        while not stop.is_set():
            try:
                with open(mod, "rb") as handle:
                    data = handle.read()
                if hashlib.sha256(data).hexdigest() not in (hashlib.sha256(pristine).hexdigest(), patched_sha):
                    seen.append("partial or foreign content")
            except Exception as exc:
                seen.append(type(exc).__name__)

    watcher = threading.Thread(target=reader)
    watcher.start()
    procs = [subprocess.Popen([py, "-I", patch, "--site-packages", sp], stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, universal_newlines=True) for _ in range(4)]
    outs = [p.communicate()[0] for p in procs]
    stop.set()
    watcher.join()
    codes = [p.returncode for p in procs]
    if codes != [0, 0, 0, 0]:
        problems.append(f"round {n}: exit codes {codes}")
    if any("cannot" in o or "Traceback" in o or "not a regular" in o for o in outs):
        problems.append(f"round {n}: a run reported an error: " + " | ".join(o.strip() for o in outs if "cannot" in o or "Traceback" in o or "not a regular" in o)[:300])
    if seen:
        problems.append(f"round {n}: a reader saw {sorted(set(seen))}")
    with open(mod, "rb") as handle:
        if hashlib.sha256(handle.read()).hexdigest() != patched_sha:
            problems.append(f"round {n}: the final file is not the recorded patched file")
    with open(mod + ".orig", "rb") as handle:
        if handle.read() != pristine:
            problems.append(f"round {n}: .orig is not the pristine file")
    left = [name for name in os.listdir(os.path.dirname(mod)) if name not in ("rpc.py", "rpc.py.orig", "__pycache__")]
    if left:
        problems.append(f"round {n}: left behind {left}")
if problems:
    print("; ".join(problems)); sys.exit(1)
print("ok")
PYEOF
out="$("$PY" -I -B "$WORK/race.py" "$PY" "$PATCH" "$FIX" "$WORK" "$PATCHED_SHA" 2>&1)" && ok "four concurrent runs, ${PA_TEST_RACE_ROUNDS:-12} rounds: every run exits 0, readers never see a partial file, the result is the recorded one, pristine .orig, nothing left behind" || no "concurrent runs" "$out"

echo "D. the same logic with the real psutil and httpx"
REALPY=""
for c in "${PA_TEST_REAL_PYTHON:-}" "$INSTALL_HOME/data/omnigent-plugin/uv/tools/omnigent/bin/python" "$(command -v python3 || true)" "$PY"; do
  [ -n "$c" ] && [ -x "$c" ] && "$c" -I -B -c 'import psutil, httpx' >/dev/null 2>&1 && { REALPY="$c"; break; }
done
if [ -n "$REALPY" ]; then
  behave "real psutil/httpx" "$REALPY" --real "$FIX" "$WORK/a/lib/python3.12/site-packages/$MODULE_REL"
else
  skip_real "no python with psutil and httpx (set PA_TEST_REAL_PYTHON)"
fi

echo "E. the installed omnigent"
tool="$INSTALL_HOME/data/omnigent-plugin/uv/tools/omnigent"
real_sp="$(ls -d "$tool"/lib/python3.*/site-packages 2>/dev/null | tail -1)"
if [ -n "$real_sp" ] && [ -f "$real_sp/$MODULE_REL" ]; then
  ver="$(ls -d "$real_sp"/omnigent-*.dist-info 2>/dev/null | head -1 | sed 's|.*/omnigent-||; s|\.dist-info||')"
  copy="$WORK/e-real/lib/python3.12/site-packages"; mkdir -p "$copy/omnigent-$ver.dist-info" "$copy/$(dirname "$MODULE_REL")"
  if [ -f "$real_sp/$MODULE_REL.orig" ]; then src="$real_sp/$MODULE_REL.orig"; what="the pristine rpc.py.orig"; else src="$real_sp/$MODULE_REL"; what="rpc.py"; fi
  cp "$src" "$copy/$MODULE_REL"
  state="$("$PY" -I "$PATCH" --site-packages "$copy" --check 2>&1)"
  case "$state" in
    *"needs the patch"*) ok "omnigent $ver: $what is the 0.23.0 original (a copy needs the patch)";;
    *"already patched"*) ok "omnigent $ver: the installed rpc.py is already patched";;
    *SKIPPING*) skip_real "omnigent $ver is not a release this patch was validated against";;
    *"leaving it alone"*) no "omnigent $ver is listed as supported but its rpc.py is not the file this patch pins" "$state";;
    *) no "installed omnigent" "$state";;
  esac
else
  skip_real "no installed omnigent under $tool (PA_TEST_INSTALL_HOME names the install to read)"
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
