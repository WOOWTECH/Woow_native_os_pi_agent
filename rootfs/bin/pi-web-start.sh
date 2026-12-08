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

mkdir -p "${DATA_DIR}/sessions" "${DATA_DIR}/skills" "${HOME}" "${PI_AGENT_HOME}/logs"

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

export PI_WEB_HOSTNAME="${PI_WEB_HOSTNAME:-127.0.0.1}"
export PI_WEB_NO_OPEN=1
export PORT="${PI_WEB_PORT:-30141}"
export LOG_LEVEL="${LOG_LEVEL:-info}"

# Teach Omnigent's Pi model picker about gateways configured in models.json.
# Upstream 0.16.0 answers an own-login Pi from auth.json INTERSECT
# models-store.json; Pi writes that store only for providers it refreshes over
# the network, so a compatible endpoint (LiteLLM, Ollama, vLLM) declared in
# models.json is in neither file and the picker comes up empty. The patch
# routes that case to `pi --list-models`. It must run BEFORE the host manager
# boots, because the manager holds the module in memory for its whole life.
# Idempotent, version-gated, and it never fails the start.
#
# It runs under the omnigent tool's OWN interpreter -- the one that imports the
# patched module -- not `python3`. On a Mac without the Command Line Tools,
# /usr/bin/python3 is an installer stub that pops a dialog and fails, and this
# runs on every service start. Until the plugin has installed omnigent there is
# nothing to patch, so no tool interpreter simply means skip.
if [ -f "${PI_AGENT_HOME}/bin/omnigent-model-options-patch.py" ]; then
  PY="${PI_AGENT_HOME}/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  if [ -x "$PY" ]; then
    "$PY" "${PI_AGENT_HOME}/bin/omnigent-model-options-patch.py" \
      --tool-dir "${PI_AGENT_HOME}/data/omnigent-plugin/uv/tools/omnigent" 2>&1 \
      | while IFS= read -r line; do log "$line"; done || true
  fi
fi

# Antigravity first-run marker (docs/OPERATIONS-GOTCHAS.md section 24). agy writes
# ~/.gemini/antigravity-cli/cache/onboarding.json, every flag false, as soon as its first-run
# wizard starts; Omnigent copies that file into each conversation's isolated Gemini dir, so agy
# opens its wizard in every conversation and the first message never arrives. The patch reuses
# the real marker only when agy recorded onboarding as complete, and writes Omnigent's own
# complete marker otherwise. The seeding runs in a per-session process, so a host restart is not
# needed. Same conditions as the block above: the omnigent tool's own interpreter, idempotent,
# version-gated, and it never fails the start.
# agy-onboarding-patch: begin
if [ -f "${PI_AGENT_HOME}/bin/omnigent-agy-onboarding-patch.py" ]; then
  PY="${PI_AGENT_HOME}/data/omnigent-plugin/uv/tools/omnigent/bin/python"
  if [ -x "$PY" ]; then
    "$PY" "${PI_AGENT_HOME}/bin/omnigent-agy-onboarding-patch.py" \
      --tool-dir "${PI_AGENT_HOME}/data/omnigent-plugin/uv/tools/omnigent" 2>&1 \
      | while IFS= read -r line; do log "$line"; done || true
  fi
fi
# agy-onboarding-patch: end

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
# tree, this install's included (Next 16.4 reads it from .next/server/preview-props.json, which
# pi-web 0.10.0 never rotates). So the id is replaced before EVERY start, on both launch paths
# below: the Omnigent launcher shim and the direct start serve the same tree, the one found
# here. The artifact itself is a pinned, hash-bound build and stays as it is.
#
# Fail closed, with no switch to turn it off: a server that came up with the published id
# would be an open door, so when the secrets cannot be rotated nothing is started. Success
# means the helper exited 0 AND said so; a helper that exits 0 in silence did not do its job.
PIWEB_JS="${PI_AGENT_HOME}/piweb/lib/node_modules/@agegr/pi-web/bin/pi-web.js"
[ -f "${PIWEB_JS}" ] || PIWEB_JS="$(find "${PI_AGENT_HOME}/piweb" -path '*@agegr/pi-web/bin/pi-web.js' -print -quit 2>/dev/null || true)"
[ -f "${PIWEB_JS}" ] || { echo "pi-web: cannot find pi-web.js under ${PI_AGENT_HOME}/piweb" >&2; exit 127; }
PIWEB_ROOT="$(dirname "$(dirname "${PIWEB_JS}")")"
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
