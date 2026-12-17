#!/bin/bash
# The Omnigent host can list and switch the model of an Antigravity conversation (docs/OMNIGENT-PATCHES.md).
#
# Why this exists. Omnigent 0.23.0 starts an Antigravity conversation on the model chosen on the page, but cannot list agy's
# models afterwards or change them (docs/OPERATIONS-GOTCHAS.md section 28): the host answers "model options are unsupported
# for harness 'antigravity-native'" and a model change is not forwarded to agy. rootfs/bin/omnigent-agy-model-switch-patch.py
# adds that on the host side. It changes six files of the Omnigent package, so the test is about it being exactly right.
#
#   A  the fixtures are the release's own bytes (tests/fixtures/omnigent-0.23.0), and the patch's tables agree with them and
#      with the hashes of the files that were run on the 0.23.0 test bed (pinned here)
#   B  it applies to the stock package: six files, the tested bytes, .orig of the five that existed, modes kept, a hard link
#      into a package cache not written through, --check writes nothing, a second run is a no-op
#   C  it coexists with omnigent-agy-onboarding-patch.py on bridge.py: either order gives the same bytes
#   D  the guards: every file that is not exactly the release's own (or this patch's result), a foreign models.py, another
#      inject_model_command, a missing anchor or helper, a version that is not 0.23.0 -- each refuses, writes NOTHING, exits
#      0 (non-zero with --strict)
#   E  the write: stopped part way (read-only directory) leaves a package that imports and the next run completes it, names
#      somebody planted are not followed, concurrent runs always end in the tested bytes and readers never see a partial file
#   F  the scope: --tool-dir, PI_AGENT_HOME, the default roots
#   G  the wiring that the patch adds: every name the lazily imported statements need is defined, the function's own names
#      resolve (checked with ast, independently of the patch's own check)
#   H  the behaviour: inject_model_command driven against a fake tmux with synthetic panes (a normal switch, "Model already
#      set to", a draft, a busy agy, no picker, no confirmation, a stale confirmation, bad ids), the 12-05 text as the
#      CONTROL that shows these tests would catch its two bugs; models.py against a fake `agy models` (tabs, escape codes,
#      duplicates, errors, the 60 s cache)
#   I  with PA_TEST_OMNIGENT_PYTHON (a python that has Omnigent 0.23.0 and its dependencies): the patched copy of the real
#      package imports, and H runs again on the real module. Skipped on a machine without it; a FAILURE where CI is set or
#      PA_TEST_REQUIRE_REAL=1 (the CI job builds that environment: tests/ci-real-environment.sh)
#
#   tests/omnigent-agy-model-switch-patch.sh
#
# Hermetic and offline: temp directories only (about 1 MB a tree, the five files of tests/fixtures/omnigent-0.23.0); nothing
# outside them is touched, HOME is a temp directory too, and no agy, tmux or Omnigent is started.
#
# Environment (all optional):
#   PA_TEST_PYTHON           python to use (default: python3)
#   PA_TEST_OMNIGENT_PYTHON  section I: a python with omnigent 0.23.0 and its dependencies (about 30 MB are copied)
#   PA_TEST_REQUIRE_REAL     1: a layer that needs a real library (here: section I) FAILS instead of being skipped; 0: skip on
#                            purpose; unset: required where CI is true (tests/ci-real-environment.sh builds the environment)
#   PA_TEST_RACE_ROUNDS      rounds of four concurrent runs in section E (default 8)
#   PA_TEST_KEEP=1           keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH="$HERE/rootfs/bin/omnigent-agy-model-switch-patch.py"
ONBOARDING="$HERE/rootfs/bin/omnigent-agy-onboarding-patch.py"
FIX="$HERE/tests/fixtures/omnigent-0.23.0"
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
die()  { printf 'omnigent-agy-model-switch-patch tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
mode_of() { "$PY" -I -B -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
command -v "$PY" >/dev/null 2>&1 || die "no python (set PA_TEST_PYTHON)"
[ -f "$PATCH" ] && [ -f "$ONBOARDING" ] && [ -d "$FIX/omnigent" ] || die "missing the patch, the onboarding patch or the fixtures"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-agy-switch-test.XXXXXX")" || die "cannot create a work directory"
cleanup() { chmod -R u+w "$WORK" 2>/dev/null; [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }; rm -rf "${WORK:?}"; }
trap cleanup EXIT
# Nothing here may reach the machine's own Omnigent: the patch's default roots are under HOME, and PI_AGENT_HOME scopes it.
export HOME="$WORK/home"; mkdir -p "$HOME"; unset PI_AGENT_HOME

# The files of the tested patch, in the order the patch writes them, and the SHA-256 of what each must become (the bytes that
# were run on the 0.23.0 test bed, 2026-12-17: the patch's data is checked against them, not against itself).
ANT=harnesses/antigravity_native
SIX="$ANT/models.py $ANT/bridge.py runner/native_controls.py runner/model_option_routes.py host/connect.py runner/app.py"
FIVE="$ANT/bridge.py runner/native_controls.py runner/model_option_routes.py host/connect.py runner/app.py"
golden() { case "$1" in
  "$ANT/models.py")                  echo b27d0ddbdca6008f5790bb31acb5fb516231e0dcb7f0c55b678fb58c6b9332f2;;
  "$ANT/bridge.py")                  echo 1bdf3b0116969269386a17366acad63aba6f908036c195680d18a5a716fe5f2e;;
  runner/native_controls.py)         echo a3ec9ffa75637d490596fe30ca40032c16f78dcd305fc45f3ee9e081459dd4b1;;
  runner/model_option_routes.py)     echo 64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972;;
  host/connect.py)                   echo cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c;;
  runner/app.py)                     echo 93ff11daf58d3e48aca97a3df5b3e8a32b4be79d81ae3d5a849f96027c61f6ce;;
esac; }
# bridge.py after BOTH patches (either order), and after the onboarding patch alone
BRIDGE_BOTH=f7d2658274680fb3ee26e9cf10dcc2d673d0d144cb6f469f07cde3f1e67effb9
BRIDGE_ONBOARDING_ONLY=66ab6d9a1b316828dc0ebc8afa14b341a803d11f69882b123ea6bf17ae1690e0

# mktree <dir> [omnigent version] -> prints the site-packages path of a throwaway copy of the stock 0.23.0 files
mktree() {
  local sp="$1/lib/python3.12/site-packages" version="${2:-0.23.0}"
  mkdir -p "$sp/omnigent-$version.dist-info"
  cp -R "$FIX/omnigent" "$sp/omnigent"
  printf 'Metadata-Version: 2.1\nName: omnigent\nVersion: %s\n' "$version" > "$sp/omnigent-$version.dist-info/METADATA"
  printf '%s\n' "$sp"
}
# snap <site-packages> -> every file of the tree with its hash: equal before and after means nothing was written or left behind
snap() { (cd "$1" && find . -type f -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s  %s\n' "$(sha256_file "$f")" "$f"; done); }
is_golden() {  # is_golden <site-packages>: all six files are the tested bytes
  local f; for f in $SIX; do [ "$(sha256_file "$1/omnigent/$f")" = "$(golden "$f")" ] || return 1; done
}
run() { "$PY" -I -B "$PATCH" "$@" 2>&1; }
# pyt <args>: run the Python check on stdin; what it wrote to stderr (the failed assertion) is kept for the failure message
pyt() { "$PY" -I -B - "$@" 2>"$WORK/pyt.err"; }
pyt_err() { tail -3 "$WORK/pyt.err" | tr '\n' ' ' | cut -c1-400; }

echo "A. the fixtures are the release's own bytes; the patch's tables agree with them"
bad=""
while read -r want rel; do
  [ -n "$want" ] || continue
  [ "$(sha256_file "$FIX/$rel")" = "$want" ] || bad="$bad $rel"
done < "$FIX/SHA256SUMS"
[ -z "$bad" ] && ok "SHA256SUMS: the five stock files are exactly what it lists" || no "SHA256SUMS" "differs:$bad"
pyt "$FIX" <<'PYEOF' && ok "PROVENANCE.txt: the wheel's RECORD digests and sizes (url-safe base64) equal those of the files" || no "PROVENANCE.txt does not match the fixture files" "$(pyt_err)"
import base64, hashlib, os, re, sys
fix = sys.argv[1]
rows = re.findall(r"^  (omnigent/\S+),sha256=([A-Za-z0-9_-]+),(\d+)$", open(os.path.join(fix, "PROVENANCE.txt"), encoding="utf-8").read(), re.M)
assert len(rows) == 5, rows
for rel, digest, size in rows:
    raw = open(os.path.join(fix, rel), "rb").read()
    assert base64.urlsafe_b64encode(hashlib.sha256(raw).digest()).decode().rstrip("=") == digest, rel
    assert len(raw) == int(size), rel
PYEOF
{ head -1 "$FIX/LICENSE" | grep -q 'Apache License'; } && grep -q 'Copyright (2026) Databricks, Inc.' "$FIX/NOTICE" && ok "the wheel's Apache-2.0 LICENSE and NOTICE sit next to the fixtures" || no "LICENSE / NOTICE of the fixtures missing"
pyt "$PATCH" "$FIX" "$ANT" "$(golden "$ANT/models.py")" "$(golden runner/native_controls.py)" "$(golden runner/model_option_routes.py)" "$(golden host/connect.py)" "$(golden runner/app.py)" <<'PYEOF' && ok "the patch's tables: versions, the four gated files (stock and result hashes), models.py, the write order" || no "the patch's tables disagree with the fixtures or with the tested bytes" "$(pyt_err)"
import importlib.util, os, sys
sys.dont_write_bytecode = True
patch, fix, ant, models, controls, routes, connect, app = sys.argv[1:9]
spec = importlib.util.spec_from_file_location("patch_under_test", patch)
mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
sums = {}
for line in open(os.path.join(fix, "SHA256SUMS")):
    digest, rel = line.split()
    sums[rel[len("omnigent/"):]] = digest
assert mod.EXPECTED_VERSIONS == ["0.23.0"], mod.EXPECTED_VERSIONS
assert mod.MODELS_SHA256 == models
order = [rel.replace(os.sep, "/") for rel, *_ in mod.GATED]
assert order == ["omnigent/runner/native_controls.py", "omnigent/runner/model_option_routes.py", "omnigent/host/connect.py", "omnigent/runner/app.py"], order
results = {"runner/native_controls.py": controls, "runner/model_option_routes.py": routes, "host/connect.py": connect, "runner/app.py": app}
for rel, before, after, diff in mod.GATED:
    key = rel.replace(os.sep, "/")[len("omnigent/"):]
    assert before == sums[key], f"{key}: the stock hash in the patch is not the fixture's"
    assert after == results[key], f"{key}: the result hash in the patch is not the tested one"
    assert diff.startswith("--- a/omnigent/" + key), key
assert mod.BRIDGE_ANCHOR == "\n\n\ndef send_interaction_keys_via_tui(" and mod.BRIDGE_FUNCTION == "inject_model_command"
PYEOF

echo "B. it applies to the stock package, and only once"
sp="$(mktree "$WORK/b1")"; chmod 640 "$sp/omnigent/runner/app.py"; chmod 600 "$sp/omnigent/harnesses/antigravity_native/bridge.py"
before="$(snap "$sp")"
out="$(run --site-packages "$sp" --check)"; rc=$?
case "$out" in *"needs the patch (6 files"*) ok "--check reports that the stock package needs the patch (6 files)";; *) no "--check" "rc=$rc $out";; esac
[ "$(snap "$sp")" = "$before" ] && [ "$rc" = 0 ] && ok "... and writes nothing, exit 0" || no "--check wrote something" "rc=$rc"
out="$(run --site-packages "$sp")"; rc=$?
case "$out" in *"patched omnigent 0.23.0 (6 files)"*) ok "patched 6 files (exit $rc)";; *) no "patch did not apply" "$out";; esac
is_golden "$sp" && ok "... and all six files are the tested bytes (SHA-256 pinned in this test)" || no "a patched file is not the tested bytes"
bad=""; for f in $FIVE; do [ "$(sha256_file "$sp/omnigent/$f.orig")" = "$(sha256_file "$FIX/omnigent/$f")" ] || bad="$bad $f"; done
[ -z "$bad" ] && [ ! -e "$sp/omnigent/$ANT/models.py.orig" ] && ok "... with the pristine file kept as .orig for the five that existed, and none for the new one" || no ".orig files" "$bad"
[ "$(mode_of "$sp/omnigent/runner/app.py")" = 0o640 ] && [ "$(mode_of "$sp/omnigent/$ANT/bridge.py")" = 0o600 ] && [ "$(mode_of "$sp/omnigent/runner/app.py.orig")" = 0o640 ] && ok "... modes are kept (patched file and .orig)" || no "modes changed"
[ -z "$(find "$sp" -name '*.patch-tmp' | head -1)" ] && ok "... no temporary file is left" || no "temporary file left behind"
snapshot="$(snap "$sp")"
out="$(run --site-packages "$sp")"; rc=$?
case "$out" in *"already patched"*) ok "a second run says already patched";; *) no "second run" "$out";; esac
[ "$(snap "$sp")" = "$snapshot" ] && [ "$rc" = 0 ] && ok "... and changes nothing" || no "second run changed something"
out="$(run --site-packages "$sp" --check)"
case "$out" in *"already patched"*) ok "--check on a patched package says already patched";; *) no "--check after patching" "$out";; esac

# A package whose files are hard links into a package cache (uv's default on Linux until plugin 0.3.35, docs section 22) must
# not be written through: the cache copy stays the release's own file.
sp="$(mktree "$WORK/b2")"; cache="$WORK/b2-cache"; mkdir -p "$cache"
for f in $FIVE; do ln "$sp/omnigent/$f" "$cache/$(echo "$f" | tr / _)" 2>/dev/null || cp "$sp/omnigent/$f" "$cache/$(echo "$f" | tr / _)"; done
run --site-packages "$sp" >/dev/null
bad=""; for f in $FIVE; do [ "$(sha256_file "$cache/$(echo "$f" | tr / _)")" = "$(sha256_file "$FIX/omnigent/$f")" ] || bad="$bad $f"; done
is_golden "$sp" && [ -z "$bad" ] && ok "files that are hard links into a package cache: patched without writing through (the cache copies are still the release's)" || no "hard-linked files" "written through:$bad"

echo "C. it coexists with the onboarding patch on bridge.py: either order, the same bytes"
for order in "onboarding model-switch" "model-switch onboarding"; do
  sp="$(mktree "$WORK/c-${order// /-}")"
  for which in $order; do
    if [ "$which" = onboarding ]; then "$PY" -I -B "$ONBOARDING" --site-packages "$sp" >/dev/null 2>&1; else run --site-packages "$sp" >/dev/null; fi
  done
  b="$sp/omnigent/$ANT/bridge.py"
  [ "$(sha256_file "$b")" = "$BRIDGE_BOTH" ] && ok "$order: bridge.py is the same bytes (pinned: both changes, nothing else)" || no "$order: bridge.py differs" "$(sha256_file "$b")"
  pyt "$b" <<'PYEOF' && ok "$order: it parses, with both functions once each and the model-switch function before send_interaction_keys_via_tui" || no "$order: bridge.py content" "$(pyt_err)"
import ast, sys
src = open(sys.argv[1], encoding="utf-8").read()
names = [n.name for n in ast.parse(src).body if isinstance(n, ast.FunctionDef)]
for name in ("_real_agy_onboarding_is_complete", "_seed_isolated_agy_onboarding_marker", "inject_model_command", "send_interaction_keys_via_tui"):
    assert names.count(name) == 1, (name, names.count(name))
assert names.index("inject_model_command") == names.index("send_interaction_keys_via_tui") - 1
assert "if real_onboarding.is_file():" not in src and "if _real_agy_onboarding_is_complete(real_onboarding):" in src
PYEOF
  [ "$(sha256_file "$b.orig")" = "$(sha256_file "$FIX/omnigent/$ANT/bridge.py")" ] && ok "$order: bridge.py.orig is the release's own file" || no "$order: bridge.py.orig"
  rest=1
  for f in $SIX; do [ "$f" = "$ANT/bridge.py" ] && continue; [ "$(sha256_file "$sp/omnigent/$f")" = "$(golden "$f")" ] || rest=0; done
  [ "$rest" = 1 ] && ok "$order: the other five files are the tested bytes too" || no "$order: another file differs"
  out1="$(run --site-packages "$sp")"; out2="$("$PY" -I -B "$ONBOARDING" --site-packages "$sp" 2>&1)"
  case "$out1" in *"already patched"*) ok "$order: afterwards each patch says already patched (1/2: model switch)";; *) no "$order: model switch says" "$out1";; esac
  case "$out2" in *"already patched"*) ok "$order: ... (2/2: onboarding)";; *) no "$order: onboarding says" "$out2";; esac
done
sp="$(mktree "$WORK/c-onb")"; "$PY" -I -B "$ONBOARDING" --site-packages "$sp" >/dev/null 2>&1
[ "$(sha256_file "$sp/omnigent/$ANT/bridge.py")" = "$BRIDGE_ONBOARDING_ONLY" ] && ok "the onboarding patch alone on the 0.23.0 bridge.py gives its own pinned bytes" || no "onboarding alone" "$(sha256_file "$sp/omnigent/$ANT/bridge.py")"

echo "D. the guards: refuse, write nothing, exit 0 (non-zero with --strict)"
# refuses <name> <expected words> <mutation as a shell command run in the site-packages dir, with $sp set> [version]
refuses() {
  local name="$1" words="$2" mutate="$3" version="${4:-0.23.0}" d
  d="$WORK/d-$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '-')"; sp="$(mktree "$d" "$version")"
  (cd "$sp" && eval "$mutate") || { no "$name: could not build the case" "$mutate"; return; }
  local before out rc rc2
  before="$(snap "$sp")"
  out="$(run --site-packages "$sp")"; rc=$?
  run --site-packages "$sp" --strict >/dev/null; rc2=$?
  if [ "$rc" = 0 ] && [ "$rc2" = 1 ] && [ "$(snap "$sp")" = "$before" ]; then
    case "$out" in *"$words"*) ok "$name: refused, nothing written, exit 0 ($rc2 with --strict)";; *) no "$name: refused, but not for the expected reason" "wanted '$words': $out";; esac
  else no "$name: not refused cleanly" "exit $rc / strict $rc2, tree changed: $([ "$(snap "$sp")" = "$before" ] && echo no || echo yes). $out"; fi
}
for f in runner/app.py runner/native_controls.py host/connect.py runner/model_option_routes.py; do
  refuses "$f changed" "$f is neither the release's own file nor this patch's result" "echo '# local change' >> omnigent/$f"
done
refuses "a foreign models.py" "$ANT/models.py exists and is not this patch's file" "printf 'x = 1\n' > omnigent/$ANT/models.py"
refuses "another inject_model_command" "already has a different inject_model_command" "printf '\n\ndef inject_model_command():\n    pass\n' >> omnigent/$ANT/bridge.py"
refuses "the anchor is gone" "the anchor is not there exactly once" "sed -i.bak 's/^def send_interaction_keys_via_tui(/def send_interaction_keys_via_tui_renamed(/' omnigent/$ANT/bridge.py && rm -f omnigent/$ANT/bridge.py.bak"
refuses "the anchor twice" "the anchor is not there exactly once" "printf '\n\n\ndef send_interaction_keys_via_tui(x):\n    pass\n' >> omnigent/$ANT/bridge.py"
refuses "a helper the function needs is gone" "needs _agy_input_region" "sed -i.bak 's/^def _agy_input_region(/def _agy_input_region_renamed(/' omnigent/$ANT/bridge.py && rm -f omnigent/$ANT/bridge.py.bak"
refuses "bridge.py is not Python" "not patched" "printf 'def broken(:\n' > omnigent/$ANT/bridge.py"
refuses "bridge.py is not UTF-8" "not patched" "printf '\377\376 not utf-8\n' > omnigent/$ANT/bridge.py"
refuses "app.py is missing" "not patched" "rm omnigent/runner/app.py"
refuses "bridge.py is a symlink" "is not a regular file" "mv omnigent/$ANT/bridge.py bridge-real.py && ln -s ../../../bridge-real.py omnigent/$ANT/bridge.py"
refuses "omnigent 0.16.0" "SKIPPING" ":" 0.16.0
refuses "omnigent 0.24.0" "SKIPPING" ":" 0.24.0
refuses "omnigent 0.99.0" "SKIPPING" ":" 0.99.0
refuses "no dist-info" "omnigent unknown is installed" "rm -rf omnigent-*.dist-info"
refuses "two dist-infos" "more than one omnigent-*.dist-info" "mkdir omnigent-0.22.0.dist-info"
# the guards leave every byte alone, and a package that was not touched has no .orig either
sp="$WORK/d-omnigent-0-16-0/lib/python3.12/site-packages"
[ -z "$(find "$sp" -name '*.orig' | head -1)" ] && ok "a refusal leaves no .orig behind" || no "a refusal left an .orig"
sp="$(mktree "$WORK/d-override" 0.99.0)"; out="$(run --site-packages "$sp" --expected-version 0.99.0)"
case "$out" in *"patched omnigent 0.99.0 (6 files)"*) is_golden "$sp" && ok "--expected-version overrides the version gate (the SHA-256 gates still hold)" || no "--expected-version: result";; *) no "--expected-version" "$out";; esac
sp="$(mktree "$WORK/d-override2" 0.99.0)"; echo '# local change' >> "$sp/omnigent/runner/app.py"; out="$(run --site-packages "$sp" --expected-version 0.99.0)"
case "$out" in *"not patched"*) ok "... and a changed file is still refused under it";; *) no "--expected-version with a changed file" "$out";; esac
sp="$(mktree "$WORK/d-strict")"; run --site-packages "$sp" --strict >/dev/null; rc=$?; run --site-packages "$sp" --strict >/dev/null; rc2=$?
run --site-packages "$sp" --check --strict >/dev/null; rc3=$?
[ "$rc" = 0 ] && [ "$rc2" = 0 ] && [ "$rc3" = 0 ] && ok "--strict: a successful patch, an already patched package and --check all exit 0" || no "--strict exit codes" "$rc $rc2 $rc3"
out="$(run --site-packages "$WORK/does-not-exist")"; rc=$?
case "$out" in *"is not a directory"*) [ "$rc" = 0 ] && ok "--site-packages that is not a directory: exit 0 and a message";; *) no "--site-packages that is not a directory" "$out";; esac
run --site-packages "$WORK/does-not-exist" --strict >/dev/null; [ "$?" = 1 ] && ok "... and exit 1 with --strict" || no "--strict on a missing directory"

echo "E. the write: part way, planted names, concurrent runs"
if [ "$(id -u)" = 0 ]; then
  skip "stopped part way: a read-only directory does not stop root"
else
  sp="$(mktree "$WORK/e-ro")"; chmod 555 "$sp/omnigent/runner"
  out="$(run --site-packages "$sp")"; rc=$?
  chmod 755 "$sp/omnigent/runner"
  case "$out" in *"stopped part way"*) [ "$rc" = 0 ] && ok "a read-only runner/ directory: stops part way with a message, exit 0";; *) no "read-only directory" "rc=$rc $out";; esac
  pyt "$sp" <<'PYEOF' && ok "... and every file that was written parses, and app.py is not patched while native_controls.py is not (models.py and bridge.py came first)" || no "a partly patched package does not parse" "$(pyt_err)"
import ast, os, sys
root = os.path.join(sys.argv[1], "omnigent")
for rel in ("harnesses/antigravity_native/models.py", "harnesses/antigravity_native/bridge.py", "runner/native_controls.py", "runner/model_option_routes.py", "host/connect.py", "runner/app.py"):
    path = os.path.join(root, rel)
    if os.path.exists(path):
        ast.parse(open(path, encoding="utf-8").read(), filename=path)
# the first files are written before the failing directory is reached: the package never has app.py patched without the rest
app = open(os.path.join(root, "runner/app.py"), encoding="utf-8").read()
assert "_handle_antigravity_native_model_change" not in app, "app.py was patched although native_controls.py was not"
PYEOF
  [ -z "$(find "$sp" -name '*.patch-tmp' | head -1)" ] && ok "... with no temporary file left" || no "temporary file left after the failure"
  out="$(run --site-packages "$sp")"
  is_golden "$sp" && ok "the next run completes it: the tested bytes in all six files ($(echo "$out" | tail -1 | cut -c1-70))" || no "the next run did not complete the patch" "$out"
  sp="$(mktree "$WORK/e-ro2")"; chmod 555 "$sp/omnigent/runner"; run --site-packages "$sp" --strict >/dev/null; rc=$?; chmod 755 "$sp/omnigent/runner"
  [ "$rc" = 1 ] && ok "--strict: stopping part way is a failure (exit 1)" || no "--strict part way" "rc=$rc"
fi
sp="$(mktree "$WORK/e-link")"; ln -s /etc/hostname "$sp/omnigent/runner/app.py.orig"
out="$(run --site-packages "$sp")"
[ "$(sha256_file "$sp/omnigent/runner/app.py")" = "$(sha256_file "$FIX/omnigent/runner/app.py")" ] && [ "$(readlink "$sp/omnigent/runner/app.py.orig")" = /etc/hostname ] && ok "a symlink where app.py.orig goes: app.py is not written and the link is not followed" || no "symlinked .orig" "$out"
sp="$(mktree "$WORK/e-dangling")"; ln -s "$WORK/e-dangling/nowhere" "$sp/omnigent/host/connect.py.orig"
run --site-packages "$sp" >/dev/null
[ ! -e "$WORK/e-dangling/nowhere" ] && [ "$(sha256_file "$sp/omnigent/host/connect.py")" = "$(sha256_file "$FIX/omnigent/host/connect.py")" ] && ok "a dangling symlink where connect.py.orig goes: nothing is created through it, connect.py is not written" || no "dangling symlinked .orig"
sp="$(mktree "$WORK/e-keep")"; printf 'my own backup\n' > "$sp/omnigent/runner/app.py.orig"
run --site-packages "$sp" >/dev/null
[ "$(cat "$sp/omnigent/runner/app.py.orig")" = "my own backup" ] && is_golden "$sp" && ok "an .orig that is already there is kept as it is" || no "existing .orig was replaced"
sp="$(mktree "$WORK/e-race")"; rm -rf "$sp"
pyt "$PY" "$PATCH" "$FIX" "$WORK/e-race" "${PA_TEST_RACE_ROUNDS:-8}" "$SIX" "$(for f in $SIX; do golden "$f"; done | tr '\n' ' ')" <<'PYEOF' && ok "four concurrent runs, ${PA_TEST_RACE_ROUNDS:-8} rounds: every run exits 0, a reader never sees a partial file, the tested bytes, pristine .orig, nothing left behind" || no "concurrent runs" "$(pyt_err)"
import hashlib, os, shutil, subprocess, sys, threading
py, patch, fix, work, rounds, six, goldens = sys.argv[1:8]
six, goldens, rounds = six.split(), goldens.split(), int(rounds)
want = dict(zip(six, goldens))
def sha(path):
    with open(path, "rb") as h:
        return hashlib.sha256(h.read()).hexdigest()
problems = []
for n in range(rounds):
    sp = os.path.join(work, f"r{n}", "lib", "python3.12", "site-packages")
    os.makedirs(os.path.join(sp, "omnigent-0.23.0.dist-info"))
    shutil.copytree(os.path.join(fix, "omnigent"), os.path.join(sp, "omnigent"))
    with open(os.path.join(sp, "omnigent-0.23.0.dist-info", "METADATA"), "w") as h:
        h.write("Metadata-Version: 2.1\nName: omnigent\nVersion: 0.23.0\n")
    stock = {rel: sha(os.path.join(fix, "omnigent", rel)) for rel in six if rel != "harnesses/antigravity_native/models.py"}
    stop, seen = threading.Event(), []
    def reader():
        while not stop.is_set():
            for rel in six:
                try:
                    digest = sha(os.path.join(sp, "omnigent", rel))
                except FileNotFoundError:
                    continue
                if digest not in (want[rel], stock.get(rel)):
                    seen.append(rel)
    threads = [threading.Thread(target=reader) for _ in range(2)]
    for t in threads: t.start()
    procs = [subprocess.Popen([py, "-I", "-B", patch, "--site-packages", sp], stdout=subprocess.PIPE, stderr=subprocess.STDOUT) for _ in range(4)]
    codes = [p.wait() for p in procs]
    stop.set()
    for t in threads: t.join()
    for p in procs: p.stdout.close()
    if codes != [0, 0, 0, 0]:
        problems.append(f"round {n}: exit codes {codes}")
    if seen:
        problems.append(f"round {n}: a reader saw a partial file: {sorted(set(seen))}")
    for rel in six:
        if sha(os.path.join(sp, "omnigent", rel)) != want[rel]:
            problems.append(f"round {n}: {rel} is not the tested bytes")
        if rel in stock and sha(os.path.join(sp, "omnigent", rel + ".orig")) != stock[rel]:
            problems.append(f"round {n}: {rel}.orig is not pristine")
    left = [name for d, _, files in os.walk(os.path.join(sp, "omnigent")) for name in files if name.endswith(".patch-tmp") or name.startswith(".")]
    if left:
        problems.append(f"round {n}: left behind {left}")
    shutil.rmtree(os.path.join(work, f"r{n}"))
if problems:
    print("; ".join(problems), file=sys.stderr); sys.exit(1)
PYEOF

echo "F. the scope: --tool-dir, PI_AGENT_HOME, the default roots"
own="$WORK/f-own"; other="$WORK/f-other"
mktree "$own/tool" >/dev/null; mktree "$other/tool" >/dev/null
out="$(PI_AGENT_HOME="$own" "$PY" -I -B "$PATCH" --tool-dir "$other/tool" 2>&1)"
[ "$(sha256_file "$other/tool/lib/python3.12/site-packages/omnigent/runner/app.py")" = "$(sha256_file "$FIX/omnigent/runner/app.py")" ] && case "$out" in *"outside PI_AGENT_HOME"*) ok "PI_AGENT_HOME set: an omnigent outside it is not patched, and the log says why";; *) no "scope guard message" "$out";; esac || no "an omnigent outside PI_AGENT_HOME was patched" "$out"
out="$(PI_AGENT_HOME="$own" "$PY" -I -B "$PATCH" --tool-dir "$own/tool" 2>&1)"
case "$out" in *"found omnigent under $own/tool"*"patched omnigent 0.23.0 (6 files)"*) is_golden "$own/tool/lib/python3.12/site-packages" && ok "... and one under it is patched (--tool-dir)" || no "--tool-dir under PI_AGENT_HOME: not the tested bytes";; *) no "--tool-dir under PI_AGENT_HOME" "$out";; esac
out="$("$PY" -I -B "$PATCH" --tool-dir "$other/tool" 2>&1)"
case "$out" in *"patched omnigent 0.23.0 (6 files)"*) ok "PI_AGENT_HOME unset: --tool-dir is patched wherever it is";; *) no "--tool-dir without PI_AGENT_HOME" "$out";; esac
# the default roots are under HOME (a temp directory here); a scoped install must not wander into them
mktree "$HOME/.local/share/uv/tools/omnigent" >/dev/null
out="$(PI_AGENT_HOME="$own" "$PY" -I -B "$PATCH" --tool-dir "$WORK/f-nothing" 2>&1)"; rc=$?
[ "$(sha256_file "$HOME/.local/share/uv/tools/omnigent/lib/python3.12/site-packages/omnigent/runner/app.py")" = "$(sha256_file "$FIX/omnigent/runner/app.py")" ] && [ "$rc" = 0 ] && ok "the default root of the machine's own omnigent is skipped by a scoped install (exit 0)" || no "a scoped install patched the default root" "$out"
out="$("$PY" -I -B "$PATCH" --tool-dir "$WORK/f-nothing" 2>&1)"
case "$out" in *"found omnigent under $HOME/.local/share/uv/tools/omnigent"*"patched omnigent 0.23.0"*) ok "... while an unscoped run falls back to the default root";; *) no "default root fallback" "$out";; esac
rm -rf "$HOME/.local"
out="$("$PY" -I -B "$PATCH" --tool-dir "$WORK/f-empty" 2>&1)"; rc=$?
case "$out" in *"no omnigent install under any of"*) [ "$rc" = 0 ] && ok "no omnigent anywhere: a message and exit 0";; *) no "no omnigent" "rc=$rc $out";; esac
"$PY" -I -B "$PATCH" --tool-dir "$WORK/f-empty" --strict >/dev/null 2>&1; [ "$?" = 1 ] && ok "... exit 1 with --strict" || no "--strict without omnigent"

echo "G. the wiring the patch adds: names resolve"
sp="$(mktree "$WORK/g")"; run --site-packages "$sp" >/dev/null
pyt "$sp/omnigent" <<'PYEOF' && ok "every name that the lazily imported statements (native_controls, model_option_routes, connect) need exists in bridge.py and models.py" || no "a lazily imported name does not exist" "$(pyt_err)"
import ast, os, sys
root = sys.argv[1]
def defined(path):
    names, stack = set(), list(ast.parse(open(path, encoding="utf-8").read()).body)
    while stack:
        node = stack.pop()
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            names.add(node.name)
        elif isinstance(node, (ast.Import, ast.ImportFrom)):
            names.update((a.asname or a.name).split(".")[0] for a in node.names)
        elif isinstance(node, (ast.Assign, ast.AnnAssign, ast.AugAssign)):
            for t in (node.targets if isinstance(node, ast.Assign) else [node.target]):
                names.update(n.id for n in ast.walk(t) if isinstance(n, ast.Name))
        else:
            for field in ("body", "orelse", "finalbody", "handlers"):
                stack.extend(getattr(node, field, None) or [])
    return names
targets = {"omnigent.harnesses.antigravity_native.bridge": defined(os.path.join(root, "harnesses/antigravity_native/bridge.py")),
           "omnigent.harnesses.antigravity_native.models": defined(os.path.join(root, "harnesses/antigravity_native/models.py"))}
checked = 0
for rel in ("runner/native_controls.py", "runner/model_option_routes.py", "host/connect.py", "runner/app.py"):
    for node in ast.walk(ast.parse(open(os.path.join(root, rel), encoding="utf-8").read())):
        if isinstance(node, ast.ImportFrom) and node.module in targets:
            for alias in node.names:
                checked += 1
                assert alias.name in targets[node.module], f"{rel} imports {alias.name} from {node.module}, which does not define it"
assert checked >= 6, f"only {checked} imported names were checked"
PYEOF
pyt "$sp/omnigent" <<'PYEOF' && ok "inject_model_command: every name it uses outside itself is defined in bridge.py (an ast check that does not use the patch's own)" || no "inject_model_command uses a name bridge.py lacks" "$(pyt_err)"
import ast, builtins, os, sys
src = open(os.path.join(sys.argv[1], "harnesses/antigravity_native/bridge.py"), encoding="utf-8").read()
tree = ast.parse(src)
top, stack = set(), list(tree.body)
while stack:
    node = stack.pop()
    if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)): top.add(node.name)
    elif isinstance(node, (ast.Import, ast.ImportFrom)): top.update((a.asname or a.name).split(".")[0] for a in node.names)
    elif isinstance(node, (ast.Assign, ast.AnnAssign, ast.AugAssign)):
        for t in (node.targets if isinstance(node, ast.Assign) else [node.target]): top.update(n.id for n in ast.walk(t) if isinstance(n, ast.Name))
    else:
        for field in ("body", "orelse", "finalbody", "handlers"): stack.extend(getattr(node, field, None) or [])
fn = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == "inject_model_command"]
assert len(fn) == 1
loads, stores = set(), set()
for node in ast.walk(fn[0]):
    if isinstance(node, ast.Name): (loads if isinstance(node.ctx, ast.Load) else stores).add(node.id)
    elif isinstance(node, ast.arg): stores.add(node.arg)
    elif isinstance(node, (ast.FunctionDef, ast.ClassDef)): stores.add(node.name)
    elif isinstance(node, ast.ExceptHandler) and node.name: stores.add(node.name)
free = loads - stores - set(dir(builtins))
assert {"_run_tmux", "_capture_pane", "_wait_for_tmux_info", "_session_alive", "_agy_input_region", "_agy_draft_candidate_lines", "_AGY_IDLE_MARKER", "_AGY_ACTIVE_MARKER", "_TMUX_POLL_INTERVAL_S", "re", "time"} <= free, free
missing = free - top
assert not missing, f"undefined in bridge.py: {sorted(missing)}"
PYEOF
text="$(cat "$sp/omnigent/runner/app.py" "$sp/omnigent/runner/native_controls.py" "$sp/omnigent/runner/model_option_routes.py" "$sp/omnigent/host/connect.py")"
n1="$(grep -c 'handle_antigravity_native_model_change' "$sp/omnigent/runner/native_controls.py")"; n2="$(grep -c '_handle_antigravity_native_model_change' "$sp/omnigent/runner/app.py")"
n3="$(grep -c 'antigravity-model-options' "$sp/omnigent/runner/model_option_routes.py")"; n4="$(grep -c 'harness == "antigravity-native"' "$sp/omnigent/host/connect.py")"
[ "$n1" -ge 3 ] && [ "$n2" -ge 2 ] && [ "$n3" -ge 1 ] && [ "$n4" -ge 1 ] && ok "the four wiring points are there: the runner's handler and its dispatch, the model-options route, the host's answer" || no "wiring points" "$n1 $n2 $n3 $n4"

echo "H. the behaviour of inject_model_command and models.py"
cat > "$WORK/behave_inject.py" <<'PYEOF'
"""inject_model_command against a fake tmux. Usage: behave_inject.py ast <bridge.py> | module <unused>

`ast` runs the function and the helpers it needs, cut out of the patched bridge.py (this needs no Omnigent); `module` imports
the real module (a python that has Omnigent 0.23.0). The tmux seams are replaced either way."""
import ast, re, sys, time
from pathlib import Path

mode, target = sys.argv[1], sys.argv[2]
RULE = "─" * 50
IDLE = "? for shortcuts" + " " * 40 + "Gemini 4 Hydrogen · high"
BUSY = "esc to cancel" + " " * 42 + "Gemini 4 Hydrogen · high"
HIDDEN = "enter to send" + " " * 41 + "Gemini 4 Hydrogen · high"
MODEL, DISPLAY = "gemini-4-hydrogen-low", "Gemini 4 Hydrogen (Low)"
COMMAND = "/model " + MODEL
HEAD = ["", "  Antigravity CLI 1.5.25", "  Gemini 4 Hydrogen (High)", "  /work/session", ""]

def pane(box=">", footer=IDLE, history=(), below=()):
    return "\n".join([*HEAD, *history, RULE, *([box] if isinstance(box, str) else box), RULE, *below, *([footer] if footer else [])]) + "\n"

IDLE_PANE = pane()
PICKER = pane(box="> " + COMMAND, footer=BUSY, below=["> " + DISPLAY + "   " + MODEL, "  ↑/↓ Navigate · enter Select · tab Complete"])
CONFIRMED = pane(history=["> /model", "  ⎿  Model set to " + DISPLAY])
ALREADY = pane(history=["> /model", "  ⎿  Model already set to " + DISPLAY])
STALE = "  ⎿  Model set to " + DISPLAY

def load():
    if mode == "module":
        import omnigent.harnesses.antigravity_native.bridge as bridge
        return vars(bridge)
    source = open(target, encoding="utf-8").read()
    tree = ast.parse(source)
    want_defs = {"_agy_input_region", "_agy_draft_candidate_lines", "_agy_separator_line", "inject_model_command"}
    want_vars = {"_TMUX_POLL_INTERVAL_S", "_AGY_IDLE_MARKER", "_AGY_ACTIVE_MARKER", "_AGY_PASTE_PLACEHOLDER_RE", "_AGY_SEPARATOR_CHAR", "_AGY_BOX_GLYPHS"}
    nodes, found = [], set()
    for node in tree.body:
        if isinstance(node, ast.FunctionDef) and node.name in want_defs:
            nodes.append(node); found.add(node.name)
        elif isinstance(node, (ast.Assign, ast.AnnAssign)):
            names = {t.id for t in (node.targets if isinstance(node, ast.Assign) else [node.target]) if isinstance(t, ast.Name)}
            if names & want_vars:
                nodes.append(node); found |= names & want_vars
    assert found == want_defs | want_vars, f"not found in bridge.py: {sorted((want_defs | want_vars) - found)}"
    namespace = {"re": re, "time": time, "Path": Path, "__name__": "bridge_excerpt"}
    exec(compile(ast.Module(body=nodes, type_ignores=[]), target, "exec"), namespace)
    return namespace

NS = load()

class Scenario:
    """A fake terminal: `states` maps what happened last (idle, typed, entered) to the pane that is shown."""
    def __init__(self, idle, typed=PICKER, entered=CONFIRMED, alive=True):
        self.panes = {"idle": idle, "typed": typed, "entered": entered}
        self.state, self.keys, self.alive, self.info_calls = "idle", [], alive, 0
    def install(self, ns):
        def info(bridge_dir, *, timeout_s):
            self.info_calls += 1
            return {"socket_path": "/fake/socket", "tmux_target": "fake:0.0"}
        def run_tmux(socket_path, *args):
            if args[:1] == ("send-keys",):
                keys = args[args.index("-l") + 1] if "-l" in args else args[-1]
                self.keys.append(("text", keys) if "-l" in args else ("key", keys))
                self.state = "typed" if "-l" in args else "entered"
        ns["_wait_for_tmux_info"] = info
        ns["_session_alive"] = lambda socket_path, target: self.alive
        ns["_capture_pane"] = lambda socket_path, target: self.panes[self.state]
        ns["_run_tmux"] = run_tmux
        ns["_TMUX_POLL_INTERVAL_S"] = 0.01

def call(ns, scenario, model=MODEL, display=DISPLAY, timeout_s=0.3):
    scenario.install(ns)
    try:
        ns["inject_model_command"](Path("/fake/bridge"), model=model, display_name=display, timeout_s=timeout_s)
    except Exception as exc:  # the test looks at the type and the words
        return type(exc).__name__, str(exc)
    return None, ""

TYPED, ENTER = ("text", COMMAND), ("key", "Enter")
problems = []
def expect(label, got, want_kind, want_words, keys, want_keys):
    kind, message = got
    if kind != want_kind or want_words not in message or keys != want_keys:
        problems.append(f"{label}: got {kind} {message!r} with keys {keys}; wanted {want_kind} containing {want_words!r} with keys {want_keys}")

def cases(ns, label):
    s = Scenario(IDLE_PANE); expect(f"{label} a normal switch", call(ns, s), None, "", s.keys, [TYPED, ENTER])
    s = Scenario(IDLE_PANE, entered=ALREADY); expect(f"{label} 'Model already set to' confirms", call(ns, s), None, "", s.keys, [TYPED, ENTER])
    s = Scenario(pane(box="> hello there", footer=HIDDEN)); expect(f"{label} a draft (the idle footer is hidden)", call(ns, s), "RuntimeError", "Clear the text in the Antigravity terminal's input box", s.keys, [])
    s = Scenario(pane(footer=BUSY)); expect(f"{label} a turn is running", call(ns, s), "RuntimeError", "Wait until Antigravity is idle", s.keys, [])
    s = Scenario(pane(box="> draft", footer=BUSY)); expect(f"{label} running with text typed", call(ns, s), "RuntimeError", "Wait until Antigravity is idle", s.keys, [])
    s = Scenario(pane(footer=HIDDEN)); expect(f"{label} no footer, no draft", call(ns, s), "RuntimeError", "Wait until Antigravity is idle", s.keys, [])
    hint = "Auto mode: edits & safe commands auto-approved (shift+tab to cycle)"
    s = Scenario(pane(box=[">", hint])); expect(f"{label} agy's auto-mode hint is not a draft", call(ns, s), None, "", s.keys, [TYPED, ENTER])
    s = Scenario(IDLE_PANE, typed=IDLE_PANE); expect(f"{label} the picker never shows the model", call(ns, s), "RuntimeError", "did not show the requested model choice; no command was submitted", s.keys, [TYPED])
    s = Scenario(IDLE_PANE, typed=pane(box="> " + COMMAND, footer=BUSY)); expect(f"{label} the command typed but no row and no 'enter Select'", call(ns, s), "RuntimeError", "did not show the requested model choice", s.keys, [TYPED])
    s = Scenario(IDLE_PANE, entered=PICKER); expect(f"{label} no confirmation after Enter", call(ns, s), "RuntimeError", "did not confirm the requested model switch", s.keys, [TYPED, ENTER])
    stale = pane(history=[STALE]); stale_picker = pane(box="> " + COMMAND, footer=BUSY, history=[STALE], below=["> " + DISPLAY + "   " + MODEL, "  enter Select"])
    s = Scenario(stale, typed=stale_picker, entered=stale); expect(f"{label} an earlier confirmation does not count", call(ns, s), "RuntimeError", "did not confirm", s.keys, [TYPED, ENTER])
    s = Scenario(stale, typed=stale_picker, entered=pane(history=[STALE, STALE])); expect(f"{label} ... a new one does", call(ns, s), None, "", s.keys, [TYPED, ENTER])
    s = Scenario(IDLE_PANE, alive=False); expect(f"{label} the terminal has exited", call(ns, s), "RuntimeError", "terminal exited", s.keys, [])
    s = Scenario(IDLE_PANE, entered=pane(box="> left over", footer=HIDDEN, history=["  ⎿  Model set to " + DISPLAY])); expect(f"{label} confirmed but the input box is not empty", call(ns, s), "RuntimeError", "did not confirm", s.keys, [TYPED, ENTER])
    for bad in ("", "bad id", "-x", ".hidden", "x;y", "x\ny", "x\n", "a b"):
        s = Scenario(IDLE_PANE); got = call(ns, s, model=bad); expect(f"{label} model id {bad!r}", got, "ValueError", "model id", s.keys, [])
        if s.info_calls: problems.append(f"{label} model id {bad!r}: tmux was asked before the id was checked")
    for bad in ("", "a\x07b", "a\x7fb", "a\nb"):
        s = Scenario(IDLE_PANE); got = call(ns, s, display=bad); expect(f"{label} display name {bad!r}", got, "ValueError", "display name", s.keys, [])
        if s.info_calls: problems.append(f"{label} display name {bad!r}: tmux was asked before the name was checked")
    s = Scenario(IDLE_PANE); expect(f"{label} an id with a path, dots and a colon is a valid id", call(ns, s, model="models/gemini-2.5:pro"), "RuntimeError", "did not show", s.keys, [("text", "/model models/gemini-2.5:pro")])

cases(NS, "the patched function:")

# The CONTROL: the text of 2026-12-05, rebuilt from the patched function by undoing the two corrections of 2026-12-17.
# The same scenarios must show its two bugs, or the scenarios above would not have caught them.
def old_function(ns):
    if mode == "module":
        import inspect
        text = inspect.getsource(ns["inject_model_command"])
    else:
        lines = open(target, encoding="utf-8").read().splitlines(keepends=True)
        node = [n for n in ast.parse("".join(lines)).body if isinstance(n, ast.FunctionDef) and n.name == "inject_model_command"][0]
        text = "".join(lines[node.lineno - 1:node.end_lineno])
    def swap(old, new):
        nonlocal text
        assert text.count(old) == 1, old[:60]
        text = text.replace(old, new)
    swap('''    if _AGY_ACTIVE_MARKER in pane:
        raise RuntimeError("Wait until Antigravity is idle before changing its model.")
''', '''    if _AGY_IDLE_MARKER not in pane or _AGY_ACTIVE_MARKER in pane:
        raise RuntimeError("Wait until Antigravity is idle before changing its model.")
''')
    swap('''    if _AGY_IDLE_MARKER not in pane:
        raise RuntimeError("Wait until Antigravity is idle before changing its model.")
    command =''', '''    command =''')
    swap('''    confirmations = (f"Model set to {display_name}", f"Model already set to {display_name}")''', '''    confirmations = (f"Model set to {display_name}",)''')
    old = dict(ns); exec(compile(text, "<the text of 2026-12-05>", "exec"), old)
    return old

control = old_function(NS)
s = Scenario(pane(box="> hello there", footer=HIDDEN)); got = call(control, s)
if not (got[0] == "RuntimeError" and "Wait until Antigravity is idle" in got[1] and s.keys == []):
    problems.append(f"control: the 12-05 text should report a draft as 'busy', got {got}")
s = Scenario(IDLE_PANE, entered=ALREADY); got = call(control, s)
if not (got[0] == "RuntimeError" and "did not confirm" in got[1]):
    problems.append(f"control: the 12-05 text should reject 'Model already set to', got {got}")
s = Scenario(IDLE_PANE); got = call(control, s)
if got[0] is not None:
    problems.append(f"control: the 12-05 text should still switch normally, got {got}")

if problems:
    print("\n".join(problems)); sys.exit(1)
print("ok")
PYEOF
sp="$(mktree "$WORK/h")"; run --site-packages "$sp" >/dev/null
out="$("$PY" -I -B "$WORK/behave_inject.py" ast "$sp/omnigent/$ANT/bridge.py" 2>&1)" && ok "inject_model_command (cut out of the patched bridge.py, fake tmux, synthetic panes): the scenarios, and the control of 2026-12-05 shows the two bugs the corrections fixed" || no "inject_model_command behaviour" "$out"

cat > "$WORK/behave_models.py" <<'PYEOF'
"""models.py against a fake `agy models`. Usage: behave_models.py <models.py> <work dir> [module]"""
import importlib.util, os, stat, sys, types
path, work = sys.argv[1], sys.argv[2]
count_file, out_file, code_file = (os.path.join(work, n) for n in ("count", "out", "code"))
fake = os.path.join(work, "agy")
with open(fake, "w") as h:
    h.write('#!/bin/sh\necho x >> "%s"\n[ "$1" = models ] || exit 9\ncat "%s"\nexit "$(cat "%s")"\n' % (count_file, out_file, code_file))
os.chmod(fake, os.stat(fake).st_mode | stat.S_IXUSR)
launch = types.ModuleType("omnigent.harnesses.antigravity_native.launch")
launch.agy_binary_path = lambda: fake
if len(sys.argv) > 3:   # the real package: only the one name is replaced
    import omnigent.harnesses.antigravity_native.models as models
    models.agy_binary_path = launch.agy_binary_path
else:
    sys.modules["omnigent.harnesses.antigravity_native.launch"] = launch
    spec = importlib.util.spec_from_file_location("models_under_test", path)
    models = importlib.util.module_from_spec(spec); spec.loader.exec_module(models)
def agy(stdout, code=0):
    with open(out_file, "w", encoding="utf-8") as h: h.write(stdout)
    with open(code_file, "w") as h: h.write(str(code))
def runs():
    return sum(1 for _ in open(count_file)) if os.path.exists(count_file) else 0
problems = []
def check(label, condition, detail=""):
    if not condition: problems.append(f"{label}: {detail}")
SAMPLE = ("gemini-4-hydrogen-high\tGemini 4 Hydrogen (High)\ngemini-4-hydrogen-xhigh\tGemini 4 Hydrogen (XHigh)\n"
          "gemini-4-hydrogen-medium\tGemini 4 Hydrogen (Medium)\ngemini-4-hydrogen-low\tGemini 4 Hydrogen (Low)\n")
def fresh():
    models._model_options_cache.clear()
    if os.path.exists(count_file): os.remove(count_file)
def fails(label, stdout, code, words):
    fresh(); agy(stdout, code)
    try:
        models.list_antigravity_cli_model_options(now=1000.0)
    except RuntimeError as exc:
        check(label, words in str(exc), str(exc))
    else:
        problems.append(f"{label}: no error")
    check(label + " (not cached)", not models._model_options_cache)

fresh(); agy(SAMPLE)
rows = models.list_antigravity_cli_model_options(now=1000.0)
check("the sample of agy 1.5.25", [r["id"] for r in rows] == ["gemini-4-hydrogen-high", "gemini-4-hydrogen-xhigh", "gemini-4-hydrogen-medium", "gemini-4-hydrogen-low"], rows)
check("display names", rows[3]["displayName"] == "Gemini 4 Hydrogen (Low)" and rows[3]["model"] == rows[3]["id"], rows[3])
check("no row is a default (the CLI does not say)", all(r["isDefault"] is False for r in rows), rows)
fresh(); agy("\x1b[1mgemini-a\x1b[0m\t\x1b[32mGemini A\x1b[0m\nno tab here\n\tno id\nbad id\tBad\nhas.ctl\tName\x07\nGemini-B:1/x\tB\ngemini-a\tDuplicate\n")
rows = models.list_antigravity_cli_model_options(now=1000.0)
check("escape codes removed; rows without a tab, an id or a clean name skipped; duplicates keep the first", [(r["id"], r["displayName"]) for r in rows] == [("gemini-a", "Gemini A"), ("Gemini-B:1/x", "B")], rows)
fails("no usable row", "Fetching available models...\nnothing\n", 0, "returned no usable model choices")
fails("a failing agy", SAMPLE, 3, "failed with code 3")
fresh(); agy(SAMPLE); a = models.list_antigravity_cli_model_options(now=1000.0)
b = models.list_antigravity_cli_model_options(now=1030.0)
check("a second call within 60 s is served from the cache", runs() == 1 and a == b, runs())
a[0]["displayName"] = "changed by the caller"
check("... as a copy: the caller cannot change the cache", models.list_antigravity_cli_model_options(now=1031.0)[0]["displayName"] == "Gemini 4 Hydrogen (High)")
models.list_antigravity_cli_model_options(now=1061.0)
check("after 60 s agy is asked again", runs() == 2, runs())
agy(SAMPLE, 5)
try:
    models.list_antigravity_cli_model_options(now=1200.0)
    problems.append("an error after the cache expired was hidden")
except RuntimeError:
    pass
agy(SAMPLE, 0)
check("a failure is not cached: the next call asks again and succeeds", len(models.list_antigravity_cli_model_options(now=1201.0)) == 4)
fresh(); os.rename(fake, fake + ".gone")
try:
    models.list_antigravity_cli_model_options(now=1000.0)
    problems.append("a missing agy did not raise")
except RuntimeError as exc:
    check("agy cannot be started", "Could not run 'agy models'" in str(exc), str(exc))
if problems:
    print("\n".join(problems)); sys.exit(1)
print("ok")
PYEOF
mkdir -p "$WORK/h-models"
out="$("$PY" -I -B "$WORK/behave_models.py" "$sp/omnigent/$ANT/models.py" "$WORK/h-models" 2>&1)" && ok "models.py (fake 'agy models'): the 1.5.25 sample, escape codes, bad rows, duplicates, errors, the 60 s cache and its copies" || no "models.py behaviour" "$out"

echo "I. the real package, when there is a python that has it"
if [ -z "${PA_TEST_OMNIGENT_PYTHON:-}" ]; then
  skip_real "PA_TEST_OMNIGENT_PYTHON is not set (a python with omnigent 0.23.0 and its dependencies): the patched package is not imported for real"
else
  RPY="$PA_TEST_OMNIGENT_PYTHON"
  ver="$("$RPY" -I -c 'import importlib.metadata as m; print(m.version("omnigent"))' 2>&1)"
  pkg="$("$RPY" -I -c 'import importlib.util, os; print(os.path.dirname(importlib.util.find_spec("omnigent").origin))' 2>&1)"
  if [ "$ver" != 0.23.0 ] || [ ! -d "$pkg" ]; then skip_real "PA_TEST_OMNIGENT_PYTHON has omnigent '$ver', not 0.23.0"
  else
    # a full copy of the package, the five files back to the release's own bytes, the new file removed: the patch starts from stock
    r="$WORK/i/sp"; mkdir -p "$r/omnigent-0.23.0.dist-info"; cp -R "$pkg" "$r/omnigent"
    printf 'Metadata-Version: 2.1\nName: omnigent\nVersion: 0.23.0\n' > "$r/omnigent-0.23.0.dist-info/METADATA"
    find "$r/omnigent" -name '__pycache__' -prune -exec rm -rf {} + 2>/dev/null; find "$r/omnigent" -name '*.orig' -delete
    for f in $FIVE; do cp "$FIX/omnigent/$f" "$r/omnigent/$f"; done; rm -f "$r/omnigent/$ANT/models.py"
    for order in "onboarding model-switch" "model-switch onboarding"; do
      for which in $order; do
        if [ "$which" = onboarding ]; then "$PY" -I -B "$ONBOARDING" --site-packages "$r" >/dev/null 2>&1; else run --site-packages "$r" >/dev/null; fi
      done
      [ "$(sha256_file "$r/omnigent/$ANT/bridge.py")" = "$BRIDGE_BOTH" ] || no "real package, $order: bridge.py is not the pinned bytes"
      # back to stock for the second order
      for f in $FIVE; do cp "$FIX/omnigent/$f" "$r/omnigent/$f"; rm -f "$r/omnigent/$f.orig"; done; rm -f "$r/omnigent/$ANT/models.py"
    done
    run --site-packages "$r" >/dev/null; "$PY" -I -B "$ONBOARDING" --site-packages "$r" >/dev/null 2>&1
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B -c '
import omnigent, sys
assert omnigent.__file__.startswith(sys.argv[1]), omnigent.__file__
import omnigent.runner.app, omnigent.host.connect, omnigent.runner.native_controls, omnigent.runner.model_option_routes
import omnigent.harnesses.antigravity_native.bridge as bridge, omnigent.harnesses.antigravity_native.models as models
assert callable(bridge.inject_model_command) and callable(models.list_antigravity_cli_model_options)
print("imports", len(sys.modules))' "$r" 2>&1)"
    case "$out" in imports*) ok "the patched copy of the real omnigent 0.23.0 imports (runner.app, host.connect, native_controls, model_option_routes, bridge, models)";; *) no "the patched real package does not import" "$out";; esac
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B "$WORK/behave_inject.py" module x 2>&1)" && ok "inject_model_command on the REAL module: the same scenarios and the control" || no "inject_model_command on the real module" "$out"
    mkdir -p "$WORK/i-models"
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B "$WORK/behave_models.py" x "$WORK/i-models" module 2>&1)" && ok "models.py on the real package (only agy_binary_path replaced)" || no "models.py on the real package" "$out"
  fi
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
