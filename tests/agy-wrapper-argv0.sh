#!/usr/bin/env bash
# The managed agy wrapper must leave the pinned binary running with the wrapper's own path as argv[0]
# ("<install>/bin/agy"): Omnigent finds the agy it launched with `pgrep -f bin/agy`, and the release path
# ("<install>/clis/antigravity/current/agy") does not match it. A copy of `sleep` stands in for agy because an
# ELF keeps the argv[0] it is exec'd with, which a script run through its #! line would not.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
WRAPPER="$HERE/rootfs/bin/agy"
pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
no() { fail=$((fail+1)); echo "  FAIL  $1"; if [ -n "${2:-}" ]; then printf '%s\n' "$2" | head -6 | sed 's/^/        /'; fi; }
W="$(cd "$(mktemp -d)" && pwd -P)"
pids=""
cleanup() { for p in $pids; do kill "$p" 2>/dev/null || true; done; rm -rf "$W"; }
trap cleanup EXIT

if command -v sha256sum >/dev/null 2>&1; then sha_of() { sha256sum "$1" | awk '{print $1}'; }; else sha_of() { shasum -a 256 "$1" | awk '{print $1}'; }; fi
PA="$W/pa"; REL="$PA/clis/antigravity"
mkdir -p "$PA/bin" "$REL/v1" "$W/home"
cp "$WRAPPER" "$PA/bin/agy"; chmod 755 "$PA/bin/agy"
cp "$(command -v sleep)" "$REL/v1/agy"; chmod 755 "$REL/v1/agy"
ln -s v1 "$REL/current"
sha_of "$REL/v1/agy" > "$REL/v1/sha256"

# Wait until $1 (a pid) is running the "agy" binary rather than the bash wrapper; print its command line.
args_when_exec() {
  local pid="$1" i comm
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    comm="$(ps -o comm= -p "$pid" 2>/dev/null | sed 's#.*/##')"
    [ "$comm" = agy ] && break
    sleep 0.2
  done
  ps -o args= -p "$pid" 2>/dev/null | sed 's/^ *//'
}

echo "== A. the wrapper keeps its own path as argv[0]"
bash -n "$WRAPPER" && ok "wrapper parses" || no "wrapper parses"
HOME="$W/home" "$PA/bin/agy" 300 & pid=$!; pids="$pids $pid"
got="$(args_when_exec "$pid")"
[ "$got" = "$PA/bin/agy 300" ] && ok "the running binary shows '<install>/bin/agy 300' (argv[0] = the wrapper, argument kept)" \
  || no "the running binary shows '<install>/bin/agy 300'" "got: $got"
if pgrep -f 'bin/agy' | grep -qx "$pid"; then ok "pgrep -f bin/agy finds it (what Omnigent runs)"; else no "pgrep -f bin/agy finds it" "pgrep says: $(pgrep -f 'bin/agy' | tr '\n' ' ')"; fi
[ "$(ps -o comm= -p "$pid" | sed 's#.*/##')" = agy ] && ok "its process name is still agy" || no "its process name is still agy"

echo "== B. control: started the way the old wrapper did (exec of the release path), pgrep does not see it"
( exec "$REL/v1/agy" 300 ) & pid2=$!; pids="$pids $pid2"
got2="$(args_when_exec "$pid2")"
[ "$got2" = "$REL/v1/agy 300" ] && ok "the old way shows the release path" || no "the old way shows the release path" "got: $got2"
if pgrep -f 'bin/agy' | grep -qx "$pid2"; then no "control must NOT match bin/agy (this is the bug)"; else ok "control is not matched by pgrep -f bin/agy (the bug the change fixes)"; fi

echo "== C. everything else the wrapper did still holds"
HOME="$W/home" "$PA/bin/agy" 0; rc=$?
[ "$rc" = 0 ] && ok "exit status 0 passes through" || no "exit status 0 passes through" "rc=$rc"
HOME="$W/home" "$PA/bin/agy" not-a-number >/dev/null 2>&1; rc=$?
[ "$rc" != 0 ] && ok "a failing run's exit status passes through (rc=$rc)" || no "a failing run's exit status passes through"
out="$(env -u HOME "$PA/bin/agy" 0 2>&1)"; rc=$?
{ [ "$rc" != 0 ] && case "$out" in *"requires caller HOME"*) true;; *) false;; esac; } && ok "still refuses to run without HOME" || no "still refuses to run without HOME" "rc=$rc $out"
cp "$REL/v1/sha256" "$REL/v1/sha256.good"; echo 0000 > "$REL/v1/sha256"
out="$(HOME="$W/home" "$PA/bin/agy" 0 2>&1)"; rc=$?
{ [ "$rc" != 0 ] && case "$out" in *"managed agy changed"*) true;; *) false;; esac; } && ok "still refuses a binary whose hash does not match" || no "still refuses a mismatched binary" "rc=$rc $out"
cp "$REL/v1/sha256.good" "$REL/v1/sha256"

echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
