# Pi Agent on Windows with WSL2, and the Windows tray (native 0.2.28)

On Windows, Pi Agent runs inside a WSL 2 Linux distribution: the same `./install.sh`, the same systemd `--user`
service `pi-web.service`, the same data under `~/.local/share/pi-agent`. Windows reaches Pi Web over `localhost`, which
WSL forwards into the distribution. 0.2.28 adds **Pi Agent Tray.exe**, a small tray icon for the Windows side: it keeps
the distribution running while you are signed in, opens Pi Web in your Windows browser, and drives the kit's service
through the kit's own `pi-agent` command inside WSL.

The tray is forked from upstream Pi Web's Windows app (MIT, [`windows/tray/THIRD_PARTY_NOTICES.md`](../windows/tray/THIRD_PARTY_NOTICES.md)),
but it is not that app: upstream's runs its own, unpatched Pi Web with a Windows `node.exe` (no Omnigent, Agent Connect
or AI 帳號), keeps data in `%USERPROFILE%\.pi\agent`, uses the same port 30141 and replaces itself from upstream's
releases. Pi Agent Tray owns no server. It ships together with the macOS menu-bar app as native 0.2.28.

## 白話說明（繁體中文）

- Windows 上的 Pi Agent 裝在 **WSL2 的 Linux 裡**（建議 Ubuntu 24.04），跟 Linux 版是同一套安裝程式、同一個服務。
  Windows 的瀏覽器用 `http://localhost:30141` 就能打開。
- **WSL 沒有程式在跑時，大約十幾秒到一兩分鐘就會把 Linux 關掉**，Pi Web 也跟著停。Linux 裡的服務不算「有在用」。
- **Pi Agent 托盤**（`Pi Agent Tray.exe`）就是為了這件事：它開著，Linux 就一直開著；你結束托盤（或它當掉、被工作管理員關掉），
  Windows 會一併結束它留著的那一個 WSL 程式，Linux 過一會兒就會自己停。
- 托盤選單：打開 Pi Web、重新啟動／停止／啟動 Pi Web、顯示 Pi Web 紀錄、換連接埠、登入時啟動托盤、檢查更新、結束。
  每一項都是去叫 WSL 裡的 `pi-agent` 指令做，所以規則跟終端機裡一樣。
- **「允許其他裝置連線」在 WSL2 上不提供**：托盤只會說明原因，不會打開。
- 執行過 `wsl --shutdown` 之後，托盤會自己把 Linux 再叫起來，Pi Web 也會跟著回來，不用重開托盤
  （就算用過 `pi-agent autostart off`，托盤也會幫你執行 `pi-agent start`）。
- 選單上的狀態和連接埠每 30 秒、打開選單時、按「打開 Pi Web」前都會重新確認，所以你在終端機裡停掉 Pi Web 或換了連接埠，
  托盤也會跟上。
- 托盤**不會自己下載或安裝更新**：「檢查更新」只告訴你有沒有新版，更新要在 WSL 裡照版本頁面重跑安裝程式。
- **0.2.28 的 `Pi Agent Tray.exe` 沒有程式碼簽章**（負責人 2026-12-27 決定先不簽就出）。第一次執行時 Windows SmartScreen
  會跳出藍色的「Windows 已保護您的電腦」，發行者寫「不明的發行者」：按 **「其他資訊」**，再按 **「仍要執行」**。
  只有第一次會問；之後同一個檔案直接就能開。如果按了沒有「仍要執行」（公司電腦的原則可能擋住），請改請管理員放行，
  或在檔案「內容」裡勾選「解除封鎖」再開。exe 的 SHA-256 可以跟版本頁面上的對照（同一份原始碼建出來每次都一樣，見下面「可重現的建置」）。
- 真的 Windows 電腦還沒有測過（見最後一節）：SmartScreen、登入時自動啟動、重開機、睡眠喚醒、ARM64、Claude Code／Codex
  經 localhost 回呼的登入，都只寫在文件裡，0.2.28 沒有人在實機上試。

## What runs where

```
Windows (your user)                               WSL 2 distribution (Ubuntu 24.04, systemd)
  Pi Agent Tray.exe ── tray icon                    systemd --user
    ├─ wsl.exe -d <distro> sleep infinity  ──────►    pi-web.service  (the kit's Pi Web, port 30141)
    │    keepalive, in a kill-on-close Job Object      Omnigent host / Agent Connect, as on Linux
    └─ wsl.exe -d <distro> pi-agent <command>  ───►  ~/.local/share/pi-agent/bin/pi-agent
  browser ── http://localhost:30141 ── WSL localhost forwarding ──► 127.0.0.1:30141 inside WSL
```

## Requirements

| Item | Requirement |
|---|---|
| Windows | Windows 11, or Windows 10 22H2, x64. The tray needs .NET Framework 4.8, which both ship with |
| WSL | WSL 2 (`wsl --version`; a distribution on WSL 1 is refused by the tray: `wsl --set-version <distro> 2`) |
| Distribution | Ubuntu 24.04 is the one tested. **systemd must be on** (below) |
| Linux home | On the distribution's own ext4 disk (`~`), never under `/mnt/c`: Pi Web, Node and the CLIs are slow and break file modes on the Windows drive |
| Memory | 8 GB on the Windows side or more. WSL takes up to half of it by default; to cap it, `%USERPROFILE%\.wslconfig` → `[wsl2]` `memory=6GB`, then `wsl --shutdown` |

## Install

1. **WSL and Ubuntu** (only once; needs an administrator and maybe a restart of Windows):
   `wsl --install -d Ubuntu-24.04`, then open Ubuntu once and create your Linux user.
2. **systemd in the distribution.** In the Ubuntu terminal, `ps -p 1 -o comm=` must print `systemd`. If it does not:
   ```bash
   printf '[boot]\nsystemd=true\n' | sudo tee -a /etc/wsl.conf
   ```
   then in PowerShell `wsl --shutdown` (this restarts the distribution, not Windows) and open Ubuntu again. Without
   systemd the installer cannot install `pi-web.service` and `pi-agent start` falls back to a foreground run that the
   tray cannot keep.
3. **Pi Agent inside WSL**, as on Ubuntu ([README](../README.md#ubuntu--windows-wsl2--prebuilt-pi-web-recommended)),
   from the release you install (0.2.28 here):
   ```bash
   git clone --branch v0.2.28 --depth 1 https://github.com/WOOWTECH/Woow_native_os_pi_agent
   cd Woow_native_os_pi_agent
   PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.28/piweb-0.25.0-linux-x64.tar.gz ./install.sh
   ```
   The installer turns on linger for your user (`loginctl enable-linger`), so systemd starts Pi Web as soon as WSL starts
   the distribution, with no terminal open. Check it with `loginctl show-user "$USER" -p Linger` (`Linger=yes`).
   We suggest `appendWindowsPath=false` under `[interop]` in `/etc/wsl.conf`: Windows programs on the Linux `PATH` (a
   Windows `node`, `git` or `code`) can be picked up by Pi's tools in place of the Linux ones.
4. **The tray.** Put `Pi Agent Tray.exe` in a folder you keep (for example
   `%LOCALAPPDATA%\Programs\Pi Agent Tray\`) and start it. It picks the distribution `PiAgent` when there is one (the
   WSL2 preview installer's), else WSL's default distribution, and runs the commands as that distribution's default
   user. For another one, start it once from PowerShell; both are saved for the next starts:
   ```powershell
   & "$env:LOCALAPPDATA\Programs\Pi Agent Tray\Pi Agent Tray.exe" --distro Ubuntu-24.04 --user yourname
   ```
   Then turn on **Start Tray at Login** in its menu.

   **0.2.28 ships the exe unsigned** (the repository owner's decision of 2026-12-27; signing with the existing Windows
   flow can come in a later release). The first time it is started, Windows SmartScreen shows "Windows protected your
   PC" with "Unknown publisher": choose **More info**, then **Run anyway**. Windows asks only once for that file. If
   there is no **Run anyway** (a company policy can hide it), ask the PC's administrator, or open the file's
   **Properties** and tick **Unblock** before starting it. Check the file first: its SHA-256 must be the one on the
   release page, and anyone can rebuild the same bytes (below). The tray is built by
   `.github/workflows/windows-tray.yml` (artifact `pi-agent-tray`).

## The tray menu

Left-click the icon to open Pi Web. Right-click for the menu:

| Item | What it does |
|---|---|
| Open Pi Web | the Windows default browser at `http://localhost:<port>` (else `http://127.0.0.1:<port>`, whichever answers) |
| Pi Web is running: … | the address, and whether Pi Web answers from Windows; read again every 30 seconds, when the menu opens and before Open Pi Web, so a `pi-agent stop` or `pi-agent port` in a WSL terminal (or a crash) shows within that time |
| Restart Pi Web | asks first (running conversations end), then `pi-agent restart` |
| Stop Pi Web / Start Pi Web | `pi-agent stop` / `pi-agent start` |
| Show Pi Web Log | the last 400 lines of `journalctl --user -u pi-web`, copied to `%LOCALAPPDATA%\Pi Agent Tray\pi-web.log` and opened in Notepad |
| Access from Other Devices: not available on WSL2 | never a switch: shows why, with what `pi-agent remote status` says (below) |
| Port: 30141… | a new port, checked on the Windows side (free, not reserved by Hyper-V or WSL), then `pi-agent port <N> --restart`, which checks the Linux side, saves it and restarts |
| Start Tray at Login | the tray in `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` (Task Manager's Startup apps can turn it off too) |
| Pi Agent Tray 0.2.28 (distro) | the releases page |
| Check for Updates… | `pi-agent update-check --json` inside WSL; when a newer Pi Agent is out, the release page. Also once a day, with a red dot on the icon |
| Quit Pi Agent Tray | ends the keepalive; WSL stops the distribution some seconds later unless something else holds it |

Opening the tray a second time opens Pi Web and leaves the running tray alone (one tray per Windows user).

### Why the tray keeps WSL running

WSL stops a distribution a short time after the last Windows program that uses it ends; systemd services inside it,
Pi Web's among them, do not count (on the GitHub Windows runner the idle distribution stopped after 15 to
16 seconds). So the tray holds one `wsl.exe -d <distro> --exec /usr/bin/sleep infinity`. That process sits
in a Windows Job Object with "kill on close" that only the tray holds (it is created suspended and joins the job before
it runs, so there is no moment in which it could be left outside): whether the tray quits, crashes or is ended in
Task Manager, Windows ends that `wsl.exe`, and the distribution is no longer held. If it ends while the tray runs
(`wsl --shutdown`, for one), the tray starts it again after 5 seconds, waiting up to 60 seconds while it keeps ending
at once. The tray also takes the `Local\PiAgentWslKeepalive-<distro>` mutex, so the `keepalive.ps1` of the WSL2 preview
installer (v0.3.0-rc line) does not start a second holder.

Without the tray, keep a WSL terminal open while you use Pi Web, or start Pi Web each time with `wsl -d <distro>`.

## Recovery

| Situation | What happens / what to do |
|---|---|
| `wsl --shutdown` (or WSL updated itself) | The tray's keepalive ends; the tray starts it again within seconds, which starts the distribution; systemd (linger) starts `pi-web.service` when autostart is on, and when it is off (`pi-agent autostart off`) the tray runs `pi-agent start` once it sees Pi Web does not come back. Either way Pi Web answers again without touching the tray (on the GitHub runner: running again after about 7 s; Pi Web answering about 9 s later with autostart on, about a minute later with it off, as the tray first gives systemd 45 s). Without the tray: open Ubuntu once, or run any `wsl -d <distro>` command, and with autostart off also `pi-agent start` |
| Windows restarted | With **Start Tray at Login** on, the tray starts at sign-in (`--login`: it opens no page), starts the distribution, and Pi Web comes up. Otherwise start the tray yourself. Not verified on a real restart (a GitHub runner cannot restart) |
| Pi Web does not come back | **Show Pi Web Log**; then in Ubuntu `pi-agent status` and `pi-agent doctor`. `Linger=no` (`loginctl show-user "$USER" -p Linger`) means systemd starts Pi Web only while you have a terminal open: `sudo loginctl enable-linger "$USER"` |
| "Pi Agent is not installed in …" | the tray found no `~/.local/share/pi-agent/bin/pi-agent` for that distribution and user: install Pi Agent there, or start the tray with the right `--distro` / `--user` |
| Pi Agent installed under a custom `PI_AGENT_HOME` | not supported by the tray: it runs `wsl.exe --exec`, which reads no shell profile, so a `PI_AGENT_HOME` set in `~/.profile` or `~/.bashrc` is not seen and the tray looks only in `~/.local/share/pi-agent`. Install Pi Agent at the default place to use the tray |
| Port taken | the tray refuses a port that Windows already uses or reserves; `pi-agent port` refuses one that Linux uses, and suggests a free one |

## Logging in to Claude Code and Codex (OAuth callbacks on localhost)

The AI CLIs run inside WSL and keep their logins there; a login you made on the Windows side does not carry over. Log
in once inside WSL (in Pi Web's **AI 帳號** page, or in an Ubuntu terminal with `~/.local/share/pi-agent/bin/claude`
and `~/.local/share/pi-agent/bin/codex`). The browser login of these CLIs ends with a redirect to a small server the
CLI opens on `localhost:<port>` inside WSL. With WSL's default NAT networking, `localhostForwarding` (on by default)
forwards Windows' `localhost` to that server, so the Windows browser that opened the login page completes it. If the
redirect page cannot be reached (`localhostForwarding=false` in `.wslconfig`, a VPN or security product in the way),
use the CLI's code-paste or device-code login when it offers one, or open the login from a browser inside WSL. **Not
verified**: no real Claude or Codex account was used on the GitHub runner; the WSL2 preview line recorded these logins
working on a real Windows 10 PC with rc.7.

## Access from other devices

Not on WSL2 in this version. With NAT networking, other devices cannot reach a service in WSL; opening it needs
Windows administrator rights and either mirrored networking (`networkingMode=mirrored`, Windows 11 22H2 or later) with
Hyper-V firewall rules, or a `netsh interface portproxy` rule with a firewall rule. Pi Agent sets up neither, so
`pi-agent remote on` refuses on WSL2 and the tray only shows the reason ([DESKTOP-CONTROLS.md](DESKTOP-CONTROLS.md)).

## Updating and removing

- **Pi Agent**: Check for Updates tells you when a newer release is out and opens its page. Update inside WSL as on
  Ubuntu (rerun `install.sh` from the new tag with its Pi Web artifact), then **Restart Pi Web** from the tray. The
  installer keeps your data, the port and an autostart you turned off.
- **The tray**: quit it and replace the exe (Windows keeps a running exe locked).
- **Remove the tray**: turn off Start Tray at Login (or delete the value `Pi Agent Tray` under
  `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`), quit it, delete the exe, `%LOCALAPPDATA%\Pi Agent Tray` and
  `HKCU\Software\WOOWTECH\Pi Agent Tray`. Pi Agent inside WSL is not touched.

What the tray writes on Windows: `%LOCALAPPDATA%\Pi Agent Tray\` (`tray.log`, `state.json` with the address and the
keepalive's process id, `pi-web.log` when you ask for it), `HKCU\Software\WOOWTECH\Pi Agent Tray` (`Distro`, `User`,
`SeenUpdateVersion`) and the Run value above. Nothing of Pi Agent's own data or logins is copied to Windows.

## Why .NET Framework 4.8

Windows 10 (1903 and later) and Windows 11 ship .NET Framework 4.8 and keep it serviced with Windows, so the tray is one
exe of about 100 KB that installs nothing and that the existing Authenticode signing can sign as one file. Upstream's
launcher targets the same framework (C# 7.3), which keeps the fork's diff readable. .NET 8 would need either the .NET
Desktop Runtime on every PC or a self-contained build of tens of megabytes, and its support ended in November 2026.

## Reproducible build

The same `windows/tray` and `VERSION` give the same `Pi Agent Tray.exe`, byte for byte, from any folder and any commit,
with the same .NET SDK (`PiAgentTray.csproj`: a deterministic compile, no commit in the product version, no PDB, source
paths mapped). The job that builds it (`windows-tray.yml`, "Build Pi Agent Tray.exe") builds it a second time from a
copy in another folder with no `.git` and fails when the two differ; both SHA-256 are in the job summary and in
`REPRODUCIBLE.txt` of the `pi-agent-tray` artifact, and `BUILD-INFO.txt` names the SDK. To check a downloaded exe:

```powershell
dotnet build windows/tray/PiAgentTray.csproj -c Release -p:Version=$((Get-Content VERSION -Raw).Trim()) -o out/tray
Get-FileHash -Algorithm SHA256 'out/tray/Pi Agent Tray.exe', "$env:USERPROFILE\Downloads\Pi Agent Tray.exe"
```

## The WSL2 preview line (v0.3.0-rc)

Separately from main, the WSL2 preview installer (`Install-Pi-Agent.exe`, signed rc.7; rc.9 in pull request #29, a
draft not for merge) creates a dedicated `PiAgent` distribution and keeps it running with `keepalive.ps1` from a
scheduled task. The tray picks that distribution when it exists and takes the same mutex as `keepalive.ps1`, so the
two never both hold it; replacing `keepalive.ps1` and the Start menu shortcut with the tray in that installer is
future work on that line.

## What was tested, and what was not

On GitHub's `windows-2025` runner with WSL 2 and Ubuntu 24.04 (`.github/workflows/windows-tray.yml`), with the kit of
the commit under test installed inside WSL as a normal user: every menu action once through `--selftest` (status, open,
restart with a new service process, stop and start, a port change and back with the old port closed, a stop, a start
and a port change made outside the tray and shown by its status read, remote access
shown as unavailable with the kit's reason, update-check, Start at Login written, read back and removed, the log copy,
Quit ending the keepalive); the distribution stopping by itself without the tray and staying up with it; the running
tray's 30-second status read following a stop and a port change made in WSL; recovery after `wsl --shutdown` with
autostart off (the tray starts Pi Web); a second tray only opening the page; the keepalive ending and the distribution stopping after the
tray was killed; and a browser on Windows opening Pi Web at the tray's address, with two new chats answered by a local
mock model and no dependency warning.

Not tested for 0.2.28 (the repository owner decided on 2026-12-27 to ship without tests on a real PC): a real
Windows 10 or 11 PC at all, so none of the following has been seen on one:

- the tray icon and menu as a person sees and clicks them (the runner has no person; the self-test calls the same code
  without the dialogs);
- SmartScreen's prompt for the unsigned exe ("More info → Run anyway");
- Start Tray at Login across a real sign-in;
- a restart of Windows (the tray at the next sign-in, WSL and Pi Web coming back);
- sleep and resume (the keepalive and Pi Web after the PC wakes);
- Windows on ARM64;
- a Claude Code or Codex login through the OAuth callback on `localhost` (the browser on Windows, the CLI inside WSL);
- a signed exe (0.2.28 has none).
