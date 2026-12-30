#!/bin/bash
# Pi Agent.app against a real install of this checkout (CI job "Menu bar app", macos-installer.yml).
#
#   INSTALL=… ACCOUNT=… SCRATCH=… LABEL=… EVID=… APP="/Applications/Pi Agent.app" tests/macos-tray-live.sh
#
# The install is the one tests/macos-installer.mjs kept (scoped HOME, its own launchd label), started again under
# launchd the way a user's install is (launchctl load -w, not the ephemeral bootstrap of the installer test), so the
# menu's restarts take the user's path. The app's --selftest chooses every menu item; a wrapper named by PI_AGENT_TRAY_CLI writes
# down each command the app runs, outside the app. While access from other devices is on (and after it is off), this
# script checks Pi Web from the network side with curl. Then: Quit left Pi Web running; the menu in Chinese; the app
# opened from /Applications by LaunchServices finds the install, opens Pi Web when opened again, and a second copy
# leaves. Results in $EVID/tray-live.json; exit 1 when a required check fails.
set -u
: "${INSTALL:?}" "${ACCOUNT:?}" "${SCRATCH:?}" "${LABEL:?}" "${EVID:?}" "${APP:?}"
BIN="$APP/Contents/MacOS/PiAgent"
mkdir -p "$EVID"
RESULTS="$EVID/tray-live.ndjson"; : > "$RESULTS"
pass=0; fail=0
record() {   # record REQUIRED(1|0) NAME OK(0|1) DETAIL
  local status=PASS
  if [ "$3" != 0 ]; then status=$([ "$1" = 1 ] && echo FAIL || echo INFO); fi
  printf '  %s  %s%s\n' "$status" "$2" "${4:+  ($4)}"
  /usr/bin/python3 -c 'import json,sys; print(json.dumps({"check":sys.argv[1],"ok":sys.argv[2]=="0","required":sys.argv[3]=="1","detail":sys.argv[4]}))' \
    "$2" "$3" "$1" "${4:-}" >> "$RESULTS"
  if [ "$3" = 0 ]; then pass=$((pass + 1)); elif [ "$1" = 1 ]; then fail=$((fail + 1)); fi
}

# The wrapper that writes down the app's commands (arguments only; the password comes on stdin and is not read here).
WRAP="$SCRATCH/trace-pi-agent"
cat > "$WRAP" <<'W'
#!/bin/bash
printf '%s\n' "$*" >> "$PI_AGENT_TRAY_TRACE"
exec "$PI_AGENT_HOME/bin/pi-agent" "$@"
W
chmod 755 "$WRAP"
PWFILE="$SCRATCH/tray-password"
( umask 077; printf 'tray-%s\n' "$(openssl rand -hex 12)" > "$PWFILE" )
PW="$(head -n 1 "$PWFILE")"
OLD_PORT="$(env -i HOME="$ACCOUNT" PATH=/usr/bin:/bin PI_AGENT_HOME="$INSTALL" "$INSTALL/bin/pi-agent" url | sed 's/.*://')"
NEW_PORT="$("$INSTALL/node/bin/node" -e 'const s=require("net").createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close()})')"
echo "port $OLD_PORT -> $NEW_PORT"

# UPDATE_JSON: the kit's releases/latest as GitHub's API answered the workflow's token. Unauthenticated calls from a
# shared runner address are rate-limited (run 52062573191: pi-agent update-check exit 1 in 121 ms), so the menu's
# update check reads that same answer from a file (PI_AGENT_UPDATE_URL, which pi-agent takes for tests and the app
# passes on); without it the command asks GitHub itself.
UPDATE_ENV=""
[ -n "${UPDATE_JSON:-}" ] && [ -s "$UPDATE_JSON" ] && UPDATE_ENV="PI_AGENT_UPDATE_URL=file://$UPDATE_JSON"
app_env() {
  env -i HOME="$ACCOUNT" PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR="$SCRATCH/tmp" LANG=en_US.UTF-8 USER="$(id -un)" \
    PI_AGENT_HOME="$INSTALL" PI_AGENT_LAUNCHD_LABEL="$LABEL" $UPDATE_ENV "$@"
}
# The PIDs of every running copy of the app (ps, not pgrep: the path has a space).
app_pids() { ps -axo pid=,command= | grep -F 'MacOS/PiAgent' | grep -v grep | awk '{print $1}'; }
# menu_shot FILE [ARGS...]: a separate copy of the app opens its menu from the menu bar and takes a screenshot of the
# screen (--screenshot-menu); stopped after 60 s whatever happens (an open menu holds that copy's main thread).
menu_shot() {
  local file="$1" p i=0; shift
  app_env "$BIN" --screenshot-menu "$file" "$@" >> "$EVID/menu-shots.log" 2>&1 &
  p=$!
  while kill -0 "$p" 2>/dev/null && [ "$i" -lt 60 ]; do sleep 1; i=$((i + 1)); done
  kill -9 "$p" 2>/dev/null; wait "$p" 2>/dev/null
  [ -s "$file" ]
}

# --- the network side of access from other devices -----------------------------------------------------------------
HS="$SCRATCH/handshake"; mkdir -p "$HS"
lan_ips() { ifconfig 2>/dev/null | awk '/inet /{print $2}' | grep -v '^127\.' | awk '!seen[$0]++'; }
network_check() {   # network_check NAME PORT -> HS/NAME.done
  local name="$1" port="$2" ip page api authed ok=true detail=""
  for ip in $(lan_ips); do
    page="$(curl -s -o /dev/null -m 10 -w '%{http_code} %{redirect_url}' "http://$ip:$port/" 2>/dev/null)"
    api="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "http://$ip:$port/api/home" 2>/dev/null)"
    authed="$(printf 'user = "pi:%s"\n' "$PW" | curl -s -o /dev/null -m 10 -w '%{http_code}' -K - "http://$ip:$port/api/home" 2>/dev/null)"
    detail="$detail $ip: / $page, /api/home $api, with the password $authed;"
    if [ "$name" = remote-on ]; then
      case "$page" in 307*/login*) ;; *) ok=false ;; esac
      [ "$api" = 401 ] || ok=false
      [ "$authed" = 200 ] || ok=false
    else
      [ "${page%% *}" = 000 ] && [ "$api" = 000 ] || ok=false
    fi
  done
  [ -n "$detail" ] || { ok=false; detail="no network address on this runner"; }
  /usr/bin/python3 -c 'import json,sys; print(json.dumps({"ok":sys.argv[1]=="true","detail":sys.argv[2].strip()}))' "$ok" "$detail" > "$HS/$name.done.tmp"
  mv "$HS/$name.done.tmp" "$HS/$name.done"
  echo "network side, $name: ok=$ok;$detail"
}
watch_handshakes() {
  local n
  while :; do
    for n in remote-on remote-off; do
      if [ -f "$HS/$n.ready" ] && [ ! -f "$HS/$n.done" ]; then
        [ "$n" = remote-on ] && menu_shot "$EVID/03-menu-remote-on.png"
        network_check "$n" "$(sed -n 's/.*"port":"\([0-9]*\)".*/\1/p' "$HS/$n.ready")"
      fi
    done
    [ -f "$HS/remote-off.done" ] && return 0
    sleep 0.5
  done
}

# --- 1. every menu item through --selftest --------------------------------------------------------------------------
menu_shot "$EVID/01-menu.png"
record 0 "a screenshot of the open menu (English)" "$([ -s "$EVID/01-menu.png" ]; echo $?)" "$(tail -n 1 "$EVID/menu-shots.log" 2>/dev/null)"
watch_handshakes > "$EVID/network-side.log" 2>&1 &
watcher=$!
TRACE="$EVID/tray-trace.txt"; : > "$TRACE"
app_env PI_AGENT_TRAY_CLI="$WRAP" PI_AGENT_TRAY_TRACE="$TRACE" PI_AGENT_TRAY_TEST_PORT="$NEW_PORT" \
  PI_AGENT_TRAY_TEST_PASSWORD_FILE="$PWFILE" PI_AGENT_TRAY_TEST_HTTP=1 PI_AGENT_TRAY_TEST_SHOTS="$EVID" \
  PI_AGENT_TRAY_TEST_HANDSHAKE="$HS" PI_AGENT_TRAY_TEST_WAIT_S=120 \
  "$BIN" --selftest "$EVID/selftest.json" > "$EVID/selftest-stderr.log" 2>&1 &
app=$!
i=0; while kill -0 "$app" 2>/dev/null && [ "$i" -lt 1500 ]; do sleep 1; i=$((i + 1)); done
if kill -0 "$app" 2>/dev/null; then kill -9 "$app"; rc=124; else wait "$app"; rc=$?; fi
kill "$watcher" 2>/dev/null; wait "$watcher" 2>/dev/null
cat "$EVID/selftest-stderr.log"
record 1 "the selftest ran to Quit (exit 0, report written)" "$([ "$rc" = 0 ] && [ -f "$EVID/selftest.json" ]; echo $?)" "exit $rc"
got="$(grep -vxE 'url|status' "$TRACE")"
want="$(printf '%s\n' 'open' "port $NEW_PORT --restart" 'open' 'restart' 'remote password --stdin' 'remote on --restart' 'remote off --restart' 'update-check --json')"
record 1 "the commands the menu items ran, written down outside the app, in order" "$([ "$got" = "$want" ]; echo $?)" "$(printf '%s' "$got" | tr '\n' ',')"
/usr/bin/python3 - "$EVID/selftest.json" "$RESULTS" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
out = open(sys.argv[2], 'a')
for c in d.get('checks', []):
    soft = 'SMAppService' in c['check'] or 'unregisters' in c['check']
    out.write(json.dumps({"check": "selftest: " + c['check'], "ok": c['ok'], "required": not soft, "detail": json.dumps(c.get('detail', ''))[:400]}) + "\n")
    print('  %s  selftest: %s' % ('PASS' if c['ok'] else ('INFO' if soft else 'FAIL'), c['check']))
sys.exit(0 if all(c['ok'] for c in d.get('checks', []) if not ('SMAppService' in c['check'] or 'unregisters' in c['check'])) and d.get('checks') else 1)
PY
record 1 "the selftest's own checks (Pi Web over 127.0.0.1, lsof, the menu, the network side)" "$?"
record 1 "the password is in no argument, report, log or screenshot name" "$(! grep -rqF "$PW" "$EVID" "$TRACE"; echo $?)"
record 1 "the password file is 0600" "$([ "$(stat -f %Lp "$INSTALL/remote-access-password")" = 600 ]; echo $?)" "$(stat -f %Lp "$INSTALL/remote-access-password")"
record 1 "access from other devices is off again (no remote-access file)" "$([ ! -e "$INSTALL/remote-access" ]; echo $?)"
code="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "http://127.0.0.1:$NEW_PORT/api/home")"
record 1 "Quit left Pi Web running: 127.0.0.1:$NEW_PORT/api/home answers 200 after the app ended" "$([ "$code" = 200 ]; echo $?)" "HTTP $code"
record 1 "no copy of the app is left running" "$(! app_pids | grep -q .; echo $?)" "$(app_pids | tr '\n' ' ')"
record 1 "the saved port is $NEW_PORT and the plist has it" "$([ "$(cat "$INSTALL/pi-web-port")" = "$NEW_PORT" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :EnvironmentVariables:PI_WEB_PORT' "$ACCOUNT/Library/LaunchAgents/$LABEL.plist")" = "$NEW_PORT" ]; echo $?)"
record 1 "the update check asked the kit's releases (pi-agent's own URL, or GitHub's answer for it)" \
  "$(grep -q '^UPDATE_URL="${PI_AGENT_UPDATE_URL:-https://api.github.com/repos/WOOWTECH/Woow_native_os_pi_agent/releases/latest}"$' "$INSTALL/bin/pi-agent" \
     && /usr/bin/python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); s=[x for x in d["steps"] if x["item"]=="update"][0]; o=s["kit"][0]["output"]; j=json.loads(o.strip().splitlines()[-1]); assert j["url"].startswith("https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/")' "$EVID/selftest.json"; echo $?)" \
  "${UPDATE_ENV:-GitHub asked directly}"
record 0 "Open Pi Web started the default browser (Safari)" "$(pgrep -x Safari >/dev/null; echo $?)"

# --- 1b. access on while a program of another user holds the port on a network address ------------------------------
# A real Mac, 2026-12-28: `tailscale serve` of port 30141 on the tailnet address (Tailscale's extension runs as root).
# macOS then refuses this user's bind of 0.0.0.0:30141 while 127.0.0.1:30141 stays free; the start used to refuse every
# minute (exit 75) and Pi Web was gone for the Mac itself. Here root's listener on 127.0.0.2 stands in for Tailscale's.
LOG="$INSTALL/logs/pi-web.log"
HOLD="$SCRATCH/hold-$NEW_PORT.js"
printf '%s\n' 'require("net").createServer().listen(Number(process.argv[2]),"127.0.0.2");setTimeout(()=>process.exit(0),600000)' > "$HOLD"
if sudo -n /sbin/ifconfig lo0 alias 127.0.0.2 up 2>/dev/null; then
  sudo -n "$INSTALL/node/bin/node" "$HOLD" "$NEW_PORT" > /dev/null 2>&1 &
  sleep 2
  held="$(netstat -anv -p tcp 2>/dev/null | grep -E "127\.0\.0\.2\.$NEW_PORT .*LISTEN" | head -n 1)"
  record 1 "root listens on 127.0.0.2:$NEW_PORT (stand-in of tailscale serve)" "$([ -n "$held" ]; echo $?)" "$held"
  # A tailscale stand-in where the Mac app keeps its command line tool (Pi Web's start finds it there when tailscale is
  # not on PATH): `status --json` names this machine pi-ci-stand-in.tailnet-0000.ts.net.
  TSAPP=/Applications/Tailscale.app/Contents/MacOS
  ts_stub=0
  if [ ! -e /Applications/Tailscale.app ] && ! command -v tailscale >/dev/null 2>&1; then
    printf '%s\n' '#!/bin/sh' '[ "$1 $2" = "status --json" ] && printf "%s\n" "{\"Self\":{\"DNSName\":\"pi-ci-stand-in.tailnet-0000.ts.net.\"}}"' 'exit 0' > "$SCRATCH/ts-stub"
    sudo -n /bin/mkdir -p "$TSAPP" && sudo -n /usr/bin/install -m 0755 "$SCRATCH/ts-stub" "$TSAPP/Tailscale" && ts_stub=1
  fi
  lines_before="$(wc -l < "$LOG" 2>/dev/null || echo 0)"
  out="$(app_env "$INSTALL/bin/pi-agent" remote on --restart < /dev/null 2>&1)"; rc=$?
  # 0.2.29: on 127.0.0.1 then, but still behind the password (tailscale serve forwards the tailnet to 127.0.0.1:PORT;
  # 0.2.28 dropped the password there).
  code=000; for _ in $(seq 1 90); do code="$(printf 'user = "pi:%s"\n' "$PW" | curl -s -o /dev/null -m 5 -w '%{http_code}' -K - "http://127.0.0.1:$NEW_PORT/api/home")"; [ "$code" = 200 ] && break; sleep 2; done
  anon="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$NEW_PORT/api/home")"
  new_log="$(tail -n +"$((lines_before + 1))" "$LOG" 2>/dev/null)"
  record 1 "remote on with the port held on a network address: Pi Web still answers on 127.0.0.1:$NEW_PORT (loopback), behind the password (401 without it, 200 with it)" "$([ "$code" = 200 ] && [ "$anon" = 401 ]; echo $?)" "remote on exit $rc; HTTP $code with the password, $anon without; $(printf '%s' "$new_log" | grep -a -e WARN -e refusing | tail -n 3 | tr '\n' ' ')"
  # tailscale serve forwards with the Host the tailnet device used (<machine>.<tailnet>.ts.net); Pi Web's Host check
  # answers 403 "Untrusted request" to a name it was not given. With access on, the start allows this machine's name.
  TSH='Host: pi-ci-stand-in.tailnet-0000.ts.net'
  tsn="$(curl -s -o /dev/null -m 5 -w '%{http_code}' -H "$TSH" "http://127.0.0.1:$NEW_PORT/api/home")"
  tsp="$(printf 'user = "pi:%s"\n' "$PW" | curl -s -o /dev/null -m 5 -w '%{http_code}' -K - -H "$TSH" "http://127.0.0.1:$NEW_PORT/api/home")"
  if [ "$ts_stub" = 1 ]; then
    record 1 "remote on, tailscale (stand-in at $TSAPP) names this machine: a ts.net Host meets the password (401 without, 200 with)" "$([ "$tsn" = 401 ] && [ "$tsp" = 200 ] && printf '%s' "$new_log" | grep -aq 'tailnet name is allowed as a Host'; echo $?)" "HTTP $tsn without, $tsp with; $(printf '%s' "$new_log" | grep -a 'tailnet name' | tail -n 1)"
  else
    record 0 "remote on, a ts.net Host with a tailscale stand-in (needs sudo -n and no Tailscale on this runner)" 1 "HTTP $tsn without, $tsp with"
  fi
  st="$(app_env "$INSTALL/bin/pi-agent" remote status < /dev/null 2>&1)"
  record 1 "...pi-agent remote status says 127.0.0.1 only and names the holder on 127.0.0.2:$NEW_PORT, and offers no 'other devices open'" "$(printf '%s' "$st" | grep -q 'Pi Web now: listening on 127.0.0.1 only' && printf '%s' "$st" | grep -q "another program listens on 127.0.0.2:$NEW_PORT" && ! printf '%s' "$st" | grep -q 'other devices open'; echo $?)" "$(printf '%s' "$st" | tr '\n' ' ' | cut -c1-900)"
  record 1 "...and the log says why with a WARN naming the port, not a refusal" "$(printf '%s' "$new_log" | grep -aq "another program holds port $NEW_PORT on a network address" && ! printf '%s' "$new_log" | grep -aq 'refusing to start'; echo $?)"
  app_env "$INSTALL/bin/pi-agent" remote off --restart < /dev/null > /dev/null 2>&1
  if [ "$ts_stub" = 1 ]; then
    code=000; for _ in $(seq 1 90); do code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$NEW_PORT/api/home")"; [ "$code" = 200 ] && break; sleep 2; done
    tsn="$(curl -s -o /dev/null -m 5 -w '%{http_code}' -H "$TSH" "http://127.0.0.1:$NEW_PORT/api/home")"
    record 1 "remote off, tailscale names this machine: the ts.net Host stays refused by Pi Web (403), no password asked" "$([ "$tsn" = 403 ]; echo $?)" "HTTP $tsn (127.0.0.1: $code)"
    sudo -n /bin/rm -f "$TSAPP/Tailscale"; sudo -n /bin/rmdir "$TSAPP" /Applications/Tailscale.app/Contents /Applications/Tailscale.app 2>/dev/null
  fi
  sudo -n pkill -f "$HOLD" 2>/dev/null
  sudo -n /sbin/ifconfig lo0 -alias 127.0.0.2 2>/dev/null
  code=000; for _ in $(seq 1 90); do code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$NEW_PORT/api/home")"; [ "$code" = 200 ] && break; sleep 2; done
  record 1 "access off again, the holder gone: Pi Web answers on 127.0.0.1:$NEW_PORT" "$([ ! -e "$INSTALL/remote-access" ] && [ "$code" = 200 ]; echo $?)" "HTTP $code"
else
  record 0 "the port held on a network address by another user (needs sudo -n for lo0 alias 127.0.0.2)" 1 "no sudo here"
fi
rm -f "$HOLD"

# --- 2. the menu in Chinese (macOS language zh-Hant) -----------------------------------------------------------------
menu_shot "$EVID/04-menu-zh-Hant.png" -AppleLanguages '(zh-Hant)'
record 0 "a screenshot of the open menu (Chinese)" "$([ -s "$EVID/04-menu-zh-Hant.png" ]; echo $?)"
record 0 "a screenshot of the open menu with access from other devices on" "$([ -s "$EVID/03-menu-remote-on.png" ]; echo $?)"
app_env "$BIN" --snapshot "$EVID/menu-zh-Hant.json" -AppleLanguages '(zh-Hant)' > /dev/null 2>&1
record 1 "the menu speaks Taiwan Chinese with macOS set to zh-Hant" "$(grep -q '允許其他裝置存取' "$EVID/menu-zh-Hant.json" 2>/dev/null; echo $?)" \
  "$(/usr/bin/python3 -c 'import json,sys; print(" | ".join(i["title"] for i in json.load(open(sys.argv[1]))["menu"] if i.get("title")))' "$EVID/menu-zh-Hant.json" 2>/dev/null)"
app_env "$BIN" --snapshot "$EVID/menu-en.json" > /dev/null 2>&1

# --- 3. opened from /Applications by LaunchServices; opened again; a second copy -------------------------------------
OTRACE="$EVID/tray-trace-open.txt"; : > "$OTRACE"
set +e
open --env HOME="$ACCOUNT" --env PI_AGENT_HOME="$INSTALL" --env PI_AGENT_LAUNCHD_LABEL="$LABEL" \
     --env PI_AGENT_TRAY_CLI="$WRAP" --env PI_AGENT_TRAY_TRACE="$OTRACE" "$APP" > "$EVID/open-env.log" 2>&1
open_rc=$?
i=0; while ! grep -qx status "$OTRACE" && [ "$i" -lt 30 ]; do sleep 1; i=$((i + 1)); done
ps -axo pid,command | grep -F 'MacOS/PiAgent' | grep -v grep > "$EVID/ps-after-open.txt"
if grep -qx url "$OTRACE" && grep -qx status "$OTRACE"; then
  how="LaunchServices (open --env)"
  record 0 "opened by LaunchServices from /Applications (open --env), the app read the install" 0 "$(tr '\n' ',' < "$OTRACE")"
else
  record 0 "opened by LaunchServices from /Applications (open --env), the app read the install" 1 \
    "open exit $open_rc: $(tr '\n' ' ' < "$EVID/open-env.log"); processes: $(tr '\n' ' ' < "$EVID/ps-after-open.txt")"
  pkill -f 'MacOS/PiAgent' 2>/dev/null; sleep 2
  app_env PI_AGENT_TRAY_CLI="$WRAP" PI_AGENT_TRAY_TRACE="$OTRACE" "$BIN" > "$EVID/first-copy.log" 2>&1 &
  how="its binary"
  i=0; while ! grep -qx status "$OTRACE" && [ "$i" -lt 30 ]; do sleep 1; i=$((i + 1)); done
fi
sleep 2
first="$(app_pids | head -n 1)"
record 1 "started by $how, the app runs and read the install (pi-agent url, status)" "$([ -n "$first" ] && grep -qx url "$OTRACE" && grep -qx status "$OTRACE"; echo $?)" "pid ${first:-none}; $(tr '\n' ',' < "$OTRACE")"
open "$APP"; sleep 5
record 1 "opened again from Finder's way (open), it opens Pi Web (applicationShouldHandleReopen -> pi-agent open)" "$(grep -qx open "$OTRACE"; echo $?)" "$(tr '\n' ',' < "$OTRACE")"
before="$(grep -cx open "$OTRACE")"
app_env "$BIN" > "$EVID/second-copy.log" 2>&1 &
second=$!; i=0; while kill -0 "$second" 2>/dev/null && [ "$i" -lt 150 ]; do sleep 0.1; i=$((i + 1)); done
sleep 3
record 1 "a second copy leaves at once and the first keeps running (one instance)" "$(! kill -0 "$second" 2>/dev/null && kill -0 "$first" 2>/dev/null; echo $?)" "$(cat "$EVID/second-copy.log")"
record 1 "the first copy opened Pi Web when the second one asked" "$([ "$(grep -cx open "$OTRACE")" -gt "$before" ]; echo $?)"
kill "$second" 2>/dev/null
pkill -f 'MacOS/PiAgent' 2>/dev/null; sleep 2
record 1 "no copy of the app is left running at the end" "$(! app_pids | grep -q .; echo $?)" "$(app_pids | tr '\n' ' ')"
code="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "http://127.0.0.1:$NEW_PORT/api/home")"
record 1 "Pi Web still answers after that copy ended too" "$([ "$code" = 200 ]; echo $?)" "HTTP $code"
echo "PIWEB_URL=http://127.0.0.1:$NEW_PORT" > "$EVID/piweb-url.env"

/usr/bin/python3 -c '
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1])]
json.dump({"pass": all(r["ok"] for r in rows if r["required"]), "checks": rows}, open(sys.argv[2], "w"), indent=2)' "$RESULTS" "$EVID/tray-live.json"
rm -f "$PWFILE"
echo
printf 'Pi Agent.app against a real install: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
