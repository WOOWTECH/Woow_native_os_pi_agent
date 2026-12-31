#!/bin/bash
# The desktop controls of native 0.2.26 (docs/DESKTOP-CONTROLS.md): `pi-agent port`, `pi-agent remote`, `pi-agent
# update-check`, `pi-agent open` with the WSL openers, `pi-agent desktop`, `pi-agent autostart`, and what pi-web-start.sh
# and the service stage of install.sh do with those settings.
#
#   A  port: 1024-65535 and not one of the browsers' bad ports; saved in $PI_AGENT_HOME/pi-web-port and written into this
#      install's unit (never another install's); `pi-agent url` and `pi-agent port` read it back; a port another program
#      holds is refused with a free one suggested; no restart without --restart, and none from inside Pi Agent
#   B  the service stage: PI_WEB_PORT is saved; a reinstall or an upgrade without it keeps the saved port ("upgrade keeps
#      the port"), an install from before 0.2.26 keeps the port of its unit; a bad PI_WEB_PORT stops before anything is
#      written; the unit does not restart a start refused for a busy port (RestartPreventExitStatus=75); a PI_WEB_PORT is
#      taken only when it differs from the unit's port and the installer is not inside Pi Agent (a Pi Web terminal
#      inherits the old port: it must not undo `pi-agent port N`)
#   C  remote: the password only from stdin or a terminal, at least 8 characters, in a 0600 file and nowhere else; `on`
#      refused without a password, on Pi Web older than 0.25.0 (a pre-release of 0.25.0 too), on an unwritable .next or
#      .next/server, on WSL2; `remote status` writes nothing (no probe file in the tree)
#   D  pi-web-start.sh: off -> 127.0.0.1 (a non-loopback PI_WEB_HOSTNAME from outside is replaced), no password from the
#      file; on -> 0.0.0.0 with the file's password; on but not possible -> 127.0.0.1 and a WARN (also when another
#      program holds the port on a network address only, as tailscale serve does: then WITH the password, 0.2.29); the
#      saved port; a port another program holds -> exit 75 with a plain message, before the preview-mode secrets are
#      touched; off (or on but not possible) -> a PI_WEB_ALLOWED_HOSTS from outside is dropped too, and another program
#      on a network address at the port (tailscale serve) is named with a WARN and `tailscale serve reset` (0.2.29)
#   E  update-check: reads the newest release, compares with VERSION, prints the steps, downloads nothing; on a Mac it
#      promises no .pkg on the release page
#   F  open: xdg-open, then wslview, explorer.exe, cmd.exe /c start
#   G  desktop: the applications-menu entry (desktop-file-validate when it is installed), installed by the service stage
#      only in a desktop session, removed by `pi-agent desktop remove`, another install's left alone; a % in the path is
#      %% in Exec= (not a field code)
#   H  autostart: systemctl --user enable/disable pi-web.service and the linger state; a reinstall keeps autostart off,
#      a first install enables it
#   I  session-home's curl gets the password on stdin, never on its command line
#   J  on a Mac (stand-in uname and launchctl, 0.2.28): `pi-agent status` prints only the line of this install's label
#      (not io.woowtech.pi-agent.session-home or the menu bar app's application.* line), else "not loaded"; `pi-agent
#      restart` waits until launchd no longer knows the job before it starts it again, on the user's path (unload /
#      load -w) and on the ephemeral one (bootout / bootstrap, where "Bootstrap failed: 5" was seen), and a stop of a
#      job that is not loaded does not end it
#   K  what runs, not what is saved (0.2.29): `pi-agent remote status` reads the listeners of the port (/proc/net/tcp on
#      Linux, netstat on a Mac) and offers "other devices open: http://IP:PORT" only while something listens on every
#      interface; 127.0.0.1 only, nothing, unknown are said as such; another program on another address of the port
#      (tailscale serve) is named by `remote status`, `remote on` and `remote off`, with or without the password as it is (with access off: `tailscale serve reset`)
#
#   tests/desktop-controls.sh
#
# Hermetic: a temporary directory as HOME and PI_AGENT_HOME, stand-ins for systemctl, loginctl and the openers, a stand-in
# node for Pi Web; the real node only for the preview-secrets helper and the port probe. Listeners only on 127.0.0.1 and
# random ports. Nothing outside the temporary directory is read or written. DESKTOP_FILE_VALIDATE_REQUIRED=1 turns the
# SKIP of a missing desktop-file-validate into a FAIL (CI installs desktop-file-utils).
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; }
check() { local label="$1"; shift; if "$@"; then ok "$label"; else no "$label" "${WHY:-}"; fi; WHY=""; }
WHY=""

REAL_NODE="$(command -v node 2>/dev/null || true)"
[ -n "$REAL_NODE" ] || { echo "node is needed"; exit 2; }
W="$(mktemp -d "${TMPDIR:-/tmp}/pa-desktop-controls.XXXXXX")" || exit 2
LISTENERS=""
cleanup() { local p; for p in $LISTENERS $(cat "$W/fake-piweb.pid" 2>/dev/null); do kill "$p" 2>/dev/null; done; rm -rf "$W"; }
trap cleanup EXIT
H="$W/home"; PA="$W/pa"; FAKE="$W/fake"; CALLS="$W/calls"
mkdir -p "$H/.config/systemd/user" "$PA/bin" "$PA/node/bin" "$PA/data" "$PA/home" "$PA/share/pi-agent" "$FAKE"
TREE="$PA/piweb/lib/node_modules/@agegr/pi-web"
mkdir -p "$TREE/bin" "$TREE/.next/server"
: > "$TREE/bin/pi-web.js"
printf '{\n  "name": "@agegr/pi-web",\n  "version": "0.25.0",\n  "private": false\n}\n' > "$TREE/package.json"
printf '{"preview":{"previewModeId":"a","previewModeSigningKey":"b","previewModeEncryptionKey":"c"}}' > "$TREE/.next/prerender-manifest.json"
printf '{"previewModeId":"a","previewModeSigningKey":"b","previewModeEncryptionKey":"c"}' > "$TREE/.next/server/preview-props.json"
# What the wire stage installs (the scripts this test needs).
for f in pi-agent pi-agent-settings.sh pi-web-start.sh pi-agent-env.sh pi-web-rotate-preview.mjs pi-agent-session-home; do
  install -m 0755 "$HERE/rootfs/bin/$f" "$PA/bin/$f"
done
: > "$PA/bin/pi-agent-share-state.mjs"
install -m 0644 "$HERE/rootfs/share/pi-agent/pi-agent.svg" "$PA/share/pi-agent/pi-agent.svg"
printf '0.2.26\n' > "$PA/VERSION"
# The stand-in node: as Pi Web it writes down what it was started with (the password only as a yes/no and a hash);
# everything else -- the preview-secrets helper, the port probe (-e), update-check's JSON reader -- goes to the real node.
cat > "$PA/node/bin/node" <<EOF
#!/bin/bash
case "\${1:-}" in
  */pi-web.js) { echo "HOSTNAME=\${PI_WEB_HOSTNAME-unset}"; echo "PORT=\${PORT-unset}"; echo "ALLOWED=\${PI_WEB_ALLOWED_HOSTS-unset}"; echo "LOOPBACK=\${PI_WEB_LOOPBACK_HOSTS_ONLY-unset}"
                 if [ -n "\${PI_WEB_PASSWORD+x}" ]; then echo "PASSWORD=set"; echo "PASSWORD_SHA=\$(printf '%s' "\$PI_WEB_PASSWORD" | sha256sum | cut -c1-16)"; else echo "PASSWORD=unset"; fi; } > "$W/piweb.env"; exit 0 ;;
  */pi-agent-share-state.mjs) exit 0 ;;
esac
exec "$REAL_NODE" "\$@"
EOF
chmod 755 "$PA/node/bin/node"
# systemctl and loginctl stand-ins: they note what they are asked. With $W/manager-dir the stand-in plays a systemd --user
# manager that reads its units from that folder (its UnitPath, the FragmentPath of pi-web.service); with $W/emulate,
# "start pi-web" starts a listener on 127.0.0.1 at the PI_WEB_PORT of the unit it reads ($W/force-port instead, when
# that file is there) and "stop pi-web" stops it, as systemd starts and stops Pi Web from the unit file.
cat > "$FAKE/systemctl" <<EOF
#!/bin/bash
echo "\$*" >> "$CALLS"
mdir() { cat "$W/manager-dir" 2>/dev/null || echo "$H/.config/systemd/user"; }
case "\$*" in
  *"show -p UnitPath --value"*) [ -f "$W/manager-dir" ] && echo "$H/.config/systemd/user.control /run/user/1/systemd/transient \$(mdir) /etc/systemd/user /run/user/1/systemd/user /usr/lib/systemd/user"; exit 0 ;;
  *"show -p FragmentPath --value pi-web.service"*) [ -f "$W/manager-dir" ] && [ -f "\$(mdir)/pi-web.service" ] && echo "\$(mdir)/pi-web.service"; exit 0 ;;
  *"show -p LoadState --value pi-web.service"*) cat "$W/loadstate" 2>/dev/null || echo not-found; exit 0 ;;
  *"--user stop pi-web"*)
    if [ -f "$W/fake-piweb.pid" ]; then
      p="\$(cat "$W/fake-piweb.pid")"; kill "\$p" 2>/dev/null; rm -f "$W/fake-piweb.pid"
      for _ in \$(seq 1 50); do kill -0 "\$p" 2>/dev/null || break; sleep 0.1; done
    fi; exit 0 ;;
  *"--user start pi-web"*)
    [ -f "$W/emulate" ] || exit 0
    port="\$(cat "$W/force-port" 2>/dev/null || sed -n 's/^Environment=PI_WEB_PORT=//p' "\$(mdir)/pi-web.service" 2>/dev/null | head -n 1)"
    [ -n "\$port" ] || exit 0
    "$REAL_NODE" -e 'require("net").createServer().listen(Number(process.argv[1]),"127.0.0.1");setTimeout(()=>process.exit(0),120000)' "\$port" > /dev/null 2>&1 < /dev/null &
    echo \$! > "$W/fake-piweb.pid"; exit 0 ;;
  *is-active*) [ -e "$W/pi-web-runs" ] ;;
  *is-enabled*) cat "$W/enabled" 2>/dev/null || echo disabled ;;
  *" enable pi-web.service"*|*" enable --now pi-web.service"*) echo enabled > "$W/enabled" ;;
  *" disable pi-web.service"*) echo disabled > "$W/enabled" ;;
  *) exit 0 ;;
esac
EOF
printf '#!/bin/bash\necho "loginctl $*" >> %s\n[ "$1" = show-user ] && echo "Linger=$(cat %s/linger 2>/dev/null || echo no)"\nexit 0\n' "$CALLS" "$W" > "$FAKE/loginctl"
# The openers fail unless a test makes them succeed: no real browser is ever asked.
for o in xdg-open wslview explorer.exe cmd.exe; do
  printf '#!/bin/bash\necho "%s $*" >> %s/opened\n[ -e %s/%s-works ] && exit 0\n[ "%s" = explorer.exe ] && exit 1\nexit 3\n' "$o" "$W" "$W" "$o" "$o" > "$W/opener-$o"
  chmod 755 "$W/opener-$o"
done
chmod 755 "$FAKE/systemctl" "$FAKE/loginctl"
ln -s "$W/opener-xdg-open" "$FAKE/xdg-open"
BASE_PATH="$FAKE:$(dirname "$REAL_NODE"):/usr/bin:/bin"
# A tailscale stand-in (0.2.29, the tailnet name): `status --json` prints $W/ts.json and exits with $W/ts.rc, after
# $W/ts.sleep seconds; it notes every call in $W/ts.calls. Only on PATH where a test puts $TSD first.
TSD="$W/ts-stub"; mkdir -p "$TSD"; echo 0 > "$W/ts.rc"; echo 0 > "$W/ts.sleep"
cat > "$TSD/tailscale" <<EOF
#!/bin/bash
echo "tailscale \$*" >> "$W/ts.calls"
sleep "\$(cat "$W/ts.sleep")"
[ "\$*" = "status --json" ] && cat "$W/ts.json" 2>/dev/null
exit "\$(cat "$W/ts.rc")"
EOF
chmod 755 "$TSD/tailscale"
ts_json() { printf '{\n  "BackendState": "Running",\n  "Self": {\n    "HostName": "MyMac",\n    "DNSName": "%s",\n    "TailscaleIPs": ["100.101.102.103"]\n  },\n  "Peer": {\n    "nodekey:1": {"DNSName": "peer-box.tailb7a69b.ts.net."}\n  }\n}\n' "$1" > "$W/ts.json"; }

pa() { env -i HOME="$H" PATH="${PATH_OVERRIDE:-$BASE_PATH}" PI_AGENT_HOME="$PA" LANG=C.UTF-8 ${EXTRA_ENV:-} /bin/bash "$PA/bin/pi-agent" "$@"; }
free_port() { "$REAL_NODE" -e 'const s=require("net").createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close()})'; }
listen_on() {   # listen_on PORT [HOST]: a listener on HOST (127.0.0.1):PORT, until the test ends
  "$REAL_NODE" -e 'require("net").createServer().listen(Number(process.argv[1]),process.argv[2],()=>console.log("up"));setTimeout(()=>process.exit(0),120000)' "$1" "${2:-127.0.0.1}" > "$W/listen.$1" 2>&1 &
  LISTENERS="$LISTENERS $!"
  local i; for i in $(seq 1 50); do grep -q up "$W/listen.$1" 2>/dev/null && return 0; sleep 0.1; done; return 1
}
write_unit() {   # write_unit HOME PORT: a unit as install.sh writes it
  printf '[Unit]\nDescription=Woow Pi Agent (pi-web)\n\n[Service]\nType=simple\nEnvironment=PI_AGENT_HOME=%s\nEnvironment=PI_WEB_PORT=%s\nRestart=on-failure\n' "$1" "$2" > "$H/.config/systemd/user/pi-web.service"
}
unit_port() { sed -n 's/^Environment=PI_WEB_PORT=//p' "$H/.config/systemd/user/pi-web.service"; }
saved() { cat "$PA/pi-web-port" 2>/dev/null; }

echo "== A. pi-agent port"
for bad in 80 1023 65536 abc 0300 ''; do
  out="$(pa port "$bad" --no-restart 2>&1)"; rc=$?
  WHY="rc=$rc out=$out"; check "port '$bad' is refused (exit 2) and nothing is saved" test "$rc" = 2 -a ! -e "$PA/pi-web-port"
done
out="$(pa port 6000 --no-restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "a bad port of the Fetch standard (6000) is refused and named as one" bash -c '[ "$1" = 2 ] && printf "%s" "$2" | grep -q "browsers refuse"' _ "$rc" "$out"
out="$(pa port 2>&1)"
WHY="$out"; check "port with nothing saved shows the default 30141" bash -c 'printf "%s" "$1" | grep -q "Pi Web port: 30141 (the default"' _ "$out"
write_unit "$PA" 30141
P1="$(free_port)"
: > "$CALLS"
out="$(pa port "$P1" --no-restart 2>&1)"; rc=$?
WHY="rc=$rc file=$(saved) unit=$(unit_port) $out"; check "port $P1 is saved in pi-web-port and written into this install's unit" test "$rc" = 0 -a "$(saved)" = "$P1" -a "$(unit_port)" = "$P1"
WHY="$(tr '\n' '|' < "$CALLS")"; check "...systemd reloads the unit, and Pi Web is not restarted without --restart" bash -c 'grep -q "daemon-reload" "$1" && ! grep -q -e "restart" -e "stop" -e "start" "$1"' _ "$CALLS"
WHY="$out"; check "...and the message warns that bookmarks and the PWA belong to the old address" bash -c 'printf "%s" "$1" | grep -q "PWA"' _ "$out"
WHY="$(pa url)"; check "pi-agent url uses the saved port" test "$(pa url)" = "http://127.0.0.1:$P1"
WHY="$(pa port)"; check "pi-agent port shows it" bash -c 'pa_out="$1"; printf "%s" "$pa_out" | grep -q "Pi Web port: $2 (saved"' _ "$(pa port)" "$P1"
WHY="$(EXTRA_ENV="PI_WEB_PORT=31999" pa url)"; check "an explicit PI_WEB_PORT still wins for one command" test "$(EXTRA_ENV="PI_WEB_PORT=31999" pa url)" = "http://127.0.0.1:31999"
# Another install's unit is never changed.
write_unit "$W/other-install" 30141
P2="$(free_port)"
out="$(pa port "$P2" --no-restart 2>&1)"
WHY="unit=$(unit_port) $out"; check "the unit of another install keeps its port (the saved port still changes)" test "$(unit_port)" = 30141 -a "$(saved)" = "$P2"
write_unit "$PA" "$P2"
# A port another program holds.
BUSY="$(free_port)"; listen_on "$BUSY" || no "listener on $BUSY" "did not start"
out="$(pa port "$BUSY" --no-restart 2>&1)"; rc=$?
WHY="rc=$rc saved=$(saved) $out"; check "a port another program holds is refused (exit 1) and nothing changes" test "$rc" = 1 -a "$(saved)" = "$P2" -a "$(unit_port)" = "$P2"
WHY="$out"; check "...with the reason (another program, such as the Pi Web desktop app) and a free port near it" bash -c 'printf "%s" "$1" | grep -q "already used by another program" && printf "%s" "$1" | grep -q "a free port near it: [0-9]"' _ "$out"
# Restart only on request, and never from inside Pi Agent.
P3="$(free_port)"; : > "$CALLS"
out="$(EXTRA_ENV="PI_CODING_AGENT_DIR=$PA/data" pa port "$P3" --restart 2>&1)"
WHY="$(tr '\n' '|' < "$CALLS") $out"; check "--restart from inside Pi Agent (PI_CODING_AGENT_DIR set) does not restart, and says to use a terminal" bash -c '! grep -q -e " stop" -e " start" "$1" && printf "%s" "$2" | grep -q "runs inside Pi Agent"' _ "$CALLS" "$out"
P4="$(free_port)"; : > "$CALLS"; touch "$W/emulate"
out="$(pa port "$P4" --restart 2>&1)"; rc=$?
WHY="$(tr '\n' '|' < "$CALLS")"; check "--restart from a terminal restarts the service (stop, then start) after the warning about running conversations" bash -c 'grep -q -- "--user stop pi-web" "$1" && grep -q -- "--user start pi-web" "$1" && printf "%s" "$2" | grep -q "ends every conversation"' _ "$CALLS" "$out"
WHY="rc=$rc $out"; check "...and waits until Pi Web answers on the new port (exit 0, says so)" bash -c '[ "$1" = 0 ] && printf "%s" "$2" | grep -q "Pi Web answers on port $3"' _ "$rc" "$out" "$P4"
out="$(pa port "$P4" 2>&1)"
WHY="$out"; check "the port in use already: nothing to do" bash -c 'printf "%s" "$1" | grep -q "already uses port"' _ "$out"
# Pi Web comes back on the old port (a unit the command did not change): exit 1, loudly, at once.
P4B="$(free_port)"; printf '%s\n' "$P4" > "$W/force-port"
began=$SECONDS; out="$(EXTRA_ENV="PI_AGENT_PORT_WAIT_S=60" pa port "$P4B" --restart 2>&1)"; rc=$?; took=$((SECONDS - began))
WHY="rc=$rc took=${took}s $out"; check "Pi Web back on the old port after port --restart: exit 1, 'answers on the old port $P4, not on $P4B', without waiting out the limit" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "answers on the old port $3, not on $4" && [ "$5" -lt 30 ]' _ "$rc" "$out" "$P4" "$P4B" "$took"
rm -f "$W/force-port"
# Nothing answers at all: exit 1 after PI_AGENT_PORT_WAIT_S.
rm -f "$W/emulate"; P4C="$(free_port)"
out="$(EXTRA_ENV="PI_AGENT_PORT_WAIT_S=2" pa port "$P4C" --restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "nothing answers on the new port after the restart: exit 1, says so and where to look" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "does not answer on port $3" && printf "%s" "$2" | grep -q "pi-agent logs"' _ "$rc" "$out" "$P4C"

echo "== A2. XDG_CONFIG_HOME: the installer and pi-agent port use the unit systemd --user reads"
# A systemd --user manager with XDG_CONFIG_HOME=$W/xdg: it reads $W/xdg/systemd/user (0.2.26 and 0.2.27 wrote
# ~/.config/systemd/user, and pi-agent port then saved the port while Pi Web came back on the old one).
XDG="$W/xdg"; XUNIT="$XDG/systemd/user/pi-web.service"; mkdir -p "$XDG"
printf '%s\n' "$XDG/systemd/user" > "$W/manager-dir"; echo loaded > "$W/loadstate"
rm -f "$H/.config/systemd/user/pi-web.service" "$PA/pi-web-port"
X0="$(free_port)"; : > "$CALLS"
env -i HOME="$H" USER=nobody PATH="$BASE_PATH" PI_AGENT_HOME="$PA" XDG_CONFIG_HOME="$XDG" PI_WEB_PORT="$X0" \
  /bin/bash -c 'source "$1/install.sh"; OS=linux; stage_service' _ "$HERE" > "$W/xdg-service.log" 2>&1; rc=$?
WHY="rc=$rc $(tail -3 "$W/xdg-service.log") units: $(ls "$XDG/systemd/user" "$H/.config/systemd/user" 2>&1 | tr '\n' ' ')"
check "with XDG_CONFIG_HOME set, the service stage writes pi-web.service into \$XDG_CONFIG_HOME/systemd/user (not ~/.config)" bash -c '[ "$1" = 0 ] && grep -qx "Environment=PI_WEB_PORT=$2" "$3" && [ ! -e "$4" ]' _ "$rc" "$X0" "$XUNIT" "$H/.config/systemd/user/pi-web.service"
touch "$W/emulate"; pa start > /dev/null 2>&1
X1="$(free_port)"
out="$(EXTRA_ENV="XDG_CONFIG_HOME=$XDG PI_AGENT_PORT_WAIT_S=30" pa port "$X1" --restart 2>&1)"; rc=$?
WHY="rc=$rc unit=$(sed -n 's/^Environment=PI_WEB_PORT=//p' "$XUNIT") $out"
check "pi-agent port $X1 --restart with XDG_CONFIG_HOME set: that unit changed, Pi Web restarted on $X1 (exit 0)" bash -c '[ "$1" = 0 ] && grep -qx "Environment=PI_WEB_PORT=$2" "$3" && (exec 3<>"/dev/tcp/127.0.0.1/$2") 2>/dev/null' _ "$rc" "$X1" "$XUNIT"
X2="$(free_port)"
out="$(EXTRA_ENV="PI_AGENT_PORT_WAIT_S=30" pa port "$X2" --restart 2>&1)"; rc=$?
WHY="rc=$rc unit=$(sed -n 's/^Environment=PI_WEB_PORT=//p' "$XUNIT") $out"
check "...and from a shell without XDG_CONFIG_HOME (the manager has it): the unit systemd loaded changes, Pi Web on $X2" bash -c '[ "$1" = 0 ] && grep -qx "Environment=PI_WEB_PORT=$2" "$3" && (exec 3<>"/dev/tcp/127.0.0.1/$2") 2>/dev/null' _ "$rc" "$X2" "$XUNIT"
WHY="$(ls -a "$XDG/systemd/user")"; check "...no temporary file left next to the unit" bash -c '! ls -a "$1" | grep -q "\.tmp\."' _ "$XDG/systemd/user"
# systemd knows pi-web.service but its file is gone: the port is not silently half-changed.
mv "$XUNIT" "$W/unit.away"; X3="$(free_port)"
out="$(EXTRA_ENV="XDG_CONFIG_HOME=$XDG PI_AGENT_PORT_WAIT_S=2" pa port "$X3" --restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "systemd has pi-web.service but no file of it is found: exit 1 and it says the unit was not changed" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "its file is not at"' _ "$rc" "$out"
# ...and without --restart (nothing restarts, so wait_for_port does not decide): still exit 1, not a silent 0.
X4="$(free_port)"
out="$(EXTRA_ENV="XDG_CONFIG_HOME=$XDG" pa port "$X4" < /dev/null 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "...the same without --restart: exit 1 (the saved port would not reach Pi Web)" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "its file is not at" && printf "%s" "$2" | grep -q "not restarted"' _ "$rc" "$out"
mv "$W/unit.away" "$XUNIT"
pa stop > /dev/null 2>&1
rm -f "$W/emulate" "$W/manager-dir" "$W/loadstate"

echo "== B. the service stage keeps the port"
run_service() {   # run_service LABEL [VAR=VALUE...] -> exit status of the service stage
  local label="$1"; shift
  : > "$CALLS"
  env -i HOME="$H" USER=nobody PATH="$BASE_PATH" PI_AGENT_HOME="$PA" "$@" \
    /bin/bash -c 'source "$1/install.sh"; OS=linux; stage_service' _ "$HERE" > "$W/$label.log" 2>&1
}
rm -f "$PA/pi-web-port"; rm -f "$H/.config/systemd/user/pi-web.service"
P5="$(free_port)"
run_service fresh PI_WEB_PORT="$P5"; rc=$?
WHY="rc=$rc saved=$(saved) unit=$(unit_port) $(tail -3 "$W/fresh.log")"; check "PI_WEB_PORT=$P5 ./install.sh: saved and in the unit" test "$rc" = 0 -a "$(saved)" = "$P5" -a "$(unit_port)" = "$P5"
WHY="$(grep -c RestartPreventExitStatus "$H/.config/systemd/user/pi-web.service")"; check "the unit does not restart a start refused for a busy port (RestartPreventExitStatus=75)" grep -qx 'RestartPreventExitStatus=75' "$H/.config/systemd/user/pi-web.service"
run_service upgrade; rc=$?
WHY="rc=$rc saved=$(saved) unit=$(unit_port) $(tail -3 "$W/upgrade.log")"; check "upgrade keeps the port: a second run without PI_WEB_PORT writes the unit with $P5 again" test "$rc" = 0 -a "$(saved)" = "$P5" -a "$(unit_port)" = "$P5"
P6="$(free_port)"
pa port "$P6" --no-restart > /dev/null 2>&1
run_service after-port; rc=$?
WHY="rc=$rc saved=$(saved) unit=$(unit_port)"; check "upgrade keeps the port that pi-agent port chose ($P6)" test "$rc" = 0 -a "$(saved)" = "$P6" -a "$(unit_port)" = "$P6"
# The terminal inside Pi Web still carries the PI_WEB_PORT Pi Web was started with ($P5, from before `pi-agent port $P6`):
# an installer run from there must not put the old port back.
run_service inside-old-port PI_WEB_PORT="$P5" PI_CODING_AGENT_DIR="$PA/data"; rc=$?
WHY="rc=$rc saved=$(saved) unit=$(unit_port) $(grep -e WARN -e PI_WEB_PORT "$W/inside-old-port.log" | head -2)"; check "inside Pi Agent, an inherited PI_WEB_PORT=$P5 does not undo pi-agent port $P6: saved and unit keep $P6" test "$rc" = 0 -a "$(saved)" = "$P6" -a "$(unit_port)" = "$P6"
WHY="$(cat "$W/inside-old-port.log")"; check "...and a WARN says that PI_WEB_PORT was not used and how to change the port" grep -q "WARN.*PI_WEB_PORT=$P5 is not used: this installer runs inside Pi Agent.*pi-agent port" "$W/inside-old-port.log"
P7="$(free_port)"; printf '%s\n' "$P7" > "$PA/pi-web-port"
run_service same-as-unit PI_WEB_PORT="$P6"; rc=$?
WHY="rc=$rc saved=$(saved) unit=$(unit_port)"; check "a PI_WEB_PORT equal to the unit's old port ($P6) does not replace the saved port ($P7), and the log says so" bash -c '[ "$1" = 0 ] && [ "$2" = "$4" ] && [ "$3" = "$4" ] && grep -q "PI_WEB_PORT=$5 is the port already in this install.s service file" "$6"' _ "$rc" "$(saved)" "$(unit_port)" "$P7" "$P6" "$W/same-as-unit.log"
P8="$(free_port)"
run_service explicit PI_WEB_PORT="$P8"; rc=$?
WHY="rc=$rc saved=$(saved) unit=$(unit_port)"; check "outside Pi Agent, a PI_WEB_PORT that differs from the unit's ($P8) is still taken and saved" test "$rc" = 0 -a "$(saved)" = "$P8" -a "$(unit_port)" = "$P8"
run_service back-to-p6 PI_WEB_PORT="$P6" > /dev/null 2>&1
WHY="saved=$(saved) unit=$(unit_port)"; check "...(and back to $P6 the same way)" test "$(saved)" = "$P6" -a "$(unit_port)" = "$P6"
# An install from before 0.2.26: the port only in its unit.
rm -f "$PA/pi-web-port"; write_unit "$PA" 30222
run_service legacy; rc=$?
WHY="rc=$rc saved=$(saved) unit=$(unit_port)"; check "an install from before 0.2.26 keeps the port of its unit (30222), now saved" test "$rc" = 0 -a "$(saved)" = 30222 -a "$(unit_port)" = 30222
rm -f "$PA/pi-web-port"; write_unit "$W/other-install" 30333
run_service other-unit; rc=$?
WHY="rc=$rc saved=$(saved)"; check "...but not the port of another install's unit (30141 then)" test "$rc" = 0 -a "$(saved)" = 30141
before="$(saved)"
run_service badport PI_WEB_PORT=6000; rc=$?
WHY="rc=$rc saved=$(saved) $(tail -2 "$W/badport.log")"; check "a bad PI_WEB_PORT stops the stage before the port or the unit is written" bash -c '[ "$1" != 0 ] && [ "$2" = "$3" ] && grep -q "browsers refuse" "$4"' _ "$rc" "$(saved)" "$before" "$W/badport.log"
out="$(env -i HOME="$H" PATH="$BASE_PATH" PI_AGENT_HOME="$PA" PI_WEB_PORT=99999 /bin/bash "$HERE/install.sh" preflight 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "./install.sh with a bad PI_WEB_PORT stops before the first stage" bash -c '[ "$1" != 0 ] && printf "%s" "$2" | grep -q "Nothing was changed" && ! printf "%s" "$2" | grep -q "stage preflight"' _ "$rc" "$out"
run_service busy PI_WEB_PORT="$BUSY"; rc=$?
WHY="rc=$rc $(grep WARN "$W/busy.log" | head -2)"; check "the service stage warns when another program holds the port (and Pi Web does not run yet)" bash -c '[ "$1" = 0 ] && grep -q "WARN.*already used by another program" "$2"' _ "$rc" "$W/busy.log"
run_service back PI_WEB_PORT="$P6" > /dev/null 2>&1

echo "== C. pi-agent remote"
out="$(printf 'secretsecret\n' | pa remote password secretsecret 2>&1)"; rc=$?
WHY="rc=$rc"; check "a password on the command line is refused (exit 2)" test "$rc" = 2 -a ! -e "$PA/remote-access-password"
out="$(pa remote on --no-restart < /dev/null 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "remote on without a password is refused and stays off" bash -c '[ "$1" = 1 ] && [ ! -e "$2" ] && printf "%s" "$3" | grep -q "no password is set"' _ "$rc" "$PA/remote-access" "$out"
out="$(printf 'short\n' | pa remote password --stdin 2>&1)"; rc=$?
WHY="rc=$rc"; check "a password under 8 characters is refused" test "$rc" != 0 -a ! -e "$PA/remote-access-password"
PW='throwaway-Pw "q" \ 1'
out="$(printf '%s\n' "$PW" | pa remote password --stdin 2>&1)"; rc=$?
mode="$(stat -c %a "$PA/remote-access-password" 2>/dev/null || stat -f %Lp "$PA/remote-access-password")"
WHY="rc=$rc mode=$mode"; check "the password is saved from stdin in a 0600 file, without the line end" bash -c '[ "$1" = 0 ] && [ "$2" = 600 ] && [ "$(cat "$3")" = "$4" ] && [ "$(wc -c < "$3" | tr -d " ")" = "${#4}" ]' _ "$rc" "$mode" "$PA/remote-access-password" "$PW"
WHY="$out"; check "...and the password is not printed" bash -c '! printf "%s" "$1" | grep -qF "throwaway-Pw"' _ "$out"
printf '0.10.0' > "$W/v"; sed -i.bak 's/"version": "0.25.0"/"version": "0.10.0"/' "$TREE/package.json"
out="$(pa remote on --no-restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "remote on is refused on Pi Web 0.10.0 (needs 0.25.0) and stays off" bash -c '[ "$1" = 1 ] && [ ! -e "$2" ] && printf "%s" "$3" | grep -q "needs Pi Web 0.25.0"' _ "$rc" "$PA/remote-access" "$out"
mv "$TREE/package.json.bak" "$TREE/package.json"
chmod 555 "$TREE/.next/server"
out="$(pa remote on --no-restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "remote on is refused when .next/server cannot be written (upstream's canWrite, both levels)" bash -c '[ "$1" = 1 ] && [ ! -e "$2" ] && printf "%s" "$3" | grep -q "cannot rewrite .*/.next/server"' _ "$rc" "$PA/remote-access" "$out"
chmod 755 "$TREE/.next/server"; chmod 555 "$TREE/.next"
out="$(pa remote on --no-restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "...and when .next cannot be written" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "cannot rewrite .*/.next,"' _ "$rc" "$out"
chmod 755 "$TREE/.next"
out="$(env -i PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; pa_set_remote_blockers "$2" wsl' _ "$PA/bin/pi-agent-settings.sh" "$TREE")"
WHY="$out"; check "on WSL2 remote access is refused with a clear reason (first version: localhost only)" bash -c 'printf "%s" "$1" | grep -q "WSL2: the first version of remote access in Pi Agent is localhost only"' _ "$out"
out="$(env -i PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; pa_set_remote_blockers "$2" linux' _ "$PA/bin/pi-agent-settings.sh" "$TREE")"
WHY="$out"; check "...and nothing blocks it on Linux with Pi Web 0.25.0, a writable tree and a password" test -z "$out"
: > "$CALLS"
out="$(pa remote on --no-restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "remote on: saved, with the warning about the network and plain HTTP, no restart" bash -c '[ "$1" = 0 ] && [ "$(cat "$2")" = on ] && printf "%s" "$3" | grep -q "plain HTTP" && ! grep -q -e " stop" -e " start" "$4"' _ "$rc" "$PA/remote-access" "$out" "$CALLS"
out="$(pa remote status 2>&1)"
WHY="$out"; check "remote status says ON and that the password is set (mode 600), not the password" bash -c 'printf "%s" "$1" | grep -q "ON in the settings" && printf "%s" "$1" | grep -q "mode 600" && ! printf "%s" "$1" | grep -qF throwaway' _ "$out"
# remote status only reads: no probe file is created (and removed) in .next or .next/server, so their mtimes stay.
mt() { stat -c %y "$@" 2>/dev/null || stat -f %Fm "$@"; }
sleep 0.05; m_before="$(mt "$TREE/.next" "$TREE/.next/server" | tr '\n' ' ')"; snap_before="$(cd "$PA" && find . | LC_ALL=C sort | tr '\n' ' ')"
pa remote status > /dev/null 2>&1
m_after="$(mt "$TREE/.next" "$TREE/.next/server" | tr '\n' ' ')"; snap_after="$(cd "$PA" && find . | LC_ALL=C sort | tr '\n' ' ')"
WHY="before=$m_before after=$m_after"; check "remote status writes nothing: .next and .next/server keep their mtimes (no probe file), the install tree its entries" test "$m_before" = "$m_after" -a "$snap_before" = "$snap_after"
env -i PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; pa_set_can_write "$2/.next/server" preview-props.json' _ "$PA/bin/pi-agent-settings.sh" "$TREE"
m_probe="$(mt "$TREE/.next" "$TREE/.next/server" | tr '\n' ' ')"
WHY="after=$m_after probe=$m_probe"; check "...(the probing check of remote on and the start does change them: the comparison would see a probe)" test "$m_after" != "$m_probe"
chmod 555 "$TREE/.next/server"
out="$(pa remote status 2>&1)"
WHY="$out"; check "...and remote status still names an unwritable .next/server, from its permissions" bash -c 'printf "%s" "$1" | grep -q "not possible here: Pi Web cannot rewrite .*/.next/server"' _ "$out"
chmod 755 "$TREE/.next/server"
vge() { env -i PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; pa_set_version_ge "$2" "$3"' _ "$PA/bin/pi-agent-settings.sh" "$1" "$2"; }
vrc() { vge "$1" "$2"; echo $?; }
got="$(vrc 0.25.0-rc.1 0.25.0)$(vrc 0.25.0 0.25.0)$(vrc 0.25.1-rc.1 0.25.0)$(vrc 0.25.0+build.1 0.25.0)$(vrc 0.24.9 0.25.0)"
WHY="exit codes $got (want 10001)"; check "version compare: 0.25.0-rc.1 < 0.25.0 (a pre-release comes before its release); 0.25.0 and 0.25.1-rc.1 >= 0.25.0; build metadata ignored; 0.24.9 < 0.25.0" test "$got" = 10001
WHY="$(grep -rlF 'throwaway-Pw' "$H" "$PA" 2>/dev/null | tr '\n' ' ')"; check "the password is in no file but remote-access-password (not the unit, not an env file)" test "$(grep -rlF 'throwaway-Pw' "$H" "$PA" 2>/dev/null)" = "$PA/remote-access-password"
P_BUSY_REMOTE="$BUSY"
out="$(pa port "$P_BUSY_REMOTE" --no-restart 2>&1)"; rc=$?
WHY="rc=$rc"; check "with remote on, a port held on 127.0.0.1 is refused too (Pi Web would bind every interface)" test "$rc" = 1

echo "== D. pi-web-start.sh with these settings"
start() {   # start [VAR=VALUE...] -> exit status; what the stand-in Pi Web saw is in $W/piweb.env, the log in $W/start.log
  rm -f "$W/piweb.env"
  env -i HOME="$W/realhome" PATH="$BASE_PATH" PI_AGENT_HOME="$PA" PI_PASEO_SKIP_STARTUP=1 "$@" /bin/bash "$PA/bin/pi-web-start.sh" > "$W/start.log" 2>&1
}
seen() { sed -n "s/^$1=//p" "$W/piweb.env" 2>/dev/null; }
pw_sha="$(printf '%s' "$PW" | sha256sum | cut -c1-16)"
start; rc=$?
WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) $(tail -3 "$W/start.log")"; check "remote on: Pi Web gets 0.0.0.0, the saved port and the file's password" bash -c '[ "$1" = 0 ] && [ "$2" = 0.0.0.0 ] && [ "$3" = "$4" ] && [ "$5" = "$6" ]' _ "$rc" "$(seen HOSTNAME)" "$(seen PORT)" "$P6" "$(seen PASSWORD_SHA)" "$pw_sha"
WHY="$(cat "$W/start.log")"; check "...the log says so and never shows the password" bash -c 'grep -q "access from other devices is on" "$1" && ! grep -qF throwaway "$1"' _ "$W/start.log"
start PI_WEB_PASSWORD=from-outside; check "...the file's password wins over one from the environment" test "$(seen PASSWORD_SHA)" = "$pw_sha"
# 0.2.30: PI_WEB_LOOPBACK_HOSTS_ONLY (the combined adapter: only localhost, 127.0.0.1 and [::1] as the Host) is for access off
# only; with access on the password guards every name, as before, and a value from the environment is dropped.
WHY="$(cat "$W/piweb.env" 2>/dev/null)"; check "remote on: PI_WEB_LOOPBACK_HOSTS_ONLY is not set (0.2.30)" test "$(seen LOOPBACK)" = unset
start PI_WEB_LOOPBACK_HOSTS_ONLY=1
WHY="$(cat "$W/piweb.env" 2>/dev/null)"; check "...and one from the environment is dropped with access on" test "$(seen LOOPBACK)" = unset
# Another program holds the port on a network address only (a real Mac, 2026-12-28: `tailscale serve` on the tailnet
# address and Pi Web's port 30141): every interface is taken, 127.0.0.1 is free. Pi Web starts on loopback with a WARN;
# before, it refused (exit 75) every minute and was gone for this machine too. 127.0.0.2 stands in for that address.
P_NET="$(free_port)"
if listen_on "$P_NET" 127.0.0.2; then
  start PI_WEB_PORT="$P_NET" PI_AGENT_PORT_WAIT_S=1 PI_WEB_PASSWORD=from-outside; rc=$?
  WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) $(grep -e WARN -e refusing "$W/start.log")"
  check "remote on, the port held on a network address only (tailscale serve): Pi Web starts on 127.0.0.1, a WARN" bash -c '[ "$1" = 0 ] && [ "$2" = 127.0.0.1 ] && [ "$3" = "$4" ] && grep -q "WARN: access from other devices is on in the settings but not possible here: another program holds port $4 on a network address" "$5" && ! grep -q "refusing to start" "$5"' _ "$rc" "$(seen HOSTNAME)" "$(seen PORT)" "$P_NET" "$W/start.log"
  # 0.2.29: tailscale serve forwards the tailnet to 127.0.0.1:PORT, so this fallback keeps the file's password (0.2.28
  # dropped it, and the tailnet got Pi Web without one while access was on with a password).
  WHY="$(cat "$W/piweb.env" 2>/dev/null) $(grep WARN "$W/start.log")"
  check "...and keeps the file's password on 127.0.0.1 (0.2.29), with a WARN that says so and names tailscale serve" bash -c '[ "$1" = set ] && [ "$2" = "$3" ] && grep -q "WARN: listening on 127.0.0.1 only, and still behind the password of pi-agent remote: tailscale serve forwards the tailnet to 127.0.0.1:$4" "$5" && ! grep -qF throwaway "$5"' _ "$(seen PASSWORD)" "$(seen PASSWORD_SHA)" "$pw_sha" "$P_NET" "$W/start.log"
elif [ "$(uname -s)" = Linux ]; then no "a listener on 127.0.0.2 (the stand-in of a tailnet address)" "$(cat "$W/listen.$P_NET" 2>/dev/null)"
else skip "remote on with the port held on a network address only: no 127.0.0.2 here (tests/macos-tray-live.sh covers macOS)"; fi
# The tailnet name (0.2.29): tailscale serve forwards with this machine's MagicDNS name as the Host, which Pi Web refuses
# (403 "Untrusted request") unless it is in PI_WEB_ALLOWED_HOSTS. With access on, the start adds it.
ts_json "MyMac.tailb7a69b.ts.net."
start PATH="$TSD:$BASE_PATH"; rc=$?
WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) $(grep -i tailnet "$W/start.log")"; check "remote on, tailscale gives Self.DNSName: PI_WEB_ALLOWED_HOSTS is that name, lower case, no trailing dot (not a peer's); the log names it" \
  bash -c '[ "$1" = 0 ] && [ "$2" = mymac.tailb7a69b.ts.net ] && [ "$3" = 0.0.0.0 ] && grep -q "tailnet name is allowed as a Host (PI_WEB_ALLOWED_HOSTS): mymac.tailb7a69b.ts.net" "$4"' _ "$rc" "$(seen ALLOWED)" "$(seen HOSTNAME)" "$W/start.log"
start PATH="$TSD:$BASE_PATH" PI_WEB_ALLOWED_HOSTS="pi.example.org"
WHY="$(cat "$W/piweb.env" 2>/dev/null)"; check "...appended to a PI_WEB_ALLOWED_HOSTS from the environment" test "$(seen ALLOWED)" = "pi.example.org,mymac.tailb7a69b.ts.net"
start PATH="$TSD:$BASE_PATH" PI_WEB_ALLOWED_HOSTS="a.example, MyMac.tailb7a69b.ts.net"
WHY="$(cat "$W/piweb.env" 2>/dev/null)"; check "...and not added twice when the environment already names it" test "$(seen ALLOWED)" = "a.example, MyMac.tailb7a69b.ts.net"
start
WHY="$(cat "$W/piweb.env" 2>/dev/null)"; check "remote on, no tailscale: PI_WEB_ALLOWED_HOSTS is not set" test "$(seen ALLOWED)" = unset
ts_json 'evil.ts.net;touch /tmp/x'; start PATH="$TSD:$BASE_PATH"
WHY="$(cat "$W/piweb.env" 2>/dev/null)"; check "remote on, a DNSName that is not a plain DNS name: nothing added" test "$(seen ALLOWED)" = unset
printf 'not json' > "$W/ts.json"; echo 1 > "$W/ts.rc"; start PATH="$TSD:$BASE_PATH"; rc=$?
WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null)"; check "remote on, tailscale fails (not logged in, no JSON): nothing added, the start goes on" bash -c '[ "$1" = 0 ] && [ "$2" = unset ] && [ "$3" = 0.0.0.0 ]' _ "$rc" "$(seen ALLOWED)" "$(seen HOSTNAME)"
echo 0 > "$W/ts.rc"; ts_json "MyMac.tailb7a69b.ts.net."; echo 30 > "$W/ts.sleep"
began=$SECONDS; start PATH="$TSD:$BASE_PATH"; rc=$?; took=$((SECONDS - began)); echo 0 > "$W/ts.sleep"
WHY="rc=$rc took=${took}s $(cat "$W/piweb.env" 2>/dev/null)"; check "remote on, tailscale does not answer: given up after about 5 s, nothing added, the start goes on" \
  bash -c '[ "$1" = 0 ] && [ "$2" -lt 15 ] && [ "$3" = unset ] && [ "$4" = 0.0.0.0 ]' _ "$rc" "$took" "$(seen ALLOWED)" "$(seen HOSTNAME)"
P_TS="$(free_port)"
if listen_on "$P_TS" 127.0.0.2; then
  start PATH="$TSD:$BASE_PATH" PI_WEB_PORT="$P_TS" PI_AGENT_PORT_WAIT_S=1; rc=$?
  WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) $(grep WARN "$W/start.log")"
  check "remote on, the port held on a network address (tailscale serve) and a tailnet name: 127.0.0.1 with the password and the name; the WARN says its devices sign in with the password" \
    bash -c '[ "$1" = 0 ] && [ "$2" = 127.0.0.1 ] && [ "$3" = set ] && [ "$4" = mymac.tailb7a69b.ts.net ] && grep -q "its devices that open this machine.s tailnet name sign in with that password" "$5"' _ "$rc" "$(seen HOSTNAME)" "$(seen PASSWORD)" "$(seen ALLOWED)" "$W/start.log"
  start PI_WEB_PORT="$P_TS" PI_AGENT_PORT_WAIT_S=1; rc=$?
  WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) $(grep WARN "$W/start.log")"
  check "...and with no tailscale name: the WARN says a ts.net name gets 403 \"Untrusted request\" (no promise of a login)" \
    bash -c '[ "$1" = 0 ] && [ "$2" = unset ] && grep -q "no tailscale name of this machine was found, so Pi Web refuses what it forwards under a ts.net name with 403" "$3" && ! grep -q "its devices that open" "$3"' _ "$rc" "$(seen ALLOWED)" "$W/start.log"
elif [ "$(uname -s)" = Linux ]; then no "a listener on 127.0.0.2 (the stand-in of a tailnet address)" "$(cat "$W/listen.$P_TS" 2>/dev/null)"
else skip "the tailnet name with the port held on a network address: no 127.0.0.2 here"; fi
chmod 644 "$PA/remote-access-password"
start; rc=$?
WHY="$(cat "$W/piweb.env") $(grep WARN "$W/start.log")"; check "a password file others can read: loopback only, no password, and a WARN" bash -c '[ "$1" = 127.0.0.1 ] && [ "$2" = unset ] && grep -q "WARN: access from other devices is on in the settings but not possible here: .*can be read by others" "$3"' _ "$(seen HOSTNAME)" "$(seen PASSWORD)" "$W/start.log"
WHY="$(cat "$W/piweb.env")"; check "...and Pi Web accepts only loopback Hosts there (PI_WEB_LOOPBACK_HOSTS_ONLY=1, 0.2.30)" test "$(seen LOOPBACK)" = 1
start PI_WEB_ALLOWED_HOSTS="pi.example.org"
WHY="$(cat "$W/piweb.env") $(grep ALLOWED "$W/start.log")"; check "...and a PI_WEB_ALLOWED_HOSTS from the environment is dropped there too (no password: no names), the log says why (0.2.29)" bash -c '[ "$1" = unset ] && [ "$2" = unset ] && grep -q "PI_WEB_ALLOWED_HOSTS=pi.example.org from the environment is not used" "$3"' _ "$(seen ALLOWED)" "$(seen PASSWORD)" "$W/start.log"
chmod 600 "$PA/remote-access-password"
sed -i.bak 's/"version": "0.25.0"/"version": "0.24.9"/' "$TREE/package.json"
start
WHY="$(cat "$W/piweb.env")"; check "Pi Web older than 0.25.0 at the start: loopback only" test "$(seen HOSTNAME)" = 127.0.0.1 -a "$(seen PASSWORD)" = unset
mv "$TREE/package.json.bak" "$TREE/package.json"
chmod 555 "$TREE/.next/server"
start
# (The kit's preview-secrets helper may then refuse the whole start, as it must; either way no password and no 0.0.0.0.)
WHY="$(cat "$W/piweb.env" 2>/dev/null) $(grep -e WARN -e refusing "$W/start.log")"; check ".next/server not writable at the start: the remote setting is refused with the reason, never 0.0.0.0" bash -c 'grep -q "not possible here: Pi Web cannot rewrite .*/.next/server" "$1" && { [ ! -e "$2" ] || { grep -qx HOSTNAME=127.0.0.1 "$2" && grep -qx PASSWORD=unset "$2"; }; }' _ "$W/start.log" "$W/piweb.env"
chmod 755 "$TREE/.next/server"
pa remote off --no-restart > /dev/null 2>&1
start; rc=$?
WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null)"; check "remote off: 127.0.0.1, no password, the saved port" bash -c '[ "$1" = 0 ] && [ "$2" = 127.0.0.1 ] && [ "$3" = unset ] && [ "$4" = "$5" ]' _ "$rc" "$(seen HOSTNAME)" "$(seen PASSWORD)" "$(seen PORT)" "$P6"
WHY="$(cat "$W/piweb.env" 2>/dev/null)"; check "remote off: Pi Web accepts only loopback Hosts (PI_WEB_LOOPBACK_HOSTS_ONLY=1; an IP address in the URL gets 403, 0.2.30)" test "$(seen LOOPBACK)" = 1
: > "$W/ts.calls"; start PATH="$TSD:$BASE_PATH"; rc=$?
WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) calls: $(cat "$W/ts.calls")"; check "remote off with tailscale present: no tailnet name is added (requests under it stay refused, 403), tailscale is not even asked" \
  bash -c '[ "$1" = 0 ] && [ "$2" = unset ] && [ "$3" = 127.0.0.1 ] && [ ! -s "$4" ]' _ "$rc" "$(seen ALLOWED)" "$(seen HOSTNAME)" "$W/ts.calls"
# 0.2.29 (review note N2): a PI_WEB_ALLOWED_HOSTS from the service environment would let a ts.net or custom name in
# WITHOUT a password while access is off; it is dropped as PI_WEB_HOSTNAME is (and kept, appended to, with access on).
start PI_WEB_ALLOWED_HOSTS="pi.example.org,MyMac.tailb7a69b.ts.net"; rc=$?
WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) $(grep ALLOWED "$W/start.log")"; check "remote off: a PI_WEB_ALLOWED_HOSTS from the environment is dropped (Pi Web gets none), and the log says why" \
  bash -c '[ "$1" = 0 ] && [ "$2" = unset ] && [ "$3" = 127.0.0.1 ] && grep -q "PI_WEB_ALLOWED_HOSTS=pi.example.org,MyMac.tailb7a69b.ts.net from the environment is not used: with access from other devices off there is no password" "$4"' _ "$rc" "$(seen ALLOWED)" "$(seen HOSTNAME)" "$W/start.log"
: > "$W/ts.calls"; start PATH="$TSD:$BASE_PATH" PI_WEB_ALLOWED_HOSTS="pi.example.org"
WHY="$(cat "$W/piweb.env" 2>/dev/null) calls: $(cat "$W/ts.calls")"; check "...also with tailscale present (still not asked)" bash -c '[ "$1" = unset ] && [ ! -s "$2" ]' _ "$(seen ALLOWED)" "$W/ts.calls"
start
WHY="$(cat "$W/start.log")"; check "...and with no PI_WEB_ALLOWED_HOSTS in the environment the start says nothing about it" bash -c '! grep -q "PI_WEB_ALLOWED_HOSTS" "$1"' _ "$W/start.log"
# 0.2.29 (review note N1): with access off, another program on a network address of this machine at Pi Web's port
# (tailscale serve) handed Pi Web out WITHOUT a password to a device that named that IP address (Pi Web trusts IP
# literals). 0.2.30: Pi Web accepts only loopback Hosts then (PI_WEB_LOOPBACK_HOSTS_ONLY, the combined adapter), so that
# device gets 403; the start still warns (a plain TCP forward can carry a request that names localhost) and says how to
# turn that serve off.
WHY="$(cat "$W/start.log")"; check "remote off, nothing else on the port: no WARN about another program" bash -c '! grep -q "WARN: another program listens" "$1"' _ "$W/start.log"
P_OFF="$(free_port)"
if listen_on "$P_OFF" 127.0.0.2; then
  start PI_WEB_PORT="$P_OFF"; rc=$?
  WHY="rc=$rc $(cat "$W/piweb.env" 2>/dev/null) $(grep WARN "$W/start.log")"
  check "remote off, the port held on a network address (tailscale serve): Pi Web starts on 127.0.0.1 without a password, loopback Hosts only, and a WARN says http://IP:PORT gets 403, what a plain TCP forward can still do, and to run tailscale serve reset" \
    bash -c '[ "$1" = 0 ] && [ "$2" = 127.0.0.1 ] && [ "$3" = unset ] && [ "$6" = 1 ] && grep -q "WARN: another program listens on 127.0.0.2:$4 (for example tailscale serve). If it forwards to 127.0.0.1:$4, Pi Web refuses what it forwards with 403 .Untrusted request.: access from other devices is off, so Pi Web accepts only this machine.s own names (localhost, 127.0.0.1, \[::1\]), and a device that opens http://127.0.0.2:$4 gets that 403" "$5" && grep -q "A plain TCP forward (tailscale serve --tcp=$4; ssh -L or socat to 127.0.0.1:$4 too) can still carry a request that names localhost into Pi Web WITHOUT a password: do not keep one to this port while access is off" "$5" && grep -q "turn that serve off: tailscale serve reset" "$5" && grep -q -- "--http=$4 / --https=$4 / --tcp=$4" "$5"' _ "$rc" "$(seen HOSTNAME)" "$(seen PASSWORD)" "$P_OFF" "$W/start.log" "$(seen LOOPBACK)"
elif [ "$(uname -s)" = Linux ]; then no "a listener on 127.0.0.2 (the stand-in of a tailnet address)" "$(cat "$W/listen.$P_OFF" 2>/dev/null)"
else skip "remote off with the port held on a network address: no 127.0.0.2 here"; fi
start PI_WEB_HOSTNAME=0.0.0.0
WHY="$(cat "$W/piweb.env") $(grep HOSTNAME "$W/start.log")"; check "remote off: a PI_WEB_HOSTNAME=0.0.0.0 from outside is replaced by 127.0.0.1, and the log says why" bash -c '[ "$1" = 127.0.0.1 ] && grep -q "is not used: other devices are let in only with pi-agent remote on" "$2"' _ "$(seen HOSTNAME)" "$W/start.log"
start PI_WEB_PASSWORD=local-only-pw
WHY="$(cat "$W/piweb.env")"; check "remote off: a PI_WEB_PASSWORD given explicitly still reaches Pi Web (a login on this machine)" test "$(seen PASSWORD)" = set -a "$(seen HOSTNAME)" = 127.0.0.1
start PI_WEB_PORT=31888
check "an explicit PI_WEB_PORT wins for that start" test "$(seen PORT)" = 31888
printf 'nonsense\n' > "$PA/pi-web-port"
start PI_AGENT_PORT_WAIT_S=0
# (30141 itself may be taken on the machine that runs this test: then the start stops at the port check, on 30141.)
WHY="$(cat "$W/piweb.env" 2>/dev/null) $(grep -e pi-web-port -e refusing "$W/start.log")"; check "a pi-web-port without a usable port: 30141 and a WARN" bash -c 'grep -q "WARN: .*pi-web-port holds no port" "$2" && { [ "$1" = 30141 ] || grep -q "port 30141 is already used" "$2"; }' _ "$(seen PORT)" "$W/start.log"
printf '%s\n' "$P6" > "$PA/pi-web-port"
before_manifest="$(cat "$TREE/.next/server/preview-props.json")"
# A listener of its own: the one of section A ($BUSY) lives 120 s, and section D has grown past that on a slow machine.
P_HELD="$(free_port)"; listen_on "$P_HELD" || no "listener on $P_HELD" "did not start"
start PI_WEB_PORT="$P_HELD" PI_AGENT_PORT_WAIT_S=1; rc=$?
WHY="rc=$rc $(tail -2 "$W/start.log")"; check "a port another program holds: exit 75 with a plain message, Pi Web not started" bash -c '[ "$1" = 75 ] && grep -q "refusing to start: port .* is already used by another program" "$2" && [ ! -e "$3" ]' _ "$rc" "$W/start.log" "$W/piweb.env"
check "...and the preview-mode secrets of the tree are left as they were (the check comes first)" test "$(cat "$TREE/.next/server/preview-props.json")" = "$before_manifest"

echo "== E. pi-agent update-check"
REL="$W/release.json"
cat > "$REL" <<'EOF'
{"tag_name":"v0.2.99","html_url":"https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/tag/v0.2.99","assets":[
 {"name":"piweb-0.27.0-linux-x64.tar.gz","browser_download_url":"https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.99/piweb-0.27.0-linux-x64.tar.gz"},
 {"name":"piweb-0.27.0-macos-arm64.tar.gz","browser_download_url":"https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.99/piweb-0.27.0-macos-arm64.tar.gz"}]}
EOF
# a curl that notes every URL it is given, and then is the real one
REAL_CURL="$(command -v curl)"
printf '#!/bin/bash\nfor a in "$@"; do case "$a" in *://*) echo "$a" >> %s/curl.urls ;; esac; done\nexec %s "$@"\n' "$W" "$REAL_CURL" > "$FAKE/curl"; chmod 755 "$FAKE/curl"
out="$(EXTRA_ENV="PI_AGENT_UPDATE_URL=file://$REL" pa update-check 2>&1)"; rc=$?
arch_ok=1; [ "$(uname -m)" = x86_64 ] || arch_ok=0
WHY="rc=$rc $out"; check "a newer release: says so, with the release page and the steps" bash -c '[ "$1" = 0 ] && printf "%s" "$2" | grep -q "installed: Pi Agent 0.2.26; newest release: 0.2.99" && printf "%s" "$2" | grep -q "git clone --branch v0.2.99" && printf "%s" "$2" | grep -q "releases/tag/v0.2.99"' _ "$rc" "$out"
if [ "$arch_ok" = 1 ]; then
  WHY="$out"; check "...the prebuilt Pi Web of this platform in the install line" bash -c 'printf "%s" "$1" | grep -q "PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.99/piweb-0.27.0-linux-x64.tar.gz ./install.sh"' _ "$out"
fi
WHY="$(cat "$W/curl.urls" 2>/dev/null)"; check "...and nothing is downloaded: one request, to the release feed" test "$(cat "$W/curl.urls" 2>/dev/null)" = "file://$REL"
out="$(EXTRA_ENV="PI_AGENT_UPDATE_URL=file://$REL" pa update-check --json 2>&1)"
WHY="$out"; check "--json for a menu or a tray" bash -c 'printf "%s" "$1" | "$2" -e "let d=\"\";process.stdin.on(\"data\",c=>d+=c).on(\"end\",()=>{const j=JSON.parse(d);process.exit(j.installed===\"0.2.26\"&&j.latest===\"0.2.99\"&&j.updateAvailable===true?0:1)})"' _ "$out" "$REAL_NODE"
# On a Mac (uname says Darwin): no .pkg is promised from the release page, which carries none.
MACSIM="$W/macsim"; mkdir -p "$MACSIM"
printf '#!/bin/bash\n[ "${1:-}" = -s ] && { echo Darwin; exit 0; }\nexec %s "$@"\n' "$(command -v uname)" > "$MACSIM/uname"; chmod 755 "$MACSIM/uname"
out="$(PATH_OVERRIDE="$MACSIM:$BASE_PATH" EXTRA_ENV="PI_AGENT_UPDATE_URL=file://$REL" pa update-check 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "on a Mac: a signed .pkg is said to come separately from the maintainers, never 'download the .pkg from the release page'; the install.sh steps follow" bash -c '[ "$1" = 0 ] && printf "%s" "$2" | grep -q "provided separately by the maintainers; otherwise rerun install.sh from the new tag" && ! printf "%s" "$2" | grep -qi "download the .pkg" && printf "%s" "$2" | grep -q "git clone --branch v0.2.99"' _ "$rc" "$out"
sed -i 's/v0.2.99/v0.2.26/' "$REL"
out="$(EXTRA_ENV="PI_AGENT_UPDATE_URL=file://$REL" pa update-check 2>&1)"
WHY="$out"; check "the same release: up to date" bash -c 'printf "%s" "$1" | grep -q "up to date"' _ "$out"
out="$(EXTRA_ENV="PI_AGENT_UPDATE_URL=file://$W/missing.json" pa update-check 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "no answer: exit 1 and where to look" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "could not ask GitHub"' _ "$rc" "$out"
rm -f "$FAKE/curl"

echo "== F. pi-agent open"
opened() { cat "$W/opened" 2>/dev/null; }
rm -f "$W/opened"; touch "$W/xdg-open-works"
pa open > /dev/null 2>&1
WHY="$(opened)"; check "xdg-open first" test "$(opened)" = "xdg-open http://127.0.0.1:$P6"
rm -f "$W/xdg-open-works" "$W/opened"; ln -sf "$W/opener-wslview" "$FAKE/wslview"; touch "$W/wslview-works"
pa open > /dev/null 2>&1
WHY="$(opened | tr '\n' '|')"; check "xdg-open fails (WSL without WSLg): wslview" test "$(opened | tr '\n' '|')" = "xdg-open http://127.0.0.1:$P6|wslview http://127.0.0.1:$P6|"
rm -f "$W/wslview-works" "$W/opened"; ln -sf "$W/opener-explorer.exe" "$FAKE/explorer.exe"; ln -sf "$W/opener-cmd.exe" "$FAKE/cmd.exe"
pa open > /dev/null 2>&1
WHY="$(opened | tr '\n' '|')"; check "then explorer.exe, which exits 1 even when it opened the page, and is the last one tried" test "$(opened | tr '\n' '|')" = "xdg-open http://127.0.0.1:$P6|wslview http://127.0.0.1:$P6|explorer.exe http://127.0.0.1:$P6|"
rm -f "$W/opened" "$FAKE/explorer.exe" "$FAKE/wslview"; touch "$W/cmd.exe-works"
pa open > /dev/null 2>&1
WHY="$(opened | tr '\n' '|')"; check "then cmd.exe /c start" test "$(opened | tr '\n' '|')" = "xdg-open http://127.0.0.1:$P6|cmd.exe /c start  http://127.0.0.1:$P6|"
rm -f "$W/opened" "$FAKE/cmd.exe"
out="$(pa open 2>&1)"
WHY="$out"; check "no opener works: the address is printed" test "$out" = "open http://127.0.0.1:$P6"

echo "== G. the applications-menu entry"
DF="$H/.local/share/applications/pi-agent.desktop"
run_service nodesktop > /dev/null 2>&1
WHY="$(grep -i desktop "$W/nodesktop.log" | head -2)"; check "the service stage outside a desktop session writes no entry" test ! -e "$DF"
run_service desktop DISPLAY=:0 XDG_CURRENT_DESKTOP=ubuntu:GNOME; rc=$?
WHY="rc=$rc $(tail -3 "$W/desktop.log")"; check "in a desktop session it writes ~/.local/share/applications/pi-agent.desktop" test "$rc" = 0 -a -f "$DF"
WHY="$(cat "$DF" 2>/dev/null)"; check "...Exec runs this install's pi-agent open, Icon is the kit's icon, and it is marked as this install's" bash -c 'grep -qx "Exec=$2/bin/pi-agent open" "$1" && grep -qx "Icon=$2/share/pi-agent/pi-agent.svg" "$1" && grep -qx "X-Pi-Agent-Home=$2" "$1" && grep -qx "Terminal=false" "$1"' _ "$DF" "$PA"
WHY="$(cat "$DF" 2>/dev/null)"; check "...and it does not start anything at login (no autostart entry, no Hidden/X-GNOME-Autostart keys)" bash -c '[ ! -e "$2/.config/autostart" ] && ! grep -qi autostart "$1"' _ "$DF" "$H"
if command -v desktop-file-validate >/dev/null 2>&1; then
  out="$(desktop-file-validate "$DF" 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "desktop-file-validate accepts it" test "$rc" = 0 -a -z "$out"
elif [ "${DESKTOP_FILE_VALIDATE_REQUIRED:-0}" = 1 ]; then no "desktop-file-validate accepts it" "desktop-file-validate is required here (DESKTOP_FILE_VALIDATE_REQUIRED=1) and not installed"
else skip "desktop-file-validate is not installed here"; fi
rm -f "$DF"
run_service desktop-skip DISPLAY=:0 PI_AGENT_DESKTOP=skip > /dev/null 2>&1
check "PI_AGENT_DESKTOP=skip: no entry even in a desktop session" test ! -e "$DF"
out="$(pa desktop install 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "pi-agent desktop install writes it by hand (an install made over SSH)" test "$rc" = 0 -a -f "$DF"
out="$(pa desktop status 2>&1)"
WHY="$out"; check "pi-agent desktop status sees it" bash -c 'printf "%s" "$1" | grep -q "Pi Agent is there"' _ "$out"
out="$(pa desktop remove 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "pi-agent desktop remove (the step of an uninstall) removes it" test "$rc" = 0 -a ! -e "$DF"
mkdir -p "$(dirname "$DF")"; printf '[Desktop Entry]\nType=Application\nName=Pi Agent\nExec=/elsewhere/pi-agent open\nX-Pi-Agent-Home=/elsewhere\n' > "$DF"
out="$(pa desktop remove 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "another install's entry is left alone by remove" test "$rc" = 1 -a -f "$DF"
out="$(pa desktop install 2>&1)"; rc=$?
WHY="rc=$rc"; check "...and by install" bash -c '[ "$1" = 1 ] && grep -qx "X-Pi-Agent-Home=/elsewhere" "$2"' _ "$rc" "$DF"
rm -f "$DF"
# A home whose path needs quoting in Exec=.
SPA="$W/pa with blank"; mkdir -p "$SPA/bin" "$SPA/share/pi-agent"
cp "$PA/bin/pi-agent" "$PA/bin/pi-agent-settings.sh" "$SPA/bin/"; cp "$PA/share/pi-agent/pi-agent.svg" "$SPA/share/pi-agent/"
env -i HOME="$H" PATH="$BASE_PATH" PI_AGENT_HOME="$SPA" /bin/bash "$SPA/bin/pi-agent" desktop install > /dev/null 2>&1
WHY="$(grep ^Exec= "$DF" 2>/dev/null)"; check "a path with a blank is quoted in Exec=" grep -qxF "Exec=\"$SPA/bin/pi-agent\" open" "$DF"
if command -v desktop-file-validate >/dev/null 2>&1; then
  out="$(desktop-file-validate "$DF" 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "...and desktop-file-validate accepts that too" test "$rc" = 0 -a -z "$out"
fi
rm -f "$DF"
# A % in the path: Exec= has %% (a single % would start a field code such as %u), quoted or not.
for name in 'pa%dir' 'pa 100%u'; do
  PPA="$W/$name"; mkdir -p "$PPA/bin" "$PPA/share/pi-agent"
  cp "$PA/bin/pi-agent" "$PA/bin/pi-agent-settings.sh" "$PPA/bin/"; cp "$PA/share/pi-agent/pi-agent.svg" "$PPA/share/pi-agent/"
  env -i HOME="$H" PATH="$BASE_PATH" PI_AGENT_HOME="$PPA" /bin/bash "$PPA/bin/pi-agent" desktop install > /dev/null 2>&1
  esc="$(printf '%s' "$PPA/bin/pi-agent" | sed 's/%/%%/g')"
  case "$name" in *' '*) want="Exec=\"$esc\" open" ;; *) want="Exec=$esc open" ;; esac
  WHY="$(grep ^Exec= "$DF" 2>/dev/null) (want $want)"; check "a % in the path ('$name') is written %% in Exec=" grep -qxF "$want" "$DF"
  if command -v desktop-file-validate >/dev/null 2>&1; then
    out="$(desktop-file-validate "$DF" 2>&1)"; rc=$?
    WHY="rc=$rc $out"; check "...and desktop-file-validate accepts it" test "$rc" = 0 -a -z "$out"
  fi
  rm -f "$DF"
done

echo "== H. pi-agent autostart"
: > "$CALLS"; echo yes > "$W/linger"
out="$(pa autostart on 2>&1)"; rc=$?
WHY="rc=$rc $(tr '\n' '|' < "$CALLS") $out"; check "autostart on: systemctl --user enable pi-web.service, and the linger state (yes: at boot)" bash -c '[ "$1" = 0 ] && grep -q -- "--user enable pi-web.service" "$2" && printf "%s" "$3" | grep -q "linger: yes"' _ "$rc" "$CALLS" "$out"
out="$(pa autostart status 2>&1)"
WHY="$out"; check "autostart status: on" bash -c 'printf "%s" "$1" | grep -q "autostart: on"' _ "$out"
: > "$CALLS"; echo no > "$W/linger"
out="$(pa autostart off 2>&1)"; rc=$?
WHY="rc=$rc $(tr '\n' '|' < "$CALLS") $out"; check "autostart off: disable (no stop: Pi Web keeps running), and linger no explained" bash -c '[ "$1" = 0 ] && grep -q -- "--user disable pi-web.service" "$2" && ! grep -q -- " stop" "$2" && printf "%s" "$3" | grep -q "linger: no"' _ "$rc" "$CALLS" "$out"
out="$(pa autostart status 2>&1)"
WHY="$out"; check "autostart status: off" bash -c 'printf "%s" "$1" | grep -q "autostart: off"' _ "$out"
# A reinstall or an upgrade keeps that choice: the unit is there and disabled, so the service stage starts Pi Web without
# enabling it. (pi-web-runs absent: Pi Web does not run.)
rm -f "$W/pi-web-runs"
run_service reinstall-autostart-off; rc=$?
WHY="rc=$rc $(tr '\n' '|' < "$CALLS")"; check "reinstall with autostart off: pi-web.service is started, never enabled" bash -c '[ "$1" = 0 ] && grep -q -- "--user start pi-web.service" "$2" && ! grep -q -e "enable --now pi-web.service" -e "enable pi-web.service" "$2"' _ "$rc" "$CALLS"
WHY="$(cat "$W/enabled" 2>/dev/null) $(grep -i autostart "$W/reinstall-autostart-off.log")"; check "...autostart is still off, and the log says it stays off and how to turn it on" bash -c '[ "$(cat "$1")" = disabled ] && grep -q "autostart stays off.*pi-agent autostart on" "$2"' _ "$W/enabled" "$W/reinstall-autostart-off.log"
out="$(pa autostart status 2>&1)"
WHY="$out"; check "...and pi-agent autostart status still says off" bash -c 'printf "%s" "$1" | grep -q "autostart: off"' _ "$out"
pa autostart on > /dev/null 2>&1
run_service reinstall-autostart-on; rc=$?
WHY="rc=$rc $(tr '\n' '|' < "$CALLS")"; check "reinstall with autostart on: enabled and started as before (enable --now)" bash -c '[ "$1" = 0 ] && grep -q -- "--user enable --now pi-web.service" "$2" && [ "$(cat "$3")" = enabled ]' _ "$rc" "$CALLS" "$W/enabled"
rm -f "$H/.config/systemd/user/pi-web.service"; echo disabled > "$W/enabled"
run_service first-install; rc=$?
WHY="rc=$rc $(tr '\n' '|' < "$CALLS")"; check "a first install (no unit yet) enables it, whatever systemd says before the unit exists" bash -c '[ "$1" = 0 ] && grep -q -- "--user enable --now pi-web.service" "$2" && [ "$(cat "$3")" = enabled ] && grep -q "enabled + started" "$4"' _ "$rc" "$CALLS" "$W/enabled" "$W/first-install.log"

echo "== I. the password reaches curl on stdin only"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" > %s/curl.args\ncat > %s/curl.stdin\n' "$W" "$W" > "$FAKE/curl"; chmod 755 "$FAKE/curl"
printf 'on\n' > "$PA/remote-access"
env -i HOME="$H" PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; pa_set_web_curl -s http://127.0.0.1:1/api/home' _ "$PA/bin/pi-agent-settings.sh"
WHY="args=$(cat "$W/curl.args")"; check "pa_set_web_curl: -K - on the command line, the password only in the config on stdin" bash -c 'grep -q -- "-K -" "$1" && ! grep -qF throwaway "$1" && grep -qF "user = \"pi:" "$2"' _ "$W/curl.args" "$W/curl.stdin"
rm -f "$PA/remote-access"
env -i HOME="$H" PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; pa_set_web_curl -s http://127.0.0.1:1/api/home < /dev/null' _ "$PA/bin/pi-agent-settings.sh"
WHY="args=$(cat "$W/curl.args")"; check "...and with remote off a plain curl" bash -c '! grep -q -- "-K" "$1"' _ "$W/curl.args"
rm -f "$FAKE/curl"

echo "== J. pi-agent status and restart on a Mac (stand-in uname and launchctl)"
MJ="$W/macj"; mkdir -p "$MJ"
printf '#!/bin/bash\n[ "${1:-}" = -s ] && { echo Darwin; exit 0; }\nexec %s "$@"\n' "$(command -v uname)" > "$MJ/uname"; chmod 755 "$MJ/uname"
# launchd as files: launchd.loaded holds the loaded label; after a bootout or unload launchd still knows the job for three
# more `print`s (launchd.linger), and a bootstrap or load in that time fails as launchd's did in CI run 52060241707.
cat > "$MJ/launchctl" <<LAUNCHCTL
#!/bin/bash
echo "\$*" >> "$W/launchctl.calls"
linger="\$(cat "$W/launchd.linger" 2>/dev/null || echo 0)"
case "\$1" in
  list) printf 'PID\tStatus\tLabel\n501\t0\tio.woowtech.pi-agent.session-home\n502\t0\tapplication.io.woowtech.pi-agent.menu.1234.5678\n'
        if [ -f "$W/launchd.loaded" ]; then printf '4242\t0\t%s\n' "\$(cat "$W/launchd.loaded")"; fi ;;
  print) if [ -f "$W/launchd.loaded" ]; then exit 0; fi
         if [ "\$linger" -gt 0 ]; then echo \$((linger - 1)) > "$W/launchd.linger"; exit 0; fi
         exit 113 ;;
  bootstrap|load)
         if [ "\$linger" -gt 0 ]; then echo "Bootstrap failed: 5: Input/output error" >&2; exit 5; fi
         echo io.woowtech.pi-agent > "$W/launchd.loaded" ;;
  bootout|unload)
         if [ ! -f "$W/launchd.loaded" ]; then echo "Boot-out failed: 3: No such process" >&2; exit 3; fi
         rm -f "$W/launchd.loaded"; echo 3 > "$W/launchd.linger" ;;
esac
LAUNCHCTL
chmod 755 "$MJ/launchctl"
mac() { PATH_OVERRIDE="$MJ:$BASE_PATH" pa "$@"; }
rm -f "$W/launchd.loaded" "$W/launchd.linger"
out="$(mac status 2>&1)"
WHY="$out"; check "status with Pi Web's job not loaded: \"not loaded\", not the session-home or menu bar app lines" test "$out" = "not loaded"
echo io.woowtech.pi-agent > "$W/launchd.loaded"
out="$(mac status 2>&1)"
WHY="$out"; check "status with the job loaded: only its own line" test "$out" = "$(printf '4242\t0\tio.woowtech.pi-agent')"
: > "$W/launchctl.calls"
out="$(mac restart 2>&1)"; rc=$?
calls="$(grep -v '^list' "$W/launchctl.calls" | awk '{print $1}' | tr '\n' ' ')"
WHY="rc=$rc $out; calls: $calls"; check "restart, the user's path: unload, waits while launchd still knows the job, then load -w; loaded again" \
  bash -c '[ "$1" = 0 ] && [ "$2" = "unload print print print print load " ] && [ -f "$3" ] && ! printf "%s" "$4" | grep -q "failed"' _ "$rc" "$calls" "$W/launchd.loaded" "$out"
: > "$W/launchctl.calls"
out="$(EXTRA_ENV=PI_AGENT_LAUNCHD_EPHEMERAL=1 mac restart 2>&1)"; rc=$?
calls="$(grep -v '^list' "$W/launchctl.calls" | awk '{print $1}' | tr '\n' ' ')"
WHY="rc=$rc $out; calls: $calls"; check "restart, the ephemeral path: bootout, waits, then bootstrap; no \"Bootstrap failed: 5\"; loaded again" \
  bash -c '[ "$1" = 0 ] && [ "$2" = "bootout print print print print bootstrap " ] && [ -f "$3" ] && ! printf "%s" "$4" | grep -q "Bootstrap failed"' _ "$rc" "$calls" "$W/launchd.loaded" "$out"
out="$( (EXTRA_ENV=PI_AGENT_LAUNCHD_EPHEMERAL=1 mac stop; EXTRA_ENV=PI_AGENT_LAUNCHD_EPHEMERAL=1 mac start) 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "...the stand-in has launchd's race: stop then start at once (the order before 0.2.28) fails with \"Bootstrap failed: 5\"" \
  bash -c '[ "$1" != 0 ] && printf "%s" "$2" | grep -q "Bootstrap failed: 5" && [ ! -f "$3" ]' _ "$rc" "$out" "$W/launchd.loaded"
echo 0 > "$W/launchd.linger"; rm -f "$W/launchd.loaded"
out="$(EXTRA_ENV=PI_AGENT_LAUNCHD_EPHEMERAL=1 mac restart 2>&1)"; rc=$?
WHY="rc=$rc $out"; check "restart with no job loaded: the failed bootout does not end it, Pi Web's job is started" bash -c '[ "$1" = 0 ] && [ -f "$2" ]' _ "$rc" "$W/launchd.loaded"

echo "== K. remote status and remote on read what listens (0.2.29)"
hexa() { env -i PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; shift; for a in "$@"; do pa_set_hex_address "$a"; done | tr "\n" " "' _ "$PA/bin/pi-agent-settings.sh" "$@"; }
got="$(hexa 0100007F 0200007F 00000000 0A00A8C0 00000000000000000000000000000000 00000000000000000000000001000000 0000000000000000FFFF00000100007F 0000000000000000FFFF00000A00A8C0 B80D0120000000000000000001000000)"
WHY="$got"; check "the addresses of /proc/net/tcp and tcp6: 127.0.0.1 and ::1 loopback, 0.0.0.0 and :: every, 127.0.0.2 and 192.168.0.10 as themselves, v4-mapped decoded" \
  test "$got" = "loopback 127.0.0.2 every 192.168.0.10 every loopback loopback 192.168.0.10 an IPv6 address "
cls() { env -i PATH="$BASE_PATH" PI_AGENT_HOME="$PA" bash -c '. "$1"; shift; for a in "$@"; do pa_set_classify_address "$a"; done | tr "\n" " "' _ "$PA/bin/pi-agent-settings.sh" "$@"; }
got="$(cls '*' 0.0.0.0 '[::]' :: 127.0.0.1 ::1 'fe80::1%lo0' 100.101.102.103 127.0.0.2)"
WHY="$got"; check "the addresses of netstat and lsof: * :: [::] 0.0.0.0 every; 127.0.0.1 ::1 fe80::1%lo0 loopback; others as themselves" \
  test "$got" = "every every every every loopback loopback loopback 100.101.102.103 127.0.0.2 "
printf '%s\n' "$PW" | pa remote password --stdin > /dev/null 2>&1
pa remote on --no-restart > /dev/null 2>&1
PK="$(free_port)"
out="$(EXTRA_ENV="PI_WEB_PORT=$PK" pa remote status 2>&1)"
WHY="$out"; check "remote on, nothing listens on the port: remote status says so and offers no address" \
  bash -c 'printf "%s" "$1" | grep -q "Pi Web now: nothing listens .* port $2" && ! printf "%s" "$1" | grep -q "other devices open"' _ "$out" "$PK"
if [ "$(uname -s)" = Linux ]; then
  listen_on "$PK" 127.0.0.1
  out="$(EXTRA_ENV="PI_WEB_PORT=$PK" pa remote status 2>&1)"
  WHY="$out"; check "remote on, Pi Web on 127.0.0.1 only (a real listener, /proc/net/tcp): remote status says 127.0.0.1 only with a WARN, no 'other devices open'" \
    bash -c 'printf "%s" "$1" | grep -q "Pi Web now: listening on 127.0.0.1 only" && printf "%s" "$1" | grep -q "WARN: access from other devices is on in the settings, but other devices cannot open Pi Web now" && ! printf "%s" "$1" | grep -q "other devices open"' _ "$out"
  if listen_on "$PK" 127.0.0.2; then
    out="$(EXTRA_ENV="PI_WEB_PORT=$PK" pa remote status 2>&1)"
    WHY="$out"; check "...and another program on 127.0.0.2:$PK (the stand-in of tailscale serve) is named, behind the password" \
      bash -c 'printf "%s" "$1" | grep -q "WARN: another program listens on 127.0.0.2:$2 (for example tailscale serve)" && printf "%s" "$1" | grep -q "behind the password"' _ "$out" "$PK"
    out="$(EXTRA_ENV="PI_WEB_PORT=$PK" pa remote on --no-restart 2>&1)"; rc=$?
    WHY="rc=$rc $out"; check "remote on warns up front about it: 127.0.0.1 only after the restart, still behind the password; no 'other devices open'" \
      bash -c '[ "$1" = 0 ] && printf "%s" "$2" | grep -q "WARN: another program listens on 127.0.0.2:$3 (for example tailscale serve): Pi Web cannot listen on every interface" && printf "%s" "$2" | grep -q "still behind this password" && ! printf "%s" "$2" | grep -q "other devices open"' _ "$rc" "$out" "$PK"
    WHY="$out"; check "...with no tailscale name, remote on says a ts.net name gets 403 (no promise that the tailnet signs in)" \
      bash -c 'printf "%s" "$1" | grep -q "No tailscale name of this machine was found, so Pi Web will refuse what tailscale serve forwards under a ts.net name (403" && ! printf "%s" "$1" | grep -q "tailnet needs no access on"' _ "$out"
    ts_json "MyMac.tailb7a69b.ts.net."
    out="$(PATH_OVERRIDE="$TSD:$BASE_PATH" EXTRA_ENV="PI_WEB_PORT=$PK" pa remote on --no-restart 2>&1)"
    WHY="$out"; check "...with a tailnet name, remote on names it: tailnet devices sign in with the password" \
      bash -c 'printf "%s" "$1" | grep -q "Pi Web allows this machine.s tailnet name (mymac.tailb7a69b.ts.net), so its devices sign in with the password too" && ! printf "%s" "$1" | grep -q "other devices open"' _ "$out"
    out="$(PATH_OVERRIDE="$TSD:$BASE_PATH" EXTRA_ENV="PI_WEB_PORT=$PK" pa remote status 2>&1)"
    WHY="$out"; check "...and remote status names it in the WARN about that program" \
      bash -c 'printf "%s" "$1" | grep -q "WARN: another program listens on 127.0.0.2:$2 (for example tailscale serve)" && printf "%s" "$1" | grep -q "allows this machine.s tailnet name (mymac.tailb7a69b.ts.net)"' _ "$out" "$PK"
    out="$(EXTRA_ENV="PI_WEB_PORT=$PK" pa remote status 2>&1)"
    WHY="$out"; check "...with no tailscale name, remote status says a ts.net name gets 403 and an IP address meets the password" \
      bash -c 'printf "%s" "$1" | grep -q "names an IP address in the URL opens Pi Web through it behind the password; under a ts.net name Pi Web refuses it with 403"' _ "$out"
    pa remote off --no-restart > /dev/null 2>&1
    out="$(PATH_OVERRIDE="$TSD:$BASE_PATH" EXTRA_ENV="PI_WEB_PORT=$PK" pa remote status 2>&1)"
    WHY="$out"; check "remote off with that program: remote status says the ts.net name and an IP address in the URL both get 403 \"Untrusted request\" (0.2.30), and what a plain TCP forward can still do" \
      bash -c 'printf "%s" "$1" | grep -q "WARN: another program listens on 127.0.0.2:$2" && printf "%s" "$1" | grep -q "Pi Web refuses it with 403 .Untrusted request. under this machine.s ts.net name and under an IP address in the URL (http://127.0.0.2:$2): access is off, so Pi Web accepts only this machine.s own names" && printf "%s" "$1" | grep -q "A plain TCP forward (tailscale serve --tcp=$2; ssh -L or socat to 127.0.0.1:$2 too) can still carry a request that names localhost into Pi Web WITHOUT a password: do not keep one to this port while access is off"' _ "$out" "$PK"
    WHY="$out"; check "...and tells how to turn that serve off: tailscale serve reset, or that port only (0.2.29, review note N1)" \
      bash -c 'printf "%s" "$1" | grep -q "turn that serve off: tailscale serve reset" && printf "%s" "$1" | grep -q -- "--http=$2 / --https=$2 / --tcp=$2" && printf "%s" "$1" | grep -q "pi-agent remote on"' _ "$out" "$PK"
    pa remote on --no-restart > /dev/null 2>&1
    out="$(EXTRA_ENV="PI_WEB_PORT=$PK" pa remote off --no-restart 2>&1)"; rc=$?
    WHY="rc=$rc $out"; check "remote off warns up front about that program: an IP address in the URL gets 403 once access is off (0.2.30), a plain TCP forward still can carry localhost, and tailscale serve reset" \
      bash -c '[ "$1" = 0 ] && printf "%s" "$2" | grep -q "WARN: another program listens on 127.0.0.2:$3 (for example tailscale serve)" && printf "%s" "$2" | grep -q "a device that opens http://127.0.0.2:$3 gets 403 .Untrusted request. once access is off" && printf "%s" "$2" | grep -q "can still carry a request that names localhost" && printf "%s" "$2" | grep -q "tailscale serve reset"' _ "$rc" "$out" "$PK"
    pa remote on --no-restart > /dev/null 2>&1
  else no "a listener on 127.0.0.2 (the stand-in of a tailnet address)" "$(cat "$W/listen.$PK" 2>/dev/null)"; fi
else
  skip "real listeners read from /proc/net/tcp (Linux only; the Mac's netstat is covered by the stand-in below)"
fi
# A Mac (stand-in uname and netstat; netstat -an -p tcp prints every user's sockets, Tailscale's root extension too).
MK="$W/macsim-k"; mkdir -p "$MK"
printf '#!/bin/bash\n[ "${1:-}" = -s ] && { echo Darwin; exit 0; }\nexec %s "$@"\n' "$(command -v uname)" > "$MK/uname"
printf '#!/bin/bash\ncat "%s/netstat.out"\n' "$W" > "$MK/netstat"
chmod 755 "$MK/uname" "$MK/netstat"
macst() { PATH_OVERRIDE="$MK:$BASE_PATH" EXTRA_ENV="PI_WEB_PORT=$PK" pa remote status 2>&1; }
printf 'Active Internet connections (including servers)\nProto Recv-Q Send-Q  Local Address          Foreign Address        (state)\ntcp46      0      0  *.%s                  *.*                    LISTEN\ntcp4       0      0  127.0.0.1.%s1        *.*                    LISTEN\n' "$PK" "$PK" > "$W/netstat.out"
out="$(macst)"
WHY="$out"; check "a Mac, Pi Web on every interface (netstat *.PORT): remote status says so and gives the addresses (or says it found none)" \
  bash -c 'printf "%s" "$1" | grep -q "Pi Web now: listening on every interface, port $2" && printf "%s" "$1" | grep -q -e "other devices open: http://" -e "no network address found" && ! printf "%s" "$1" | grep -q "another program"' _ "$out" "$PK"
printf 'tcp4       0      0  100.101.102.103.%s   *.*                    LISTEN\ntcp4       0      0  127.0.0.1.%s         *.*                    LISTEN\ntcp4       0      0  127.0.0.1.%s         127.0.0.1.50000        ESTABLISHED\n' "$PK" "$PK" "$PK" > "$W/netstat.out"
out="$(macst)"
WHY="$out"; check "a Mac, tailscale serve on the tailnet address and Pi Web on 127.0.0.1 (the real Mac of 2026-12-28): 127.0.0.1 only, the tailnet address named, no 'other devices open'" \
  bash -c 'printf "%s" "$1" | grep -q "Pi Web now: listening on 127.0.0.1 only" && printf "%s" "$1" | grep -q "WARN: another program listens on 100.101.102.103:$2 (for example tailscale serve)" && ! printf "%s" "$1" | grep -q "other devices open"' _ "$out" "$PK"
pa remote off --no-restart > /dev/null 2>&1
printf 'tcp46      0      0  *.%s                  *.*                    LISTEN\n' "$PK" > "$W/netstat.out"
out="$(macst)"
WHY="$out"; check "remote off but Pi Web still on every interface (started with it on): remote status warns, offers pi-agent restart" \
  bash -c 'printf "%s" "$1" | grep -q "WARN: access is off in the settings, but the running Pi Web still listens on every interface" && ! printf "%s" "$1" | grep -q "other devices open"' _ "$out"
pa remote on --no-restart > /dev/null 2>&1
printf '#!/bin/bash\n[ "${1:-}" = -s ] && { echo SunOS; exit 0; }\nexec %s "$@"\n' "$(command -v uname)" > "$MK/uname"
out="$(macst)"
WHY="$out"; check "listeners that cannot be read: remote status says unknown, and the addresses only with an if" \
  bash -c 'printf "%s" "$1" | grep -q "Pi Web now: unknown" && ! printf "%s" "$1" | grep -q "^pi-agent: other devices open: "' _ "$out"
pa remote off --no-restart > /dev/null 2>&1

echo
printf 'desktop controls: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
