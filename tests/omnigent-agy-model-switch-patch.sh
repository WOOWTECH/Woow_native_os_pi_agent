#!/bin/bash
# The Omnigent host can list and switch the model of an Antigravity conversation (docs/OMNIGENT-PATCHES.md).
#
# Why this exists. Omnigent 0.23.0 starts an Antigravity conversation on the model chosen on the page, but cannot list agy's
# models afterwards or change them (docs/OPERATIONS-GOTCHAS.md section 28): the host answers "model options are unsupported
# for harness 'antigravity-native'" and a model change is not forwarded to agy. rootfs/bin/omnigent-agy-model-switch-patch.py
# adds that on the host side. It changes six files of the Omnigent package, so the test is about it being exactly right.
#
#   A  the fixtures are the release's own bytes (tests/fixtures/omnigent-0.23.0), and the patch's tables agree with them and
#      with the pinned hashes of the result (model_option_routes.py, connect.py and app.py are the bytes of the 0.23.0 test
#      bed of 2026-12-17; models.py, bridge.py and native_controls.py are those of the rewrites of 2026-12-18: the text of
#      the morning of that day ran once on a real agy (docs/OMNIGENT-PATCHES.md, "What was checked"), the changes made
#      after that run, which the pinned bytes of bridge.py and native_controls.py carry, were run only against fakes)
#   B  it applies to the stock package: six files, the tested bytes, .orig of the five that existed, modes kept, a hard link
#      into a package cache not written through, --check writes nothing, a second run is a no-op
#   C  it coexists with omnigent-agy-onboarding-patch.py on bridge.py: either order gives the same bytes
#   D  the guards: every file that is not exactly the release's own (or this patch's result), a foreign models.py, another
#      inject_model_command, a missing anchor or helper, a version that is not 0.23.0 -- each refuses, writes NOTHING, exits
#      0 (non-zero with --strict); and the state of the 0.23.0 test bed of 2026-12-17 (a hand-patched tree without .orig files for
#      most of the files): refused, the documented recovery from the .orig files of an earlier build of this patch does not
#      help there, the documented recovery for a hand-patched tree (delete models.py and the stale .orig, put the five
#      files of a stock wheel back, run the step again) does
#   E  the write: stopped part way (read-only directory) leaves a package that imports and the next run completes it, names
#      somebody planted are not followed, concurrent runs always end in the tested bytes and readers never see a partial file
#   F  the scope: --tool-dir, PI_AGENT_HOME, the default roots
#   G  the wiring that the patch adds: every name the lazily imported statements need is defined, the function's own names
#      resolve (checked with ast, independently of the patch's own check), and the dispatch in app.py reaches the two names that
#      the patch adds to create_runner_app() (a symtable check)
#   H  the behaviour. inject_model_command driven against a fake agy terminal on a fake clock (a screen built from what was
#      captured from agy 1.5.25 and from the strings of its binary; the screens of a terminal that is still starting and
#      the layouts of the list under the box other than the adjacent rows are ASSUMPTIONS, nothing of them was captured;
#      the list for `/model <id>` as a real run drew it (the rows with their names padded to one column, the key hint, a
#      footer with only the model, and after a wake "No matches") is built in as well, and a scenario compares the fake's
#      screens with the captured text):
#      the input box before the command (empty, agy's own mode hints also wrapped over rows in a narrow pane, somebody's
#      text, a paste placeholder), a terminal that is still starting (a blank pane, only the header, the header and one rule,
#      the box without its footer; the idle footer comes after 0.7 s up to 9 s: it is waited for as long as the deadline
#      leaves, 7.5 s of the runner's 13, and only agy's working marker means busy; a wait that runs out is "still starting"
#      with its own code and nothing typed; the borders of a table or a code block that agy replays above a box that is not
#      drawn yet are not the box), the list (never shown, another row highlighted, only the requested row, ids that
#      are the end or start of other ids, and every row under the box: blank rows between the rows, headings, the same row
#      twice; a list drawn above the box, a layout no real agy has shown, is not taken for agy's list at all: kit 0.2.19 let
#      its highlight marker pick there, and so took a message of the transcript that ends with the id for the highlighted
#      row and pressed Enter with no list open, R6-1 of its review; and a list that reads
#      "No matches" because agy's catalog is not loaded after a wake, which agy reads again only at a key: about every 0.8 s a
#      pair of keystrokes, Backspace and the id's last character, leaves the box as it was and makes agy read it; a catalog
#      that loads at some moment succeeds, one that never loads gives up cleanly with nothing left in the box, a pair that
#      garbles the box -- character lost, another one, Backspace deleting two, one that arrives late -- fails closed with
#      its own code and no Enter), the answer (the requested model, another model, "already set", a wrapped name, a stale
#      answer that never counts, scroll-off, and agy's own answer accepted as soon as it is on the screen and new since Enter
#      while agy is still busy with a message), the runner asked again (idle_check: right before typing, at every look at the
#      list, before every pair, right before Enter; a message or a turn gives 409 after the box was cleaned, a box that a
#      delivery has taken over is left alone, an exception is not swallowed), the two waits and the bound
#      of the whole call, and the taking-out of what was typed on every failure before Enter (and after Enter when the
#      command is still in the box), with Escape for a list that stays open and an honest message when nothing works. With
#      the deadline that the runner gives it: a slow terminal, a late footer, a slow list, a slow answer, a tmux call that
#      hangs, a sweep of 3240 combinations of deadline, terminal, footer delay and tmux speed, none of which may end after
#      the deadline, give a reason that is not true of what was typed, or leave the command in the box without saying so, and
#      a sweep of 7200 combinations of deadline, footer, catalog, keystroke faults, tmux speed and a runner that finds a
#      message or a turn at some moment, with the keys held to the command, whole pairs, Enter or the clean-up, Enter only
#      with the command in the box and the requested row highlighted, and the runner's look right before every pair and Enter. The
#      text of 2026-12-17 (tests/fixtures/agy-inject-model-command.2026-12-17.py) is the CONTROL: these scenarios must catch
#      it. The runner's handler cut out of the patched native_controls.py: the ONE deadline (13 s, answered by 14 s at the
#      latest: a wake of up to 5 s and those 14 s fit in the 20 s the server waits) with a slow `agy models`, a labels lookup that is slow, fails (error, refusal, a body that is not the labels)
#      or is empty (not an error) and a thread that does not return; the catalog taken from the cache when it is known; the
#      answer BEFORE the server is told the model (a mirror that never answers does not hold it, a failed one publishes as
#      before), also when the thread confirms the switch after the request was answered, given up or cancelled (told once,
#      never for a switch that was not confirmed); one change at a time for a conversation, also when a request was given up;
#      no change while a message is delivered or waits for agy to turn idle (a queued message, a place in the ingest line,
#      arriving while the labels or the list are waited for, and, through the look that the thread that types is given,
#      arriving after the command was typed); a refusal's reason, status and code reach the caller, a refusal
#      that waits for the person says so, every other error keeps the generic answer; and, together with the real
#      inject_model_command on fake terminals on the real clock, the whole chain (also a terminal that starts after 2.5 s,
#      one that never gets its footer, a wake whose catalog is not loaded when the list is first drawn, and a message that
#      comes in after the command was typed).
#      F1 (round 5 of 0.2.19): the runner's table of the terminal's status is NOT read as "a turn is running": the reader
#      of a woken conversation replays its history into it (a running and an idle edge for every turn it ever had), and a
#      replayed edge looks like a live one; scenarios in which the table says running, waiting or idle before the request
#      and flips while the thread types (also on a fake terminal on the real clock, together with the real function: the
#      first pick switches), and in which a turn that the runner drives, a message that is queued or holds a place in the
#      ingest line, and agy's own working marker still refuse, with nothing typed or the box cleaned and Enter not pressed.
#      F2: a model change that finds no harness (the runner drops the agent's spec when the first message of a conversation
#      is taken in) while a message or a turn is in flight waits for the harness, at most 3 s and inside the same 13 s, and
#      then goes on or is answered 503 `session_not_ready` (the server takes a 2xx for "applied" and a 503 for "not applied");
#      with nothing in flight the release's own 204 stays; the dispatch in app.py (the `model_change` branch, cut out of the
#      patched file) is run with the function and the handler.
#      F4 (round 6 of 0.2.19): the model's ID is the key of a row of agy's list, not its display name. A row is the requested one
#      when its last field is exactly the id, so a list that spells the name otherwise than `agy models` ("Gemini 4 Hydrogen (High)"
#      against "Gemini Hydrogen (High)", the reverse, or another name altogether) still switches; an id that is the start of another
#      id or its end, a row with something after the id and a line that holds only the id (the end of a wrapped row) are not the
#      row; whatever agy draws under the box is its list (a transcript row that ends with the id is not); agy's answer counts in the
#      catalog's spelling and in the spelling of the row that was highlighted when Enter was pressed (never a stale row, never the
#      name of a row that was not selected); and a wait that ends with a row of exactly the id on the screen says what kept Enter
#      from being pressed (the box did not read the command, no key hint of an open list, another row highlighted), "did not show"
#      only when no such row is there.
#      models.py against a fake `agy models` (tabs, escape codes, duplicates, errors, the 300 s catalog, one run
#      of `agy models` for any number of callers, a caller that runs out of time while the run goes on, failures shared and
#      never cached)
#   I  with PA_TEST_OMNIGENT_PYTHON (a python that has Omnigent 0.23.0 and its dependencies): the patched copy of the real
#      package imports, and the scenarios of H run again on the real bridge module and in the namespace of the real
#      native_controls module (real JSONResponse, Response, httpx, asyncio and logger). Skipped on a machine without it; a
#      FAILURE where CI is set or PA_TEST_REQUIRE_REAL=1 (the CI job builds that environment: tests/ci-real-environment.sh)
#
#   tests/omnigent-agy-model-switch-patch.sh
#
# Hermetic and offline: temp directories only (about 1 MB a tree, the five files of tests/fixtures/omnigent-0.23.0); nothing
# outside them is touched, HOME is a temp directory too, and no agy, tmux or Omnigent is started. The terminal of section H is
# a fake in Python; no tmux runs. So none of this shows what a real agy, a real tmux or a real server does: the one run on
# real ones (2026-12-18, docs/OMNIGENT-PATCHES.md, "What was checked") was made by hand, and is not repeated here.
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

# The files of the tested patch, in the order the patch writes them, and the SHA-256 of what each must become.
# model_option_routes.py, connect.py and app.py are the bytes that were run on the 0.23.0 test bed on 2026-12-17. models.py,
# bridge.py and native_controls.py are the bytes of the rewrites of 2026-12-18 (the box before the command, the highlighted row,
# the model named in agy's answer, the waits, the clearing, the reasons the runner returns, and for the page's model pick the one
# deadline, the shared catalog with its single flight, the answer before the server is told the model): written and checked by AI
# against fakes (a fake agy terminal, a fake `agy models`, stand-ins for the server) and the import of the real package, NOT run
# on a test bed. The two files that changed again after the second real run (bridge.py: the pair of keystrokes that makes agy read
# an empty list again, agy's own answer taken as soon as it is seen, the box found at the composer, the runner asked again before
# every key that matters; native_controls.py: the deadline of 13 s and the runner's check handed to the function) were checked the
# same way and never met a real agy. The patch's data is checked against these, not against itself.
ANT=harnesses/antigravity_native
SIX="$ANT/models.py $ANT/bridge.py runner/native_controls.py runner/model_option_routes.py host/connect.py runner/app.py"
FIVE="$ANT/bridge.py runner/native_controls.py runner/model_option_routes.py host/connect.py runner/app.py"
golden() { case "$1" in
  "$ANT/models.py")                  echo 50b86826bcee1db7ee4e3636f5a10f03287d840d94bbe600adb73ceb02aa1082;;
  "$ANT/bridge.py")                  echo de2708667659bcfc971531374a3791fa8abf4c309a9258d167db5d559b3d6e4c;;
  runner/native_controls.py)         echo 474d7c26c048efa5d1bc4633f4ceff2e4d6241d5a9c075e0a5e897c766c71f16;;
  runner/model_option_routes.py)     echo 64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972;;
  host/connect.py)                   echo cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c;;
  runner/app.py)                     echo 4691e67fc7f54be559b5bb5bc5c6fb731034010fd8fe9b53bb237ef33fb6ac49;;
esac; }
# bridge.py after BOTH patches (either order), and after the onboarding patch alone
BRIDGE_BOTH=fc1dc43ea76170a41fd0c9ee86cda61ac57e42c03407f0fce879a5c26ad0cc35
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
# A host that was patched by hand or by an earlier text (the state of the 0.23.0 test bed of 2026-12-17, MS-F): models.py and native_controls.py
# are another text, bridge.py holds another inject_model_command and its .orig is that same file (so it is not the release's own), and the
# files the earlier text and this patch agree on are already the result and have no .orig. The patch refuses it. What docs/OMNIGENT-PATCHES.md
# says about it ("Upgrading a host that has the earlier text") must work on exactly that state: the restore from the .orig files that suits a
# tree patched by the candidate of 3cc8977 does not (there is no native_controls.py.orig, and bridge.py.orig has the function), and the other
# recipe does (delete models.py and the stale .orig, put the five files of a stock wheel back, run the step again).
sp="$(mktree "$WORK/d-testbed")"; run --site-packages "$sp" >/dev/null
(cd "$sp/omnigent" && printf 'x = 1\n' > "$ANT/models.py" && cp "$FIX/omnigent/runner/native_controls.py" runner/native_controls.py && echo '# an earlier text' >> runner/native_controls.py \
  && rm -f runner/native_controls.py.orig runner/model_option_routes.py.orig host/connect.py.orig runner/app.py.orig \
  && cp "$FIX/omnigent/$ANT/bridge.py" "$ANT/bridge.py" && printf '\n\ndef inject_model_command():\n    pass\n' >> "$ANT/bridge.py" && cp "$ANT/bridge.py" "$ANT/bridge.py.orig")
before="$(snap "$sp")"; out="$(run --site-packages "$sp")"; run --site-packages "$sp" --strict >/dev/null; rc=$?
if [ "$rc" = 1 ] && [ "$(snap "$sp")" = "$before" ]; then ok "the test bed's state (a foreign models.py, a hand-patched native_controls.py, a bridge.py with another function, no .orig for the rest): refused, nothing written, exit 1 with --strict"
else no "the test bed's state is not refused cleanly" "exit $rc: $out"; fi
cp -R "$sp" "$WORK/d-testbed-old" 2>/dev/null; o="$WORK/d-testbed-old"
(cd "$o/omnigent" && cp "$ANT/bridge.py.orig" "$ANT/bridge.py" && rm -f "$ANT/models.py")
out="$(run --site-packages "$o" --strict)"; rc=$?
[ "$rc" = 1 ] && case "$out" in *"not patched"*) ok "... the restore from the .orig files (right for a tree that an earlier build of this patch wrote) does not help there: still refused";; *) no "the old recovery on the test bed's state" "$out";; esac || no "the old recovery on the test bed's state: exit $rc" "$out"
(cd "$sp/omnigent" && rm -f "$ANT/models.py" "$ANT/bridge.py.orig" && for f in $FIVE; do cp "$FIX/omnigent/$f" "$f"; done)
out="$(run --site-packages "$sp" --strict)"; rc=$?
if [ "$rc" = 0 ] && is_golden "$sp"; then ok "... and the documented recipe (delete models.py and the stale bridge.py.orig, put the five files of a stock wheel back, run the step again) patches all six files to the tested bytes"
else no "the documented recovery does not work on the test bed's state" "exit $rc: $out"; fi
bad=""; for f in $FIVE; do [ "$(sha256_file "$sp/omnigent/$f.orig")" = "$(sha256_file "$FIX/omnigent/$f")" ] || bad="$bad $f"; done
[ -z "$bad" ] && ok "... and every .orig is the release's own file again" || no "a .orig is not the release's own" "$bad"
# A host that kit 0.2.19 patched. A new kit does not install Omnigent again (the plugin replaces its Omnigent for another version or a
# damaged copy only), so such a host still has the function as 0.2.19 inserted it (the fixture below is that very text) and the other
# five files as this patch leaves them, with the .orig files that 0.2.19's first run kept. That exact text (EARLIER_BRIDGE_FUNCTIONS, by
# SHA-256) is replaced in its place: one file is written, its bytes are a fresh patch's (alone and with the onboarding patch), the .orig
# stays, and --check says the patch is needed. Text that is neither this patch's nor an earlier kit's is still refused, also when it is
# the 0.2.19 text with one character changed. Before this, the patch refused the 0.2.19 function at every start and kept it.
OLDFN0219="$HERE/tests/fixtures/omnigent-0.23.0-agy-model-switch.kit-0.2.19.inject_model_command.py.txt"
[ -f "$OLDFN0219" ] || die "missing $OLDFN0219 (the function as kit 0.2.19 inserted it)"
if pyt "$PATCH" "$OLDFN0219" <<'PYEOF'
import hashlib, importlib.util, sys
spec = importlib.util.spec_from_file_location("patch", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
old = open(sys.argv[2], encoding="utf-8").read()
assert m.EARLIER_BRIDGE_FUNCTIONS.get(hashlib.sha256(old.encode("utf-8")).hexdigest()) == "kit 0.2.19", "the fixture is not the text the table names"
assert old.startswith("def inject_model_command(") and old != m.BRIDGE_FUNCTION_SOURCE, "the fixture is this patch's own text"
assert len(m.EARLIER_BRIDGE_FUNCTIONS) == len(set(m.EARLIER_BRIDGE_FUNCTIONS)) and hashlib.sha256(m.BRIDGE_FUNCTION_SOURCE.encode("utf-8")).hexdigest() not in m.EARLIER_BRIDGE_FUNCTIONS
PYEOF
then ok "EARLIER_BRIDGE_FUNCTIONS names the 0.2.19 fixture (kit 0.2.19), and not this patch's own text"; else no "EARLIER_BRIDGE_FUNCTIONS and the 0.2.19 fixture" "$(pyt_err)"; fi
# to_kit <site-packages> <text file>: bridge.py with this patch's function replaced by the text of the file (a host an earlier kit patched)
to_kit() { pyt "$PATCH" "$1/omnigent/$ANT/bridge.py" "$2" <<'PYEOF'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("patch", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
text = open(sys.argv[2], encoding="utf-8").read()
assert text.count(m.BRIDGE_FUNCTION_SOURCE) == 1
open(sys.argv[2], "w", encoding="utf-8").write(text.replace(m.BRIDGE_FUNCTION_SOURCE, open(sys.argv[3], encoding="utf-8").read(), 1))
PYEOF
}
sp="$(mktree "$WORK/d-kit0219")"; run --site-packages "$sp" >/dev/null; to_kit "$sp" "$OLDFN0219" || no "could not build the 0.2.19 state" "$(pyt_err)"
[ "$(sha256_file "$sp/omnigent/$ANT/bridge.py")" = cff87c745a54eeb24b099958ae235e1ec119d101c72331e3676f181655d50579 ] \
  && ok "the 0.2.19 state is the bridge.py that kit 0.2.19's patch gave (its pinned bytes, cff87c74...)" || no "the 0.2.19 state is not 0.2.19's bridge.py" "$(sha256_file "$sp/omnigent/$ANT/bridge.py")"
before="$(snap "$sp")"; out="$(run --site-packages "$sp" --check)"
case "$out" in *"needs the patch (1 files: omnigent/$ANT/bridge.py)"*) [ "$(snap "$sp")" = "$before" ] && ok "0.2.19's function: --check says the patch is needed for bridge.py alone, and writes nothing" || no "--check on the 0.2.19 state wrote" "$out";; *) no "--check on the 0.2.19 state" "$out";; esac
out="$(run --site-packages "$sp" --strict)"; rc=$?
others_same() { diff <(printf '%s\n' "$1" | grep -v " ./omnigent/$ANT/bridge.py\$") <(snap "$2" | grep -v " ./omnigent/$ANT/bridge.py\$") >/dev/null; }
if [ "$rc" = 0 ] && case "$out" in *"patched omnigent 0.23.0 (1 files)"*) true;; *) false;; esac && is_golden "$sp" && others_same "$before" "$sp"; then
  ok "... replaced in its place: one file written, all six are the tested bytes (a fresh patch's), nothing else changed"
else no "the 0.2.19 state is not brought to this patch's bytes" "exit $rc: $out"; fi
[ "$(sha256_file "$sp/omnigent/$ANT/bridge.py.orig")" = "$(sha256_file "$FIX/omnigent/$ANT/bridge.py")" ] && ok "... and bridge.py.orig is still the release's own file" || no "bridge.py.orig changed"
case "$(run --site-packages "$sp")" in *"already patched"*) ok "... and the next run says already patched";; *) no "after the replacement, the next run" "$(run --site-packages "$sp")";; esac
sp="$(mktree "$WORK/d-kit0219-onb")"; "$PY" -I -B "$ONBOARDING" --site-packages "$sp" >/dev/null 2>&1; run --site-packages "$sp" >/dev/null; to_kit "$sp" "$OLDFN0219"
[ "$(sha256_file "$sp/omnigent/$ANT/bridge.py")" = a5b60825ddd17c9372743a5139cca6edefa246582301d4b2a52e066c016fe685 ] || no "the 0.2.19 state with the onboarding patch is not 0.2.19's bridge.py of both" "$(sha256_file "$sp/omnigent/$ANT/bridge.py")"
run --site-packages "$sp" >/dev/null
[ "$(sha256_file "$sp/omnigent/$ANT/bridge.py")" = "$BRIDGE_BOTH" ] && ok "with the onboarding patch as well (0.2.19's bridge.py of both, a5b60825...): the bytes both patches give now" || no "the 0.2.19 state with the onboarding patch" "$(sha256_file "$sp/omnigent/$ANT/bridge.py")"
sp="$(mktree "$WORK/d-kit0219-noorig")"; run --site-packages "$sp" >/dev/null; to_kit "$sp" "$OLDFN0219"; rm -f "$sp/omnigent/$ANT/bridge.py.orig"; run --site-packages "$sp" >/dev/null
[ ! -e "$sp/omnigent/$ANT/bridge.py.orig" ] && is_golden "$sp" && ok "... and with its .orig gone, the 0.2.19 file is not kept as one (it is not the release's own)" || no "a missing bridge.py.orig on the 0.2.19 state"
"$PY" -I -B -c 'import sys; t = open(sys.argv[1], encoding="utf-8").read(); open(sys.argv[2], "w", encoding="utf-8").write(t.replace("raise give_up(", "raise  give_up(", 1))' "$OLDFN0219" "$WORK/oldfn-changed.txt"
if cmp -s "$OLDFN0219" "$WORK/oldfn-changed.txt"; then no "could not change the 0.2.19 text"; else
  sp="$(mktree "$WORK/d-kit0219-changed")"; run --site-packages "$sp" >/dev/null; to_kit "$sp" "$WORK/oldfn-changed.txt"
  before="$(snap "$sp")"; out="$(run --site-packages "$sp")"
  case "$out" in *"already has a different inject_model_command"*) [ "$(snap "$sp")" = "$before" ] && ok "the 0.2.19 text with one character changed: refused, nothing written" || no "a changed 0.2.19 text: written" "$out";; *) no "a changed 0.2.19 text" "$out";; esac
fi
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
assert {"_wait_for_tmux_info", "_agy_input_region", "_agy_draft_candidate_lines", "_agy_separator_line", "_AGY_IDLE_MARKER", "_AGY_ACTIVE_MARKER", "_TMUX_POLL_INTERVAL_S", "_TMUX_SEND_TIMEOUT_S", "re", "time", "subprocess"} <= free, free
# it runs its own tmux calls, each with the time that is left, and not the stock helpers (which each allow ten seconds)
assert not ({"_run_tmux", "_capture_pane", "_session_alive"} & free), free
missing = free - top
assert not missing, f"undefined in bridge.py: {sorted(missing)}"
PYEOF
pyt "$sp/omnigent/runner/native_controls.py" <<'PYEOF' && ok "the runner's handler (with the functions inside it) and the function that tells the server the model: every name they use is a name of build_native_controls() (a parameter or a local), a local of the function around them, a module-level name of native_controls.py, or a builtin (a symtable check that goes into every nested function)" || no "the handler uses a name that build_native_controls() and native_controls.py lack" "$(pyt_err)"
import builtins, symtable, sys
src = open(sys.argv[1], encoding="utf-8").read()
top = symtable.symtable(src, "native_controls.py", "exec")
module_names = {s.get_name() for s in top.get_symbols() if s.is_assigned() or s.is_imported() or s.is_namespace()}
build = next(c for c in top.get_children() if c.get_name() == "build_native_controls")
build_names = {s.get_name() for s in build.get_symbols() if s.is_local() or s.is_parameter()}
def find(table, name):
    for child in table.get_children():
        if child.get_name() == name:
            return child
        found = find(child, name)
        if found is not None:
            return found
def walk(table, enclosing, fn, seen):
    """Every scope inside a function: what it takes from outside is a name of an enclosing function, and every global is a name of the module or a builtin."""
    seen.append(table.get_name())
    free = {s.get_name() for s in table.get_symbols() if s.is_free()}
    assert free <= enclosing, f"{fn}/{table.get_name()}: not names of the functions around it: {sorted(free - enclosing)}"
    glob = {s.get_name() for s in table.get_symbols() if s.is_global() and s.is_referenced()}
    missing = {n for n in glob if n not in module_names and not hasattr(builtins, n)}
    assert not missing, f"{fn}/{table.get_name()}: not defined in native_controls.py: {sorted(missing)}"
    own = {s.get_name() for s in table.get_symbols() if s.is_local() or s.is_parameter()}
    for child in table.get_children():
        walk(child, enclosing | own, fn, seen)
    return glob
globs = {}
for fn in ("_record_antigravity_native_model", "_antigravity_harness_for_model_change", "_handle_antigravity_native_model_change"):
    table = find(build, fn)
    assert table is not None, fn
    seen = []
    globs[fn] = walk(table, build_names, fn, seen)
    free = {s.get_name() for s in table.get_symbols() if s.is_free()}
    if fn == "_antigravity_harness_for_model_change":
        # what a model change that finds no harness looks at: the harness itself, and the runner's tables of what is in flight
        want = {"_session_harness_name", "_active_turns", "_session_message_buffers", "_ingest_next_seq", "_ingest_now_serving"}
        assert want <= free, f"the function that waits for the harness should use {sorted(want - free)}"
        assert {"_ANTIGRAVITY_HARNESS_WAIT_S", "_ANTIGRAVITY_HARNESS_POLL_S", "asyncio", "time", "JSONResponse", "_logger"} <= globs[fn], sorted(globs[fn])
    if fn == "_handle_antigravity_native_model_change":
        for inner in ("_not_idle", "_session_labels", "_mirror_once", "_injection_ended"):
            assert inner in seen, f"the handler has no function {inner}: {seen}"
        want = {"_active_turns", "_background_tasks", "server_client", "_record_antigravity_native_model", "_session_message_buffers", "_ingest_next_seq", "_ingest_now_serving"}
        assert want <= free, f"the handler should use {sorted(want - free)}"
        # F1: the terminal's status table is the reader's, and a woken conversation's reader replays its whole history into it; a replayed
        # edge is not a live one, so the handler must not read it (agy's own screen says whether it works now)
        assert "_native_pane_status" not in free, "the handler reads the runner's table of the terminal's status, which a replay of the history fills"
        assert {"_antigravity_model_changes", "_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S", "_ANTIGRAVITY_MODEL_CHANGE_SWITCH_S", "_ANTIGRAVITY_LABELS_WAIT_S", "_ANTIGRAVITY_MODEL_CHANGE_GRACE_S"} <= globs[fn], sorted(globs[fn])
        # the lookup of the labels is its own (the runner's stock helper returns {} for a failed lookup, which is not the same as no labels)
        assert "_session_labels_for_runner_spawn" not in src[src.index("async def _handle_antigravity_native_model_change"):src.index("async def _handle_kiro_native_model_change")], "the handler still uses the stock helper that hides a failed lookup"
        # what the nested functions use from the module (they are not in the handler's own table)
        used = set()
        def collect(table):
            used.update(s.get_name() for s in table.get_symbols() if s.is_global() and s.is_referenced())
            for child in table.get_children():
                collect(child)
        collect(table)
        assert {"httpx", "urllib", "DatabricksAuthError", "JSONResponse", "Response", "asyncio", "time"} <= used, sorted(used)
PYEOF
text="$(cat "$sp/omnigent/runner/app.py" "$sp/omnigent/runner/native_controls.py" "$sp/omnigent/runner/model_option_routes.py" "$sp/omnigent/host/connect.py")"
n1="$(grep -c 'handle_antigravity_native_model_change' "$sp/omnigent/runner/native_controls.py")"; n2="$(grep -c '_handle_antigravity_native_model_change' "$sp/omnigent/runner/app.py")"
n5="$(grep -c 'antigravity_harness_for_model_change' "$sp/omnigent/runner/native_controls.py")"; n6="$(grep -c '_antigravity_harness_for_model_change' "$sp/omnigent/runner/app.py")"
n3="$(grep -c 'antigravity-model-options' "$sp/omnigent/runner/model_option_routes.py")"; n4="$(grep -c 'harness == "antigravity-native"' "$sp/omnigent/host/connect.py")"
[ "$n1" -ge 3 ] && [ "$n2" -ge 2 ] && [ "$n3" -ge 1 ] && [ "$n4" -ge 1 ] && [ "$n5" -ge 3 ] && [ "$n6" -ge 2 ] && ok "the wiring points are there: the runner's handler and its dispatch, the function that waits for the harness (its definition, its place in the controls, its call and its unpacking in app.py), the model-options route, the host's answer" || no "wiring points" "$n1 $n2 $n3 $n4 $n5 $n6"
pyt "$sp/omnigent/runner/app.py" <<'PYEOF2' && ok "app.py: the dispatch of a model change reaches the two names this patch adds (the function that waits for the harness, and the handler) as names of create_runner_app() that post_session_events() takes from it, and a name it assigns itself (a symtable check)" || no "the dispatch in app.py does not reach its names" "$(pyt_err)"
import symtable, sys
top = symtable.symtable(open(sys.argv[1], encoding="utf-8").read(), "app.py", "exec")
def find(table, name):
    for child in table.get_children():
        if child.get_name() == name:
            return child
        found = find(child, name)
        if found is not None:
            return found
app = next(c for c in top.get_children() if c.get_name() == "create_runner_app")
post = find(app, "post_session_events")
assert post is not None
for name in ("_antigravity_harness_for_model_change", "_handle_antigravity_native_model_change"):
    mine, theirs = app.lookup(name), post.lookup(name)
    assert mine.is_assigned() and mine.is_local(), f"create_runner_app does not assign {name}"
    assert theirs.is_free(), f"post_session_events does not take {name} from create_runner_app (it is {'global' if theirs.is_global() else 'local'} there)"
for name in ("_model_change_began", "_harness_refusal"):
    assert post.lookup(name).is_local(), name
PYEOF2

echo "H. the behaviour of inject_model_command, the runner's handler and models.py"
# The fake terminal that the function-level script and the handler script share.
cat > "$WORK/agyfake.py" <<'PYEOF'
"""A fake agy terminal for inject_model_command (shared by behave_inject.py and behave_handler.py).

`load` runs the function and the helpers it needs, cut out of the patched bridge.py (this needs no Omnigent), or takes the real
module (a python that has Omnigent 0.23.0). The tmux calls (subprocess.run, the one seam the function uses), the wait for the
terminal's advertisement and the clock are replaced either way. On the fake clock (Clock) the time moves only when the code
sleeps or a tmux call takes its time, so a five second wait costs nothing and no scenario can flake; the real clock (RealClock)
is for the one place where the handler and the function are run together.

The fake terminal is not agy. It is built from what was captured from agy 1.5.25 (the idle input box between two rules with the
notice block above it, the slash menu BELOW the box with the selected row marked "> ", the other rows indented, a blank row, the
key hint "enter Select" and the "esc to cancel" footer, and the transcript rows "> /model" and "  ⎿  Model set to <name>") and from
the strings of the agy binary (the four mode hints). What agy draws for the list of `/model <id>` itself (assumed: the same list
under the box; the real run of 2026-12-18 recognised the list of the text it ran but kept no capture), whether it wraps or cuts
a long row, and how it reacts to Home, kill-to-end and Escape were not captured; the scenarios that depend on that say so.

A terminal that is still starting is an assumption as well. No capture of a booting pane exists: the real run of 2026-12-18
recorded only a pane with neither the working marker nor the idle footer at one sample and the footer 0.7 s later (and, in
the server's log, "Native input ready" a little after that). `boot_screen` ("blank", "header", "rule") says what the fake
draws before its box exists, `boot_delay` how long that lasts, `footer_delay` how long the box is drawn without its footer;
the lists drawn with blank rows, headings or a gap (`list_gaps`, `list_heading`, `heading_gap`) are layouts that nobody has
seen, built to show that the code does not press Enter on them.

What the second real run (2026-12-18) captured of the list for `/model <id>` is built in as well, and is what the scenarios of the
refresh use (`align`, `list_footer="plain"`, `catalog_delay`): the list sits directly under the lower rule of the box, with no
heading; the highlighted row starts with "> ", the others with two spaces, and the model names are padded to one column; one blank
row follows the last row, then the key hint "  ↑/↓ Navigate · enter Select · tab Complete", then a footer that holds only the model
at the right (no "? for shortcuts", no "esc to cancel" while a list is open). Right after a wake agy's catalog is not loaded yet,
and the list it draws for a command that matches nothing reads "   No matches" (then the blank row and the key hint, the same
way); agy reads its list again only when a key arrives, with what it knows by then. `catalog_delay` is the time (from the start of
the terminal) at which the catalog is there; `refresh_garble` and `refresh_lag` say what a keystroke pair does to the box when
it goes wrong (the character is lost, wrong, a Backspace deletes two, the character is late). LAYOUTS below holds the captures,
and a scenario compares the fake's screens with them."""
import ast, inspect, re, subprocess, time, types
from pathlib import Path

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
BSPACE = ("key", "BSpace")
PAIR = [BSPACE, ("text", MODEL[-1])]          # the pair that makes agy read its list again: Backspace, then the id's last character

# The four rows of the real list (agy 1.5.25, captured 2026-12-18), and the model that the real run asked for.
REAL_MODELS = [("gemini-4-hydrogen-high", "Gemini 4 Hydrogen (High)"), ("gemini-4-hydrogen-xhigh", "Gemini 4 Hydrogen (XHigh)"),
               ("gemini-4-hydrogen-medium", "Gemini 4 Hydrogen (Medium)"), ("gemini-4-hydrogen-low", "Gemini 4 Hydrogen (Low)")]
RMODEL, RDISPLAY = REAL_MODELS[2]
RTYPED = ("text", "/model " + RMODEL)
RPAIR = [BSPACE, ("text", RMODEL[-1])]
REAL = dict(menu_models=REAL_MODELS, align=28, list_footer="plain", current="Gemini 4 Hydrogen (High)")   # how the fake draws what was captured
RCALL = {"model": RMODEL, "display": RDISPLAY}
RULE = "─" * 80
FOOTER = "Gemini 4 Hydrogen · high"
# The captures (the rows from the upper rule of the box down; the footer is compared without its blanks): A the prefix typed, B the full id,
# C after Home and kill-to-end, D right after a wake.
LAYOUTS = {
    "A": [RULE, "> /model gemini-4-hyd", RULE, "> Gemini 4 Hydrogen (High)    gemini-4-hydrogen-high", "  Gemini 4 Hydrogen (XHigh)   gemini-4-hydrogen-xhigh",
          "  Gemini 4 Hydrogen (Medium)  gemini-4-hydrogen-medium", "  Gemini 4 Hydrogen (Low)     gemini-4-hydrogen-low", "", KEYHINT, FOOTER],
    "B": [RULE, "> /model gemini-4-hydrogen-low", RULE, "> Gemini 4 Hydrogen (Low)     gemini-4-hydrogen-low", "", KEYHINT, FOOTER],
    "C": [RULE, ">", RULE, "? for shortcuts " + FOOTER],
    "D": [RULE, "> /model gemini-4-hydrogen-medium", RULE, "   No matches", "", KEYHINT, FOOTER],
}


class Clock:
    now = 1000.0
    def monotonic(self):
        return self.now
    def sleep(self, seconds):
        self.now += seconds


class RealClock:
    @property
    def now(self):
        return time.monotonic()
    def monotonic(self):
        return time.monotonic()
    def sleep(self, seconds):
        time.sleep(seconds)


# What agy replays of a transcript while it starts, before its box is drawn: the borders of a table and of a code block are rows of rule
# glyphs, which is what the input box's two rules are made of; the "quote" has an input-like row between two plain rules.
REPLAYED = {
    "table": ["┌──────────────┬──────────────┐", "│ name         │ value        │", "├──────────────┼──────────────┤", "│ alpha        │ 1            │",
              "└──────────────┴──────────────┘"],
    "code": ["╭──────────────────────────────╮", "│ def parse(text):             │", "│     return text.split()      │", "╰──────────────────────────────╯"],
    "quote": ["─" * 32, "> a quotation that starts like a prompt", "─" * 32],
}
TABLE = REPLAYED["table"]
CODE = REPLAYED["code"]


def wrap(text, width, style="word", indent=2):
    """Break text into rows of at most `width` characters: at spaces with a hanging indent (word), or anywhere (char)."""
    rows, rest = [], text
    while len(rest) > width:
        if style == "word":
            cut = rest.rfind(" ", 1, width + 1)
            if cut <= len(rest) - len(rest.lstrip(" ")):     # no space after the leading blanks: cut the word (it looped forever)
                cut = width
            rows.append(rest[:cut].rstrip())
            rest = " " * indent + rest[cut:].lstrip()
        else:
            rows.append(rest[:width])
            rest = rest[width:]
    rows.append(rest)
    return rows


class Process:
    def __init__(self, returncode=0, stdout="", stderr=""):
        self.returncode, self.stdout, self.stderr = returncode, stdout, stderr


class Idle:
    """The runner's idle_check for a scenario: `kind` is what it says (None: the terminal is free, "message", "turn"), `calls` has what the
    terminal had received (its keys) at each call, so that a scenario can say where the function asked."""
    def __init__(self, kind=None):
        self.kind, self.calls, self.answers, self.agy = kind, [], [], None
    def attach(self, agy):
        self.agy = agy
    def __call__(self):
        self.calls.append(list(self.agy.keys)); self.answers.append(self.kind)
        return self.kind


def after_captures(count, action):
    """A hook (see FakeAgy): once the command is typed, the `count`-th look at the screen is followed by `action(terminal)`."""
    state = {"seen": 0}
    def hook(agy, args):
        if args[0] == "capture-pane" and agy.typed_at is not None:
            state["seen"] += 1
            if state["seen"] == count:
                action(agy)
    return hook


def after_typed(seconds, action):
    """A hook: the first look at the screen that ends `seconds` or more after the command was typed is followed by `action(terminal)` (once);
    with 0.8 that is the look after which the function decides to make agy read its list again."""
    state = {"done": False}
    def hook(agy, args):
        if not state["done"] and args[0] == "capture-pane" and agy.typed_at is not None and agy.clock.now - agy.typed_at >= seconds:
            state["done"] = True
            action(agy)
    return hook


def at_time(seconds, action):
    """A hook: the first tmux call that ends `seconds` or more after the terminal started is followed by `action(terminal)` (once)."""
    state = {"done": False}
    def hook(agy, args):
        if not state["done"] and agy.clock.now - agy.born >= seconds:
            state["done"] = True
            action(agy)
    return hook


def when_keys(keys, action):
    """A hook: when the terminal has received exactly this many keys, `action(terminal)` runs (once)."""
    state = {"done": False}
    def hook(agy, args):
        if not state["done"] and len(agy.keys) >= keys:
            state["done"] = True
            action(agy)
    return hook


class FakeAgy:
    """The screen of agy: transcript, notice, input box, list under the box, footer; and what the keys do to them.

    tmux_time: how long a tmux call takes, in seconds (a number, or a function of (this terminal, the tmux arguments)).
    A terminal that is starting (seconds after the terminal was made): boot_delay (nothing of the box yet: a blank pane, or only the
    header, or the header and one rule -- boot_screen "blank", "header", "rule"), footer_delay (the box is drawn, the idle footer is
    not), active_at (the working footer "esc to cancel" from then on), exit_at (the terminal is gone from then on).
    The list: list_gaps (a blank row after every row), list_heading (a row of text above the rows, heading_gap: and a blank row after it),
    align (the names are padded to this column, as agy does), list_footer ("plain": the footer holds only the model while a list is open, as
    in the captures; "cancel": "esc to cancel", the older assumption), catalog_delay (None: the list is drawn from the box at once; a number:
    agy's catalog is there from that many seconds after the start, and the list is read again, with what agy knows then, only when a key
    arrives -- before that it reads "No matches"). What goes wrong with a keystroke pair (Backspace, then one character): refresh_garble
    ("drop": the character is lost, "wrong": another one arrives, "double": Backspace deletes two characters), refresh_lag (the character
    arrives that many seconds late). busy_after_enter: agy is busy from Enter on (a message was sent right after the pick). blank_under_box:
    nothing is drawn under the box while it holds text and no list is open (no footer either; a layout that no capture of a real agy has
    shown, the one of R6-1 of the 0.2.19 review). gap_above_list: that many blank rows between the box and the rows of an open list.
    box_vanishes: while the box holds text, the pane shows only the header and the transcript (no rule, no box, no footer; no capture
    shows it). under_box: rows drawn under the box while it holds text and no list is open (a layout no capture shows; a scenario
    draws a frame row there with rows under it that look like a list, and the key hint). hooks: functions (terminal, tmux arguments) called after every tmux call; a
    scenario uses them to make something happen at a moment."""
    def __init__(self, clock, *, width=80, wrap_style="word", hint=None, hint_after_clear=False, box="", busy=False, history=(), history_rows=40,
                 menu_delay=0.0, answer_delay=0.0, marker=True, selected=0, menu_models=None, filter_menu=True, ctrl_keys=True,
                 escape_closes_menu=True, sticky_menu=False, enter_lost=False, applies=None, answer_style="set", answer_text=None, alive=True,
                 info_wait=0.0, info_error=None, footer_hidden=False, current=HIGH[1], show_hint_line=True, fail_on=None, box_after_enter="", answers_before=(), menu_above=False,
                 tmux_time=0.0, boot_delay=0.0, boot_screen="blank", footer_delay=0.0, active_at=None, exit_at=None, list_gaps=False, list_heading=None,
                 heading_gap=False, catalog_delay=None, list_footer="cancel", align=None, refresh_garble=None, refresh_lag=0.0, busy_after_enter=False,
                 blank_under_box=False, gap_above_list=0, box_vanishes=False, under_box=(), hooks=()):
        self.__dict__.update(locals())
        del self.__dict__["self"], self.__dict__["clock"]
        self.clock, self.born = clock, clock.now
        self.history = list(history)
        self.hooks = list(hooks)
        self.cold, self.queue, self.after_bspace, self.key_times, self.enters = False, [], False, [], []
        self.menu_models = list(MODELS if menu_models is None else menu_models)
        self.cursor, self.typed_at, self.menu_open, self.touched = len(box), None, False, bool(box)
        self.pending, self.keys, self.info_calls, self.applied, self.tmux_calls = None, [], 0, [], []

    def menu(self):
        """The rows of the list under the box (None: no list is open)."""
        if not self.menu_open or self.typed_at is None or self.clock.now - self.typed_at < self.menu_delay:
            return None
        if self.box.startswith("/model "):
            if self.catalog_delay is not None and self.cold:
                return []                    # the catalog was not there when the last key arrived: the list is empty, and stays so
            wanted = self.box[len("/model "):]
            return [row for row in self.menu_models if not self.filter_menu or wanted in row[0]]
        return list(self.menu_models) if self.sticky_menu else None

    def evaluate(self):
        """agy reads its list again when a key arrives, with the catalog it has at that moment."""
        self.cold = self.catalog_delay is not None and self.clock.now - self.born < self.catalog_delay

    def settle(self):
        """A character that arrived late (refresh_lag) reaches the box when its time has come."""
        while self.queue and self.queue[0][0] <= self.clock.now:
            self.insert(self.queue.pop(0)[1])

    def insert(self, text):
        self.box = self.box[:self.cursor] + text + self.box[self.cursor:]
        self.cursor += len(text); self.typed_at = self.clock.now; self.touched = True
        self.menu_open = self.menu_open or self.box.startswith("/")
        self.evaluate()

    def is_alive(self):
        return self.alive and (self.exit_at is None or self.clock.now - self.born < self.exit_at)

    def booting(self):
        """What the pane shows while agy starts: nothing (a blank pane), the header without a box, or the header and one rule."""
        header = ["", "  Antigravity CLI 1.5.25", f"  {self.current}", "  /work/session", ""]
        if self.boot_screen == "header":
            return "\n".join(header) + "\n"
        if self.boot_screen == "rule":
            return "\n".join([*header, "─" * self.width]) + "\n"
        if self.boot_screen in REPLAYED:
            return "\n".join([*header, *REPLAYED[self.boot_screen]]) + "\n"
        return "\n" * 24

    def render(self):
        self.settle()
        if self.pending and self.clock.now >= self.pending[0]:
            self.history.extend(self.pending[1]); self.pending = None
        age = self.clock.now - self.born
        if age < self.boot_delay:
            return self.booting()
        out = ["", "  Antigravity CLI 1.5.25", f"  {self.current}", "  /work/session", ""]
        for line in self.history[-self.history_rows:]:
            out.extend(wrap(line, self.width, "word", 5))
        if self.box_vanishes and self.box:
            return "\n".join(out) + "\n"                         # only the header and the transcript (box_vanishes)
        out += [" ┃ Upgrade to Antigravity CLI 9.9.9", " ┃ esc to dismiss"]
        rule = "─" * self.width
        rows = self.menu()
        listing = []
        if rows:
            listing += [""] * self.gap_above_list
            if self.list_heading:
                listing += wrap(self.list_heading, self.width, self.wrap_style)
                if self.heading_gap:
                    listing.append("")
            for index, (model_id, display) in enumerate(rows):
                name = display.ljust(self.align) if self.align else f"{display}   "
                listing += wrap(("> " if self.marker and index == self.selected else "  ") + f"{name}{model_id}", self.width, self.wrap_style)
                if self.list_gaps:
                    listing.append("")
            listing.append("")
            if self.show_hint_line:
                listing += wrap(KEYHINT, self.width, self.wrap_style)
        elif rows == [] and self.catalog_delay is not None:
            listing = ["   No matches", ""]
            if self.show_hint_line:
                listing += wrap(KEYHINT, self.width, self.wrap_style)
        if self.menu_above:
            out += listing                                       # a layout no real agy has shown: the list above the box, not under it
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
        if rows is None and self.under_box and self.box:
            out += list(self.under_box)                          # under_box: drawn under the box while it holds text, no list open
        tail = ("auto · " if self.hint and "Auto" in self.hint else "") + "Gemini 4 Hydrogen · high"
        if (self.active_at is not None and age >= self.active_at) or self.busy or self.pending or (rows is not None and self.list_footer == "cancel"):
            out.append("esc to cancel" + " " * 40 + tail)        # a list is open (list_footer "cancel"), or agy is working
        elif rows is not None:
            out.append(" " * (self.width - len(tail)) + tail)    # a list is open: the footer holds only the model (the captures)
        elif age < self.footer_delay:
            out.append("")                                       # agy has drawn the box and not yet its footer
        elif self.blank_under_box and self.box:
            out.append("")                                       # nothing under the box while it holds text (R6-1; no capture shows it)
        elif self.footer_hidden or self.box:
            out.append("enter to send" + " " * 40 + tail)         # agy hides its idle footer while the box holds text
        else:
            out.append("? for shortcuts" + " " * 40 + tail)
        return "\n".join(out) + "\n"

    def key(self, literal, value):
        self.settle()
        self.keys.append(("text" if literal else "key", value)); self.key_times.append(self.clock.now)
        if literal:
            if self.after_bspace and len(value) == 1:      # the character of a pair that follows its Backspace
                self.after_bspace = False
                if self.refresh_garble == "drop":
                    return
                if self.refresh_garble == "wrong":
                    value = "x"
                if self.refresh_lag:
                    self.queue.append((self.clock.now + self.refresh_lag, value)); return
            self.insert(value)
        elif value == "BSpace":
            cut = min(self.cursor, 2 if self.refresh_garble == "double" else 1)
            self.box = self.box[:self.cursor - cut] + self.box[self.cursor:]
            self.cursor -= cut
            self.after_bspace = True; self.typed_at = self.clock.now; self.evaluate()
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
        self.enters.append((self.box, rows[min(self.selected, len(rows) - 1)][0] if rows else None))      # what the box and the highlighted row were
        if self.enter_lost or not self.box.startswith("/model"):
            return
        picked = self.applies or (rows[min(self.selected, len(rows) - 1)][1] if rows else None)
        self.history.append("> /model")
        self.box, self.cursor, self.menu_open = self.box_after_enter, len(self.box_after_enter), False
        if picked is None:
            self.pending = (self.clock.now + self.answer_delay, ["  ⎿  Unknown model"]); return
        verb = "already set" if picked == self.current or self.answer_style == "already" else "set"
        self.current = picked; self.applied.append(picked)
        self.busy = self.busy or self.busy_after_enter
        rows = [*self.answers_before, *wrap("  ⎿  " + (self.answer_text or f"Model {verb} to {picked}"), self.width, "word", 5)]
        self.pending = (self.clock.now + self.answer_delay, rows)

    def took(self, args):
        return self.tmux_time(self, args) if callable(self.tmux_time) else self.tmux_time

    def advertise(self, clock, timeout_s, socket="/fake/socket"):
        """The module's _wait_for_tmux_info: the terminal is advertised after info_wait, or the wait gives up after timeout_s."""
        self.info_calls += 1
        if self.info_error:
            raise RuntimeError(self.info_error)
        if self.info_wait > timeout_s:
            clock.sleep(timeout_s)
            raise RuntimeError(f"antigravity-native tmux target was not advertised within {timeout_s:.0f}s (is the agy terminal running on this host?)")
        clock.sleep(self.info_wait)
        return {"socket_path": socket, "tmux_target": "fake:0.0"}

    def tmux(self, clock, argv, timeout):
        """subprocess.run of one tmux call: it takes its time, and is killed (TimeoutExpired) at the limit it was given."""
        args = tuple(argv[3:])
        self.tmux_calls.append((args, timeout))
        if len(self.tmux_calls) > 4000:
            raise AssertionError("more than 4000 tmux calls on this terminal: the function does not stop")
        took = self.took(args)
        if timeout is not None and took > timeout:
            clock.sleep(timeout)
            raise subprocess.TimeoutExpired(argv, timeout)
        clock.sleep(took)
        if args[0] == "send-keys":
            if self.fail_on and self.fail_on(args):
                return Process(1, "", "can't find pane")
            self.key("-l" in args, args[args.index("-l") + 1] if "-l" in args else args[-1])
            result = Process()
        elif args[0] == "has-session":
            result = Process(0 if self.is_alive() else 1)
        elif args[0] == "capture-pane":
            result = Process(0, self.render()) if self.is_alive() else Process(1, "", "can't find session")
        else:
            raise AssertionError(argv)
        for hook in list(self.hooks):
            hook(self, args)
        return result

    def install(self, ns, clock):
        """Put the seams into the namespace of the function: the terminal's advertisement, the tmux calls (the function runs
        them through subprocess.run), the clock; and the module's own tmux helpers, which the text of 2026-12-17 (the control) uses."""
        def run(argv, *, check=False, capture_output=False, text=False, timeout=None):
            assert argv[:3] == ["tmux", "-S", "/fake/socket"], argv
            return self.tmux(clock, argv, timeout)
        def run_tmux(socket_path, *args):
            if self.fail_on and self.fail_on(args):
                raise RuntimeError("tmux command failed (rc=1): can't find pane")
            if args[:1] == ("send-keys",):
                self.key("-l" in args, args[args.index("-l") + 1] if "-l" in args else args[-1])
        ns["_wait_for_tmux_info"] = lambda bridge_dir, *, timeout_s: self.advertise(clock, timeout_s)
        ns["subprocess"] = types.SimpleNamespace(run=run, TimeoutExpired=subprocess.TimeoutExpired)
        ns["_TMUX_SEND_TIMEOUT_S"] = 10.0
        ns["_session_alive"] = lambda socket_path, tmux_target: self.is_alive()
        ns["_capture_pane"] = lambda socket_path, tmux_target: self.render()
        ns["_run_tmux"] = run_tmux
        ns["_TMUX_POLL_INTERVAL_S"] = 0.2
        ns["time"] = types.SimpleNamespace(monotonic=clock.monotonic, sleep=clock.sleep)


def install_many(ns, agys, clock):
    """The seams for several terminals at once (the function is given Path('/bridges/<name>'); tmux is told '/fake/<name>')."""
    def run(argv, *, check=False, capture_output=False, text=False, timeout=None):
        return agys[argv[2].rsplit("/", 1)[1]].tmux(clock, argv, timeout)
    ns["_wait_for_tmux_info"] = lambda bridge_dir, *, timeout_s: agys[bridge_dir.name].advertise(clock, timeout_s, socket=f"/fake/{bridge_dir.name}")
    ns["subprocess"] = types.SimpleNamespace(run=run, TimeoutExpired=subprocess.TimeoutExpired)
    ns["_TMUX_SEND_TIMEOUT_S"] = 10.0
    ns["_TMUX_POLL_INTERVAL_S"] = 0.2
    ns["time"] = types.SimpleNamespace(monotonic=clock.monotonic, sleep=clock.sleep)


SEAMS = ("_wait_for_tmux_info", "subprocess", "_TMUX_SEND_TIMEOUT_S", "_session_alive", "_capture_pane", "_run_tmux", "_TMUX_POLL_INTERVAL_S", "time")


def load(mode, target):
    """The namespace of the function: the real bridge module's (mode "module"), or a cut-out of the patched bridge.py ("ast")."""
    if mode == "module":
        import omnigent.harnesses.antigravity_native.bridge as bridge
        return vars(bridge)
    source = open(target, encoding="utf-8").read()
    tree = ast.parse(source)
    want_defs = {"_agy_input_region", "_agy_draft_candidate_lines", "_agy_separator_line", "inject_model_command"}
    want_vars = {"_TMUX_POLL_INTERVAL_S", "_TMUX_SEND_TIMEOUT_S", "_AGY_IDLE_MARKER", "_AGY_ACTIVE_MARKER", "_AGY_PASTE_PLACEHOLDER_RE", "_AGY_SEPARATOR_CHAR", "_AGY_BOX_GLYPHS"}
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


def call(ns, agy, clock, model=MODEL, display=DISPLAY, timeout_s=5.0, confirm_timeout_s=5.0, deadline_s=None, ready_timeout_s=None, idle_check=None):
    """Run the function against the terminal. deadline_s: the whole call has to be over this many seconds from now (the function of
    2026-12-17 has no such parameter, and is then run without one). ready_timeout_s: the wait for agy's prompt (the default of the
    function when None; the function of 2026-12-17 has no such wait). idle_check: the runner's look at its conversation (an Idle, or a
    function), for a function that has the parameter."""
    saved = {name: ns[name] for name in SEAMS if name in ns}
    agy.install(ns, clock)
    function = ns["inject_model_command"]
    parameters = inspect.signature(function).parameters
    kwargs = {"model": model, "display_name": display, "timeout_s": timeout_s}
    if "confirm_timeout_s" in parameters:
        kwargs["confirm_timeout_s"] = confirm_timeout_s
    if "ready_timeout_s" in parameters and ready_timeout_s is not None:
        kwargs["ready_timeout_s"] = ready_timeout_s
    if "deadline" in parameters and deadline_s is not None:
        kwargs["deadline"] = clock.monotonic() + deadline_s
    if "idle_check" in parameters and idle_check is not None:
        if hasattr(idle_check, "attach"):
            idle_check.attach(agy)
        kwargs["idle_check"] = idle_check
    started, error = clock.now, None
    try:
        function(Path("/fake/bridge"), **kwargs)
    except Exception as exc:  # the test looks at the type and the words
        error = exc
    finally:
        for name in SEAMS:
            if name in saved:
                ns[name] = saved[name]
            else:
                ns.pop(name, None)
    return Got(error, clock.now - started, agy)
PYEOF
cat > "$WORK/behave_inject.py" <<'PYEOF'
"""inject_model_command against a fake agy terminal (tests' agyfake.py). Usage: behave_inject.py ast <bridge.py> <old text> | module x <old text>

`ast` runs the function and the helpers it needs, cut out of the patched bridge.py (this needs no Omnigent); `module` imports the
real module (a python that has Omnigent 0.23.0). The clock is fake: it moves only when the code sleeps or a tmux call takes its
time, so a five second wait costs nothing and no scenario can flake."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from agyfake import *

mode, target, old_path = sys.argv[1], sys.argv[2], sys.argv[3]

OUTCOMES = []   # (tag, label, what was wrong with the behaviour, what was wrong with the attributes) of the run that is on

def refresh_problems(keys, times, lo, hi, tail, typed=TYPED, pair=PAIR):
    """The keys must be: the command, then lo to hi pairs (Backspace, the id's last character) and then `tail`; the first pair 0.7 to 1.05 s
    after the command was typed, and the pairs that far apart (about every 0.8 s)."""
    if not keys or keys[0] != typed:
        return [f"the keys do not start with the command: {keys}"]
    rest = keys[1:]
    body = rest[:len(rest) - len(tail)] if tail else rest
    problems = []
    if tail and rest[len(rest) - len(tail):] != tail:
        problems.append(f"the keys do not end with {tail}: {keys}")
    if len(body) % 2 or any(body[index:index + 2] != pair for index in range(0, len(body), 2)):
        return problems + [f"between the command and the end there is not a series of {pair}: {body}"]
    if not lo <= len(body) // 2 <= hi:
        problems.append(f"{len(body) // 2} pairs of keystrokes, wanted {lo} to {hi}")
    stamps = times[1:1 + len(body):2]            # when each Backspace arrived
    gaps = [later - earlier for earlier, later in zip([times[0], *stamps[:-1]], stamps)]
    if any(not 0.7 <= gap <= 1.05 for gap in gaps):
        problems.append("the pairs are not 0.7 to 1.05 s apart: " + ", ".join(f"{gap:.2f}" for gap in gaps))
    return problems


def check(ns, label, tag, kw=None, call_kw=None, *, ok=False, reason=None, status=None, code=None, person=None, words=(), notwords=(),
          keys=None, forbid_keys=(), max_took=None, min_took=None, box=None, refresh=None, applied=None):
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
    behaviour += [f"{key} was sent: {got.keys}" for key in forbid_keys if key in got.keys]
    if refresh is not None:
        behaviour += refresh_problems(got.keys, agy.key_times, **refresh)
    if applied is not None and agy.applied != applied:
        behaviour.append(f"agy applied {agy.applied}, wanted {applied}")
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
    c("no idle footer ever and no draft (the box is drawn): not typed into; it is not busy, it is not ready (its own reason, see 'wake' below)", "kept", {"footer_hidden": True},
      reason="starting", status=503, code="antigravity_native_not_ready", words=["still starting", "nothing was typed"], notwords=["Wait until Antigravity is idle"], keys=[], box="")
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

    # ---- a terminal that is still starting is not busy (T-F1: on 2026-12-18 a real agy 1.5.25 refused the first model pick of a conversation that had
    # just woken 3 of 3 times, as "busy", because the runner looked at the screen 0.1 s after the terminal started and agy drew its idle footer 0.6 s later)
    D = 13.0       # what the runner passes (docs/OMNIGENT-PATCHES.md, "Time"): the wait for the footer is 13 - 5.5 = 7.5 s
    c("the box is drawn and the idle footer comes after 0.7 s: it is waited for, then the switch goes on", "wake", {"footer_delay": 0.7}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=0.7, max_took=2.0)
    c("... a blank pane for 0.7 s, then everything", "wake", {"boot_delay": 0.7}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=0.7, max_took=2.0)
    c("... only the header for 1.2 s (no input box yet: what is on the screen is not text in the box)", "wake", {"boot_delay": 1.2, "boot_screen": "header"}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=1.2, max_took=2.5)
    c("... the header and one rule for 1.2 s (the box is not drawn yet)", "wake", {"boot_delay": 1.2, "boot_screen": "rule"}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=1.2, max_took=2.5)
    c("... a blank pane for 1 s, then the box without its footer until 2.5 s", "wake", {"boot_delay": 1.0, "footer_delay": 2.5}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=2.5, max_took=3.5)
    c("... agy's own hint in the box and the footer late", "wake", {"hint": HINTS["auto"], "footer_delay": 0.7}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=0.7, max_took=2.0)
    c("... without a deadline the same", "wake", {"footer_delay": 3.0}, ok=True, keys=[TYPED, ENTER], min_took=3.0, max_took=4.0)
    c("... the terminal was advertised late (4.9 s) and the footer comes 2 s after that", "wake", {"info_wait": 4.9, "footer_delay": 6.9}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=6.9, max_took=8.0)
    c("the footer at 7 s is inside the time that the 13 s deadline leaves for the wait (13 - 5.5 = 7.5 s)", "wake", {"footer_delay": 7.0}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=7.0, max_took=8.5)
    starting = dict(reason="starting", status=503, code="antigravity_native_not_ready", person=False, words=["still starting", "nothing was typed", "Try again in a moment"],
                    notwords=["Wait until Antigravity is idle", "busy"], keys=[], box="")
    c("the footer at 8 s is too late: refused as 'still starting', with its own code, nothing typed, after the 7.5 s that the deadline leaves", "wake", {"footer_delay": 8.0}, {"deadline_s": D}, min_took=7.4, max_took=7.8, **starting)
    c("the box is drawn and the footer never comes", "wake", {"footer_delay": 99.0}, {"deadline_s": D}, min_took=7.4, max_took=7.8, **starting)
    c("the pane stays blank", "wake", {"boot_delay": 99.0}, {"deadline_s": D}, min_took=7.4, max_took=7.8, **starting)
    c("the pane stays blank, no deadline: the wait is its own 10 s", "wake", {"boot_delay": 99.0}, min_took=10.0, max_took=10.4, **starting)
    c("... and the one that was asked for (2 s)", "wake", {"boot_delay": 99.0}, {"ready_timeout_s": 2.0}, min_took=2.0, max_took=2.4, **starting)
    c("a 6 s deadline leaves 0.5 s for the wait: an idle footer at 0.4 s is in time", "wake", {"footer_delay": 0.4}, {"deadline_s": 6.0}, ok=True, keys=[TYPED, ENTER])
    c("... and one at 3 s is not: refused after the 0.5 s", "wake", {"footer_delay": 3.0}, {"deadline_s": 6.0}, min_took=0.4, max_took=0.9, **starting)
    c("a 5.4 s deadline leaves no time to wait at all: that is a lack of time, and it says so, not 'starting'", "wake", {"footer_delay": 99.0}, {"deadline_s": 5.4},
      reason="timeout", status=503, code="antigravity_native_model_timeout", words=["Only 5.4 s were left", "nothing was typed"], notwords=["still starting"], keys=[], box="", max_took=0.01)
    c("agy begins to work while it is waited for (the working marker at 1 s): busy, at once", "wake", {"footer_delay": 99.0, "active_at": 1.0}, {"deadline_s": D},
      reason="busy", status=409, code="session_busy", words=["Wait until Antigravity is idle"], keys=[], min_took=1.0, max_took=1.4)
    c("text in the box and no footer (agy hides it): refused at once, the wait is not spent on it", "wake", {"box": "hello", "footer_hidden": True, "footer_delay": 5.0}, {"deadline_s": D},
      reason="input_not_empty", status=409, person=True, keys=[], box="hello", max_took=0.01)
    c("text that shows up when the box is drawn (1 s): refused when it is seen", "wake", {"box": "hello", "boot_delay": 1.0}, {"deadline_s": D},
      reason="input_not_empty", status=409, person=True, keys=[], box="hello", min_took=1.0, max_took=1.4)
    c("the terminal exits while it is waited for: that is said, not 'starting'", "wake", {"footer_delay": 99.0, "exit_at": 1.0}, {"deadline_s": D},
      reason="terminal_exited", status=503, code="antigravity_native_terminal_exited", words=["terminal exited"], keys=[], min_took=1.0, max_took=1.4)
    c("tmux stops answering while it is waited for: bounded by the deadline, nothing typed", "wake",
      {"footer_delay": 99.0, "tmux_time": lambda agy, args: 99.0 if args[0] == "capture-pane" and agy.clock.now - agy.born >= 1.0 else 0.0}, {"deadline_s": D},
      reason="timeout", status=503, code="antigravity_native_model_timeout", words=["did not answer in time", "nothing was typed"], keys=[], max_took=D + 0.01)

    # ---- the list: shown, and the right row highlighted (or alone) before Enter
    c("the list never shows: nothing is submitted and the typed command is taken out", "clear", {"menu_delay": 99.0}, reason="picker_not_shown", status=503, code="antigravity_native_picker_not_shown",
      words=["did not show the requested model choice within 5 s", "no command was submitted"], notwords=["could not be removed"], keys=[TYPED, *CLEAR], box="", max_took=5.0 + 2.8)
    c("... with agy's hint in the box before", "clear", {"menu_delay": 99.0, "hint": HINTS["auto"]}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("... and agy draws the hint again after the clear", "clear", {"menu_delay": 99.0, "hint": HINTS["auto"], "hint_after_clear": True}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("... and the hint wrapped over rows comes back", "clear", {"menu_delay": 99.0, "hint": HINTS["auto"], "hint_after_clear": True, "width": 60}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="")
    c("the list is open and has no row of this model (rows of other models): agy is made to read it again every 0.8 s (a pair of keystrokes), and the same give-up", "clear",
      {"menu_models": [HIGH, HELIUM], "filter_menu": False}, reason="picker_not_shown", refresh=dict(lo=4, hi=6, tail=CLEAR), box="", applied=[])
    c("the key hint 'enter Select' is missing: the row of the id is on the screen but nothing says that the list is open for Enter, so Enter is not pressed, and the answer says that (not 'not shown')", "clear",
      {"show_hint_line": False}, reason="list_not_open", status=503, code="antigravity_native_list_not_open",
      words=["shows a row for " + MODEL, "'enter Select'", "Enter was not pressed", "no command was submitted"], notwords=["did not show"], keys=[TYPED, *CLEAR], box="")
    c("the list comes slowly (4.4 s), inside the wait", "deadline", {"menu_delay": 4.4}, ok=True, keys=[TYPED, ENTER])
    c("ANOTHER row is highlighted: Enter is not pressed, the command is taken out", "wrong-row", {"menu_models": [HIGH, LOW], "filter_menu": False, "selected": 0},
      reason="row_not_selected", status=503, code="antigravity_native_model_not_selected", words=[DISPLAY, "no command was submitted"], keys=[TYPED, *CLEAR], box="", max_took=5.0 + 2.8)
    c("the requested row is the highlighted one of two", "kept", {"menu_models": [HIGH, LOW], "filter_menu": False, "selected": 1}, ok=True, keys=[TYPED, ENTER])
    c("the requested row is the highlighted one of three", "kept", {"menu_models": [HIGH, HELIUM, LOW], "filter_menu": False, "selected": 2}, ok=True, keys=[TYPED, ENTER])
    c("a list drawn ABOVE the input box (a layout no real agy has shown) is not agy's open list: with the requested row highlighted, Enter is not pressed (kit 0.2.19 pressed it), and no pair of keystrokes is sent for it", "list-area", {"menu_above": True, "menu_models": [HIGH, LOW], "filter_menu": False, "selected": 1}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="", applied=[])
    c("... and with another row highlighted above the box: the same", "wrong-row", {"menu_above": True, "menu_models": [HIGH, LOW], "filter_menu": False, "selected": 0}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="", applied=[])
    c("filtering leaves only the requested row (no marker needed)", "kept", {"marker": False}, ok=True, keys=[TYPED, ENTER])
    c("two rows and nothing that marks one: refused", "wrong-row", {"menu_models": [HIGH, LOW], "filter_menu": False, "marker": False}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("the id is the end of another row's id: that row is not the requested one (marked row is another model)", "wrong-row",
      {"menu_models": [("gemini-pro", "Gemini Pro"), ("pro", "Pro")], "filter_menu": False, "selected": 0}, {"model": "pro", "display": "Pro"}, reason="row_not_selected", keys=[("text", "/model pro"), *CLEAR], box="")
    c("... and with the right row highlighted it is picked", "kept", {"menu_models": [("gemini-pro", "Gemini Pro"), ("pro", "Pro")], "filter_menu": False, "selected": 1}, {"model": "pro", "display": "Pro"}, ok=True, keys=[("text", "/model pro"), ENTER])
    c("the id is the start of another row's id and that row is marked", "wrong-row", {"menu_models": [("g", "G low"), ("gx", "GX")], "filter_menu": False, "selected": 0}, {"model": "gx", "display": "GX"}, reason="row_not_selected", keys=[("text", "/model gx"), *CLEAR])
    c("a long wait for the terminal (4.8 s), then a list at 4.7 s: each wait has its own time", "deadline", {"info_wait": 4.8, "menu_delay": 4.7}, ok=True, keys=[TYPED, ENTER])
    c("the list at 5.4 s is too late, and the wait ends on time", "deadline", {"menu_delay": 5.4}, reason="picker_not_shown", keys=[TYPED, *CLEAR], max_took=5.0 + 2.8)
    c("a pane too narrow for the list row (44 columns): the row is not recognised, so it is as if the list had none: the pairs of keystrokes, never Enter, the command is taken out", "clear",
      {"width": 44, "wrap_style": "word"}, reason="picker_not_shown", refresh=dict(lo=4, hi=6, tail=CLEAR), box="", applied=[])
    c("the picker row of a model whose display name is its id is not the typed command", "kept", {"menu_models": [("pro", "pro")]}, {"model": "pro", "display": "pro"}, ok=True, keys=[("text", "/model pro"), ENTER])

    # ---- the list is read over EVERY row under the input box (SK-2-v2). The review's probe -- the four catalog rows, a blank row after each, the highlight on
    # High, Low asked for -- made the text of 2026-12-18 press Enter on High (agy applied High): Low was "the only row" of its block of rows next to each other.
    four = [HIGH, ("gemini-4-hydrogen-xhigh", "Gemini 4 Hydrogen (XHigh)"), ("gemini-4-hydrogen-medium", "Gemini 4 Hydrogen (Medium)"), LOW]
    gaps = {"menu_models": four, "filter_menu": False, "list_gaps": True}
    not_selected = dict(reason="row_not_selected", status=503, code="antigravity_native_model_not_selected", words=[DISPLAY, "no command was submitted"], keys=[TYPED, *CLEAR], box="")
    c("four rows with a blank row after each, ANOTHER row highlighted: Enter is not pressed and the command is taken out", "list-area", {**gaps, "selected": 0}, **not_selected)
    c("... the requested row highlighted: still refused, a list with blank rows between its rows is a layout that nobody has seen", "list-area", {**gaps, "selected": 3}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("... and no row marked at all", "list-area", {**gaps, "marker": False}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("the same four rows next to each other: the requested row highlighted is picked", "kept", {"menu_models": four, "filter_menu": False, "selected": 3}, ok=True, keys=[TYPED, ENTER])
    c("... and another row highlighted is refused", "wrong-row", {"menu_models": four, "filter_menu": False, "selected": 0}, **not_selected)
    c("the requested row first and another row after a blank row, nothing marked: it is not the only row", "list-area", {"menu_models": [LOW, HIGH], "filter_menu": False, "marker": False, "list_gaps": True},
      reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("a heading above the row and nothing marked: two rows, so the requested one is not the only row", "list-area", {"list_heading": "Select a model", "marker": False}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("... with the requested row highlighted a heading does not matter", "list-area", {"list_heading": "Select a model"}, ok=True, keys=[TYPED, ENTER])
    c("... a heading, a blank row and then the row: not trusted either", "list-area", {"list_heading": "Select a model", "heading_gap": True}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("the same row twice: not one row that is the requested one", "list-area", {"menu_models": [LOW, LOW], "filter_menu": False, "selected": 0}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="")
    c("a list above the box with one row and no marker: not agy's list, so Enter is not pressed", "list-area", {"menu_above": True, "marker": False}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="", applied=[])
    c("... and with the row marked: the same (kit 0.2.19 picked it through its marker)", "list-area", {"menu_above": True}, reason="picker_not_shown", keys=[TYPED, *CLEAR], box="", applied=[])

    # ---- after Enter: agy's own answer, naming the requested model, with its own time
    c("the answer comes 4.6 s after Enter although the list took 4.4 s: the answer has its own deadline", "deadline", {"menu_delay": 4.4, "answer_delay": 4.6}, ok=True, keys=[TYPED, ENTER])
    c("no answer: not confirmed; the command was submitted, so nothing is typed out", "deadline", {"answer_delay": 99.0}, reason="not_confirmed", status=503, code="antigravity_native_model_unconfirmed",
      words=["did not confirm the switch to " + DISPLAY, "within 5 s", "may still apply"], notwords=["could not be removed"], keys=[TYPED, ENTER], max_took=5.0 + 0.5)
    c("the answer needs the whole of its own time even after a list that was slow", "deadline", {"menu_delay": 4.9, "answer_delay": 99.0}, reason="not_confirmed", keys=[TYPED, ENTER], min_took=4.9 + 5.0, max_took=4.9 + 5.0 + 0.5)
    c("Enter was lost (the command is still in the box): taken out, and said so", "clear", {"enter_lost": True}, reason="enter_lost", status=503, code="antigravity_native_model_unconfirmed",
      words=["did not take the command", "removed from the input box"], keys=[TYPED, ENTER, *CLEAR], box="", max_took=5.0 + 2.8)
    c("another model was applied and the transcript holds agy's key hint: the answer is not held back for it (only what is under the box is read)", "wrong-model",
      {"history": [KEYHINT], "applies": HELIUM[1]}, reason="wrong_model", max_took=1.0)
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
    c("answered, and somebody typed text into the box: the answer (new since Enter, naming the requested model) counts at once, the text is left alone", "kept", {"box_after_enter": "left over"},
      ok=True, keys=[TYPED, ENTER], box="left over", max_took=1.5)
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
    c("... and with agy's key hint in the transcript, not under the box: still no Escape", "clear", {"menu_delay": 99.0, "ctrl_keys": False, "history": [KEYHINT]},
      reason="picker_not_shown", keys=[TYPED, *CLEAR, *CLEAR])
    c("a terminal that ignores everything: still bounded, still says so", "clear", {"info_wait": 4.9, "menu_delay": 99.0, "ctrl_keys": False, "escape_closes_menu": False}, reason="picker_not_shown",
      words=["could not be removed"], max_took=4.9 + 5.0 + 2.8)
    c("tmux fails at Enter: the generic error goes on, and the command is taken out", "generic", {"fail_on": lambda args: args[-1:] == ("Enter",)}, keys=[TYPED, *CLEAR], box="", words=["can't find pane"])
    c("tmux fails while typing: the generic error goes on, and a clear is tried", "generic", {"fail_on": lambda args: "-l" in args}, keys=CLEAR, words=["can't find pane"])
    c("tmux fails at the clear too: the list-never-shows message says the text is still there", "clear", {"menu_delay": 99.0, "fail_on": lambda args: args[-1:] == ("C-a",)}, reason="picker_not_shown",
      words=["could not be removed"])


    # ---- one deadline for the whole call (the runner passes 13 s): every wait gets the smaller of its own limit and the time left
    D = 13.0
    c("a switch with a deadline is the same as one without", "overall", {}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], max_took=1.0)
    c("the terminal is never advertised and 3 s are left: the wait is 3 s, nothing is typed", "overall", {"info_wait": 99.0}, {"deadline_s": 3.0},
      reason="terminal_unavailable", status=503, code="antigravity_native_terminal_unavailable", words=["within 3s"], keys=[], min_took=3.0, max_took=3.01)
    c("... and 5 s when more is left (the wait's own limit)", "overall", {"info_wait": 99.0}, {"deadline_s": D},
      reason="terminal_unavailable", words=["within 5s"], keys=[], min_took=5.0, max_took=5.01)
    c("the terminal answers at 4.9 s of 8: 3.1 s are too little to type safely, so nothing is typed and the reason is the time", "overall",
      {"info_wait": 4.9}, {"deadline_s": 8.0}, reason="timeout", status=503, code="antigravity_native_model_timeout",
      words=["Only 3.1 s were left", "nothing was typed"], keys=[], max_took=4.91)
    c("5.5 s are enough to type: the list, the answer and the taking out still fit", "overall", {}, {"deadline_s": 5.5}, ok=True, keys=[TYPED, ENTER])
    c("5.4 s are not: nothing is typed", "overall", {}, {"deadline_s": 5.4}, reason="timeout", code="antigravity_native_model_timeout",
      words=["Only 5.4 s were left", "nothing was typed"], keys=[], box="")
    c("a deadline that is already past: nothing is done", "overall", {}, {"deadline_s": -1.0}, reason="timeout", words=["nothing was typed"], keys=[], max_took=0.01)
    c("the list never shows, 13 s: the wait is its own 5 s, then the text is taken out", "overall", {"menu_delay": 99.0}, {"deadline_s": D},
      reason="picker_not_shown", words=["within 5 s", "no command was submitted"], notwords=["could not be removed"], keys=[TYPED, *CLEAR], box="", min_took=5.0, max_took=5.5)
    c("the list never shows, 8 s: the wait is cut to 3.5 s, so that agy's answer and the taking out still fit", "overall", {"menu_delay": 99.0}, {"deadline_s": 8.0},
      reason="picker_not_shown", words=["within 3.5 s"], keys=[TYPED, *CLEAR], box="", min_took=3.5, max_took=8.0)
    c("the answer never comes, 13 s: the wait is its own 5 s", "overall", {"answer_delay": 99.0}, {"deadline_s": D},
      reason="not_confirmed", words=["within 5 s", "may still apply"], keys=[TYPED, ENTER], min_took=5.0, max_took=5.5)
    c("the answer never comes, 6.5 s: the wait is cut to 4 s, so that the taking out still fits", "overall", {"answer_delay": 99.0}, {"deadline_s": 6.5},
      reason="not_confirmed", words=["within 4 s", "may still apply"], keys=[TYPED, ENTER], min_took=4.0, max_took=6.5)
    c("... and an answer at 3.5 s inside that cut wait is taken", "overall", {"answer_delay": 3.5}, {"deadline_s": 6.5}, ok=True, keys=[TYPED, ENTER])
    slow_once_typed = lambda seconds: (lambda agy, args: seconds if args[0] == "capture-pane" and agy.typed_at is not None else 0.0)
    c("every look at the screen takes 2 s once the command is typed: the list is seen at 2 s, 4 s are left, Enter would leave no time for the answer, so it is not pressed", "overall",
      {"tmux_time": slow_once_typed(2.0)}, {"deadline_s": 6.0}, reason="timeout", code="antigravity_native_model_timeout", words=["Enter was not pressed", "no command was submitted"],
      keys=[TYPED, *CLEAR], max_took=6.0)
    c("tmux hangs at the first call: it is cut at 10 s, its own limit, and nothing was typed", "overall", {"tmux_time": 99.0}, {"deadline_s": D},
      reason="timeout", status=503, code="antigravity_native_model_timeout", words=["did not answer in time", "nothing was typed"], keys=[], min_took=10.0, max_took=10.01)
    c("... or at the time that is left, when that is less", "overall", {"tmux_time": 99.0}, {"deadline_s": 4.0}, reason="timeout", words=["nothing was typed"], keys=[], min_took=4.0, max_took=4.01)
    c("tmux hangs at the typing: Enter is not pressed, nothing of it reached the box, and the message says so", "overall", {"tmux_time": lambda agy, args: 99.0 if "-l" in args else 0.0}, {"deadline_s": D},
      reason="timeout", words=["did not answer in time", "Enter was not pressed"], notwords=["could not be removed"], keys=CLEAR, box="", min_took=10.0, max_took=10.01)
    c("tmux hangs at Enter: it may or may not have arrived, the typed text is taken out, and the message says so", "overall", {"tmux_time": lambda agy, args: 99.0 if args[-1] == "Enter" else 0.0}, {"deadline_s": D},
      reason="timeout", words=["after Enter", "may have been submitted", "check the model shown in the terminal"], keys=[TYPED, *CLEAR], box="", max_took=10.01)
    c("tmux hangs at the typing, 8 s: the call is cut at 5.5 s, which leaves the taking out its 2.5 s, and the text is taken out", "overall", {"tmux_time": lambda agy, args: 99.0 if "-l" in args else 0.0}, {"deadline_s": 8.0},
      reason="timeout", words=["did not answer in time", "Enter was not pressed"], notwords=["could not be removed"], keys=CLEAR, box="", min_took=5.5, max_took=6.2)
    c("tmux hangs at Enter, 8 s: the call is cut at 5.5 s, which leaves the taking out its 2.5 s, and the text is taken out", "overall", {"tmux_time": lambda agy, args: 99.0 if args[-1] == "Enter" else 0.0}, {"deadline_s": 8.0},
      reason="timeout", words=["after Enter", "may have been submitted"], notwords=["could not be removed"], keys=[TYPED, *CLEAR], box="", min_took=5.5, max_took=6.2)
    c("tmux hangs at every look once the command is typed: the text cannot be taken out before the deadline, the message says so, and the call ends AT the deadline", "overall",
      {"tmux_time": slow_once_typed(99.0)}, {"deadline_s": D}, reason="picker_not_shown", words=["could not be removed from the input box; clear it in the terminal"], keys=[TYPED, *CLEAR],
      min_took=D, max_took=D + 0.01)
    c("every tmux call takes 3 s (not hung, slow): still over by the deadline, the wait for the list is what is left of it", "overall", {"tmux_time": 3.0}, {"deadline_s": D},
      reason="picker_not_shown", words=["could not be removed"], max_took=D + 0.01)

    # ---- agy's list after a wake (F1, round 4): the catalog is not loaded when the list is first drawn, the list reads "No matches", and agy reads
    # it again only when a key arrives. On 2026-12-18 a real agy 1.5.25 did that on 5 of 5 first picks on a sleeping conversation (the text before
    # this change failed all five, 0.1 to 0.2 s too early for the one list that refreshed by itself); one extra pair of keystrokes made the same
    # pick succeed in 2 of 2 scratch tries. The fakes here draw the captured layouts (agyfake.LAYOUTS) and make the list read again at a key.
    def screen(**kw):
        clock = Clock(); return FakeAgy(clock, **{**REAL, **kw})
    layouts = {}
    agy = screen(); agy.key(True, "/model gemini-4-hyd"); layouts["A"] = agy.render()
    agy = screen(); agy.key(True, "/model gemini-4-hydrogen-low"); layouts["B"] = agy.render(); agy.key(False, "C-a"); agy.key(False, "C-k"); layouts["C"] = agy.render()
    agy = screen(catalog_delay=1e9); agy.key(True, "/model " + RMODEL); layouts["D"] = agy.render()
    squeeze = lambda row: " ".join(row.split()) if (FOOTER in row or "? for shortcuts" in row) else row.rstrip()
    for name, pane in layouts.items():
        rows = pane.splitlines(); rules = [index for index, row in enumerate(rows) if row == RULE]
        got_rows = [squeeze(row) for row in rows[rules[0]:]]
        want_rows = [squeeze(row) for row in LAYOUTS[name]]
        OUTCOMES.append(("layout", f"the fake draws layout {name} of the real captures", [] if got_rows == want_rows and len(rules) == 2
                         else [f"rows {got_rows} != {want_rows}"], []))
    cold = {**REAL, "catalog_delay": 2.5}
    c("the list reads 'No matches' (the catalog is not loaded) and is refreshed every 0.8 s: a pair of keystrokes (Backspace, the last character) that leaves the box as it was; "
      "the catalog is there at 2.5 s, the row shows after the pair at about 3.2 s, and Enter is pressed for it", "refresh", cold, {**RCALL, "deadline_s": 13.0}, ok=True, applied=[RDISPLAY],
      refresh=dict(lo=3, hi=5, tail=[ENTER], typed=RTYPED, pair=RPAIR), min_took=2.5, max_took=4.5)
    c("the same with the footer late (0.7 s) as after a wake, inside the runner's 13 s", "refresh", {**cold, "footer_delay": 0.7}, {**RCALL, "deadline_s": 13.0}, ok=True, applied=[RDISPLAY],
      refresh=dict(lo=3, hi=5, tail=[ENTER], typed=RTYPED, pair=RPAIR), max_took=5.0)
    c("a catalog that is there at 0.5 s: the first pair (0.8 s) is enough", "refresh", {**REAL, "catalog_delay": 0.5}, RCALL, ok=True, applied=[RDISPLAY],
      refresh=dict(lo=1, hi=1, tail=[ENTER], typed=RTYPED, pair=RPAIR), max_took=2.0)
    c("a catalog that was there before the command was typed: no 'No matches', no pair", "refresh", {**REAL, "catalog_delay": 0.0}, RCALL, ok=True, applied=[RDISPLAY],
      keys=[RTYPED, ENTER], max_took=0.5)
    c("a catalog that never loads: pairs for the whole wait (5 s), never Enter, the command is taken out, and the answer is the one of a list that did not show", "refresh",
      {**REAL, "catalog_delay": 1e9}, {**RCALL, "deadline_s": 13.0}, reason="picker_not_shown", status=503, code="antigravity_native_picker_not_shown",
      words=["did not show the requested model choice within 5 s", "no command was submitted"], notwords=["could not be removed"],
      refresh=dict(lo=4, hi=6, tail=CLEAR, typed=RTYPED, pair=RPAIR), box="", applied=[], min_took=5.0, max_took=5.0 + 2.8)
    c("... and when only 8 s are left (the list wait is cut to 3.5 s): fewer pairs, the call is still over by the deadline", "refresh", {**REAL, "catalog_delay": 1e9}, {**RCALL, "deadline_s": 8.0},
      reason="picker_not_shown", words=["within 3.5 s"], refresh=dict(lo=2, hi=4, tail=CLEAR, typed=RTYPED, pair=RPAIR), box="", applied=[], max_took=8.0)
    garbled = dict(reason="input_changed", status=503, code="antigravity_native_input_changed", person=False, words=["did not read the command", "Enter was not pressed", "no command was submitted"],
                   notwords=["could not be removed"], keys=[RTYPED, *RPAIR, *CLEAR], box="", applied=[], max_took=3.5)
    c("a pair that garbles the box (the character is lost): Enter is not pressed, the box is cleared, and the answer says the box changed", "refresh", {**cold, "refresh_garble": "drop"}, RCALL, **garbled)
    c("... another character arrives", "refresh", {**cold, "refresh_garble": "wrong"}, RCALL, **garbled)
    c("... Backspace deletes two characters", "refresh", {**cold, "refresh_garble": "double"}, RCALL, **garbled)
    c("a character that arrives 0.3 s late: the box is not judged before agy has had 0.6 s to draw it", "refresh", {**REAL, "catalog_delay": 0.5, "refresh_lag": 0.3}, RCALL, ok=True,
      applied=[RDISPLAY], keys=[RTYPED, *RPAIR, ENTER])
    c("... one that arrives 1 s late is too late: the box is cleared, nothing is pressed", "refresh", {**REAL, "catalog_delay": 0.5, "refresh_lag": 1.0}, RCALL, reason="input_changed", code="antigravity_native_input_changed",
      keys=[RTYPED, *RPAIR, *CLEAR], applied=[])
    c("somebody's text in the box while the list reads 'No matches': it is not the command, so no pair is sent (and the text is taken out like the command at the end)", "refresh",
      {**cold, "hooks": [at_time(0.3, lambda agy: agy.insert("zz"))]}, RCALL, reason="picker_not_shown", keys=[RTYPED, *CLEAR], box="", applied=[])
    c("a list with the row of another model first (highlighted) once agy has read it again: not the requested row, so Enter is not pressed", "refresh",
      {**REAL, "catalog_delay": 0.5, "menu_models": [("gemini-4-hydrogen-medium-preview", "Gemini 4 Hydrogen (Medium) Preview"), REAL_MODELS[2]]}, RCALL,
      reason="row_not_selected", status=503, code="antigravity_native_model_not_selected", refresh=dict(lo=1, hi=1, tail=CLEAR, typed=RTYPED, pair=RPAIR), box="", applied=[])
    c("a slow tmux (0.15 s a call) changes nothing but the time", "refresh", {**cold, "tmux_time": 0.15}, {**RCALL, "deadline_s": 13.0}, ok=True, applied=[RDISPLAY], max_took=7.0)
    c("tmux fails at the Backspace: the generic error goes on, and the command is taken out", "generic", {**cold, "fail_on": lambda args: args[-1:] == ("BSpace",)}, RCALL,
      keys=[RTYPED, *CLEAR], box="", words=["can't find pane"])
    c("tmux fails at the character after the Backspace: the generic error goes on, and the box (one character short) is taken out", "generic",
      {**cold, "fail_on": lambda args: "-l" in args and len(args[-1]) == 1}, RCALL, keys=[RTYPED, BSPACE, *CLEAR], box="", words=["can't find pane"])

    # ---- the id is the key of a row, the name is not (F4 of the fourth real run, 2026-12-19). agy's list and `agy models` did not always spell one model's name
    # alike ("Gemini 4 Hydrogen (High)" in the list, "Gemini Hydrogen (High)" from `agy models`, which is what the host passes as the display name), and the right
    # row, highlighted, was refused for its name: 3 of 8 first picks of a Hydrogen model ended as "not shown" with the row on the screen. A row is the requested
    # one when its last field is exactly the id; agy's answer may carry the name of its own list as well as the catalog's.
    plain = lambda name: name.replace("Gemini 4 Hydrogen", "Gemini Hydrogen")                # the other spelling of the same name
    LOW_PLAIN, RPLAIN = plain(DISPLAY), plain(RDISPLAY)
    in_list_plain = [(model_id, plain(name)) for model_id, name in MODELS]
    c("the list names the model 'Gemini 4 Hydrogen (Low)' and `agy models` 'Gemini Hydrogen (Low)': the row is the id's, Enter is pressed, and agy's answer (the list's spelling) is the model", "row-id",
      {}, {"display": LOW_PLAIN}, ok=True, keys=[TYPED, ENTER], applied=[DISPLAY])
    c("... the other way round: the list says 'Gemini Hydrogen (Low)' and `agy models` 'Gemini 4 Hydrogen (Low)'", "row-id",
      {"menu_models": in_list_plain}, {"display": DISPLAY}, ok=True, keys=[TYPED, ENTER], applied=[LOW_PLAIN])
    c("... agy answers in the spelling of `agy models` although its list used the other one: that is the model as well", "row-id",
      {"applies": LOW_PLAIN}, {"display": LOW_PLAIN}, ok=True, keys=[TYPED, ENTER], applied=[LOW_PLAIN])
    c("... 'Model already set to' in the list's spelling (the model was the active one)", "row-id", {"current": DISPLAY}, {"display": LOW_PLAIN}, ok=True, keys=[TYPED, ENTER], applied=[DISPLAY])
    c("... 'Model already set to' in the spelling of `agy models`", "row-id", {"applies": LOW_PLAIN, "current": LOW_PLAIN}, {"display": LOW_PLAIN}, ok=True, keys=[TYPED, ENTER], applied=[LOW_PLAIN])
    c("... agy's longer answer 'Model set to X: ...' in the list's spelling", "row-id", {"answer_text": f"Model set to {DISPLAY}: planner, Gemini 4 Helium executes"}, {"display": LOW_PLAIN},
      ok=True, keys=[TYPED, ENTER])
    c("... a name that agy wrapped onto a second row (38 columns), the list's spelling against another one of `agy models`", "row-id", {"width": 38, "menu_models": [wide]},
      {"model": wide[0], "display": LOW_PLAIN}, ok=True, keys=[("text", "/model g4-low"), ENTER], applied=[DISPLAY])
    c("... a third spelling is another model: not a success, and the message names it", "row-id", {"applies": "Gemini 5 Hydrogen (Low)"}, {"display": LOW_PLAIN},
      reason="wrong_model", status=503, code="antigravity_native_wrong_model", words=["Gemini 5 Hydrogen (Low)", LOW_PLAIN], keys=[TYPED, ENTER])
    c("... and another tier is another model, whatever the spelling", "row-id", {"applies": plain(HIGH[1])}, {"display": LOW_PLAIN}, reason="wrong_model", words=[plain(HIGH[1])], keys=[TYPED, ENTER])
    c("... the name of a row that was NOT the highlighted one is not the model (the list's name is the one of the row that Enter was pressed on)", "row-id",
      {"menu_models": [HIGH, LOW], "filter_menu": False, "selected": 1, "applies": HIGH[1]}, {"display": LOW_PLAIN}, reason="wrong_model", words=[HIGH[1]], keys=[TYPED, ENTER])
    c("the name of the row is not compared at all: a row that agy names in some other way is the id's row, and its own name is the one that its answer carries", "row-id",
      {"menu_models": [(MODEL, "Something Else Entirely")]}, {"display": LOW_PLAIN}, ok=True, keys=[TYPED, ENTER], applied=["Something Else Entirely"])
    c("the real layout (the row padded to a column) with `agy models` spelling the name the other way", "row-id", REAL, {**RCALL, "display": RPLAIN}, ok=True, keys=[RTYPED, ENTER], applied=[RDISPLAY])
    c("... after a wake: the list reads 'No matches', the pair of keystrokes makes agy read it again, and Enter is pressed for the row", "row-id", cold, {**RCALL, "display": RPLAIN, "deadline_s": 13.0},
      ok=True, applied=[RDISPLAY], refresh=dict(lo=3, hi=5, tail=[ENTER], typed=RTYPED, pair=RPAIR), min_took=2.5, max_took=4.5)
    # the id has to be the whole last field: a longer id that starts with it, or one that ends with it, is another model's row (whatever its name says)
    c("a row whose id only STARTS with the requested id (the same name) is not the row: no Enter, the pairs of keystrokes, the command taken out", "row-id",
      {"menu_models": [(MODEL + "-fast", DISPLAY)]}, reason="picker_not_shown", refresh=dict(lo=4, hi=6, tail=CLEAR), box="", applied=[])
    c("a row whose id only ENDS with the requested id (the same name) is not the row either", "row-id", {"menu_models": [("x-" + MODEL, DISPLAY)]},
      reason="picker_not_shown", refresh=dict(lo=4, hi=6, tail=CLEAR), box="", applied=[])
    c("... nor a row that carries something after the id", "row-id", {"menu_models": [(MODEL + " (current)", DISPLAY)], "filter_menu": False},
      reason="picker_not_shown", refresh=dict(lo=4, hi=6, tail=CLEAR), box="", applied=[])
    c("the requested model's NAME on the row of another id (the right name, the wrong id): not the row", "row-id", {"menu_models": [(HIGH[0], DISPLAY)], "filter_menu": False},
      reason="picker_not_shown", refresh=dict(lo=4, hi=6, tail=CLEAR), box="", applied=[])
    c("the row of the id is there but another row is highlighted, the names spelled both ways: Enter is not pressed", "row-id", {"menu_models": [HIGH, LOW], "filter_menu": False, "selected": 0},
      {"display": LOW_PLAIN}, reason="row_not_selected", status=503, code="antigravity_native_model_not_selected", words=[LOW_PLAIN, "no command was submitted"], keys=[TYPED, *CLEAR], box="", applied=[])
    c("a row of the id and nothing that marks one of two: not the only row, so Enter is not pressed", "row-id", {"menu_models": [HIGH, LOW], "filter_menu": False, "marker": False},
      {"display": LOW_PLAIN}, reason="row_not_selected", keys=[TYPED, *CLEAR], box="", applied=[])
    # a row of the id on the screen that is not the list: a message of the person in the transcript that ends with the id looks like the highlighted row of a list ("> ...")
    c("a message of the transcript that ends with the id, while the list reads 'No matches': that row is not agy's list, so Enter is not pressed (the pairs of keystrokes go on)", "row-id",
      {**REAL, "catalog_delay": 1e9, "history": ["> please use " + RMODEL]}, RCALL, reason="picker_not_shown", status=503, code="antigravity_native_picker_not_shown",
      refresh=dict(lo=4, hi=6, tail=CLEAR, typed=RTYPED, pair=RPAIR), box="", applied=[])
    c("... the same row of the transcript, the list drawn: the list is what counts", "row-id", {**REAL, "history": ["> please use " + RMODEL]}, {**RCALL, "display": RPLAIN},
      ok=True, keys=[RTYPED, ENTER], applied=[RDISPLAY])
    # R6-1 of the 0.2.19 review: no list is open and nothing is drawn under the box, while the transcript holds agy's key hint and a
    # message of the person that starts with ">" and ends with the id. Kit 0.2.19 took the key hint anywhere on the screen for an open
    # list and looked for the row elsewhere when nothing was under the box: it took that message for the highlighted row and pressed
    # Enter with no list open (the pick ended not_confirmed). Without such a message it sent pairs of keystrokes for a list that was not
    # there, and its cleanup pressed Escape and said that the box could not be cleared. Only what is under the box counts, the key hint too
    c("R6-1: no list open, nothing under the box, the key hint and a message that ends with the id in the transcript: no list of agy, so Enter is not pressed", "row-id",
      {"menu_delay": 99.0, "blank_under_box": True, "history": ["> please use " + MODEL, KEYHINT]}, reason="picker_not_shown", status=503,
      code="antigravity_native_picker_not_shown", notwords=["could not be removed"], keys=[TYPED, *CLEAR], box="", applied=[])
    c("... and without that message: the key hint in the transcript is no open list, so no pair of keystrokes and no Escape; the box is cleared", "clear",
      {"menu_delay": 99.0, "blank_under_box": True, "history": [KEYHINT]}, reason="picker_not_shown", status=503,
      code="antigravity_native_picker_not_shown", notwords=["could not be removed"], keys=[TYPED, *CLEAR], box="", applied=[])
    c("a rule as the first row under the box, and under it rows that look like agy's list -- the row of the id highlighted -- and its key hint (no capture shows it): a frame row first means that nothing is drawn under the box, so no Enter, no Escape, the box is cleared and the answer is that the list was not shown", "row-id",
      {"menu_delay": 99.0, "under_box": [RULE, "> " + DISPLAY + "   " + MODEL, "  " + HIGH[1] + "   " + HIGH[0], "", KEYHINT]}, reason="picker_not_shown",
      status=503, code="antigravity_native_picker_not_shown", notwords=["could not be removed"], forbid_keys=[ENTER, ("key", "Escape")], box="", applied=[])
    c("no box is drawn once the command is typed (no capture shows it), and the transcript holds a message that ends with the id and agy's key hint: no list of agy, so no Enter, no Escape, and the answer is that the list was not shown", "row-id",
      {"box_vanishes": True, "history": ["> please use " + MODEL, "  ok", KEYHINT]}, reason="picker_not_shown", status=503, code="antigravity_native_picker_not_shown",
      notwords=["did not read the command"], forbid_keys=[("key", "Escape"), ENTER], applied=[])
    c("... and a terminal that ignores Home and kill-to-end, so the text stays and no box is drawn: the clear is tried twice and never with Escape (agy's key hint is in the transcript only)", "clear",
      {"box_vanishes": True, "ctrl_keys": False, "history": ["> please use " + MODEL, "  ok", KEYHINT]}, reason="picker_not_shown", forbid_keys=[("key", "Escape"), ENTER],
      keys=[TYPED, *CLEAR, *CLEAR], applied=[])
    c("a quotation in the transcript between two rules, above the box: the list is read under the lowest box, and the pick goes through", "mounted",
      {"history": ["hello", RULE, "> a quotation of the person", RULE, "done"]}, ok=True, keys=[TYPED, ENTER])
    c("blank rows between the box and the rows of the list are skipped: the pick goes through", "row-id", {"gap_above_list": 2}, ok=True, keys=[TYPED, ENTER])
    # what is said when the wait ends and a row of exactly this id is on the screen: not "not shown"
    c("the row of the id is on the screen, highlighted, but the box does not read the command (somebody's keystrokes came right after it): Enter is not pressed, and the answer says the box did not read the command", "row-id",
      {"menu_models": [LOW], "filter_menu": False, "hooks": [when_keys(1, lambda agy: agy.insert("zz"))]}, reason="input_changed", status=503, code="antigravity_native_input_changed",
      words=["shows a row for " + MODEL, "did not read the command", "Enter was not pressed", "no command was submitted"], notwords=["did not show"], keys=[TYPED, *CLEAR], box="", applied=[])
    c("the same with the names spelled differently (the list's and the catalog's): the answer is still that the list is not open", "row-id", {"show_hint_line": False},
      {"display": LOW_PLAIN}, reason="list_not_open", code="antigravity_native_list_not_open", words=["shows a row for " + MODEL], keys=[TYPED, *CLEAR], box="", applied=[])

    # ---- the box is looked for where agy draws it (R3K-2): a replayed table or code block above a box that is not drawn yet is not the box
    for screen_name, what in (("table", "the borders of a table"), ("code", "the borders of a code block")):
        c(f"agy replays a transcript with {what} (rule-like rows, no box yet) for 1.5 s, then draws its box: waited for, not taken for text in the box", "mounted",
          {"boot_delay": 1.5, "boot_screen": screen_name}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER], min_took=1.5, max_took=3.0)
        c(f"... and when the box does not come: 'still starting' after the wait, never 'clear the text in the input box'", "mounted", {"boot_delay": 99.0, "boot_screen": screen_name}, {"deadline_s": D},
          reason="starting", status=503, code="antigravity_native_not_ready", words=["still starting", "nothing was typed"], notwords=["Clear the text"], keys=[], min_took=7.4, max_took=7.8)
    c("a table in the transcript above a drawn box does not matter (the box is found between the lowest rules)", "mounted", {"history": TABLE, "footer_delay": 0.7}, {"deadline_s": D}, ok=True, keys=[TYPED, ENTER])
    c("a code block above, and agy's own hint in the box", "mounted", {"history": CODE, "hint": HINTS["auto"]}, ok=True, keys=[TYPED, ENTER])
    c("a draft below a table is still refused, and left alone", "mounted", {"history": TABLE, "box": "hello", "footer_hidden": True}, reason="input_not_empty", status=409, person=True, keys=[], box="hello")
    c("a running turn below a code block is still busy", "mounted", {"history": CODE, "busy": True}, reason="busy", status=409, code="session_busy", keys=[])
    c("known limit: a replayed block whose lowest two rules enclose a row that starts with '>' is taken for the box (fail closed: refused, nothing typed)", "mounted",
      {"boot_delay": 99.0, "boot_screen": "quote"}, {"deadline_s": D}, reason="input_not_empty", status=409, person=True, keys=[])

    # ---- the runner is asked again (R3K-3): right before the command is typed, while it is in the box, before each pair of keystrokes, right before Enter
    free = Idle()
    got, agy = c("a runner that has nothing against it is asked before the first key and right before Enter, and the switch is the same", "idle-check", {}, {"idle_check": free}, ok=True, keys=[TYPED, ENTER])
    OUTCOMES.append(("idle-check", "... the first look is before any key, the last one is right before Enter (the command is typed, Enter is not)",
                     [] if len(free.calls) >= 3 and free.calls[0] == [] and free.calls[-1] == [TYPED] else [f"calls with these keys already sent: {free.calls}"], []))
    PENDING = dict(reason="message_pending", status=409, code="antigravity_native_message_pending", person=False)
    BUSY = dict(reason="busy", status=409, code="session_busy", person=False)
    c("a message is being delivered before anything is typed: refused, 409 with the code of a pending message, nothing typed", "idle-check", {}, {"idle_check": Idle("message")},
      words=["being delivered", "waiting for it to turn idle", "nothing was typed"], notwords=["could not be removed"], keys=[], box="", max_took=0.01, **PENDING)
    c("a turn is active before anything is typed: refused as busy, nothing typed", "idle-check", {}, {"idle_check": Idle("turn")}, words=["Wait until Antigravity is idle"], keys=[], box="", max_took=0.01, **BUSY)
    idle = Idle()
    c("a message that comes in while the idle footer is waited for: seen right before the typing, nothing typed", "idle-check",
      {"footer_delay": 1.0, "hooks": [at_time(0.5, lambda agy: setattr(idle, "kind", "message"))]}, {"deadline_s": D, "idle_check": idle}, words=["nothing was typed"], keys=[], box="", **PENDING)
    idle = Idle()
    c("a message that comes in while the list has not shown: seen at the next look, Enter is not pressed, the command is taken out, 409", "idle-check",
      {"menu_delay": 99.0, "hooks": [at_time(0.5, lambda agy: setattr(idle, "kind", "message"))]}, {"idle_check": idle},
      words=["Enter was not pressed", "no command was submitted", "being delivered"], notwords=["nothing was typed"], keys=[TYPED, *CLEAR], box="", max_took=1.5, **PENDING)
    idle = Idle()
    c("... a turn that starts then: busy, the same", "idle-check", {"menu_delay": 99.0, "hooks": [at_time(0.5, lambda agy: setattr(idle, "kind", "turn"))]}, {"idle_check": idle},
      words=["Wait until Antigravity is idle", "Enter was not pressed"], keys=[TYPED, *CLEAR], box="", max_took=1.5, **BUSY)
    idle = Idle()
    got, agy = c("a message that comes in right after the look that said the terminal was free and before the pair of keystrokes: no pair is sent, the command is taken out", "idle-check",
                 {**cold, "hooks": [after_typed(0.8, lambda agy: setattr(idle, "kind", "message"))]}, {**RCALL, "idle_check": idle}, keys=[RTYPED, *CLEAR], box="", applied=[], **PENDING)
    idle = Idle()
    got, agy = c("... and right before Enter (the list shows, the highlighted row is the requested one): Enter is not pressed, the command is taken out", "idle-check",
                 {"hooks": [after_captures(1, lambda agy: setattr(idle, "kind", "message"))]}, {"idle_check": idle}, keys=[TYPED, *CLEAR], box="", applied=[], **PENDING)
    OUTCOMES.append(("idle-check", "... and that was the last look, so the runner is asked once more than before the capture (right before Enter)",
                     [] if idle.calls and idle.calls[-1] == [TYPED] else [f"calls: {idle.calls}"], []))
    # the delivery of the message has taken the box over: what is in it is not the command, and not ours
    idle = Idle()
    def delivered(agy):
        agy.box, agy.cursor, agy.menu_open = "a message that is being pasted", 29, False
        idle.kind = "message"
    c("a message whose delivery has replaced the box (its own Home and kill-to-end, then the paste): the box is left alone, not cleared, and the answer says so", "idle-check",
      {"hooks": [after_captures(1, delivered)]}, {"idle_check": idle}, words=["no longer held the command", "left alone", "Enter was not pressed"], notwords=["could not be removed"],
      keys=[TYPED], box="a message that is being pasted", applied=[], **PENDING)
    idle = Idle()
    def emptied(agy):
        agy.box, agy.cursor, agy.menu_open = "", 0, False
        idle.kind = "message"
    c("... or has emptied it (the paste is still to come): nothing is typed over it", "idle-check", {"hooks": [after_captures(1, emptied)]}, {"idle_check": idle}, words=["left alone"],
      keys=[TYPED], box="", applied=[], **PENDING)
    idle = Idle()
    def pasted(agy):
        agy.box, agy.cursor, agy.menu_open = "a message that is being pasted", 29, False
        idle.kind = "message"
    c("a delivery takes the box over right after the pair of keystrokes: the box does not read the command, but that is not a box that went wrong: left alone, 409 for the message", "idle-check",
      {**cold, "hooks": [when_keys(3, pasted)]}, {**RCALL, "idle_check": idle}, words=["no longer held the command", "left alone"], keys=[RTYPED, *RPAIR],
      box="a message that is being pasted", applied=[], **PENDING)
    def broken():
        raise ZeroDivisionError("idle_check is broken")
    clock = Clock(); agy = FakeAgy(clock); got = call(ns, agy, clock, idle_check=broken)
    OUTCOMES.append(("idle-check", "an idle_check that raises is not swallowed: nothing is typed",
                     [] if (got.kind == "ZeroDivisionError" and got.keys == []) or "idle_check" not in inspect.signature(ns["inject_model_command"]).parameters
                     else [f"got {got.kind} {got.message!r}, keys {got.keys}"], []))
    idle = Idle()
    def fails_later():
        if len(agy_box[0].keys) >= 1:
            raise ZeroDivisionError("idle_check is broken")
    clock = Clock(); agy = FakeAgy(clock); agy_box = [agy]
    got = call(ns, agy, clock, idle_check=fails_later)
    OUTCOMES.append(("idle-check", "... and one that raises with the command in the box: the box is cleared (the generic error path)",
                     [] if (got.kind == "ZeroDivisionError" and got.keys == [TYPED, *CLEAR] and agy.box == "") or "idle_check" not in inspect.signature(ns["inject_model_command"]).parameters
                     else [f"got {got.kind} {got.message!r}, keys {got.keys}, box {agy.box!r}"], []))

    # ---- agy's own answer counts as soon as it is seen intact, when it is new since Enter (F2, round 4). A message that was sent right after the pick keeps
    # agy busy (no idle footer) for as long as its turn runs, and the answer used to be taken only when agy was idle or when the 5 s of the wait were over
    # (the second real run, 2026-12-18, picks and messages sent at almost the same time: the picks that won were answered after 3.0 to 5.4 s, the
    # same pick on an idle agy after 0.6 s).
    stale = "  ⎿  Model set to " + DISPLAY
    c("a message follows the pick at once, agy stays busy: its answer is taken as soon as it is on the screen (0.4 s), not after the 5 s", "answer",
      {"busy_after_enter": True, "answer_delay": 0.4}, ok=True, keys=[TYPED, ENTER], applied=[DISPLAY], max_took=1.5)
    c("... also when agy's hint or somebody's text is in the box", "answer", {"busy_after_enter": True, "box_after_enter": "left over"}, ok=True, keys=[TYPED, ENTER], max_took=1.5, box="left over")
    c("an answer of an EARLIER switch, the same words, is on the screen and agy is busy: it does not count, and without a new one the pick is not confirmed after the 5 s", "answer",
      {"history": [stale], "busy_after_enter": True, "answer_delay": 99.0}, reason="not_confirmed", status=503, code="antigravity_native_model_unconfirmed", keys=[TYPED, ENTER], min_took=5.0)
    c("... a new answer with the same words does count, at once", "answer", {"history": [stale], "busy_after_enter": True, "current": "Other", "answer_delay": 0.4}, ok=True, keys=[TYPED, ENTER], max_took=1.5)
    c("... a new answer that names ANOTHER model does not count: it is waited out (agy is busy, so for the whole window), then reported", "answer",
      {"history": [stale], "busy_after_enter": True, "applies": HELIUM[1], "answer_delay": 0.4}, reason="wrong_model", status=503, code="antigravity_native_wrong_model",
      words=[HELIUM[1], "instead of " + DISPLAY], min_took=5.0)
    c("two new answers, the last one names the requested model: it counts at once", "answer", {"busy_after_enter": True, "answers_before": ["  ⎿  Model set to " + HELIUM[1]]}, ok=True, max_took=1.5)
    c("two new answers, the last one names another model: reported after the window, never a success", "answer",
      {"busy_after_enter": True, "answers_before": ["  ⎿  Model set to " + DISPLAY], "applies": HELIUM[1]}, reason="wrong_model", words=["applied " + HELIUM[1]], min_took=5.0)
    c("an answer of an earlier switch that agy has pushed off the top while a long turn streams, and none of this one: not confirmed, never a success", "answer",
      {"history": [stale, "x", "y", "z"], "history_rows": 4, "current": "Other", "busy_after_enter": True}, reason="not_confirmed", keys=[TYPED, ENTER])
    c("the answer wrapped over two rows in a narrow pane (38 columns), agy busy: it counts once both rows are there", "answer",
      {"width": 38, "menu_models": [("g4-low", DISPLAY)], "busy_after_enter": True}, {"model": "g4-low"}, ok=True, max_took=1.5)


def sweep(ns):
    """Whatever the terminal does, with any deadline: the call is over by it, ends in success or in an answer with a reason, claims no
    success that did not happen, and does not leave the command in the input box without saying so."""
    typed = lambda seconds: (lambda agy, args: seconds if args[0] == "capture-pane" and agy.typed_at is not None else 0.0)
    slow = {"fast": 0.0, "each look takes 2 s once typed": typed(2.0), "each look hangs once typed": typed(99.0), "every call 3 s": 3.0, "every call hangs": 99.0,
            "Enter hangs": lambda agy, args: 99.0 if args[-1] == "Enter" else 0.0}
    problems, count = [], 0
    for deadline in (6.0, 8.0, 14.0):
        for info_wait in (0.0, 4.9, 99.0):
            for footer_delay in (0.0, 1.0, 99.0):
                for menu_delay in (0.0, 1.0, 2.0, 4.4, 99.0):
                    for answer_delay in (0.0, 2.5, 4.6, 99.0):
                        for name, tmux_time in slow.items():
                            if len(problems) >= 40:      # a broken function: say so now instead of running the other combinations
                                return count, problems
                            clock = Clock()
                            agy = FakeAgy(clock, info_wait=info_wait, footer_delay=footer_delay, menu_delay=menu_delay, answer_delay=answer_delay, tmux_time=tmux_time)
                            got = call(ns, agy, clock, deadline_s=deadline)
                            count += 1
                            where = f"deadline {deadline}, terminal after {info_wait}, footer after {footer_delay}, list after {menu_delay}, answer after {answer_delay}, tmux {name}: "
                            if got.took > deadline + 0.01:
                                problems.append(where + f"took {got.took:.2f} s")
                            if got.kind not in (None, "RuntimeError") or (got.kind and not got.info):
                                problems.append(where + f"{got.kind} {got.message!r} without a reason")
                            if got.kind is None and agy.applied != [DISPLAY]:
                                problems.append(where + f"reported success but agy applied {agy.applied}")
                            if got.kind and ENTER not in got.keys and agy.box == COMMAND and "could not be removed" not in got.message:
                                problems.append(where + f"the command was left in the box without a word: {got.message!r}")
                            if got.kind and (got.info or {}).get("reason") in ("timeout", "starting") and ("nothing was typed" in got.message) != (not got.keys):
                                problems.append(where + f"'nothing was typed' does not match the keys {got.keys}: {got.message!r}")
    return count, problems


def sweep_refresh(ns):
    """The same for what this change adds: agy's list that is not loaded when it is drawn (the catalog comes at some moment), keystrokes that
    go wrong, the runner that is asked again (a message or a turn that comes at some moment), whatever the terminal and the deadline. On top
    of the claims of the first sweep: the keys are the command, whole pairs (Backspace, the id's last character), then Enter or the clean-up,
    and nothing else; Enter comes only when the box reads exactly the command and the requested row is the highlighted one; and the runner
    was asked, and said that nothing was against it, right before every pair and right before Enter."""
    typed = lambda seconds: (lambda agy, args: seconds if args[0] == "capture-pane" and agy.typed_at is not None else 0.0)
    slow = {"fast": 0.0, "each look takes 2 s once typed": typed(2.0), "each look hangs once typed": typed(99.0), "every call 3 s": 3.0,
            "Enter hangs": lambda agy, args: 99.0 if args[-1] == "Enter" else 0.0}
    flips = {"never": None, "a message at 0.5 s": ("message", 0.5), "a message at 2 s": ("message", 2.0), "a turn at 3 s": ("turn", 3.0)}
    problems, count = [], 0
    for deadline in (6.0, 8.0, 13.0):
        for footer_delay in (0.0, 1.0):
            for catalog_delay in (None, 0.5, 1.5, 4.0, 99.0):
                for garble in (None, "drop", "wrong", "double"):
                    for lag in (0.0, 0.3, 1.0):
                        for name, tmux_time in slow.items():
                            for flip_name, flip in flips.items():
                                if len(problems) >= 40:  # a broken function: say so now instead of running the other combinations
                                    return count, problems
                                idle = Idle()
                                hooks = [at_time(flip[1], lambda agy, kind=flip[0], idle=idle: setattr(idle, "kind", kind))] if flip else []
                                clock = Clock()
                                agy = FakeAgy(clock, **{**REAL, "footer_delay": footer_delay, "catalog_delay": catalog_delay, "refresh_garble": garble, "refresh_lag": lag,
                                                        "tmux_time": tmux_time, "hooks": hooks})
                                got = call(ns, agy, clock, deadline_s=deadline, idle_check=idle, **RCALL)
                                count += 1
                                keys = got.keys
                                where = (f"deadline {deadline}, footer after {footer_delay}, catalog after {catalog_delay}, refresh {garble} lag {lag}, tmux {name}, "
                                         f"runner says {flip_name}: ")
                                if got.took > deadline + 0.01:
                                    problems.append(where + f"took {got.took:.2f} s")
                                if got.kind not in (None, "RuntimeError") or (got.kind and not got.info):
                                    problems.append(where + f"{got.kind} {got.message!r} without a reason")
                                if got.kind is None and agy.applied != [RDISPLAY]:
                                    problems.append(where + f"reported success but agy applied {agy.applied}")
                                if got.kind and agy.box and "could not be removed" not in got.message and "left alone" not in got.message:
                                    problems.append(where + f"text was left in the box without a word: {agy.box!r}, {got.message!r}")
                                first_clear = next((index for index, key in enumerate(keys) if key == CLEAR[0]), len(keys))
                                body, after = keys[:first_clear], keys[first_clear:]
                                if keys.count(RTYPED) > 1 or (keys and keys[0] != RTYPED):
                                    problems.append(where + f"the command is not typed once, first: {keys}")
                                if any(key in after for key in (RTYPED, BSPACE, RPAIR[1], ENTER)) or after not in ([], CLEAR[:1], CLEAR, [*CLEAR, ("key", "Escape")], [*CLEAR[:1], ("key", "Escape")]):
                                    problems.append(where + f"the clean-up is not the last thing, or not Home and kill-to-end (and Escape): {keys}")
                                pairs = body[1:-1] if body and body[-1] == ENTER else body[1:]
                                if ENTER in keys and (keys[-1] != ENTER or ENTER in keys[:-1]):
                                    problems.append(where + f"Enter is not the last key: {keys}")
                                if any(pairs[index:index + 2] != RPAIR for index in range(0, len(pairs) - len(pairs) % 2, 2)) or (len(pairs) % 2 and pairs[-1] != BSPACE):
                                    problems.append(where + f"the keys between the command and the end are not pairs of Backspace and the last character: {pairs}")
                                if ENTER in keys and (keys[-2] == BSPACE or (agy.enters and agy.enters[0] != (RTYPED[1], RMODEL))):
                                    problems.append(where + f"Enter was pressed with the box and the highlighted row {agy.enters}, after {keys[-3:-1]}")
                                if flip is not None and idle.kind is not None and ENTER in keys:
                                    pass                     # an Enter after the flip is possible only if the flip came after the last look: checked below
                                looked = {}
                                for seen, answer in zip(idle.calls, idle.answers):
                                    looked.setdefault(len(seen), []).append(answer)   # the keys only grow: the same number of keys is the same keys
                                for index, key in enumerate(keys):
                                    if key == BSPACE or key == ENTER:
                                        looks = looked.get(index, [])
                                        if not looks or any(answer is not None for answer in looks[-1:]):
                                            problems.append(where + f"{key[1]} (key {index + 1}) was sent without a look of the runner that found it free right before: looks {idle.calls}")
                                            break
    return count, problems


def run(ns):
    del OUTCOMES[:]
    cases(ns)
    return list(OUTCOMES)


problems = []
patched = run(load(mode, target))
for tag, label, behaviour, attributes in patched:
    if behaviour or attributes:
        problems.append(f"the patched function, {label}: " + "; ".join(behaviour + attributes))
swept, found = sweep(load(mode, target))
problems += [f"sweep, {line}" for line in found[:20]]
if len(found) > 20:
    problems.append(f"sweep: {len(found) - 20} more")
swept_refresh, found_refresh = sweep_refresh(load(mode, target))
problems += [f"sweep of the refresh, {line}" for line in found_refresh[:20]]
if len(found_refresh) > 20:
    problems.append(f"sweep of the refresh: {len(found_refresh) - 20} more")

# The CONTROL: the text of 2026-12-17 (tests/fixtures/agy-inject-model-command.2026-12-17.py) over the same fake. The scenarios that
# are about what it did wrong must catch it, and the ones about what it did right must not.
control_ns = dict(load(mode, target))
exec(compile(open(old_path, encoding="utf-8").read(), old_path, "exec"), control_ns)
control = run(control_ns)
caught = {}
for tag, label, behaviour, attributes in control:
    caught.setdefault(tag, [0, 0])[1 if behaviour else 0] += 1
for tag in ("wrapped-hint", "hint-modes", "hint-redrawn", "wrong-row", "wrong-model", "clear", "deadline", "overall", "wake", "list-area"):
    if caught.get(tag, [0, 0])[1] == 0:
        problems.append(f"control: no scenario of the group {tag!r} catches the text of 2026-12-17")
wrong = [label for tag, label, behaviour, attributes in control if tag == "kept" and behaviour and not label.startswith("known limit")]
# the old text had its own idea of a few of these: only the ones that are about a draft, busy, exit and a normal switch must hold
must_hold = ("a normal switch", "'Model already set to' confirms", "a draft (the idle footer", "a turn is running", "the terminal has exited")
for tag, label, behaviour, attributes in control:
    if label.startswith(must_hold) and behaviour:
        problems.append(f"control: the text of 2026-12-17 should pass {label!r}: {behaviour}")
# the sweep over the control: it has no deadline, so it must be caught too (it takes longer than the deadline, or types without time)
_, control_found = sweep(control_ns)
if not control_found:
    problems.append("control: the sweep does not catch the text of 2026-12-17")
if problems:
    print("\n".join(problems)); sys.exit(1)
print(f"ok ({len(patched)} scenarios, a sweep of {swept} combinations of deadline, terminal and tmux speed and a sweep of {swept_refresh} combinations of catalog, keystroke faults and runner; "
      f"the control of 2026-12-17 is caught by {sum(c[1] for c in caught.values())} of {len(control)} scenarios and by the sweep)")
PYEOF
sp="$(mktree "$WORK/h")"; run --site-packages "$sp" >/dev/null
OLDFN="$HERE/tests/fixtures/agy-inject-model-command.2026-12-17.py"
[ -f "$OLDFN" ] || die "missing $OLDFN (the control of section H)"
out="$("$PY" -I -B "$WORK/behave_inject.py" ast "$sp/omnigent/$ANT/bridge.py" "$OLDFN" 2>&1)" && ok "inject_model_command (cut out of the patched bridge.py, fake agy terminal on a fake clock): the box before the command, a terminal that is still starting (the idle footer is waited for, only the working marker is busy), the row that is highlighted and every row under the box, the answer that names the model, the waits, the ONE deadline (a slow terminal, a late footer, a slow list, a slow answer, a hung tmux, every combination of a sweep), the clearing of what was typed -- and the text of 2026-12-17 as the control: $out" || no "inject_model_command behaviour" "$out"
cat > "$WORK/behave_handler.py" <<'PYEOF'
"""The runner's handler for a model change of an Antigravity conversation (native_controls.py, patched).
Usage: behave_handler.py ast <native_controls.py> <bridge.py> <app.py> | module <native_controls.py of the real package> <bridge.py> <app.py>

The handler is a function inside build_native_controls(). It is cut out of the patched file with ast, together with the function that
tells the server the model and the module-level names it uses, and run here with its closure names supplied: `ast` gives it stand-ins
for everything it uses (no Omnigent needed), `module` runs it in the namespace of the real module (real JSONResponse, Response,
httpx, asyncio, logger) with only inject_model_command, the model list and the session labels replaced. What it must do:
  - answer within one deadline (13 s from the request, so that a wake of up to 5 s and 14 s at the worst are inside the server's 20 s): the
    model list is waited for with the time that is left, the labels with at most 2 s, the thread that types with the deadline it is
    given and one more second, and the person is answered by then;
  - ask `agy models` only when no fresh list is known;
  - pass the reason, the status and the code that inject_model_command and the model list carry on to the caller (the server shows the
    detail to the person), mark a refusal that waits for the person, and keep the generic answer for every other error;
  - answer BEFORE the server is told the model (the mirror runs on in the background, and the fallback publish stays);
  - never type into one terminal from two requests at once, also when a request was given up while its thread still runs;
  - F1: never take the runner's table of the terminal's status (`_native_pane_status`) for a busy terminal. The reader of a woken conversation
    replays its history into that table (a running and an idle edge for every turn it ever had), and a replayed edge looks like a live one.
    A turn that the runner drives, a message that is being delivered or waits, and agy's own working marker (the function reads the screen)
    still refuse, and none of them is weakened by it;
  - F2: a model change that reaches the runner while the session's agent is being synced (the first message of a conversation was just taken in,
    the runner cannot name the harness) waits for the harness, at most a few seconds and inside the same deadline, and then goes on; a harness
    that stays unknown while a message or a turn is in flight is a 503 that the server takes as "not applied", never a 2xx; with nothing in
    flight the answer stays the release's own (no harness: 204, nothing to ask).
The last part runs the handler and the real inject_model_command together on the real clock, with a fake terminal, to show the
whole chain answering by the deadline."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ast, asyncio, concurrent.futures, gc, json, logging, textwrap, threading, time, types, urllib.parse
import agyfake

mode, path, bridge_path = sys.argv[1], sys.argv[2], sys.argv[3]
source = open(path, encoding="utf-8").read()
tree = ast.parse(source)
WANTED = ("_record_antigravity_native_model", "_antigravity_harness_for_model_change", "_handle_antigravity_native_model_change")
nodes = sorted((n for n in ast.walk(tree) if isinstance(n, ast.AsyncFunctionDef) and n.name in WANTED), key=lambda n: n.lineno)
assert [n.name for n in nodes] == list(WANTED), [n.name for n in nodes]
lines = source.splitlines(keepends=True)
text = "\n".join(textwrap.dedent("".join(lines[n.lineno - 1:n.end_lineno])) for n in nodes)
assert "deadline=deadline" in text and "agy_model_switch" in text, "the patched handler does not carry the new code"
constants = [n for n in tree.body if isinstance(n, (ast.Assign, ast.AnnAssign))
             and any(isinstance(t, ast.Name) and t.id.lower().startswith("_antigravity_") for t in (n.targets if isinstance(n, ast.Assign) else [n.target]))]
assert len(constants) == 7, [ast.get_source_segment(source, n) for n in constants]

# The namespace of the real bridge module (`module`), or a cut-out of bridge.py (`ast`). It is taken now, before the stand-ins that the
# scenarios put into sys.modules, which would otherwise be what `import ...bridge` returns later.
BRIDGE_NS = agyfake.load(mode, bridge_path)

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
    JSONResponse, Response, HTTPErrorClass, AuthErrorClass, logger_name = FakeResponse, FakeResponse, HTTPError, AuthError, "omnigent.runner.app"
    ns = {"asyncio": asyncio, "urllib": urllib, "time": time, "JSONResponse": FakeResponse, "Response": FakeResponse, "httpx": types.SimpleNamespace(HTTPError=HTTPError),
          "DatabricksAuthError": AuthError, "_logger": logging.getLogger(logger_name)}
    exec(compile(ast.Module(body=constants, type_ignores=[]), path, "exec"), ns)
DEFAULTS = {name: ns[name] for name in ("_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S", "_ANTIGRAVITY_MODEL_CHANGE_SWITCH_S", "_ANTIGRAVITY_LABELS_WAIT_S", "_ANTIGRAVITY_MODEL_CHANGE_GRACE_S",
                                   "_ANTIGRAVITY_HARNESS_WAIT_S", "_ANTIGRAVITY_HARNESS_POLL_S")}
assert DEFAULTS == {"_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S": 13.0, "_ANTIGRAVITY_MODEL_CHANGE_SWITCH_S": 6.0, "_ANTIGRAVITY_LABELS_WAIT_S": 2.0, "_ANTIGRAVITY_MODEL_CHANGE_GRACE_S": 1.0,
                    "_ANTIGRAVITY_HARNESS_WAIT_S": 3.0, "_ANTIGRAVITY_HARNESS_POLL_S": 0.05}, DEFAULTS
exec(compile(text, path + "#handler", "exec"), ns)
handler = ns["_handle_antigravity_native_model_change"]
harness_for = ns["_antigravity_harness_for_model_change"]

# The dispatch of a model change in the runner (app.py): the branch `if body_type == "model_change":` of post_session_events, cut out of the patched file
# and wrapped in a function. It is run here with the function above and the handler above, and a stand-in for every other native handler of the
# release (each says who was called).
HANDLED = []
def other_handler(name):
    async def handled(conversation_id, model, *args, **kwargs):
        HANDLED.append((name, conversation_id, model, args, kwargs))
        return JSONResponse(status_code=200, content={"handled_by": name})
    return handled
app_path = sys.argv[4]
app_source = open(app_path, encoding="utf-8").read()
def is_model_change_branch(node):
    test = getattr(node, "test", None)
    return (isinstance(node, ast.If) and isinstance(test, ast.Compare) and isinstance(test.left, ast.Name) and test.left.id == "body_type" and len(test.ops) == 1
            and isinstance(test.ops[0], ast.Eq) and isinstance(test.comparators[0], ast.Constant) and test.comparators[0].value == "model_change")
branches = [n for n in ast.walk(ast.parse(app_source)) if is_model_change_branch(n)]
assert len(branches) == 1, f"{len(branches)} branches for a model change in app.py"
branch_text = textwrap.dedent("".join(app_source.splitlines(keepends=True)[branches[0].lineno - 1:branches[0].end_lineno]))
assert "_antigravity_harness_for_model_change" in branch_text and "started=_model_change_began" in branch_text and '"antigravity-native",' in branch_text, "the patched dispatch does not carry the new code"
DISPATCH_NS = {"time": time, "JSONResponse": JSONResponse, "Response": Response}
exec(compile("async def _model_change_branch(conversation_id, body, body_type):\n" + textwrap.indent(branch_text, "    "), app_path + "#dispatch", "exec"), DISPATCH_NS)
DISPATCH = DISPATCH_NS["_model_change_branch"]
for handler_name, harness_name in {"_handle_cursor_native_model_change": "cursor-native", "_handle_opencode_native_model_change": "opencode-native",
                                   "_handle_kiro_native_model_change": "kiro-native", "_handle_devin_native_model_change": "devin-native",
                                   "_handle_pi_native_model_change": "pi-native", "_handle_claude_native_model_change": "claude-native",
                                   "_handle_codex_native_settings_update": "codex-native"}.items():
    DISPATCH_NS[handler_name] = other_handler(harness_name)

records = []
class Capture(logging.Handler):
    def emit(self, record):
        records.append(record.getMessage())     # a wrong format string raises here instead of being swallowed by logging
logger = logging.getLogger(logger_name); logger.addHandler(Capture()); logger.setLevel(logging.DEBUG)

ROW = {"id": "gemini-4-hydrogen-low", "displayName": "Gemini 4 Hydrogen (Low)"}
RAW = "tmux command failed (rc=1): can't find pane /home/someone/.tmp/secret-socket"
GENERIC = {"error": "antigravity_native_model_failed", "detail": "Request failed on the runner; see the runner log for details: ~/log (antigravity-native model change)"}
EVENTS = "/v1/sessions/conv_1/events"
MIRROR = {"type": "external_model_change", "data": {"model": ROW["id"]}}
bridge_name, models_name = "omnigent.harnesses.antigravity_native.bridge", "omnigent.harnesses.antigravity_native.models"

def why(reason, status, code, person=False, text="the words for the person"):
    error = RuntimeError(text)
    error.agy_model_switch = {"reason": reason, "status": status, "code": code, "person": person}
    return error


class Dir(str):
    """A bridge directory: compares equal to its path, and has the .name of a Path (the fake terminals are told apart by it)."""
    name = property(lambda self: self.rsplit("/", 1)[1])


class Env:
    """What the handler finds around it: the model list, the labels, the terminal, the server."""
    def __init__(self, **kw):
        self.calls, self.list_calls, self.published, self.posts, self.post_started = [], [], [], [], 0
        self.cached, self.listed, self.list_error, self.list_sleep = [dict(ROW)], [dict(ROW)], None, 0.0
        self.inject_error, self.inject_sleep, self.inject_gate, self.inject_started, self.inject_inner = None, 0.0, None, threading.Event(), None
        self.labels, self.labels_sleep, self.bridges = {"antigravity_native_bridge_id": "bridge_1"}, 0.0, None
        self.labels_status, self.labels_body, self.labels_error, self.get_calls = 200, "labels", None, []
        self.post_gate, self.post_error, self.post_status_error = None, None, None
        self.turns, self.pane = (), None
        self.harness, self.harness_visible = "antigravity-native", True    # what the runner can name (it cannot, while the agent of a session is being synced)
        self.buffers, self.next_seq, self.now_serving = {}, {}, {}      # the runner's queue of messages and its ingest tickets
        self.__dict__.update(kw)

    # the model list (models.py)
    def cached_options(self, *, now=None):
        return None if self.cached is None else [dict(row) for row in self.cached]
    def list_options(self, *, now=None, budget_s=None):
        self.list_calls.append(budget_s)
        if self.list_error is not None:
            raise self.list_error
        time.sleep(self.list_sleep if budget_s is None else min(self.list_sleep, budget_s))
        if budget_s is not None and self.list_sleep > budget_s:
            raise why("list_timeout", 503, "antigravity_native_model_list_timeout", text=f"'agy models' did not answer within {budget_s:.0f} s; it is still running, so try again in a moment.")
        return [dict(row) for row in self.listed]
    # the terminal (bridge.py)
    def inject(self, bridge_dir, **kwargs):
        self.calls.append((bridge_dir, kwargs)); self.inject_started.set()
        if self.inject_inner is not None:
            return self.inject_inner(bridge_dir, **kwargs)
        if self.inject_gate is not None:
            self.inject_gate.wait()
        time.sleep(self.inject_sleep)
        if self.inject_error is not None:
            raise self.inject_error

    def labels_of(self, session_id):
        labels = dict(self.labels)
        if self.bridges is not None:
            labels["antigravity_native_bridge_id"] = self.bridges[session_id]
        return labels

    def labels_json(self):
        """The body of the server's answer for the labels (labels_body: what the answer is like)."""
        kind = self.labels_body
        if kind == "invalid":
            raise ValueError("not json")
        if kind == "labels":
            return {"labels": self.labels_of(self.labels_session)}
        return {"list": ["labels"], "string": "labels", "null": {"labels": None}, "missing": {}, "wrong": {"labels": ["a", "b"]}, "empty": {"labels": {}}}[kind]

    def install(self):
        class Client:
            async def post(client, url, json=None, timeout=None):
                self.post_started += 1
                if self.post_gate is not None:
                    await self.post_gate.wait()
                if self.post_error is not None:
                    raise self.post_error
                self.posts.append((url, json))
                def raise_for_status():
                    if self.post_status_error is not None:
                        raise self.post_status_error
                return types.SimpleNamespace(raise_for_status=raise_for_status)
            async def get(client, url, timeout=None):
                self.get_calls.append((url, timeout))
                await asyncio.sleep(self.labels_sleep)
                if self.labels_error is not None:
                    raise self.labels_error
                self.labels_session = urllib.parse.unquote(url.split("/")[3])
                return types.SimpleNamespace(status_code=self.labels_status, json=self.labels_json)
        bridge = types.ModuleType(bridge_name); bridge.ANTIGRAVITY_NATIVE_BRIDGE_ID_LABEL_KEY = "antigravity_native_bridge_id"
        bridge.bridge_dir_for_bridge_id = lambda bridge_id: Dir(f"/bridges/{bridge_id}"); bridge.inject_model_command = self.inject
        models = types.ModuleType(models_name)
        models.list_antigravity_cli_model_options = self.list_options
        models.cached_antigravity_cli_model_options = self.cached_options
        for package in ("omnigent", "omnigent.harnesses", "omnigent.harnesses.antigravity_native"):
            sys.modules.setdefault(package, types.ModuleType(package))
        sys.modules[bridge_name], sys.modules[models_name] = bridge, models
        ns.update({"_active_turns": {t: 1 for t in self.turns}, "_native_pane_status": ({"conv_1": self.pane} if self.pane else {}), "server_client": Client(),
                   "_session_harness_name": lambda conv: self.harness if self.harness_visible else None,
                   "_publish_event": lambda conv, event: self.published.append((conv, dict(event))), "_background_tasks": set(),
                   "_session_message_buffers": self.buffers, "_ingest_next_seq": self.next_seq, "_ingest_now_serving": self.now_serving,
                   "_client_safe_error_detail": lambda exc, *, context: f"Request failed on the runner; see the runner log for details: ~/log ({context})"})
        ns["_antigravity_model_changes"].clear()
        ns.update(DEFAULTS)


problems = []
checked = [0]
def expect(label, condition, detail=""):
    checked[0] += 1
    if not condition:
        problems.append(f"{label}: {detail}")
def parse(response):
    return response.status_code, (json.loads(response.body) if response.body else None)
def expect_answer(label, got, want_status, want_body=None, words=(), notwords=()):
    status, body = got
    shown = json.dumps(body or {})
    expect(label, status == want_status and (want_body is None or body == want_body) and all(w in shown for w in words) and not any(w in shown for w in notwords),
           f"got {status} {body}; wanted {want_status} {want_body} {words} without {notwords}")
async def settle():
    """Let the background tasks (the mirror) finish, and the callbacks that drop them run."""
    await asyncio.gather(*list(ns["_background_tasks"]))
    await asyncio.sleep(0)
SCENARIO_LIMIT_S = 25.0
async def guarded(label, coroutine, env=None):
    """Run one scenario with a limit, so that a handler that waits for something that never comes fails the test and does not hang it."""
    try:
        await asyncio.wait_for(coroutine, timeout=SCENARIO_LIMIT_S)
    except asyncio.TimeoutError:
        problems.append(f"{label}: not over after {SCENARIO_LIMIT_S:.0f} s")
    finally:
        if env is not None:      # whatever a scenario holds back is let go, so that no thread outlives the test
            if env.inject_gate is not None:
                env.inject_gate.set()
            if env.post_gate is not None:
                env.post_gate.set()
def scenario(env_args=None):
    def wrap(function):
        def run():
            env = Env(**(env_args or {})); env.install(); del records[:]
            asyncio.run(guarded(function.__name__, function(env), env))
        run.__name__ = function.__name__
        return run
    return wrap
async def ask(env, model=ROW["id"], conv="conv_1"):
    return parse(await handler(conv, model))

SCENARIOS = []
def sc(_name=None, **env_args):
    def register(function):
        SCENARIOS.append((_name or function.__name__, scenario(env_args)(function)))
        return function
    return register


@sc()
async def a_switch_that_worked(env):
    t0 = time.monotonic(); got = await ask(env); t1 = time.monotonic()
    expect_answer("a switch that worked answers 204", got, 204, None)
    bridge_dir, kwargs = env.calls[0]
    deadline = kwargs.pop("deadline")
    idle_check = kwargs.pop("idle_check", None)
    expect("the call to inject_model_command", bridge_dir == "/bridges/bridge_1" and kwargs == {"model": ROW["id"], "display_name": ROW["displayName"], "timeout_s": 5.0, "confirm_timeout_s": 5.0}, f"{bridge_dir} {kwargs}")
    expect("... carries the ONE deadline of the handler: 13 s from the request", t0 + 13.0 <= deadline <= t1 + 13.0, f"{deadline - t0:.3f} s from the request")
    expect("... and the runner's own look at its conversation, for the thread to ask again (idle_check)", callable(idle_check), str(idle_check))
    await settle()
    expect("the confirmed model was recorded", env.posts == [(EVENTS, MIRROR)], str(env.posts))
    expect("... and nothing was published as a fallback", env.published == [], str(env.published))
    expect("the marker of a model change in progress is gone", not ns["_antigravity_model_changes"], str(ns["_antigravity_model_changes"]))
    expect("the background task is dropped when it is done", not ns["_background_tasks"], str(ns["_background_tasks"]))

@sc()
async def the_thread_can_ask_the_runner_again(env):
    seen = []
    def inner(bridge_dir, **kwargs):
        ask_again = kwargs["idle_check"]            # called here, in the thread that types, as inject_model_command does
        seen.append(("free", ask_again()))
        ns["_active_turns"]["conv_1"] = 1; seen.append(("a turn is active", ask_again())); del ns["_active_turns"]["conv_1"]
        ns["_native_pane_status"]["conv_1"] = "running"; seen.append(("the pane says running", ask_again())); ns["_native_pane_status"]["conv_1"] = "waiting"
        seen.append(("the pane says waiting", ask_again())); del ns["_native_pane_status"]["conv_1"]
        env.buffers["conv_1"] = [{"type": "message"}]; seen.append(("a message waits", ask_again())); env.buffers.clear()
        env.next_seq["conv_1"] = 3; env.now_serving["conv_1"] = 2; seen.append(("a message holds a place", ask_again()))
        env.now_serving["conv_1"] = 3; seen.append(("... and was served", ask_again()))
        env.next_seq["conv_2"] = 9; seen.append(("a message of another conversation", ask_again()))
        ns["_active_turns"]["conv_1"] = 1; env.next_seq["conv_1"] = 4; seen.append(("a turn and a message: the turn", ask_again()))
    env.inject_inner = inner
    expect_answer("the thread is run, and the switch is answered", await ask(env), 204, None)
    expect("idle_check reports what the runner itself knows when it is asked: None while free, 'turn' for a turn that the runner drives, 'message' for a message (queued or holding a place), per conversation -- and NOT the terminal's status table (F1: a replay of the history fills it): a pane that 'says running' or 'says waiting' is free",
           seen == [("free", None), ("a turn is active", "turn"), ("the pane says running", None), ("the pane says waiting", None), ("a message waits", "message"),
                    ("a message holds a place", "message"), ("... and was served", None), ("a message of another conversation", None), ("a turn and a message: the turn", "turn")], str(seen))
    await settle()

@sc(cached=[dict(ROW)])
async def the_list_is_known(env):
    expect_answer("a fresh list is known: the switch goes on", await ask(env), 204, None)
    expect("... without asking agy for the models", env.list_calls == [], str(env.list_calls))
    await settle()

@sc(cached=None)
async def the_list_is_not_known(env):
    t0 = time.monotonic(); got = await ask(env); t1 = time.monotonic()
    expect_answer("no fresh list: it is read, and the switch goes on", got, 204, None)
    expect("... once, with the time that is left less what the switch needs (13 - 6 = 7 s)", len(env.list_calls) == 1 and 6.0 < env.list_calls[0] <= 7.0, str(env.list_calls))
    await settle()

@sc(cached=None, list_sleep=30.0)
async def the_list_is_slow(env):
    ns.update(_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S=0.9, _ANTIGRAVITY_MODEL_CHANGE_SWITCH_S=0.4)    # a list budget of 0.5 s, so the test is short
    t0 = time.monotonic(); got = await ask(env); took = time.monotonic() - t0
    expect_answer("a list that is too slow: 503 with the code of the list, not the generic answer", got, 503,
                  words=["antigravity_native_model_list_timeout", "still running"], notwords=["Request failed on the runner"])
    expect("... after the time that was left for it, not the time it needs", 0.3 < took < 1.5 and len(env.list_calls) == 1 and 0.0 < env.list_calls[0] <= 0.5, f"took {took:.2f} s, budget {env.list_calls}")
    expect("... and the terminal was not touched", env.calls == [], str(env.calls))
    expect("... and nothing is told to the server", env.posts == [] and not ns["_background_tasks"])

@sc(cached=None, list_error=why("list_failed", 503, "antigravity_native_model_list_failed", text="'agy models' failed with code 3; check the Antigravity CLI login."))
async def the_list_fails(env):
    expect_answer("agy models fails: its own code and words reach the caller", await ask(env), 503, {"error": "antigravity_native_model_list_failed", "detail": "'agy models' failed with code 3; check the Antigravity CLI login."})
    expect("... and the terminal was not touched", env.calls == [])

@sc(cached=None, list_error=RuntimeError("agy CLI not found on PATH and not at /home/someone/.local/bin/agy."))
async def agy_is_missing(env):
    expect_answer("an error of the list without a reason keeps the generic answer (the path is not shown)", await ask(env), 503, GENERIC)

@sc(labels_sleep=5.0)
async def the_labels_are_slow(env):
    ns.update(_ANTIGRAVITY_LABELS_WAIT_S=0.2)
    t0 = time.monotonic(); got = await ask(env); took = time.monotonic() - t0
    expect_answer("labels that do not come: 503, the time is the reason, and nothing was typed", got, 503, words=["antigravity_native_model_timeout", "nothing was typed"])
    expect("... after the wait for them, not after their time", 0.15 < took < 1.0, f"{took:.2f} s")
    expect("... and the terminal was not touched", env.calls == [])

@sc()
async def the_labels_are_asked_for(env):
    expect_answer("the labels are read from the server, and the bridge id in them names the terminal", await ask(env), 204, None)
    expect("... one request, for this session, with the 1 s of the runner's own lookup", env.get_calls == [("/v1/sessions/conv_1/labels", 1.0)], str(env.get_calls))
    expect("... and the terminal is the one of the label", env.calls[0][0] == "/bridges/bridge_1", str(env.calls))
    await settle()

@sc()
async def the_session_id_is_quoted(env):
    env.bridges = {"conv/1 x": "bridge_q"}
    expect_answer("a session id with a slash and a space is quoted in the path", await ask(env, conv="conv/1 x"), 204, None)
    expect("... the path has no raw slash of the id", env.get_calls == [("/v1/sessions/conv%2F1%20x/labels", 1.0)], str(env.get_calls))
    await settle()

# A lookup that failed is not a session without labels (MS-C): the terminal is found by the bridge id of the label, and a guess (the id of
# the conversation) would have the call wait for a terminal that is not there. The refusal is the one of a server that does not answer in
# time, it comes at once and without the wait for the terminal, and nothing is typed.
LABELS_REFUSED = dict(words=["antigravity_native_model_timeout", "nothing was typed", "Try again"], notwords=["terminal was not found", "Request failed on the runner"])
def labels_failure(label, **env_args):
    @sc("labels, " + label, **env_args)
    async def failing(env):
        t0 = time.monotonic(); got = await ask(env); took = time.monotonic() - t0
        expect_answer(f"labels: {label}: 503 as a server that does not answer, nothing typed", got, 503, **LABELS_REFUSED)
        expect(f"labels: {label}: at once, and the terminal and the model list were not touched", took < 0.5 and env.calls == [] and env.list_calls == [], f"{took:.2f} s {env.calls}")
        expect(f"labels: {label}: no marker is left, nothing is told to the server, and it is logged", not ns["_antigravity_model_changes"] and env.posts == [] and
               any("labels of the session were not read" in line for line in records), str(records))
labels_failure("the server answers 500", labels_status=500)
labels_failure("the server answers 404", labels_status=404)
labels_failure("a connection error", labels_error=HTTPErrorClass("connection lost"))
labels_failure("a credential error", labels_error=AuthErrorClass("no credential"))
labels_failure("a body that is not JSON", labels_body="invalid")
labels_failure("a JSON body that is a list", labels_body="list")
labels_failure("a JSON body that is a string", labels_body="string")
labels_failure("labels that are a list", labels_body="wrong")

def labels_empty(label, **env_args):
    @sc("labels empty, " + label, **env_args)
    async def empty(env):
        expect_answer(f"labels: {label}: a session without labels is not a failure: the conversation's own id names the terminal", await ask(env), 204, None)
        expect(f"labels: {label}: the terminal of that id was used", env.calls[0][0] == "/bridges/conv_1", str(env.calls))
        await settle()
labels_empty("an empty mapping", labels_body="empty")
labels_empty("no labels key", labels_body="missing")
labels_empty("labels null", labels_body="null")

@sc(labels_error=RuntimeError(RAW))
async def a_lookup_that_breaks_otherwise(env):
    expect_answer("an error of the lookup that is none of the expected ones keeps the generic answer and hides the raw text", await ask(env), 503, GENERIC)
    expect("... and the terminal was not touched", env.calls == [])

@sc()
async def the_answer_comes_before_the_mirror(env):
    env.post_gate = asyncio.Event()
    got = await ask(env)
    expect_answer("the person is answered while the server has not been told the model", got, 204, None)
    expect("... the mirror has not finished (it is waiting)", env.posts == [], str(env.posts))
    await asyncio.sleep(0.05)
    expect("... but it was started, as a task of the runner", env.post_started == 1 and len(ns["_background_tasks"]) == 1, f"{env.post_started} {ns['_background_tasks']}")
    env.post_gate.set()
    await settle()
    expect("... and it finishes afterwards: the server is told the model", env.posts == [(EVENTS, MIRROR)], str(env.posts))
    expect("... and the task is dropped", not ns["_background_tasks"])

@sc()
async def a_slow_mirror_does_not_delay_the_answer(env):
    env.post_gate = asyncio.Event()      # never set during the answer
    t0 = time.monotonic(); got = await ask(env); took = time.monotonic() - t0
    expect("a mirror that never answers does not hold the answer", got == (204, None) and took < 1.0, f"{got} {took:.2f} s")
    env.post_gate.set(); await settle()

def mirror_failure(label, error=None, status_error=None):
    @sc("mirror, " + label, post_error=error, post_status_error=status_error)
    async def failing(env):
        got = await ask(env)
        expect_answer(f"{label}: the person is answered 204 all the same", got, 204, None)
        await settle()
        expect(f"{label}: the model is published to the page as a fallback", env.published == [("conv_1", {"type": "session.model", "conversation_id": "conv_1", "model": ROW["id"]})], str(env.published))
        expect(f"{label}: and the failure is logged", any("Could not persist confirmed Antigravity model for conv_1" in line for line in records), str(records))
mirror_failure("a connection error", error=HTTPErrorClass("connection lost"))
mirror_failure("a refusing server", status_error=HTTPErrorClass("500"))
mirror_failure("a credential error", error=AuthErrorClass("no credential"))
mirror_failure("any other error", error=RuntimeError("tunnel closed"))

@sc(inject_sleep=1.2)
async def the_thread_does_not_return(env):
    ns.update(_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S=0.3, _ANTIGRAVITY_MODEL_CHANGE_GRACE_S=0.2)
    t0 = time.monotonic(); got = await ask(env); took = time.monotonic() - t0
    expect_answer("a call that does not stop by the deadline: the person is answered after the grace, 503 with the time as the reason", got, 503, words=["antigravity_native_model_timeout", "may still be applied", "check the model shown in the terminal"])
    expect("... at the deadline and the grace, not when the thread ends", 0.4 < took < 1.0, f"{took:.2f} s")
    expect("... and the server is not told a model while it is not confirmed", env.posts == [] and not ns["_background_tasks"])
    expect("the marker stays while the thread runs", ns["_antigravity_model_changes"] == {"conv_1"}, str(ns["_antigravity_model_changes"]))
    again = await ask(env)
    expect_answer("... so a second request is refused, and nothing is typed from it", again, 409, {"error": "antigravity_native_model_change_in_progress", "detail": "Another model change of this conversation is still running in its terminal; wait until it is over."})
    expect("... the terminal got one call only", len(env.calls) == 1, str(len(env.calls)))
    await asyncio.sleep(1.0)
    expect("the marker goes when the thread is over", not ns["_antigravity_model_changes"], str(ns["_antigravity_model_changes"]))
    await settle()
    expect("... and as the thread ended WITH agy's confirmation after the person had been answered, the server is told the model all the same (once)", env.posts == [(EVENTS, MIRROR)], str(env.posts))
    env.inject_sleep = 0.0
    expect_answer("... and then a request goes through", await ask(env), 204, None)
    await settle()
    expect("... and tells the server again", env.posts == [(EVENTS, MIRROR)] * 2, str(env.posts))

@sc(inject_sleep=1.2, inject_error=why("not_confirmed", 503, "antigravity_native_model_unconfirmed"))
async def a_late_failure_is_not_told(env):
    ns.update(_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S=0.3, _ANTIGRAVITY_MODEL_CHANGE_GRACE_S=0.2)
    problems_loop = []
    asyncio.get_running_loop().set_exception_handler(lambda loop, context: problems_loop.append(context.get("message")))
    got = await ask(env)
    expect_answer("a call that does not stop by the deadline: the person is answered 503", got, 503, words=["antigravity_native_model_timeout"])
    await asyncio.sleep(1.2)
    await settle()
    expect("... and when the thread ends WITHOUT agy's confirmation, the server is not told a model", env.posts == [] and env.published == [] and not ns["_background_tasks"], f"{env.posts} {env.published}")
    expect("... the marker is gone and nothing is left unread", not ns["_antigravity_model_changes"] and not problems_loop, f"{ns['_antigravity_model_changes']} {problems_loop}")

@sc()
async def two_requests_at_once(env):
    env.inject_gate = threading.Event()
    asyncio.get_running_loop().call_later(0.3, env.inject_gate.set)
    first, second = await asyncio.gather(ask(env), ask(env))
    answers = sorted([first, second], key=lambda got: got[0])
    expect("two requests for one conversation at once: one switches, the other is refused", [a[0] for a in answers] == [204, 409] and answers[1][1]["error"] == "antigravity_native_model_change_in_progress", str(answers))
    expect("... and the terminal got one call", len(env.calls) == 1, str(len(env.calls)))
    await settle()

@sc()
async def another_conversation_is_not_held_up(env):
    env.inject_gate = threading.Event()
    asyncio.get_running_loop().call_later(0.3, env.inject_gate.set)
    first, second = await asyncio.gather(ask(env, conv="conv_1"), ask(env, conv="conv_2"))
    expect("two conversations at once: both switch", first[0] == 204 and second[0] == 204, f"{first} {second}")
    await settle()

@sc(inject_error=RuntimeError("late failure of a thread that nobody waits for any more"))
async def a_request_that_is_given_up(env):
    problems_loop = []
    asyncio.get_running_loop().set_exception_handler(lambda loop, context: problems_loop.append(context.get("message")))
    env.inject_gate = threading.Event()
    task = asyncio.ensure_future(handler("conv_1", ROW["id"]))
    for _ in range(200):
        if env.inject_started.is_set():
            break
        await asyncio.sleep(0.01)
    task.cancel()
    try:
        await task
        cancelled = False
    except asyncio.CancelledError:
        cancelled = True
    expect("a request that is cancelled while its thread types", cancelled)
    expect("... keeps the marker: another request is refused", ns["_antigravity_model_changes"] == {"conv_1"} and (await ask(env))[0] == 409, str(ns["_antigravity_model_changes"]))
    env.inject_gate.set()
    await asyncio.sleep(0.2)
    expect("... until the thread is over", not ns["_antigravity_model_changes"], str(ns["_antigravity_model_changes"]))
    del task; gc.collect(); await asyncio.sleep(0.05)
    expect("... and its failure, which nobody waits for, is not left unread", not problems_loop, str(problems_loop))

@sc()
async def a_cancelled_request_whose_switch_works(env):
    env.inject_gate = threading.Event()
    task = asyncio.ensure_future(handler("conv_1", ROW["id"]))
    for _ in range(200):
        if env.inject_started.is_set():
            break
        await asyncio.sleep(0.01)
    task.cancel()
    try:
        await task
    except asyncio.CancelledError:
        pass
    expect("a request that is cancelled while its thread types: the server has not been told anything yet", env.posts == [] and ns["_antigravity_model_changes"] == {"conv_1"}, f"{env.posts}")
    env.inject_gate.set()
    for _ in range(200):
        if not ns["_antigravity_model_changes"]:
            break
        await asyncio.sleep(0.01)
    await settle()
    expect("... the thread ends WITH agy's confirmation: the server is told the model, once", env.posts == [(EVENTS, MIRROR)], str(env.posts))
    expect("... and nothing is left behind", not ns["_antigravity_model_changes"] and not ns["_background_tasks"])

@sc()
async def a_cancellation_that_comes_after_the_thread_was_over(env):
    real = ns["asyncio"]
    class CancelledAfterwards:
        """asyncio, but the wait for the thread ends in a cancellation AFTER the thread has finished (its callbacks have run)."""
        def __getattr__(self, name):
            return getattr(real, name)
        async def wait(self, fs, timeout=None):
            await real.wait(fs)
            await real.sleep(0)
            raise real.CancelledError()
    ns["asyncio"] = CancelledAfterwards()
    try:
        try:
            await handler("conv_1", ROW["id"])
            cancelled = False
        except real.CancelledError:
            cancelled = True
    finally:
        ns["asyncio"] = real
    await settle()
    expect("a request that is cancelled just after its thread finished with agy's confirmation", cancelled)
    expect("... still tells the server the model, once", env.posts == [(EVENTS, MIRROR)], str(env.posts))
    expect("... and leaves no marker", not ns["_antigravity_model_changes"])

@sc()
async def the_marker_goes_after_a_refusal(env):
    env.inject_error = why("busy", 409, "session_busy")
    expect("a refusal of the terminal answers", (await ask(env))[0] == 409)
    expect("... and releases the conversation", not ns["_antigravity_model_changes"])
    env.inject_error = None
    expect_answer("... so the next request goes through", await ask(env), 204, None)
    await settle()

ERRORS = (
    ("busy: 409 session_busy", why("busy", 409, "session_busy"), 409, {"error": "session_busy", "detail": "the words for the person"}),
    ("a message came in after the command was typed: 409 with the code of a pending message", why("message_pending", 409, "antigravity_native_message_pending"), 409,
     {"error": "antigravity_native_message_pending", "detail": "the words for the person"}),
    ("the box changed when agy was made to read its list again: 503 with its own code", why("input_changed", 503, "antigravity_native_input_changed"), 503,
     {"error": "antigravity_native_input_changed", "detail": "the words for the person"}),
    ("text in the input box: 409, waits for the person", why("input_not_empty", 409, "antigravity_native_input_not_empty", True), 409,
     {"error": "antigravity_native_input_not_empty", "detail": "the words for the person", "waiting_on_person": True}),
    ("the list did not show: 503 with its own code", why("picker_not_shown", 503, "antigravity_native_picker_not_shown"), 503, {"error": "antigravity_native_picker_not_shown", "detail": "the words for the person"}),
    ("not confirmed", why("not_confirmed", 503, "antigravity_native_model_unconfirmed"), 503, {"error": "antigravity_native_model_unconfirmed", "detail": "the words for the person"}),
    ("another model applied", why("wrong_model", 503, "antigravity_native_wrong_model"), 503, {"error": "antigravity_native_wrong_model", "detail": "the words for the person"}),
    ("out of time", why("timeout", 503, "antigravity_native_model_timeout"), 503, {"error": "antigravity_native_model_timeout", "detail": "the words for the person"}),
    ("agy is still starting: 503 with its own code", why("starting", 503, "antigravity_native_not_ready"), 503, {"error": "antigravity_native_not_ready", "detail": "the words for the person"}),
    ("the terminal exited", why("terminal_exited", 503, "antigravity_native_terminal_exited"), 503, {"error": "antigravity_native_terminal_exited", "detail": "the words for the person"}),
    ("a plain RuntimeError keeps the generic answer and hides the raw text", RuntimeError(RAW), 503, GENERIC),
    ("a ValueError keeps the generic answer", ValueError("model id"), 503, GENERIC),
    ("an OSError keeps the generic answer", OSError(RAW), 503, GENERIC),
    ("an httpx error keeps the generic answer", HTTPErrorClass("x"), 503, GENERIC),
)
for label, error, want_status, want_body in ERRORS:
    @sc("error, " + label, inject_error=error)
    async def refused(env, label=label, want_status=want_status, want_body=want_body):
        got = await ask(env)
        expect_answer(label, got, want_status, want_body)
        expect(f"{label}: nothing is told to the server", env.posts == [] and not ns["_background_tasks"])

# an attribute that is not what inject_model_command sets is not trusted: the generic answer, never a status or code taken from it
for label, info in (("a status that is not 409 or 503", {"reason": "x", "status": 200, "code": "c", "person": False}),
                    ("a status that is a string", {"reason": "x", "status": "409", "code": "c", "person": False}),
                    ("a code that is missing", {"reason": "x", "status": 503, "person": False}),
                    ("a code that is not a string", {"reason": "x", "status": 503, "code": 5, "person": False}),
                    ("an attribute that is not a dict", "oops")):
    error = RuntimeError(RAW); error.agy_model_switch = info
    @sc("untrusted, " + label, inject_error=error)
    async def untrusted(env, label=label):
        expect_answer(label + ": generic answer", await ask(env), 503, GENERIC)

@sc(inject_error=why("x", 503, "c", "yes"))
async def person_must_be_true(env):
    expect_answer("person must be True itself to mark a refusal as waiting", await ask(env), 503, {"error": "c", "detail": "the words for the person"})

@sc(inject_error=why("busy", 409, "session_busy"))
async def a_refusal_is_logged(env):
    await ask(env)
    expect("a refusal is logged with its reason", any("busy" in line and "the words for the person" in line for line in records), str(records))

@sc()
async def checks_before_the_terminal(env):
    expect_answer("no model: 400", await ask(env, model=""), 400, {"error": "invalid_input", "detail": "Choose an Antigravity model explicitly."})
    env.turns = ("conv_1",); env.install()
    expect_answer("a running turn: 409", await ask(env), 409, {"error": "session_busy", "detail": "Wait until Antigravity is idle."})
    expect("... and the terminal was not touched", env.calls == [], str(env.calls))
    env.turns = (); env.install()
    expect_answer("a model that is not in the catalog: 400", await ask(env, model="nope"), 400, {"error": "invalid_input", "detail": "Model is not in Antigravity's catalog."})
    expect("... and the terminal was not touched, and the list was not asked for (it was fresh)", env.calls == [] and env.list_calls == [], f"{env.calls} {env.list_calls}")

# F1. The reader of a conversation that was woken replays its whole history when it binds, about half a second after the command is typed, and
# publishes a running and an idle edge for every turn it ever had, which fill the runner's table of the terminal's status. A replayed edge
# looks like a live one. The handler used to read that table as "a turn is running" and refused the first pick of a woken conversation that
# had history (1 of 12 passed on a real agy); it must not read it at all, and the terminal's own screen says whether agy works.
@sc(pane="running")
async def a_replayed_running_edge_is_not_a_turn(env):
    expect_answer("the status table says 'running' (a replayed edge) and the runner drives no turn: the switch goes on, 204", await ask(env), 204, None)
    expect("... the terminal was asked, and was free for the thread's own looks as well", len(env.calls) == 1, str(env.calls))
    await settle()

@sc(pane="waiting")
async def a_replayed_waiting_edge_is_not_a_turn(env):
    expect_answer("the status table says 'waiting': the same", await ask(env), 204, None)
    await settle()

@sc()
async def a_replay_that_flips_the_status_while_the_thread_types(env):
    looks = []
    def inner(bridge_dir, **kwargs):
        ask_again = kwargs["idle_check"]
        table = ns["_native_pane_status"]
        for status in ("running", "idle", "running", "waiting", "idle", "running", "idle", None):    # the replay of four turns, edge by edge, with a look at each
            if status is None:
                table.pop("conv_1", None)
            else:
                table["conv_1"] = status
            looks.append((status, ask_again()))
    env.inject_inner = inner
    expect_answer("a replay that flips the status running, idle, waiting while the thread asks again: 204, never refused", await ask(env), 204, None)
    expect("... every look of the thread found the terminal free", looks and all(answer is None for _, answer in looks) and len(looks) == 8, str(looks))
    await settle()

@sc(turns=("conv_1",), pane="idle")
async def a_turn_of_the_runner_is_still_busy_whatever_the_status_says(env):
    expect_answer("a turn that the runner drives is refused as busy also when the status table says idle", await ask(env), 409, {"error": "session_busy", "detail": "Wait until Antigravity is idle."})
    untouched("a turn of the runner", env)

@sc(pane="running", buffers={"conv_1": [{"type": "message"}]})
async def a_message_is_still_pending_whatever_the_status_says(env):
    expect_answer("a message that waits is refused with its own code also when the status table says running", await ask(env), 409, **PENDING)
    untouched("a queued message, status running", env)

# Omnigent delivers a message into the same input box (it clears the box, pastes, presses Enter), so a command must not be typed while
# a message is being delivered or waits for agy to turn idle (MS-B). What the runner can see of that: the message that waits in its
# queue, and a message that has taken a place in the ingest line and is not served yet.
PENDING = dict(words=["antigravity_native_message_pending", "being delivered", "waiting for it to turn idle", "nothing was typed"], notwords=["session_busy"])
def untouched(label, env):
    expect(f"{label}: nothing reached the terminal, the catalog, the labels or the server, and no marker is left",
           env.calls == [] and env.list_calls == [] and env.get_calls == [] and env.posts == [] and not ns["_antigravity_model_changes"],
           f"{env.calls} {env.list_calls} {env.get_calls} {env.posts}")

@sc(buffers={"conv_1": [{"type": "message", "role": "user"}]})
async def a_message_waits_for_agy_to_turn_idle(env):
    expect_answer("a message waits in the runner's queue: 409 with its own code, and nothing was typed", await ask(env), 409, **PENDING)
    untouched("a queued message", env)

@sc(next_seq={"conv_1": 4}, now_serving={"conv_1": 3})
async def a_message_is_being_taken_in(env):
    expect_answer("a message holds a place in the ingest line and is not served yet: 409 with the same code", await ask(env), 409, **PENDING)
    untouched("a message that is being taken in", env)

@sc(next_seq={"conv_1": 1}, now_serving={})
async def a_first_message_is_being_taken_in(env):
    expect_answer("the first message of a session (nothing served yet): the same", await ask(env), 409, **PENDING)

@sc(next_seq={"conv_1": 4}, now_serving={"conv_1": 4}, buffers={"conv_1": []})
async def nothing_waits(env):
    expect_answer("no message waits (an empty queue, every place served): the switch goes on", await ask(env), 204, None)
    await settle()

@sc(next_seq={"conv_2": 4}, now_serving={"conv_2": 3}, buffers={"conv_2": [{"type": "message"}]})
async def a_message_of_another_conversation(env):
    expect_answer("a message that waits for ANOTHER conversation does not matter", await ask(env), 204, None)
    await settle()

@sc(labels_sleep=0.3)
async def a_message_comes_in_while_the_labels_are_waited_for(env):
    asyncio.get_running_loop().call_later(0.1, lambda: env.buffers.setdefault("conv_1", []).append({"type": "message"}))
    expect_answer("a message that is queued while the labels are waited for: looked at again before the thread starts, refused", await ask(env), 409, **PENDING)
    expect("... the terminal was not touched and no marker is left", env.calls == [] and not ns["_antigravity_model_changes"], f"{env.calls}")

@sc(cached=None, list_sleep=0.3)
async def a_message_is_taken_in_while_the_list_is_waited_for(env):
    asyncio.get_running_loop().call_later(0.1, lambda: env.next_seq.__setitem__("conv_1", 1))
    expect_answer("a message that takes its place in the ingest line while `agy models` is waited for: refused before the thread starts", await ask(env), 409, **PENDING)
    expect("... the terminal was not touched and no marker is left", env.calls == [] and not ns["_antigravity_model_changes"], f"{env.calls}")

@sc(labels_sleep=0.3)
async def a_turn_starts_while_the_labels_are_waited_for(env):
    asyncio.get_running_loop().call_later(0.1, lambda: ns["_active_turns"].__setitem__("conv_1", 1))
    expect_answer("a turn that starts while the labels are waited for: refused as busy before the thread starts", await ask(env), 409, {"error": "session_busy", "detail": "Wait until Antigravity is idle."})
    expect("... the terminal was not touched and no marker is left", env.calls == [] and not ns["_antigravity_model_changes"], f"{env.calls}")

@sc(buffers={"conv_1": [{"type": "message"}]})
async def a_pending_message_is_checked_after_the_model(env):
    expect_answer("an empty model is still a 400 first (the person gets the more useful answer)", await ask(env, model=""), 400, {"error": "invalid_input", "detail": "Choose an Antigravity model explicitly."})


# ---- F2: a model change that comes in while the agent of the session is being synced ---------------------------------------------------------------
# The first message of a conversation makes the runner drop what it knows of the session's agent and read the spec again; until it has, the runner
# cannot name the session's harness, and a model change that came in that moment fell through the release's dispatch to a bodyless 204 (the server takes
# any 2xx for "applied") with the terminal never asked: a real agy answered 200 in 0.16 s with the footer unchanged, three times in three. The function
# that is tested here (a closure of build_native_controls) is what the dispatch asks first when it finds no harness.
async def wait_for_harness(env, conv="conv_1"):
    t0 = time.monotonic()
    harness, refusal = await harness_for(conv)
    return harness, (parse(refusal) if refusal is not None else None), time.monotonic() - t0
def appears_after(env, seconds, what="antigravity-native"):
    def show():
        env.harness, env.harness_visible = what, True
    asyncio.get_running_loop().call_later(seconds, show)
NOT_READY = dict(words=["session_not_ready", "still being set up", "nothing was applied", "Try again"], notwords=["Request failed on the runner", "session_busy"])

@sc()
async def the_harness_is_known(env):
    env.turns = ("conv_1",); env.install()
    harness, refusal, took = await wait_for_harness(env)
    expect("F2: a harness that is known is returned at once, also with a turn in flight (the handler then says busy)", harness == "antigravity-native" and refusal is None and took < 0.04, f"{harness} {refusal} {took:.3f} s")

@sc(harness_visible=False)
async def no_harness_and_nothing_in_flight(env):
    harness, refusal, took = await wait_for_harness(env)
    expect("F2: no harness and nothing in flight (no turn, no queued message, no place in the ingest line): (None, None) at once -- the release's own answer, no wait", harness is None and refusal is None and took < 0.04, f"{harness} {refusal} {took:.3f} s")
    env.next_seq["conv_1"] = 3; env.now_serving["conv_1"] = 3; env.buffers["conv_1"] = []
    harness, refusal, took = await wait_for_harness(env)
    expect("... also with every place served and an empty queue", harness is None and refusal is None and took < 0.04, f"{harness} {refusal} {took:.3f} s")
    env.turns = ("conv_2",); env.install(); env.buffers["conv_2"] = [{"type": "message"}]; env.next_seq["conv_2"] = 5
    harness, refusal, took = await wait_for_harness(env)
    expect("... and whatever is in flight in ANOTHER conversation", harness is None and refusal is None and took < 0.04, f"{harness} {refusal} {took:.3f} s")

for label, args in (("a turn that the runner has taken in (the first message's slot)", dict(turns=("conv_1",))),
                    ("a message in the queue", dict(buffers={"conv_1": [{"type": "message"}]})),
                    ("a message that holds a place in the ingest line", dict(next_seq={"conv_1": 1}, now_serving={}))):
    @sc("F2, in flight: " + label, harness_visible=False, **args)
    async def waits_for_the_harness(env, label=label):
        appears_after(env, 0.3)
        harness, refusal, took = await wait_for_harness(env)
        expect(f"F2: {label}: the harness is waited for and returned when it appears (after about 0.3 s, within a poll), no refusal", harness == "antigravity-native" and refusal is None and 0.25 < took < 0.55, f"{harness} {refusal} {took:.3f} s")

@sc(harness_visible=False, turns=("conv_1",))
async def the_harness_appears_at_once(env):
    appears_after(env, 0.01)
    harness, refusal, took = await wait_for_harness(env)
    expect("F2: a harness that appears within a poll is returned after one poll (0.05 s), not after the wait", harness == "antigravity-native" and refusal is None and took < 0.2, f"{harness} {refusal} {took:.3f} s")

@sc(harness_visible=False, turns=("conv_1",))
async def another_harness_is_returned_as_it_is(env):
    appears_after(env, 0.1, what="claude-native")
    harness, refusal, took = await wait_for_harness(env)
    expect("F2: the harness that appears is returned whatever it is (the dispatch then goes to its own handler)", harness == "claude-native" and refusal is None, f"{harness} {refusal}")

@sc(harness_visible=False, turns=("conv_1",))
async def the_harness_never_appears(env):
    ns.update(_ANTIGRAVITY_HARNESS_WAIT_S=0.4)
    harness, refusal, took = await wait_for_harness(env)
    expect("F2: a harness that stays unknown while a turn is in flight: no harness, and a refusal after the wait (0.4 s here)", harness is None and refusal is not None and 0.35 < took < 0.9, f"{harness} {refusal} {took:.3f} s")
    expect_answer("... 503, the code session_not_ready and words that say nothing was applied and to try again (the server rolls back and tells the page); never a 2xx", refusal, 503, **NOT_READY)
    expect("... and it is logged", any("still unknown" in line and "conv_1" in line for line in records), str(records))
    expect("... the terminal, the catalog, the labels and the server were not touched", env.calls == [] and env.list_calls == [] and env.get_calls == [] and env.posts == [], f"{env.calls} {env.list_calls} {env.get_calls} {env.posts}")

@sc(harness_visible=False, turns=("conv_1",))
async def the_turn_ends_and_the_harness_stays_unknown(env):
    ns.update(_ANTIGRAVITY_HARNESS_WAIT_S=0.4)
    asyncio.get_running_loop().call_later(0.1, lambda: ns["_active_turns"].pop("conv_1", None))
    harness, refusal, took = await wait_for_harness(env)
    expect("F2: the turn that was in flight ends and the harness is still unknown: still a refusal after the wait, never 'nothing to ask'", harness is None and refusal is not None and 0.35 < took < 0.9, f"{harness} {refusal} {took:.3f} s")
    expect_answer("... 503, session_not_ready", refusal, 503, **NOT_READY)

@sc(harness_visible=False, next_seq={"conv_1": 1}, now_serving={})
async def the_wait_is_for_the_harness_only(env):
    ns.update(_ANTIGRAVITY_HARNESS_WAIT_S=0.3)
    asyncio.get_running_loop().call_later(0.1, lambda: env.now_serving.__setitem__("conv_1", 1))    # the message is served, and the harness is not there
    harness, refusal, took = await wait_for_harness(env)
    expect("F2: a message that is served while the harness is waited for does not end the wait early", harness is None and refusal is not None and took > 0.25, f"{harness} {refusal} {took:.3f} s")

# the deadline: the wait for the harness is part of the 13 s, not in front of it
@sc()
async def started_is_when_the_runner_took_the_request_in(env):
    began = time.monotonic() - 2.0
    t0 = time.monotonic(); got = parse(await handler("conv_1", ROW["id"], started=began)); t1 = time.monotonic()
    expect_answer("F2: a request that waited 2 s for the harness is handled like any other", got, 204, None)
    deadline = env.calls[0][1]["deadline"]
    expect("... and its ONE deadline counts from when the runner took it in (13 s after `started`), not from when the handler began", began + 13.0 - 0.001 <= deadline <= began + 13.0 + 0.001, f"{deadline - began:.3f} s after started")
    await settle()

@sc()
async def started_in_the_future_is_clamped(env):
    t0 = time.monotonic(); got = parse(await handler("conv_1", ROW["id"], started=time.monotonic() + 100.0)); t1 = time.monotonic()
    expect_answer("F2: a `started` that lies ahead (a caller that is wrong) is answered like any other", got, 204, None)
    deadline = env.calls[0][1]["deadline"]
    expect("... and never lengthens the deadline: at most 13 s from the handler's own start", deadline <= t1 + 13.0, f"{deadline - t0:.3f} s after the start")
    await settle()

@sc()
async def started_that_is_none_is_the_old_call(env):
    t0 = time.monotonic(); got = parse(await handler("conv_1", ROW["id"], None)); t1 = time.monotonic()
    expect_answer("F2: without `started` (the handler called as before) the deadline is 13 s from the start of the handler", got, 204, None)
    expect("...", t0 + 13.0 <= env.calls[0][1]["deadline"] <= t1 + 13.0, str(env.calls[0][1]["deadline"] - t0))
    await settle()

# ---- F2, the dispatch in app.py (the `model_change` branch, cut out of the patched app.py) with the function and the handler above ---------------------
# What the branch does with a model change: look up the harness; when there is none, ask the function above (which waits while something is in
# flight), refuse with its 503 if it says so, and otherwise go on with the harness it found; hand an Antigravity session's change to the handler together
# with the time the runner took the request in; answer 204 for a session that has no harness and nothing in flight, as the release does.
async def dispatch(conv="conv_1", model=ROW["id"]):
    return parse(await DISPATCH(conv, {"type": "model_change", "model": model}, "model_change"))
def install_dispatch(env, **overrides):
    """The names the branch uses: the function and the handler under test, the release's other handlers (stand-ins that say who was called)."""
    del HANDLED[:]
    DISPATCH_NS.update(_session_harness_name=ns["_session_harness_name"], _antigravity_harness_for_model_change=ns["_antigravity_harness_for_model_change"])
    async def antigravity(conv, model, started=None):
        HANDLED.append(("antigravity-native", conv, model, started))
        return await handler(conv, model, started=started) if overrides.get("real_handler") else JSONResponse(status_code=200, content={"handled_by": "antigravity-native"})
    DISPATCH_NS["_handle_antigravity_native_model_change"] = antigravity

@sc(harness="antigravity-native")
async def dispatch_known_harness(env):
    install_dispatch(env)
    t0 = time.monotonic(); got = await dispatch(); took = time.monotonic() - t0
    expect_answer("F2 dispatch: a known harness goes straight to the handler of Antigravity", got, 200, {"handled_by": "antigravity-native"})
    expect("... with the model and the time the runner took the request in (`started`, which is now)", len(HANDLED) == 1 and HANDLED[0][:3] == ("antigravity-native", "conv_1", ROW["id"]) and t0 - 0.01 <= HANDLED[0][3] <= time.monotonic(), str(HANDLED))
    expect("... without a wait", took < 0.04, f"{took:.3f} s")

@sc(harness_visible=False, turns=("conv_1",))
async def dispatch_waits_then_hands_over(env):
    install_dispatch(env); appears_after(env, 0.3)
    t0 = time.monotonic(); got = await dispatch(); took = time.monotonic() - t0
    expect_answer("F2 dispatch: the harness is unknown while the first message is in flight, and appears after 0.3 s: the handler of Antigravity is asked", got, 200, {"handled_by": "antigravity-native"})
    expect("... after the wait, with `started` at the beginning of the wait (so the handler's 13 s include it)", len(HANDLED) == 1 and 0.25 < took < 0.6 and abs(HANDLED[0][3] - t0) < 0.05, f"{took:.3f} s {HANDLED}")

@sc(harness_visible=False, turns=("conv_1",))
async def dispatch_refuses_when_the_harness_stays_unknown(env):
    install_dispatch(env); ns.update(_ANTIGRAVITY_HARNESS_WAIT_S=0.4)
    t0 = time.monotonic(); got = await dispatch(); took = time.monotonic() - t0
    expect_answer("F2 dispatch: the harness stays unknown while a turn is in flight: 503 session_not_ready, never a 2xx and never the bodyless 204 of the release", got, 503, **NOT_READY)
    expect("... after the wait, and no handler was called", 0.35 < took < 0.9 and HANDLED == [], f"{took:.3f} s {HANDLED}")

@sc(harness_visible=False)
async def dispatch_nothing_in_flight_is_the_releases_answer(env):
    install_dispatch(env)
    t0 = time.monotonic(); got = await dispatch(); took = time.monotonic() - t0
    expect("F2 dispatch: no harness and nothing in flight: the release's own answer, 204 with no body, no wait, no handler (the launch reads the model from the row)", got == (204, None) and took < 0.04 and HANDLED == [], f"{got} {took:.3f} s {HANDLED}")

@sc(harness_visible=False, next_seq={"conv_1": 1}, now_serving={})
async def dispatch_a_message_in_the_ingest_line(env):
    install_dispatch(env); appears_after(env, 0.2, what="claude-native")
    got = await dispatch()
    expect("F2 dispatch: the harness that appears is another native one of the release: its own handler is called (a stand-in here), and the handler of Antigravity is not",
           got == (200, {"handled_by": "claude-native"}) and [h[0] for h in HANDLED] == ["claude-native"], f"{got} {HANDLED}")

@sc(harness="omnigent")
async def dispatch_a_harness_without_a_terminal(env):
    install_dispatch(env)
    got = await dispatch()
    expect("F2 dispatch: a session whose harness has no terminal is answered 204, as the release does (the harness is known: no wait)", got == (204, None) and HANDLED == [], f"{got} {HANDLED}")

@sc(harness_visible=False, turns=("conv_1",))
async def dispatch_whole_chain_busy_after_the_wait(env):
    # the real handler behind the dispatch: the harness appears, the runner is still driving the first message's turn: 409 session_busy, nothing typed
    install_dispatch(env, real_handler=True); appears_after(env, 0.2)
    got = await dispatch()
    expect_answer("F2 dispatch, with the real handler: the harness appears while the first message's turn is still driven: refused as busy, 409", got, 409, {"error": "session_busy", "detail": "Wait until Antigravity is idle."})
    expect("... and the terminal was not touched", env.calls == [], str(env.calls))

@sc(harness_visible=False, buffers={"conv_1": [{"type": "message"}]})
async def dispatch_whole_chain_message_pending_after_the_wait(env):
    install_dispatch(env, real_handler=True); appears_after(env, 0.2)
    got = await dispatch()
    expect_answer("F2 dispatch, with the real handler: the harness appears while the first message waits: refused, 409 with the code of a pending message", got, 409, **PENDING)
    expect("... and the terminal was not touched", env.calls == [], str(env.calls))

@sc(harness_visible=False, turns=("conv_1",))
async def dispatch_whole_chain_types_when_the_turn_is_over(env):
    # The first message's turn is over (0.05 s) before the harness is known (0.1 s): the handler finds the runner free and types. A turn that is
    # still in flight when the harness appears is refused (the test above); the handler does not wait for a turn to end.
    install_dispatch(env, real_handler=True)
    appears_after(env, 0.1)
    asyncio.get_running_loop().call_later(0.05, lambda: ns["_active_turns"].pop("conv_1", None))    # the turn is over before the harness is known
    got = await dispatch()
    expect_answer("F2 dispatch, with the real handler: the turn is over by the time the harness is known: the model is typed, 204", got, 204, None)
    expect("... once, with a deadline that counts from the start of the wait", len(env.calls) == 1 and env.calls[0][1]["deadline"] <= time.monotonic() + 13.0, str(env.calls))
    await settle()

# ---- the handler and the real inject_model_command together, on the real clock, each with a fake terminal of its own
async def whole_chain():
    asyncio.get_running_loop().set_default_executor(concurrent.futures.ThreadPoolExecutor(max_workers=32))   # one thread per terminal, whatever the machine's core count
    bridge_ns = BRIDGE_NS
    clock = agyfake.RealClock()
    agys = {"b_ok": agyfake.FakeAgy(clock), "b_hung": agyfake.FakeAgy(clock, tmux_time=99.0), "b_noanswer": agyfake.FakeAgy(clock, answer_delay=1e9),
            "b_nolist": agyfake.FakeAgy(clock, menu_delay=1e9), "b_slowtmux": agyfake.FakeAgy(clock, tmux_time=lambda agy, args: 99.0 if args[0] == "capture-pane" and agy.typed_at is not None else 0.0),
            # a terminal that has just started: a blank pane for 0.8 s; a box that has no idle footer for 0.8 s; a box that never gets one
            "b_blank": agyfake.FakeAgy(clock, boot_delay=0.8), "b_wake": agyfake.FakeAgy(clock, footer_delay=0.8), "b_starting": agyfake.FakeAgy(clock, footer_delay=1e9),
            # a message takes its place in the runner's ingest line right after the command was typed (the list never shows, so the call is still waiting)
            "b_message": agyfake.FakeAgy(clock, menu_delay=1e9, hooks=[agyfake.after_captures(1, lambda agy: env.next_seq.__setitem__("c_message", 1))]),
            # F1: the reader of a woken conversation replays its history: the status table flips running, idle, waiting while the command is typed and the
            # list is looked at (b_replay: and it said 'running' before the request, too); the terminal itself is idle and the runner drives nothing
            "b_replay": agyfake.FakeAgy(clock, hooks=[lambda agy, args: replay("c_replay")]),
            # ... the same replay, and a real message that is being delivered right after the command was typed: still refused, and Enter is not pressed
            "b_replay_message": agyfake.FakeAgy(clock, menu_delay=1e9, hooks=[lambda agy, args: replay("c_replay_message"),
                                                                            agyfake.after_captures(1, lambda agy: env.next_seq.__setitem__("c_replay_message", 1))]),
            # ... a turn that the runner starts to drive right after the command was typed
            "b_replay_turn": agyfake.FakeAgy(clock, menu_delay=1e9, hooks=[lambda agy, args: replay("c_replay_turn"),
                                                                         agyfake.after_captures(1, lambda agy: ns["_active_turns"].__setitem__("c_replay_turn", 1))]),
            # ... a turn that is real and that only agy's screen shows (a turn that was started in the terminal itself, or one that Omnigent's delivery began
            # and the runner no longer drives): the status table says idle, nothing is in the runner's tables: the function reads the working marker and refuses
            "b_working": agyfake.FakeAgy(clock, busy=True)}
    saved = {name: bridge_ns[name] for name in agyfake.SEAMS if name in bridge_ns}
    agyfake.install_many(bridge_ns, agys, clock)
    flips = {}
    def replay(conv):
        """The reader's replay of a history, one edge for every look at the terminal: running, idle, running, waiting, idle, ..."""
        flips[conv] = flips.get(conv, 0) + 1
        ns["_native_pane_status"][conv] = ("running", "idle", "running", "waiting", "idle")[flips[conv] % 5]
    try:
        env = Env(bridges={f"c_{name[2:]}": name for name in agys}, inject_inner=bridge_ns["inject_model_command"])
        env.install()
        ns["_native_pane_status"].update({"c_replay": "running", "c_working": "idle"})
        ns.update(_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S=7.0)
        started = time.monotonic()
        async def one(name):
            got = await ask(env, conv=f"c_{name[2:]}")
            return got, time.monotonic() - started
        results = dict(zip(agys, await asyncio.gather(*[one(name) for name in agys])))
        # the mirror of the one that worked
        await settle()
    finally:
        for name in agyfake.SEAMS:
            if name in saved:
                bridge_ns[name] = saved[name]
            else:
                bridge_ns.pop(name, None)
    answer = lambda name: results[name][0]
    took = lambda name: results[name][1]
    expect("whole chain, a normal switch: 204 at once", answer("b_ok") == (204, None) and took("b_ok") < 2.0, f"{answer('b_ok')} {took('b_ok'):.2f} s")
    expect("... and the server is told (for the four that switched)", sorted(url for url, _ in env.posts) == ["/v1/sessions/c_blank/events", "/v1/sessions/c_ok/events", "/v1/sessions/c_replay/events", "/v1/sessions/c_wake/events"], str(env.posts))
    expect_answer("F1, whole chain, a conversation whose history is replayed (the status table says running before the request and flips running, idle, waiting while the command is typed and the list is looked at): the FIRST pick switches, 204",
                  answer("b_replay"), 204, None)
    expect("... the command was typed once and Enter pressed once, and the box is empty", agys["b_replay"].keys == [agyfake.TYPED, agyfake.ENTER] and agys["b_replay"].box == "" and agys["b_replay"].applied != [], f"keys {agys['b_replay'].keys} box {agys['b_replay'].box!r}")
    expect("... and the table did flip (the replay was there to be mistaken for a turn)", flips.get("c_replay", 0) >= 3, str(flips))
    expect_answer("F1, whole chain, the same replay and a message that is being delivered right after the command was typed: still refused for the message (R3K-3), not for the status",
                  answer("b_replay_message"), 409, words=["antigravity_native_message_pending", "Enter was not pressed", "no command was submitted"], notwords=["session_busy"])
    expect("... Enter was not pressed, and the box is empty", agys["b_replay_message"].keys == [agyfake.TYPED, *agyfake.CLEAR] and agys["b_replay_message"].box == "", f"keys {agys['b_replay_message'].keys}")
    expect_answer("F1, whole chain, the same replay and a turn that the runner starts to drive right after the command was typed: refused as busy, Enter not pressed",
                  answer("b_replay_turn"), 409, words=["session_busy", "no command was submitted"])
    expect("... and the box is empty", agys["b_replay_turn"].keys == [agyfake.TYPED, *agyfake.CLEAR] and agys["b_replay_turn"].box == "", f"keys {agys['b_replay_turn'].keys}")
    expect_answer("F1, whole chain, agy works and only its screen shows it (nothing in the runner's tables, the status table says idle): refused as busy by the function's own look, nothing typed",
                  answer("b_working"), 409, words=["session_busy"], notwords=["Request failed on the runner"])
    expect("... nothing reached the terminal", agys["b_working"].keys == [], f"keys {agys['b_working'].keys}")
    expect_answer("whole chain, a terminal that was asleep (a blank pane for 0.8 s, then the box): waited for, then switched", answer("b_blank"), 204, None)
    expect_answer("whole chain, a box without its idle footer for 0.8 s: waited for, then switched, and not refused as busy", answer("b_wake"), 204, None)
    expect("... after about 0.8 s, not at once and not after seconds", 0.7 < took("b_blank") < 2.5 and 0.7 < took("b_wake") < 2.5, f"{took('b_blank'):.2f} s {took('b_wake'):.2f} s")
    expect_answer("whole chain, a box that never gets its idle footer: 'still starting' with its own code, nothing typed", answer("b_starting"), 503,
                  words=["antigravity_native_not_ready", "still starting", "nothing was typed"], notwords=["Wait until Antigravity is idle", "session_busy"])
    expect("... after the 1.5 s that the 7 s deadline leaves for the wait (7 - 5.5), not at the deadline", 1.3 < took("b_starting") < 2.3, f"{took('b_starting'):.2f} s")
    expect_answer("whole chain, tmux that never answers: the FUNCTION stops by the deadline (7 s here) and says so", answer("b_hung"), 503,
                  words=["antigravity_native_model_timeout", "did not answer in time", "nothing was typed"], notwords=["did not finish the model change"])
    expect("... at the deadline, not at the handler's last resort (one more second) and not at tmux's own 10 s", 6.8 < took("b_hung") < 7.5, f"{took('b_hung'):.2f} s")
    expect_answer("whole chain, agy that never answers: the wait for the answer is cut to what leaves the taking out its time", answer("b_noanswer"), 503,
                  words=["antigravity_native_model_unconfirmed", "did not confirm the switch", "may still apply"])
    expect("... after about 4.5 s (7 s less the 2.5 s kept back)", 4.0 < took("b_noanswer") < 5.5, f"{took('b_noanswer'):.2f} s")
    expect_answer("whole chain, a message that takes its place in the ingest line after the command was typed: the thread asks the runner again, Enter is not pressed, the command is taken out, 409", answer("b_message"), 409,
                  words=["antigravity_native_message_pending", "Enter was not pressed", "no command was submitted"], notwords=["nothing was typed", "session_busy"])
    expect("... at once (not after the wait for the list), and the box is empty", took("b_message") < 2.0 and agys["b_message"].box == "" and agys["b_message"].keys == [agyfake.TYPED, *agyfake.CLEAR],
           f"{took('b_message'):.2f} s, box {agys['b_message'].box!r}, keys {agys['b_message'].keys}")
    expect_answer("whole chain, a list that never shows: the wait for it is cut too", answer("b_nolist"), 503, words=["antigravity_native_picker_not_shown", "did not show the requested model choice", "no command was submitted"])
    expect("... after about 2.5 s (7 - 2.5 - 2)", 2.0 < took("b_nolist") < 3.5, f"{took('b_nolist'):.2f} s")
    expect_answer("whole chain, tmux that hangs once the command is typed: the call ends at the deadline, and says the text could not be taken out", answer("b_slowtmux"), 503,
                  words=["could not be removed from the input box"])
    expect("... at the deadline", 6.8 < took("b_slowtmux") < 7.5, f"{took('b_slowtmux'):.2f} s")
    expect("every request is over, and every conversation is released", not ns["_antigravity_model_changes"], str(ns["_antigravity_model_changes"]))

async def whole_chain_with_a_slow_list():
    env = Env(cached=None, list_sleep=30.0); env.install()
    ns.update(_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S=7.0)
    t0 = time.monotonic(); got = await ask(env); took = time.monotonic() - t0
    expect_answer("whole chain, `agy models` that does not answer: given up with 1 s of the 7 (6 are kept for the switch)", got, 503, words=["antigravity_native_model_list_timeout"])
    expect("... after that 1 s", 0.8 < took < 1.6 and len(env.list_calls) == 1 and 0.8 < env.list_calls[0] <= 1.0, f"{took:.2f} s, {env.list_calls}")

async def whole_chain_with_the_real_constants():
    """The constants as they are shipped (a 13 s deadline, 1 s of grace, 6 s kept for the switch): the worst cases are over by 14 s."""
    bridge_ns = BRIDGE_NS
    clock = agyfake.RealClock()
    hung = agyfake.FakeAgy(clock, tmux_time=99.0)
    saved = {name: bridge_ns[name] for name in agyfake.SEAMS if name in bridge_ns}
    agyfake.install_many(bridge_ns, {"d_slowlist": hung}, clock)
    release = threading.Event()
    env = Env(cached=None, list_sleep=6.5, bridges={"c_stuck": "d_stuck", "c_slowlist": "d_slowlist"})
    real = bridge_ns["inject_model_command"]
    def inner(bridge_dir, **kwargs):
        if bridge_dir.name == "d_stuck":
            release.wait(60.0)       # a call that does not return at all
            return None
        return real(bridge_dir, **kwargs)
    env.inject_inner = inner
    env.install()
    ns.update(DEFAULTS)
    try:
        started = time.monotonic()
        async def one(conv):
            got = await ask(env, conv=conv)
            return got, time.monotonic() - started
        stuck, slowlist = await asyncio.gather(one("c_stuck"), one("c_slowlist"))
    finally:
        release.set()
        for name in agyfake.SEAMS:
            if name in saved:
                bridge_ns[name] = saved[name]
            else:
                bridge_ns.pop(name, None)
    expect_answer("real constants, a call that never returns: the person is answered, 503 with the time as the reason", stuck[0], 503, words=["antigravity_native_model_timeout", "may still be applied"])
    expect("... at the deadline plus the grace: 14 s, and not later", 13.5 < stuck[1] < 14.5, f"{stuck[1]:.2f} s")
    expect_answer("real constants, `agy models` that takes 6.5 s and a terminal that does not answer: stopped by the function at the deadline", slowlist[0], 503, words=["antigravity_native_model_timeout", "did not answer in time"], notwords=["did not finish the model change"])
    expect("... at 13 s, and not later than the deadline plus the grace", 12.5 < slowlist[1] < 14.0, f"{slowlist[1]:.2f} s")
    expect("... after the one run of `agy models` that both used", env.list_calls and all(6.9 < budget <= 7.0 for budget in env.list_calls), str(env.list_calls))

async def whole_chain_with_the_real_constants_and_a_terminal_that_starts():
    """The constants as they are shipped, and a conversation whose terminal has just started (its box has no idle footer yet): waited for
    for the 7.5 s that the 13 s deadline leaves (13 - 5.5), and then answered as 'still starting', long before the 14 s of the worst case.
    One terminal is a wake as the real run saw it: the idle footer comes 0.55 s after the start, and agy's catalog is not loaded until 2 s,
    so the list the command opens reads 'No matches' until agy is made to read it again."""
    bridge_ns = BRIDGE_NS
    clock = agyfake.RealClock()
    saved = {name: bridge_ns[name] for name in agyfake.SEAMS if name in bridge_ns}
    agys_cold = agyfake.FakeAgy(clock, footer_delay=0.55, catalog_delay=2.0, **agyfake.REAL)
    agyfake.install_many(bridge_ns, {"d_wake": agyfake.FakeAgy(clock, footer_delay=2.5), "d_blank": agyfake.FakeAgy(clock, boot_delay=2.5, boot_screen="header"),
                                     "d_starting": agyfake.FakeAgy(clock, footer_delay=1e9),
                                     "d_cold": agys_cold}, clock)
    env = Env(bridges={"c_wake": "d_wake", "c_blank": "d_blank", "c_starting": "d_starting", "c_cold": "d_cold"})     # the list is known: the page's model menu has read it
    env.inject_inner = bridge_ns["inject_model_command"]
    env.install()
    ns.update(DEFAULTS)
    try:
        started = time.monotonic()
        async def one(conv):
            got = await ask(env, conv=conv)
            return got, time.monotonic() - started
        wake, blank, starting, cold = await asyncio.gather(one("c_wake"), one("c_blank"), one("c_starting"), one("c_cold"))
        await settle()
    finally:
        for name in agyfake.SEAMS:
            if name in saved:
                bridge_ns[name] = saved[name]
            else:
                bridge_ns.pop(name, None)
    expect("real constants, a box without its idle footer for 2.5 s: waited for, then switched, 204", wake[0] == (204, None) and 2.3 < wake[1] < 4.0, f"{wake[0]} {wake[1]:.2f} s")
    expect("real constants, a pane that shows only the header for 2.5 s: waited for, then switched, 204", blank[0] == (204, None) and 2.3 < blank[1] < 4.0, f"{blank[0]} {blank[1]:.2f} s")
    expect_answer("real constants, a box that never gets its idle footer: 'still starting', nothing typed", starting[0], 503,
                  words=["antigravity_native_not_ready", "still starting", "nothing was typed"], notwords=["Wait until Antigravity is idle", "session_busy"])
    expect("... after the 7.5 s that the deadline leaves for the wait, and well before the 14 s", 7.0 < starting[1] < 8.5, f"{starting[1]:.2f} s")
    expect("real constants, a wake as the real run saw it (idle footer at 0.55 s, a list that reads 'No matches' until agy is made to read it again): switched, 204, after about 2.5 s",
           cold[0] == (204, None) and 2.0 < cold[1] < 4.5, f"{cold[0]} {cold[1]:.2f} s")
    expect("... by a pair of keystrokes that leaves the box as it was (more than one, since the first came before the catalog), then Enter",
           agys_cold.keys[0] == agyfake.TYPED and agys_cold.keys[-1] == agyfake.ENTER and 2 <= (len(agys_cold.keys) - 2) // 2 <= 3 and
           all(agys_cold.keys[index:index + 2] == [agyfake.BSPACE, ("text", agyfake.MODEL[-1])] for index in range(1, len(agys_cold.keys) - 1, 2)), str(agys_cold.keys))
    expect("... the server was told the three models that were switched, and no other", sorted(url for url, _ in env.posts) == ["/v1/sessions/c_blank/events", "/v1/sessions/c_cold/events", "/v1/sessions/c_wake/events"], str(env.posts))

for name, function in SCENARIOS:
    try:
        function()
    except Exception as exc:
        problems.append(f"{name}: raised {type(exc).__name__}: {exc}")
asyncio.run(guarded("whole chain with a slow list", whole_chain_with_a_slow_list()))
asyncio.run(guarded("whole chain", whole_chain()))
asyncio.run(guarded("whole chain with the real constants", whole_chain_with_the_real_constants()))
asyncio.run(guarded("whole chain with a terminal that starts", whole_chain_with_the_real_constants_and_a_terminal_that_starts()))
ns.update(DEFAULTS)
if problems:
    print("\n".join(problems)); sys.exit(1)
print(f"ok ({checked[0]} answers checked in {len(SCENARIOS)} scenarios and four whole-chain runs on the real clock)")
PYEOF
out="$("$PY" -I -B "$WORK/behave_handler.py" ast "$sp/omnigent/runner/native_controls.py" "$sp/omnigent/$ANT/bridge.py" "$sp/omnigent/runner/app.py" 2>&1)" && ok "the runner's handler (cut out of the patched native_controls.py, stand-ins for what it uses, and together with the real inject_model_command on a fake terminal on the real clock): the one deadline, the shared catalog, a labels lookup that fails or is empty, no change while a message is being delivered, the answer before the server is told (also for a switch that was confirmed late), one change at a time, the reason, status and code of a refusal, the generic answer for everything else: $out" || no "the runner's handler" "$out"
cat > "$WORK/behave_models.py" <<'PYEOF'
"""models.py against a fake `agy models`. Usage: behave_models.py <models.py> <work dir> [module]

What the module must do, besides reading the list: keep ONE catalog for the process for 300 s (the page's model menu and a model switch
share it), run `agy models` once however many callers ask while it runs (single flight), let a caller that is short of time stop waiting
with an error that says so while the run goes on and fills the cache, never cache a failure, and say why it failed (reason, status,
code), because the runner's handler for a model change shows that to the person."""
import os, stat, sys, threading, time, types
path, work = sys.argv[1], sys.argv[2]
count_file, out_file, code_file, delay_file = (os.path.join(work, n) for n in ("count", "out", "code", "delay"))
fake = os.path.join(work, "agy")
with open(fake, "w") as h:
    # a python program and not a shell script: when it is killed after a timeout, no child of it is left behind holding the pipes
    h.write('#!%s\nimport os, sys, time\nopen(%r, "a").write("x\\n")\nif sys.argv[1:] != ["models"]:\n    sys.exit(9)\n'
            'time.sleep(float(open(%r).read() or 0))\nsys.stdout.flush(); sys.stdout.buffer.write(open(%r, "rb").read()); sys.stdout.buffer.flush()\n'
            'sys.exit(int(open(%r).read()))\n' % (sys.executable, count_file, delay_file, out_file, code_file))
os.chmod(fake, os.stat(fake).st_mode | stat.S_IXUSR)
import importlib.util
launch = types.ModuleType("omnigent.harnesses.antigravity_native.launch")
binary = [fake]
def agy_binary_path():
    if isinstance(binary[0], Exception):
        raise binary[0]
    return binary[0]
launch.agy_binary_path = agy_binary_path
if len(sys.argv) > 3:   # the real package: only the one name is replaced
    import omnigent.harnesses.antigravity_native.models as models
    models.agy_binary_path = agy_binary_path
else:
    sys.modules["omnigent.harnesses.antigravity_native.launch"] = launch
    spec = importlib.util.spec_from_file_location("models_under_test", path)
    models = importlib.util.module_from_spec(spec); spec.loader.exec_module(models)
def agy(stdout, code=0, delay=0.0):
    with open(out_file, "wb") as h: h.write(stdout if isinstance(stdout, bytes) else stdout.encode("utf-8"))
    with open(code_file, "w") as h: h.write(str(code))
    with open(delay_file, "w") as h: h.write(str(delay))
def runs():
    return sum(1 for _ in open(count_file)) if os.path.exists(count_file) else 0
problems = []
def check(label, condition, detail=""):
    if not condition: problems.append(f"{label}: {detail}")
SAMPLE = ("gemini-4-hydrogen-high\tGemini 4 Hydrogen (High)\ngemini-4-hydrogen-xhigh\tGemini 4 Hydrogen (XHigh)\n"
          "gemini-4-hydrogen-medium\tGemini 4 Hydrogen (Medium)\ngemini-4-hydrogen-low\tGemini 4 Hydrogen (Low)\n")
IDS = ["gemini-4-hydrogen-high", "gemini-4-hydrogen-xhigh", "gemini-4-hydrogen-medium", "gemini-4-hydrogen-low"]
def settled(limit=15.0):
    """Every run of agy that is in flight is over (a caller that gave up leaves its run going)."""
    end = time.monotonic() + limit
    while models._model_options_flights and time.monotonic() < end:
        time.sleep(0.02)
    check("no run of agy is left over", not models._model_options_flights, str(models._model_options_flights))
def fresh():
    settled()
    models._model_options_cache.clear(); models._model_options_flights.clear()
    if os.path.exists(count_file): os.remove(count_file)
    binary[0] = fake; agy(SAMPLE)
def info(error):
    return getattr(error, "agy_model_switch", None)
def fails(label, stdout, code, words, reason="list_failed", status_code="antigravity_native_model_list_failed"):
    fresh(); agy(stdout, code)
    try:
        models.list_antigravity_cli_model_options(now=1000.0)
    except RuntimeError as exc:
        check(label, words in str(exc), str(exc))
        check(label + ": says why (reason, status, code, and that it does not wait for the person)", info(exc) == {"reason": reason, "status": 503, "code": status_code, "person": False}, str(info(exc)))
    else:
        problems.append(f"{label}: no error")
    check(label + " (not cached)", not models._model_options_cache)
def raises(label, call):
    try:
        call()
    except RuntimeError as exc:
        return exc
    problems.append(f"{label}: no error")
def concurrently(count, call):
    """`count` threads call at the same moment; the (result or error, seconds) of each."""
    barrier, results = threading.Barrier(count), [None] * count
    def work_(i):
        barrier.wait(); t0 = time.monotonic()
        try:
            results[i] = (call(), time.monotonic() - t0)
        except BaseException as exc:
            results[i] = (exc, time.monotonic() - t0)
    threads = [threading.Thread(target=work_, args=(i,)) for i in range(count)]
    for t in threads: t.start()
    for t in threads: t.join(30)
    return results

# ---- the list itself
fresh()
rows = models.list_antigravity_cli_model_options(now=1000.0)
check("the sample of agy 1.5.25", [r["id"] for r in rows] == IDS, rows)
check("display names", rows[3]["displayName"] == "Gemini 4 Hydrogen (Low)" and rows[3]["model"] == rows[3]["id"], rows[3])
check("no row is a default (the CLI does not say)", all(r["isDefault"] is False for r in rows), rows)
fresh(); agy("\x1b[1mgemini-a\x1b[0m\t\x1b[32mGemini A\x1b[0m\nno tab here\n\tno id\nbad id\tBad\nhas.ctl\tName\x07\nGemini-B:1/x\tB\ngemini-a\tDuplicate\n")
rows = models.list_antigravity_cli_model_options(now=1000.0)
check("escape codes removed; rows without a tab, an id or a clean name skipped; duplicates keep the first", [(r["id"], r["displayName"]) for r in rows] == [("gemini-a", "Gemini A"), ("Gemini-B:1/x", "B")], rows)
fails("no usable row", "Fetching available models...\nnothing\n", 0, "returned no usable model choices")
fails("a failing agy", SAMPLE, 3, "failed with code 3; check the Antigravity CLI login")
fails("an answer that is not text", b"\xff\xfe\xfa gemini-a\tGemini A\n", 0, "Could not read the answer of 'agy models'")

# ---- the catalog is kept 300 s, as a copy
fresh(); a = models.list_antigravity_cli_model_options(now=1000.0)
b = models.list_antigravity_cli_model_options(now=1030.0)
check("a second call 30 s later is served from the cache", runs() == 1 and a == b, runs())
a[0]["displayName"] = "changed by the caller"
check("... as a copy: the caller of the run cannot change the cache", models.list_antigravity_cli_model_options(now=1031.0)[0]["displayName"] == "Gemini 4 Hydrogen (High)")
b[0]["displayName"] = "changed by a caller that was served from the cache"
check("... and neither can one that was served from it", models.list_antigravity_cli_model_options(now=1032.0)[0]["displayName"] == "Gemini 4 Hydrogen (High)")
models.list_antigravity_cli_model_options(now=1299.0)
check("299 s after the run it is still served from the cache (the time to live is 300 s)", runs() == 1, runs())
models.list_antigravity_cli_model_options(now=1301.0)
check("301 s after the run agy is asked again", runs() == 2, runs())
check("the time to live is 300 s", models._MODEL_OPTIONS_TTL_S == 300.0, models._MODEL_OPTIONS_TTL_S)
agy(SAMPLE, 5)
exc = raises("an error after the cache expired", lambda: models.list_antigravity_cli_model_options(now=1700.0))
check("... is not hidden by the old catalog (it expired)", exc is not None and "failed with code 5" in str(exc), str(exc))
agy(SAMPLE, 0)
check("a failure is not cached: the next call asks again and succeeds", len(models.list_antigravity_cli_model_options(now=1701.0)) == 4)
fresh(); os.rename(fake, fake + ".gone")
try:
    models.list_antigravity_cli_model_options(now=1000.0)
    problems.append("a missing agy did not raise")
except RuntimeError as exc:
    check("agy cannot be started", "Could not run 'agy models'" in str(exc) and info(exc)["code"] == "antigravity_native_model_list_failed", str(exc))
os.rename(fake + ".gone", fake)
fresh(); binary[0] = RuntimeError("agy CLI not found on PATH")
exc = raises("agy is not installed", lambda: models.list_antigravity_cli_model_options(now=1000.0))
check("an agy that cannot be found raises the error of the lookup itself, without a reason (the runner answers it generically)", exc is not None and str(exc) == "agy CLI not found on PATH" and info(exc) is None, str(exc))
exc = raises("agy is not installed (cached accessor)", lambda: models.cached_antigravity_cli_model_options(now=1000.0))
check("... also from the accessor that only looks", exc is not None and str(exc) == "agy CLI not found on PATH", str(exc))

# ---- the accessor that only looks
fresh()
check("nothing known yet: None, and agy was not run", models.cached_antigravity_cli_model_options(now=1000.0) is None and runs() == 0, runs())
models.list_antigravity_cli_model_options(now=1000.0)
got = models.cached_antigravity_cli_model_options(now=1100.0)
check("after a run: the catalog, without asking agy again", got is not None and [r["id"] for r in got] == IDS and runs() == 1, f"{got} {runs()}")
got[0]["displayName"] = "changed by the caller"
check("... as a copy", models.cached_antigravity_cli_model_options(now=1100.0)[0]["displayName"] == "Gemini 4 Hydrogen (High)")
check("299 s after the run: still known; 301 s: not (and agy is still not run)", models.cached_antigravity_cli_model_options(now=1299.0) is not None and models.cached_antigravity_cli_model_options(now=1301.0) is None and runs() == 1, runs())

# ---- single flight: one run of agy for every caller that asks while it runs
fresh(); agy(SAMPLE, 0, 0.8)
results = concurrently(5, lambda: models.list_antigravity_cli_model_options())
check("five callers at once: all get the catalog", all(not isinstance(r[0], BaseException) and [x["id"] for x in r[0]] == IDS for r in results), str(results))
check("... from ONE run of agy", runs() == 1, runs())
check("... each took about as long as the run, not more", all(0.6 < r[1] < 3.0 for r in results), str([round(r[1], 2) for r in results]))
check("... and each got a copy of its own", len({id(r[0][0]) for r in results}) == 5 and len({id(r[0]) for r in results}) == 5)
results[0][0][0]["displayName"] = "changed by one caller"
check("... so a change by one does not reach the others or the cache", all(r[0][0]["displayName"] == "Gemini 4 Hydrogen (High)" for r in results[1:]) and models.cached_antigravity_cli_model_options()[0]["displayName"] == "Gemini 4 Hydrogen (High)")
settled()

# ---- a caller that is short of time stops waiting; the run goes on and fills the cache
fresh(); agy(SAMPLE, 0, 1.4)
t0 = time.monotonic()
exc = raises("a budget shorter than the run", lambda: models.list_antigravity_cli_model_options(budget_s=0.3))
took = time.monotonic() - t0
check("a caller whose time is shorter than the run gets an error that says so, at its time", exc is not None and 0.2 < took < 1.0, f"{took:.2f} s {exc}")
check("... the reason, the status and the code of the error", exc is not None and info(exc) == {"reason": "list_timeout", "status": 503, "code": "antigravity_native_model_list_timeout", "person": False}, str(info(exc)))
check("... and its words say how long it waited, and that the run goes on", exc is not None and "did not answer within 0.3 s" in str(exc) and "still running" in str(exc), str(exc))
check("... nothing is known yet", models.cached_antigravity_cli_model_options() is None)
check("... and the run is still going", len(models._model_options_flights) == 1 and runs() == 1, f"{models._model_options_flights} {runs()}")
t0 = time.monotonic()
rows = models.list_antigravity_cli_model_options()
check("the next caller joins that run instead of starting another, and gets its answer", [r["id"] for r in rows] == IDS and runs() == 1 and time.monotonic() - t0 < 1.4, f"{runs()} {time.monotonic() - t0:.2f}")
check("... the run filled the cache for the ones after", models.cached_antigravity_cli_model_options() is not None)
settled()

# a budget of 0 still starts the run (the next caller finds it)
fresh(); agy(SAMPLE, 0, 0.6)
exc = raises("a budget of 0", lambda: models.list_antigravity_cli_model_options(budget_s=0))
check("a budget of 0: the run is started, and the caller does not wait for it", exc is not None and "did not answer within 0 s" in str(exc) and len(models._model_options_flights) == 1, f"{exc} {models._model_options_flights}")
settled()
check("... and its result is in the cache once it is over", models.cached_antigravity_cli_model_options() is not None and runs() == 1, runs())
fresh(); agy(SAMPLE, 0, 0.6)
exc = raises("a negative budget", lambda: models.list_antigravity_cli_model_options(budget_s=-3.0))
check("a negative budget is the same as 0", exc is not None and "did not answer within 0 s" in str(exc), str(exc))
settled()

# no budget: the caller waits for the run, and for no longer than one run may take
check("one run of `agy models` may take 12 s, and a run that is 5 s past that is given up on", models._MODEL_LIST_TIMEOUT_S == 12.0 and models._MODEL_LIST_GRACE_S == 5.0, f"{models._MODEL_LIST_TIMEOUT_S} {models._MODEL_LIST_GRACE_S}")
fresh(); agy(SAMPLE, 0, 0.0)
models._MODEL_LIST_TIMEOUT_S, saved_timeout = 0.5, models._MODEL_LIST_TIMEOUT_S
try:
    agy(SAMPLE, 0, 30.0)
    t0 = time.monotonic()
    exc = raises("agy that hangs", lambda: models.list_antigravity_cli_model_options())
    took = time.monotonic() - t0
    check("an agy that hangs is stopped after the time one run may take", exc is not None and 0.4 < took < 3.0 and "did not answer within 0.5 s." in str(exc), f"{took:.2f} s {exc}")
    check("... with the reason and the code of a time-out", exc is not None and info(exc)["reason"] == "list_timeout" and info(exc)["code"] == "antigravity_native_model_list_timeout" and info(exc)["status"] == 503, str(info(exc)))
    check("... and nothing is cached", not models._model_options_cache)
finally:
    models._MODEL_LIST_TIMEOUT_S = saved_timeout
settled()

# ---- a failure is shared by the callers that waited for the run, and is not cached
fresh(); agy(SAMPLE, 3, 0.6)
results = concurrently(3, lambda: models.list_antigravity_cli_model_options())
check("three callers at once, agy fails: all three get the error, with its code", all(isinstance(r[0], RuntimeError) and "failed with code 3" in str(r[0]) and info(r[0])["code"] == "antigravity_native_model_list_failed" for r in results), str(results))
check("... after ONE run", runs() == 1, runs())
check("... each its own error object", len({id(r[0]) for r in results}) == 3)
check("... and nothing is cached or left in flight", not models._model_options_cache and not models._model_options_flights)
agy(SAMPLE, 0, 0.0)
check("the next call asks again", len(models.list_antigravity_cli_model_options()) == 4 and runs() == 2, runs())

# ---- a run that ought to be long over is not waited for again
fresh()
lost = models._Flight(); lost.started = time.monotonic() - 100.0
models._model_options_flights[fake] = lost
t0 = time.monotonic()
rows = models.list_antigravity_cli_model_options()
check("a run that was started long ago and never finished is replaced by a new one", [r["id"] for r in rows] == IDS and runs() == 1 and time.monotonic() - t0 < 5.0, f"{runs()} {time.monotonic() - t0:.2f}")
check("... and the lost one is not the one in flight afterwards", models._model_options_flights.get(fake) is not lost and not models._model_options_flights, str(models._model_options_flights))
fresh()
young = models._Flight(); models._model_options_flights[fake] = young
threading.Timer(0.4, lambda: models._finish(fake, young, time.monotonic(), [{"id": "x", "model": "x", "displayName": "X", "isDefault": False}], None)).start()
t0 = time.monotonic()
rows = models.list_antigravity_cli_model_options()
check("a run that is under way (somebody else's) is waited for, not repeated", [r["id"] for r in rows] == ["x"] and runs() == 0 and 0.3 < time.monotonic() - t0 < 2.0, f"{rows} {runs()} {time.monotonic() - t0:.2f}")

# ---- no thread to run it in
fresh()
class NoThread:
    def __init__(self, *a, **k): pass
    def start(self): raise RuntimeError("can't start new thread")
real_threading = models.threading
models.threading = types.SimpleNamespace(Thread=NoThread, Event=threading.Event, Lock=threading.Lock)
try:
    exc = raises("no thread", lambda: models.list_antigravity_cli_model_options(budget_s=1.0))
finally:
    models.threading = real_threading
check("no thread to run agy in: an error that says so, with the code of a failure to list", exc is not None and "no thread was available" in str(exc) and info(exc)["code"] == "antigravity_native_model_list_failed", f"{exc} {info(exc) if exc else None}")
check("... nothing is left in flight or cached, and agy was not run", not models._model_options_flights and not models._model_options_cache and runs() == 0)
check("... and the next call works", len(models.list_antigravity_cli_model_options()) == 4)

if problems:
    print("\n".join(problems)); sys.exit(1)
print("ok")
PYEOF
mkdir -p "$WORK/h-models"
out="$("$PY" -I -B "$WORK/behave_models.py" "$sp/omnigent/$ANT/models.py" "$WORK/h-models" 2>&1)" && ok "models.py (fake 'agy models'): the 1.5.25 sample, escape codes, bad rows, duplicates, errors, the 300 s catalog and its copies, one run for any number of callers, a caller that runs out of time while the run goes on, failures shared and not cached" || no "models.py behaviour" "$out"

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
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B "$WORK/behave_handler.py" module "$r/omnigent/runner/native_controls.py" "$r/omnigent/$ANT/bridge.py" "$r/omnigent/runner/app.py" 2>&1)" && ok "the runner's handler in the namespace of the REAL native_controls (real JSONResponse, Response, httpx, asyncio, logger): $out" || no "the runner's handler on the real module" "$out"
    mkdir -p "$WORK/i-models"
    out="$(cd / && PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$r" "$RPY" -B "$WORK/behave_models.py" x "$WORK/i-models" module 2>&1)" && ok "models.py on the real package (only agy_binary_path replaced)" || no "models.py on the real package" "$out"
  fi
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
