# Woow Native OS Pi Agent

Install the full WOOWTECH **Pi Agent** stack **natively** on a developer/user
machine — macOS, Linux, or Windows — **not** inside a container. A 4th deployment
target alongside the PaaS (k8s), the Home Assistant add-on, and the k3s root image.

It assembles pinned upstream pieces (it does **not** fork pi-web): **pi-web**
(the settings UI + browser terminal), **Claude Code** + **Codex**, the
**Omnigent** and **Paseo** integrations, and the shared **skills / MCP** bridge —
then runs them under a per-OS service (systemd / launchd), as a normal user.

## Status

The historical host observations below predate the 0.2.8 candidate. Current CI
uses scoped runner installs; actual user Mac/provider, Windows WSL2 and HAOS
acceptance require separate host evidence.

| OS | State |
|---|---|
| **Linux** (Ubuntu/Debian; dnf-based best-effort) | ✅ installed + running + browser-verified · 24/24 smoke · since 0.2.28 the **Pi Agent Tray** panel indicator on Ubuntu desktops |
| **macOS** (arm64, 26.4 verified) | ✅ installed + running under launchd · 24/24 smoke · see [`docs/MACOS.md`](docs/MACOS.md) |
| **macOS** (Intel x86_64, 13.7 + 15.4 verified) | ✅ installs end to end with no compiler, Omnigent dependencies complete · since v0.2.5 · see [`docs/MACOS.md`](docs/MACOS.md#intel-macs-x86_64) |
| **Windows (WSL2)** | ⏳ reuses the Linux path; since 0.2.28 the **Pi Agent Tray.exe** tray for the Windows side · see [`docs/WSL2.md`](docs/WSL2.md) |

**0.2.30 moves Pi Web from 0.25.0 to 0.26.1** (upstream `5e5d582`, Next.js
16.5.1, Pi SDK 1.12.0), on macOS, Ubuntu/Linux and WSL2 (draft; it follows
0.2.29, pull request 49, which is not released yet). What you get from
upstream, among others: pasting a file into the input as an attachment,
quoting text selected in the Markdown preview, a table of contents in the
Markdown preview, the progress of running subagents, syntax colours in the
file read and write cards, Page Up / Page Down in the input scroll the chat,
renaming with an input method in the file list no longer submits early, and
**the terminal follows the app theme by default** (with a light theme it turns
light; its theme button brings dark back). Two security changes of upstream
apply: **API reads from another origin of the same site are refused** (#2328;
same-origin pages and the kit's own Settings pages pass, checked in CI over
`127.0.0.1` and over the tailnet name with access from other devices on), and
Pi Web drops the Next.js preview-mode header in its own start (#2381), so the
preview-mode id published in every Pi Web tree no longer opens anything; the
installer's start script keeps rotating that id as a second guard. Upstream's
"Phone Access from Anywhere" belongs to its desktop app and is not part of this
installation. The Omnigent plugin moves to `0.3.53-antigravity.0` and Agent
Connect to `0.1.35-antigravity.0` (draft packages from unmerged pull requests;
0.2.30 is released only after they are merged and packed again from `main`):
their Pi Web adapter is made on 0.26.1, so the kit no longer carries its own
copy, the home page no longer shows the Omnigent hint under "Get started", and
**ws is 8.23.4 everywhere** (four high denial-of-service advisories of
2026-12-30/31 for ws up to 8.23.3; 0.2.29 ships Pi Web's ws 8.23.1 and the Paseo
daemon's ws 8.23.0). The AI 帳號 patch applies on top unchanged. After the
upgrade, Agent Connect installs its new Paseo runtime (`0.18.1-r1-379bf00e0178`)
in the background at the first start. Upgrade from 0.2.29: run
`./install.sh` from the 0.2.30 checkout with the 0.2.30 Pi Web artifact, then
**restart Pi Web once** from a terminal on that machine (`pi-agent restart`);
the restart ends the conversations that are running. Logins, sessions,
settings and the AI 帳號 are kept. Before the upgrade, keep a copy of
`$PI_AGENT_HOME/data/settings.json` and, if it exists,
`$PI_AGENT_HOME/data/models-store.json`, as for 0.2.25 (whether Pi SDK 1.12
rewrites them was not checked). Way back: reinstall from the v0.2.29 tag with
its own `piweb-0.25.0-*` artifact and restart Pi Web; if Pi Web 0.25.0 then
does not read your settings or saved models, stop it, put those two files back
and start it again. See the
[release notes](docs/RELEASE-PREPARATION.md#0230).

白話摘要（0.2.30，草稿）：

- Pi Web 從 0.25.0 升到 0.26.1（Mac、Ubuntu、WSL2 都一樣）。新功能例如：檔案可以直接貼進輸入框當附件、Markdown 預覽可以引用選取的文字、有目錄、看得到子代理的進度；用輸入法在檔案列表改名不會提早送出。
- 終端機預設跟著畫面主題：用淺色主題的話終端機會變淺色，按終端機上方的主題按鈕可以換回深色。
- 安全性：同一個網站但不同來源的 API 讀取會被拒絕；本機和遠端（tailnet 名稱）開啟都測過可以正常用。Pi Web 自己會丟掉預覽模式的標頭，安裝程式的啟動腳本照樣每次換新密鑰，當第二層保護。
- 外掛換成 Omnigent 0.3.53、Agent Connect 0.1.35（目前是還沒合併的草稿封包，外掛合併、從 main 重新打包之後才能發這版）。它們的 Pi Web 轉接補丁已經是給 0.26.1 的，所以安裝套件不再自己帶一份；首頁「Get started」下面的 Omnigent 提示拿掉了。AI 帳號補丁沒換。
- ws 全部換成 8.23.4：ws 8.23.3 以前有 4 個高風險的阻斷服務公告（12-30／31）。0.2.29 的 Pi Web 是 8.23.1，Agent Connect 的 Paseo 背景服務（WebSocket 伺服器）是 8.23.0。升級後第一次啟動，Agent Connect 會在背景裝新的 Paseo runtime。
- 升級後要在那台電腦的終端機重新啟動 Pi Web 一次（`pi-agent restart`），會中斷正在進行的對話。升級前先備份 `data/settings.json`（有的話連 `data/models-store.json`）。要退回：用 v0.2.29 的 tag 和它自己的 Pi Web 檔重新安裝，再重新啟動 Pi Web。

**0.2.29 fixes access from other devices behind `tailscale serve`** (draft).
When another program holds Pi Web's port on a network address only --
`tailscale serve` of the same port on the tailnet address, found on a real
Mac -- Pi Web falls back to `127.0.0.1` as in 0.2.28, and now **keeps the
password** of `pi-agent remote` there (0.2.28 dropped it, and `tailscale
serve` forwards the tailnet to `127.0.0.1`). With access on, this machine's
tailnet name (`*.ts.net`) is allowed as a Host, so tailnet devices get the
login instead of 403 "Untrusted request". `pi-agent remote status` now reads
what runs (`Pi Web now: listening on every interface / on 127.0.0.1 only /
nothing listens`) and names another program on Pi Web's port. Known: with
access **off**, a `tailscale serve` of Pi Web's port still hands Pi Web out
without a password to a device that opens `http://<tailnet IP>:PORT` (so
since 0.2.28); 0.2.29 warns about it and says how to end the serve
(`tailscale serve reset`), it does not block it. Pi Web 0.25.0, the plugins,
the AI 帳號 patch and the desktop apps are those of 0.2.28. Upgrade from
0.2.28: run `./install.sh` from the 0.2.29 checkout with the 0.2.29 Pi Web
artifact (on a Mac the 0.2.29 pkg), then `pi-agent restart`. See the
[release notes](docs/RELEASE-PREPARATION.md#0229).

白話摘要（0.2.29，草稿）：

- 「允許其他裝置存取」開著、而 tailscale serve 佔住同一個連接埠時，Pi Web 會改成只聽本機（跟 0.2.28 一樣），但現在**照樣要密碼**；0.2.28 在這種情況會變成不用密碼。
- 開著遠端時，這台電腦的 tailnet 名稱（`*.ts.net`）可以直接打開登入畫面，不會再出現 403「Untrusted request」。
- `pi-agent remote status` 會照實講 Pi Web 現在聽在哪裡（所有介面／只有本機／沒在聽），也會講出還有哪個程式佔著同一個連接埠。
- 已知問題：遠端**關著**時，如果 tailscale serve 佔著 Pi Web 的連接埠，別台裝置用 tailnet IP 打開還是不用密碼（0.2.28 起就有）。0.2.29 只會警告、並說怎麼關掉（`tailscale serve reset`），沒有擋。
- Ubuntu GNOME 托盤的自動測試修好了找圖示的方法（只改測試）；Pi Web、外掛、AI 帳號、桌面程式都沒換。升級後在那台電腦跑一次 `pi-agent restart`。

**0.2.28 adds the desktop apps: Pi Agent.app, a menu bar control on macOS,
Pi Agent Tray.exe, a tray for Pi Agent on WSL2, and Pi Agent Tray, a panel
indicator on Ubuntu desktops** (draft). All three are
controls of the kit's own service: every item runs the install's own
`pi-agent` command, and none starts a Pi Web of its own. The Mac and Windows
apps are forks of upstream Pi Web's desktop apps (MIT) without their
self-updaters, the Ubuntu tray follows the Mac menu item for item; the update
check opens the kit's release page and never downloads. The Mac and Windows
apps are not code-signed yet: on Windows, SmartScreen says "Unknown publisher" the
first time (More info → Run anyway; see [`docs/WSL2.md`](docs/WSL2.md)), and
the tray has not been tried on a real Windows PC. Inside the install `pi-agent` changes (on macOS,
`pi-agent restart` now waits for launchd between stop and start; `pi-agent tray` on Linux) and Linux installs get
`bin/pi-agent-tray` with its two icons; Pi Web
0.25.0, the plugins, the AI 帳號 patch and the desktop controls are those of
0.2.27. See the [release notes](docs/RELEASE-PREPARATION.md#0228).

- **macOS**: the pkg puts `/Applications/Pi Agent.app` next to
  `Pi Agent.command`: a π in the menu bar with the status and port of Pi Web,
  Open Pi Web, Restart, Port…, Allow Access from Other Devices (off by
  default, password 0600), Check for Updates…, Open This Menu at Login, and
  Quit (Pi Web keeps running). See
  [docs/MACOS-MENU-BAR-APP.md](docs/MACOS-MENU-BAR-APP.md).
- **Ubuntu desktop** (part 3 of the candidate): **Pi Agent Tray**, a π in the
  panel with the Mac menu's items (status and port, Open Pi Web, Restart,
  Show Pi Web Log, Allow Access from Other Devices, Port…, Start Tray at Login,
  Check for Updates…, Quit; English and Traditional Chinese). One Python file
  on Ubuntu's own `python3-gi`, GTK 3 and AppIndicator packages (no pip).
  Ubuntu Desktop 22.04 and 24.04 do not install
  `gir1.2-ayatanaappindicator3-0.1`: `./install.sh` prints the one-line
  `sudo apt install …` for what is missing, and `pi-agent tray deps` (or the
  tray's own Install Packages… button) installs it after a password prompt.
  `./install.sh` puts the tray in the install and its launcher in the
  applications menu in a desktop session, `pi-agent tray` starts it, Start Tray
  at Login writes an XDG autostart entry for the tray only. The switches show
  their state in words ("…: On / Off"), since GNOME draws no check marks. See
  [docs/DESKTOP-CONTROLS.md](docs/DESKTOP-CONTROLS.md#ubuntu-tray-native-0228).
- **Windows (WSL2)**: `Pi Agent Tray.exe` keeps the WSL distribution running
  while it runs (WSL otherwise stops it seconds after the last Windows program
  that uses it ends, and Pi Web with it), opens Pi Web in the Windows browser
  at `http://localhost:<port>`, and offers restart, stop and start, the port,
  the update check, Start at Login for the tray, and access from other
  devices shown as not available on WSL2. See [`docs/WSL2.md`](docs/WSL2.md).

白話摘要（0.2.28）：

- Mac 選單列多了一個 π（Pi Agent.app）：看 Pi Web 狀態、打開、重新啟動、換連接埠、允許其他裝置存取（預設關）、檢查更新（只告訴你，不自動下載）；結束選單不會停掉 Pi Web。
- Ubuntu 桌面多了「Pi Agent 托盤」：上方面板一個 π，選單和 Mac 一樣（狀態、打開、重新啟動、紀錄、其他裝置存取、連接埠、登入時啟動托盤、檢查更新、結束）；用 Ubuntu 的 python3-gi／AppIndicator 套件，不用 pip；安裝時會放進應用程式選單。Ubuntu 22.04／24.04 桌面版預設少一個套件 `gir1.2-ayatanaappindicator3-0.1`：安裝程式會印出 `sudo apt install …` 那一行，或執行 `pi-agent tray deps`、在托盤跳出的視窗按「安裝套件…」，輸入密碼就裝好；開關直接寫「開／關」（GNOME 不畫勾勾）。
- Windows 多了「Pi Agent 托盤」：開著它，WSL 裡的 Linux 和 Pi Web 就會一直開著；可以打開 Pi Web、重新啟動／停止／啟動、換連接埠、檢查更新、設定登入時啟動托盤；WSL2 上不提供其他裝置連線。
- 兩個都只是遙控器，所有動作都交給既有的 `pi-agent` 指令；Mac 上 `pi-agent restart` 修好了「停止後馬上啟動會失敗」的問題。
- 都還沒有簽章；Windows 第一次開托盤會跳 SmartScreen「不明的發行者」，按「其他資訊」→「仍要執行」。GitHub 的 Mac 和 Windows 機器上自動測過每個項目；Mac 真機還要有人點過一次，Windows 真機 0.2.28 不測。

**0.2.27 removes the warning that Pi Web showed in every new conversation**:
"Host-provided extension packages must be declared in peerDependencies with a
"*" range, not dependencies: @earendil-works/pi-coding-agent. Installed copies
can bypass the extension loader and create duplicate runtime modules." Pi SDK
1.11 (in Pi Web 0.25) says this about any extension package that lists the Pi
SDK as its own dependency, and Agent Connect `0.1.33-antigravity.0` did. Agent
Connect `0.1.34-antigravity.0` declares the SDK as a peer that the host provides
(Pi Web's own copy, as before: the kit links the plugins to Pi Web's
`node_modules`), and the Omnigent plugin `0.3.51-antigravity.0` only pairs it
(the same plugin source and the same combined adapter `56e35da1...`, so the AI
帳號 patch is unchanged). Both are built from the commits on their `main` that
`candidate-packages/manifest.json` names and are not released separately.
Nothing else changes: Pi Web 0.25.0, the AI 帳號 patch, the desktop controls of
0.2.26 and Agent Connect's runtime revision (`0.18.1-r1-650ff47586d4`) are those
of 0.2.26. Upgrade from 0.2.26: run `./install.sh` from the 0.2.27 checkout with
the 0.2.27 Pi Web artifact, then restart Pi Web once from a terminal on that
machine (`pi-agent restart`), which ends the conversations that are running.
Way back: reinstall from the v0.2.26 tag with its own artifact (the warning
comes back); the two plugins go back together. See the
[release notes](docs/RELEASE-PREPARATION.md#0227).

白話摘要：

- 0.2.27 修掉 Pi Web 每開一個新對話就跳出的「Host-provided extension packages…」警告：Agent Connect 不再自帶 Pi SDK，改用 Pi Web 提供的那一份。
- 只換了 Agent Connect 和 Omnigent 外掛兩個套件；Pi Web 0.25.0、AI 帳號、0.2.26 的桌面控制都沒變。
- 升級後要在那台電腦的終端機重新啟動 Pi Web 一次（`pi-agent restart`），重啟會中斷正在進行的對話。

**0.2.26 adds the controls of upstream Pi Web's desktop app to Pi Agent's own
service, on macOS, Ubuntu and WSL2** (the Mac menu-bar app and the Windows tray
come later and will use them). `pi-agent port 30142` changes Pi Web's port and
keeps it: a reinstall or an upgrade no longer puts it back to 30141, and a port
that another program holds (for example upstream's Pi Web desktop app, which
also uses 30141) is refused with a free one suggested, and makes the service
stop with a plain message instead of restarting every few seconds.
`pi-agent remote on` lets other devices on your network (a phone, a tablet,
another computer) open Pi Web, behind a password you set with `pi-agent remote
password`; **it is off by default**, the password is kept in a file only you
can read, every browser then signs in (this machine's too), and the connection
is plain HTTP, so turn it on only on a network you trust or over a VPN: whoever
has the password can run commands on this machine. It needs Pi Web 0.25 (Pi
Agent 0.2.25 or later) and is **not available on WSL2 yet** (localhost only).
`pi-agent update-check` tells you whether a newer Pi Agent is out and how to
update; it never downloads or installs anything itself (upstream's
self-updater would replace the patched Pi Web). `pi-agent open` also opens the
Windows browser from WSL2. On an Ubuntu desktop the installer adds **Pi Agent**
to the applications menu (it opens Pi Web in the browser), and `pi-agent
autostart on|off` chooses whether the Pi Web service starts by itself (no
browser opens at login). A new port or a change of remote access takes effect
when Pi Web restarts, which ends the conversations that are running in it: the
commands ask first (or take `--restart` / `--no-restart`) and never restart
from inside Pi Agent; run the restart from a terminal on that machine. Upgrade
from 0.2.25: run `./install.sh` from the 0.2.26 checkout with the 0.2.26 Pi
Web artifact, then restart Pi Web once from a terminal (`pi-agent restart`).
Pi Web itself (0.25.0), the plugins and the AI 帳號 patch are those of 0.2.25.
See [`docs/DESKTOP-CONTROLS.md`](docs/DESKTOP-CONTROLS.md) and the
[release notes](docs/RELEASE-PREPARATION.md#0226).

白話摘要：

- `pi-agent port` 換 Pi Web 的 port，重裝或升級都會保留；`pi-agent remote on` 讓同網路的其他裝置用密碼連進來（預設關閉，WSL2 還不能用）。
- `pi-agent update-check` 只告訴你有沒有新版、怎麼更新，不會自己下載；Ubuntu 桌面會多一個「Pi Agent」選單圖示，`pi-agent autostart off` 關掉之後重裝也會維持關閉。
- 換 port 或開關遠端連線都要重新啟動 Pi Web 才生效，重啟會中斷正在進行的對話，請在那台電腦的終端機執行。

**0.2.25 moves Pi Web from 0.10.0 to 0.25.0** (upstream `167d493`, Next.js
16.5.1, Pi SDK 1.11.0), on macOS, Ubuntu/Linux and WSL2, with the Omnigent
plugin `0.3.50-antigravity.0` and Agent Connect `0.1.33-antigravity.0`, whose
Pi Web adapters were rebuilt for 0.25.0 (same plugin and Agent Connect
behaviour; built from the commits that `candidate-packages/manifest.json`
names, not released separately), and the Settings › AI 帳號 patch rebuilt on
top of them. What you get from upstream, among others: the redesigned sidebar
(all projects as folding groups, pin and archive), side chat (`/side`), file
tree management (rename, delete, move, undo) and editing text files in place,
several terminal tabs per folder, Web cards, stopping a subagent, and a batch
of security fixes: Pi Web's pages may only be framed by Pi Web itself
(`frame-ancestors 'self'`), the Pi Web password no longer reaches the agent's
programs and terminals, failed logins sent together are throttled, and Pi Web
rotates its own preview-mode secrets at every start (the installer's start
script keeps rotating them as well, as a second guard). **Tool presets are now
remembered per project** (upstream #2206): choose your tools once more in each
project after the upgrade. Pi Web's "new version" notice is off and
`pi-web update` is refused in this installation, because Pi Web is updated with
Pi Agent (it would install an unpatched Pi Web from npm). Pi SDK 1.11 keeps
file names with U+3000 and other Unicode spaces as written, the fix the
installer used to patch in; the installer now checks that and says so. Upgrade
from 0.2.24: run `./install.sh` from the 0.2.25 checkout with the 0.2.25 Pi Web
artifact, then **restart Pi Web once** (`pi-agent restart`, or `systemctl
--user restart pi-web.service` on Linux, from a terminal on that machine, not
from a conversation running on it); the restart ends the conversations that are
running at that moment (on a Mac the Omnigent host can outlive it, as before).
Logins, sessions, settings and the Antigravity Runtime are kept; Agent Connect's
runtime revision is unchanged. Before the upgrade, keep a copy of
`$PI_AGENT_HOME/data/settings.json` and, if it exists, of
`$PI_AGENT_HOME/data/models-store.json`: Pi SDK 1.11 rewrites some keys of the
first and migrates saved image models in the second. Way back: reinstall from
the v0.2.24 tag with its own `piweb-0.10.0-*` artifact, then stop Pi Web
(`pi-agent stop`) and Agent Connect (`pi-paseo stop`), put those two files back
one by one, start Pi Web again (`pi-agent start`), then start Agent Connect
again (`pi-paseo start`, or Settings › Plugins › Agent Connect): `pi-paseo stop`
turns it off until it is started. Only those two files go back to their state
before the upgrade; do not put back the whole `data/` folder: that would also
undo the sessions, logins and AI 帳號 saved since the upgrade. See the
[release notes](docs/RELEASE-PREPARATION.md#0225) and
[`docs/OPERATIONS-GOTCHAS.md`](docs/OPERATIONS-GOTCHAS.md) §30.

**0.2.24 adds `pi-agent prune-speech-models`, an opt-in way to remove the
Paseo speech models that Agent Connect 0.1.31 and earlier downloaded.**
Installations that ran 0.2.22 or earlier with voice dictation on (it was on by
default then) keep about 631 MB of models in
`data/pi-paseo/daemon/models/local-speech`, which nothing reads once dictation
is off (the default since 0.2.23). Nothing is removed automatically: run
`pi-agent prune-speech-models` yourself. It removes only that folder, and only
when voice dictation is off; it shows the size first and asks you to type
`yes` (`--yes` does not ask, `--dry-run` only shows). `pi-agent doctor` gives a
NOTE with the size and the command when the folder is there and dictation is
off. Everything else is unchanged from 0.2.23 (same Agent Connect, Omnigent
plugin, Runtimes, Omnigent 0.23.0, Paseo 0.18.1, Pi Web 0.10.0 and AI 帳號
patch). See [語音聽寫](#語音聽寫-voice-dictation) and the
[release notes](docs/RELEASE-PREPARATION.md#0224).

**0.2.23 fixes small items left by 0.2.22.** `./install.sh shared-prune
[--dry-run]` removes the Runtime copies that releases, rollbacks and
recoveries keep (see [Upgrade, rollback, recovery](#upgrade-rollback-recovery)),
never the live version or the rollback copy; `shared-recover` with nothing to
recover exits with status 0; a refused `shared-rollback` that failed before
anything moved leaves no `.shared-runtime-recovered-*` folder; the default
(Antigravity) install keeps the Runtime's npm cache in the installation (or
in `PI_AGENT_NPM_CACHE`), not in `~/.npm`. **On a Mac** a plain `./install.sh` (and `pi-agent-adopt-logins`)
now removes the link to the user's `~/.claude/.credentials.json` that
`pi-agent-adopt-logins` of 0.2.21 and earlier made, so this installation's
Claude Code stops using the user's login: sign in once on Settings › AI 帳號 ›
Claude Code. **Agent Connect** moves to `0.1.32-antigravity.0` and the
Omnigent plugin to `0.3.49-antigravity.0` (built from the commits that
`candidate-packages/manifest.json` names; not released separately): a start
after a stop no longer stays at "starting", an owner file left with group
permissions by an older release is narrowed to 0600 instead of blocking every
start, and Settings › Agent Connect checks a start every second (was every 5
seconds) until the plugin reports the service running, so the 服務狀態 row
and the "ready" notice change together, and it shows a plain reason and its
code whenever the service is in a failed state. Voice dictation is now off by default: the first start no
longer downloads Paseo's speech models (about 630 MB); a value the owner set
is kept, and models an earlier Agent Connect downloaded stay in
`data/pi-paseo/daemon/models` until removed by hand. After the upgrade a running Agent Connect keeps serving and reports
`RESTART_REQUIRED` once: stop and start it (Settings › Agent Connect, or
`pi-paseo stop` then `pi-paseo start`) and it runs the new runtime revision
`0.18.1-r1-650ff47586d4` with the same `PASEO_HOME`. Both Runtimes, Omnigent
0.23.0, Paseo 0.18.1, Pi Web 0.10.0 and the AI 帳號 patch are unchanged from
0.2.22. See the
[release notes](docs/RELEASE-PREPARATION.md#0223).

**0.2.22 adds the official shared Runtime commands and the Settings › AI 帳號 tab.**
`./install.sh shared-release 0.1.6`, `shared-rollback` and `shared-recover`
install, roll back and repair the official Runtime releases (the same bytes
as PaaS and the HA add-on) in an installation of their own; see
[Official shared Runtime](#official-shared-runtime). A normal installation
keeps its bundled Antigravity Runtime `0.1.7-antigravity.1`. Pi Web gets the
AI 帳號 tab of the other packages: saved Claude Code and Codex logins for this
installation. It changes this installation's logins only: it never writes
through a link into the user's own home, and on a Mac this installation's
Claude Code now keeps its login in a keychain item of its own
(`Claude Code-credentials-` and 8 hex digits), so the page never changes or
deletes the login of the user's own Claude Code (the item
`Claude Code-credentials`) ([docs/AI-ACCOUNTS.md](docs/AI-ACCOUNTS.md)).
**On a Mac, Claude Code in Pi Agent is signed out after this upgrade** when it
used the Mac's own Claude Code login until now (0.2.21 and earlier did):
sign in once on Settings › AI 帳號 › Claude Code. Nothing is copied from the
user's login. Agent Connect, the Omnigent
plugin, Omnigent 0.23.0 and Paseo 0.18.1 stay at the 0.2.21 versions. See the
[release notes](docs/RELEASE-PREPARATION.md) for verification and limits.

**0.2.20 fixes a fault of the Antigravity model switch and false failures of `pi-agent doctor`, lets `pi-agent doctor` say whether the kit's Omnigent patches are in place, on Linux writes those patches before anything can start the host, and takes internal details of the maintainers' own machines out of the public content.** Nothing else changes: the same Omnigent 0.23.0, the same plugin and Agent Connect code. Upgrading from 0.2.18, read 0.2.19 below as well: all of it applies.

- **The model switch reads agy's list only where agy draws it, under the input box.** In 0.2.19, when nothing at all was drawn under the box, a message of yours in the conversation that started with `>` and ended with the model's id could be taken for the highlighted row of a list, and the switch pressed Enter with no list open; it then answered that agy had not confirmed the switch (no other model could be picked that way). The key hint of a list (`enter Select`) anywhere on the screen also counted as an open list. Now, with nothing under the box, the switch answers that agy did not show the model, clears the box and sends no other key. Only a test's fake terminal has drawn that screen; no screen of a real agy has shown it. [docs/OMNIGENT-PATCHES.md](docs/OMNIGENT-PATCHES.md), "Only what is under the box".
- **The fix reaches a host at a restart at which nothing runs from its Omnigent, like every change to the Omnigent files.** The installer does not restart a Pi Web that is running. On Linux type `pi-agent restart` in a terminal on that machine, not in a conversation that runs on it (the restart ends the conversations of that host; one host at a time). On a Mac stop the host first, then restart Pi Web ([docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 28, "The one restart"). A conversation in a native terminal (Claude Code, for one) that is still open keeps a process of that Omnigent running across the restart, and the fix then waits for a later start: close those conversations first. `pi-agent doctor` now says whether the patches of the kit are in place and whether the host started before they were written. Nothing is reinstalled: at that start the kit replaces the function that 0.2.19 inserted, in its place. Until then the host keeps the function of 0.2.19.
- **On Linux the patches are written before the host can start.** `pi-web.service` now runs the patch step on its own first, as its `ExecStartPre=`, and the rest of Pi Web's start after it. `woow-native-connection.service`, which starts the host, is ordered after `pi-web.service`, and systemd does not count `pi-web.service` as started before that first step has ended. In 0.2.19 the step ran inside Pi Web's start, which systemd counts as started at once, so the host could be started while the step was still to come or writing (found by the AI review in the unit files; reproduced with a real systemd and two test units, not seen on a host). The installer writes the new unit, and a Pi Web that is running keeps its old start until the one restart above. On a Mac nothing changes: launchd runs only Pi Web's start script, which runs the step before it starts Pi Web.
- **`pi-agent doctor` no longer reports failures that are not real.** It looks only at folders named the way Omnigent names a conversation folder (0.2.19 judged Codex's `process-owners` as a conversation), and a folder without `owner.pid` is what is left of a conversation that ended, which gets a NOTE (0.2.19 took a recent one for an open conversation and reported its missing `tool_relay.json` as a failure). Such a folder no longer hides an older conversation that has an `owner.pid`, an `owner.pid` that holds no pid or cannot be read gets a NOTE (0.2.19 stopped with an error on one it could not read), and a conversation resumed since the host started is judged (its `owner.pid`, which Omnigent writes again at every turn, counts as activity). `--recent` is still accepted and does nothing. It also says whether the Omnigent patches of the kit are in place (it asks the patch step with `--check`, which writes nothing) and warns when the host started before they were written. This fix works as soon as the installation is done.
- **Internal details are out of the public content.** Documents, tests and the documents inside the bundled packages no longer name the maintainers' own machines, accounts, gateway models or services. The plugin and Agent Connect are the same code, rebuilt with those documents (`0.3.46-antigravity.0` and `0.1.30-antigravity.0`, from `0.3.45-antigravity.0` and `0.1.29-antigravity.0`), and the older packages are no longer kept in `candidate-packages/`. The published history and the earlier releases still carry what was removed.
- **Still open from 0.2.19**, not changed by this release: the limits that 0.2.19 lists below, and the minor findings of its review that were left for later, among them a model switch right after an agent's MCP servers changed, which can be counted as applied without being typed (read in the code, not seen): [docs/OWNED-DRAFT-AUTHORITY-REVIEW.md](docs/OWNED-DRAFT-AUTHORITY-REVIEW.md), "Known limits".
- It bundles Agent Connect `0.1.30-antigravity.0`, Omnigent plugin `0.3.46-antigravity.0` (built from the source commit that `candidate-packages/manifest.json` names, which has to be in the history of that repository's `main` before the kit is tagged) and shared runtime `0.1.7-antigravity.1`, which are not released separately.
- **No person has read the source changes in this release.** AI agents wrote them and AI agents checked them. What was run, and what was not: [docs/TESTING.md](docs/TESTING.md). Changes and upgrade notes: [docs/RELEASE-PREPARATION.md](docs/RELEASE-PREPARATION.md#0220).

**0.2.19 moves the Omnigent that Pi Agent runs from 0.16.0 to 0.23.0, the release that the kit's Antigravity model switching is written for, and checks the disk before it installs.** Changing the model of an Antigravity conversation from the page also needs a server that forwards the change to the host and offers an Antigravity model list, for example Omnigent 0.23.0 with a model-options route for Antigravity; the kit supplies the host side only.

- **Each Omnigent host needs one restart, one host at a time.** A running host keeps the Omnigent it started with, so after the upgrade it is still on 0.16.0 until it is restarted, and the restart ends the conversations that are running on it. On Linux type `pi-agent restart` in a terminal on that machine, not in a conversation that runs on it: Pi Web takes the host down with it, and when they start again the plugin replaces its Omnigent with 0.23.0 (about 1.2 GB of new files, and it wants about 2.2 GiB free when it starts; it keeps the old Omnigent as the way back, about 565 MiB more on the disk, until a host that it started has connected from the new one, and for 7 days at most). On a Mac a host outlives a Pi Web restart, so a restart only leaves the upgrade pending, and the plugin will not stop the host that the plugin of 0.2.18 started there: a Mac has no `/proc`, so that host's receipt has no start time, and the plugin signals only a process that it can prove is its own host (`pi-omnigent repair --update` then answers `OMNIGENT_UPGRADE_PENDING` with the reason `quit-by-hand`, which says to quit the `omnigent host` process by hand once and run the same command again, and nothing is stopped or replaced). Stop that host by hand once (the commands are in section 28, "The one restart", under "Mac"), then run `pi-omnigent repair --update`; a host that the new plugin starts records its start time, so the replacement after this one does not need that. No Mac has run this upgrade, and the plugin's Mac code was run only against the `ps` of a Linux machine and test doubles. `pi-omnigent repair --update` and `pi-omnigent repair --rollback` refuse, before they stop anything, when something other than the plugin's own host and what runs below it would keep the old copy in use, and when they are typed inside a conversation that runs on that host (a command typed into the native terminal of such a conversation is not recognised: from there the host is stopped and the command ends with it). Then run `pi-agent doctor`: [docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 28.
- **`pi-agent doctor` is new, and only reads.** It says whether the host of this install started after the Omnigent that is installed now, whether the folder the host builds its conversation folders in is a real folder of yours, and whether the newest Codex, Pi and Antigravity conversation has its `tool_relay.json` and, for Codex, an `mcp_startup.json` that shows Omnigent's own MCP server ready. It never opens `tool_relay.json`, which holds a credential. Exit status 1 means something is wrong.
- **Free disk space.** A new installation needs about 6 GB free (5.6 GiB with Antigravity, 5.0 GiB without; 1.2 GB of it is the copy of Omnigent that Pi Web installs by itself) and an update over 0.2.18 about 3.9 GiB (3.8 GiB with a prebuilt Pi Web), because the plugin that replaces Omnigent after the installation wants the old copy, a new one and 1 GiB free at that moment (about 2.2 GiB), on top of what the installation wrote; a copy that an earlier replacement still keeps (below) counts as well. `install.sh` now checks before it changes anything, and says how much is missing. Until 0.2.18 a full disk showed up half way through the installation, and the plugin's message blamed the network. `PI_AGENT_MIN_FREE_MB=<MiB>` asks for another amount and `0` skips the check.
- **Of the four limits listed under 0.2.18 below,** Omnigent 0.23.0 itself ends two. A message from a narrow screen is no longer reported as not delivered although agy has it (0.23.0 joins the lines agy wrapped; tried on a test bed in a terminal 48 columns wide, not from a phone). With session-home, Codex, Pi and Antigravity conversations get Omnigent's own tools again, because 0.23.0 builds their folders from `OMNIGENT_DATA_DIR`, which the plugin sets to a real folder (tried on a test bed with Antigravity; `pi-agent doctor` checks it on your host). The model menu and the instructions of an agent for Antigravity are not in 0.23.0 either: section 28 says what this release does about them.
- **Omnigent's dependencies are pinned to the kit's lock on every platform, and only some installs check hashes.** Until now only an Intel Mac installed them that way, and everywhere else uv chose the newest releases of the day, which nobody had run together with this Omnigent. Hashes are checked in the kit's own environment (installed with `--require-hashes`) and in the download that the plugin does before it replaces an Omnigent that it already manages (the update from 0.2.18). The plugin's first installation of an Omnigent, on a machine that has none, pins the versions and checks no hash (`uv tool install` cannot). For a host that had resolved freshly (Linux, Apple silicon) the move is also a change of dependencies: on the host that was measured, 26 of the 94 packages go back to older releases (for example `claude-agent-sdk` 0.2.176 to 0.2.163, `fastapi` 0.162.0 to 0.142.2, `starlette` 1.10.0 to 1.7.0, `pydantic` 2.14.2 to 2.13.5, `sqlalchemy` 2.1.6 to 2.1.1), 4 move up (`omnigent`, its two sibling packages and `certifi`) and 64 stay: [docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 28, "Dependencies". `PI_OMNIGENT_UV_CONSTRAINTS=` (set, and empty) in the environment of Pi Web turns the lock off.
- **Antigravity conversations in Omnigent get three fixes that Omnigent 0.23.0 lacks, and Pi's model picker keeps its fix.** They are small patches that Pi Agent applies to the Omnigent it installs, before a host starts from it, and that step aside once Omnigent has the same: the host lists agy's models and switches a conversation's model (the web page that ships with Omnigent 0.23.0 has no model menu for Antigravity; a server that has one carries its own), a conversation finds its own agy port instead of scanning the host's ports too early and the wrong ones, and an agent's instructions reach agy as an always-on rule. On 0.23.0 Pi's picker still lists the models of a gateway declared in `models.json`. [docs/OMNIGENT-PATCHES.md](docs/OMNIGENT-PATCHES.md) lists them. They were run against the files of the 0.23.0 wheel. The model switch was also tried five times, on 2026-12-18 and 19, against a real agy 1.5.25 in real tmux, with this kit's host side and a loopback copy of a 0.23.0 server's code, the page's calls replayed over HTTP. The first run passed 12 of 13 cases; the second passed the picks, the refusals and a pick racing a message, and failed the first pick on a conversation that was asleep 5 times out of 5. The third showed the answer to that (a pair of keystrokes that makes agy read its empty list again) working and found two more faults: the first pick on a woken conversation that had a history was refused as busy 11 times out of 12, and a pick about 0.1 s after the first message of a new conversation was answered 200 with nothing typed. The fourth, on the text that corrects both, switched 6 of 6 picks on conversations that had a history (right after a turn that failed, after wakes that resumed or started afresh, after two restarts of the host), refused 3 of 3 picks made while agy ran a command of its own, and refused 9 of 9 picks made 50 to 150 ms after the first message of a new conversation honestly (503, nothing typed), where the text before it answered 2 of 6 such picks with 200 for nothing. The fourth ran with the account's quota used up, so no turn ran on a model, and the replay of a long history that overlaps the typing could not be reproduced. A later test then found that a pick failed when agy's own list and its model catalog spelled one model's name differently, because a row of the list had to carry the catalog's name; a row is now recognised by the model's id, and agy's answer counts in the spelling of the catalog and in that of the row that was highlighted. The fifth run (quota still used up) switched 27 of 27 picks with that text, 22 of them as the first action on a conversation that was asleep and had a history (after `stop_session` or after a restart of the host); in a case that the run made on purpose with a wrapper that changed the spelling of `agy models`, the text before it failed 3 picks of 3, and agy's list and `agy models` agreed by themselves in all the picks made without the wrapper. [docs/OMNIGENT-PATCHES.md](docs/OMNIGENT-PATCHES.md) ("A real run" to "A fifth real run") has the numbers and what was not tried. None of the patches has run on a host that `install.sh` installed, and that agy 1.5.25 reads the rule file was not checked.
- **A first start after the upgrade can take minutes.** On Linux the plugin then replaces its copy of Omnigent, and `woow-native-connection.service` now waits for it instead of cutting it off after 3 minutes. The plugin downloads 0.23.0 first (142 MiB on a host whose dependencies were resolved freshly; 47 of the 94 packages differed on the day it was measured), sets the old Omnigent aside, installs the new one from that download without the network, and accepts the new one only when the plugin's guard passes, its launcher reports the pinned version and its own interpreter can import the modules that a host and its runners load. The old copy is not deleted then: the plugin keeps it as the way back (`pi-omnigent repair --rollback`, about 565 MiB more on the disk) until a host that it started has connected from the new copy, and for 7 days at most; "The way back to 0.2.18" says what that is worth. If anything fails it puts the old one back, and a replacement that was killed half way is finished or undone at the next start. About 1.2 GB of new files while it does; 10 to 27 seconds in the scratch runs, with a fast connection. If the disk has less than about 2.2 GiB free or a process still runs from the old Omnigent, the plugin leaves the old Omnigent in place and reports `OMNIGENT_UPGRADE_PENDING` with the reason (a warning in `pi-omnigent doctor` and `pi-omnigent status`, a notice in Settings whose repair button runs only the automatic path): free some space or end what runs from it, then restart again or run `pi-omnigent repair --update`. A download that fails (no network) changes nothing, and the plugin does not try again for 10 minutes (for 6 hours after a new copy that failed its checks or a replacement that was put back), counted from the failure and not moved by later starts, unless you run `pi-omnigent repair --update`, which always tries. The installation ends by saying so when the plugin has not replaced it (which Omnigent is still there, the plugin's reason or that it has not tried yet, and that command).
- **Going back to 0.2.18 is not automatic.** Installing 0.2.18 over 0.2.19 leaves the 0.23.0 that the plugin installed, and the plugin of 0.2.18 refuses it (`MAINTENANCE_PRESERVATION_REQUIRED`, "wrong-core-distribution-version-or-path"): the host does not start. On Linux there are two routes. While the plugin still has the copy of Omnigent that it replaced (it keeps it until a host that it started has connected from the new one, so on an ordinary Linux install that is until the first start of the host that succeeds, and 7 days at most), stop Pi Web, run `pi-omnigent repair --rollback` (the newer release is then held back: a start of Pi Web does not install it again, `pi-omnigent repair --update` does) and install 0.2.18 before Pi Web starts again. Without that copy, stop Pi Web, install 0.2.18, stop Pi Web again and run `pi-omnigent install-dependencies --update` (the plugin's own command; it took 9 seconds in a scratch run with most wheels already in the cache, and it downloads what the cache lacks). On a Mac the host has to be stopped by hand wherever Pi Web is stopped, and no way back has been tried on a Mac. `pi-omnigent repair --rollback` writes its request (the newer release is held back) before the first copy moves, so a rollback that is cut short, by a kill, a crash or a restart of the machine, does not turn into a new installation of the newer release: in a run with the real plugin and uv in a scratch folder the command was killed before each of the 34 changes that it makes below its state folder, and the next start, which downloaded nothing, found either the new copy live with the old one kept as before, or the old release live with the newer one held back. The kept copy is let go by the next replacement to another release that the plugin accepts; an explicit `pi-omnigent repair --update` on an install that is already on 0.23.0 reinstalls 0.23.0 and leaves the kept copy, its record and its 7 days as they were, so `--rollback` still goes back to 0.16.0. When the plugin cannot keep the old copy of a replacement that it accepted (the new copy is installed and working) it says so, with a warning and a failed `keep` step; the old copy then waits beside the tool folder, `--rollback` and an explicit `--update` answer that an earlier replacement is not finished (`pi-omnigent repair`, or the next start, finishes it) and change nothing. The steps, what was run with the real plugin and uv in scratch folders (the replacement that keeps the copy, `--rollback` and its refusals, the kill sweep, a copy that cannot be kept, an explicit `--update` on the new release, a host on a loopback server that releases the copy) and what was not (no 0.2.18 installer run, no server of yours, no Mac, whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote) are in [docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 28, "The way back to 0.2.18".
- **Archiving a Codex, Pi or Antigravity conversation removes what its host needs to continue it.** A 0.23.0 server tells the host to delete the conversation's folder and attachment caches 8 seconds after you archive it (Undo works within that time), when an agent closes a conversation, when a side chat is stopped and when a conversation is deleted; the plugin protects only Omnigent's idle sweep. This is how a server that already runs 0.23.0 behaves with every host that is connected to it, including a host that still runs 0.16.0, not something 0.2.19 adds. Whether an unarchived conversation can be continued was not tried. The folders of conversations that were abandoned without being archived are never removed, and on a host that runs tight they grow (one long-running host held 6.4 GB in 62 Codex folders): [docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 28, "Folders of conversations".
- **What changed since the first candidate of 0.2.19.** An AI review of that candidate found problems; the fixes below were written by AI agents and checked by AI agents, and no person has read them. *The upgrade itself:* the plugin no longer deletes the working Omnigent before it has downloaded the new one, as described above, and `pi-omnigent repair --update` starts the old host again when it cannot replace Omnigent, says why, and checks the disk before it stops anything. A managed Omnigent whose own metadata is missing or unreadable is replaced the same safe way instead of staying refused. *Telling you:* the plugin says why an upgrade is pending (disk with the sizes, what still runs from the old copy, a failed download, a refused new copy) and which command finishes it; the resume service finds the reason of a failed or busy boot wherever the plugin puts it and retries what clears up by itself; the installation's disk check counts the room the plugin wants (old copy, new copy and 1 GiB, so an update needs 4033 MiB, not 2868), shares one wheel cache and ends by saying when the replacement is still pending; and it refuses an install location with a blank in its path before it changes anything, because uv and the plugin cannot work in one. *Paper:* the way back to 0.2.18 is written down and was tried in part (the plugin's own steps, with the real plugins and uv in a scratch folder; not the installer of 0.2.18, a host, a server or a Mac); this page and the lock say which installs check hashes and what the change of dependencies is (above); and the page says what removes the folders of conversations (archive, close, stop, release and delete all make the runner remove them; the plugin protects only the idle sweep). *Antigravity and the patches:* switching an Antigravity conversation's model checks the input box, the row and agy's answer, clears what it typed when it fails, and passes the reason on; the Auto-mode hint in agy's input box is handled explicitly: the box counts as empty when it holds only one of agy's own mode hints; the Pi picker patch is in `omnigent-apply-patches.py --check`, and the apply step treats a host whose state it cannot tell as running. *Tests and CI:* the workflow of the repository (`.github/workflows/deployment-ci.yml`) is set up to build the real Omnigent 0.23.0 environment and to fail instead of skipping the layers that need it, to run with time limits, to run the disk, doctor and pin checks on the macOS runners, and to run a rehearsal of the real upgrade with the real uv and no server; whether it passed for a commit is shown by that commit's CI run, not by this page. The six owned suites stop their fixtures when a run is cut short, and the release gate refuses a review page whose acceptance sentence does not name this version or names another release as well. *The model pick, the lock and the gate:* the model pick that the page sends for an Antigravity conversation is answered by the host within one deadline of 13 seconds (14 at the very worst, so that a conversation that takes up to 5 seconds to wake still gets its answer inside the 20 seconds that the server waits), from one list of agy's models that the menu and the switch share, and says what it could not do instead of hanging; a conversation that is still starting is waited for until agy's idle footer ("? for shortcuts") is on the screen with its input box drawn above it (up to about 7.5 of the 13 seconds, then 503 `antigravity_native_not_ready`, "still starting"); a list that agy draws empty after a wake ("No matches", because its catalog is not loaded yet and it reads its list again only when a key arrives) is made to read it again by a pair of keystrokes (Backspace and the last character of the model's id) about every 0.8 seconds, and a box that does not read the command afterwards is cleared and refused (503 `antigravity_native_input_changed`); the input box is looked for where agy draws it, so the borders of a table or a code block above it are not taken for it; agy's answer "Model set to ..." is taken as soon as it is on the screen and new; a message that is being delivered refuses the switch (409 `antigravity_native_message_pending`), which is looked at again right before the command is typed, while the list is waited for, before every pair of keystrokes and right before Enter, so that only a message that takes its place in the few milliseconds between a look and the keystroke it guards, or something that does not go through Omnigent's own queue (a person typing in the terminal), can still collide with it; a lookup of the conversation's labels that fails answers 503 `antigravity_native_model_timeout` at once, and a switch that agy confirms after the request was answered is passed on to the server once. The text before the first of these changes was run once against a real agy 1.5.25 (12 of 13 cases passed; the one that failed, a pick on a conversation that had just been woken, is what the wait fixes), and the text before the last ones a second time (the picks, the refusals and a pick racing a message passed; the first pick on a conversation that was asleep failed 5 times out of 5, because agy's list stayed empty until a key arrived, and one pair of keystrokes sent by hand made it work 2 times out of 2); what was changed after those runs, the pair of keystrokes among it, has been run only with test doubles, the code of the 0.23.0 package and, for the keystrokes alone, a real tmux, not on a real agy, a real server or the page; the plugin no longer counts the operation lock of a command that was killed as held while its parent has not yet collected the dead process, so the next command no longer answers `OPERATION_BUSY` for those seconds (the same for the lock of the UI installer and for the host's receipt; the macOS branch of that check was not run on a Mac); the release gate reads up to 4 MiB of Git's output, ends a Git command that takes longer than 10 seconds, and names `GIT_OUTPUT_TOO_LARGE` beyond the limit; and the notes no longer call the lock that is passed to uv as `--constraints` hash-checked. *The way back:* `pi-omnigent repair --rollback` records its request (the newer release is held back) before the first copy moves, and every refusal that changes nothing takes the record back, so after a rollback that is cut short the next start finds either the new copy as it was, with the old one kept, or the old release with the newer one held back, and does not install the newer release again; an interrupted way back keeps the right record of the kept copy (which release it is, which release replaced it, and its own 7 days); a replacement whose old copy could not be kept is reported (a warning and a failed `keep` step) and a later `--rollback` or explicit `--update` says that an earlier replacement is not finished instead of that there is nothing to go back to or a reinstall that did not happen; an explicit `--update` that reinstalls the release that is installed no longer takes the place of the kept copy; on a Mac, a host that the plugin of 0.2.18 started gets a notice that it has to be quit by hand once (`quit-by-hand`) instead of the container text of `HOST_PROCESS_MISMATCH`, and the scan for what still runs from the old copy also sees the Python of a framework build that runs the tool's script. These were run on Linux with the real uv and PyPI (scenarios `R1`, `R2` and `R3` of `tests/upgrade-rehearsal.sh`), not on a Mac. *Release:* a release counts as accepted when the review page of the tagged commit says so, naming the release, and `/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release COMMIT` passes ([docs/RELEASE-PREPARATION.md](docs/RELEASE-PREPARATION.md#0219)); the gate holds, on purpose, for a commit whose review page does not.
- It bundles Agent Connect `0.1.29-antigravity.0`, Omnigent plugin `0.3.45-antigravity.0` (built for Omnigent 0.23.0 from the source commit of its repository that `candidate-packages/manifest.json` names, which has to be in the history of that repository's `main` before the kit is tagged: [docs/RELEASE-PREPARATION.md](docs/RELEASE-PREPARATION.md), "Before the tag") and shared runtime `0.1.7-antigravity.0`, which are not released separately.
- **No person has read the source changes in this release.** AI agents wrote them and AI agents checked them; nothing else has. What was run, and what was not: [docs/TESTING.md](docs/TESTING.md).
- Changes and upgrade notes: [docs/RELEASE-PREPARATION.md](docs/RELEASE-PREPARATION.md#0219).

**0.2.18 adds Google's Antigravity CLI (`agy`) and closes a way around Pi Web's password.**

- **Antigravity.** A fresh install also installs `agy` 1.5.25 when the machine has none: about 104 MiB from Google, 304 MiB unpacked. `PI_AGENT_ANTIGRAVITY=skip` leaves it out, and when the download fails the rest of the installation goes on. An existing install gets it only with `PI_AGENT_ANTIGRAVITY=install`. Agent Connect and Omnigent can use it after you have signed in with Google yourself. See [docs/ANTIGRAVITY.md](docs/ANTIGRAVITY.md).
- **Before you use it in Omnigent, sign in and answer agy's first screens once, in Pi Agent's own HOME:** `env HOME="$HOME/.local/share/pi-agent/home" ~/.local/share/pi-agent/bin/agy`. Doing it in your own HOME does not count there. Until you have, Omnigent conversations skip agy's first-run wizard, Google's Terms of Service & Data Use screen included, and which data-use setting then applies was not determined.
- **On Linux, Omnigent does not see a login in the desktop keyring** and refuses a new Antigravity conversation. One more sign-in, kept in a file, solves it: [docs/ANTIGRAVITY.md, "Sign in"](docs/ANTIGRAVITY.md#sign-in).
- **In Agent Connect, and in every app paired with it, a new Antigravity conversation starts in Full access**: it runs commands and changes files without asking. Choose `Default` in the mode menu first if you want to be asked.
- **Pi Web.** Its preview-mode secrets are replaced at every start ([security note](#security-note-pi-webs-preview-mode-secrets)). Restart Pi Web once after upgrading (on Linux `systemctl --user restart pi-web.service`, typed in a terminal on that machine and not in a conversation that runs on it; the macOS installer does it itself), then stop and start Agent Connect once.
- **Omnigent on a new installation.** With 0.2.9 to 0.2.17, Omnigent could not be connected on a machine that got Pi Agent for the first time (`DEPENDENCIES_MISSING`). Installing 0.2.18 over it and restarting Pi Web repairs that; Pi Web then installs Omnigent by itself, about 1.1 GB: [docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 27.
- **Not fixed: four limits of the bundled Omnigent 0.16.0.** The model of an Antigravity conversation cannot be changed from Omnigent's web page (type `/model` in agy, in the conversation's terminal; not tried); a message whose first line has more Chinese characters than fit on one line of agy's input box (23 or more at 48 columns, as on a phone; fewer on a narrower screen) can be reported as not delivered although agy has it; with session-home, Codex, Pi and Antigravity conversations do not get Omnigent's own tools; an agent's instructions do not reach Antigravity or Pi: [docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 28.
- **Node.** The first upgrade replaces the scoped Node once with a verified copy of the same version and keeps the old folder, about 200 MB, at `~/.local/share/pi-agent/.node-previous`; delete it when Pi Agent works. If you added tools to that folder, the Node that is there stays, with a warning: [docs/NODE-INSTALL-RECOVERY.md](docs/NODE-INSTALL-RECOVERY.md).
- **No person has reviewed the source changes in this release.** AI agents wrote them, other AI agents reviewed them, CI and real hosts exercised them, and the repository owner accepted the release on that basis. What was checked, and the known limits: [docs/OWNED-DRAFT-AUTHORITY-REVIEW.md](docs/OWNED-DRAFT-AUTHORITY-REVIEW.md).
- It bundles Agent Connect `0.1.29-antigravity.0`, Omnigent `0.3.44-antigravity.0` and shared runtime `0.1.7-antigravity.0`, which are not released separately. Changes and upgrade notes: [docs/RELEASE-PREPARATION.md](docs/RELEASE-PREPARATION.md#0218).

**0.2.17 moves Agent Connect to official Paseo 0.18.1.** It pairs Agent Connect `0.1.28` (source `5f93b865a63a64bbacbdd9a0401c96575d726111`, archive SHA-256 `da94791ed9dad247766b5e2821736726926e78a1e747c0b90df2dbfc207f59e0`) with Omnigent `0.3.43` (source `90a8fb6f21224bfef494fb4db9111016a9340c82`, archive SHA-256 `a6a30b4f1180ab9f4efae91bda63a2d94cda0ee60e2714e8422addef3478e420`); both are GitHub release assets, and Omnigent 0.3.43 accepts only Agent Connect 0.1.28, so the two move together. The managed daemon runtime is `0.18.1-r1-5c179b2ea977`. A running 0.17.5 daemon keeps serving with `RESTART_REQUIRED` until a normal stop and start, which keeps the same `PASEO_HOME` with its server identity, pairing, workspaces, Tasks and settings; the 0.17.5 runtime stays available for rollback. Upgrading from Agent Connect 0.1.4–0.1.23 no longer turns on a Paseo the host had switched off. Pi Web 0.10.0, the combined adapter (`8d55d6824307023eed5ead7fa89080650d3981fae1746378db9a400fab8a9632`) and shared runtime 0.1.6 are unchanged. Details: [docs/RELEASE-PREPARATION.md](docs/RELEASE-PREPARATION.md#0217).

**v0.2.15 fixes Agent Connect startup feedback.** The settings panel follows
background startup to readiness, explains unsaved or pending target changes,
and bounds waiting without automatically repeating lifecycle actions.

**0.2.16 stable.** Pairs Agent Connect `0.1.27` (source `053a39a7b72e83787a419b97206adc34f45e35bb`, archive SHA-256 `aecf3bdff1505d3745ddc694f1e50fead50a0fc19b3fa2c82205174917143b6f`, adapter SHA-256 `22d3a604d0c3ddc9305afe07f9f68524bec906fddb16636c08ac2783b4442a6c`) with Omnigent `0.3.42` (source `7b56ad586711e6a707c6c3f36ff5dc5fef2790a4`, archive SHA-256 `7ffa8983e3bb2d9790f3122fd53db3e7adca4e24aed33f37aa4cc86bbeea5bb5`, combined patch SHA-256 `8d55d6824307023eed5ead7fa89080650d3981fae1746378db9a400fab8a9632`); both are GitHub release assets. The code is the accepted 0.2.16-rc.6: the JSON helper returns uncompressed content so Next 16.4.6 does its own output compression and `fetch().json()` can parse `/api/sessions` (RC5 failed that real check and was rolled back). Paseo runtime r4 `0.17.5-r4-8664f2c3f8f5` and the exact a7 five-file Better Paseo payload are unchanged. rc.6 passed host installation, lifecycle, phone Tasks and task-title acceptance on a test host on 2026-11-27; the stable installation is recorded separately.

**Previous 0.2.16-rc.3 candidate (superseded; rc.4 was held, rc.5 failed live HTTP verification and rc.6 was accepted and released as 0.2.16).** It pairs Agent Connect
0.1.27-rc.3 and Omnigent 0.3.42-rc.3 with the Paseo 0.17.5 runtime. Its
artifacts remain unpublished candidates; this source change does not claim
host acceptance.

**v0.2.14 added Tasks to Agent Connect.** The bundled Agent Connect 0.1.25
uses Better Paseo Tasks with the official Paseo 0.17.4 runtime. Tasks defaults
to enabled; chat enhancements and automatic update checks default to disabled.
After upgrade the old daemon keeps serving until a normal stop and start moves
it to the new runtime revision. Both revisions use the existing `PASEO_HOME`,
so Tasks data, server identity, pairing key, conversations and settings remain
in place. Keep that data directory during rollback; clearing it is unnecessary.

**Upgrading Linux or WSL2 from v0.2.8 or earlier:** since v0.2.9 the release ships
Omnigent plugin 0.3.35 or later, which refuses hard-linked Omnigent files. On Linux, a plugin-managed
Omnigent installed by plugin 0.3.34 or earlier shares those files with its uv
cache, and the host stays offline after the upgrade. `./install.sh` now gives
them their own copies before it unpacks the new plugin; if it cannot, it stops
with the old plugin and Pi Web still in place. See
[docs/OPERATIONS-GOTCHAS.md §22](docs/OPERATIONS-GOTCHAS.md#22-a-linux-host-stays-offline-after-the-upgrade-to-plugin-0335-the-managed-omnigent-is-hard-linked).
macOS installs are not affected: uv clones the files there instead of
hard-linking them.

## Install

Antigravity CLI is included for fresh installs when no user `agy` is present.
For existing installations, opt in and review login, PATH, and sharing details in
[docs/ANTIGRAVITY.md](docs/ANTIGRAVITY.md).

**Free disk space.** A new installation needs about 6 GB (5.7 GiB with Antigravity, 5.1 GiB without):
Node, Pi Web, Claude Code, Codex, the Paseo runtime, Omnigent's venv and Python, and the copy of Omnigent that Pi
Web installs for itself when it starts, plus what npm and uv keep of their downloads. Running `./install.sh` over an
existing installation needs about 4.0 GiB (4103 MiB) while it builds the new Pi Web next to the old one (3.9 GiB with a
prebuilt Pi Web), when it also moves Omnigent from 0.16.0 to 0.23.0: the plugin does that after the installation and
wants the old copy, a new one and 1 GiB free then (2189 MiB, and the copy that an earlier replacement still keeps, if
there is one), so the check counts that room on top of what the steps before it leave (about 2.2 GiB when Omnigent is already at the pinned release, 1.8 GiB with a prebuilt Pi Web; the sizes of Pi Web
0.25.0, native 0.2.25). The
installer checks this first, before it changes anything, and stops with the numbers when the disk is short: see
`lib/common.sh`, `pa_disk_stage` and `pa_disk_plugin_omnigent`, for the sizes it adds up. The figures are an estimate;
`PI_AGENT_MIN_FREE_MB=<MiB>` makes it ask for another amount, `PI_AGENT_MIN_FREE_MB=0` skips it (the plugin then
defers the replacement by itself when its own room is not there).

### macOS — source installer with prebuilt pi-web (recommended)

Check out the source that matches the release:

```bash
git clone --branch v0.2.30 --depth 1 https://github.com/WOOWTECH/Woow_native_os_pi_agent
cd Woow_native_os_pi_agent
```

Then run the command for your Mac. **Apple silicon (arm64):**

```bash
PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.30/piweb-0.26.1-macos-arm64.tar.gz \
  ./install.sh
```

**Intel (x64):**

```bash
PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.30/piweb-0.26.1-macos-x64.tar.gz \
  ./install.sh
```

The source installer needs Git; Omnigent's native Pi sessions also need tmux
(see [Mac host requirements](docs/MACOS.md#host-requirements)). To build pi-web
from source instead, omit `PI_AGENT_PIWEB_ARTIFACT` and install the Xcode Command
Line Tools first. The prebuilt route verifies the published checksum and release
receipt before installing.

Signed, notarized `.pkg` downloads are a separate maintainer release and remain
pending. The tag workflow publishes the source/prebuilt install assets above;
unsigned CI `.pkg` candidates remain in Actions for review.

### Ubuntu / Windows WSL2 — prebuilt pi-web (recommended)

The slow part of an install is building pi-web from source: ~15 minutes and a
full toolchain. Releases ship that tree prebuilt per platform, so no compiler is
needed and the build disappears entirely.

```bash
git clone --branch v0.2.30 --depth 1 https://github.com/WOOWTECH/Woow_native_os_pi_agent
cd Woow_native_os_pi_agent
PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.30/piweb-0.26.1-linux-x64.tar.gz \
  ./install.sh
```

Run the same commands inside your existing Ubuntu WSL2 distribution on Windows.
This release uses that Linux route; the separate signed Windows EXE preview
channel is not a prerequisite.

The installer verifies the asset's published `.sha256` and refuses one built for
another platform (a Mac without the pkg uses `piweb-0.26.1-macos-arm64.tar.gz`,
or `piweb-0.26.1-macos-x64.tar.gz` on an Intel Mac).
A release receipt inside the tree must also match the native version, platform,
Pi Web source, combined adapter and all three frozen package hashes. An older
asset fails before replacing an existing installation. The three packages are
bundled with the source and pkg; npm publication is not required.

Unpacking takes **4s on Linux / 6s on macOS** (measured with Pi Web 0.10.0, after
deleting the built tree); from a URL you also pay the download, 210 MB for the
Linux asset of Pi Web 0.25.0 (measured on a local build of 0.2.25; the Mac assets
of 0.25.0 have not been measured, those of 0.10.0 were 136 MB). A local file path
works too.

- **Port 30141 already taken** — for example by an earlier pi-agent you want to
  keep running while you try this one, or by upstream's Pi Web desktop app:
  prefix `PI_WEB_PORT=30142`, or change it later with `pi-agent port 30142`.
  The port is saved in `$PI_AGENT_HOME/pi-web-port` and kept by every later
  install and upgrade.
- **Replacing a pi-agent your Omnigent conversations already use** — they expect
  your own MCP servers, plugins, git identity and keys; see
  [`docs/SESSION-HOME.md`](docs/SESSION-HOME.md) and, for the host name that
  replacement has to take over, [a machine that already runs an Omnigent
  host](#a-machine-that-already-runs-an-omnigent-host) below.

### A machine that already runs an Omnigent host

Two hosts of one Omnigent account must not share a name: on every reconnect the
server deletes and re-creates their registrations in turn, and the conversations
bound to them change hands. Since v0.2.2 this install registers as
`<hostname> (pi-agent)`, and the plugin refuses to start a host under a name that
another host of the account holds.

| | |
|---|---|
| **A. Side by side** (the default) | A second install next to a host that keeps running — the owner's Omnigent app, an older pi-agent. Nothing to do: the name is already unique. `pi-agent-host-name check` shows it, `pi-agent-host-name set NAME` changes it. |
| **B. Replace a host** | The same name **on purpose**, so the old host's conversations follow: stop the old host, `pi-agent-host-name set "<its exact name>"`, connect with `PI_AGENT_TAKEOVER_HOST_ID=<first 8+ hex characters of its id>`, then [`pi-agent-session-home`](docs/SESSION-HOME.md). These are the manual steps on Linux with systemd. **On macOS use [`pi-agent-session-home cutover`](docs/MACOS-CUTOVER.md)** instead: it replaces the Mac's launchd-managed host by adopting its identity, keeps every conversation bound, rolls back on any failure, and checks the result on the server (`--dry-run` first). Run for real on two Macs (16 and 39 conversations); on both, every conversation was still bound afterwards, checked on the server. |

An install that already has a name is never renamed; if that name is the plain
hostname, `wire` warns (unless a cutover adopted it on purpose — then
`pi-agent-host-name check` says `adopted`). Two pi-agent installs on one machine need two names (the
second one is told so, and how, when it connects). The steps, the macOS cutover and
the reasoning:
[`docs/MACOS.md`](docs/MACOS.md#host-names-must-differ); what went wrong without
this, and how to recover: [`docs/OPERATIONS-GOTCHAS.md`](docs/OPERATIONS-GOTCHAS.md)
§13–§16.

### Security note: Pi Web's preview-mode secrets

Every published Pi Web tree carries the same Next.js preview-mode id, in plain text, and a request that
sends it in `x-prerender-revalidate` skips Pi Web's password gate and its Host / Origin checks. Pi Web 0.10.0
never replaced it, so the installer's own start script does, on every start: `pi-web-start.sh` runs
`pi-web-rotate-preview.mjs` before it starts anything and refuses to start (`[pi-web] refusing to start:`) when it
cannot. Pi Web 0.25.0 (native 0.2.25) rotates both files itself as well, right before it starts Next, and refuses to
start when it cannot; the start script's step stays as a second guard, and the two accept each other's files. Pi Web
0.26.1 (native 0.2.30) removed its own rotation and instead drops the `x-prerender-revalidate` header before Next sees
it (`bin/next-server.js`, upstream #2381), so a request with the published id gets no further than any other; the start
script still rotates the files at every start. A
server already running keeps the old id until its next start, so restart pi-web once after upgrading.
Details, the messages and what is not covered: [`docs/OPERATIONS-GOTCHAS.md`](docs/OPERATIONS-GOTCHAS.md) §23.

### From source

## Quickstart (engineer track)

```bash
git clone https://github.com/WOOWTECH/Woow_native_os_pi_agent
cd Woow_native_os_pi_agent
./install.sh                 # all stages; installs under ~/.local/share/pi-agent
```

Run one or more stages instead of the whole thing:

```bash
./install.sh preflight node fetch piweb clis shared paseo omnigent wire service
```

Prereqs are auto-installed per OS (Homebrew / apt / dnf). Override the install
root with `PI_AGENT_HOME=/custom ./install.sh`.

## Official shared Runtime

A normal Native installation keeps its bundled Antigravity Runtime
(`0.1.7-antigravity.1`), and `./install.sh` never changes that channel. The
official Runtime releases ([pi-agent-shared-runtime](https://github.com/WOOWTECH/pi-agent-shared-runtime/releases),
the same bytes as PaaS and the HA add-on) go into an installation of their own,
with its own `PI_AGENT_HOME`. `lib/shared-releases.json` in this checkout lists
each release's sha256 and source commit and is the trust root: an archive whose
bytes differ is refused before anything is staged.

### A new installation on the official channel

```sh
export PI_AGENT_HOME="$HOME/.local/share/pi-agent-official"
PI_AGENT_SHARED_CHANNEL=official PI_AGENT_ANTIGRAVITY=skip \
  ./install.sh preflight node fetch piweb clis shared paseo omnigent wire
```

The `shared` stage downloads the newest release in `lib/shared-releases.json`
(`woowtech-pi-agent-shared-runtime-VERSION.tgz` from the GitHub release),
checks it, installs its dependencies from the network into
`$PI_AGENT_HOME/tmp/npm-cache` (never `~/.npm`), loads the staged and the
installed copy before committing, and prints one line per check, for example
`{"phase":"active","loaded":"0.1.6",...,"channel":"release"}`. The same works in
two steps: run the stages without `shared`, then `./install.sh shared-release 0.1.6`.
`service` is left out on purpose; see *Side by side* below.

From then on `./install.sh shared`, or the stage list above, in this home only
verifies the installed release, read-only and without the archive, and reports
`{"phase":"unchanged","loaded":"0.1.6",...}`. It never puts the Antigravity
Runtime back. A plain `./install.sh` does the same for the shared Runtime but
also runs `service`, which points the per-machine units at this home; see
*Side by side* below. The archive is downloaded again only to re-create the
private load-check directory (`.shared-runtime-validation`) or to bring the
helpers up to date. A modified installed Runtime is not repaired: the `shared`
stage and `shared-release` stop with `shared runtime source mismatch` and change
nothing. Install a fresh `PI_AGENT_HOME` in that case.

An existing Antigravity installation cannot be switched in place:
`./install.sh shared-release 0.1.6` there stops with a message that names this
section and changes nothing.

### Upgrade, rollback, recovery

Run these alone, with the same `PI_AGENT_HOME`:

```sh
./install.sh shared-release 0.1.6   # install or upgrade to a reviewed release
./install.sh shared-rollback        # back to the previous verified release
./install.sh shared-recover         # finish or undo an interrupted update
```

`shared-release` keeps the version it replaces as the rollback copy, and
`shared-rollback` swaps the two. An update that fails its final check puts the
old version back by itself (`shared runtime switch reverted`). If an update was
killed half way, for example by Ctrl-C or a closed SSH session, the next one
stops with `unfinished shared runtime update`; `shared-recover` then restores
the version that was active (`{"phase":"restored"}`), wherever the stop left
the programs, including after the new version had already been moved into
place. Before any program moves, the update writes a journal
(`.shared-runtime-update/before.json`) that names the active, the incoming and
the retiring version by inode and file tree; recovery moves each back to where
it was and checks it. On a new installation, a first release stopped after
its switch is taken back (`{"phase":"switch-reverted"}`) and the installation
has no shared runtime again until the next `shared-release`. The unfinished
update itself, including the half-installed version, is kept under
`.shared-runtime-recovered-*`. Provider settings, account files, project files
and the retained versions are kept. Restart this installation's own Pi Web to
load the selected version. `shared-recover` with no unfinished update says so
(`no unfinished shared runtime update to recover`), changes nothing and exits
with status 0 (status 1 up to 0.2.22), so a script can run it unconditionally; a
`shared-rollback` with no previous version, or with a previous (or live)
version that fails verification, is refused and leaves nothing. Since 0.2.23
the same holds for a `shared-rollback` that passes those checks and then fails
before anything moves (the probe of the previous version fails, the volume is
too full, or an installed helper is not the reviewed one): up to 0.2.22 each
such attempt left a `.shared-runtime-recovered-*` folder. If that folder holds
anything an attempt does not make, it is kept and named for inspection.

Disk space: no update removes the versions it keeps along the way. Each
release or rollback that retires a version keeps it, a full copy as installed
(about 112 MB for 0.1.5 or 0.1.6), under `.shared-runtime-retired-*`; each
recovery keeps the unfinished update, again up to a full copy, under
`.shared-runtime-recovered-*`; each release or rollback also leaves a small
`.shared-runtime-completed-*` (about 68 KB). Once this installation's Pi Web
works on the selected version, remove them with `shared-prune` (0.2.23):

```sh
./install.sh shared-prune --dry-run   # list what would go and its size; removes nothing
./install.sh shared-prune             # remove those copies
```

It removes only folders directly in `PI_AGENT_HOME` whose names are exactly
`.shared-runtime-retired-`, `-recovered-` or `-completed-` followed by the six
characters an update gives them, that belong to this user and are not a
symbolic link (such a link is reported, `prune-skipped`, and left with what it
points at). It never touches `shared-runtime` (the live version),
`.shared-runtime-previous` (the rollback copy), `.shared-runtime-update` or
`.shared-helper-history`. Like the other shared commands it runs alone and is
refused while an update is unfinished (`shared-recover` first); while it works
it holds the update lock, so no release, rollback, recovery or `wire` runs at
the same time. Each removed
folder is a JSON line (`prune-removed`, with its size), then a summary
(`pruned`). A recovered folder holds the unfinished update for inspection:
look at it first if an update failed in a way you want to understand.

`shared-recover` also finishes a `wire` (or any helper update) that was stopped,
for example by Ctrl-C or a closed SSH session, on either kind of installation.
It publishes the remaining helpers (`{"phase":"helpers-restored"}`), or, when
no helper had been touched yet, archives the unfinished update as it is
(`{"phase":"update-released"}`); the next `wire` then installs the helpers. The
old helper bytes stay under `.shared-helper-history`. It refuses, and changes
nothing, when it cannot tell a stop from someone else's change: for example a
helper that is missing right after its publication was recorded, which looks
the same as a deletion. Its message then ends with
`(README.md, section "Upgrade, rollback, recovery")`. Look at
`.shared-runtime-update` and `.shared-helper-history` yourself. If
`.shared-runtime-update` holds none of `before.json`, `outgoing`, `retired`,
`restoring.json` or `rolled-back.json` (no program was being switched), and no
installer is running, moving it aside
(`mv .shared-runtime-update .shared-runtime-update.inspected` in
`$PI_AGENT_HOME`) and running `./install.sh wire` reinstalls the helpers.
Nothing is deleted. Do not move it aside when it holds any of those entries:
`outgoing` and `retired` are installed versions, and `before.json` is what
`shared-recover` needs to put them back. A refusal there means a version was
changed or replaced after the stop; keep the directory and install a fresh
`PI_AGENT_HOME`.

Offline: put the archive in a directory and set `PI_AGENT_ASSET_CACHE` to it
(the tgz alone, as on the release page, is enough), and either set
`PI_AGENT_NPM_CACHE` to a prepared npm cache or `PI_OFFLINE=1` to use the
installation's own cache. `PI_OFFLINE=1` only keeps the dependency install off
the network (`npm ci --offline`); without `PI_AGENT_ASSET_CACHE` the archive is
still downloaded. Since 0.2.23 the shared stage of a default installation (the
bundled Antigravity Runtime) uses the same cache: `PI_AGENT_NPM_CACHE` if set
(an absolute path), else `$PI_AGENT_HOME/tmp/npm-cache`, never `~/.npm` or an
inherited `npm_config_cache`.

### Side by side with an Antigravity installation

Both installations can live on one machine. Each has its own `PI_AGENT_HOME`,
scoped Node, Pi Web, CLIs and accounts. Two things are per machine:

- **The service.** `./install.sh service` writes `pi-web.service` and
  `woow-native-connection.service` (systemd --user), or the launchd agent
  `io.woowtech.pi-agent` on a Mac, and points them at the `PI_AGENT_HOME` it
  ran with. Run `service` only for the installation that should start at login.
  Start the other one by hand on another port. Do not use `pi-agent start`
  for it on Linux: with systemd present that starts the `pi-web.service` unit,
  which belongs to the first installation.

  ```sh
  export PI_AGENT_HOME="$HOME/.local/share/pi-agent-official"
  PI_WEB_PORT=30142 nohup "$PI_AGENT_HOME/bin/pi-web-start.sh" >> "$PI_AGENT_HOME/logs/pi-web.log" 2>&1 &
  # http://127.0.0.1:30142 ; stop it with:
  "$PI_AGENT_HOME/bin/pi-paseo" stop
  pkill -f "$PI_AGENT_HOME/piweb/lib/node_modules/@agegr/pi-web/bin/pi-web.js"
  ```

  `pi-paseo stop` stops that home's Agent Connect: its Paseo supervisor and
  daemon rename their processes (`Paseo Supervisor`, `Paseo Daemon`), so the
  `pkill` line does not match them, and they keep running after Pi Web has
  stopped. The AI 帳號 socket `data/ai-accounts.sock` can stay after such a
  stop; it is harmless, and the next start replaces it.

  On a Mac, `PI_AGENT_LAUNCHD_LABEL=io.woowtech.pi-agent-official
  PI_WEB_PORT=30142 ./install.sh service` gives the second home a launchd agent
  of its own; use the same two variables with its `pi-agent start|stop`.
- **The Omnigent host name.** Two installations need two names; the second one
  is told so when it connects. Set it with
  `PI_AGENT_HOME=… "$PI_AGENT_HOME/bin/pi-agent-host-name" set "<name> (official)"`
  (see [A machine that already runs an Omnigent host](#a-machine-that-already-runs-an-omnigent-host)).

To stop using the official installation, stop its Pi Web and remove its
`PI_AGENT_HOME`; the Antigravity installation is not touched by any of the
commands above.

## Control

```bash
pi-agent start | stop | restart | status | logs | open | url
pi-agent port [<1024-65535>] [--restart|--no-restart]   # show or change Pi Web's port (kept across installs)
pi-agent remote status | password [--stdin] | on | off  # access from other devices: off by default, password, not on WSL2
pi-agent update-check [--json]           # is there a newer Pi Agent, and how to update (downloads nothing)
pi-agent desktop install | remove | status   # Linux desktops: Pi Agent in the applications menu
pi-agent autostart on | off | status     # Linux/WSL2: whether the Pi Web service starts by itself
pi-agent doctor [--json]                 # read-only: Omnigent host, conversation folders, leftover speech models
pi-agent prune-speech-models [--dry-run] [--yes]   # opt-in: remove leftover Paseo speech models (dictation off only)
pi-agent-host-name check | set NAME     # the name this install's Omnigent host registers under
```

pi-web serves on `http://127.0.0.1:30141` (localhost only by default; it already
satisfies pi-web's Host/Origin trust guard, so there is no nginx shim). The port
and access from other devices are described in
[`docs/DESKTOP-CONTROLS.md`](docs/DESKTOP-CONTROLS.md).

### 語音聽寫 (voice dictation)

Voice dictation in Agent Connect (Paseo) is off by default since 0.2.23
(Agent Connect writes `features.dictation.enabled: false` into
`data/pi-paseo/daemon/config.json` when no value is set; a value you set is
kept). To use it, set `features.dictation.enabled` to `true` there (or
`PASEO_DICTATION_ENABLED=1` in the daemon's environment) and stop and start
Agent Connect; Paseo then downloads its speech model (about 630 MB) into
`data/pi-paseo/daemon/models/local-speech` at the first start.

Installations that ran 0.2.22 or earlier with dictation on still hold those
models after the upgrade. To get the space back:

```bash
pi-agent prune-speech-models --dry-run   # shows the folder and its size, removes nothing
pi-agent prune-speech-models             # shows the size, then asks you to type yes
```

It removes `data/pi-paseo/daemon/models/local-speech` and nothing else (not
`models/` itself, not Paseo's settings, identity or pairing), and refuses,
removing nothing, when dictation is on, when it cannot tell that it is off
(no `config.json` yet, a value Paseo does not read as off, an unreadable file,
`PASEO_DICTATION_ENABLED` set to anything but an off word), when Paseo's voice
mode is explicitly turned on (it uses the same models), or when a folder on the
way is a link or does not belong to you. It never follows a link. If you turn
dictation on again later, Paseo downloads the model again. `pi-agent doctor`
names the folder and its size in a NOTE when it is there and dictation is off.
See [docs/OPERATIONS-GOTCHAS.md](docs/OPERATIONS-GOTCHAS.md), section 29.

## Layout

Everything lands under `~/.local/share/pi-agent/` (data, scoped Node, the built
pi-web tree, the Claude/Codex CLIs, the Paseo runtime, the Omnigent venv, and the
wrapper scripts). It runs as your user; nothing is installed system-wide except
the OS build prerequisites.

## How it works / design

See [`docs/DESIGN.md`](docs/DESIGN.md) for the full architecture, the pinned
versions, the per-OS plan, and the macOS portability analysis.

## License

MIT. Vendored helper files under `vendor/` and `rootfs/bin/pi-agent-share-state.mjs`
are derived from WOOWTECH's `Woow_ha_pi_agent_add_on` / `Woow_k3s_pi_agent_package`
(MIT).

## Packaging (maintainers)

```bash
scripts/build-piweb-artifact.sh dist          # prebuilt pi-web for THIS platform (CI does this)
scripts/build-macos-tmux.sh                   # bundled tmux for THIS Mac -> dist/tools-macos-<arm64|x64>/
scripts/build-macos-pkg.sh \
    --artifact-url    https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/<tag>/piweb-<ver>-macos-<arm64|x64>.tar.gz \
    --artifact-sha256 <that asset's .sha256> \
    [--sign-app "Developer ID Application: …"] [--sign "Developer ID Installer: …"] \
    [--notary-key AuthKey_….p8 --notary-key-id … --notary-issuer …]
```

`.github/workflows/release.yml` prepares version-bound Pi Web trees, unsigned
macOS packages and exact copies of the frozen archives as GitHub Actions
artifacts on manual dispatch. A version tag publishes the three prebuilt trees,
checksums, unchanged frozen archives and a receipt binding the actual tag commit
and source tree. Only that tag job has release-write permission. Review those
artifacts before authorizing the tag; this install route is independent of
maintainer signing/notarization for the separate macOS `.pkg`.
The existing Windows signer in `WOOWTECH/woowtech-smart` is a separate lane; it
does not sign macOS pkg files. See [release preparation](docs/RELEASE-PREPARATION.md).

The URL-mode `.pkg` carries the installer, frozen plugin archives and bundled
tools, and pins the prebuilt Pi Web tree by URL and sha256. Postinstall downloads
and verifies that tree. The manual CI candidate instead uses `--artifact-file`
to embed the tree and is larger. Its unsigned `.pkg` stays in Actions for review;
it is excluded from tag release assets. Native modules inside an embedded tree
require their own signing before a public `.pkg` is notarized.

**The `.pkg` install needs neither Homebrew nor the Xcode Command Line Tools.**
uv is a pinned standalone binary rather than a pip install. `flock` is a
`/usr/bin/perl` shim. On a Mac without the tools, `python3` is linked to the
uv-managed CPython, so the Omnigent tab's dependency check never runs the
`/usr/bin/python3` stub and its install dialog. Claude Code, which runs `git` whenever
it starts to work, gets a stand-in that answers like a missing git until the tools are
there, so an agent under it has no git before `xcode-select --install`
([`docs/MACOS.md`](docs/MACOS.md#host-requirements)). And **tmux is bundled**, built
from source rather than copied from Homebrew. Homebrew's tmux is built for
macOS 26 only and links four `/opt/homebrew` dylibs. Ours targets macOS 13+,
links only `/usr/lib`, and includes utf8proc, without which tmux gets
Traditional Chinese character widths wrong. It also includes jemalloc as the
default malloc zone, without which tmux aborts in copy mode now and then on
macOS (tmux issue 5385; reproduced here in a 5-minute stress run). Details in
[`docs/MACOS.md`](docs/MACOS.md#bundled-tmux).

Signing: without `--sign-app`/`--sign` the pkg is unsigned and Gatekeeper
refuses it on other Macs. A public `.pkg` needs both Developer ID certificates
(Application for `tools/`, Installer for the pkg) plus notarization.
