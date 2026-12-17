#!/bin/bash
# Omnigent 0.23.0 starts agy without the agent's instructions, and these tests check the backport of what 0.24.0 added.
#
# Why this exists. In 0.23.0 the antigravity-native row of the harness table says instruction_delivery=NOT_DELIVERED: the
# runner knows the agent's instructions and does not give them to agy ("agent instructions not delivered ...
# harness=antigravity-native" in the log). From 0.24.0 on Omnigent writes them as an always-on rule file inside the
# conversation's own isolated agy home. rootfs/bin/omnigent-agy-instructions-patch.py does the same for 0.23.0 -- and also on
# the path the first backport draft missed: reviving a reaped pane, resuming after a runner restart, and a turn that finds
# its pane gone all re-create the terminal through the ensure route, which would have replaced the rule with the bare
# framework text. The rule lives under <bridge dir>/agy-home, never in the user's ~/.gemini and never in the workspace.
#
#   A  applies to the five original 0.23.0 files (committed copies in tests/fixtures/omnigent-0.23.0), is idempotent, keeps
#      the pristine files, and every result has the SHA-256 the script records
#   B  tests/omnigent_agy_instructions_behaviour_test.py: the real functions the patch writes, run directly -- what is
#      written, where, with which mode; symlinks, directories, neighbours; a second launch, a resume, a failed spec lookup;
#      the shape of the patched files; composition with the onboarding and model-switch patches; a failed write part way
#   C  the guards: version gate, exact SHA-256, symlinks, planted .orig, scope, read-only, no space, a write that fails
#      after each possible number of files, --strict, and four concurrent runs
#   D  next to the REAL omnigent 0.23.0 (symlink overlay, real prepare/seed/clear/write sequence); local only, skipped
#      when no omnigent 0.23.0 with its dependencies is at hand
#   E  the installed omnigent, when there is one: --check against a copy of its files
#
#   tests/omnigent-agy-instructions-patch.sh
#
# Hermetic: temp directories only; no network; no agy; nothing outside them is touched (D and E only read an omnigent).
#
# Environment (all optional):
#   PA_TEST_PYTHON            python to use (default: python3); needs only the standard library
#   PA_TEST_OMNIGENT_SP       site-packages of a real omnigent 0.23.0, for section D (default: the install's, if it is 0.23.0)
#   PA_TEST_OMNIGENT_PYTHON   the python of that install (default: its bin/python)
#   PA_TEST_INSTALL_HOME      the Pi Agent install whose omnigent sections D and E read (default: ~/.local/share/pi-agent)
#   PA_TEST_RACE_ROUNDS       rounds of four concurrent runs in section C (default 12)
#   PA_TEST_REQUIRE_REAL  1: a layer that needs a real library FAILS instead of being skipped; 0: skip on purpose; unset:
#                         required where CI is true. tests/ci-real-environment.sh builds the environment for them
#   PA_TEST_KEEP=1            keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH="$HERE/rootfs/bin/omnigent-agy-instructions-patch.py"
BEHAVE="$HERE/tests/omnigent_agy_instructions_behaviour_test.py"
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
die()  { printf 'omnigent-agy-instructions-patch tests: %s\n' "$*" >&2; exit 2; }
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
[ -f "$BEHAVE" ] && [ -f "$FIXDIR/SHA256SUMS.flat" ] || die "fixtures are missing"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-agy-instr-test.XXXXXX")" || die "cannot create a work directory"
cleanup() { chmod -R u+w "$WORK" 2>/dev/null; [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }; rm -rf "${WORK:?}"; }
trap cleanup EXIT

# The five files, in the order the patch writes them. bridge.py first, the capability table last.
NAMES=(bridge.py orchestration.py resource_routes.py app.py harness_plugins.py)
RELS=(omnigent/harnesses/antigravity_native/bridge.py omnigent/runner/native/orchestration.py omnigent/runner/resource_routes.py
      omnigent/runner/app.py omnigent/harness_plugins.py)
# bridge.py is patched by inserting a function at an anchor, so the script pins its result only through this test.
BRIDGE_PATCHED_SHA="7306a098691721b64f2f7efa27d9f28532917ee6065d98bcbc323e0179eb31e7"

# mktree <dir> <omnigent version> -> prints the site-packages path of a throwaway "omnigent" holding the five originals
mktree() {
  local dir="$1" version="$2" sp="$1/lib/python3.12/site-packages" i
  mkdir -p "$sp/omnigent-$version.dist-info"
  printf 'Metadata-Version: 2.4\nName: omnigent\nVersion: %s\n' "$version" > "$sp/omnigent-$version.dist-info/METADATA"
  for i in 0 1 2 3 4; do
    mkdir -p "$(dirname "$sp/${RELS[$i]}")"
    cp "$FIXDIR/${NAMES[$i]}" "$sp/${RELS[$i]}"
    chmod 644 "$sp/${RELS[$i]}"
  done
  printf '%s\n' "$sp"
}
# snap <site-packages> -> one line: the SHA-256 of each of the five files in write order (link / missing when they are not files)
snap() {
  local i out=""
  for i in 0 1 2 3 4; do
    if [ -L "$1/${RELS[$i]}" ]; then out="$out link"
    elif [ -f "$1/${RELS[$i]}" ]; then out="$out $(sha256_file "$1/${RELS[$i]}")"
    else out="$out missing"; fi
  done
  printf '%s\n' "$out"
}
count_orig() { find "$1" -name '*.orig' | wc -l | tr -d ' '; }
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

# What the script records, read through python so that this test never parses python by hand: per file the pristine SHA-256
# and the SHA-256 after the patch (bridge.py has no recorded result: BRIDGE_PATCHED_SHA above).
TABLE="$("$PY" -I -B - "$PATCH" <<'PYEOF'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("agy_instr_patch_table", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print("bridge.py", module.BRIDGE_PRISTINE_SHA256, "-")
for relative, table, _edits in module.GATED:
    first = next(iter(table))
    print(os.path.basename(relative), first, table[first])
PYEOF
)" || die "cannot read the table of $PATCH"
PRISTINE_SHA=(); WANT_SHA=()
for i in 0 1 2 3 4; do
  line="$(printf '%s\n' "$TABLE" | awk -v n="${NAMES[$i]}" '$1 == n')"
  PRISTINE_SHA[$i]="$(printf '%s\n' "$line" | awk '{print $2}')"
  WANT_SHA[$i]="$(printf '%s\n' "$line" | awk '{print $3}')"
done
WANT_SHA[0]="$BRIDGE_PATCHED_SHA"
PRISTINE_SNAP=""; WANT_SNAP=""
for i in 0 1 2 3 4; do PRISTINE_SNAP="$PRISTINE_SNAP ${PRISTINE_SHA[$i]}"; WANT_SNAP="$WANT_SNAP ${WANT_SHA[$i]}"; done

echo "A. applies, is idempotent, keeps the pristine files"
bad=0
while read -r want name; do
  [ -n "$name" ] || continue
  [ "$(sha256_file "$FIXDIR/$name")" = "$want" ] || { no "fixture $name does not match SHA256SUMS.flat"; bad=1; }
done < "$FIXDIR/SHA256SUMS.flat"
[ "$bad" = 0 ] && ok "the committed fixtures match SHA256SUMS.flat"
bad=0
for i in 0 1 2 3 4; do
  [ -n "${PRISTINE_SHA[$i]}" ] && [ "${PRISTINE_SHA[$i]}" = "$(sha256_file "$FIXDIR/${NAMES[$i]}")" ] || { no "the script does not pin the committed ${NAMES[$i]}" "${PRISTINE_SHA[$i]:-nothing}"; bad=1; }
done
[ "$bad" = 0 ] && ok "the script pins the SHA-256 of all five committed 0.23.0 files"
grep -q '^EXPECTED_VERSIONS = \["0.23.0"\]$' "$PATCH" && ok "the version gate is exactly 0.23.0" || no "EXPECTED_VERSIONS is not [\"0.23.0\"]"
[ -x "$PATCH" ] && ok "the patch file is executable" || no "the patch file is not executable"
"$PY" -I "$PATCH" --help >/dev/null 2>&1 && ok "--help works" || no "--help failed"

sp="$(mktree "$WORK/a" 0.23.0)"; SP_A="$sp"
for i in 0 1 2 3 4; do   # stale caches: the patched modules' go, other modules' stay
  cache="$(dirname "$sp/${RELS[$i]}")/__pycache__"; mkdir -p "$cache"
  : > "$cache/${NAMES[$i]%.py}.cpython-312.pyc"; : > "$cache/unrelated.cpython-312.pyc"
done
out="$("$PY" -I "$PATCH" --site-packages "$sp" --check 2>&1)"
case "$out" in *"needs the patch (5 of 5 files"*) ok "--check reports that all five files need the patch";; *) no "--check" "$out";; esac
[ "$(snap "$sp")" = "$PRISTINE_SNAP" ] && [ "$(count_orig "$sp")" = 0 ] && ok "--check wrote nothing" || no "--check changed something"
out="$(umask 077; "$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"patched 5 file(s): bridge.py, orchestration.py, resource_routes.py, app.py, harness_plugins.py"*) ok "patched five files, in the documented order (exit $rc)";; *) no "the patch did not apply" "$out";; esac
[ "$rc" = 0 ] && [ "$(snap "$sp")" = "$WANT_SNAP" ] && ok "every result has the SHA-256 the script records (bridge.py: the one this test pins)" || no "a result's SHA-256 is not the recorded one" "$(snap "$sp")"
bad=0
for i in 0 1 2 3 4; do
  [ "$(sha256_file "$sp/${RELS[$i]}.orig")" = "${PRISTINE_SHA[$i]}" ] || { no "${NAMES[$i]}.orig is not the pristine file"; bad=1; }
  [ "$(mode_of "$sp/${RELS[$i]}")" = 0o644 ] && [ "$(mode_of "$sp/${RELS[$i]}.orig")" = 0o644 ] || { no "the mode of ${NAMES[$i]} or its .orig" "$(mode_of "$sp/${RELS[$i]}") $(mode_of "$sp/${RELS[$i]}.orig")"; bad=1; }
done
[ "$bad" = 0 ] && ok "five pristine .orig files; the mode (0644) of the originals is kept on both, under umask 077"
expected="$( { for i in 0 1 2 3 4; do printf '%s\n%s\n' "${RELS[$i]}" "${RELS[$i]}.orig"; done
               printf 'omnigent-0.23.0.dist-info/METADATA\n'
               for i in 0 1 2 3 4; do printf '%s/__pycache__/unrelated.cpython-312.pyc\n' "$(dirname "${RELS[$i]}")"; done; } | sort -u)"
found="$(cd "$sp" && find . -type f | sed 's|^\./||' | sort)"
[ "$found" = "$expected" ] && ok "nothing else was created: no temporary file, the five stale caches dropped, the unrelated ones kept" || no "unexpected files" "$(diff <(printf '%s\n' "$expected") <(printf '%s\n' "$found") | head -8)"
"$PY" -I -B - "$sp" "${RELS[@]}" <<'PYEOF' && ok "all five results parse" || no "a patched file is not valid python"
import ast, os, sys
sp = sys.argv[1]
for rel in sys.argv[2:]:
    ast.parse(open(os.path.join(sp, rel), encoding="utf-8").read(), filename=rel)
PYEOF
before="$(snap "$sp")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"already patched"*) ok "a second run is a no-op";; *) no "second run" "$out";; esac
[ "$(snap "$sp")" = "$before" ] && ok "... and leaves all five files byte-identical" || no "second run rewrote a file"
out="$("$PY" -I "$PATCH" --site-packages "$sp" --check 2>&1)"
case "$out" in *"already patched"*) ok "--check on a patched install says so";; *) no "--check on patched" "$out";; esac
"$PY" -I "$PATCH" --site-packages "$sp" --strict >/dev/null 2>&1 && ok "--strict is fine with an already patched install" || no "--strict failed on an already patched install"
# The gate is wider only when asked to be (the files are the same, so the SHA-256 gate holds).
sp24="$(mktree "$WORK/a24" 0.24.0)"
out="$("$PY" -I "$PATCH" --site-packages "$sp24" --expected-version 0.24.0 2>&1)"
case "$out" in *"patched 5 file(s)"*) ok "--expected-version 0.24.0 widens the gate";; *) no "--expected-version" "$out";; esac

echo "B. the patched files behave: the real functions, run on copies"
behave "stubbed" "$PY" "$FIXDIR" "$PATCH" "$SP_A"

echo "C. guards"
for v in 0.16.0 0.24.0 0.26.0 0.99.0; do
  sp="$(mktree "$WORK/c-v$v" "$v")"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  case "$out" in *SKIPPING*) ok "omnigent $v is skipped (not validated)";; *) no "version gate $v" "$out";; esac
  [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$PRISTINE_SNAP" ] && [ "$(count_orig "$sp")" = 0 ] && ok "... exit 0, five files untouched, no .orig" || no "version gate $v changed something" "rc=$rc"
done
"$PY" -I "$PATCH" --site-packages "$sp" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "--strict turns a skip into a failure (exit $rc)" || no "--strict did not fail on a skip"
sp="$(mktree "$WORK/c-meta" 0.23.0)"; printf 'Version: 0.99.0\n' > "$sp/omnigent-0.23.0.dist-info/METADATA"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *SKIPPING*"0.99.0"*|*"0.99.0"*SKIPPING*) ok "the version comes from METADATA, not from the directory name";; *) no "METADATA version" "$out";; esac
sp="$(mktree "$WORK/c-two" 0.23.0)"; mkdir -p "$sp/omnigent-0.16.0.dist-info"   # the second one has no METADATA: its name counts
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"cannot tell which omnigent"*) ok "two omnigent dist-infos in one site-packages: refused, not guessed";; *) no "two versions" "$out";; esac
[ "$(snap "$sp")" = "$PRISTINE_SNAP" ] && ok "... and nothing was written" || no "two versions wrote something"

# A file that is not exactly a state the patch knows stops everything before the first write -- bridge.py is the one the
# patch would write first, so it must come out untouched even when the odd file is the last.
for i in 1 2 3 4; do
  sp="$(mktree "$WORK/c-mod$i" 0.23.0)"; printf '# local edit\n' >> "$sp/${RELS[$i]}"; before="$(snap "$sp")"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  case "$out" in *"not patched"*"${NAMES[$i]}"*|*"not patched"*"${RELS[$i]}"*) ok "a modified ${NAMES[$i]} is refused";; *) no "SHA gate on ${NAMES[$i]}" "$out";; esac
  [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$before" ] && [ "$(count_orig "$sp")" = 0 ] && ok "... exit 0, none of the five files written (bridge.py included), no .orig" || no "SHA gate on ${NAMES[$i]} wrote something" "rc=$rc"
done
"$PY" -I "$PATCH" --site-packages "$sp" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "... and --strict fails on it (exit $rc)" || no "--strict did not fail on a modified file"
for what in "empty" "binary"; do
  sp="$(mktree "$WORK/c-$what" 0.23.0)"
  if [ "$what" = empty ]; then : > "$sp/${RELS[3]}"; else printf '\377\376 not utf-8\n' > "$sp/${RELS[3]}"; fi
  before="$(snap "$sp")"; out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  case "$out" in *Traceback*) no "$what app.py ended in a traceback" "$out";; *"not patched"*) ok "an app.py that is $what is logged and refused, no traceback";; *) no "$what app.py" "$out";; esac
  [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$before" ] && ok "... exit 0, untouched" || no "$what app.py: something changed" "rc=$rc"
done
sp="$(mktree "$WORK/c-missing" 0.23.0)"; rm -f "$sp/${RELS[3]}"; before="$(snap "$sp")"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
case "$out" in *"not found"*) ok "a site-packages without app.py is reported";; *) no "missing app.py" "$out";; esac
[ "$rc" = 0 ] && [ "$(snap "$sp")" = "$before" ] && ok "... exit 0, the four others untouched" || no "missing app.py: exit $rc or a write"
out="$("$PY" -I "$PATCH" --site-packages "$WORK/does-not-exist" 2>&1)"
case "$out" in *"not a directory"*) ok "a --site-packages that is not a directory is reported";; *) no "bad --site-packages" "$out";; esac

# Symlinks: a link at a target or on the way to it is not followed, and nothing else is written either.
for i in 0 3; do
  sp="$(mktree "$WORK/c-link$i" 0.23.0)"; cp "$FIXDIR/${NAMES[$i]}" "$WORK/c-link$i/outside"; rm "$sp/${RELS[$i]}"; ln -s "$WORK/c-link$i/outside" "$sp/${RELS[$i]}"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
  case "$out" in *"is a symlink"*) ok "a symlinked ${NAMES[$i]} is refused";; *) no "symlinked ${NAMES[$i]}" "$out";; esac
  [ "$(sha256_file "$WORK/c-link$i/outside")" = "${PRISTINE_SHA[$i]}" ] && [ ! -e "$WORK/c-link$i/outside.orig" ] && [ -L "$sp/${RELS[$i]}" ] && [ "$(count_orig "$sp")" = 0 ] && ok "... the file it points to is untouched, nothing else was written" || no "the symlinked ${NAMES[$i]} was written through"
done
sp="$(mktree "$WORK/c-dirlink" 0.23.0)"; mv "$sp/omnigent/runner/native" "$WORK/c-dirlink/moved"; ln -s "$WORK/c-dirlink/moved" "$sp/omnigent/runner/native"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"is a symlink"*) ok "a symlinked package directory on the way is refused";; *) no "symlinked directory" "$out";; esac
[ "$(sha256_file "$WORK/c-dirlink/moved/orchestration.py")" = "${PRISTINE_SHA[1]}" ] && [ "$(sha256_file "$sp/${RELS[0]}")" = "${PRISTINE_SHA[0]}" ] && ok "... nothing was written through it, bridge.py is untouched" || no "the symlinked directory was written through"
# A planted backup name: refused before ANY file is written, whichever file it belongs to.
for i in 0 4; do
  sp="$(mktree "$WORK/c-plant$i" 0.23.0)"; before="$(snap "$sp")"
  ln -s "$WORK/c-plant$i/outside-orig" "$sp/${RELS[$i]}.orig"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  case "$out" in *"not a regular file"*) ok "a dangling symlink at ${NAMES[$i]}.orig makes the patch refuse";; *) no "planted ${NAMES[$i]}.orig" "$out";; esac
  [ ! -e "$WORK/c-plant$i/outside-orig" ] && [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$before" ] && [ "$(count_orig "$sp")" = 1 ] && ok "... nothing created at the link's target, none of the five files written, no other .orig made" || no "planted ${NAMES[$i]}.orig: something was written" "rc=$rc"
done
sp="$(mktree "$WORK/c-keep" 0.23.0)"
for i in 0 1 2 3 4; do printf 'an older backup of %s\n' "${NAMES[$i]}" > "$sp/${RELS[$i]}.orig"; done
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched 5 file(s)"*) ok "existing regular .orig files do not stop the patch";; *) no "existing .orig" "$out";; esac
bad=0; for i in 0 1 2 3 4; do [ "$(cat "$sp/${RELS[$i]}.orig")" = "an older backup of ${NAMES[$i]}" ] || bad=1; done
[ "$bad" = 0 ] && ok "... and are kept as they are" || no "an existing .orig was overwritten"
sp="$(mktree "$WORK/c-tmpname" 0.23.0)"; printf 'KEEP\n' > "$WORK/c-tmpname/outside"
ln -s "$WORK/c-tmpname/outside" "$sp/${RELS[3]}.patch-tmp"; ln -s "$WORK/c-tmpname/outside" "$sp/${RELS[3]}.tmp"
out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"
case "$out" in *"patched 5 file(s)"*) ok "symlinks planted at guessable temporary names do not matter";; *) no "planted tmp names" "$out";; esac
[ "$(cat "$WORK/c-tmpname/outside")" = KEEP ] && [ -f "$sp/${RELS[3]}" ] && [ ! -L "$sp/${RELS[3]}" ] && ok "... nothing was written through them" || no "a planted tmp name was written through"
sp="$(mktree "$WORK/c-mode" 0.23.0)"; chmod 444 "$sp/${RELS[3]}"
"$PY" -I "$PATCH" --site-packages "$sp" >/dev/null 2>&1
[ "$(mode_of "$sp/${RELS[3]}")" = 0o444 ] && ok "a read-only (0444) app.py keeps its mode" || no "mode 0444" "$(mode_of "$sp/${RELS[3]}")"

# Scope: a scoped install must not patch an omnigent outside PI_AGENT_HOME.
OWN="$WORK/c-scope/own"; OTHER="$WORK/c-scope/other"; mkdir -p "$OWN" "$WORK/c-scope/home"
mktree "$OTHER/tool" 0.23.0 >/dev/null; mktree "$OWN/tool" 0.23.0 >/dev/null
export HOME_SAVED="$HOME"; export HOME="$WORK/c-scope/home"   # the default roots then point nowhere: nothing real can be reached
out="$(PI_AGENT_HOME="$OWN" "$PY" -I "$PATCH" --tool-dir "$OTHER/tool" 2>&1)"
case "$out" in *"outside PI_AGENT_HOME"*) ok "an omnigent outside PI_AGENT_HOME is refused";; *) no "scope guard" "$out";; esac
[ "$(snap "$OTHER/tool/lib/python3.12/site-packages")" = "$PRISTINE_SNAP" ] && ok "... and was not touched" || no "scope guard patched the other install"
out="$(PI_AGENT_HOME="$OWN" "$PY" -I "$PATCH" --tool-dir "$OWN/tool" 2>&1)"
case "$out" in *"patched 5 file(s)"*) ok "an omnigent inside PI_AGENT_HOME is patched (--tool-dir)";; *) no "scope: inside" "$out";; esac
mktree "$WORK/c-root/tool" 0.23.0 >/dev/null
out="$("$PY" -I "$PATCH" --root "$WORK/c-root/tool" 2>&1)"
case "$out" in *"patched 5 file(s)"*) ok "--root is an alias of --tool-dir";; *) no "--root" "$out";; esac
out="$(PI_AGENT_HOME="$WORK/c-nohome/pi" "$PY" -I "$PATCH" --tool-dir "$WORK/c-nothing" 2>&1)"; rc=$?
case "$out" in *"nothing to patch"*) ok "no omnigent anywhere: reported, exit $rc";; *) no "no install" "$out";; esac
[ "$rc" = 0 ] && ok "... exit 0" || no "no install: exit $rc"
PI_AGENT_HOME="$WORK/c-nohome/pi" "$PY" -I "$PATCH" --tool-dir "$WORK/c-nothing" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "... and --strict fails" || no "--strict on no install"
export HOME="$HOME_SAVED"

# A read-only install, no room on the disk, and a write that fails: reported, never fatal, never a state that does not import.
if [ "$(id -u)" != 0 ]; then
  sp="$(mktree "$WORK/c-ro" 0.23.0)"; before="$(snap "$sp")"; chmod 555 "$sp/omnigent/runner"
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  chmod 755 "$sp/omnigent/runner"
  case "$out" in *"read-only"*|*"not writable"*) ok "a read-only directory among the five is reported, not fatal (exit $rc)";; *) no "read-only guard" "$out";; esac
  [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$before" ] && [ "$(count_orig "$sp")" = 0 ] && ok "... exit 0, none of the five files written (bridge.py's own directory was writable), no .orig" || no "read-only guard changed something" "rc=$rc"
else
  skip "read-only install (running as root)"
fi
cat > "$WORK/inject.py" <<'PYEOF'
import collections, errno, importlib.util, os, shutil, sys
patch, sp, mode = sys.argv[1:4]
spec = importlib.util.spec_from_file_location("agy_instr_patch_under_test", patch)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
sys.argv = [patch, "--site-packages", sp, *sys.argv[4:]]
if mode == "nospace":
    usage = collections.namedtuple("usage", "total used free")
    module.shutil.disk_usage = lambda directory: usage(10 ** 9, 10 ** 9 - 1000, 1000)
else:   # "replace-after-<n>": the first n replacements work, every later one runs out of space
    allowed = int(mode.rsplit("-", 1)[1])
    real, calls = os.replace, [0]

    def replace(src, dst):
        calls[0] += 1
        if calls[0] > allowed:
            raise OSError(errno.ENOSPC, "No space left on device")
        return real(src, dst)

    module.os.replace = replace
sys.exit(module.main())
PYEOF
sp="$(mktree "$WORK/c-nospace" 0.23.0)"
out="$("$PY" -I -B "$WORK/inject.py" "$PATCH" "$sp" nospace 2>&1)"; rc=$?
case "$out" in *"free"*"nothing written"*) ok "not enough free space: reported before anything is written";; *) no "no-space guard" "$out";; esac
[ "$rc" = 0 ] && [ "$(snap "$sp")" = "$PRISTINE_SNAP" ] && [ "$(count_orig "$sp")" = 0 ] && ok "... exit 0, five files untouched, no .orig" || no "no-space guard changed something" "rc=$rc"
for k in 0 1 2 3 4; do
  sp="$(mktree "$WORK/c-fail$k" 0.23.0)"
  out="$("$PY" -I -B "$WORK/inject.py" "$PATCH" "$sp" "replace-after-$k" 2>&1)"; rc=$?
  want=""; for i in 0 1 2 3 4; do if [ "$i" -lt "$k" ]; then want="$want ${WANT_SHA[$i]}"; else want="$want ${PRISTINE_SHA[$i]}"; fi; done
  case "$out" in *"stopped part way"*) ok "the disk fills up after $k of 5 files: reported as stopped part way";; *) no "failing write after $k" "$out";; esac
  [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$want" ] && ok "... exit 0, exactly the first $k files are patched, the others are as they were" || no "failing write after $k: wrong state" "rc=$rc $(snap "$sp")"
  extra="$(cd "$sp" && find . -type f | sed 's|^\./||' | grep -v -E '\.(py|orig)$|METADATA$' || true)"
  [ -z "$extra" ] && ok "... and no temporary file is left behind" || no "failing write after $k left $extra"
  "$PY" -I -B - "$sp" "$k" "${RELS[@]}" <<'PYEOF' && ok "... every file that is there still parses, and the antigravity row still says nothing is delivered until the last file is in" || no "the part-way state is not consistent"
import ast, os, sys
sp, k, rels = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
for rel in rels:
    ast.parse(open(os.path.join(sp, rel), encoding="utf-8").read(), filename=rel)
table = open(os.path.join(sp, rels[4]), encoding="utf-8").read()
start = table.index('"antigravity-native": _C(')          # (other harnesses' rows say AGENT_STARTUP_ADDITIVE already)
row = table[start:table.index("\n    ),\n", start)]
assert (k == 5) == ("instruction_delivery=_ID.AGENT_STARTUP_ADDITIVE" in row), "the table changed before the other four files"
PYEOF
  if [ "$k" -gt 0 ]; then
    out="$("$PY" -I "$PATCH" --site-packages "$sp" --check 2>&1)"
    case "$out" in *"needs the patch ($((5 - k)) of 5 files"*) ok "... --check names the $((5 - k)) files that are left";; *) no "--check after $k" "$out";; esac
  fi
  out="$("$PY" -I "$PATCH" --site-packages "$sp" 2>&1)"; rc=$?
  [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$WANT_SNAP" ] && ok "... the next run finishes the job, with the recorded results" || no "run after a failed write ($k)" "$out"
  bad=0; for i in 0 1 2 3 4; do [ "$(sha256_file "$sp/${RELS[$i]}.orig")" = "${PRISTINE_SHA[$i]}" ] || bad=1; done
  [ "$bad" = 0 ] && ok "... and every .orig is the pristine file" || no ".orig after a failed write ($k)"
done
sp="$(mktree "$WORK/c-failstrict" 0.23.0)"
"$PY" -I -B "$WORK/inject.py" "$PATCH" "$sp" "replace-after-2" --strict >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "under --strict a part-way stop fails the build (exit $rc)" || no "--strict on a part-way stop"

# Four runs at once (the start script and a person, or two hosts of one install) leave five valid files.
cat > "$WORK/race.py" <<'PYEOF'
import hashlib, importlib.util, os, subprocess, sys, tempfile, threading
py, patch, fixdir, work, bridge_final = sys.argv[1:6]
spec = importlib.util.spec_from_file_location("agy_instr_patch_race", patch)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
rounds = int(os.environ.get("PA_TEST_RACE_ROUNDS", "12"))
items = [("bridge.py", module.BRIDGE_PATH, module.BRIDGE_PRISTINE_SHA256, bridge_final)]
for relative, table, _edits in module.GATED:
    first = next(iter(table))
    items.append((os.path.basename(relative), relative, first, table[first]))
pristine = {name: open(os.path.join(fixdir, name), "rb").read() for name, *_ in items}
problems = []
for n in range(rounds):
    root = tempfile.mkdtemp(prefix="race-", dir=work)
    sp = os.path.join(root, "lib", "python3.12", "site-packages")
    os.makedirs(os.path.join(sp, "omnigent-0.23.0.dist-info"))
    with open(os.path.join(sp, "omnigent-0.23.0.dist-info", "METADATA"), "w") as handle:
        handle.write("Version: 0.23.0\n")
    for name, relative, _first, _final in items:
        path = os.path.join(sp, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(pristine[name])
    stop, seen = threading.Event(), []

    def reader():
        # A reader must only ever see a pristine file or a complete patched one -- each file on its own.
        while not stop.is_set():
            for name, relative, first, final in items:
                try:
                    with open(os.path.join(sp, relative), "rb") as handle:
                        digest = hashlib.sha256(handle.read()).hexdigest()
                    if digest not in (first, final):
                        seen.append(f"{name}: partial or foreign content")
                except Exception as exc:
                    seen.append(f"{name}: {type(exc).__name__}")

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
    bad = [o.strip() for o in outs if any(word in o for word in ("cannot", "Traceback", "not a regular", "stopped part way", "not patched"))]
    if bad:
        problems.append(f"round {n}: a run reported an error: " + " | ".join(bad)[:300])
    if seen:
        problems.append(f"round {n}: a reader saw {sorted(set(seen))[:3]}")
    for name, relative, _first, final in items:
        with open(os.path.join(sp, relative), "rb") as handle:
            if hashlib.sha256(handle.read()).hexdigest() != final:
                problems.append(f"round {n}: {name} is not the recorded patched file")
        with open(os.path.join(sp, relative) + ".orig", "rb") as handle:
            if handle.read() != pristine[name]:
                problems.append(f"round {n}: {name}.orig is not the pristine file")
    found = sorted(os.path.relpath(os.path.join(d, f), sp) for d, _dirs, files in os.walk(sp) for f in files)
    expected = sorted([os.path.join("omnigent-0.23.0.dist-info", "METADATA")]
                      + [relative for _n, relative, _a, _b in items] + [relative + ".orig" for _n, relative, _a, _b in items])
    if found != expected:
        problems.append(f"round {n}: left behind {sorted(set(found) ^ set(expected))}")
if problems:
    print("; ".join(problems)[:1500])
    sys.exit(1)
print("ok")
PYEOF
out="$("$PY" -I -B "$WORK/race.py" "$PY" "$PATCH" "$FIXDIR" "$WORK" "$BRIDGE_PATCHED_SHA" 2>&1)" && ok "four concurrent runs, ${PA_TEST_RACE_ROUNDS:-12} rounds: every run exits 0, readers never see a partial file, the results are the recorded ones, pristine .orig files, nothing left behind" || no "concurrent runs" "$out"

echo "D. next to the real omnigent 0.23.0 (local check)"
OSP="${PA_TEST_OMNIGENT_SP:-}"; OPY="${PA_TEST_OMNIGENT_PYTHON:-}"
if [ -z "$OSP" ]; then
  tool="$INSTALL_HOME/data/omnigent-plugin/uv/tools/omnigent"
  OSP="$(ls -d "$tool"/lib/python3.*/site-packages 2>/dev/null | tail -1)"
  [ -z "$OPY" ] && OPY="$tool/bin/python"
fi
if [ -n "$OSP" ] && [ -d "$OSP/omnigent-0.23.0.dist-info" ] && [ -n "$OPY" ] && [ -x "$OPY" ]; then
  # -I: no user site, no bytecode written into the install (-B); the install is only read
  if "$OPY" -I -B -c 'import psutil, httpx' >/dev/null 2>&1; then
    behave "overlay" "$OPY" --overlay "$FIXDIR" "$PATCH" "$SP_A" "$OSP"
  else
    skip_real "that python cannot import the omnigent dependencies"
  fi
else
  skip_real "no omnigent 0.23.0 with its python at hand (set PA_TEST_OMNIGENT_SP and PA_TEST_OMNIGENT_PYTHON)"
fi

echo "E. the installed omnigent"
tool="$INSTALL_HOME/data/omnigent-plugin/uv/tools/omnigent"
real_sp="$(ls -d "$tool"/lib/python3.*/site-packages 2>/dev/null | tail -1)"
if [ -n "$real_sp" ] && [ -f "$real_sp/${RELS[0]}" ]; then
  ver="$(ls -d "$real_sp"/omnigent-*.dist-info 2>/dev/null | head -1 | sed 's|.*/omnigent-||; s|\.dist-info||')"
  copy="$WORK/e-real/lib/python3.12/site-packages"; mkdir -p "$copy/omnigent-$ver.dist-info"
  complete=1
  for i in 0 1 2 3 4; do
    mkdir -p "$(dirname "$copy/${RELS[$i]}")"
    if [ -f "$real_sp/${RELS[$i]}.orig" ]; then src="$real_sp/${RELS[$i]}.orig"; else src="$real_sp/${RELS[$i]}"; fi
    [ -f "$src" ] && cp "$src" "$copy/${RELS[$i]}" || complete=0
  done
  state="$("$PY" -I "$PATCH" --site-packages "$copy" --check 2>&1)"
  case "$state" in
    *"needs the patch (5 of 5"*) ok "omnigent $ver: its files (or their .orig) are the 0.23.0 originals; a copy needs the patch";;
    *"already patched"*) ok "omnigent $ver: the installed files are already patched";;
    *SKIPPING*) skip_real "omnigent $ver is not a release this patch was validated against";;
    *) [ "$complete" = 1 ] && no "installed omnigent $ver" "$state" || skip_real "the installed omnigent lacks some of the files";;
  esac
else
  skip_real "no installed omnigent under $tool (PA_TEST_INSTALL_HOME names the install to read)"
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
