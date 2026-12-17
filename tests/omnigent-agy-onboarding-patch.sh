#!/bin/bash
# An unfinished agy first run must not stop Omnigent's Antigravity conversations (docs/OPERATIONS-GOTCHAS.md
# section 24).
#
# Why this exists. agy writes ~/.gemini/antigravity-cli/cache/onboarding.json when its first-run wizard STARTS, every
# flag false. Omnigent copies that file into each conversation's isolated Gemini dir, so agy opens its wizard in
# every conversation and the first message is never delivered ("Could not deliver the turn to the agy TUI").
# rootfs/bin/omnigent-agy-onboarding-patch.py reuses the real marker only when agy recorded onboarding as complete.
#
#   A  the patch applies to the omnigent releases it was validated against (0.16.0, 0.23.0, 0.24.0), is idempotent,
#      keeps the pristine file; on the complete bridge.py of 0.23.0 it changes exactly the helper and one condition
#   B  the patched function really behaves: the real marker is reused only when complete, in every other case the
#      synthetic complete marker is written -- including a FIFO, a directory and a deeply nested file at the
#      marker's path (must not hang or raise) -- and the UNPATCHED function shows the bug (the control)
#   C  the guards: version gate, exact anchor, unparsable or non-UTF-8 input, scope, read-only install, --strict;
#      the write: names somebody planted are not followed, the mode is kept, no temporary file is left behind,
#      four concurrent runs always leave one valid file and a pristine .orig
#   D  the wiring: pi-web-start.sh applies it at every start (through omnigent-apply-patches.py, the one step that
#      applies the kit's Omnigent patches), install.sh `wire` installs it
#   E  the real installed omnigent, when there is one: the anchor is there and the patch applies to a copy (of its
#      pristine bridge.py.orig when it has one)
#   F  a file written by the first version of the script is "already patched" and left alone, and the documented
#      refresh (restore bridge.py from bridge.py.orig, run the script again) gives a byte-identical fresh patch
#
#   tests/omnigent-agy-onboarding-patch.sh
#
# Hermetic: temp directories only; nothing outside them is touched (E only reads the installed omnigent).
#
# Environment (all optional):
#   PA_TEST_PYTHON        python to use (default: python3)
#   PA_TEST_INSTALL_HOME  the Pi Agent install whose omnigent section E reads (default: ~/.local/share/pi-agent)
#   PA_TEST_RACE_ROUNDS   rounds of four concurrent runs in section C (default 16)
#   PA_TEST_REQUIRE_REAL  1: a layer that needs a real library FAILS instead of being skipped; 0: skip on purpose; unset:
#                         required where CI is true. tests/ci-real-environment.sh builds the environment for them
#   PA_TEST_KEEP=1        keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH="$HERE/rootfs/bin/omnigent-agy-onboarding-patch.py"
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
die()  { printf 'omnigent-agy-onboarding-patch tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
mode_of() { "$PY" -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
command -v "$PY" >/dev/null 2>&1 || die "no python (set PA_TEST_PYTHON)"
[ -f "$PATCH" ] || die "missing $PATCH"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-agy-onboarding-test.XXXXXX")" || die "cannot create a work directory"
cleanup() { chmod -R u+w "$WORK" 2>/dev/null; [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }; rm -rf "${WORK:?}"; }
trap cleanup EXIT

MODULE_REL="omnigent/harnesses/antigravity_native/bridge.py"
# mktree <dir> <omnigent version> <fixture file>  -> prints the site-packages path of a throwaway "omnigent" install
mktree() {
  local dir="$1" version="$2" fixture="$3" sp="$1/lib/python3.12/site-packages"
  mkdir -p "$sp/omnigent-$version.dist-info" "$sp/$(dirname "$MODULE_REL")"
  cp "$fixture" "$sp/$MODULE_REL"
  printf '%s\n' "$sp"
}
FIX16="$HERE/tests/fixtures/agy-bridge-0.16.0-excerpt.py"
FIX24="$HERE/tests/fixtures/agy-bridge-0.24.0-excerpt.py"
FIX23="$HERE/tests/fixtures/agy-bridge-0.23.0-excerpt.py"
FULL23="$HERE/tests/fixtures/omnigent-0.23.0/$MODULE_REL"
FIXFIRST="$HERE/tests/fixtures/agy-bridge-0.16.0-excerpt.patched-first-helper.py"
[ -f "$FIX16" ] && [ -f "$FIX23" ] && [ -f "$FIX24" ] && [ -f "$FIXFIRST" ] && [ -f "$FULL23" ] || die "fixtures are missing"

echo "A. applies, is idempotent, keeps the pristine file"
for v in 0.16.0 0.23.0 0.24.0; do
  fix="$HERE/tests/fixtures/agy-bridge-$v-excerpt.py"
  sp="$(mktree "$WORK/a-$v" "$v" "$fix")"; mod="$sp/$MODULE_REL"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" --check 2>&1)"
  case "$out" in *"needs the patch"*) ok "$v: --check reports it needs the patch";; *) no "$v: --check" "$out";; esac
  [ "$(sha256_file "$mod")" = "$(sha256_file "$fix")" ] && ok "$v: --check changed nothing" || no "$v: --check wrote the file"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  case "$out" in *"patched "*) ok "$v: patched (exit $rc)";; *) no "$v: patch did not apply" "$out";; esac
  "$PY" -I - "$mod" <<'PYEOF' && ok "$v: result parses and defines both functions" || no "$v: patched file is not what was expected"
import ast, sys
tree = ast.parse(open(sys.argv[1], encoding="utf-8").read())
names = {n.name for n in tree.body if isinstance(n, ast.FunctionDef)}
assert {"_real_agy_onboarding_is_complete", "_seed_isolated_agy_onboarding_marker"} <= names, names
PYEOF
  [ "$(sha256_file "$mod.orig")" = "$(sha256_file "$fix")" ] && ok "$v: .orig is the pristine file" || no "$v: .orig differs from the original"
  before="$(sha256_file "$mod")"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
  case "$out" in *"already patched"*) ok "$v: second run is a no-op";; *) no "$v: second run" "$out";; esac
  [ "$(sha256_file "$mod")" = "$before" ] && ok "$v: second run left the file byte-identical" || no "$v: second run rewrote the file"
  [ "$(grep -c 'if real_onboarding.is_file():' "$mod")" = 0 ] && ok "$v: the old condition is gone" || no "$v: old condition still present"
  [ "$(grep -c '_real_agy_onboarding_is_complete' "$mod")" = 2 ] && ok "$v: the helper is defined once and called once" || no "$v: helper count is not 2"
done

# The complete bridge.py of omnigent 0.23.0 (tests/fixtures/omnigent-0.23.0, the release's own bytes), not an excerpt:
# the patch adds the helper and changes the one condition, nothing else.
sp="$(mktree "$WORK/a-full23" 0.23.0 "$FULL23")"; mod="$sp/$MODULE_REL"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched "*) ok "0.23.0, the complete bridge.py: patched";; *) no "0.23.0 complete bridge.py" "$out";; esac
changes="$(diff "$FULL23" "$mod" | grep -c '^[<>]')"; removed="$(diff "$FULL23" "$mod" | grep -c '^<')"
[ "$changes" = 32 ] && [ "$removed" = 1 ] && ok "... and it changed exactly 1 line and added 31 (the helper, the new condition)" || no "0.23.0 complete bridge.py: the change is not the expected one" "changed lines $changes, removed $removed"
[ "$(sha256_file "$mod.orig")" = "$(sha256_file "$FULL23")" ] && ok "... with the release's own file kept as bridge.py.orig" || no "0.23.0 complete bridge.py: .orig differs"
"$PY" -I - "$mod" <<'PYEOF' && ok "... the result parses, defines both functions, and keeps the model-switch anchor" || no "0.23.0 complete bridge.py: patched text"
import ast, sys
text = open(sys.argv[1], encoding="utf-8").read()
names = {n.name for n in ast.parse(text).body if isinstance(n, ast.FunctionDef)}
assert {"_real_agy_onboarding_is_complete", "_seed_isolated_agy_onboarding_marker", "send_interaction_keys_via_tui"} <= names, names
assert "if real_onboarding.is_file():" not in text
PYEOF

echo "B. the patched function behaves; the unpatched one shows the bug"
cat > "$WORK/behave.py" <<'PYEOF'
import importlib.util, json, os, signal, sys, tempfile
from pathlib import Path

# A seeding that blocks (a FIFO read with no writer) must fail this test, not hang it.
if hasattr(signal, "SIGALRM"):
    def _hang(*_):
        print("the seeding blocked (no answer within 20 s)"); os._exit(3)
    signal.signal(signal.SIGALRM, _hang)
    signal.alarm(20)

def load(path):
    spec = importlib.util.spec_from_file_location("agy_bridge_under_test", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

FIFO, DIR = object(), object()

def run(module, real_marker):
    """Seed one isolated dir the way omnigent does; return the isolated marker's parsed content."""
    with tempfile.TemporaryDirectory() as tmp:
        real_home, iso = Path(tmp, "home"), Path(tmp, "iso")
        (iso / "antigravity-cli" / "cache").mkdir(parents=True)
        if real_marker is not None:
            cache = real_home / ".gemini" / "antigravity-cli" / "cache"
            cache.mkdir(parents=True)
            marker = cache / "onboarding.json"
            if real_marker is FIFO:
                os.mkfifo(marker)
            elif real_marker is DIR:
                marker.mkdir()
            else:
                marker.write_bytes(real_marker)
        module._seed_isolated_agy_onboarding_marker(real_home, iso)
        raw = (iso / "antigravity-cli" / "cache" / "onboarding.json").read_bytes()
        try:
            data = json.loads(raw)
        except (ValueError, RecursionError):
            data = None
        return raw, data

ALL_FALSE = json.dumps({"consumerOnboardingComplete": False, "enterpriseOnboardingComplete": False, "onboardingComplete": False}).encode()
COMPLETE = json.dumps({"consumerOnboardingComplete": True, "enterpriseOnboardingComplete": False, "onboardingComplete": True, "previousAuthMethod": "oauth"}).encode()
SYNTHETIC_OK = lambda d: d.get("consumerOnboardingComplete") is True and d.get("enterpriseOnboardingComplete") is True and d.get("onboardingComplete") is True

mode, path = sys.argv[1], sys.argv[2]
module = load(path)
cases = {
    "no real marker": (None, "synthetic"),
    "real marker, every flag false": (ALL_FALSE, "synthetic"),
    "real marker complete (extra key kept)": (COMPLETE, "copy"),
    "real marker is not JSON": (b"{not json", "synthetic"),
    "real marker is a JSON list": (b"[]", "synthetic"),
    "onboardingComplete is a string": (b'{"onboardingComplete": "true"}', "synthetic"),
    "real marker is empty": (b"", "synthetic"),
}
# Cases that need the regular-file guard and the broad except of the current helper text. The first
# version of the helper (what an older host may still carry) lacks them; mode "patched-first" skips them.
if mode != "patched-first":
    cases["real marker is deeply nested JSON"] = (b"[" * 200000 + b"]" * 200000, "synthetic")
    cases["real marker path is a directory"] = (DIR, "synthetic")
    if hasattr(os, "mkfifo"):
        cases["real marker path is a FIFO (must not block)"] = (FIFO, "synthetic")
    else:
        print("note: no os.mkfifo here, the FIFO case is skipped", file=sys.stderr)
bad = []
for label, (real, expect) in cases.items():
    raw, data = run(module, real)
    if mode == "control":
        # The unpatched function copies any real marker that exists -- including an unfinished one.
        want_copy = real is not None
        got_copy = raw == real
        if label == "real marker, every flag false" and not got_copy:
            bad.append(label + ": the control did not reproduce the bug")
        continue
    if expect == "copy" and raw != real:
        bad.append(label + ": the complete real marker was not copied byte for byte")
    if expect == "synthetic" and not (isinstance(data, dict) and SYNTHETIC_OK(data)):
        bad.append(label + ": expected the synthetic complete marker, got " + json.dumps(data, sort_keys=True))
if bad:
    print("; ".join(bad)); sys.exit(1)
print("ok")
PYEOF
for v in 0.16.0 0.23.0 0.24.0; do
  fix="$HERE/tests/fixtures/agy-bridge-$v-excerpt.py"
  out="$("$PY" -I "$WORK/behave.py" control "$fix" 2>&1)" && ok "$v control: the unpatched function copies an all-false real marker (the bug)" || no "$v control" "$out"
  mod="$WORK/a-$v/lib/python3.12/site-packages/$MODULE_REL"
  out="$("$PY" -I "$WORK/behave.py" patched "$mod" 2>&1)" && ok "$v patched: complete marker reused; every other case, FIFO and deep nesting included, gets the synthetic one" || no "$v patched" "$out"
done

echo "C. guards"
sp="$(mktree "$WORK/c-version" 0.99.0 "$FIX16")"; mod="$sp/$MODULE_REL"; h="$(sha256_file "$mod")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *SKIPPING*) ok "unvalidated omnigent version is skipped";; *) no "version gate" "$out";; esac
[ "$rc" = 0 ] && [ "$(sha256_file "$mod")" = "$h" ] && ok "... exit 0, file untouched" || no "version gate changed something" "rc=$rc"
"$PY" -I "$PATCH" --site-packages "$sp" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "--strict turns a skip into a failure (exit $rc)" || no "--strict did not fail"
out="$("$PY" -I "$PATCH" --site-packages "$sp" --expected-version 0.99.0 2>&1)"
case "$out" in *"patched "*) ok "--expected-version overrides the gate";; *) no "--expected-version" "$out";; esac

sp="$(mktree "$WORK/c-anchor" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"
sed -i.bak 's/if real_onboarding.is_file():/if real_onboarding.exists():/' "$mod" && rm -f "$mod.bak"; h="$(sha256_file "$mod")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"leaving it alone"*) ok "a changed anchor leaves the file alone";; *) no "anchor guard" "$out";; esac
[ "$(sha256_file "$mod")" = "$h" ] && [ ! -e "$mod.orig" ] && ok "... no write, no .orig" || no "anchor guard wrote something"

sp="$(mktree "$WORK/c-garbage" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"; printf 'def broken(:\n' > "$mod"; h="$(sha256_file "$mod")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"does not parse"*) ok "an unparsable module is left alone";; *) no "parse guard" "$out";; esac
[ "$(sha256_file "$mod")" = "$h" ] && ok "... untouched" || no "parse guard wrote something"

sp="$(mktree "$WORK/c-nofunc" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"; printf 'import json\n' > "$mod"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"is gone"*) ok "a module without the function is left alone";; *) no "missing function" "$out";; esac

# Bytes that are not UTF-8: logged like every other abnormal path, no traceback, exit 0.
sp="$(mktree "$WORK/c-utf8" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"; printf '\377\376 not utf-8\n' > "$mod"; h="$(sha256_file "$mod")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"cannot read"*) ok "a bridge.py that is not UTF-8 is logged";; *) no "invalid UTF-8" "$out";; esac
case "$out" in *Traceback*) no "invalid UTF-8 ended in a traceback" "$out";; *) ok "... without a traceback";; esac
[ "$rc" = 0 ] && [ "$(sha256_file "$mod")" = "$h" ] && [ ! -e "$mod.orig" ] && ok "... exit 0, file untouched, no .orig" || no "invalid UTF-8 changed something" "rc=$rc"

# Scope: a scoped install must not patch an omnigent outside PI_AGENT_HOME.
OWN="$WORK/c-scope/own"; OTHER="$WORK/c-scope/other"; mkdir -p "$OWN"
mktree "$OTHER/tool" 0.16.0 "$FIX16" >/dev/null; mktree "$OWN/tool" 0.16.0 "$FIX16" >/dev/null
out="$(PI_AGENT_HOME="$OWN" "$PY" -I "$PATCH" --tool-dir "$OTHER/tool" 2>&1)"
case "$out" in *"outside PI_AGENT_HOME"*) ok "an omnigent outside PI_AGENT_HOME is refused";; *) no "scope guard" "$out";; esac
[ ! -e "$OTHER/tool/lib/python3.12/site-packages/$MODULE_REL.orig" ] && ok "... and was not touched" || no "scope guard patched the other install"
out="$(PI_AGENT_HOME="$OWN" "$PY" -I "$PATCH" --tool-dir "$OWN/tool" 2>&1)"
case "$out" in *"patched "*) ok "an omnigent inside PI_AGENT_HOME is patched";; *) no "scope: inside" "$out";; esac

if [ "$(id -u)" != 0 ]; then
  sp="$(mktree "$WORK/c-ro" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"; h="$(sha256_file "$mod")"; chmod 555 "$(dirname "$mod")"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  chmod 755 "$(dirname "$mod")"
  case "$out" in *"read-only"*|*"cannot"*) ok "a read-only install is reported, not fatal (exit $rc)";; *) no "read-only guard" "$out";; esac
  [ "$rc" = 0 ] && [ "$(sha256_file "$mod")" = "$h" ] && ok "... exit 0, file untouched" || no "read-only guard changed something" "rc=$rc"
else
  skip "read-only install (running as root)"
fi

# The write. Names that used to be predictable are not followed ...
sp="$(mktree "$WORK/c-plant" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"
printf 'KEEP\n' > "$WORK/c-plant/outside-tmp"; ln -s "$WORK/c-plant/outside-tmp" "$mod.patch-tmp"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched "*) ok "a symlink planted at the old fixed temporary name does not stop the patch";; *) no "planted tmp name" "$out";; esac
[ "$(cat "$WORK/c-plant/outside-tmp")" = KEEP ] && ok "... and the file it points to is untouched" || no "the planted symlink was written through"
[ -f "$mod" ] && [ ! -L "$mod" ] && [ "$(grep -c '_real_agy_onboarding_is_complete' "$mod")" = 2 ] && ok "... bridge.py is a regular file with the patch in it" || no "bridge.py after the planted name"
sp="$(mktree "$WORK/c-plant2" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"; h="$(sha256_file "$mod")"
ln -s "$WORK/c-plant2/outside-orig" "$mod.orig"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"not a regular file"*) ok "a dangling symlink at bridge.py.orig makes the patch refuse";; *) no "planted .orig" "$out";; esac
[ ! -e "$WORK/c-plant2/outside-orig" ] && ok "... and nothing was created at the link's target" || no "the planted .orig symlink was written through"
[ "$rc" = 0 ] && [ "$(sha256_file "$mod")" = "$h" ] && ok "... exit 0, bridge.py untouched" || no "planted .orig changed bridge.py" "rc=$rc"
# ... the mode of the original is kept whatever the umask, and nothing is left behind.
sp="$(mktree "$WORK/c-mode" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"; chmod 644 "$mod"
( umask 077; "$PY" -I "$PATCH" --site-packages "$sp" >/dev/null 2>&1 )
[ "$(mode_of "$mod")" = 0o644 ] && ok "a 0644 bridge.py is still 0644 after a patch run under umask 077" || no "mode after patch" "$(mode_of "$mod")"
[ "$(mode_of "$mod.orig")" = 0o644 ] && ok "... and so is bridge.py.orig" || no "mode of .orig" "$(mode_of "$mod.orig")"
left="$(ls -A "$(dirname "$mod")" | grep -v -E '^(bridge\.py|bridge\.py\.orig|__pycache__)$' || true)"
[ -z "$left" ] && ok "no temporary file is left behind" || no "left behind: $left"
sp="$(mktree "$WORK/c-mode2" 0.16.0 "$FIX16")"; mod="$sp/$MODULE_REL"; chmod 444 "$mod"
"$PY" -I "$PATCH" --site-packages "$sp" >/dev/null 2>&1
[ "$(mode_of "$mod")" = 0o444 ] && ok "a read-only (0444) bridge.py keeps its mode" || no "mode 0444" "$(mode_of "$mod")"

# ... and four runs at once (the start script and a person, or two hosts of one install) leave one valid file.
cat > "$WORK/race.py" <<'PYEOF'
import ast, os, subprocess, sys, tempfile, threading
py, patch, fixture, work = sys.argv[1:5]
rounds = int(os.environ.get("PA_TEST_RACE_ROUNDS", "16"))
rel = os.path.join("omnigent", "harnesses", "antigravity_native", "bridge.py")
pristine = open(fixture, "rb").read()
problems = []
for n in range(rounds):
    root = tempfile.mkdtemp(prefix="race-", dir=work)
    sp = os.path.join(root, "lib", "python3.12", "site-packages")
    os.makedirs(os.path.join(sp, "omnigent-0.16.0.dist-info"))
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
                    text = handle.read().decode("utf-8")
                ast.parse(text)
                if "_seed_isolated_agy_onboarding_marker" not in text:
                    seen.append("short file")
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
    if any("cannot" in o or "Traceback" in o for o in outs):
        problems.append(f"round {n}: a run reported an error: " + " | ".join(o.strip() for o in outs if "cannot" in o or "Traceback" in o)[:300])
    if seen:
        problems.append(f"round {n}: a reader saw {sorted(set(seen))}")
    with open(mod, encoding="utf-8") as handle:
        text = handle.read()
    try:
        ast.parse(text)
    except SyntaxError as exc:
        problems.append(f"round {n}: final file does not parse ({exc})")
    if text.count("def _real_agy_onboarding_is_complete") != 1 or text.count("if _real_agy_onboarding_is_complete(real_onboarding):") != 1:
        problems.append(f"round {n}: the helper is not there exactly once")
    with open(mod + ".orig", "rb") as handle:
        if handle.read() != pristine:
            problems.append(f"round {n}: .orig is not the pristine file")
    left = [name for name in os.listdir(os.path.dirname(mod)) if name not in ("bridge.py", "bridge.py.orig", "__pycache__")]
    if left:
        problems.append(f"round {n}: left behind {left}")
if problems:
    print("; ".join(problems)); sys.exit(1)
print("ok")
PYEOF
out="$("$PY" -I "$WORK/race.py" "$PY" "$PATCH" "$FIX16" "$WORK" 2>&1)" && ok "four concurrent runs, ${PA_TEST_RACE_ROUNDS:-16} rounds: every run exits 0, readers never see a partial file, one helper, pristine .orig, nothing left behind" || no "concurrent runs" "$out"

echo "D. wiring"
START="$HERE/rootfs/bin/pi-web-start.sh"; INSTALL="$HERE/install.sh"; STEP="$HERE/rootfs/bin/omnigent-apply-patches.py"
[ -f "$STEP" ] || die "missing $STEP"
grep -q 'omnigent-apply-patches.py' "$START" && ok "pi-web-start.sh applies the patches through the one step" || no "pi-web-start.sh does not call the step"
"$PY" -I -B "$STEP" --list | cut -f1 | grep -qx 'omnigent-agy-onboarding-patch.py' && ok "... and the step's table lists this patch" || no "the step's table does not list this patch"
bash -n "$START" && ok "pi-web-start.sh still parses" || no "pi-web-start.sh syntax error"
grep -E '^[[:space:]]*for f in .*[[:space:]]omnigent-agy-onboarding-patch\.py[[:space:]]' "$INSTALL" >/dev/null && ok "install.sh wire installs the patch file (it is in the wire loop's list)" || no "install.sh does not list the patch file in the wire loop"
grep -E '^[[:space:]]*for f in .*[[:space:]]omnigent-apply-patches\.py[[:space:]]' "$INSTALL" >/dev/null && ok "... and the step that calls it" || no "install.sh does not list the step in the wire loop"
bash -n "$INSTALL" && ok "install.sh still parses" || no "install.sh syntax error"
[ -x "$PATCH" ] && ok "the patch file is executable" || no "the patch file is not executable"
# Run the start-script block itself against a scoped throwaway install, under the start script's own shell options.
BLOCK="$(sed -n '/^# omnigent-patches: begin/,/^# omnigent-patches: end/p' "$START")"
if [ -n "$BLOCK" ]; then
  PAH="$WORK/d-start/pah"; mkdir -p "$PAH/bin" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin"
  cp "$PATCH" "$STEP" "$PAH/bin/"; ln -s "$(command -v "$PY")" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  mktree "$PAH/data/omnigent-plugin/uv/tools/omnigent" 0.16.0 "$FIX16" >/dev/null
  { echo 'set -euo pipefail'; echo 'log() { echo "LOG: $*"; }'; printf '%s\n' "$BLOCK"; echo 'echo BLOCK_DONE'; } > "$WORK/d-start/run.sh"
  out="$(HOME="$WORK/d-start/home" PI_AGENT_HOME="$PAH" bash "$WORK/d-start/run.sh" 2>&1)"
  case "$out" in *"patched "*BLOCK_DONE*) ok "the start-script block applies the patch under the tool's own interpreter";; *) no "start-script block" "$out";; esac
  out="$(HOME="$WORK/d-start/home" PI_AGENT_HOME="$PAH" bash "$WORK/d-start/run.sh" 2>&1)"
  case "$out" in *"already patched"*BLOCK_DONE*) ok "... and a second start is a no-op";; *) no "start-script block, second run" "$out";; esac
  rm -f "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  out="$(HOME="$WORK/d-start/home" PI_AGENT_HOME="$PAH" bash "$WORK/d-start/run.sh" 2>&1)"
  case "$out" in *BLOCK_DONE*) ok "... and it skips quietly while the plugin has not installed omnigent yet";; *) no "start-script block without a tool python" "$out";; esac
else
  no "pi-web-start.sh has no begin/end markers around the patch block"
fi

echo "E. the real installed omnigent"
INSTALL_HOME="${PA_TEST_INSTALL_HOME:-${PI_AGENT_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}}"
tool="$INSTALL_HOME/data/omnigent-plugin/uv/tools/omnigent"
real_sp="$(ls -d "$tool"/lib/python3.*/site-packages 2>/dev/null | tail -1)"
if [ -n "$real_sp" ] && [ -f "$real_sp/$MODULE_REL" ]; then
  ver="$(ls -d "$real_sp"/omnigent-*.dist-info 2>/dev/null | head -1 | sed 's|.*/omnigent-||; s|\.dist-info||')"
  copy="$WORK/e-real/lib/python3.12/site-packages"; mkdir -p "$copy/omnigent-$ver.dist-info" "$copy/$(dirname "$MODULE_REL")"
  # A patched install keeps the pristine file beside it: patch that, so the real code is exercised every time.
  if [ -f "$real_sp/$MODULE_REL.orig" ]; then src="$real_sp/$MODULE_REL.orig"; what="the pristine bridge.py.orig"; else src="$real_sp/$MODULE_REL"; what="bridge.py"; fi
  cp "$src" "$copy/$MODULE_REL"
  state="$("$PY" -I "$PATCH" --site-packages "$copy" --check 2>&1)"
  case "$state" in
    *"needs the patch"*) ok "omnigent $ver: $what carries the anchor (unpatched copy)"
       out="$("$PY" -I "$PATCH" --site-packages "$copy" 2>&1)"
       case "$out" in *"patched "*) ok "... and the patch applies to a copy of it";; *) no "real copy: patch" "$out";; esac
       "$PY" -I - "$copy/$MODULE_REL" <<'PYEOF' && ok "... the copy parses, defines both functions and no longer has the old condition" || no "real copy: patched text"
import ast, sys
text = open(sys.argv[1], encoding="utf-8").read()
names = {n.name for n in ast.parse(text).body if isinstance(n, ast.FunctionDef)}
assert {"_real_agy_onboarding_is_complete", "_seed_isolated_agy_onboarding_marker"} <= names, names
assert "if real_onboarding.is_file():" not in text
PYEOF
       ;;
    *"already patched"*) ok "omnigent $ver: the installed bridge.py is already patched";;
    *SKIPPING*) skip_real "omnigent $ver is not a validated release";;
    *) no "real bridge.py" "$state";;
  esac
else
  skip_real "no installed omnigent under $tool (PA_TEST_INSTALL_HOME names the install to read)"
fi

echo "F. a host patched by the first version of the script, and the refresh"
sp="$(mktree "$WORK/f-first" 0.16.0 "$FIXFIRST")"; mod="$sp/$MODULE_REL"; cp "$FIX16" "$mod.orig"; h="$(sha256_file "$mod")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"already patched"*) ok "a file the first version of the script wrote counts as already patched";; *) no "first-helper file" "$out";; esac
[ "$rc" = 0 ] && [ "$(sha256_file "$mod")" = "$h" ] && ok "... and is not rewritten" || no "first-helper file was rewritten" "rc=$rc"
out="$("$PY" -I "$WORK/behave.py" patched-first "$mod" 2>&1)" && ok "... and its helper behaves like the current one for every regular marker file" || no "first helper behaviour" "$out"
# The refresh: restore from bridge.py.orig (through a new file, never in place), then run the script again.
cp "$mod.orig" "$mod.restore" && mv "$mod.restore" "$mod"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched "*) ok "after restoring bridge.py.orig the script patches again";; *) no "refresh: patch" "$out";; esac
[ "$(sha256_file "$mod")" = "$(sha256_file "$WORK/a-0.16.0/lib/python3.12/site-packages/$MODULE_REL")" ] && ok "... and the result is byte-identical to a fresh patch of the pristine file" || no "refresh result differs from a fresh patch"
[ "$(sha256_file "$mod.orig")" = "$(sha256_file "$FIX16")" ] && ok "... with bridge.py.orig still pristine" || no "refresh changed bridge.py.orig"
out="$("$PY" -I "$WORK/behave.py" patched "$mod" 2>&1)" && ok "... and it passes the hardened cases too (FIFO, directory, deep nesting)" || no "refreshed file behaviour" "$out"

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
