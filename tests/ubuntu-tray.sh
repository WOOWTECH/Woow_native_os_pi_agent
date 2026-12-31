#!/bin/bash
# The Ubuntu tray of native 0.2.28 (linux/tray/pi-agent-tray, docs/DESKTOP-CONTROLS.md "Ubuntu tray"), offline:
#
#   A  tests/test_ubuntu_tray.py: the words, the checks, how it runs pi-agent (no secret in its environment, a hung command
#      stopped with its process group and nothing else, open left running), every menu item against a stand-in pi-agent
#      (the --selftest order and its exact commands), a hung pi-agent does not freeze the menu, busy skips status reads;
#      tests/test_ubuntu_tray_gnome_icon.py: how the GNOME live job finds the icon in the top bar and opens its menu (0.2.29)
#   B  pi-agent desktop install|remove|status and pi-agent tray login on|off|status with the tray in the install: the
#      launcher next to the applications-menu entry, the autostart entry only when turned on (Exec ... --login),
#      desktop-file-validate on both, another install's entries left alone, a moved home refreshed by desktop install;
#      without the tray in bin/ nothing changes from 0.2.26; pi-agent tray without a desktop session refuses; no
#      temporary file left when an entry cannot be written; pi-agent tray deps against a stand-in tray and pkexec (the
#      exact apt-get command through pkexec, never sudo: without pkexec or when the prompt is cancelled it prints the
#      sudo command and exits 1), and desktop install's one-line apt command for what is missing
#   C  the wire stage installs the tray and its two icons on Linux only (not on WSL2 or macOS)
#   D  with GTK 3 (python3-gi) and Xvfb: --check, then --selftest and --snapshot of the real GTK front against the
#      stand-in, under Xvfb and a D-Bus session of their own (UBUNTU_TRAY_GTK_REQUIRED=1 turns the SKIP into a FAIL)
#
#   bash tests/ubuntu-tray.sh
#
# Hermetic: a temporary HOME and PI_AGENT_HOME, a stand-in pi-agent for D; nothing outside the temporary directory is read
# or written. DESKTOP_FILE_VALIDATE_REQUIRED=1 turns a missing desktop-file-validate into a FAIL.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; }
check() { local label="$1"; shift; if "$@"; then ok "$label"; else no "$label" "${WHY:-}"; fi; WHY=""; }
WHY=""
W="$(mktemp -d "${TMPDIR:-/tmp}/pa-ubuntu-tray.XXXXXX")" || exit 2
cleanup() { rm -rf "$W"; }
trap cleanup EXIT
validate() {   # validate FILE LABEL
  if command -v desktop-file-validate >/dev/null 2>&1; then
    local out rc
    out="$(desktop-file-validate "$1" 2>&1)"; rc=$?
    WHY="rc=$rc $out"; check "$2" test "$rc" = 0 -a -z "$out"
  elif [ "${DESKTOP_FILE_VALIDATE_REQUIRED:-0}" = 1 ]; then no "$2" "desktop-file-validate is required here and not installed"
  else skip "$2 (desktop-file-validate is not installed here)"; fi
}

echo "== A. the tray without GTK (tests/test_ubuntu_tray.py)"
out="$(python3 -B "$HERE/tests/test_ubuntu_tray.py" 2>&1)"; rc=$?
WHY="$(printf '%s\n' "$out" | grep -E 'FAIL|ERROR|Error|Ran ' | head -20)"
check "tests/test_ubuntu_tray.py passes ($(printf '%s\n' "$out" | grep -E '^Ran ' | head -1))" test "$rc" = 0
out="$(python3 -B "$HERE/tests/test_ubuntu_tray_gnome_icon.py" 2>&1)"; rc=$?
WHY="$(printf '%s\n' "$out" | grep -E 'FAIL|ERROR|Error|Ran ' | head -20)"
check "tests/test_ubuntu_tray_gnome_icon.py passes: the GNOME live job finds the icon, not the whole changed bar (0.2.29; $(printf '%s\n' "$out" | grep -E '^Ran |^OK' | tr '\n' ' '))" test "$rc" = 0

echo "== B. pi-agent desktop and pi-agent tray with the tray in the install"
H="$W/home"; PA="$W/pa"
mkdir -p "$H" "$PA/bin" "$PA/share/pi-agent"
for f in pi-agent pi-agent-settings.sh; do install -m 0755 "$HERE/rootfs/bin/$f" "$PA/bin/$f"; done
install -m 0644 "$HERE/rootfs/share/pi-agent/pi-agent.svg" "$PA/share/pi-agent/pi-agent.svg"
pa() { env -i HOME="$H" PATH="/usr/bin:/bin" PI_AGENT_HOME="$PA" LANG=C.UTF-8 ${EXTRA_ENV:-} /bin/bash "$PA/bin/pi-agent" "$@"; }
DF="$H/.local/share/applications/pi-agent.desktop"
TF="$H/.local/share/applications/pi-agent-tray.desktop"
AF="$H/.config/autostart/pi-agent-tray.desktop"
if grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null; then
  skip "section B needs Linux, not WSL2 (the tray is not installed there)"
else
  out="$(pa desktop install 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "without the tray in bin/: desktop install writes only the applications-menu entry (as in 0.2.26)" test "$rc" = 0 -a -f "$DF" -a ! -e "$TF"
  pa desktop remove > /dev/null 2>&1
  install -m 0755 "$HERE/linux/tray/pi-agent-tray" "$PA/bin/pi-agent-tray"
  out="$(pa desktop install 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "with the tray: desktop install writes the menu entry and the tray launcher" test "$rc" = 0 -a -f "$DF" -a -f "$TF"
  WHY="$(cat "$TF" 2>/dev/null)"; check "...the launcher runs this install's pi-agent-tray, with the kit's icon, marked as this install's" bash -c 'grep -qx "Exec=$2/bin/pi-agent-tray" "$1" && grep -qx "Icon=$2/share/pi-agent/pi-agent.svg" "$1" && grep -qx "X-Pi-Agent-Home=$2" "$1" && grep -qx "Terminal=false" "$1" && grep -qx "Name\[zh_TW\]=Pi Agent 托盤" "$1"' _ "$TF" "$PA"
  check "...and nothing starts at login yet (no autostart entry)" test ! -e "$AF"
  validate "$TF" "desktop-file-validate accepts the tray launcher"
  if python3 -c 'import gi; gi.require_version("Gtk", "3.0")' >/dev/null 2>&1; then :; else
    WHY="$out"; check "...and desktop install says which Ubuntu packages the tray needs when they are missing" bash -c 'printf "%s" "$1" | grep -q "gir1.2-ayatanaappindicator3-0.1"' _ "$out"
  fi
  out="$(pa tray login on 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "pi-agent tray login on writes ~/.config/autostart/pi-agent-tray.desktop" test "$rc" = 0 -a -f "$AF"
  WHY="$(cat "$AF" 2>/dev/null)"; check "...which starts the tray with --login (no page opened) and is this install's" bash -c 'grep -qx "Exec=$2/bin/pi-agent-tray --login" "$1" && grep -qx "X-Pi-Agent-Home=$2" "$1" && grep -qx "X-GNOME-Autostart-enabled=true" "$1"' _ "$AF" "$PA"
  validate "$AF" "desktop-file-validate accepts the autostart entry"
  out="$(pa tray login status 2>&1)"
  WHY="$out"; check "pi-agent tray login status: on" bash -c 'printf "%s" "$1" | grep -q "tray at login: on"' _ "$out"
  out="$(pa desktop status 2>&1)"
  WHY="$out"; check "pi-agent desktop status lists the menu entry, the tray launcher and the tray at login" bash -c 'printf "%s" "$1" | grep -q "Pi Agent is there" && printf "%s" "$1" | grep -q "Pi Agent Tray is there" && printf "%s" "$1" | grep -q "tray at login: on"' _ "$out"
  out="$(pa tray login off 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "pi-agent tray login off removes it" test "$rc" = 0 -a ! -e "$AF"
  out="$(pa tray login off 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "...and a second off is fine" test "$rc" = 0
  pa tray login on > /dev/null 2>&1
  out="$(pa desktop remove 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "pi-agent desktop remove removes the menu entry, the launcher and the autostart entry" test "$rc" = 0 -a ! -e "$DF" -a ! -e "$TF" -a ! -e "$AF"
  mkdir -p "$(dirname "$AF")"
  printf '[Desktop Entry]\nType=Application\nName=Pi Agent Tray\nExec=/elsewhere/bin/pi-agent-tray --login\nX-Pi-Agent-Home=/elsewhere\n' > "$AF"
  out="$(pa tray login on 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "another install's autostart entry: tray login on refuses and leaves it" bash -c '[ "$1" = 1 ] && grep -qx "X-Pi-Agent-Home=/elsewhere" "$2"' _ "$rc" "$AF"
  out="$(pa tray login off 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "...tray login off too" bash -c '[ "$1" = 1 ] && [ -f "$2" ]' _ "$rc" "$AF"
  pa desktop install > /dev/null 2>&1
  out="$(pa desktop remove 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "...desktop remove removes this install's entries, leaves that one and says so (exit 1)" bash -c '[ "$1" = 1 ] && [ -f "$2" ] && [ ! -e "$3" ] && [ ! -e "$4" ]' _ "$rc" "$AF" "$DF" "$TF"
  out="$(pa tray login status 2>&1)"
  WHY="$out"; check "...tray login status names it as another install's" bash -c 'printf "%s" "$1" | grep -q "belongs to another install"' _ "$out"
  rm -f "$AF"
  # A moved home: desktop install rewrites this install's autostart entry with the new path.
  pa tray login on > /dev/null 2>&1
  sed -i 's#^Exec=.*#Exec=/old/place/bin/pi-agent-tray --login#' "$AF"
  pa desktop install > /dev/null 2>&1
  WHY="$(grep ^Exec= "$AF")"; check "desktop install refreshes this install's autostart entry (Exec of the current home)" grep -qx "Exec=$PA/bin/pi-agent-tray --login" "$AF"
  pa desktop remove > /dev/null 2>&1
  # A home whose path needs quoting.
  SPA="$W/pa 100%"; mkdir -p "$SPA/bin" "$SPA/share/pi-agent"
  cp "$PA/bin/pi-agent" "$PA/bin/pi-agent-settings.sh" "$PA/bin/pi-agent-tray" "$SPA/bin/"
  env -i HOME="$H" PATH="/usr/bin:/bin" PI_AGENT_HOME="$SPA" /bin/bash "$SPA/bin/pi-agent" desktop install > /dev/null 2>&1
  env -i HOME="$H" PATH="/usr/bin:/bin" PI_AGENT_HOME="$SPA" /bin/bash "$SPA/bin/pi-agent" tray login on > /dev/null 2>&1
  WHY="$(grep ^Exec= "$TF" "$AF" 2>&1)"; check "a path with a blank and a % is quoted and written %% in both Exec= lines" bash -c 'grep -qxF "Exec=\"$2/bin/pi-agent-tray\"" "$1" && grep -qxF "Exec=\"$2/bin/pi-agent-tray\" --login" "$3"' _ "$TF" "$(printf '%s' "$SPA" | sed 's/%/%%/g')" "$AF"
  validate "$TF" "...desktop-file-validate accepts that launcher"
  validate "$AF" "...and that autostart entry"
  env -i HOME="$H" PATH="/usr/bin:/bin" PI_AGENT_HOME="$SPA" /bin/bash "$SPA/bin/pi-agent" desktop remove > /dev/null 2>&1
  check "...and desktop remove of that install removes them" test ! -e "$TF" -a ! -e "$AF"
  out="$(pa tray 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "pi-agent tray without a desktop session refuses (exit 1) and says why" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "no desktop session"' _ "$rc" "$out"
  out="$(pa tray bogus 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "pi-agent tray with an unknown word: usage, exit 2" test "$rc" = 2
  # An entry that cannot be written (here: no room in the file, EFBIG with SIGXFSZ ignored) leaves no temporary file.
  rm -f "$AF"
  out="$(env -i HOME="$H" PATH="/usr/bin:/bin" PI_AGENT_HOME="$PA" LANG=C.UTF-8 /bin/bash -c 'trap "" XFSZ; ulimit -f 0; exec /bin/bash "$1" tray login on' _ "$PA/bin/pi-agent" 2>&1)"; rc=$?
  WHY="rc=$rc $out $(ls -a "$(dirname "$AF")" 2>&1 | tr '\n' ' ')"
  check "an autostart entry that cannot be written: exit 1, no entry and no .tmp.<pid> file left" bash -c '[ "$1" = 1 ] && [ ! -e "$2" ] && ! ls -a "$(dirname "$2")" | grep -q "\.tmp\."' _ "$rc" "$AF"
  rm -f "$TF"
  out="$(env -i HOME="$H" PATH="/usr/bin:/bin" PI_AGENT_HOME="$PA" LANG=C.UTF-8 /bin/bash -c 'trap "" XFSZ; ulimit -f 0; exec /bin/bash "$1" desktop install' _ "$PA/bin/pi-agent" 2>&1)"; rc=$?
  WHY="rc=$rc $out $(ls -a "$(dirname "$TF")" 2>&1 | tr '\n' ' ')"
  check "...the same for desktop install (menu entry and launcher): no .tmp.<pid> file left" bash -c '[ "$1" != 0 ] && ! ls -a "$(dirname "$2")" | grep -q "\.tmp\."' _ "$rc" "$TF"
  pa desktop remove > /dev/null 2>&1

  # pi-agent tray deps, against a stand-in tray (which packages are missing: $W/deps/missing) and stand-in pkexec and sudo
  # that note their arguments. The real tray's answer depends on this machine's packages.
  DPA="$W/deps-pa"; D="$W/deps"; mkdir -p "$DPA/bin" "$DPA/share/pi-agent" "$D/bin"
  cp "$PA/bin/pi-agent" "$PA/bin/pi-agent-settings.sh" "$DPA/bin/"
  printf '#!/bin/bash\ncase "$1" in\n  --missing-packages) cat "%s/missing" 2>/dev/null || echo ;;\n  --check) [ -s "%s/missing" ] && { echo "pi-agent-tray: missing" >&2; exit 2; }; echo ok ;;\nesac\n' "$D" "$D" > "$DPA/bin/pi-agent-tray"
  chmod 755 "$DPA/bin/pi-agent-tray"
  printf '#!/bin/bash\necho "pkexec $*" >> "%s/calls"\n[ -e "%s/pkexec-cancel" ] && exit 126\n: > "%s/missing"\nexit 0\n' "$D" "$D" "$D" > "$D/bin/pkexec"
  printf '#!/bin/bash\necho "sudo $*" >> "%s/calls"\nexit 0\n' "$D" > "$D/bin/sudo"
  chmod 755 "$D/bin/pkexec" "$D/bin/sudo"
  mkdir -p "$D/nopk-sudo-only"; ln -s "$D/bin/sudo" "$D/nopk-sudo-only/sudo"
  # A PATH without any pkexec: every program of /usr/bin and /bin but that one.
  NOPK="$W/nopk-bin"; mkdir -p "$NOPK"
  for f in /usr/bin/* /bin/*; do n="${f##*/}"; [ "$n" = pkexec ] || [ -e "$NOPK/$n" ] || ln -s "$f" "$NOPK/$n"; done
  dpa() { env -i HOME="$H" PATH="${DPATH:-$D/bin:/usr/bin:/bin}" PI_AGENT_HOME="$DPA" LANG=C.UTF-8 /bin/bash "$DPA/bin/pi-agent" "$@"; }
  : > "$D/missing"; : > "$D/calls"
  out="$(dpa tray deps 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "tray deps with nothing missing: says so, exit 0, no pkexec" bash -c '[ "$1" = 0 ] && printf "%s" "$2" | grep -q "are installed" && [ ! -s "$3" ]' _ "$rc" "$out" "$D/calls"
  echo "gir1.2-ayatanaappindicator3-0.1" > "$D/missing"
  out="$(dpa tray deps --print 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "tray deps --print: only the one-line command" test "$rc" = 0 -a "$out" = "sudo apt install gir1.2-ayatanaappindicator3-0.1"
  # pkexec always gets /usr/bin/apt-get, never an apt-get found earlier on PATH ($D/bin/apt-get here).
  APTGET=/usr/bin/apt-get
  printf '#!/bin/bash\necho "planted apt-get $*" >> "%s/calls"\n' "$D" > "$D/bin/apt-get"; chmod 755 "$D/bin/apt-get"
  if [ -x "$APTGET" ]; then
    out="$(dpa tray deps 2>&1)"; rc=$?
    WHY="rc=$rc $out calls: $(cat "$D/calls")"; check "tray deps: pkexec $APTGET install -y --no-install-recommends gir1.2-ayatanaappindicator3-0.1, then the tray's check passes (exit 0); no sudo" bash -c '[ "$1" = 0 ] && grep -qx "pkexec $3 install -y --no-install-recommends gir1.2-ayatanaappindicator3-0.1" "$2" && ! grep -q "^sudo" "$2" && ! grep -q "$4" "$2"' _ "$rc" "$D/calls" "$APTGET" "$D/bin/apt-get"
    echo "gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1" > "$D/missing"; touch "$D/pkexec-cancel"; : > "$D/calls"
    out="$(dpa tray deps 2>&1)"; rc=$?
    WHY="rc=$rc $out"; check "the password prompt cancelled (pkexec 126): exit 1, the sudo command to run instead, sudo itself never run" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "cancelled or refused" && printf "%s" "$2" | grep -q "sudo apt install gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1" && ! grep -q "^sudo" "$3"' _ "$rc" "$out" "$D/calls"
    rm -f "$D/pkexec-cancel"; : > "$D/calls"
    out="$(DPATH="$D/nopk-sudo-only:$NOPK" dpa tray deps 2>&1)"; rc=$?
    WHY="rc=$rc $out"; check "no pkexec on the machine: exit 1 with the sudo command; nothing run" bash -c '[ "$1" = 1 ] && printf "%s" "$2" | grep -q "pkexec is not installed" && printf "%s" "$2" | grep -q "sudo apt install gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1" && [ ! -s "$3" ]' _ "$rc" "$out" "$D/calls"
  else
    skip "tray deps with apt-get (no /usr/bin/apt-get on this machine)"
  fi
  echo "gir1.2-ayatanaappindicator3-0.1; rm -rf /" > "$D/missing"
  out="$(dpa tray deps 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "a name that is not one of the tray's packages is refused (nothing passed to apt-get)" bash -c '[ "$1" = 1 ] && ! grep -q "rm" "$2"' _ "$rc" "$D/calls"
  echo "gir1.2-ayatanaappindicator3-0.1" > "$D/missing"
  out="$(dpa desktop install 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "desktop install with the package missing: the exact one-line apt command and pi-agent tray deps, as WARN lines" bash -c '[ "$1" = 0 ] && printf "%s" "$2" | grep -q "WARN:   sudo apt install gir1.2-ayatanaappindicator3-0.1$" && printf "%s" "$2" | grep -q "WARN: or run pi-agent tray deps"' _ "$rc" "$out"
  dpa desktop remove > /dev/null 2>&1

  rm -f "$PA/bin/pi-agent-tray"
  out="$(pa tray login on 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "pi-agent tray login on without the tray in the install refuses" bash -c '[ "$1" = 1 ] && [ ! -e "$2" ]' _ "$rc" "$AF"
  out="$(pa 2>&1)"
  WHY="$out"; check "pi-agent's usage lists tray" bash -c 'printf "%s" "$1" | grep -q "|tray|"' _ "$out"
fi

echo "== C. the wire stage installs the tray on Linux only"
for os in linux wsl macos; do
  CPA="$W/wire-$os"; mkdir -p "$CPA/bin"
  env -i HOME="$H" USER=nobody PATH="/usr/bin:/bin" PI_AGENT_HOME="$CPA" OS_WANTED="$os" \
    /bin/bash -c 'source "$1/install.sh"; OS="$OS_WANTED"; wire_linux_tray' _ "$HERE" > "$W/wire-$os.log" 2>&1
  case "$os" in
    linux) WHY="$(cat "$W/wire-$os.log"; ls -la "$CPA/bin" "$CPA/share/pi-agent" 2>&1)"
           check "linux: bin/pi-agent-tray (0755, the checkout's bytes) and both icons in share/pi-agent" bash -c '[ -x "$1/bin/pi-agent-tray" ] && cmp -s "$1/bin/pi-agent-tray" "$2/linux/tray/pi-agent-tray" && [ "$(stat -c %a "$1/bin/pi-agent-tray")" = 755 ] && [ -f "$1/share/pi-agent/pi-agent-tray.png" ] && [ -f "$1/share/pi-agent/pi-agent-tray-update.png" ]' _ "$CPA" "$HERE" ;;
    *) WHY="$(ls -la "$CPA/bin" 2>&1)"; check "$os: no tray" test ! -e "$CPA/bin/pi-agent-tray" ;;
  esac
done
PT="$W/partial-tree"; mkdir -p "$PT"; cp -R "$HERE/install.sh" "$HERE/lib" "$HERE/rootfs" "$PT/"; CPA="$W/wire-partial"; mkdir -p "$CPA/bin"
env -i HOME="$H" USER=nobody PATH="/usr/bin:/bin" PI_AGENT_HOME="$CPA" /bin/bash -c 'source "$1/install.sh"; OS=linux; wire_linux_tray' _ "$PT" > "$W/wire-partial.log" 2>&1; rc=$?
WHY="rc=$rc $(cat "$W/wire-partial.log")"; check "a source tree without linux/tray (a test's partial copy): the wire step skips the tray, exit 0" test "$rc" = 0 -a ! -e "$CPA/bin/pi-agent-tray"
WHY="$(grep -n 'wire_linux_tray' "$HERE/install.sh")"; check "stage_wire calls wire_linux_tray" bash -c 'sed -n "/^stage_wire() {/,/^}/p" "$1" | grep -q "^  wire_linux_tray$"' _ "$HERE/install.sh"
for f in pi-agent-tray.png pi-agent-tray-update.png; do
  WHY="$(od -An -tx1 -N24 "$HERE/linux/tray/$f" 2>&1)"; check "linux/tray/$f is a 48x48 RGBA PNG" bash -c 'python3 -c "import struct,sys; d=open(sys.argv[1],\"rb\").read(33); assert d[:8]==b\"\\x89PNG\\r\\n\\x1a\\n\" and d[12:16]==b\"IHDR\"; w,h,bits,ct=struct.unpack(\">IIBB\",d[16:26]); assert (w,h,bits,ct)==(48,48,8,6)" "$1"' _ "$HERE/linux/tray/$f"
done
T2="$W/icons"; mkdir -p "$T2"; python3 "$HERE/scripts/make-tray-icons.py" "$T2"
WHY="$(ls -la "$T2")"; check "scripts/make-tray-icons.py draws exactly the committed icons" bash -c 'cmp -s "$1/pi-agent-tray.png" "$2/linux/tray/pi-agent-tray.png" && cmp -s "$1/pi-agent-tray-update.png" "$2/linux/tray/pi-agent-tray-update.png"' _ "$T2" "$HERE"
WHY="$(head -1 "$HERE/linux/tray/pi-agent-tray")"; check "the tray runs with Ubuntu's own python3, isolated (#!/usr/bin/python3 -I), and is executable in git" bash -c '[ "$(head -1 "$1")" = "#!/usr/bin/python3 -I" ] && [ -x "$1" ]' _ "$HERE/linux/tray/pi-agent-tray"
WHY="$(grep -nE '^\s*(import|from) ' "$HERE/linux/tray/pi-agent-tray" | grep -vE 'import (fcntl|json|os|queue|re|signal|socket|stat|struct|subprocess|sys|threading|time|gi)$|from gi.repository import' )"
check "the tray imports only the standard library and gi (no pip package)" test -z "$WHY"

echo "== D. the GTK front under Xvfb"
GTK_OK=""
if /usr/bin/python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' >/dev/null 2>&1 \
   && command -v Xvfb >/dev/null 2>&1 && command -v dbus-run-session >/dev/null 2>&1; then GTK_OK=1; fi
if [ -z "$GTK_OK" ]; then
  if [ "${UBUNTU_TRAY_GTK_REQUIRED:-0}" = 1 ]; then no "GTK 3, Xvfb and dbus-run-session" "required here (UBUNTU_TRAY_GTK_REQUIRED=1) and missing"
  else skip "section D needs python3-gi with GTK 3, Xvfb and dbus-run-session"; fi
else
  out="$("$HERE/linux/tray/pi-agent-tray" --check 2>&1)"; rc=$?
  WHY="rc=$rc $out"; check "--check: GTK 3 and the AppIndicator library are there" test "$rc" = 0
  # The stand-in of tests/test_ubuntu_tray.py, through PI_AGENT_TRAY_CLI (this user's, 0755).
  S="$W/state"; GPA="$W/gtk-pa"; mkdir -p "$S" "$GPA/bin" "$GPA/share/pi-agent"
  python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import importlib.machinery as m; t = m.SourceFileLoader("t", sys.argv[1] + "/test_ubuntu_tray.py").load_module(); open(sys.argv[2], "w").write(t.STAND_IN.replace("__STATE__", sys.argv[3]))' "$HERE/tests" "$GPA/bin/pi-agent" "$S"
  chmod 755 "$GPA/bin/pi-agent"; echo 0.2.28 > "$GPA/VERSION"; echo 4242 > "$S/running"
  cp "$HERE/linux/tray/"*.png "$GPA/share/pi-agent/"
  printf 'correct horse battery\n' > "$W/pw"; chmod 600 "$W/pw"
  run_gtk() {   # run_gtk LOG -- ARGS: the tray under its own Xvfb and D-Bus session
    local log="$1"; shift; [ "$1" = -- ] && shift
    env -i HOME="$W/home" PATH="/usr/bin:/bin" LANG=C.UTF-8 PI_AGENT_HOME="$GPA" XDG_RUNTIME_DIR="$W/run" \
      PI_AGENT_TRAY_DATA="$W/data" PI_AGENT_TRAY_TEST_PORT=30155 PI_AGENT_TRAY_TEST_PASSWORD_FILE="$W/pw" \
      PI_AGENT_TRAY_TEST_WAIT_S=0 PI_WEB_PASSWORD=inherited-secret-1 ${GTK_ENV:-} \
      dbus-run-session -- bash -c 'Xvfb :87 -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 & x=$!; for _ in $(seq 1 50); do [ -e /tmp/.X11-unix/X87 ] && break; sleep 0.1; done; DISPLAY=:87 timeout 300 "$@"; rc=$?; kill $x; exit $rc' _ "$@" > "$log" 2>&1
  }
  mkdir -p "$W/run" "$W/data"; chmod 700 "$W/run"
  run_gtk "$W/gtk-snapshot.log" -- "$HERE/linux/tray/pi-agent-tray" --snapshot "$W/snapshot.json"; rc=$?
  WHY="rc=$rc $(tail -5 "$W/gtk-snapshot.log")"; check "--snapshot under Xvfb: the menu after the first read" bash -c '[ "$1" = 0 ] && python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"stateRead\"] and d[\"installed\"]; assert [e[\"id\"] for e in d[\"menu\"]][:5] == [\"status\",\"setup\",\"open\",\"restart\",\"log\"]; assert d[\"menuOpenMs\"] < 500" "$2"' _ "$rc" "$W/snapshot.json"
  : > "$S/calls"
  run_gtk "$W/gtk-selftest.log" -- "$HERE/linux/tray/pi-agent-tray" --selftest "$W/selftest.json"; rc=$?
  WHY="rc=$rc $(grep -E 'FAIL' "$W/gtk-selftest.log" | head -5) $(tail -3 "$W/gtk-selftest.log")"
  check "--selftest of the GTK front against the stand-in: every check passes" test "$rc" = 0
  want="$(printf '%s\n' open 'port 30155 --restart' open restart 'remote password --stdin' 'remote on --restart' 'remote off --restart' 'update-check --json' 'tray login on' 'tray login off')"
  got="$(grep -vxE 'url|status' "$S/calls")"
  WHY="$got"; check "...the commands, in order: $(printf '%s' "$want" | tr '\n' ',')" test "$got" = "$want"
  WHY="$(grep -c 'correct horse' "$W/selftest.json" "$S/calls" "$W/gtk-selftest.log" 2>&1)"
  check "...the password is in no report, argument or log" bash -c '! grep -q "correct horse" "$1" "$2" "$3"' _ "$W/selftest.json" "$S/calls" "$W/gtk-selftest.log"
  check "...an inherited PI_WEB_PASSWORD did not reach pi-agent" test ! -s "$S/leaked"
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print("indicator:", d.get("indicator"), "menuOpenMs:", d.get("menuOpenMs"))' "$W/selftest.json" 2>/dev/null
  # A second copy while the first runs: opens Pi Web and leaves.
  : > "$S/calls"
  GTK_ENV="PI_AGENT_TRAY_LANG=zh-Hant" run_gtk "$W/gtk-second.log" -- bash -c '"$1" --test-answers & first=$!; for _ in $(seq 1 100); do [ -s "$2/state.json" ] && break; sleep 0.1; done; sleep 1; "$1"; rc=$?; kill -TERM $first; wait $first; echo "second=$rc first=$?"' _ "$HERE/linux/tray/pi-agent-tray" "$W/data"; rc=$?
  WHY="$(tail -4 "$W/gtk-second.log") calls: $(tr '\n' ',' < "$S/calls")"; check "a second tray opens Pi Web (pi-agent open) and exits 0; the first ends on SIGTERM with 0" bash -c 'grep -q "second=0 first=0" "$1" && grep -qx open "$2"' _ "$W/gtk-second.log" "$S/calls"
  WHY="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["menu"][2])' "$W/data/state.json" 2>&1)"
  check "...the menu in Traditional Chinese (PI_AGENT_TRAY_LANG=zh-Hant): 打開 Pi Web" bash -c 'python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"language\"] == \"zh-Hant\" and d[\"menu\"][2][\"label\"] == \"打開 Pi Web\"" "$1"' _ "$W/data/state.json"
fi

printf 'ubuntu tray: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
