# pi-agent-settings.sh -- the two settings of `pi-agent port` and `pi-agent remote`, in one place (native 0.2.26).
#
# Sourced, never executed, by everything that needs Pi Web's port or the remote-access switch: the pi-agent control
# script, pi-web-start.sh, pi-agent-session-home(-macos) and install.sh (its service stage writes the unit or the plist
# from the saved port). Bash 3.2 compatible (macOS). The caller exports PI_AGENT_HOME first; this file defines functions
# and PA_SET_* constants and changes nothing else of the caller's.
#
# The files, all directly under $PI_AGENT_HOME, so that a reinstall or an upgrade (which rewrites bin/, the unit and the
# plist) keeps them:
#   pi-web-port              the port, one line. Written by `pi-agent port N` and by the service stage of install.sh (which
#                            takes PI_WEB_PORT when it is set, else this file, else the port of the existing unit or plist,
#                            else 30141). The unit (Environment=PI_WEB_PORT=) and the plist (EnvironmentVariables) carry the
#                            same value; `pi-agent port N` changes all of them. An explicit PI_WEB_PORT in the environment
#                            of a reader wins for that run, as it always did.
#   remote-access            "on" when other devices may connect (docs/DESKTOP-CONTROLS.md). Absent means off: the default.
#   remote-access-password   the password for those devices, 0600, never in the unit, the plist, an env file or argv.

PA_SET_DEFAULT_PORT=30141
# The Fetch standard's bad ports: browsers do not open them, and Next.js refuses most (upstream pi-web,
# packaging/macos/launcher/port.swift and packaging/windows/launcher/Support.cs carry the same list).
PA_SET_BAD_PORTS="1719 1720 1723 2049 3659 4045 4190 5060 5061 6000 6566 6665 6666 6667 6668 6669 6679 6697 10080"
# Remote access needs Pi Web 0.25.0 or later: older releases lack the throttle of concurrent logins (#1694), the
# clickjacking guard (#1827) and keep PI_WEB_PASSWORD in the environment of the agent's programs (#1676 and others).
PA_SET_REMOTE_MIN_PIWEB=0.25.0
PA_SET_PASSWORD_MIN=8
# pi-web-start.sh exits with this when the port is taken by another program; the Linux unit has
# RestartPreventExitStatus=75, so systemd does not start it again every 3 seconds.
PA_SET_PORT_BUSY_EXIT=75

pa_set_port_file() { printf '%s/pi-web-port\n' "$PI_AGENT_HOME"; }
pa_set_remote_file() { printf '%s/remote-access\n' "$PI_AGENT_HOME"; }
pa_set_password_file() { printf '%s/remote-access-password\n' "$PI_AGENT_HOME"; }

# pa_set_port_check N -> 0 a port Pi Web may use; 1 not a whole number in 1024-65535; 2 one of the bad ports.
pa_set_port_check() {
  local b
  case "$1" in ''|*[!0-9]*|0*) return 1 ;; esac
  [ "${#1}" -le 5 ] || return 1
  [ "$1" -ge 1024 ] && [ "$1" -le 65535 ] || return 1
  for b in $PA_SET_BAD_PORTS; do [ "$1" = "$b" ] && return 2; done
  return 0
}

pa_set_port_problem() {   # pa_set_port_problem N -> one sentence, or nothing for a good port
  local rc=0
  pa_set_port_check "$1" || rc=$?
  case "$rc" in
    0) ;;
    2) printf 'port %s is one of the ports browsers refuse to open (the Fetch standard'"'"'s bad ports: %s)\n' "$1" "$PA_SET_BAD_PORTS" ;;
    *) printf "'%s' is not a port Pi Web can use: a whole number from 1024 to 65535\n" "$1" ;;
  esac
}

# The saved port, or exit 1 when there is no file or no valid value in it (a link is not read).
pa_set_saved_port() {
  local f p
  f="$(pa_set_port_file)"
  [ -f "$f" ] && [ ! -L "$f" ] || return 1
  p="$(head -n 1 "$f" 2>/dev/null | tr -d ' \t\r')"
  pa_set_port_check "$p" || return 1
  printf '%s\n' "$p"
}

# The port to use now: PI_WEB_PORT when set, else the saved one, else 30141.
pa_set_web_port() {
  if [ -n "${PI_WEB_PORT:-}" ]; then printf '%s\n' "$PI_WEB_PORT"; return 0; fi
  pa_set_saved_port || printf '%s\n' "$PA_SET_DEFAULT_PORT"
}

# pa_set_save_port N: write the file in one step (a temporary file, then a rename). Refuses a link in its place.
pa_set_save_port() {
  local f t
  pa_set_port_check "$1" || return 1
  f="$(pa_set_port_file)"
  [ ! -L "$f" ] || { echo "pi-agent: $f is a link; not writing through it" >&2; return 1; }
  mkdir -p "$PI_AGENT_HOME" || return 1
  t="$f.tmp.$$"
  ( umask 022; printf '%s\n' "$1" > "$t" ) && mv -f "$t" "$f"
}

# ----------------------------------------------------------------------------------------------------- remote access ---
pa_set_remote_configured() {
  local f
  f="$(pa_set_remote_file)"
  [ -f "$f" ] && [ ! -L "$f" ] && [ "$(head -n 1 "$f" 2>/dev/null | tr -d ' \t\r')" = on ]
}

pa_set_mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1" 2>/dev/null; }

# pa_set_password_problem -> nothing when the password file can be used, else why not (one line). The file must be a
# regular file of this user, not a link, readable by nobody else, and hold at least PA_SET_PASSWORD_MIN characters.
pa_set_password_problem() {
  local f m n
  f="$(pa_set_password_file)"
  if [ ! -e "$f" ] && [ ! -L "$f" ]; then echo "no password is set (pi-agent remote password)"; return 0; fi
  if [ -L "$f" ] || [ ! -f "$f" ]; then echo "$f is not a regular file"; return 0; fi
  [ -O "$f" ] || { echo "$f does not belong to $(id -un)"; return 0; }
  m="$(pa_set_mode "$f")"
  case "$m" in 600|400) ;; *) echo "$f can be read by others (mode $m; chmod 600 it, or set the password again)"; return 0 ;; esac
  n="$(LC_ALL=C wc -c < "$f" | tr -d ' ')"
  [ "${n:-0}" -ge "$PA_SET_PASSWORD_MIN" ] || { echo "the saved password is shorter than $PA_SET_PASSWORD_MIN characters (set it again)"; return 0; }
  return 0
}

pa_set_read_password() { cat "$(pa_set_password_file)"; }

# pa_set_save_password: the password from stdin (first line only), in a file that is 0600 before the password is in it.
pa_set_save_password() {
  local f t pw
  IFS= read -r pw || [ -n "$pw" ] || return 1
  [ "${#pw}" -ge "$PA_SET_PASSWORD_MIN" ] || { echo "pi-agent: the password must have at least $PA_SET_PASSWORD_MIN characters" >&2; return 1; }
  f="$(pa_set_password_file)"
  [ ! -L "$f" ] || { echo "pi-agent: $f is a link; not writing through it" >&2; return 1; }
  mkdir -p "$PI_AGENT_HOME" || return 1
  t="$f.tmp.$$"
  rm -f "$t"
  ( umask 077; : > "$t" ) || return 1
  chmod 600 "$t" || { rm -f "$t"; return 1; }
  printf '%s' "$pw" > "$t" || { rm -f "$t"; return 1; }
  mv -f "$t" "$f"
}

# pa_set_version_ge A B: dotted versions, numeric parts first; with those equal, a pre-release (0.25.0-rc.1) comes before
# its release (0.25.0), as in SemVer. Build metadata (+...) is ignored; two pre-releases of one version count as equal.
pa_set_version_ge() {
  local a b i x y apre="" bpre=""
  a="${1%%+*}"; b="${2%%+*}"
  case "$a" in *-*) apre=1 ;; esac
  case "$b" in *-*) bpre=1 ;; esac
  a="${a%%-*}"; b="${b%%-*}"
  for i in 1 2 3; do
    x="$(printf '%s' "$a" | cut -d. -f"$i")"; y="$(printf '%s' "$b" | cut -d. -f"$i")"
    case "$x" in ''|*[!0-9]*) x=0 ;; esac
    case "$y" in ''|*[!0-9]*) y=0 ;; esac
    [ "$x" -gt "$y" ] && return 0
    [ "$x" -lt "$y" ] && return 1
  done
  if [ -n "$apre" ] && [ -z "$bpre" ]; then return 1; fi
  return 0
}

pa_set_piweb_version() {   # pa_set_piweb_version PIWEB_ROOT -> "0.25.0", or nothing
  sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*$/\1/p' "$1/package.json" 2>/dev/null | head -n 1
}

pa_set_os() {
  case "$(uname -s)" in
    Linux) if grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null; then echo wsl; else echo linux; fi ;;
    Darwin) echo macos ;;
    *) echo unknown ;;
  esac
}

# pa_set_can_write [--look] DIR [FILE...]: what upstream's app checks before it lets other devices in (canWrite): a file
# can be created in DIR, and each FILE that exists can be written. Pi Web rewrites its preview-mode secrets there at every
# start; a tree it cannot rewrite keeps the published secret, which skips the password. Without --look a probe file is
# created and removed (what `pi-agent remote on` and the start rely on); with --look nothing is written and the
# directory's own write and search permissions decide (`pi-agent remote status`, which only reads).
pa_set_can_write() {
  local look="" d p f
  if [ "${1:-}" = --look ]; then look=1; shift; fi
  d="$1"
  shift
  [ -d "$d" ] || return 1
  if [ -n "$look" ]; then
    [ -w "$d" ] && [ -x "$d" ] || return 1
  else
    p="$d/.pi-agent-write-probe-$$"
    ( : > "$p" ) 2>/dev/null || return 1
    rm -f "$p"
  fi
  for f in "$@"; do
    if [ -e "$d/$f" ] && [ ! -w "$d/$f" ]; then return 1; fi
  done
  return 0
}

# pa_set_remote_blockers PIWEB_ROOT [OS] [look]: why other devices may not connect here, one reason per line; nothing
# means they may. Checked by `pi-agent remote on` before it saves anything, and again by pi-web-start.sh at every start;
# "look" (pi-agent remote status) checks the same without writing anything (pa_set_can_write --look).
pa_set_remote_blockers() {
  local root="$1" os="${2:-$(pa_set_os)}" look="" v p
  [ "${3:-}" != look ] || look=--look
  if [ "$os" = wsl ]; then
    echo "this is WSL2: the first version of remote access in Pi Agent is localhost only on WSL2 (opening it to the network needs Windows administrator rights and mirrored networking or a port proxy, which are not supported yet)"
  fi
  v="$(pa_set_piweb_version "$root")"
  if [ -z "$v" ]; then
    echo "the Pi Web version of this install cannot be read ($root/package.json)"
  elif ! pa_set_version_ge "$v" "$PA_SET_REMOTE_MIN_PIWEB"; then
    echo "this install runs Pi Web $v; access from other devices needs Pi Web $PA_SET_REMOTE_MIN_PIWEB or later (Pi Agent 0.2.25 or later)"
  fi
  if ! pa_set_can_write $look "$root/.next" prerender-manifest.json; then
    echo "Pi Web cannot rewrite $root/.next, so it cannot replace its published preview-mode secret (which skips the password)"
  elif ! pa_set_can_write $look "$root/.next/server" preview-props.json; then
    echo "Pi Web cannot rewrite $root/.next/server, so it cannot replace its published preview-mode secret (which skips the password)"
  fi
  p="$(pa_set_password_problem)"
  [ -z "$p" ] || echo "$p"
  return 0
}

# The IPv4 addresses other devices may use (not loopback). Best effort; nothing when none can be found.
pa_set_lan_addresses() {
  local list=""
  if [ "$(uname -s)" = Darwin ]; then
    list="$(ifconfig 2>/dev/null | awk '/inet /{print $2}')"
  else
    list="$(hostname -I 2>/dev/null | tr ' ' '\n')"
    [ -n "$list" ] || list="$(ip -4 -o addr show 2>/dev/null | awk '{sub(/\/.*/,"",$4); print $4}')"
  fi
  printf '%s\n' "$list" | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | grep -v '^127\.' | awk '!seen[$0]++'
}

# ------------------------------------------------------------------------------------------------------ port in use ---
pa_set_node() {
  if [ -x "$PI_AGENT_HOME/node/bin/node" ]; then printf '%s\n' "$PI_AGENT_HOME/node/bin/node"
  else command -v node 2>/dev/null; fi
}

# pa_set_systemd_user_dir -> the folder of this user's own systemd units as the running systemd --user manager reads it,
# so that install.sh (which writes pi-web.service there) and `pi-agent port` (which edits it there) use the same file.
# systemd --user takes $XDG_CONFIG_HOME/systemd/user from ITS environment, which can differ from this shell's: its own
# search path (the UnitPath property) decides -- the first entry ending in /systemd/user outside /etc, /run, /usr and
# /lib, which is that folder. Without an answer from the manager: $XDG_CONFIG_HOME/systemd/user when XDG_CONFIG_HOME is an
# absolute path, else ~/.config/systemd/user.
pa_set_systemd_user_dir() {
  local want paths p
  case "${XDG_CONFIG_HOME:-}" in
    /*) want="$XDG_CONFIG_HOME/systemd/user" ;;
    *) want="${HOME:-}/.config/systemd/user" ;;
  esac
  paths="$(systemctl --user show -p UnitPath --value 2>/dev/null || true)"
  for p in $paths; do
    case "$p" in
      /etc/*|/run/*|/usr/*|/lib/*) ;;
      /*/systemd/user) printf '%s\n' "$p"; return 0 ;;
    esac
  done
  printf '%s\n' "$want"
}

# pa_set_port_answers PORT -> 0 when something on this machine accepts a connection on 127.0.0.1:PORT (Pi Web listens
# there with access from other devices off, and on every interface with it on).
pa_set_port_answers() {
  (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
}

# pa_set_port_in_use PORT [HOST] -> 0 when something holds the port (binding it as Pi Web would fails with EADDRINUSE),
# 1 when it is free. With no Node at hand, a connect to 127.0.0.1 decides (upstream's app does the same).
pa_set_port_in_use() {
  local port="$1" host="${2:-127.0.0.1}" node rc
  node="$(pa_set_node)"
  if [ -n "$node" ]; then
    rc=0
    "$node" -e '
      const net = require("net");
      const s = net.createServer();
      s.once("error", e => process.exit(e && e.code === "EADDRINUSE" ? 0 : 3));
      s.once("listening", () => s.close(() => process.exit(1)));
      s.listen(Number(process.argv[1]), process.argv[2]);
    ' "$port" "$host" 2>/dev/null || rc=$?
    case "$rc" in 0) return 0 ;; 1) return 1 ;; esac
  fi
  (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null
}

# ------------------------------------------------------------------------------------------- who listens on a port ---
# What runs, not what is saved (native 0.2.29): `pi-agent remote status` and `pi-agent remote on` read the listeners of
# the port from the system, the sources the menu apps use (the Ubuntu tray reads /proc/net/tcp, the Mac menu bar app
# lsof). No connection to a network address is made (on macOS 15 that would need the Local Network permission).
# "loopback" is 127.0.0.1 and ::1, where Pi Web listens; another 127.x address is reported as itself, like any other
# address of this machine: a listener there holds the port for every interface too (the tests stand in for a tailnet
# address with 127.0.0.2).

# pa_set_hex_address HEX -> "every", "loopback" or the address, for a local address of /proc/net/tcp (8 hex digits, the
# IPv4 address in host byte order) or /proc/net/tcp6 (32 hex digits, four 32-bit words in host byte order). Little-endian
# hosts only (x86-64, arm64: every platform of the kit).
pa_set_hex_address() {
  local h="$1"
  case "$h" in
    00000000|00000000000000000000000000000000) echo every; return 0 ;;
    00000000000000000000000001000000) echo loopback; return 0 ;;
    0000000000000000FFFF0000????????|0000000000000000ffff0000????????) h="${h#????????????????????????}" ;;
  esac
  if [ "${#h}" -eq 8 ]; then
    pa_set_classify_address "$((16#${h:6:2})).$((16#${h:4:2})).$((16#${h:2:2})).$((16#${h:0:2}))"
    return 0
  fi
  echo "an IPv6 address"
}

# pa_set_classify_address ADDR -> "every", "loopback" or ADDR, for an address as netstat or lsof print it.
pa_set_classify_address() {
  case "$1" in
    '*'|0.0.0.0|::|'[::]'|::0) echo every ;;
    127.0.0.1|::1|'[::1]'|::ffff:127.0.0.1|'[::ffff:127.0.0.1]'|*%lo0|*%lo) echo loopback ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# pa_set_port_listeners PORT -> one line per TCP listener of this machine on PORT, of every program and user the system
# shows: "every" (all interfaces: 0.0.0.0, ::, *), "loopback" (127.0.0.1, ::1) or another address of this machine (a
# tailnet address, where `tailscale serve` listens). Duplicates removed; nothing when nothing listens. Exit 2 when this
# machine's listeners cannot be read. Linux and WSL2: /proc/net/tcp and tcp6. macOS: netstat -an -p tcp (every user's
# sockets: Tailscale's extension runs as root), else lsof (this user's only).
pa_set_port_listeners() {
  local port="$1" f la st found="" out=""
  case "$port" in ''|*[!0-9]*) return 2 ;; esac
  case "$(uname -s)" in
    Linux)
      for f in /proc/net/tcp /proc/net/tcp6; do
        [ -r "$f" ] || continue
        found=1
        while read -r _ la _ st _; do
          [ "$st" = 0A ] || continue
          case "${la##*:}" in ''|*[!0-9A-Fa-f]*) continue ;; esac
          [ "$((16#${la##*:}))" = "$port" ] || continue
          out="$out$(pa_set_hex_address "${la%:*}")
"
        done < "$f"
      done
      [ -n "$found" ] || return 2 ;;
    Darwin)
      if command -v netstat > /dev/null 2>&1 && la="$(netstat -an -p tcp 2>/dev/null)"; then
        la="$(printf '%s\n' "$la" | awk -v p=".$port" '$1 ~ /^tcp/ && $6 == "LISTEN" && length($4) > length(p) && substr($4, length($4) - length(p) + 1) == p { print substr($4, 1, length($4) - length(p)) }')"
      elif [ -x /usr/sbin/lsof ]; then
        la="$(/usr/sbin/lsof -nP -iTCP:"$port" -sTCP:LISTEN -Fn 2>/dev/null || true)"
        la="$(printf '%s\n' "$la" | sed -n "s/^n\(.*\):$port\$/\1/p")"
      else
        return 2
      fi
      # One address per line, read as a line: "*" is never a pattern of the shell here.
      while IFS= read -r f; do
        [ -n "$f" ] || continue
        out="$out$(pa_set_classify_address "$f")
"
      done <<EOF_PA_LISTENERS
$la
EOF_PA_LISTENERS
      ;;
    *) return 2 ;;
  esac
  printf '%s' "$out" | awk 'NF && !seen[$0]++'
}

# pa_set_listen_scope PORT -> "every" (something listens on every interface: Pi Web with access from other devices),
# "loopback" (on 127.0.0.1 only), "none" (neither) or "unknown" (the listeners cannot be read). Another program on
# another address of this machine (pa_set_port_other_holders) does not count: Pi Web never listens on one address only.
pa_set_listen_scope() {
  local l rc=0
  l="$(pa_set_port_listeners "$1")" || rc=$?
  if [ "$rc" -ne 0 ]; then echo unknown; return 0; fi
  if printf '%s\n' "$l" | grep -qx every; then echo every
  elif printf '%s\n' "$l" | grep -qx loopback; then echo loopback
  else echo none; fi
}

# pa_set_port_other_holders PORT -> the other addresses of this machine on which some program listens on PORT, one per
# line (`tailscale serve` of the same port on the tailnet address, for instance). Nothing when there are none or when
# the listeners cannot be read.
pa_set_port_other_holders() {
  { pa_set_port_listeners "$1" 2>/dev/null || true; } | grep -vx -e every -e loopback || true
}

# pa_set_port_suggestion PORT -> the first free port of the next 20 (what upstream's app suggests), or nothing.
pa_set_port_suggestion() {
  local p=$(( $1 + 1 )) end=$(( $1 + 21 ))
  while [ "$p" -lt "$end" ] && [ "$p" -le 65535 ]; do
    if pa_set_port_check "$p" && ! pa_set_port_in_use "$p"; then printf '%s\n' "$p"; return 0; fi
    p=$((p + 1))
  done
  return 1
}

# pa_set_own_server_on PORT -> 0 when a Pi Web of THIS install records that it runs on PORT (Pi Web 0.25.0 writes
# <agent dir>/pi-web-run/<pid>.json while it runs) and that process is alive.
pa_set_own_server_on() {
  local dir rec pid
  dir="${PI_AGENT_DATA_DIR:-$PI_AGENT_HOME/data}/pi-web-run"
  [ -d "$dir" ] || return 1
  for rec in "$dir"/*.json; do
    [ -f "$rec" ] || continue
    grep -Eq "\"port\"[[:space:]]*:[[:space:]]*\"?$1\"?[,}[:space:]]" "$rec" 2>/dev/null || continue
    pid="$(basename "$rec" .json)"
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    kill -0 "$pid" 2>/dev/null && return 0
  done
  return 1
}

# ------------------------------------------------------------------------------------------------- tailnet name ---
# tailscale serve forwards a tailnet device's request to 127.0.0.1:PORT with the Host that device asked for, this
# machine's MagicDNS name (<machine>.<tailnet>.ts.net). Pi Web (proxy.ts, lib/request-security.ts) answers such a Host
# with 403 "Untrusted request", before its password check, unless the name is in PI_WEB_ALLOWED_HOSTS; loopback names and
# IP literals pass with access on. So with access from other devices on, pi-web-start.sh adds this machine's name there.
# With access off it sets PI_WEB_LOOPBACK_HOSTS_ONLY=1 (native 0.2.30): only localhost, 127.0.0.1 and [::1] pass.

# pa_set_tailscale_cli -> the tailscale command line tool, or nothing. On PATH, else (macOS) the app's own copy. Nothing
# on WSL2: access from other devices is never possible there, and a tailscale there would name another machine.
pa_set_tailscale_cli() {
  local c
  [ "$(pa_set_os)" != wsl ] || return 0
  c="$(command -v tailscale 2>/dev/null || true)"
  if [ -z "$c" ] && [ "$(uname -s)" = Darwin ] && [ -x /Applications/Tailscale.app/Contents/MacOS/Tailscale ]; then
    c=/Applications/Tailscale.app/Contents/MacOS/Tailscale
  fi
  [ -z "$c" ] || printf '%s\n' "$c"
}

# pa_set_tailscale_names -> this machine's MagicDNS name, lower case, without the trailing dot (Self.DNSName of
# `tailscale status --json`), or nothing: no tailscale, not logged in, no answer within 5 s, no node to read the JSON, or
# a name that is not a plain DNS name. Only reads; never changes tailscale's settings, never asks for sudo.
pa_set_tailscale_names() {
  local cli node out p i=0
  cli="$(pa_set_tailscale_cli)"; [ -n "$cli" ] || return 0
  node="$(pa_set_node)"; [ -n "$node" ] || return 0
  # Into a file, not a pipe: a child the tool leaves behind would hold a pipe open past the 5 s.
  out="$(mktemp "${TMPDIR:-/tmp}/pi-agent-tailscale.XXXXXX" 2>/dev/null)" || return 0
  "$cli" status --json > "$out" 2>/dev/null < /dev/null &
  p=$!
  while kill -0 "$p" 2>/dev/null; do
    [ "$i" -lt 50 ] || { kill "$p" 2>/dev/null; break; }
    sleep 0.1; i=$((i + 1))
  done
  wait "$p" 2>/dev/null || true
  "$node" -e '
    let t = ""; process.stdin.setEncoding("utf8");
    process.stdin.on("data", c => { t += c; });
    process.stdin.on("end", () => {
      try {
        const n = String((JSON.parse(t).Self || {}).DNSName || "").toLowerCase().replace(/\.$/, "");
        if (n.length <= 253 && /^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$/.test(n)) console.log(n);
      } catch {}
    });' < "$out" 2>/dev/null || true
  rm -f "$out"
}

# pa_set_join_hosts EXISTING NAME... -> EXISTING (a comma list, as PI_WEB_ALLOWED_HOSTS) with the NAMEs that are not in
# it yet appended, comma separated; nothing when both are empty.
pa_set_join_hosts() {
  local out="$1" n low; shift
  for n in "$@"; do
    [ -n "$n" ] || continue
    low="$(printf '%s' "$out" | tr '[:upper:]' '[:lower:]' | tr -d ' \t')"
    case ",$low," in *",$n,"*) ;; *) out="${out:+$out,}$n" ;; esac
  done
  printf '%s\n' "$out"
}

# pa_set_serve_off_hint PORT -> how to turn off what tailscale serve does with PORT (one line). With access from other
# devices off, Pi Web has no password; upstream lets any IP literal through its Host check (proxy.ts, by design), and
# 0.2.29 handed Pi Web out WITHOUT a password to a device that opened http://<tailnet IP>:PORT, where tailscale serve of
# that port listens and forwards to 127.0.0.1:PORT. From 0.2.30 the start sets PI_WEB_LOOPBACK_HOSTS_ONLY=1 then (the
# combined adapter: only localhost, 127.0.0.1 and [::1] as the Host, nothing forwarded from another address), and that
# device gets 403; a plain TCP forward can still carry a request that names localhost. The hint says how to stop that
# serve. Only text: Pi Agent never changes tailscale's settings.
pa_set_serve_off_hint() {
  printf '%s\n' "turn that serve off: tailscale serve reset (it ends every tailscale serve of this machine; tailscale serve status lists them, and the --http=$1 / --https=$1 / --tcp=$1 form the serve was made with, followed by off, ends only that port), or turn access on (pi-agent remote on) to require the password"
}

# pa_set_web_curl ARGS...: curl to this install's Pi Web, with its password (Basic auth, user "pi") when other devices
# may connect. The password goes to curl on stdin as a config line, never on its command line.
pa_set_web_curl() {
  local pw
  if pa_set_remote_configured && [ -z "$(pa_set_password_problem)" ]; then
    pw="$(pa_set_read_password | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"
    printf 'user = "pi:%s"\n' "$pw" | curl -K - "$@"
  else
    curl "$@"
  fi
}
