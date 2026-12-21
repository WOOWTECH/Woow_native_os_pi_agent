#!/bin/bash
# Which keychain item Claude Code uses in a native install on a Mac: CLAUDE_SECURESTORAGE_CONFIG_DIR.
#
# Why this exists (0.2.22 acceptance, finding K1). Claude Code keeps its login in the keychain on a Mac, in the item
# "Claude Code-credentials" for the account $USER -- unless CLAUDE_SECURESTORAGE_CONFIG_DIR (or CLAUDE_CONFIG_DIR) is
# set, then "Claude Code-credentials-<first 8 hex digits of sha256(that folder)>". install.sh links the user's own
# ~/Library/Keychains into the scoped home, so before 0.2.22 the install's Claude Code used the user's own item, and
# Settings > AI 帳號 switched and deleted the user's own Claude Code login. pi-agent-env.sh now names the install's own
# folder on a Mac, for every launcher that sources it (the claude wrapper, pi-web-start.sh and so pi-web, the Omnigent
# host and the Paseo daemon, pi-omnigent, pi-paseo); the claude wrapper drops it only for a session-home session.
#
#   tests/claude-keychain-item.sh
#   PI_TEST_ENV=... PI_TEST_CLAUDE=... tests/claude-keychain-item.sh     older copies: expect failures, that is the check
#
# Hermetic: a temp directory, a simulated Mac or Linux (a uname stand-in), a fake node and a fake Claude Code that
# reports its environment. No keychain is used; tests/macos-claude-keychain.mjs runs the real one on a Mac.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ENV_SH="${PI_TEST_ENV:-$HERE/rootfs/bin/pi-agent-env.sh}"
CLAUDE_W="${PI_TEST_CLAUDE:-$HERE/rootfs/bin/claude}"
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }

W="$(mktemp -d "${TMPDIR:-/tmp}/pa-claude-item.XXXXXX")" || exit 2
trap 'rm -rf "$W"' EXIT
W="$(cd -P "$W" && pwd)"   # macOS: /var is /private/var
PA="$W/pa"; SIM="$W/sim"; REAL_HOME="$W/real-home"; LINK="$W/link-to-pa"
mkdir -p "$PA/bin" "$PA/node/bin" "$PA/home" "$PA/clis/claude/node_modules/.bin" "$SIM" "$REAL_HOME"
ln -s "$PA" "$LINK"
cp "$ENV_SH" "$PA/bin/pi-agent-env.sh"; cp "$CLAUDE_W" "$PA/bin/claude"
: > "$PA/bin/pi-agent-share-state.mjs"
printf '#!/bin/bash\nexit 0\n' > "$PA/node/bin/node"
cat > "$PA/clis/claude/node_modules/.bin/claude" <<'EOS'
#!/bin/bash
echo "ITEM_DIR=${CLAUDE_SECURESTORAGE_CONFIG_DIR-unset}"
echo "CONFIG_DIR=${CLAUDE_CONFIG_DIR-unset}"
echo "HOME=$HOME"
EOS
printf '#!/bin/bash\n[ "${1:-}" = -s ] && { cat "%s/os"; exit 0; }\nexec %s "$@"\n' "$W" "$(command -v uname)" > "$SIM/uname"
# xcode-select -p: a developer directory with a git, so that the wrapper's git handling stays out of the way
mkdir -p "$W/dev/usr/bin"; printf '#!/bin/bash\nexit 0\n' > "$W/dev/usr/bin/git"
printf '#!/bin/bash\n[ "${1:-}" = -p ] && { echo "%s/dev"; exit 0; }\nexit 2\n' "$W" > "$SIM/xcode-select"
chmod 755 "$PA/bin/claude" "$PA/node/bin/node" "$PA/clis/claude/node_modules/.bin/claude" "$SIM/uname" "$SIM/xcode-select" "$W/dev/usr/bin/git"
field() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }
OWN="$PA/home/.claude"

# claude_on OS [VAR=VALUE...]: the wrapper with only what Omnigent hands a session (HOME, PATH) plus the given variables
claude_on() {
  local os="$1"; shift; echo "$os" > "$W/os"
  env -i HOME="$REAL_HOME" PATH="$SIM:/usr/bin:/bin" PI_AGENT_HOME="$PA" "$@" /bin/bash "$PA/bin/claude" -p hi 2>&1
}
# sourced_on OS [VAR=VALUE...]: what pi-agent-env.sh exports to a launcher that sources it (pi-web-start.sh, pi-paseo...)
sourced_on() {
  local os="$1"; shift; echo "$os" > "$W/os"
  env -i HOME="$REAL_HOME" PATH="$SIM:/usr/bin:/bin" "$@" /bin/bash -c '. "$PI_AGENT_HOME/bin/pi-agent-env.sh"; echo "ITEM_DIR=${CLAUDE_SECURESTORAGE_CONFIG_DIR-unset}"; echo "HOME=$HOME"' 2>&1
}

echo "== a Mac: the install's own item"
out="$(claude_on Darwin)"
[ "$(field "$out" ITEM_DIR)" = "$OWN" ] && ok "the claude wrapper: Claude Code names its item after \$PI_AGENT_HOME/home/.claude" \
  || no "the claude wrapper: Claude Code names its item after \$PI_AGENT_HOME/home/.claude" "$out"
[ "$(field "$out" CONFIG_DIR)" = unset ] && ok "...and CLAUDE_CONFIG_DIR stays unset (.claude.json, settings and projects stay under HOME)" \
  || no "...and CLAUDE_CONFIG_DIR stays unset (.claude.json, settings and projects stay under HOME)" "$out"
[ "$(field "$out" HOME)" = "$PA/home" ] && ok "...with the scoped HOME" || no "...with the scoped HOME" "$out"
out="$(sourced_on Darwin PI_AGENT_HOME="$PA")"
[ "$(field "$out" ITEM_DIR)" = "$OWN" ] && ok "pi-agent-env.sh exports it to every launcher that sources it (pi-web-start.sh: pi-web, Omnigent host, Paseo daemon)" \
  || no "pi-agent-env.sh exports it to every launcher that sources it (pi-web-start.sh: pi-web, Omnigent host, Paseo daemon)" "$out"
out="$(sourced_on Darwin PI_AGENT_HOME="$LINK")"
[ "$(field "$out" ITEM_DIR)" = "$OWN" ] && ok "PI_AGENT_HOME through a symbolic link: the same item (the physical path)" \
  || no "PI_AGENT_HOME through a symbolic link: the same item (the physical path)" "$out"
out="$(sourced_on Darwin PI_AGENT_HOME="$PA" CLAUDE_SECURESTORAGE_CONFIG_DIR="$REAL_HOME/.claude")"
[ "$(field "$out" ITEM_DIR)" = "$OWN" ] && ok "a value from outside is replaced by the install's own" \
  || no "a value from outside is replaced by the install's own" "$out"
out="$(sourced_on Darwin PI_AGENT_HOME="$PA" CLAUDE_SECURESTORAGE_CONFIG_DIR=)"
[ "$(field "$out" ITEM_DIR)" = "$OWN" ] && ok "...an empty one too (empty would mean the user's own item)" \
  || no "...an empty one too (empty would mean the user's own item)" "$out"
for launcher in pi-web-start.sh pi-paseo pi-omnigent claude; do
  grep -q '^\. "\${PI_AGENT_HOME}/bin/pi-agent-env.sh"' "$HERE/rootfs/bin/$launcher" && ok "$launcher sources pi-agent-env.sh" || no "$launcher sources pi-agent-env.sh"
done

echo "== a Mac with session home on"
printf 'REAL_HOME=%s\n' "$REAL_HOME" > "$PA/session-home.state"
out="$(claude_on Darwin)"
[ "$(field "$out" HOME)" = "$REAL_HOME" ] && [ "$(field "$out" ITEM_DIR)" = unset ] \
  && ok "a session with the user's own HOME keeps the user's own login (as ~/.claude/.credentials.json on Linux)" \
  || no "a session with the user's own HOME keeps the user's own login (as ~/.claude/.credentials.json on Linux)" "$out"
out="$(echo Darwin > "$W/os"; env -i HOME="$PA/home" PATH="$SIM:/usr/bin:/bin" PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/claude" -p hi 2>&1)"
[ "$(field "$out" ITEM_DIR)" = "$OWN" ] && ok "...pi-web's own terminal (the scoped HOME) keeps the install's item" \
  || no "...pi-web's own terminal (the scoped HOME) keeps the install's item" "$out"
rm "$PA/session-home.state"

echo "== Linux: nothing changes"
out="$(claude_on Linux)"
[ "$(field "$out" ITEM_DIR)" = unset ] && ok "Linux: not set (Claude Code keeps \$HOME/.claude/.credentials.json there)" \
  || no "Linux: not set (Claude Code keeps \$HOME/.claude/.credentials.json there)" "$out"

echo
printf 'Claude Code keychain item: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
