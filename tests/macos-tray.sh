#!/bin/bash
# Pi Agent.app (macos/tray) against a stand-in install: which command of the install each menu item runs, with the
# app's own --selftest choosing every item as a click would (docs/MACOS-MENU-BAR-APP.md, "Tests").
#
#   tests/macos-tray.sh [PATH/Pi Agent.app]      (without a path: builds one for this Mac into a temp folder)
#
# Hermetic: the stand-in pi-agent records its arguments and changes files under a temp PI_AGENT_HOME; nothing listens,
# launchd is not used, no network. The real install is the CI job "Menu bar app" (macos-installer.yml).
# Also: the strings tables have exactly the keys the sources ask for, the self-updater and the server process of
# upstream's app are gone, the app with no install offers only setting it up, and the password reaches the command
# on stdin only; a pi-agent that hangs does not freeze the menu (the status is read off the main thread) and is stopped
# with the programs it started (its process group).
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }

# --- sources (any OS) -------------------------------------------------------------------------------------------
SRC="$HERE/macos/tray"
keys_src="$(grep -oh 'L("[a-zA-Z.]*"' "$SRC"/*.swift | sed 's/^L(//' | LC_ALL=C sort -u)"
for t in en zh-Hant; do
  keys_t="$(grep -o '^"[a-zA-Z.]*"' "$SRC/$t.lproj/Localizable.strings" | LC_ALL=C sort)"
  if [ "$keys_t" = "$keys_src" ] && [ -n "$keys_src" ]; then ok "$t.lproj has exactly the keys the sources ask for"
  else no "$t.lproj has exactly the keys the sources ask for" "$(diff <(printf '%s\n' "$keys_src") <(printf '%s\n' "$keys_t") | head -5 | tr '\n' ' ')"; fi
done
dups="$(grep -o '^"[a-zA-Z.]*"' "$SRC/zh-Hant.lproj/Localizable.strings" | sort | uniq -d)"
if [ -z "$dups" ]; then ok "no key twice in zh-Hant.lproj"; else no "no key twice in zh-Hant.lproj" "$dups"; fi
# Taiwan terms, not the Mainland ones upstream's zh-Hant table had: 檔案夾 -> 資料夾, 記錄 -> 紀錄, 拷貝 -> 複製.
if grep -qE '檔案夾|記錄|拷貝' "$SRC/zh-Hant.lproj/Localizable.strings"; then no "zh-Hant.lproj uses Taiwan terms" "$(grep -nE '檔案夾|記錄|拷貝' "$SRC/zh-Hant.lproj/Localizable.strings" | head -3)"
else ok "zh-Hant.lproj uses Taiwan terms (資料夾, 紀錄, 複製)"; fi
# Upstream's app copied a payload, started its own server and replaced itself with upstream's Pi Web: none of it here.
if grep -nE 'replaceItemAt|prepareRuntime|startServer|payload-id|exit-with-app|Updater\(' "$SRC"/*.swift >/dev/null; then
  no "no self-updater, payload copy or server process of upstream's app" "$(grep -nE 'replaceItemAt|prepareRuntime|startServer|payload-id|exit-with-app|Updater\(' "$SRC"/*.swift | head -3)"
else ok "no self-updater, payload copy or server process of upstream's app"; fi
if grep -q 'Copyright (c) 2026 agegr' "$SRC/THIRD_PARTY_NOTICES" && grep -q 'Permission is hereby granted' "$SRC/THIRD_PARTY_NOTICES"; then
  ok "THIRD_PARTY_NOTICES carries upstream's MIT license"; else no "THIRD_PARTY_NOTICES carries upstream's MIT license"; fi
# The command is the only way the app changes the install: no write of the plist or of the settings files.
if grep -nE 'PlistBuddy|launchctl|pi-web-port' "$SRC"/*.swift | grep -vE '^[^:]*:[0-9]+:[[:space:]]*//' >/dev/null; then
  no "the app changes the install only through pi-agent" "$(grep -nE 'PlistBuddy|launchctl|pi-web-port' "$SRC"/*.swift | grep -vE '^[^:]*:[0-9]+:[[:space:]]*//' | head -3)"
else ok "the app changes the install only through pi-agent (no PlistBuddy, launchctl or settings writes)"; fi

if [ "$(uname -s)" != Darwin ]; then
  echo "SKIP: the app itself needs macOS"
  printf 'Pi Agent.app, sources: %s passed, %s failed\n' "$pass" "$fail"
  [ "$fail" = 0 ]; exit
fi

# --- the app ----------------------------------------------------------------------------------------------------
W="$(mktemp -d /private/tmp/pa-tray.XXXXXX)" || exit 2
trap 'rm -rf "$W"' EXIT
APP="${1:-}"
if [ -z "$APP" ]; then
  case "$(uname -m)" in arm64) a=arm64 ;; *) a=x64 ;; esac
  "$HERE/scripts/build-macos-tray.sh" --arch "$a" --out "$W/build" > "$W/build.log" 2>&1 || { cat "$W/build.log"; exit 1; }
  APP="$W/build/Pi Agent.app"
fi
BIN="$APP/Contents/MacOS/PiAgent"
case "$(uname -m)" in arm64) want=arm64 ;; *) want=x86_64 ;; esac
if [ "$(lipo -archs "$BIN" 2>/dev/null)" = "$want" ]; then ok "the binary is $want"; else no "the binary is $want" "$(lipo -archs "$BIN" 2>&1)"; fi
if codesign --verify --strict "$APP" 2>/dev/null; then ok "the bundle's signature verifies (ad-hoc)"; else no "the bundle's signature verifies (ad-hoc)"; fi
pl() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist" 2>/dev/null; }
if [ "$(pl CFBundleIdentifier)" = io.woowtech.pi-agent.menu ] && [ "$(pl LSUIElement)" = true ] && [ "$(pl LSMinimumSystemVersion)" = 13.0 ] &&
   [ "$(pl CFBundleShortVersionString)" = "$(head -n 1 "$HERE/VERSION")" ]; then
  ok "Info.plist: io.woowtech.pi-agent.menu, menu bar only, macOS 13, version $(head -n 1 "$HERE/VERSION")"
else no "Info.plist: io.woowtech.pi-agent.menu, menu bar only, macOS 13, version of VERSION" "$(pl CFBundleIdentifier) $(pl LSUIElement) $(pl LSMinimumSystemVersion) $(pl CFBundleShortVersionString)"; fi

# The stand-in install. Its pi-agent records each call ($* only: the password never is an argument) and keeps state
# in files, as the real one does: the port, loaded or not, the switch and the password (written from stdin, 0600).
H="$W/install"; A="$W/account"
mkdir -p "$H/bin" "$H/logs" "$A/Library/LaunchAgents" "$W/tmp"
printf '0.2.28\n' > "$H/VERSION"
printf '30141\n' > "$H/pi-web-port"
: > "$H/logs/pi-web.log"
cat > "$H/bin/pi-agent" <<'FAKE'
#!/bin/bash
H="$PI_AGENT_HOME"
printf '%s\n' "$*" >> "$H/stand-in-calls"
# A pi-agent that hangs (section 4): url and status never answer. Each first starts two programs that hang with it, as
# a launchctl or a curl under the real one could, the second deaf to SIGTERM; both must end when the app stops the
# command (its process group).
if [ -f "$H/hang" ] && { [ "${1:-}" = url ] || [ "${1:-}" = status ]; }; then
  sleep 3001 & echo "$!" >> "$H/grandchildren"
  ( trap '' TERM; exec sleep 3002 ) & echo "$!" >> "$H/grandchildren"
  exec sleep 60
fi
# What the app must never hand on: an inherited password or address, a port that would override the saved one, or
# the marker that makes the real pi-agent refuse to restart.
[ -z "${PI_WEB_PASSWORD:-}${PI_WEB_HOSTNAME:-}${PI_WEB_PORT:-}${PI_CODING_AGENT_DIR:-}" ] || echo "LEAKED ENVIRONMENT" >> "$H/stand-in-calls"
case "${1:-}" in
  url) echo "http://127.0.0.1:$(cat "$H/pi-web-port")" ;;
  status) if [ -f "$H/loaded" ]; then printf '4242\t0\t%s\n' "${PI_AGENT_LAUNCHD_LABEL:-io.woowtech.pi-agent}"; else echo "not loaded"; fi ;;
  start|restart) touch "$H/loaded"; echo "pi-agent: http://127.0.0.1:$(cat "$H/pi-web-port")" ;;
  open) echo "would open http://127.0.0.1:$(cat "$H/pi-web-port")" ;;
  port) [ "${3:-}" = --restart ] || exit 2; printf '%s\n' "$2" > "$H/pi-web-port" ;;
  remote)
    case "${2:-}" in
      password) [ "${3:-}" = --stdin ] || exit 2; IFS= read -r pw || exit 1; [ "${#pw}" -ge 8 ] || exit 1
                ( umask 077; printf '%s' "$pw" > "$H/remote-access-password" ); chmod 600 "$H/remote-access-password" ;;
      on)  [ "${3:-}" = --restart ] || exit 2; [ -f "$H/remote-access-password" ] || { echo "refused: no password" >&2; exit 1; }; echo on > "$H/remote-access" ;;
      off) [ "${3:-}" = --restart ] || exit 2; rm -f "$H/remote-access" ;;
      *) exit 2 ;;
    esac ;;
  update-check) [ "${2:-}" = --json ] || exit 2
    echo '{"installed":"0.2.28","latest":"0.2.99","updateAvailable":true,"url":"https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/tag/v0.2.99"}' ;;
  *) exit 2 ;;
esac
FAKE
chmod 755 "$H/bin/pi-agent"
PW="tray-test-$RANDOM$RANDOM-pass"
printf '%s\n' "$PW" > "$W/pw"; chmod 600 "$W/pw"
LABEL="io.woowtech.pi-agent.tray-test-$$"
run_app() {   # run_app TIMEOUT_S ARGS... : the app with a plain environment, stopped after TIMEOUT_S
  local t="$1"; shift
  env -i HOME="$A" PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR="$W/tmp" LANG=en_US.UTF-8 USER="${USER:-$(id -un)}" \
    PI_AGENT_HOME="${TRAY_HOME:-$H}" PI_AGENT_LAUNCHD_LABEL="$LABEL" PI_AGENT_TRAY_TEST_WAIT_S=0 \
    PI_AGENT_TRAY_TEST_PORT=30155 PI_AGENT_TRAY_TEST_PASSWORD_FILE="$W/pw" \
    PI_WEB_PASSWORD=inherited-must-not-reach PI_WEB_HOSTNAME=0.0.0.0 PI_WEB_PORT=1 PI_CODING_AGENT_DIR=/nonexistent \
    "$BIN" "$@" > "$W/app.out" 2>&1 &
  local pid=$! i=0
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt $((t * 10)) ]; do sleep 0.1; i=$((i + 1)); done
  if kill -0 "$pid" 2>/dev/null; then kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 124; fi
  wait "$pid"
}

# 1. No install there: the menu offers to set Pi Agent up and nothing else that changes something.
TRAY_HOME="$W/nothing" run_app 60 --snapshot "$W/none.json"; rc=$?
if [ "$rc" = 0 ] && /usr/bin/python3 - "$W/none.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
items = {i.get('id'): i for i in d['menu'] if 'id' in i}
assert d['installed'] is False, d
assert items['setup']['enabled'] and not items['setup']['hidden'], items['setup']
for k in ('restart', 'port', 'remote', 'update', 'open'):
    assert not items[k]['enabled'], (k, items[k])
assert d['trace'] == [], d['trace']
PY
then ok "with no install the menu offers Set Up Pi Agent and nothing that changes something"
else no "with no install the menu offers Set Up Pi Agent and nothing that changes something" "rc=$rc $(cat "$W/none.json" 2>/dev/null | head -c 400)"; fi

# 2. Every item through --selftest against the stand-in.
run_app 300 --selftest "$W/selftest.json"; rc=$?
if [ "$rc" = 0 ] && [ -f "$W/selftest.json" ]; then ok "the selftest ran to Quit (exit 0)"; else no "the selftest ran to Quit (exit 0)" "rc=$rc; $(tail -5 "$W/app.out")"; fi
got="$(grep -vxE 'url|status' "$H/stand-in-calls" 2>/dev/null)"
want="$(printf '%s\n' 'open' 'port 30155 --restart' 'open' 'start' 'remote password --stdin' 'remote on --restart' 'remote off --restart' 'update-check --json')"
if [ "$got" = "$want" ]; then ok "the menu items ran, in order: $(printf '%s' "$got" | tr '\n' ',' )"
else no "the menu items ran the expected commands" "got: $(printf '%s' "$got" | tr '\n' ',')"; fi
if /usr/bin/python3 - "$W/selftest.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
bad = [c for c in d['checks'] if not c['ok']]
# The stand-in starts nothing, so the login item is the only check that depends on the Mac; it is reported apart.
bad = [c for c in bad if 'SMAppService' not in c['check'] and 'unregisters' not in c['check']]
assert not bad, bad
assert d['cliIsStandIn'] is False, 'PI_AGENT_TRAY_CLI was not set: the install own bin/pi-agent must be the command'
assert d['bundleIdentifier'] == 'io.woowtech.pi-agent.menu'
PY
then ok "the selftest's own checks pass (Start when nothing is loaded, port shown, switch checked/unchecked, update offer)"
else no "the selftest's own checks pass" "$(/usr/bin/python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print([c for c in d["checks"] if not c["ok"]])' "$W/selftest.json" 2>&1 | head -c 600)"; fi
if [ "$(stat -f %Lp "$H/remote-access-password" 2>/dev/null)" = 600 ] && [ ! -e "$H/remote-access" ]; then
  ok "the password file is 0600 and access from other devices is off again"; else no "the password file is 0600 and access from other devices is off again"; fi
if grep -rqF "$PW" "$W/selftest.json" "$W/app.out" "$H/stand-in-calls"; then no "the password is in no argument, report or output"
else ok "the password is in no argument, report or output (stdin only)"; fi
if grep -qF 'inherited-must-not-reach' "$W/selftest.json" "$H/stand-in-calls"; then no "an inherited PI_WEB_PASSWORD does not reach the command"
else ok "an inherited PI_WEB_PASSWORD does not reach the command"; fi
/usr/bin/python3 - "$W/selftest.json" <<'PY' && ok "the update offer was shown and answered Later (nothing opened, nothing downloaded)" || no "the update offer was shown and answered Later"
import json, sys
d = json.load(open(sys.argv[1]))
offers = [x for x in d['dialogs'] if x['dialog'] == 'choose' and '0.2.99' in x['title']]
assert offers and offers[0]['answer'] == 'Later', d['dialogs']
PY
login="$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("loginItem"))' "$W/selftest.json" 2>/dev/null)"
echo "  INFO  Open at Login (SMAppService) on this Mac: $login"

# 3. One instance: a second copy leaves at once and leaves the first one running.
run_app_bg() {
  env -i HOME="$A" PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR="$W/tmp" LANG=en_US.UTF-8 USER="${USER:-$(id -un)}" \
    PI_AGENT_HOME="$H" PI_AGENT_LAUNCHD_LABEL="$LABEL" "$BIN" > "$W/$1.out" 2>&1 &
  echo $!
}
: > "$H/stand-in-calls"
first="$(run_app_bg first)"; sleep 4
second="$(run_app_bg second)"
i=0; while kill -0 "$second" 2>/dev/null && [ "$i" -lt 150 ]; do sleep 0.1; i=$((i + 1)); done
if ! kill -0 "$second" 2>/dev/null && kill -0 "$first" 2>/dev/null; then ok "a second copy leaves within 15 s, the first keeps running"
else no "a second copy leaves within 15 s, the first keeps running" "second alive: $(kill -0 "$second" 2>/dev/null && echo yes || echo no)"; fi
sleep 3
if grep -qx open "$H/stand-in-calls"; then ok "the running copy opened Pi Web when the second one asked (reopen)"
else no "the running copy opened Pi Web when the second one asked (reopen)" "$(tr '\n' ',' < "$H/stand-in-calls")"; fi
kill "$first" "$second" 2>/dev/null; sleep 2; kill -9 "$first" "$second" 2>/dev/null
left="$(ps -axo pid=,command= | grep -F "$BIN" | grep -v grep)"
if [ -z "$left" ]; then ok "no copy of the app is left running"; else no "no copy of the app is left running" "$left"; fi

# 4. A pi-agent whose url and status hang: the menu opens at once with what it knows, the read runs off the main thread,
#    each command is stopped after 5 s with what it started, and the menu then shows the state it could read.
touch "$H/hang"; : > "$H/stand-in-calls"; : > "$H/grandchildren"
run_app 90 --snapshot "$W/hang.json"; rc=$?
rm -f "$H/hang"
if [ "$rc" = 0 ] && /usr/bin/python3 - "$W/hang.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert 0 <= d['menuOpenMs'] < 500, ('opening the menu waited', d['menuOpenMs'])
calls = {tuple(c['args']): c for c in d['trace']}
for name in ('url', 'status'):
    c = calls[(name,)]
    assert c['exit'] == 124 and 4000 <= c['ms'] <= 15000, (name, c['exit'], c['ms'])
assert d['stateRead'] is True and 8000 <= d['firstReadMs'] <= 45000, (d['stateRead'], d['firstReadMs'])
status = [i for i in d['menu'] if i.get('id') == 'status'][0]['title']
assert 'Reading' not in status, status
print('menu opened in %d ms while the read ran; url and status stopped after %d and %d ms; state shown after %d ms: %s' % (
    d['menuOpenMs'], calls[('url',)]['ms'], calls[('status',)]['ms'], d['firstReadMs'], status))
PY
then ok "a hung pi-agent: the menu opens at once, each command is stopped after 5 s, then the state it could read"
else no "a hung pi-agent: the menu opens at once, each command is stopped after 5 s, then the state it could read" "rc=$rc $(head -c 600 "$W/hang.json" 2>/dev/null)"; fi
# The programs the hung commands started (two each, one ignoring SIGTERM) are gone with them: SIGTERM to the group,
# SIGKILL after the grace. Before the fix only the command itself was stopped and all four stayed.
kids="$(tr '\n' ' ' < "$H/grandchildren")"; left=""
for _ in $(seq 1 50); do
  left=""; for k in $kids; do if ps -p "$k" -o comm= 2>/dev/null | grep -q sleep; then left="$left $k"; fi; done
  [ -z "$left" ] && break; sleep 0.1
done
if [ "$(printf '%s\n' $kids | grep -c .)" = 4 ] && [ -z "$left" ]; then
  ok "a hung pi-agent's own children (one deaf to SIGTERM) are stopped with it: 4 started, 0 left"
else no "a hung pi-agent's own children (one deaf to SIGTERM) are stopped with it" "started: $kids; left: $left; $(ps -o pid=,pgid=,command= -p "$(printf '%s' "$kids" | tr ' ' ',' | sed 's/,$//')" 2>/dev/null | tr '\n' ';')"; fi
for k in $kids; do kill -9 "$k" 2>/dev/null; done

echo
printf 'Pi Agent.app against a stand-in install: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
