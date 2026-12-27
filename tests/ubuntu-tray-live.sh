#!/bin/bash
# The desktop around the Ubuntu tray for tests/ubuntu-tray-live.py (job "Tray on Ubuntu" of
# .github/workflows/ubuntu-tray.yml). Run inside a D-Bus session of its own:
#
#   EVID=DIR [PI_AGENT_HOME=...] [UPDATE_JSON=...] dbus-run-session -- bash tests/ubuntu-tray-live.sh
#
# Xvfb on :99 (1280x800), a StatusNotifier host (xfce4-panel with Ubuntu 22.04's xfce4-statusnotifier-plugin, or
# snixembed with stalonetray on 24.04; see below), and a default browser for xdg-open: a wrapper that writes down each address and opens it in
# the runner's Google Chrome. Then the driver; its exit status is this script's.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
: "${EVID:?EVID is the evidence folder}"
mkdir -p "$EVID"
export PI_AGENT_HOME="${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}"
export DISPLAY=:99
unset XDG_CURRENT_DESKTOP
Xvfb :99 -screen 0 1280x800x24 -nolisten tcp > "$EVID/xvfb.log" 2>&1 &
XVFB=$!
for _ in $(seq 1 100); do [ -e /tmp/.X11-unix/X99 ] && break; sleep 0.1; done
PIDS="$XVFB"
cleanup() { local p; for p in $PIDS; do kill "$p" 2>/dev/null; done; pkill -f e2e-chrome 2>/dev/null || true; }
trap cleanup EXIT

# The StatusNotifier host: xfce4-panel with Ubuntu 22.04's xfce4-statusnotifier-plugin; else snixembed (it is the
# StatusNotifierWatcher and puts each item, with its dbusmenu as a GTK menu, into an XEmbed tray: stalonetray here) when it
# is installed, because xfce4-panel 4.18's systray plugin drops AppIndicator items ("Finishing on error", its proxy for the
# item is not created) under this test's D-Bus session; else that systray plugin.
PANEL=systray; PANEL_CLASS=xfce4-panel
for d in /usr/lib/x86_64-linux-gnu/xfce4/panel/plugins /usr/lib/aarch64-linux-gnu/xfce4/panel/plugins /usr/lib/xfce4/panel/plugins; do
  if [ -e "$d/libstatusnotifier.so" ]; then PANEL=statusnotifier; fi
done
if [ "$PANEL" = systray ] && command -v snixembed >/dev/null 2>&1 && command -v stalonetray >/dev/null 2>&1; then
  PANEL=snixembed; PANEL_CLASS=stalonetray
fi
export PANEL PANEL_CLASS
if [ "$PANEL" = snixembed ]; then
  stalonetray --geometry 1x1+0+0 --grow-gravity W --icon-size 32 --kludges force_icons_size --background '#f5f4f2' \
    --window-strut none --skip-taskbar > "$EVID/stalonetray.log" 2>&1 &
  PIDS="$PIDS $!"
  sleep 1
  snixembed > "$EVID/snixembed.log" 2>&1 &
  PIDS="$PIDS $!"
else
  CONF="${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/xfconf/xfce-perchannel-xml"
  mkdir -p "$CONF"
  cat > "$CONF/xfce4-panel.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=6;x=0;y=0"/>
      <property name="length" type="uint" value="100"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="32"/>
      <property name="icon-size" type="uint" value="24"/>
      <property name="plugin-ids" type="array">
        <value type="int" value="1"/>
      </property>
    </property>
  </property>
  <property name="plugins" type="empty">
    <property name="plugin-1" type="string" value="$PANEL">
      <property name="square-icons" type="bool" value="true"/>
      <property name="icon-size" type="int" value="24"/>
    </property>
  </property>
</channel>
EOF
  PANEL_DEBUG=systray xfce4-panel --disable-wm-check > "$EVID/xfce4-panel.log" 2>&1 &
  PIDS="$PIDS $!"
fi
watcher=""
for _ in $(seq 1 60); do
  if gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
       --method org.freedesktop.DBus.NameHasOwner org.kde.StatusNotifierWatcher 2>/dev/null | grep -q true; then watcher=yes; break; fi
  sleep 1
done
{ echo "host: $PANEL ($PANEL_CLASS)"; xfce4-panel --version 2>/dev/null | head -1
  dpkg-query -W -f '${Package} ${Version}\n' snixembed stalonetray 2>/dev/null
  echo "StatusNotifierWatcher: ${watcher:-missing}"; } | tee "$EVID/host.txt"

# The default browser of xdg-open (no desktop named: xdg-open takes the x-scheme-handler/http of mimeapps.list).
BROWSER_LOG="$EVID/browser-opened.log"; export BROWSER_LOG
: > "$BROWSER_LOG"
mkdir -p "$HOME/.local/share/applications" "${XDG_CONFIG_HOME:-$HOME/.config}"
cat > "$HOME/e2e-browser.sh" <<EOF
#!/bin/bash
printf '%s %s\n' "\$(date +%s)" "\$*" >> "$BROWSER_LOG"
exec google-chrome --user-data-dir="$HOME/.e2e-chrome" --no-first-run --no-default-browser-check --password-store=basic \
  --no-sandbox --test-type --disable-gpu --window-position=0,40 --window-size=1280,760 "\$@" > /dev/null 2>&1
EOF
chmod 755 "$HOME/e2e-browser.sh"
cat > "$HOME/.local/share/applications/pi-e2e-browser.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=E2E browser
Exec=$HOME/e2e-browser.sh %u
MimeType=x-scheme-handler/http;x-scheme-handler/https;text/html;
NoDisplay=true
EOF
cat > "${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list" <<EOF
[Default Applications]
x-scheme-handler/http=pi-e2e-browser.desktop
x-scheme-handler/https=pi-e2e-browser.desktop
text/html=pi-e2e-browser.desktop
text/plain=pi-e2e-browser.desktop
EOF
export BROWSER="$HOME/e2e-browser.sh"
xdg-mime query default x-scheme-handler/http | tee -a "$EVID/host.txt"

/usr/bin/python3 -I "$HERE/tests/ubuntu-tray-live.py"
