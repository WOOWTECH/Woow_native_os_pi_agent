# Desktop controls: port, access from other devices, update check, Linux menu entry (native 0.2.26)

Upstream Pi Web ships a desktop app for Mac and Windows since 0.23: a menu-bar or tray icon around the same Pi Web, with
"Open Pi Web", "Show Server Log", "Port…", "Allow Access from Other Devices", "Start at Login" and "Check for Updates…".
That app cannot be used with Pi Agent as it is: it brings its own, unpatched Pi Web (no Omnigent, Agent Connect or
AI 帳號), keeps its data in `~/.pi/agent`, runs the server itself next to the kit's systemd or launchd service, uses the
same port 30141, and replaces itself with upstream's next release. Pi Agent 0.2.26 brings the same controls to the kit's
own service as `pi-agent` commands, on macOS, Ubuntu and WSL2, and an applications-menu entry on Ubuntu desktops. The
Mac menu bar app of 0.2.28 (docs/MACOS-MENU-BAR-APP.md) calls these commands; the Windows tray comes with it.

## 白話說明（繁體中文）

- `pi-agent port 30142`：換 Pi Web 的 port。會記在安裝資料夾裡，之後重裝或升級都不會被改回 30141。被別的程式（例如上游的
  Pi Web 桌面版，它也用 30141）占用時會直接說，不會讓服務一直重啟。
- `pi-agent remote on`：讓同一個網路的其他裝置（手機、平板、另一台電腦）連進來，**預設關閉**。要先設密碼
  （`pi-agent remote password`），密碼只存在一個只有你能讀的檔案裡。開了之後連這台電腦本身也要登入。
  連線是一般 HTTP、沒有加密，只在信任的網路或 VPN 上開。有密碼的人可以在這台電腦上執行指令。
  需要 Pi Web 0.25 以上（Pi Agent 0.2.25 起就是）。**WSL2 第一版只能本機使用**，不能開。
- `pi-agent update-check`：看有沒有新版 Pi Agent，告訴你怎麼更新；它**不會自己下載或安裝**任何東西。
- `pi-agent open`：在瀏覽器打開 Pi Web；WSL2 上也會用 Windows 的瀏覽器開。
- Ubuntu 桌面：安裝時偵測到桌面環境，會在應用程式選單放一個「Pi Agent」圖示（點了就是 `pi-agent open`）。
  `pi-agent autostart on|off` 決定 Pi Web 服務要不要自己啟動（不會在登入時自動開瀏覽器）。關掉之後，重裝或升級
  也會維持關閉（第一次安裝才會預設打開）。
- 換 port、開關遠端連線都要**重新啟動 Pi Web** 才生效；重新啟動會中斷正在進行的對話，請在那台電腦的終端機執行，
  不要在 Pi Web 或 Omnigent 的對話裡執行。指令會先問你，或加 `--restart` 直接重啟、`--no-restart` 先不重啟。

## Commands

```bash
pi-agent port                      # show the port and where it is saved
pi-agent port <1024-65535> [--restart|--no-restart]
pi-agent remote status
pi-agent remote password [--stdin] # asks twice on a terminal; --stdin reads one line (never on the command line)
pi-agent remote on|off [--restart|--no-restart]
pi-agent update-check [--json]
pi-agent open | url | logs
pi-agent desktop install|remove|status   # Linux desktops: the applications-menu entry
pi-agent autostart on|off|status         # Linux/WSL2: whether the systemd --user unit starts by itself
```

A command that changes a setting saves it, says that a restart of Pi Web ends the conversations that are running in it
and has to be run from a terminal on that machine, and then restarts only when you answer `y` on a terminal or pass
`--restart`. Inside Pi Agent (its terminal, a conversation, an Omnigent host: `PI_CODING_AGENT_DIR` is set there) it
never restarts, even with `--restart`.

## Where the settings live

All under `$PI_AGENT_HOME` (default `~/.local/share/pi-agent`), next to `bin/`, so that the installer, which rewrites
`bin/`, the unit and the plist, keeps them (`rootfs/bin/pi-agent-settings.sh` is the one place that reads them):

| File | Content | Written by |
|---|---|---|
| `pi-web-port` | the port, one line | `pi-agent port N`; the service stage of `install.sh` |
| `remote-access` | `on` while other devices may connect; absent = off (the default) | `pi-agent remote on|off` |
| `remote-access-password` | the password, mode 0600, no line end | `pi-agent remote password` |
| `VERSION` | the release of this install | the wire stage (read by `update-check`) |

**The port.** The service stage of `install.sh` keeps the saved port, else the `PI_WEB_PORT` of this install's existing
unit or plist (an install from before 0.2.26 kept it only there), else 30141, and writes the unit
(`Environment=PI_WEB_PORT=`) or the plist from it. So a reinstall or an upgrade without `PI_WEB_PORT` keeps a port chosen
earlier (`tests/desktop-controls.sh`, "upgrade keeps the port"). A `PI_WEB_PORT` in the installer's environment replaces
that port (and is saved) only when it differs from the port of this install's unit or plist (a first install has none)
and the installer does not run inside Pi Agent (`PI_CODING_AGENT_DIR` unset). Pi Web's own terminal and conversations
inherit the `PI_WEB_PORT` Pi Web was started with; after `pi-agent port N` there that is the old port, and the installer
run from the same terminal would otherwise put it back. There the saved port stays and the installer logs a WARN
(`pi-agent port N` changes the port from anywhere). `pi-agent port N`
changes the file and this install's unit or plist (never another install's: it compares `PI_AGENT_HOME`) and reloads
systemd. `pi-web-start.sh`, `pi-agent open`/`url` and `pi-agent-session-home(-macos)` read the saved port; an explicit
`PI_WEB_PORT` in the environment wins for that one run, as before. A port must be 1024-65535 and not one of the Fetch
standard's bad ports (the list of upstream's `port.swift`: 1719, 1720, 1723, 2049, 3659, 4045, 4190, 5060, 5061, 6000,
6566, 6665-6669, 6679, 6697, 10080).

**A port another program holds.** `pi-agent port N` refuses a port that cannot be bound (another program, for example
upstream's Pi Web desktop app, which also defaults to 30141) and suggests the first free one of the next 20.
`pi-web-start.sh` checks the port before it does anything a second start must not do (rotating the preview-mode secrets
of the tree a running server uses), waits up to 15 seconds for a server that is going down, then logs "refusing to start:
port N is already used by another program" (or "a Pi Web of this install already runs") and exits 75. The Linux unit has
`RestartPreventExitStatus=75`, so systemd does not start it again every 3 seconds; `systemctl --user status pi-web` shows
the message. launchd restarts every exit, so on a Mac the start waits 60 seconds before it exits and the message comes
about once a minute. The installer warns when the port is taken while Pi Web does not run.

## Access from other devices

Off by default. `pi-agent remote on` needs, and `pi-web-start.sh` checks again at every start:

- not WSL2 (the first version is localhost only there: opening WSL2 to the network needs Windows administrator rights and
  mirrored networking or a port proxy, not supported yet);
- Pi Web 0.25.0 or later: older releases lack the throttle of concurrent logins, the clickjacking guard, and kept
  `PI_WEB_PASSWORD` in the environment of the agent's programs;
- `.next` and `.next/server` of the Pi Web tree writable (a file can be created in each, the prerender manifest and
  `preview-props.json` can be written): Pi Web replaces its published preview-mode secret there at every start, and a
  request that carries that secret skips the password (upstream's app checks `.next`; the kit checks both levels);
- a password of at least 8 characters in a regular file of this user, mode 600 or 400.

When they hold, the start exports `PI_WEB_HOSTNAME=0.0.0.0` and `PI_WEB_PASSWORD` from the file, for Pi Web only, and
logs that every browser needs the password; when one fails, the start goes on with `127.0.0.1` and logs each reason as a
WARN (`pi-agent remote status` lists them too). When remote access is off, the start always uses loopback: a
non-loopback `PI_WEB_HOSTNAME` from the environment is replaced by `127.0.0.1` (as upstream's app does), and the password
file is not read; a `PI_WEB_PASSWORD` given to the start script explicitly still reaches Pi Web (it only adds a login on
this machine).

With remote access on, every browser signs in, this machine's too: a page answers 307 to `/login`, the login API answers
401 to a wrong password and 200 to the right one, an API call without the session cookie answers 401, and Basic auth
with the user `pi` is accepted for the API (that is Pi Web's own `lib/web-auth.ts` and `proxy.ts`). Settings › AI 帳號
is behind the same login (its routes are in the proxy matcher; its page server listens on a 0600 Unix socket, not on a
port). The kit's own scripts that call Pi Web (`pi-agent-session-home(-macos)`'s health check) send the password to curl
on stdin as a config line (`curl -K -`), never on the command line.

The password is never written to the unit, the plist, `litellm.env` or any other file, and never on a command line
(`pi-agent remote password` reads it from a terminal or stdin). It is in the environment of Pi Web's start chain:
`pi-web-start.sh`, the Omnigent launcher (`~/.local/bin/pi-web` of the scoped home and `cli.mjs launch-web`), Pi Web and
Next. Pi Web 0.25.0 keeps it out of the agent's programs and terminals; Agent Connect deletes it from its daemon's
environment (`src/runtime.mjs`); the Omnigent 0.23.0 host daemon gets an allowlisted environment that does not include it
(read in the 0.23.0 wheel, `omnigent/cli.py`, `_build_host_daemon_env`).

What stays on localhost when remote access is on (only Pi Web's own port is opened):

- **AI 帳號**: a Unix socket in the data folder, mode 0600, no TCP port (`rootfs/lib/pi-ai-accounts/native.mjs`).
- **Agent Connect (Paseo daemon)**: the plugin writes `listen: 127.0.0.1:<port>` and the hostnames `localhost`,
  `127.0.0.1` (`src/runtime.mjs` of 0.1.33-antigravity.0); further listeners only through Paseo's own Devices setting.
- **Omnigent host**: its listeners bind `127.0.0.1` (Omnigent 0.23.0: `runner/direct_attach.py`, `host/local_server.py`
  and the harness servers); only `OMNIGENT_BRIDGE_BIND_HOST=0.0.0.0`, which the kit never sets, would open Claude's
  bridge. The host connects out to the Omnigent server.

Only on a network you trust, or over a VPN: the connection is plain HTTP, and whoever has the password can run commands on
this machine as you.

## Update check

`pi-agent update-check` asks `https://api.github.com/repos/WOOWTECH/Woow_native_os_pi_agent/releases/latest` (one
request; `PI_AGENT_UPDATE_URL` replaces it for tests), compares the tag with `$PI_AGENT_HOME/VERSION`, and prints the
release page and the commands to update (`git clone --branch <tag>`, `./install.sh` with that release's Pi Web artifact
for this platform, then a restart from a terminal). On a Mac it adds that a signed installer package (`.pkg`), when there
is one, is provided separately by the maintainers: the release page carries none (`release.yml` builds an unsigned one
only when run by hand, and it stays in Actions). It downloads and installs nothing. `--json` gives
`{"installed","latest","updateAvailable","url"}` for a menu or a tray. Upstream's own updater is not used: it would
replace the kit's patched Pi Web with upstream's (`PI_WEB_SKIP_VERSION_CHECK=1` and the refused `pi-web update` of 0.2.25
stay).

## Open, logs

`pi-agent open` tries `open` on macOS, else `xdg-open`, then the WSL openers `wslview`, `explorer.exe` (which exits 1 even
when it opened the page, so it is the last one tried when it is there) and `cmd.exe /c start`, and prints the address when
none works. `pi-agent logs` (or `log`) follows `journalctl --user -u pi-web`, or the log file.

## Ubuntu desktop

The service stage of `install.sh` writes `~/.local/share/applications/pi-agent.desktop` when it runs in a desktop session
(`XDG_CURRENT_DESKTOP`, `WAYLAND_DISPLAY` or `DISPLAY` set; `PI_AGENT_DESKTOP=install` forces it, `PI_AGENT_DESKTOP=skip`
never), on Linux only (not WSL2, not macOS). `Exec=` runs this install's `pi-agent open`, `Icon=` is
`$PI_AGENT_HOME/share/pi-agent/pi-agent.svg`, and `X-Pi-Agent-Home=` marks it as this install's, so `pi-agent desktop
remove` and a later install never touch another install's entry. An install made over SSH gets it later with `pi-agent
desktop install`. No autostart entry is written: nothing opens a browser at login.

`pi-agent autostart on|off` is `systemctl --user enable|disable pi-web.service` (off does not stop a running Pi Web), and
`status` also shows linger: with linger on (the installer turns it on) the service starts at boot, before anyone logs in;
with it off, at login. The first install enables the unit; a reinstall or an upgrade keeps autostart off when it was
turned off (the unit is there and disabled): it starts Pi Web now without enabling it (`tests/desktop-controls.sh`, H).
`pi-agent remote status` only reads: it checks that `.next` and `.next/server` are writable from their permissions, without
the probe file that `remote on` and the start create and remove.

## Removing Pi Agent

The kit has no uninstaller. To remove an install: `pi-agent desktop remove`, `pi-agent stop`, `systemctl --user disable
pi-web.service woow-native-connection.service` and delete the two unit files from `~/.config/systemd/user` (on a Mac,
`launchctl unload` and delete the plist), then delete `$PI_AGENT_HOME`, which holds the port, the remote-access setting and
its password with everything else.

## Not in this release

The Mac menu bar app and the Windows tray (0.2.28; docs/MACOS-MENU-BAR-APP.md), access from other devices on WSL2, importing the login shell's environment, the
upstream app's bundled Node and slimmed tree, and its self-updater (see the plan's table of upstream's desktop features).
