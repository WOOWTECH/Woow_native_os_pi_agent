#!/bin/bash
# pi-agent-adopt-logins and the install's own Claude Code login (0.2.22 acceptance, round 3).
#
# Why this exists. Since 0.2.22 a Mac install keeps its Claude Code login in a keychain item of its own
# (tests/claude-keychain-item.sh), so the user's Claude Code login is no longer the install's on a Mac. Before this
# test the script still merged the user's account block (oauthAccount, userID...) from ~/.claude.json into the
# install's .claude.json -- also after a login made on Settings > AI 帳號 -- so the install's Claude Code named the
# user's account while it held the page account's tokens; on a Mac it also logged that Claude Code "reads the same
# entry". The same merge happened on Linux once the page had replaced the link to the user's .credentials.json with
# a regular file of the install.
#
#   tests/adopt-logins.sh
#   PI_TEST_ADOPT=... tests/adopt-logins.sh     an older copy: expect failures, that is the check
#
# Hermetic: a temp directory with a fake user home and a test PI_AGENT_HOME, a simulated Mac or Linux (a uname
# stand-in) and the real node. The user's real home is not read: the copy under test reads the fake one (the only
# line changed in it, checked below).
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ADOPT="${PI_TEST_ADOPT:-$HERE/rootfs/bin/pi-agent-adopt-logins}"
NODE_BIN="$(command -v node)" || { echo "node is needed"; exit 2; }
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
check() { if eval "$2"; then ok "$1"; else no "$1" "${3:-}"; fi; }

W="$(mktemp -d "${TMPDIR:-/tmp}/pa-adopt.XXXXXX")" || exit 2
trap 'rm -rf "$W"' EXIT
W="$(cd -P "$W" && pwd)"
SIM="$W/sim"; mkdir -p "$SIM"
printf '#!/bin/bash\n[ "${1:-}" = -s ] && { cat "%s/os"; exit 0; }\nexec %s "$@"\n' "$W" "$(command -v uname)" > "$SIM/uname"
chmod 755 "$SIM/uname"
# sha256 of stdin (macOS has shasum, not sha256sum)
sum256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -c1-64; else shasum -a 256 | cut -c1-64; fi; }
# Everything under a folder, as "mode sha256 path" lines (links as their target), to show nothing changed.
tree_of() { (cd "$1" && find . \( -type f -o -type l \) | LC_ALL=C sort | while read -r f; do
  if [ -L "$f" ]; then printf 'L %s -> %s\n' "$f" "$(readlink "$f")"; else printf 'F %s %s\n' "$f" "$(sum256 < "$f")"; fi; done); }
json_get() { "$NODE_BIN" -e 'let o;try{o=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))}catch{o=null};const v=process.argv[2].split(".").reduce((a,k)=>a==null?a:a[k],o);process.stdout.write(v==null?"<none>":String(v))' "$1" "$2"; }

# new_case NAME: a fresh install (PA) and user home (UH); the user is signed in to Claude Code and Codex.
new_case() {
  C="$W/$1"; PA="$C/pa"; UH="$C/user"
  mkdir -p "$PA/bin" "$PA/node/bin" "$PA/home" "$PA/data" "$UH/.claude" "$UH/.codex"
  cp "$HERE/rootfs/bin/pi-agent-env.sh" "$PA/bin/pi-agent-env.sh"
  ln -s "$NODE_BIN" "$PA/node/bin/node"
  sed 's|^REAL_HOME="$(eval echo "~$(id -un)")"$|REAL_HOME="$TEST_REAL_HOME"|' "$ADOPT" > "$PA/bin/pi-agent-adopt-logins"
  chmod 755 "$PA/bin/pi-agent-adopt-logins"
  printf '%s\n' '{"oauthAccount":{"emailAddress":"user@example.test","accountUuid":"user-uuid"},"userID":"user-id","machineID":"machine-1","hasAvailableSubscription":true,"numStartups":7}' > "$UH/.claude.json"
  printf '%s\n' '{"claudeAiOauth":{"accessToken":"user-access","refreshToken":"user-refresh"}}' > "$UH/.claude/.credentials.json"
  printf '%s\n' '{"tokens":{"account_id":"user-codex"}}' > "$UH/.codex/auth.json"
}
# page_login: what Settings > AI 帳號 leaves after a Claude Code login (store.mjs, linkPolicy contain): a regular
# .credentials.json of the install with the page account's tokens and that account in the install's .claude.json.
page_login() {
  mkdir -p "$PA/home/.claude"
  rm -f "$PA/home/.claude/.credentials.json"
  printf '%s\n' '{"claudeAiOauth":{"accessToken":"page-access","refreshToken":"page-refresh"}}' > "$PA/home/.claude/.credentials.json"
  printf '%s\n' '{"oauthAccount":{"emailAddress":"page@example.test","accountUuid":"page-uuid"},"userID":"page-id","mcpServers":{}}' > "$PA/home/.claude.json"
}
# adopt OS [--undo]
adopt() {
  local os="$1"; shift; echo "$os" > "$W/os"
  env -i PATH="$SIM:/usr/bin:/bin" HOME="$UH" TEST_REAL_HOME="$UH" PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/pi-agent-adopt-logins" "$@" 2>&1
}

new_case probe
check "the copy under test reads the fake user home (the REAL_HOME line was found)" \
  "grep -q '^REAL_HOME=\"\$TEST_REAL_HOME\"\$' '$PA/bin/pi-agent-adopt-logins'"

for os in Linux Darwin; do
  echo "== $os: a login made on the page keeps its own account block"
  new_case "$os-page"; page_login
  user_before="$(tree_of "$UH")"; cfg_before="$(sum256 < "$PA/home/.claude.json")"
  out="$(adopt "$os")"
  check "$os: the install's .claude.json is unchanged (still names the page account)" \
    "[ \"\$(sum256 < '$PA/home/.claude.json')\" = '$cfg_before' ]" "$out; email=$(json_get "$PA/home/.claude.json" oauthAccount.emailAddress) userID=$(json_get "$PA/home/.claude.json" userID)"
  check "$os: the install's own .credentials.json is still a regular file with the page tokens" \
    "[ ! -L '$PA/home/.claude/.credentials.json' ] && [ \"\$(json_get '$PA/home/.claude/.credentials.json' claudeAiOauth.refreshToken)\" = page-refresh ]" "$out"
  check "$os: the user's home is unchanged" "[ \"\$(tree_of '$UH')\" = \"\$user_before\" ]" "$out"
  check "$os: Codex is still adopted (a link to the user's auth.json)" \
    "[ \"\$(readlink '$PA/home/.codex/auth.json')\" = '$UH/.codex/auth.json' ]" "$out"
  check "$os: nothing says Claude Code reads the user's keychain entry" "! printf '%s' \"\$out\" | grep -qi 'same entry'" "$out"
  out="$(adopt "$os" --undo)"
  check "$os --undo: the install's .claude.json is unchanged" \
    "[ \"\$(sum256 < '$PA/home/.claude.json')\" = '$cfg_before' ]" "$out; email=$(json_get "$PA/home/.claude.json" oauthAccount.emailAddress)"
  check "$os --undo: the Codex link is removed, the user's home unchanged" \
    "[ ! -e '$PA/home/.codex/auth.json' ] && [ \"\$(tree_of '$UH')\" = \"\$user_before\" ]" "$out"
done

echo "== Linux: a fresh install still adopts the user's Claude Code login"
new_case Linux-fresh
user_before="$(tree_of "$UH")"
out="$(adopt Linux)"
check "Linux: .credentials.json is a link to the user's" \
  "[ \"\$(readlink '$PA/home/.claude/.credentials.json')\" = '$UH/.claude/.credentials.json' ]" "$out"
check "Linux: the user's account block is merged (it names the account of those tokens)" \
  "[ \"\$(json_get '$PA/home/.claude.json' oauthAccount.emailAddress)\" = user@example.test ] && [ \"\$(json_get '$PA/home/.claude.json' userID)\" = user-id ]" "$out"
out="$(adopt Linux)"
check "Linux: a second run changes nothing" "printf '%s' \"\$out\" | grep -q 'claude: already adopted'" "$out"
check "Linux: the user's home is unchanged" "[ \"\$(tree_of '$UH')\" = \"\$user_before\" ]"
out="$(adopt Linux --undo)"
check "Linux --undo: the link and the adopted block are removed" \
  "[ ! -e '$PA/home/.claude/.credentials.json' ] && [ \"\$(json_get '$PA/home/.claude.json' oauthAccount)\" = '<none>' ]" "$out"

echo "== a Mac: a fresh install adopts no Claude Code login"
new_case Darwin-fresh
user_before="$(tree_of "$UH")"
out="$(adopt Darwin)"
check "Darwin: no link to the user's .credentials.json (it would be the install's plaintext fallback)" \
  "[ ! -e '$PA/home/.claude/.credentials.json' ] && [ ! -L '$PA/home/.claude/.credentials.json' ]" "$out"
check "Darwin: no account block of the user in the install" \
  "[ \"\$(json_get '$PA/home/.claude.json' oauthAccount)\" = '<none>' ] && [ \"\$(json_get '$PA/home/.claude.json' userID)\" = '<none>' ]" "$out"
check "Darwin: it says to sign in on the AI 帳號 page" "printf '%s' \"\$out\" | grep -q 'sign in once on Settings > AI 帳號'" "$out"
check "Darwin: Codex is still adopted" "[ \"\$(readlink '$PA/home/.codex/auth.json')\" = '$UH/.codex/auth.json' ]" "$out"
check "Darwin: the user's home is unchanged" "[ \"\$(tree_of '$UH')\" = \"\$user_before\" ]"

# The link that pi-agent-adopt-logins of 0.2.21 and earlier made on a Mac (fixed in 0.2.23): in 0.2.22 neither
# the upgrade nor a normal run removed it, so the install and the page kept using the user's login and refresh token.
stale_link() { mkdir -p "$PA/home/.claude"; ln -s "$UH/.claude/.credentials.json" "$PA/home/.claude/.credentials.json"; }
echo "== a Mac: a normal run removes the link an older release made, and nothing else"
new_case Darwin-stale; stale_link
user_before="$(tree_of "$UH")"
out="$(adopt Darwin)"
check "Darwin: the link to the user's .credentials.json is gone" \
  "[ ! -e '$PA/home/.claude/.credentials.json' ] && [ ! -L '$PA/home/.claude/.credentials.json' ]" "$out"
check "Darwin: it says it removed that link" "printf '%s' \"\$out\" | grep -q 'removed the link to the user'" "$out"
check "Darwin: the user's home is unchanged (the user's own login file is still there)" "[ \"\$(tree_of '$UH')\" = \"\$user_before\" ]" "$out"
out="$(adopt Darwin)"
check "Darwin: a second run has nothing to remove" "! printf '%s' \"\$out\" | grep -q 'removed the link'" "$out"

echo "== a Mac: a regular file of the install and a link elsewhere are left alone"
new_case Darwin-own; page_login
cred_before="$(sum256 < "$PA/home/.claude/.credentials.json")"
out="$(adopt Darwin)"; out2="$(adopt Darwin --retire-stale-only)"
check "Darwin: the install's own login file is still a regular file with the same bytes" \
  "[ ! -L '$PA/home/.claude/.credentials.json' ] && [ \"\$(sum256 < '$PA/home/.claude/.credentials.json')\" = '$cred_before' ]" "$out $out2"
new_case Darwin-foreign; mkdir -p "$PA/home/.claude" "$C/elsewhere"; echo '{}' > "$C/elsewhere/creds.json"
ln -s "$C/elsewhere/creds.json" "$PA/home/.claude/.credentials.json"
out="$(adopt Darwin)"; out2="$(adopt Darwin --retire-stale-only)"
check "Darwin: a link that points anywhere else is kept" \
  "[ \"\$(readlink '$PA/home/.claude/.credentials.json')\" = '$C/elsewhere/creds.json' ]" "$out $out2"

echo "== --retire-stale-only: only that link, nothing adopted"
new_case Darwin-retire; stale_link
user_before="$(tree_of "$UH")"
out="$(adopt Darwin --retire-stale-only)"
check "Darwin --retire-stale-only: the stale link is gone" \
  "[ ! -e '$PA/home/.claude/.credentials.json' ] && [ ! -L '$PA/home/.claude/.credentials.json' ]" "$out"
check "Darwin --retire-stale-only: Codex and pi are not adopted" \
  "[ ! -e '$PA/home/.codex/auth.json' ] && [ ! -L '$PA/home/.codex/auth.json' ] && [ ! -L '$PA/data/auth.json' ]" "$out"
check "Darwin --retire-stale-only: the user's home is unchanged" "[ \"\$(tree_of '$UH')\" = \"\$user_before\" ]" "$out"
new_case Linux-retire; out="$(adopt Linux)"
out="$(adopt Linux --retire-stale-only)"
check "Linux --retire-stale-only: the adopted link of a Linux install stays (it is how Linux adopts the login)" \
  "[ \"\$(readlink '$PA/home/.claude/.credentials.json')\" = '$UH/.claude/.credentials.json' ]" "$out"
out="$(adopt Darwin --bogus)"; rc=$?
check "an unknown option is refused and changes nothing" "[ $rc -ne 0 ] && printf '%s' \"\$out\" | grep -q 'unknown option'" "$out"

# install.sh's wire runs the installed script with --retire-stale-only on a Mac, and only there.
echo "== install.sh wire: the stale link of an upgraded Mac install is removed"
wire_retire() {
  echo "$1" > "$W/os"
  env -i PATH="$SIM:/usr/bin:/bin" HOME="$UH" TEST_REAL_HOME="$UH" PI_AGENT_HOME="$PA" \
    /bin/bash -c 'cd "$1" && source ./install.sh && OS="$2" && wire_retire_stale_logins' _ "$HERE" "$3" 2>&1
}
check "stage_wire calls wire_retire_stale_logins in its macOS branch" \
  "awk '/^stage_wire\\(\\)/{w=1} w&&/if \\[ \"\\\$OS\" = macos \\]; then/{m=1} w&&m&&/wire_retire_stale_logins/{f=1} /^}/{w=0} END{exit !f}' '$HERE/install.sh'"
new_case wire-mac; stale_link
user_before="$(tree_of "$UH")"
out="$(wire_retire Darwin x macos)"
check "wire on a Mac: the stale link is gone, nothing adopted, the user's home unchanged" \
  "[ ! -L '$PA/home/.claude/.credentials.json' ] && [ ! -L '$PA/home/.codex/auth.json' ] && [ \"\$(tree_of '$UH')\" = \"\$user_before\" ]" "$out"
new_case wire-linux; stale_link
out="$(wire_retire Linux x linux)"
check "wire on Linux: the link is left (Linux adopts that way)" \
  "[ \"\$(readlink '$PA/home/.claude/.credentials.json')\" = '$UH/.claude/.credentials.json' ]" "$out"

echo
printf 'pi-agent-adopt-logins: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
