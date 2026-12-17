#!/bin/bash
# The Omnigent host can list and switch the model of an Antigravity conversation (docs/OMNIGENT-PATCHES.md).
#
# Why this exists. Omnigent 0.23.0 starts an Antigravity conversation on the model chosen on the page, but cannot list agy's
# models afterwards or change them (docs/OPERATIONS-GOTCHAS.md section 28): the host answers "model options are unsupported
# for harness 'antigravity-native'" and a model change is not forwarded to agy. rootfs/bin/omnigent-agy-model-switch-patch.py
# adds that on the host side. It changes six files of the Omnigent package, so the test is about it being exactly right.
#
#   A  the fixtures are the release's own bytes (tests/fixtures/omnigent-0.23.0), and the patch's tables agree with them and
#      with the pinned hashes of the result (four files are the bytes of the 0.23.0 test bed of 2026-12-17; bridge.py and
#      native_controls.py are those of the rewrite of 2026-12-18, which was not run on a test bed)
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
#   H  the behaviour. inject_model_command driven against a fake agy terminal on a fake clock (a screen built from what was
#      captured from agy 1.5.25 and from the strings of its binary): the input box before the command (empty, agy's own mode
#      hints also wrapped over rows in a narrow pane, somebody's text, a paste placeholder), the list (never shown, another
#      row highlighted, only the requested row, ids that are the end or start of other ids), the answer (the requested model,
#      another model, "already set", a wrapped name, a stale answer, scroll-off), the two waits and the bound of the whole call,
#      and the taking-out of what was typed on every failure before Enter (and after Enter when the command is still in the
#      box), with Escape for a list that stays open and an honest message when nothing works. The text of 2026-12-17
#      (tests/fixtures/agy-inject-model-command.2026-12-17.py) is the CONTROL: these scenarios must catch it. The runner's
#      handler cut out of the patched native_controls.py: a refusal's reason, status and code reach the caller, a refusal that
#      waits for the person says so, every other error keeps the generic answer. models.py against a fake `agy models`
#      (tabs, escape codes, duplicates, errors, the 60 s cache)
#   I  with PA_TEST_OMNIGENT_PYTHON (a python that has Omnigent 0.23.0 and its dependencies): the patched copy of the real
#      package imports, and the scenarios of H run again on the real bridge module and in the namespace of the real
#      native_controls module (real JSONResponse, Response, httpx, asyncio and logger). Skipped on a machine without it; a
#      FAILURE where CI is set or PA_TEST_REQUIRE_REAL=1 (the CI job builds that environment: tests/ci-real-environment.sh)
#
#   tests/omnigent-agy-model-switch-patch.sh
#
# Hermetic and offline: temp directories only (about 1 MB a tree, the five files of tests/fixtures/omnigent-0.23.0); nothing
# outside them is touched, HOME is a temp directory too, and no agy, tmux or Omnigent is started. The terminal of section H is
# a fake in Python; no tmux runs.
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

# The files of the tested patch, in the order the patch writes them, and the SHA-256 of what each must become. models.py,
# model_option_routes.py, connect.py and app.py are the bytes that were run on the 0.23.0 test bed on 2026-12-17. bridge.py and
# native_controls.py are the bytes of the rewrite of 2026-12-18 (the box before the command, the highlighted row, the model named
# in agy's answer, the waits, the clearing, the reasons the runner returns): written and checked by AI against a fake agy terminal
# and the import of the real package, NOT run on a test bed. The patch's data is checked against these, not against itself.
ANT=harnesses/antigravity_native
SIX="$ANT/models.py $ANT/bridge.py runner/native_controls.py runner/model_option_routes.py host/connect.py runner/app.py"
FIVE="$ANT/bridge.py runner/native_controls.py runner/model_option_routes.py host/connect.py runner/app.py"
golden() { case "$1" in
  "$ANT/models.py")                  echo b27d0ddbdca6008f5790bb31acb5fb516231e0dcb7f0c55b678fb58c6b9332f2;;
  "$ANT/bridge.py")                  echo 8fd076212cf167b63ea6812ec5761a1f4cf6af8d537c022f8072deac6a17649f;;
  runner/native_controls.py)         echo b4ad17cffc42f0da35ee88e411c27200af8f32be80b1420e840e347ddcc8c6c8;;
  runner/model_option_routes.py)     echo 64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972;;
  host/connect.py)                   echo cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c;;
  runner/app.py)                     echo 93ff11daf58d3e48aca97a3df5b3e8a32b4be79d81ae3d5a849f96027c61f6ce;;
esac; }
# bridge.py after BOTH patches (either order), and after the onboarding patch alone
BRIDGE_BOTH=df99da29ab35edd91e00ed23d392187e70f3a2b43daed6f17926fb35e76dc36f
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
assert {"_run_tmux", "_capture_pane", "_wait_for_tmux_info", "_session_alive", "_agy_input_region", "_agy_draft_candidate_lines", "_agy_separator_line", "_AGY_IDLE_MARKER", "_AGY_ACTIVE_MARKER", "_TMUX_POLL_INTERVAL_S", "re", "time"} <= free, free
missing = free - top
assert not missing, f"undefined in bridge.py: {sorted(missing)}"
PYEOF
text="$(cat "$sp/omnigent/runner/app.py" "$sp/omnigent/runner/native_controls.py" "$sp/omnigent/runner/model_option_routes.py" "$sp/omnigent/host/connect.py")"
n1="$(grep -c 'handle_antigravity_native_model_change' "$sp/omnigent/runner/native_controls.py")"; n2="$(grep -c '_handle_antigravity_native_model_change' "$sp/omnigent/runner/app.py")"
n3="$(grep -c 'antigravity-model-options' "$sp/omnigent/runner/model_option_routes.py")"; n4="$(grep -c 'harness == "antigravity-native"' "$sp/omnigent/host/connect.py")"
[ "$n1" -ge 3 ] && [ "$n2" -ge 2 ] && [ "$n3" -ge 1 ] && [ "$n4" -ge 1 ] && ok "the four wiring points are there: the runner's handler and its dispatch, the model-options route, the host's answer" || no "wiring points" "$n1 $n2 $n3 $n4"

echo "H. the behaviour of inject_model_command and models.py"
cat > "$WORK/behave_inject.py" <<'PYEOF'
"""inject_model_command against a fake agy terminal. Usage: behave_inject.py ast <bridge.py> <old text> | module x <old text>

`ast` runs the function and the helpers it needs, cut out of the patched bridge.py (this needs no Omnigent); `module` imports the
real module (a python that has Omnigent 0.23.0). The tmux seams and the clock are replaced either way. The clock moves only when
the code sleeps, so a five second wait costs nothing and no scenario can flake.

The fake terminal is not agy. It is built from what was captured from agy 1.5.25 (the idle input box between two rules with the
notice block above it, the slash menu BELOW the box with the selected row marked "> ", the other rows indented, a blank row, the
key hint "enter Select" and the "esc to cancel" footer, and the transcript rows "> /model" and "  ⎿  Model set to <name>") and from
the strings of the agy binary (the four mode hints). What agy draws for the list of `/model <id>` itself (assumed: the same list
under the box), whether it wraps or cuts a long row, and how it reacts to Home, kill-to-end and Escape were not captured; the
scenarios that depend on that say so."""
import ast, inspect, re, sys, types
from pathlib import Path

mode, target, old_path = sys.argv[1], sys.argv[2], sys.argv[3]
HINTS = {  # the strings of the agy 1.5.25 binary; Default mode draws none
    "auto": "Auto mode: edits & safe commands auto-approved (shift+tab to cycle)",
    "plan": "Plan mode: research & plan only (shift+tab to cycle)",
    "accept": "Accept-edits mode: file edits auto-approved (shift+tab to cycle)",
    "best-of-n": "Best-of-N mode: parallel arms, /model to pick models (shift+tab to cycle)",
}
HIGH, LOW, HELIUM = ("gemini-4-hydrogen-high", "Gemini 4 Hydrogen (High)"), ("gemini-4-hydrogen-low", "Gemini 4 Hydrogen (Low)"), ("gemini-4-helium", "Gemini 4 Helium")
MODELS = [HIGH, LOW, HELIUM]
MODEL, DISPLAY = LOW
COMMAND = "/model " + MODEL
KEYHINT = "  ↑/↓ Navigate · enter Select · tab Complete"
TYPED, ENTER = ("text", COMMAND), ("key", "Enter")
CLEAR = [("key", "C-a"), ("key", "C-k")]


class Clock:
    now = 1000.0
    def monotonic(self):
        return self.now
    def sleep(self, seconds):
        self.now += seconds


def wrap(text, width, style="word", indent=2):
    """Break text into rows of at most `width` characters: at spaces with a hanging indent (word), or anywhere (char)."""
    rows, rest = [], text
    while len(rest) > width:
        if style == "word":
            cut = rest.rfind(" ", 1, width + 1)
            if cut <= 0:
                cut = width
            rows.append(rest[:cut].rstrip())
            rest = " " * indent + rest[cut:].lstrip()
        else:
            rows.append(rest[:width])
            rest = rest[width:]
    rows.append(rest)
    return rows


class FakeAgy:
    """The screen of agy: transcript, notice, input box, list under the box, footer; and what the keys do to them."""
    def __init__(self, clock, *, width=80, wrap_style="word", hint=None, hint_after_clear=False, box="", busy=False, history=(), history_rows=40,
                 menu_delay=0.0, answer_delay=0.0, marker=True, selected=0, menu_models=None, filter_menu=True, ctrl_keys=True,
                 escape_closes_menu=True, sticky_menu=False, enter_lost=False, applies=None, answer_style="set", answer_text=None, alive=True,
                 info_wait=0.0, info_error=None, footer_hidden=False, current=HIGH[1], show_hint_line=True, fail_on=None, box_after_enter="", answers_before=(), menu_above=False):
        self.__dict__.update(locals())
        del self.__dict__["self"], self.__dict__["clock"]
        self.clock = clock
        self.history = list(history)
        self.menu_models = list(MODELS if menu_models is None else menu_models)
        self.cursor, self.typed_at, self.menu_open, self.touched = len(box), None, False, bool(box)
        self.pending, self.keys, self.info_calls, self.applied = None, [], 0, []

    def menu(self):
        """The rows of the list under the box (None: no list is open)."""
        if not self.menu_open or self.typed_at is None or self.clock.now - self.typed_at < self.menu_delay:
            return None
        if self.box.startswith("/model "):
            wanted = self.box[len("/model "):]
            return [row for row in self.menu_models if not self.filter_menu or wanted in row[0]]
        return list(self.menu_models) if self.sticky_menu else None

    def render(self):
        if self.pending and self.clock.now >= self.pending[0]:
            self.history.extend(self.pending[1]); self.pending = None
        out = ["", "  Antigravity CLI 1.5.25", f"  {self.current}", "  /work/session", ""]
        for line in self.history[-self.history_rows:]:
            out.extend(wrap(line, self.width, "word", 5))
        out += [" ┃ Upgrade to Antigravity CLI 9.9.9", " ┃ esc to dismiss"]
        rule = "─" * self.width
        rows = self.menu()
        listing = []
        if rows:
            for index, (model_id, display) in enumerate(rows):
                listing += wrap(("> " if self.marker and index == self.selected else "  ") + f"{display}   {model_id}", self.width, self.wrap_style)
            listing.append("")
            if self.show_hint_line:
                listing += wrap(KEYHINT, self.width, self.wrap_style)
        if self.menu_above:
            out += listing                                       # an assumption: the list drawn above the box instead of under it
        out.append(rule)
        if self.box:
            out += wrap("> " + self.box, self.width, self.wrap_style)
        elif self.hint and (self.hint_after_clear or not self.touched):
            out += wrap("> " + self.hint, self.width, self.wrap_style)
        else:
            out.append(">")
        out.append(rule)
        if not self.menu_above:
            out += listing
        tail = ("auto · " if self.hint and "Auto" in self.hint else "") + "Gemini 4 Hydrogen · high"
        if rows is not None or self.busy or self.pending:
            out.append("esc to cancel" + " " * 40 + tail)        # a list is open, or agy is working
        elif self.footer_hidden or self.box:
            out.append("enter to send" + " " * 40 + tail)         # agy hides its idle footer while the box holds text
        else:
            out.append("? for shortcuts" + " " * 40 + tail)
        return "\n".join(out) + "\n"

    def key(self, literal, value):
        self.keys.append(("text" if literal else "key", value))
        if literal:
            self.box = self.box[:self.cursor] + value + self.box[self.cursor:]
            self.cursor += len(value); self.typed_at = self.clock.now; self.touched = True
            self.menu_open = self.menu_open or self.box.startswith("/")
        elif value == "C-a" and self.ctrl_keys:
            self.cursor = 0
        elif value == "C-k" and self.ctrl_keys:
            self.box = self.box[:self.cursor]
            self.menu_open = self.menu_open and (self.sticky_menu or self.box.startswith("/"))
        elif value == "Escape" and self.escape_closes_menu:
            self.menu_open = False
        elif value == "Enter":
            self.enter()

    def enter(self):
        rows = self.menu()
        if self.enter_lost or not self.box.startswith("/model"):
            return
        picked = self.applies or (rows[min(self.selected, len(rows) - 1)][1] if rows else None)
        self.history.append("> /model")
        self.box, self.cursor, self.menu_open = self.box_after_enter, len(self.box_after_enter), False
        if picked is None:
            self.pending = (self.clock.now + self.answer_delay, ["  ⎿  Unknown model"]); return
        verb = "already set" if picked == self.current or self.answer_style == "already" else "set"
        self.current = picked; self.applied.append(picked)
        rows = [*self.answers_before, *wrap("  ⎿  " + (self.answer_text or f"Model {verb} to {picked}"), self.width, "word", 5)]
        self.pending = (self.clock.now + self.answer_delay, rows)

    def install(self, ns, clock):
        def info(bridge_dir, *, timeout_s):
            self.info_calls += 1
            if self.info_error:
                raise RuntimeError(self.info_error)
            clock.sleep(self.info_wait)
            return {"socket_path": "/fake/socket", "tmux_target": "fake:0.0"}
        def run_tmux(socket_path, *args):
            if self.fail_on and self.fail_on(args):
                raise RuntimeError("tmux command failed (rc=1): can't find pane")
            if args[:1] == ("send-keys",):
                self.key("-l" in args, args[args.index("-l") + 1] if "-l" in args else args[-1])
        ns["_wait_for_tmux_info"] = info
        ns["_session_alive"] = lambda socket_path, tmux_target: self.alive
        ns["_capture_pane"] = lambda socket_path, tmux_target: self.render()
        ns["_run_tmux"] = run_tmux
        ns["_TMUX_POLL_INTERVAL_S"] = 0.2
        ns["time"] = types.SimpleNamespace(monotonic=clock.monotonic, sleep=clock.sleep)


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
    namespace = {"re": re, "Path": Path, "__name__": "bridge_excerpt"}
    exec(compile(ast.Module(body=nodes, type_ignores=[]), target, "exec"), namespace)
    return namespace


class Got:
    def __init__(self, error, took, agy):
        self.kind = None if error is None else type(error).__name__
        self.message = "" if error is None else str(error)
        self.info = getattr(error, "agy_model_switch", None)
        self.took, self.agy, self.keys = took, agy, list(agy.keys)


def call(ns, agy, clock, model=MODEL, display=DISPLAY, timeout_s=5.0, confirm_timeout_s=5.0):
    saved = ns.get("time")
    agy.install(ns, clock)
    function = ns["inject_model_command"]
    kwargs = {"model": model, "display_name": display, "timeout_s": timeout_s}
    if "confirm_timeout_s" in inspect.signature(function).parameters:
        kwargs["confirm_timeout_s"] = confirm_timeout_s
    started, error = clock.now, None
    try:
        function(Path("/fake/bridge"), **kwargs)
    except Exception as exc:  # the test looks at the type and the words
        error = exc
    finally:
        if saved is not None:
            ns["time"] = saved
    return Got(error, clock.now - started, agy)


OUTCOMES = []   # (tag, label, what was wrong with the behaviour, what was wrong with the attributes) of the run that is on
def check(ns, label, tag, kw=None, call_kw=None, *, ok=False, reason=None, status=None, code=None, person=None, words=(), notwords=(),
          keys=None, max_took=None, min_took=None, box=None):
    clock = Clock(); agy = FakeAgy(clock, **(kw or {}))
    got = call(ns, agy, clock, **(call_kw or {}))
    behaviour, attributes = [], []
    if ok and got.kind is not None:
        behaviour.append(f"wanted success, got {got.kind}: {got.message!r}")
    if not ok and got.kind != "RuntimeError":
        behaviour.append(f"wanted a RuntimeError, got {got.kind}: {got.message!r}")
    if not ok and got.kind == "RuntimeError":
        behaviour += [f"message lacks {w!r}: {got.message!r}" for w in words if w not in got.message]
        behaviour += [f"message has {w!r}: {got.message!r}" for w in notwords if w in got.message]
        for name, want, have in (("reason", reason, (got.info or {}).get("reason")), ("status", status, (got.info or {}).get("status")),
                                 ("code", code, (got.info or {}).get("code"))):
            if want is not None and have != want:
                attributes.append(f"wanted {name} {want!r}, got {have!r} ({got.message!r})")
        if person is not None and bool((got.info or {}).get("person")) != person:
            attributes.append(f"wanted person={person}, got {(got.info or {}).get('person')}")
        if reason is None and got.info is not None and tag == "generic":
            attributes.append(f"wanted the generic error, got {got.info}")
    if keys is not None and got.keys != keys:
        behaviour.append(f"keys {got.keys} != {keys}")
    if max_took is not None and got.took > max_took:
        behaviour.append(f"took {got.took:.1f} s on the fake clock, more than {max_took}")
    if min_took is not None and got.took < min_took:
        behaviour.append(f"took {got.took:.1f} s on the fake clock, less than {min_took}")
    if box is not None and agy.box != box:
        behaviour.append(f"the input box holds {agy.box!r}, wanted {box!r}")
    OUTCOMES.append((tag, label, behaviour, attributes))
    return got, agy


def cases(ns):
    c = lambda *a, **k: check(ns, *a, **k)
    # ---- what was there before and stays (tag "kept")
    c("a normal switch", "kept", {}, ok=True, keys=[TYPED, ENTER])
    c("'Model already set to' confirms", "kept", {"current": DISPLAY}, ok=True, keys=[TYPED, ENTER])
    c("a draft (the idle footer is hidden) is refused, nothing is typed, the person is asked to clear it", "kept", {"box": "hello there", "footer_hidden": True},
      reason="input_not_empty", status=409, code="antigravity_native_input_not_empty", person=True, words=["Clear the text in the Antigravity terminal's input box"], keys=[], box="hello there")
    c("a turn is running", "kept", {"busy": True}, reason="busy", status=409, code="session_busy", person=False, words=["Wait until Antigravity is idle"], keys=[])
    c("running with text typed: still busy", "kept", {"box": "draft", "busy": True}, reason="busy", words=["Wait until Antigravity is idle"], keys=[])
    c("no footer and no draft: not idle", "kept", {"footer_hidden": True}, reason="busy", words=["Wait until Antigravity is idle"], keys=[])
    c("the terminal has exited", "kept", {"alive": False}, reason="terminal_exited", status=503, code="antigravity_native_terminal_exited", words=["terminal exited"], keys=[])
    c("the terminal was never advertised", "kept", {"info_error": "antigravity-native tmux target was not advertised within 5s"}, reason="terminal_unavailable", status=503, words=["not advertised"], keys=[])
    for bad in ("", "bad id", "-x", ".hidden", "x;y", "x\ny", "x\n", "a b"):
        clock = Clock(); agy = FakeAgy(clock); got = call(ns, agy, clock, model=bad)
        OUTCOMES.append(("kept", f"model id {bad!r}", [] if (got.kind == "ValueError" and "model id" in got.message and got.keys == [] and agy.info_calls == 0)
                         else [f"got {got.kind} {got.message!r}, keys {got.keys}, tmux asked {agy.info_calls} times"], []))
    for bad in ("", "a\x07b", "a\x7fb", "a\nb"):
        clock = Clock(); agy = FakeAgy(clock); got = call(ns, agy, clock, display=bad)
        OUTCOMES.append(("kept", f"display name {bad!r}", [] if (got.kind == "ValueError" and "display name" in got.message and got.keys == [] and agy.info_calls == 0)
                         else [f"got {got.kind} {got.message!r}, keys {got.keys}, tmux asked {agy.info_calls} times"], []))

    # ---- the input box before the command: nothing, one of agy's own hints (also wrapped), or somebody's text
    for name, hint in HINTS.items():
        c(f"agy's {name} hint is not text (80 columns)", "hint-modes", {"hint": hint}, ok=True, keys=[TYPED, ENTER])
    short = ("g-low", "G Low")   # a short row, so that the list still fits on one row of a narrow pane
    for width in (70, 69, 60, 48, 40, 30):
        for style in ("word", "char"):
            c(f"the auto hint over {width} columns ({style} wrap) is not text", "wrapped-hint", {"hint": HINTS["auto"], "width": width, "wrap_style": style, "menu_models": [short]},
              {"model": short[0], "display": short[1]}, ok=True, keys=[("text", "/model g-low"), ENTER])
    for style in ("word", "char"):
        c(f"the best-of-n hint over 60 columns ({style} wrap) is not text", "wrapped-hint", {"hint": HINTS["best-of-n"], "width": 60, "wrap_style": style, "menu_models": [short]},
          {"model": short[0], "display": short[1]}, ok=True, keys=[("text", "/model g-low"), ENTER])
        long_id = "model-" + "x" * 24
        c(f"the command itself wraps over two rows (38 columns, {style} wrap)", "wrapped-hint", {"width": 38, "wrap_style": style, "menu_models": [(long_id, "X")]},
          {"model": long_id, "display": "X"}, ok=True, keys=[("text", "/model " + long_id), ENTER])
    c("a mode a later agy adds (the same shape) is not text", "hint-modes", {"hint": "Bypass mode: every action auto-approved (shift+tab to cycle)", "width": 60}, ok=True, keys=[TYPED, ENTER])
    c("a hint in the transcript above the box is not the box", "kept", {"history": [HINTS["auto"], "> " + HINTS["plan"]]}, ok=True, keys=[TYPED, ENTER])
    texts = ["hello", "Auto mode", "Auto mode: edits", HINTS["auto"] + " please", "please " + HINTS["plan"], "Notes: remember (shift+tab to cycle)", "Plan",
             HINTS["auto"] + " " + "(shift+tab to cycle)", "[Pasted text #1 +12 lines]", "please fix the failing test in the repository root folder tonight and report back"]
    for text in texts:
        for width in (80, 40):
            c(f"text {text[:30]!r} over {width} columns is refused and left alone", "text", {"box": text, "footer_hidden": True, "width": width, "hint": HINTS["auto"]},
              reason="input_not_empty", status=409, person=True, keys=[], box=text)

    # ---- the list: shown, and the right row highlighted (or alone) before Enter
    c("the list never shows: nothing is submitted and the typed command is taken out", "clear", {"menu_delay": 99.0}, reason="picker_not_shown", status=503, code="antigravity_native_picker_not_shown",
      words=["did not show the requested model choice; no command was submitted"], notwords=["could not be removed"], keys=[TYPED, *CLEAR], box="", max_took=5.0 + 2.8)
    c("... with agy's hint in the box before", "clear", {"menu_delay": 99.0, "hint": HINTS["auto"]}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("... and agy draws the hint again after the clear", "clear", {"menu_delay": 99.0, "hint": HINTS["auto"], "hint_after_clear": True}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("... and the hint wrapped over rows comes back", "clear", {"menu_delay": 99.0, "hint": HINTS["auto"], "hint_after_clear": True, "width": 60}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("the list has no row of this model", "clear", {"menu_models": [HIGH, HELIUM], "filter_menu": False}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("the key hint 'enter Select' is missing", "clear", {"show_hint_line": False}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("the list comes slowly (4.4 s), inside the wait", "deadline", {"menu_delay": 4.4}, ok=True, keys=[TYPED, ENTER])
    c("ANOTHER row is highlighted: Enter is not pressed, the command is taken out", "wrong-row", {"menu_models": [HIGH, LOW], "filter_menu": False, "selected": 0},
      reason="row_not_selected", status=503, code="antigravity_native_model_not_selected", words=[DISPLAY, "no command was submitted"], keys=[TYPED, *CLEAR], box="", max_took=5.0 + 2.8)
    c("the requested row is the highlighted one of two", "kept", {"menu_models": [HIGH, LOW], "filter_menu": False, "selected": 1}, ok=True, keys=[TYPED, ENTER])
    c("the requested row is the highlighted one of three", "kept", {"menu_models": [HIGH, HELIUM, LOW], "filter_menu": False, "selected": 2}, ok=True, keys=[TYPED, ENTER])
    c("the list drawn ABOVE the input box (assumed layout) works too", "kept", {"menu_above": True, "menu_models": [HIGH, LOW], "filter_menu": False, "selected": 1}, ok=True, keys=[TYPED, ENTER])
    c("... and another row highlighted above the box is refused", "wrong-row", {"menu_above": True, "menu_models": [HIGH, LOW], "filter_menu": False, "selected": 0}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("filtering leaves only the requested row (no marker needed)", "kept", {"marker": False}, ok=True, keys=[TYPED, ENTER])
    c("two rows and nothing that marks one: refused", "wrong-row", {"menu_models": [HIGH, LOW], "filter_menu": False, "marker": False}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("the id is the end of another row's id: that row is not the requested one (marked row is another model)", "wrong-row",
      {"menu_models": [("gemini-pro", "Gemini Pro"), ("pro", "Pro")], "filter_menu": False, "selected": 0}, {"model": "pro", "display": "Pro"}, reason="row_not_selected", keys=[("text", "/model pro"), *CLEAR], box="")
    c("... and with the right row highlighted it is picked", "kept", {"menu_models": [("gemini-pro", "Gemini Pro"), ("pro", "Pro")], "filter_menu": False, "selected": 1}, {"model": "pro", "display": "Pro"}, ok=True, keys=[("text", "/model pro"), ENTER])
    c("the id is the start of another row's id and that row is marked", "wrong-row", {"menu_models": [("g", "G low"), ("gx", "GX")], "filter_menu": False, "selected": 0}, {"model": "gx", "display": "GX"}, reason="row_not_selected", keys=[("text", "/model gx"), *CLEAR])
    c("a long wait for the terminal (4.8 s), then a list at 4.7 s: each wait has its own time", "deadline", {"info_wait": 4.8, "menu_delay": 4.7}, ok=True, keys=[TYPED, ENTER])
    c("the list at 5.4 s is too late, and the wait ends on time", "deadline", {"menu_delay": 5.4}, reason="picker_not_shown", keys=[TYPED, *CLEAR], max_took=5.0 + 2.8)
    c("a pane too narrow for the list row (44 columns): nothing is pressed, the command is taken out", "clear", {"width": 44, "wrap_style": "word"}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("the picker row of a model whose display name is its id is not the typed command", "kept", {"menu_models": [("pro", "pro")]}, {"model": "pro", "display": "pro"}, ok=True, keys=[("text", "/model pro"), ENTER])

    # ---- after Enter: agy's own answer, naming the requested model, with its own time
    c("the answer comes 4.6 s after Enter although the list took 4.4 s: the answer has its own deadline", "deadline", {"menu_delay": 4.4, "answer_delay": 4.6}, ok=True, keys=[TYPED, ENTER])
    c("no answer: not confirmed; the command was submitted, so nothing is typed out", "deadline", {"answer_delay": 99.0}, reason="not_confirmed", status=503, code="antigravity_native_model_unconfirmed",
      words=["did not confirm the switch to " + DISPLAY, "within 5 s", "may still apply"], notwords=["could not be removed"], keys=[TYPED, ENTER], max_took=5.0 + 0.5)
    c("the answer needs the whole of its own time even after a list that was slow", "deadline", {"menu_delay": 4.9, "answer_delay": 99.0}, reason="not_confirmed", keys=[TYPED, ENTER], min_took=4.9 + 5.0, max_took=4.9 + 5.0 + 0.5)
    c("Enter was lost (the command is still in the box): taken out, and said so", "clear", {"enter_lost": True}, reason="enter_lost", status=503, code="antigravity_native_model_unconfirmed",
      words=["did not take the command", "removed from the input box"], keys=[TYPED, ENTER, *CLEAR], box="", max_took=5.0 + 2.8)
    c("another model was applied: not a success, and the message says which one is active", "wrong-model", {"applies": HELIUM[1]}, reason="wrong_model", status=503, code="antigravity_native_wrong_model",
      words=[HELIUM[1], DISPLAY, "now using " + HELIUM[1], "not the model it had before"], keys=[TYPED, ENTER])
    c("'already set' naming another model is the same", "wrong-model", {"applies": HELIUM[1], "answer_style": "already", "current": HELIUM[1]}, reason="wrong_model", words=[HELIUM[1]], keys=[TYPED, ENTER])
    c("a name that only starts like the requested one is another model", "wrong-model", {"applies": DISPLAY + " Preview"}, reason="wrong_model", words=[DISPLAY + " Preview"])
    c("a name that is only the start of the requested one is another model", "wrong-model", {"applies": "Gemini 4 Hydrogen"}, reason="wrong_model", words=["now using Gemini 4 Hydrogen"])
    c("agy's longer answer 'Model set to X: ...' names the requested model", "kept", {"answer_text": f"Model set to {DISPLAY}: planner, Gemini 4 Helium executes"}, ok=True)
    wide = ("g4-low", DISPLAY)    # the list row fits in 38 columns, the answer "Model set to Gemini 4 Hydrogen (Low)" does not
    c("a name that agy wrapped onto a second row (38 columns) is the requested one", "kept", {"width": 38, "menu_models": [wide]}, {"model": wide[0]}, ok=True, keys=[("text", "/model g4-low"), ENTER])
    c("... and the wrapped name of ANOTHER model is not (the message names the first row of agy's answer)", "wrong-model", {"width": 38, "menu_models": [wide], "applies": HIGH[1], "current": "x"},
      {"model": wide[0]}, reason="wrong_model", words=["applied Gemini 4 Hydrogen", "instead of " + DISPLAY])
    c("control characters of the answer are not echoed", "wrong-model", {"applies": "Gemini\x07\x1b[31m 5"}, reason="wrong_model", notwords=["\x07", "\x1b"])
    stale = "  ⎿  Model set to " + DISPLAY
    c("an answer that was on the screen before Enter does not count", "kept", {"history": [stale], "answer_delay": 99.0}, reason="not_confirmed", keys=[TYPED, ENTER])
    c("... a new answer equal to it does", "kept", {"history": [stale], "current": "Other"}, ok=True, keys=[TYPED, ENTER])
    c("older answers scroll off the top while the new one comes (different names)", "kept", {"history": ["  ⎿  Model set to Gemini 4 Helium", "x", stale, "y"], "history_rows": 5, "current": "Other"}, ok=True, keys=[TYPED, ENTER])
    c("known limit: an identical answer that replaces an old one that scrolled off is not seen; it fails closed", "kept", {"history": [stale, "x", "y", "z"], "history_rows": 4, "current": "Other"},
      reason="not_confirmed", keys=[TYPED, ENTER])
    c("answered, and agy's hint is back in the box: an empty box", "hint-redrawn", {"hint": HINTS["auto"], "hint_after_clear": True}, ok=True, keys=[TYPED, ENTER])
    c("... the hint wrapped over rows (60 columns)", "hint-redrawn", {"hint": HINTS["auto"], "hint_after_clear": True, "width": 60}, ok=True, keys=[TYPED, ENTER])
    c("answered, and somebody typed text into the box: the answer decides (after the wait), the text is left alone", "kept", {"box_after_enter": "left over"}, ok=True, keys=[TYPED, ENTER], box="left over", min_took=5.0)
    c("two new answers (somebody else switched too): the last one decides", "kept", {"answers_before": ["  ⎿  Model set to " + HELIUM[1]]}, ok=True, keys=[TYPED, ENTER])
    c("... the last one decides, whichever it names", "wrong-model", {"answers_before": ["  ⎿  Model set to " + DISPLAY], "applies": HELIUM[1]}, reason="wrong_model", words=["applied " + HELIUM[1]])
    c("the same, and the answer names another model: still not a success", "wrong-model", {"box_after_enter": "left over", "applies": HELIUM[1]}, reason="wrong_model", keys=[TYPED, ENTER], box="left over")
    c("the two waits are the ones that were asked for (2 s for the list, 1 s for the answer)", "deadline", {"answer_delay": 99.0}, {"timeout_s": 2.0, "confirm_timeout_s": 1.0},
      reason="not_confirmed", words=["within 1 s"], keys=[TYPED, ENTER], max_took=1.5)
    c("... the list wait too", "deadline", {"menu_delay": 99.0}, {"timeout_s": 2.0, "confirm_timeout_s": 1.0}, reason="picker_not_shown", keys=[TYPED, *CLEAR], max_took=2.0 + 2.8)

    # ---- taking the typed command out again
    c("a list that stays open after the clear gets one Escape and a second go", "clear", {"menu_models": [HIGH, LOW], "filter_menu": False, "selected": 0, "sticky_menu": True},
      reason="row_not_selected", keys=[TYPED, *CLEAR, ("key", "Escape"), *CLEAR], box="", notwords=["could not be removed"], max_took=5.0 + 2.8)
    c("a terminal that ignores Home and kill-to-end: the message says the text is still there", "clear", {"menu_delay": 99.0, "ctrl_keys": False}, reason="picker_not_shown",
      words=["could not be removed from the input box; clear it in the terminal"], keys=[TYPED, *CLEAR, *CLEAR], max_took=5.0 + 2.8)
    c("... no Escape is sent when no list is open (it would cancel a running turn)", "clear", {"menu_delay": 99.0, "ctrl_keys": False}, reason="picker_not_shown", keys=[TYPED, *CLEAR, *CLEAR])
    c("a terminal that ignores everything: still bounded, still says so", "clear", {"info_wait": 4.9, "menu_delay": 99.0, "ctrl_keys": False, "escape_closes_menu": False}, reason="picker_not_shown",
      words=["could not be removed"], max_took=4.9 + 5.0 + 2.8)
    c("tmux fails at Enter: the generic error goes on, and the command is taken out", "generic", {"fail_on": lambda args: args[-1:] == ("Enter",)}, keys=[TYPED, *CLEAR], box="", words=["can't find pane"])
    c("tmux fails while typing: the generic error goes on, and a clear is tried", "generic", {"fail_on": lambda args: "-l" in args}, keys=CLEAR, words=["can't find pane"])
    c("tmux fails at the clear too: the list-never-shows message says the text is still there", "clear", {"menu_delay": 99.0, "fail_on": lambda args: args[-1:] == ("C-a",)}, reason="picker_not_shown",
      words=["could not be removed"])


def run(ns):
    del OUTCOMES[:]
    cases(ns)
    return list(OUTCOMES)


problems = []
patched = run(load())
for tag, label, behaviour, attributes in patched:
    if behaviour or attributes:
        problems.append(f"the patched function, {label}: " + "; ".join(behaviour + attributes))

# The CONTROL: the text of 2026-12-17 (tests/fixtures/agy-inject-model-command.2026-12-17.py) over the same fake. The scenarios that
# are about what it did wrong must catch it, and the ones about what it did right must not.
control_ns = dict(load())
exec(compile(open(old_path, encoding="utf-8").read(), old_path, "exec"), control_ns)
control = run(control_ns)
caught = {}
for tag, label, behaviour, attributes in control:
    caught.setdefault(tag, [0, 0])[1 if behaviour else 0] += 1
for tag in ("wrapped-hint", "hint-modes", "hint-redrawn", "wrong-row", "wrong-model", "clear", "deadline"):
    if caught.get(tag, [0, 0])[1] == 0:
        problems.append(f"control: no scenario of the group {tag!r} catches the text of 2026-12-17")
wrong = [label for tag, label, behaviour, attributes in control if tag == "kept" and behaviour and not label.startswith("known limit")]
# the old text had its own idea of a few of these: only the ones that are about a draft, busy, exit and a normal switch must hold
must_hold = ("a normal switch", "'Model already set to' confirms", "a draft (the idle footer", "a turn is running", "the terminal has exited")
for tag, label, behaviour, attributes in control:
    if label.startswith(must_hold) and behaviour:
        problems.append(f"control: the text of 2026-12-17 should pass {label!r}: {behaviour}")
if problems:
    print("\n".join(problems)); sys.exit(1)
print(f"ok ({len(patched)} scenarios; the control of 2026-12-17 is caught by {sum(c[1] for c in caught.values())} of {len(control)})")
PYEOF
sp="$(mktree "$WORK/h")"; run --site-packages "$sp" >/dev/null
OLDFN="$HERE/tests/fixtures/agy-inject-model-command.2026-12-17.py"
[ -f "$OLDFN" ] || die "missing $OLDFN (the control of section H)"
out="$("$PY" -I -B "$WORK/behave_inject.py" ast "$sp/omnigent/$ANT/bridge.py" "$OLDFN" 2>&1)" && ok "inject_model_command (cut out of the patched bridge.py, fake agy terminal on a fake clock): the box before the command, the row that is highlighted, the answer that names the model, the two waits, the clearing of what was typed -- and the text of 2026-12-17 as the control: $out" || no "inject_model_command behaviour" "$out"
cat > "$WORK/behave_handler.py" <<'PYEOF'
"""The runner's handler for a model change of an Antigravity conversation (native_controls.py, patched).
Usage: behave_handler.py ast <native_controls.py> | module <native_controls.py of the real package>

The handler is a function inside build_native_controls(). It is cut out of the patched file with ast and run here with its
closure names supplied: `ast` gives it stand-ins for everything it uses (no Omnigent needed), `module` runs it in the namespace of the
real module (real JSONResponse, Response, httpx, asyncio, logger) with only inject_model_command, the model list and the session
labels replaced. What it must do: pass the reason, the status and the code that inject_model_command carries on to the caller (the
server shows the detail to the person), mark a refusal that waits for the person, and keep the generic answer for every other error."""
import ast, asyncio, json, logging, sys, textwrap, types

mode, path = sys.argv[1], sys.argv[2]
source = open(path, encoding="utf-8").read()
node = next(n for n in ast.walk(ast.parse(source)) if isinstance(n, ast.AsyncFunctionDef) and n.name == "_handle_antigravity_native_model_change")
text = textwrap.dedent("".join(source.splitlines(keepends=True)[node.lineno - 1:node.end_lineno]))
assert "confirm_timeout_s=5.0" in text and "agy_model_switch" in text, "the patched handler does not carry the new code"

class FakeResponse:
    def __init__(self, status_code=200, content=None):
        self.status_code, self.body = status_code, json.dumps(content).encode() if content is not None else b""
class HTTPError(Exception): pass
class AuthError(Exception): pass

if mode == "module":
    import omnigent.runner.native_controls as real
    ns = dict(vars(real))
    JSONResponse, Response, HTTPErrorClass, AuthErrorClass, logger_name = real.JSONResponse, real.Response, real.httpx.HTTPError, real.DatabricksAuthError, real._logger.name
else:
    import urllib.parse
    JSONResponse, Response, HTTPErrorClass, AuthErrorClass, logger_name = FakeResponse, FakeResponse, HTTPError, AuthError, "omnigent.runner.app"
    ns = {"asyncio": asyncio, "urllib": urllib, "JSONResponse": FakeResponse, "Response": FakeResponse, "httpx": types.SimpleNamespace(HTTPError=HTTPError),
          "DatabricksAuthError": AuthError, "_logger": logging.getLogger(logger_name)}

records = []
class Capture(logging.Handler):
    def emit(self, record):
        records.append(record.getMessage())     # a wrong format string raises here instead of being swallowed by logging
logger = logging.getLogger(logger_name); logger.addHandler(Capture()); logger.setLevel(logging.DEBUG)

state = {}
async def fake_labels(*, server_client, session_id):
    return {"antigravity_native_bridge_id": "bridge_1"}
class Client:
    async def post(self, url, json=None, timeout=None):
        state["posted"] = (url, json)
        return types.SimpleNamespace(raise_for_status=lambda: None)
RAW = "tmux command failed (rc=1): can't find pane /home/someone/.tmp/secret-socket"
ns.update({"_active_turns": {}, "_native_pane_status": {}, "server_client": Client(), "_publish_event": lambda *a, **k: None,
           "_session_labels_for_runner_spawn": fake_labels,
           "_client_safe_error_detail": lambda exc, *, context: f"Request failed on the runner; see the runner log for details: ~/log ({context})"})
exec(compile(text, path + "#handler", "exec"), ns)
handler = ns["_handle_antigravity_native_model_change"]

# what the handler imports inside itself
bridge_name, models_name = "omnigent.harnesses.antigravity_native.bridge", "omnigent.harnesses.antigravity_native.models"
calls = []
def install(raises=None):
    def inject(bridge_dir, **kwargs):
        calls.append((bridge_dir, kwargs))
        if raises is not None:
            raise raises
    bridge = types.ModuleType(bridge_name); bridge.ANTIGRAVITY_NATIVE_BRIDGE_ID_LABEL_KEY = "antigravity_native_bridge_id"
    bridge.bridge_dir_for_bridge_id = lambda bridge_id: f"/bridges/{bridge_id}"; bridge.inject_model_command = inject
    models = types.ModuleType(models_name)
    models.list_antigravity_cli_model_options = lambda: [{"id": "gemini-4-hydrogen-low", "displayName": "Gemini 4 Hydrogen (Low)"}]
    for package in ("omnigent", "omnigent.harnesses", "omnigent.harnesses.antigravity_native"):
        sys.modules.setdefault(package, types.ModuleType(package))
    sys.modules[bridge_name], sys.modules[models_name] = bridge, models

def ask(raises=None, model="gemini-4-hydrogen-low", turns=(), pane=None):
    del calls[:], records[:]; state.clear()
    install(raises)
    ns["_active_turns"], ns["_native_pane_status"] = {t: 1 for t in turns}, ({"conv_1": pane} if pane else {})
    response = asyncio.run(handler("conv_1", model))
    body = json.loads(response.body) if response.body else None
    return response.status_code, body

def why(reason, status, code, person=False):
    error = RuntimeError("the words for the person")
    error.agy_model_switch = {"reason": reason, "status": status, "code": code, "person": person}
    return error

problems = []
checked = [0]
def expect(label, got, want_status, want_body=None, words=()):
    checked[0] += 1
    status, body = got
    if status != want_status or (want_body is not None and body != want_body) or any(w not in json.dumps(body or {}) for w in words):
        problems.append(f"{label}: got {status} {body}; wanted {want_status} {want_body} {words}")

status, body = ask()
expect("a switch that worked answers 204", (status, body), 204, None)
bridge_dir, kwargs = calls[0]
if not (bridge_dir == "/bridges/bridge_1" and kwargs == {"model": "gemini-4-hydrogen-low", "display_name": "Gemini 4 Hydrogen (Low)", "timeout_s": 5.0, "confirm_timeout_s": 5.0}):
    problems.append(f"the call to inject_model_command is {bridge_dir} {kwargs}")
if not (state.get("posted") and state["posted"][1] == {"type": "external_model_change", "data": {"model": "gemini-4-hydrogen-low"}}):
    problems.append(f"the confirmed model was not recorded: {state.get('posted')}")
generic = {"error": "antigravity_native_model_failed", "detail": "Request failed on the runner; see the runner log for details: ~/log (antigravity-native model change)"}
for label, error, want_status, want_body in (
    ("busy: 409 session_busy", why("busy", 409, "session_busy"), 409, {"error": "session_busy", "detail": "the words for the person"}),
    ("text in the input box: 409, waits for the person", why("input_not_empty", 409, "antigravity_native_input_not_empty", True), 409,
     {"error": "antigravity_native_input_not_empty", "detail": "the words for the person", "waiting_on_person": True}),
    ("the list did not show: 503 with its own code", why("picker_not_shown", 503, "antigravity_native_picker_not_shown"), 503, {"error": "antigravity_native_picker_not_shown", "detail": "the words for the person"}),
    ("not confirmed", why("not_confirmed", 503, "antigravity_native_model_unconfirmed"), 503, {"error": "antigravity_native_model_unconfirmed", "detail": "the words for the person"}),
    ("another model applied", why("wrong_model", 503, "antigravity_native_wrong_model"), 503, {"error": "antigravity_native_wrong_model", "detail": "the words for the person"}),
    ("a plain RuntimeError keeps the generic answer and hides the raw text", RuntimeError(RAW), 503, generic),
    ("a ValueError keeps the generic answer", ValueError("model id"), 503, generic),
    ("an OSError keeps the generic answer", OSError(RAW), 503, generic),
    ("an httpx error keeps the generic answer", HTTPErrorClass("x"), 503, generic),
):
    expect(label, ask(error), want_status, want_body)
# an attribute that is not what inject_model_command sets is not trusted: the generic answer, never a status or code taken from it
for label, info in (("a status that is not 409 or 503", {"reason": "x", "status": 200, "code": "c", "person": False}),
                    ("a status that is a string", {"reason": "x", "status": "409", "code": "c", "person": False}),
                    ("a code that is missing", {"reason": "x", "status": 503, "person": False}),
                    ("a code that is not a string", {"reason": "x", "status": 503, "code": 5, "person": False}),
                    ("an attribute that is not a dict", "oops")):
    error = RuntimeError(RAW); error.agy_model_switch = info
    expect(label + ": generic answer", ask(error), 503, generic)
error = why("x", 503, "c", "yes")
expect("person must be True itself to mark a refusal as waiting", ask(error), 503, {"error": "c", "detail": "the words for the person"})
expect("a refusal is logged with its reason", (200, None), 200)
ask(why("busy", 409, "session_busy"))
if not any("busy" in line and "the words for the person" in line for line in records):
    problems.append(f"the refusal was not logged with its reason: {records}")
# the checks before inject_model_command are unchanged
expect("no model: 400", ask(model=""), 400, {"error": "invalid_input", "detail": "Choose an Antigravity model explicitly."})
expect("a running turn: 409", ask(turns=("conv_1",)), 409, {"error": "session_busy", "detail": "Wait until Antigravity is idle."})
expect("a pane that is running: 409", ask(pane="running"), 409, {"error": "session_busy", "detail": "Wait until Antigravity is idle."})
expect("a model that is not in the catalog: 400", ask(model="nope"), 400, {"error": "invalid_input", "detail": "Model is not in Antigravity's catalog."})
if calls:
    problems.append("inject_model_command was called although a check before it refused")
if problems:
    print("\n".join(problems)); sys.exit(1)
print(f"ok ({checked[0]} answers checked)")
PYEOF
out="$("$PY" -I -B "$WORK/behave_handler.py" ast "$sp/omnigent/runner/native_controls.py" 2>&1)" && ok "the runner's handler (cut out of the patched native_controls.py, stand-ins for what it uses): the reason, status and code of a refusal reach the caller, a refusal that waits for the person says so, every other error keeps the generic answer: $out" || no "the runner's handler" "$out"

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
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B "$WORK/behave_inject.py" module x "$OLDFN" 2>&1)" && ok "inject_model_command on the REAL module: the same scenarios and the control: $out" || no "inject_model_command on the real module" "$out"
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B "$WORK/behave_handler.py" module "$r/omnigent/runner/native_controls.py" 2>&1)" && ok "the runner's handler in the namespace of the REAL native_controls (real JSONResponse, Response, httpx, asyncio, logger): $out" || no "the runner's handler on the real module" "$out"
    mkdir -p "$WORK/i-models"
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B "$WORK/behave_models.py" x "$WORK/i-models" module 2>&1)" && ok "models.py on the real package (only agy_binary_path replaced)" || no "models.py on the real package" "$out"
  fi
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
