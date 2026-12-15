#!/usr/bin/env bash
# Offline tests for the scoped Node archive and preservation of existing data.
set -euo pipefail
TEST_REPO="$(cd "$(dirname "$0")/.." && pwd)"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert() { if ! "$@"; then fail "assertion: $*"; fi; }
. "$TEST_REPO/lib/pins.sh"
assert test "$PIN_NODE_BASE_URL" = https://nodejs.org/dist/v22.23.4
assert test "$PIN_NODE_SHA256_darwin_arm64" = 037650d0839f457747396f052073fb48333d31bf5abd3c98b74da20d89ebb1ad
assert test "$PIN_NODE_SHA256_darwin_x64" = f42abca7aaac61efc57d49fb42ea84fc53bbeba9a749cb03a291ce6e4e7a69c1
assert test "$PIN_NODE_SHA256_linux_arm64" = 6287aa46b6c375d816e63ae66d024fbbfd70404825aabdfdf898a970871d2f4b
assert test "$PIN_NODE_SHA256_linux_x64" = 1805bcd35e6815559bd2eb97db438d3fdb0eb3a5e6a977b7c1badca76337e9ce

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/node-sha256.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/payload/bin"
cat > "$TEST_DIR/payload/bin/node" <<'NODE'
#!/usr/bin/env bash
printf 'new executed\n' >> "$NODE_TEST_RUNS"
printf 'v22.23.4\n'
NODE
printf '#!/usr/bin/env bash\nexit 0\n' > "$TEST_DIR/payload/bin/npm"
chmod +x "$TEST_DIR/payload/bin/node" "$TEST_DIR/payload/bin/npm"
tar -cJf "$TEST_DIR/fixture.tar.xz" -C "$TEST_DIR" payload
. "$TEST_REPO/lib/common.sh"
NODE_TEST_SHA="$(sha256_of "$TEST_DIR/fixture.tar.xz")"
export NODE_TEST_SHA

seed_old() {
  mkdir -p "$1/node/bin"
  cat > "$1/node/bin/node" <<'NODE'
#!/usr/bin/env bash
printf 'old executed\n' >> "$NODE_TEST_RUNS"
exit 99
NODE
  chmod +x "$1/node/bin/node"
  printf 'keep old install\n' > "$1/node/sentinel"
}

# What 0.2.17 and earlier leave behind: a working Node of the version that is still pinned, and no receipt.
seed_legacy() {
  mkdir -p "$1/node/bin" "$1/node/lib/node_modules/npm"
  cat > "$1/node/bin/node" <<'NODE'
#!/usr/bin/env bash
printf 'legacy executed\n' >> "$NODE_TEST_RUNS"
printf 'v22.23.4\n'
NODE
  printf '#!/usr/bin/env bash\nexit 0\n' > "$1/node/bin/npm"
  chmod +x "$1/node/bin/node" "$1/node/bin/npm"
  printf 'keep old install\n' > "$1/node/sentinel"
}
# Names, file contents and link targets; not times, because taking the lock touches the install directory.
snapshot() { (cd "$1" || exit; find . -print | LC_ALL=C sort; find . -type f -exec cksum {} + | LC_ALL=C sort; find . -type l -exec readlink {} \; | LC_ALL=C sort); }

# Only transport and the fixture pin are substituted. The real stage, checksum,
# extraction, receipts, activation and cleanup run on private test directories.
run_node() (
  export PI_AGENT_HOME="$1" NODE_TEST_RUNS="$TEST_DIR/runs" NODE_TEST_CURL="$TEST_DIR/curl" NODE_TEST_TAR="$TEST_DIR/tar"
  local test_os="$2" test_arch="$3" mode="${4:-good}" pin
  . "$TEST_REPO/install.sh"
  OS="$test_os"; ARCH="$test_arch"
  case "$test_os" in macos) pin=darwin ;; linux|wsl) pin=linux ;; *) pin=unknown ;; esac
  pin="PIN_NODE_SHA256_${pin}_${test_arch}"
  case "$mode" in
    badhash) printf -v "$pin" '%064d' 0 ;;
    missing) printf -v "$pin" '%s' '' ;;
    *) printf -v "$pin" '%s' "$NODE_TEST_SHA" ;;
  esac
  unset PI_AGENT_ASSET_CACHE
  if [ "$mode" = badcache ]; then
    mkdir -p "$TEST_DIR/cache"
    cp "$TEST_DIR/fixture.tar.xz" "$TEST_DIR/cache/node.tar.xz"
    printf 'corrupt' >> "$TEST_DIR/cache/node.tar.xz"
    export PI_AGENT_ASSET_CACHE="$TEST_DIR/cache"
  fi
  curl() {
    local arg out="" url=""
    while [ "$#" -gt 0 ]; do
      arg="$1"; shift
      case "$arg" in -o) out="$1"; shift ;; https://*) url="$arg" ;; esac
    done
    printf '%s\n' "$url" >> "$NODE_TEST_CURL"
    cp "$TEST_DIR/fixture.tar.xz" "$out"
    if [ "$mode" = corrupt ]; then printf 'corrupt' >> "$out"; fi
    if [ "$mode" = late_package ]; then
      mkdir -p "$PA_NODE_DIR/lib/node_modules/late-tool"
      printf 'late data\n' > "$PA_NODE_DIR/lib/node_modules/late-tool/data"
    fi
    if [ "$mode" = late_command ]; then printf 'late command\n' > "$PA_NODE_DIR/bin/late-tool"; fi
  }
  tar() { printf 'extracted\n' >> "$NODE_TEST_TAR"; command tar "$@"; }
  node_rename_noreplace() {
    case "$mode:$1" in
      failed_move:*/.node-stage.*/new|failed_restore:*/.node-stage.*/new|failed_restore:*/.node-previous/node) return 1 ;;
      unavailable:*) return 1 ;;
      # Deliberately unsafe backend: the disposable probe must reject it.
      unsafe_backend:*) command mv "$@"; return $? ;;
      kill_before:"$PA_NODE_DIR") /bin/sh -c 'kill -KILL "$PPID"'; return 1 ;;
      kill_after:"$PA_NODE_DIR"|kill_activated:*/.node-stage.*/new)
        /bin/bash "$TEST_REPO/lib/node-rename-noreplace.sh" "$@" || return
        /bin/sh -c 'kill -KILL "$PPID"'; return 1 ;;
      inflight_rollback:*/.node-stage.*/new) return 1 ;;
      inflight_backup:"$PA_NODE_DIR"|inflight_activation:*/.node-stage.*/new|inflight_rollback:*/.node-previous/node)
        local control_dir="$TEST_DIR/$mode-control"
        /bin/sh -c 'printf "%s\n" "$PPID" > "$1"' _ "$control_dir/stage-pid"
        NODE_TEST_ENTERED="$control_dir/entered" NODE_TEST_BACKEND_PID="$control_dir/backend-pid" \
          NODE_TEST_RELEASE="$control_dir/release" NODE_TEST_COMPLETE="$control_dir/complete" \
          LD_PRELOAD="$TEST_DIR/inflight-shim.so" /bin/bash "$TEST_REPO/lib/node-rename-noreplace.sh" "$@" &
        local helper_pid=$!
        printf '%s\n' "$helper_pid" > "$control_dir/helper-pid"
        wait "$helper_pid"; return $? ;;
      activate_dir:*/.node-stage.*/new) mkdir "$2"; printf 'external\n' > "$2/external" ;;
      activate_symlink:*/.node-stage.*/new) ln -s "$TEST_DIR/race-target" "$2" ;;
      rollback_dir:*/.node-stage.*/new|rollback_symlink:*/.node-stage.*/new) return 1 ;;
      rollback_dir:*/.node-previous/node) mkdir "$2"; printf 'external\n' > "$2/external" ;;
      rollback_symlink:*/.node-previous/node) ln -s "$TEST_DIR/race-target" "$2" ;;
      backup_dir:"$PA_NODE_DIR") mkdir "$2"; printf 'external\n' > "$2/external" ;;
      backup_symlink:"$PA_NODE_DIR") ln -s "$TEST_DIR/race-target" "$2" ;;
      after_scan:"$PA_NODE_DIR")
        mkdir -p "$1/lib/node_modules/late-tool"
        printf 'late data\n' > "$1/lib/node_modules/late-tool/data" ;;
    esac
    /bin/bash "$TEST_REPO/lib/node-rename-noreplace.sh" "$@"
  }
  if [ "$mode" = shasum ]; then have() { [ "$1" != sha256sum ] && command -v "$1" >/dev/null 2>&1; }; fi
  stage_node
)
reset_logs() { : > "$TEST_DIR/runs"; : > "$TEST_DIR/curl"; : > "$TEST_DIR/tar"; }
count() { wc -l < "$1" | tr -d ' '; }

# Negative controls exercise actual preservation and interruption assertions,
# not a separate example of `set -e`: each must terminate its child with failure.
if [ "${NODE_TEST_NEGATIVE_ASSERT:-0}" = 0 ]; then
  for control in 1 2; do
    if NODE_TEST_NEGATIVE_ASSERT="$control" "${BASH:-/bin/bash}" "$0" > "$TEST_DIR/negative-$control.log" 2>&1; then
      fail "negative control $control did not fail"
    fi
    assert grep -q 'assertion:' "$TEST_DIR/negative-$control.log"
  done
  assert grep -q 'negative interruption control reached' "$TEST_DIR/negative-2.log"
  printf 'PASS negative controls: false preservation and interruption assertions fail\n'
fi

# Exercise simultaneous callers of the actual platform helper. Exactly one
# contender may claim the destination; all others must retain their sources.
mkdir "$TEST_DIR/contenders"
for contender in 1 2 3 4 5 6 7 8; do
  mkdir "$TEST_DIR/contenders/src-$contender"
  printf '%s\n' "$contender" > "$TEST_DIR/contenders/src-$contender/id"
  (
    if /bin/bash "$TEST_REPO/lib/node-rename-noreplace.sh" "$TEST_DIR/contenders/src-$contender" "$TEST_DIR/contenders/target" > /dev/null 2>&1; then
      printf 'won\n' > "$TEST_DIR/contenders/result-$contender"
    else
      printf 'lost\n' > "$TEST_DIR/contenders/result-$contender"
    fi
  ) &
done
wait
winners=0
for contender in 1 2 3 4 5 6 7 8; do
  case "$(cat "$TEST_DIR/contenders/result-$contender")" in
    won) winners=$((winners + 1)); assert test ! -e "$TEST_DIR/contenders/src-$contender"; assert test "$(cat "$TEST_DIR/contenders/target/id")" = "$contender" ;;
    lost) assert test "$(cat "$TEST_DIR/contenders/src-$contender/id")" = "$contender" ;;
    *) fail "missing contender result: $contender" ;;
  esac
done
assert test "$winners" = 1
printf 'PASS concurrent no-replace callers: one winner and seven intact sources\n'

for pair in linux:x64 linux:arm64 wsl:x64 wsl:arm64 macos:x64 macos:arm64; do
  os="${pair%:*}"; arch="${pair#*:}"; install_dir="$TEST_DIR/install-$os-$arch"
  reset_logs; seed_old "$install_dir"
  if run_node "$install_dir" "$os" "$arch" badhash > "$TEST_DIR/run.log" 2>&1; then fail "bad hash accepted: $pair"; fi
  if [ "${NODE_TEST_NEGATIVE_ASSERT:-0}" = 1 ]; then assert test -f "$install_dir/node/DOES_NOT_EXIST"; fi
  assert test -f "$install_dir/node/sentinel"
  assert test ! -s "$TEST_DIR/runs"
  assert test ! -s "$TEST_DIR/tar"
  run_node "$install_dir" "$os" "$arch" good > "$TEST_DIR/run.log" 2>&1 || fail "good install: $pair"
  assert test -f "$install_dir/.node-previous/node/sentinel"
  assert test "$(cat "$install_dir/.node-previous/node/sentinel")" = 'keep old install'
  assert grep -q 'not added to the active prefix or PATH' "$TEST_DIR/run.log"
  assert test ! -e "$install_dir/node/sentinel"
  assert test "$(count "$TEST_DIR/runs")" = 1
  case "$os" in macos) target=darwin ;; *) target=linux ;; esac
  expected="https://nodejs.org/dist/v22.23.4/node-v22.23.4-$target-$arch.tar.xz"
  assert test "$(tail -n 1 "$TEST_DIR/curl")" = "$expected"
  run_node "$install_dir" "$os" "$arch" good > "$TEST_DIR/run.log" 2>&1 || fail "idempotent install: $pair"
  assert test "$(count "$TEST_DIR/runs")" = 1
  assert test "$(count "$TEST_DIR/curl")" = 2
  assert test "$(count "$TEST_DIR/tar")" = 1
  printf 'PASS %s: bad hash preserves data; replacement retains prefix; idempotent\n' "$pair"
done

install_dir="$TEST_DIR/standard-layout"; seed_old "$install_dir"; reset_logs
mkdir -p "$install_dir/node/lib/node_modules/npm/bin" "$install_dir/node/lib/node_modules/corepack/dist"
printf 'npm\n' > "$install_dir/node/lib/node_modules/npm/bin/npm-cli.js"
printf 'corepack\n' > "$install_dir/node/lib/node_modules/corepack/dist/corepack.js"
ln -s ../lib/node_modules/npm/bin/npm-cli.js "$install_dir/node/bin/npm"
ln -s ../lib/node_modules/corepack/dist/corepack.js "$install_dir/node/bin/corepack"
run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1 || fail 'standard Node layout rejected'
assert test -f "$install_dir/.node-previous/node/lib/node_modules/npm/bin/npm-cli.js"
assert test -L "$install_dir/.node-previous/node/bin/npm"
printf 'PASS standard npm and corepack layout can be replaced and retained\n'

for risk in package hidden-package npm-symlink command hidden-command prefix-symlink lib-symlink; do
  install_dir="$TEST_DIR/risk-$risk"; seed_old "$install_dir"; reset_logs
  case "$risk" in
    package) mkdir -p "$install_dir/node/lib/node_modules/user-tool"; printf 'user package\n' > "$install_dir/node/lib/node_modules/user-tool/data" ;;
    hidden-package) mkdir -p "$install_dir/node/lib/node_modules/.custom" ;;
    npm-symlink) mkdir -p "$install_dir/own-npm" "$install_dir/node/lib/node_modules"; ln -s "$install_dir/own-npm" "$install_dir/node/lib/node_modules/npm" ;;
    hidden-command) printf 'mine\n' > "$install_dir/node/bin/.custom" ;;
    command) printf '#!/bin/sh\necho user-command\n' > "$install_dir/node/bin/custom-tool"; chmod +x "$install_dir/node/bin/custom-tool" ;;
    prefix-symlink) mv "$install_dir/node" "$install_dir/actual-node"; ln -s actual-node "$install_dir/node" ;;
    lib-symlink) mkdir "$install_dir/custom-lib"; ln -s "$install_dir/custom-lib" "$install_dir/node/lib" ;;
  esac
  if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail "risk accepted: $risk"; fi
  assert test -f "$install_dir/node/sentinel"
  assert test ! -e "$install_dir/.node-previous"
  assert test ! -s "$TEST_DIR/curl"
  assert test ! -s "$TEST_DIR/runs"
  case "$risk" in
    package) assert test "$(cat "$install_dir/node/lib/node_modules/user-tool/data")" = 'user package' ;;
    hidden-package) assert test -d "$install_dir/node/lib/node_modules/.custom" ;;
    npm-symlink) assert test -L "$install_dir/node/lib/node_modules/npm" ;;
    hidden-command) assert test "$(cat "$install_dir/node/bin/.custom")" = mine ;;
    command) assert test "$("$install_dir/node/bin/custom-tool")" = 'user-command' ;;
    prefix-symlink) assert test -L "$install_dir/node" ;;
    lib-symlink) assert test -L "$install_dir/node/lib" ;;
  esac
  printf 'PASS %s: user tools or ambiguous layout prevent replacement\n' "$risk"
done

# The refusal names everything that is in the way at once, and where the way out is written down.
install_dir="$TEST_DIR/risk-several"; seed_old "$install_dir"; reset_logs
mkdir -p "$install_dir/node/lib/node_modules/@scope/tool"
printf 'x\n' > "$install_dir/node/bin/one"; ln -s ../lib/nowhere "$install_dir/node/bin/two"
printf '#!/bin/sh\n' > "$install_dir/node/bin/npm"; chmod +x "$install_dir/node/bin/npm"   # complete, but not the pinned version
if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail 'several foreign items accepted'; fi
for item in bin/one bin/two lib/node_modules/@scope; do assert grep -qF "$install_dir/node/$item" "$TEST_DIR/run.log"; done
assert grep -q 'docs/NODE-INSTALL-RECOVERY.md' "$TEST_DIR/run.log"
assert test ! -e "$install_dir/.node-install.lock"
printf 'PASS refusal lists every foreign item and the recovery document\n'

# 0.2.17 went on with such an install. So does this stage: it keeps that Node, says so, and changes nothing.
for legacy in tools prefix-symlink lib-symlink retained-copy; do
  install_dir="$TEST_DIR/legacy-$legacy"; seed_legacy "$install_dir"; reset_logs; named=""
  case "$legacy" in
    tools|retained-copy)
      # What Claude Code's own updater and `corepack enable` were seen to leave, dangling links included.
      mkdir -p "$install_dir/node/lib/node_modules/@anthropic-ai/claude-code"
      ln -s ../lib/node_modules/@anthropic-ai/claude-code/cli.js "$install_dir/node/bin/claude"
      ln -s ../lib/node_modules/corepack/dist/pnpm.js "$install_dir/node/bin/pnpm"
      named='node/lib/node_modules/@anthropic-ai node/bin/claude node/bin/pnpm' ;;
    prefix-symlink) mv "$install_dir/node" "$install_dir/actual-node"; ln -s actual-node "$install_dir/node"; named=node ;;
    lib-symlink) mv "$install_dir/node/lib" "$install_dir/custom-lib"; ln -s ../custom-lib "$install_dir/node/lib"; named=node/lib ;;
  esac
  if [ "$legacy" = retained-copy ]; then mkdir -p "$install_dir/.node-previous/node"; fi
  before="$(snapshot "$install_dir")"
  run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1 || fail "legacy install refused: $legacy"
  assert test "$(snapshot "$install_dir")" = "$before"
  assert test ! -s "$TEST_DIR/curl"
  assert grep -q WARN "$TEST_DIR/run.log"
  for item in $named; do assert grep -qF "$install_dir/$item" "$TEST_DIR/run.log"; done
  printf 'PASS legacy %s: the pinned Node in use is kept with a warning, nothing is changed\n' "$legacy"
done
install_dir="$TEST_DIR/legacy-clean"; seed_legacy "$install_dir"; reset_logs
run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1 || fail 'clean legacy install refused'
assert test -f "$install_dir/node/.pi-agent-node-receipt"
assert test -f "$install_dir/.node-previous/node/sentinel"
assert grep -qF "rm -rf '$install_dir/.node-previous'" "$TEST_DIR/run.log"
printf 'PASS legacy clean: refreshed once from the verified archive; the log says how to drop the old copy\n'
install_dir="$TEST_DIR/legacy-late"; seed_legacy "$install_dir"; reset_logs
run_node "$install_dir" linux x64 late_command > "$TEST_DIR/run.log" 2>&1 || fail 'legacy install with a late tool refused'
assert test "$(cat "$install_dir/node/bin/late-tool")" = 'late command'
assert test -f "$install_dir/node/sentinel"
set -- "$install_dir"/.node-*
assert test ! -e "$1"
printf 'PASS legacy late tool: kept after the second scan, no lock, staging or copy left behind\n'
# A receipt that no longer matches means the binary changed after it was verified: its own word does not count.
install_dir="$TEST_DIR/altered-with-tool"; reset_logs
run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1 || fail 'altered fixture install'
printf '#!/bin/bash\necho altered >> "$NODE_TEST_RUNS"\nprintf "v22.23.4\\n"\n' > "$install_dir/node/bin/node"
printf 'x\n' > "$install_dir/node/bin/custom-tool"; reset_logs
if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail 'altered binary with a tool accepted'; fi
assert test ! -s "$TEST_DIR/runs"
assert test -f "$install_dir/node/bin/custom-tool"
printf 'PASS altered binary is neither executed nor kept on its own word\n'

for risk in late_package late_command; do
  install_dir="$TEST_DIR/$risk"; seed_old "$install_dir"; reset_logs
  if run_node "$install_dir" linux x64 "$risk" > "$TEST_DIR/run.log" 2>&1; then fail "late tool accepted: $risk"; fi
  assert test -f "$install_dir/node/sentinel"
  assert test ! -e "$install_dir/.node-previous"
  if [ "$risk" = late_package ]; then
    assert test "$(cat "$install_dir/node/lib/node_modules/late-tool/data")" = 'late data'
  else
    assert test "$(cat "$install_dir/node/bin/late-tool")" = 'late command'
  fi
  printf 'PASS %s: second scan preserves a tool added during download\n' "$risk"
done

install_dir="$TEST_DIR/after-scan"; seed_old "$install_dir"; reset_logs
run_node "$install_dir" linux x64 after_scan > "$TEST_DIR/run.log" 2>&1 || fail 'after-scan fixture failed'
assert test "$(cat "$install_dir/.node-previous/node/lib/node_modules/late-tool/data")" = 'late data'
assert test ! -e "$install_dir/node/lib/node_modules/late-tool"
assert grep -q 'cannot stop other programs' "$TEST_DIR/run.log"
printf 'PASS non-cooperating post-scan write is retained in backup, not kept active\n'

mkdir "$TEST_DIR/race-target"
printf 'unchanged\n' > "$TEST_DIR/race-target/external"
for race in activate_dir activate_symlink rollback_dir rollback_symlink; do
  install_dir="$TEST_DIR/$race"; seed_old "$install_dir"; reset_logs
  if run_node "$install_dir" linux x64 "$race" > "$TEST_DIR/run.log" 2>&1; then fail "destination race accepted: $race"; fi
  assert test -d "$install_dir/.node-install.lock"
  assert test -f "$install_dir/.node-previous/node/sentinel"
  assert test "$(cat "$install_dir/.node-previous/node/sentinel")" = 'keep old install'
  assert test ! -e "$install_dir/node/.pi-agent-node-receipt"
  case "$race" in
    *_dir) assert test "$(cat "$install_dir/node/external")" = external ;;
    *_symlink) assert test -L "$install_dir/node"; assert test "$(cat "$TEST_DIR/race-target/external")" = unchanged ;;
  esac
  assert test ! -e "$install_dir/node/new"
  set -- "$install_dir"/.node-stage.*/new
  assert test -d "$1"
  if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail "race allowed retry: $race"; fi
  printf 'PASS %s: atomic no-replace preserves both inputs and blocks retry\n' "$race"
done

for race in activate_dir activate_symlink; do
  install_dir="$TEST_DIR/fresh-$race"; reset_logs
  if run_node "$install_dir" linux x64 "$race" > "$TEST_DIR/run.log" 2>&1; then fail "fresh destination race accepted: $race"; fi
  assert test ! -e "$install_dir/.node-previous"
  assert test ! -e "$install_dir/node/.pi-agent-node-receipt"
  case "$race" in
    *_dir) assert test "$(cat "$install_dir/node/external")" = external ;;
    *_symlink) assert test -L "$install_dir/node"; assert test "$(cat "$TEST_DIR/race-target/external")" = unchanged ;;
  esac
  assert test ! -e "$install_dir/node/new"
  printf 'PASS fresh %s: existing destination is never replaced or entered\n' "$race"
done

for race in backup_dir backup_symlink; do
  install_dir="$TEST_DIR/$race"; seed_old "$install_dir"; reset_logs
  if run_node "$install_dir" linux x64 "$race" > "$TEST_DIR/run.log" 2>&1; then fail "backup destination race accepted: $race"; fi
  assert test -d "$install_dir/.node-install.lock"
  assert test -f "$install_dir/node/sentinel"
  case "$race" in
    backup_dir) assert test "$(cat "$install_dir/.node-previous/node/external")" = external ;;
    backup_symlink) assert test -L "$install_dir/.node-previous/node"; assert test "$(cat "$TEST_DIR/race-target/external")" = unchanged ;;
  esac
  assert test ! -e "$install_dir/.node-previous/node/node"
  printf 'PASS %s: no-replace preserves old prefix and competing destination\n' "$race"
done

install_dir="$TEST_DIR/unavailable"; seed_old "$install_dir"; reset_logs
if run_node "$install_dir" linux x64 unavailable > "$TEST_DIR/run.log" 2>&1; then fail 'unavailable no-replace accepted'; fi
assert test -f "$install_dir/node/sentinel"
assert test ! -e "$install_dir/.node-previous"
assert test ! -e "$install_dir/.node-install.lock"
printf 'PASS unavailable atomic rename stops before moving the old prefix\n'
install_dir="$TEST_DIR/unsafe-backend"; seed_old "$install_dir"; reset_logs
if run_node "$install_dir" linux x64 unsafe_backend > "$TEST_DIR/run.log" 2>&1; then fail 'unsafe ordinary mv accepted'; fi
assert grep -q 'did not refuse an existing destination' "$TEST_DIR/run.log"
assert test -f "$install_dir/node/sentinel"
assert test ! -e "$install_dir/.node-previous"
printf 'PASS deliberately unsafe ordinary mv fails the disposable probe\n'

install_dir="$TEST_DIR/rollback"; seed_old "$install_dir"; reset_logs
if run_node "$install_dir" linux x64 failed_move > "$TEST_DIR/run.log" 2>&1; then fail 'failed activation succeeded'; fi
assert test -f "$install_dir/node/sentinel"
assert test ! -e "$install_dir/.node-previous"
assert test ! -e "$install_dir/.node-install.lock"
printf 'PASS failed activation restores complete prior prefix\n'

install_dir="$TEST_DIR/failed-restore"; seed_old "$install_dir"; reset_logs
if run_node "$install_dir" linux x64 failed_restore > "$TEST_DIR/run.log" 2>&1; then fail 'failed rollback succeeded'; fi
assert test -f "$install_dir/.node-previous/node/sentinel"
assert test -d "$install_dir/.node-install.lock"
if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail 'failed rollback allowed retry'; fi
assert test -f "$install_dir/.node-previous/node/sentinel"
printf 'PASS rollback failure retains prefix and lock; retry fails closed\n'

for kill_mode in kill_before kill_after kill_activated; do
  install_dir="$TEST_DIR/$kill_mode"; seed_old "$install_dir"; reset_logs
  if run_node "$install_dir" linux x64 "$kill_mode" > "$TEST_DIR/run.log" 2>&1; then fail "$kill_mode succeeded"; fi
  if [ "${NODE_TEST_NEGATIVE_ASSERT:-0}" = 2 ] && [ "$kill_mode" = kill_after ]; then
    printf 'negative interruption control reached\n' >&2
    assert test ! -d "$install_dir/.node-install.lock"
  fi
  assert test -d "$install_dir/.node-install.lock"
  case "$kill_mode" in
    kill_before) assert test -f "$install_dir/node/sentinel" ;;
    kill_after) assert test -f "$install_dir/.node-previous/node/sentinel"; assert test ! -e "$install_dir/node" ;;
    kill_activated) assert test -f "$install_dir/.node-previous/node/sentinel"; assert test -f "$install_dir/node/.pi-agent-node-receipt" ;;
  esac
  if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail "$kill_mode retry succeeded"; fi
  printf 'PASS %s: SIGKILL preserves prior data and retry fails closed\n' "$kill_mode"
done

# Pause the real Linux helper inside renameat2, kill its installer parent, then
# allow the already-running backend to finish. This is an LD_PRELOAD test shim,
# not an alternate implementation used by the installer.
if [ "$(uname -s)" = Linux ] && command -v cc >/dev/null 2>&1 && [ -d /proc/self ]; then
  cat > "$TEST_DIR/inflight-shim.c" <<'C'
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/syscall.h>
#include <unistd.h>

static int marker(const char *key, const char *value) {
  const char *path = getenv(key);
  if (!path) return -1;
  int fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
  if (fd < 0) return -1;
  int ok = dprintf(fd, "%s\n", value) >= 0;
  if (close(fd) != 0) ok = 0;
  return ok ? 0 : -1;
}

int renameat2(int oldfd, const char *old, int newfd, const char *new, unsigned int flags) {
  char buffer[64];
  snprintf(buffer, sizeof(buffer), "%ld", (long)getpid());
  if (marker("NODE_TEST_BACKEND_PID", buffer) || marker("NODE_TEST_ENTERED", "entered")) {
    errno = EIO; return -1;
  }
  const char *release = getenv("NODE_TEST_RELEASE");
  int tries;
  for (tries = 0; release && access(release, F_OK) != 0 && tries < 1500; tries++) usleep(20000);
  if (!release || tries == 1500) { marker("NODE_TEST_COMPLETE", "timeout"); errno = ETIMEDOUT; return -1; }
  int result = (int)syscall(SYS_renameat2, oldfd, old, newfd, new, flags);
  int saved = errno;
  snprintf(buffer, sizeof(buffer), "%d", result);
  marker("NODE_TEST_COMPLETE", buffer);
  errno = saved;
  return result;
}
C
  cc -shared -fPIC -o "$TEST_DIR/inflight-shim.so" "$TEST_DIR/inflight-shim.c" || fail 'cannot build in-flight test shim'
  wait_for_file() {
    local attempts=0
    while [ ! -f "$1" ]; do
      attempts=$((attempts + 1))
      [ "$attempts" -lt 1000 ] || fail "timed out waiting for $1"
      sleep 0.02
    done
  }
  process_live() {
    local state
    [ -r "/proc/$1/stat" ] || return 1
    state="$(awk '{print $3}' "/proc/$1/stat" 2>/dev/null)" || return 1
    case "$state" in ''|Z|X) return 1 ;; *) return 0 ;; esac
  }
  for inflight_mode in inflight_backup inflight_activation inflight_rollback; do
    install_dir="$TEST_DIR/$inflight_mode"; control_dir="$TEST_DIR/$inflight_mode-control"
    seed_old "$install_dir"; reset_logs; mkdir "$control_dir"
    run_node "$install_dir" linux x64 "$inflight_mode" > "$control_dir/run.log" 2>&1 &
    runner_pid=$!
    wait_for_file "$control_dir/entered"
    wait_for_file "$control_dir/stage-pid"
    wait_for_file "$control_dir/helper-pid"
    wait_for_file "$control_dir/backend-pid"
    stage_pid="$(cat "$control_dir/stage-pid")"
    helper_pid="$(cat "$control_dir/helper-pid")"
    backend_pid="$(cat "$control_dir/backend-pid")"
    case "$stage_pid:$helper_pid:$backend_pid" in *[!0-9:]*|:*|*::*|*:) fail 'invalid in-flight test PID' ;; esac
    assert process_live "$stage_pid"
    assert process_live "$helper_pid"
    assert process_live "$backend_pid"
    kill -KILL "$stage_pid" || fail 'could not kill test installer stage'
    if wait "$runner_pid"; then fail "$inflight_mode installer unexpectedly succeeded"; fi
    assert process_live "$helper_pid"
    assert process_live "$backend_pid"
    assert test ! -e "$control_dir/complete"
    assert test -d "$install_dir/.node-install.lock"
    if run_node "$install_dir" linux x64 good > "$control_dir/retry.log" 2>&1; then fail "$inflight_mode retry ran while helper was active"; fi
    case "$inflight_mode" in
      inflight_backup) assert test -f "$install_dir/node/sentinel" ;;
      *) assert test -f "$install_dir/.node-previous/node/sentinel"; assert test ! -e "$install_dir/node" ;;
    esac
    : > "$control_dir/release"
    wait_for_file "$control_dir/complete"
    assert test "$(cat "$control_dir/complete")" = 0
    attempts=0
    while process_live "$helper_pid" || process_live "$backend_pid"; do
      attempts=$((attempts + 1))
      [ "$attempts" -lt 1000 ] || fail "$inflight_mode helper did not exit"
      sleep 0.02
    done
    assert test -d "$install_dir/.node-install.lock"
    case "$inflight_mode" in
      inflight_backup) assert test -f "$install_dir/.node-previous/node/sentinel"; assert test ! -e "$install_dir/node" ;;
      inflight_activation) assert test -f "$install_dir/.node-previous/node/sentinel"; assert test -f "$install_dir/node/.pi-agent-node-receipt" ;;
      inflight_rollback) assert test -f "$install_dir/node/sentinel"; assert test ! -e "$install_dir/.node-previous/node" ;;
    esac
    if run_node "$install_dir" linux x64 good > "$control_dir/retry-after.log" 2>&1; then fail "$inflight_mode retry ignored stale lock"; fi
    printf 'PASS %s: real in-flight helper finishes after SIGKILL; lock and data preserved\n' "$inflight_mode"
  done
else
  printf 'SKIP Linux in-flight helper test: requires Linux, cc and /proc\n'
fi

install_dir="$TEST_DIR/legacy-stage"; seed_old "$install_dir"; reset_logs
mkdir -p "$install_dir/.node-stage.old/previous"
printf 'prior data\n' > "$install_dir/.node-stage.old/previous/data"
if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail 'unfinished legacy stage ignored'; fi
assert test -f "$install_dir/.node-stage.old/previous/data"
assert test -f "$install_dir/node/sentinel"
assert test ! -s "$TEST_DIR/curl"
printf 'PASS retained prefix from earlier implementation blocks replacement\n'

install_dir="$TEST_DIR/backup-conflict"; seed_old "$install_dir"; reset_logs
mkdir -p "$install_dir/.node-previous"; printf 'personal\n' > "$install_dir/.node-previous/data"
if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail 'existing backup overwritten'; fi
assert test "$(cat "$install_dir/.node-previous/data")" = personal
assert grep -q 'docs/NODE-INSTALL-RECOVERY.md' "$TEST_DIR/run.log"
assert test -f "$install_dir/node/sentinel"
assert test ! -s "$TEST_DIR/curl"
printf 'PASS existing backup path is not overwritten\n'

install_dir="$TEST_DIR/no-pin"; seed_old "$install_dir"; reset_logs
if run_node "$install_dir" linux x64 missing > "$TEST_DIR/run.log" 2>&1; then fail 'missing pin accepted'; fi
assert test -f "$install_dir/node/sentinel"
assert test ! -s "$TEST_DIR/runs"
assert test ! -s "$TEST_DIR/curl"
mkdir "$install_dir/.node-install.lock"
if run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1; then fail 'existing lock ignored'; fi
assert grep -q 'docs/NODE-INSTALL-RECOVERY.md' "$TEST_DIR/run.log"
assert test -d "$install_dir/.node-install.lock"
assert test -f "$install_dir/node/sentinel"
assert test ! -s "$TEST_DIR/curl"
printf 'PASS missing pin and existing lock fail closed\n'

install_dir="$TEST_DIR/bad-cache"; seed_old "$install_dir"; reset_logs
if run_node "$install_dir" linux x64 badcache > "$TEST_DIR/run.log" 2>&1; then fail 'bad cached archive accepted'; fi
assert test -f "$install_dir/node/sentinel"
assert test ! -s "$TEST_DIR/runs"
assert test ! -s "$TEST_DIR/curl"
assert test ! -s "$TEST_DIR/tar"
printf 'PASS corrupted cached archive is rejected before extraction\n'

install_dir="$TEST_DIR/shasum"; reset_logs
run_node "$install_dir" macos arm64 shasum > "$TEST_DIR/run.log" 2>&1 || fail 'shasum fallback'
printf 'PASS shasum fallback\n'
printf 'changed npm\n' > "$install_dir/node/bin/npm"
run_node "$install_dir" macos arm64 good > "$TEST_DIR/run.log" 2>&1 || fail 'receipt reuse'
assert grep -q 'other files not checked' "$TEST_DIR/run.log"
assert test "$(cat "$install_dir/node/bin/npm")" = 'changed npm'
printf 'PASS receipt does not claim to verify npm or other files\n'
printf '#!/bin/bash\necho altered >> "$NODE_TEST_RUNS"\n' > "$install_dir/node/bin/node"
: > "$TEST_DIR/runs"
if run_node "$install_dir" macos arm64 corrupt > "$TEST_DIR/run.log" 2>&1; then fail 'altered installation accepted'; fi
assert test ! -s "$TEST_DIR/runs"
assert test -f "$install_dir/node/.pi-agent-node-receipt"
printf 'PASS changed binary is not executed when replacement verification fails\n'
