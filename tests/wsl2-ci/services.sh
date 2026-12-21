#!/bin/bash
# Only for the freshly imported CI distro. No model account or host login.
set -euo pipefail
umask 022
trap 'echo "SERVICE_CHECK_FAILED line=$LINENO" >&2' ERR
[[ $EUID == 0 ]]
uid=$(id -u tester)
user_command() {
    setpriv --reuid=tester --regid=tester --init-groups /usr/bin/env -i \
        PATH=/usr/bin:/bin LANG=C.UTF-8 HOME=/home/tester USER=tester \
        XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
        PI_AGENT_HOME=/home/tester/app PI_AGENT_DATA_DIR=/home/tester/app/data \
        PI_AGENT_LINK_KEYCHAIN=0 PI_TELEMETRY=0 PI_SKIP_VERSION_CHECK=1 \
        DISABLE_AUTOUPDATER=1 NEXT_TELEMETRY_DISABLED=1 "$@"
}
unit() {
    user_command timeout 8 systemctl --user "$@"
}
if [[ $1 == configure ]]; then
    printf '[boot]\nsystemd=true\n' > /etc/wsl.conf
    exit 0
fi
[[ $(cat /proc/1/comm) == systemd ]]
case "$1" in
    provision)
        # Provision the user manager only once, before registering either service.
        loginctl enable-linger tester
        for _ in $(seq 1 60); do
            [[ -S /run/user/$uid/bus ]] && break
            sleep 1
        done
        [[ -S /run/user/$uid/bus ]]
        cd /home/tester/kit
        user_command /bin/bash ./install.sh service >/run/service-install.log 2>&1
        ;;
    observe)
        # After termination there is no second install, login, or explicit service start.
        [[ -s /var/lib/native-ci-first-start ]]
        ;;
    *) exit 2 ;;
esac
cd /
for _ in $(seq 1 100); do
    if [[ -S /run/user/$uid/bus ]] &&
        unit is-active --quiet pi-web.service &&
        unit is-active --quiet woow-native-connection.service &&
        curl -qfsS --max-time 3 http://127.0.0.1:30141/api/home >/dev/null 2>&1; then
        break
    fi
    sleep 1
done
[[ $(loginctl show-user tester --value -p Linger) == yes ]]
for service in pi-web.service woow-native-connection.service; do
    unit is-enabled --quiet "$service"
    unit is-active --quiet "$service"
    [[ $(unit show "$service" --value -p Result) == success ]]
    [[ $(unit show "$service" --value -p NRestarts) == 0 ]]
    echo "Verified $service on $1"
done
invocation=$(unit show pi-web.service --value -p InvocationID)
[[ $invocation =~ ^[a-f0-9]{32}$ ]]
if [[ $1 == provision ]]; then
    printf '%s\n' "$invocation" >/var/lib/native-ci-first-start
else
    [[ $invocation != "$(cat /var/lib/native-ci-first-start)" ]]
fi
version=$(user_command timeout 15 /home/tester/app/bin/agy --version 2>/dev/null)
[[ $version =~ (^|[^0-9.])1\.5\.25([^0-9.]|$) ]]
echo "Verified managed Antigravity 1.5.25 on $1"
