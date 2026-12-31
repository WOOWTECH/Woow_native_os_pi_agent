# Desktop controls: port, access from other devices, update check, Linux menu entry (native 0.2.26), Ubuntu tray (0.2.28)

Upstream Pi Web ships a desktop app for Mac and Windows since 0.23: a menu-bar or tray icon around the same Pi Web, with
"Open Pi Web", "Show Server Log", "Port…", "Allow Access from Other Devices", "Start at Login" and "Check for Updates…".
That app cannot be used with Pi Agent as it is: it brings its own, unpatched Pi Web (no Omnigent, Agent Connect or
AI 帳號), keeps its data in `~/.pi/agent`, runs the server itself next to the kit's systemd or launchd service, uses the
same port 30141, and replaces itself with upstream's next release. Pi Agent 0.2.26 brings the same controls to the kit's
own service as `pi-agent` commands, on macOS, Ubuntu and WSL2, and an applications-menu entry on Ubuntu desktops. The
Mac menu bar app of 0.2.28 (docs/MACOS-MENU-BAR-APP.md) calls these commands; the Windows tray comes with it, and the
Ubuntu tray (a panel indicator, "Ubuntu tray" below) gives Ubuntu desktops the same menu.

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
  0.2.28 起還多一個「Pi Agent 托盤」：在上方面板放一個 π，選單和 Mac 選單列一樣（狀態、打開、重新啟動、紀錄、
  允許其他裝置存取、連接埠、登入時啟動托盤、檢查更新、結束）。**要先裝一個 Ubuntu 套件**：Ubuntu 22.04、24.04
  桌面版預設**沒有** `gir1.2-ayatanaappindicator3-0.1`。安裝程式偵測到少了會印出要執行的那一行：
  `sudo apt install gir1.2-ayatanaappindicator3-0.1`（少了別的也會一起列出）；也可以執行 `pi-agent tray deps`，
  或直接從應用程式選單點「Pi Agent 托盤」再按「安裝套件…」，兩種都會跳出 Ubuntu 的視窗問你的密碼，裝好托盤就出現。
  選單上的開關直接寫狀態（「允許其他裝置存取：開／關」「登入時啟動托盤：開／關」），因為 GNOME 面板不畫勾勾。
  結束托盤不會停掉 Pi Web；「登入時啟動托盤」只管托盤自己。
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
pi-agent desktop install|remove|status   # Linux desktops: the applications-menu entry (and the tray's launcher)
pi-agent autostart on|off|status         # Linux/WSL2: whether the systemd --user unit starts by itself
pi-agent tray [start]                    # Ubuntu desktops (0.2.28): start the panel indicator
pi-agent tray login on|off|status        # whether the tray starts when you log in (an XDG autostart entry)
pi-agent tray deps [--print]             # install the tray's missing Ubuntu packages (pkexec asks for the password)
```

A command that changes a setting saves it, says that a restart of Pi Web ends the conversations that are running in it
and has to be run from a terminal on that machine, and then restarts only when you answer `y` on a terminal or pass
`--restart`. Inside Pi Agent (its terminal, a conversation, an Omnigent host: `PI_CODING_AGENT_DIR` is set there) it
never restarts, even with `--restart`. After a restart, `pi-agent port N` waits until Pi Web answers on 127.0.0.1:N (up to
180 s, `PI_AGENT_PORT_WAIT_S`) and exits 1 with the reason when it does not, above all when Pi Web came back on the old
port.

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
systemd. **Which unit file.** The installer writes the units, and `pi-agent port` edits `pi-web.service`, in the folder the
systemd `--user` manager reads: `$XDG_CONFIG_HOME/systemd/user` when the manager has `XDG_CONFIG_HOME` (its own
environment, which can differ from the shell's), else `~/.config/systemd/user` (`pi-agent-settings.sh`,
`pa_set_systemd_user_dir`, which asks the manager for its `UnitPath`). `pi-agent port` edits the file systemd actually
loaded (`FragmentPath`) when there is one; when systemd knows `pi-web.service` but no file of it can be found, it says so
and exits 1 instead of saving a port Pi Web would not use. Before native 0.2.28 the installer always wrote
`~/.config/systemd/user` while `pi-agent port` edited `$XDG_CONFIG_HOME/systemd/user`: with `XDG_CONFIG_HOME` set, the port
was saved, the unit was not, and Pi Web restarted on the old port without a word. `pi-web-start.sh`, `pi-agent open`/`url` and `pi-agent-session-home(-macos)` read the saved port; an explicit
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
non-loopback `PI_WEB_HOSTNAME` from the environment is replaced by `127.0.0.1` (as upstream's app does), a
`PI_WEB_ALLOWED_HOSTS` from the environment is dropped (0.2.29; the log says so -- with access off there is no password,
so a name in it would get Pi Web without one; it is used only with access on), and the password file is not read; a `PI_WEB_PASSWORD` given to the start script explicitly still reaches Pi Web (it only adds a login on
this machine).

The same holds for the port: with remote access on, when another program holds Pi Web's port on a network address of
this machine but not on `127.0.0.1` -- `tailscale serve` of the same port on the tailnet address, found on a real Mac on
2026-12-28 (on macOS a listener of another user, like Tailscale's root extension, keeps `0.0.0.0` from being bound) --
the start goes on with `127.0.0.1` and a WARN that names the port. Before 0.2.28 it refused every minute (exit 75) and
Pi Web was gone for this machine too. To let other devices in, give Pi Web another port (`pi-agent port <N>`) or move
that program off the port.

Since 0.2.29 that fallback **keeps the password** of `pi-agent remote` (0.2.28 dropped it, as the other fallbacks do).
`tailscale serve` forwards its tailnet address to `127.0.0.1:PORT`, so without the password every device of the tailnet
got Pi Web without one while the user had turned access on with a password. Every condition of remote access holds in
this case (Pi Web 0.25.0 or later, a writable `.next`, a usable password), so the password is as good on `127.0.0.1` as
on every interface; the WARN of the start says so and names `tailscale serve`. The other fallbacks still drop it: there
a condition fails (WSL2, an old Pi Web, a tree whose published preview-mode secret cannot be replaced, a password file
that cannot be used), so the password would not protect anything or cannot be read.

**The tailnet name (0.2.29).** `tailscale serve` forwards with the Host the tailnet device asked for, this machine's
MagicDNS name (`<machine>.<tailnet>.ts.net`), and so does a device that opens `http://<machine>.<tailnet>.ts.net:PORT`.
Pi Web (`proxy.ts`, `lib/request-security.ts` of the pinned 0.25.0) checks the `Host` header before the password: a
loopback name (`localhost`, `*.localhost`), any IP literal, `PI_WEB_HOSTNAME` and the comma-separated names of
`PI_WEB_ALLOWED_HOSTS` pass; any other name gets **403 "Untrusted request"** (`Untrusted API request` under `/api`).
`X-Forwarded-Host` is not read. So with remote access on, the start adds this machine's tailnet name (`Self.DNSName` of
`tailscale status --json`, without the trailing dot; `tailscale` on `PATH`, on a Mac also the app's own
`/Applications/Tailscale.app/Contents/MacOS/Tailscale`; never on WSL2) to `PI_WEB_ALLOWED_HOSTS`, after any value from
the environment, and logs the name: tailnet devices then meet the password (401 without, 200 with). It only reads
tailscale's status (5 s at most) and changes no tailscale setting. With no tailscale, tailscale not logged in, or no
answer, nothing is added, and a ts.net Host stays refused with 403. With remote access **off**, nothing is added: what
`tailscale serve` forwards under the ts.net name gets 403, so it is not handed out that way. In 0.2.29 a device that
named this machine's tailnet IP address in the URL (`http://100.x.y.z:PORT`, where `tailscale serve` of that port
listens) passed the Host check, and with access off there is no password; from 0.2.30 it gets 403 too (below).

**Access off and `tailscale serve` on the same port (0.2.29; fixed in 0.2.30).** Upstream's Pi Web lets every IP
literal through its Host check by design. So in 0.2.29, when access is off and another program listens on a network
address of this machine at Pi Web's port -- `tailscale serve` of that port on the tailnet address, forwarding to
`127.0.0.1:PORT` -- a tailnet device that opens `http://<tailnet IP>:PORT` got Pi Web **without a password**; 0.2.29
only warned. From 0.2.30, with access off (or on in the settings but not possible at that start), `pi-web-start.sh`
sets `PI_WEB_LOOPBACK_HOSTS_ONLY=1`, and the combined adapter (the Omnigent plugin's, `lib/request-security.ts`) then accepts only
`localhost`, `127.0.0.1` and `[::1]` (with any port) as the Host, and refuses a request whose `X-Forwarded-For` names
another address (`tailscale serve` names the tailnet device there); everything else gets the same **403 "Untrusted
request"** (`Untrusted API request` under `/api`) as a name Pi Web was not given. Spellings that a URL turns into one of
those three count as them (`127.1`, `LOCALHOST`, a trailing dot); `*.localhost` names, which upstream lets through,
`[::ffff:127.0.0.1]`, `0.0.0.0` and `[::]` are refused, and `X-Forwarded-Host` is not read. With access on it is not
set (a value from the environment is dropped): every name meets the password, as before.

Another change with access off: a reverse proxy on this machine that serves other devices and names them in
`X-Forwarded-For` (Caddy and most tunnel clients do by default, nginx when set up to) gets 403 too, even when it
rewrites the Host to `localhost` (0.2.29 let that through without a password); one that rewrites the Host to
`localhost` and sends no `X-Forwarded-For` lets every device in, as a plain forward does (below). To serve other
devices, turn access on (`pi-agent remote on`): the password then guards every name.

What remains: a plain TCP forward -- `tailscale serve --tcp=PORT`, `ssh -L` / `ssh -R` to `127.0.0.1:PORT`, `socat`
or any other port forwarder that copies bytes -- carries neither a Host of its own nor an `X-Forwarded-For`, so a
client that sends `Host: localhost` through it on purpose still reaches Pi Web without a password; a browser that opens
the forwarder's network address sends that address and gets 403 (one that opens `http://localhost:N` of an `ssh -L`
on its own machine gets in, but whoever can run `ssh` to this machine has a shell here already). An `ssh -R` run
from this machine is different: it puts Pi Web on the other machine's `localhost` for anyone who can use that machine
(and, with `GatewayPorts` there, for its network), who then gets in without a password; it listens only on the other
machine, so nothing here can see it and no WARN names it. To avoid it, do not
run a plain TCP forward to Pi Web's port while access is off: end it (below for `tailscale serve`; stop the `ssh` or
`socat`), or turn access on so the password guards what it carries. The start still logs a WARN for each such address
it finds (a forwarder that listens on another address of this machine at Pi Web's port; an `ssh -L` on another machine
and an `ssh -R` from here cannot be seen from here), and `pi-agent remote status` and `pi-agent remote off` print one too. They all say how to
stop it:

- `tailscale serve reset` ends every `tailscale serve` of this machine (`tailscale serve status` lists them first);
- to end only Pi Web's port, repeat the form the serve was made with and add `off`, for example
  `tailscale serve --http=30141 off` (or `--https=30141` / `--tcp=30141`);
- or turn access on (`pi-agent remote on`): Pi Web then stays behind the password, on `127.0.0.1` while the serve holds
  the port, and the tailnet name meets the password too.

Pi Agent only reads tailscale's status; it never changes a tailscale setting itself.

`pi-agent remote status` says what **runs**, not only what is saved (0.2.29): it reads the listeners of Pi Web's port
from the system -- `/proc/net/tcp` and `tcp6` on Linux and WSL2, `netstat -an -p tcp` on a Mac (every user's sockets,
Tailscale's root extension too; `lsof`, this user's only, when there is no netstat), the same sources as the Ubuntu tray
and the Mac menu bar app, never a connection to a network address -- and prints `Pi Web now: listening on every
interface`, `on 127.0.0.1 only`, `nothing listens` or `unknown`. It offers `other devices open: http://IP:PORT` only
while Pi Web listens on every interface; with access on and Pi Web on `127.0.0.1` only it prints a WARN that points to
`pi-agent logs`, with access off and Pi Web still on every interface (not restarted yet) a WARN too. Another program
that listens on another address of this machine at the same port (a tailnet address: `tailscale serve`) is named with a
WARN, by `remote status` and, before anything is restarted, by `pi-agent remote on`: with access off, such a program
that forwards to Pi Web gets 403 under an IP address in the URL and under the ts.net name from 0.2.30 (0.2.29 handed it
out WITHOUT a password under an IP address), and a plain TCP forward can still carry a request that names localhost; with access on, both meet the password when this machine's tailnet name was
found (else the ts.net name gets 403). Both commands name this machine's tailnet name when tailscale gives one.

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
desktop install`. No autostart entry is written: nothing opens a browser at login. Since 0.2.28 the same step adds the
launcher of the Ubuntu tray (below); its autostart entry is written only when the user turns it on.

`pi-agent autostart on|off` is `systemctl --user enable|disable pi-web.service` (off does not stop a running Pi Web), and
`status` also shows linger: with linger on (the installer turns it on) the service starts at boot, before anyone logs in;
with it off, at login. The first install enables the unit; a reinstall or an upgrade keeps autostart off when it was
turned off (the unit is there and disabled): it starts Pi Web now without enabling it (`tests/desktop-controls.sh`, H).
`pi-agent remote status` only reads: it checks that `.next` and `.next/server` are writable from their permissions, without
the probe file that `remote on` and the start create and remove.

## Ubuntu tray (native 0.2.28)

`$PI_AGENT_HOME/bin/pi-agent-tray` (source `linux/tray/pi-agent-tray`) puts Pi Agent in the panel of an Ubuntu desktop:
a π with the menu of the Mac menu bar app (docs/MACOS-MENU-BAR-APP.md), item for item, in English or Traditional Chinese
(Taiwan; `zh_TW`, `zh_HK`, `zh_MO` or a `Hant` locale). Like the Mac app and the Windows tray it is a control of the install
that is already there, not a second Pi Web: Pi Web keeps running as the systemd `--user` unit, every item that changes
something runs the install's own `pi-agent` command with the checks it makes in a terminal, and Quit leaves Pi Web running.

It is one Python 3 file that uses only Ubuntu's own packages: `python3-gi`, GTK 3 (`gir1.2-gtk-3.0`) and the AppIndicator
library (`gir1.2-ayatanaappindicator3-0.1`, Ubuntu 22.04 and later; the older `gir1.2-appindicator3-0.1` is taken when
that is the one there). No pip, no virtual environment. **The package has to be installed**: Ubuntu Desktop 22.04 and
24.04 ship `python3-gi`, `gir1.2-gtk-3.0` and the AppIndicator extension of the GNOME panel, but **not**
`gir1.2-ayatanaappindicator3-0.1` (it is not in the desktop images' package lists; `ubuntu-desktop` and
`ubuntu-desktop-minimal` do not pull it in). The installer never installs a system package itself; three ways, each of
which names exactly the packages that are missing on that machine (`pi-agent-tray --missing-packages`):

- `install.sh` in a desktop session prints the one-line command, `sudo apt install gir1.2-ayatanaappindicator3-0.1`, when
  it writes the tray's launcher, and again at its end;
- `pi-agent tray deps` installs them with `/usr/bin/apt-get` (by its absolute path, never an `apt-get` found on `PATH`) through `pkexec`, which asks for the password in a window of the
  desktop (in a terminal without a desktop agent, on the terminal). It never runs `sudo`: without `pkexec` it prints the
  `sudo apt install …` command and exits 1; `pi-agent tray deps --print` only prints it;
- starting Pi Agent Tray from the applications menu without them shows a dialog with the exact command (selectable, to
  copy) and an **Install Packages…** button that runs `pi-agent tray deps` and then starts the tray. At login (`--login`)
  it writes the command to stderr and exits; Pi Agent itself keeps working either way.

On another distribution or desktop, install `python3-gi`, GTK 3's and the AppIndicator library's GObject introspection
data, and a StatusNotifier host (on GNOME without Ubuntu's: `gnome-shell-extension-appindicator`).
`pi-agent-tray --check` tells whether they can be loaded. Only on Linux: the wire stage of `install.sh` installs the tray
and its two icons (`share/pi-agent/pi-agent-tray.png`, `pi-agent-tray-update.png`, 48x48, drawn by `scripts/make-tray-icons.py`) when `OS` is `linux`, never on WSL2
(Windows has `Pi Agent Tray.exe`) or macOS (`Pi Agent.app`).

| Item | What it does |
|---|---|
| status line | `pi-agent url` (the port), `pi-agent status` (`systemctl --user status pi-web`), whether 127.0.0.1:PORT answers, and, from the kernel's socket tables, whether Pi Web listens on every interface. Read on a thread of its own at the start, every 30 s and after each change, never on GTK's main thread; each command is stopped after 5 s together with what it started (its process group: SIGTERM, SIGKILL 2 s later), so a `pi-agent` that hangs cannot freeze the menu or leave a hung `systemctl` behind. While a change runs, the timer reads nothing (the change reads the state itself when it is done) |
| Open Pi Web | `pi-agent open` (xdg-open); a command that is still running after 30 s is left alone, since the opener can be the browser itself |
| Restart Pi Web… / Start Pi Web | asks first, then `pi-agent restart`; `pi-agent start` when Pi Web does not run (for example after `pi-agent stop` in a terminal, which the status read shows within 30 s) |
| Show Pi Web Log | the last 400 lines of `journalctl --user -u pi-web` (or `$PI_AGENT_HOME/logs/pi-web.log` without the journal) copied to `~/.cache/pi-agent-tray/pi-web.log` (0600) and opened with the default text viewer |
| Allow Access from Other Devices: On / Off | on: a password typed twice when the install has no usable one (`pi-agent remote password --stdin`), then `pi-agent remote on --restart`, which refuses when a condition does not hold; off: asks, then `pi-agent remote off --restart`. While on: one "Copy http://ADDRESS:PORT" line per network address (to the clipboard), and Change Password… (`pi-agent remote password --stdin`, then `pi-agent restart`) |
| Port: N… | the port dialog (1024-65535, not a bad port, not in use: checked off the main thread, the dialog stays drawn), then `pi-agent port N --restart`, then `pi-agent open` at the new address |
| Start Tray at Login: On / Off | `pi-agent tray login on|off`: the XDG autostart entry `~/.config/autostart/pi-agent-tray.desktop` (`Exec=.../pi-agent-tray --login`, which opens no page), for the tray only: Pi Web itself follows `pi-agent autostart` |
| Pi Agent VERSION | opens the kit's releases page |
| Check for Updates… | `pi-agent update-check --json`: up to date, or the release and its page; nothing is downloaded. Once a day, quietly (the first time 5 minutes after the start), the icon gets a red dot when there is a newer release |
| Quit Pi Agent Tray | ends the tray; Pi Web keeps running |

The two switches say their state in words ("Allow Access from Other Devices: On", "登入時啟動托盤：關") and are check items
as well: GNOME Shell's AppIndicator extension (Ubuntu's panel) draws no check marks in an indicator's menu (a plain GTK
check item shows none either), while xfce4-panel and KDE do. The changing items (Restart, Allow Access, Change Password,
Port) are greyed out and the status line says "Working…" while a change runs; one change runs at a time. A middle click on the icon opens Pi Web where the panel supports it.

**Which install.** `PI_AGENT_HOME` when set, else the install the file belongs to (`bin/pi-agent-tray` next to
`bin/pi-agent`), else the `PI_AGENT_HOME` of `$XDG_CONFIG_HOME/systemd/user/pi-web.service` (`~/.config` without it), else `~/.local/share/pi-agent`.
Without an install the menu offers only Set Up Pi Agent… (the kit's README). **What the command gets**: a plain `PATH` and
only `HOME`, `LANG`, `PI_AGENT_HOME` and `USER`, `LOGNAME`, `SHELL`, `TMPDIR`, `LC_*`, `LANGUAGE`, `XDG_*_HOME`,
`XDG_RUNTIME_DIR`, `DBUS_SESSION_BUS_ADDRESS`, `DISPLAY`, `WAYLAND_DISPLAY`, `XAUTHORITY`, `XDG_CURRENT_DESKTOP`,
`XDG_SESSION_TYPE`, `BROWSER`, `PI_AGENT_UPDATE_URL` of the tray's environment: never an inherited `PI_WEB_PASSWORD`,
`PI_WEB_HOSTNAME` or `PI_WEB_PORT`, never `PI_CODING_AGENT_DIR` (which makes `pi-agent` refuse to restart). The password
reaches the command on its stdin only and is never written to a log or a report. **One copy per user**: a lock in
`$XDG_RUNTIME_DIR/pi-agent-tray.lock`; starting the tray again opens Pi Web and leaves. **Never stops what it did not
start**: a command that ran out of time is stopped with its own process group only (its leader is not reaped before the
signals, so the group ID cannot belong to anything else), Quit stops nothing, and the command of a running change goes on.

**The desktop entries.** `pi-agent desktop install` (the service stage of `install.sh` runs it in a desktop session, as
above) writes, next to `pi-agent.desktop`, `~/.local/share/applications/pi-agent-tray.desktop` ("Pi Agent Tray", `Exec=`
this install's `pi-agent-tray`, the kit's icon, `X-Pi-Agent-Home=`) when the tray is in the install, and says which
packages are missing when `--check` fails. Nothing starts at login until the user turns on Start Tray at Login (or runs
`pi-agent tray login on`); the installer never turns it on. `pi-agent desktop install` rewrites this install's autostart
entry when there is one (a moved home), `pi-agent desktop remove` removes the launcher and the autostart entry with the
menu entry, and another install's entries are never touched (`X-Pi-Agent-Home=`; `remove` then exits 1 and says so).
`pi-agent desktop status` lists all three. `pi-agent tray` starts the tray detached from the terminal.

**Test hooks in the shipped file.** `--selftest OUT`, `--snapshot OUT`, `--screenshot-menu OUT.png`, `--test-answers`
and `PI_AGENT_TRAY_CLI` stay in, for the reasons docs/MACOS-MENU-BAR-APP.md gives for the Mac app's: the flags act only
when they are on the command line (the launcher passes none, the autostart entry only `--login`), the `PI_AGENT_TRAY_TEST_*`
answers are read only together with one of those flags (an answers file only when it is this user's and nobody else can
read or write it, since it may hold a password), and `PI_AGENT_TRAY_CLI` replaces the install's `pi-agent` only with an
absolute path to a regular, executable file of the same user that neither group nor others can write.

**Tests.** `tests/test_ubuntu_tray.py` and `tests/ubuntu-tray.sh` (offline; the GTK part under Xvfb when `python3-gi` is
installed) and two jobs of `.github/workflows/ubuntu-tray.yml`. "Tray on ubuntu-24.04 / ubuntu-22.04": a real install of
the checkout, the tray's `--selftest` against it, then the real indicator in xfce4-panel (the StatusNotifier host) under
Xvfb and `dbus-run-session`, every item clicked through `com.canonical.dbusmenu` with its effect checked outside the
tray, screenshots of the panel and the open menu in English and Traditional Chinese, and two new chats in Pi Web with no
dependency warning. "GNOME live on ubuntu-24.04" (`tests/ubuntu-tray-gnome-live.py`): Ubuntu's own desktop as far as a
runner allows it -- GNOME Shell 46 in the Ubuntu session (`gnome-session --session=ubuntu` under `systemd --user`,
ubuntu-appindicators) on Xvfb, a normal user without sudo, and the stock package set of Ubuntu Desktop, that is **without**
`gir1.2-ayatanaappindicator3-0.1`: `install.sh` must print the apt command, the tray started from Activities must offer
Install Packages…, which installs it with `pkexec` (in CI a polkit rule, `/etc/polkit-1/rules.d/49-pi-agent-tray-ci.rules`,
answers yes for that user and `/usr/bin/apt-get` only, instead of a person typing the password into GNOME's dialog), then
the real mouse clicks through the menu GNOME Shell draws (items found by OCR), the dialogs answered with the keyboard,
both switches read back in words, autostart across a log out and in, Quit leaving Pi Web running, the menu in Traditional
Chinese, and two new chats with no warning. See docs/TESTING.md, 0.2.28 part 3.

**Not verified.** A person clicking the menu on a real Ubuntu desktop with a real login (CI runs GNOME Shell on Xvfb
without a display manager; the polkit dialog is replaced by a rule there); Wayland sessions (CI runs X11 under Xvfb; the indicator itself speaks D-Bus only, the dialogs are GTK 3, which runs on Wayland);
Settings → Omnigent on Ubuntu 22.04 (it shows `DEPENDENCIES_MISSING` there: the Omnigent plugin wants tmux 3.3 or later and 22.04 ships 3.2a; the tray itself works on 22.04, docs/TESTING.md 0.2.28 part 3); other desktops (KDE Plasma reads StatusNotifierItem natively; desktops without a StatusNotifier host show nothing, and
Ubuntu's AppIndicator library then falls back to the old XEmbed tray where there is one).

## Removing Pi Agent

The kit has no uninstaller. To remove an install: quit the Ubuntu tray, `pi-agent desktop remove` (the menu entry, the
tray's launcher and its autostart entry), `pi-agent stop`, `systemctl --user disable
pi-web.service woow-native-connection.service` and delete the two unit files from `~/.config/systemd/user` (on a Mac,
`launchctl unload` and delete the plist), then delete `$PI_AGENT_HOME`, which holds the port, the remote-access setting and
its password with everything else, and the tray's folder `~/.cache/pi-agent-tray` (its copy of the log, `state.json`, `tray.log`).

## Not in this release

The Mac menu bar app, the Windows tray and the Ubuntu tray (0.2.28; docs/MACOS-MENU-BAR-APP.md, docs/WSL2.md and "Ubuntu tray" above), access from other devices on WSL2, importing the login shell's environment, the
upstream app's bundled Node and slimmed tree, and its self-updater (see the plan's table of upstream's desktop features).
