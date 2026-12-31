# Native release preparation

## 0.2.30

Changes from 0.2.29 (pull request 49, not released when this was written; this release is stacked on it and ships after
it): **Pi Web moves from 0.25.0 (`167d493f`) to 0.26.1** (`5e5d582f`, the commit of the annotated tag `v0.26.1`, whose
tag object is `090f3018`; Next 16.5.1, Pi SDK 1.12.0, semver 7.8.6 and parse5 8.1.1 now upstream's own), with **Omnigent
plugin `0.3.53-antigravity.0`** and **Agent Connect `0.1.35-antigravity.0`**, whose adapters are made on 0.26.1. AI
agents wrote it and AI agents checked it; no person has read it. The AI 帳號 patch (`d798b730...`), the shared runtime,
the desktop controls and apps, Omnigent 0.23.0 and Node 22.23.4 (Pi Web 0.26.1 needs >= 22.19.0) are those of 0.2.29.

- **DRAFT plugin packages.** Both are packed from the heads of draft pull requests that are not merged:
  Omnigent plugin `0.3.53-antigravity.0` from `a02ab62` (WOOWTECH/pi-omnigent-plugin#52; `3b56a010...`) and Agent
  Connect `0.1.35-antigravity.0` from `911ad26` (WOOWTECH/pi-paseo-plugin#39; `22efd026...`, the `archiveSha256` that
  #52's `draftProvenance` records), each by `git archive` of the commit and `npm pack --ignore-scripts` with umask 022
  (the same method gives the vendored `91230ff0...` for 0.3.51's `d0a6919` and `bc8c5b5a...` for 0.1.34's `a82d0ea`).
  **0.2.30 can only be released after #39 and then #52 are merged and both are packed again from `main`**; the
  versions may stay, but `PIN_OMNIGENT_PLUGIN_SHA256`, `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT`, `PIN_PASEO_PLUGIN_SHA256`,
  `candidate-packages/manifest.json` and the pin chain change once more (Before tagging, below).
- **The combined adapter is the plugin's again** (`PIN_OMNIGENT_UI_SHA256 = ed65858e...`, made on `5e5d582f`). The
  kit's own copy of the earlier 0.2.30 drafts (`rootfs/pi-web/combined-0.26.1.adapter.patch`, `PIN_PIWEB_ADAPTER_PATCH`,
  `PIN_PIWEB_ADAPTER_SHA256`) is removed; the `piweb` stage, `scripts/build-piweb-artifact.sh` and
  `lib/artifact-manifest.mjs` apply and bind the plugin's adapter, as up to 0.2.29, and `tests/macos-installer.mjs`
  checks strictly again that the adapter's `baseCommit` and `piWebVersion` are the pinned Pi Web. The plugin's adapter
  was made from the kit's (pi-omnigent-plugin#52), so what the kit's carried is in it:
  - `lib/request-security.ts`: upstream's #2328 refusal is kept as it is (with `Sec-Fetch-Site` sent, only
    `same-origin` and `none` pass, so an API read from another origin of the same site is refused); after it, an
    `Origin` header that is present but empty or malformed is refused.
  - `components/AppShell.tsx`, `app/settings.css`: the same hunks at the anchors where they now sit.
  - `package.json`, `package-lock.json`: the overrides (`semver@6` 6.3.2, dompurify 3.5.1, **ws 8.23.4**, es-toolkit
    1.53.1, hast-util-raw 9.2.2, hast-util-from-html 2.1.0) with their lock entries; CI's `npm ci` checks the lock.
  - Differences from the kit's copy: Omnigent plugin 0.3.52's change (no Omnigent hint under the home page's "Get
    started", six languages); and the opt-in loopback rule of pull request 53 in `lib/request-security.ts`
    (`PI_WEB_LOOPBACK_HOSTS_ONLY=1`: only `localhost`, `127.0.0.1` and `[::1]` as the Host, and no `X-Forwarded-For`).
    That rule is **off unless the variable is 1**; on this branch (pull request 53) `pi-web-start.sh` sets it when
    access from other devices is off (next item). Only comments of the hunk differ from the kit's copy of pull request 53.
  - The AI 帳號 patch applies on top unchanged (`PIN_AI_ACCOUNTS_PATCH_SHA256` is the same; checked with
    `git apply --cached` on `5e5d582f`).
- **Access off, loopback Hosts only** (pull request on `fix/remote-off-loopback-host`): with `PI_WEB_LOOPBACK_HOSTS_ONLY=1`,
  which `pi-web-start.sh` sets when access from other devices is off, `isApiRequestHostAllowed` (the plugin's combined
  adapter, `lib/request-security.ts`) accepts only `localhost`, `127.0.0.1` and `[::1]` (any port) and refuses a request
  whose `X-Forwarded-For` names another address, with the same 403 `Untrusted request`. In 0.2.29 a tailnet device that
  opened `http://<tailnet IP>:PORT` through `tailscale serve` got Pi Web without a password (an IP literal always
  passed); 0.2.29 only warned. With access on nothing changes. Also refused with access off: `*.localhost` names
  (upstream lets them through) and a reverse proxy on this machine that serves other devices and names them in
  `X-Forwarded-For` (turn access on for that). [DESKTOP-CONTROLS.md](DESKTOP-CONTROLS.md) has what remains (a plain TCP
  forward: `tailscale serve --tcp`, `ssh -L`, `socat`) and how to avoid it.
- **ws 8.23.4 everywhere the kit ships it.** ws 8.0.0-8.23.3 got four high-severity denial-of-service advisories on
  2026-12-30/31 (GHSA-rx28-c24h-x234, GHSA-w7p6-25gg-jppr, GHSA-8862-65x6-997w, GHSA-25qv-j4h4-x525), all fixed only in
  8.23.4:
  - Pi Web (the combined adapter's override; the lock's only `node_modules/ws`): 8.23.1 in 0.2.28 and 0.2.29 -> 8.23.4.
    Pi Web has no WebSocket server; ws is a client of the AI providers there.
  - Agent Connect's Paseo runtime (`runtime/package-lock.json`, the daemon's WebSocket **server** on `127.0.0.1:6769`
    and its connection to the relay): **8.23.0** in Agent Connect 0.1.34 (0.2.27-0.2.29) -> 8.23.4. The runtime lock
    changes, so the runtime revision moves from `0.18.1-r1-650ff47586d4` to **`0.18.1-r1-379bf00e0178`**
    (`379bf00e...`): the first start after the upgrade installs the new runtime in the background (about 0.6-0.7 GB),
    as for any runtime revision change.
  - Agent Connect's and the Omnigent plugin's own `ws` (8.23.1 in 0.1.34 / 0.3.51) -> 8.23.4.
  - `tests/artifact-manifest.test.mjs` fails when the vendored runtime lock, Agent Connect's dependency or the combined
    adapter's override names a ws below 8.23.4.
- **Plugin patches**: the four `rootfs/bin/omnigent-plugin-*-patch.mjs` add `0.3.53-antigravity.0` to their version
  lists; of the plugin source only `bin/install-ui.mjs` and `src/ui-retention.mjs` (the Pi Web version they name)
  changed from 0.3.51, so the anchors are the same. `tests/plugin-patch-coverage.mjs` reads 0.3.51 from v0.2.28.
- **Preview mode (upstream #2381)**: Pi Web 0.26.1 no longer rotates the preview-mode secrets itself
  (`bin/rotate-preview-secrets.js` is gone); `bin/pi-web.js` starts Next through `bin/next-server.js`, which drops the
  `x-prerender-revalidate` header. The kit still starts Pi Web as `pi-web-start.sh` -> `node bin/pi-web.js`, and
  `pi-web-rotate-preview.mjs` keeps rotating both files at every start as a second guard
  ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) §23). `install.sh` still requires `server/preview-props.json` in a
  prebuilt tree (the start script refuses to start without it).
- **Tests on the real 0.26.1 build** (job `ai-accounts` of `deployment-ci.yml`): `tests/piweb-same-origin-live.mjs`
  (new): remote access on with a password and `tailscale serve` simulated as for 0.2.29; the kit's own API
  (`/api/home`, `/api/ai-accounts`, `/api/omnigent`), the login, `/` and `/ai-accounts?embedded=1` pass same-origin from
  `127.0.0.1` and from the ts.net Host; same-site requests (another port, another ts.net name), cross-site requests, an
  empty Origin, `Origin: null` and a foreign Origin without Fetch Metadata get 403; the published (build-time)
  preview-mode id, the id in the files and a random id get 401. `tests/pi-web-preview-live.mjs` now expects the id in
  the files to be refused through the launcher (on 0.25.0 it expected 200), checks on Linux that `bin/pi-web.js` started
  Next through `bin/next-server.js` (E1), and starts Next without the launcher as the positive control, which accepts
  that id (E2). The Mac jobs build 0.26.1 the same way.
- **User-visible changes** (upstream 0.26.0 and 0.26.1): pasting a file attaches it, quoting text selected in the
  Markdown preview, a table of contents in the Markdown preview, the progress of running subagents, syntax colours in
  the file cards, Page Up / Page Down from the input, input-method renames in the file list, and **the terminal follows
  the app theme by default** (light with a light theme; its theme button brings dark back). Upstream's "Phone Access
  from Anywhere" is part of its desktop apps and not of this installation. From the plugins: no Omnigent hint under
  "Get started" on the home page (Omnigent plugin 0.3.52).
- **Installer inputs**: 73, as in 0.2.29 (the kit's adapter row of the earlier drafts is gone again); the rows of
  `VERSION`, `install.sh`, `lib/pins.sh`, `candidate-packages/manifest.json`, the two plugin archives, the four plugin
  patch scripts and `rootfs/bin/pi-web-start.sh` (a comment) move.
- **Upgrade from 0.2.29**: `./install.sh` from the 0.2.30 checkout with the 0.2.30 Pi Web artifact replaces the Pi Web
  tree and the two plugins; restart Pi Web once from a terminal on that machine (`pi-agent restart`), which ends the
  conversations that are running. Agent Connect then installs the new Paseo runtime (`379bf00e0178`) in the background.
  Keep a copy of `data/settings.json` and `data/models-store.json` first, as for 0.2.25 (whether Pi SDK 1.12 rewrites
  them was not checked). **Way back**: reinstall from the v0.2.29 tag with its own `piweb-0.25.0-*` artifact and
  restart Pi Web; that also puts Omnigent plugin 0.3.51 and Agent Connect 0.1.34 (runtime `650ff47586d4`, ws 8.23.0)
  back. If Pi Web 0.25.0 then does not read the settings or saved models, stop Pi Web, put the two copies back one at a
  time and start it again (as in §30 of OPERATIONS-GOTCHAS.md, without putting back the whole `data/` folder).

### Before tagging 0.2.30

- 0.2.29 (pull request 49) is merged and released first; this branch is then brought onto `main` without changing its
  tree beyond 0.2.29's own merge.
- WOOWTECH/pi-paseo-plugin#39 is merged (squash), then WOOWTECH/pi-omnigent-plugin#52 is pointed at that `main` commit
  and its archive, tested and merged; both plugins are packed again from their `main` commits by the method above, and
  `lib/pins.sh`, `candidate-packages/` (archives and `manifest.json`: sourceCommit on `main`, the DRAFT status words
  removed), `tests/artifact-manifest.test.mjs` (Agent Connect `sourceCommit`), the controller's and driver's
  `PLUGIN_SHA`, the installed plugin members and the pin chain follow. `PIN_OMNIGENT_UI_SHA256` stays `ed65858e...`
  unless the adapter itself changes.
- The repository owner's acceptance sentence for 0.2.30 must be in [the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md),
  with the classification `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review files frozen again, after a
  non-author review of the final head. Keep the existing review and CI requirements. The tag must have the same tree as
  the reviewed and tested pull request head.
- The release workflow builds the three Pi Web artifacts for 0.2.30 (`piweb-0.26.1-*`, receipts naming 0.2.30 and the
  plugin's adapter `ed65858e...`).
- A person opens Pi Web 0.26.1 once on a real Mac (the pkg or `./install.sh`), starts a new conversation and opens
  Settings › Omnigent, Agent Connect and AI 帳號, or the release notes say that this was not done.

## 0.2.29

Changes from 0.2.28: access from other devices and the tailnet, `pi-agent remote status`, and the GNOME live job of the
Ubuntu tray (pull request 49, with pull request 50 merged into it). AI agents wrote it and AI agents checked it; no
person has read it. Apart from `VERSION`, `rootfs/bin/pi-agent`, `rootfs/bin/pi-agent-settings.sh` and
`rootfs/bin/pi-web-start.sh`, nothing that `install.sh` installs changes: Pi Web 0.25.0 (`167d493f`), the combined
adapter `56e35da1...`, the AI 帳號 patch `d798b730...`, the plugins (Omnigent `0.3.51-antigravity.0`, Agent Connect
`0.1.34-antigravity.0`), the shared runtime, the desktop apps, Omnigent 0.23.0 and Node 22.23.4 are those of 0.2.28.

- **The remote fallback keeps the password** (`rootfs/bin/pi-web-start.sh`). With access from other devices on, when
  another program holds Pi Web's port on a network address only (`tailscale serve` of the same port on the tailnet
  address, found on a real Mac on 2026-12-28), the start falls back to `127.0.0.1` as in 0.2.28 but now keeps the
  password of `pi-agent remote`. `tailscale serve` forwards the tailnet to `127.0.0.1:PORT`, so 0.2.28 handed Pi Web to
  the tailnet without a password while access was on with one. The WARN of the start says so and names `tailscale
  serve`; `pi-agent remote on` warns up front. The other fallbacks are unchanged
  ([DESKTOP-CONTROLS.md](DESKTOP-CONTROLS.md)).
- **`pi-agent remote status` says what runs** (`rootfs/bin/pi-agent`, `rootfs/bin/pi-agent-settings.sh`): the listeners
  of Pi Web's port from `/proc/net/tcp` and `tcp6` on Linux and WSL2, `netstat -an -p tcp` (else `lsof`) on a Mac,
  never a network connection; `Pi Web now: listening on every interface / on 127.0.0.1 only / nothing listens /
  unknown`; `other devices open: http://IP:PORT` only while Pi Web listens on every interface; another program on
  another address of the port is named with a WARN.
- **The tailnet name with access on** (pull request 50, the repository owner's decision of 2026-12-30). `tailscale
  serve` forwards with the Host the tailnet device asked for (`<machine>.<tailnet>.ts.net`), and Pi Web 0.25 refuses a
  name it was not given with 403 "Untrusted request" before the password check. With access on, the start appends this
  machine's MagicDNS name (`Self.DNSName` of `tailscale status --json`, read only, 5 s at most, never on WSL2) to
  `PI_WEB_ALLOWED_HOSTS`: tailnet devices then meet the password (401 without, 200 with). With access off nothing is
  added, a `PI_WEB_ALLOWED_HOSTS` from the service environment is dropped (with a log line), and the ts.net name keeps
  getting 403.
- **Access off and `tailscale serve` on the same port: a WARN, not a fix.** Pi Web lets every IP literal through its
  Host check, and the kit does not patch Pi Web. With access off, a tailnet device that opens `http://<tailnet IP>:PORT`
  of such a serve gets Pi Web **without a password**; this is so since 0.2.28. The start, `pi-agent remote status` and
  `pi-agent remote off` now print a WARN that says how to end the serve (`tailscale serve reset`, or the form the serve
  was made with plus `off`) or to turn access on.
- **The GNOME live job of the Ubuntu tray** (`tests/ubuntu-tray-gnome-live.py`, `.github/workflows/ubuntu-tray.yml`):
  the driver found one bounding box from the notification dot to the icon and clicked beside the icon (run 52212583827).
  The changed columns of the top bar now form areas, an area wider than three times its height is cut to its right end,
  and a menu that does not open is looked for again at another area; `tests/test_ubuntu_tray_gnome_icon.py` (new, run
  by `tests/ubuntu-tray.sh` and by the GNOME job) holds it. Test only; the tray itself is unchanged.
- **Tests**: `tests/desktop-controls.sh` (the fallback keeps the password; section K, the listeners; the tailnet name with
  a stand-in `tailscale`), `tests/remote-access-live.mjs` (new; real Pi Web in `deployment-ci.yml`: a ts.net Host with
  access on 307 / 401 / 200, with access off 403), `tests/macos-tray-live.sh` 1b (401 without and 200 with the password,
  `remote status` naming the holder, the ts.net Host through a stand-in at the Tailscale app's CLI path). See
  [TESTING.md](TESTING.md#0229).
- **Installer inputs**: the same 73 as 0.2.28; the rows of `VERSION`, `rootfs/bin/pi-agent`,
  `rootfs/bin/pi-agent-settings.sh` and `rootfs/bin/pi-web-start.sh` move.
- **Upgrade from 0.2.28**: `./install.sh` from the 0.2.29 checkout with the 0.2.29 Pi Web artifact (on a Mac the 0.2.29
  pkg) keeps everything else and brings the new start script and `pi-agent`; then `pi-agent restart` once, so that Pi
  Web starts with the new start script. Nothing changes for an install with access from other devices off and no
  `tailscale serve` on Pi Web's port. **Way back**: reinstall from the v0.2.28 tag with its own Pi Web artifact (on a
  Mac the 0.2.28 pkg) and run `pi-agent restart`; the remote settings and the password file are kept.

### Before tagging 0.2.29

- The repository owner's acceptance sentence for 0.2.29 must be in [the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md),
  with the classification `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review files frozen again, after a
  non-author review of the whole difference from `main` (pull requests 49 and 50 and the commit that makes it 0.2.29).
  Keep the existing review and CI requirements. The tag must have the same tree as the reviewed and tested pull request
  head.
- The tray ships unsigned, as in 0.2.28. `release.yml` does not build or attach `Pi Agent Tray.exe`: attach the exe of
  the `pi-agent-tray` artifact of `windows-tray.yml` on the accepted pull request head, write the exe's SHA-256 from
  that job's summary (both builds the same) in the release notes, and say in them how to get past SmartScreen ("Unknown
  publisher": More info → Run anyway, [WSL2.md](WSL2.md)).
- The unsigned macOS pkgs come from a manual dispatch of `release.yml` on `main` (as for 0.2.28); signing the app with a
  Developer ID and notarizing the pkg happen on the signing Mac.
- The release workflow builds the three Pi Web artifacts again for 0.2.29 (receipts naming 0.2.29).
- A person runs the tailnet checks of the Mac runbook once on a real Mac (access on behind `tailscale serve`: the
  password kept, the ts.net name 401 / 200; `pi-agent remote status`), or the release notes say what was not done.
- A real Windows 10 or 11 PC is **not tested for 0.2.29**; the release notes say so.
- The Ubuntu tray's GNOME icon box is tested in CI only (the GNOME live job), unless a person clicks the tray on a real
  Ubuntu Desktop before the tag; the release notes say which.

## 0.2.28

Changes from 0.2.27: the desktop apps of the plan for upstream Pi Web's desktop features, all controls of the kit's own
service: the macOS menu bar app `Pi Agent.app` (stage 3, [MACOS-MENU-BAR-APP.md](MACOS-MENU-BAR-APP.md), pull request
42), the Windows tray `Pi Agent Tray.exe` for Pi Agent on WSL2 (stage 5, [WSL2.md](WSL2.md), pull request 43) and,
in part 3 of the candidate, the Ubuntu tray `pi-agent-tray` (the panel indicator, [DESKTOP-CONTROLS.md](DESKTOP-CONTROLS.md#ubuntu-tray-native-0228)),
and the macOS fix of `pi-agent restart` that the menu's CI found. The two pull requests were reviewed apart and are combined
on one head, the 0.2.28 candidate; they stay open as history until 0.2.28 ships. AI agents wrote it and AI agents
checked it; no person has read it. Apart from `VERSION`, `rootfs/bin/pi-agent`, `install.sh`'s wire stage and the new
`linux/tray/` files (Linux only), nothing that `install.sh` installs changes: Pi Web 0.25.0 (`167d493f`), the combined adapter `56e35da1...`, the AI 帳號 patch `d798b730...`, the plugins
(Omnigent `0.3.51-antigravity.0`, Agent Connect `0.1.34-antigravity.0`), the shared runtime, the desktop controls,
Omnigent 0.23.0 and Node 22.23.4 are those of 0.2.27.

**macOS: `Pi Agent.app`**

- **`macos/tray/*.swift`** (new), forked from upstream pi-web's `packaging/macos/launcher` at v0.25.0 (MIT, notice in
  `macos/tray/THIRD_PARTY_NOTICES`): a control of the install's launchd agent through `pi-agent`; the payload copy, the
  server process and the self-updater (with the `replaceItemAt` swap) removed. English and Taiwan Chinese. The status
  (`pi-agent url`, `pi-agent status`, the port probe, `lsof`) is read off the main thread when the menu opens, every
  30 s and after each change, each command stopped after 5 s: a `pi-agent` that hangs cannot freeze the menu (review
  of pull request 42). The app starts each command in a process group of its own (`spawn.swift`, `posix_spawn`); when
  one runs out of time the whole group gets SIGTERM and, 2 s later, SIGKILL, so a `launchctl` or `curl` that hangs
  under it does not outlive it; while a change runs, the 30 s timer and opening the menu read nothing (the change reads
  the state when it is done) (review of the candidate, minors 1 and 2). `--selftest`, `--snapshot`, `--screenshot-menu` and `PI_AGENT_TRAY_CLI` stay in the shipped
  binary; why that is safe is in MACOS-MENU-BAR-APP.md ("Test hooks in the shipped app").
- **`scripts/build-macos-tray.sh`** (new) and **`scripts/build-macos-pkg.sh`**: the app built with `swiftc` into
  `/Applications`, not relocatable, signed with `--sign-app` with tmux; tmux and the app's binary are the only Mach-O files.
  Building a pkg now needs `swiftc` (Xcode Command Line Tools) on the build Mac.
- **`rootfs/bin/pi-agent`**: **`pi-agent restart` on macOS waits for launchd** between stop and start (up to 30 s, until
  `launchctl print gui/UID/LABEL` no longer knows the job). `launchctl bootout` can return before launchd has removed the
  job; the bootstrap right after failed with "Bootstrap failed: 5: Input/output error" and Pi Web stayed stopped (CI run
  52060241707, the menu's Restart; every `--restart` of `pi-agent port` and `pi-agent remote` goes through it). A stop of
  a job that is not loaded no longer ends the restart. `pi-agent autostart` on macOS names the app. **`pi-agent status`
  on macOS** prints only the `launchctl list` line whose label is exactly the install's (a prefix match also printed
  `io.woowtech.pi-agent.session-home` and the app's `application.io.woowtech.pi-agent.menu.*` lines instead of "not
  loaded").
- **Tests**: `tests/macos-tray.sh` (also a hung `pi-agent`), `tests/macos-tray-live.sh`, `tests/macos-launchd-restart.sh`
  (restart on the ephemeral launchd path, where "Bootstrap failed: 5" was seen), the job "Menu bar app" of
  `macos-installer.yml` (arm64, x64), `tests/build-macos-pkg.sh`, section J of `tests/desktop-controls.sh` (status and
  both restart paths against a stand-in launchctl). See [TESTING.md](TESTING.md#0228).

**Windows (WSL2): `Pi Agent Tray.exe`**

- **`windows/tray/` (new)**, C# 7.3 for .NET Framework 4.8 (in Windows 10 1903+ and 11; one exe, nothing to install;
  .NET 8 would need a runtime or a large self-contained build, and its support ended in November 2026). Forked from
  upstream Pi Web's `packaging/windows/launcher` at v0.25.0 (`167d493`, MIT, notice in
  `windows/tray/THIRD_PARTY_NOTICES.md`) into a controller of the kit's service: it runs no Pi Web and replaces nothing.
  - Keepalive: one `wsl.exe -d <distro> --exec /usr/bin/sleep infinity` in a kill-on-close Job Object that only the tray
    holds, started again with a back-off (5 s, doubling to 60 s) when it ends; it also takes the
    `Local\PiAgentWslKeepalive-<distro>` mutex of the WSL2 preview line's `keepalive.ps1`.
  - Every action through the kit's own command inside WSL (`wsl.exe -d <distro> [-u <user>] --exec /bin/sh -c ...
    pi-agent <args>`, with the user's systemd bus exported): `url`, `start`, `stop`, `restart`, `port <N> --restart`
    (after a Windows-side check that the port is free and not reserved), `remote status` (the menu item explains why
    access from other devices is not available on WSL2; it is never a switch), `update-check --json` (the release page;
    nothing is downloaded), and the journal for Show Pi Web Log. The status and the port are read again every 30 s, when
    the menu opens and before Open Pi Web.
  - Open Pi Web at `http://localhost:<port>` (`http://127.0.0.1:<port>` only when localhost does not answer), one tray
    per user (a second start opens the page), Start at Login in `HKCU\...\Run` with Task Manager's StartupApproved,
    English and Traditional Chinese (Taiwan), `--distro` / `--user` (saved), `--selftest` and `--screenshots` for CI.
  - Removed from upstream's app: the bundled Node and Pi Web, owning the server process, the DPAPI remote-access
    password and the network switch, the download of upstream's zip.
  - **Unsigned in 0.2.28** (the repository owner's decision of 2026-12-27): SmartScreen says "Unknown publisher" the
    first time; More info → Run anyway ([WSL2.md](WSL2.md)). **Reproducible**: a deterministic compile with no commit
    in the product version and no PDB, so the same source gives the same exe from any folder or commit (one source had
    built as `a5edf37f...` and `222c33e8...`; review of the candidate, minor 3).
- **`.github/workflows/windows-tray.yml` (new)**: builds the exe on `windows-latest` (target framework read back; built
  again from a copy in another folder without `.git` and compared byte for byte, both SHA-256 in the job summary) and
  drives it on `windows-2025` with WSL 2 Ubuntu 24.04 against this commit's kit installed inside WSL: the self-test of
  every action, pictures of the menu and dialogs, the keepalive (control without the tray, held with it, back after
  `wsl --shutdown`, released when the tray is killed), a second tray, and two new chats from a Windows browser at the
  tray's address with no dependency warning. See [TESTING.md](TESTING.md#0228).
- **`docs/WSL2.md` (new)**: installing on WSL2 with systemd and linger, the tray, the keepalive, recovery after
  `wsl --shutdown` and a Windows restart, OAuth callbacks on localhost for the Claude Code and Codex logins, access
  from other devices, updating and removing.

**Ubuntu: Pi Agent Tray (part 3 of the candidate)**

- **`linux/tray/pi-agent-tray` (new)**: a panel indicator for Ubuntu desktops, the Mac menu item for item (status and
  port, Open Pi Web, Restart / Start, Show Pi Web Log, Allow Access from Other Devices with its Copy lines and Change
  Password…, Port…, Start Tray at Login, Pi Agent VERSION, Check for Updates…, Quit), English and Taiwan Chinese; the
  two switches say their state in words ("…: On / Off", "…：開／關"), since GNOME Shell's AppIndicator extension draws no
  check marks. One Python 3 file on Ubuntu's own `python3-gi`, GTK 3 and `gir1.2-ayatanaappindicator3-0.1` (or the older
  AppIndicator3); no pip, no virtual environment. Ubuntu Desktop 22.04 and 24.04 do not install
  `gir1.2-ayatanaappindicator3-0.1`: started from the applications menu without it, the tray shows the exact apt command
  and an Install Packages… button (`pi-agent tray deps`, then the tray starts). Every change through the install's
  `pi-agent`; the status read on a thread of its own (start, every 30 s, after each change), each command stopped after
  5 s with its process group (its leader not reaped before the signals, so nothing outside it is signalled); `pi-agent
  open` left running after 30 s (the opener can be the browser); one change at a time, the changing items greyed out
  while it runs and no status read meanwhile; the password only on the command's stdin; the command's environment
  without `PI_WEB_PASSWORD`, `PI_WEB_HOSTNAME`, `PI_WEB_PORT` and `PI_CODING_AGENT_DIR`; one copy per user (a second
  start opens Pi Web); Quit stops nothing. Two icons `linux/tray/pi-agent-tray.png` and `pi-agent-tray-update.png` (PNG, which a panel draws without an SVG loader; drawn by `scripts/make-tray-icons.py`; the
  daily update check's red dot). `--selftest`, `--snapshot`, `--screenshot-menu`, `--test-answers` and
  `PI_AGENT_TRAY_CLI` stay in the shipped file, with the Mac app's rules (DESKTOP-CONTROLS.md, "Ubuntu tray").
- **`rootfs/bin/pi-agent`**: `pi-agent tray deps [--print]` (the missing packages with `apt-get` through `pkexec`, which
  asks for the password in a window; never `sudo`: without `pkexec` it prints the `sudo apt install` line), `pi-agent
  port N --restart` now waits until Pi Web answers on N and exits 1 otherwise, and the unit it edits is the one systemd
  loaded, in the folder the `systemd --user` manager reads (with `XDG_CONFIG_HOME` set, 0.2.26 and 0.2.27 saved the port
  but left the unit, and Pi Web came back on the old port without a word; `install.sh` and `pi-agent` now share
  `pa_set_systemd_user_dir`); `pi-agent tray [start]` and `pi-agent tray login on|off|status` (the XDG autostart entry
  `~/.config/autostart/pi-agent-tray.desktop`, `Exec=... --login`, for the tray only); `pi-agent desktop install` adds
  the launcher `pi-agent-tray.desktop` when the tray is in the install (and names the missing packages), `remove`
  removes the launcher and the autostart entry, `status` lists them; another install's entries are left alone
  (`X-Pi-Agent-Home=`). The desktop entries now say `Version=1.4`, which Ubuntu 22.04's `desktop-file-validate` knows
  (it refused 1.5; no key of 1.5 is used).
- **`install.sh`**: the wire stage installs `bin/pi-agent-tray` and the two icons on Linux only (`wire_linux_tray`; not on
  WSL2 or macOS); the service stage's `pi-agent desktop install` (desktop session or `PI_AGENT_DESKTOP=install`, as in
  0.2.26) adds the launcher and prints the one-line `sudo apt install …` of the tray's missing packages, which the end of
  the installer repeats. Start at login is never turned on by the installer. The service stage writes the units into
  `pa_set_systemd_user_dir` (the manager's `XDG_CONFIG_HOME/systemd/user`, else `~/.config/systemd/user`).
- **Tests**: `tests/test_ubuntu_tray.py` and `tests/ubuntu-tray.sh` (offline), `tests/ubuntu-tray-live.sh` /
  `tests/ubuntu-tray-live.py` and `.github/workflows/ubuntu-tray.yml` (ubuntu-24.04 and ubuntu-22.04: a real install,
  the tray's self-test, every item clicked through `com.canonical.dbusmenu` in xfce4-panel under Xvfb with its effect
  checked, screenshots in English and Chinese, two new chats with no warning), and the job "GNOME live on ubuntu-24.04"
  (`tests/ubuntu-tray-gnome-live.py`: GNOME Shell 46 in the Ubuntu session on Xvfb, a normal user, the stock packages
  without `gir1.2-ayatanaappindicator3-0.1`, Install Packages… through `pkexec` with a CI polkit rule, real mouse clicks
  through the menu GNOME draws, autostart across a log out and in). See [TESTING.md](TESTING.md#0228).

**Both**

- `.github/e2e-newchat/*.mjs` (two new chats with no dependency warning), copied unchanged from the draft acceptance
  pull request 41, is used by both apps' CI (and by the Ubuntu tray's).
- **Installer inputs**: 73 (70 of 0.2.27 and the three files of `linux/tray/`); the rows of `VERSION`, `install.sh` and
  `rootfs/bin/pi-agent` move. The Mac and Windows apps' sources, build scripts, workflows and tests are not installer
  inputs: `install.sh` installs neither of those apps.
- **Upgrade from 0.2.27**: `./install.sh` from the 0.2.28 checkout with the 0.2.28 Pi Web artifact keeps everything else
  and brings the new `pi-agent` (the macOS restart fix). On a Mac the pkg adds `/Applications/Pi Agent.app`; an install
  made with `./install.sh` has no app. On Windows, put `Pi Agent Tray.exe` in a folder you keep and start it. On an
  Ubuntu desktop the upgrade adds `bin/pi-agent-tray` and its launcher (in a desktop session; else `pi-agent desktop
  install`). **Way back**: on a Mac delete `/Applications/Pi Agent.app` (Pi Web and `Pi Agent.command` are not
  affected); on Windows quit the tray, turn off its Start at Login and delete the exe (Pi Agent inside WSL is not
  touched); on Ubuntu quit the tray and run `pi-agent tray login off` (reinstalling 0.2.27 leaves `bin/pi-agent-tray`
  and the launcher, which keep working with 0.2.27's `pi-agent` except Start Tray at Login, whose command 0.2.27 lacks:
  delete `~/.local/share/applications/pi-agent-tray.desktop` and `bin/pi-agent-tray` by hand); reinstalling 0.2.27
  brings back its `pi-agent`.

### Before tagging 0.2.28

- The repository owner's acceptance sentence for 0.2.28 must be in [the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md),
  with the classification `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review files frozen again, after the
  non-author review of the candidate head that carries both apps. Keep the existing review and CI requirements. The tag
  must have the same tree as the reviewed and tested pull request head.
- The tray ships unsigned (the repository owner's decision of 2026-12-27). `release.yml` does not build or attach
  `Pi Agent Tray.exe`: attach the exe of the `pi-agent-tray` artifact of `windows-tray.yml` on the tagged head, with
  the SHA-256 of that job's summary (both builds the same) in the release notes, and say in them how to get past
  SmartScreen (More info → Run anyway, [WSL2.md](WSL2.md)). Signing with the existing flow (eSigner,
  `WOOW TECH CO., LTD.`) is for a later release.
- The release workflow builds the three Pi Web artifacts again for 0.2.28 (receipts naming 0.2.28).
- A person clicks every menu item once on a real Mac (arm64; Intel if one is online) and takes screenshots for the
  acceptance page; signing the app with a Developer ID and notarizing a pkg that contains it happen on the signing Mac.
- A real Windows 10 or 11 PC is **not tested for 0.2.28** (the repository owner's decision of 2026-12-27); the release
  notes say so: the tray icon and menu clicked by a person, SmartScreen, Start at Login across a sign-in, a restart,
  sleep and resume, ARM64, and a Claude Code or Codex login through the OAuth callback on localhost.
- The Ubuntu tray: CI clicks every item through the panel's D-Bus interface in xfce4-panel on ubuntu-24.04 and 22.04;
  a person clicks it once on a real Ubuntu Desktop (GNOME Shell with Ubuntu's AppIndicator extension, X11 and Wayland)
  before the tag, or the release notes say that this was not done. The non-author review of the candidate covers part 3.

## 0.2.27

Changes from 0.2.26: the two bundled plugins are replaced so that Pi Web no longer shows, in every new conversation, the
warning "Host-provided extension packages must be declared in peerDependencies with a "*" range, not dependencies:
@earendil-works/pi-coding-agent". Pi SDK 1.11's resource loader (Pi Web 0.25.0) gives it for any extension package whose
`package.json` lists a package the host provides (`HOST_PROVIDED_EXTENSION_PACKAGES`) under `dependencies`; Agent Connect
`0.1.33-antigravity.0` listed the Pi SDK there. AI agents wrote it and AI agents checked it; no person has read it. Pi Web
0.25.0 (`167d493f`), the combined adapter `56e35da1...`, the AI 帳號 patch `d798b730...`, the desktop controls, the shared
runtime `0.1.7-antigravity.1`, Omnigent 0.23.0 and Node 22.23.4 are those of 0.2.26.

- **Agent Connect `0.1.34-antigravity.0`** (`bc8c5b5a5be8fbe34709f827afb26f3d6630e1fd37df018a6ee7ec05750f17c6`), packed
  from `a82d0eab36793855b80dbcc444548f67f76f7082` on pi-paseo-plugin `main` (the squash merge of #38, same tree as its
  merged head `b23dfce`) with `git archive` and `npm pack --ignore-scripts` under `umask 022`; packed twice, the same
  bytes. `@earendil-works/pi-coding-agent` moves from `dependencies` to `peerDependencies` (`"*"`) and
  `devDependencies`; when a plain import finds no SDK, the new `src/host-sdk.mjs` looks for the host's (`PI_PASEO_SDK_ROOT`,
  then the global npm root). In the kit the plugins' `node_modules` is a link to Pi Web's (stage `wire`), so the plain
  import finds Pi Web's SDK, as before. `host/adapter.patch` (`32bc3ffd...`) and the runtime lock (`650ff475...`, runtime
  revision `0.18.1-r1-650ff47586d4`) are unchanged, so the Paseo runtime is not installed again.
- **Omnigent plugin `0.3.51-antigravity.0`** (`91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195`), packed
  the same way from `d0a69190d89388526d18142b1af119bdf73528de` on pi-omnigent-plugin `main` (the squash merge of #49):
  only the pairing. Its combined adapter's metadata names Agent Connect `0.1.34-antigravity.0` (`a82d0ea`, `bc8c5b5a...`)
  and refuses `0.1.33-antigravity.0` (`compatiblePackageVersions` stays empty); `combined.adapter.patch` (`56e35da1...`,
  `PIN_OMNIGENT_UI_SHA256`) and `adapter.patch` are byte for byte those of 0.3.50-antigravity.0, and no plugin source
  file changed, so the four install-time plugin patches apply as before (their version lists add 0.3.51-antigravity.0).
- `lib/pins.sh`, `candidate-packages/manifest.json`, the controller's and driver's `PLUGIN_SHA`, the driver's plugin
  identity, the paired-archive test and `tests/plugin-patch-coverage.mjs` (0.3.50-antigravity.0 read from v0.2.26) follow.
- **Test**: `tests/artifact-manifest.test.mjs` fails when a vendored package lists one of the SDK's host-provided packages
  under `dependencies`, `optionalDependencies` or the bundled list, or is a Pi extension without a Pi SDK peer; against
  the archives of v0.2.26 it fails on Agent Connect `0.1.33-antigravity.0`. See [TESTING.md](TESTING.md#0227).
- **Installer inputs**: 70, as for 0.2.26; the rows of `VERSION`, `lib/pins.sh`, `candidate-packages/manifest.json`, the
  four `rootfs/bin/omnigent-plugin-*-patch.mjs` and the two replaced archives move.
- **Upgrade from 0.2.26**: `./install.sh` from the 0.2.27 checkout with the 0.2.27 Pi Web artifact (its receipt names
  0.2.27 and the new archives), then one restart of Pi Web from a terminal on that machine (`pi-agent restart`), which
  ends the conversations that are running. **Way back** to 0.2.26: reinstall from the v0.2.26 tag with its own artifact;
  Omnigent plugin 0.3.50-antigravity.0 and Agent Connect 0.1.33-antigravity.0 go back together (each combined adapter
  accepts only its own Agent Connect), and the warning comes back.

### Before tagging 0.2.27

- The repository owner's acceptance sentence for 0.2.27 must be in
  [the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md), with the classification
  `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review files frozen again. Until then the owned Ubuntu run and
  `release` refuse this source, and the authority test of the review page fails on purpose. Keep the existing review
  and CI requirements. The tag must have the same tree as the reviewed and tested pull request head.
- The two plugin commits are on their `main` already (squash merges, above); nothing is renamed before the tag.
- The release workflow builds the three Pi Web artifacts again for 0.2.27
  (`piweb-0.25.0-{linux-x64,macos-arm64,macos-x64}`, receipts naming 0.2.27) and runs `tests/pi-web-preview-live.mjs`
  on each; the Mac trees are signed again on the signing Mac before a pkg.
- Real hosts (after the release, one at a time): a new conversation in Pi Web shows no warning, and Agent Connect starts.

## 0.2.26

Changes from 0.2.25: the controls of upstream Pi Web's desktop app (Mac and Windows since upstream 0.23) for the kit's own
service, on macOS, Ubuntu/Linux and WSL2, and an applications-menu entry on Linux desktops: stage 2 (the shared control
layer) and stage 4 (Ubuntu desktop) of the plan. Not in this release: the Mac menu-bar app (signing on the signing Mac
later) and the Windows tray. The repository owner decided on 2026-12-26: access from other devices is built, off by
default, and allowed only on Pi Web 0.25 or later (0.2.25 and later have it); on WSL2 the first version is localhost only;
upstream's self-updater is not used and update checks point at this kit's releases. AI agents wrote it and AI agents
checked it; no person has read it. Pi Web 0.25.0 (`167d493f`), the combined adapter `56e35da1...`, the AI 帳號 patch
`d798b730...`, the Omnigent plugin `0.3.50-antigravity.0`, Agent Connect `0.1.33-antigravity.0`, the shared runtime
`0.1.7-antigravity.1`, Omnigent 0.23.0 and Node 22.23.4 are those of 0.2.25. See
[DESKTOP-CONTROLS.md](DESKTOP-CONTROLS.md).

- **`pi-agent port [N]`**: 1024-65535 and not one of the Fetch standard's bad ports (upstream's `port.swift` list).
  Saved in `$PI_AGENT_HOME/pi-web-port` (new `rootfs/bin/pi-agent-settings.sh`, the one reader of the settings, sourced
  by `pi-agent`, `pi-web-start.sh`, `pi-agent-session-home(-macos)` and `install.sh`) and written into this install's
  unit or plist. The service stage of `install.sh` keeps the saved port, else the existing unit's or plist's, else
  30141, and saves it: **a reinstall or an upgrade keeps the port** (before, the unit was written from
  `PI_WEB_PORT:-30141`, so an upgrade without `PI_WEB_PORT` put it back to 30141). `PI_WEB_PORT` replaces it only when
  it differs from this install's unit or plist and the installer is not inside Pi Agent: a Pi Web terminal inherits the
  old port after `pi-agent port N`, and an installer run there keeps the saved port with a WARN. A port that another program holds
  is refused, with a free one suggested; a bad `PI_WEB_PORT` stops `./install.sh` before the first stage.
- **Busy port at start**: `pi-web-start.sh` checks the port before the preview-mode rotation, waits up to 15 s, then
  logs "port N is already used by another program" (or "a Pi Web of this install already runs") and exits 75; the unit
  gets `RestartPreventExitStatus=75` (no restart every 3 s); launchd restarts every exit, so a Mac waits 60 s per try.
- **`pi-agent remote on|off|status|password`**: the password from a terminal (twice) or `--stdin`, at least 8
  characters, in `$PI_AGENT_HOME/remote-access-password` (0600; never in the unit, the plist, an env file or argv); the
  switch in `$PI_AGENT_HOME/remote-access`. `on` is refused, and `pi-web-start.sh` falls back to 127.0.0.1 with a WARN,
  on WSL2, on Pi Web older than 0.25.0, when `.next` or `.next/server` cannot be written (upstream's `canWrite`, both
  levels), or without a usable password. When it holds, the start exports `PI_WEB_HOSTNAME=0.0.0.0` and
  `PI_WEB_PASSWORD`; when it is off, the start always binds loopback (a non-loopback `PI_WEB_HOSTNAME` from the
  environment is replaced). AI 帳號 (a 0600 Unix socket), the Paseo daemon (`127.0.0.1`, written by the plugin) and the
  Omnigent host (`127.0.0.1` listeners in Omnigent 0.23.0) stay on localhost. `pi-agent-session-home(-macos)` send the
  password to curl on stdin when it is on.
- **`pi-agent update-check [--json]`**: GitHub's `releases/latest` of this repository against `$PI_AGENT_HOME/VERSION`
  (written by the wire stage from now on), and the steps to update; downloads and installs nothing. On a Mac it says that
  a signed `.pkg`, when there is one, comes separately from the maintainers (releases carry none). `remote status` only
  reads (no probe file in the tree).
- **`pi-agent open`**: after `xdg-open` (and `open` on macOS only; on Linux `open` is openvt), `wslview`,
  `explorer.exe`, `cmd.exe /c start`. `pi-agent log` is a name for `pi-agent logs`.
- **Linux desktop**: the service stage writes `~/.local/share/applications/pi-agent.desktop` (`Exec=` this install's
  `pi-agent open`, the new icon `rootfs/share/pi-agent/pi-agent.svg`, marked `X-Pi-Agent-Home=`) only in a desktop
  session (`PI_AGENT_DESKTOP=install|skip` overrides); `pi-agent desktop install|remove|status`; `pi-agent autostart
  on|off|status` = `systemctl --user enable|disable pi-web.service` plus the linger state; the first install enables
  the unit, a reinstall or an upgrade keeps it disabled when autostart was turned off. A `%` in the path is `%%` in
  `Exec=`. No XDG autostart entry, so no
  browser opens at login. The kit has no uninstaller: the removal steps in DESKTOP-CONTROLS.md start with `pi-agent
  desktop remove`.
- **Installer inputs**: 70 (was 68): `rootfs/bin/pi-agent-settings.sh` and `rootfs/share/pi-agent/pi-agent.svg` added.
- **Tests**: `tests/desktop-controls.sh` (new, in `deployment-ci`, with `desktop-file-validate` required there) and
  `tests/remote-access-live.mjs` (new, in the `ai-accounts` job against the Pi Web it builds). See
  [TESTING.md](TESTING.md#0226).
- **Upgrade from 0.2.25**: `./install.sh` from the 0.2.26 checkout with the 0.2.26 Pi Web artifact (its receipt names
  0.2.26), then one restart of Pi Web from a terminal on that machine (`pi-agent restart`), which ends the
  conversations that are running. A port chosen before 0.2.26 with `PI_WEB_PORT` is read from the existing unit or plist
  and kept. Remote access stays off until `pi-agent remote on`. **Way back** to 0.2.25: reinstall from the v0.2.25 tag
  with its own artifact; first run `pi-agent remote off --no-restart` (0.2.25 ignores the file and always binds
  127.0.0.1 unless `PI_WEB_HOSTNAME` says otherwise) and, when the port is not 30141, pass it again as `PI_WEB_PORT`
  (0.2.25's installer does not read `pi-web-port`); `pi-web-port`, `remote-access*` and the menu entry left behind are
  unused by 0.2.25 (`pi-agent desktop remove` before the way back removes the entry).

### Before tagging 0.2.26

- The repository owner's acceptance sentence for 0.2.26 must be in
  [the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md), with the classification
  `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review files frozen again. Until then the owned Ubuntu run and
  `release` refuse this source, and the authority test of the review page fails on purpose. Keep the existing review
  and CI requirements. The tag must have the same tree as the reviewed and tested pull request head.
- The release workflow builds the three Pi Web artifacts again for 0.2.26
  (`piweb-0.25.0-{linux-x64,macos-arm64,macos-x64}`, receipts naming 0.2.26) and runs `tests/pi-web-preview-live.mjs`
  on each; the Mac trees are signed again on the signing Mac before a pkg.
- Real hosts (after the release, one at a time): an Ubuntu 24.04 desktop for the menu entry and `remote on`/`off` from
  another device on the LAN; a Mac for `pi-agent port` with launchd (PlistBuddy) and `remote on`/`off`; WSL2 for
  `pi-agent open` through `wslview`/`explorer.exe` and the refusal of `remote on`.

## 0.2.25

Changes from 0.2.24: Pi Web moves from 0.10.0 (`6fcd7d44`) to 0.25.0
(`167d493f94a52682f70fe63bbc918cd8792886b7`, Next.js 16.5.1, Pi SDK 1.11.0) on
macOS, Ubuntu/Linux and WSL2 (WSL2 through the Linux artifact), with the two
plugins whose Pi Web adapters were made again for it and the AI 帳號 patch made
again on top of them. The repository owner chose this on 2026-12-26 (to 0.25.0
directly, not to 0.12.0 first; the plugins' patches in this line of work). AI
agents wrote it and AI agents checked it; no person has read it. The bundled
Antigravity Runtime `0.1.7-antigravity.1`, the official Runtime catalog,
Omnigent 0.23.0, Paseo 0.18.1 and Node 22.23.4 (Pi Web 0.25.0 needs >= 22.19.0)
are unchanged.

- **What users get from upstream** (0.11.0 to 0.25.0, 827 commits; see the
  upstream release notes): the redesigned sidebar (every project as a folding
  group, pin, archive, fork from the sidebar), side chat (`/side`), file tree
  management (rename, delete, new folder, move, undo) and editing text files in
  place, several terminal tabs per folder, Web cards, stopping a subagent,
  Korean, Russian and Arabic, and security fixes: pages may only be framed by
  Pi Web's own origin (`frame-ancestors 'self'`, #1827; `PI_WEB_FRAME_ANCESTORS`
  names more), `PI_WEB_PASSWORD` no longer reaches the agent's programs and
  terminals (#1676, #1686, #1693, #1732, #2175), concurrent failed logins are
  throttled (#1694), and Pi Web rotates its own preview-mode secrets before
  every start (`cf3ebfb`, `0f36ef55`). **Tool presets are remembered per
  project** since upstream 0.24.0 (#2206): users choose their tools once more
  in each project after the upgrade.
- **Omnigent plugin `0.3.49-antigravity.0` -> `0.3.50-antigravity.0`**
  (pi-omnigent-plugin #48, squash-merged into `main` as
  `3f4dfb36460f77c32f3a1f2231968a526f874f29`; archive
  `woowtech-pi-omnigent-plugin-0.3.50-antigravity.0.tgz`, sha256
  `1af7651640c725545c8a4e543176a3b7fe1470a13fe44cbbd8eba3e85a09b6e8`, built
  from that commit with `git archive` and `npm pack --ignore-scripts` under
  `umask 022`, npm 10.9.9; the same method gives `881b259a...` for
  0.3.49-antigravity.0 at `470f8f3` and `d8320317...` for the reviewed draft
  head `de9cee9`). The commit on `main` differs from `de9cee9` only in the
  `draftProvenance` of `integrations/pi-web/combined.adapter-meta.json` (Agent
  Connect's commit on `main`, status merged), a CHANGELOG line and its CI
  workflow; of the archive only those two packaged files differ. Its combined
  Pi Web adapter is made again on Pi Web 0.25.0
  (`PIN_OMNIGENT_UI_SHA256` `56e35da1da5404eb0202e449c43d6d892651d2a3e52f93d4c680c5c81db12078`,
  55 files; it keeps semver 7.8.6 for Pi Web and the SDK and the `npm audit`
  overrides, drops what upstream fixed, such as its own JSON gzip). Of the
  plugin source only `bin/install-ui.mjs` and `src/ui-retention.mjs` changed
  (the Pi Web version they name; the kit calls neither), so the four plugin
  patch scripts list 0.3.50-antigravity.0 with the same anchors.
- **Agent Connect `0.1.32-antigravity.0` -> `0.1.33-antigravity.0`**
  (pi-paseo-plugin #36, squash-merged into `main` as
  `77f08b6ee04058b509edf1e74715d8db6b44c0a9`, the same tree as the reviewed
  head `cad9dfe`; archive `woowtech-pi-paseo-0.1.33-antigravity.0.tgz`,
  sha256
  `d7d8009d42aebdc4d994ee8644be0440c44261101a30daa9e7297e08f9dc12da`, built
  the same way from that commit: the same bytes as from `cad9dfe`). Its
  `host/adapter.patch` (`32bc3ffd...`) is made again on Pi
  Web 0.25.0, and `/paseo/setup` opens Settings › Plugins once. Its runtime
  lock and revision `0.18.1-r1-650ff47586d4` are unchanged, so a running
  daemon is not asked to restart.
- **AI 帳號 patch** (`rootfs/pi-web/native-ai-accounts.patch`,
  `PIN_AI_ACCOUNTS_PATCH_SHA256`
  `d798b730a088b07b2edb112afa86ea05425b915052a10459f1f977ccc1b95dcd`, was
  `2c00d92b...`). Made again on the new combined adapter: the four new files are
  unchanged, the tab's icon moved to `components/SettingsSectionIcon.tsx`, the
  other hunks follow the new files. One change beyond the reviewed draft
  (`6f03f429...`): Pi Web 0.25.0's `proxy.ts` sets `frame-ancestors 'self'` on
  every page answer, which replaced the AI page server's own, stricter
  Content-Security-Policy; the patch leaves the framing headers off for a
  request that goes on to the `/ai-accounts` routes and keeps them on their
  refusals and redirects (docs/AI-ACCOUNTS.md).
- **Installer.**
  - CJK path patch: Pi SDK 1.11.0 keeps U+3000 and the other Unicode spaces
    as written and reads the written path first. `fix-unicode-space-paths.mjs`
    recognises that `path-utils.js`, leaves it alone and says `upstream already
    fixed`; the `piweb` stage logs that and **stops on any failure of the
    patcher** (up to 0.2.24 a failure was not noticed: `... && log` under
    `set -e`, and the patcher would have failed silently on SDK 1.11).
  - `rootfs/bin/pi-agent-env.sh` sets `PI_WEB_SKIP_VERSION_CHECK=1` (Pi Web's
    "new version" notice, which pointed at npm; an explicit value wins).
  - The `pi-web` wrapper of the `wire` stage refuses `pi-web update` (new in Pi
    Web 0.25.0; it would install an unpatched Pi Web from npm) with the kit's
    way to update, and passes every other command through.
  - Preview-mode secrets: Pi Web 0.25.0 rotates both files itself and fails
    closed. `pi-web-rotate-preview.mjs` stays as a second guard for this
    release and runs first; the two accept each other's files and both refuse
    a file they cannot use (docs/OPERATIONS-GOTCHAS.md section 23).
  - Build checks: Next 16.5 keeps the `.next/server/app/**` layout of 16.4
    (checked on the build of this release). Both the source build and the
    prebuilt route now also require `.next/server/app/api/omnigent/route.js`
    (the prebuilt route did not), `.next/server/preview-props.json` (Pi Web
    0.25.0 does not start without it) and `.next/prerender-manifest.json`.
  - Disk plan (`lib/common.sh`): the Pi Web tree is 779 MiB (713 before), the
    linux-x64 archive 200 MiB (about 300 before); a fresh install is counted
    at 5839 MiB with Antigravity, 5206 without, an update over 0.2.18 at
    4103 MiB, a re-run with a source build at 2229 MiB.
- **Tests and CI.** New `tests/pi-sdk-cjk-paths.mjs` (the SDK's own write,
    read and edit tools on U+3000 names, the read fallback, and the patcher's
    "upstream already fixed" on the SDK's file; run in deployment-ci on the Pi
    Web + combined tree and on both Mac runners); `tests/cli-wrappers.sh`
    section F (`PI_WEB_SKIP_VERSION_CHECK=1` reaches Pi Web, the wrapper from
    `install.sh` refuses `update` and passes the rest);
    `tests/pi-web-preview-live.mjs` section D (the two rotations one after the
    other on a real tree); `tests/ai-accounts-piweb-live.mjs` checks that a
    refusal on `/ai-accounts` carries the framing headers while the page keeps
    its own policy. The fixtures that named 0.10.0, `6fcd7d44` or the old
    plugin and Agent Connect follow; the CI steps say Pi Web 0.25.0.
- **Upgrade from 0.2.24.** Rerun `./install.sh` from the 0.2.25 checkout with
  the 0.2.25 Pi Web artifact (`piweb-0.25.0-<platform>.tar.gz`; the installer
  refuses the 0.2.24 artifact, whose receipt names another Pi Web and other
  packages). Logins, sessions, settings and the Antigravity Runtime are kept.
  Then **restart Pi Web once** (`pi-agent restart`, from a terminal on that
  machine): the restart ends the conversations running at that moment.
  Nothing of Agent Connect or the Omnigent host has to be restarted for the
  plugins themselves. Before it, keep a copy of `data/settings.json` and, if
  it exists, `data/models-store.json` (both in `$PI_AGENT_HOME`).
- **Way back.** Reinstall from the v0.2.24 tag with its own Pi Web artifact
  (`piweb-0.10.0-*`); then stop Pi Web (`pi-agent stop`) and Agent Connect
  (`pi-paseo stop`), put back the two copies one file at a time, start Pi Web
  again (`pi-agent start`; this takes the place of the restart), then start
  Agent Connect again (`pi-paseo start`, or Settings › Plugins › Agent
  Connect): `pi-paseo stop` turns it off until it is started. Pi Web
  0.25.0 and Pi SDK 1.11 have rewritten some keys of `data/settings.json`
  (`steeringMode`, `followUpMode`, `httpProxy`, `notices.*`, which replace
  `showCacheMissNotices`) and, on load, the saved image models of
  `data/models-store.json` (`openrouter-images` becomes
  `openrouter-chat-images`); whether Pi SDK 1.4 of 0.2.24 reads them without
  trouble was not tried. Only the two files go back to their state before the
  upgrade; do not put back a copy of the whole `data/` folder: it would also
  undo the sessions, logins and AI 帳號 saved since the upgrade. `data/pi-web-run/` and `data/pi-web-session-state.json` stay
  behind unused (0.10.0 does not read them).

### Before tagging 0.2.25

- pi-omnigent-plugin #48 and pi-paseo-plugin #36 must be merged into their
  `main`. Done: both repositories' `main` requires a linear history and a pull
  request, so both were squash-merged (pi-paseo-plugin `77f08b6`,
  pi-omnigent-plugin `3f4dfb3`). The commit on `main` replaced the draft head
  in `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT` (`lib/pins.sh`), in the
  `sourceCommit` of each row of `candidate-packages/manifest.json`, and, for
  Agent Connect, in the combined adapter's `draftProvenance` (pi-omnigent-plugin
  `3f4dfb3`, hence a new Omnigent plugin build); both archives were packed
  again from the commits on `main` (`git archive`, `npm pack
  --ignore-scripts`, `umask 022`): Agent Connect gives the same
  `d7d8009d...`, the Omnigent plugin `1af76516...` (was `d8320317...`), and
  the pin chain was recomputed.
- The repository owner's acceptance sentence for 0.2.25 must be in
  [the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md), with the classification
  `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review files frozen again.
  Until then the owned Ubuntu run and `release` refuse this source. Keep the
  existing review and CI requirements. The tag must have the same tree as the
  reviewed and tested pull request head.
- The release workflow builds the three Pi Web artifacts again
  (`piweb-0.25.0-{linux-x64,macos-arm64,macos-x64}`) and runs
  `tests/pi-web-preview-live.mjs` on each. The Mac trees carry more Mach-O
  files than 0.10.0 (`@next/safe-image-optimization-darwin-*`, sharp 0.35.6):
  sign them again on the signing Mac before a pkg.
- The throwaway-Ubuntu acceptance before the tag is the genuine owned Ubuntu
  CI run (`owned-ubuntu-acceptance` / `genuine-owned-ubuntu`,
  docs/OWNED-UBUNTU-GENUINE-CI.md) on the pull request head once the owner's
  acceptance is in place: it builds Pi Web and installs and tears down this
  source on a disposable GitHub-hosted Ubuntu 24.04 x64 runner. No real host
  is upgraded before the tag.
- After the release, not before the tag: the hosts of the upgrade list one at
  a time, and the Mac signed pkg, built, signed, notarized and checked on the
  signing Mac (elmomac) as for 0.2.21 (the signing keys stay on that Mac);
  WSL2 has no real-host evidence (`realWSL2Acceptance` stays false).

## 0.2.24

Changes from 0.2.23: one opt-in command for the speech models that earlier
Agent Connect releases downloaded, and a hint for it in `pi-agent doctor`.
AI agents wrote them and AI agents checked them; no person has read them.
The bundled Agent Connect `0.1.32-antigravity.0`, Omnigent plugin
`0.3.49-antigravity.0`, Antigravity Runtime, the official Runtime catalog,
Omnigent 0.23.0, Paseo 0.18.1, Pi Web 0.10.0 and the AI 帳號 patch are
unchanged, so the Pi Web artifact of 0.2.24 has the same adapter and patch
as that of 0.2.23 (the installer still checks the receipt's version).

- **`pi-agent prune-speech-models [--dry-run] [--yes]`** (also
  `pi-agent-doctor prune-speech-models`; mode `prune-speech-models` of
  `rootfs/bin/pi-agent-doctor.mjs`). Removes
  `$PI_AGENT_HOME/data/pi-paseo/daemon/models/local-speech` (631 MB in a
  test install of 0.2.22: what Agent Connect 0.1.31-antigravity.0 and earlier
  downloaded with Paseo's dictation on by default), only when the owner runs
  it, and nothing else. It refuses, removing nothing, unless voice dictation
  is off by what Paseo 0.18.1 reads (`PASEO_DICTATION_ENABLED` in the
  environment first, then `features.dictation.enabled` of
  `data/pi-paseo/daemon/config.json`; only Paseo's off words count, and no
  value or no `config.json` is on), when an explicit
  `PASEO_VOICE_MODE_ENABLED` or `features.voiceMode.enabled` turns voice mode
  on, when `config.json` cannot be read, when any of `pi-paseo`, `daemon`,
  `models`, `local-speech` is a link, not a folder, or not the user's, and
  when anything inside belongs to someone else or is on another file
  system. It shows the folder, its size and number of files first and
  removes only after the owner types `yes` (`--yes`: without asking;
  `--dry-run`: only shows); it looks again right before it removes; a link
  inside is removed as a link (Node's `rmSync`), never followed. Exit 0:
  removed, nothing there, or only shown; 1: refused or not confirmed; 2:
  wrong usage. No release removes the models by itself.
- **`pi-agent doctor`** gives a NOTE when that folder is there and
  dictation is off, with its size and the command (`speechModels` in
  `--json`). It reads `config.json` for that (only the two switches); its
  checks stay read-only and its exit status does not change.
- **Docs.** README (0.2.24 paragraph, Control, new section 語音聽寫 (voice
  dictation)), `docs/OPERATIONS-GOTCHAS.md` section 29.
- **Tests.** `tests/pi-agent-doctor.test.mjs`: seven new cases (the hint,
  no hint, size first and no removal without `yes`, removal of exactly that
  folder, every refusal, links on the way and inside, usage and the
  `pi-agent` entry); the usage line of `pi-agent` lists the command.
- **Upgrade from 0.2.23.** Rerun `./install.sh` from the 0.2.24 checkout with
  the 0.2.24 Pi Web artifact. Nothing of Agent Connect or Omnigent moves, so
  no stop and start of Agent Connect and no restart of the Omnigent host is
  needed for this release. From 0.2.22 or earlier, read 0.2.23 below as well.
- **Way back.** Reinstall from the v0.2.23 tag with its own Pi Web artifact.
  A folder that the command removed stays removed; turning dictation on
  downloads the model again.

### Before tagging 0.2.24

The repository owner's acceptance sentence for 0.2.24 must be in
[the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md), with the
classification `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review
files frozen again. Until then the owned Ubuntu run and `release` refuse
this source. Keep the existing review and CI requirements. The tag must
have the same tree as the reviewed and tested pull request head. The
component commits are those of 0.2.23 (all in the history of their
repositories' `main`).

## 0.2.23

Changes from 0.2.22: small items its acceptance left for later, and the
Agent Connect start fixes with a new bundled Agent Connect and Omnigent
plugin. AI agents wrote them and AI agents checked them; no person has read
them. The bundled Antigravity Runtime, the official Runtime catalog,
Omnigent 0.23.0, Paseo 0.18.1, Pi Web 0.10.0 and the AI 帳號 patch are
unchanged.

- **`./install.sh shared-prune [--dry-run]`.** Removes the Runtime copies
  that releases, rollbacks and recoveries keep
  (`.shared-runtime-retired-*`, about 112 MB each, `-recovered-*` and
  `-completed-*`), which the README of 0.2.22 told users to remove by hand.
  Only folders directly in `PI_AGENT_HOME` with exactly those names and the
  six characters an update gives them, owned by the user and not a link;
  never `shared-runtime`, `.shared-runtime-previous`, `.shared-runtime-update`
  or `.shared-helper-history`. It holds the update lock while it works and is
  refused while an update is unfinished. `--dry-run` lists and sizes and
  removes nothing. README, section "Upgrade, rollback, recovery".
- **`shared-recover` with nothing to recover exits with status 0** (1 up to
  0.2.22), with the same message, `no unfinished shared runtime update to
  recover`, and changes nothing.
- **A refused rollback leaves nothing.** A `shared-rollback` that passed its
  checks and then failed before anything public changed (the probe of the
  previous version, the space check, an installed helper that is not the
  reviewed one) kept a `.shared-runtime-recovered-*` folder at every attempt.
  It now removes what the attempt made, by name, and keeps the folder (and
  names it) only when it holds anything else.
- **npm cache of the default install.** The shared stage of a default
  (Antigravity) install ran `npm ci` with whatever cache npm chose, normally
  the user's `~/.npm`. It now uses `PI_AGENT_NPM_CACHE` (absolute) when set,
  else `$PI_AGENT_HOME/tmp/npm-cache`, as the official channel does, and
  ignores an `npm_config_cache` inherited from the caller (a prepared cache
  given that way before now has to be named with `PI_AGENT_NPM_CACHE`).
- **macOS: the stale Claude Code link of an older `pi-agent-adopt-logins`.**
  Up to 0.2.21 that script linked the install's `.claude/.credentials.json`
  to the user's `~/.claude/.credentials.json` on a Mac (when the user had that
  plaintext file). Since 0.2.22 that path is the plaintext fallback of the
  install's own login, so the link kept the install, and Settings › AI 帳號,
  on the user's login and refresh token; neither the upgrade nor a normal run
  removed it. A normal run now removes exactly that link (only one that
  points at the user's file), `--retire-stale-only` does only that, and
  `install.sh` runs it on a Mac in the `wire` stage. Such an install is signed
  out of Claude Code after the upgrade: sign in once on the page.
  `docs/MACOS.md`, `docs/AI-ACCOUNTS.md`.
- **Tests.** `tests/agy-session-helper.test.mjs` 'where they are shared
  already, agy does not wait for the refresh' asserted that agy's line was
  the last one logged, which the background refresh can break on a loaded
  host (it failed once in the 0.2.22 acceptance harness). It now asserts that
  agy came before the slow steps, and a stand-in agy that lingers
  (`AGY_LINGER_MS`) makes the old assertion fail every time. The owned build
  step checks the Pi Web artifact manifest through `check_artifact_manifest`:
  the shared key set and the controller's strict JSON parser, which refuses a
  duplicated key (the two LOW notes of the non-author review of the 0.2.22
  controller fix).
- **Agent Connect `0.1.31-antigravity.0` -> `0.1.32-antigravity.0`**
  (pi-paseo-plugin #35, squash-merged into `main` as
  `d622b8e07092ba18c2bc1adc1a464d532c06bf79`; archive
  `woowtech-pi-paseo-0.1.32-antigravity.0.tgz`, sha256
  `c694b2db02e2d41bbbef1d985ce2427f8173a4c73961011b78e3e5d75f43cefa`, built
  with `git archive` and `npm pack --ignore-scripts` under `umask 022`; no
  GitHub Release). It carries the start fixes of the stable Agent Connect
  0.1.29: a start after a stop no longer stays at "starting" when the state
  file still holds an old "off" mark from Agent Connect 0.1.4-0.1.23; an
  owner file, runtime lock or daemon-instance file that an older release
  left at 0660 (setgid folder, `umask 002`) is narrowed to 0600 when its
  folder is private and nobody else can read or write it, instead of
  refusing every start (`DAEMON_IDENTITY_UNSAFE`); a failed start writes a
  safe error code to the state and `status().errorCode`; and voice
  dictation is off by default: Paseo 0.18.1 turns it on and downloads about
  630 MB of speech models at the first start, so Agent Connect writes
  `features.dictation.enabled: false` when the owner has set no value (a
  value already set, true or false, is kept, and `PASEO_DICTATION_ENABLED`
  in the daemon's environment still wins). An installation that ran Agent
  Connect 0.1.31 or earlier has the models already, under
  `data/pi-paseo/daemon/models` of `PI_AGENT_HOME` (631 MB in a test
  install of 0.2.22); Agent Connect does not remove them, and with
  dictation off nothing reads them, so they can be removed by hand. Its
  `host/adapter.patch` is unchanged (`f8149bce...`).
  - **Paseo runtime.** The revision moves from `0.18.1-r1-0eab31a359a7` to
    `0.18.1-r1-650ff47586d4` (Paseo itself stays 0.18.1). A running daemon
    keeps serving and reports `RESTART_REQUIRED` once; stop and start Agent
    Connect (Settings › Agent Connect, or `pi-paseo stop` then `pi-paseo
    start`) and the same `PASEO_HOME` runs under the new revision, with its
    server identity, pairing, workspaces and settings.
- **Omnigent plugin `0.3.47-antigravity.0` -> `0.3.49-antigravity.0`**
  (0.3.48-antigravity.0 = pi-omnigent-plugin #45, squash-merged into `main`
  as `0df8d2d`, plus pi-omnigent-plugin #47, squash-merged into `main` as
  `470f8f30fbb8cf8267f2ed04c922038e564ad855`, the same tree as its reviewed
  head `446250b`; archive sha256 `881b259a311502d021e2e786906f189f72fbdba8742c1d9f2e6e3d09441fb2fd`,
  built the same way; no GitHub Release). Its plugin source is that of
  0.3.47-antigravity.0; only the Pi Web adapters, their metadata and its
  documents changed. The combined adapter (`PIN_OMNIGENT_UI_SHA256`
  `aa14ae6058c304e8d66e77e1852e571f40aa87801d1d9c307d6a28b1c88cc92e`) pairs
  Agent Connect 0.1.32-antigravity.0 and still accepts 0.1.31-antigravity.0
  (same adapter patch). **Settings › Agent Connect** checks a start every
  second (was every 5 seconds, still at most 120 seconds and without sending
  it again) until the status reports the service running with a healthy
  daemon; a healthy daemon alone no longer counts, so the "ready" notice and
  the 服務狀態 row change on the same status read, and a start that fails
  after the daemon first answered (for example `DAEMON_IDENTITY_UNSAFE`) is
  not announced as ready. A failed start shows a plain reason with its code
  (an unlisted code shows a general sentence with the code), and whenever the
  status is failed the 服務狀態 row shows the reason too, also when no start
  is being watched; an error older than the start in progress no longer ends
  it. It also moves the Pi Web
  adapters off the dependency versions that `npm audit` reports as high
  (`es-toolkit` 1.53.1, `hast-util-raw` 9.2.2, `hast-util-from-html` 2.1.0,
  `parse5` 8.1.1, `mammoth` 1.12.3). The four plugin patch scripts list
  0.3.48-antigravity.0 and 0.3.49-antigravity.0 in both of their lists;
  their anchors are unchanged.
- **Upgrade from 0.2.22.** Rerun `./install.sh` from the 0.2.23 checkout with
  the 0.2.23 Pi Web artifact (it carries the new combined adapter; the
  installer refuses the 0.2.22 artifact, whose receipt names the old one).
  Logins, sessions, settings and the Antigravity Runtime are kept; on a Mac
  the stale link above is removed. Then stop and start Agent Connect once
  (above), and restart Pi Web once so that it serves the new page.
- **Way back.** Stop Agent Connect first, then reinstall from the v0.2.22 tag
  with its own Pi Web artifact. Over a running daemon of the new revision
  0.1.31 answers `DAEMON_RELEASE_UNAVAILABLE` and cannot stop it (files are
  kept); install 0.2.23 again, run `pi-paseo stop`, then go back. It does not put a removed link back and does not
  read anything 0.2.23 wrote; the dictation setting that 0.1.32 wrote stays
  in Paseo's settings (`false` unless the owner changed it).

### Before tagging 0.2.23

The repository owner's acceptance sentence for 0.2.23 must be in
[the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md), with the
classification `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review
files frozen again. Until then the owned Ubuntu run and `release` refuse
this source. Keep the existing review and CI requirements. The tag must
have the same tree as the reviewed and tested pull request head.

The Agent Connect commit `d622b8e` is in the history of pi-paseo-plugin's
`main`. pi-omnigent-plugin #47 was squash-merged into `main` as `470f8f3`,
whose tree is that of the reviewed head `446250b` (`74ae2258...`), so the
archive bytes stay the same; `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT` in
`lib/pins.sh` and the plugin row's `sourceCommit` in
`candidate-packages/manifest.json` name `470f8f3`, and the pin chain was
recomputed. The shared runtime commit `1a1c177` and the official Runtime
commits `8009ba9` and `e51849d` are in the history of
pi-agent-shared-runtime's `main`. Before the tag, pack each again from the
commit on `main` (`git archive`, `npm pack --ignore-scripts`, `umask 022`)
and compare the sha256 with `candidate-packages/manifest.json` and
`lib/pins.sh`.

## 0.2.22

Changes from 0.2.21. AI agents wrote them and AI agents checked them; no
person has read them. Agent Connect, the Omnigent plugin, the bundled
Antigravity Runtime, Omnigent 0.23.0 and Paseo 0.18.1 are unchanged.

- **Official shared Runtime commands.** `./install.sh shared-release
  VERSION`, `shared-rollback` and `shared-recover` install, roll back and
  repair the official Runtime releases that `lib/shared-releases.json`
  lists (0.1.5 and 0.1.6, the same archives as PaaS and the HA add-on), in
  an installation with its own `PI_AGENT_HOME`. The archive's sha256 must
  match the catalog before anything is staged. With no cache it is
  downloaded from the GitHub release, and its dependencies are installed
  into `$PI_AGENT_HOME/tmp/npm-cache`, never `~/.npm`; `PI_OFFLINE=1`
  makes only that dependency install offline. A default `./install.sh` in
  an official home verifies the installed release read-only. A normal
  installation keeps `0.1.7-antigravity.1`, and `shared-release` refuses
  an Antigravity home. README, section "Official shared Runtime".
- **Helpers of earlier releases.** `wire` replaces the share-state and
  session helpers of v0.2.0 to v0.2.21, keeps each replaced copy under
  `.shared-helper-history`, and adds nothing on a rerun.
- **Recovery.** `shared-release` and `shared-rollback` write a journal
  before the first move. `shared-recover` undoes an update stopped at any
  point after the switch, including Ctrl-C while the new version is being
  checked, and finishes an interrupted `wire` on any installation. Eight
  stop points while stock v0.2.21 helpers are being replaced still need
  the README's manual way out.
- **Settings › AI 帳號.** The page of the HA add-on, Podman and k3s
  packages: several saved Claude Code and Codex logins for this
  installation, switched with one click. `rootfs/pi-web/native-ai-accounts.patch`
  (pinned as `PIN_AI_ACCOUNTS_PATCH_SHA256`) adds the tab and starts the
  page server inside the Pi Web process on an owner-only socket. The
  prebuilt Pi Web receipt records the patch; a tree without its compiled
  routes is refused. `store.mjs` writes a login that `pi-agent-adopt-logins`
  linked to the user's own file as a regular file of the install
  (`linkPolicy: 'contain'`). `docs/AI-ACCOUNTS.md`.
- **macOS: the install's Claude Code has a keychain item of its own.** The
  first candidate read and wrote the item `Claude Code-credentials`, which
  is the login of the Mac user's own Claude Code, so a switch or sign-out
  on the page changed or deleted that login (acceptance finding K1). The
  owner chose keychain support with isolation (round 2 of the 0.2.22
  acceptance, 2026-12-22). `pi-agent-env.sh` now exports
  `CLAUDE_SECURESTORAGE_CONFIG_DIR=<physical PI_AGENT_HOME>/home/.claude`
  on a Mac, so every Claude Code of the install uses
  `Claude Code-credentials-<sha256(that folder)[0:8]>` (Claude Code
  2.1.296); the page uses the same item and refuses the user's item
  outright; a session-home session keeps the user's own login. Verified on
  the macOS runners, arm64 and x64, with synthetic logins in a temporary
  keychain and the real Claude Code 2.1.296 (`tests/macos-claude-keychain.mjs`).
  **After the upgrade, a Mac install whose Claude Code used the user's login
  is signed out: sign in once on Settings › AI 帳號.** Nothing is copied
  from the user's login. `pi-agent-adopt-logins` adopts no Claude Code
  login on a Mac any more, and on Linux it no longer copies the user's
  account block over that of a login made on the page
  (`tests/adopt-logins.sh`); `docs/MACOS.md` describes the Mac as it is
  now.
- **Fewer leftovers.** A `shared-rollback` with no previous version, or
  with a previous (or live) version that fails verification, is refused
  before it takes the update folder, so it no longer leaves a
  `.shared-runtime-recovered-*` folder each time. The versions that
  releases, rollbacks and recoveries keep (a full copy, about 112 MB, each)
  are not removed automatically; README, section "Official shared
  Runtime", says how to remove them by hand.
- **Upgrade from 0.2.21.** Rerun `./install.sh` from the 0.2.22 checkout
  with the 0.2.22 Pi Web artifact. The installed Antigravity Runtime and
  user data stay; the stock helpers are replaced once and kept in
  `.shared-helper-history`; `data/ai-accounts` is created on first use.
  On a Mac, sign in to Claude Code once on the AI 帳號 page (above).
- **Way back.** Reinstall from the v0.2.21 tag with its own Pi Web
  artifact. It keeps `data/ai-accounts`, `lib/pi-ai-accounts`,
  `share/pi-ai-accounts` and `.shared-helper-history` and does not read
  them. v0.2.21 has no official channel: running it in an official-channel
  home made by 0.2.22 was not tested. Use `shared-rollback` there.

### Before tagging 0.2.22

The repository owner's acceptance sentence for 0.2.22 must be in
[the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md), with the
classification `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and the review
files frozen again. Until then the owned Ubuntu run and `release` refuse
this source. Keep the existing review and CI requirements. The tag must
have the same tree as the reviewed and tested pull request head.

## 0.2.21

Agent Connect `0.1.31-antigravity.0` and the Omnigent plugin
`0.3.47-antigravity.0` change the semver that the Pi package manager
actually loads. Keep these packages and their adapters together.

- With the development lock, Pi SDK 1.0.0 brings its own npm shrinkwrap.
  It restores semver 7.8.5 even when the outer lock says 7.8.6. Agent
  Connect now provides 7.8.6 directly. Its installation hook uses this
  copy to replace the SDK's private 7.8.5. The postinstall process imports
  the SDK before the hook runs. A new process started after installation
  loads the repaired copy. The hook keeps newer stable 7.x releases.
  Skipping lifecycle scripts skips this repair.
  Upstream still declares 7.8.5, so npm's dependency listing can flag
  the repaired tree. Check module resolution from the SDK itself. Both
  the package manager and version checker resolve the replacement under
  `dist/node_modules` when inheriting 7.8.5. This keeps the fix across a
  repeat install even if npm skips the hook. The fix covers external
  imports only. Code embedded in upstream CLI and RPC bundles is unchanged.
- The kit builds Pi Web 0.10.0 with a different dependency tree. Its
  combined adapter pins semver 7.8.6 for both Pi Web and Pi SDK 1.4.0
  at installation, including builds with lifecycle scripts disabled.
  Check this tree with `node tests/pi-web-semver.mjs PATH_TO_PI_WEB`.
  The live preview test checks the prebuilt tree as well.
- Existing installations retain their old files until upgraded. The kit
  keeps the previous release's shared runtime and Paseo runtime lock.
  It does not upgrade a separate installation of upstream Pi Web or
  rewrite the upstream SDK's dependency declaration.

### Before tagging 0.2.21

Build the two changed archives from the exact commits on their respective
main branches. Compare two independent packs of each, verify the paired
Agent Connect source, archive and adapter digests, and refresh the source
locks. Keep the existing review and CI requirements. The tag must have
the same tree as the reviewed and tested pull request head. See
[the review record](OWNED-DRAFT-AUTHORITY-REVIEW.md) for the scope of
review and the remaining limits.

## 0.2.20

Changes from 0.2.19. AI agents wrote them and AI agents checked them; no person has read them.

- **The model switch reads agy's list and its key hint only under the input box** (`rootfs/bin/omnigent-agy-model-switch-patch.py`,
  `list_rows`, `list_open`). Finding R6-1 of the review of 0.2.19: when nothing at all was drawn under the box, the text of
  0.2.19 looked for a row of the id elsewhere on the screen (for a list drawn above the box, which no real agy has shown), so
  a message in the transcript that starts with `>` and ends with the id, on a screen that also showed a key hint, was taken
  for the highlighted row of an open list, and Enter was pressed with no list open (503 `antigravity_native_model_unconfirmed`
  instead of `antigravity_native_picker_not_shown`; no other model could be picked that way). Found while fixing it: the key
  hint "enter Select" anywhere on the screen counted as an open list, which also sent the pair of keystrokes of an empty list
  for a list that was not there, pressed Escape in the clean-up and said that the typed text could not be removed when the
  box was empty. Both are now read only under the box; with nothing there, agy's list is not open, nothing is pressed but the
  clean-up of the box, and the answer is `antigravity_native_picker_not_shown`. A list above the box is not agy's list.
  `docs/OMNIGENT-PATCHES.md`, "Only what is under the box". The layout that the fault needs has only been drawn by the fake
  terminal (`blank_under_box`); every capture of a real agy shows its footer under the box. The scenarios of
  `tests/omnigent-agy-model-switch-patch.sh` that show it fail on the function of 0.2.19 and pass on this one. Added after the
  AI review of this release (253 scenarios now): agy's key hint in the transcript and not under the box neither holds back an
  answer for another model nor sends an Escape; a box that vanishes after the command was typed answers
  `antigravity_native_picker_not_shown` and sends neither Escape nor Enter; a quotation of the person between two rules in the
  history is not taken for the box; two blank rows between the box and the list still pick the row; and the suite's own
  `wrap()` no longer loops forever on a word longer than the width. The bytes
  that the patch gives for `bridge.py` move: `de2708667659bcfc971531374a3791fa8abf4c309a9258d167db5d559b3d6e4c` alone,
  `fc1dc43ea76170a41fd0c9ee86cda61ac57e42c03407f0fce879a5c26ad0cc35` with the onboarding patch, and
  `b8bdda5d254176badd49644c3e50fa5f5e2fc7c8923e37b86f93251b6fb98bc9` after all five patches in any order (0.2.19:
  `cff87c74...`, `a5b60825...`, `fcaa6885...`). The pinned bytes of the other files do not move.
- **A host that 0.2.19 patched gets the new function in place** (`EARLIER_BRIDGE_FUNCTIONS` in the same script, and the
  fixture `tests/fixtures/omnigent-0.23.0-agy-model-switch.kit-0.2.19.inject_model_command.py.txt`, the function as 0.2.19
  inserted it). The plugin does not install Omnigent again for a new kit, so such a host keeps that text in `bridge.py`;
  without the table the patch would refuse the file at every start ("already has a different inject_model_command") and the
  host would keep the function of 0.2.19. That exact text, by its SHA-256, is replaced in its place: one file is written, its
  bytes are those of a fresh patch, no `.orig` is written (the ones that 0.2.19 kept are the release's own files). Any other
  text is still refused. The patch is host-loaded, so this happens at a start of Pi Web after the host has stopped: the one
  restart of each host (`docs/OPERATIONS-GOTCHAS.md` section 28), which the installer does not do for a Pi Web that runs.
  Found by the AI review of this release: that restart is not always enough. The MCP bridge of a native terminal (Claude
  Code, for one) outlives it while its conversation is open and runs from this Omnigent, so the patch waits for a later start
  (the same process can keep the replacement of Omnigent pending, section 28). Pi Web's log says "NOT applied now" with the
  pids, and `pi-agent doctor` now says it too (the item on the doctor and the patches, below). The same review found that on
  Linux the connection service could start the host before Pi Web came to the patches; the unit is changed so that it cannot
  (the next item).
- **On Linux the patch step runs before anything can start the host** (`install.sh`, stage `service`;
  `rootfs/bin/pi-web-start.sh`; `tests/omnigent-fresh-install.sh`, `tests/omnigent-apply-patches.sh`,
  `tests/test_local_resume.py`). The connection service
  (`woow-native-connection.service`), which starts the host, is ordered after `pi-web.service`, and systemd counts a
  `Type=simple` service as started as soon as its `ExecStart=` is forked. In 0.2.19 the step ran inside `ExecStart=`, so the
  host could load Omnigent while the step was still to come or writing; the step reads the process list once, at the first
  patch that the host loads (found by the AI review of this release, in the unit files). `pi-web.service` now runs
  `pi-web-start.sh --omnigent-patches`, the step and nothing else, as `ExecStartPre=-…`, and `pi-web-start.sh
  --no-omnigent-patches`, the start without the step, as `ExecStart=`, with `TimeoutStartSec=180` (systemd times each
  command of a start on its own, and its default of 90 s is what the step gives all its patches, with no room left for the
  interpreter and the step around them). systemd does not count the unit as started before `ExecStartPre=` has ended, so the
  connection service waits for the step, which runs once per start. The "-" keeps a step that fails (an exit status, a
  signal) from stopping Pi Web, as the step inside the start never did either. It does not cover a step that runs past those
  180 s: systemd stops it, the start fails, and the unit is started again after `RestartSec=`; only an interpreter that hangs
  outside the step's own budget (on a file system that does not answer, say) can come to that, and in 0.2.19 such a hang held
  the start itself. Since the step is now part of the start, `systemctl --user start` and `restart` of `pi-web.service`, and
  so `pi-agent start` and `pi-agent restart`, return when it has ended: in about a second when every patch is in place, in at
  most about 90 s otherwise. Without an argument
  the start script runs the step itself, as before: launchd on a Mac (which runs only this script), `pi-agent start` where
  there is no systemd, and a unit that an older installer wrote. A unit written by this installer and a start script of an
  older kit do not go together (the older script ignores the argument and would run all of Pi Web as `ExecStartPre=`, which
  systemd stops after `TimeoutStartSec=` and starts again, without end): the installer puts both in place in one run, and
  `./install.sh service` on its own over the start script of an older kit refuses, before it writes anything, and names
  `./install.sh wire service`. `tests/test_local_resume.py` took the first `TimeoutStartSec=` of `install.sh` for that of the
  connection service (900 s, against the 780 s of its loop); it now reads that unit's own text. Checked with the real
  systemd user manager of an Ubuntu machine (systemd 255):
  two transient units, the second ordered after the first, the first running this start script from a root with a blank
  and a stand-in patch step that sleeps 4 s. With the new lines the second unit started 0.03 s after the step ended, and the
  step ran once; with the lines of 0.2.19 it started 3.02 s before the step ended. Not seen on a host with a real Omnigent.
  The installer writes the new unit and reloads systemd; a Pi Web that is running keeps its old start until the one restart
  of section 28.
- **`pi-agent doctor` no longer reports failures that are not real** (`rootfs/bin/pi-agent-doctor.mjs`,
  `tests/pi-agent-doctor.test.mjs`). Only folders named the way Omnigent names a conversation folder (32 hexadecimal digits)
  are judged, so Omnigent's own entries (`.locks`; in `codex-native` also `process-owners` and `process-registry.json`) are
  not; 0.2.19 judged `codex-native/process-owners` as a conversation. A folder without `owner.pid` is never taken for an open
  conversation, because Omnigent writes that file in the step that makes the folder: it is what is left of one that ended
  (agy can make part of its folder again after the runner removed it), and it gets a NOTE; 0.2.19 took one that had changed
  in the last 15 minutes for an open conversation and reported its missing `tool_relay.json` as a failure. `--recent N`,
  which set those 15 minutes, is accepted and ignored with a NOTE, so a command line written for 0.2.19 still runs.
  Found by the AI review of this release and fixed with it: such a folder is looked at only when no folder of that engine
  since the host started has an `owner.pid` (a newer one hid the last real conversation, and a NOTE now counts the newer ones
  that were passed over); an `owner.pid` that holds no pid, is empty or cannot be read is treated the same way, with a NOTE
  that says which (0.2.19 and the first candidate of 0.2.20 stopped with an uncaught error on one that could not be read);
  and the time of `owner.pid`, which Omnigent 0.23.0 writes again in place at every turn without changing the folder's own
  time, counts as activity, so a conversation resumed since the host started is judged instead of being passed over as
  older than the host.
- **`pi-agent doctor` says whether the Omnigent patches of the kit are in place** (found by the AI review of this release).
  It asks the patch step itself, `omnigent-apply-patches.py --check --strict` under the Omnigent tool's own interpreter (`-I -B`,
  a bare environment; `--check` writes nothing and never waits for a host), and reads only the lines of the form
  `[patch] ...`: a patch that would be written is not in place (a WARN that names it, what keeps it out and the restart of
  section 28), all in place is a PASS, a problem of the step is a WARN, and no step or no interpreter is a NOTE. A problem
  that names a patch ("omnigent-agy-rpc-port-patch.py: exit status 1") carries that patch's own last line, cut at 240
  characters: the step's line says that the patch failed, the patch's last line why (found by a second AI review of this
  release). The step itself now runs every patch as `python -I -B` (0.2.19: `-I`), so a patch writes no bytecode for what
  it imports, as the doctor's run of the step writes none (the same review). When all are
  in place it compares the newest time of a patched file (one with `NAME.orig` beside it) with the start of the host, and
  warns when the host started before. `--json` has them under `patches`. Checked against the real Omnigent 0.23.0 package in
  a scratch install: unpatched (all five named), patched by kit 0.2.19 (the model switch alone), patched (PASS); no
  `__pycache__` was written.
- **Internal details of the maintainers' own deployments are out of the public content** (findings M4-1, M4-2, R4K-5 and
  R4P-5 of the review of 0.2.19, which the repository owner left to this release on 2026-12-19). In this repository the
  identifiers of gateway models in tests and in `docs/TESTING.md` are generic now (`api-gateway/...`, `pool/...`,
  `team/claude-*`, `qwen3-4b-local`; the order in which `tests/litellm.sh` sorts them is the same), and a test narrative
  that named one of the maintainers' hosts says "a test host".
  The three components are built again with the same cleanup and the same code. Omnigent plugin `0.3.46-antigravity.0`
  (source commit `78a703396da4aef65052934337ba6ece3cb738ac`, sha256
  `a31b10f0cea355ee4dc8bf93d6529b01c5e448d11f1e162e59bb5367aad2671f`; 45 files against
  `bf82010e2c0832db9faad671822de5cc097ea2d5`, the source of 0.3.45, among them the 13 records of old test runs in
  `docs/evidence/`, deleted; in `src/` one comment of `src/issues.mjs`; in the Pi Web patches two test fixtures that named
  gateway models, so the digests of `adapter.patch` and `combined.adapter.patch` change, `PIN_OMNIGENT_UI_SHA256` is
  `89f588c5df87e570a9934815186be9cb78e748b679a6cbaec44f98d7cfa71c7a`, and the code of the patches is the same). Agent Connect
  `0.1.30-antigravity.0` (source commit `3f10ad1a5d347d77d01d4897bcfde4c196dbf7a4`, sha256
  `52e3c9199c811cb3abfe9d70abfba7f9816872918f676c2d91ee9966ec2effe1`; 40 files against
  `cd886928263d9065f2d31de3f5a4c3789eb1b0fa`, the source of 0.1.29, 18 of them deleted documents and records; in `src/` one
  comment of `src/provider-launchers.mjs`, and the version that `scripts/candidate.mjs` accepts; `host/adapter.patch`,
  `host/adapter-meta.json`, `runtime/` and the runtime revision `0.18.1-r1-0eab31a359a7` are those of 0.1.29). The shared
  runtime `0.1.7-antigravity.1` (source commit `1a1c1772c0b607856d6fb2d1576da01a3d2208ab`, sha256
  `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61`; 8 files against
  `d82f9eccd531d2ca532d7dbfb4d2381c8e06ef06`, the source of `0.1.7-antigravity.0`): its packaged documents no longer name
  the maintainers' machines, services or skills, the manual live probe calls
  `pi_shared_status` and what `PI_SHARED_LIVE_PROBE_CALLS` names instead of three tools of the maintainers' deployment, and
  the manual terminal probe is gone: it could not run, because it imports an export of `src/host.mjs` that an earlier
  commit removed. No code changes; a new version because 0.2.19 pins the package of `0.1.7-antigravity.0` by its digest; 42
  files in the package, each with the bytes of the source commit. The test fixtures of the plugin and the documents and
  probes of the shared runtime were found by the AI review of this release. The plugin's
  `integrations/pi-web/combined.adapter-meta.json` names Agent Connect 0.1.30 (version, source commit and archive digest),
  and its installer refuses 0.1.29-antigravity.0 like every other version. Each package is built with
  `npm pack --ignore-scripts --offline` from `git archive` of its commit under `umask 022`, twice, byte for byte the same;
  the same steps rebuild the three packages of 0.2.19 byte for byte. The published history of the four repositories and
  the earlier releases keep what was removed.
- **The older component packages are out of `candidate-packages/`**: plugin `0.3.34`, `0.3.43`, `0.3.44-antigravity.0` and
  `0.3.45-antigravity.0`, Agent Connect `0.1.28` and `0.1.29-antigravity.0`. The documents inside them carried the same
  details, and an install uses the pinned packages alone. The two tests that run the kit's plugin patches on older plugins
  read those plugins from the commit of 0.2.19 (`ac3c0345c992203a04c09c7ebc56b6d1d0b25a89`, tag `v0.2.19`) with `git show`
  and check each by its sha256 (`HISTORY` in `tests/plugin-patch-coverage.mjs`; `LEGACY_*` in
  `tests/native-maintenance-consumers.test.py`), so they need a clone with that history: the deployment job of CI checks
  out the whole history, and every other caller runs `tests/plugin-patch-coverage.mjs --pinned-only`. The four plugin
  patch scripts list `0.3.46-antigravity.0` in both of their lists; `tests/plugin-patch-coverage.mjs` runs each on it and on
  the four older plugins.
- **R6-2** (documents only): in the tables of the fifth real run of the model switch, in `docs/OMNIGENT-PATCHES.md` and
  `docs/TESTING.md`, the row of the way back to the starting model is one of the 22 woken first actions, shown on its own;
  the rows add up to 27 picks.
- **What the cleanup keeps on purpose, and what a second AI review found.** The hardware that tests ran on (a board or Mac
  model and its year, the CPU, the memory) stays in the records of the tests (`docs/TESTING.md`, `docs/MACOS.md`), in
  `docs/n100-deployment.md` and in comments that quote a measurement, because the measurements depend on it; it names a kind
  of machine, not whose. The notes of earlier releases and the review page of 0.2.19 keep their text. A second AI review of
  this release found more wording about the maintainers' own accounts in test scripts and comments
  (`rootfs/bin/pi-agent-litellm`, `tests/litellm.sh`, and `rootfs/bin/omnigent-agy-model-switch-patch.py` in its own
  documentation, not in the code it inserts), "the real MacBook" (`tests/session-home-macos.sh`) and, in a plan of Agent
  Connect that is not in its package, where the source of another repository is kept
  (`docs/plans/2026-11-21-agent-connect.md`, a commit on top of the package's source commit,
  which builds the same package); all are worded generally now. It also found that the manual live probe of the shared
  runtime (`tests/live-probe.mjs`, not run by `npm test`) reads `PI_SHARED_LIVE_PROBE_CALLS` only after it has started the
  bridge: a value that is not valid JSON still overwrites `live-probe.json` with what the probe has, and the JSON error is
  not worded. Left for the next version of the shared runtime: it is in the package, and changing it would mean another
  package for a probe that only a person runs.
- **What this release does not change.** The other minor findings of the review of 0.2.19 that were left for later stay
  open: N5-1 (a pick right after an agent's MCP servers changed is answered with the release's own 204, counted as applied
  and not typed; read in the code), N5-2, N5-3, R4K-1, R4K-3, R4K-4, M4-3, R4K-7, R4P-1 to R4P-4, the open items of round 4
  that are not about the vendored packages, RT6-M1 and F3, and the name in `row_not_selected`. The page of 0.2.19 words them;
  the review page of 0.2.20 has to carry them under "Known limits". The limits that 0.2.19 lists stand as they are. A third
  AI review of this release found two more, from before it, in `pa_unit_exec` (`lib/common.sh`), which writes the program of a
  unit's command: for an install location with a blank it doubles a `$` in the program's own word too, which systemd 255 does
  not undo there, so a location with both a blank and a `$` gives units whose commands name no file (the new `ExecStartPre=`
  line too, whose "-" hides it); and a location without a blank is written as it is, so a `%` in it is read as a specifier.
  A location with a blank is refused for the stage `omnigent` already. Left for a later version, and for the "Known limits"
  of the review page of 0.2.20.
- **The upgrade from 0.2.19.** Install over it as usual. The Omnigent that the plugin manages is already 0.23.0, so the
  plugin replaces nothing and no extra disk is needed for a copy of Omnigent. The model switch of 0.2.20 reaches a host at
  a restart at which nothing runs from its Omnigent (above: close the conversations of native terminals first), and
  `pi-agent doctor` says whether it did; the doctor itself works at once. Upgrading from 0.2.18: everything of the 0.2.19 section below
  applies as well.
- **The pin chain** (`tests/owned-native-acceptance.lock.json`, the controller and driver constants) is recomputed with the
  repository's own tools, in a commit of its own.
- **Before the tag: the three component commits have to be on their repositories' `main`.** The procedure of 0.2.19 ("Before
  the tag", below) holds for each of them, in this order. The shared runtime and Agent Connect first: `candidate-packages/manifest.json`
  names their commits, and the plugin's metadata names the commit of Agent Connect. When a pull request cannot be merged with
  a merge commit that keeps `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` (shared runtime) or
  `3f10ad1a5d347d77d01d4897bcfde4c196dbf7a4` (Agent Connect), the manifest has to name the commit that `main` gets (a package
  built from the same tree is the same, byte for byte), and for Agent Connect so has the plugin's metadata, which changes the
  plugin's tree and package. Then the plugin, whose repository allows only a linear history: merge its pull request, build
  the package again from the commit that `main` gets (`npm pack --ignore-scripts --offline` of that tree; when the tree is
  the same, so is every byte: compare the sha256 with the one above), and put that commit into `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT`,
  the row of `candidate-packages/manifest.json` and the pin chain. Those files are outside the five that may differ between
  the last reviewed commit and the tagged one, so that change is reviewed like any other.
- **The review page, written last.** The rules of the 0.2.19 section below ("The review page, written last") hold for 0.2.20.
  Of the page of 0.2.19, these statements are not true for 0.2.20: its title, its acceptance sentence, its review record and
  its last reviewed commit; R6-1 and R6-2 under "Known limits" (fixed above); the deferral of the old internal details (the
  tree no longer carries them; the history does); "0.3.45-antigravity.0 has been vendored for four builds" (0.2.20 bundles
  0.3.46-antigravity.0); the table of the bundled components (the commits above); and "What changed since 0.2.18", which
  becomes "since 0.2.19", from this section.
- **Not covered.** No Mac, no Windows or WSL2 machine and no host that `install.sh` installed or restarted was tried with
  these changes. The new text of the model switch was run against the fake terminal and the files of the 0.23.0 wheel, not
  against a real agy. What was run, and what was not: `docs/TESTING.md`, "0.2.20".

## 0.2.19

Changes from 0.2.18:

- **Omnigent 0.16.0 -> 0.23.0**, the release that the kit's Antigravity model switching is written for
  (`PIN_OMNIGENT_VERSION` in `lib/pins.sh`). A server that moves to another release is followed by the hosts in one
  change: one pin, one hash lock and the plugin's own pin move together, and `tests/omnigent-pin-consistency.sh` (in
  CI) names the pair that is wrong. The bundled Omnigent plugin must be a build made for 0.23.0, and it is:
  `0.3.45-antigravity.0` (`PIN_OMNIGENT_PLUGIN_*` in `lib/pins.sh`, `candidate-packages/`, and its manifest, which
  names the package's sha256 and the source commit, `bf82010e2c0832db9faad671822de5cc097ea2d5` of the plugin's repository,
  which has to be in the history of that repository's `main` before the kit is tagged, see "Before the tag" below; no
  person has read it). It pins Omnigent 0.23.0. It replaces the Omnigent it manages when that is another release, nothing runs from it and
  the room is there (the old copy, a new copy, the copy that an earlier replacement still keeps and 1 GiB free): it
  first downloads the new release against the lock, with its hashes, into a scratch folder of its own state directory,
  sets the old copy aside, installs the new one from that download without the network (`uv tool install --force` in
  copy mode), and accepts the new one only when its maintenance guard passes, its launcher reports the pinned version
  and its own interpreter can import what a host needs (13 modules, `src/smoke.mjs`). **The old copy is not deleted
  then.** It is renamed to `uv/tools/omnigent.previous` and kept as the way back until a host that the plugin started
  has connected from the new copy (at the connect and at the resume from the receipts), for 7 days at most (checked at
  every start), or until the next replacement is accepted; meanwhile it costs one more environment on the disk, about
  565 MiB. `pi-omnigent repair --rollback` puts it back (it takes no other argument; see the way back, below; it writes
  its request, the hold of the newer release, before the first copy moves, so that a rollback that is cut short is
  never undone by the next start), and a host that does not come up from the new copy says so in its error. A copy
  that an explicit `--update` replaced by the same release is deleted instead, and the older copy that is the way back
  stays as it was, with its record and its 7 days. An old copy that could not be kept (the new one is accepted all
  the same) is reported, with a warning and a failed `keep` step, and until the next start or `pi-omnigent repair`
  has finished it, `--rollback` and an explicit `--update` answer that an earlier replacement is not finished. Every failure of a replacement puts the old copy
  back, and a replacement that was killed half way is finished or undone at the next start, also while the killed
  command is still a defunct process that its parent has not collected (the plugin's operation lock, the UI installer's
  lock and the host receipt count such an owner as gone; an earlier build (source commit `0aac1050...`) answered
  `OPERATION_BUSY` for as long as the parent left it there, 4.7 s in a rehearsal). Otherwise the old one keeps serving
  and the plugin reports `OMNIGENT_UPGRADE_PENDING` with the reason, which is a notice. After a failed automatic
  attempt the plugin waits before it tries again by itself: 10 minutes after a failed download, 6 hours after a new
  copy that failed its checks or a replacement that was put back, counted from the failure and not moved by later
  starts; an attempt that was only interrupted is no failure, and `pi-omnigent repair --update` always tries.
  `pi-omnigent repair --update` checks the disk first; then, before it stops anything, it looks once for what the stop
  would not end (a person's own `omnigent` command, another host, the MCP bridge of a native terminal in its own tmux
  scope, a leftover) and refuses, naming it, when something would keep the old copy in use, and it refuses when it is
  typed inside a conversation that runs on the plugin's own host (the stop would end the command half way; a command
  typed into the tmux pane of a native terminal is not recognised); only then does it stop the plugin's own host
  (SIGTERM, up to 60 s), and it starts it again when it cannot replace Omnigent. Its
  maintenance guard accepts 0.23.0 and, as already guarded, 0.16.0, and it gives the host a real `OMNIGENT_DATA_DIR`
  (`DATA_DIR_UNSAFE` when it cannot). `tests/omnigent-pin-consistency.sh` passes all its checks again. A plugin
  pinned to another release cannot be installed against this lock: uv answers "no solution", on every platform.
  - **The lock.** `vendor/omnigent-requirements.lock` is recomputed for 0.23.0. It still has 94 packages (96 pins:
    cryptography and argon2-cffi-bindings are pinned twice, for Intel Macs and for the rest). Four pins change:
    `omnigent`, `omnigent-client` and `omnigent-ui-sdk` to 0.23.0, and `certifi` to 2026.11.20, which uv then
    chooses for 0.23.0; the new hashes were compared with the ones PyPI lists. Everything else is as it was.
  - **Dependencies on every platform.** The plugin's own `uv tool install omnigent` is passed `--constraints` of that
    lock on Linux and on Apple silicon as well, as it has been on an Intel Mac since 0.2.5, so that no host installs
    dependency releases that nobody has run together with this Omnigent. `pi-agent-env.sh` sets
    `PI_OMNIGENT_UV_CONSTRAINTS` whenever the omnigent stage has kept its lock; an empty value turns it off. The
    plugin has no such option, so the model-options hook patch makes the same one-line edit that the darwin patch
    makes (byte for byte; whichever runs first writes it). **Which installs check hashes:** the omnigent stage's
    own environment (`uv pip sync --require-hashes`) and the plugin's download before it replaces an Omnigent that it
    already manages (`uv pip install --require-hashes`, then an offline install from that download) do; the plugin's
    first installation on a machine without an Omnigent pins the versions and checks no hash, because `uv tool
    install` cannot. **The size of the change** for a host that had resolved freshly until 0.2.18 (Linux, Apple
    silicon): measured read only against a live 0.16.0 install of 94 packages, 64 stay, 26 go back to older releases
    and 4 move up (`docs/OPERATIONS-GOTCHAS.md` section 28, "Dependencies", lists them).
  - **Upgrade note: one restart per host.** A running host keeps the Omnigent it started with. Restart each one once,
    one host at a time, because the restart ends the conversations that are running on it: on Linux `pi-agent restart`
    in a terminal on that machine; on a Mac stop the host by hand first, once (a host that the plugin of 0.2.18 started
    left a receipt without a start time, because a Mac has no `/proc`, and the new plugin signals only a process that it
    can prove is its own host, so `pi-omnigent repair --update` alone answers `OMNIGENT_UPGRADE_PENDING` with the reason
    `quit-by-hand`, which says to quit the `omnigent host` process by hand once and to run the same command again, and
    changes nothing: `docs/OPERATIONS-GOTCHAS.md` section 28, "The one restart", "Mac"; not run on a Mac) and then run
    `pi-omnigent repair --update`; then `pi-agent doctor`.
    Pi Web's own restart after the upgrade is as in 0.2.18.
- **`pi-agent doctor`.** A read-only check that the Omnigent host of this install builds its conversation folders in
  a real directory (`OMNIGENT_DATA_DIR`), that it started after the Omnigent that is installed now, and that the
  newest open Codex, Pi and Antigravity conversation has its `tool_relay.json` (the credential that gives the
  engine Omnigent's own tools) and, for Codex, an `mcp_startup.json` that shows the `omnigent` MCP server ready. It
  never opens `tool_relay.json` and never prints an environment or a command line
  (`rootfs/bin/pi-agent-doctor`, `pi-agent-doctor.mjs`; the wire stage installs both). It is the check for the
  limit of 0.2.18 that Codex, Pi and Antigravity conversations did not get Omnigent's own tools with session-home.
- **The installer asks for the disk space before it changes anything.** A new installation needs about 6 GB (5.6 GiB
  with Antigravity, 5.0 GiB without), an update over 0.2.18 about 3.9 GiB (4033 MiB; 3.8 GiB with a prebuilt Pi Web);
  it refuses with the numbers when they are not there (`PI_AGENT_MIN_FREE_MB`; `docs/OPERATIONS-GOTCHAS.md` section
  28). The update figure includes what the plugin needs after the installation: it replaces its Omnigent only when
  the old copy, a new copy and 1 GiB are free at that moment (565 + 600 + 1024 = 2189 MiB, plus the copy that an earlier
  replacement still keeps, which the plan measures when there is one), so the plan has that as a row of its own
  (`PA_PLUGIN_*` and `pa_plugin_kept_mib` in `lib/common.sh`; they model the plugin's gate of `0.3.45-antigravity.0` and
  `tests/omnigent-pin-consistency.sh` compares them with its source). After a replacement the old copy is kept (about 565
  MiB for the time described above), so what stays on the disk is both environments. Before, 2059 to 2321 MiB passed, the installation said "done"
  and Omnigent stayed on 0.16.0; a first correction that counted only the 1 GiB (2868 MiB) still let up to 3776 MiB
  through, which the plugin would have deferred as well.
  A full disk also used to show up half way through, and the plugin's message blamed the network. The plugin's failure
  message now says that the disk may be full when less than 2 GiB is free where it installs. The README states the
  requirement.
- **The omnigent stage installs from the plugin's wheel cache and the installation reports a deferred replacement.**
  The stage's own `tmp/uv-cache` (446 MiB, the same wheels again) is gone: it installs from
  `data/omnigent-plugin/uv-cache` with `UV_LINK_MODE=copy` (`clone` on a Mac), and removes the old folder after a stage
  that worked. `install.sh` ends by saying so when the plugin reports `OMNIGENT_UPGRADE_PENDING`
  (`tests/omnigent-upgrade-report.sh`). The resume service reads a boot's failure reason from every place the plugin
  puts it and retries a busy or unfinished installation (`tests/test_local_resume.py`).
- **The way back is written down, and was rehearsed in part.** `docs/OPERATIONS-GOTCHAS.md` section 28, "The way back
  to 0.2.18", has a route for Linux that uses the copy the plugin keeps and `pi-omnigent repair --rollback` (which
  exists only until a host has connected from the new copy), a route for Linux that needs neither, and what a Mac needs
  on top (the host stopped by hand). Run
  with the real plugins and uv: 0.3.44 refuses the 0.23.0 environment, `pi-omnigent install-dependencies --update` puts
  0.16.0 back, and moving only the tool folder away fails because its two links stay. The kept copy and
  `--rollback` were run later, with the plugin of source commit d23a1eb (`docs/TESTING.md`, "Integration of review round 3 of
  0.2.19"; since review round 4 `tests/upgrade-rehearsal.sh` has the kept copy in A and B and the network cut, the two kills, the
  vanishing index and the zombie lock owner as the scenarios G1 to G4 and K, which a person selects with `UPGRADE_SCENARIOS`
  and which CI does not run; the way back and the copy that cannot be kept are the scenarios R1 to R3 there: R1 kills `--rollback`
  before each of its 34 changes to the plugin's state and lets the next start follow, R2 makes the old copy impossible to keep after the
  new one was accepted, R3 runs an explicit `--update` on an install that is on 0.23.0 already; the connect of a host (N) was run by
  hand and is only described in its header). Not run: the
  0.2.18 installer over 0.2.19, a Mac, a server of yours, and whether a 0.16.0 host continues a conversation that a
  0.23.0 host wrote.
- **What removes the folders of Codex, Pi and Antigravity conversations is stated correctly.** Besides Omnigent's idle
  sweep, which the plugin stops, a 0.23.0 server makes the host delete the folder and the attachment caches when a
  conversation is archived, closed, or deleted (section 28, "Folders of conversations"). The same section says how
  those folders grow on a host that runs tight. The plugin's own text that says the protection is "maintenance-only" is
  correct and was not changed here.
- **Tests no longer name a release themselves** where they only need "the pinned one": the fixtures that built a guard
  receipt, the maintenance installer driver and adapter fixture, the consumer and fresh-install suites read the
  release from `lib/pins.sh` or from the plugin they unpack, and `tests/test_owned_native_acceptance.py` reads the
  VERSION file. Kept on purpose with 0.16.0 in them: `tests/test_unshare_omnigent.py` (data for the layout that
  plugin 0.3.34 left, which never reads the version), the agy fixtures for 0.16.0 (they are the other release the
  patch was read against), and the macOS job's `tests/macos-installer.mjs`, which already compares with the pin.
- **The pin chain** (`tests/owned-native-acceptance.lock.json`, the controller and driver constants, the component
  source, handoff and source archive) is recomputed with the repository's own tools, in a commit of its own.
- **Who wrote and reviewed this, and when the release counts as accepted.** AI agents wrote the changes of this release,
  and AI agents checked them. No person has read them. A release counts as accepted by the repository owner when the
  review page of the tagged commit (`docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`) says so in one sentence that names this
  release and no other, and `/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release COMMIT` passes
  for that commit; the gate cannot read what the owner decided, and it does not compare the date of the sentence with
  the review rows. The gate holds, on purpose, for a commit whose review page is about another release
  (`tests/test_owned_ci_authority.py` has one test that fails for that reason by design, for as long as the page in the
  tree is about another release than `VERSION` names). The review page and the four
  files that freeze it (the component source, its archive, the handoff and the CI lock: `REVIEW_FILES` in the
  controller) are written last, in the commit that is tagged, and are the only files that may differ between the last
  reviewed commit and that commit; any other difference is `CHANGED_AFTER_REVIEW`. **README.md and this page are bound
  by no hash**: that rule is all that guards them, so a statement in either that depends on the day it was written has
  to be true at the last reviewed commit, and one that is not has to be written as a procedure, as this one is.
- **Before the tag: the commit that the plugin's package was built from has to be on the plugin's `main`.** The Omnigent
  plugin that this kit bundles was built from one commit of the plugin's repository: the `sourceCommit` of its row in
  `candidate-packages/manifest.json`, which `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT` in `lib/pins.sh` repeats
  (`bf82010e2c0832db9faad671822de5cc097ea2d5` when this was written). Until that commit is in the history of the
  repository's `main`, nobody can read the package's source from the branch that people read, and the review page may not
  call the component merged. This documentation names no branch of the plugin's repository, only the commit. In this order,
  before the kit is tagged:
  1. Merge the plugin's pull request with a **merge commit**, never with a squash and never with a rebase: both write
     new commits with new ids, and the commit that the manifest names is then on no path of `main`. (A repository that
     allows only a linear history needs `main` moved to that very commit, a fast-forward; when its rules allow neither,
     the package has to be built again from the commit that the merge makes, and vendored again.)
  2. In a clone of the plugin's repository, `git fetch origin`, and then
     `git merge-base --is-ancestor <the sourceCommit of the manifest> origin/main` has to exit 0 (it prints nothing).
     Exit 1: the commit is not in the history of `main`; do not tag.
  3. A plugin commit other than the one the manifest names (a new build) means that the package, its row of the manifest, the
     three plugin pins of `lib/pins.sh`, every place that names the build (find them with `grep -rn` for its version) and the
     pin chain are made again together: nothing in this repository follows the plugin's repository by itself.
- **The review page, written last: what it has to hold for a release, and what of the page of 0.2.18 is not true for
  0.2.19.** `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` in the tree is still the page of 0.2.18, and the gate holds for it on
  purpose (`REVIEW_PAGE_NOT_FOR_THIS_VERSION`; `test_the_review_page_is_about_the_release_that_version_names` in
  `tests/test_owned_ci_authority.py` is the one test that fails for that reason, by design, until the page is written). For a
  release R, from `review_page_problems` and `release` in `scripts/owned-ubuntu-acceptance-ci.py` and from
  `tests/test_owned_ci_authority.py`, the page has:
  1. A first line that is not blank, starts with `# ` and names R as a whole word: `0.2.19` is named by `0.2.19:` and by
     `v0.2.19`, and not by `0.2.190`, `0.2.19.1`, `0.2.19-rc.1` or `10.2.19`.
  2. The sentence `**No person has reviewed the source changes in this release.**`, word for word.
  3. A section `## Review record` (from that heading to the next `## `) that does not say `Not complete`, while the lock, the
     freeze and the handoff record `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`. One row for each AI review round: the commit
     that was reviewed, how many reviewers and verifiers, what they looked at, and what they found and what became of it.
  4. In the page, and in that record, exactly one line that is only ``Last reviewed commit: `<40 lowercase hexadecimal
     characters>` ``. That commit L has to hold every byte of the tree outside five files (this page,
     `scripts/owned-ubuntu-acceptance-ci.lock.json`, `tests/owned-acceptance-component-source.json`,
     `tests/owned-acceptance-component-handoff.json` and `tests/owned-acceptance-component-source.tar.gz`), and has to be in
     the history of the commit T that is tagged (`REVIEWED_COMMIT_NOT_IN_HISTORY` after a squash or a rebase of the pull
     request); T may differ from L only in those five files (`CHANGED_AFTER_REVIEW`).
  5. In the record, exactly one line that starts `Accepted by the repository owner on 20YY-MM-DD`. The paragraph that it
     begins (up to the next blank line) has to name R and no other release. Any text with three numbers joined by dots counts
     as a release: `0.2.18`, Omnigent `0.23.0`, agy `1.5.25` or a date written `2026.12.18` (a date with hyphens does not), and
     the gate names the one it found. "Since 0.2.18" and the versions of the components go in another paragraph. The gate
     cannot read what the owner decided and does not compare the date with the review rows; a person reads the sentence.
  6. The sections "For a person who reviews it later" and "Freezing again", written for this release.
  The order at the tag: the last edit of the page, then the freeze (the component source, its archive and the handoff), then
  the CI lock, all in T; then `/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release T` has to pass in a
  complete clone made under `umask 022`; then a manual run of `release.yml` with the content of `VERSION` as its `version`.
  Of the page of 0.2.18, these statements are not true for 0.2.19. It is written again, not edited where it stands:
  - Its title, its acceptance sentence with the date, its review record (nine rounds) and its last reviewed commit are those of
    0.2.18.
  - "CI and real hosts exercised them" and "agy is exercised on real hosts" (the conditions): no host was restarted onto
    Omnigent 0.23.0, no Mac was used, the plugin's repository has no CI run for the bundled commit, and the real agy was run
    twice, in a scratch environment, on the text of the model switch before the later changes (12 of 13 cases the first
    time, the case that failed being a pick right after the conversation was woken, 3 times out of 3; the second time the picks,
    the refusals and a pick racing a message passed and the same wake case failed 5 times out of 5); the text that answers
    that failure, a pair of keystrokes that makes agy read its empty list again, was not run on a real agy.
  - "The controller binds 91 files" and "the 51 installer inputs, the 36 component rows, the installed Linux Omnigent overlay
    inventory (45 members)" are counts to be made again at the tagged commit: the controller binds the installer rows, the
    freeze rows and four more (84 = 45 + 35 + 4 for 0.2.18, 91 = 51 + 36 + 4 when this was written), and the overlay inventory
    of the lock has 46 members (43 files of the archive and 3 `.orig`), not 45.
  - "gated to Omnigent 0.16.0 and 0.24.0": `omnigent-agy-onboarding-patch.py` lists 0.16.0, 0.23.0 and 0.24.0.
  - "The owner had the three component pull requests merged into their repositories' main", and the table of heads, merge
    commits and trees: the plugin's source commit is not in `main` until "Before the tag", above, has been done and its
    check has answered, and the table has to name the plugin's commit of this release (and the other two, if they changed).
  - "No signed package is published with 0.2.18."
  - "Known limits": what it says of the bundled Omnigent 0.16.0 (the model of an Antigravity conversation cannot be changed
    from the web page, a message reported as not delivered, no Omnigent tools with session-home, no instructions) is not what
    is true of 0.23.0 (`docs/OPERATIONS-GOTCHAS.md` section 28, "What 0.2.19 changes"); the bullet on install roots (a space
    in the path) is replaced by what section 27 says now (the stage omnigent is refused over a root with a blank, the other
    stages go on, and a path of more than 74 characters and a symbolic link are still not looked at); and the dependency audit
    is dated 2026-12-15 and has to be run again for the lock and the Pi Web of the tagged commit, or say that it is older.
    "What changed since 0.2.17" becomes "since 0.2.18", from the 0.2.19 section of this page.
  - What the page has to name as limits of 0.2.19: agy was run only on stand-ins and, twice, on a real agy (12 of 13 cases the first time; the second time
    the wake case failed 5 times out of 5) before the later changes, which have not met a real agy; no Mac was used; no host was restarted onto 0.23.0, and the way back was rehearsed in part;
    the plugin's first installation on a machine without an Omnigent checks no hash; the plugin's own tests are not run by
    this repository's CI; and the owned suites depend on the load of the machine and on the size of `/proc/net/tcp`
    (`docs/TESTING.md`, "Re-run policy for the owned suites").
- **Not covered.** No macOS host and no Windows or WSL2 host was tried with these changes; `tests/macos-installer.mjs`
  and the macOS workflow were not run. The doctor was run on stand-in processes and folders only, never on a
  running host. No host was restarted onto 0.23.0 for this change. What the plugin does at that restart was run as its
  own `pi-omnigent install-dependencies` command, with the real uv and the real network, in a scratch folder and with
  no Omnigent server (`tests/upgrade-rehearsal.sh`, and the by-hand runs in `docs/TESTING.md`): the replacement of a
  0.16.0 that the 0.3.44 plugin installed, a download that fails, a command killed half way, the copy that the
  plugin keeps and `pi-omnigent repair --rollback` (killed at each of its changes, too), a copy that cannot be kept
  and an explicit `--update` on the release that is installed; and once, in a scratch folder, the plugin's own host started from
  the new copy against a real Omnigent 0.23.0 server on the loopback interface. Not seen: a Pi Web that starts the
  plugin, a host of 0.2.18 that is replaced while it runs, the maintenance of a running host, a Mac.
- **The kit's patches to Omnigent are applied by one step** (`rootfs/bin/omnigent-apply-patches.py`,
  `docs/OMNIGENT-PATCHES.md`). The step holds the list and the order. `pi-web-start.sh` (every service start) and the
  plugin hook (right after the plugin's own install of Omnigent, before a host can start from it, with
  `--running-host ignore`) both call it; the wire stage installs the files ahead of the start script. The five
  patches, in this order: Pi model options, Antigravity first run, Antigravity model switch, Antigravity port
  detection, Antigravity instructions. Each is version-gated, anchored on the SHA-256 of the file it was written
  against, idempotent and all-or-nothing, and exits 0 with a line that says why when it does not apply: on the real
  0.16.0 files of a 0.2.18 host the last three print `SKIPPING` and the first two say "already patched". A patch
  that a running host could not load yet is left for the next start (a Mac, where the host survives Pi Web).
  - **Antigravity on 0.23.0: three patches.** The *model switch* lists agy's models on the host and switches an
    Antigravity conversation's model (the host side only: the page and the server routes of a server that offers a
    model menu are not part of Omnigent 0.23.0). It answers a model pick from the page within one deadline of 14 s
    (15 s at the very worst; the server asks 20), reads agy's model list at most once for the page's menu and the
    switch together (300 s), and tells the server the model only after it has answered; it waits for the input box of
    a terminal that is still starting (503 `antigravity_native_not_ready` when agy has not drawn it within about 8.5 s
    of the 14), refuses the switch while a message of Omnigent is being delivered to the terminal (409
    `antigravity_native_message_pending`), answers a failed lookup of the conversation's labels at once (503
    `antigravity_native_model_timeout`) and passes a switch that agy confirmed after the request was answered on to the
    server once; what the page shows for each refusal is in `docs/OMNIGENT-PATCHES.md`. The *port detection* makes a conversation find its own agy instead
    of scanning the host's loopback listeners too early, 32 at a time and the wrong ones. The *instructions* patch
    delivers an agent's instructions to agy as an always-on rule file in the conversation's private agy home, as
    0.24.0 does. Each has fixtures taken from the 0.23.0 wheel (`tests/fixtures/omnigent-0.23.0/`) and its own test.
    That agy 1.5.25 reads the rule file was not verified. The model switch, in its text of 2026-12-18 before the
    changes above that belong to the wait and the message, was run against a real agy 1.5.25 twice (12 of 13 cases the first time, the one that failed being what the wait is for; the
    second time the wake case failed 5 times out of 5, which the pair of keystrokes answers); those changes were run only with fakes
    (`docs/TESTING.md`).
  - **The Pi model picker on 0.23.0.** `omnigent-model-options-patch.py` knows 0.16.0 and 0.23.0. On 0.23.0 upstream
    lists the declared providers that have an `apiKey` itself; the patch only asks `pi --list-models` for the ones it
    skips, and gives the CLI 9 s (`docs/OPERATIONS-GOTCHAS.md` section 21).
  - **Two of the patches change the same file, and the first draft of one refused the other's result.** The
    model-switch patch knew `runner/app.py` only as the release ships it and as its own result; once the
    instructions patch had changed the file it refused it at every start and failed `--strict`. It knows the file in
    both states now (`ALSO_GATED`), and `tests/omnigent-patch-composition.sh` runs all five patches on the complete
    0.23.0 files in eight orders, to the same eleven pinned files, and fails when the two patches stop agreeing.
- **The resume service no longer cuts the upgrade's boot short.** `woow-native-connection.service` runs
  `pi-omnigent boot` next to Pi Web's own boot worker and stopped it after 180 s. With plugin 0.3.45 the first boot
  after the upgrade can replace Omnigent, which takes longer, and a boot killed in the middle leaves uv running with
  the lock free, so the next boot starts a second install on the same folder (`docs/OPERATIONS-GOTCHAS.md` section
  27). While the Omnigent the plugin manages is not the release this install pins, the boot may now use the 780 s
  of the service's budget; otherwise it keeps 180 s (`rootfs/bin/pi-agent-resume.py`, `tests/test_local_resume.py`).
  Reasoned from the plugin's source; which of the two boots takes the plugin's lock first was not seen on a host.
- **Owned suites that fail under load: how to run them again.** Some process tests of the six owned suites give the
  processes they start short time budgets, and on a loaded machine they have failed with `TEARDOWN_UNCERTAIN`,
  `COMMAND_DEADLINE` or `CUSTODY_DEADLINE` and passed again without any change (`docs/TESTING.md`, "Time budgets").
  The rule: run the failed job again on its own; record every failed run (run id, test, code) in the pull request; a
  second failure of the same test on the same commit holds the release, and the job is not run a third time to get a
  green one; a failure with another code (source or pin drift, `CHANGED_AFTER_REVIEW`) is a finding and is not run
  again. `CUSTODY_READ_BOUND` is the exception: it comes from the size of `/proc/net/tcp` on the machine and not from the
  commit or from time (four tests of `tests/test_owned_native_acceptance.py` failed at 1.17 to 1.19 MB, with thousands of
  sockets in `TIME_WAIT` left by other test runs, and passed at 0.93 MB); read `wc -c < /proc/net/tcp` before an owned
  suite is run by hand, and run it when that is well under 1,000,000 (`docs/TESTING.md`, "Re-run policy for the owned
  suites"). On a GitHub runner it is a finding. The plugin's own tests are not run by this repository's CI; they count as passed in CI only where the plugin's
  repository shows a run for the bundled source commit.
- **The release gate and the workflow, as changed in this release.** `release COMMIT` reads at most 4 MiB of the output
  of a Git command (it stops reading one byte past the limit and answers `GIT_OUTPUT_TOO_LARGE`), ends a Git command
  after 10 seconds, and accepts an owner's acceptance sentence that names this release and no other (a sentence such as
  "publish it as 0.2.18 (0.2.19 to follow)" is `REVIEW_PAGE_NOT_FOR_THIS_VERSION`: put "since 0.2.18" in another
  paragraph). It cannot read what the owner decided. In `.github/workflows/deployment-ci.yml` the authority suite is
  the last step of the job `recovery-and-plugin` and has no condition (it runs only when every step before it passed),
  and the four steps after the native acceptance run even when an earlier step failed (`if: ${{ !cancelled() }}`), so
  that one failure does not hide the others.
- **The installer says what a blank in the install location means for the stages of the run, first of all.** A space or a
  tab in `PI_AGENT_HOME` or `PI_AGENT_DATA_DIR` makes uv split the path of the constraints file, and the plugin's guard
  refuses the launcher that uv writes there, so Omnigent cannot be set up; until 0.2.18 the installer went on and it failed
  later, without saying why. Only the stage `omnigent` cannot work in such a folder, and only it is refused now, before
  anything is changed: the message names the stage, the variable that holds the blank, the reason, that every other stage
  works there, and the same run without it as a command. A run without that stage (`./install.sh wire`) goes on with one
  warning, and the `service` stage writes the paths into its unit files in quotes, which systemd needs for a path with a
  blank. A line break in either path is refused for every list. The first candidate of this release refused every run over
  such a root, and a person who never uses Omnigent could not update; this replaces that (`pa_check_install_root` and
  `pa_unit_exec` in `lib/common.sh`, `tests/disk-preflight.sh` section K, `tests/omnigent-fresh-install.sh` section D,
  `docs/OPERATIONS-GOTCHAS.md` section 27). A person whose home folder has a blank in its name and who wants Omnigent has to
  set `PI_AGENT_HOME` to another path; the Mac package runs the default list and is refused in the same way. A path of more
  than 74 characters is not checked.
- **Not done.** Nothing here was run on a host that `install.sh` installed: every patch was run on the wheels' own
  files, the model switch of 2026-12-18 also twice against a real agy in a scratch environment (the changes after the second run
  not at all), the
  plugin on stand-ins and, for the replacement of Omnigent, in a scratch folder with the real uv, and no host went
  from 0.16.0 to 0.23.0. Whether the release is tagged, and whether the AI reviews that the release route needs are recorded, is
  shown by the tag and by the review page of the tagged commit (above), not by this page.

## 0.2.18

Changes from 0.2.17:

- **Pi Web preview-mode secrets are replaced at every start.** `rootfs/bin/pi-web-rotate-preview.mjs` rewrites
  `.next/server/preview-props.json` and `.next/prerender-manifest.json` with fresh random values, and
  `pi-web-start.sh` runs it before it starts the server, on both launch paths, and refuses to start when it
  cannot (`docs/OPERATIONS-GOTCHAS.md` section 23). Until now a request carrying the published
  `x-prerender-revalidate` id skipped the password gate and the Host / Origin checks of a Pi Web 0.10.0 install.
  Pi Web 0.10.0 itself is unchanged; its artifacts are rebuilt for this tag. The wire stage installs the helper ahead of the start script, and
  the owned-acceptance and CI source locks cover it.
  - **Checked on every published tree.** `release.yml` runs `tests/pi-web-preview-live.mjs` on each tree it has
    just packaged, on that tree's own platform, and publishes nothing if a line fails: the build's own id must
    answer 401 (password set) and 403 (untrusted Host), and the id the server holds must answer 200. A new Pi
    Web or Next version can move these files. By hand, on a tree this host can run:
    `PIWEB_TREE=<unpacked piweb-<version>-<platform>.tar.gz> node tests/pi-web-preview-live.mjs`
  - **Upgrade note.** Restart pi-web once after upgrading: a running server keeps the id it read when it started. On
    Linux that is `systemctl --user restart pi-web.service`, from a terminal on that machine; the installer says so
    when it finds the service running. The macOS installer reloads it.
- **Google's Antigravity CLI (`agy`) as an engine.** The managed `agy` 1.5.25 (pinned by SHA-512), Agent
  Connect's Antigravity provider, the Omnigent pairing, shared skills and MCP for agy, the Omnigent first-run
  patch (`rootfs/bin/omnigent-agy-onboarding-patch.py`) and a wrapper that keeps its own path as agy's argv[0].
  A fresh install gets agy when the machine has none (about 104 MiB from Google;
  `PI_AGENT_ANTIGRAVITY=skip` leaves it out); an existing install gets it only with
  `PI_AGENT_ANTIGRAVITY=install`. Nobody asked for it by name on a fresh install, so a failed download is a
  warning there and the rest of the installation goes on. How to use it: `docs/ANTIGRAVITY.md`; operations
  notes: `docs/OPERATIONS-GOTCHAS.md` sections 24 to 26.
  - **Components.** Agent Connect 0.1.28 -> `0.1.29-antigravity.0`, Omnigent 0.3.43 -> `0.3.44-antigravity.0`,
    shared runtime 0.1.6 -> `0.1.7-antigravity.0`. They are bundled with this source under those versions: they
    are the exact archives that were tested. Their trees are on the component repositories' main, without a tag
    or a release of their own, so `candidate-packages/manifest.json` gives no release URL for them.
    Because the bytes are the tested ones, the README, CHANGELOG and metadata inside the Agent Connect and
    Omnigent archives still say "draft", "unpublished" and "not release-ready", and the Omnigent ones still name
    13 audit advisories with `dompurify@3.4.17` as a blocker. That text was written before the combined Pi Web
    patch moved to `dompurify` 3.5.1 and before this release; this page and `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`
    replace it. "Does not install or patch Omnigent" is true of the plugin; this install's start script does patch
    one condition in Omnigent (next points).
  - **Paseo runtime.** The revision moves from `0.18.1-r1-5c179b2ea977` to `0.18.1-r1-0eab31a359a7` (Paseo
    itself stays 0.18.1). A running daemon keeps serving and reports `RESTART_REQUIRED`; stop and start Agent
    Connect once. The same `PASEO_HOME` is kept.
  - **Permissions.** A new Antigravity conversation in Agent Connect, and in every app paired with it, starts in
    Full access, the default of Paseo 0.18.1's own provider: commands and file changes are not asked for.
    `Default` in the mode menu asks.
  - **First-run wizard (owner decision, 2026-12-15).** Omnigent conversations skip agy's first-run wizard, the
    Terms of Service & Data Use screen included, for a user who has not finished it in the HOME Omnigent runs
    with (by default `$PI_AGENT_HOME/home`, not the user's own). Which data-use setting applies then was not
    determined. Users are asked to run `agy` once in that HOME first (`docs/ANTIGRAVITY.md`, "Sign in").
  - **Linux keyring.** Omnigent 0.16.0 finds only a login that agy keeps in a file. With one in the desktop keyring
    Agent Connect works and Omnigent refuses the conversation (HTTP 412) until a second sign-in (same section).
  - **What every install gets, with or without agy.** At its next start Pi Web patches one condition in the
    Antigravity part of the managed Omnigent; only Antigravity conversations use that code. On macOS an Omnigent
    host that keeps running across the Pi Web restart starts new conversations more slowly from then on, until it
    is restarted too (`docs/OPERATIONS-GOTCHAS.md` section 24). Pi Web's PATH now has the install's own `bin`
    before the scoped `~/.local/bin`, so this install's `claude`, `codex` and `agy` win over copies there.
  - **A launch that starts a conversation writes to `~/.gemini`** of the HOME it runs in: one MCP entry and the links
    to the shared skills (`docs/ANTIGRAVITY.md`, "What a launch writes", also for how to undo it). agy does not wait
    for that work, with two exceptions: the first such launch in a HOME waits for it, but at most 3 seconds, and an
    Omnigent conversation waits until it is done.
  - **The login.** Omnigent copies agy's login files into a private folder for every conversation. Removing Antigravity
    does not remove the login (`docs/ANTIGRAVITY.md`).
  - **Checking the pinned file** takes one to a few seconds at the first launch after an install, and is then
    remembered. On a slow board start agy once in a terminal, because Agent Connect waits only 5 seconds for it.
- **agy can no longer replace its own pinned file.** agy updates itself at launch and on `agy update`; the
  wrapper then refused the new file and Antigravity stopped until a reinstall. The installer now leaves the
  release directory without write permission and the wrapper turns the launch-time updater off
  (`docs/OPERATIONS-GOTCHAS.md` section 26). Deleting the install needs
  `chmod -R u+w ~/.local/share/pi-agent/clis/antigravity` first.
- **Omnigent can be set up on a new installation again.** On a machine that got Pi Agent for the first time with 0.2.8
  or later, 0.2.9 to 0.2.17 could not connect Omnigent: `DEPENDENCIES_MISSING`, also after `pi-omnigent repair
  --update`. The plugin took the copy in which the installer only proves the pinned version, and then refused it. Now
  it installs its own when Pi Web starts (`docs/OPERATIONS-GOTCHAS.md` section 27). Such a machine is repaired by
  installing 0.2.18 over it and restarting Pi Web; the plugin's copy takes about 1.1 GB. Where Omnigent already works,
  nothing changes.
- **`claude`, `codex` and `pi` start also where nobody can read what they say.** Each refreshes the shared MCP servers
  and skills before a session. When that failed while stderr was closed or had no reader, the wrapper ended there
  instead of starting the program.
- **Missing `pi`.** The native launchers stop Agent Connect from installing its old standalone Pi 1.0.0 when
  `pi` is missing. An existing launcher, an earlier standalone Pi included, stays in use, and a caller can
  override the policy. The audit of Pi Web's SDK 1.4 says nothing about standalone Pi 1.0.
- **Node archives are verified** against pinned SHA-256 values before they are unpacked, and the scoped Node is
  replaced atomically with recovery after an interruption (`docs/NODE-INSTALL-RECOVERY.md`). The first upgrade
  from 0.2.17 or earlier does this once, although the version stays 22.23.4, because those installs have no
  record of a verified archive. The old folder is kept at `$PI_AGENT_HOME/.node-previous` (about 200 MB); delete
  it when Pi Agent works, because a later Node update stops while it is there. If tools were added to that
  folder (`npm install -g`, `corepack enable`, an old self-update of Claude Code), the installer keeps the Node
  that is there, says that it was not verified and lists them.
- **Who reviewed this release.** No person has reviewed the source changes. On 2026-12-15 the repository owner
  replaced the draft's "independent human review" condition with "AI review by agents that did not write the
  change, tests, and the owner's acceptance". The rule, the review record and the known limits:
  `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`. For a tag, `release.yml` asks the acceptance controller before it
  builds anything, and stops unless the recorded label is an operational one, every bound file has its recorded
  content, nothing but the record of the review has changed since the commit that was reviewed last, and the checkout
  is exactly that commit. A draft is refused.
- **Upgrade.** Use this tag's own Pi Web artifact; an older one is refused before anything is replaced. Restart
  pi-web once, then stop and start Agent Connect once, in this order: until the first restart the running Pi Web
  still has the old plugin loaded.
- **Not covered.** No signed macOS `.pkg`; that package installs agy with a new Pi Agent on a Mac that has none and
  cannot leave it out, which its first page says. No Windows or WSL2 host was tested with this release; the Windows
  preview channel is separate.

## 0.2.17

Changes from 0.2.16:

- Agent Connect 0.1.27 → 0.1.28 (pi-paseo-plugin #30, squash-merged as
  `5f93b865a63a64bbacbdd9a0401c96575d726111`, the commit the `v0.1.28` tag
  names; `woowtech-pi-paseo-0.1.28.tgz`, sha256
  `da94791ed9dad247766b5e2821736726926e78a1e747c0b90df2dbfc207f59e0`). The
  managed Paseo daemon moves from 0.17.5 to official **0.18.1** (runtime
  revision `0.18.1-r1-5c179b2ea977`; npm `@getpaseo/cli` 0.18.1, which pins
  server, client and protocol 0.18.1). Dependencies outside `@getpaseo/*` keep
  their 0.1.27 versions. Of the three hash-pinned patches to official files
  only the brand-identity patch is re-pinned: its `websocket-server.js` target
  changed upstream, while the Tasks registry and PID-lock targets and the five
  files of the stop path are byte-identical to 0.17.5, so the stop budget is
  unchanged. Better Paseo 1.7.0 is rebuilt from woowtech-smart
  `15153f0c178973d02e679e8bdbe2430404317ffe` (Tasks chunk `e760236822f867c7`).
  The Pi Web adapter patch stays
  `22d3a604d0c3ddc9305afe07f9f68524bec906fddb16636c08ac2783b4442a6c`.
  - **Restart to switch.** The first activation after the upgrade only installs
    0.18.1 into a new release directory. A running 0.17.5 daemon keeps serving
    and reports `RESTART_REQUIRED`; stop and start Agent Connect and the same
    `PASEO_HOME` runs under 0.18.1. Server ID, daemon key, pairing, workspaces,
    Tasks and settings are kept.
  - **Rollback.** `0.17.5-r4-8664f2c3f8f5` stays a known earlier release:
    0.1.28 still controls a daemon running it, and on a host upgraded from
    0.2.16 its directory is the one kept for rollback after a healthy 0.18.1
    start.
  - **Paseo stays off where it was off** (pi-paseo-plugin #29). Upgrading from
    Agent Connect 0.1.4–0.1.23 (Paseo 0.11.2) no longer turns on a Paseo the
    host had switched off; it starts only when explicitly enabled.
  - The host keeps the official Paseo 0.18.1 server behavior.
- Omnigent plugin 0.3.42 → 0.3.43 (pi-omnigent-plugin #40, squash-merged as
  `90a8fb6f21224bfef494fb4db9111016a9340c82`, the commit the `v0.3.43` tag
  names; `woowtech-pi-omnigent-plugin-0.3.43.tgz`, sha256
  `a6a30b4f1180ab9f4efae91bda63a2d94cda0ee60e2714e8422addef3478e420`). The code
  is unchanged; only package metadata, changelog, README and
  `combined.adapter-meta.json`, which now names Agent Connect 0.1.28, differ.
  Its UI installer refuses any other Agent Connect version
  (`COMBINED_ADAPTER_MISMATCH`), so the two archives always move together. The
  combined Pi Web patch (`PIN_OMNIGENT_UI_SHA256`) stays
  `8d55d6824307023eed5ead7fa89080650d3981fae1746378db9a400fab8a9632`.
- The four Omnigent overlays accept 0.3.43 through the same reviewed
  maintenance-aware path as 0.3.35 to 0.3.42.
- `PIN_GETPASEO_CLI_VERSION` becomes 0.18.1 and the manifest's
  `runtimeRevision` for Agent Connect becomes `0.18.1-r1-5c179b2ea977`. The
  installer stages the runtime from the plugin's own lock, so these only feed
  the macOS installer test's checks.
- The 0.1.27 and 0.3.42 archives are dropped. The candidate manifest (both rows
  are verified GitHub release assets with a `releaseURL`), the installed Linux
  member inventory (40 members, including the three `.orig` copies), the owned
  source lock, the installer-input lock and the owned CI source authority are
  refreshed together.
- The README install commands name v0.2.17; 0.2.16 had left them at v0.2.15.

After upgrading, restart Pi Web (the macOS installer reloads it; on Linux
restart `pi-web.service`), then stop and start Agent Connect to move the daemon
to 0.18.1. Do the stop and start after the Pi Web restart: until then the
running process still has the 0.1.27 plugin loaded.

Pi Web 0.10.0, shared runtime 0.1.6 and managed Omnigent 0.16.0 are unchanged.

Checked before this change: the Agent Connect PR CI and its real-daemon upgrade
smoke (0.1.27 to 0.18.1, rollback to 0.17.5, the 0.17.4 path and a fresh
install); the Omnigent PR CI, including combined-ui installed with Agent Connect
0.1.28; isolated hosts running 0.18.1 against the Smart Web 0.18.1 builds and
the official Paseo app. Native host installation of 0.2.17 is recorded
separately.

## 0.2.16 — stable

**0.2.16 stable.** Pairs Agent Connect `0.1.27` (source `053a39a7b72e83787a419b97206adc34f45e35bb`, archive SHA-256 `aecf3bdff1505d3745ddc694f1e50fead50a0fc19b3fa2c82205174917143b6f`, adapter SHA-256 `22d3a604d0c3ddc9305afe07f9f68524bec906fddb16636c08ac2783b4442a6c`) with Omnigent `0.3.42` (source `7b56ad586711e6a707c6c3f36ff5dc5fef2790a4`, archive SHA-256 `7ffa8983e3bb2d9790f3122fd53db3e7adca4e24aed33f37aa4cc86bbeea5bb5`, combined patch SHA-256 `8d55d6824307023eed5ead7fa89080650d3981fae1746378db9a400fab8a9632`); both are GitHub release assets. The code is the accepted 0.2.16-rc.6: the JSON helper returns uncompressed content so Next 16.4.6 does its own output compression and `fetch().json()` can parse `/api/sessions` (RC5 failed that real check and was rolled back). Paseo runtime r4 `0.17.5-r4-8664f2c3f8f5` and the exact a7 five-file Better Paseo payload are unchanged. rc.6 passed host installation, lifecycle, phone Tasks and task-title acceptance on a test host on 2026-11-27; the stable installation is recorded separately.

## 0.2.16-rc.6 — HTTP JSON compatibility

**0.2.16-rc.6 HTTP JSON compatibility candidate.** Agent Connect `0.1.27-rc.6` source `ba9f1c408a61193efc47c2914c6edd67c6f681b7`, archive SHA-256 `224c819fc14876c86f5febe0996a26e73ce618682faf611bac1b340b08b71335`, adapter SHA `22d3a604d0c3ddc9305afe07f9f68524bec906fddb16636c08ac2783b4442a6c`; Omnigent `0.3.42-rc.6` source `d4640bac3fd48b338c1f81230cb3d31fb75f79b2`, archive SHA-256 `91321ee0af4a8500317b726113e0c24332026f26142c4400b283cd55883f12e0`, combined patch SHA `8d55d6824307023eed5ead7fa89080650d3981fae1746378db9a400fab8a9632`. The JSON helper returns uncompressed content for Next 16.4.6 egress compression. RC5 failed real /api/sessions JSON parsing and was rolled back; its build success is not installation acceptance. Paseo runtime r4 and the exact a7 five-file builtin payload are unchanged. Validation and host installation are recorded separately.

## 0.2.16-rc.5 exact paired source and native lock candidate

- Target native version: `0.2.16-rc.5`.
- Agent Connect `0.1.27-rc.5` exact tuple received: source commit
  `867d9065f609aa5e32d88f2d55cf07c5d3fadc3e`; archive
  `next-security-release-rc5/artifacts/woowtech-pi-paseo-0.1.27-rc.5.tgz`,
  SHA-256 `581d5468020344dc93728da862118a4f8258a1a9a610ca16336e865345dceaa5`;
  paired adapter SHA-256
  `aefb39dd6c378571ea8146bfa27fa153609da7460bc7198c3cfeb471ce02bcd6`.
  The archive's SHA-256 was independently recomputed locally and matched. The
  reported source checks are 128 host tests, typecheck, and Next 16.4.6
  production build; these are upstream-provided results, not native validation.
- Omnigent `0.3.42-rc.5` exact paired tuple received: source commit
  `f6c20d5150a41d76627f2684e5f338c457f80d09`; archive
  `next-security-release-rc5/artifacts/woowtech-pi-omnigent-plugin-0.3.42-rc.5.tgz`,
  SHA-256 `07a4c4fb0399a04d79bb73f518a088504147fbc5e02b115ef6cca77e80b1b63f`;
  combined patch SHA-256
  `5bbbd15bf9b0734bb4964c79dd620ecbc3e0ccda26af3cec2cb6a488d8eba7aa`.
  AC adapter identity matches the AC tuple above. The source reports 348 Node,
  143 Python, 144 host tests and Next 16.4.6 production build passed; these are
  upstream-provided results, not native acceptance evidence.
- Native package archives, manifest, pins, four version overlays, Linux post-overlay
  member inventory, 40 installer input rows and the component-source/handoff
  authority chain now bind the exact rc5 pair. Targeted native checks passed. A
  fresh Pi Web build, image build, host acceptance and publication remain pending.
- The rc4 checkpoint remains preserved on its own branch. RC5 archive filenames,
  bytes, pins and locks use only the exact rc5 tuples above; no rc4 archive was
  copied or renamed into the rc5 package set.
- Paseo 0.17.5 runtime remains `0.17.5-r4-8664f2c3f8f5`; Better Paseo a7
  payload source is `a7bfd65a3f39076cf664e28687818c24952e261c`, with its five
  payload files unchanged. The paired upstream sources report Next and
  eslint-config-next 16.4.6; this native branch does not claim an independently
  built Pi Web artifact.
- Validation performed locally: manifest/package binding, Linux overlay
  composition, source-authority composition and owned safety fixtures. No old
  graph rerun, Pi Web build, image build, host access, publication or release
  acceptance is claimed.

## 0.2.16-rc.4 held checkpoint — incomplete, not releasable

- Agent Connect `0.1.27-rc.4` tuple evidence: source commit
  `a895f725aad645e7594c8405aac17aca409b3558`; artifact
  `woowtech-pi-paseo-0.1.27-rc.4.tgz`,
  SHA-256 `3fe3f9e7bad463c6a007703a8db67c2de320b061e93ba7bc79339cae68fe937b`.
- Omnigent `0.3.42-rc.4` paired tuple evidence: source commit
  `05d5d596f4759ac372a210d5eff8e0a11463a44d`; artifact
  `woowtech-pi-omnigent-plugin-0.3.42-rc.4.tgz`,
  SHA-256 `fc0d51131e21efc1d9e94ef5f3b5b7bbf7c811691e46769763dcde667a74bcc8`.
- Their combined Pi Web patch SHA-256 remains
  `13775483ce327a544b2604f4205db11ec0eec516e0765c44bebf72a133503dbb`.
  The Agent Connect archive reports Paseo 0.17.5 runtime r3 and Tasks chunk
  `f9f9101d9d59ec1a`; these are recorded as tuple evidence, not a runtime update.
- The native worktree contains package/pin/overlay/acceptance edits made before
  the security-scope change. Its source authority and installer-input lock chain
  was not recomposed. Treat this commit as an auditable, incomplete checkpoint;
  do not build, test the old graph, publish, or claim release acceptance from it.
- Next 16.4.3's final security gate rejected the Pi Web build. The reported
  follow-up is owned by the upstream lines (standalone adapter and combined
  patch changes plus Next/eslint-config-next 16.4.6); this native worktree does
  not assert those fixes or contain a passing Pi Web result. A separate rc5
  preparation line awaits new exact Agent Connect and Omnigent tuples. Paseo
  runtime remains r4/a7 unchanged as directed.

## 0.2.16-rc.3 shortcut recording candidate

- Agent Connect 0.1.27-rc.3 includes the exact Smart `2b012f9f91377908c75b076c40a5917c712b66aa` builtin payload in `0.17.5-r3-8664f2c3f8f5`. Verified r2 and r1 control paths remain available; existing runtime directories are not overwritten.
- Omnigent 0.3.42-rc.3 requires this exact Agent Connect version. Pi Web source and combined adapter code remain unchanged.
- Shortcut recording needs both this builtin payload and the matching Smart Web keyboard guard. Installing the runtime alone does not fix an older Web client.
- Frozen archives, source commits, Linux overlay member hashes and acceptance authority are regenerated together. Isolated r2→r3→r2 and 0.17.4→r3→0.17.4 checks retain identities, pairing, workspaces, Tasks and configuration.
- Candidate only. Acceptance on a real host uses the exact preview origins and separate evidence; this does not promote any production Web or update other hosts.

## 0.2.16-rc.2 preference persistence candidate

- Agent Connect 0.1.27-rc.2 ships exact Smart a61efefca builtin bytes in a separate 0.17.5-r2 runtime; keeps verified r1 for rollback.
- Omnigent 0.3.42-rc.2 pins this exact contributor. Combined Pi Web code and patch digest remain unchanged.
- The frozen archives, source commits, Linux overlay member hashes and acceptance authority are refreshed as one pair.
- Candidate only; real UI persistence and data preservation on a real host must be verified before describing it as accepted.

## 0.2.16-rc.1 coordinated candidate

- Agent Connect 0.1.27-rc.1 is paired with the Paseo 0.17.5 runtime at
  `0.17.5-r1-8664f2c3f8f5`; source commit
  `e4c568ce3214592574f11243acf5ed7db743d47e`, archive SHA256
  `f91b7daa16cc0d86907507fc21d5f87ec021c0ee0a9a93b47c7864debd10c52b`.
- Omnigent 0.3.42-rc.1 is paired to that Agent Connect source; commit
  `a79eb5cb891a7807f8aa665c6ef0b59b25fcc860`, archive SHA256
  `ada685198ba0a06d3a73e935c063857dfc7bbef5ab612d74c1a80d4bb41d4ede`.
  Its combined adapter bytes remain SHA256
  `13775483ce327a544b2604f4205db11ec0eec516e0765c44bebf72a133503dbb`.
- The four native Omnigent overlays accept only the exact new prerelease in
  addition to their reviewed versions. The three Linux overlays were regenerated
  against the paired archive and their installed member hashes are locked.
- Native artifact receipts now accept valid SemVer prerelease package filenames
  while retaining exact source, archive digest and receipt checks. Candidate
  archives have no stable release URL or stable-release status.
- The official CLI pin is 0.17.5. Pi Web remains pinned to source
  `6fcd7d44981ab51a21d6cd6eb06d361d0e3d3068`; the coordinated build is performed
  separately from this source change and must write its receipt against the
  final native candidate commit.

## 0.2.15

Changes from 0.2.14:

- Agent Connect 0.1.26 (pi-paseo-plugin #27, merged as
  `23026e2442403ddee8df9f764ded6ea1a75b121e`) fixes the Start service feedback.
  A scheduled start remains tracked until ready, can still be stopped while
  preparing, and does not become a repeatable action after a failed status
  read. Unsaved or pending target changes require an explicit save and
  stop/start. Requests and startup tracking have finite deadlines; an unknown
  result is shown without automatically retrying a state-changing request.
  The verified release archive SHA256 is
  `87fcc99b371ef8acbb694884ae3b8654e50f9270651062ac55d37090734f3825`.
- Omnigent 0.3.41 (pi-omnigent-plugin #38, merged as
  `b481f9cd74e269a3f52a5cbf62713e252573c075`) contains the matching combined
  Pi Web adapter and requires Agent Connect 0.1.26. Its verified release
  archive SHA256 is
  `7de928d37def9feec4476674da82979c2bdb24adb3cd9413188959410120ad4e`;
  the combined adapter SHA256 is
  `13775483ce327a544b2604f4205db11ec0eec516e0765c44bebf72a133503dbb`.
- The four reviewed Omnigent overlays accept 0.3.41. The candidate manifest,
  installed Linux member inventory and owned acceptance authority are updated
  together, using the merged sources and byte-verified public release assets.

Paseo 0.17.4, runtime revision `0.17.4-r2-a651f42711da`, Better Paseo 1.7.0,
Pi Web 0.10.0, shared runtime 0.1.6 and managed Omnigent 0.16.0 stay unchanged.
The UI fix does not change saved authentication, pairing identities or data
formats. Reload Pi Web after installing to use the new settings component;
this UI-only update does not require restarting a healthy r2 daemon.

The Agent Connect and Omnigent PR checks passed, including 128 Agent Connect
host tests, 144 combined UI tests, TypeScript and production builds. Isolated
Chromium tests cover all three brands at desktop and 390px widths. These
results do not establish field acceptance or authorize interrupting a host
reserved for another test session. Existing moderate dependency advisories
remain outside this UI fix.

## 0.2.14

Changes from 0.2.13:

- Agent Connect 0.1.24 → 0.1.25 (pi-paseo-plugin #25, merged into main as
  `43cc7b0623c47afdbad6e35e0df7bd03dd5c72d3`); the frozen archive remains
  `woowtech-pi-paseo-0.1.25.tgz`, sha256
  `9717988c00a4c830a3fa458ab1ae778515c90257faaac0e68e695fefbf7cd8d1`.
  The source provenance pin uses the final merge commit. Official Paseo remains
  0.17.4; Agent Connect adds Better Paseo Tasks from runtime revision
  `0.17.4-r2-a651f42711da`. Tasks is enabled by default, while chat enhancement
  and automatic update checks are disabled by default. A normal stop/start
  switches the daemon to r2 while retaining the existing `PASEO_HOME`, including
  Tasks data, server identity, pairing key, conversations and settings. Rollback
  keeps that data directory and can reuse the retained r1 runtime.
- Omnigent plugin 0.3.40 (pi-omnigent-plugin #37, squash merge
  `a36f260d680d8334206e4b794a7c4bcd8dd2e99f`) is paired with Agent Connect
  0.1.25. The full PR CI passed; the frozen archive SHA256 is
  `4763b1bc98eb64a7f8cba890a9c7fdf8907a3cab001eb5ccaa246cd45642a846` and its
  combined Pi Web adapter SHA256 is `5e2c36b43f56e9ca8c3c2873d94102a86c75b74973cc23b278c34a2556e678a5`.
- The four Omnigent overlays extend their reviewed maintenance-aware version
  gates through 0.3.40. Host-name fixture output checks include the two-digit
  version 0.3.40.
- Pi Web 0.10.0, shared runtime 0.1.6, and managed Omnigent 0.16.0 stay
  unchanged. The official Paseo CLI stays 0.17.4; only the managed runtime
  revision changes to r2.

The frozen Omnigent archive, combined adapter digest, candidate manifest,
installed Linux member inventory, owned source lock, and installer-input lock
are pinned together to the merged source and the byte-verified release archive.

## 0.2.13

Changes from 0.2.12:

- Agent Connect 0.1.23 → 0.1.24 (pi-paseo-plugin #24, merged as `ee8f9b43`;
  `woowtech-pi-paseo-0.1.24.tgz`, sha256 `a8ffeda6…f831`). The managed Paseo
  daemon moves from 0.11.2 to **0.17.4** (runtime revision
  `0.17.4-r1-a651f42711da`), so the official app (app.paseo.sh 0.17.x) can use
  daemon features such as the "All changes" diff. The settings page and the
  three targets are unchanged.
  - **Restart to switch.** The first activation after the upgrade only
    installs 0.17.4 into a new release directory. A running 0.11.2 daemon keeps
    serving and the status reads `restart_required`; stop and start Agent
    Connect (Settings > Agent Connect, or `node bin/cli.mjs stop` then
    `start`) and the same `PASEO_HOME` runs under 0.17.4. Server ID, daemon key
    (the host identity in pairing links), settings and conversations are kept.
    `status.version` is the installed version, `status.daemon.version` the one
    serving.
  - **Config conversion.** Before the first 0.17.4 start the plugin loads
    `config.json` through 0.17.4's own reader and rewrites the voice settings
    it no longer accepts (`providers.openai` key and URL move into the OpenAI
    dictation/voice settings, `provider` defaults to `local`, fields `local`
    does not use are dropped). A setting 0.17.4 cannot load is reported as
    `CONFIG_INCOMPATIBLE` before anything is stopped; the old daemon keeps
    serving.
  - **Smart targets.** The Woowtech and Apporo Smart apps are 0.10.1 builds
    and only speak the older relay encryption, so Agent Connect sets
    `daemon.relay.requireProtectedSecurity` to false at every start for those
    two targets and refuses to hand out a pairing link that would require it
    (`PAIRING_SECURITY_UNSUPPORTED`). The Paseo target leaves the setting to
    its clients. Smart app compatibility with 0.17.4 has not been tested live.
  - **New 0.17.4 defaults.** `agents.idleRuntimeCleanup` is on: an agent idle
    for 60 minutes has its provider process closed and is reopened on the next
    message. `daemon.usage.enabled` is on: when an app asks for usage, the
    daemon reads this host's Claude/Codex login files and calls the providers'
    usage APIs. Both can be turned off in `config.json` without a restart.
  - **Terminals and `ps`.** 0.17.4 terminals are held by detached worker
    processes and cleaned up with `ps` (procps) on stop and start. The Linux
    installer already installs procps. Stop waits up to 45 seconds for the
    supervisor (the supervisor itself is bounded at 81 seconds) and never
    force-kills a process.
  - **Disk.** A runtime release directory is about 0.7 GB (0.11.2: about
    0.57 GB). After a healthy 0.17.4 start the plugin removes release
    directories it no longer needs, keeping the newest older one for rollback,
    and records the result in `state.json` (`lastPrune`).
  - **Rollback to 0.1.23** also needs a stop and start, and two changes 0.17.4
    makes to saved data are not undone: the OpenAI key moved out of
    `providers.openai` (0.11.2 then rejects the config as `CONFIG_INVALID`
    until it is moved back), and agent options saved in 0.17.4's new
    `controls` form, which 0.11.2 ignores, have to be set again.
- Omnigent plugin 0.3.38 → 0.3.39 (pi-omnigent-plugin #36, squash `b2c6d12c`;
  `woowtech-pi-omnigent-plugin-0.3.39.tgz`, sha256 `a5eb78fe…ff58`): only its
  combined Pi Web adapter, which now pairs with exactly Agent Connect 0.1.24.
  The combined patch (`PIN_OMNIGENT_UI_SHA256`) becomes `5e2c36b4…`; it differs
  from 0.3.38's in one file (a test that takes the Paseo version from the
  plugin instead of hardcoding it). Asset names are unchanged.
- The four plugin overlays accept 0.3.39 through the same reviewed
  maintenance-aware path as 0.3.35 to 0.3.38.
- `PIN_GETPASEO_CLI_VERSION` becomes 0.17.4 and the manifest's
  `runtimeRevision` for Agent Connect becomes `0.17.4-r1-a651f42711da`. The
  installer stages the runtime from the plugin's own lock, so these only feed
  the macOS installer test's checks.
- The 0.3.38 and Agent Connect 0.1.23 archives are dropped.

After upgrading, restart Pi Web (the macOS installer reloads it; on Linux
restart `pi-web.service`), then stop and start Agent Connect to move the
daemon to 0.17.4. The host identity in pairing links is unchanged. Do the stop
and start after the Pi Web restart: until then the running process still has
the 0.1.23 plugin loaded.

Shared runtime 0.1.6 and Pi Web 0.10.0 are unchanged.

## 0.2.12

Changes from 0.2.11:

- Agent Connect 0.1.22 → 0.1.23 (pi-paseo-plugin #23, merged as `152e1c3a`;
  `woowtech-pi-paseo-0.1.23.tgz`, sha256 `0e4f3c99…0265`). The Paseo target
  opens and pairs at the official `https://app.paseo.sh`, like the two Smart
  targets open their own sites. The bundled `/paseo-web` client (patched
  Paseo Web 0.13.0-woow.1, about 11 MB downloaded per host) and its Pi Web
  route are removed. Activation removes the copy 0.1.9–0.1.22 left in the
  Agent Connect state directory: only the entries those versions created,
  never through a symlink, and a failure never blocks activation. Browsers
  paired through `/paseo-web` pair once more on app.paseo.sh; daemon
  identity, logins and conversations are unchanged. The bundled build
  carried two display fixes that upstream has not merged yet
  (getpaseo/paseo#7908); until upstream ships them, the official site may
  still show them. The backend conversation is unaffected.
- Omnigent plugin 0.3.37 → 0.3.38 (pi-omnigent-plugin #35, squash `a447f30d`;
  `woowtech-pi-omnigent-plugin-0.3.38.tgz`, sha256 `2ed6aef9…5cde`): only its
  combined Pi Web adapter, which now pairs with exactly Agent Connect 0.1.23.
  The combined patch (`PIN_OMNIGENT_UI_SHA256`) becomes `a5f5e6eb…`, so the
  prebuilt Pi Web trees are rebuilt; asset names are unchanged.
- The four plugin overlays accept 0.3.38 through the same reviewed
  maintenance-aware path as 0.3.35 to 0.3.37.
- `PA_PASEO_WEB_DIR` (lib/common.sh) and `PI_PASEO_WEB_ARCHIVE`
  (rootfs/bin/pi-agent-env.sh) are removed. Nothing ever read them.

After upgrading, restart Pi Web (the macOS installer reloads it; on Linux
restart `pi-web.service`). Until then the old process keeps the 0.1.22
runtime in memory and cannot make a Paseo pairing link.

Shared runtime 0.1.6 and Pi Web 0.10.0 are unchanged.

## 0.2.11

Changes from 0.2.10:

- Agent Connect 0.1.21 → 0.1.22 (pi-paseo-plugin #22, merged as `3c3a94cb`;
  `woowtech-pi-paseo-0.1.22.tgz`, sha256 `98cdf9d4…00fcf`). Settings > Agent
  Connect gains 「允許代理彼此協作」, **off by default**. When on, agents get
  Paseo's own MCP tools through `daemon.mcp.injectIntoAgents`: agents,
  terminals and schedules, plus messaging, mode changes and permission
  approvals for any agent on the host. Paseo 0.11.2 leaves that setting off,
  so Agent Connect agents could not hand work to each other through the tools.
  The switch shows the daemon config value, which a Paseo client can also
  change. The page states the risk (terminals run commands without permission
  prompts). It also states that turning the switch off reaches only newly
  opened conversations.
- Omnigent plugin 0.3.36 → 0.3.37 (pi-omnigent-plugin #34, squash `effc5984`;
  `woowtech-pi-omnigent-plugin-0.3.37.tgz`, sha256 `2b05b25c…44f8`): only its combined
  Pi Web adapter, which now pairs with exactly Agent Connect 0.1.22. The
  combined patch (`PIN_OMNIGENT_UI_SHA256`) becomes `178236c5…`, so the
  prebuilt Pi Web trees are rebuilt; asset names are unchanged.
- The four plugin overlays accept 0.3.37 through the same reviewed
  maintenance-aware path as 0.3.35 and 0.3.36.

Shared runtime 0.1.6 and Pi Web 0.10.0 are unchanged.

## 0.2.10

Changes from 0.2.9:

- Omnigent plugin 0.3.35 → 0.3.36 (pi-omnigent-plugin #33, frozen as
  `woowtech-pi-omnigent-plugin-0.3.36.tgz`, sha256 `223d1464…11f6`). When the
  maintenance preservation guard refuses the SDK, status and the installer
  issue now name the cause as a fixed token. For example, `unsafe-source-file`
  means hard-linked files, and the issue says to run
  `pi-omnigent repair --update`. Before, it showed only "dependencies missing".
- Agent Connect 0.1.20 → 0.1.21 (`woowtech-pi-paseo-0.1.21.tgz`, sha256
  `538ce608…a39f`, source `d382779f`). Upstream Paseo writes `paseo.pid`
  without a mode, so under Ubuntu's umask 002 it is 0664. 0.1.20 refused that
  file on every retry, so Agent Connect never started. 0.1.21 accepts it
  inside the private home. The Pi Web adapter patch is byte-identical, so the
  combined patch (`f5c909b3…`) and the prebuilt Pi Web asset names are
  unchanged.
- Linux/WSL2 recovery: `woow-native-connection.service` now also resumes an
  authorized host on an HTTPS server. It waits until the server accepts a TCP
  connection, then runs the same plugin boot lifecycle. Pi Web's own boot
  worker tries only once, so a network that came up after Pi Web left the host
  offline until someone opened Settings.
- The four plugin overlays accept 0.3.36 through the same reviewed
  maintenance-aware path as 0.3.35. Every anchor they check is unchanged.

Shared runtime 0.1.6 and Pi Web 0.10.0 are unchanged.

## 0.2.9

Changes from 0.2.8 (PR #16):

- Omnigent plugin 0.3.34 → 0.3.35, frozen as
  `woowtech-pi-omnigent-plugin-0.3.35.tgz` (sha256 `9ac751b3…db2b` in
  `candidate-packages/manifest.json`). 0.3.35 checks the managed Omnigent before
  maintenance and refuses files that have more than one hard link.
- On Linux and WSL2, a plugin-managed Omnigent installed by plugin 0.3.34 or
  earlier shares its files with the uv cache, so the upgrade left hosts offline
  with `DEPENDENCIES_MISSING`. `install.sh` now runs
  `rootfs/bin/pi-agent-unshare-omnigent.py` before it unpacks the plugin and
  gives those files their own copies. If it cannot, it stops with the old plugin
  and Pi Web still in place. See `docs/OPERATIONS-GOTCHAS.md` section 22.
- Agent Connect stays 0.1.20 and the shared runtime stays 0.1.6. Agent Connect
  0.1.21 fixes the Ubuntu pid-file mode, but Omnigent plugin 0.3.35's combined
  adapter accepts only 0.1.20. 0.1.21 waits for the next plugin release.
- Pi Web stays 0.10.0, so the asset names are unchanged apart from the tag.

Existing 0.2.8 assets and the separate 0.3.0-rc Windows channel remain
immutable. The release route below is unchanged since 0.2.8.

## Release route (prepared for 0.2.8)

The normal Ubuntu/WSL2 instructions use tag `v0.2.8` and its Linux x64 Pi Web
artifact. Mac downloads use the matching arm64/x64 pkg URLs. These paths become
available only after publication. The source and pkg contain all three exact
archives from `candidate-packages/manifest.json`; their npm names are unchanged.
No registry installation of these packages and no plugin release download is
needed. Upstream Node, managed Paseo, provider CLI and Python dependencies still
use the existing pinned network downloads.

`release.yml` validates VERSION against the requested version/tag, builds the
three platform trees, verifies installed shared-runtime gates, and packages
unsigned Mac candidates on manual dispatch. Frozen tgz files are copied unchanged,
never rebuilt with `npm pack`. Its aggregate Actions artifact includes SHA256s,
source commit/tree and run identity. Manual dispatch has read-only repository
permission and does not publish anything.

An explicitly pushed version tag retains the existing source/prebuilt install
release route: all three platform trees, checksums, frozen tgz files and the
exact tag-build receipt are attached to the GitHub Release. Only this conditional
job has contents:write. It excludes unsigned `.pkg` files and does not wait for
maintainer Mac signing. Authorizing the tag is the public-promotion boundary.
The tag build records its actual commit and Git tree, not the earlier PR head.
A merge commit may differ from the reviewed head while retaining the same tree;
compare both identities, and review any tree change before authorizing the tag.

The tree receipt binds the native version, OS/architecture, pinned Pi Web source,
combined patch and all frozen package hashes. Packaging cannot restamp an older
tree. Installing an older/mismatched tree fails before replacing an existing
installation. Full Mac CI exercises both source install and this artifact path,
including credential-free lifecycle and identity retention. Package expansion
compares all three archives byte for byte.

Public Mac packages still require Developer ID Application and Developer ID
Installer signatures, accepted notarization and staple verification. Existing
`build-macos-pkg.sh --release` enforces those gates. For embedded Pi Web use the
existing `sign-macos-piweb-artifact.sh` first; that produces a separately reviewed
signed tree without modifying the three frozen archives. Never label the CI
unsigned pkg as a signed ordinary-user release.

The existing automatic Pi Agent signer in `WOOWTECH/woowtech-smart` serves the
separate Windows EXE preview route, not Mac pkg. Its secret names are
`ESIGNER_STOREPASS`, `ESIGNER_CREDENTIAL_ID`, `ESIGNER_TOTP_SECRET`. The current
WSL2 route runs the Linux installer inside Ubuntu and needs none of them.
No native Mac signing secrets or native self-hosted runner were visible in the
2026-11-21 repository metadata check. Secret presence is not a credential test;
organization-level access was not established. No secrets were read or copied.

After exact artifact review, release owners may authorize the matching source/tag
and prebuilt assets independently, then verify anonymous normal-install URLs.
Signed `.pkg` preparation and signature verification remain separate. This task
does not grant publication. CI does not establish actual user Mac provider,
Windows host, or HA Supervisor upgrade acceptance.
