#!/bin/bash
# The one step that applies the kit's Omnigent patches (rootfs/bin/omnigent-apply-patches.py, docs/OMNIGENT-PATCHES.md).
#
# pi-web-start.sh and the plugin hook both call this step and nothing else lists the patches, so the step has to be right
# about a few things, and this test is about them:
#
#   A  the table: every row is a file that exists, keeps the contract of a patch (its options, a clear
#      exit 0 with its own prefix when it does not apply, --check writes nothing, a second run changes nothing). The check
#      WALKS THE ROWS of `--list`, so a patch that is added later is held to it without this file being edited
#   B  the step with fake patches: order, the options handed on, the output passed on unchanged, a patch that fails, hangs,
#      raises or is missing does not stop the next, the two timeouts, --strict
#   C  a running host: a patch the host has loaded is not written under it (and the step says so), one with nothing to
#      write is just run, --running-host ignore / --check / --site-packages skip the look, the step is not mistaken for
#      the host when it runs under the tool's own interpreter, another omnigent and a process that only names the
#      directory do not count; the `ps` branch (macOS) and the "cannot tell" answer are driven in-process
#   D  the real patches through the step on a 0.23.0 tree: --check, applying, the second run, and a host that is running
#      while the three host_loaded patches (model-switch, rpc-port, instructions) would be written. How the five patches
#      fit together on the same files is tests/omnigent-patch-composition.sh
#   E  the wiring: the start script and the plugin hook call the step and name no patch, install.sh installs all of it
#      before the start script, the start-script block run on its own
#
#   tests/omnigent-apply-patches.sh
#
# Hermetic and offline: temp directories only, HOME is one of them, PI_AGENT_HOME is set per call to one of them, and the
# only processes started are short-lived fake hosts (a sleeping python under a temp tool directory, killed by pid at the
# end). Nothing of the machine's own Omnigent, pi-web or host is looked at or touched.
#
# Environment (all optional):
#   PA_TEST_PYTHON   python to use (default: python3)
#   PA_TEST_KEEP=1   keep the work directory for inspection
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STEP="$HERE/rootfs/bin/omnigent-apply-patches.py"
START="$HERE/rootfs/bin/pi-web-start.sh"
HOOK="$HERE/rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs"
INSTALL="$HERE/install.sh"
FIX="$HERE/tests/fixtures/omnigent-0.23.0"
PY="${PA_TEST_PYTHON:-python3}"
pass=0; fail=0
ok()   { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()   { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; }
die()  { printf 'omnigent-apply-patches tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
command -v "$PY" >/dev/null 2>&1 || die "no python (set PA_TEST_PYTHON)"
PYABS="$(command -v "$PY")"
[ -f "$STEP" ] && [ -d "$FIX/omnigent" ] || die "missing the step or the fixtures"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-apply-test.XXXXXX")" || die "cannot create a work directory"
HOSTPIDS=""
cleanup() {
  local p
  for p in $HOSTPIDS; do kill "$p" 2>/dev/null; { wait "$p"; } 2>/dev/null; done
  chmod -R u+w "$WORK" 2>/dev/null
  [ "${PA_TEST_KEEP:-}" = 1 ] && { echo "kept: $WORK"; return; }
  rm -rf "${WORK:?}"
}
trap cleanup EXIT
export HOME="$WORK/home"; mkdir -p "$HOME"; unset PI_AGENT_HOME

LIST="$("$PY" -I -B "$STEP" --list)"
rows() { printf '%s\n' "$LIST" | cut -f1; }
rows_where() { printf '%s\n' "$LIST" | awk -F'\t' -v k="$1" -v v="$2" '$k == v { print $1 }'; }   # rows_where 2 host_loaded=yes

# ------------------------------------------------------------------ the fake patches
cat > "$WORK/fake-patch.py" <<'PYEOF'
import os, sys, time
here = os.path.dirname(os.path.abspath(__file__))
name = os.path.basename(__file__)
mode_file = os.path.join(here, name + ".mode")
mode = open(mode_file).read().strip() if os.path.exists(mode_file) else "ok"
with open(os.path.join(here, "calls.log"), "a") as handle:
    handle.write(" ".join([name, *sys.argv[1:]]) + "\n")
with open(os.path.join(here, "flags.log"), "a") as handle:
    handle.write(f"{name} isolated={sys.flags.isolated} dont_write_bytecode={sys.flags.dont_write_bytecode}\n")
prefix = "[" + name[:-3] + "]"
if mode == "hang":
    time.sleep(120)
if mode == "exit3":
    print(prefix, "something went wrong"); sys.exit(3)
if mode == "raise":
    raise RuntimeError("boom from " + name)
if mode == "strictfail" and "--strict" in sys.argv:
    print(prefix, "not applicable here"); sys.exit(1)
needs = mode == "needs"
if "--check" in sys.argv:
    print(prefix, "needs the patch (1 files) -- --check, nothing written" if needs else "already patched -- no change")
else:
    print(prefix, "patched omnigent 0.0.0 (1 files)" if needs else "already patched -- no change")
PYEOF
mkbin() {  # mkbin <dir>: a copy of the step and a fake for every row of its table, all in "ok" mode
  local d="$1" name
  mkdir -p "$d"; cp "$STEP" "$d/omnigent-apply-patches.py"
  for name in $(rows); do cp "$WORK/fake-patch.py" "$d/$name"; done
}
setmode() { printf '%s\n' "$3" > "$1/$2.mode"; }   # setmode <bin dir> <patch> <mode>
clearmodes() { rm -f "$1"/*.mode "$1/calls.log"; }
calls() { cat "$1/calls.log" 2>/dev/null; }
callof() { grep -F -- "$2" "$1/calls.log" 2>/dev/null | head -1; }     # the line of one patch ("name args") -- names do not contain each other
runstep() {  # runstep <python> <PI_AGENT_HOME or -> <bin dir> [step args]  -> merged output
  local py="$1" pah="$2" d="$3"; shift 3
  if [ "$pah" = - ]; then "$py" -I -B "$d/omnigent-apply-patches.py" "$@" 2>&1
  else PI_AGENT_HOME="$pah" "$py" -I -B "$d/omnigent-apply-patches.py" "$@" 2>&1; fi
}
# wait_cmd <pid> <text>: wait until the process has exec'd and its command line shows <text> (a forked shell shows its own for a moment)
wait_cmd() {
  local i=0
  while [ "$i" -lt 60 ]; do
    case "$(ps -p "$1" -o command= 2>/dev/null)" in *"$2"*) return 0;; esac
    sleep 0.1; i=$((i + 1))
  done
  return 1
}
# A process whose interpreter is <tool>/bin/python, like a running Omnigent host: it sleeps for a few minutes (killed by pid).
start_host() {  # start_host <tool dir> -> LASTHOST
  local tool="$1"
  mkdir -p "$tool/bin"; [ -e "$tool/bin/python" ] || ln -s "$PYABS" "$tool/bin/python"
  "$tool/bin/python" -c 'import time; time.sleep(300)' >/dev/null 2>&1 &
  LASTHOST=$!; HOSTPIDS="$HOSTPIDS $LASTHOST"
  wait_cmd "$LASTHOST" "$tool/bin/python"
}
stop_host() { kill "$1" 2>/dev/null; { wait "$1"; } 2>/dev/null; return 0; }
mktree() {  # mktree <tool dir> [version]: the stock 0.23.0 files of the fixtures as a site-packages of an omnigent tool dir
  # The nested layout holds the five files of the model-switch patch; the rpc-port and instructions patches read four more and
  # the Pi model-options patch one, which the fixtures keep flat or next to the directory: all of them are put where the wheel has them.
  local sp="$1/lib/python3.12/site-packages" version="${2:-0.23.0}"
  mkdir -p "$sp/omnigent-$version.dist-info"; cp -R "$FIX/omnigent" "$sp/omnigent"
  mkdir -p "$sp/omnigent/runner/native" "$sp/omnigent/harnesses/pi_native"
  cp "$FIX/rpc.py" "$sp/omnigent/harnesses/antigravity_native/rpc.py"
  cp "$FIX/harness_plugins.py" "$sp/omnigent/harness_plugins.py"
  cp "$FIX/orchestration.py" "$sp/omnigent/runner/native/orchestration.py"
  cp "$FIX/resource_routes.py" "$sp/omnigent/runner/resource_routes.py"
  cp "$FIX/../omnigent-0.23.0-pi_native-credentials.py" "$sp/omnigent/harnesses/pi_native/credentials.py"
  printf 'Metadata-Version: 2.1\nName: omnigent\nVersion: %s\n' "$version" > "$sp/omnigent-$version.dist-info/METADATA"
}
snap() { (cd "$1" && find . -type f -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s  %s\n' "$(sha256_file "$f")" "$f"; done); }

echo "A. the table, and the contract every row keeps"
# the format of --list, and the five rows that exist: their order and their flags are decisions, pinned here
bad=""
while IFS=$'\t' read -r -u 3 name hl chk purpose; do
  case "$hl" in host_loaded=yes|host_loaded=no) ;; *) bad="$bad $name(host_loaded)";; esac
  case "$chk" in check=yes|check=no) ;; *) bad="$bad $name(check)";; esac
  [ -n "$purpose" ] || bad="$bad $name(purpose)"
done 3<<EOF
$LIST
EOF
[ -z "$bad" ] && [ -n "$LIST" ] && ok "--list: name, host_loaded=yes|no, check=yes|no and a purpose on every row" || no "--list format" "$bad"
want="omnigent-model-options-patch.py	host_loaded=no	check=yes
omnigent-agy-onboarding-patch.py	host_loaded=no	check=yes
omnigent-agy-model-switch-patch.py	host_loaded=yes	check=yes
omnigent-agy-rpc-port-patch.py	host_loaded=yes	check=yes
omnigent-agy-instructions-patch.py	host_loaded=yes	check=yes"
got="$(printf '%s\n' "$LIST" | cut -f1-3 | grep -E '^omnigent-(model-options|agy-onboarding|agy-model-switch|agy-rpc-port|agy-instructions)-patch\.py')"
[ "$got" = "$want" ] && ok "the five patches that exist are in the documented order, with their flags (the model-switch, rpc-port and instructions patches are host_loaded and come last, the instructions patch after the model-switch patch; every one of them has --check, the model-options patch since it learned it)" || no "the existing rows changed" "$got"
dups="$(rows | sort | uniq -d)"
[ -z "$dups" ] && ok "no patch is listed twice" || no "listed twice" "$dups"
# every row, the contract. A row that is added later is checked the same way.
n=0
while IFS=$'\t' read -r -u 3 name hl chk purpose; do
  n=$((n + 1)); stem="${name%.py}"; f="$HERE/rootfs/bin/$name"
  if [ ! -f "$f" ]; then no "$name: the file is not in rootfs/bin"; continue; fi
  # (the exec bit of the repo copy is not part of the contract: the step runs `python -I <file>`, install.sh installs with 0755)
  out="$("$PY" -I -B "$f" --help 2>&1)"; rc=$?
  miss=""; for opt in --tool-dir --site-packages --expected-version --strict; do case "$out" in *"$opt"*) ;; *) miss="$miss $opt";; esac; done
  [ "$chk" = check=yes ] && case "$out" in *--check*) ;; *) miss="$miss --check(the table says check=yes)";; esac
  [ "$rc" = 0 ] && [ -z "$miss" ] && ok "$name: --help works and lists the contract's options" || no "$name: --help" "rc=$rc missing:$miss"
  out="$("$PY" -I -B "$f" --site-packages "$WORK/none" 2>&1 </dev/null)"; rc=$?
  "$PY" -I -B "$f" --site-packages "$WORK/none" --strict >/dev/null 2>&1 </dev/null; rc2=$?
  case "$out" in "[$stem] "*) [ "$rc" = 0 ] && [ "$rc2" = 1 ] && ok "$name: a --site-packages that is not there: one prefixed line, exit 0 (1 with --strict)" || no "$name: not-applicable exit codes" "$rc / strict $rc2";; *) no "$name: not-applicable output has no [$stem] prefix" "$out";; esac
  mkdir -p "$WORK/a-pah"
  out="$(PI_AGENT_HOME="$WORK/a-pah" "$PY" -I -B "$f" --tool-dir "$WORK/none" 2>&1 </dev/null)"; rc=$?
  PI_AGENT_HOME="$WORK/a-pah" "$PY" -I -B "$f" --tool-dir "$WORK/none" --strict >/dev/null 2>&1 </dev/null; rc2=$?
  case "$out" in "[$stem] "*) [ "$rc" = 0 ] && [ "$rc2" = 1 ] && ok "$name: no omnigent under a scoped PI_AGENT_HOME: a prefixed line, exit 0 (1 with --strict)" || no "$name: no-omnigent exit codes" "$rc / strict $rc2";; *) no "$name: no-omnigent output has no [$stem] prefix" "$out";; esac
  # the stock 0.23.0 files: a run, a second run, and --check (when the row says it has one)
  tool="$WORK/a-tool-$n"; mktree "$tool"; sp="$tool/lib/python3.12/site-packages"
  if [ "$chk" = check=yes ]; then
    before="$(snap "$sp")"; out="$("$PY" -I -B "$f" --site-packages "$sp" --check 2>&1 </dev/null)"; rc=$?
    [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$before" ] && ok "$name: --check exits 0 and writes nothing" || no "$name: --check wrote something or failed" "rc=$rc $out"
  fi
  out="$("$PY" -I -B "$f" --site-packages "$sp" 2>&1 </dev/null)"; rc=$?
  stray="$(printf '%s\n' "$out" | grep -v -F "[$stem] " | grep -v '^$' | head -1)"
  [ "$rc" = 0 ] && [ -z "$stray" ] && ok "$name: a run on the stock tree exits 0 and every line it prints starts with [$stem]" || no "$name: a run on the stock tree" "rc=$rc first stray line: $stray"
  snapshot="$(snap "$sp")"; out="$("$PY" -I -B "$f" --site-packages "$sp" 2>&1 </dev/null)"; rc=$?
  [ "$rc" = 0 ] && [ "$(snap "$sp")" = "$snapshot" ] && ok "$name: a second run changes nothing" || no "$name: a second run changed the tree" "rc=$rc $out"
done 3<<EOF
$LIST
EOF
[ "$n" -ge 5 ] || no "fewer than five rows were checked" "$n"
"$PY" -I -B - "$STEP" <<'PYEOF' && ok "the step itself is standard library only and parses" || no "the step imports something that is not in the standard library"
import ast, sys
tree = ast.parse(open(sys.argv[1], encoding="utf-8").read())
names = set(getattr(sys, "stdlib_module_names", ()))
for node in ast.walk(tree):
    modules = [a.name for a in node.names] if isinstance(node, ast.Import) else [node.module] if isinstance(node, ast.ImportFrom) and node.level == 0 else []
    for module in modules:
        assert not names or module.split(".")[0] in names, module
PYEOF
[ -x "$STEP" ] && ok "... and is executable" || no "the step is not executable"
out="$("$PY" -I -B "$STEP" --help 2>&1)"
miss=""; for word in "THE CONTRACT OF A PATCH" "HOW TO ADD THE NEXT PATCH" "--tool-dir" "--site-packages" "--expected-version" "--check" "--strict" "needs the patch" "--running-host" "CANNOT TELL MEANS RUNNING" "NO LOCK"; do
  case "$out" in *"$word"*) ;; *) miss="$miss [$word]";; esac
done
[ -z "$miss" ] && ok "--help carries the contract: the options, the wording --check must use, how to add a patch, the running-host rule and what 'cannot tell' means" || no "--help lacks" "$miss"

echo "B. the step with fake patches"
b="$WORK/b/bin"; mkbin "$b"; tool="$WORK/b/tool"; mkdir -p "$tool"
exp_names="$(rows)"
out="$(runstep "$PY" - "$b" --tool-dir "$tool" --tool-dir "$tool-2" --expected-version 0.23.0 --expected-version 0.24.0)"; rc=$?
[ "$(calls "$b" | awk '{print $1}')" = "$exp_names" ] && ok "every row runs once, in the table's order" || no "order or count" "$(calls "$b" | awk '{print $1}' | tr '\n' ' ')"
bad=""; for name in $exp_names; do
  [ "$(callof "$b" "$name")" = "$name --tool-dir $tool --tool-dir $tool-2 --expected-version 0.23.0 --expected-version 0.24.0" ] || bad="$bad $name"
done
[ -z "$bad" ] && ok "--tool-dir (twice) and --expected-version (twice) are handed to every patch, in that order, and nothing else is" || no "arguments handed on" "$bad: $(calls "$b")"
want="$(for name in $exp_names; do echo "[${name%.py}] already patched -- no change"; done)"
[ "$out" = "$want" ] && [ "$rc" = 0 ] && ok "the patches' lines are passed on unchanged, the step adds none of its own when all is well, exit 0" || no "output" "rc=$rc $out"
want_flags="$(for name in $exp_names; do echo "$name isolated=1 dont_write_bytecode=1"; done)"
[ "$(cat "$b/flags.log" 2>/dev/null)" = "$want_flags" ] && ok "every patch runs under -I -B: isolated, and it writes no bytecode (pi-agent doctor runs --check beside a running host)" \
  || no "the flags of a patch's interpreter" "$(cat "$b/flags.log" 2>&1 | tr '\n' '|')"
clearmodes "$b"; out="$(runstep "$PY" - "$b" --site-packages /sp/x --strict)"; rc=$?
bad=""; for name in $exp_names; do [ "$(callof "$b" "$name")" = "$name --site-packages /sp/x --strict" ] || bad="$bad $name"; done
[ -z "$bad" ] && [ "$rc" = 0 ] && ok "--site-packages and --strict are handed on too (exit 0 when every patch is fine)" || no "--site-packages / --strict" "$bad rc=$rc"
clearmodes "$b"; out="$(runstep "$PY" - "$b" --check --strict --tool-dir "$tool")"; rc=$?
bad=""; for name in $(rows_where 3 check=yes); do [ "$(callof "$b" "$name")" = "$name --tool-dir $tool --check --strict" ] || bad="$bad $name"; done
nocheck="$(rows_where 3 check=no)"; ran=""; for name in $nocheck; do [ -n "$(callof "$b" "$name")" ] && ran="$ran $name"; done
[ -z "$bad" ] && [ -z "$ran" ] && ok "--check: handed to the patches that have it; a patch without --check is not run at all" || no "--check" "bad:$bad ran:$ran"
for name in $nocheck; do case "$out" in *"[omnigent-apply-patches] $name has no --check, so it is not run in --check mode"*) ok "... and the step says so ($name)";; *) no "no --check message for $name" "$out";; esac; done
[ "$rc" = 0 ] && ok "... exit 0: not running a patch is not a problem" || no "--check exit code" "$rc"
# Every row has --check now, so the branch for a row without it is driven with a copy of the step whose first row says has_check=False
nb="$WORK/b/bin-nocheck"; mkbin "$nb"
sed 's/^    ("omnigent-model-options-patch.py", False, True,$/    ("omnigent-model-options-patch.py", False, False,/' "$STEP" > "$nb/omnigent-apply-patches.py"
if [ "$(grep -c '("omnigent-model-options-patch.py", False, False,' "$nb/omnigent-apply-patches.py")" = 1 ]; then
  out="$(runstep "$PY" - "$nb" --check --tool-dir "$tool")"; rc=$?
  case "$out" in *"[omnigent-apply-patches] omnigent-model-options-patch.py has no --check, so it is not run in --check mode"*) [ "$rc" = 0 ] && [ -z "$(callof "$nb" omnigent-model-options-patch.py)" ] && ok "a row without --check (a copy of the step with has_check=False): not run in --check mode, the step says so, exit 0";; *) no "a row without --check" "rc=$rc $out";; esac
  clearmodes "$nb"; out="$(runstep "$PY" - "$nb" --tool-dir "$tool")"
  [ "$(callof "$nb" omnigent-model-options-patch.py)" = "omnigent-model-options-patch.py --tool-dir $tool" ] && ok "... and it is run as usual without --check" || no "a row without --check, a normal run" "$out"
else
  no "the copy of the step for a row without --check was not made (the first row's text changed?)" "$(grep -n 'omnigent-model-options-patch.py' "$nb/omnigent-apply-patches.py" | head -3)"
fi

first="$(rows | sed -n 1p)"; second="$(rows | sed -n 2p)"; third="$(rows | sed -n 3p)"
clearmodes "$b"; setmode "$b" "$second" exit3
out="$(runstep "$PY" - "$b" --tool-dir "$tool")"; rc=$?
[ "$(calls "$b" | wc -l | tr -d ' ')" = "$(rows | wc -l | tr -d ' ')" ] && ok "a patch that exits 3 does not stop the next ones" || no "a failing patch stopped the others" "$(calls "$b")"
case "$out" in *"[omnigent-apply-patches] $second: exit status 3"*"not everything was applied: $second: exit 3"*) ok "... the step says which one and why; exit $rc without --strict";; *) no "failure message" "$out";; esac
[ "$rc" = 0 ] && ok "... and exits 0 (the service must start)" || no "failing patch: exit code" "$rc"
runstep "$PY" - "$b" --tool-dir "$tool" --strict >/dev/null; [ "$?" = 1 ] && ok "--strict: exit 1" || no "--strict with a failing patch"
clearmodes "$b"; setmode "$b" "$first" raise
out="$(runstep "$PY" - "$b" --tool-dir "$tool")"; rc=$?
case "$out" in *"RuntimeError: boom from $first"*"$first: exit status 1"*) [ "$rc" = 0 ] && [ "$(calls "$b" | wc -l | tr -d ' ')" = "$(rows | wc -l | tr -d ' ')" ] && ok "a patch that raises: its traceback is passed on, the next ones run, exit 0";; *) no "a raising patch" "rc=$rc $out";; esac
clearmodes "$b"; setmode "$b" "$second" hang
start="$(date +%s)"; out="$(runstep "$PY" - "$b" --tool-dir "$tool" --patch-timeout 1)"; rc=$?; took=$(( $(date +%s) - start ))
case "$out" in *"stopped after 1 s"*"$second: did not finish"*) [ "$rc" = 0 ] && [ "$took" -lt 20 ] && [ "$(calls "$b" | wc -l | tr -d ' ')" = "$(rows | wc -l | tr -d ' ')" ] && ok "a patch that hangs is stopped after --patch-timeout, the next ones run, exit 0 (${took} s)" || no "a hanging patch" "rc=$rc took=$took calls=$(calls "$b" | wc -l)";; *) no "a hanging patch: output" "$out";; esac
runstep "$PY" - "$b" --tool-dir "$tool" --patch-timeout 1 --strict >/dev/null; [ "$?" = 1 ] && ok "--strict: exit 1" || no "--strict with a hanging patch"
clearmodes "$b"; setmode "$b" "$first" hang
start="$(date +%s)"; out="$(runstep "$PY" - "$b" --tool-dir "$tool" --patch-timeout 30 --total-timeout 2)"; rc=$?; took=$(( $(date +%s) - start ))
case "$out" in *"$first: did not finish"*"$second: the 2 s of the whole step are used up -- skipped"*) [ "$took" -lt 20 ] && [ "$(calls "$b" | wc -l | tr -d ' ')" = 1 ] && [ "$rc" = 0 ] && ok "--total-timeout: a hang uses up the whole budget, the rest are skipped with a message, exit 0 (${took} s)" || no "total timeout" "rc=$rc took=$took calls=$(calls "$b")";; *) no "total timeout: output" "$out";; esac
clearmodes "$b"; mv "$b/$second" "$b/$second.away"
out="$(runstep "$PY" - "$b" --tool-dir "$tool")"; rc=$?
case "$out" in *"[omnigent-apply-patches] $second is not installed -- skipped"*"not everything was applied: $second: missing"*) [ "$rc" = 0 ] && [ "$(calls "$b" | wc -l | tr -d ' ')" = "$(( $(rows | wc -l) - 1 ))" ] && ok "a patch file that is not installed is skipped with a message, the others run, exit 0";; *) no "a missing patch" "rc=$rc $out";; esac
runstep "$PY" - "$b" --tool-dir "$tool" --strict >/dev/null; [ "$?" = 1 ] && ok "--strict: exit 1" || no "--strict with a missing patch"
mv "$b/$second.away" "$b/$second"
clearmodes "$b"; setmode "$b" "$third" strictfail
runstep "$PY" - "$b" --tool-dir "$tool" >/dev/null; rc=$?; runstep "$PY" - "$b" --tool-dir "$tool" --strict >/dev/null; rc2=$?
[ "$rc" = 0 ] && [ "$rc2" = 1 ] && ok "a patch that only fails under --strict (not applicable): the step exits 0, and 1 with --strict" || no "strictfail" "$rc / $rc2"
clearmodes "$b"; runstep "$PY" - "$b" --tool-dir "$tool" --total-timeout 0.5 >/dev/null
[ "$(calls "$b" | wc -l | tr -d ' ')" = 0 ] && ok "a total timeout that is already used up (under 1 s left) runs nothing" || no "--total-timeout 0.5" "$(calls "$b")"

echo "C. a running host"
HL="$(rows_where 2 host_loaded=yes)"; NHL="$(rows_where 2 host_loaded=no)"
c="$WORK/c/bin"; mkbin "$c"; pah="$WORK/c/pah"; tool="$pah/data/omnigent-plugin/uv/tools/omnigent"; mkdir -p "$tool/bin"
ln -s "$PYABS" "$tool/bin/pystep"
setmodes_needs() { clearmodes "$c"; local n; for n in $HL; do setmode "$c" "$n" needs; done; }
if ! start_host "$tool"; then
  skip "section C: the fake host did not start (needs a python that can run through a symlink, and ps)"
else
  host="$LASTHOST"
  setmodes_needs
  out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool")"; rc=$?
  bad=""; for n in $HL; do
    [ "$(calls "$c" | grep -c -F "$n")" = 1 ] && [ "$(callof "$c" "$n")" = "$n --tool-dir $tool --check" ] || bad="$bad $n(called: $(calls "$c" | grep -F "$n" | tr '\n' ';'))"
    case "$out" in *"[omnigent-apply-patches] $n: NOT applied now -- Omnigent is running from this install (pid $host)."*"applied at the next start of Pi Web after the host has been stopped"*) ;; *) bad="$bad $n(message)";; esac
  done
  for n in $NHL; do [ "$(callof "$c" "$n")" = "$n --tool-dir $tool" ] || bad="$bad $n(not-host-loaded must run at once)"; done
  [ -z "$bad" ] && [ "$rc" = 0 ] && ok "host running: the host_loaded patch is only checked and NOT applied, with a message that names the host's pid; the others run as usual; exit 0" || no "deferral" "rc=$rc $bad"
  case "$out" in *"not everything was applied: "*": deferred"*) ok "... and the summary line says deferred";; *) no "deferral summary" "$out";; esac
  runstep "$PY" "$pah" "$c" --tool-dir "$tool" --strict >/dev/null; [ "$?" = 1 ] && ok "--strict: a deferred patch is a problem (exit 1)" || no "--strict with a deferral"
  # the same under the tool's own interpreter, as in production: the step and its patches are NOT counted as the host
  setmodes_needs
  out="$(runstep "$tool/bin/pystep" "$pah" "$c" --tool-dir "$tool")"; rc=$?
  n="$(printf '%s\n' "$HL" | sed -n 1p)"
  case "$out" in *"$n: NOT applied now -- Omnigent is running from this install (pid $host)."*) ok "run by the tool's own interpreter (as pi-web-start.sh does): the pid named is the host's alone -- the step and its patches do not count as hosts";; *) no "own interpreter, host running" "rc=$rc $out";; esac
  # a patch that has nothing to write is just run, and its answer relayed
  clearmodes "$c"
  out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool")"; rc=$?
  bad=""; for n in $HL; do
    [ "$(callof "$c" "$n")" = "$n --tool-dir $tool --check" ] || bad="$bad $n(call)"
    case "$out" in *"[${n%.py}] already patched -- no change"*) ;; *) bad="$bad $n(answer)";; esac
  done
  case "$out" in *"NOT applied"*) bad="$bad deferred";; esac
  [ -z "$bad" ] && [ "$rc" = 0 ] && ok "host running, nothing to write ('already patched'): not deferred, the patch's own answer is shown" || no "nothing to write under a host" "rc=$rc $bad $out"
  # --running-host ignore, --check, --site-packages
  setmodes_needs
  out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool" --running-host ignore)"
  bad=""; for n in $HL; do [ "$(callof "$c" "$n")" = "$n --tool-dir $tool" ] || bad="$bad $n"; done
  case "$out" in *"NOT applied"*) bad="$bad deferred";; esac
  [ -z "$bad" ] && ok "--running-host ignore: applied although a host runs (the plugin hook uses it right after uv tool install)" || no "--running-host ignore" "$bad"
  setmodes_needs
  out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool" --check)"
  bad=""; for n in $HL; do [ "$(calls "$c" | grep -c -F "$n")" = 1 ] && [ "$(callof "$c" "$n")" = "$n --tool-dir $tool --check" ] || bad="$bad $n"; done
  case "$out" in *"NOT applied"*) bad="$bad deferred";; esac
  [ -z "$bad" ] && ok "--check with a host running: one --check run, nothing deferred (it writes nothing)" || no "--check with a host" "$bad $(calls "$c")"
  setmodes_needs
  out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool" --site-packages "$WORK/c/sp")"
  bad=""; for n in $HL; do [ "$(callof "$c" "$n")" = "$n --tool-dir $tool --site-packages $WORK/c/sp" ] || bad="$bad $n"; done
  case "$out" in *"NOT applied"*) bad="$bad deferred";; esac
  [ -z "$bad" ] && ok "--site-packages (tests, build time): applied without looking for a host" || no "--site-packages with a host" "$bad"
  # another omnigent's host, and a process that only names the directory, do not count
  other="$WORK/c/other-tool"
  if start_host "$other"; then
    host2="$LASTHOST"; stop_host "$host"
    setmodes_needs
    out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool")"
    bad=""; for n in $HL; do [ "$(callof "$c" "$n")" = "$n --tool-dir $tool" ] || bad="$bad $n"; done
    case "$out" in *"NOT applied"*) bad="$bad deferred";; esac
    [ -z "$bad" ] && ok "a host of ANOTHER omnigent (another tool directory) does not defer the patch" || no "another omnigent's host" "$bad $out"
    stop_host "$host2"
  else
    skip "a host of another omnigent: the second fake host did not start"; stop_host "$host"
  fi
  # no host at all, step under the tool's own interpreter: applied, and nothing counts the step as a host
  setmodes_needs
  out="$(runstep "$tool/bin/pystep" "$pah" "$c" --tool-dir "$tool")"
  bad=""; for n in $HL; do [ "$(callof "$c" "$n")" = "$n --tool-dir $tool" ] || bad="$bad $n"; done
  case "$out" in *"NOT applied"*) bad="$bad deferred";; esac
  [ -z "$bad" ] && ok "no host, the step run by the tool's own interpreter: applied (the step is never mistaken for the host)" || no "own interpreter, no host" "$bad $out"
  # another copy of the step, or one of the patches, running under the tool's own interpreter (the plugin hook and the start
  # script can run at once) is not a host either
  mkdir -p "$WORK/c/stub"
  for who in omnigent-apply-patches.py "$(printf '%s\n' "$HL" | sed -n 1p)"; do
    printf 'import time\ntime.sleep(300)\n' > "$WORK/c/stub/$who"
    "$tool/bin/pystep" -I -B "$WORK/c/stub/$who" >/dev/null 2>&1 &
    stubpid=$!; HOSTPIDS="$HOSTPIDS $stubpid"
    if wait_cmd "$stubpid" "$WORK/c/stub/$who"; then
      setmodes_needs
      out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool")"
      bad=""; for n in $HL; do [ "$(callof "$c" "$n")" = "$n --tool-dir $tool" ] || bad="$bad $n"; done
      case "$out" in *"NOT applied"*) bad="$bad deferred";; esac
      [ -z "$bad" ] && ok "a running $who under the tool's interpreter is not counted as a host" || no "$who counted as a host" "$bad $out"
    else
      skip "a running $who: the stub did not start"
    fi
    stop_host "$stubpid"
  done
  if [ -d /proc/self ]; then
    "$PY" -c 'import time; time.sleep(60)' "$tool/lib" >/dev/null 2>&1 &
    argpid=$!; HOSTPIDS="$HOSTPIDS $argpid"; wait_cmd "$argpid" "time.sleep(60)"
    setmodes_needs
    out="$(runstep "$PY" "$pah" "$c" --tool-dir "$tool")"
    bad=""; for n in $HL; do [ "$(callof "$c" "$n")" = "$n --tool-dir $tool" ] || bad="$bad $n"; done
    [ -z "$bad" ] && ok "a process that only has the tool directory as an argument (not as its interpreter or script) does not count (Linux, where words can be told apart)" || no "an argument is not a host" "$bad $out"
    stop_host "$argpid"
  fi
  # the platform branches, in-process: the `ps` listing used where there is no /proc, and "cannot tell"
  start_host "$tool" && host="$LASTHOST"
  mkdir -p "$WORK/c/unit"; setmodes_needs
  cat > "$WORK/c/unit/unit_step.py" <<'PYEOF'
import contextlib, importlib.util, io, os, subprocess, sys
step, bindir, tool, host, hl_row, scratch = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5], sys.argv[6]
def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    return mod
mod = load(step, "step_under_test")
names = {mod.STEP, *(row[0] for row in mod.PATCHES)}
HL = [row[0] for row in mod.PATCHES if row[1]]
NHL = [row[0] for row in mod.PATCHES if not row[1]]
mine, parent = os.getpid(), os.getppid()

results = []   # [label, [problems]] in order; printed at the end as PASS / FAIL lines for the shell to turn into results
def group(label):
    results.append([label, []])
def check(label, ok, detail=""):
    if not ok:
        results[-1][1].append(f"{label}: {detail}")

# ---- the /proc branch (Linux)
group("the /proc branch finds the host and only it; no process and no roots give an empty list")
pids = mod.processes_using([tool], names)
check("the host", pids == [host], pids)
check("a root with no process gives an empty list", mod.processes_using([tool + "-nothing-here"], names) == [])
check("no roots gives an empty list", mod.processes_using([], names) == [])

group("the /proc branch cannot tell (None, not 'no host') when /proc cannot be listed or does not list this process")
real_listdir = os.listdir
def denied(path="."):
    if path == "/proc":
        raise PermissionError("denied")
    return real_listdir(path)
def without_me(path="."):
    return [n for n in real_listdir(path) if n != str(mine)] if path == "/proc" else real_listdir(path)
def numbers_only_others(path="."):
    return ["1", "2", "3"] if path == "/proc" else real_listdir(path)
for label, fake in (("/proc that cannot be listed", denied), ("a /proc without this very process", without_me),
                    ("a /proc that lists other processes only", numbers_only_others)):
    os.listdir = fake
    try:
        check(label, mod.processes_using([tool], names) is None, "not None")
    finally:
        os.listdir = real_listdir

# ---- the ps branch (macOS): there is no /proc/self
real_isdir, real_run = os.path.isdir, subprocess.run
os.path.isdir = lambda p: False if p == "/proc/self" else real_isdir(p)   # pretend to be a platform without /proc
saved_commands = mod.PS_COMMANDS
try:
    group("the ps branch (macOS) with this machine's own ps: finds the host and not the test itself")
    pids = mod.processes_using([tool], names)
    check("the host", pids == [host], pids)

    # a ps with the macOS layout: right-aligned pids, then the command line; it insists on the arguments the step gives
    def fake_ps(name, lines, status=0, with_me=True):
        path = os.path.join(scratch, name)
        body = ['#!/bin/sh', '[ "$*" = "-axww -o pid=,command=" ] || exit 9', "cat <<'LISTING'"]
        for pid, command in lines:
            if pid == "me" and not with_me:
                continue
            body.append("%5s %s" % (mine if pid == "me" else pid, command))
        body += ["LISTING", f"exit {status}"]
        with open(path, "w") as handle:
            handle.write("\n".join(body) + "\n")
        os.chmod(path, 0o755)
        return path
    listing = [(1, "/sbin/launchd"), (312, "/Applications/Safari.app/Contents/MacOS/Safari"),
               (parent, "/bin/bash /opt/pi-agent/bin/pi-web-start.sh"),
               ("me", f"{tool}/bin/python -I /opt/pi-agent/bin/omnigent-apply-patches.py --tool-dir {tool}"),
               (host, f"{tool}/bin/python -c import time; time.sleep(300)"),
               (4242, "/opt/some-other-omnigent/bin/python -m omnigent host start")]
    good = fake_ps("ps-good", listing)
    try:
        probe = real_run([good, "-axww", "-o", "pid=,command="], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        runnable = probe.returncode == 0
    except OSError:
        runnable = False
    if not runnable:
        results.append(["SKIP the fake ps scripts cannot be run from the work directory (a noexec mount?)", []])
    else:
        mod.PS_COMMANDS = (good,)
        group("a ps listing in the macOS layout: this step, its parent, noise and another omnigent do not count; the host does")
        pids = mod.processes_using([tool], names)
        check("pids", pids == [host], pids)
        group("a ps that is not at the first place is looked for at the next, by its absolute path")
        mod.PS_COMMANDS = (os.path.join(scratch, "nowhere", "ps"), good)
        pids = mod.processes_using([tool], names)
        check("pids", pids == [host], pids)
        group("cannot tell (None) when no ps can be started, when it fails, lists nothing, or does not list this process")
        mod.PS_COMMANDS = (os.path.join(scratch, "nowhere", "ps"), os.path.join(scratch, "nowhere-2", "ps"))
        check("no ps at all", mod.processes_using([tool], names) is None, "not None")
        mod.PS_COMMANDS = (fake_ps("ps-fails", listing, status=1),)
        check("ps exits 1 although it printed a listing", mod.processes_using([tool], names) is None, "not None")
        mod.PS_COMMANDS = (fake_ps("ps-empty", []),)
        check("ps prints nothing", mod.processes_using([tool], names) is None, "not None")
        mod.PS_COMMANDS = (fake_ps("ps-no-me", listing, with_me=False),)
        check("a listing without this process (could leave out a host as well)", mod.processes_using([tool], names) is None, "not None")
        wrong = os.path.join(scratch, "ps-illegal-option")
        with open(wrong, "w") as handle:
            handle.write("#!/bin/sh\necho 'ps: illegal option' >&2\nexit 1\n")
        os.chmod(wrong, 0o755)
        mod.PS_COMMANDS = (wrong,)
        check("a ps that does not know the options", mod.processes_using([tool], names) is None, "not None")
    mod.PS_COMMANDS = saved_commands
    group("cannot tell (None) when ps hangs (and it is asked once, not once per place) or breaks")
    asked = []
    def hangs(*a, **k):
        asked.append(a[0][0]); raise subprocess.TimeoutExpired(a[0], 15)
    subprocess.run = hangs
    check("a ps that hangs", mod.processes_using([tool], names) is None, "not None")
    check("... and only the first place was tried", len(asked) == 1, asked)
    def broken(*a, **k):
        raise subprocess.SubprocessError("broken")
    subprocess.run = broken
    check("a ps that breaks", mod.processes_using([tool], names) is None, "not None")
    def no_ps(*a, **k):
        raise FileNotFoundError("no ps here")
    subprocess.run = no_ps
    check("no ps anywhere (the platform that cannot tell)", mod.processes_using([tool], names) is None, "not None")
    subprocess.run = real_run
    check("the places are tried in this order: /bin/ps, /usr/bin/ps, ps", tuple(saved_commands) == ("/bin/ps", "/usr/bin/ps", "ps"), saved_commands)

    # ---- main() with the step as it is installed (the copy in the fake bin dir), asked what the platform says
    mod2 = load(os.path.join(bindir, "omnigent-apply-patches.py"), "step_in_fake_bin")
    asked = []
    def says(answer):
        def ask(*a, **k):
            asked.append(1); return answer
        return ask
    def run_main(arguments, answer, needs=True, modes=None):
        for row in mod2.PATCHES:
            mode_file = os.path.join(bindir, row[0] + ".mode")
            mode = (modes or {}).get(row[0], "needs" if needs and row[1] else None)
            if mode:
                with open(mode_file, "w") as handle:
                    handle.write(mode + "\n")
            elif os.path.exists(mode_file):
                os.remove(mode_file)
        log_file = os.path.join(bindir, "calls.log")
        if os.path.exists(log_file):
            os.remove(log_file)
        asked.clear()
        mod2.processes_using = says(answer)
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            code = mod2.main(arguments)
        calls = open(log_file).read().splitlines() if os.path.exists(log_file) else []
        return code, buffer.getvalue(), calls

    group("cannot tell: a host_loaded patch that would write is only checked and NOT applied, with one plain line each; the others run; exit 0")
    code, text, calls = run_main(["--tool-dir", tool], None)
    check("exit 0", code == 0, code)
    for row in HL:
        lines = [l for l in text.splitlines() if l.startswith(f"[omnigent-apply-patches] {row}: NOT applied now")]
        check(f"{row}: one deferral line that says it cannot tell", len(lines) == 1 and "cannot tell whether Omnigent is running" in lines[0] and "--running-host ignore" in lines[0], lines)
        check(f"{row}: only --check was run", [c for c in calls if c.startswith(row)] == [f"{row} --tool-dir {tool} --check"], calls)
    for row in NHL:
        check(f"{row}: runs for real", f"{row} --tool-dir {tool}" in calls, calls)
    check("the summary says deferred", "not everything was applied: " in text and ": deferred" in text, text)
    check("no pid is named (there is none to name)", "(pid" not in text, text)
    check("the platform was asked once for all of them", len(asked) == 1, asked)
    group("cannot tell + --strict: a deferred patch is a problem (exit 1), and --strict is handed to the --check run")
    code, text, calls = run_main(["--tool-dir", tool, "--strict"], None)
    check("exit 1", code == 1, code)
    check("--check --strict", all(f"{row} --tool-dir {tool} --check --strict" in calls for row in HL), calls)
    group("cannot tell, but nothing to write ('already patched'): not deferred, the patch's own answer is shown, exit 0 even with --strict")
    code, text, calls = run_main(["--tool-dir", tool, "--strict"], None, needs=False)
    check("exit 0", code == 0, (code, text))
    check("not deferred", "NOT applied" not in text, text)
    check("the answer", all(f"[{row[:-3]}] already patched -- no change" in text for row in HL), text)
    check("only --check was run", all([c for c in calls if c.startswith(row)] == [f"{row} --tool-dir {tool} --check --strict"] for row in HL), calls)
    group("cannot tell: --running-host ignore, --check and --site-packages do not look, and apply or check as they always did")
    code, text, calls = run_main(["--tool-dir", tool, "--running-host", "ignore"], None)
    check("ignore: applied for real", all(f"{row} --tool-dir {tool}" in calls for row in HL) and "NOT applied" not in text and not asked, (calls, asked))
    code, text, calls = run_main(["--tool-dir", tool, "--check"], None)
    check("--check: one --check run each, nothing deferred", all(calls.count(f"{row} --tool-dir {tool} --check") == 1 for row in HL) and "NOT applied" not in text and not asked, (calls, asked))
    code, text, calls = run_main(["--tool-dir", tool, "--site-packages", "/sp/x"], None)
    check("--site-packages: applied for real", all(f"{row} --tool-dir {tool} --site-packages /sp/x" in calls for row in HL) and "NOT applied" not in text and not asked, (calls, asked))
    group("cannot tell: a patch whose --check fails is reported as failing, not as deferred")
    code, text, calls = run_main(["--tool-dir", tool], None, modes={hl_row: "exit3"})
    check("reported", f"[omnigent-apply-patches] {hl_row}: exit status 3" in text and f"{hl_row}: NOT applied" not in text, text)
    group("a host in the list: deferred with its pid; an empty list (no host): the patch is just run, not --check first")
    code, text, calls = run_main(["--tool-dir", tool], [host])
    check("deferred", "NOT applied now" in text and f"(pid {host})" in text and "cannot tell" not in text, text)
    code, text, calls = run_main(["--tool-dir", tool], [])
    check("no host: run for real", all(f"{row} --tool-dir {tool}" in calls for row in HL) and "NOT applied" not in text, (calls, text))
finally:
    os.path.isdir, subprocess.run, os.listdir, mod.PS_COMMANDS = real_isdir, real_run, real_listdir, saved_commands

# ---- roots_to_watch
group("roots_to_watch honours PI_AGENT_HOME")
os.environ.pop("PI_AGENT_HOME", None)
roots = mod.roots_to_watch(["/a/b"])
check("unscoped: --tool-dir first, then the default roots", roots == ["/a/b", *mod.DEFAULT_ROOTS], roots)
os.environ["PI_AGENT_HOME"] = "/p/home"
check("scoped: only the roots under PI_AGENT_HOME", mod.roots_to_watch(["/p/home/x/tool", "/other/tool"]) == ["/p/home/x/tool"])
check("scoped: a sibling that merely starts with the same letters is not under it", mod.roots_to_watch(["/p/home2/tool"]) == [])

failed = False
for label, problems in results:
    if label.startswith("SKIP "):
        print(label)
    elif problems:
        failed = True
        print("FAIL " + label + " -- " + "; ".join(str(p) for p in problems))
    else:
        print("PASS " + label)
sys.exit(1 if failed else 0)
PYEOF
  if [ -n "${host:-}" ]; then
    out="$(PI_AGENT_HOME="$pah" "$PY" -I -B "$WORK/c/unit/unit_step.py" "$STEP" "$c" "$tool" "$host" "$(printf '%s\n' "$HL" | sed -n 1p)" "$WORK/c/unit" 2>&1)"; rc=$?
    seen=0; failed=0
    while IFS= read -r line; do
      case "$line" in
        "PASS "*) seen=$((seen + 1)); ok "in-process: ${line#PASS }";;
        "SKIP "*) skip "in-process: ${line#SKIP }";;
        "FAIL "*) seen=$((seen + 1)); failed=$((failed + 1)); no "in-process: ${line#FAIL }";;
      esac
    done <<EOF
$out
EOF
    # (a group that fails is reported above; this is for a script that crashed or did not run all of its groups)
    { [ "$failed" -gt 0 ] || { [ "$rc" = 0 ] && [ "$seen" -ge 12 ]; }; } || no "in-process checks of the step: the script crashed or ran fewer than 12 groups (status $rc, $seen groups)" "$(printf '%s\n' "$out" | tail -5)"
    stop_host "$host"
  else
    skip "in-process checks: the fake host did not start"
  fi
fi

echo "D. the real patches through the step on a 0.23.0 tree"
d="$WORK/d"; pah="$d/pah"; tool="$pah/data/omnigent-plugin/uv/tools/omnigent"; mktree "$tool"; sp="$tool/lib/python3.12/site-packages"
ANT=harnesses/antigravity_native
# What each of the eleven files the five patches change is after all of them (the same bytes tests/omnigent-patch-composition.sh
# pins, and the tests of the single patches record for their own files), and bridge.py after the onboarding patch alone.
FINAL="$ANT/bridge.py:b8bdda5d254176badd49644c3e50fa5f5e2fc7c8923e37b86f93251b6fb98bc9
$ANT/models.py:50b86826bcee1db7ee4e3636f5a10f03287d840d94bbe600adb73ceb02aa1082
$ANT/rpc.py:d709fa95cb01ad1574c6012c7f390d3294fe4e91022cb0e38fe1161317d50797
harness_plugins.py:162208ab1802c363f94c0e7adbe411536d3589e0f7d32ef1ef215aaf3d239f7b
host/connect.py:cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c
runner/app.py:c1ae1039ae368640de13bc8f949c0bdce4a7a32530d43dacb08691d63fbc1690
runner/model_option_routes.py:64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972
runner/native_controls.py:474d7c26c048efa5d1bc4633f4ceff2e4d6241d5a9c075e0a5e897c766c71f16
runner/native/orchestration.py:bd73a6d928bd14a27e89121915c01f79f427710c9fe1cf8d9055d9f855171ead
runner/resource_routes.py:f8def5a1d77c957e3ee2b7fb2e631129ebe1b0026b0ec34323ed410c6cc5d5be
harnesses/pi_native/credentials.py:b202f315d3535c43f201727134fb4d8c895f3cc02a23ad3cd0d6f89d18b7a9ae"
BRIDGE_ONBOARDING_ONLY=66ab6d9a1b316828dc0ebc8afa14b341a803d11f69882b123ea6bf17ae1690e0
is_final() {  # is_final <site-packages>: every one of the eleven files is the pinned final bytes; prints the ones that are not
  local line f want bad=""
  while IFS= read -r line; do
    f="${line%%:*}"; want="${line#*:}"
    [ "$(sha256_file "$1/omnigent/$f")" = "$want" ] || bad="$bad $f"
  done <<EOF
$FINAL
EOF
  [ -z "$bad" ] || { printf '%s' "$bad"; return 1; }
}
dstep() { PI_AGENT_HOME="$pah" "$PY" -I -B "$STEP" "$@" 2>&1; }
# The pipelines below end in grep >/dev/null, not grep -q: under pipefail an early-exiting grep -q can SIGPIPE the grep before it (same as code_of further down).
before="$(snap "$sp")"
out="$(dstep --tool-dir "$tool" --check)"; rc=$?
n="$(printf '%s\n' "$out" | grep -c 'needs the patch')"
case "$out" in *"omnigent-model-options-patch] "*"needs the patch"*"omnigent-agy-onboarding-patch] "*"needs the patch"*"omnigent-agy-model-switch-patch] "*"needs the patch (6 files"*"omnigent-agy-rpc-port-patch] "*"needs the patch"*"omnigent-agy-instructions-patch] "*"needs the patch (5 of 5 files"*) [ "$rc" = 0 ] && [ "$n" = 5 ] && [ "$(snap "$sp")" = "$before" ] && ok "--check on the stock tree: all five patches say they need the patch (6 files for the model switch, 5 for the instructions), nothing is written, exit 0";; *) no "--check on the stock tree" "rc=$rc $out";; esac
case "$out" in *"has no --check"*) no "a patch is said to have no --check, but every row has it" "$out";; *) ok "... and no patch is left out of --check mode";; esac
out="$(dstep --tool-dir "$tool")"; rc=$?
bad=""; for p in omnigent-model-options-patch omnigent-agy-onboarding-patch omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
  printf '%s\n' "$out" | grep "^\[$p\] " | grep -v 'already patched' | grep 'patched' >/dev/null || bad="$bad $p"; done
first="$(printf '%s\n' "$out" | grep -n '^\[omnigent-model-options-patch\] ' | head -1 | cut -d: -f1)"; last="$(printf '%s\n' "$out" | grep -n '^\[omnigent-agy-instructions-patch\] ' | tail -1 | cut -d: -f1)"
[ "$rc" = 0 ] && [ -z "$bad" ] && [ -n "$first" ] && [ "$first" -lt "$last" ] && ok "the real run, in the table's order: all five patch the tree (the model-options patch has a recipe for 0.23.0 too)" || no "the real run" "rc=$rc not patched:$bad
$out"
bad="$(is_final "$sp")"; [ -z "$bad" ] && ok "... and every one of the eleven files is the pinned final bytes (bridge.py has the changes of three patches, app.py those of two)" || no "the real run: bytes" "$bad"
snapshot="$(snap "$sp")"; out="$(dstep --tool-dir "$tool" --strict)"; rc=$?
bad=""; for p in omnigent-model-options-patch omnigent-agy-onboarding-patch omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
  printf '%s\n' "$out" | grep "^\[$p\] .*already patched" >/dev/null || bad="$bad $p"; done
[ "$rc" = 0 ] && [ -z "$bad" ] && [ "$(snap "$sp")" = "$snapshot" ] && ok "a second run with --strict: all five say already patched, nothing changes, exit 0 (no patch reports a file it does not know)" || no "the second run" "rc=$rc not 'already patched':$bad $out"
# a host runs while the three host_loaded patches have not been written yet
d2="$WORK/d2"; pah="$d2/pah"; tool="$pah/data/omnigent-plugin/uv/tools/omnigent"; mktree "$tool"; sp="$tool/lib/python3.12/site-packages"
if start_host "$tool"; then
  host="$LASTHOST"
  out="$(dstep --tool-dir "$tool")"; rc=$?
  bad=""; for p in omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
    case "$out" in *"$p.py: NOT applied now -- Omnigent is running from this install (pid $host)."*) ;; *) bad="$bad $p";; esac
  done
  [ -z "$bad" ] && ok "a host runs: the model-switch, rpc-port and instructions patches are NOT written, and each message names the host" || no "real deferral" "rc=$rc missing:$bad $out"
  [ ! -e "$sp/omnigent/$ANT/models.py" ] && [ ! -e "$sp/omnigent/runner/app.py.orig" ] && [ ! -e "$sp/omnigent/$ANT/rpc.py.orig" ] && [ ! -e "$sp/omnigent/runner/native/orchestration.py.orig" ] \
    && [ ! -e "$sp/omnigent/harness_plugins.py.orig" ] && [ ! -e "$sp/omnigent/runner/resource_routes.py.orig" ] \
    && [ "$(sha256_file "$sp/omnigent/runner/app.py")" = "$(sha256_file "$FIX/omnigent/runner/app.py")" ] \
    && [ "$(sha256_file "$sp/omnigent/$ANT/rpc.py")" = "$(sha256_file "$FIX/rpc.py")" ] \
    && [ "$(sha256_file "$sp/omnigent/harness_plugins.py")" = "$(sha256_file "$FIX/harness_plugins.py")" ] \
    && ok "... none of their files was touched (no models.py, app.py, rpc.py, orchestration.py, resource_routes.py and harness_plugins.py are the release's, no .orig)" || no "files were written under a running host"
  [ "$(sha256_file "$sp/omnigent/$ANT/bridge.py")" = "$BRIDGE_ONBOARDING_ONLY" ] && [ "$(sha256_file "$sp/omnigent/harnesses/pi_native/credentials.py")" = b202f315d3535c43f201727134fb4d8c895f3cc02a23ad3cd0d6f89d18b7a9ae ] \
    && ok "... while the two patches that are not host_loaded were applied (bridge.py has the onboarding change only; the Pi model picker is patched)" || no "the patches that are not host_loaded under a running host" "$(sha256_file "$sp/omnigent/$ANT/bridge.py")"
  stop_host "$host"
  out="$(dstep --tool-dir "$tool" --strict)"; rc=$?
  bad="$(is_final "$sp")"
  [ "$rc" = 0 ] && [ -z "$bad" ] && ok "the host has stopped: the next run applies the three, and the tree is the final one (--strict, exit 0)" || no "the run after the host stopped" "rc=$rc not final:$bad $out"
else
  skip "a host while the three host_loaded patches are written: the fake host did not start"
fi

# The Omnigent that a 0.2.18 host still runs at the first start after the upgrade: 0.16.0, before the plugin replaces it. The new start
# script runs the same step over it. It must apply what 0.16.0 has (the Pi picker and the first-run patch, which are not host_loaded),
# say SKIPPING and write nothing for the three patches that were read against 0.23.0 only, and exit 0 -- also while the old host runs.
mktree016() {  # mktree016 <tool dir>: a 0.16.0 site-packages with the two files whose patches know 0.16.0 (the committed 0.16.0 fixtures)
  local sp="$1/lib/python3.12/site-packages"
  mkdir -p "$sp/omnigent-0.16.0.dist-info" "$sp/omnigent/harnesses/pi_native" "$sp/omnigent/$ANT"
  printf 'Metadata-Version: 2.1\nName: omnigent\nVersion: 0.16.0\n' > "$sp/omnigent-0.16.0.dist-info/METADATA"
  cp "$FIX/../omnigent-0.16.0-pi_native-credentials.py" "$sp/omnigent/harnesses/pi_native/credentials.py"
  cp "$FIX/../agy-bridge-0.16.0-excerpt.py" "$sp/omnigent/$ANT/bridge.py"
}
d3="$WORK/d3"; pah="$d3/pah"; tool="$pah/data/omnigent-plugin/uv/tools/omnigent"; mktree016 "$tool"; sp="$tool/lib/python3.12/site-packages"
CRED016="$(sha256_file "$FIX/../omnigent-0.16.0-pi_native-credentials.py")"; BRIDGE016="$(sha256_file "$FIX/../agy-bridge-0.16.0-excerpt.py")"
out="$(dstep --tool-dir "$tool" --check)"; rc=$?
case "$out" in *"omnigent-agy-onboarding-patch] "*"needs the patch"*) n=ok;; *) n="";; esac
bad=""; for p in omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
  printf '%s\n' "$out" | grep "^\[$p\] " | grep 'SKIPPING' >/dev/null || bad="$bad $p"; done
[ "$rc" = 0 ] && [ -n "$n" ] && [ -z "$bad" ] && [ "$(sha256_file "$sp/omnigent/harnesses/pi_native/credentials.py")" = "$CRED016" ] \
  && ok "0.16.0, --check: the first-run patch needs the patch, the three patches of 0.23.0 say SKIPPING, nothing is written, exit 0" || no "--check on 0.16.0" "rc=$rc not SKIPPING:$bad $out"
out="$(dstep --tool-dir "$tool")"; rc=$?
printf '%s\n' "$out" | grep "^\[omnigent-model-options-patch\] " | grep -v 'already patched' | grep 'patched' >/dev/null && m1=ok || m1=""
printf '%s\n' "$out" | grep "^\[omnigent-agy-onboarding-patch\] " | grep -v 'already patched' | grep 'patched' >/dev/null && m2=ok || m2=""
bad=""; for p in omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
  printf '%s\n' "$out" | grep "^\[$p\] " | grep 'SKIPPING' >/dev/null || bad="$bad $p"; done
[ "$rc" = 0 ] && [ -n "$m1" ] && [ -n "$m2" ] && [ -z "$bad" ] && ok "0.16.0, the real run: the Pi picker and the first-run patch are applied, the other three say SKIPPING, exit 0" || no "the real run on 0.16.0" "rc=$rc model-options=$m1 onboarding=$m2 not SKIPPING:$bad $out"
[ "$(sha256_file "$sp/omnigent/harnesses/pi_native/credentials.py.orig")" = "$CRED016" ] && [ "$(sha256_file "$sp/omnigent/$ANT/bridge.py.orig")" = "$BRIDGE016" ] \
  && [ "$(sha256_file "$sp/omnigent/harnesses/pi_native/credentials.py")" != "$CRED016" ] && [ "$(sha256_file "$sp/omnigent/$ANT/bridge.py")" != "$BRIDGE016" ] \
  && [ -z "$(find "$sp" -type f ! -name credentials.py ! -name 'credentials.py.orig' ! -name bridge.py ! -name 'bridge.py.orig' ! -path '*dist-info*' | head -1)" ] \
  && ok "... both files changed with a pristine .orig each, and nothing else was created (no models.py, no file of the 0.23.0 patches)" || no "the files after the real run on 0.16.0" "$(find "$sp" -type f | sort | tr '\n' ' ')"
snapshot="$(snap "$sp")"; out="$(dstep --tool-dir "$tool")"; rc=$?
bad=""; for p in omnigent-model-options-patch omnigent-agy-onboarding-patch; do printf '%s\n' "$out" | grep "^\[$p\] .*already patched" >/dev/null || bad="$bad $p"; done
for p in omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do printf '%s\n' "$out" | grep "^\[$p\] " | grep 'SKIPPING' >/dev/null || bad="$bad $p"; done
[ "$rc" = 0 ] && [ -z "$bad" ] && [ "$(snap "$sp")" = "$snapshot" ] && ok "a second run on 0.16.0: 'already patched' twice, SKIPPING three times, nothing changes, exit 0" || no "the second run on 0.16.0" "rc=$rc $bad $out"
# the old host runs (a Mac, or a host the service did not take down): the same, and not a word about deferring
d4="$WORK/d4"; pah="$d4/pah"; tool="$pah/data/omnigent-plugin/uv/tools/omnigent"; mktree016 "$tool"; sp="$tool/lib/python3.12/site-packages"
if start_host "$tool"; then
  host="$LASTHOST"
  out="$(dstep --tool-dir "$tool")"; rc=$?
  printf '%s\n' "$out" | grep "^\[omnigent-model-options-patch\] " | grep -v 'already patched' | grep 'patched' >/dev/null && m1=ok || m1=""
  printf '%s\n' "$out" | grep "^\[omnigent-agy-onboarding-patch\] " | grep -v 'already patched' | grep 'patched' >/dev/null && m2=ok || m2=""
  bad=""; for p in omnigent-agy-model-switch-patch omnigent-agy-rpc-port-patch omnigent-agy-instructions-patch; do
    printf '%s\n' "$out" | grep "^\[$p\] " | grep 'SKIPPING' >/dev/null || bad="$bad $p"; done
  case "$out" in *"NOT applied now"*) bad="$bad deferred";; esac
  [ "$rc" = 0 ] && [ -n "$m1" ] && [ -n "$m2" ] && [ -z "$bad" ] && ok "0.16.0 under a running host: the two patches that are not host_loaded are applied as in 0.2.18, the three others say SKIPPING and nothing is reported as deferred" || no "0.16.0 under a running host" "rc=$rc model-options=$m1 onboarding=$m2 $bad $out"
  stop_host "$host"
else
  skip "0.16.0 under a running host: the fake host did not start"
fi

echo "E. the wiring"
bash -n "$START" && ok "pi-web-start.sh parses" || no "pi-web-start.sh syntax error"
bash -n "$INSTALL" && ok "install.sh parses" || no "install.sh syntax error"
"$PY" -I -B - "$INSTALL" "$LIST" <<'PYEOF' && ok "install.sh's wire loop installs the step and every row of the table, all BEFORE pi-web-rotate-preview.mjs and pi-web-start.sh (a half-finished install never has a start script that calls what is not there)" || no "install.sh's wire loop does not match the table"
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
loop = [l for l in lines if l.lstrip().startswith("for f in ") and "pi-web-start.sh" in l]
assert len(loop) == 1, loop
words = [w.rstrip(";") for w in loop[0].split()]
names = [row.split("\t")[0] for row in sys.argv[2].splitlines()] + ["omnigent-apply-patches.py"]
for name in names:
    assert words.count(name) == 1, f"{name} must be in the loop exactly once"
    assert words.index(name) < words.index("pi-web-rotate-preview.mjs") < words.index("pi-web-start.sh"), name
PYEOF
code_of() { grep -v '^[[:space:]]*\(#\|//\|\*\|/\*\)' "$1"; }
# (grep >/dev/null, not grep -q: with pipefail, grep -q leaving at the first match can kill code_of with SIGPIPE.)
[ "$(code_of "$START" | grep -c -- '-patch\.py')" = 0 ] && code_of "$START" | grep 'omnigent-apply-patches\.py' >/dev/null && ok "pi-web-start.sh: its code calls the step and names no patch (the table is the one list)" || no "pi-web-start.sh names a patch directly, or does not call the step"
[ "$(code_of "$HOOK" | grep -v '^[[:space:]]*$' | grep -c -- '-patch\.py')" = 0 ] && grep -q 'omnigent-apply-patches\.py' "$HOOK" && grep -q "'--running-host', 'ignore'" "$HOOK" && ok "the plugin hook: its code calls the step with --running-host ignore and names no patch" || no "the plugin hook names a patch directly, or lacks --running-host ignore"
BLOCK="$(sed -n '/^# omnigent-patches: begin/,/^# omnigent-patches: end/p' "$START")"
if [ -z "$BLOCK" ]; then no "pi-web-start.sh has no begin/end markers around the patch block"
else
  e="$WORK/e"; PAH="$e/pah"; mkdir -p "$PAH/bin" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin"
  cat > "$PAH/bin/omnigent-apply-patches.py" <<'PYEOF'
import os, sys
with open(os.environ["STUB_OUT"], "w") as handle:
    handle.write("\n".join(sys.argv[1:]) + "\n")
print("[stub] one"); print("[stub] two")
sys.exit(int(os.environ.get("STUB_EXIT", "0")))
PYEOF
  ln -s "$PYABS" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  { echo 'set -euo pipefail'; echo 'log() { echo "LOG: $*"; }'; printf '%s\n' "$BLOCK"; echo 'echo BLOCK_DONE'; } > "$e/run.sh"
  out="$(HOME="$e/home" PI_AGENT_HOME="$PAH" STUB_OUT="$e/args" bash "$e/run.sh" 2>&1)"
  [ "$out" = "LOG: [stub] one
LOG: [stub] two
BLOCK_DONE" ] && ok "the start-script block runs the step under the tool's interpreter and logs every line it prints" || no "the start-script block" "$out"
  [ "$(cat "$e/args")" = "--tool-dir
$PAH/data/omnigent-plugin/uv/tools/omnigent" ] && ok "... with --tool-dir <PI_AGENT_HOME>/data/omnigent-plugin/uv/tools/omnigent and no other argument" || no "the block's arguments" "$(cat "$e/args")"
  out="$(HOME="$e/home" PI_AGENT_HOME="$PAH" STUB_OUT="$e/args" STUB_EXIT=1 bash "$e/run.sh" 2>&1)"
  case "$out" in *BLOCK_DONE) ok "... a step that fails does not stop the service from starting (set -e and pipefail are on)";; *) no "a failing step stopped the block" "$out";; esac
  rm -f "$e/args" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  out="$(HOME="$e/home" PI_AGENT_HOME="$PAH" STUB_OUT="$e/args" bash "$e/run.sh" 2>&1)"
  [ "$out" = "BLOCK_DONE" ] && [ ! -e "$e/args" ] && ok "... and nothing runs while the plugin has not installed omnigent yet" || no "block without a tool interpreter" "$out"
  rm -f "$PAH/bin/omnigent-apply-patches.py"; ln -s "$PYABS" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  out="$(HOME="$e/home" PI_AGENT_HOME="$PAH" STUB_OUT="$e/args" bash "$e/run.sh" 2>&1)"
  [ "$out" = "BLOCK_DONE" ] && ok "... or while the step file is not installed (an older install)" || no "block without the step" "$out"
fi

# `pi-web-start.sh --omnigent-patches`, the Linux unit's ExecStartPre= (install.sh): the step and nothing else, and exit 0,
# so that systemd starts the connection service, which starts the host, only after the step has ended.
f="$WORK/f"; PAH="$f/pah"; mkdir -p "$PAH/bin" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin"
cp "$HERE/rootfs/bin/pi-agent-env.sh" "$PAH/bin/"
cat > "$PAH/bin/omnigent-apply-patches.py" <<'STUBEOF'
import os, sys
with open(os.environ["STUB_OUT"], "w") as handle:
    handle.write("\n".join(sys.argv[1:]) + "\n")
print("[stub] one")
sys.exit(int(os.environ.get("STUB_EXIT", "0")))
STUBEOF
ln -s "$PYABS" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
start_only() { env -i PATH=/usr/bin:/bin LANG=C.UTF-8 PI_AGENT_HOME="$PAH" STUB_OUT="$f/args" "$@" bash "$START" --omnigent-patches 2>&1; }
mkdir -p "$PAH/home/.pi/agent/skills"   # a real folder: a whole start moves what is in it and leaves a link
out="$(start_only)"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "[pi-web] [stub] one" ] && ok "pi-web-start.sh --omnigent-patches runs the step under the tool's interpreter, logs what it prints, and exits 0" || no "--omnigent-patches" "rc=$rc $out"
[ "$(cat "$f/args" 2>/dev/null)" = "--tool-dir
$PAH/data/omnigent-plugin/uv/tools/omnigent" ] && ok "... with the same arguments as the block in a whole start" || no "--omnigent-patches: the step's arguments" "$(cat "$f/args" 2>&1)"
[ -d "$PAH/home/.pi/agent/skills" ] && [ ! -L "$PAH/home/.pi/agent/skills" ] && ok "... and does nothing else of the start (the skills folder is not moved, Pi Web is not looked for)" || no "--omnigent-patches went on with the start" "$(ls -la "$PAH/home/.pi/agent" 2>&1 | tr '\n' ' ')"
out="$(start_only STUB_EXIT=1)"; rc=$?
[ "$rc" = 0 ] && [ "$out" = "[pi-web] [stub] one" ] && ok "... a step that fails still exits 0 (the unit's \"-\" would allow it, and the start itself never fails on the step either)" || no "--omnigent-patches with a failing step" "rc=$rc $out"
rm -f "$f/args" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
out="$(start_only)"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && [ ! -e "$f/args" ] && ok "... and with no tool interpreter yet (the plugin has not installed Omnigent) it does nothing and exits 0" || no "--omnigent-patches without a tool interpreter" "rc=$rc $out"
ln -s "$PYABS" "$PAH/data/omnigent-plugin/uv/tools/omnigent/bin/python"
out="$(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 PI_AGENT_HOME="$PAH" STUB_OUT="$f/args" bash "$START" --no-omnigent-patches 2>&1)"; rc=$?
case "$out" in
  "[pi-web] the Omnigent patch step ran before this start"*"migrating existing skills"*"cannot find pi-web.js"*)
    [ "$rc" = 127 ] && [ ! -e "$f/args" ] && [ -L "$PAH/home/.pi/agent/skills" ] \
      && ok "pi-web-start.sh --no-omnigent-patches, the unit's ExecStart=: the step does not run again, and the start goes on (the skills folder moved, then no Pi Web here: exit 127)" \
      || no "--no-omnigent-patches" "rc=$rc args:$(cat "$f/args" 2>&1)";;
  *) no "--no-omnigent-patches" "rc=$rc $out";;
esac
rm -rf "${PAH:?}/home/.pi"; mkdir -p "$PAH/home/.pi/agent/skills"
out="$(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 PI_AGENT_HOME="$PAH" STUB_OUT="$f/args" bash "$START" 2>&1)"; rc=$?
case "$out" in
  "[pi-web] [stub] one"*"migrating existing skills"*"cannot find pi-web.js"*)
    [ "$rc" = 127 ] && [ -L "$PAH/home/.pi/agent/skills" ] && ok "the control: with no argument (launchd, no systemd, an older unit) the same script runs the step and goes on with the start (exit 127: no Pi Web here)" || no "the control: a whole start" "rc=$rc";;
  *) no "the control: a whole start" "rc=$rc $out";;
esac

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
