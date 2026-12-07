#!/bin/bash
# An unfinished agy first run must not stop Omnigent's Antigravity conversations (docs/OPERATIONS-GOTCHAS.md
# section 24).
#
# Why this exists. agy writes ~/.gemini/antigravity-cli/cache/onboarding.json when its first-run wizard STARTS, every
# flag false. Omnigent copies that file into each conversation's isolated Gemini dir, so agy opens its wizard in
# every conversation and the first message is never delivered ("Could not deliver the turn to the agy TUI").
# rootfs/bin/omnigent-agy-onboarding-patch.py reuses the real marker only when agy recorded onboarding as complete.
#
#   A  the patch applies to the omnigent releases it was validated against, is idempotent, keeps the pristine file
#   B  the patched function really behaves: the real marker is reused only when complete, in every other case the
#      synthetic complete marker is written -- and the UNPATCHED function shows the bug (the control)
#   C  the guards: version gate, exact anchor, unparsable input, scope, read-only install, --strict
#   D  the wiring: pi-web-start.sh applies it at every start, install.sh `wire` installs it
#   E  the real installed omnigent, when there is one: the anchor is there and the patch applies to a copy
#
#   tests/omnigent-agy-onboarding-patch.sh
#
# Hermetic: temp directories only; nothing outside them is touched (E only reads the installed omnigent).
#
# Environment (all optional):
#   PA_TEST_PYTHON        python to use (default: python3)
#   PA_TEST_INSTALL_HOME  the Pi Agent install whose omnigent section E reads (default: ~/.local/share/pi-agent)
#   PA_TEST_KEEP=1        keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH="$HERE/rootfs/bin/omnigent-agy-onboarding-patch.py"
PY="${PA_TEST_PYTHON:-python3}"
pass=0; fail=0
ok()   { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()   { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; }
die()  { printf 'omnigent-agy-onboarding-patch tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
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
[ -f "$FIX16" ] && [ -f "$FIX24" ] || die "fixtures are missing"

echo "A. applies, is idempotent, keeps the pristine file"
for v in 0.16.0 0.24.0; do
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
done

echo "B. the patched function behaves; the unpatched one shows the bug"
cat > "$WORK/behave.py" <<'PYEOF'
import importlib.util, json, os, sys, tempfile
from pathlib import Path

def load(path):
    spec = importlib.util.spec_from_file_location("agy_bridge_under_test", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

def run(module, real_marker):
    """Seed one isolated dir the way omnigent does; return the isolated marker's parsed content."""
    with tempfile.TemporaryDirectory() as tmp:
        real_home, iso = Path(tmp, "home"), Path(tmp, "iso")
        (iso / "antigravity-cli" / "cache").mkdir(parents=True)
        if real_marker is not None:
            cache = real_home / ".gemini" / "antigravity-cli" / "cache"
            cache.mkdir(parents=True)
            (cache / "onboarding.json").write_bytes(real_marker)
        module._seed_isolated_agy_onboarding_marker(real_home, iso)
        raw = (iso / "antigravity-cli" / "cache" / "onboarding.json").read_bytes()
        try:
            data = json.loads(raw)
        except ValueError:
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
for v in 0.16.0 0.24.0; do
  fix="$HERE/tests/fixtures/agy-bridge-$v-excerpt.py"
  out="$("$PY" -I "$WORK/behave.py" control "$fix" 2>&1)" && ok "$v control: the unpatched function copies an all-false real marker (the bug)" || no "$v control" "$out"
  mod="$WORK/a-$v/lib/python3.12/site-packages/$MODULE_REL"
  out="$("$PY" -I "$WORK/behave.py" patched "$mod" 2>&1)" && ok "$v patched: complete marker reused; every other case gets the synthetic one" || no "$v patched" "$out"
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

echo "D. wiring"
START="$HERE/rootfs/bin/pi-web-start.sh"; INSTALL="$HERE/install.sh"
grep -q 'omnigent-agy-onboarding-patch.py' "$START" && ok "pi-web-start.sh applies the patch" || no "pi-web-start.sh does not mention the patch"
bash -n "$START" && ok "pi-web-start.sh still parses" || no "pi-web-start.sh syntax error"
grep -q 'omnigent-agy-onboarding-patch.py' "$INSTALL" && ok "install.sh wire installs the patch file" || no "install.sh does not list the patch file"
bash -n "$INSTALL" && ok "install.sh still parses" || no "install.sh syntax error"
[ -x "$PATCH" ] && ok "the patch file is executable" || no "the patch file is not executable"
# Run the start-script block itself against a scoped throwaway install.
BLOCK="$(sed -n '/^# agy-onboarding-patch: begin/,/^# agy-onboarding-patch: end/p' "$START")"
if [ -n "$BLOCK" ]; then
  PAH="$WORK/d-start/pah"; mkdir -p "$PAH/bin" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin"
  cp "$PATCH" "$PAH/bin/"; ln -s "$(command -v "$PY")" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  mktree "$PAH/data/omnigent-plugin/uv/tools/omnigent" 0.16.0 "$FIX16" >/dev/null
  { echo 'log() { echo "LOG: $*"; }'; printf '%s\n' "$BLOCK"; echo 'echo BLOCK_DONE'; } > "$WORK/d-start/run.sh"
  out="$(PI_AGENT_HOME="$PAH" bash "$WORK/d-start/run.sh" 2>&1)"
  case "$out" in *"patched "*BLOCK_DONE*) ok "the start-script block applies the patch under the tool's own interpreter";; *) no "start-script block" "$out";; esac
  out="$(PI_AGENT_HOME="$PAH" bash "$WORK/d-start/run.sh" 2>&1)"
  case "$out" in *"already patched"*BLOCK_DONE*) ok "... and a second start is a no-op";; *) no "start-script block, second run" "$out";; esac
  rm -f "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  out="$(PI_AGENT_HOME="$PAH" bash "$WORK/d-start/run.sh" 2>&1)"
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
  cp "$real_sp/$MODULE_REL" "$copy/$MODULE_REL"
  state="$("$PY" -I "$PATCH" --site-packages "$copy" --check 2>&1)"
  case "$state" in
    *"needs the patch"*) ok "omnigent $ver: the real bridge.py carries the anchor (unpatched copy)"
       out="$("$PY" -I "$PATCH" --site-packages "$copy" 2>&1)"
       case "$out" in *"patched "*) ok "... and the patch applies to a copy of it";; *) no "real copy: patch" "$out";; esac;;
    *"already patched"*) ok "omnigent $ver: the installed bridge.py is already patched";;
    *SKIPPING*) skip "omnigent $ver is not a validated release";;
    *) no "real bridge.py" "$state";;
  esac
else
  skip "no installed omnigent under $tool"
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
