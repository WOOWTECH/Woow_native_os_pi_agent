# Pi Agent.app: the menu bar control on macOS (native 0.2.28)

`/Applications/Pi Agent.app` puts Pi Agent in the macOS menu bar (a π). It is a control of the install that is already
there, not a second Pi Web: Pi Web keeps running as the install's launchd agent (`io.woowtech.pi-agent`, started at login
by `RunAtLoad`), and every menu item that changes something runs the install's own `pi-agent` command
(docs/DESKTOP-CONTROLS.md), with the checks that command makes in Terminal. Quitting the app leaves Pi Web running.
It ships together with the Windows tray of the same release (0.2.28, docs/WSL2.md).

## 白話說明（繁體中文）

- 安裝套件（.pkg）會把 **Pi Agent.app** 放在「應用程式」裡，和 Pi Agent.command 並排。打開後選單列會出現一個 π，
  沒有 Dock 圖示。
- 選單第一行顯示 Pi Web 現在的狀態和連接埠（例如「Pi Web 執行中（連接埠 30141）」）。狀態在背景讀取（打開選單時、每 30 秒、
  每次變更後），選單會立刻打開，讀完再更新；就算 `pi-agent` 卡住，選單也不會跟著卡住。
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
| status line | `pi-agent url` (the port) and `pi-agent status` (launchd's line for exactly this label), whether 127.0.0.1:PORT answers, and, with `lsof`, whether Pi Web listens on every interface. Read off the main thread when the menu opens, every 30 s and after each change; the menu opens at once with the last state and changes in place when the read is done, and each command of the read is stopped after 5 s together with what it started (its process group), so a `pi-agent` that hangs cannot freeze the menu or leave a hung `launchctl` or `curl` behind; while a change runs the timer and opening the menu read nothing |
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
returns before launchd has removed the job. `pi-agent status` on macOS prints only the `launchctl list` line whose label
is exactly the install's (before 0.2.28 a prefix match also printed `io.woowtech.pi-agent.session-home` and the app's
`application.io.woowtech.pi-agent.menu.*` lines, instead of "not loaded" when Pi Web's job was not loaded).

### Test hooks in the shipped app

The app that users get carries the hooks its CI uses: `--selftest OUT`, `--snapshot OUT`, `--screenshot-menu OUT` and
the environment variable `PI_AGENT_TRAY_CLI` (with the `PI_AGENT_TRAY_TEST_*` answers of `--selftest`). They stay in, so
that CI tests the same binary the pkg installs, and they give nobody anything they do not already have:

- The three flags act only when they are on the app's command line. Finder, the Dock, the login item and LaunchServices
  start the app without arguments; whoever can start it with arguments is the same user, who can run `pi-agent` in
  Terminal directly. `--selftest` chooses menu items with scripted answers, which changes the install exactly as those
  clicks would (port, restart, access from other devices only with a password file that user names); the other two only
  read and write the report or screenshot named. No report holds a password (tests/macos-tray.sh checks it).
- `PI_AGENT_TRAY_CLI` replaces the install's `pi-agent` only with an absolute path to a regular, executable file owned
  by the same user that neither group nor others can write (`Kit.ownedAndPrivate`): another account cannot plant one,
  and the same user could run that file anyway. The app opened from Finder or at login gets no shell environment.
- The `PI_AGENT_TRAY_TEST_*` variables are read only together with `--selftest`, `--snapshot` or `--screenshot-menu`.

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
  again; a stand-in whose `url` and `status` hang: the menu still opens at once (`menuOpenMs` under 500 ms on the main
  thread while the read runs), each command is stopped after 5 s, and the menu then shows what it could read; the two
  programs each hung command started first (one deaf to SIGTERM, as a hung `launchctl` or `curl` could be) are gone
  after it (SIGTERM to the command's process group, SIGKILL 2 s later).
- `tests/macos-tray-live.sh`, the CI job "Menu bar app" of `macos-installer.yml` on macos-15 (arm64) and macos-15-intel
  (x64): a real install of the checkout (`tests/macos-installer.mjs`), the app copied to `/Applications` next to
  `Pi Agent.command`, the same `--selftest` with each command written down by a wrapper outside the app (`restart` this
  time; opening the menu five times, each under 500 ms on the main thread; the screenshot after Open Pi Web taken only
  once a browser window's title is Pi Web's and the window is no longer a blank page, so it shows Pi Web drawn), Pi Web checked over 127.0.0.1 after each change, and from the network side with curl while access is on (307 to
  `/login`, 401, 200 with the password) and after it is off (refused); screenshots of the menu (English, remote on,
  Chinese); Quit leaves Pi Web answering; the app opened by LaunchServices finds the install, opens Pi Web when opened
  again, a second copy leaves; then two new chats in Pi Web and the settings tabs with no dependency warning
  (`.github/e2e-newchat`, the scripts of the 0.2.27 acceptance draft).
- `tests/macos-launchd-restart.sh`, in the same job before the app: `pi-agent restart` three times on the ephemeral
  launchd path (`launchctl bootstrap` / `bootout`, where "Bootstrap failed: 5" was seen), each time a new Pi Web process
  that answers; the order before the fix (stop and start at once) is run once for comparison and only recorded.
  `tests/desktop-controls.sh` (section J, any OS) checks `pi-agent status` and both restart paths against a stand-in
  launchctl that keeps a booted-out job for a moment.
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
