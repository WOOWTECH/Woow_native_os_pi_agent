#!/bin/bash
# The claude and codex wrappers: what they run before the real CLI, and the environment Claude Code starts with.
#
# Why this exists. Measured on Allwinner H618 4 GB boards (v0.3.0-rc.3, Claude Code 2.1.296), 2026-11-09/10:
#   * the Paseo daemon asks `claude --version` and `codex --version` every 17.3 s, and each one first ran the shared
#     MCP/skills sync (a node start): about 6% of the 4-core board, about 60% of what it had idle;
#   * inside long-lived sessions Omnigent had started, Claude Code's auto-updater ran
#     `npm install -g @anthropic-ai/claude-code` about every 30 minutes, ~330 MB written to eMMC each time.
#
#   A  --version, -v, -V, --help or -h alone: no sync, and the real CLI gets the arguments; anything else: the sync first
#   B  DISABLE_AUTOUPDATER=1 reaches Claude Code however it is started here -- through the claude wrapper, with the
#      filtered environment Omnigent gives its sessions, and from pi-web-start.sh, whose environment pi-web, the
#      Omnigent host it launches and the Paseo daemon inherit; a value the caller set wins
#
#   E  the sync fails: the CLI (here also pi) starts all the same, also where nobody can read the message about it
#   F  Pi Web 0.25.0 (native 0.2.25): pi-web-start.sh hands Pi Web PI_WEB_SKIP_VERSION_CHECK=1 (an explicit value wins), and
#      the pi-web wrapper that install.sh writes refuses `pi-web update` (exit 1, the kit's update path, Pi Web not
#      started) and hands every other command to Pi Web unchanged
#
#   tests/cli-wrappers.sh
#   PI_TEST_CLAUDE=... PI_TEST_CODEX=... PI_TEST_PI=... PI_TEST_ENV=... tests/cli-wrappers.sh   older copies: expect failures, that is the check
#
# Hermetic: a temp directory, a fake node that only notes what it is asked to run, and fake CLIs that report their
# arguments and environment. Nothing else is started. pi-web-start.sh also rotates Pi Web's preview-mode secrets before
# it starts anything and refuses to start without doing so (docs/OPERATIONS-GOTCHAS.md section 23), so the fake install
# has the helper and a fake `.next`, and the fake node hands the helper -- and only the helper -- to the real node.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
CLAUDE_W="${PI_TEST_CLAUDE:-$HERE/rootfs/bin/claude}"
CODEX_W="${PI_TEST_CODEX:-$HERE/rootfs/bin/codex}"
PI_W="${PI_TEST_PI:-$HERE/rootfs/bin/pi}"
ENV_SH="${PI_TEST_ENV:-$HERE/rootfs/bin/pi-agent-env.sh}"
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }

REAL_NODE="$(command -v node 2>/dev/null || true)"
W="$(mktemp -d "${TMPDIR:-/tmp}/pa-cli-wrappers.XXXXXX")" || exit 2
trap 'rm -rf "$W"' EXIT
PA="$W/pa"; REAL_HOME="$W/real-home"; NODE_LOG="$W/node.log"
mkdir -p "$PA/bin" "$PA/node/bin" "$PA/home" "$PA/data" "$REAL_HOME" \
  "$PA/clis/claude/node_modules/.bin" "$PA/clis/codex/node_modules/.bin" "$PA/piweb/lib/node_modules/@agegr/pi-web/bin" \
  "$PA/piweb/lib/node_modules/@agegr/pi-web/.next/server"
cp "$CLAUDE_W" "$PA/bin/claude"; cp "$CODEX_W" "$PA/bin/codex"
cp "$ENV_SH" "$PA/bin/pi-agent-env.sh"; cp "$HERE/rootfs/bin/pi-web-start.sh" "$PA/bin/pi-web-start.sh"
cp "$HERE/rootfs/bin/pi-paseo" "$PA/bin/pi-paseo"
cp "$HERE/rootfs/bin/pi-web-rotate-preview.mjs" "$PA/bin/pi-web-rotate-preview.mjs"
: > "$PA/bin/pi-agent-share-state.mjs"
: > "$PA/piweb/lib/node_modules/@agegr/pi-web/bin/pi-web.js"
printf '{"preview":{"previewModeId":"a","previewModeSigningKey":"b","previewModeEncryptionKey":"c"}}' > "$PA/piweb/lib/node_modules/@agegr/pi-web/.next/prerender-manifest.json"
printf '{"previewModeId":"a","previewModeSigningKey":"b","previewModeEncryptionKey":"c"}' > "$PA/piweb/lib/node_modules/@agegr/pi-web/.next/server/preview-props.json"
# the fake node: notes the script it runs; as pi-web, reports the environment pi-web would hand on; the preview-secrets
# helper (which pi-web-start.sh must run first) is the one script it passes to the real node
cat > "$PA/node/bin/node" <<EOF
#!/bin/bash
printf '%s\n' "\$1" >> "$NODE_LOG"
case "\$1" in
  */pi-web.js) echo "pi-web DISABLE_AUTOUPDATER=\${DISABLE_AUTOUPDATER-unset}"; echo "pi-web PI_PASEO_BLOCK_LEGACY_PI_INSTALL=\${PI_PASEO_BLOCK_LEGACY_PI_INSTALL-unset}"; echo "pi-web PI_WEB_SKIP_VERSION_CHECK=\${PI_WEB_SKIP_VERSION_CHECK-unset}"; shift; echo "pi-web ARGS=\$*"; echo "AGY=\$(command -v agy || :)"; echo "SESSION_HOME=\${PI_AGENT_SESSION_HOME-unset}" ;;
  */cli.mjs) echo "pi-paseo PI_PASEO_BLOCK_LEGACY_PI_INSTALL=\${PI_PASEO_BLOCK_LEGACY_PI_INSTALL-unset}" ;;
  */pi-agent-share-state.mjs|*/pi-agent-shared-session.mjs) [ ! -e "$W/sync-fails" ] || exit 1 ;;
  */pi-coding-agent/dist/cli.js) shift; echo "ARGS=\$*"; echo "DISABLE_AUTOUPDATER=\${DISABLE_AUTOUPDATER-unset}" ;;
  */pi-web-rotate-preview.mjs) exec "${REAL_NODE:-/nonexistent-node}" "\$@" ;;
esac
exit 0
EOF
for cli in claude codex; do
  printf '#!/bin/bash\necho "ARGS=$*"\necho "DISABLE_AUTOUPDATER=${DISABLE_AUTOUPDATER-unset}"\n' > "$PA/clis/$cli/node_modules/.bin/$cli"
done
chmod 755 "$PA/bin/claude" "$PA/bin/codex" "$PA/bin/pi-web-start.sh" "$PA/node/bin/node" \
  "$PA/clis/claude/node_modules/.bin/claude" "$PA/clis/codex/node_modules/.bin/codex"
chmod 755 "$PA/bin/pi-paseo"

# run CLI ARGS...: the wrapper with only what Omnigent hands a session (HOME, PATH); prints the fake CLI's report
run() { local cli="$1"; shift; : > "$NODE_LOG"; env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/$cli" "$@" 2>&1; }
synced() { grep -q 'pi-agent-share-state.mjs$' "$NODE_LOG" && echo yes || echo no; }
field() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }
# case LABEL WANT_SYNC CLI ARGS...
case_() {
  local label="$1" want="$2" cli="$3"; shift 3
  local out got_args want_args="$*"; out="$(run "$cli" "$@")"; got_args="$(field "$out" ARGS)"
  if [ "$(synced)" = "$want" ] && [ "$got_args" = "$want_args" ]; then ok "$label"
  else no "$label" "sync ran: $(synced) (wanted $want); the CLI got '$got_args' (wanted '$want_args')"; fi
}

echo "== A. what runs before the real CLI"
case_ "claude --version: no sync"                  no  claude --version
case_ "claude -v: no sync"                         no  claude -v
case_ "claude --help: no sync"                     no  claude --help
case_ "claude -h: no sync"                         no  claude -h
case_ "codex --version: no sync"                   no  codex --version
case_ "codex -V: no sync"                          no  codex -V
case_ "codex --help: no sync"                      no  codex --help
case_ "claude --version --help: still only those"  no  claude --version --help
case_ "claude with no arguments (a session): the sync runs"  yes claude
case_ "claude -p 'hi': the sync runs, arguments intact"      yes claude -p hi
case_ "claude mcp --help: a subcommand, the sync runs"        yes claude mcp --help
case_ "claude -p -v (a prompt that is '-v'): the sync runs"   yes claude -p -v
case_ "claude --version-x: not the flag, the sync runs"       yes claude --version-x
case_ "codex exec 'x': the sync runs"                         yes codex exec x

echo "== B. DISABLE_AUTOUPDATER reaches Claude Code"
out="$(run claude -p hi)"
[ "$(field "$out" DISABLE_AUTOUPDATER)" = 1 ] && ok "through the claude wrapper, with only HOME and PATH (what Omnigent passes): 1" \
  || no "through the claude wrapper, with only HOME and PATH (what Omnigent passes): 1" "$(field "$out" DISABLE_AUTOUPDATER)"
out="$(run claude --version)"
[ "$(field "$out" DISABLE_AUTOUPDATER)" = 1 ] && ok "...also for --version, which skips the sync: 1" \
  || no "...also for --version, which skips the sync: 1" "$(field "$out" DISABLE_AUTOUPDATER)"
out="$(: > "$NODE_LOG"; env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin PI_AGENT_HOME="$PA" DISABLE_AUTOUPDATER=0 /bin/bash "$PA/bin/claude" -p hi 2>&1)"
[ "$(field "$out" DISABLE_AUTOUPDATER)" = 0 ] && ok "a value the caller set wins (DISABLE_AUTOUPDATER=0 lets it update)" \
  || no "a value the caller set wins (DISABLE_AUTOUPDATER=0 lets it update)" "$(field "$out" DISABLE_AUTOUPDATER)"
out="$(: > "$NODE_LOG"; env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
case "$out" in
  *"pi-web DISABLE_AUTOUPDATER=1"*) ok "pi-web-start.sh starts pi-web with it, so the Omnigent host and the Paseo daemon inherit it" ;;
  *) no "pi-web-start.sh starts pi-web with it, so the Omnigent host and the Paseo daemon inherit it" "$(printf '%s' "$out" | tail -3 | tr '\n' ' ')" ;;
esac
grep -q '^export DISABLE_AUTOUPDATER=' "$PA/bin/pi-agent-env.sh" && ok "it is set in pi-agent-env.sh, the one file every launcher sources" \
  || no "it is set in pi-agent-env.sh, the one file every launcher sources"

echo "== C. native Pi fallback policy reaches pi-web"
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
case "$out" in *"pi-web PI_PASEO_BLOCK_LEGACY_PI_INSTALL=1"*) ok "native pi-web receives the opt-in policy by default" ;; *) no "native pi-web receives the opt-in policy by default" "$out" ;; esac
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" PI_PASEO_BLOCK_LEGACY_PI_INSTALL=0 /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
case "$out" in *"pi-web PI_PASEO_BLOCK_LEGACY_PI_INSTALL=0"*) ok "an explicit caller setting is preserved" ;; *) no "an explicit caller setting is preserved" "$out" ;; esac
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/pi-paseo" diagnose 2>&1)"
case "$out" in *"pi-paseo PI_PASEO_BLOCK_LEGACY_PI_INSTALL=1"*) ok "native pi-paseo CLI receives the default policy" ;; *) no "native pi-paseo CLI receives the default policy" "$out" ;; esac

echo "== D. managed agy takes priority in the complete pi-web launcher"
mkdir -p "$PA/home/.local/bin" "$REAL_HOME/.local/bin"
for file in "$PA/bin/agy" "$PA/home/.local/bin/agy" "$REAL_HOME/.local/bin/agy"; do
  printf '#!/bin/sh\nexit 0\n' > "$file"; chmod 755 "$file"
done
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" PI_AGENT_SESSION_HOME="$REAL_HOME" /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
[ "$(field "$out" AGY)" = "$PA/bin/agy" ] && ok "direct launch resolves managed agy before scoped HOME" || no "direct launch resolves managed agy" "$out"
[ "$(field "$out" SESSION_HOME)" = "$REAL_HOME" ] && ok "direct launch preserves session HOME" || no "direct launch preserves session HOME" "$out"
cat > "$PA/home/.local/bin/pi-web" <<'SHIM'
#!/bin/sh
echo "AGY=$(command -v agy || :)"
echo "SESSION_HOME=${PI_AGENT_SESSION_HOME-unset}"
SHIM
chmod 755 "$PA/home/.local/bin/pi-web"
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" PI_AGENT_SESSION_HOME="$REAL_HOME" /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
[ "$(field "$out" AGY)" = "$PA/bin/agy" ] && ok "shim launch resolves managed agy before scoped HOME" || no "shim launch resolves managed agy" "$out"
[ "$(field "$out" SESSION_HOME)" = "$REAL_HOME" ] && ok "shim launch preserves session HOME" || no "shim launch preserves session HOME" "$out"
rm "$PA/bin/agy"
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" PI_AGENT_SESSION_HOME="$REAL_HOME" /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
[ "$(field "$out" AGY)" = "$PA/home/.local/bin/agy" ] && ok "without managed agy the scoped command remains usable" || no "scoped agy fallback" "$out"
[ -x "$REAL_HOME/.local/bin/agy" ] && ok "the real HOME command is preserved" || no "real HOME command was changed"

echo "== F. Pi Web 0.25.0: its update notice is off, and \`pi-web update\` is refused by the installed wrapper"
mv "$PA/home/.local/bin/pi-web" "$W/shim-of-D" # the direct launch, where the fake node sees Pi Web's environment
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
case "$out" in *"pi-web PI_WEB_SKIP_VERSION_CHECK=1"*) ok "pi-web-start.sh starts Pi Web with PI_WEB_SKIP_VERSION_CHECK=1 (no npm update notice)" ;; *) no "PI_WEB_SKIP_VERSION_CHECK=1 reaches Pi Web" "$out" ;; esac
out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin TMPDIR="$W" PI_AGENT_HOME="$PA" PI_WEB_SKIP_VERSION_CHECK=0 /bin/bash "$PA/bin/pi-web-start.sh" 2>&1)"
case "$out" in *"pi-web PI_WEB_SKIP_VERSION_CHECK=0"*) ok "an explicit PI_WEB_SKIP_VERSION_CHECK wins" ;; *) no "an explicit PI_WEB_SKIP_VERSION_CHECK wins" "$out" ;; esac
# The wrapper exactly as install.sh (stage wire) writes it.
INSTALLER="${PI_TEST_INSTALLER:-$HERE/install.sh}"
sed -n "/^    cat > \"\$PA_BIN_DIR\/pi-web\" <<'WRAP'\$/,/^WRAP\$/p" "$INSTALLER" | sed '1d;$d' > "$PA/bin/pi-web"
chmod 755 "$PA/bin/pi-web"
if grep -q 'pi-web.js' "$PA/bin/pi-web"; then ok "the pi-web wrapper is found in install.sh"; else no "the pi-web wrapper is found in install.sh" "$INSTALLER"; fi
for args in "update" "update --check" "update -h"; do
  : > "$NODE_LOG"
  # shellcheck disable=SC2086
  out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin PI_AGENT_HOME="$PA" "$PA/bin/pi-web" $args 2>"$W/stderr")"; rc=$?
  if [ "$rc" = 1 ] && [ -z "$out" ] && [ ! -s "$NODE_LOG" ] && grep -q 'pi-web update is turned off in Pi Agent' "$W/stderr" && grep -q 'install.sh' "$W/stderr"; then
    ok "pi-web $args: refused with exit 1 and the kit's update path on stderr; Pi Web is not started"
  else
    no "pi-web $args: refused" "rc=$rc out='$out' node='$(cat "$NODE_LOG")' stderr='$(cat "$W/stderr")'"
  fi
done
for args in "" "status" "stop --port 30141" "version"; do
  : > "$NODE_LOG"
  # shellcheck disable=SC2086
  out="$(env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin PI_AGENT_HOME="$PA" "$PA/bin/pi-web" $args 2>&1)"; rc=$?
  if [ "$rc" = 0 ] && grep -q '/pi-web.js$' "$NODE_LOG" && case "$out" in *"pi-web ARGS=$args"*) true ;; *) false ;; esac; then
    ok "pi-web ${args:-(no arguments)}: handed to Pi Web unchanged"
  else
    no "pi-web ${args:-(no arguments)}: handed to Pi Web" "rc=$rc out='$out' node='$(cat "$NODE_LOG")'"
  fi
done

echo "== E. the CLI starts although the sync fails"
cp "$PI_W" "$PA/bin/pi"; : > "$PA/bin/pi-agent-shared-session.mjs"
pi_cli="$PA/piweb/lib/node_modules/@agegr/pi-web/node_modules/@earendil-works/pi-coding-agent/dist/cli.js"
mkdir -p "$(dirname "$pi_cli")"; : > "$pi_cli"
: > "$W/sync-fails"
# 8: a pipe whose reader has gone. The reader stays until the open for writing is done: a reader that exited at once
# could end while that open waited, and its SIGCHLD then interrupted the open on macOS ("Interrupted system call", fd 8
# never opened; macOS x64 runs 52062880777, 52065109472, 52085568424).
mkfifo "$W/pipe"; sleep 60 < "$W/pipe" & reader=$!
exec 8> "$W/pipe"; kill "$reader" 2>/dev/null; wait "$reader" 2>/dev/null
start() { env -i HOME="$REAL_HOME" PATH=/usr/bin:/bin PI_AGENT_HOME="$PA" /bin/bash "$PA/bin/$cli" -p hi; }
want="$(printf 'ARGS=-p hi\nDISABLE_AUTOUPDATER=1')"
for cli in claude codex pi; do
  what='MCP/skills'; [ "$cli" != pi ] || what=session
  out="$(start 2> "$W/stderr")"
  [ "$out" = "$want" ] && [ "$(cat "$W/stderr")" = "pi-agent: shared $what sync failed; starting $cli with previous settings" ] \
    && ok "$cli: one line on stderr says so" || no "$cli: one line on stderr says so" "stdout '$out', stderr '$(cat "$W/stderr")'"
  out="$(start 2>&-)"; [ "$out" = "$want" ] && ok "$cli: with stderr closed" || no "$cli: with stderr closed" "'$out'"
  out="$(start 2>&8)"; [ "$out" = "$want" ] && ok "$cli: with stderr on a pipe that nobody reads" || no "$cli: with stderr on a pipe that nobody reads" "'$out'"
done
exec 8>&-

echo
printf 'claude/codex wrappers: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
