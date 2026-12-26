# Native shared environment for the Woow Pi Agent.
#
# Sourced (not executed) by pi-web-start.sh and the pi/claude/codex wrappers.
# It applies ONLY within processes that source it, so — unlike the container
# original — it never rewrites the interactive user's real HOME.
#
# The caller must export PI_AGENT_HOME before sourcing (the wrappers derive it
# from their own location).

: "${PI_AGENT_HOME:?PI_AGENT_HOME must be set before sourcing pi-agent-env.sh}"
: "${PI_AGENT_DATA_DIR:=${PI_AGENT_HOME}/data}"
export PI_AGENT_HOME PI_AGENT_DATA_DIR

# The pi coding agent stores skills, sessions, models.json and auth.json here.
export PI_CODING_AGENT_DIR="${PI_AGENT_DATA_DIR}"
# Scoped HOME so the agent's per-session worktrees and the shared claude/codex
# state land under the install root, not the user's real home.
export HOME="${PI_AGENT_HOME}/home"

export PI_TELEMETRY="${PI_TELEMETRY:-0}"
export PI_SKIP_VERSION_CHECK="${PI_SKIP_VERSION_CHECK:-1}"
# Pi Web's own "a newer version is available" notice (app/api/app-update/route.ts reads PI_WEB_SKIP_VERSION_CHECK; the
# variable above is the Pi CLI's). Its link says `npm install -g @agegr/pi-web@latest`, which does not update this
# install: Pi Web is built and pinned by the installer and updated with a Pi Agent release (the pi-web wrapper refuses
# `pi-web update` for the same reason). An explicit value wins, as above.
export PI_WEB_SKIP_VERSION_CHECK="${PI_WEB_SKIP_VERSION_CHECK:-1}"

# Claude Code's auto-updater, off. In long-lived interactive sessions (the ones
# Omnigent's claude-native harness keeps open) it ran
# `npm install -g @anthropic-ai/claude-code` about every 30 minutes, writing
# ~330 MB each time -- to eMMC on an H618 board -- and put 2.1.319, then
# 2.1.321, into the scoped Node's prefix next to the 2.1.296 pinned under
# clis/claude, the only copy the claude wrapper ever starts (measured
# 2026-11-09/10). Claude Code is updated by this installer: PIN_CLAUDE_VERSION,
# then ./install.sh clis. Every launch of it here sources this file: the claude
# wrapper does (Omnigent starts its sessions through the wrapper, with a
# filtered environment), and pi-web-start.sh does, whose environment the Paseo
# daemon inherits. An explicit value wins; Claude Code reads only 1/true/yes/on
# as "off", so DISABLE_AUTOUPDATER=0 lets it update itself where that reaches.
export DISABLE_AUTOUPDATER="${DISABLE_AUTOUPDATER:-1}"

# Scoped Node + our wrappers first on PATH. The pinned Omnigent venv must
# also be discoverable before its plugin has bootstrapped a private tool copy:
# Agent Connect inspects the seeded .omnigent/config.yaml with Omnigent's own
# adjacent Python, even for a fresh config with no gateway or credentials.
# The `omnigent` command of that venv only hands over to the plugin's copy, so
# that the plugin does not take it for an installed Omnigent (install.sh,
# hand_over_omnigent; docs/OPERATIONS-GOTCHAS.md section 27).
export PATH="${PI_AGENT_HOME}/bin:${PI_AGENT_HOME}/node/bin:${PI_AGENT_HOME}/omnigent/venv/bin:${PATH}"

# macOS only: Homebrew is not on PATH in a non-login shell or a launchd job, so
# anything spawned from here cannot see it -- including `tmux`, which Omnigent's
# native Pi harness runs the Pi TUI inside, and which the plugin's dependency
# discovery reports as missing without this. Appended, not prepended: the scoped
# Node and wrappers above must still win.
if [ "$(uname -s)" = "Darwin" ]; then
    for _pa_brew_bin in /opt/homebrew/bin /usr/local/bin; do
        if [ -d "$_pa_brew_bin" ]; then
            case ":${PATH}:" in
                *":${_pa_brew_bin}:"*) ;;
                *) PATH="${PATH}:${_pa_brew_bin}" ;;
            esac
        fi
    done
    unset _pa_brew_bin
    export PATH
    # Claude Code keeps its login in the keychain on a Mac (install.sh links the user's ~/Library/Keychains into the
    # scoped home, stage wire), in an item whose name comes from this variable. Without it the item is the user's
    # own "Claude Code-credentials" -- the login of their Claude Code outside Pi Agent -- and Settings > AI 帳號 would
    # switch and delete that login (0.2.22 acceptance, finding K1). With it, Claude Code 2.1.296 (read from its darwin
    # arm64 and x64 binaries) uses "Claude Code-credentials-<first 8 hex digits of sha256(value, NFC)>", and keeps its
    # plaintext fallback and its write lock in this folder; nothing else moves (.claude.json, settings and projects
    # still follow HOME, which CLAUDE_CONFIG_DIR would have changed). Always this install's own folder, a value from
    # outside is replaced; the physical path, so that every launcher names the same item however PI_AGENT_HOME was
    # spelt. rootfs/lib/pi-ai-accounts/native.mjs names the same item for the page. The claude wrapper drops it for a
    # session-home session, which runs with the user's own HOME and so with the user's own login, as on Linux.
    _pa_physical="$(cd -P "$PI_AGENT_HOME" 2>/dev/null && pwd)" || _pa_physical=""
    export CLAUDE_SECURESTORAGE_CONFIG_DIR="${_pa_physical:-$PI_AGENT_HOME}/home/.claude"
    unset _pa_physical
fi

# The Omnigent plugin installs its own omnigent with `uv tool install omnigent==<pin>`, and uv resolves
# every dependency of it afresh, to its newest release that day: releases that nobody has run together with this
# Omnigent -- and on an Intel Mac, ones that publish no x86_64 macOS wheel (cryptography >= 49,
# argon2-cffi-bindings 26), which uv then builds from source and a Mac cannot finish. So that install resolves
# against the requirements lock that the omnigent stage installed from (vendor/omnigent-requirements.lock, kept as
# omnigent/requirements.lock), on every platform (before 0.2.19: on Intel Macs only); it carries Intel-only pins for
# those two packages. The lock has hashes, but this use of it does not check them: it reaches uv as --constraints,
# which pins versions and verifies nothing (`uv tool install` has no --require-hashes). Hashes are checked by the
# omnigent stage's own `uv pip sync --require-hashes` and by the plugin's download before it replaces an Omnigent
# that it already manages, not by the plugin's first installation. The variable is read only by the edit
# that the plugin patches (omnigent-plugin-model-options-hook-patch.mjs, on a Mac the darwin patch as well) make to
# the plugin's installer, which hands it to that one `uv tool install` as --constraints, so no other uv on this PATH
# is affected. Set only while that file is readable, so nothing is passed before the omnigent stage has run;
# a value that was exported before this file was sourced (even an empty one, which turns the constraints off) stays.
if [ -z "${PI_OMNIGENT_UV_CONSTRAINTS+x}" ] && [ -r "${PI_AGENT_HOME}/omnigent/requirements.lock" ]; then
    export PI_OMNIGENT_UV_CONSTRAINTS="${PI_AGENT_HOME}/omnigent/requirements.lock"
fi

# Plugin + runtime roots (match the k3s image ENV so the seeds/routes resolve).
export PI_OMNIGENT_PLUGIN_ROOT="${PI_AGENT_HOME}/plugins/pi-omnigent-plugin"
export PI_OMNIGENT_SDK_ROOT="${PI_AGENT_HOME}/piweb/lib/node_modules/@agegr/pi-web"
export PI_PASEO_RUNTIME_DIR="${PI_AGENT_HOME}/paseo-runtime"
export PI_PASEO_PLUGIN_ROOT="${PI_AGENT_HOME}/plugins/pi-paseo-plugin"
# If the native Pi wrapper is absent, do not silently install the legacy Pi
# 1.0.0 fallback. Existing Pi launchers and the other providers are unchanged.
export PI_PASEO_BLOCK_LEGACY_PI_INSTALL="${PI_PASEO_BLOCK_LEGACY_PI_INSTALL:-1}"

# Shared resources stay in this install; provider HOME may be an adopted user HOME.
export PI_SHARED_RUNTIME_BUNDLE_DIR="${PI_AGENT_HOME}/shared-runtime"
export PI_SHARED_DATA_DIR="${PI_AGENT_DATA_DIR}"
export PI_SHARED_SDK_ROOT="${PI_AGENT_HOME}/piweb/lib/node_modules/@agegr/pi-web"

# LiteLLM (or any OpenAI-compatible) gateway credentials, written by
# pi-agent-litellm. Kept out of models.json, which references ${LITELLM_API_KEY}.
if [ -r "${PI_AGENT_HOME}/litellm.env" ]; then
    set -a
    # shellcheck source=/dev/null
    . "${PI_AGENT_HOME}/litellm.env"
    set +a
fi
