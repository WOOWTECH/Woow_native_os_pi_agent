#!/bin/bash
# Native entrypoint for pi-web. Replaces the container's s6 run + pi-web-start.sh.
# Sourced env scopes HOME/data to the install root; no root, no s6, no nginx.
set -euo pipefail
exec 2>&1

SELF="$(cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" && pwd)"
: "${PI_AGENT_HOME:=$(dirname "$SELF")}"
export PI_AGENT_HOME
# shellcheck source=/dev/null
. "${PI_AGENT_HOME}/bin/pi-agent-env.sh"

DATA_DIR="${PI_AGENT_DATA_DIR}"
log() { printf '[pi-web] %s\n' "$*"; }

# `pi-web-start.sh --omnigent-patches` runs only the step that patches Omnigent (the block below) and exits 0;
# `pi-web-start.sh --no-omnigent-patches` runs the start without it. The Linux unit (install.sh, stage service) runs the
# first as its ExecStartPre= and the second as its ExecStart=: systemd counts the Type=simple pi-web.service as started
# as soon as ExecStart= is forked, and starts woow-native-connection.service, which starts the host, at that moment --
# never before ExecStartPre= has ended. So on Linux the step runs once at every start of the unit, and before anything
# can start the host from the files it writes. Without an argument (launchd on a Mac, `pi-agent start` where there is
# no systemd, a unit that an older installer wrote) the start runs the step itself, as every release before did. Any
# other argument is ignored, as before.
PA_OMNIGENT_PATCHES=run
case "${1:-}" in
  --omnigent-patches) PA_OMNIGENT_PATCHES=only ;;
  --no-omnigent-patches) PA_OMNIGENT_PATCHES=skip ;;
esac

mkdir -p "${DATA_DIR}/sessions" "${DATA_DIR}/skills" "${HOME}" "${PI_AGENT_HOME}/logs"

# Patch the omnigent the plugin installed (docs/OMNIGENT-PATCHES.md). The kit's Omnigent patches --
#   omnigent-model-options-patch.py     Pi's picker asks `pi --list-models`, so models a gateway declares in
#                                       models.json appear (docs/OPERATIONS-GOTCHAS.md section 21)
#   omnigent-agy-onboarding-patch.py    an unfinished agy first run no longer stops every Antigravity conversation
#                                       at agy's wizard (section 24)
#   omnigent-agy-model-switch-patch.py  the host lists agy's models and switches an Antigravity conversation's model
#   omnigent-agy-rpc-port-patch.py      a conversation finds its own agy port (no early or wrong scan of the host)
#   omnigent-agy-instructions-patch.py  an agent's instructions reach agy as an always-on rule
# -- are applied by ONE step, omnigent-apply-patches.py. It holds the list and the order; its header has the contract
# of a patch and how to add one, so adding a patch does not touch this script.
# They have to be on disk BEFORE the host starts: a host and its runners load the modules once and keep them for their
# whole life, and changing files under a running host makes its runner zygote refuse to fork. So the step leaves a
# patch that a running host cannot use yet for the next start (macOS: the host survives a restart of Pi Web; on Linux
# it died with the service). Idempotent, version-gated, and it never fails the start. The Linux unit runs this block
# as its ExecStartPre= and the rest as its ExecStart= (`--omnigent-patches`, `--no-omnigent-patches`, above), so that
# it has ended before the host can start.
#
# It runs under the omnigent tool's OWN interpreter -- the one that imports the patched modules -- not `python3`. On
# a Mac without the Command Line Tools, /usr/bin/python3 is an installer stub that pops a dialog and fails, and this
# runs on every service start. Until the plugin has installed omnigent there is nothing to patch, so no tool
# interpreter simply means skip.
if [ "$PA_OMNIGENT_PATCHES" = skip ]; then
  log "the Omnigent patch step ran before this start, as the unit's ExecStartPre="
else
# omnigent-patches: begin
if [ -f "${PI_AGENT_HOME}/bin/omnigent-apply-patches.py" ]; then
  PY="${PI_AGENT_HOME}/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  if [ -x "$PY" ]; then
    "$PY" "${PI_AGENT_HOME}/bin/omnigent-apply-patches.py" \
      --tool-dir "${PI_AGENT_HOME}/data/omnigent-plugin/uv/tools/omnigent" 2>&1 \
      | while IFS= read -r line; do log "$line"; done || true
  fi
fi
# omnigent-patches: end
fi
if [ "$PA_OMNIGENT_PATCHES" = only ]; then exit 0; fi

# Credential file modes (defence in depth; the plaintext key problem is upstream).
for f in models.json models-store.json auth.json; do
  [ -f "${DATA_DIR}/${f}" ] && chmod 600 "${DATA_DIR}/${f}" || true
done

# Skills path bridge: pi-web reads ${PI_CODING_AGENT_DIR}/skills, the skills CLI
# writes $HOME/.pi/agent/skills. Link them (migrating a real dir if present).
AGENT_SKILLS_DIR="${HOME}/.pi/agent/skills"
mkdir -p "$(dirname "${AGENT_SKILLS_DIR}")"
if [ -d "${AGENT_SKILLS_DIR}" ] && [ ! -L "${AGENT_SKILLS_DIR}" ]; then
  log "migrating existing skills into ${DATA_DIR}/skills"
  cp -an "${AGENT_SKILLS_DIR}/." "${DATA_DIR}/skills/" 2>/dev/null || true
  rm -rf "${AGENT_SKILLS_DIR}"
fi
[ -e "${AGENT_SKILLS_DIR}" ] || ln -sfn "${DATA_DIR}/skills" "${AGENT_SKILLS_DIR}"

# Ensure the Omnigent + Paseo plugins are registered as pi extensions so their
# settings tabs are enabled (self-heal on a fresh data dir; respect an existing file).
if [ ! -f "${DATA_DIR}/settings.json" ] && [ -d "${PI_AGENT_HOME}/plugins/pi-omnigent-plugin" ]; then
  printf '{"packages":["%s","%s"]}\n' \
    "${PI_AGENT_HOME}/plugins/pi-omnigent-plugin" "${PI_AGENT_HOME}/plugins/pi-paseo-plugin" > "${DATA_DIR}/settings.json"
  log "registered Omnigent + Paseo plugins in settings.json"
fi

# Shared MCP/skills sync (what the claude/codex wrappers also run before launch).
"${PI_AGENT_HOME}/node/bin/node" "${PI_AGENT_HOME}/bin/pi-agent-share-state.mjs" >/dev/null 2>&1 \
  || log "shared MCP/skills sync skipped"

# Port and access from other devices (native 0.2.26, docs/DESKTOP-CONTROLS.md): the settings of `pi-agent port` and
# `pi-agent remote`, read from the files pi-agent-settings.sh names. Without that file (an install half-way through an
# upgrade) the start behaves as before 0.2.26: PI_WEB_PORT or 30141, and never other devices.
PA_SETTINGS=""
if [ -f "${PI_AGENT_HOME}/bin/pi-agent-settings.sh" ]; then
  # shellcheck source=/dev/null
  . "${PI_AGENT_HOME}/bin/pi-agent-settings.sh" && PA_SETTINGS=1
fi
if [ -n "$PA_SETTINGS" ]; then
  if [ -z "${PI_WEB_PORT:-}" ] && [ -e "$(pa_set_port_file)" ] && ! pa_set_saved_port >/dev/null; then
    log "WARN: $(pa_set_port_file) holds no port Pi Web can use; using ${PA_SET_DEFAULT_PORT} (set one with: pi-agent port <N>)"
  fi
  export PORT="$(pa_set_web_port)"
else
  export PORT="${PI_WEB_PORT:-30141}"
fi
export PI_WEB_NO_OPEN=1
export LOG_LEVEL="${LOG_LEVEL:-info}"

# Session home on macOS (docs/SESSION-HOME.md, docs/MACOS-CUTOVER.md). Linux gets
# PI_AGENT_SESSION_HOME from a systemd drop-in; launchd has no such thing, so the
# state file `pi-agent-session-home enable` writes is the switch: REAL_HOME= is the
# home the sessions should run with, HOST_PATH= (a cutover only) the PATH the
# replaced launchd host had, whose directories -- the user's own tools -- are
# appended AFTER ours so the wrappers above still win. Darwin only, so Linux,
# whose drop-in sets the same variable, behaves exactly as before.
if [ "$(uname -s)" = Darwin ] && [ -f "${PI_AGENT_HOME}/session-home.state" ]; then
  if [ -z "${PI_AGENT_SESSION_HOME:-}" ]; then
    _pa_sh="$(sed -n 's/^REAL_HOME=//p' "${PI_AGENT_HOME}/session-home.state" | head -1)"
    if [ -n "$_pa_sh" ] && [ -d "$_pa_sh" ]; then export PI_AGENT_SESSION_HOME="$_pa_sh"; fi
    unset _pa_sh
  fi
  _pa_hp="$(sed -n 's/^HOST_PATH=//p' "${PI_AGENT_HOME}/session-home.state" | head -1)"
  if [ -n "$_pa_hp" ]; then
    _pa_ifs="$IFS"; IFS=:
    for _pa_d in $_pa_hp; do
      if [ -n "$_pa_d" ] && [ -d "$_pa_d" ]; then
        case ":${PATH}:" in *":${_pa_d}:"*) ;; *) PATH="${PATH}:${_pa_d}" ;; esac
      fi
    done
    IFS="$_pa_ifs"; export PATH
    unset _pa_d _pa_ifs
  fi
  unset _pa_hp
fi

# Session home (docs/SESSION-HOME.md): teach the plugin to start the Omnigent
# host with PI_AGENT_SESSION_HOME as its HOME. Inert while that variable is
# unset, so -- like the patch above -- it is applied on every start, which also
# survives a plugin re-extract.
if [ -f "${PI_AGENT_HOME}/bin/omnigent-plugin-session-home-patch.mjs" ]; then
  "${PI_AGENT_HOME}/node/bin/node" "${PI_AGENT_HOME}/bin/omnigent-plugin-session-home-patch.mjs" \
    "${PI_AGENT_HOME}/plugins/pi-omnigent-plugin" 2>&1 \
    | while IFS= read -r line; do log "$line"; done || true
fi
if [ -n "${PI_AGENT_SESSION_HOME:-}" ]; then
  log "session home: Omnigent sessions run with HOME=${PI_AGENT_SESSION_HOME}"
fi

# Host-name guard (docs/OPERATIONS-GOTCHAS.md section 13): the plugin refuses to
# start a host under a name another host of the account already holds. Applied on
# every start, like the patches above, so a plugin tree that was re-extracted
# outside install.sh is covered again at once. Idempotent, version-gated, and it
# never fails the start; a skipped patch is logged with a WARN: prefix.
if [ -f "${PI_AGENT_HOME}/bin/omnigent-plugin-host-name-guard-patch.mjs" ]; then
  "${PI_AGENT_HOME}/node/bin/node" "${PI_AGENT_HOME}/bin/omnigent-plugin-host-name-guard-patch.mjs" \
    "${PI_AGENT_HOME}/plugins/pi-omnigent-plugin" 2>&1 \
    | while IFS= read -r line; do log "$line"; done || true
fi

# Pi model-options hook (docs/OPERATIONS-GOTCHAS.md section 21): the plugin patches the omnigent it
# installs, right after installing it -- before any host can start from it, which the step above cannot
# do on a fresh install (the plugin installs omnigent after this script has run). Applied on every start,
# like the patches above, so a plugin tree re-extracted outside install.sh is covered at once.
# Idempotent, version-gated, and it never fails the start.
if [ -f "${PI_AGENT_HOME}/bin/omnigent-plugin-model-options-hook-patch.mjs" ]; then
  "${PI_AGENT_HOME}/node/bin/node" "${PI_AGENT_HOME}/bin/omnigent-plugin-model-options-hook-patch.mjs" \
    "${PI_AGENT_HOME}/plugins/pi-omnigent-plugin" 2>&1 \
    | while IFS= read -r line; do log "$line"; done || true
fi

# Ensure the Omnigent host launcher shim is installed (self-heal). It lets the
# Omnigent host manager boot together with pi-web, which is what makes the
# connected engines get models + pass verification. Needs a real pi-web on PATH
# (installed by the wire stage at ${PI_AGENT_HOME}/bin/pi-web).
if [ ! -x "${HOME}/.local/bin/pi-web" ] \
   && [ -x "${PI_AGENT_HOME}/bin/pi-web" ] \
   && [ -f "${PI_AGENT_HOME}/plugins/pi-omnigent-plugin/bin/cli.mjs" ]; then
  "${PI_AGENT_HOME}/node/bin/node" "${PI_AGENT_HOME}/plugins/pi-omnigent-plugin/bin/cli.mjs" install-host >/dev/null 2>&1 \
    && log "installed Omnigent host launcher shim" || true
fi

# Fresh preview-mode secrets for the Pi Web tree (docs/OPERATIONS-GOTCHAS.md section 23).
# A request with `x-prerender-revalidate: <previewModeId>` skips ALL of pi-web's middleware -- the
# password gate and the Host/Origin checks -- and the id is baked into every published pi-web
# tree, this install's included (Next >= 16.4 reads it from .next/server/preview-props.json).
# So the id is replaced before EVERY start, on both launch paths below: the Omnigent launcher
# shim and the direct start serve the same tree, the one found here. The artifact itself is a
# pinned, hash-bound build and stays as it is. Pi Web 0.25.0 (native 0.2.25 to 0.2.29) rotated
# the same two files itself, in bin/pi-web.js right before it started Next (upstream 0f36ef55).
# Pi Web 0.26.1 (native 0.2.30) no longer does; bin/pi-web.js starts Next through
# bin/next-server.js, which drops the x-prerender-revalidate header (upstream #2381). This helper
# stays as a second, independent guard (tests/pi-web-preview-live.mjs).
#
# Fail closed, with no switch to turn it off: a server that came up with the published id
# would be an open door, so when the secrets cannot be rotated nothing is started. Success
# means the helper exited 0 AND said so; a helper that exits 0 in silence did not do its job.
PIWEB_JS="${PI_AGENT_HOME}/piweb/lib/node_modules/@agegr/pi-web/bin/pi-web.js"
[ -f "${PIWEB_JS}" ] || PIWEB_JS="$(find "${PI_AGENT_HOME}/piweb" -path '*@agegr/pi-web/bin/pi-web.js' -print -quit 2>/dev/null || true)"
[ -f "${PIWEB_JS}" ] || { echo "pi-web: cannot find pi-web.js under ${PI_AGENT_HOME}/piweb" >&2; exit 127; }
PIWEB_ROOT="$(dirname "$(dirname "${PIWEB_JS}")")"

# Who may connect. Off (the default): loopback only, as upstream's app does -- a non-loopback PI_WEB_HOSTNAME from the
# environment is replaced by 127.0.0.1, and the kit's password file is not read (a PI_WEB_PASSWORD given to this script
# explicitly is still passed on: it only adds a login on this machine). On (`pi-agent remote on`): every interface
# (0.0.0.0) behind the password of the 0600 file, and only while every condition holds at this start -- not WSL2, Pi Web
# 0.25.0 or later, .next and .next/server writable (else Pi Web could not replace its published preview-mode secret, which
# skips the password), a usable password. A condition that fails is logged and the start goes on on loopback only.
case "${PI_WEB_HOSTNAME:-127.0.0.1}" in
  127.0.0.1|localhost|::1|"[::1]") export PI_WEB_HOSTNAME="${PI_WEB_HOSTNAME:-127.0.0.1}" ;;
  *) log "PI_WEB_HOSTNAME=${PI_WEB_HOSTNAME} from the environment is not used: other devices are let in only with pi-agent remote on (docs/DESKTOP-CONTROLS.md); listening on 127.0.0.1"
     export PI_WEB_HOSTNAME=127.0.0.1 ;;
esac
tailnet_names=""
remote_effective=""
if [ -n "$PA_SETTINGS" ] && pa_set_remote_configured; then
  remote_blockers="$(pa_set_remote_blockers "${PIWEB_ROOT}")"
  if [ -z "${remote_blockers}" ] && PI_WEB_PASSWORD="$(pa_set_read_password)" && [ -n "${PI_WEB_PASSWORD}" ]; then
    export PI_WEB_PASSWORD PI_WEB_HOSTNAME=0.0.0.0
    remote_effective=1
    log "access from other devices is on: listening on every interface, every browser needs the password (pi-agent remote off turns it off)"
    # The tailnet name (native 0.2.29): tailscale serve, and a tailnet device that opens http://<name>.ts.net:PORT,
    # send this machine's MagicDNS name as the Host; Pi Web refuses a name it was not given with 403 "Untrusted request",
    # before the password. Only with access on, so the name meets the password; with access off it stays refused.
    tailnet_names="$(pa_set_tailscale_names)"
    if [ -n "${tailnet_names}" ]; then
      # shellcheck disable=SC2086 # one name per line, plain DNS names
      PI_WEB_ALLOWED_HOSTS="$(pa_set_join_hosts "${PI_WEB_ALLOWED_HOSTS:-}" ${tailnet_names})"
      export PI_WEB_ALLOWED_HOSTS
      log "this machine's tailnet name is allowed as a Host (PI_WEB_ALLOWED_HOSTS): $(printf '%s' "${tailnet_names}" | tr '\n' ' ') -- tailnet devices that open it, through tailscale serve too, sign in with the password"
    fi
  else
    unset PI_WEB_PASSWORD
    export PI_WEB_HOSTNAME=127.0.0.1
    printf '%s\n' "${remote_blockers:-the password file could not be read}" | while IFS= read -r line; do
      log "WARN: access from other devices is on in the settings but not possible here: ${line}"
    done
    log "WARN: listening on 127.0.0.1 only (pi-agent remote status)"
  fi
  unset remote_blockers
fi
# Access off (or on in the settings but not possible here): no password, so no name beyond loopback and IP literals
# (native 0.2.29). A PI_WEB_ALLOWED_HOSTS from the service environment -- a ts.net or custom name -- would let what is
# sent under that name, through tailscale serve or a proxy, into Pi Web WITHOUT a password; it is dropped, as a
# non-loopback PI_WEB_HOSTNAME is above, and is used (with this machine's tailnet name appended) only with access on.
if [ -z "${remote_effective}" ] && [ -n "${PI_WEB_ALLOWED_HOSTS:-}" ]; then
  log "PI_WEB_ALLOWED_HOSTS=${PI_WEB_ALLOWED_HOSTS} from the environment is not used: with access from other devices off there is no password, so Pi Web allows no other names (pi-agent remote on uses it, behind the password; docs/DESKTOP-CONTROLS.md)"
fi
[ -n "${remote_effective}" ] || unset PI_WEB_ALLOWED_HOSTS
# ...and only this machine's own names (native 0.2.30). Upstream's Pi Web lets every IP literal through its Host check,
# so another program that listens on a network address of this machine at Pi Web's port -- tailscale serve of that port
# on the tailnet address -- and forwards to 127.0.0.1:PORT handed Pi Web out WITHOUT a password to a device that named
# that address in the URL (0.2.29 only warned). PI_WEB_LOOPBACK_HOSTS_ONLY=1, which the combined adapter (Omnigent plugin 0.3.53) adds to
# lib/request-security.ts, makes Pi Web accept only localhost, 127.0.0.1 and [::1] (any port) as the Host, and no request
# whose X-Forwarded-For names another address; everything else gets 403 "Untrusted request", as a name it was not given
# does. With access on it is not set (the password guards every name, as before), and a value from the environment is
# dropped. A raw TCP forward (tailscale serve --tcp, ssh -L, socat) carries no Host of its own and no X-Forwarded-For: a
# client that sends one of this machine's names through it still gets in, so the start still warns about such a program.
# A reverse proxy here that serves other devices and names them in X-Forwarded-For gets 403 too (turn access on).
if [ -z "${remote_effective}" ]; then
  export PI_WEB_LOOPBACK_HOSTS_ONLY=1
else
  unset PI_WEB_LOOPBACK_HOSTS_ONLY
fi
if [ -z "${remote_effective}" ] && [ -n "$PA_SETTINGS" ]; then
  pa_set_port_other_holders "${PORT}" | while IFS= read -r _pa_a; do
    [ -n "${_pa_a}" ] || continue
    log "WARN: another program listens on ${_pa_a}:${PORT} (for example tailscale serve). If it forwards to 127.0.0.1:${PORT}, Pi Web refuses what it forwards with 403 \"Untrusted request\": access from other devices is off, so Pi Web accepts only this machine's own names (localhost, 127.0.0.1, [::1]), and a device that opens http://${_pa_a}:${PORT} gets that 403. A plain TCP forward (tailscale serve --tcp=${PORT}; ssh -L or socat to 127.0.0.1:${PORT} too) can still carry a request that names localhost into Pi Web WITHOUT a password: do not keep one to this port while access is off (end it, or turn access on). $(pa_set_serve_off_hint "${PORT}")"
  done
fi

# The port, before anything a second start must not do (the preview-mode rotation below rewrites the .next of the tree
# a running server uses). Pi Web 0.25.0 exits 1 when its port is taken, and the unit (Restart=on-failure) and launchd
# (KeepAlive) would start it again without end -- for instance next to upstream's Pi Web desktop app, which also uses
# 30141. So: up to 15 s for a server that is going down to let go, then a plain message and exit 75, which the Linux unit
# does not restart (RestartPreventExitStatus=75). launchd restarts every exit, so there the message comes once a minute.
# (PI_AGENT_PORT_WAIT_S, default 15 seconds, is that wait; the tests shorten it.)
if [ -n "$PA_SETTINGS" ] && pa_set_port_in_use "${PORT}" "${PI_WEB_HOSTNAME}"; then
  _pa_i=0
  case "${PI_AGENT_PORT_WAIT_S:-15}" in ''|*[!0-9]*) _pa_wait=15 ;; *) _pa_wait="${PI_AGENT_PORT_WAIT_S:-15}" ;; esac
  while [ "$_pa_i" -lt "$_pa_wait" ]; do
    sleep 1; _pa_i=$((_pa_i + 1))
    pa_set_port_in_use "${PORT}" "${PI_WEB_HOSTNAME}" || break
  done
  # Access from other devices on, every interface taken but 127.0.0.1 free: another program holds the port on a network
  # address only -- `tailscale serve` of the same port on the tailnet address (a real Mac, 2026-12-28; on macOS a
  # listener of another user, like Tailscale's root extension, blocks 0.0.0.0). Loopback only and a WARN, never no Pi Web
  # at all -- but, unlike a failed condition above, WITH the password (native 0.2.29): every condition of access from
  # other devices holds, and `tailscale serve` forwards its tailnet address to 127.0.0.1:PORT, so without the password
  # every device of the tailnet would get Pi Web without one, while the user turned access on with a password.
  if [ "${PI_WEB_HOSTNAME}" = 0.0.0.0 ] && pa_set_port_in_use "${PORT}" 0.0.0.0 \
     && ! pa_set_port_in_use "${PORT}" 127.0.0.1 && ! pa_set_own_server_on "${PORT}"; then
    log "WARN: access from other devices is on in the settings but not possible here: another program holds port ${PORT} on a network address of this machine (for example tailscale serve on the same port), so Pi Web cannot listen on every interface"
    if [ -n "${tailnet_names:-}" ]; then
      log "WARN: listening on 127.0.0.1 only, and still behind the password of pi-agent remote: tailscale serve forwards the tailnet to 127.0.0.1:${PORT}, and its devices that open this machine's tailnet name sign in with that password (pi-agent remote status)"
    else
      log "WARN: listening on 127.0.0.1 only, and still behind the password of pi-agent remote: tailscale serve forwards the tailnet to 127.0.0.1:${PORT}, but no tailscale name of this machine was found, so Pi Web refuses what it forwards under a ts.net name with 403 \"Untrusted request\"; a tailnet IP address in the URL meets the password (pi-agent remote status)"
    fi
    log "WARN: to let other devices in directly, give Pi Web another port (pi-agent port <N>) or move that program off port ${PORT}"
    export PI_WEB_HOSTNAME=127.0.0.1
  fi
  if pa_set_port_in_use "${PORT}" "${PI_WEB_HOSTNAME}"; then
    if pa_set_own_server_on "${PORT}"; then
      log "refusing to start: a Pi Web of this install already runs on port ${PORT} (pi-agent status)"
    else
      log "refusing to start: port ${PORT} is already used by another program (for example the Pi Web desktop app, which also uses 30141). Give Pi Agent another port with: pi-agent port <N>, or quit that program"
    fi
    [ "$(uname -s)" != Darwin ] || sleep 60
    exit "${PA_SET_PORT_BUSY_EXIT}"
  fi
  unset _pa_i _pa_wait
fi
ROTATE_HELPER="${PI_AGENT_HOME}/bin/pi-web-rotate-preview.mjs"
if [ ! -f "${ROTATE_HELPER}" ]; then
  log "refusing to start: pi-web-rotate-preview.mjs is missing from this install's bin directory, so the preview-mode secrets cannot be rotated (run the installer again; docs/OPERATIONS-GOTCHAS.md section 23)"
  exit 1
fi
rotate_rc=0
rotate_out="$("${PI_AGENT_HOME}/node/bin/node" "${ROTATE_HELPER}" "${PIWEB_ROOT}" 2>&1)" || rotate_rc=$?
# Only the helper's own line is ever logged: a fixed phrase and an error code, never a path or file content. Anything
# else the run printed -- a Node warning, a shell error that names the install's node -- is left out.
rotate_line="$(printf '%s\n' "${rotate_out}" | grep '^pi-web-rotate-preview: ' | tail -n 1 || true)"
case "${rotate_line}" in
  "pi-web-rotate-preview: rotated "*) rotate_said_so=1 ;;
  *) rotate_said_so=0 ;;
esac
if [ "${rotate_rc}" -ne 0 ] || [ "${rotate_said_so}" -ne 1 ]; then
  log "refusing to start: the preview-mode secrets could not be rotated (helper exit ${rotate_rc}): ${rotate_line:-no message from the helper} (docs/OPERATIONS-GOTCHAS.md section 23)"
  exit 1
fi
log "${rotate_line}"

cd "${HOME}"
# Prefer launching pi-web THROUGH the Omnigent launcher shim (boots the host
# manager); fall back to launching pi-web directly if the shim isn't present.
# The shim is invoked by absolute path below. Keep native wrappers ahead of
# scoped user tools for the host and its sessions; retain the latter as fallback.
export PATH="${PI_AGENT_HOME}/bin:${HOME}/.local/bin:${PATH}"
if [ -x "${HOME}/.local/bin/pi-web" ]; then
  log "starting pi-web via Omnigent launcher on ${PI_WEB_HOSTNAME}:${PORT} (data ${PI_CODING_AGENT_DIR})"
  exec "${HOME}/.local/bin/pi-web"
fi
log "starting pi-web directly on ${PI_WEB_HOSTNAME}:${PORT} (data ${PI_CODING_AGENT_DIR})"
exec "${PI_AGENT_HOME}/node/bin/node" "${PIWEB_JS}"
