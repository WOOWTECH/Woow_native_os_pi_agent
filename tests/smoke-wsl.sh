#!/usr/bin/env bash
# Self-check of the Windows (WSL2) installer, run by windows/install-wsl.ps1 step 6 inside the dedicated distro it just made.
# It is the former tests/smoke.sh. That file is retired for every other platform because it overwrote shared state and
# restarted the fixed user service; here the distro is the installer's own, and section 6 keeps and restores mcp.json.
# Comprehensive smoke test for a native Pi Agent install (Linux / WSL2).
# Run after ./install.sh. Exercises versions, the service, HTTP routes, the
# Omnigent/Paseo plugin state, and a full skill/MCP sharing round-trip.
# Exits non-zero if any assertion fails. Self-cleans its test artifacts.
set -u
# Nothing here reads input, and a terminal on stdin does harm: `timeout` runs its command in a background process group, so
# the kernel stops a program that touches the terminal from there. `claude mcp get`, which section 6 ran that way until rc.9,
# does, and failed its check after 25 s on the first real Windows PC. CI never showed it: a hosted runner has no terminal.
exec </dev/null
: "${PI_AGENT_HOME:=${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}"
export PI_AGENT_HOME
# shellcheck source=/dev/null
. "$PI_AGENT_HOME/bin/pi-agent-env.sh"
PORT="${PI_WEB_PORT:-30141}"
BASE="http://127.0.0.1:$PORT"
# pi-agent-env.sh (sourced above) scopes HOME to $PI_AGENT_HOME/home on purpose,
# so anything that has to look at the real account -- the launchd agent lives in
# the user's own ~/Library -- needs the pre-source value.
REAL_HOME="${PA_REAL_HOME:-$(eval echo "~$(id -un)")}"

# Same assertions on Linux and macOS: the service manager and the "is this port
# listening" check are spelled differently there.
case "$(uname -s)" in Darwin) PA_PLATFORM=macos ;; *) PA_PLATFORM=linux ;; esac
PLIST_LABEL=io.woowtech.pi-agent

svc_active() {
  if [ "$PA_PLATFORM" = macos ]; then launchctl list "$PLIST_LABEL" >/dev/null 2>&1
  else systemctl --user is-active pi-web 2>/dev/null | grep -q '^active'; fi
}
svc_enabled() {   # survives a reboot / re-login
  if [ "$PA_PLATFORM" = macos ]; then [ -f "$REAL_HOME/Library/LaunchAgents/$PLIST_LABEL.plist" ]
  else systemctl --user is-enabled pi-web 2>/dev/null | grep -q '^enabled'; fi
}
svc_restart() {
  if [ "$PA_PLATFORM" = macos ]; then
    launchctl kickstart -k "gui/$(id -u)/$PLIST_LABEL" >/dev/null 2>&1
  else systemctl --user restart pi-web >/dev/null 2>&1; fi
}
# Wait on the port through curl rather than ss/lsof: portable, and it also
# proves pi-web is answering rather than merely bound.
wait_serving() {
  local i; for i in $(seq 1 "${1:-30}"); do
    [ "$(code /api/home)" = 200 ] && return 0; sleep 1
  done; return 1
}
pass=0; fail=0
ok(){ printf '  \033[32mPASS\033[0m %s\n' "$1"; pass=$((pass+1)); }
no(){ printf '  \033[31mFAIL\033[0m %s\n' "$1"; fail=$((fail+1)); }
chk(){ if eval "$2" >/dev/null 2>&1; then ok "$1"; else no "$1"; fi; }
code(){ curl -s -o /dev/null -m8 -w '%{http_code}' "$BASE$1"; }
jq_api(){ curl -s -m8 "$BASE$1" | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{const o=JSON.parse(d);process.stdout.write(eval(process.argv[1])+"")}catch(e){process.stdout.write("ERR")}})' "$2"; }

# Sections 5 and 6 share skills and MCP servers through pi-agent-share-state.mjs, which hands over to the shared runtime that
# install.sh's `shared` stage puts in $PI_AGENT_HOME/shared-runtime. A pass takes the runtime's sync lock. A pass that finds
# the lock held (the service's own sync, a claude or codex launch) does nothing and prints "Shared runtime: busy", so only
# that answer is asked again, a few times. Every other answer is final: "ready" is the success; "disabled", "external" and
# "removed" are the user's own choice on that install; anything else (a crash, no node) is not cured by waiting.
SYNC_JSON="${PI_SHARED_DATA_DIR:-$PI_AGENT_DATA_DIR}/shared-runtime/last-sync.json"
share_pass() {
  local i out=""
  for i in 1 2 3 4 5; do
    out="$(node "$PI_AGENT_HOME/bin/pi-agent-share-state.mjs" 2>&1)"
    case "$out" in
      *"Shared runtime: ready"*) return 0 ;;
      *"Shared runtime: busy"*) sleep 2 ;;
      *) break ;;
    esac
  done
  # A crash prints its error a few lines into a long trace, so show the start of the output, not its tail.
  printf '  note: the sharing helper did not say ready; the start of its output: %s\n' \
    "$(printf '%s\n' "$out" | head -n 8 | cut -c1-160 | tr '\n' '|')"
  return 1
}

echo "# Pi Agent native smoke test (Linux / WSL2 / macOS) — $(date '+%F %T')"
echo "PI_AGENT_HOME=$PI_AGENT_HOME"

echo "## 1. versions"
chk "pi 1.4.0"       '[ "$('"$PI_AGENT_HOME"'/bin/pi --version 2>/dev/null | tail -1)" = 1.4.0 ]'
chk "claude 2.1.296" "$PI_AGENT_HOME/clis/claude/node_modules/.bin/claude --version 2>/dev/null | grep -q 2.1.296"
chk "codex 0.162.1"  "$PI_AGENT_HOME/clis/codex/node_modules/.bin/codex --version 2>/dev/null | grep -q 0.162.1"

echo "## 2. service"
[ "$PA_PLATFORM" = linux ] && export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
chk "service active"            'svc_active'
chk "service enabled (on boot)" 'svc_enabled'

echo "## 3. http routes"
chk "/ = 200"          '[ "$(code /)" = 200 ]'
chk "/api/home = 200"  '[ "$(code /api/home)" = 200 ]'
chk "/omnigent = 200"  '[ "$(code /omnigent)" = 200 ]'

echo "## 4. plugin state (settings tabs enabled)"
chk "settings.json registers omnigent plugin" 'grep -q pi-omnigent-plugin "$PI_AGENT_DATA_DIR/settings.json"'
chk "settings.json registers paseo plugin"    'grep -q pi-paseo-plugin "$PI_AGENT_DATA_DIR/settings.json"'
chk "omnigent plugin active"       '[ "$(jq_api /api/omnigent "o.active")" = true ]'
chk "omnigent detects 3 engines"   '[ "$(jq_api /api/omnigent "o.engines.length")" = 3 ]'
chk "omnigent version 0.3.43"      '[ "$(jq_api /api/omnigent "o.version")" = 0.3.43 ]'

echo "## 5. skill sharing round-trip"
mkdir -p "$PI_AGENT_DATA_DIR/skills/qa-skill"
printf -- '---\nname: qa-skill\ndescription: smoke\n---\nx\n' > "$PI_AGENT_DATA_DIR/skills/qa-skill/SKILL.md"
share_pass
chk "skill visible via ~/.claude/skills"  '[ -e "$HOME/.claude/skills/qa-skill/SKILL.md" ]'
chk "skill visible via ~/.pi/agent/skills" '[ -e "$HOME/.pi/agent/skills/qa-skill/SKILL.md" ]'
chk "skill visible via ~/.agents/skills"   '[ -e "$HOME/.agents/skills/qa-skill/SKILL.md" ]'

# The fixture URL is deliberately a port that refuses instantly: anything that connects to a
# server listed in mcp.json while the fixture is there (the bridge, a provider's health check)
# fails at once instead of waiting on a reachable-but-slow host.
# Section 6 overwrites mcp.json -- the file that holds the user's OWN MCP servers on an install
# somebody already uses (the Windows installer runs this smoke test again on every re-run). Keep
# a copy and put it back, also when the run is interrupted.
MCP_JSON="$PI_AGENT_DATA_DIR/mcp.json"
MCP_SAVED="$(mktemp "${TMPDIR:-/tmp}/pa-smoke-mcp.XXXXXX")"
if [ -f "$MCP_JSON" ]; then cp -p "$MCP_JSON" "$MCP_SAVED"; MCP_HAD=1; else MCP_HAD=0; fi
restore_mcp() {
  [ -n "${MCP_SAVED:-}" ] || return 0
  if [ "$MCP_HAD" = 1 ]; then cp -p "$MCP_SAVED" "$MCP_JSON"; else printf '%s' '{"mcpServers":{}}' > "$MCP_JSON"; fi
  rm -f "$MCP_SAVED"; MCP_SAVED=""
}
trap restore_mcp EXIT

echo "## 6. MCP sharing round-trip (add two, then prune one)"
# Claude Code and Codex get MCP from the shared runtime (share_pass, above). It does NOT write one entry per server into
# ~/.claude.json and ~/.codex/config.toml any more (it removes the ones the older writer left): each provider carries one
# stdio bridge entry, `pi_shared_runtime`, the bridge serves whatever mcp.json lists, and shared-runtime/last-sync.json records
# that list (mcpNames). tests/owned_native_acceptance.py asserts the same two things. Until rc.9 this section looked for a qa_*
# entry in the provider files and failed 5 of its 7 checks on the first real WSL2 run, with the service fine.
served() {   # served <name>: the last sync lists <name> among the servers the bridge serves
  node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit((r.mcpNames||[]).includes(process.argv[2])?0:1)' "$SYNC_JSON" "$1"
}
sync_clean() {   # the last sync merged both provider configs and reports no conflict over the MCP entries
  node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit(r.claudeHash&&r.codexHash&&!(r.conflicts||[]).some(c=>c&&c.conflict)?0:1)' "$SYNC_JSON"
}
claude_bridge() {   # ~/.claude.json has the bridge entry, pointing at this install's shared runtime
  node -e 'const b=(JSON.parse(require("fs").readFileSync(process.env.HOME+"/.claude.json","utf8")).mcpServers||{}).pi_shared_runtime;process.exit(b&&(b.args||[]).some(a=>String(a).endsWith("/shared-runtime/bin/bridge.mjs"))?0:1)'
}
codex_bridge() {   # ~/.codex/config.toml has the same entry
  grep -q '^\[mcp_servers\.pi_shared_runtime\]' "$HOME/.codex/config.toml" && grep -q '/shared-runtime/bin/bridge\.mjs' "$HOME/.codex/config.toml"
}
printf '%s' '{"mcpServers":{"qa_http":{"url":"http://127.0.0.1:1/mcp"},"qa_cmd":{"command":"echo","args":["hi"]}}}' > "$PI_AGENT_DATA_DIR/mcp.json"
share_pass
chk "claude.json carries the pi_shared_runtime bridge" 'claude_bridge'
chk "codex config carries the pi_shared_runtime bridge" 'codex_bridge'
chk "shared sync serves qa_http"  'served qa_http'
chk "shared sync serves qa_cmd"   'served qa_cmd'
chk "shared sync reports no MCP conflict" 'sync_clean'
# prune: remove qa_cmd. qa_http must still be served, or a sync that never ran would pass this for nothing.
printf '%s' '{"mcpServers":{"qa_http":{"url":"http://127.0.0.1:1/mcp"}}}' > "$PI_AGENT_DATA_DIR/mcp.json"
share_pass
chk "qa_cmd pruned from the shared sync (qa_http still served)" 'served qa_http && ! served qa_cmd'
chk "provider configs carry no per-server qa_* entry" '! grep -q -e qa_http -e qa_cmd "$HOME/.claude.json" "$HOME/.codex/config.toml"'

echo "## 7. service restart survival"
svc_restart
wait_serving 30 || true
chk "serves after restart" '[ "$(code /api/home)" = 200 ]'

echo "## cleanup test artifacts"
rm -rf "$PI_AGENT_DATA_DIR/skills/qa-skill"
restore_mcp
share_pass >/dev/null

echo
echo "# RESULT: $pass passed, $fail failed"
[ "$fail" = 0 ]
