#!/bin/bash
# Executed inside a new, disposable Ubuntu distro only.
set -euo pipefail
umask 022
if [[ $1 == prepare ]]; then
    [[ $EUID == 0 ]]
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o Acquire::Retries=3 update -qq
    apt-get -o Acquire::Retries=3 install -y --no-install-recommends \
        ca-certificates curl git gnupg jq openssh-client xz-utils build-essential \
        python3 python3-venv python3-pip util-linux tmux procps \
        systemd systemd-sysv dbus-user-session >/dev/null
    useradd --create-home --shell /bin/bash tester
    exit 0
fi

[[ $EUID != 0 && $(id -un) == tester ]]
cd "$HOME"
if [[ $1 == inputs ]]; then
    repo=https://github.com/WOOWTECH/Woow_native_os_pi_agent
    git -c advice.detachedHead=false clone --quiet --depth=1 --branch v0.2.21 "$repo.git" kit
    [[ $(git -C kit rev-parse HEAD) == "$2" && $(git -C kit rev-parse HEAD^{tree}) == "$3" ]]
    curl -qfsSL --proto '=https' --retry 3 --max-time 300 \
        "$repo/releases/download/v0.2.21/piweb-0.10.0-linux-x64.tar.gz" -o web.tar.gz
    printf '%s  web.tar.gz\n' "$4" | sha256sum --check
    exit 0
fi

# Independent copy of the installed product for the Windows loopback test.
# No service registration, provider login, or changes to the owned scenario.
export PI_AGENT_HOME="$HOME/app" PI_AGENT_DATA_DIR="$HOME/app/data"
export PI_WEB_HOSTNAME=127.0.0.1 PI_WEB_PORT=30141 PI_AGENT_LINK_KEYCHAIN=0
export PI_TELEMETRY=0 PI_SKIP_VERSION_CHECK=1 DISABLE_AUTOUPDATER=1 NEXT_TELEMETRY_DISABLED=1
export PI_AGENT_PIWEB_ARTIFACT="$HOME/web.tar.gz"
case "$1" in
    install)
        cd kit
        for stage in preflight node fetch piweb clis shared paseo omnigent wire antigravity; do
            echo "Separate web install $stage"
            /bin/bash ./install.sh "$stage" >"$HOME/installation.log" 2>&1
        done
        ;;
    start)
        exec /bin/bash "$PI_AGENT_HOME/bin/pi-web-start.sh" >"$HOME/web.log" 2>&1
        ;;
    *) exit 2 ;;
esac
