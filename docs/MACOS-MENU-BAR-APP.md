# Pi Agent.app: the menu bar control on macOS (native 0.2.28)

`/Applications/Pi Agent.app` puts Pi Agent in the macOS menu bar (a π). It is a control of the install that is already
there, not a second Pi Web: Pi Web keeps running as the install's launchd agent (`io.woowtech.pi-agent`, started at login
by `RunAtLoad`), and every menu item that changes something runs the install's own `pi-agent` command
(docs/DESKTOP-CONTROLS.md), with the checks that command makes in Terminal. Quitting the app leaves Pi Web running.
It ships together with the Windows tray of the same release (0.2.28), which is reviewed in its own pull request.

## 白話說明（繁體中文）

- 安裝套件（.pkg）會把 **Pi Agent.app** 放在「應用程式」裡，和 Pi Agent.command 並排。打開後選單列會出現一個 π，
  沒有 Dock 圖示。
- 選單第一行顯示 Pi Web 現在的狀態和連接埠（例如「Pi Web 執行中（連接埠 30141）」）。
- 「打開 Pi Web」用預設瀏覽器打開；「重新啟動 Pi Web…」會先問你，因為重新啟動會中斷正在進行的對話。
- 「連接埠：30141…」換連接埠；「允許其他裝置存取」**預設關閉**，第一次開要設一組至少 8 個字元的密碼，
  密碼存在安裝資料夾裡一個只有你能讀的檔案（0600），不會出現在指令列或設定檔。連線沒有加密，只在信任的網路或 VPN 上開。
- 「檢查更新…」只會告訴你有沒有新版、幫你打開版本頁面，**不會自己下載或安裝**。上游的 Pi Web 桌面版會把自己換成
  上游原版（沒有 Omnigent、Agent Connect、AI 帳號），這個 app 拿掉了那一段。
- 「登入時開啟這個選單」只管這個選單本身；Pi Web 服務本來就會在登入時自己啟動。
- 「結束 Pi Agent 選單」只關掉選單，Pi Web 繼續跑。
- 這一版的 app 還沒有 Apple 簽章（等簽章用的 Mac），在 GitHub 的 Mac 上自動測過每一個選單項目，但還沒在真的 Mac 上點過。

## The menu

| Item | What it does |
|---|---|
| status line | `pi-agent url` (the port) and `pi-agent status` (launchd's line for the label), whether 127.0.0.1:PORT answers, and, with `lsof`, whether Pi Web listens on every interface |
| Open Pi Web | `pi-agent open` |
| Restart Pi Web… / Start Pi Web | asks first, then `pi-agent restart`; `pi-agent start` when launchd has no agent loaded |
| Show Pi Web Log | reveals `$PI_AGENT_HOME/logs/pi-web.log` in Finder |
| Allow Access from Other Devices | on: a password typed twice when the install has no usable one (`pi-agent remote password --stdin`), then `pi-agent remote on --restart`, which refuses when a condition does not hold; off: asks, then `pi-agent remote off --restart`. While on: one "Copy http://ADDRESS:PORT" line per network address, and Change Password… (`pi-agent remote password --stdin`, then `pi-agent restart`) |
| Port: N… | the port dialog (1024-65535, not a bad port, not in use), then `pi-agent port N --restart`, then `pi-agent open` at the new address |
| Open This Menu at Login | `SMAppService.mainApp` register / unregister, for this app only |
| Pi Agent VERSION | opens the kit's releases page |
| Check for Updates… | `pi-agent update-check --json`: up to date, or the release and its page; nothing is downloaded. Once a day, quietly, a red dot when there is a newer release |
| Quit Pi Agent Menu | ends the app; Pi Web keeps running |

The app finds the install the way `scripts/macos/pi-agent-launch.sh` does: `PI_AGENT_HOME` when set, else the
`PI_AGENT_HOME` of `~/Library/LaunchAgents/io.woowtech.pi-agent.plist`, else `~/.local/share/pi-agent`. Without an
install the menu offers only Set Up Pi Agent… (opens `/Applications/Pi Agent.command`). The command gets a plain `PATH`
and only `HOME`, `USER`, `LOGNAME`, `SHELL`, `TMPDIR`, `LANG`, `LC_*`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`,
`PI_AGENT_HOME`, `PI_AGENT_LAUNCHD_LABEL`, `PI_AGENT_LAUNCHD_EPHEMERAL` and `PI_AGENT_UPDATE_URL` of the app's environment:
never an inherited `PI_WEB_PASSWORD`, `PI_WEB_HOSTNAME` or `PI_WEB_PORT`, never `PI_CODING_AGENT_DIR` (which makes
`pi-agent` refuse to restart). The password reaches the command on its stdin only. One copy runs at a time (a lock in
`~/Library/Application Support/Pi Agent/menu.lock`); opening the app again opens Pi Web.

`pi-agent restart` on macOS waits for launchd between stop and start since 0.2.28: without that wait the menu's
Restart (and every `--restart` of a port or remote-access change) could leave Pi Web stopped, because `launchctl bootout`
returns before launchd has removed the job.

## Where it comes from

`macos/tray/*.swift` is a fork of upstream pi-web's `packaging/macos/launcher` at v0.25.0 (MIT, Copyright (c) 2026 agegr;
`macos/tray/THIRD_PARTY_NOTICES`, copied into the app's Resources). Kept: the menu, its dialogs (port field, password typed
twice), the login item, the network address list, the π icon. Removed: the payload copied into `~/Library/Caches`, the
server process started with the login shell's environment, and the updater, including the `replaceItemAt` swap in
`main.swift` (critique finding 1): upstream's app replaces itself with upstream's own Pi Web, which has none of this kit's
patches. The menu text is upstream's `en` and `zh-Hant` tables rewritten for Pi Agent and in Taiwan terms (資料夾, 紀錄,
複製). Bundle identifier `io.woowtech.pi-agent.menu`, macOS 13 or later (SMAppService).

## Build and package

`scripts/build-macos-tray.sh --arch arm64|x64 --out DIR` builds `DIR/Pi Agent.app` with `swiftc` (Xcode or the Command
Line Tools) and an ad-hoc signature. `scripts/build-macos-pkg.sh` builds it for the pkg's architecture into
`/Applications`, makes it not relocatable (pkgbuild would otherwise install an upgrade wherever an older copy was moved),
signs it with `--sign-app` (Developer ID, hardened runtime, timestamp) together with tmux, and checks that tmux and the
app's binary are the only Mach-O files of the pkg. Like the pkg itself, the app reaches users only through a pkg a
maintainer builds (`release.yml` builds pkgs on `workflow_dispatch`); a tag does not publish a separate app.

## Tests

- `tests/macos-tray.sh` (any OS for the source checks; the app on macOS): the strings tables have exactly the keys the
  sources use, Taiwan terms, no self-updater or server code of upstream's app, the MIT notice; then the app against a
  stand-in `pi-agent` that writes down each call: with no install only Set Up is offered; `--selftest` chooses every item
  and the calls are exactly `open`, `port 30155 --restart`, `open`, `start`, `remote password --stdin`,
  `remote on --restart`, `remote off --restart`, `update-check --json`; the password is in no argument, report or output;
  an inherited `PI_WEB_PASSWORD` does not reach the command; one instance, and the running copy opens Pi Web when opened
  again.
- `tests/macos-tray-live.sh`, the CI job "Menu bar app" of `macos-installer.yml` on macos-15 (arm64) and macos-15-intel
  (x64): a real install of the checkout (`tests/macos-installer.mjs`), the app copied to `/Applications` next to
  `Pi Agent.command`, the same `--selftest` with each command written down by a wrapper outside the app (`restart` this
  time), Pi Web checked over 127.0.0.1 after each change, and from the network side with curl while access is on (307 to
  `/login`, 401, 200 with the password) and after it is off (refused); screenshots of the menu (English, remote on,
  Chinese); Quit leaves Pi Web answering; the app opened by LaunchServices finds the install, opens Pi Web when opened
  again, a second copy leaves; then two new chats in Pi Web and the settings tabs with no dependency warning
  (`.github/e2e-newchat`, the scripts of the 0.2.27 acceptance draft).
- `tests/build-macos-pkg.sh`: the app is in the pkg next to `Pi Agent.command`, of the pkg's architecture, sealed,
  runnable by other users, with the pkg's version, and not relocatable.

## Not verified, and limits

- Signing and notarization: the app is ad-hoc signed in CI. With `--sign-app` it is signed like tmux, but no Developer ID
  build has been made (the signing Mac's secrets are not available to CI), so Gatekeeper on another Mac and the
  notarization of a pkg with an app inside are untested.
- A person clicking the menu on a real Mac: CI drives the same menu items through `--selftest` (NSMenu's
  performActionForItem with scripted answers to the dialogs), not by mouse; the dialogs themselves (NSAlert) are shown
  only on a real Mac.
- Open This Menu at Login on a GitHub runner: SMAppService's answer there is recorded, not required.
- The app is installed only by the pkg. An install made with `./install.sh` from a clone has no app (build one with
  `scripts/build-macos-tray.sh` and copy it to `/Applications`).
- No app icon of its own yet (the generic one); the menu bar shows the π.
