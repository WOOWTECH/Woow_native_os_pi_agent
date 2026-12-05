#!/usr/bin/env bash
# Offline tests for the scoped Node archive, including simulated platform mapping.
set -euo pipefail
TEST_REPO="$(cd "$(dirname "$0")/.." && pwd)"
. "$TEST_REPO/lib/pins.sh"
[ "$PIN_NODE_BASE_URL" = https://nodejs.org/dist/v22.23.4 ]
[ "$PIN_NODE_SHA256_darwin_arm64" = 037650d0839f457747396f052073fb48333d31bf5abd3c98b74da20d89ebb1ad ]
[ "$PIN_NODE_SHA256_darwin_x64" = f42abca7aaac61efc57d49fb42ea84fc53bbeba9a749cb03a291ce6e4e7a69c1 ]
[ "$PIN_NODE_SHA256_linux_arm64" = 6287aa46b6c375d816e63ae66d024fbbfd70404825aabdfdf898a970871d2f4b ]
[ "$PIN_NODE_SHA256_linux_x64" = 1805bcd35e6815559bd2eb97db438d3fdb0eb3a5e6a977b7c1badca76337e9ce ]

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/node-sha256.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/payload/bin"
cat > "$TEST_DIR/payload/bin/node" <<'EOF'
#!/usr/bin/env bash
printf 'new executed\n' >> "$NODE_TEST_RUNS"
printf 'v22.23.4\n'
EOF
printf '#!/usr/bin/env bash\nexit 0\n' > "$TEST_DIR/payload/bin/npm"
chmod +x "$TEST_DIR/payload/bin/node" "$TEST_DIR/payload/bin/npm"
tar -cJf "$TEST_DIR/fixture.tar.xz" -C "$TEST_DIR" payload
. "$TEST_REPO/lib/common.sh"
NODE_TEST_SHA="$(sha256_of "$TEST_DIR/fixture.tar.xz")"
export NODE_TEST_SHA

seed_old() {
  mkdir -p "$1/node/bin"
  cat > "$1/node/bin/node" <<'EOF'
#!/usr/bin/env bash
printf 'old executed\n' >> "$NODE_TEST_RUNS"
exit 99
EOF
  chmod +x "$1/node/bin/node"
  printf 'keep old install\n' > "$1/node/sentinel"
}

# Fake only transport and fixture hashes; exercise the real fetch_verify, tar,
# receipt, activation and rollback. Each case changes only its expected pin.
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
  }
  tar() { printf 'extracted\n' >> "$NODE_TEST_TAR"; command tar "$@"; }
  if [ "$mode" = failed_move ]; then
    mv() { case "$1" in */.node-stage.*/new) return 1 ;; *) command mv "$@" ;; esac; }
  fi
  if [ "$mode" = shasum ]; then
    have() { [ "$1" != sha256sum ] && command -v "$1" >/dev/null 2>&1; }
  fi
  stage_node
)

for pair in linux:x64 linux:arm64 wsl:x64 wsl:arm64 macos:x64 macos:arm64; do
  os="${pair%:*}"; arch="${pair#*:}"; install_dir="$TEST_DIR/install-$os-$arch"
  : > "$TEST_DIR/runs"; : > "$TEST_DIR/curl"; : > "$TEST_DIR/tar"
  seed_old "$install_dir"
  run_node "$install_dir" "$os" "$arch" badhash > "$TEST_DIR/run.log" 2>&1 && { echo "bad hash accepted: $pair" >&2; exit 1; }
  [ -f "$install_dir/node/sentinel" ] && [ ! -s "$TEST_DIR/runs" ] && [ ! -s "$TEST_DIR/tar" ]
  run_node "$install_dir" "$os" "$arch" good > "$TEST_DIR/run.log" 2>&1
  [ ! -e "$install_dir/node/sentinel" ] && [ "$(wc -l < "$TEST_DIR/runs" | tr -d ' ')" = 1 ]
  case "$os" in macos) target=darwin ;; *) target=linux ;; esac
  expected="https://nodejs.org/dist/v22.23.4/node-v22.23.4-$target-$arch.tar.xz"
  [ "$(tail -n 1 "$TEST_DIR/curl")" = "$expected" ]
  run_node "$install_dir" "$os" "$arch" good > "$TEST_DIR/run.log" 2>&1
  [ "$(wc -l < "$TEST_DIR/runs" | tr -d ' ')" = 1 ] && [ "$(wc -l < "$TEST_DIR/curl" | tr -d ' ')" = 2 ] &&
    [ "$(wc -l < "$TEST_DIR/tar" | tr -d ' ')" = 1 ]
  printf 'PASS %s: mismatch preserves old; verified install and idempotent reuse\n' "$pair"
done

install_dir="$TEST_DIR/rollback"; seed_old "$install_dir"
: > "$TEST_DIR/runs"; : > "$TEST_DIR/curl"
run_node "$install_dir" linux x64 failed_move > "$TEST_DIR/run.log" 2>&1 && { echo 'failed activation succeeded' >&2; exit 1; }
[ -f "$install_dir/node/sentinel" ] && [ "$(wc -l < "$TEST_DIR/runs" | tr -d ' ')" = 1 ]
printf 'PASS failed activation restores the prior installation\n'

install_dir="$TEST_DIR/no-pin"; seed_old "$install_dir"
: > "$TEST_DIR/runs"; : > "$TEST_DIR/curl"
run_node "$install_dir" linux x64 missing > "$TEST_DIR/run.log" 2>&1 && { echo 'missing pin accepted' >&2; exit 1; }
[ -f "$install_dir/node/sentinel" ] && [ ! -s "$TEST_DIR/runs" ] && [ ! -s "$TEST_DIR/curl" ]
mkdir "$install_dir/.node-install.lock"
run_node "$install_dir" linux x64 good > "$TEST_DIR/run.log" 2>&1 && { echo 'existing lock ignored' >&2; exit 1; }
[ -d "$install_dir/.node-install.lock" ] && [ -f "$install_dir/node/sentinel" ] && [ ! -s "$TEST_DIR/curl" ]
printf 'PASS missing pin and existing lock fail closed\n'

install_dir="$TEST_DIR/bad-cache"; seed_old "$install_dir"
: > "$TEST_DIR/runs"; : > "$TEST_DIR/curl"; : > "$TEST_DIR/tar"
run_node "$install_dir" linux x64 badcache > "$TEST_DIR/run.log" 2>&1 && { echo 'bad cached archive accepted' >&2; exit 1; }
[ -f "$install_dir/node/sentinel" ] && [ ! -s "$TEST_DIR/runs" ] && [ ! -s "$TEST_DIR/curl" ] && [ ! -s "$TEST_DIR/tar" ]
printf 'PASS corrupted cached archive is rejected before extraction\n'

install_dir="$TEST_DIR/shasum"; seed_old "$install_dir"
run_node "$install_dir" macos arm64 shasum > "$TEST_DIR/run.log" 2>&1
printf 'PASS shasum fallback\n'

# A changed installed binary must not be executed just to discover its version.
printf '#!/bin/bash\necho altered >> "$NODE_TEST_RUNS"\n' > "$install_dir/node/bin/node"
: > "$TEST_DIR/runs"
run_node "$install_dir" macos arm64 corrupt > "$TEST_DIR/run.log" 2>&1 && { echo 'altered installation accepted' >&2; exit 1; }
[ ! -s "$TEST_DIR/runs" ] && [ -f "$install_dir/node/.pi-agent-node-receipt" ]
printf 'PASS changed binary is not executed when replacement verification fails\n'
