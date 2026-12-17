#!/bin/bash
# The kit's Omnigent patches TOGETHER, on the complete 0.23.0 files (docs/OMNIGENT-PATCHES.md).
#
# Every patch has its own test, and each of those is about one patch on its own files. This one is about what none of them can
# see: the patches share files, and the step runs all of them, in the table's order, at every start of Pi Web and after every
# install of Omnigent by the plugin. Three of them change bridge.py (onboarding, model-switch, instructions), two change
# runner/app.py (model-switch, instructions), and the model-switch and instructions patches each SHA-gate app.py. The first
# draft of the five did not work together: after the instructions patch had run, the model-switch patch (which runs first, at
# every start) found an app.py that was neither the release's own nor its own result, refused it with a message at every start,
# and failed --strict. The cases below are the ones that catch that and everything of its kind:
#
#   A  the fixtures: the two layouts of the 0.23.0 originals (flat for the rpc-port and instructions tests, nested for the
#      model-switch and step tests) hold the same bytes where they overlap, the manifests agree, and the three patches agree
#      about the states of app.py (stock, model-switch, instructions, both) and about the diffs that go with them
#   B  all the real patches through the step, in the table's order, on the complete tree: --check writes nothing, the run gives
#      the pinned bytes of every file, .orig is the release's own file, a second run says "already patched" for every patch,
#      prints no refusal, exits 0 even with --strict, and changes nothing
#   C  the order does not change the result: every order of the three patches that share bridge.py, with the independent ones
#      before, between and after, ends in the same tree, and the table's order then finds nothing to do
#   D  the control: the model-switch patch without its second app.py state is what the first draft was, and it refuses
#   E  the lists agree: every row of the step's table has a test in the CI workflow and a place in docs/OMNIGENT-PATCHES.md
#
#   tests/omnigent-patch-composition.sh
#
# Hermetic and offline: temp directories only (about 6 MB a tree), HOME is one of them, PI_AGENT_HOME is set per call; no host,
# no agy, no Omnigent install and no network is used or touched.
#
# Environment (all optional):
#   PA_TEST_PYTHON   python to use (default: python3)
#   PA_TEST_KEEP=1   keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$HERE/rootfs/bin"
STEP="$BIN/omnigent-apply-patches.py"
FIX="$HERE/tests/fixtures/omnigent-0.23.0"
CREDENTIALS="$HERE/tests/fixtures/omnigent-0.23.0-pi_native-credentials.py"
WORKFLOW="$HERE/.github/workflows/deployment-ci.yml"
DOC="$HERE/docs/OMNIGENT-PATCHES.md"
PY="${PA_TEST_PYTHON:-python3}"
pass=0; fail=0
ok()   { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()   { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
die()  { printf 'omnigent-patch-composition tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
command -v "$PY" >/dev/null 2>&1 || die "no python (set PA_TEST_PYTHON)"
[ -f "$STEP" ] && [ -d "$FIX/omnigent" ] && [ -f "$FIX/rpc.py" ] && [ -f "$CREDENTIALS" ] || die "missing the step or the fixtures"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-compose-test.XXXXXX")" || die "cannot create a work directory"
cleanup() { chmod -R u+w "$WORK" 2>/dev/null; [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }; rm -rf "${WORK:?}"; }
trap cleanup EXIT
export HOME="$WORK/home"; mkdir -p "$HOME"; unset PI_AGENT_HOME

# The eleven files the five patches change, as the wheel lays them out, and what each must be after all of them (pinned here;
# the ones with a recorded result in a patch's own table are compared with that table in section A). models.py is new.
ANT=omnigent/harnesses/antigravity_native
FILES="$ANT/bridge.py $ANT/models.py $ANT/rpc.py omnigent/harness_plugins.py omnigent/host/connect.py omnigent/runner/app.py
omnigent/runner/model_option_routes.py omnigent/runner/native_controls.py omnigent/runner/native/orchestration.py
omnigent/runner/resource_routes.py omnigent/harnesses/pi_native/credentials.py"
golden() { case "$1" in
  "$ANT/bridge.py")                       echo d007c5be9ed3a7c7b7702d4b16abc6c57c3d2e0c058493f35429a217a17c50d0;;
  "$ANT/models.py")                       echo b27d0ddbdca6008f5790bb31acb5fb516231e0dcb7f0c55b678fb58c6b9332f2;;
  "$ANT/rpc.py")                          echo d709fa95cb01ad1574c6012c7f390d3294fe4e91022cb0e38fe1161317d50797;;
  omnigent/harness_plugins.py)            echo 162208ab1802c363f94c0e7adbe411536d3589e0f7d32ef1ef215aaf3d239f7b;;
  omnigent/host/connect.py)               echo cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c;;
  omnigent/runner/app.py)                 echo eef84a68a1050fb11a11523736f044166f3d3de6ebc29a9020a1a12a45d89343;;
  omnigent/runner/model_option_routes.py) echo 64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972;;
  omnigent/runner/native_controls.py)     echo b4ad17cffc42f0da35ee88e411c27200af8f32be80b1420e840e347ddcc8c6c8;;
  omnigent/runner/native/orchestration.py) echo bd73a6d928bd14a27e89121915c01f79f427710c9fe1cf8d9055d9f855171ead;;
  omnigent/runner/resource_routes.py)     echo f8def5a1d77c957e3ee2b7fb2e631129ebe1b0026b0ec34323ed410c6cc5d5be;;
  omnigent/harnesses/pi_native/credentials.py) echo b202f315d3535c43f201727134fb4d8c895f3cc02a23ad3cd0d6f89d18b7a9ae;;
esac; }
# where each of them comes from in the fixtures (the release's own bytes; the same bytes the patches pin)
stock_of() { case "$1" in
  "$ANT/rpc.py")                           echo "$FIX/rpc.py";;
  omnigent/harness_plugins.py)             echo "$FIX/harness_plugins.py";;
  omnigent/runner/native/orchestration.py) echo "$FIX/orchestration.py";;
  omnigent/runner/resource_routes.py)      echo "$FIX/resource_routes.py";;
  omnigent/harnesses/pi_native/credentials.py) echo "$CREDENTIALS";;
  "$ANT/models.py")                        echo "";;
  *)                                       echo "$FIX/$1";;
esac; }

# mktree <dir> -> prints the site-packages of a throwaway omnigent 0.23.0 that has the release's own copy of every file above
# (but models.py, which the model-switch patch adds)
mktree() {
  local sp="$1/lib/python3.12/site-packages" f src
  mkdir -p "$sp/omnigent-0.23.0.dist-info"
  printf 'Metadata-Version: 2.1\nName: omnigent\nVersion: 0.23.0\n' > "$sp/omnigent-0.23.0.dist-info/METADATA"
  for f in $FILES; do
    src="$(stock_of "$f")"; [ -n "$src" ] || continue
    mkdir -p "$sp/$(dirname "$f")"; cp "$src" "$sp/$f"; chmod 644 "$sp/$f"
  done
  printf '%s\n' "$sp"
}
# snap <site-packages>: every file with its hash, sorted -- equal before and after means nothing was written or left behind
snap() { (cd "$1" && find . -type f -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s  %s\n' "$(sha256_file "$f")" "$f"; done); }
# treehash <site-packages>: one hash over the eleven files (what an order must agree on)
treehash() { local f; for f in $FILES; do [ -f "$1/$f" ] && printf '%s  %s\n' "$(sha256_file "$1/$f")" "$f" || printf 'missing  %s\n' "$f"; done; }
is_golden() { local f bad=""; for f in $FILES; do [ "$(sha256_file "$1/$f")" = "$(golden "$f")" ] || bad="$bad $f"; done; [ -z "$bad" ] || { echo "$bad"; return 1; }; }
# pyt <args>: run the Python check on stdin; what it wrote to stderr (the failed assertion) is kept for the failure message
pyt() { "$PY" -I -B - "$@" 2>"$WORK/pyt.err"; }
pyt_err() { tail -3 "$WORK/pyt.err" | tr '\n' ' ' | cut -c1-500; }
patch_file() { case "$1" in
  o) echo "$BIN/omnigent-agy-onboarding-patch.py";;   m) echo "$BIN/omnigent-agy-model-switch-patch.py";;
  i) echo "$BIN/omnigent-agy-instructions-patch.py";; r) echo "$BIN/omnigent-agy-rpc-port-patch.py";;
  c) echo "$BIN/omnigent-model-options-patch.py";;
esac; }

echo "A. the fixtures, and what the three patches that gate app.py believe about it"
bad=""
while read -r want rel; do [ -n "$rel" ] && { [ "$(sha256_file "$FIX/$rel")" = "$want" ] || bad="$bad $rel"; }; done < "$FIX/SHA256SUMS"
while read -r want rel; do [ -n "$rel" ] && { [ "$(sha256_file "$FIX/$rel")" = "$want" ] || bad="$bad $rel"; }; done < "$FIX/SHA256SUMS.flat"
[ -z "$bad" ] && ok "both manifests (nested SHA256SUMS, flat SHA256SUMS.flat) list exactly the bytes of the files they name" || no "a manifest does not match" "$bad"
cmp -s "$FIX/bridge.py" "$FIX/omnigent/harnesses/antigravity_native/bridge.py" && cmp -s "$FIX/app.py" "$FIX/omnigent/runner/app.py" \
  && ok "bridge.py and app.py, which both layouts hold, are the same bytes in both" || no "the two copies of bridge.py or app.py differ"
a="$(awk '$2 ~ /bridge\.py$/ {print $1}' "$FIX/SHA256SUMS")"; b="$(awk '$2 == "bridge.py" {print $1}' "$FIX/SHA256SUMS.flat")"
[ -n "$a" ] && [ "$a" = "$b" ] && ok "... and the manifests agree on the hash of bridge.py ($(printf '%s' "$a" | cut -c1-12)...)" || no "bridge.py hashes in the manifests" "$a / $b"
a="$(awk '$2 ~ /runner\/app\.py$/ {print $1}' "$FIX/SHA256SUMS")"; b="$(awk '$2 == "app.py" {print $1}' "$FIX/SHA256SUMS.flat")"
[ -n "$a" ] && [ "$a" = "$b" ] && ok "... and on the hash of app.py ($(printf '%s' "$a" | cut -c1-12)...)" || no "app.py hashes in the manifests" "$a / $b"
pyt "$BIN" "$FIX" "$CREDENTIALS" <<'PYEOF' && ok "the model-switch and instructions patches agree about runner/app.py: stock -> either result, and the two diffs are the fixtures' diffs byte for byte" || no "the patches disagree about runner/app.py" "$(pyt_err)"
import hashlib, importlib.util, os, sys
sys.dont_write_bytecode = True
bin_dir, fix, credentials = sys.argv[1:4]
def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(bin_dir, name + ".py"))
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    return module
ms, ins = load("omnigent-agy-model-switch-patch"), load("omnigent-agy-instructions-patch")
sha = lambda path: hashlib.sha256(open(path, "rb").read()).hexdigest()
app = os.path.join("omnigent", "runner", "app.py")
stock = sha(os.path.join(fix, "app.py"))
(row,) = [r for r in ms.GATED if r[0] == app]
(extra,) = [r for r in ms.ALSO_GATED if r[0] == app]
_, ms_before, ms_after, ms_diff = row
_, ms2_before, ms2_after, ms2_diff = extra
(table,) = [t for rel, t, _edits in ins.GATED if rel == app]
assert ms_before == stock, "the model-switch patch's stock app.py is not the fixture's"
assert table[stock] == ms2_before, "instructions: stock -> X, model-switch: X -> both: X differs"
assert table[ms_after] == ms2_after, "instructions: model-switch result -> Y, model-switch: Y: the 'both' state differs"
assert len({ms_before, ms_after, ms2_before, ms2_after}) == 4, "the four states of app.py are not four"
assert ms_diff == open(os.path.join(fix, "app.py.model-switch.diff"), encoding="utf-8").read(), "diff 1 differs from the fixture"
assert ms2_diff == open(os.path.join(fix, "app.py.model-switch.after-instructions.diff"), encoding="utf-8").read(), "diff 2 differs from the fixture"
# the two diffs are applied by the patch's own function to the two start states and give the recorded results
src = open(os.path.join(fix, "app.py"), encoding="utf-8").read()
assert hashlib.sha256(ms.apply_diff(src, ms_diff).encode()).hexdigest() == ms_after
# bridge.py: the two patches that insert a function both need the release's own file
assert ins.BRIDGE_PRISTINE_SHA256 == sha(os.path.join(fix, "bridge.py"))
# the golden results the instructions patch records for the three files only it changes
for rel, want in (("omnigent/runner/native/orchestration.py", "bd73a6d928bd14a27e89121915c01f79f427710c9fe1cf8d9055d9f855171ead"),
                  ("omnigent/runner/resource_routes.py", "f8def5a1d77c957e3ee2b7fb2e631129ebe1b0026b0ec34323ed410c6cc5d5be"),
                  ("omnigent/harness_plugins.py", "162208ab1802c363f94c0e7adbe411536d3589e0f7d32ef1ef215aaf3d239f7b")):
    (t,) = [t for r, t, _e in ins.GATED if r == rel]
    assert list(t.values()) == [want], (rel, t)
PYEOF

echo "B. all the real patches through the step, in the table's order, on the complete tree"
b="$WORK/b"; pah="$b/pah"; tool="$pah/data/omnigent-plugin/uv/tools/omnigent"; sp="$(mktree "$tool")"
step() { PI_AGENT_HOME="$pah" "$PY" -I -B "$STEP" "$@" 2>&1; }
before="$(snap "$sp")"
out="$(step --tool-dir "$tool" --check)"; rc=$?
n="$(printf '%s\n' "$out" | grep -c 'needs the patch')"
[ "$rc" = 0 ] && [ "$n" = 5 ] && [ "$(snap "$sp")" = "$before" ] && ok "--check: all five patches say they need the patch (the model-options patch has --check too), nothing is written, exit 0" || no "--check on the complete stock tree" "rc=$rc needs=$n"
out="$(step --tool-dir "$tool")"; rc=$?
bad=""; for p in omnigent-model-options-patch omnigent-agy-onboarding-patch omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
  printf '%s\n' "$out" | grep "^\[$p\] " | grep -v 'already patched' | grep -q 'patched' || bad="$bad $p"; done
[ "$rc" = 0 ] && [ -z "$bad" ] && ok "the real run: every one of the five says it patched, exit 0" || no "the real run" "rc=$rc not patched:$bad
$out"
bad="$(is_golden "$sp")"; [ -z "$bad" ] && ok "... and all eleven files are the pinned bytes (bridge.py, app.py and the others: the same as the tests of the single patches record)" || no "files that are not the pinned bytes" "$bad"
bad=""; for f in $FILES; do
  src="$(stock_of "$f")"; [ -n "$src" ] || continue
  [ "$(sha256_file "$sp/$f.orig")" = "$(sha256_file "$src")" ] || bad="$bad $f"
done
[ -z "$bad" ] && [ ! -e "$sp/$ANT/models.py.orig" ] && ok "... every .orig is the release's own file, whichever patch got to the file first (and the new models.py has none)" || no ".orig files" "$bad"
[ -z "$(find "$sp" \( -name '*.patch-tmp' -o -name '*.tmp' -o -name '.*.tmp' \) | head -1)" ] && ok "... and no temporary file is left behind" || no "a temporary file is left" "$(find "$sp" -name '*tmp*' | head -3)"
bad=""; for f in $FILES; do "$PY" -I -B -c 'import ast, sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' "$sp/$f" 2>/dev/null || bad="$bad $f"; done
[ -z "$bad" ] && ok "... every patched file parses" || no "a patched file does not parse" "$bad"
snapshot="$(snap "$sp")"
out="$(step --tool-dir "$tool" --strict)"; rc=$?
bad=""; for p in omnigent-model-options-patch omnigent-agy-onboarding-patch omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
  printf '%s\n' "$out" | grep -q "^\[$p\] .*already patched" || bad="$bad $p"; done
[ "$rc" = 0 ] && [ -z "$bad" ] && ok "a second run with --strict: every patch says 'already patched', exit 0" || no "the second run" "rc=$rc not 'already patched':$bad
$out"
case "$out" in *"neither the release's own"*|*"not patched"*|*"refus"*|*"[omnigent-apply-patches]"*) no "the second run printed a refusal or a problem line" "$out";; *) ok "... and says nothing else: no refusal, no unknown file, none of the step's own problem lines";; esac
[ "$(snap "$sp")" = "$snapshot" ] && ok "... and changes nothing" || no "the second run changed the tree"
out="$(step --tool-dir "$tool" --check --strict)"; rc=$?
case "$out" in *"needs the patch"*) no "--check after patching still says it needs a patch" "$out";; *) [ "$rc" = 0 ] && ok "--check --strict on the patched tree: nothing needs a patch, exit 0" || no "--check --strict after" "rc=$rc $out";; esac

echo "C. the order does not change the result"
# the three that share files, in every order; the two independent ones (rpc-port, model-options) first in some orders and
# last in others. Each order starts from the complete stock tree and ends in the tree of section B.
want="$(treehash "$sp")"
for order in omi oim moi mio iom imo rcomi comri; do
  d="$WORK/c-$order"; csp="$(mktree "$d")"; log=""
  for k in $(printf '%s' "$order" | fold -w1) $( [ "${#order}" = 3 ] && printf 'r c' ); do
    out="$("$PY" -I -B "$(patch_file "$k")" --site-packages "$csp" 2>&1)"; rc=$?
    case "$out" in *"patched"*) ;; *) log="$log $k:$(printf '%s' "$out" | tail -1 | cut -c1-120)";; esac
    [ "$rc" = 0 ] || log="$log $k:exit$rc"
  done
  [ -z "$log" ] && [ "$(treehash "$csp")" = "$want" ] && ok "order $order: ends in the tree of section B" || no "order $order" "$log $(diff <(printf '%s\n' "$want") <(treehash "$csp") | head -4)"
  bad=""
  for k in c o m r i; do
    out="$("$PY" -I -B "$(patch_file "$k")" --site-packages "$csp" --strict 2>&1)"; rc=$?
    { [ "$rc" = 0 ] && case "$out" in *"already patched"*) true;; *) false;; esac; } || bad="$bad $k(rc=$rc: $(printf '%s' "$out" | tail -1 | cut -c1-100))"
  done
  [ -z "$bad" ] && ok "order $order: afterwards every patch says 'already patched' and exits 0 with --strict" || no "order $order: a patch does not recognise the final tree" "$bad"
  rm -rf "$d"
done

echo "D. the control: without its second app.py state the model-switch patch is the first draft, and it refuses"
pyt "$BIN" "$sp" "$FIX" <<'PYEOF' && ok "with ALSO_GATED emptied, the model-switch patch refuses both app.py states the instructions patch leaves; with it, it writes app.py in one and nothing in the other" || no "the control did not behave as the first draft" "$(pyt_err)"
import hashlib, importlib.util, os, shutil, subprocess, sys, tempfile
sys.dont_write_bytecode = True
bin_dir, done_sp, fix = sys.argv[1:4]
spec = importlib.util.spec_from_file_location("ms", os.path.join(bin_dir, "omnigent-agy-model-switch-patch.py"))
ms = importlib.util.module_from_spec(spec); spec.loader.exec_module(ms)
app = os.path.join("omnigent", "runner", "app.py")
sha = lambda path: hashlib.sha256(open(path, "rb").read()).hexdigest()
_, instructions_only, both, _ = ms.ALSO_GATED[0]
assert sha(os.path.join(done_sp, app)) == both, "the tree of section B does not have the app.py of both patches"
scratch = tempfile.mkdtemp(prefix="compose-control-")
try:
    # app.py as the instructions patch ALONE leaves it: that patch run on the release's own files
    mini = os.path.join(scratch, "mini")
    os.makedirs(os.path.join(mini, "omnigent-0.23.0.dist-info"))
    with open(os.path.join(mini, "omnigent-0.23.0.dist-info", "METADATA"), "w") as handle:
        handle.write("Metadata-Version: 2.1\nName: omnigent\nVersion: 0.23.0\n")
    for rel, name in (("omnigent/runner/app.py", "app.py"), ("omnigent/runner/native/orchestration.py", "orchestration.py"),
                      ("omnigent/runner/resource_routes.py", "resource_routes.py"), ("omnigent/harness_plugins.py", "harness_plugins.py"),
                      ("omnigent/harnesses/antigravity_native/bridge.py", "bridge.py")):
        os.makedirs(os.path.dirname(os.path.join(mini, rel)), exist_ok=True)
        shutil.copyfile(os.path.join(fix, name), os.path.join(mini, rel))
    run = subprocess.run([sys.executable, "-I", "-B", os.path.join(bin_dir, "omnigent-agy-instructions-patch.py"), "--site-packages", mini],
                         capture_output=True, text=True)
    assert run.returncode == 0 and "patched" in run.stdout, run.stdout + run.stderr
    instructions_app = os.path.join(mini, app)
    assert sha(instructions_app) == instructions_only, "the instructions patch alone did not give the recorded app.py"
    failures = []
    for label, state, expected in (("instructions only", instructions_app, [app]), ("both", os.path.join(done_sp, app), [])):
        tree = os.path.join(scratch, label.replace(" ", "-"))
        shutil.copytree(done_sp, tree)
        shutil.copyfile(state, os.path.join(tree, app))
        saved = ms.ALSO_GATED
        ms.ALSO_GATED = ()
        try:
            ms.plan(tree)
            failures.append(f"{label}: the first draft accepted this app.py")
        except ms.Refused as error:
            if "neither the release's own file nor this patch's result" not in str(error):
                failures.append(f"{label}: the first draft refused for another reason: {error}")
        finally:
            ms.ALSO_GATED = saved
        try:
            writes = sorted(os.path.relpath(target, tree) for target, _, _, _ in ms.plan(tree))
        except ms.Refused as error:
            failures.append(f"{label}: the patch with its second state refused: {error}")
        else:
            if writes != expected:
                failures.append(f"{label}: it would write {writes}, expected {expected}")
    assert not failures, "; ".join(failures)
finally:
    shutil.rmtree(scratch, ignore_errors=True)
PYEOF

echo "E. the lists agree: every row of the step's table has a test in CI and a place in the documentation"
LIST="$("$PY" -I -B "$STEP" --list | cut -f1)"
norm() { tr '_' '-' < "$1"; }
bad=""; wf="$(norm "$WORKFLOW")"
for name in $LIST; do
  stem="${name%.py}"
  case "$wf" in *"$stem"*) ;; *) bad="$bad $name";; esac
done
[ -n "$LIST" ] && [ -z "$bad" ] && ok "deployment-ci.yml names a test for every row of the table (model-options, onboarding, model-switch, rpc-port, instructions)" || no "a patch has no test in the CI workflow" "$bad"
bad=""; for name in $LIST; do grep -q -F "$name" "$DOC" || bad="$bad $name"; done
[ -z "$bad" ] && ok "docs/OMNIGENT-PATCHES.md names every patch of the table" || no "a patch is not in docs/OMNIGENT-PATCHES.md" "$bad"
grep -q 'tests/omnigent-patch-composition.sh' "$WORKFLOW" && ok "deployment-ci.yml runs this test" || no "this test is not in deployment-ci.yml"

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
