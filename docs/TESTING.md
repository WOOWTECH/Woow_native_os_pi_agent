# Testing / QA

## 0.2.30: Pi Web 0.26.1, Omnigent plugin 0.3.53 and Agent Connect 0.1.35 (draft packages)

**Plugin repin (N2).** The kit's own adapter (`rootfs/pi-web/combined-0.26.1.adapter.patch`, `PIN_PIWEB_ADAPTER_PATCH`)
is removed; the plugin packages are packed from the draft heads `a02ab62` (pi-omnigent-plugin#52) and `911ad26`
(pi-paseo-plugin#39): `git archive`, `npm pack --ignore-scripts`, `umask 022`, node 22.24.0 / npm 10.9.9, giving
`3b56a010...` and `22efd026...` (the `archiveSha256` that #52's `draftProvenance` records); the same method gives the
earlier vendored `91230ff0...` (`d0a6919`) and `bc8c5b5a...` (`a82d0ea`). Their combined adapter is `ed65858e...`;
on a clean `5e5d582f` it applies with `git apply --cached` and the AI 帳號 patch applies after it. Installed Linux plugin
members recomputed with the integrator's `members.py` (46, 10 changed; with the four patch scripts' new lists the
0.3.51 members are unchanged), then `regen.py installer --write` (73 rows; the adapter row is removed, the two archive
rows renamed) and `regen.py chain --write --classification DRAFT_SOURCE_ONLY` (38 rows); check mode finds nothing to
change. The CI runs of this head are recorded in the pull request.

The source changes of the first 0.2.30 drafts (the pins, the kit's adapter, `install.sh`, `scripts/build-piweb-artifact.sh`, the
tests on the real 0.26.1 build) were made and run in CI on draft pull request 51 before the release was decided; the
commit that makes it 0.2.30 changes `VERSION`, a comment in `rootfs/bin/pi-web-start.sh`, the documents and the pin
chain only. The CI runs of the final head are recorded in the pull request.

CI on the draft head `d0f337e` (stacked on 0.2.29, pull request 49): 13 checks pass and 2 fail on purpose because the
source is a draft (`owned-ubuntu-acceptance`: `HOLD: prepare: DRAFT_AUTHORITY_NOT_REVIEWED`; `deployment-ci` /
`recovery-and-plugin`: the authority test of the review page). On the real 0.26.1 build (job `ai-accounts`): the build
step 20 pass / 0 fail; `tests/piweb-same-origin-live.mjs` (same-origin over `127.0.0.1` and the ts.net Host 200;
same-site, cross-site, empty and `null` Origin 403; the published preview-mode id 401); `tests/pi-web-preview-live.mjs`
31 passed / 0 failed (E1: launcher pid, Next child `next-server (v16.5.1)`, `bin/pi-web.js` spawns only
`bin/next-server.js`; E2, Next without the launcher, 200); AI 帳號 48 pass / 0 fail. macOS full installer, menu bar app
and AI accounts on arm64 and x64; Ubuntu tray on 22.04 and 24.04 and the GNOME live job (80 checks, 0 failed); the
Windows tray build (two builds, one SHA-256) and WSL2; the upgrade rehearsal (A 34/0, B 21/0).

On one Linux x64 host (a container on a shared machine: Node 22, a temporary `TMPDIR` without the setgid bit), every
suite alone under a memory, time, process and file-size guard (6 GiB, 50 minutes, 384 processes, 300 MiB per file), on
this commit:

| What | Result |
|---|---|
| `python3 -B tests/test_owned_ci_authority.py` | 80 run: 1 fail on purpose (`test_the_review_page_is_about_the_release_that_version_names`: the review page has no owner acceptance for 0.2.30) and 1 error from the guard (`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read`, `EFBIG` under the 300 MiB file limit), as for 0.2.27 |
| `python3 -B tests/test_owned_native_acceptance.py` | 46 OK (a first run had 4 `CUSTODY_READ_BOUND` holds while the shared machine's `/proc/net/tcp` was large; the next two runs and the run of `d0f337e` were 46 OK) |
| `node --test tests/artifact-manifest.test.mjs` · `python3 -B tests/test_ubuntu_tray.py` · `tests/pi-web-start-rotation.sh` · `tests/cli-wrappers.sh` | 43 pass · 36 OK · 99 passed · 47 passed |

**The owned-acceptance pin chain.** Refreshed with the integrator's tools and never by hand: `regen.py installer
--write` (moves `INSTALLER` and `SOURCE_LOCK_SHA`), then `regen.py chain --write` with the classification left at
`DRAFT_SOURCE_ONLY`, then check mode. 74 installer rows; from 0.2.29 the row of
`rootfs/pi-web/combined-0.26.1.adapter.patch` is added and the rows of `VERSION`, `install.sh`, `lib/pins.sh` and
`rootfs/bin/pi-web-start.sh` move. 38 component rows. Check mode finds nothing to change.

Not run here: a Mac, WSL2, a real upgrade from 0.2.29, a running Pi Web of this kit with a new conversation.

## 0.2.29: access from other devices behind tailscale serve, the honest remote status, the GNOME tray icon box

The source changes of this release were made and run in CI on draft pull request 49 (`747ff88`) and draft pull request
50 (`4e8dae7`, `7a7fc61`, `b76ad78`), merged into 49 (`225938a`); the commit that makes it 0.2.29 changes `VERSION`, the
documents and the pin chain only. The CI runs of the final head are recorded in the pull request.

CI on `225938a` (before the commit that makes it 0.2.29): 13 checks pass and 2 fail on purpose because the source is a
draft (`owned-ubuntu-acceptance` run 52658025447: `HOLD: prepare: DRAFT_AUTHORITY_NOT_REVIEWED`; `deployment-ci` run
52658025506, `recovery-and-plugin`: only `test_the_review_record_says_what_the_label_says`, the review page still
carried the acceptance of 0.2.28). Passing: the macOS full installer, menu bar app and AI accounts on arm64 and x64 (run
52658025415, `tests/macos-tray-live.sh` 1b: 401 without and 200 with the password behind a holder of the port, `remote
status` naming the holder, the ts.net Host through a stand-in at the Tailscale app's CLI path), the Ubuntu tray on 22.04
and 24.04 and the GNOME live job with `tests/test_ubuntu_tray_gnome_icon.py` (run 52658025475), the Windows tray build
and WSL2 (run 52658025413), `ai-accounts` with `tests/remote-access-live.mjs` on the real Pi Web 0.25.0 (a ts.net Host
with access on 307 / 401 / 200, with access off 403) and the upgrade rehearsal.

The ts.net 403 was first reproduced in CI before the fix (pull request 50, `4e8dae7`, deployment-ci run 52532298186: a
ts.net Host 403 with access on and off, a tailnet IP Host 307 / 401 with access on and 200 with access off), and the
same requests on the macOS runners gave 403 on arm64 and x64.

On one Linux x64 host (a container on a shared machine with a load average of 30 to 40: Node 22, a temporary `TMPDIR`),
every suite alone under a memory, time, process and file-size guard (6 GiB, 50 minutes, 384 processes, 300 MiB per
file), on this commit:

| What | Result |
|---|---|
| `python3 -B tests/test_owned_ci_authority.py` | 80 run: 1 fail on purpose (`test_the_review_page_is_about_the_release_that_version_names`: the review page has no owner acceptance for 0.2.29) and 1 error from the guard (`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read`, `EFBIG` under the 300 MiB file limit), as for 0.2.27 |
| `python3 -B tests/test_owned_native_acceptance.py` | 46 OK |
| `bash tests/desktop-controls.sh` | 148 passed, 3 failed, twice, a different 3 each time (first run: the port held by section A's listener, which lives 120 s, was free again by the time section C asked for it, and two checks of section D followed from the moved port; second run, 607 s: three start checks of section D under load). The same file passed in CI on `225938a` and locally on `b76ad78` (151 passed, 0 failed); nothing it runs changed in this commit. |

**The owned-acceptance pin chain.** Refreshed with the integrator's tools and never by hand: `regen.py installer
--write` (73 installer rows, 1 changed: `VERSION`; moves `INSTALLER` and `SOURCE_LOCK_SHA`), then `regen.py chain
--write` with the classification left at `DRAFT_SOURCE_ONLY` (38 component rows), then check mode: nothing to change.
From 0.2.28 the installer rows of `VERSION`, `rootfs/bin/pi-agent`, `rootfs/bin/pi-agent-settings.sh` and
`rootfs/bin/pi-web-start.sh` move.

Not run here: a Mac, WSL2, a real upgrade from 0.2.28, a real `tailscale serve`, a person's Ubuntu desktop.

## 0.2.28: the macOS menu bar app, the Windows tray and the Ubuntu tray (the combined candidate)

The two parts were built and reviewed in their own pull requests (42 and 43); their records follow unchanged. The
combined candidate and its runs are recorded under "The combined candidate" below; part 3, the Ubuntu tray, built on the
candidate in its own pull request, under "Part 3" at the end of this section.

### Part 1: the macOS menu bar app (Pi Agent.app, pull request 42)

The app needs macOS: it is built and run only on GitHub's macOS runners (job "Menu bar app" of `macos-installer.yml`,
macos-15 arm64 and macos-15-intel x64), from the pull request head. On the Linux integrator host only the source checks
of `tests/macos-tray.sh` and the suites below run (a container on a shared machine, every suite under a memory, time,
process and file-size guard).

| What | Result |
|---|---|
| `bash tests/macos-tray.sh` on Linux (source checks only: the strings tables have exactly the keys of the sources, Taiwan terms, no updater or server code of upstream's app, the MIT notice, no PlistBuddy/launchctl/settings writes) | 7 passed, the app part skipped (needs macOS) |
| `test_owned_ci_authority.py` · `test_owned_native_acceptance.py` · `desktop-controls.sh` · `cli-wrappers.sh` · `omnigent-pin-consistency.sh` | 80 run: the review page's owner-acceptance test fails on purpose and the guard's `EFBIG` error, as for 0.2.27 · 46 OK · 101 · 47 · 13 |

On GitHub's runners (pull request 42), the job "Menu bar app" on macos-15 (arm64) and macos-15-intel (x64):

| Run | What it found |
|---|---|
| 52056250868 | build (swiftc) and `tests/macos-tray.sh` against the stand-in pass on arm64 (21 checks, Open at Login `notFound` -> `enabled` -> `notRegistered`); the live selftest stopped after three checks: its screenshot of the open menu waited on the main thread that the menu's tracking loop held. Menu screenshots moved to a separate copy of the app (`--screenshot-menu`). |
| 52060241707 | arm64: Open Pi Web opened Safari on Pi Web, Port… moved Pi Web, LaunchServices open, reopen and one instance pass; then **`pi-agent restart` exited 5** ("Bootstrap failed: 5: Input/output error") and the next `--restart`s exited 3 ("Boot-out failed: 3: No such process"): Pi Web stayed stopped. Fixed in `rootfs/bin/pi-agent` (macOS restart waits for launchd); the job starts the install with `launchctl load -w` as a user's install runs. |
| 52062573191 | arm64 and x64: every menu item and check passes, the network side included (access on: `/` 307 to `/login`, `/api/home` 401, 200 with the password, from the runner's own network address; off: refused), then two new chats and the settings tabs with no dependency warning; the pkg (Full installer jobs, `tests/build-macos-pkg.sh`) carries the app. Only `pi-agent update-check` failed: GitHub's API refused the runner's unauthenticated call (exit 1 in 121 ms). The job now gives the menu's update check the answer GitHub gave the run's token (`PI_AGENT_UPDATE_URL=file://...`). |
| 52065553846 | x64: stand-in 21 passed, real install 22 passed (`tray-live.json` pass), new chats PASS; only the cleanup step failed (`rm -rf` of the install while processes it started under `load -w` still wrote there). The cleanup now stops those first and never fails the job. arm64 was cancelled while still queued (the Windows tray pull request held the macOS runners); the head after this record reruns both. |
### Part 2: the Windows tray for Pi Agent on WSL2 (pull request 43)

On GitHub's runners, `.github/workflows/windows-tray.yml` on the code of this part (run `52062880802`, commit
`fbe8b75`, after the non-author review of `128192f`; the record commit after it changes only this file, the review page
and the pin chain, and the pull request runs the workflow again on its head):

| What | Result |
|---|---|
| build on `windows-latest`: `dotnet build windows/tray/PiAgentTray.csproj -c Release -p:Version=0.2.28`, warnings are errors | exe `Pi Agent Tray.exe`, 97792 bytes, file version 0.2.28.0, target framework read back `.NETFramework,Version=v4.8`, PE `ILOnly` (AnyCPU) |
| `windows-2025`, WSL 2 (kernel `6.18.58.1-microsoft-standard-WSL2`), Ubuntu 24.04 with systemd as PID 1, user `piuser` with linger; `./install.sh` of this commit inside WSL, every stage | kit 0.2.28, Pi Web 0.25.0 built from source (the v0.2.27 artifact's receipt names 0.2.27), Omnigent plugin 0.3.51-antigravity.0, Agent Connect 0.1.34-antigravity.0 |
| `Pi Agent Tray.exe --selftest` (21 steps, 151 s): the two string tables; the distribution Running; the keepalive in the tray's kill-on-close job (`IsProcessInJob`); `pi-agent url`; Pi Web answering from Windows at `http://localhost:30141`; `pi-agent status` active; Open Pi Web (ShellExecute); remote access shown as unavailable with the kit's WSL2 reason and `off`; restart (service `MainPID` changed, answering again); stop (port closed) and start; **a stop and a start made outside the tray** (`pi-agent` in a `wsl.exe` of its own), each shown by the tray's status read (menu "Pi Web is not answering", Start enabled, state file `reachable: false`; then running again, Start greyed); port 30142 and back (the old port closed); **a port change to 30142 and back made outside the tray**, followed by the status read, Open and the state file; `update-check --json` (installed 0.2.28, newest 0.2.27, no update); Start at Login written as `"…\Pi Agent Tray.exe" --login`, read back, removed and put back exactly as found; the journal copied; Quit ends the keepalive `wsl.exe` | 21 of 21 pass |
| the Windows default browser (Edge) after the tray's start and after a second start of the tray | an `msedge.exe` with `http://localhost:30141/` on its command line each time; the second tray exits 0 within 30 s and the first keeps running |
| keepalive control: the install's holder stopped, `wsl --terminate`, one short command, then nothing | the distribution `Stopped` after 16 s |
| with the tray (started while the distribution was stopped) | it started the distribution and Pi Web answered after 14 s; 150 s of samples every 15-17 s: always `Running`, Pi Web always answering; the keepalive joined the job before it ran (created suspended) |
| the running tray, its 30 s status timer, while `pi-agent` in a separate `wsl.exe` stops Pi Web, starts it, moves it to port 30142 and back | the tray's state file showed Pi Web down after 36 s, answering after 22 s, the address `http://localhost:30142` after 30 s and `http://localhost:30141` again after 28 s |
| `pi-agent autostart off`, then `wsl --shutdown` while the tray runs | `Running` again after 7 s (keepalive start 2, in the job); systemd did not start Pi Web, the tray did (`the keepalive started again; checking Pi Web`, then `pi-agent start: exit 0` in its log after its 45 s wait), Pi Web answering 58 s later; autostart turned on again after |
| the tray killed with `Stop-Process -Force` (no Quit) | its keepalive `wsl.exe` gone within 1 s (the job closed by Windows), the distribution `Stopped` 15 s later |
| two new chats from Playwright's Chromium on Windows at the tray's address (`.github/e2e-newchat`, the mock model inside WSL) | both answered; Omnigent, Agent Connect and AI 帳號 settings tabs rendered; dependency warning in page / console / logs 0 / 0 / 0 |
| `--screenshots`, Traditional Chinese and English | the menu and the restart, remote-access, port and update dialogs drawn on the runner's desktop (in the run's `tray-wsl2` artifact) |

Earlier runs of this part: `52055282565` (VERSION still 0.2.27) passed every step up to `wsl --shutdown`, where the tray
had started the keepalive again but its state file still showed the old one: the state file now follows every start of
the keepalive. It also opened `http://127.0.0.1:` after a start when `localhost` answered a moment later; the tray now
waits 10 s for `localhost` before it settles on `127.0.0.1`. `52056814451` (`f6fbe75`) and `52058395760` (`128192f`)
passed with 17 self-test steps; the non-author review of `128192f` then found that the tray read the status only once
(a stop or a port change made in a terminal did not show), which `fbe8b75` fixes and this record tests. In run
`52062880777` of `fbe8b75` the macOS `Full installer / x64` job failed in `tests/cli-wrappers.sh` (`8: Bad file
descriptor` in its "stderr on a pipe that nobody reads" setup), a file this part does not change; arm64 passed.

Locally (one Linux x64 container, under the memory, time, process and file-size guard): `python3 -B
tests/test_owned_native_acceptance.py` 46 OK; `python3 -B tests/test_owned_ci_authority.py` 80 run: 1 fail on purpose
(the review page has no owner acceptance for 0.2.28) and 1 error from the guard
(`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read`, `EFBIG` under the 300 MiB file limit), as for
0.2.27. Nothing of the tray can be built or run on Linux.

**The owned-acceptance pin chain.** `regen.py installer --write` (70 installer rows, 1 changed: `VERSION`), `regen.py
chain --classification DRAFT_SOURCE_ONLY --write` (38 component rows; the review page, this file, the controller and
the driver moved), then check mode: nothing to change.

Not run: a real Windows 10 or 11 PC, the menu clicked by a person, SmartScreen, Start at Login across a real sign-in or
restart, sleep and resume, ARM64, a Claude Code or Codex login through the localhost callback, a signed exe.

### The combined candidate (branch `release/0.2.28-candidate`)

Pull request 42 (head `40ed4a7`) and pull request 43 (head `521e69a`) merged onto `main` (`0dc4914`) with merge commits,
the conflicts of `VERSION`, this file, the release notes, the review page, `README.md` and the pin chain resolved by
hand, then the minors of the non-author review of pull request 42 fixed:

- the menu reads the status off the main thread (when it opens, every 30 s, after each change; 5 s per command, `lsof`
  too), so a `pi-agent` that hangs cannot freeze it; `tests/macos-tray.sh` adds a stand-in whose `url` and `status`
  hang (the menu opens in under 500 ms on the main thread while the read runs; both commands stopped after 5 s), and
  `--selftest` opens the menu five times, each under 500 ms;
- `pi-agent status` on macOS matches the label exactly (section J of `tests/desktop-controls.sh`);
- `pi-agent restart` on the ephemeral launchd path in CI too (`tests/macos-launchd-restart.sh`, three restarts, a step
  of the job "Menu bar app"), besides the user's path that the app's own restarts take; section J checks both paths
  against a stand-in launchctl that keeps a booted-out job for a moment;
- the screenshot after Open Pi Web is taken only once a browser window's title is Pi Web's and that window, below its
  toolbar, is no longer blank (at least 5 % of the sampled pixels not white);
- docs/MACOS-MENU-BAR-APP.md says why the test hooks stay in the shipped app and why that is safe.

Locally (the Linux x64 container, every suite alone under the memory, time, process and file-size guard; on the
candidate with its pin chain):

| What | Result |
|---|---|
| `bash tests/desktop-controls.sh` | 107 passed (section J: 6 new), 1 SKIP (no `desktop-file-validate`) |
| section J against the `pi-agent` of v0.2.27 (negative control) | 5 of its 6 checks fail: the session-home and menu bar app lines printed by `status` (loaded and not), restart without the wait on both paths, the failed bootout ending the restart |
| `bash tests/macos-tray.sh` (Linux: source checks only) | 7 passed, the app part skipped (needs macOS) |
| `python3 -B tests/test_owned_ci_authority.py` | 80 run: 1 fail on purpose (the review page has no owner acceptance for 0.2.28) and 1 error from the guard (`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read`, `EFBIG` under the 300 MiB file limit), as for 0.2.27 |
| `python3 -B tests/test_owned_native_acceptance.py` · `cli-wrappers.sh` · `omnigent-pin-consistency.sh` · `installer-rerun.sh` · `test_release_packages.py` | 46 OK · 47 · 13 · 30 (1 SKIP, no uv 0.12.10) · 7 OK |

**The owned-acceptance pin chain.** `regen.py installer --write` (70 installer rows; against the merged lock only
`rootfs/bin/pi-agent` moved), `regen.py chain --classification DRAFT_SOURCE_ONLY --write` (38 component rows), then
check mode: nothing to change.

On GitHub's runners, the first head of the candidate (`739f0f4`, pull request 44):

| Run | Result |
|---|---|
| macOS `52081337009`, "Menu bar app" arm64 and x64 | pass. Stand-in 22 of 22 each, among them the hung `pi-agent`: the menu opened in 14 ms on the main thread while the read ran, `url` and `status` stopped after 5072 and 5008 ms, the state shown after 10172 ms (x64). Ephemeral restarts 3 of 3 each: exit 0 in 478-609 ms, a new Pi Web process answering 5.5-9.3 s later, no "Bootstrap failed". **The comparison, stop and start at once, failed on x64 with "Bootstrap failed: 5: Input/output error"** (on arm64 it got through), which is the race the fix waits out. Live 58 of 58 each; the menu opened in 7-13 ms (5 times); two new chats with no warning |
| the same run, Full installer and AI accounts | arm64 both pass; x64 still running when this was written |
| Windows tray `52081337008` | build and WSL2 job pass |
| deployment-ci `52081337000` | `ai-accounts` and `upgrade-rehearsal` pass; `recovery-and-plugin` fails only `test_the_review_page_is_about_the_release_that_version_names`, its last step (no owner acceptance; expected) |
| owned Ubuntu `52081337047` | `HOLD: prepare: DRAFT_AUTHORITY_NOT_REVIEWED` (expected) |

In that run the screenshot after Open Pi Web was taken as soon as Safari's title was "Pi Web" (9 s and 16 s), and the
page below the toolbar was still blank: the server's HTML carries the title before the page draws. The selftest now
also waits until that window is no longer blank (at least 5 % of the sampled pixels below the toolbar not white). The
second head (`b7e5c67`) had macOS `Full installer / x64` (run `52085568424`) fail in `tests/cli-wrappers.sh`, as in
runs `52062880777` and `52065109472` of pull request 43: "line 186: .../pipe: Interrupted system call", then "8: Bad
file descriptor" for the three "stderr on a pipe that nobody reads" checks. Its reader of the FIFO exited at once, and
on macOS that child's SIGCHLD could interrupt the open for writing, so fd 8 was never opened. The reader now stays until
that open is done and is then stopped; locally 47 of 47 four times. On the third head (`01db953`, run `52087146087`)
`cli-wrappers.sh` passed on x64; `Full installer / x64` failed in the `paseo` stage on `npm error network read
ETIMEDOUT` (the runner's network), and both "Menu bar app" jobs failed only the new check: the window probe
(`screencapture -l` of Safari's window) gave no picture in 90 s, while the full-screen screenshot taken after that wait
shows Pi Web drawn (sidebar, Get Started). The probe now reads Safari's window region from a full-screen capture, the
way the other screenshots are taken, through an RGBA buffer of known layout, and records why when it cannot. On the
fourth head (`74e331a`, run `52091539342`) that record said why: `screencapture` exited 0 forty times but no picture
could be read at the probe's path, `.window-probe.png` in the evidence folder, where the screenshots with plain names
are written fine. The leading dot is the one difference (and very likely why the `-l` probe of the third head gave
nothing too); the probe's picture is now `probe-window.png`, removed after each look. The runs of the head after this
record are listed in pull request 44. Not run: a Mac or a Windows PC of a person, signed
builds of either app.

**The minors of the candidate's non-author review** (on `b277df4`, fixed after it):

- minor 1: a status command that ran out of time was stopped alone, and what it had started (a `launchctl` or `curl`
  that hangs) could outlive it. `Kit.run` and the `lsof` of `RemoteAccess.listening` now start the command in a process
  group of its own (`macos/tray/spawn.swift`, `posix_spawn` with `POSIX_SPAWN_SETPGROUP`; Foundation's `Process` cannot
  choose the group); after the time limit the group gets SIGTERM and, after a 2 s grace, SIGKILL. In
  `tests/macos-tray.sh` section 4 the hung stand-in's `url` and `status` each first start two `sleep`s, one deaf to
  SIGTERM; a new check requires all four gone after the snapshot (before the fix all four stayed). The same logic
  simulated on Linux (a process group, SIGTERM, grace, SIGKILL against the stand-in's hang branch): the child deaf to
  SIGTERM is alive after the grace and gone after SIGKILL.
- minor 2: while a change runs, the 30 s timer and opening the menu start no status read (the change reads the state
  itself when its command is done).
- minor 3: the tray exe was not reproducible (the same `windows/` built as `a5edf37f...` on `b277df4` and `222c33e8...`
  on `521e69a`): the SDK's Source Link put the commit into the product version and a checkout-dependent PDB id into the
  exe. `PiAgentTray.csproj` now compiles deterministically with no commit in any version, no PDB and mapped paths;
  `windows-tray.yml` builds the exe again from a copy in another folder without `.git`, fails when the bytes differ,
  checks that the product version is exactly `VERSION`, and writes both SHA-256 to the job summary and
  `REPRODUCIBLE.txt`.
- docs: 0.2.28 ships the tray unsigned (the repository owner's decision of 2026-12-27), with SmartScreen's More info →
  Run anyway in WSL2.md, the release notes and the README; a real Windows PC is not tested for 0.2.28 and the items are
  listed (SmartScreen, Start at Login across a sign-in, a restart, sleep and resume, ARM64, the localhost OAuth
  callback).

### Part 3: the Ubuntu tray (branch `feat/0.2.28-ubuntu-tray`, draft pull request into the candidate)

`linux/tray/pi-agent-tray`, `pi-agent tray`, the tray's desktop entries and the wire stage (docs/DESKTOP-CONTROLS.md,
"Ubuntu tray"). The GTK front needs `python3-gi` and an X server: on the Linux integrator host (Debian 12 in a container,
no `python3-gi`, no `desktop-file-validate`, another Pi Web on 127.0.0.1:30141) only the parts without GTK run, every
suite alone under the memory, time, process and file-size guard; everything else on GitHub's runners.

| What | Result |
|---|---|
| `python3 -B tests/test_ubuntu_tray.py` (the words and Taiwan terms, ports, passwords, systemd states and the status line, `update-check` JSON, the socket tables, the command's environment without `PI_WEB_PASSWORD`/`PI_WEB_HOSTNAME`/`PI_WEB_PORT`/`PI_CODING_AGENT_DIR`, which install, the stand-in rule, a timed-out command stopped with its process group and nothing else, `open` left running, every menu item against a stand-in `pi-agent` in the `--selftest` order with exactly its commands, a hung `pi-agent`, busy, cancelled dialogs, a readable answers file refused, the update badge, Quit, the lock) | 31 OK |
| `bash tests/ubuntu-tray.sh` (A: the above; B: `pi-agent desktop` and `pi-agent tray login` with the tray in the install; C: the wire stage on linux / wsl / macos and from a partial source tree, the icons and their generator; D: skipped here, no GTK) | 34 passed, 4 SKIP (no `desktop-file-validate`), D skipped |
| `bash tests/pi-web-start-rotation.sh` (its `install.sh wire` runs from a copy of `install.sh`, `lib` and `rootfs` only) | 99 passed |
| `bash tests/desktop-controls.sh` (the 0.2.26 controls with the changed `pi-agent`) | 107 passed, 1 SKIP (no `desktop-file-validate`) |
| `python3 -B tests/test_owned_native_acceptance.py` (installer inputs 73: the three files of `linux/tray/`) | 46 OK |
| `python3 -B tests/test_owned_ci_authority.py` | 80 run: 1 fail on purpose (the review page has no owner acceptance for 0.2.28) and 1 error from the guard (`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read`, `EFBIG` under the 300 MiB file limit), as before |

On GitHub's runners, `.github/workflows/ubuntu-tray.yml`, job "Tray on ubuntu-24.04" (Python 3.12, xfce4-panel 4.18
with its systray plugin as the StatusNotifier host) and "Tray on ubuntu-22.04" (Python 3.10, xfce4-panel 4.16 with
`xfce4-statusnotifier-plugin` 0.2.3); the branch ran the workflow on each push before the pull request was opened:

| Run (commit) | What it found |
|---|---|
| `52158766133` (`7ebe674`) | 24.04: offline 43 of 43; the kit of the commit installed with `./install.sh` (every stage, `PI_AGENT_DESKTOP=install`: both desktop entries written); the tray's `--selftest` against the install 40 of 40 (Pi Web over 127.0.0.1 after each change, the network side by curl); the indicator over D-Bus 44 of 47; two new chats with no warning PASS. The three failures were the test's: with the self-test's password still usable the menu rightly asked for none (the old expectation), Pi Web's throttle answered 429 to the old password, and a unit that failed after `pi-agent stop` (Node exits 143 on SIGTERM) showed "does not answer" where "stopped" is right (fixed in the tray). 22.04: `desktop-file-validate` 0.26 refused `Version=1.5` (the entries now say 1.4). The panel drew no icon: no SVG loader on the runner (`librsvg2-common` added) |
| `52160199660` (`32c601b`) | both green: offline 43 of 43, `--selftest` 40 of 40, D-Bus 48 of 48, new chats PASS on each. The screenshots showed the icon on 22.04 with the update badge, and none on 24.04 |
| `52161420961` (`c7bf3a1`) | icons by absolute path: neither panel drew one (the new check "the icon is drawn there" failed 3 times on each); back to names in `IconThemePath`, the badge by an icon swap instead of an attention icon, icon themes on the runner |
| `52162506462` (`7f4e1df`), `52163572904` (`9ec8a22`) | still no icon in either panel; everything else passed. A probe (a throwaway indicator showing an SVG and a PNG, each by name in an icon folder and by absolute path) found 22.04 drawing only the PNGs and 24.04 drawing nothing, xfce4-panel 4.18 logging "Finishing on error" for every item |
| `52165100482` (`8237eb6`) | **both green, the icon drawn**: the tray's icons are PNG now (`scripts/make-tray-icons.py`, no SVG loader needed), and the panel's test configuration no longer sets `dark-mode`; with that the probe drew all five forms on both runners, SVG too, so which difference had hidden the icon in the earlier runs was not isolated. Offline 44 of 44 each; `--selftest` against the install 40 of 40 each; over D-Bus 51 of 51 each (the item registered with the panel's StatusNotifierWatcher, Id `pi-agent-tray`, category ApplicationStatus, our icon in the install's folder, no attention icon; the menu in order; Open Pi Web, Port… to 30156 and back to 30141 with the page reopened at the new address, Restart with "Working…" and the changing items greyed out while it ran and a new Pi Web process after, access from other devices on (password asked because the install had none; 307 to `/login`, 401, 200 with the password from the runner's addresses; one Copy line per address, the clipboard holds it), Change Password… (new taken, old refused), off (nothing answers from the network side), Start Tray at Login on and off (the autostart entry, `desktop-file-validate`), Check for Updates… (GitHub's answer for the run's token), Show Pi Web Log (the journal copied 0600), Pi Agent VERSION (the releases page), `pi-agent stop` in a terminal shown within the 30 s read and Start from the menu, a second tray only opens Pi Web, Quit leaves Pi Web active and answering; the same menu in Chinese); two new chats and the settings tabs with no dependency warning (page / console / logs 0 / 0 / 0) on each |

Screenshots of that run (artifacts `tray-ubuntu-ubuntu-24.04` and `tray-ubuntu-ubuntu-22.04`): `panel-en.png`,
`panel-en-remote-on.png`, `panel-zh-Hant.png` (the π in the panel), `menu-en.png`, `menu-en-remote-on.png` (the switch on, a
Copy line, Change Password…), `menu-zh-Hant.png` (the menu as the panel draws it, opened by a click on the icon),
`menu-gtk-*.png` (as GTK draws it, `--screenshot-menu`), `after-open-pi-web.png` (Pi Web in the browser that Open Pi Web
started), `probe-*.png`.

**The owned-acceptance pin chain.** `regen.py installer --add linux/tray/pi-agent-tray --add linux/tray/pi-agent-tray.png
--add linux/tray/pi-agent-tray-update.png --write` from the candidate's lock (73 rows; `install.sh` and
`rootfs/bin/pi-agent` moved), `regen.py chain --classification DRAFT_SOURCE_ONLY --write` (38 component rows), then check
mode: nothing to change. The pull request runs every workflow again on its head.

On the pull request's first head (`4e59f30`): Ubuntu tray run `52166588842` green on both runners (offline 44, self-test
40, D-Bus 51, new chats PASS; the evidence of this record); deployment-ci `52166588854` failed in
`tests/pi-web-start-rotation.sh` (3 checks): its `install.sh wire` runs from a partial copy without `linux/`, and the new
wire step stopped on the missing tray. `wire_linux_tray` now skips a tree without it, as the wire loop skips a missing
script (a new check in `tests/ubuntu-tray.sh`); the head after it runs every workflow again.

**Correction by the non-author review (head `e75135a`).** "No dependency warning" holds on 24.04 only. On every 22.04
run (`52165100482`, `52166588842`, `52168589516`) the screenshot `newchat/05-settings-Omnigent.png` shows Settings →
Omnigent with "上一個 Omnigent 步驟因錯誤而中止" and `DEPENDENCIES_MISSING`; the new-chat check read that tab before it had
loaded (75 characters) and so counted 0. The cause is the kit on 22.04, not the tray, confirmed by the plugin's own state
in the follow-up run `52173388421` (`omnigent-state.txt` on 22.04: issue `DEPENDENCIES_MISSING`, every detail the
requirement "tmux >=3.3", the runner's tmux 3.2a; 24.04 with tmux 3.4 has no issue): the Omnigent plugin wants tmux
3.3 or later for the native engines (`installer.mjs` of plugin 0.3.51) and Ubuntu 22.04 ships 3.2a. A new step of the
workflow now writes the plugin's own state (phase, issue, details, the runner's tmux) to `omnigent-state.txt` and the
summary, accepts `DEPENDENCIES_MISSING` only when every detail is the tmux requirement on a tmux older than 3.3, and fails
on any other Omnigent issue. The two new chats themselves (Pi through the mock model) answer on both runners. Also new:
`test_turning_access_on_with_a_saved_password_still_asks_first` (with a usable saved password the warning dialog still
comes first; without it a mutant that skipped that dialog passed every test).

**The GNOME live test of the independent tester (run `52181273351`, control `52185005207`).** GNOME Shell 46 in the Ubuntu
session on a runner, every tray function passed (59 of 61), and it found three things, fixed on head `79b1e9a`:

- Ubuntu Desktop 22.04 and 24.04 do not ship `gir1.2-ayatanaappindicator3-0.1` (it is in neither desktop image's package
  list; `apt-get install -s ubuntu-desktop` does not pull it in), while DESKTOP-CONTROLS.md said they did. Now
  `install.sh` prints the one-line `sudo apt install …` of what is missing (and again at its end), `pi-agent tray deps`
  installs it through `pkexec` (never `sudo`), and the tray started without it shows the command and an Install
  Packages… button that runs `pi-agent tray deps` and then starts the tray; the docs say the package must be installed.
- GNOME Shell's AppIndicator extension draws no check marks (a plain GTK check item showed none either): the two switches
  now say their state in words, "Allow Access from Other Devices: On / Off", "Start Tray at Login: On / Off"
  (「允許其他裝置存取：開／關」「登入時啟動托盤：開／關」), and are still check items.
- From 0.2.26: `install.sh` wrote the unit into `~/.config/systemd/user` and `pi-agent port` edited
  `$XDG_CONFIG_HOME/systemd/user`; with `XDG_CONFIG_HOME` set, the port was saved, the unit was not, and Pi Web restarted
  on the old port without a word. Both now use `pa_set_systemd_user_dir` (the folder the `systemd --user` manager reads),
  `pi-agent port` edits the unit systemd loaded, and `pi-agent port N --restart` waits until Pi Web answers on N and exits
  1 otherwise. `tests/desktop-controls.sh` A2 (a stand-in manager with `XDG_CONFIG_HOME`): 7 new checks, all failing on
  the code before the fix.

Also from the review: the port dialog checks "in use" off the main thread (the dialog stays drawn; a unit test fails when
the probe runs on the main thread), and a desktop entry that cannot be written leaves no `.tmp.<pid>` file (tested with
`ulimit -f 0`). Locally, every suite alone under the guard: `tests/test_ubuntu_tray.py` 36 OK, `tests/ubuntu-tray.sh` 43
passed (D skipped, no GTK), `tests/desktop-controls.sh` 115 passed, `tests/pi-web-start-rotation.sh` 99 passed,
`tests/test_owned_native_acceptance.py` 46 OK, `tests/test_owned_ci_authority.py` the expected review-page failure and
the guard's `EFBIG` error only. Pin chain: `regen.py installer --write` (73 rows; `install.sh`, `linux/tray/pi-agent-tray`,
`rootfs/bin/pi-agent`, `rootfs/bin/pi-agent-settings.sh` moved) and `regen.py chain --classification DRAFT_SOURCE_ONLY
--write`, then check mode: nothing to change.

**The new job "GNOME live on ubuntu-24.04"** (`tests/ubuntu-tray-gnome-live.py`, the tester's harness made permanent):
GNOME Shell 46 + `gnome-session --session=ubuntu` under `systemd --user` on Xvfb, `ubuntu-appindicators` 58, a user
`tester` without sudo, the packages of Ubuntu Desktop without `gir1.2-ayatanaappindicator3-0.1` (checked not installed
first). `pkexec` is real; the password is not typed: a polkit rule (`/etc/polkit-1/rules.d/49-pi-agent-tray-ci.rules`)
answers yes for `tester`, `org.freedesktop.policykit.exec` and `/usr/bin/apt-get` only. Run `52190519585` (head
`39181ce`, the workflow fix after `79b1e9a`, whose first try stopped at copying that rule): **80 of 80** -- install.sh
prints `sudo apt install gir1.2-ayatanaappindicator3-0.1` and `pi-agent tray deps` (and again after "done:"); the tray
from Activities shows the dialog with the command and Install Packages…; Return chose it, `pi-agent tray deps` installed
the package through `pkexec` in 4 s and the tray started by itself (one copy, its StatusNotifier item, the π in the top
bar); both switches read back as "...: Off" / "...: On" over dbusmenu and in the menu GNOME Shell draws (OCR) after each
change; every item clicked with the mouse (Open Pi Web in Chrome, Restart, Show Pi Web Log in the text editor, access
on with the password typed twice, Copy address, Change Password, access off, Port 30141 → 30155, Start Tray at Login on,
the releases page, Check for Updates); log out with Pi Web still answering, log in with the tray back by itself
(`--login`), Start Tray at Login off and no tray at the next login, Port back to 30141, `pi-agent stop` in a terminal
followed by the menu, Start Pi Web, Quit with Pi Web still active; the menu in Traditional Chinese (允許其他裝置存取：關,
登入時啟動托盤：關). Then two new chats and the settings tabs with no warning (PASS). The xfce jobs of the same run: 24.04
and 22.04 each offline 54 of 54, `--selftest` 43 of 43, D-Bus 51 of 51, new chats PASS (22.04 Settings → Omnigent: the
known tmux 3.2a `DEPENDENCIES_MISSING`). On `79b1e9a`: Windows tray `52189205230` and macOS `52189205224` (6 jobs)
success, deployment-ci `52189205218` only the expected review-page test.

**Non-author review of head `ebc8ce8`.** Every fix above checked in the code; the pins regenerate identically (`regen.py installer` and `chain --classification DRAFT_SOURCE_ONLY`: nothing to change). Mutants under the guard: the package allow-list of `tray deps` opened, `pa_set_systemd_user_dir` back to `~/.config`, no `wait_for_port`, the port probe on the main thread: each fails a test. One survived: `write_service_port` returning 0 when systemd has `pi-web.service` but no file of it (only `--restart` was tested, where `wait_for_port` fails anyway); `tests/desktop-controls.sh` now checks `pi-agent port N` without `--restart` there too (exit 1). Hardened: `pi-agent tray deps` runs `pkexec /usr/bin/apt-get` by its absolute path instead of the first `apt-get` on `PATH` (a folder of the user's such as `~/.local/bin` comes before `/usr/bin` and would get root once the password is typed); `tests/ubuntu-tray.sh` plants an `apt-get` earlier on `PATH` and checks pkexec never gets it.

Not run: a person at a real Ubuntu Desktop with a real login (display manager, the polkit password dialog typed into),
a Wayland session, KDE Plasma, the daily quiet update check across a real day (its badge is tested against the
stand-in).

## 0.2.27: Agent Connect 0.1.34-antigravity.0 and Omnigent plugin 0.3.51-antigravity.0 (no dependency warning in Pi Web)

On one Linux x64 host (a container on a shared machine: Node 22, `umask 022`, a temporary `HOME` and `TMPDIR`, no
`desktop-file-validate`, no `systemctl`, a program of the machine already on 127.0.0.1:30141), every suite alone under a
memory, time, process and file-size guard (6 GiB, 50 minutes, 384 processes, 300 MiB per file), on the change and its
pin chain (`DRAFT_SOURCE_ONLY`; the commit after it adds this record and refreezes the review files).

| What | Result |
|---|---|
| Pi SDK 1.11.0's `DefaultResourceLoader` (Pi Web 0.25.0's `node_modules`) and Pi Web's own startup notices, with the two vendored archives unpacked as the `wire` stage lays them out (each plugin's `node_modules` a link to Pi Web's) | 0 errors, 0 warnings, 0 notices; Omnigent plugin 4 tools, Agent Connect 5 |
| the same with the archives of v0.2.26 (0.3.50-antigravity.0, 0.1.33-antigravity.0) | 1 warning and 1 notice: "Host-provided extension packages must be declared in peerDependencies with a "*" range, not dependencies: @earendil-works/pi-coding-agent" (Agent Connect's `package.json`) |
| `tests/artifact-manifest.test.mjs` (two new tests: no host-provided package under a vendored package's dependencies, a Pi extension declares a Pi SDK peer; the check finds the 0.1.33-antigravity.0 shape) | 42 pass |
| the same test file against the tree of v0.2.26 (its archives and manifest, the paired-archive test set back to 0.1.33) | 1 fail: `woowtech-pi-paseo-0.1.33-antigravity.0.tgz lists dependencies.@earendil-works/pi-coding-agent` |
| `node tests/plugin-patch-coverage.mjs` (full history; 0.3.50-antigravity.0 read from v0.2.26) | 103 passed, 0 failed |
| `omnigent-pin-consistency.sh` · `test_release_packages.py` · `native-maintenance-consumers.test.py` · `test_local_resume.py` · `fetch-verify.sh` · `installer-rerun.sh` · `cli-wrappers.sh` · `pi-agent-doctor.test.mjs` · `disk-preflight.sh` | 13 · 7 OK · 9 OK · 38 OK · 15 · 30 · 47 · 49 · 141 |
| `model-options-hook.sh` · `intel-mac.sh` · `host-name.sh` · `omnigent-fresh-install.sh` · `desktop-controls.sh` · `macos-artifact-signing.py` | 66 · 27 · 205 (1 skip) · 29 · 101 (1 SKIP, no `desktop-file-validate`) · 10 OK |
| `python3 -B tests/test_owned_native_acceptance.py` | 46 OK |
| `python3 -B tests/test_owned_ci_authority.py` | 80 run: 1 fail on purpose (the review page has no owner acceptance for 0.2.27) and 1 error from the guard (`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read`, `EFBIG` under the 300 MiB file limit), as for 0.2.26 |

`installer-rerun.sh` and `macos-artifact-signing.py` failed first (2 checks of folder modes; one archive member) with a
`TMPDIR` whose folders carried the setgid bit; with that bit cleared both pass, as for 0.2.26 ("a `TMPDIR` that is not
setgid").

**The owned-acceptance pin chain.** Refreshed with the tools of the integrator and never by hand: `members.py` (the 46
installed Linux plugin members of 0.3.51-antigravity.0 after the three Linux overlays; 5 changed: `CHANGELOG.md`,
`README.md`, `integrations/pi-web/README.md`, `integrations/pi-web/combined.adapter-meta.json`, `package.json`), the
plugin identity and the two archive rows renamed, `regen.py installer --write` (moves `INSTALLER` and
`SOURCE_LOCK_SHA`), `regen.py chain --classification DRAFT_SOURCE_ONLY --write`, then check mode. 70 installer rows (10
changed: `VERSION`, `candidate-packages/manifest.json`, the two archives, `lib/pins.sh`, the four
`rootfs/bin/omnigent-plugin-*-patch.mjs`); 38 component rows. Check mode finds nothing to change. The identities after
the last refresh are in the report of this round: a hash binds this file.

Not run here: a Mac, WSL2, a real upgrade from 0.2.26, a running Pi Web of this kit with a new conversation.

## 0.2.26: desktop controls (port, access from other devices, update check) and the Linux applications-menu entry

On one Linux x64 host (a container on a shared machine: Node 22, `umask 022`, a `TMPDIR` that is not setgid, no `xz`,
no `desktop-file-validate`, no `systemctl`, and a program of the machine already listening on 127.0.0.1:30141), every
build, server and suite alone under a memory, time, process and file-size guard (6 GiB, 50 minutes, 384 processes,
300 MiB per file), on the change and its pin chain (`DRAFT_SOURCE_ONLY`; the commit after it adds this record and
refreezes the review files). Listeners on a non-loopback address only on random high ports, with throwaway passwords,
for seconds.

| What | Result |
|---|---|
| `tests/desktop-controls.sh` (new; stand-in systemctl, loginctl, openers and Pi Web; real node for the port probe and the preview helper) | 101 passed (sections A-I) after the review fixes, 1 SKIP (`desktop-file-validate` not installed here; CI installs it and sets `DESKTOP_FILE_VALIDATE_REQUIRED=1`) |
| the same test against the code of the first review round (`f87c3dc`: its `install.sh` and `rootfs/bin`, this round's tests) | 11 fail, each a review finding: a reinstall re-enabled autostart that was off (3), an inherited `PI_WEB_PORT` inside Pi Agent undid `pi-agent port` (3), `remote status` created a probe file in `.next` (1), `%` not written `%%` in `Exec=` (2), the Mac update text named a `.pkg` the release page does not carry (1), `0.25.0-rc.1` counted as 0.25.0 (1) |
| the same test against the installer of v0.2.25 (its `install.sh` and `lib/pins.sh` in a copy of this tree) | 20 fail, among them "upgrade keeps the port", the saved `PI_WEB_PORT`, the port of a unit from before 0.2.26, `RestartPreventExitStatus=75`, the early refusal of a bad `PI_WEB_PORT` |
| `tests/remote-access-live.mjs` (new) on the Pi Web 0.25.0 tree of the v0.2.25 release artifact | 3 of 3: remote on (listening only on `0.0.0.0`; the network address and 127.0.0.1 answer 307 to `/login`; login 401 wrong, 200 right; the session opens `/`, `/ai-accounts`; `/api/ai-accounts` and `/api/home` 401 without it, Basic `pi:` 200; the password in no log line), remote off (only `127.0.0.1`, the network address refused, a port saved with `pi-agent port N --no-restart` taken at the next start, the old one refused), a held port (exit 75, the message) |
| End to end in a temporary `HOME`/`PI_AGENT_HOME`: `./install.sh node fetch piweb shared` from the v0.2.25 tag with the released `piweb-0.25.0-linux-x64.tar.gz`, its own `wire service` with `PI_WEB_PORT` (stand-in systemctl), then this tree's `wire service` without `PI_WEB_PORT`, then real starts of `pi-web-start.sh` (through the Omnigent launcher; Agent Connect and Omnigent activation skipped) | the upgrade kept the port of the v0.2.25 unit (saved and in the new unit); `pi-agent port N` changed file and unit, Pi Web answered on N and not on the old port; a second start on the same port exit 75 "a Pi Web of this install already runs"; `pi-agent port 6000` exit 2; `remote password --stdin` mode 600; `remote on`: listening `0.0.0.0` only, network address 307 `/login`, `/ai-accounts` 307 `/login?next=...`, `/api/home` 401, login 401/200, cookie `/` and `/ai-accounts` 200, Basic 200; the password 0 times in the server log and the unit; `PI_WEB_PASSWORD` only in the launcher, `cli.mjs launch-web`, `pi-web.js` and `next-server`; `remote off`: `127.0.0.1` only, the network address refused (curl exit 7), loopback 200; `update-check` against GitHub: 0.2.25 up to date (`--json` too); `desktop install`/`remove` in the temporary home; every server's process group stopped and checked empty |
| `installer-rerun.sh` · `pi-web-start-rotation.sh` | 30/30 and 99/99 here, with 127.0.0.1:30141 taken on this machine: since the review fixes both give the service stage and the start a random free `PI_WEB_PORT` (before: 29/30 and 98/99, the busy-port warning and exit 75 on 30141) |
| `cli-wrappers.sh` · `omnigent-fresh-install.sh` · `pi-wrapper-session-home.sh` · `macos-launch.py` · `session-home-macos.sh` · `test_local_resume.py` · `disk-preflight.sh` · `pi-web-rotate-preview.test.mjs` · `pi-agent-doctor.test.mjs` · `artifact-manifest.test.mjs` | 47 · 29 · 12 · OK · SKIP (macOS only) · 38 OK · 141 · 56 · 49 · 40 |
| `python3 -B tests/test_owned_ci_authority.py` | 80 run: 1 fail on purpose (the review page has no owner acceptance for 0.2.26) and 1 error from the guard (`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read`, `EFBIG` under the 300 MiB file limit), as for 0.2.25 |
| `python3 -B tests/test_owned_native_acceptance.py` · custody · `test_owned_custody_*` · lifecycle · reaper | 46 OK · 45 OK · 66 OK · 21 OK · 23 OK |
| `host-name.sh` · `model-options-hook.sh` · `adopt-logins.sh` · `intel-mac.sh` · `omnigent-upgrade-report.sh` · `node-sha256.sh` · `claude-keychain-item.sh` · `ai-accounts*.test.mjs` | 201 · 66 · 39 · 27 · 44 · pass · 14 · 48 |
| `omnigent-agy-onboarding-patch.sh` · `omnigent-agy-model-switch-patch.sh` · `omnigent-agy-rpc-port-patch.sh` · `test_omnigent_model_options_patch.py` · `agy-session-helper.test.mjs` · `agy-wrapper-argv0.sh` · `native-maintenance-consumers.test.py` · `test_unshare_omnigent.py` · `macos-artifact-signing.py` · `test_release_packages.py` · `omnigent-pin-consistency.sh` · `plugin-patch-coverage.sh` | 82 · 89 · 119 · 50 OK (4 skipped) · 13 · 10 · 9 OK · 19 OK · 10 OK · 7 OK · pass · pass |
| `omnigent-agy-instructions-patch.sh` · `omnigent-apply-patches.sh` · `omnigent-patch-composition.sh` | fail here, **line for line the same failures on a worktree of v0.2.25** (no real Omnigent 0.23.0 environment on this host; CI builds it) |
| `resume-no-proc.sh` | not run: no Python with `httpx` and `yaml` here (CI installs them) |

**The owned-acceptance pin chain.** Refreshed with the tools of the integrator and never by hand (`regen.py installer
--add rootfs/bin/pi-agent-settings.sh --add rootfs/share/pi-agent/pi-agent.svg --write`, which moves the constants
`INSTALLER` and `SOURCE_LOCK_SHA`, then `regen.py chain --classification DRAFT_SOURCE_ONLY --write`, then check mode).
`members.py` was not needed: no bundled archive changed, so the plugin identity and the 46 installed plugin members stay.
70 installer rows (2 added, 7 changed: `VERSION`, `install.sh`, `lib/pins.sh`, `rootfs/bin/pi-agent`,
`rootfs/bin/pi-agent-session-home`, `rootfs/bin/pi-agent-session-home-macos`, `rootfs/bin/pi-web-start.sh`); 38 component
rows. Check mode finds nothing to change. The identities after the last refresh are in the report of this round: a hash
binds this file.

Not run here: a Mac, WSL2, an Ubuntu desktop session, a real `systemctl --user`, another device on a real network, an
Omnigent host or Agent Connect daemon while remote access is on.

## 0.2.25: Pi Web 0.25.0, Omnigent plugin 0.3.50-antigravity.0, Agent Connect 0.1.33-antigravity.0

On one Linux x64 host (Node 22, `umask 022`, a `TMPDIR` that is not setgid,
256 cores), every build, server and suite alone under a memory, time, process
and file-size guard (6 GiB, 50 minutes, 384 processes, 300 MiB per file), at
`714ecf9` (the change and its pin chain, `DRAFT_SOURCE_ONLY`; the commit after
it adds this record and refreezes the review files). The host has no `xz`; a
stand-in that does `xz -d` and `xz` with Python's `lzma` was put first on the
`PATH` of the build and of the suites that unpack Node.

| What | Result |
|---|---|
| The two plugin archives packed from the draft heads (`git archive`, `npm pack --ignore-scripts`, `umask 022`, npm 10.9.9, every `npm_config_*` unset, its own `HOME` and cache) | Omnigent plugin `de9cee9` -> `d8320317...`, its `combined.adapter.patch` `56e35da1...`; Agent Connect `cad9dfe` -> `d7d8009d...`, its `host/adapter.patch` `32bc3ffd...`; the same method gives `881b259a...` (0.3.49-antigravity.0) from `470f8f3` |
| The same packing from the squash merges on `main` (pi-paseo-plugin #36 -> `77f08b6`, pi-omnigent-plugin #48 -> `3f4dfb3`), vendored in place of the draft builds | Agent Connect `77f08b6` -> `d7d8009d...`, the same bytes as from `cad9dfe` (same tree `c1cad1d1`); Omnigent plugin `3f4dfb3` -> `1af76516...` (was `d8320317...`): of the packaged files only `CHANGELOG.md` and `integrations/pi-web/combined.adapter-meta.json` (`draftProvenance` names `77f08b6`) differ, `combined.adapter.patch` stays `56e35da1...`; the same method still gives `d8320317...` from `de9cee9`; pin chain recomputed with the integrator's tools, check mode shows no difference |
| `./install.sh node fetch piweb shared` in a temporary `HOME` and `PI_AGENT_HOME`, no service | rc 0, 157 s, peak 2.8 GiB: both patches apply to `167d493`, `npm ci` 777 packages, Next.js 16.5.1 build, every route the stage checks is there (`omnigent/page`, `paseo/setup/page`, `api/omnigent/route`, `ai-accounts/route`, `ai-accounts/[file]/route`, `api/ai-accounts/route`, `server/preview-props.json`), the four plugin patches apply to 0.3.50-antigravity.0, the CJK step logs "the installed Pi SDK already keeps U+3000 ..." (1 file), node-pty loads. Webpack's own cache could not write one file over the guard's 300 MiB (a warning; `.next/cache` is removed by the stage) |
| Sizes | dependencies with the dev ones 1055 MiB, `.next/cache` 472 MiB, the pruned tree 779 MiB (`node_modules` 704, `.next` 46), `piweb-0.25.0-linux-x64.tar.gz` 200 MiB (`lib/common.sh`) |
| `scripts/build-piweb-artifact.sh`, then the controller's build checks (sidecar, `check_artifact_manifest`) on the asset | version 0.2.25, adapter `56e35da1`, AI patch `d798b730`, the three frozen packages |
| `tests/pi-web-semver.mjs` · `tests/pi-sdk-cjk-paths.mjs` on that tree | semver 7.8.6 at the root and in the SDK · 11 passed (SDK 1.11.0) |
| `tests/pi-web-preview-live.mjs` on that tree | 35 passed: A and B as before (the published id 401 with a password, 403 for an untrusted Host, the id in the files 200), D (new): the kit's helper and Pi Web's own `bin/rotate-preview-secrets.js` accept each other's files and both refuse a malformed `server/preview-props.json`; no process left |
| `tests/ai-accounts-piweb-live.mjs` on the build with the reviewed draft of the AI patch (`6f03f429...`) | 5 of 6: the page's `Content-Security-Policy` was `frame-ancestors 'self'` alone (Pi Web 0.25.0's `proxy.ts` replaces the route's header) |
| the same on the build with the patch of this tree (`d798b730...`, `proxy.ts` leaves the framing headers off the `/ai-accounts` routes) | 6 of 6, with the new assertions (a refusal on `/ai-accounts` has `frame-ancestors 'self'` and `X-Frame-Options: SAMEORIGIN`, the page has its own policy and no `X-Frame-Options`); `lib/settings-navigation.test.mjs` and `components/SettingsPanel.test.mjs` 20 pass; `tsc --noEmit` 0 |
| The built tree started once through `rootfs/bin/pi-web-start.sh` on a free loopback port with a throwaway password (Agent Connect start skipped) | the helper's line `rotated prerender-manifest.json, server/preview-props.json`; without a session `/`, `/omnigent`, `/paseo/setup`, `/ai-accounts` 307 to `/login`, `/login` 200 with `frame-ancestors 'self'`; the published preview id on `/api/home` 401; after the login `/`, `/omnigent`, `/?settings=plugins`, `/ai-accounts?embedded=1`, `/ai-accounts/app.js` 200, `/paseo/setup` 307 to `/?cwd=...&settings=plugins`, `/api/omnigent` active 0.3.50-antigravity.0; SIGTERM to the process group: nothing left, the port closed |
| `python3 -B tests/test_owned_ci_authority.py` | 80 run: 1 fail on purpose (the review page has no owner acceptance yet) and 1 error from the guard (`test_artifact_512_mib_cap_rejects_sparse_oversize_before_read` makes a 512 MiB sparse file; `EFBIG` under the 300 MiB cap) |
| `python3 -B tests/test_owned_native_acceptance.py` · custody 45 · `test_owned_custody_*` 66 · lifecycle 21 · reaper 23 | 46 OK · OK · OK · OK · OK |
| `artifact-manifest.test.mjs` · `pi-web-rotate-preview.test.mjs` · `pi-web-start-rotation.sh` · `cli-wrappers.sh` · `disk-preflight.sh` · `installer-rerun.sh` | 40 pass · 56 pass · 99 passed · 47 passed (section F new) · 141 passed · 30 passed |
| `plugin-patch-coverage.mjs` · `omnigent-pin-consistency.sh` · `test_release_packages.py` · `native-maintenance-consumers.test.py` · `test_local_resume.py` · `test_unshare_omnigent.py` · `macos-artifact-signing.py` | 95 passed (0.3.49-antigravity.0 from v0.2.24 added to the history) · 13 passed · 7 OK · 9 OK · 38 OK · 19 OK · 10 OK |
| `host-name.sh` · `model-options-hook.sh` · `adopt-logins.sh` · `antigravity-installer.sh` · `intel-mac.sh` · `omnigent-fresh-install.sh` · `omnigent-upgrade-report.sh` · `pi-agent-doctor.test.mjs` · `node-sha256.sh` | 201 passed · 66 · 39 · pass · 27 · 29 · 44 · 49 pass · pass |
| `omnigent-agy-onboarding-patch.sh` · `omnigent-agy-model-switch-patch.sh` · `omnigent-agy-rpc-port-patch.sh` · `test_omnigent_model_options_patch.py` · `agy-session-helper.test.mjs` · `agy-wrapper-argv0.sh` · `pi-wrapper-session-home.sh` · `claude-keychain-item.sh` · `macos-ci-isolation.sh` | 82 · 89 · 119 · 50 OK (4 skipped) · 13 pass · 10 · 12 · 14 · pass |
| `omnigent-agy-instructions-patch.sh` · `omnigent-apply-patches.sh` · `omnigent-patch-composition.sh` | 86, 5 and 16 failures, **the same failures, line for line, on a clean worktree of `main` (`3a55a8c`)** on this host (the patch reports `expected '('` in `orchestration.py`); this change touches none of these files; CI is the record for them |
| `resume-no-proc.sh` | not run: no Python with `httpx` and `yaml` on this host (CI installs them) |
| The new tests against the code of v0.2.24 | `cli-wrappers.sh` with its `install.sh` and `pi-agent-env.sh`: 4 fail (`PI_WEB_SKIP_VERSION_CHECK=1` and the three `update` refusals); `pi-sdk-cjk-paths.mjs` with its patcher: 2 fail (the SDK 1.11 file is an unrecognised shape, exit 1) |

Not run here: a Mac (build, signing, pkg, launchd), WSL2, a browser
(`ai-accounts-piweb-browser.mjs`; CI uses the runner's Chrome), a full install
with the `service` stage, an upgrade from 0.2.24 on a real host and the way
back, an Omnigent conversation on the Pi engine with SDK 1.11, the Agent Connect
daemon.

## 0.2.24: `pi-agent prune-speech-models` and the doctor's hint

On one Linux x64 host (Node 22, `umask 022`, a `TMPDIR` that is not setgid),
each suite alone under a memory, time and output guard, on the tree of this
change with the pin chain recomputed (`DRAFT_SOURCE_ONLY`).

| What | Result |
|---|---|
| `node --test tests/pi-agent-doctor.test.mjs` | 49 pass (42 before; 7 new cases in the last suite) |
| The new test file against `rootfs/bin` of v0.2.23 | 8 fail: the 7 new cases' suite and the usage line of `pi-agent` (and the documentation check, which has no docs in that copy) |
| `python3 -B tests/test_owned_ci_authority.py` | 80 run, 1 fail: the review page has no owner acceptance yet (expected until the owner's sentence) |
| `python3 -B tests/test_owned_native_acceptance.py` | 46 OK |
| `tests/model-options-hook.sh` (wire installs `pi-agent-doctor` and its script) · `cli-wrappers.sh` · `installer-rerun.sh` · `disk-preflight.sh` · `macos-ci-isolation.sh` | pass · 37 passed · 30 passed · pass · "PASS (portable fixture only)" |
| `omnigent-pin-consistency.sh` · `artifact-manifest.test.mjs` · `test_release_packages.py` · `plugin-patch-coverage.sh` · `host-name.sh` · `adopt-logins.sh` · `test_local_resume.py` | pass · 40 pass · 7 OK · pass · 197 passed · 39 passed · 38 OK |
| Staged layout: the three installed files of this tree (`pi-agent`, `pi-agent-doctor`, `pi-agent-doctor.mjs`) in a temporary `PI_AGENT_HOME` with its own `HOME`, a Paseo `config.json` with dictation off, a 631,321,553-byte sparse stand-in of the parakeet archive and model | `pi-agent doctor --no-host`: NOTE "... holds 631.3 MB of Paseo speech models ..."; `--dry-run` shows the size and removes nothing (exit 0); `no` removes nothing (exit 1); with dictation set to `true` `--yes` is refused (exit 1); `yes` removes `local-speech` only (`models/`, `config.json`, `server-id` stay), exit 0; the doctor then gives no such NOTE |

Not run here: a full install, a Mac, WSL2, a real Paseo daemon (the command
does not talk to it).

## 0.2.23 with the Omnigent plugin commit on `main`

pi-omnigent-plugin #47 was squash-merged into `main` as `470f8f3`
(`470f8f30fbb8cf8267f2ed04c922038e564ad855`). Only the source commit that
`lib/pins.sh`, `candidate-packages/manifest.json` and the review page name
changed, and the pin chain was recomputed; no bundled byte changed.

| What | Result |
|---|---|
| The tree of `470f8f3` and of the reviewed head `446250b` | the same, `74ae2258904e28ac15fc713eadade89f61d62f34` |
| The plugin archive packed again from `470f8f3` (`git archive`, `npm pack --ignore-scripts`, `umask 022`, npm 10.9.9, every `npm_config_*` unset, its own `HOME` and cache) | `881b259a...`, the bytes in `candidate-packages/` |
| Agent Connect packed again from `d622b8e` the same way | `c694b2db...`, the bytes in `candidate-packages/` |
| Each component commit against its repository's `main` (GitHub compare) | `470f8f3` and `d622b8e` are the heads of `main`; the shared runtime `1a1c177` and the official Runtime `8009ba9` and `e51849d` are behind `main` (in its history) |

## 0.2.23 with Omnigent plugin 0.3.49-antigravity.0 (the Agent Connect page fix)

On one Linux x64 host, at `2239896` (the new plugin archive and its pin
chain; the commit after it adds this record, the review-page text and the
way back, and refreezes the review files). Same guard and scratch rules as
below.

| What | Result |
|---|---|
| pi-omnigent-plugin #47 (`446250b`, from `main` `0df8d2d`): Settings › Agent Connect in the combined Pi Web adapter | `components/PaseoPluginPanel.behavior.test.mjs` 53 passed; its 4 new tests fail on the 0.3.48 panel (4 of 53); the combined-ui list of the plugin's CI 172 passed (was 168) and `tsc --noEmit` clean; the plugin's own CI on `446250b` green |
| The plugin archive packed from `446250b` (`git archive`, `npm pack --ignore-scripts`, `umask 022`, npm 10.9.9) | `881b259a...`, the bytes in `candidate-packages/`; the same method gives `96b8bbae...` for 0.3.48-antigravity.0 at `0df8d2d`; the combined patch inside is `aa14ae60...` |
| The 46 installed Linux plugin members (the script reproduces the 46 rows of 0.3.48-antigravity.0 first) | six members changed (`package.json`, `CHANGELOG.md`, `README.md`, three files of `integrations/pi-web`) |
| `tests/artifact-manifest.test.mjs`; `tests/plugin-patch-coverage.mjs` with history and `--pinned-only`; `omnigent-pin-consistency.sh`; `test_local_resume.py`; `test_release_packages.py` | 40; 87 and 63 passed; 13 passed; 38; 7 |
| `tests/test_owned_ci_authority.py`; `tests/test_owned_native_acceptance.py` | 80 run, only the review-page test fails (no owner sentence yet), as designed; 46 |
| `host-name.sh`, `model-options-hook.sh`, AI 帳號 suites, `adopt-logins.sh`, `installer-rerun.sh`, `cli-wrappers.sh`, `disk-preflight.sh`, `antigravity-installer.sh` | all exit 0 |
| The isolated acceptance harness (copy), with the artifact of the manual `release` run of `2239896` (`313be7f0...`, nothing published) and an offline npm cache, including the upgrade groups from v0.2.21 and v0.2.22 | `END []`: prepare 16/0, distribution 3/0, session 13/0, sync-only 2/0, Antigravity session 2 skipped (as before), agy helper 13/0, shared release 22/0; 538 s, no guard stop, nothing left running |
| A real upgrade on this host: v0.2.22 from its release (all stages but preflight, its own `PI_AGENT_HOME` and `HOME`), Pi Web and Agent Connect started; then every stage of this commit with the linux-x64 Pi Web artifact of a manual `release` run of `2239896` (`313be7f0...`, nothing published) while that daemon ran | every stage exit 0; nine files compared by sha256 just before and just after the upgrade (the Claude Code and Codex logins, `.claude.json`, a session, `mcp.json`, `settings.json`, Paseo's `server-id`, key pair and settings) are unchanged; the page says `需要重新啟動；請先停止 Agent Connect 服務，再按「啟動服務」。`; after a stop and a start the daemon runs `0.18.1-r1-650ff47586d4` |
| The time from a real click on 啟動服務 (headless Chromium) to the 服務狀態 row reading 服務已啟動, each after a stop and 3 s | 0.2.22 page: 16.9, 15.0, 19.5 s. This page: 14.2, 14.2, 14.1, 13.1, 13.4, 14.2 s (median 14.15 s); `Agent Connect 服務已確認就緒` appears on the same status read every time; the plugin's status says `running` after 12.8 s |
| A start that fails: the daemon's settings file made invalid | after 3.2 s `啟動服務回報失敗：Paseo 設定檔已損壞，外掛不會覆寫它。（代碼 CONFIG_CORRUPT）`, and the row says `需要處理：` with the same reason |
| An owner file made readable by others (0604): the daemon answers before the plugin refuses it | never announced as ready; after 14.2 s `啟動服務回報失敗：背景服務的身分檔（.pi-paseo-owner.json）權限太寬…（代碼 DAEMON_IDENTITY_UNSAFE）`, the row the same; with 0600 back the next two starts reached 服務已啟動 after 13.2 and 13.2 s |
| Going back with the daemon of the new revision still running: every stage of v0.2.22 with its own artifact | every stage exit 0 and eleven files unchanged (the nine above, Paseo's state file and the owner file), but Agent Connect 0.1.31 reports `DAEMON_RELEASE_UNAVAILABLE` and its stop fails; the daemon keeps running. Every stage of this commit again, then `pi-paseo stop`: stopped. Then v0.2.22 again: `pi-paseo start` runs `0.18.1-r1-0eab31a359a7`, dictation still `false` |

Not covered here: a Mac, a real login, the owned Ubuntu target (it refuses
draft authority), a failure that comes after the page announced the
service ready on a real host (a fixture test covers it).

## 0.2.23 bundled Agent Connect and Omnigent plugin

On one Linux x64 host, at `3ee3730` (the code and pin chain of the new
components; the commit after it adds this record and two sentences of the
release notes, and refreezes the review files). Same guard and scratch rules
as below.

| What | Result |
|---|---|
| The two archives packed again from `d622b8e` (pi-paseo-plugin `main`) and `0df8d2d` (pi-omnigent-plugin `main`): `git archive`, `npm pack --ignore-scripts`, `umask 022`, npm 10.9.9 | `c694b2db...` and `96b8bbae...`, the bytes in `candidate-packages/`; the combined patch inside is `a52afaeb...`, the runtime lock `650ff475...` |
| The 46 installed Linux plugin members: the archive with the three Linux overlays applied, by a script that reproduces the 46 rows of 0.3.47-antigravity.0 at v0.2.22 exactly | eight members changed (`package.json`, `CHANGELOG.md`, `README.md`, five files of `integrations/pi-web`) |
| `tests/artifact-manifest.test.mjs`; `tests/plugin-patch-coverage.mjs` (with the kit's history; 0.3.47-antigravity.0 read from v0.2.21) and `--pinned-only` | 40 passed; 87 passed, 0 failed |
| `tests/test_owned_ci_authority.py`; `tests/test_owned_native_acceptance.py`; `tests/omnigent-pin-consistency.sh`; `test_local_resume.py`; `host-name.sh`; `model-options-hook.sh` | 80 run, only the review-page test fails (no owner sentence yet), as designed; 46; passed; 38; 197 passed, 1 skipped; 66 |
| AI 帳號 suites, `adopt-logins.sh`, `antigravity-installer.sh`, `installer-rerun.sh`, `cli-wrappers.sh`, `disk-preflight.sh`, `test_release_packages.py` | 48, 39, passed, 30, 37, 141, 7 |
| The isolated acceptance harness (copy), with the linux-x64 Pi Web artifact of a manual `release` run of `3ee3730` (no publication) and an offline npm cache, plus an upgrade group from v0.2.22 (shared and wire of v0.2.22, user files written, then shared and wire of this commit, twice more) | `END []`: prepare 16/0 (both upgrade groups: user files, Runtime and helper history unchanged, reruns add nothing), distribution 3/0, session 13/0, sync-only 2/0, agy helper 13/0, shared release 22/0; 549 s |
| A real upgrade on this host: v0.2.22 installed from its release (all stages but preflight, its own `PI_AGENT_HOME` and `HOME`), Pi Web started, Agent Connect started; then every stage of this commit with the artifact above while that daemon ran, and a new Pi Web | every stage exit 0; sentinel logins and sessions unchanged; the page says `需要重新啟動；請先停止 Agent Connect 服務，再按「啟動服務」。` (`RESTART_REQUIRED`); after a stop and a start the daemon runs `0.18.1-r1-650ff47586d4`; `features.dictation.enabled` is `false` in the daemon's settings (0.2.22 had downloaded 631 MB of speech models at its first start) |
| The time from a real click on 啟動服務 (headless Chromium) to the page showing the service started, each after a stop and 3 s | 0.2.22 page (polls every 5 s): 17.8, 15.4, 15.3 s. This page: `Agent Connect 服務已確認就緒` with `連線正常` after 12.4, 12.0, 12.1, 12.3, 12.1, 12.1 s (median 12.1 s); the 服務狀態 row reads 服務已啟動 only after 18.3, 17.9, 18.2, 18.2, 18.0, 18.2 s (median 18.1 s): the plugin's status says `running` after about 12.9 s, and once the page has confirmed the start it reads the status every 5 s again |
| A start that fails: the daemon's settings file made invalid | after 3.2 s `啟動服務回報失敗：Paseo 設定檔已損壞，外掛不會覆寫它。（代碼 CONFIG_CORRUPT）`; with the file put back the next start is ready after 12.2 s |
| An owner file made readable by others (0604) | refused as before (`DAEMON_IDENTITY_UNSAFE` in the state), but only after the page had confirmed the start: the row then says 需要處理 and the page shows no reason |

With the archives of v0.2.22 and the new tests, the paired-archive test of
`tests/artifact-manifest.test.mjs` fails (39 passed, 1 failed); with the
patch scripts of v0.2.22 and the new plugin, `tests/plugin-patch-coverage.mjs`
fails on all eight version lists. Locally the clone has no older history, so
`tests/native-maintenance-consumers.test.py` (which reads a commit of 0.2.19)
runs in CI only. Not covered here: a Mac, a real login, the owned Ubuntu
target (it refuses draft authority) and the way back to v0.2.22 with a daemon
of the new revision still running.

## 0.2.23 checks

On one Linux x64 host, at `c45f5ff` (the checks of the code; the commit after it
only adds this record and refreezes the review files). Every command ran under a
resource guard (RSS, wall time, process and file-size limits) in scratch
folders, with `TMPDIR` inside them, a `TMPDIR` without the setgid bit and
`umask 022`.

| What | Result |
|---|---|
| `tests/shared-release.test.mjs` with the official 0.1.5/0.1.6 archives and a Pi Web tree (`PA_TEST_REQUIRE_REAL=1`), and without them | 22/22; 13 passed, 9 skipped |
| `tests/adopt-logins.sh` (simulated Mac and Linux), `tests/antigravity-installer.sh`, `tests/macos-ci-isolation.sh` | 39/0; passed; passed |
| `tests/agy-session-helper.test.mjs` | 13/13 |
| `tests/test_owned_ci_authority.py` | 80 run, 79 passed; the review-page test fails until the owner's acceptance is recorded, as designed |
| `tests/test_owned_native_acceptance.py`; owned custody, `test_owned_custody_*`, process lifecycle, suite reaper | 46; 45, 66, 21, 23 passed |
| `tests/artifact-manifest.test.mjs`, the five AI 帳號 suites | 40, 48 passed |
| `installer-rerun.sh`, `cli-wrappers.sh`, `claude-keychain-item.sh`, `pi-wrapper-session-home.sh`, `agy-wrapper-argv0.sh`, `disk-preflight.sh`, `omnigent-pin-consistency.sh`, `test_release_packages.py` | 30, 37, passed, passed, passed, 141, 13, 7 |
| The isolated acceptance harness of 0.2.22 (copy), with the linux-x64 Pi Web artifact of a manual `release` run of this branch and an offline npm cache, given to the default install's shared stage with `PI_AGENT_NPM_CACHE`: prepare (official 0.1.5/0.1.6 cycle, where an empty `shared-recover` now exits 0; refused channels; the default Antigravity candidate; v0.2.21 → 0.2.23 upgrade of a default installation with six user files), then `shared-distribution`, `shared-session`, `shared-sync-only`, `antigravity-session`, `agy-session-helper`, `shared-release` | prepare 16/0; 3/0, 13/0, 2/0, 2 skipped (as before), 13/0, 22/0; `END []`, no guard stop, no process left. The `shared-release` group (22 tests) got 600 s instead of 420 |
| A copy of this commit with the owner's acceptance written in (local only, never pushed) | only the five review files changed; `owned-ubuntu-acceptance-ci.py release` answers `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`; the authority suite 80/80 |
| The owned build step's checks (packager checksum line, `check_artifact_manifest`) on the linux-x64 Pi Web artifact of a manual `release` run of this branch (no publication) | pass; manifest version 0.2.23, AI 帳號 patch hash unchanged |

Each fix was shown failing first: with the code of v0.2.22 and the new tests,
`adopt-logins.sh` 32 passed and 7 failed, `antigravity-installer.sh` failed on
the npm cache, the controller test failed, and `shared-release.test.mjs` failed
the prune test, the empty recovery (status 1), the release cycle's recovery
check and the refused-rollback test; the old assertion of the agy test failed
3 of 3 times with `AGY_LINGER_MS=300`; the `PI_AGENT_NPM_CACHE` case failed on
the commit before it. The first CI run of the branch found that an isolated
Mac `wire` (`PI_AGENT_LINK_KEYCHAIN=0`) now looked up the account through
`pi-agent-adopt-logins`; `tests/macos-ci-isolation.sh` failed there and passes
since `7a6c941`.

Not covered here: a Mac (the macOS workflow covers it), a real Claude Code or
Codex login, and the owned Ubuntu target, which refuses draft authority.

## 0.2.22 integration checks

The merged tree of `work/runtime-parity` (`20303ef`) and `work/ai-accounts`
(`0c5278e`), at the commit that prepared 0.2.22, on one Linux x64 host. Every
command ran under a resource guard (RSS, wall time, process and file-size
limits) in scratch folders, with `HOME`, `TMPDIR` and `PI_AGENT_HOME` inside
them.

| What | Result |
|---|---|
| `install.sh node fetch piweb` from source (both Pi Web patches), then `scripts/build-piweb-artifact.sh` | built `piweb-0.10.0-linux-x64.tar.gz` (sha256 `9f22628b…`), receipt with the AI 帳號 patch |
| The isolated acceptance harness, with that artifact: prepare (official 0.1.5/0.1.6 release cycle, refused channels, the default Antigravity candidate, v0.2.21 → 0.2.22 upgrade of a default installation with six user files), then `shared-distribution`, `shared-session`, `shared-sync-only`, `antigravity-session`, `agy-session-helper`, `shared-release` | prepare 16/0; 3/0, 13/0, 2/0, 2 skipped (as before), 13/0, 18/0; no guard stop, no process left |
| v0.2.21 → 0.2.22 → v0.2.21 → 0.2.22 on one default installation (`shared` and `wire` of each tree) | 26 checks: the Antigravity Runtime keeps its bytes throughout; 0.2.22 installs the guarded helpers and the AI 帳號 page; v0.2.21 puts its stock helpers back and keeps the user files, a saved login under `data/ai-accounts`, the page files and `.shared-helper-history`; 0.2.22 again works and a rerun adds nothing |
| `tests/test_owned_native_acceptance.py` | 46 passed |
| `tests/test_owned_ci_authority.py` | 78 run, 77 passed; the review-page test fails until the owner's acceptance is recorded, as designed |
| owned custody, `test_owned_custody_*`, process lifecycle, suite reaper | 45, 66, 21, 23 passed |
| `tests/artifact-manifest.test.mjs` | 40 passed |
| the five AI 帳號 suites | 41 passed |
| `pi-web-rotate-preview.test.mjs`, `pi-web-start-rotation.sh`, `disk-preflight.sh` | 56, 99, 141 passed |
| `installer-rerun.sh` (TMPDIR without the setgid bit), `cli-wrappers.sh`, `model-options-hook.sh`, `host-name.sh`, `omnigent-pin-consistency.sh` | 30, 37, 66, 193 (1 skipped), 13 passed |
| `antigravity-installer.sh`, `test_local_resume.py`, `test_release_packages.py` | passed; 38 and 7 tests |

The owned-acceptance pin chain was rebuilt from the bytes with the
integrator's tool, which first reproduced the committed chain of 0.2.21
byte for byte (installer lock, freeze, source archive, handoff, CI lock):
68 installer rows (18 added, 6 changed), `INSTALLER` and `SOURCE_LOCK_SHA`
follow the new lock, 38 component rows under `DRAFT_SOURCE_ONLY`.

Not covered here: a Mac (the macOS workflow covers it), a real Claude Code
or Codex login, and the owned Ubuntu target, which refuses draft authority.

### Round 2: macOS keychain isolation and the acceptance's minor findings

The non-author acceptance of `e651bdd` found that on a Mac the page switched and
deleted the Mac user's own Claude Code login (finding K1, `docs/AI-ACCOUNTS.md`,
section "macOS"). Linux x64 host, every command under the resource guard, in
scratch folders:

| What | Result |
|---|---|
| `tests/claude-keychain-item.sh` (new; also in `deployment-ci` and the macOS jobs) | 14 passed; with the `pi-agent-env.sh` and `claude` of `e651bdd`: 6 of them fail |
| `tests/ai-accounts-keychain.test.mjs` (4 new tests: the install's item, `ownItemOnly`, `containRoots`, a store that never touches the user's item) and `tests/ai-accounts-native.test.mjs` (3 new: page login, second account, switch and sign-out leave the user's item byte-identical; Pi Web started without the variable; a login run never inherits it) | with the other three AI 帳號 suites 48 passed. The 3 new native tests fail on the `e651bdd` tree; with the environment that `e651bdd`'s `pi-agent-env.sh` gives, the page shows the user's login as the install's and its login does not land in the install's item |
| `tests/shared-release.test.mjs`, new test: a refused `shared-rollback` leaves no folder | passes; with `e651bdd`'s `lib/shared-runtime.mjs` it fails with a new `.shared-runtime-recovered-*` folder. The hermetic part of the file: 11 passed, 8 skipped (they need the release archives; CI runs them) |
| `test_owned_native_acceptance.py`; `test_owned_ci_authority.py` | 46 passed; 78 run, 77 passed (the review-page test fails until the owner's acceptance is recorded, as designed) |
| `artifact-manifest.test.mjs`, `cli-wrappers.sh`, `claude-no-tools.sh`, `pi-wrapper-session-home.sh` | 40, 37, 9, 12 passed |
| Claude Code 2.1.296 itself (`@anthropic-ai/claude-code-darwin-arm64`, `-darwin-x64`, `-linux-x64`) | the item-naming function read from both darwin binaries is the same; the real linux-x64 binary's `claude auth status --json` reports a synthetic plaintext login, and reports none when `CLAUDE_SECURESTORAGE_CONFIG_DIR` names a folder without one |

On the macOS runners (`macos-installer.yml`, Full installer jobs, arm64 and
x64), `tests/macos-claude-keychain.mjs` runs on the install the job made: a
temporary keychain as the login keychain, the user's item with a sentinel
value that the real Claude Code run as the user reports as logged in, the
installed page server (login, second account, switch, sign-out) and after each
step the real Claude Code through `bin/claude`. The same step with the files of
`e651bdd` swapped in must report the defect, or the job fails.

### Round 3: the findings left open by the acceptance of `dcd2fec`

The non-author acceptance of `dcd2fec` passed K1 but listed four minor
findings that release requirement 1 did not yet cover. Each is fixed (the
device-keys lock is documented, it needs no code). Linux x64 host, every
command under the resource guard, in scratch folders:

| What | Result |
|---|---|
| `tests/adopt-logins.sh` (new; in `deployment-ci` and the macOS Full installer jobs): a fake user home and a test `PI_AGENT_HOME`, simulated Mac and Linux | 25 passed; with `dcd2fec`'s `pi-agent-adopt-logins`: 9 of them fail (the page login's account block replaced by the user's on Linux and on a Mac, also by `--undo`; on a Mac the user's account block copied and the log line about the same keychain entry) |
| `tests/ai-accounts-native.test.mjs`: cleanup registered before the assertions, the login stand-in of the last test killed | with `e651bdd`'s four files swapped in, tests 8–10 fail and the file ends in about a second, with no `--test-timeout` (before: it hung until the guard stopped it). `deployment-ci` and the macOS AI accounts jobs now pass `--test-timeout=120000` as well |
| `tests/shared-release.test.mjs`, new test: a `shared-rollback` to a previous version that fails verification leaves no folder (`lib/shared-runtime.mjs` checks the pair read-only before it takes the update folder) | passes; with `dcd2fec`'s `lib/shared-runtime.mjs` it fails with a new `.shared-runtime-recovered-*` folder |
| the five AI 帳號 suites; `claude-keychain-item.sh`, `cli-wrappers.sh`, `claude-no-tools.sh`, `pi-wrapper-session-home.sh`; `artifact-manifest.test.mjs`; the hermetic part of `shared-release.test.mjs` | 48 passed; 14, 37, 9, 12 passed; 40 passed; 12 passed, 8 skipped (they need the release archives; CI and the isolated harness run them) |
| `test_owned_native_acceptance.py`; `test_owned_ci_authority.py` | 46 passed; 78 run, 77 passed (the review-page test fails until the owner's acceptance is recorded, as designed) |

Real agy (release requirement 2, "agy is exercised on real hosts"): the macOS
Full installer jobs of run 50878999461 (on `e651bdd`, arm64 and x64) install
the real agy 1.5.25, run `--version` and require `agy update` to fail with the
pinned file unchanged; the same steps run in every later run of that
workflow. On Linux, the non-author acceptance ran `install.sh antigravity` in
the home upgraded from v0.2.21 to 0.2.22, and the real agy 1.5.25 answered an
ACP `initialize` at protocol version 1, cold and warm.

## 0.2.21 dependency checks

Run `node --test tests/artifact-manifest.test.mjs` to verify the two archives,
their adapter and runtime digests, and their source commits. The fixtures
include a stale private semver, an inherited module outside the tree and a
missing SDK entry point. The preview test checks the package before starting
a server.

After applying the combined adapter to the pinned Pi Web commit, run
`npm ci --omit=dev --ignore-scripts --no-audit --no-fund` in that checkout.
From the kit, run `node tests/pi-web-semver.mjs PATH_TO_PI_WEB`. Repeat
against the pruned package. The web root, SDK package manager and SDK version checker must each
resolve semver 7.8.6 within the package and perform a range calculation.
A private SDK copy must match the root JavaScript files. A stale nested
copy of 7.8.5 must fail even when the root is correct.

The Linux comparison against the previous adapter loaded 7.8.5 at both
locations. The new adapter loaded 7.8.6 at both locations before and after
pruning. A scoped install of agy 1.5.25 completed an ACP initialization
with protocol version 1. No model turn, interactive login, reboot or
in-place user upgrade was part of this check.

### Linux rehearsal before the final component pins

The first assembly used Agent Connect `ddb9c1c` and a temporary package of
the paired plugin. Its combined Pi Web adapter is the one identified by
SHA-256 `1f222f8ab68a96364d607bc4becc44c03c13a48c43efeb918b80dd97e745ef86`.
The later standalone host and repeat-install fixes require new packages.
This rehearsal covers the adapter and build path only.

- The scoped `node fetch piweb shared` stages completed. The pruned Pi Web
  tree resolved 7.8.6 from both entry points. The installed distribution
  and session suites passed 16 tests. The packaged tree passed 26 preview
  checks and the test left no server running.
- The artifact suite passed 33 tests. Plugin patch coverage passed 79
  checks including historical versions. Pin consistency passed 13 checks.
- The first process suite ran under the Python distributed for Omnigent.
  That build lacked `os.pidfd_open`. Use a Linux test driver providing
  that API and keep the isolated Omnigent interpreter for the target.
  With the system Python 3.12 driver, one run reported
  `TEARDOWN_UNCERTAIN` in the sleep case of
  `test_command_failure_output_and_time_bounds`. The single test passed
  in isolation. Two further full runs passed 46 tests each with the
  original time limits. Recheck that suite on the final source.
- The draft authority suite passed 77 of 78 tests. The review page cannot
  pass its acceptance check until the repository owner has accepted this
  release and the record is frozen again.

## Linux — validated 2026-11-01 (on an Ubuntu 24.04 test host)

A full QA pass on a clean machine. All green.

### Clean one-command install
`./install.sh` from a wiped `$PI_AGENT_HOME`, all 9 stages end to end:

```
preflight (skips apt when deps present) → node 22.23.4 → fetch (plugins +
settings-patch sha256 verified) → piweb (built from source, Omnigent/Paseo
routes compiled, CJK patch applied) → clis (claude 2.1.296 + codex 0.162.1) →
paseo (@getpaseo/cli 0.11.2) → omnigent (uv venv, 0.16.0 when this was written) → wire (settings.json
auto-registers both plugins) → service (systemd --user, enabled + started)
done: preflight node fetch piweb clis paseo omnigent wire service
```

### Smoke test (`tests/smoke-linux.sh`) — 24 passed, 0 failed
- **versions**: pi 1.4.0, claude 2.1.296, codex 0.162.1
- **service**: active + enabled (survives boot)
- **http**: `/`, `/api/home`, `/omnigent` all 200
- **plugin state**: `settings.json` registers both plugins; `/api/omnigent`
  reports `active:true`, 3 engines, version 0.3.31
- **skill sharing**: a skill under `data/skills/` is visible through
  `~/.claude/skills`, `~/.pi/agent/skills`, and `~/.agents/skills`
- **MCP sharing**: an http + a stdio server from `data/mcp.json` land in both
  `~/.claude.json` and `~/.codex/config.toml`; `claude mcp list` lists them;
  removing one prunes it from both (managed-marker tracking)
- **restart**: pi-web serves again after `systemctl --user restart`

The observations above are historical. The legacy `tests/smoke.sh` and its
`smoke-linux.sh` symlink now refuse unconditionally: they replaced shared MCP
state and restarted a fixed per-user service. They are not a tenant acceptance
command. See [owned native acceptance](OWNED-NATIVE-ACCEPTANCE.md) for the new
isolated seam, safety-fixture scope and still-pending Ubuntu/WSL2 execution.

### Browser verification (real Chromium, over an SSH tunnel to localhost:30141)
- Settings dialog renders all 8 tabs: 一般 · 模型 · 技能 · 子代理 · 外掛 · MCP ·
  **Omnigent** · **Paseo**. UI is Traditional Chinese.
- The **Omnigent** tab is fully populated: connection form + the three detected
  engines (Claude Code 2.1.296, Codex 0.162.1, Pi Agent 1.4.0) + the
  conversation-verification panel. (Before the `settings.json` fix it showed
  "插件已停用".)

### Known-remaining (need external input, not installer bugs)
- **Live Omnigent connect** needs an Omnigent **server URL + account/password**.
- **Model availability** ("0 個模型") needs model auth: `claude auth login` /
  `codex login` (the user's own accounts) or an Omnigent server connection.
- **macOS** is gated on the plugin portability item — see `DESIGN.md` §6.
- **Windows (WSL2)** reuses this exact Linux path; pending a test target.

## Pi → LiteLLM gateway — validated 2026-11-01

Wired with `pi-agent-litellm set --base-url <gw>/v1 --key-stdin` against a
LiteLLM gateway.
The key lands in `$PI_AGENT_HOME/litellm.env`
(mode 600) and `models.json` references it as `${LITELLM_API_KEY}`, so no
credential is stored in `models.json`.

Verified on the Linux host:
- `pi auth check --provider litellm --json` → `{"status":"ready","authType":"api_key"}`
- `pi --list-models` lists all **81** gateway models
- **Conversation + model switching**: four different models each returned their
  own distinct expected string —
  `api-gateway/gpt-6-astra`, `api-gateway/gpt-6-sol`, `pool/gpt-6-sol`,
  `qwen3-4b-local` (a model served from a local GPU endpoint behind the gateway).
- Select with the provider prefix: `pi --model litellm/api-gateway/gpt-6-astra`.
  Ids keep their slashes because that is what goes on the wire.

### Findings worth knowing
1. **Most gateway models fail for upstream reasons, not wiring.**
   Probing all 81: **24 answer**. The rest fail upstream: some upstream
   providers refused the requests at the time.
   Reliable groups observed: `api-gateway/gpt-*`, `pool/gpt-*`,
   `qwen3-4b-*` (local GPU), several `:free` models.
2. **A default in `settings.json` needs both keys** (pi 1.4.0;
   corrected 2026-11-10 — this note used to say `pi -p` ignores `defaultModel`).
   Pi starts with the saved default only when `defaultProvider` *and*
   `defaultModel` are set (`core/model-resolver.js`, `findInitialModel`), which
   is what pi-web's "set as default" writes. Without them it takes the first
   catalog entry — `anthropic/claude-fable-5.1` here, one of the models that fail upstream.
   With both, a bare `pi -p` used `litellm/api-gateway/gpt-6-sol` (2026-11-09, on an
   H618 board). `pi-agent-litellm probe --apply` now writes them, and
   `pi-agent-litellm default MODEL` sets them; see the H618 section below.
3. **Using Pi *through Omnigent* needs two files that `models.json` does not
   touch.** Omnigent enumerates a self-hosted Pi's models in
   `omnigent/harnesses/pi_native/credentials.py::pi_own_login_model_options`
   as the **intersection** of
   - `<agent-dir>/auth.json` — provider ids Pi has logged in to, and
   - `<agent-dir>/models-store.json` — Pi's catalog cache, which is
     **undocumented** (Pi's own configuration.md does not list it).

   It never reads `models.json`, which is the documented way to add a
   compatible endpoint. So a gateway wired the documented way is invisible to
   Omnigent: `pi auth check` says `ready`, `pi --list-models` shows every model
   and conversations work, while Omnigent reports `MODELS_UNAVAILABLE` and the
   mobile UI shows "Models unavailable".

   Note this is **not** a bug in `pi-omnigent-plugin`: its own
   `nativePiLoginFingerprint()` gate (also `auth.json`-based) is consistent
   with what the host requires. The gap is in the `omnigent` package itself
   (0.16.0, Databricks, Inc.) — a third-party dependency, not ours.

   **Resolution**: `rootfs/bin/omnigent-model-options-patch.py`, applied by
   `pi-web-start.sh` on every start (before the Omnigent host manager boots —
   the manager holds the module in memory for its whole life). It replaces
   `pi_own_login_model_options()` so that an empty file-pair result falls
   through to `pi --list-models`, which already knows the gateway's models.
   Idempotent, version-gated to omnigent 0.16.0, keeps a `.orig`, and never
   fails the start. Shared with `Woow_k3s_pi_agent_package`
   (`charts/pi-agent/files/`), where the same script runs from the chart's
   postStart hook. It reads only the rows under the `provider  model` header
   of that listing (with nothing configured Pi prints a "No models available"
   notice and exit code 0, which is not a model) and gives the CLI 12 seconds,
   because the Omnigent server stops waiting for the host after 15.

   *Since 0.2.19 the script knows omnigent 0.16.0 and 0.23.0* (docs/OPERATIONS-GOTCHAS.md section 21): the
   paragraph above is the 0.16.0 case. 0.23.0 lists the declared providers that have an `apiKey` itself, so
   the patch only adds what Pi reports for providers declared without one.

   **Verified on this host**: with `auth.json` and `models-store.json` BOTH
   empty — i.e. no credential stored anywhere outside `litellm.env` — a service
   restart applies the patch automatically and all three engines come up
   `ready=true verified=true` (claude 4, codex 8, pi 24) with the connection
   phase at **`ready`**; `verify --engine pi` passes on a real conversation.

   An earlier workaround seeded `auth.json` via an interactive `pi /login` plus
   a hand-written `models-store.json`. The patch makes both unnecessary, and
   removing the `auth.json` entry takes the gateway key back out of cleartext.

4. **Prune dead models, or every unqualified Pi run fails.** Pi's automatic
   selection takes the **first** entry in the provider's model list, and the
   gateway's alphabetically first model (`anthropic/claude-fable-5.1`) is one
   of the dead ones — so `pi -p`, and Omnigent's own verification, both
   died with `PROVIDER_PAYMENT_REQUIRED` while 23 working models sat further
   down the list. `pi-agent-litellm probe --apply` tests every model and keeps
   only the ones that answer (81 → 24 here), which makes the automatic default
   a working model and the Omnigent picker honest.

   Two gaps in that, found on the H618 boards (section below): the probe asked
   for 96 output tokens, and an upstream provider can decide from `max_tokens`
   whether it accepts a request, so models passed it that refused every real
   turn; and a later `refresh` put the dead models back on top. Since
   2026-11-10 the probe asks each model for the output Pi will ask it for, and
   `--apply` also writes Pi's default, which a refresh leaves alone.

## macOS — validated 2026-11-01 (M2 MacBook Air, macOS 26.4.1, 8 GB RAM, arm64)

Clean host, no previous install, no Homebrew dependency. All nine stages ran,
then `tests/smoke.sh`: **24 passed, 0 failed** — the same suite and the same
score as Linux.

```
preflight (brew optional; found at /opt/homebrew, installed tmux)
node 22.23.4 darwin-arm64 (scoped; system Node untouched)
fetch (plugins + settings patch sha256 verified; darwin patch applied)
piweb   (built from source, 2 workers / 2560 MiB heap for an 8 GB host,
         both settings routes compiled, node-pty darwin-arm64 prebuild,
         CJK patch applied)
clis    claude 2.1.296 + codex 0.162.1, both darwin-arm64
paseo   @getpaseo/cli 0.11.2 with darwin-arm64 packages, 0 linux packages
omnigent 0.16.0 in a uv venv (uv's own CPython; system python3 is 3.9)
wire + service (launchd agent, RunAtLoad + KeepAlive)
```

`tests/darwin-premises.mjs` — 11 OS-level premises the plugin port rests on,
all passing, including that `O_EXLOCK` releases its lock when the holder is
SIGKILLed. It also **corrected a wrong premise**: `process.title` does take
effect on darwin, so an ownership check on `argv[0]` stays valid there. See
[`MACOS.md`](MACOS.md).

### Traps this run exposed

- **A leftover SSH tunnel nearly produced a false pass.** Port 30141 on the Mac
  was held by a `-L` forward left from an earlier session, so the first round of
  `/`, `/api/home` and `/omnigent` returned 200 **from the Linux box**, while the
  Mac's own pi-web was dying with `EADDRINUSE` under launchd. `/api/home` returns
  the agent's home path, which is what gave it away. Always confirm *which* host
  answered before calling a port test a pass.
- **`$HOME` is scoped on purpose.** `pi-agent-env.sh` repoints `HOME` into
  `$PI_AGENT_HOME/home`, so a test that looks for the launchd plist in
  `~/Library` finds nothing. The smoke test captures the real home before
  sourcing it.
- **A flaky assertion, not a product bug.** `claude mcp list` health-checks every
  account-level MCP server (a dozen claude.ai ones on the test hosts) and took
  >40s before reaching the fixture. `claude mcp get <name>` answers in ~1.5s and
  still proves claude read the shared config.

## Host-name suite — v0.2.2 (macOS and Linux)

```bash
bash tests/host-name.sh      # exits non-zero on any failure
```

Hermetic: temp directories and a stub Omnigent server on `127.0.0.1`. It never reads
or writes `~/.omnigent`, a running install or a real server, and starts nothing
(`tests/smoke.sh`, which restarts the service, is not involved). The one thing it
fetches is the pinned `pi-omnigent-plugin` tarball from its release URL — cached,
and refused unless its sha256 equals the one in `lib/pins.sh` (`PA_TEST_PLUGIN_TGZ`
supplies a local copy for offline runs, verified the same way). It needs `node`, and a
`python` that imports `httpx` and `yaml`; the driver uses the install's omnigent
python read-only, then `python3`, and otherwise builds a throwaway venv.

| suite | what it proves |
|---|---|
| **A** `pi-agent-host-name` | `seed` writes `<hostname> (pi-agent)` only when there is no name (idempotent, never overwrites, mode 600/700, every other line kept byte for byte, awkward shapes refused with a warning, never fails); a name equal to the plain hostname is warned about and **not** renamed; `set` takes any name — an old host's exact name included — and refuses malformed ones; the file is always the install's own (`OMNIGENT_CONFIG_HOME` and `HOME` are never followed); `check` reads the plugin's last refusal |
| **B** the plugin patch | applies once, second run is a byte-identical no-op, `.orig` stays pristine, a version it was not validated against or a moved anchor leaves the files alone with a `WARN:`, never fails, composes with the session-home patch in either order, valid Python for every interpreter present, and the new hints load |
| **C** `install.sh` | `wire` installs the three new files, patches and seeds (twice: no change), warns on a plain-hostname install, survives a skipped patch; the real `fetch` stage (from `file://` copies of the pinned tarballs) patches a fresh tree and again after the tree is replaced |
| **D** Node layer | `PI_AGENT_TAKEOVER_HOST_ID` reaches the Python adapter through the plugin's own `runtimeEnv`/`runJSON`; a refusal travels `initialize()` → `state.json` → `status()` (with the new hints) and `check`, while `connect` prints only the code |
| **E–H** the guard | the **real patched `omnigent.py`**, its own httpx client, against a stub serving `/v1/me` and `/v1/hosts`: no collision / empty list / own host_id (dashed, upper-case) start the host; a same-named host (online or offline, any case) is refused with the zh-TW message carrying the exact lines; another account's host is not a collision; every server failure (401/403/5xx, not JSON, no list, unreachable) is `HOST_NAME_UNVERIFIABLE` and starts nothing; `PI_AGENT_TAKEOVER_HOST_ID` works only as an 8–32 hex prefix covering **every** colliding host, never for `1`/`true`/a typo, never for an online host, and is spent once honoured; the guard only ever issues GETs, and sits at the spawn |
| **K** real omnigent | `load_or_create_host_identity` keeps the seeded name (ASCII, CJK, quotes, backslash) and generates only the `host_id`; skipped when no python has the `omnigent` package |

Recorded 2026-11-03 for v0.2.2:

| platform | result |
|---|---|
| macOS 26.4 arm64 · node 24.11 · Python 3.12 · omnigent 0.16.0 | **134 passed, 0 failed, 0 skipped** (v0.2.2); **138 passed, 0 failed, 0 skipped** with v0.2.3's four cutover-name cases (A19–A22) |
| Ubuntu 24.04 (Linux 7.0) · node 20.20 · Python 3.12.3, throwaway venv, isolated tree under `/tmp` | **128 passed, 0 failed, 1 skipped** (K: no `omnigent` package without using the machine's live install) |

Test strength was checked by hand with 26 deliberate regressions (guard fails open;
any non-empty takeover value accepted; offline duplicates ignored; takeover of an
online host allowed; own `host_id` treated as a collision; seed overwrites a name;
the tool follows `OMNIGENT_CONFIG_HOME`; the patch not idempotent; wire not seeding,
not patching, not installing the tools; config world-readable; the takeover variable
left in the started host's environment; no version gate; case-sensitive names;
other accounts' hosts counted; and so on). Every one makes the suite fail; the runner
is not part of the repository.

Not covered, and said so in `docs/RELEASE-0.2.2.md`: a live Omnigent server. The stub
is shaped from the plugin's own use of `/v1/me` and `/v1/hosts`.

## macOS session home + cutover — validated 2026-11-03 (M2 MacBook Air, macOS 26.4.1, 8 GB)

`tests/session-home-macos.sh`: **292 passed, 0 failed** (262 in v0.2.3; v0.2.4 adds 9 cases for the host's umask, 2 assertions that the started host has it, and 19 for a power cut after the repair) (about 7 minutes on a quiet machine, up to 14 under load). Real launchd jobs with
throw-away `io.woowtech.pa-shtest.<pid>.*` labels, fake hosts under a fake home, a stub of the
Omnigent server API on 127.0.0.1 (which reproduces the server's host rotation) and fakes of the
plugin's `pi-omnigent repair` and of pi-web's resume. It never touches `~/.omnigent`,
`ai.omnigent.*`, `io.woowtech.pi-agent` or a real server. See docs/MACOS-CUTOVER.md.

| section | passed | what it proves |
|---|---|---|
| 0 config merge | 15 | adopts host id + name; adds what is missing; never overwrites; added providers lose `default`; two servers refused; omnigent's own `load_providers` parses the result; `extend_path` |
| 1 baseline | 8 | fake old launchd host + fake install both connected, conversations bound as seeded |
| 2 refusals, dry run | 29 | `enable` refuses a live or loaded old host; a dry run changes nothing (whole-tree checksum) and never runs the plugin CLI; every blocker (busy conversation, foreign host, old host offline, login not confirmed, install too old, plugin unpatched) |
| 3 cutover | 61 | plists parked byte for byte and disabled; `~/.omnigent` parked + linked + hard-linked; identity adopted; the plugin's repair ran once, under `env -i` (a decoy variable did not leak), with the real home, **before** the service started; host runs with the real HOME and the old PATH appended; the **server** shows the same host online, same name, all 14 conversations bound, **no row rotated**; an unpinned host in this install's directory is not "ours" |
| 4 restart | 9 | a detached job survives its killed parent, replaces the host, removes its own plist |
| 5 uncutover | 20 | plists, parked directory, config, `connection.json` and `state.json` back byte for byte; journal archived; the old host online again with its conversations |
| 6 forced failures | 90 | six cycles (the server renames the host; the server drops the bindings; the host cannot start with session home; the repair fails; the repair "succeeds" without saving the receipt; the service does not come up), a worker killed half way and recovered at the next login, and a rollback that cannot confirm everything reporting INCOMPLETE until `uncutover` finishes it: each ends with everything as before, byte for byte |
| 7 / 7b / 7c enable, disable, restart | 23 | `enable`/`disable` leave the fake home byte for byte as it was; restart with session home alone moves the host to the real HOME and back; an unhealthy session home is reverted by the restart itself |
| 8 negative control | 2 | a new host id under the old name rotates the old row and repoints the conversations (what adoption avoids) |

Linux regression (Ubuntu 24.04, isolated `/tmp`): `bash -n` of `pi-agent-session-home`,
`pi-web-start.sh`, `pi-agent-env.sh`, `install.sh`; `pi-agent-session-home status` takes the unchanged
Linux path; the Darwin block of `pi-web-start.sh` is a no-op on Linux even with a state file present.

Not covered: the real `ai.omnigent.host` job's shutdown behaviour; the real plugin's `repair` (faked
from its source); the server's real reaction to a reused host id; Omnigent.app at run time; macOS
privacy prompts for the new host program; a real reboot mid-cutover; a real MacBook.

## The `pi` wrapper under session home — validated 2026-11-03

`tests/pi-wrapper-session-home.sh`: **12 passed, 0 failed**, hermetic (a temp directory and a fake
node that only reports its environment). It pins which HOME and which Pi data directory the
wrapper hands to pi with session home off and on -- including that a user with **no** Pi
configuration of their own keeps the install's data dir -- and it **fails against the wrapper
published in v0.2.2** (4 of the 12, the cases where the user has a Pi of their own): run it
with `PI_TEST_WRAPPER=<older pi>` to see the bug it guards. The bug was found on the first Mac
cut over: Omnigent's own verification of the Pi engine answered `MODELS_UNAVAILABLE` (claude
verified fine), because the scoped pi kept the user's HOME but read this install's empty data
directory instead of the user's own `~/.pi/agent`. See docs/SESSION-HOME.md.

## Release 0.2.4 — the three suites added after the first real pkg install over a cut-over Mac

Run from a shell with a strict umask (077) on purpose: that is the condition that exposed all three.

| suite | what it pins | result | watched to fail before the fix |
|---|---|---|---|
| `tests/session-home-macos.sh` (nine new cases + two assertions) | the host a cutover starts gets the replaced job's umask (its plist's `Umask`, else 022), not the worker's strict one; a restart keeps it | 292 passed, 0 failed in all | yes: the host had 077 (1 failure) and the helper did not exist (9) |
| `tests/build-macos-pkg.sh` | an unsigned pkg built under umask 022 **and** 077 has a payload that other users can read and enter, with `install.sh` and the installed scripts executable for them | 8 passed, 0 failed | yes: under 077 the payload directory itself was 700 and every script lost its bits (3 failures); with the first two defences removed the build refuses on its own check (`PI_TEST_BUILDER=<mutant>`) |
| `tests/installer-rerun.sh` | the omnigent stage run twice over one install root, and over a half-made venv, exits 0; the stand-in uv refuses to create a venv over a non-empty directory, as uv 0.12 does; one check runs the real pinned uv | 7 passed, 0 failed | yes: the second run failed with uv's own message (3 failures) |

Measured on real Macs rather than in a sandbox (the commands are in OPERATIONS-GOTCHAS.md sections 17-20):

- a host's umask, through the host's own `mkdir` (the server's "create directory on a host" call):
  the cut-over host 700 (umask 077), the host restarted afterwards by pi-web 755 (022);
- macOS privacy consent for the install's `node`: one Mac *granted* for Desktop, Documents and
  Downloads (and `AllFiles` denied), the other *not decided* -- the preflight agrees with the
  unified log wherever the log has an answer;
- the v0.2.4 payload installed by `installer -pkg` over the cut-over MacBook: all nine stages, exit 0;
  config, receipt, state file, journal, the parked plists and the user's `~/.pi/agent` byte-for-byte the
  same; the host process kept running (same pid); the server still showed the same host row and all
  16 conversations bound; Claude and Pi verified afterwards; memory never below 33% free, the two
  Apple review demos running throughout.

## Cut-over Apple silicon Macs, real runs — 2026-11-03 to 2026-11-06 (MacBook Air M1, macOS 26.7.1, 8 GB; MacBook Air M2, macOS 26.4.1, 8 GB)

The two Macs the cutover was first run on (docs/RELEASE-0.2.3.md) stayed the test beds for the releases after it. The notes of
v0.2.5, v0.2.6 and v0.2.7 say Apple silicon is "covered by tests with stand-ins, not by a run"; this section records the runs
that were made there since. Each was checked against the server, not against what the Mac said: the host row and, for every
conversation bound to that host, its id, status, host and `created_at`, listed before and after and compared line by line
(`GET /v1/hosts`, `GET /v1/sessions`); a host's umask through the server's "create directory on a host" call, which makes the
host's own `mkdir` (OPERATIONS-GOTCHAS section 17); the engines through `pi-omnigent verify`, each opening one test conversation
that was deleted afterwards by the id in its own result (404 on a later GET). On the M1 the free memory, the swap and the two
review demo containers were read every 30 seconds.

| when (+0800) | Mac | what ran | result |
|---|---|---|---|
| 11-03 17:42-17:50 | M1, 16 conversations | `uncutover`; then a `cutover` cut off after its repair step (the worker, its sleep and the adopted host `kill -9`, their launchd jobs booted out) and both plists bootstrapped in one call, a login with a leftover worker; then `cutover` again | `ROLLED BACK - uncutover requested` in 31 s. The cut-off run: `ROLLED BACK - an earlier run was interrupted`, 22 s after the "login", the old host back online. The last `cutover`: `OK` in 44 s, the host it started with umask 022. The server list (host row and 16 conversations) was identical to the one taken before, after every step; Claude and Pi answered. Memory never below 33% free, the demos running throughout |
| 11-05 15:23-15:25 | M1 | the published v0.2.5 arm64 pkg, `sudo installer`, over the cut-over install | exit 0, "The upgrade was successful", about 2 min; nine stages OK, no error line in the install log; the host kept its pid; the server list identical before, after, and after the engine checks; umask 022; Claude and Pi answered. The plugin's `state.json` read phase `error` right after the install (the false HOST_PROCESS_MISSING that v0.2.6 removes) and `needs-verification` again once the engines had been checked |
| 11-05 15:34 | M2, 37 conversations | `pi-agent-session-home restart`, started by a job that waited until no conversation was answering | `RESULT: OK`; the host's umask 077 to 022 (the directory it makes: mode 700 to 755), the v0.2.4 fix now measured on the M2 too; the 37 conversations still bound; Claude and Pi answered |
| 11-06 07:13-07:16 | M1 | the published v0.2.7 arm64 pkg (sha256 `c07f5ace39f6...ab6ac8`), `sudo installer`, over the cut-over install | exit 0 in 2 min 14 s, "The upgrade was successful", nine stages OK, 0 error lines in 272 log lines. The host kept its pid (up 2 days 13 hours); host row and 16 conversations identical before, after, and after the engine checks; umask 022; Claude and Pi answered, and the host offers Pi's models (61). Config, receipt, session-home state, journal, the service's plist and the parked plists byte for byte the same; only `state.json` (the plugin rewrites it at each start), the scripts the release changed and the payload version differ |
| 11-06 07:27-07:30 | M2, 37 conversations, two of them in status `running` | the payload of that same pkg: `install.sh` run as the pkg's postinstall runs it (same environment variables, a login shell, the pinned pi-web URL and sha256) but as the user, without `sudo`: no pkg receipt, no `/usr/local/lib/woow-pi-agent` | exit 0 in 179 s, nine stages, 0 error lines. The 11 processes listed before (the host, tmux servers, claude) all still running, the host with the same pid; both `running` conversations still were afterwards, one of them the session that had scheduled the upgrade, which kept answering throughout; 37 conversations before and after, none missing (one idle conversation started a turn on its own, the only status change); umask 022; the installed scripts equal the payload's; the service's plist unchanged; Claude and Pi answered |

What v0.2.6 changed, as the plugin records it. `data/omnigent-plugin/boot.json`, `resumption`, read before and after the
upgrade of 11-06 on both Macs:

| | before (v0.2.5 and earlier) | after (v0.2.7) |
|---|---|---|
| M1 and M2 | `ok: false`, `error.code: HOST_PROCESS_MISSING` | `ok: true`, `resumed: true`, `host.connected: true` |

`state.json` stayed at `needs-verification` (`INCOMPLETE_CHAT_VERIFICATION`: not every installed engine has had a real reply
verified on that account), where v0.2.5 passed through `error`. The cost PR #3 names, a Mac no longer reporting a host that died
while the server still shows it online, was not exercised.

Not run: a real reboot (both Macs have FileVault on and no automatic login, so it needs someone at the keyboard); a wiped Mac;
Installer.app by hand; the pkg route on the M2 (its v0.2.7 went in through `install.sh`, as above); Codex in these engine checks
(Claude and Pi were verified); a host that dies while the server shows it online.

## Intel Macs — validated 2026-11-04 (13" MacBook Pro 2017, i5-7360U, macOS 13.7.8; MacBook Air 2020, i3-1000NG4, macOS 15.4.1; 8 GB each)

| suite | what it pins | result | watched to fail before the fix |
|---|---|---|---|
| `tests/intel-mac.sh` (new) | **A** the lock pins cryptography and argon2-cffi-bindings twice under complementary Intel / non-Intel markers, marks nothing else, hashes every pin · **B** the darwin patch adds `--constraints "$PI_OMNIGENT_UV_CONSTRAINTS"` to the plugin's own `uv tool install`, and on x64 only one run of the new omnigent with a 120 s limit before the 5 s probe (the real `installDependencies()`, a stand-in uv; idempotent) · **C** `pi-agent-env.sh` sets the variable on an Intel Mac that has the kept lock, and not before the omnigent stage, on Apple silicon or on Linux · **D** (pinned uv) a dry run on this machine picks the right pins, 94 packages; the Intel blocks equal uv's own answer to the command in the lock's header; a fresh Intel resolution still picks the wheel-less releases · **E** (Intel Mac) the venv, a constrained `uv tool install` and the patched plugin's own `installDependencies()` all succeed with source builds forbidden | 28 passed, 0 failed on each Intel Mac; on Linux x86_64 24 passed, 0 failed, E skipped | yes, each piece taken back to main in turn (on Linux): the lock 5 failures, the patch without the constraints edit 4, without the first-launch edit 3, `pi-agent-env.sh` 1 |
| `tests/installer-rerun.sh` (one new check) | the omnigent stage keeps the requirements it installed from, at `$PI_AGENT_HOME/omnigent/requirements.lock` | 8 passed, 0 failed (Linux and both Macs) | yes: `install.sh` as on main, 1 failure |

Measured on the two Macs:

- `scripts/build-macos-tmux.sh` on x86_64: tmux 3.8, 2.4 MB, `Mach-O 64-bit executable x86_64`, minos
  13.0, linking only `/usr/lib/libncurses.5.4.dylib`, `libSystem.B.dylib` and `libresolv.9.dylib`;
  台灣報告 round-trips with the cursor at column 8; jemalloc is the default zone (614,176 and 646,944
  bytes served during `tmux -V`). sha256 `477f49fc…` on the MacBook Pro, `ef81e38d…` on the MacBook Air:
  each Mac built with its own Command Line Tools, and the binaries differ.
- `tests/tmux-stress.sh` on those x86_64 builds, 300 s each: **0 aborts**, no crash reports -- 590 iterations
  on the MacBook Pro (533 copy-mode entries, 537 full captures), 449 on the MacBook Air (413, 407);
  footprint at the end 123 MB and 139 MB.
- an end-to-end install in the pkg's layout -- `tools/bin/tmux`, the macos-x64 pi-web tree as a local
  `PI_AGENT_PIWEB_ARTIFACT`, `UV_NO_BUILD=1`, its own `PI_AGENT_HOME`, every stage but `service`: exit 0
  on both. Then the plugin's own `pi-omnigent install-dependencies`, from an empty state directory, three
  times on each Mac: `ok: true`, `issues: []`, omnigent 0.16.0 every time (6.0 to 9.5 s).
- the same end-to-end before the first-launch edit ended in "uv finished, but the managed Omnigent
  executable is unavailable" on both Macs, although uv had installed everything. The first
  `omnigent --version` after a fresh install took 4.1 and 6.1 s on the i3, 4.0 and 4.3 s on the i5
  (0.5 to 0.65 s on every later run), and the plugin's probe allows 5 s. With `--compile-bytecode` it
  was 2.6 to 3.1 s: under the limit, but not by enough while pi-web is still starting.
- no native node module is compiled on an Intel Mac: the installed MacBook Pro has none under
  `build/Release`, and 16 prebuilt `.node` files in pi-web, 10 in the Paseo runtime.
- the release workflow, dispatched on the branch before the v0.2.5 tag (run 41826891068): all three
  legs green. On the `macos-15-intel` runner pi-web built and packed (146 MB artifact) and the tmux
  build passed every self-check (CJK at two columns a character, jemalloc the default zone, links
  only `/usr/lib`).
- not tried then: a Mac without the Command Line Tools (both had them by then). Tried later, with them moved away: see "The published v0.2.6 pkg on Intel Macs" below.

## Pi's models on a fresh install, and resume without /proc — validated 2026-11-05 (the 2017 MacBook Pro above, macOS 13.7.8, with another session running a JDK and Chrome on it; the 2020 MacBook Air above, macOS 15.4.1; Linux x86_64)

| suite | what it pins | result | watched to fail before the fix |
|---|---|---|---|
| `tests/model-options-hook.sh` (new) | **A** `omnigent-plugin-model-options-hook-patch.mjs` applies, is idempotent, version-gated, leaves a moved anchor alone · **B** it composes with the darwin patch in either order · **C** the real `installDependencies()` with stand-ins for uv and the tool's python: the patch runs after the install and before the plugin looks at the result, on install and on update, not otherwise, and no failure of it fails the install · **D** `wire` and the real `fetch` stage · **E** `pi-web-start.sh`, including a re-extracted plugin tree | 26 passed, 0 failed on the Mac and on Linux | yes, on Linux, each piece broken in turn: no run in the hook 6 failures, placed after the probe 3, errors escaping 2, `install.sh` without the calls 4, `wire` without the file 1, the start script without it 2 |
| `tests/resume-no-proc.sh` + `resume_no_proc_test.py` (new) | the darwin patch's edit: applies, composes with the guard and session-home patches in either order · the REAL `src/omnigent.py` through `resume()` against a stub server, with a stand-in `omnigent` that exits at once as the real one does when a host is running: unpatched `HOST_PROCESS_MISSING`, patched connected, also when the host comes back after a moment; a host that never comes back is still `HOST_CONNECT_TIMEOUT`; with a real `/proc` nothing changes | 11 passed, 0 failed on the Mac, where `/proc` really is absent (the real-`/proc` case skipped); 12 passed, 0 failed on Linux, `/proc` hidden from the module | yes, on Linux: the edit not applied 5 failures, the condition unchanged 4, the check removed everywhere 2 |

Unchanged suites over this tree: `host-name.sh` 138/0, `installer-rerun.sh` 8/0, `pi-wrapper-session-home.sh` 12/0 on both; `intel-mac.sh` 28/0 on the Mac, 24/0 on Linux; `build-macos-pkg.sh` 8/0 on the Mac.

Measured, `list-models` matches in the omnigent the plugin had just installed (0 unpatched, 4 patched):

| | v0.2.5 | with the hook |
|---|---|---|
| MacBook Pro: `pi-omnigent install-dependencies`, nothing else started | 0 | 4 |
| MacBook Pro: a real first service start, from an empty plugin directory | 0 | 4 |
| MacBook Air: a real first service start, after a full install | not run | 4 |
| Linux: `pi-omnigent install-dependencies`, nothing else started | not run | 4 |

- The plugin had its omnigent 39, 46 and 76 s after those first starts (10, 40 and 63 s in earlier runs). In none of them had
  the start script's own step run: there was nothing to patch yet.
- A real pi-web restart (`launchctl kickstart -k`) with a connected host, on the MacBook Air, control then fix. v0.2.5's
  plugin: phase `error`, `HOST_PROCESS_MISSING`, from the first look at 15 s to the last at 120 s, with `connected=true`
  and the same host pid. With the edit: phase `needs-verification`, no issue, at every look for those 2 minutes, the same
  pid, and the catalog unchanged (claude 4, codex 3, pi 85). Each restart left one more `A host daemon is already running
  for this server` in `data/omnigent-plugin/host.log`: the duplicate host omnigent refuses (OPERATIONS-GOTCHAS section 6).
  No session was bound to that host, so a session running through such a restart was not measured here. It was later, through a whole upgrade: see "The published v0.2.6 pkg on Intel Macs" below.
- One more first start, at a load average near 50: `prepare()` threw, `boot.json` said `"phase": "error"`, and omnigent
  was not installed 6 minutes later. At load 7 the same install worked. See OPERATIONS-GOTCHAS section 21; the exception
  is swallowed, so the cause is suspected, not proven.
- Not run: `tests/session-home-macos.sh` and `tests/smoke.sh`, which use real launchd jobs or restart the service, on a
  Mac that was in use; the suites in the table on the MacBook Air; Apple silicon.

## The published v0.2.6 pkg on Intel Macs, and a Mac without the Command Line Tools — validated 2026-11-05 (the 2020 MacBook Air, macOS 15.4.1; the 2017 MacBook Pro, macOS 13.7.8)

| suite | what it pins | result | watched to fail |
|---|---|---|---|
| `tests/installer-rerun.sh` (5 new checks) | on a simulated Mac with no tools the omnigent stage exits 0, uv's `install_name_tool` call never reaches the stub, and the stand-in is gone afterwards; with the tools it reaches the real tool as before | 13/0 on the MacBook Air, 12/0 on Linux, where the real-uv check is skipped | the stand-in never put on `PATH`; the stand-in used even with the tools |
| `tests/claude-no-tools.sh` (new) | which git Claude Code finds through the `claude` wrapper. No tools: the stand-in, which exits 127, says how to get the tools, is not added twice, and runs the real git with its arguments intact once the tools are there. With the tools, with another git first on `PATH`, and on Linux: nothing changes | 9/0 on the MacBook Air and on Linux | the old wrapper; the stand-in on every Mac; no Darwin check; no check of which git is first |
| `tests/build-macos-pkg.sh` (2 new checks) | `installer -pkginfo` shows the pkg's name, at each umask | 10/0 on the MacBook Air | the title edit removed: 2 fail. The published v0.2.6 pkg prints nothing |

The published x64 pkg, `sudo installer`, downloaded with quarantine set (Gatekeeper: accepted, Notarized Developer ID):

| run | on | result |
|---|---|---|
| over an install | MacBook Air | exit 0 in 223 s. Payload root-owned, receipt 0.2.6, installed files owned by the user |
| over an install, a session's tmux and claude running | MacBook Pro | exit 0 in 165 s. Those and the host kept their pids; no issue at any look for 60 s |
| over an install, Claude's Bash tool writing a heartbeat every second | MacBook Air | exit 0 in 283 s. Heartbeat 420 beats, longest gap 2 s, the reply arrived; host, tmux and claude kept their pids |
| from zero, no tools | MacBook Air | exit 0 in 227 s, 0 compile lines, dependencies ok, phase `needs-login`. The dialog came up once |

No tools, on the MacBook Air. `/Library/Developer/CommandLineTools` renamed and put back on any exit; `xcode-select -p` fails; each run ends with a control, `/usr/bin/git`, which answers "No developer tools were found, requesting install" and opens the dialog, so a run with no dialog means something. **This is not a wiped Mac**, and Installer.app's windows were not walked through.

Before the fixes:

| what ran | dialog | stubs reached |
|---|---|---|
| every stage in turn, logging stand-ins for the stubs first on `PATH` | yes, in `omnigent` | 1: uv's `install_name_tool -id` on libpython |
| a logged-in install: the service idle for 60 s, between the host's timers | no | |
| `pi-omnigent status`, `pi-omnigent catalog`, `codex exec`, `pi -p` | no | |
| real sessions: Pi, Codex | no | |
| `claude --version`, `claude auth status` | no | 0 |
| `claude -p` | **yes** | 3: `git`, starting with `git -c core.hooksPath=/dev/null ... ls-files --error-unmatch -- :(icase).claude/settings.local.json` |
| a real Claude session | **yes**, 2 s after it was created | not logged: the host's `PATH` has no stand-ins |
| the same `claude -p`, stand-ins that exit 127 first on its `PATH` | no | 3, all to the stand-in for `git` |

With the fixes:

| what ran | dialog | stubs reached |
|---|---|---|
| the published payload with the fixed `install.sh`, in one go, then its first boot to the end (`boot.json`) | **no** | 0. Exit 0 in 162 s. The Pi patch on the plugin's omnigent: 4 matches |
| the final `omnigent` stage alone, real uv and real downloads, a scratch home | no | not logged; exit 0 in 41 s, the stand-in gone |
| the published, signed v0.2.7 x64 pkg through `sudo installer`, from zero, then its first boot to the end | **no** | not logged (the postinstall sets its own `PATH`). Exit 0 in 158 s, `Package name is Woow Pi Agent`, 0 compile lines, the Pi patch: 4 matches |
| a logged-in install with the `git` stand-in, the host connected, for 241 s: the host starting `bin/claude` by itself (19:25:22, 19:27:22) and a real Claude session | **no** | `/usr/bin/git` in the exec trace: none |

- The agent's own `git` in that Claude session, tools away: `command -v git` names the stand-in, `git --version` says `git: this Mac has no Command Line Tools. To install them: xcode-select --install`, exit 127. Tools back, the same session, not restarted: `git version 2.39.5 (Apple Git-154)`, exit 0, through the stand-in. A new session with the tools: `/usr/bin/git`, and the stand-in not on `PATH`.
- Before the fixes, real sessions with all three engines each ran one command through their own tool and replied, in 14 to 28 s. The dialog did not hold anything up: the stub fails at once.
- An exec trace (`fs_usage -w -f exec -e fs_usage`) shows the host's python running `bin/claude` twice about every 3 minutes (18:48:22, 18:51:22, and 19:27:22 in a later run; once also at 19:25:22, right after a session had ended), with the dialog up within a second of each before the fix. What it runs them for was not identified. It takes a running host: the from-zero install has none, and no dialog in its first boot.
- `claude -p` on that Mac was refused by the service with or without the tools, so it never did a turn. Its `git` calls come before that. The Claude sessions, which run the TUI, are not affected.
- As shipped, libpython's install name is `@rpath/libpython3.12.dylib`. uv renames it to the full path; the stand-in leaves it. The interpreter links `@rpath/libpython3.12.dylib` and finds it through its own rpath, so it runs either way (`import ssl` on one never renamed).

What misled these measurements, for the next person:

- The dialog ignores SIGTERM. `pkill` leaves it on the screen, and the next run sees it and blames its first stage. Use SIGKILL; launchd may still bring it back about 10 s later, once.
- A logged-in install that was made with the tools has no `python3` link, since `wire` only makes one on a Mac without them. Take the tools away afterwards and every discovery runs the `python3` stub, which a real tools-less install never does. Make the link for the test.
- `pgrep -f` on the dialog's name matches the shell running a command that contains that name. Keep the pattern out of the command line.
- `fs_usage` leaves out `sh` and others unless given `-e`, and for `posix_spawn` it can print a file action's path instead of the program: Claude's `git` shows up as its working directory.
- Taking the first boot's `list-models` count before `boot.json` exists reads 0: the hook runs after the first launch.
- A multi-line prompt reaches a Claude session as pasted text, and Claude may ask whether you meant it rather than run it. Send one line.

Over the tree released as v0.2.7, on the MacBook Air with no session on it: `session-home-macos.sh` 292/0 and `smoke.sh` 24/0, neither run for v0.2.6; `model-options-hook.sh` 26/0, `resume-no-proc.sh` 11/0, `intel-mac.sh` 28/0, `host-name.sh` 138/0, `pi-wrapper-session-home.sh` 12/0.

Not run: a wiped Mac; Installer.app by hand; `pi-omnigent connect` from the empty state, which would leave a permanent host row on the server; a `git` run by an agent under Codex or Pi, which has no stand-in.

## Allwinner H618 4 GB boards: Pi's gateway models, the CLI wrappers, Claude Code's updater, downloads — 2026-11-10

Found while testing v0.3.0-rc.3 (linux-arm64; pi 1.4.0, Claude Code 2.1.296, Codex 0.162.1) on 4 GB H618 boards,
2026-11-09/10. What was measured there, and what changed:

| on the boards | change |
|---|---|
| `anthropic/claude-fable-5.1` and `claude-sonnet-5.5`, through OpenRouter, passed `probe --apply`, then answered every real Pi turn with a LiteLLM error: the upstream provider declined the request. Asked directly (11-10), `anthropic/claude-haiku-5.5` took `max_tokens` 16 and refused 8000 | the probe asks each model for as much output as Pi will ask it for (its `maxTokens`, else Pi's 16384, cut to the window as Pi cuts it), in `max_completion_tokens` as Pi sends it, still with a one-line prompt |
| `models.json` had only `{id}`, so Pi assumed a 128000-token window and asked for 16384 output tokens: `litellm/qwen3-4b-local` (24,576 tokens) behind an MCP server's ~8.2k-token tool prompt failed every turn with `ContextWindowExceededError` | `set` and `refresh` take `contextWindow` and `maxTokens` from LiteLLM's `GET /v1/model/info` (`max_input_tokens`, `max_output_tokens`, the smallest across a model's deployments): `maxTokens` is the model's limit, at most half the window and at most 16384. No `/model/info`: entries as before, with a warning |
| with no default Pi took the first model listed, one that the upstream provider declined, so `pi -p`, Paseo's Pi and Omnigent's pi-native failed out of the box. With `defaultProvider` + `defaultModel` in `settings.json` a bare `pi -p` used `litellm/api-gateway/gpt-6-sol` | `pi-agent-litellm default MODEL`; `probe --apply` keeps a default that still answers, else makes the first model that answered the default and says so, and applies nothing when no model answered |
| the Paseo daemon runs `claude --version` and `codex --version` every 17.3 s, each also running the shared MCP/skills sync: about 6% of the 4-core board, about 60% of its idle CPU | the wrappers skip the sync when every argument is `--version`, `-v`, `-V`, `--help` or `-h` |
| in long-lived Omnigent claude-native sessions Claude Code ran `npm install -g @anthropic-ai/claude-code` about every 30 minutes; 2.1.319, then 2.1.321, landed in `node/lib/node_modules` next to the pinned 2.1.296, which the wrapper kept running | `DISABLE_AUTOUPDATER=1` in `pi-agent-env.sh`; a value the caller set wins |
| 11-09: the Omnigent plugin's GitHub release asset answered HTTP 504 to all five curl tries and the install stopped | `fetch_verify` uses a copy from `PI_AGENT_ASSET_CACHE` when there is one (sha256 still checked); retries 10 s apart, up to 10 within 300 s |

The suites, on Ubuntu 24.04 x86_64 in temp trees under `env -i` (the host's own install was not touched):

| suite | what it pins | result | against main |
|---|---|---|---|
| `tests/litellm.sh` (new) | **A** limits into `models.json` and `models-store.json`, the key stays a reference and lives in `litellm.env` only · **B** a gateway without `/model/info` · **C** the probe's `max_completion_tokens` per model, its one-line prompt, nothing written · **D** `--apply` prunes, keeps or picks the default, refuses when nothing answers; `settings.json` keeps its other keys, their order and its mode · **E** `default`: both spellings, refusals, a byte-order mark, Pi's lock (held: waits; stale: taken over) · **R** the real pi 1.4.0 (from npm) through `bin/pi` | 62 passed, 0 failed | 22 passed, 40 failed |
| `tests/cli-wrappers.sh` (new) | **A** which arguments skip the sync, the arguments intact · **B** `DISABLE_AUTOUPDATER=1` through the claude wrapper with only `HOME` and `PATH` (what Omnigent passes), and through `pi-web-start.sh` to pi-web; a caller's value wins | 19 passed, 0 failed | 7 passed, 12 failed |
| `tests/fetch-verify.sh` (new) | **A** the cache: the asset's own name, DEST's name, which comes first, a wrong copy refused, a copy and not a link · **B** curl's retry options, the hint on failure · **C** `install.sh fetch` while every download fails | 13 passed, 0 failed | 3 passed, 8 failed (C not run) |

What the real Pi did in R (the stub gateway counts a token as 4 characters, Pi estimates 3.5):

- `pi --list-models`: `qwen3-4b-local` 24.6K / 12.3K; a model with no limits 128K / 16.4K.
- a bare `pi -p`: the model in `settings.json`, asked for 16384.
- `qwen3-4b-local` with a one-line prompt: asked for 12288, what the probe asks for. With ~8.2k tokens of tool prompt:
  asked for 9338, 20,218 tokens in all, and answered. The same turn with the entry as main writes it (`{id}`): asked
  for 16384, 27,264 tokens in all, over the 24,576 — the boards' `ContextWindowExceededError`.

Also measured on that host: the real curl 8.5 through the new `fetch_verify`, against a server answering 504 twice,
retried twice 10 s apart and then passed the sha256 check, 20 s in all. And 50 × `claude --version` through the wrapper
(the real node and `pi-agent-share-state.mjs`, a stub CLI, load average about 14): main 5.9 s wall and 6.2 s CPU, this
branch 0.9 to 1.1 s wall and 0.9 to 1.0 s CPU, so about 105 ms of CPU less for each probe on x86_64.

Unchanged suites over this tree, same host: `pi-wrapper-session-home.sh` 12/0, `claude-no-tools.sh` 9/0,
`installer-rerun.sh` 13/0 (its real-uv check with the pinned uv), `model-options-hook.sh` 26/0, `resume-no-proc.sh`
12/0, `intel-mac.sh` 24/0 (E needs an Intel Mac), `host-name.sh` 132/0 with K skipped (no python with the omnigent
package).

Not run: anything on an H618 board with these changes; `smoke.sh` and `smoke-linux.sh`, which restart the service of an
install in use; the macOS suites; a real LiteLLM gateway (the stub is shaped from LiteLLM's `/model/info` and the errors
seen on the boards); a claude-native session left open long enough to show that no `npm install -g` follows.

## Pi Web's preview-mode secrets: the rotation helper and the start script — 2026-12-07 (Linux x86_64, Node 22.23.5; the real v0.2.17 `piweb-0.10.0-linux-x64` asset)

The v0.2.17 launcher started the server with the preview-mode id published in the tree, and a request that carried it in `x-prerender-revalidate` was served without the password and without the Host check
([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 23). `rootfs/bin/pi-web-rotate-preview.mjs` replaces the secrets in both files that carry them before every start, and `pi-web-start.sh` refuses to start without doing so.

| suite | what it pins | result | against main |
|---|---|---|---|
| `tests/pi-web-rotate-preview.test.mjs` (new, `node --test`, in CI) | the helper alone: new random values of the lengths Next generates, the same in both files · the rest of both files kept, style kept · owner-only (0600) whatever the umask or the old mode · a build without `server/preview-props.json` · symlinks followed, links kept · all or nothing: a malformed, missing, unreadable, wrongly shaped or unwritable file stops it before anything changes, no temp file left · a broken random source · no secret, path or message text in any output, the failure line a fixed phrase and an allow-listed code · the command line (symlink, relative path, import prints nothing) · a package root with spaces and non-ASCII characters · a byte order mark or other malformed input fails closed · a manifest of a few MiB · six launchers at the same instant (all succeed, both files whole and fresh, no temp file left) · other keys of `server/preview-props.json` kept in their places · the values come from the system CSPRNG (with `Math.random` forbidden and every clock frozen the helper still works and two runs differ) | 56 passed, 0 failed | cannot run: main has no helper |
| `tests/pi-web-start-rotation.sh` (new, in CI) | **A** the helper runs with the install's own node before the server, on the direct path and through the launcher shim; both files rotated, the same, 0600; nothing secret in the output; only the helper's own line reaches the log; an install root with spaces and non-ASCII characters in its path works on both paths · **B** a Next 16.3 build · **C** every start rotates again · **D** it refuses to start (exit 1, `[pi-web] refusing to start:` once, neither server nor shim run) when the props file cannot be replaced or is malformed, the manifest is missing, the helper or the install's node is missing, the helper fails after saying it worked, or exits 0 in silence, with no environment variable that turns it off (a set of guessable "skip" names is set and changes nothing); the refusal line carries the helper's exit code and its own line, never a path of the install or other output of the run · **E** a missing tree is exit 127, with or without the launcher shim, `set -euo pipefail`, nothing newer than bash 3.2 · **F** `install.sh wire` installs the helper (mode 0755, ahead of the start script) on a fresh install and over an older install, stops without it, and the installed script finds the installed helper | 99 passed, 0 failed | 16 passed, 83 failed |
| `tests/pi-web-preview-live.mjs` (new; by hand, and since 0.2.18 in `release.yml` on every tree it packages) | the real Next server, started through the real `pi-web-start.sh` on a private copy of an unpacked asset: with a password the published id answers 401 (no header 401, random id 401, the id the files hold now 200, the previous start's id 401); with no password and `Host: untrusted.invalid` 403, 200 with the id the files hold now; the tree itself is unchanged; no process is left. Prints status codes and booleans only | 25 passed, 0 failed | 15 passed, 10 failed (the published id answers 200 in both modes) |
| `tests/cli-wrappers.sh`, `tests/model-options-hook.sh` (their fake installs now carry the helper and a fake `.next`, because the real start script needs both) | as before | 19 passed, 0 failed · 26 passed, 0 failed | 19 · 26, all passed |

Mutation check on the first two suites: each of eight required mutants (skip the props file, skip the manifest, different values in the two files, drop 0600, exit 0 on failure, print a secret, the start script ignoring a failing helper, the start script not calling the helper) and nineteen more is killed by at least one test.

Not run: any macOS tree or macOS shell (`tests/session-home-macos.sh` was adapted to the new start script but needs a Mac); the linux-arm64 and macOS assets of the release; the Omnigent plugin's real launcher shim (the tests use a stand-in that runs the same `pi-web.js`); the genuine Ubuntu acceptance workflow.

## Antigravity candidate: the Omnigent first-run patch and the managed `agy` wrapper — 2026-12-08 (Linux x86_64, Python 3.12.3, bash 5.2.21 and a Linux-built GNU bash 3.2.0)

Omnigent's own Antigravity engine seeds every conversation's isolated Gemini dir from the user's real onboarding marker, so a first run that stopped early makes agy open its wizard in every conversation ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 24, which also says plainly what the patch means for the user's Terms of Service & Data Use screen). The managed `agy` wrapper keeps its own path as argv[0] so that Omnigent finds the process it launched (section 25). Both suites are hermetic (temporary directories; no `agy`, no network; the only thing written outside them is Python's bytecode cache for the two fixture excerpts, git-ignored `tests/fixtures/__pycache__/`) and both run in CI (`deployment-ci`, next to `cli-wrappers.sh`).

| suite | what it pins | result |
|---|---|---|
| `tests/omnigent-agy-onboarding-patch.sh` (new, in CI) | **A** the patch applies to excerpts of both validated releases (`tests/fixtures/agy-bridge-0.16.0-excerpt.py`, `agy-bridge-0.24.0-excerpt.py`), is idempotent, keeps the pristine file · **B** the patched function: a complete real marker is copied byte for byte, every other case (absent, all flags false, not JSON, a list, a string flag, empty, deeply nested, a directory, a FIFO that must not block) gets the synthetic marker; the unpatched function is the control that shows the bug · **C** the guards (version gate, anchor, unparsable and non-UTF-8 input, scope, read-only install, `--strict`); names planted beside the file (the old fixed temporary name, a dangling `bridge.py.orig` symlink) are not written through; the file's mode survives a strict umask; no temporary file is left; four concurrent runs, 16 rounds, with a reader that must never see a partial file · **D** the start-script block under `set -euo pipefail`, and the `install.sh` wire loop · **E** the installed omnigent's pristine `bridge.py.orig` when there is one (else its `bridge.py`) · **F** a file written by the first version of the script (`tests/fixtures/agy-bridge-0.16.0-excerpt.patched-first-helper.py`, a historical input: the first script's exact output, whose docstring wording is superseded by [OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 24; keep its bytes) counts as already patched and is left alone, and the documented refresh (restore `bridge.py.orig` through a new file, run the script again) is byte-identical to a fresh patch | 65 passed, 0 failed (68 where an omnigent is installed); also under GNU bash 3.2.0; about 6 s |
| `tests/agy-wrapper-argv0.sh` (new, in CI) | the wrapper's own path is argv[0] and `pgrep -f bin/agy` finds the process, with its argument kept and its name still `agy`; the old way of starting the binary is the control that `pgrep` does not see; exit status, the HOME refusal and the SHA-256 guard are unchanged | 10 passed, 0 failed; also under GNU bash 3.2.0 |

Mutation check on the first suite: the first version of the script (shared temporary name, check-then-copy backup, narrow read errors, no regular-file guard in the helper) fails 13 of its checks; a helper without the regular-file guard fails 3 and one with the narrow `except` fails 3; against the first version the concurrency check failed in 6 of 6 runs at 16 rounds (it depends on timing, the other checks do not). The wrapper suite fails 2 of its checks against a wrapper that ends in `exec "$BIN" "$@"`.

Not run: macOS (the wrapper was deployed to a Mac whose `/bin/bash` is 3.2.57 and ran there, but these suites were not); a real Omnigent host or a real `agy` (nothing in them needs one, and where agy records the data-use choice was not checked).

## agy and its own updater — 2026-12-15 (Linux x86_64, bash 5.2.21)

agy replaces its own pinned file when it can write the directory that holds it, and the wrapper then refuses the result ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 26, which also has the measurements on the real binary). `tests/antigravity-installer.sh` runs the real `stage_antigravity` on an offline archive whose `agy` is a stand-in that follows those measurements: at launch it replaces itself when the directory is writable, unless `AGY_CLI_DISABLE_AUTO_UPDATE` is exactly `true`; `update` ignores the variable.

| what it pins | how |
|---|---|
| the release directory is 0555 after an install, after a second install over a directory that was left writable, and for the repair copy made after drift | mode read back each time; the version pointer does not move when the pinned file is already right |
| the read-only directory alone is enough | the binary started directly, without the wrapper and without the variable, and `agy update` through the wrapper: file and receipt still agree, nothing left beside them |
| the wrapper's variable alone stops the update at launch | the directory made writable again, one launch; a caller's own `AGY_CLI_DISABLE_AUTO_UPDATE=1` is overridden |
| the stand-in really does replace itself | control with neither protection: the file changes |

The suite fails on the previous source, with only the wrapper changed, and with only the installer changed. The cases that depend on directory permissions are skipped for root, which ignores them. On macOS the full installer job (`tests/macos-installer.mjs`) runs `agy update` on the real pinned binary and requires it to fail with the file unchanged.


## Plugin patches follow the plugin pin — 0.2.19

The four install-time plugin patches (`rootfs/bin/omnigent-plugin-darwin-patch.mjs`, `-host-name-guard-`, `-model-options-hook-` and `-session-home-patch.mjs`) each carry the plugin versions they were validated against. For any other version they print `SKIPPING` and exit 0, so that a plugin the kit has not seen never breaks an installation. For a build that is the wrong default: pin a new plugin in `lib/pins.sh`, forget one of the four lists, and the plugin ships without that patch (the macOS `flock` and constraints edits, the host-name guard, the session HOME, the model-options hook) while most of the suites still pass. A second run "changes nothing" just as well when the first run did nothing, and `native-maintenance-consumers.test.py` named its own archive and never looked at the pin.

`tests/plugin-patch-coverage.mjs` closes that. It reads the two lists from the scripts' own source and checks, for the pinned plugin and for every `candidate-packages/woowtech-pi-omnigent-plugin-*.tgz`:

- the pinned archive is vendored, has the sha256 that `lib/pins.sh` pins and says the pinned version in its `package.json`, and the plugin installs the Omnigent that `PIN_OMNIGENT_VERSION` pins
- each script lists the version in `EXPECTED_VERSIONS` (the pinned one also in `MAINTENANCE_AWARE_VERSIONS`), and the four lists agree with each other
- each script, run alone on a fresh copy of the pinned plugin, exits 0 without `SKIPPING` or `WARN:`, writes the markers it owns, leaves valid JavaScript, and a second run changes nothing. Without `--pinned-only` the four scripts do the same, twice, on every older vendored archive: adding a plugin must not break the older ones.

It prints `ok` / `no` lines and `SUMMARY passed=N failed=M skipped=0`, and exits 1 on any `no`. `model-options-hook.sh`, `resume-no-proc.sh` and `intel-mac.sh` run it as their section 0 (through `tests/plugin-patch-coverage.sh`), `host-name.sh` runs it as a suite of its own, and `native-maintenance-consumers.test.py` runs it in full and takes its archive, sha256 and version from `lib/pins.sh` instead of naming one. So a pin bump that leaves one list behind fails all five, each time with the name of the script and the version. `tests/macos-installer.mjs` (macOS only, not part of this change) checks the darwin patch's markers in the installed plugin, and that the model-options hook has patched the Omnigent that the plugin installs.

Also changed for a plugin that installs Omnigent 0.23.0, such as 0.3.45: the stand-in Omnigent of `model-options-hook.sh`, `intel-mac.sh` and the consumers fixtures reports the pinned version (a fixed `0.16.0` is a drifted Omnigent to that plugin), and the fixtures pass the plugin's `inUse` and `diskLow` options, which older plugins ignore, so that no real `/proc` scan or `statfs` decides a result. The guard receipt of the consumers fixtures takes its core version and audited sha256 from the plugin's own `src/native-maintenance/source-lock.json`. `model-options-hook.sh` has new cases for a managed Omnigent of another version: replaced once with `--force` in copy mode, then both Python patches, then the guard (also for darwin on x64, with `--constraints`, against the stand-in uv); left pending, with nothing replaced or patched, while a process runs from it or the disk is nearly full. For a plugin without `src/upgrade.mjs` the same case asserts that nothing is touched.

```sh
node tests/plugin-patch-coverage.mjs                 # everything, including the older vendored archives
node tests/plugin-patch-coverage.mjs --pinned-only   # what the shell suites run
```

## Omnigent on a new installation — 2026-12-16 (Linux x86_64, bash 5.2.21 and 3.2.0)

Up to 0.2.17 the Omnigent plugin never installed its own Omnigent on a machine that got Pi Agent for the first time, and Omnigent could not be connected there ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 27).

| suite | what it pins | result |
|---|---|---|
| `tests/omnigent-fresh-install.sh` (new, in CI) | the real omnigent stage, the real plugin and the real lookup of Agent Connect, with a stand-in for uv and an install root with a space and a quote: the commands in the installer's venv hand over to the plugin's copy with the same arguments and exit status, and fail with the next step while there is none; the plugin installs its own copy, has that one checked, and installs nothing the second time; Agent Connect finds the same Python as before. Control: with the command that uv writes, the plugin installs nothing and has the installer's copy checked | 16 passed; 13 of them fail with the stage of 0.2.17 |
| `tests/model-options-hook.sh` | both Omnigent patches run right after the plugin has installed its Omnigent and before it looks at the result; when one of them is missing, fails or cannot start, the other one runs and the installation goes on. Where uv fails in what an interrupted installation has left, or writes a command that the guard would refuse, the plugin has it built anew, once, and otherwise calls uv as before | 43 passed |
| `tests/native-maintenance-consumers.test.py` | the same order in front of the plugin's guard; for an old plugin that one block, and since 0.2.19 the comment of the uv-constraints edit, are the only differences from what the older scripts leave | 7 passed |
| `tests/test_owned_native_acceptance.py` | the Ubuntu acceptance stops unless the plugin has installed its own Omnigent, accepts it, and both patches are in it; it refuses a private folder whose path is too long for uv | 2 of the 46 |
| `tests/macos-installer.mjs` (macOS job, both architectures) | the same with the real Omnigent on a Mac: no working `omnigent` command before, one that the plugin accepts after `pi-omnigent install-dependencies`, and again after the installation was reduced to what an interrupted one leaves | in the macOS job |

52 deliberately broken copies of the stage, of the plugin overlay and of the acceptance step each fail at least one of these suites, and an unchanged copy passes.

By hand on an Ubuntu 24.04 laptop, with the real uv 0.12.10, the real Omnigent and the plugin's real guard:

| what was done | result |
|---|---|
| the public 0.2.17 into an empty folder as the README says, but without the service stage, then this version over it | 0.2.17: `DEPENDENCIES_MISSING` (`unsafe-source-file`) before and after a start of Pi Web, and after `repair --update`. This version: installed in 72 seconds; 44 seconds after the start of Pi Web the plugin had its own copy with both patches, accepted by the guard (`needs-login`); a skill and a session that were there before are unchanged |
| this version into an empty folder, the same way; then `pi-omnigent repair`, then two starts of Pi Web | before: `omnigent` exits with 69 and `pi-omnigent status` has no `issue`. After `repair` (51 seconds): the plugin's own copy with both patches, `needs-setup`. After each start: `needs-login`, nothing installed again |
| everything killed while the plugin was installing its Omnigent, at 8 moments of the download and at 16 points of the copying; then the installation asked for again | 20 of the 24 stops left an unfinished installation; all 20 ended with a copy that the guard accepts. At the other 4 the installation had already finished |
| the same with the plugin's own call of uv alone, to see what the overlay is for | stopped during the download: refused by the guard in 3 of 4 cases. Stopped while copying: the next installation failed in 8 of 8 cases, and in one of them every later one |
| `pi-omnigent install-dependencies` typed 10 seconds after a start of Pi Web, while that was still installing, on a machine where no installation had been interrupted | both end with the accepted copy. With `--force` every time, both failed |
| the same after an interrupted installation, with real uv, the real plugin and a stand-in for Omnigent (seventh and eighth AI reviews) | both take the forced path. Seventh review, with the plugin's guard replaced by a stub: over 60 rounds both ended well in 2; with a stand-in that installs in about 15 seconds, 10 of 14 rounds left a half removed environment while one of the two had reported success. Eighth review, with the real guard and a stand-in that it accepts: 37 of 41 rounds left a half removed environment, and in none of them did either call report success; in the other 4 the environment was fine. Not run with the real Omnigent. `docs/OPERATIONS-GOTCHAS.md` section 27 says to use `repair` |
| `pi-omnigent repair` typed at the same moment | `OPERATION_BUSY`, and Pi Web goes on |

## 0.2.19 infra: the Omnigent pin and lock, `pi-agent doctor`, the disk check — 2026-12-17 (Linux x86_64, bash 5.2.21, Node 22.23.4, Python 3.12.3, uv 0.12.10)

Written and run by AI agents; no person has read the code or these results. Only the parts of 0.2.19 that move the Omnigent pin and make the install safer are here; the patches of the other changes of this release have their own tests.

| suite | what it pins | result |
|---|---|---|
| `tests/omnigent-pin-consistency.sh` (new, in CI) | one Omnigent release in `lib/pins.sh`, in the lock (`omnigent`, `omnigent-client`, `omnigent-ui-sdk`), in the pinned plugin's own pin and in the plugin's maintenance guard (`MAINTENANCE_CORE_VERSION` or the older comparison, and `source-lock.json`) | 5 passed, 2 failed while the bundled plugin is the 0.16.0 build, on purpose (the plugin's pin and its guard); 7 passed on a scratch copy that pins plugin 0.3.45-antigravity.0 |
| `node --test tests/pi-agent-doctor.test.mjs` (new, in CI) | every verdict of `pi-agent doctor` on stand-in folders and processes; a planted token, error text, environment variable and command-line argument never reach the output; a file-system spy shows `tool_relay.json` is never opened; a FIFO in its place does not hang the check; the host search against a planted `/proc` (`PI_AGENT_DOCTOR_PROC_ROOT`, test only: no `/proc` at all as on a Mac, an empty one, one with hosts), and on a Mac the real no-`/proc` branch | 32 passed on Linux (25 before the planted `/proc`; the test of the real branch is skipped on Linux and runs only on macOS, where the macOS job now runs this file, not yet run there) |
| `bash tests/disk-preflight.sh` (new, in CI) | the sizes `install.sh` asks for per stage and per state, `PI_AGENT_MIN_FREE_MB` (a number, `0`, nonsense), a `df` that fails, and that a refusal changes nothing (the Antigravity marker is written and removed only after the check); a stand-in `df` is put in front of the real one and no stage is run; in the section that runs the real `install.sh` every program a stage would use (`curl`, `wget`, `git`, `npm`, `npx`, `uv`, `node`, `tar`, `sudo`, `apt-get`, `dnf`, `brew`) is a failing stand-in first on the `PATH`, so a check that stopped refusing ends in a FAIL that names the call and not in a download or a build | 68 passed (66 before the stand-ins); in CI, and on the macOS runners (not yet run there; also run here under a Linux-built GNU bash 3.2.0, 68 passed) |
| `tests/model-options-hook.sh` | the hook patch's uv-constraints edit and disk hint, byte for byte the darwin patch's edit, in either order; the doctor is installed by the wire stage | 57 passed (43 at 0.2.18) |
| `tests/intel-mac.sh` | the constraints now on every platform; the lock resolves with uv 0.12.10 | 26 passed with `PA_TEST_OFFLINE=1`; 32 passed with network and the real uv (section E needs an Intel Mac and was skipped) |
| `tests/native-maintenance-consumers.test.py` | the patches in front of the plugin's guard | 7 passed |
| `tests/host-name.sh`, `tests/resume-no-proc.sh`, `tests/installer-rerun.sh`, `tests/omnigent-fresh-install.sh` | they no longer name 0.16.0 where they need the pinned release | OK; 12 passed; 16 passed; 16 passed |
| `tests/test_owned_native_acceptance.py`, `tests/test_owned_ci_authority.py`, `tests/test_owned_process_custody.py` | the frozen installer inputs and the component source | red from the first commit of this release that changes a frozen file (`VERSION`, `install.sh`, `lib/`, `rootfs/bin/`, the lock, the workflows, this page) until the pin chain is recomputed with the release tools, which is the last commit of the series |

Run one at a time, under `umask 022` (the machine's own `umask 002` fails the owned suites on an unchanged tree) and with `PA_TEST_OFFLINE=1` except where it says network. Not run: `tests/macos-installer.mjs` and the macOS workflow (no Mac), Windows and WSL2, the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need network and `npm ci`), and every real host.

By hand, with the real uv 0.12.10:

| what was done | result |
|---|---|
| the lock resolved again for Omnigent 0.23.0 with the old lock's pins as constraints, for x86_64-manylinux_2_36, aarch64-manylinux_2_36 and aarch64-apple-darwin | x86_64 and aarch64 Linux: 94 packages, the same pins and hashes; they differ from the 0.16.0 lock in four pins (`omnigent`, `omnigent-client`, `omnigent-ui-sdk`, `certifi`); Apple silicon: the same pins, 92 packages (no `jeepney`, `secretstorage`); the new hashes match what PyPI lists; the Intel pins are unchanged |
| `uv tool install --force` over an existing tool environment, with tiny local wheels | the old environment is removed before the new one is built, so replacing one release by another adds only to uv's cache: the disk check allows 150 MiB for that and 1200 MiB for a first install |
| a fresh full install, as the check adds it up | 6249 MiB with Antigravity (5993 for the stages and 256 as margin), 5616 MiB without (the plan of that day; the plan was changed twice afterwards, see the integration section at the end: a fresh install is 5769 MiB with Antigravity and 5136 MiB without, an update over 0.2.18 4033 MiB); a re-run over an installation with a source-built Pi Web 2059 MiB, with a prebuilt Pi Web 1472 MiB. These are estimates from sizes measured on this machine, not a measurement of a whole install |
| the scratch copies of this branch with the plugin build 0.3.45-antigravity.0 pinned in `lib/pins.sh`, and `0.3.45-antigravity.0` added by hand to the version lists of the four plugin patch scripts | the three edits of the hook patch apply to its `src/installer.mjs`, which still parses; `tests/omnigent-pin-consistency.sh` 7 passed, `tests/model-options-hook.sh` 57 passed, `tests/intel-mac.sh` 26 passed (offline), `tests/native-maintenance-consumers.test.py` 7 passed, `tests/host-name.sh` OK, `tests/resume-no-proc.sh` 12 passed, `tests/omnigent-fresh-install.sh` 16 passed, `tests/installer-rerun.sh` 16 passed. Without the list change the patches decline that plugin version (`tests/model-options-hook.sh`: 23 passed, 34 failed), as they are meant to |

## 0.2.18 review fixes: the Node and Antigravity stages, the launch of agy, the release gate — 2026-12-15 (Linux x86_64, bash 5.2.21)

AI reviews of the commits `c1066add0019204b0168f6b898f2e8f8d0595bbc`, `2d6155b1c7a74c09f7374b37bdb9ee62f41aef77`, `07ed86ce1a7f6523ac0565c5ebe189821ee9fac2` and `057941de2f4dc3a6e9329215c0e84fc57bf06bfb` confirmed 23, 21, 13 and 5 findings (all of them, and any later review: [OWNED-DRAFT-AUTHORITY-REVIEW.md](OWNED-DRAFT-AUTHORITY-REVIEW.md)). These suites hold the behaviour that was changed for them. All are offline and use temporary directories; `curl`, Google's archive, `systemctl` and `agy` are stand-ins.

| suite | what it pins now | result |
|---|---|---|
| `tests/node-sha256.sh` | a Node left by 0.2.17 or earlier is replaced once when the folder holds only Node's own files; with extra commands, packages or links in it, the pinned version stays in use with a warning that lists them all, and any other version makes the stage stop before it changes anything | 52 checks passed |
| `tests/antigravity-installer.sh` | a failed or broken download leaves nothing behind, costs a fresh default install only agy, and is tried again at the next run; asked for by name it is an error; Ctrl-C ends the installer; an intact release is not downloaded again, a changed one or another pin is; foreign files in the way are refused before the download; which stages each setting selects, in order; the removal commands of [ANTIGRAVITY.md](ANTIGRAVITY.md); each of its `mv` failing; what a killed run left is swept up, also where `tmp` is a link, but not what a running one uses or a file of the user's with a similar name; two runs at once | passed |
| `tests/agy-session-helper.test.mjs` (new) | the real wrapper and helper against a stand-in shared runtime: agy starts whatever the helper meets and nothing else writes to its stdout; only launches that start a conversation share anything; agy waits 3 seconds at most, for other launches and the sharing together, and only where nothing is shared yet; a detached second process does the rest and ends by itself; an Omnigent conversation waits for its own copy, for a bounded time; a settings file that is not plain JSON or has no usable `mcpServers` is left alone and named in one line; a `--gemini_dir` that Omnigent did not make for a conversation is not touched, 33 ways to be wrong; turning sharing off still cleans up; the pinned file is read again when the file system shows any change, and only then | 13 passed, about 90 s |
| `tests/cli-wrappers.sh` | added: `claude`, `codex` and `pi` start although the sync before them failed, also with stderr closed or without a reader | 37 passed; 6 of them fail with the wrappers of 0.2.17 |
| `tests/antigravity-session.test.mjs` | with the real shared-runtime archive, Pi SDK and Omnigent code, a stand-in agy and a private HOME: Omnigent starts the managed agy; the shared MCP server of a conversation answers and lists its tools; Omnigent's own entry, the login and what belongs to the user stay as they are | 2 passed, **by hand**: no CI job runs it, because it needs an installed Omnigent |
| `tests/installer-rerun.sh` | the service stage over a Pi Web that is already running: the log names the restart that is still to be done, and the installer does not do it itself | 16 passed |
| `tests/test_owned_native_acceptance.py` | the installed plugin holds its 40 files and one link, the one to the packages of Pi Web; the fixture gets that link from the lines of `install.sh` that make it. A link that is missing, leads elsewhere, is a folder or a file, or sits deeper is refused | 46 passed (2 of them belong to the next section); 3 fail with the check as it was before |
| `tests/test_owned_ci_authority.py` | `release COMMIT` with real Git and the real controller: refuses a draft, a changed bound file (also one of the same length, or with only another mode), another commit, a checkout that is not clean, and a commit in which anything but the record of the review changed since the last reviewed one, also when the name of an added file differs from a file of the record only by a space or a line break; `release.yml` asks it before anything else and cannot publish without it, starts every packaged tree once more, and publishes only the files this build made from this commit; the recorded label and the review record agree; lock, handoff and archive agree with each other | 68 passed |

Deliberately broken copies, each of which has to fail at least one of these suites: 50 of the installer (Node, Antigravity and service stages), 105 of the launch (wrapper and helper) and 86 of the gate (controller, lock, workflows; 44 of them were made by a reviewer). All are caught, and unchanged copies run through the same scripts pass. That was not so at first: of the copies the third review made, 14 of the gate and 7 of the launch got through, and before that some of ours; a case was added for each.

On 2026-12-17, on the same laptop while it was busy (load average about 12 on 16 CPUs, 3 GB of memory available), one run of `tests/test_owned_native_acceptance.py` stopped with `TEARDOWN_UNCERTAIN` in the test of the time bound (`sleep`): the last record of the test's process supervisor was not the proof that the process tree had gone. The four runs right after it passed, three of the process tests alone and one of the whole suite. That is the safe direction: the driver reports a teardown it cannot prove as uncertain, never as done. The real acceptance uses the same code and can stop the same way on a busy machine.

For this change the owned Ubuntu acceptance had not run since 2026-12-05, because a draft is refused before it starts. The check of the installed plugin that was added that evening refused every real installation, for that one link. A rehearsal on another Ubuntu 24.04 host on 2026-12-16 showed it: the real controller, driver and installer, with the Pi Web tree that a trial run of the release workflow had built (run 49554466859) in place of the job's own build step. With the check corrected, and with the step for the plugin's Omnigent that came later, the same rehearsal completed all 14 steps and left no process behind; bounds that this busy host exceeds had been raised in the copy that was rehearsed ([OWNED-NATIVE-ACCEPTANCE.md](OWNED-NATIVE-ACCEPTANCE.md)). Then the whole job ran on a GitHub runner, its own build step included, from a throwaway branch in which only the refusal of a draft had been taken out: all 14 steps completed within the unchanged bounds (run 49632771780).

`deployment-ci` runs all of them on Ubuntu except the one by hand. The macOS installer job runs `node-sha256.sh`, `antigravity-installer.sh`, `cli-wrappers.sh` and the launch suite, the shell suites under `/bin/bash` 3.2, before the full installation. The one by hand, with `PA` as the directory of an install that has Omnigent (it only reads there):

```sh
PI_TEST_OMNIGENT_PYTHON=$PA/data/omnigent-plugin/uv/tools/omnigent/bin/python \
PI_TEST_SHARED_ARCHIVE=$PWD/candidate-packages/woowtech-pi-agent-shared-runtime-0.1.7-antigravity.1.tgz \
PI_TEST_SDK_ROOT=$PA/piweb/lib/node_modules/@agegr/pi-web PI_TEST_NODE_MODULES=$PA/shared-runtime/node_modules \
  node --test tests/antigravity-session.test.mjs
```

Start-up times of the wrapper and the sharing, and how they were measured: [ANTIGRAVITY.md](ANTIGRAVITY.md#start-up-time). The same measurement before this change, on the same laptop: every `agy acp` 3.1 to 3.2 s, `agy models` 2.8 to 4.0 s; with a quarter of a core every `agy acp` 18 to 19 s. Of eight Omnigent conversations started at once four had the shared tools; now all eight have them. Omnigent's macOS login check, replayed for two minutes with its own code, took 41 % of a core; now 3 %.

## Omnigent 0.23.0 patches: the Antigravity model switch, the one step that applies them, the onboarding patch on 0.23.0 — 2026-12-17 (Linux x86_64, Python 3.12, bash 5.2.21 and a Linux-built GNU bash 3.2.0)

[OMNIGENT-PATCHES.md](OMNIGENT-PATCHES.md) describes the patches and the step. The suites are offline and use temporary directories only; HOME and PI_AGENT_HOME are temporary directories too, so nothing of the machine's own Omnigent is looked at. No agy, tmux, Omnigent host or Pi Web is started; the only processes started are short-lived fake hosts (a sleeping Python whose interpreter path is inside a temporary tool directory), killed by pid. Written and checked by AI; nobody has read or reviewed the suites or the code.

| suite | what it pins now | result |
|---|---|---|
| `tests/omnigent-agy-model-switch-patch.sh` (new, in CI) | **A** the five fixture files (`tests/fixtures/omnigent-0.23.0`) are the wheel's own bytes (`SHA256SUMS`, and the RECORD digests of the wheel in `PROVENANCE.txt`), licence and notice are there, the patch's tables agree with them and with the pinned SHA-256 of the files that were run on the test bed · **B** it applies: six files, the pinned bytes, `.orig` of the five that existed, modes kept, a file that is a hard link into a package cache not written through, `--check` writes nothing, a second run changes nothing · **C** with the onboarding patch on `bridge.py`: either order gives the same bytes (pinned), `.orig` is the release's file, each says "already patched" afterwards · **D** every guard refuses, writes nothing and exits 0 (1 with `--strict`): each of the four gated files changed, a foreign `models.py`, another `inject_model_command`, the anchor gone or twice, a helper the function needs gone, a `bridge.py` that is not Python / not UTF-8 / missing / a symlink, other releases, no or two dist-info · **E** a read-only directory stops it part way, what was written parses and the next run completes it; a symlink or dangling symlink where `.orig` goes is not followed; four concurrent runs, 8 rounds, with readers that never see a partial file · **F** `--tool-dir`, the scope of `PI_AGENT_HOME`, the default roots · **G** every imported name exists, and every free name of `inject_model_command` is defined in `bridge.py` (an `ast` check independent of the patch's own) · **H** `inject_model_command` against a fake tmux with synthetic screens (27 scenarios: a normal switch, "Model already set to", a draft, a busy agy, no picker, no confirmation, an earlier confirmation, a dead terminal, invalid ids and names), with the text of 2026-12-05 rebuilt as the control that fails the scenarios of its two bugs; `models.py` against a fake `agy models` (the 1.5.25 sample, escape codes, bad rows, duplicates, errors, the 60 s cache) · **I** with `PA_TEST_OMNIGENT_PYTHON`: the patched copy of the real package imports and H runs on the real module | 73 passed, 0 failed; 76 with section I, run with the 0.23.0 test bed's Python (the test bed's package also carries two server-side edits of its own, which are not part of the patch); 73 under GNU bash 3.2.0 |
| `tests/omnigent-apply-patches.sh` (new, in CI) | **A** the table: every row's file exists and keeps the contract (options, prefix, exit codes, `--check` writes nothing, a second run changes nothing), the order and flags of the three rows, the step is standard-library only, `--help` carries the contract · **B** the step with fake patches: order, the options handed on, output passed on, a patch that exits 3, raises, hangs or is missing does not stop the next, `--patch-timeout`, `--total-timeout`, `--strict` · **C** a running host: deferral with the host's pid in the message, nothing deferred when there is nothing to write, `--running-host ignore`, `--check`, `--site-packages`, another omnigent's host and a mere argument do not count, neither does a running copy of the step or of a patch, the step run by the tool's own interpreter is not mistaken for the host, the `ps` branch used on macOS and the "cannot tell" answer run in-process · **D** the real patches through the step on a 0.23.0 tree, with and without a running host · **E** `install.sh` installs the step and every row before the start script, the start script and the plugin hook name no patch, the start-script block run on its own | 75 passed, 0 failed; 75 under GNU bash 3.2.0. Six deliberately broken copies of the step (own names not excluded, deferral removed, deferral without looking at `--check`, `--running-host ignore` ignored, `--check` handed to a patch that lacks it, a failing patch stopping the rest) are each caught by at least one case |
| `tests/omnigent-agy-onboarding-patch.sh` | also the excerpt of 0.23.0 and the complete 0.23.0 `bridge.py` (one line removed, 31 added, `.orig` is the release's file, the result parses); the wiring section runs the start-script block with the real step | 85 passed, 0 failed (68 before); the same under bash 3.2.0 |
| `tests/model-options-hook.sh` | the hook runs one step, `omnigent-apply-patches.py --tool-dir <tool> --running-host ignore`, with a timeout between 90 and 180 s; a step that exits 1, throws or is not there does not stop the installation | 40 passed, 0 failed (43 before: the cases that named the two patches one by one became one); the same under bash 3.2.0 |
| `tests/native-maintenance-consumers.test.py` | the same step as the stand-in in the composition with the plugin's guard | 7 passed |
| unchanged, run again over this tree | `pi-web-start-rotation.sh` 99, `cli-wrappers.sh` 37, `omnigent-fresh-install.sh` 16, `installer-rerun.sh` 16, `intel-mac.sh` 25 (the Intel-Mac check skipped), `host-name.sh` 138, `resume-no-proc.sh` 12, `agy-wrapper-argv0.sh` 10, `pi-wrapper-session-home.sh` 12, `agy-session-helper.test.mjs` 13, `test_release_packages.py` 7, `node-sha256.sh` and `macos-ci-isolation.sh` passed | all passed |

Not run: a real agy, a real Omnigent host started from a tree patched by this kit (so whether the zygote refuses forks after the onboarding patch, and whether the host picks up the model-switch patch after its restart, was not measured here), macOS, the genuine Ubuntu acceptance, and any Omnigent release other than 0.23.0 for the model-switch patch.

## Omnigent 0.23.0: the Pi model-picker patch for both releases — 2026-12-17 (Linux x86_64, Python 3.12.12, bash 5.2.21, Node 22.23.4; the real omnigent 0.23.0 wheel from PyPI, read only; the real Pi 1.4.0 that pi-web 0.10.0 ships)

`rootfs/bin/omnigent-model-options-patch.py` knew only omnigent 0.16.0, and its replacement of `pi_own_login_model_options` would fail on 0.23.0 (`_global_pi_agent_dir` is `global_pi_agent_dir` there). It now has a table with one row per release: the SHA-256 of the file it applies to and of the file it must produce. 0.16.0 gives the file the fleet has run since 0.2.x, byte for byte (`4905f708...`). 0.23.0 gets one changed line in the picker and four helpers in front of it (`b202f315...`); upstream already lists the logged-in providers and every `models.json` provider that has an `apiKey`, so the patch only asks `pi --list-models` for the providers declared **without** one. What the real Pi did when asked is in [OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 21: Pi 1.4.0 lists nothing of a provider it cannot authenticate and cannot start it either, so for the usual keyless local gateway the patch adds nothing.

| suite | what it pins | result |
|---|---|---|
| `tests/test_omnigent_model_options_patch.py` (new, in CI; `python3 -B`, no omnigent, Pi or Node needed) | **A** the committed fixtures are the wheels' own files (SHA-256 and RECORD hash) and the script's table equals the pinned values · **B** each release's pristine file is patched to the recorded hash, mode and mtime kept, `.orig` made once, bytecode dropped, a second run changes nothing, `--check` writes nothing, `--tool-dir` through a scoped `PI_AGENT_HOME`, 0.16.0 converges the output of an earlier edition · **C** the guards: any other release, none or two dist-infos, `--expected-version` narrowing and never widening, a file that is not the release it claims to be (both hashes in the message), a stale or unsafe `.orig`, a symlinked module, a failing `os.replace`, four runs at once · **D** the patched 0.23.0 picker: the diff is one line plus the helpers, nothing is started when no provider is skipped, one call with the argv, timeout, stdin and environment pinned, only declared models that Pi reports are added, every failure of the CLI leaves upstream's list and logs no output, odd JSON shapes never raise, `enabledModels` curation sees the added rows, and the launch-side `pi_own_login_serves_reference` is documented as unaware of them · **E** the wiring (`install.sh`, `pi-web-start.sh`, the plugin hook) still names the script and passes only flags it takes | 44 ran, 0 failed; 4 skipped (the two layers below) |
| the same file, layer F: `OMNIGENT_023_SITE_PACKAGES` and `OMNIGENT_023_PYTHON` point at an omnigent 0.23.0 install (by hand) | a copy of the real `credentials.py` is patched; the patched and the upstream module are loaded side by side in the install's own interpreter (`-B -I`, throwaway HOME) on config files with a stub `pi` on `PATH`: a keyed LiteLLM block starts no process and gives upstream's two rows, a keyless Ollama block starts one, a failing or missing `pi` leaves upstream's list; the ask's limit (9 s) plus the 3 s of upstream's `enabledModels` curation and 2 s of margin fits the 15 s of the host route, both numbers read from the real package | 4 ran: 3 passed, 1 skipped (layer G) |
| layer G: also `W0219_PI_NODE` and `W0219_PI_CLI_JS` (by hand) | the same, with the real Pi 1.4.0 CLI offline (`PI_OFFLINE=1`, telemetry off, empty environment, throwaway HOME and agent dir): a keyless provider alone adds nothing; an `openai` override with a key in the environment adds exactly `openai/my-local-model`; the same without the key adds nothing | 4 ran, 4 passed |
| `tests/model-options-hook.sh` (section F new, in CI) | the real script, started by the real `pi-web-start.sh` on a private copy of the committed 0.16.0 and 0.23.0 fixtures: the recorded result, `.orig` equal to the pristine file, parses, the next start changes nothing; omnigent 9.9.9 is skipped loudly and the start goes on | 50 passed, 0 failed (43 before) |
| `tests/omnigent-agy-onboarding-patch.sh`, `tests/native-maintenance-consumers.test.py` (unchanged; the neighbours in the same CI step) | as before | 68 passed, 0 failed · 7 ran, all OK |

The fixtures are `tests/fixtures/omnigent-0.16.0-pi_native-credentials.py` and `omnigent-0.23.0-pi_native-credentials.py` (the wheels' own file, no edits; `omnigent-fixtures.NOTICE.txt` has the source and the licence), and three tables from a real `pi --list-models` (`pi-1.4.0-list-models-*.txt`).

Mutation check: 32 broken copies of the script, one change each, the suite run on each. 17 are in the helper text, with the recorded hash re-recorded so that only the behaviour tests can object (every row Pi lists instead of the declared ones, a row of another width, a table accepted after a non-zero exit, 30 s instead of 9, stdin left attached, Pi started when nothing is skipped, no catch-all, no agent dir passed, `auth.json` ignored, an empty `apiKey` counted as a key, no de-duplication, managed ids not excluded, Pi's output logged, the first line taken as the header, declared names dropped, upstream's list replaced instead of extended, the picker line left as upstream's): all 17 caught by layer D. 15 are in the machinery (no check of the result's hash, version gate off, `--expected-version` widening, a backup written through a symlink, a stale backup kept, a symlinked module followed, stale bytecode kept, two dist-infos tolerated, scope guard off, mode not kept, no 0.16.0 convergence, a non-atomic write, `--check` writing, a backup made from a file that is not the pristine one, the 0.16.0 result not checked): all 15 caught by the whole suite. The concurrency case was repeated 12 times, 0 failures.

Pi made no network connection while listing: `strace -f -e trace=connect,sendto` over the Pi 1.4.0 process tree for the `openai`-override case (`PI_OFFLINE=1`, 43 `openai/*` rows, rc 0) records no `connect()`; the same trace over a Python that connects to 127.0.0.1:9 records one. Nothing here ran in a network namespace (`unshare -rn` is refused on this host).

Not run: any macOS tree (section F of `model-options-hook.sh` has a `stat -f` fallback that nothing has exercised); a real omnigent host, runner or picker route (the picker function is called in a throwaway interpreter; the HTTP route and the web page are not); the kit's own `pi` wrapper (`pi-agent-env.sh`, shared session): only the raw Pi CLI; omnigent 0.24.0 to 0.26.0 (not downloaded, not in the table, so the script skips them).

The acceptance lock row for `rootfs/bin/omnigent-model-options-patch.py` in `tests/owned-native-acceptance.lock.json` (15,697 bytes, `a2b9a4e0...`) no longer matches the file, and the lock file itself is pinned by `SOURCE_LOCK_SHA` in `tests/owned_native_acceptance.py`. Measured on a mode-644 `git archive` of the commit (a checkout made under umask 002 has mode-664 files, which the lock rejects by itself), `python3 -B tests/test_owned_native_acceptance.py` on the previous commit: 2 failures and 13 errors, all in the process-custody and sandbox cases (`os.pidfd_open` is missing from this host's Python 3.12.12 build, two interruption cases, a version-probe deadline); on this commit: 3 failures and 18 errors, the 6 additional ones all `SOURCE_INPUT_DRIFT`; with the row (bytes, SHA-256, git blob) and the `SOURCE_LOCK_SHA` pin updated in a scratch copy only: the same 2 and 13 as before, `SOURCE_*_DRIFT` 0. The lock and its pin are recomputed with the other 0.23.0 changes (plan B.7); that was left to the release step and is not in this commit.

## The assembled 0.2.19: five lines joined, the one step with five patches, the first start after an upgrade from 0.2.18 — 2026-12-17 and 18 (Linux x86_64, bash 5.2.21, Python 3.12, Node 22.x; a reference Omnigent 0.23.0 install used read only for its interpreter; load average 7 to 12 and about 8.3 GB free on the disk, so every suite ran alone)

Five branches that were written separately (`0219-infra`, `0219-agy-model-switch`, `0219-agy-rpc-instructions`, `0219-pi-model-options`, `0219-plugin-patches`) were merged, with merge commits, onto v0.2.18 (`1c49d2a`). The conflicts were in `install.sh` (the list of files `wire` installs), `tests/model-options-hook.sh`, `tests/fixtures/omnigent-0.23.0/SHA256SUMS` (the nested copy was kept and the flat one renamed `SHA256SUMS.flat`), `.github/workflows/deployment-ci.yml`, this file, `tests/intel-mac.sh`, `tests/native-maintenance-install-driver.mjs`, the Pi Web adapter fixture and `tests/native-maintenance-consumers.test.py`; each was resolved by reading both sides. The plugin built for Omnigent 0.23.0 (`0.3.45-antigravity.0`, 326,092 bytes, SHA-256 `916b3f2c...`) was added to `candidate-packages/` and to `lib/pins.sh`; the 0.3.34, 0.3.43 and 0.3.44 archives stay, because `tests/plugin-patch-coverage.mjs` fails when a vendored plugin is not in the lists of the four plugin patches.

What running the pieces together found, and what was done:

| found | how | change |
|---|---|---|
| The model-switch patch refused `runner/app.py` once the instructions patch had written it: it knew the release's file (`17ee2990...`) and its own result (`93ff11da...`) only, and the instructions patch's result (`c0cce42f...`) is a third state; both patches together give `eef84a68...`. With the five patches in the step's order the model-switch patch printed a refusal and wrote nothing. | `tests/omnigent-patch-composition.sh` (new): the five patches on the complete 0.23.0 tree | the model-switch patch accepts either state (`ALSO_GATED`) and one more fixture diff pins the combined `app.py`; the composition test fails 16 of its 35 checks against the patch as it was |
| `tests/model-options-hook.sh` section F copied only the Pi picker patch beside the start script, which now runs the step | the suite, after the wiring | it copies the step and every patch (66 passed) |
| two `E_Wiring` tests of `tests/test_omnigent_model_options_patch.py` pinned the 0.2.18 call (the start script and the hook running that patch directly) | the CI file run once over the whole tree | they pin the step's call now |
| the resume service (`woow-native-connection.service`) calls `pi-omnigent boot` and cut it off after 180 s; on the first start after an upgrade that call can be the one that holds the plugin's lock and is replacing Omnigent (minutes; killing it mid-install leaves `uv` running) | read from the plugin's source; **not seen on a host** | `pi-agent-resume.py` waits up to 780 s when the installed Omnigent is not the pinned one and 180 s otherwise; `BootTimeoutTests` (8 tests, 24 in the file; four broken copies of the script each fail them) |

The first start after the upgrade, run by hand and now in the suite. Pi Agent 0.2.19's start script runs the step over the Omnigent that is still installed, 0.16.0, before the plugin replaces it. Seven real 0.16.0 files of this machine's own install were copied read only into a scratch tree and the step was run over them (`--check`, then for real, then again): the Pi picker patch and the first-run patch say "already patched", the model-switch, rpc-port and instructions patches say SKIPPING, nothing is written, exit 0. `tests/omnigent-apply-patches.sh` has the same as five checks on the committed 0.16.0 fixtures (the two files whose patches know 0.16.0: applied with a pristine `.orig` each, nothing else created, a second run changes nothing, a running 0.16.0 host changes none of it and nothing is reported as deferred); marking the onboarding row `host_loaded` in a scratch copy of the step makes the running-host check fail.

| suite (one at a time, `umask 022`, offline, `PYTHONDONTWRITEBYTECODE=1`) | result |
|---|---|
| `python3 -m unittest discover -s tests -p test_local_resume.py` · `test_unshare_omnigent.py` | 24 OK (16 before) · 19 OK |
| `artifact-manifest.test.mjs` · `pi-web-rotate-preview.test.mjs` · `pi-web-start-rotation.sh` | 26 · 56 · 99, no failure |
| `native-maintenance-consumers.test.py` | 9 OK |
| `antigravity-installer.sh` · `node-sha256.sh` · `model-options-hook.sh` · `intel-mac.sh` | passed · 52 PASS lines, none failed · 66 passed · intel-mac: 27 passed and 2 SKIP lines without the real layers, 33 passed and 1 SKIP line (needs an Intel Mac) with them |
| `resume-no-proc.sh` · `host-name.sh` · `installer-rerun.sh` · `omnigent-fresh-install.sh` · `omnigent-pin-consistency.sh` | 13 · host-name 188 and 1 SKIP without the real layers, 194 with them · installer-rerun 15 and 1 SKIP, 16 · 16 · 7, none failed |
| `pi-agent-doctor.test.mjs` · `disk-preflight.sh` · `macos-ci-isolation.sh` · `cli-wrappers.sh` | 32 (25 before) · 68 (66 before) · "PASS (portable fixture only)" · 37 |
| `omnigent-agy-onboarding-patch.sh` · `test_omnigent_model_options_patch.py` | without the real layers: 82 and 1 SKIP · 49 OK, 4 skipped (layers F and G); with them: 85 · 49 OK, none skipped (the next table) |
| `omnigent-agy-model-switch-patch.sh` · `omnigent-agy-rpc-port-patch.sh` · `omnigent-agy-instructions-patch.sh` | without: 73 and 1 SKIP · 119 and 2 SKIP · 242 and 2 SKIP; with: 76 · 129 · 254 (the next table) |
| `omnigent-apply-patches.sh` · `omnigent-patch-composition.sh` | 92 (87 before the 0.16.0 section) · 35 |
| `agy-wrapper-argv0.sh` · `agy-session-helper.test.mjs` · `pi-wrapper-session-home.sh` | 10 · 13 · 12 |
| `tests/plugin-patch-coverage.mjs` over every vendored plugin (`--root .`) | 60 checks, none failed (the `.sh` of that name is a library the other suites source) |
| `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages <dir>` (the offline part of `release.yml`) | 7 OK · stages the three pinned archives |

**Counts by environment.** Eight suites have a layer that needs real software: the real Omnigent 0.23.0 package, psutil and httpx in a Python, the pinned uv, and for layer G the real Pi CLI. One number per suite said nothing about which of those was there (the figures `73`, `242`, `82` and `49 OK (4 skipped)` that stood in the rows above are the numbers without them, `85`, `194` and `16` the numbers with them), and CI had none of them, so those layers printed SKIP and the suite still exited 0. Both environments were measured on one machine (Linux x86_64, bash 5.2.21, Python 3.12.12, Node 22.23.4, one suite at a time, `umask 022`, `HOME` and `TMPDIR` in a scratch directory, `PI_AGENT_*` unset):

* **without**: a Python 3.12.12 with only `httpx==0.28.1` and `PyYAML==6.0.3` (what the workflow's "Python adapter fixture dependencies" step installs), no psutil, no Omnigent, no uv in reach, `PA_TEST_REQUIRE_REAL=0` (skip on purpose);
* **with**: `eval "$(tests/ci-real-environment.sh DIR)"` (uv 0.12.10 by the installer's own `ensure_uv` with its pinned SHA-256, CPython 3.12.12, and `omnigent==0.23.0` with psutil, httpx and PyYAML from `uv pip sync --require-hashes vendor/omnigent-requirements.lock`; 628 MiB, 17 s with the network) and the real Pi 1.4.0 CLI of the Pi Web tree that CI builds (`tests/ci-real-environment.sh --pi-sdk TREE`), with `PA_TEST_REQUIRE_REAL=1`.

| suite | without the real layers (skipped on purpose) | with them (what CI now builds and requires) |
|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 73 passed, 1 SKIP line | 76 passed |
| `omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 129 passed |
| `omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 254 passed |
| `omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 85 passed |
| `test_omnigent_model_options_patch.py` | 49 tests OK, 4 skipped (layers F and G) | 49 tests OK, none skipped |
| `host-name.sh` | 188 passed, 1 SKIP (suite K) | 194 passed |
| `installer-rerun.sh` | 15 passed, 1 SKIP line | 16 passed |
| `intel-mac.sh` | 27 passed, 2 SKIP lines | 33 passed, 1 SKIP line (section E needs an Intel Mac) |

With `CI=true` (or `PA_TEST_REQUIRE_REAL=1`) and the real environment missing, each of these suites now exits 1 and its FAIL line names the missing prerequisite and how to build it: model-switch 73 passed, 1 failed; rpc-port 119 and 2; instructions 242 and 2; onboarding 82 and 1; `test_omnigent_model_options_patch.py` 4 failures; host-name 188 and 1; installer-rerun 15 and 1; intel-mac 27 and 1 (and the Intel-Mac SKIP of section E, which no setup can change). The review that asked for this had measured 128 and 253 with its reference install for rpc-port and instructions; this environment gave 129 and 254, and the difference was not looked into. Not covered by the setting: skips that depend on the platform or on what the test machine is (a root or read-only install, no uv build for the machine, a fake host that did not start), the Antigravity session suite, the Paseo fetch in `model-options-hook.sh`. What only the workflow can show: that the step builds the same environment on a GitHub runner (no run of it exists yet), and how long it takes there.

**Interrupted runs of the owned suites.** A run of one of the six owned suites that is cut short (a timeout, a kill, Ctrl-C) used to leave its fixtures running: loopback servers, sleepers and double-forking children, each in the session of a guardian that was already dead. `tests/owned_suite_reaper.py` is installed by all six from `setUpModule`; `tests/test_owned_suite_reaper.py` (new, in CI, 23 tests, about 50 seconds) starts throwaway suites of the same shape with 9 processes each (a guardian's session, a plain child, a double-forker's grandchild, the orphan of a session leader that was killed, a child that starts a session of its own, a child whose own child does, a child that stays in the suite's own session after its parent ended, and a double-forker's grandchild that was left while the janitor was stopped) and ends each in turn by a failing test, an exception, SIGTERM, SIGHUP, SIGINT, SIGKILL of the suite, SIGKILL of its whole group, SIGKILL while a forked child holds the janitor's pipe open, an ignored SIGHUP followed by SIGKILL, and a normal end with the fixtures forgotten. After each it looks for every one of the 9, by number and start time, and for the janitor; none may be left. A control run with `OWNED_SUITE_REAPER=0` shows that the same SIGTERM leaves them, so that a pass means something. Twenty-three deliberately broken copies of the reaper (no sweep at the end, no exit hook, no signal handler, no janitor, a janitor that never sweeps or sits in the suite's own group, sessions not followed, descendants not followed, start times ignored, the suite's own session expanded, other users' processes not skipped, no kill, zombies or ancestors stopped, a signal that was ignored taken over, and others) each fail at least one of them; the runner for that is a scratch script, not part of the repository. The six suites themselves, run in a copy whose pins were frozen again: 46, 45, 39, 6, 21 and 21 tests, the same numbers as before, with nothing left behind and no report from the reaper; through `unittest discover` as `deployment-ci` runs the custody suites, 45, 66 and 21. Linux only, under `/usr/bin/python3` 3.12.3.

The plugin's own suites, run on a copy of its source, commit `beda9dd`. Python (`PI_OMNIGENT_REQUIRE_SDK=1`, the reference 0.23.0 interpreter): 169 OK. Node (`node --test --test-concurrency=2 tests/*.test.mjs`): 408 tests, 397 pass, 10 fail, 1 skipped, when run with the environment scrubbed (`env -i`). The first run, in the shell of a Pi Agent host, had 35 failures, and 25 of those did not happen once the host's `PI_*` variables were removed. The one traced to its cause: that shell has `PI_PASEO_PLUGIN_ROOT` set, and the installer tests then try to apply the host's own Paseo adapter patch to their fixture (`git apply --check` of a path under `~/.local/share/pi-agent`, which was only read). The 10 that are left are the retention-cleanup cases of `tests/ui-installer.test.mjs` ("positive retention tests require an observable PID namespace"): the plugin declines to clean up when it cannot read the working directory of every process, and this user cannot read `/proc/1/cwd`; a private PID namespace to run them in is refused here (`unshare -r` fails: AppArmor restricts unprivileged user namespaces). `bin/install-ui.mjs` and `src/ui-retention.mjs` are byte for byte the same in 0.3.44 and 0.3.45, so those 10 say nothing about 0.2.19.

Not run: macOS (`tests/macos-installer.mjs` and the macOS jobs), the Docker UI installer test, `npm audit`, the plugin's server-contract run, the part of the shared-runtime step that needs `npm ci` and the network (the disk has about 300 MB of room above the 8 GB floor; the shared runtime and Agent Connect packages are the 0.2.18 ones), bash 3.2 (there is no bash 3.2 here; the new tests were written for it and not run under it), the genuine Ubuntu acceptance, and anything on a live host: no Omnigent host, runner, Pi Web or service was started or stopped, and no patch was written to a real Omnigent install. Whether a 0.2.18 host really goes from 0.16.0 to 0.23.0 through the plugin's replacement (the timing, the 1 GiB check, the host start afterwards) was read from the plugin's source and its tests, and the replacement itself, with the real uv and without a server, was then run in a scratch directory (the next section); the host start afterwards, a running host and a real host's dependency set were not observed. The owned-acceptance suites are not listed here on purpose: this file is one of the files the owned-acceptance pin chain covers, so a result written here after they ran would change the pin they check; they were run after the chain was refreshed, and the integration report has their results. The 0.2.19 source changes have no AI review record yet, so `scripts/owned-ubuntu-acceptance-ci.py release <commit>` is expected to hold (CHANGED_AFTER_REVIEW).

## 0.2.19 upgrade-path fixes: the resume service's reasons, the plugin's 1 GiB in the disk plan, one wheel cache, the end-of-install report, the way back — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.12, Node 22.23.4, uv 0.12.10; load average 10 to 14 and 6 to 7 GB free on the disk, so every suite ran alone)

Written and run by an AI agent; no person has read the code or these results. Every suite ran with `env -u PI_AGENT_HOME -u PI_AGENT_DATA_DIR`, a scratch `HOME` and `TMPDIR`, and `umask 022`; none touched an installation or a running host. Mutation checks were run on scratch copies of the files.

| suite | what it pins | result | fails without the change |
|---|---|---|---|
| `python3 -m unittest discover -s tests -p test_local_resume.py` | the reason of a failed boot is read from the resumption, the initialization (`phase`, `error`, `issues`, codes in parentheses) and the top-level `error`; against a remote server busy, unfinished installation (`DEPENDENCIES_MISSING`, `OMNIGENT_UPGRADE_PENDING`, download failure) and an initialization that names no reason are retried every 60 s while the budget lasts, and `MAINTENANCE_PRESERVATION_REQUIRED`, `HOST_NAME_COLLISION`, `DATA_DIR_UNSAFE`, a login that is needed stop at once; the plugin's real answers (captured from its `boot()` and `prepare()` of commit `beda9dd`) are the cases; `BOOT_TIMEOUT_REPLACING` is above `BOOT_TIMEOUT`, at least 600, at most the budget and the budget is below `TimeoutStartSec` | 38 OK (24 before) | the 0.2.18 reading: 9 failures and 1 error; no clamp of the boot to the budget left: fails; 780 changed to 180, 1, 599 or 781: fails (the old tests pass with 180) |
| `bash tests/disk-preflight.sh` | the plugin's 1 GiB as a row before the replacement row, the replacement from measured sizes, the update need over 0.2.18 (2868 MiB, 2768 with a prebuilt Pi Web; 2059 and 2321 MiB are refused; at integration 4033 and 3933, see the section at the end), a warm and a cold plan, no floor on a first install or with Omnigent at the pinned release | 86 passed (66 before); **at integration, with the final plugin's rule, 90 passed:** the update need is 4033 MiB (3933 with a prebuilt Pi Web) and 2059, 2321, 2868 and 3776 MiB are refused (section at the end) | the old `lib/common.sh` and `install.sh`: 66 passed, 20 failed |
| `bash tests/installer-rerun.sh` (`PI_TEST_UV` set) | the omnigent stage installs from `data/omnigent-plugin/uv-cache` with `UV_LINK_MODE=copy` (`clone` on a simulated Mac), makes the plugin's folder private only when it creates it, removes `tmp/uv-cache` after a good run and keeps it when the sync fails or when it is a link, writes nothing under an inherited `PI_AGENT_DATA_DIR` | 31 passed (16 before) | the old `install.sh`: 21 passed, 10 failed |
| `bash tests/omnigent-upgrade-report.sh` (new, in CI) | the end-of-install report against answers of `pi-omnigent status` written by hand (pending with and without a recorded reason, another issue code, control characters, a long reason, nothing pending, not JSON, no `pi-omnigent`, no node), the wiring in `main()` (after `fetch`, `wire` and `service` only, last of what is said, never failing an install), and the pinned plugin's own `status` over a stand-in Omnigent 0.16.0 with and without a reason in its state | 25 passed (**38 at integration:** the answers of the final plugin, section at the end) | five variants of `install.sh` (no report; any `upgrade` object; the plugin's text printed as it is; no call from `main()`; any issue taken for the reason) fail 25, 1, 2, 4 and 1 checks |
| `omnigent-fresh-install.sh` · `omnigent-pin-consistency.sh` · `test_unshare_omnigent.py` · `resume-no-proc.sh` | unchanged suites over this tree | 16 passed · 7 passed · 19 OK · 13 passed | |
| `intel-mac.sh` (`PA_TEST_OFFLINE=1`) · `model-options-hook.sh` · `cli-wrappers.sh` · `macos-ci-isolation.sh` · `test_release_packages.py` | unchanged suites over this tree | 27 passed · 66 passed · 37 passed · "PASS (portable fixture only)" · 7 OK | |
| `host-name.sh` | unchanged suite over this tree | 188 passed, 1 skipped (the same on a scratch clone of `3cc8977`) | |

Run with the real pinned uv 0.12.10 and the real PyPI, in a scratch folder (not in CI):

| run | result |
|---|---|
| `install.sh omnigent` over an empty install root, with the real lock | exit 0 in 11 s; venv 455 MiB, wheel cache 475 MiB in `data/omnigent-plugin/uv-cache`, Python 104 MiB (the plan says 1050 MiB for the three); no file of the venv with a second name; no `tmp/uv-cache`; run again: 2.5 s, nothing downloaded, nothing written |
| uv experiments against a local index with PEP 658 metadata (PyPI serves it too: the `.metadata` of the Omnigent wheel answers 200) | copy mode gives files with one name and the default hardlink mode gives two; the stage's `pip sync` followed by a plugin-style `tool install` fetched metadata and no wheel; `uv tool install --offline` straight after the stage's `pip sync` fails, and works after one online resolution; two uv processes on one cold cache each fetched every wheel once and both installs were complete; `uv cache prune` reported nothing unused and `--ci` removed the unpacked wheels (6.1 of 6.2 MiB) |
| the plugin half of the way back (`docs/OPERATIONS-GOTCHAS.md` section 28): the real plugins `0.3.45-antigravity.0` and `0.3.44-antigravity.0` (sha256 of the second checked against the pin of 0.2.18), `PI_OMNIGENT_STATE_DIR` in the scratch folder | 0.3.45 `install-dependencies`: Omnigent 0.23.0 in 18 s, guard `applied`; 0.3.44 `install-dependencies` over it: `ok: false`, `MAINTENANCE_PRESERVATION_REQUIRED`, `wrong-core-distribution-version-or-path`, nothing changed; 0.3.44 `install-dependencies --update`: 0.16.0 in 9 s, guard `applied`, cache 72 MiB larger; tool folder moved away and its two links left: fails in 3.5 s with the plugin's network message (uv: "Executable already exists: omni"); the links moved too: 0.16.0 in 4 s, guard `applied`, and a second run changed nothing |

Not run: macOS (and so the Mac side of `UV_LINK_MODE=clone` and of the way back), a live host, a server (so whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote, and whether an unarchived conversation can be continued), the installer of 0.2.18 over an installation of 0.2.19, restoring a copy of the old environment kept before an upgrade, plugin 0.3.45's replacement of an older Omnigent (its 1 GiB check, `OMNIGENT_UPGRADE_PENDING` and the restart): read in its source, not run at that time (the replacement of the final build was run later the same day, see the section at the end); only its `status` over a stand-in and its fresh `install-dependencies` were. `tests/test_owned_native_acceptance.py` is red here with `SOURCE_INPUT_DRIFT` (3 failures, 18 errors), and it is red the same way on a scratch clone of `3cc8977`, so this environment could not say whether the chain was current (it was recomputed at integration, see the section at the end); the commits of this work change files the chain binds by hash (`install.sh`, `lib/common.sh`, `rootfs/bin/pi-agent-resume.py`, `docs/TESTING.md`, `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`, `.github/workflows/deployment-ci.yml`; `README.md` and `docs/RELEASE-PREPARATION.md` are bound by no hash, and only the rule that nothing outside the review record may differ between the last reviewed commit and the tagged one guards them), so the chain has to be recomputed after the last change to any of them.

## Review fixes for the Omnigent patches: the model switch, `--check` of the Pi picker patch, an unknown host state — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.12, Node 22.23.4; a reference Omnigent 0.23.0 install with its Python 3.12.3, used read only; load average 10 to 12 and about 7 GB free on the disk, so every suite ran alone)

Three changes, all written by AI and none read by a person. Every suite ran with `PI_AGENT_HOME` and `PI_AGENT_DATA_DIR` removed and with HOME, the temporary directory and every package cache in a scratch directory; no real Omnigent host or runner, Pi Web, service, tmux or agy was started, stopped or signalled (the only processes the suites started are the stand-ins they start and kill themselves: sleeping Python processes that stand in for a host, and the real start script run on private copies with a `pi-web.js` that exits at once), and nothing was written to the reference install (checked: no file in it is newer than the start of the run).

| change | what it is | where it is checked |
|---|---|---|
| `inject_model_command` and the runner's handler of `omnigent-agy-model-switch-patch.py` rewritten | the input box before the command (nothing, or one of agy's own mode hints, also when a narrow pane wraps it over rows), the highlighted row, separate waits for the list and for the answer, the model named in agy's answer, taking out what was typed on every failure, and a reason, status and code for every refusal instead of the generic 503 | `tests/omnigent-agy-model-switch-patch.sh`, sections G, H and I |
| the step runs the Pi picker patch with `--check` (`has_check` True) | the script reports "needs the patch" or "would be converged to the current edition" and writes nothing | `tests/omnigent-apply-patches.sh`, `tests/omnigent-patch-composition.sh`, `tests/test_omnigent_model_options_patch.py` |
| the step defers a host-loaded patch when it cannot tell whether a host of this install runs | no `/proc`, a `/proc` that does not list the step, no working `ps`, a `ps` that fails, hangs or does not list the step: one plain line, the patch is not written, `--strict` counts it; a normal Mac (no `/proc`, a working `ps`) is not affected | `tests/omnigent-apply-patches.sh` (the `ps` branch and the no-`/proc` branch, in-process, 14 groups) |

| suite | before (3cc8977) | after |
|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 73 passed · 76 with the reference layer (`PA_TEST_OMNIGENT_PYTHON`) | 74 passed · 78 with the reference layer, 0 failed |
| `omnigent-apply-patches.sh` | 92 | 107, 0 failed |
| `omnigent-patch-composition.sh` | 35 | 35, 0 failed (the pinned bytes of `bridge.py` and `native_controls.py` changed; the check that pins them passes on the new ones) |
| `omnigent-agy-rpc-port-patch.sh` | not run before the change | 128 passed with no installed omnigent (the layers that need one skipped) · 129 with the reference install, 0 failed |
| `omnigent-agy-instructions-patch.sh` | not run before the change | 242 · 254 with the reference install, 0 failed |
| `omnigent-agy-onboarding-patch.sh` | not run before the change | 82 · 85 with the reference install, 0 failed |
| `test_omnigent_model_options_patch.py` | 49 tests, 1 failing once `has_check` was True (an `E_Wiring` test pinned `False, False`) | 50 tests OK; the `E_Wiring` test pins `False, True`; a new test pins `--check` on a file an earlier edition left; 4 skipped without the reference layer |
| `model-options-hook.sh` | not run before the change | 66 passed, 0 failed (a copy of the Node 22.23.4 binary as `PA_TEST_NODE`; the pinned plugin archives are in `candidate-packages`, so nothing was downloaded) |

What the model-switch suite does with the function: the function is cut out of the patched `bridge.py` and driven against a fake agy terminal on a fake clock (the screen is built from the layout of the captures from the 0.23.0 test bed and the strings of agy 1.5.25, with made-up model names): 114 scenarios, among them the four hints at widths from 80 down to 30 columns, wrapped at a space and in the middle of a word, text that only looks like a hint, the highlighted row, the only row, another row highlighted, a list drawn above the box, an id that starts or ends another id, an answer that names the requested model, another one, a longer or a shorter name, a wrapped name, a stale answer, an answer that scrolled off, the two waits (a list that takes 4.4 s and an answer 4.6 s after Enter), the clearing on each failure, a list that stays open, a terminal that ignores the keys. The text of 2026-12-17, kept as `tests/fixtures/agy-inject-model-command.2026-12-17.py`, runs over the same scenarios as a control and fails 53 of the 114. The handler (21 answers: a switch that worked, each refusal, every other error, an attribute that is not what the function sets) runs the same way, and in section I on the real 0.23.0 package: the real `bridge.py` module with the 114 scenarios and the real namespace of `native_controls.py` with its own response classes. When the tests were written, 20 deliberate changes to the function (no clearing, no check of the highlighted row, one shared deadline, any answer counting as success, ...) and 9 to the handler were each caught by at least one scenario; those changed copies are not kept and are not part of CI.

Not run: **a real agy, a real tmux, a test bed, a server, a Mac or a host**: the rewritten function and handler were never run against any of them, and the list that agy draws for `/model <id>`, the keys `C-a`, `C-k` and `Escape` in agy, and a hint that wraps in a narrow pane are assumptions (OMNIGENT-PATCHES.md, "What was assumed, not seen"). The apply step's `ps` branch ran against a fake `ps` and a fake `/proc` only; on a real Mac the kit's look at the process list and the plugin's own `toolInUse` use different rules (not compared). `tests/owned-native-acceptance.lock.json` and the files bound to it pin every `rootfs/bin` file, so they are out of date after this change and were not refreshed here (the commit that refreshes them is meant to be redone after the last change to a frozen file; this file is one of the files the chain covers, so this record changes its pin too). Not run either: bash 3.2, macOS, the Ubuntu acceptance, the suites of the earlier tables that this change cannot reach (`omnigent-pin-consistency.sh` and the rest), and the plugin's own suites.

## The upgrade from Omnigent 0.16.0 to 0.23.0, rehearsed with the real uv and no server — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3, Node 22.23.4, uv 0.12.10)

Until now every test of the step that decides whether a v0.2.18 host survives 0.2.19 (the plugin removing and rebuilding its own Omnigent) ran with a fake uv. `tests/upgrade-rehearsal.sh` runs it with the real tools, in a directory of its own, and `tests/upgrade_rehearsal_index.py` is the package index it uses to make a download fail. The CI job `upgrade-rehearsal` of `deployment-ci.yml` runs the script on `ubuntu-24.04` (its own job, limit 40 minutes, 15 for each of its two steps, `fetch-depth: 0` because the 0.2.18 commit has to be in the clone). Both files are AI-written and have had no review by a person. Neither is one of the files that the owned-acceptance pin chain covers (this file and the workflow are).

**What it builds.** The old world is what a v0.2.18 host has: that release's `rootfs/bin` files, its plugin 0.3.44-antigravity.0 (taken from git at the commit of `v0.2.18`, its SHA-256 checked against that commit's `lib/pins.sh`) patched by that release's two plugin patches in the installer's order, the pinned uv 0.12.10 (built by `install.sh`'s own `ensure_uv`, SHA-256 from `lib/pins.sh`), and the Omnigent 0.16.0 that this plugin installs itself with `pi-omnigent install-dependencies`, its packages held to the 94 pins of that release's `vendor/omnigent-requirements.lock` (`UV_CONSTRAINT`). It does not run `install.sh`: it copies what `stage_fetch` puts in place. The new world is this checkout's `rootfs/bin` files and lock and the plugin that `lib/pins.sh` pins (SHA-256 checked), patched the same way, with the lock where `pi-agent-env.sh` hands it to the plugin as `PI_OMNIGENT_UV_CONSTRAINTS`. The upgrade is `pi-omnigent install-dependencies --update`, the replacement that a start of Pi Web does by itself when it finds the drift. Every command of a world runs under `env -i` with `HOME`, `TMPDIR` and `PI_AGENT_HOME` inside the directory given on the command line, which must be new or empty and is the only place written to. The engine wrappers (`claude`, `codex`, `pi`, `agy`) are left out of the worlds, because the plugin would then require tmux for them and they have nothing to do with the replacement. The interpreter of the tool environment is the machine's `/usr/bin/python3` (3.12.3), which uv uses before it downloads one; a real host's may be a uv-managed 3.12.12.

**Scenario A, the clean replacement (expected to pass).** 26 checks: exit status 0, `ok` true, no issues, `changed`, `installed` is `["omnigent"]`, `upgrade` is `applied` from 0.16.0 to 0.23.0, the plugin's maintenance guard ok with core version 0.23.0 and state `applied`; the tool environment and the launcher say 0.23.0 and every pin of the new lock is installed (94 packages; for the two that the lock pins twice, the pin whose marker fits this machine) and `omnigent`, `psutil`, `httpx` and `yaml` import; the guard run again on its own says `verified`; the kit's patches are all in place (`omnigent-apply-patches.py --check`); no `omnigent*-0.16.0.dist-info` is left outside uv's cache; the launcher still points into the tool environment; nothing new beside the environment under `uv/tools` or in `bin` (so no aside copy is left); a second `install-dependencies` changes nothing.

**Scenario B, the download fails after the resolution (expected to pass against the plugin pinned now, 0.3.45-antigravity.0 -- built from `0aac105` when this was first written, from `c8213d3` since review round 2 was integrated -- and to fail against 0.3.44 and against the first candidate of 0.3.45, `beda9dd`).** The index serves every project page and every file's metadata from PyPI, so uv resolves; for the wheel of omnigent 0.23.0 it waits 20 seconds and then answers 404. Asserted: while the download is held back and after it has failed, the old environment is still there and works (the tool directory file for file, mode and SHA-256 as before, the launcher pointing where it did, Omnigent 0.16.0, the imports, nothing new in `uv/tools` or `bin`); the command fails with `ok` false and an issue; its text says why (it matches `download|404|not found|HTTP`) and that the old Omnigent was kept (it matches `kept|keeps|restored|unchanged|still|previous|intact|in place|remains|stays|rolled back`; both patterns can be set); and a retry against a healthy index ends with 0.23.0, the guard ok and nothing left over. 0.3.44 and the first candidate of 0.3.45 (`beda9dd`) replace with `uv tool install --force`, which removes the working environment before it downloads anything (measured with uv 0.12.10; review upgrade-path F1), so B fails against them, and the run says so in its summary (`UPGRADE_PLUGINS_WITHOUT_RESTORE` lists the versions known to lack the mechanism: now 0.3.44 only). The final build of 0.3.45 (`0aac105`, and `c8213d3`, which replaced it and is the one vendored now) downloads first, sets the old environment aside, installs offline and puts the old one back when anything fails; B passes against both. B's assertions are written for that mechanism and its wording.

| run (this machine, one world at a time, scratch `HOME`, with the network) | result |
|---|---|
| A against the first candidate of 0.3.45 (`beda9dd`) | 26 passed, 0 failed; the old world takes 12 s and is 966 MiB, the replacement 9 s |
| B against the first candidate of 0.3.45 (`beda9dd`) | 10 passed, 10 failed, the summary labels it as the known gap. What failed: during the download the tool environment already reports no Omnigent and the launcher is gone; the output is the plugin's generic "Omnigent dependency installation failed. Check container network access, uv, and registry access, then retry." (it neither names the download nor says the old Omnigent was kept); afterwards the tool directory holds 1 entry instead of 7,993, the launcher cannot run, nothing imports. What passed: the index did refuse the wheel, the command failed with `ok` false and an issue, and the retry converged to 0.23.0 with the guard ok and nothing left over |
| B against a throwaway prototype (scratch only, not in the repository) that warms the cache with `uv pip install --target` first, adds `--offline` to the replacement and reports "could not be downloaded; the previous Omnigent 0.16.0 was kept" | 20 passed, 0 failed (given with `UPGRADE_NEW_PLUGIN_TGZ`), which shows that the assertions can pass and that B tells the two mechanisms apart; the prototype is not a proposal for the plugin |
| the fresh scratch runs of both scenarios in one invocation (`UPGRADE_SCENARIOS` unset), against the first candidate | A passed, B failed as above, exit status 1 (a failed assertion; 2 would be a rehearsal that could not be set up), 82 seconds in all |
| **at integration, 2026-12-18:** both scenarios in one invocation against the final build, the plugin that `lib/pins.sh` pinned then (`0aac105`; the same rehearsal on `c8213d3` is in the section on the integration of review round 2 below), uv 0.12.10 by `ensure_uv`, the real PyPI | **A: 26 passed, 0 failed** (old world 13 s and 966 MiB; the replacement 10 s). **B: 20 passed, 0 failed**: the wheel of omnigent 0.23.0 refused with a 404 after the 20 s stall, the old environment intact file for file during and after (7,993 entries), the launcher unchanged, the command failed after 26 s with status 1 and the message "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (...404 Not Found...). Check the network and the package index, then run pi-omnigent repair --update. (OMNIGENT_UPGRADE_PENDING)"; the retry against the healthy index ended with 0.23.0, the guard ok and nothing beside the environment. Exit status 0, about 2 minutes 5 s in all |

**Running it by hand** (Linux; needs `git` with the 0.2.18 commit in the clone, `node` 20 or newer, `python3`, `curl`, `setsid`, network access to github.com, pypi.org and files.pythonhosted.org, about 2.5 GB of disk and 5 to 10 minutes per scenario; it will not start a scenario below 3,000 MiB free):

```
env -i PATH="$PATH" HOME="$(mktemp -d)" TMPDIR="$(mktemp -d)" bash tests/upgrade-rehearsal.sh /tmp/upgrade-rehearsal   # A and B, logs in /tmp/upgrade-rehearsal/logs
UPGRADE_SCENARIOS=A bash tests/upgrade-rehearsal.sh DIR                      # one scenario
UPGRADE_SCENARIOS="G1 G2 G3 G4 K" bash tests/upgrade-rehearsal.sh DIR        # the scenarios that CI does not run (G1 to G4 and K; see the header of the script)
UPGRADE_NEW_PLUGIN_TGZ=/path/to/woowtech-pi-omnigent-plugin-X.tgz bash tests/upgrade-rehearsal.sh DIR   # a plugin that lib/pins.sh does not pin yet
```

Settings, all optional: `UPGRADE_SCENARIOS` (default `A B`), `UPGRADE_OLD_COMMIT` (default the commit of v0.2.18), `UPGRADE_OLD_RESOLUTION` (`locked`, or `fresh` to let uv resolve the old Omnigent afresh as a host did: 45 of the 94 pins differed from the old lock on 2026-12-18, but then the old world moves with PyPI), `UPGRADE_STALL_SECONDS` (20), `UPGRADE_TIMEOUT_SECONDS` (900 per command), `UPGRADE_MIN_FREE_MB` (3000), `UPGRADE_REASON_PATTERN`, `UPGRADE_KEPT_PATTERN`, `UPGRADE_PLUGINS_WITHOUT_RESTORE`, for K `UPGRADE_K_DELAY` (1.0 s), `UPGRADE_K_HOLD` (90 s), `UPGRADE_K_EXPECT` (`free`, or `busy` for the control) and `UPGRADE_ZOMBIE_PARENT`, `UPGRADE_NEW_PLUGIN_TGZ` and `UPGRADE_KEEP=1` (keep the worlds). Exit status 0 passed, 1 an assertion failed (the `FAIL` lines say which), 2 the rehearsal could not be set up (says nothing about the code under test). Run on a machine with a Pi Agent install, it was only run with `env -i` and a scratch `HOME`; it was not run with the caller's own `PI_AGENT_*` variables set.

**Not covered, and not run.** A SIGTERM of the command in the middle of the download or of the install (the review asked for it; the stall and the 404 are the failure that was reproduced, and G2 and G3, added in review round 4, send SIGKILL), `pi-omnigent repair --update` and the whole thing on a Mac, a running Omnigent host or a process that runs from the old environment (the plugin's in-use check), and the dependency set of a real host (the old world is built from the old lock, so it differs from the new one in four pins; the `fresh` mode is the other extreme and was not run). The workflow job was parsed (PyYAML) and the workflow tests were run on it; it has not run on GitHub, so its time on a runner and whether the runner's network and `/usr/bin/python3` behave as here are unknown. The script was run at integration against the plugin that restores (rows above): A 26 and B 20 checks passed. More cases that A and B do not cover (a dead proxy and a cold cache, a kill of the whole command, a kill after the old copy was set aside) were run by hand in the sections at the end and are, since review round 4, the scenarios G1 to G4 and K of the script (not run by CI); a host whose old dependencies were resolved afresh is still only the `fresh` mode, which was not run.

## 0.2.19 integrated: the review fixes merged, the final plugin build vendored, the end-of-install report and the disk plan corrected, the pin chain recomputed — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3 and 3.12.12, Node 22.23.4, uv 0.12.10; load average 10 to 16 and about 6 GB free on the disk for most of it, so every suite ran alone)

Written and run by an AI agent (the integrator of the workflow); no person has read the code or these results. Everything ran under `env -i`, with `HOME`, `TMPDIR` and the caches of uv and npm in a scratch directory, no `PI_AGENT_*` variable, `umask 022`, one suite at a time and `PA_TEST_OFFLINE=1` except where it says network; `PA_TEST_NODE` was a copy of the Node 22.23.4 binary and `PI_TEST_UV` a copy of uv 0.12.10. No Omnigent host, runner, Pi Web, service or live install was started, stopped or written to. Read only: the live install (the dependency list of its Omnigent, for the comparison below; its Pi 1.4.0 package and Pi Web tree, for layer G and for the plugin's own tests) and the reference Omnigent 0.23.0 install that the earlier sections used.

**Merged.** `wip/0219-fix-upgrade` (`55a71ab`), `wip/0219-fix-patches` (`9af2721`) and `wip/0219-fix-ci` (`7ed17fa`) went onto `3cc8977` with merge commits, no fast-forward and no squash. The conflicts were in this file (every section of both sides kept), in `docs/OMNIGENT-PATCHES.md` (the two rows for the model-switch tests joined) and in the header comment of `tests/omnigent-agy-model-switch-patch.sh` (joined).

**The plugin.** `0.3.45-antigravity.0` was vendored again, from the plugin's commit `0aac1050...` (a local branch of the plugin's repository, not pushed): `git archive` of that commit and `npm pack --ignore-scripts --offline` in a scratch folder give a file of 354,326 bytes with sha256 `d372920e3d22ce4ecf948df4c9be34413ddaf7fd0a0c769dc51c62775acb23ca`, byte for byte the file the plugin's fixer made. It has 42 files, two more than the first candidate (`beda9dd`, sha256 `916b3f2c...`): `src/replace.mjs` and `src/upgrade-text.mjs`. Its `package.json` still says `0.3.45-antigravity.0`, so the version string does not tell the two builds apart; only the hash does (`lib/pins.sh`, `candidate-packages/manifest.json`, the constants of the owned-acceptance controller and driver, `docs/RELEASE-PREPARATION.md`). Review round 2 replaced this build in turn by the one of `c8213d3` (358,282 bytes, sha256 `b93c654b...`; the section on its integration below).

What putting the pieces together found, and what was done about it, each in a commit of its own:

| found | how | change |
|---|---|---|
| `tests/omnigent-upgrade-report.sh` failed 1 of its 25 checks over the merged tree, and the end-of-install report did not follow the answers of the final plugin: it showed the plugin's derived issue (nothing was ever tried) as if it were a reason, printed the plugin's Chinese text, named `repair --update` where the plugin names `repair` (a replacement that was interrupted or is being put back), and called a copy damaged when the plugin only had a replacement pending | the merged suite; then the final plugin's `status()` (`upgrade` with `hints` in three languages, `reason`, `damage`, `command`; `issue` with `derived: true`), read in its source and fed to the report as hand-written answers | `report_omnigent_upgrade()` in `install.sh` says the English hint of `upgrade` or the English details of a stored issue, says "has not tried yet" for a derived issue, takes the command from `upgrade.command` and says "damaged" only for a damage token on an unchanged release; `omnigent-upgrade-report.sh` has 38 checks (25) |
| the disk plan counted only the plugin's 1 GiB, and the final plugin wants the old copy, a new copy and 1 GiB free before it replaces anything (565 + 600 + 1024 = 2189 MiB for the environment of 0.16.0, `replacementDisk` in its `src/upgrade.mjs`): a disk with 2868 to about 3776 MiB free passed `install.sh`, the installation said done and the plugin deferred the replacement (`OMNIGENT_UPGRADE_PENDING`, `low-disk`) | the plan against the plugin's formula; `bash tests/disk-preflight.sh` with 2868 and 3776 MiB free | `lib/common.sh`: the row of the plugin's room is the old copy, a new copy and 1 GiB; an update over 0.2.18 needs 4033 MiB (3933 with a prebuilt Pi Web; 1588 for the steps before the plugin, 2189 and 256 of margin), a fresh install 5769 MiB with Antigravity and 5136 without, as before; `disk-preflight.sh` has 90 checks (86, and 2059, 2321, 2868, 3776 MiB free are refused) |
| the component freeze lacked `tests/owned_suite_reaper.py`, which six of its bound suites import: a change to it would not have changed a pinned hash, and the freeze says that it holds every helper its suites use | the imports of the thirteen suites in the role `safetySuites` | the file is a custody helper row of the freeze: 36 rows, 45 installed plugin members (the two files that the final plugin adds), 91 files bound by hash; the counts in the tests and in the owned-acceptance documents follow |
| the rehearsal's scenario B was written to fail against the plugin pinned in the repository, and the workflow step said so | the rehearsal, run against the final build (below) | its header, the default list of builds that lack the restore (now 0.3.44 only) and the step name say that B passes against the final build |
| README, the operations notes, `RELEASE-PREPARATION.md` and the lock's header disagreed with each other and with the plugin: 2.8 GiB and a bare 1 GiB for the update, the plugin's replacement described as removing the working environment first, "hash-locked" for installs that check no hash, no size for the change of dependencies | reading them against the plugin's source, the lock and a live 0.16.0 install (read only) | the four documents say the same: which installs check hashes, the size of the change (below), the room, the reasons and the way the replacement works; the README lists what changed since the first candidate by finding |

**Hashes and the size of the dependency change.** The lock has 94 packages (96 pins; two are pinned twice, for Intel Macs and for the rest). `uv pip sync --require-hashes vendor/omnigent-requirements.lock` is what the omnigent stage runs, and the plugin's download before a replacement runs `uv pip install --require-hashes` over the same lock; the plugin's very first installation on a machine that has no Omnigent is `uv tool install --constraints` and checks no hash. The environment that CI builds from the lock (`bash tests/ci-real-environment.sh DIR`, with the network) was built here in 22 s and 629 MiB: `omnigent 0.23.0 psutil 7.2.2 httpx 0.28.1 PyYAML 6.0.3`. Read only against the plugin's own Omnigent 0.16.0 on a live Linux host (94 distributions, installed 2026-11-23, resolved afresh by uv then): 64 pins are the same, 26 are older in the lock (alembic 1.20.1 to 1.20.0, anyio 4.16.0 to 4.15.1, claude-agent-sdk 0.2.176 to 0.2.163, fastapi 0.162.0 to 0.142.2, pydantic 2.14.2 to 2.13.5, pydantic-core 2.50.2 to 2.46.5, sqlalchemy 2.1.6 to 2.1.1, starlette 1.10.0 to 1.7.0 and 18 more), 4 are newer (`omnigent`, `omnigent-client` and `omnigent-ui-sdk` 0.16.0 to 0.23.0, certifi 2026.10.23 to 2026.11.20), and `cryptography` 50.0.2 and `argon2-cffi-bindings` 26.1.0 are the same. A fresh resolution on the day of the runs below differed from the lock in 47 of 94 pins. That host had a stray empty `omnigent-omnigent-0.23.0.dist-info` and no core dist-info (nothing was changed there); the final plugin treats such a copy as replaceable.

The matrix of the kit's suites, as `.github/workflows/deployment-ci.yml` runs them (node suites with `--test-concurrency=2`; `python3` is `/usr/bin/python3` 3.12.3, `umask 022`). No suite wrote into the work tree: `git status` was clean after every list.

| suite | result |
|---|---|
| `python3 -B -m unittest discover -s tests -p test_local_resume.py` · `python3 -B tests/test_unshare_omnigent.py` | 38 OK (24 before the fixes) · 19 OK |
| `tests/artifact-manifest.test.mjs` · `tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` | 26 pass · 56 pass · 99 passed |
| `tests/native-maintenance-consumers.test.py` · `tests/plugin-patch-coverage.mjs --root .` | 9 OK · 60 checks, none failed |
| `tests/antigravity-installer.sh` (offline part) · `tests/node-sha256.sh` · `tests/model-options-hook.sh` | "tests passed" (no count printed) · 52 PASS lines, none failed · 66 passed |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` · `tests/omnigent-pin-consistency.sh` | 16 passed · 38 passed · 7 passed |
| `tests/pi-agent-doctor.test.mjs` · `tests/disk-preflight.sh` · `tests/macos-ci-isolation.sh` · `tests/cli-wrappers.sh` | 32 pass · 90 passed · "PASS (portable fixture only)" · 37 passed |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | 107 passed (92 before the fixes) · 35 passed |
| `tests/agy-wrapper-argv0.sh` · `tests/agy-session-helper.test.mjs` · `tests/pi-wrapper-session-home.sh` | 10 passed · 13 pass (80 s) · 12 passed |
| `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages DIR` (the offline part of `release.yml`) | 7 OK · stages the three archives, the plugin among them with sha256 `d372920e...` (`b93c654b...` since review round 2) |

**Counts by environment.** The eight suites with a layer that needs real software, each in three environments: *without* (a Python 3.12.3 venv with only `httpx==0.28.1` and `PyYAML==6.0.3`, `PA_TEST_REQUIRE_REAL=0`: the layers skip on purpose); *reference* (the read-only Omnigent 0.23.0 reference install's Python and site-packages as `PA_TEST_OMNIGENT_PYTHON`, `PA_TEST_REAL_PYTHON`, `PA_TEST_PYTHON`, `OMNIGENT_023_PYTHON`, `PA_TEST_OMNIGENT_SP` and `OMNIGENT_023_SITE_PACKAGES`, no install home, and the Pi 1.4.0 CLI of the live tree read only as `W0219_PI_CLI_JS` with a scratch copy of node as `W0219_PI_NODE`); *real* (what CI builds and requires: `eval "$(bash tests/ci-real-environment.sh DIR)"` and `--pi-sdk` over the same Pi tree, `PA_TEST_REQUIRE_REAL=1`).

| suite | without | reference | real |
|---|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 74 passed, 1 SKIP line | 78 passed | 78 passed |
| `omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 128 passed, 1 SKIP line (no install home) | 129 passed |
| `omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 253 passed, 1 SKIP line (no install home) | 254 passed |
| `omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 82 passed, 1 SKIP line (no install home) | 85 passed |
| `test_omnigent_model_options_patch.py` | 50 tests OK, 4 skipped (layers F and G) | 50 tests OK, none skipped | 50 tests OK, none skipped |
| `host-name.sh` | 188 passed, 1 SKIP | 194 passed | 194 passed |
| `installer-rerun.sh` | 31 passed | 31 passed | 31 passed |
| `resume-no-proc.sh` | 13 passed | 13 passed | 13 passed |
| `intel-mac.sh` (`PA_TEST_OFFLINE=1`) | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines |
| `intel-mac.sh` with the network and the real uv | | | 33 passed, 1 SKIP line (section E needs an Intel Mac) |

The first candidate had 73 (without) and 76 (real) for the model-switch suite, 119 and 129 for rpc-port, 242 and 254 for instructions, 82 and 85 for onboarding and 49 tests for `test_omnigent_model_options_patch.py`; the fixes added 1 and 2 checks to the model-switch suite, 15 to the apply step (92 to 107), 1 test to the model-options file (49 to 50), 15 to `installer-rerun.sh` (16 to 31), 14 to `test_local_resume.py` (24 to 38) and 4 to `disk-preflight.sh` (86 to 90, the last four from the integration). Nothing in this table has a failing check; with the real environment each suite requires its layers (`PA_TEST_REQUIRE_REAL=1`) and none was skipped, except the Intel-Mac section.

**The plugin's own suites at `0aac1050...`** (the build of that time; the run on `c8213d3` is in the section on the integration of review round 2 below), from `git archive` of that commit in a scratch folder (the plugin's repository was only read). Python (`node bin/test-python.mjs`, `PI_OMNIGENT_REQUIRE_SDK=1`, the reference interpreter): 169 tests OK, 2 skipped. Node (`node --test --test-concurrency=2 tests/*.test.mjs`, `PI_TEST_UV` the pinned uv, the Pi 1.4.0 tree of the live installation read only as `PI_OMNIGENT_SDK_ROOT` and as `node_modules` of the working directory, which is where the image has it): 489 tests, 478 pass, 10 fail, 1 skipped, 225 s. The 10 are the retention-cleanup cases of `tests/ui-installer.test.mjs` ("positive retention tests require an observable PID namespace": the plugin declines to clean up when it cannot read the working directory of every process, and this user cannot read `/proc/1/cwd`); `bin/install-ui.mjs` and `src/ui-retention.mjs` are byte for byte the same in 0.3.44 and in the build of `0aac105` (`c8213d3` changed `bin/install-ui.mjs`, for the lock of a killed command; the same 10 tests fail there). Two runs before that one failed more, for want of prerequisites of the scratch folder and not of the code: without the Pi SDK in reach, 32 of 486 tests failed (the tests that load the Pi SDK); with the SDK root set but not reachable from the working directory, 13 failed: the 10 above, `tests/extension.test.mjs` (which needs `typebox`, resolved from the package or from `/usr/local/lib/node_modules/@agegr/pi-web`) and the two CLI tests of `tests/doctor.test.mjs` (they start the CLI with a fixed environment, which finds the SDK only in the working directory or in that image path). With the Pi tree in the working directory's `node_modules`, those 25 tests (`extension` and `doctor`) pass. The suites of the replacement: `tests/replace.test.mjs`, `tests/replace-uv.test.mjs` (with the real uv), `tests/upgrade.test.mjs` and `tests/upgrade-text.test.mjs`.

**The replacement, run by hand with the real uv 0.12.10 and the real PyPI**, in scratch folders under `env -i` (`HOME`, `UV_CACHE_DIR` and the plugin's state directory inside them), no Omnigent server: the old world is what a 0.2.18 host has (the files of `v0.2.18`, plugin `0.3.44-antigravity.0` from `1c49d2a`, patched in the installer's order, Omnigent 0.16.0 installed by that plugin's own `pi-omnigent install-dependencies`, 966 MiB), the new world this tree's `rootfs/bin` files, the lock and the final plugin; the upgrade is `pi-omnigent install-dependencies --update`. `tests/upgrade-rehearsal.sh` is the repository's script (scenarios A and B); the other scenarios are copies of its helper section with more scenarios, and a package index that counts what it passes on; they are scratch only and not in the repository.

| run | result |
|---|---|
| `tests/upgrade-rehearsal.sh`, A and B (the table of the rehearsal section above has the details) | A 26 passed, 0 failed (old world 13 s, replacement 10 s); B 20 passed, 0 failed (a download that fails after the resolution: old environment file for file intact during and after, message names the download and says the old Omnigent is still installed and working); 2 minutes 5 s in all |
| **L**, a 0.2.18-like host as above, old world and replacement through the same counting index | old world in 31 s, 94 files, 153.9 MiB. The replacement: exit 0 in **20.7 s**, `upgrade.state` applied, maintenance guard ok, Omnigent 0.23.0, all 94 pins of the lock installed, nothing beside the environment under `uv/tools` (no aside copy), nothing new in `bin`; **4 files, 15.4 MiB** came over the network (`omnigent` 15.1 MiB and three small ones; the old lock differs from the new one in four pins); the uv cache grew 467 to 527 MiB; 8 checks passed |
| **H**, a host whose Omnigent was resolved afresh (the same, with `UPGRADE_OLD_RESOLUTION=fresh`; 1123 MiB, 47 of the 94 pins not at the locked version), the same index for both | exit 0 in **26.4 s**; **47 files, 142.0 MiB** compressed as downloaded (claude-agent-sdk 98.4 MiB, omnigent 15.1 MiB, zstandard 5.3 MiB, cryptography 4.5 MiB, sqlalchemy 4.5 MiB, uvloop 4.3 MiB); cache 545 to 945 MiB; all pins installed, no aside copy; 8 checks passed. The same kind of host with the replacement going through another index address than the one that built the old world, so that uv's cache, which is keyed by the address, could not be used (E): 94 files, 156.1 MiB in 26.6 s, 10 passed. A fresh resolution is not repeatable: the rehearsal section above counted 45 of the 94 pins differing earlier on the same day, and these runs 47 |
| **G1**, the network cut (HTTPS, HTTP and ALL proxy at a closed port, cold cache) | exit 1 after 8.5 s; "Downloading 0.23.0 failed before anything was changed (Request failed after 3 retries in 6.7s: Connection refused (os error 111))"; reason `download-failed`; the old environment file for file as before, launcher unchanged |
| **G2**, the command killed (SIGKILL to its process group) during the download | no process left; the old environment intact; the next plain `install-dependencies` exit 0 with the old Omnigent working (the 10 minute back-off of the failed attempt applied), no aside copy |
| **G3**, killed 5.4 s after the start, the old copy set aside and the new one already built (journal `installing`) | the next plain run: step `recovery` `committed`, then a working 0.23.0, guard ok, no aside copy, the launcher links fine: the swap was completed |
| **G4**, the index killed when the aside copy appears, then `--update` (an explicit reinstall of the same release, because G3's next run had completed the swap) | exit 0 in 26.1 s, guard applied, 0.23.0, no aside copy: the offline install after the download needs no network. One check of the driver failed here (`upgrade.state` expected `applied`, none found): this run was an explicit reinstall after G3's next run had completed the swap, so the plugin had no upgrade to record; the expectation was wrong, not the plugin. G in all: 29 checks passed, 1 failed (that one) |
| **K3**, killed 0.4 s after the old copy was set aside (journal `installing`, a new tool directory begun beside it) | the first two plain runs answered `OPERATION_BUSY` for 4.7 s, because the killed command's processes were still defunct (see below); the third run: step `recovery` `restored`, then `update` `blocked` (the stored attempt is `rolled-back`, "an earlier replacement was interrupted", with the 6 hour back-off); the tool directory is the old one **file for file, mode and sha256 as before (7,993 entries)**, the launcher link is as it was, Omnigent 0.16.0 runs, no aside copy, no journal; then `install-dependencies --update` (which ignores the back-off): exit 0 in 9.8 s, 0.23.0, no aside copy; 9 checks passed |
| the same kind of kill, K (first run: 3.7 s after the start, the new tool directory 420 MiB big at the kill) | the next plain run answered `OPERATION_BUSY` and the rest of K's checks failed with it (8 passed, 3 failed); `--update` then restored and completed (steps `recovery` `restored`, `update` `started`, `completed`), ending with 0.23.0 and no aside copy |
| why the busy answers: `locked()` and `legacyLockAlive()` of the plugin's `src/common.mjs` (the same since `07690f8`, not part of this change), tried alone with the plugin's code | a lock owner killed with SIGKILL whose parent has not collected it yet is a zombie: `process.kill(pid, 0)` succeeds and the process-start time still matches, so the leftover lock directory counts as held (`{"busy":true}`); after the parent collects it, `{"ok":true}`. On this machine the orphans of a killed command are adopted by a long-running process of another session that collects them late (4 to 5 s in K3); where init or the caller collects at once the window is short. The plugin was not changed for it in that integration; its second fix round did change it (`c8213d3`: a lock whose owner was killed and not yet collected is free), and K is run against that build in the section on the integration of review round 2 below |

**The owned-acceptance pin chain and its suites.** The installer lock keeps its 51 rows (this integration adds no installer input: the new files are tests); `pluginSha256` moves from `916b3f2c...` to `d372920e...` (and to `b93c654b...` in review round 2), the lock's own hash and the constants of the controller and the driver follow (`SOURCE_LOCK_SHA`, `INSTALLER`), the installed plugin inventory is 45 members (43, plus the two files of the final plugin) and the component freeze is 36 rows (35, plus `tests/owned_suite_reaper.py`, the custody helper that six of its bound suites import). The tools were the ones that recomputed the chain for 0.2.18 and for the assembled 0.2.19 (outside the repository; nothing in the chain was edited by hand, except that the helper's name was added to the freeze's role list and to the handoff's, which the tools carry over as they find them). The label stays `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`, and neither "Last reviewed commit" nor the owner's acceptance sentence in `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` was touched: they are the record of the review of 0.2.18, and only the counts that the page states about the chain were corrected.

The six owned suites, with `/usr/bin/python3` 3.12.3 and `-B` (the Python of the Pi Agent virtual environment has no `os.pidfd_open`, and they fail with it), one at a time, under `umask 022`, **in a copy of the tracked files made under `umask 022`**: this machine's own `umask 002` makes every file of a checkout group-writable, and in such a checkout the suites fail with `SOURCE_INPUT_DRIFT` on all 51 rows of the installer lock (mode 664 or 775 against the recorded 644 or 755), whatever the change; CI's checkout is made under `umask 022` as the workflow says. `git status` of the work tree showed nothing new after any of the runs.

| suite | result |
|---|---|
| `tests/test_owned_native_acceptance.py` | 46 tests (17 to 29 s); all OK in 6 of 13 runs of the whole suite, and in the other 7 one or two tests failed with `TEARDOWN_UNCERTAIN` (time budgets, below) |
| `tests/test_owned_ci_authority.py` | 72 tests, 71 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (below) (37 s) |
| `-m unittest discover -s tests -p test_owned_process_custody.py` | 45 tests (25 to 51 s); all OK in 6 of 8 runs, and in the other 2 tests failed for want of time (below) |
| `-m unittest discover -s tests -p 'test_owned_custody_*.py'` (departure, reproof, runtime P2) | 66 tests OK (25 s) |
| `-m unittest discover -s tests -p test_owned_proc_lifecycle.py` | 21 tests OK (3 s) |
| `tests/test_owned_suite_reaper.py` | 23 tests OK (51 s) |

The suite that fails on purpose is the new check of the release gate (commit `8f60027`): `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` is the page that explains the label, and a release must not be built on a page written for the one before. Its title still says "Source authority of 0.2.18: who reviewed it, and what that does not cover" and its "Accepted by the repository owner on 2026-12-15" sentence names 0.2.18, so the check, which compares them with `VERSION` (0.2.19), reports both. That test is the gate's page check applied to the page that is in the tree: it fails, by design, for every commit whose review page is about another release than the one `VERSION` names, and passes once a page for that release is recorded and the chain is frozen again with it. A run of the suite in which only that test fails is not a defect of the suite; the record of a review is written by the reviews and the repository owner, not by the integration.

Time budgets. The process tests of these suites give the processes they start short budgets (a probe with a deadline of 0.1 s, waits of 3 s, a teardown bound of 3 s, a custody work budget of a few seconds), and on this machine, whose load average was 8 to 26 while they ran, some of them ran out of budget and failed with `TEARDOWN_UNCERTAIN` (the controller could not prove the process tree empty in time), `COMMAND_DEADLINE` or `CUSTODY_DEADLINE`. Whole-suite runs on clean copies of the final tree and of the commits before it: the native acceptance suite 13 runs, 6 of them OK; the failing tests were `test_version_probe_has_time_and_output_bounds` (5 runs; 1 of 12 runs of the test alone) and `test_command_failure_output_and_time_bounds`, its `sleep` case (4 runs; none of 8 runs alone). The process custody suite 8 runs, 6 of them OK; the failing tests were `test_parent_death_after_work_expiry_still_cleans_stubborn_tree` (2 runs: the child that the test starts reached its work deadline while it waited for a line) and, in the one run at a load average of about 26, `test_global_timeout_cleans_stubborn_child_and_keeps_failure_hold`, `test_known_work_expiry_still_allows_verified_stop_and_preserves_hold` and `test_real_detached_node_with_quoted_provisioned_path`. The other suites passed in every run (the CI authority suite with only its one test that fails on purpose, 5 runs; custody 5, lifecycle 5, suite reaper 5). The code under the failing tests is the same as in `3cc8977` (this integration changed two constants in the controller), no process of the tests was left behind after any failure, and the other tests of a suite passed in a run in which one failed. A quiet machine was not available, so how often the suites pass on a CI runner is not known; a failure of one of these tests with one of these three codes should be read as the load, not as a change of the chain, and the suite run again.

Re-run policy for the owned suites. A failed owned suite is read before it is run again. A failure of a process test with `TEARDOWN_UNCERTAIN`, `COMMAND_DEADLINE` or `CUSTODY_DEADLINE` is a time budget that a loaded machine missed: run the failed job again on its own (on GitHub, the job and not the whole workflow), and **record every failed run**, with its run id, the test and the code, in the pull request, so that the number of failures stays visible and a green run does not erase it. A second failure of the same test on the same commit holds the release: the load is then not an explanation that is enough, and the job is not run a third time to get a green one. **`CUSTODY_READ_BOUND` is a third kind: it comes from the machine, not from time and not from the commit.** The process custody of the suites reads `/proc/net/tcp` (`tests/owned_process_custody.py`: at most 2 MiB for one read of that file and, by default, 4 MiB for all the reads of one operation), so on a machine whose table of TCP sockets is large four tests of `tests/test_owned_native_acceptance.py` (`test_owned_listener_and_bounded_stop`, `test_http_total_deadline_rejects_slow_trickle`, `test_selected_pipeline_executes_closure_overlay_binding_before_owned_web_fixture` and `test_synthetic_composition_listener_rpc_state_restart_cleanup`) fail with it, on any commit and on every run, until the table is smaller. Measured on 2026-12-18: thousands of sockets in `TIME_WAIT` that other test runs had left on this machine made the table 1.19 MB, and the four tests failed twice in a row; 6,000 short loopback connections made on purpose gave 1.17 MB, and the same four failed; the same tree passed with the table at 0.2 MB and at 0.93 MB (4,500 connections). Before an owned suite is run by hand on a machine that other people or agents share, read `wc -c < /proc/net/tcp` (it has to be well under 1,000,000) and run the suite when it is: `TIME_WAIT` sockets are gone after 60 seconds. Record the size of the table with the failed run. The other five owned suites were not run with a large table. A GitHub runner's table is small, so there `CUSTODY_READ_BOUND` is a finding and not something to wait out. A failure with any other code (`SOURCE_INPUT_DRIFT`, `SOURCE_PIN_DRIFT`, `COMPONENT_BINDING`, `CHANGED_AFTER_REVIEW` and the like) is not about time, is never run again, and is a finding. The plugin's own tests are not run by this repository's CI: what this document lists for them was run by hand, and they count as passed in CI only where the plugin's repository shows a run for the bundled source commit.

What the suites found in the integration: the first refresh of the chain added the helper to the freeze's role list and to the closure of the handoff but not to the handoff's own role list, and `test_current_composition_binds_the_release_source` and `test_the_review_record_says_what_the_label_says` stopped at `COMPONENT_BINDING` (the controller requires the roles of the lock, the freeze and the handoff to be equal). The tool that recomputes the chain carries the handoff's roles over as they are and did not notice (its own check compares what it builds with what is committed, and both had the same gap); the handoff's list was corrected and the chain recomputed. After that the only failing test is the one above.

The controller's own `release COMMIT` command, run in a clean clone of the integrated commit made under `umask 022`, passes its identity checks (the label is operational, every bound byte and the pin chain match, the checkout is that commit and clean) and then holds with `REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19`, the same reason as the failing test. Past that check the next hold concerns the files changed since the commit that page names as the last reviewed one: over a hundred files differ from it, and the record may change five. Its code is no longer `CHANGED_AFTER_REVIEW`. At that point the controller read at most 4096 bytes of the output of a git command, and the list of the changed files is 4,330 bytes (3,769 bytes at the previous refresh of the chain), so a scratch run that only skipped the version check stopped with `GIT_IDENTITY`; with that bound lifted, as well, in a scratch copy of the controller's functions, it read `CHANGED_AFTER_REVIEW`. The release stops either way. The controller, a bound and reviewed file, was not changed for the misleading code in that integration; the section "Review round 2" below changes it (the bound is now 4 MiB, and a longer answer is the hold `GIT_OUTPUT_TOO_LARGE`), so that the same run now reads `CHANGED_AFTER_REVIEW`. The reviews of 0.2.19, when they are recorded, move the reviewed commit and shorten the list. Neither hold is cured by this branch, and neither should be. The six suites were also run on a clone of the last commit before the final refresh of the chain (that refresh moves only hashes), and no fixture process of the suites was left behind after any of the runs; the integrator's hand-over has those numbers.

Not run: macOS (no Mac: the Mac side of the replacement, where a host outlives Pi Web, `UV_LINK_MODE=clone`, and the macOS jobs), Windows and WSL2, a real Omnigent host or Pi Web restarting onto 0.23.0, a server, whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote, the 10 retention cases of the plugin's UI installer (they need a private PID namespace, which AppArmor refuses here), the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need `npm ci` and the network) and the workflows themselves (no GitHub run exists; the time limits are estimates). Also not run, as in the sections before: the genuine Ubuntu acceptance (it runs on the pull request, not for a tag), bash 3.2 (there is none here), `tests/macos-installer.mjs`, the Docker UI installer test, `npm audit` and the plugin's server-contract run. Bytes "downloaded" depend on how they are counted: the figures above are what the index passed on (wheels, not their metadata), compressed, with the cache of this scratch folder as the cache of the host.

## Review round 2 of 0.2.19: the page's model pick within one deadline, the release gate's bound on Git's output, the wording about hash-locked requirements — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3, Node 22.23.4; a reference Omnigent 0.23.0 install with its Python 3.12.3, used read only)

Written and run by an AI agent (a fixer of the workflow); no person has read the code or these results. Everything ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one suite at a time, in a copy of the work tree made under `umask 022` (this machine's own `umask 002` makes the owned suites fail); `PA_TEST_NODE` was a copy of the Node 22.23.4 binary. The live Pi Agent installation, its host, Pi Web and every server were neither started, stopped, written to nor tested against, and no fixture process of the suites was left behind. **None of the new code ran against a real agy, a real tmux session, a test bed, a Mac or an Omnigent server**: it ran against fakes and, for the import and the handler's namespace, the real 0.23.0 package.

**K1, the page's model pick.** In an Antigravity conversation, picking another model on the page has to switch agy's model. The server forwards the pick to the runner as a `model_change` event and waits 20 s for the answer (`_TUI_INJECT_FORWARD_TIMEOUT_S`, `server/routes/_sessions/helpers.py`; the package's own Claude handler keeps to 18 s). A scratch run (not kept) of the package's own `WSTunnelTransport`, built the way the server builds the client for a runner, showed that a request's `timeout` is not enforced on that transport (a request of 0.5 s against a runner that never answers was still waiting after 3 s), so a runner that answers late is not cut off by the server at 20 s. The runner's handler of the candidate ran `agy models` (12 s limit, 60 s cache), asked the server for the session's labels (no limit of its own), called `inject_model_command` (5 s to find the terminal, 5 s for the list, 5 s for the answer, typing, up to 2.5 s to take the text out; 17.5 s by the review's estimate, not measured), and only then reported the model to the server (5 s) and answered: more than 30 s in the worst case by those figures. Now:

| | the candidate | now |
|---|---|---|
| the catalog | a switch ran `agy models` whenever the last listing was older than 60 s (12 s limit, no single flight, a wait that did not look at the time left) | one catalog per process for 300 s, **shared** by the page's model-options request and the switch (the runner of a conversation serves both); one run of `agy models` for any number of callers (single flight); on a miss it runs with the time that is left less 6 s; a failure is never cached; a caller that runs out of time gets `antigravity_native_model_list_timeout` and the run goes on and fills the cache |
| the deadline | none; three waits of 5 s | one of 14 s from the request; every wait gets the smaller of its own limit and the time that is left; `inject_model_command` takes `deadline=` and stops by it: it types only when 5.5 s are left, presses Enter only when 4.5 s are left, always keeps 2.5 s to take the text out; its tmux calls run with the time that is left (`subprocess.run(..., timeout=...)`) and not with the 10 s of the helpers |
| the answer | after the report to the server (5 s) | before it: the report (`external_model_change`, with the fallback `session.model` publish when it fails) runs in a background task |
| a call that does not return | the request hangs until it returns (the server's 20 s is not enforced on the tunnel), and a second pick can type into the terminal again | the handler answers at the deadline plus 1 s (15 s at the very worst) with 503 `antigravity_native_model_timeout` and keeps a marker for the conversation until the thread is over: a second request gets 409 `antigravity_native_model_change_in_progress` |
| the reasons | the generic 503 for a failed `agy models`, for the labels and for every error that is not one of the function's | 503 and 409 with the codes and details of `docs/OMNIGENT-PATCHES.md`, among them one for each of the three ways the time can run out (nothing typed; typed and taken out; Enter sent and the command perhaps applied) |

`docs/OMNIGENT-PATCHES.md` now says what the page shows in each case, read from the 0.23.0 package and **not run against any server**: the status and the detail of a refusal reach the person inside the server's own sentence ("The terminal was not switched to <model>: the runner returned status <N> (<detail>). It is still running on its previous model."), the error code does not (it is in the server's log), and that last sentence is untrue after a wrong model, a command that may still apply, and a call that did not return, so those details say so themselves. The rollback of the pick and the generic 503 happen for a conversation bound to a host, which is what this host's conversations are, and for another one only when it has its own inference setup. `docs/RELEASE-PREPARATION.md` has one sentence about it.

What the new tests run (`tests/omnigent-agy-model-switch-patch.sh`, section H, three scripts, and section I on the real package):

| script | what it does | result |
|---|---|---|
| `inject_model_command` on a fake agy terminal and a **fake clock** | the earlier scenarios, and a terminal that is slow to advertise, a list and an answer that come late, a tmux call that hangs at the first call, at the typing, at Enter and at every look, a deadline too short to type or to press Enter, and a sweep of 1080 combinations of deadline, terminal speed and tmux speed, none of which may end after the deadline, give a reason that is not true of what was typed, or leave the command in the box without saying so; the text of 2026-12-17, kept in `tests/fixtures/agy-inject-model-command.2026-12-17.py`, is the control | prints `ok (135 scenarios and a sweep of 1080 combinations of deadline, terminal and tmux speed; the control of 2026-12-17 is caught by 70 of 135 scenarios and by the sweep)` |
| the runner's handler, cut out of the patched `native_controls.py` with stand-ins for what it uses, and together with the real function on a fake terminal on the real clock | the overall deadline for a slow `agy models`, a slow terminal and a slow answer; the answer before the report to the server (a report that never returns does not delay it, and the fallback publish is kept); a catalog that is known costs no `agy models`; one change at a time; a call that does not return; every refusal's status, code and `waiting_on_person`; three whole-chain runs, one of them with the shipped constants: a call that does not return is answered at about 15 s (accepted between 14.5 and 15.5 s), a 7.5 s `agy models` and a terminal that does not answer are answered at about 14 s (accepted between 13.5 and 15 s) | prints `ok (107 answers checked in 36 scenarios and three whole-chain runs on the real clock)` (about 25 to 30 s, most of it the run with the shipped constants) |
| `models.py` against a fake `agy models` | the 1.5.25 sample, escape codes, bad rows, duplicates, errors; the cache (hit, miss, time to live at the edge, copies, keyed by binary); single flight with five callers; a caller that runs out of time while the run goes on; a failure shared by three callers and not cached; a stale run; no thread to run it in | prints `ok` (53 check statements, some of them run for several inputs) |
| section I: the same scripts on a patched copy of the **real** 0.23.0 package (read only, copied) | `inject_model_command` on the real module; the handler in the namespace of the real `native_controls` (real `JSONResponse`, `Response`, `httpx`, `asyncio`, logger); `models.py` with only `agy_binary_path` replaced; the import of `runner.app`, `host.connect`, `native_controls`, `model_option_routes`, `bridge` and `models` | the four PASS lines of section I: the import, the function on 135 scenarios and the sweep, the handler on 107 answers in 36 scenarios and three whole-chain runs, and `models.py` |

The handler and the function also get a symtable check: every name they use is a name of `build_native_controls()` (a parameter or a local), a module-level name of `native_controls.py`, or a builtin, and every free name of the function exists in `bridge.py`.

By hand, deliberate changes to the new code, each tried against the tests (this is not part of CI): 18 to `inject_model_command` (17 caught; the one that survived removes a clamp that keeps a negative number of seconds out of a message, which a terminal cannot cause), 13 to the handler (13 caught) and 12 to `models.py` (10 caught at the first run; the two survivors, a cache hit that handed out the cached rows themselves and an `agy models` limit of 60 s instead of 12 s, each got a check and are caught now). An earlier batch of the function's changes also found that typing could use the 2.5 s kept for taking the text out; two scenarios now catch that.

**K3, the release gate's bound on Git's output.** `git()` in `scripts/owned-ubuntu-acceptance-ci.py` accepted at most 4096 bytes, and the list of files changed since the last reviewed commit is 4,330 bytes (116 files), so the release hold read `GIT_IDENTITY`, which names neither the files nor the cause. It now accepts up to `GIT_OUTPUT_MAXIMUM`, 4 MiB; a failing Git is still `GIT_IDENTITY`; a longer answer is `GIT_OUTPUT_TOO_LARGE: `git <command>` printed N bytes, and this check reads at most M.` Four tests were added to `tests/test_owned_ci_authority.py` (76 tests in the file now, 72 before): 116 files of 53 bytes each (6,264 bytes of names, longer than the old limit) changed after the review hold with `CHANGED_AFTER_REVIEW` and not `GIT_IDENTITY`, in two variants; a long list of dirty files holds with `DIRTY_CHECKOUT`; `git()` accepts exactly the bound and refuses one byte more with the text above, and a failing Git is still `GIT_IDENTITY`; and the whole `release` route with the bound set below the list holds with the new code. Against the old `git()` put back in a scratch copy, all four fail (as intended); the one test that fails on purpose, `test_the_review_page_is_about_the_release_that_version_names`, still does (the review record is written at release time). The controller is a bound file, so the pin chain was refreshed (below).

**K4, the wording.** `rootfs/bin/pi-agent-env.sh` said "hash-locked requirements" in the comment before `PI_OMNIGENT_UV_CONSTRAINTS`, while the lock is passed to uv as `--constraints`, which pins versions and verifies no hash. It now says that the lock has hashes, that `--constraints` does not check them, and that the hashes are checked by the omnigent stage's own `uv pip sync --require-hashes` and by the plugin's download before it replaces an Omnigent it already manages. The same statement was in the headers of `rootfs/bin/omnigent-plugin-darwin-patch.mjs` and `rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs` (and in the 3-line comment each of them inserts into the plugin, which `tests/model-options-hook.sh` compares byte for byte) and in the docstring of `pinned_omnigent` in `rootfs/bin/pi-agent-resume.py`; all four are corrected. Left as they were because they are accurate: `install.sh`, `tests/ci-real-environment.sh`, `docs/MACOS-INSTALLER-CI.md`, the header of `vendor/omnigent-requirements.lock`, `README.md`, the sections of this file and `docs/OPERATIONS-GOTCHAS.md` that say that the omnigent stage checks hashes.

**Suites**, one at a time, `/usr/bin/python3` 3.12.3 with `-B`; *without* is `PA_TEST_REQUIRE_REAL=0` and no real package, *reference* the read-only Omnigent 0.23.0 reference install's Python and site-packages as in the table of the section above (no install home, no Pi CLI):

| suite | without | reference |
|---|---|---|
| `tests/omnigent-agy-model-switch-patch.sh` | 75 passed, 1 SKIP line (74 before) | 79 passed (78 before) |
| `tests/omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 128 passed, 1 SKIP line (no install home) |
| `tests/omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 253 passed, 1 SKIP line (no install home) |
| `tests/omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 82 passed, 1 SKIP line (no install home) |
| `tests/test_omnigent_model_options_patch.py` | 50 tests OK, 4 skipped (layers F and G) | 50 tests OK, 1 skipped (layer G, the Pi CLI) |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | | 107 passed · 35 passed (`PA_TEST_OFFLINE=1`) |
| `tests/intel-mac.sh` (`PA_TEST_OFFLINE=1`, sections A to C) | 27 passed, 2 SKIP lines | |
| `tests/model-options-hook.sh` (the pinned plugin 0.3.45 and paseo 0.1.29 archives) | 66 passed | |
| `tests/resume-no-proc.sh` · `python3 -B -m unittest discover -s tests -p test_local_resume.py` | | 13 passed (it needs a Python with httpx and PyYAML: the reference Python) · 38 OK |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` | 16 passed · 38 passed | |
| `tests/native-maintenance-consumers.test.py` · `node tests/plugin-patch-coverage.mjs --root .` | 9 OK (in the work tree itself: one of its tests runs `git show` on an earlier commit, and fails in a copy without the repository) · 60 checks, none failed | |
| `tests/host-name.sh` (no omnigent package: layer K skips) · `tests/installer-rerun.sh` | 188 passed, 1 SKIP line · 31 passed with the pinned uv 0.12.10 (30 passed and 1 SKIP line without it) | |
| `tests/disk-preflight.sh` · `tests/cli-wrappers.sh` · `tests/macos-ci-isolation.sh` | 90 passed · 37 passed · "PASS (portable fixture only)" | |
| `tests/node-sha256.sh` · `tests/agy-wrapper-argv0.sh` · `tests/pi-wrapper-session-home.sh` | 52 PASS lines, none failed · 10 passed · 12 passed | |
| `python3 -B tests/test_unshare_omnigent.py` · `node --test tests/pi-agent-doctor.test.mjs` | 19 OK · 32 pass | |
| `tests/antigravity-installer.sh` (`PA_TEST_OFFLINE=1`) · `tests/test_release_packages.py` · `node --test tests/artifact-manifest.test.mjs` | "tests passed" (no count printed) · 7 OK · 26 pass | |
| `node --test tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` · `node --test tests/agy-session-helper.test.mjs` | 56 pass · 99 passed · 13 pass (81 s) | |
| `tests/test_owned_ci_authority.py`, in a copy with the chain refrozen (below) | 76 tests, 75 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (72 tests before) | |
| `tests/test_owned_native_acceptance.py` · `test_owned_process_custody.py` · `test_owned_custody_*.py` · `test_owned_proc_lifecycle.py` · `tests/test_owned_suite_reaper.py` | 46 OK (22 s) · 45 tests, OK in 2 of 5 runs, see below · 66 OK (27 s) · 21 OK (3 s) · 23 OK (56 s) | |
| `tests/omnigent-pin-consistency.sh` | 7 passed, 0 failed | |

The process-custody suite is the one that ran out of time: under this machine's load (12 to 18 while it ran, mostly other people's work), all 45 of its tests were OK in 2 of 5 runs of my copy and in 1 of 3 runs of the unmodified candidate (`237aad2`, a copy made the same way); every other run had one test of the detached-custody class stop on a short budget of its own (`COMMAND_DEADLINE`, or the child's report of the same hold), a different test each time, as the section above records for this suite.

Static checks: `git diff --check` (no output), `bash -n` on the three model-switch, apply and composition suites and on `pi-agent-env.sh`, `ast.parse` on the patch, `pi-agent-resume.py`, the controller and `tests/test_owned_ci_authority.py`, `node --check` on the two plugin patch scripts: all clean.

**The owned-acceptance pin chain**, refreshed with `refreeze-again.sh` of the integrator (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode), no `--add` (no new installer input): `members.py`: 45 installed plugin members, 1 changed (`src/installer.mjs`, because both plugin patch scripts changed); `regen.py installer --write`: 51 installer rows, 5 changed (`rootfs/bin/omnigent-agy-model-switch-patch.py`, `rootfs/bin/omnigent-plugin-darwin-patch.mjs`, `rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs`, `rootfs/bin/pi-agent-env.sh`, `rootfs/bin/pi-agent-resume.py`), none added; the lock's own hash moved and with it the constants `INSTALLER` (in the controller) and `SOURCE_LOCK_SHA` (in `tests/owned_native_acceptance.py`); `regen.py chain --write`: 36 component rows, 4 changed (the controller, `tests/owned_native_acceptance.py`, `tests/test_owned_ci_authority.py` and this file), the freeze, the archive (36 members), the handoff and the CI lock rebuilt; check mode: the committed lock equals the rebuilt one, and freeze, archive, handoff and CI lock equal what is committed. No hash was written by hand. `tests/omnigent-pin-consistency.sh` and the owned suites above ran after it, in a copy refrozen the same way.

**Not run.** A real agy (any version), a real tmux session, the 0.23.0 test bed, a real Omnigent server, the page, macOS and its jobs, Windows and WSL2, the Pi CLI layer G of the model-options test, the `real` column of the counts table (it needs the live tree), a human review. Also not run: `tests/macos-installer.mjs` and sections D and E of `tests/intel-mac.sh` (they need a Mac, an Intel Mac and the network), the genuine-CI job of the owned acceptance (it runs on GitHub), and the rest of the matrix of the section above that this round's changes do not reach (the shared-runtime archive suites, which need `npm ci` and the Pi Web repository over the network; `tests/upgrade-rehearsal.sh`, which needs the real uv and PyPI; the plugin's own suites, whose repository was not touched; `tests/ci-real-environment.sh`).

**Open.** (1) The new model-switch code has never run against a real agy: the next step is the 0.23.0 test bed, with a server that has a model menu, for a cold `agy models`, a pick while agy is busy, with text in the input box, with a narrow pane, and for the time the whole thing takes. Until then "the page's model pick switches agy's model" is shown with fakes only. (2) What the page shows in each case is read in the 0.23.0 package; a server that adds its own pages and routes was not read, only the package's own pages were. (3) A scratch run showed that the package's tunnel does not enforce a request's timeout, so a runner that does not answer at all would be waited for beyond the server's 20 s; the runner is built to answer within 15 s and the handler does so in the tests with fakes, but that is only as good as its event loop. (4) Each process keeps its own catalog: the runner of a conversation serves the menu and the switch from one, the host's own answer has another, so a cold start can run `agy models` twice. (5) One deliberate change of the function (a clamp on a number of seconds in a message) is not caught by any test; it cannot be reached by a terminal. (6) The owned suites give short budgets to the processes they start; on a loaded machine one or two of their tests can fail for want of time, and a repeat decides (see the section above). (7) `test_the_review_page_is_about_the_release_that_version_names` fails on purpose until the review record is written at release time.

## Integration of review round 2 of 0.2.19: the kit's fixes merged, the plugin build of source commit c8213d3 (a killed command's lock is free), and the retest — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3, Node 22.23.4, uv 0.12.10; a reference Omnigent 0.23.0 install used read only)

Written and run by an AI agent (the integrator of the workflow); no person has read the code or these results. Everything ran in scratch folders under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one suite at a time (builds apart), in clean clones made under `umask 022`; the Node 22.23.4 and uv 0.12.10 binaries that ran were copies made for it. The live Pi Agent installation, its host, Pi Web and every Omnigent server outside the scratch folders were neither started, stopped, written to nor tested against, and nothing of the runs was left behind (no process, no scratch folder). The machine was shared: its load average was 6.7 to 16.9 while the suites ran, most of it other sessions' work.

**Merged.** `wip/0219-fix2` (head `bb99148`: the page's model pick within one deadline, the release gate's 4 MiB bound on Git's output, the wording about `--constraints`) into the release line (`237aad2`) with a merge commit, `d5f1add`; no conflict (19 files, 1,800 lines added, 403 removed). Nothing of the series was rewritten.

**The plugin build, vendored.** The plugin's second fix round (a local branch, head `c8213d3133339312c34ddab1fffa31d2326e4241`, not pushed) changed `src/common.mjs`, `bin/install-ui.mjs` and `src/omnigent.py` (K2): a lock whose owner was killed and has not been collected by its parent (a defunct process, state Z) is free, in the operation lock, in the lock of the UI installer and in the host receipt of the Python adapter. `0.3.45-antigravity.0` was vendored again, so the version string still does not tell the builds apart; the hash does:

| | before (`0aac105`) | now (`c8213d3`) |
|---|---|---|
| bytes · sha256 | 354,326 · `d372920e3d22ce4ecf948df4c9be34413ddaf7fd0a0c769dc51c62775acb23ca` | 358,282 · `b93c654bd9765068756635a75ba4999a367aa2276bd0574f599d7a82b8800154` |
| members | 42 | the same 42; five differ: `CHANGELOG.md`, `bin/install-ui.mjs`, `docs/maintenance-preservation.md`, `src/common.mjs`, `src/omnigent.py`; none added or removed |

Rebuilt here before it was accepted: `git archive` of the commit made under `umask 022`, `npm pack --ignore-scripts --offline`, with copies of the Node 22.23.4 and npm 10.9.9 of the live installation, under `env -i`. `c8213d3` built twice gives the same file twice, byte for byte the one the plugin's fixer made; the same recipe on `0aac105` gives the file that was vendored before (`d372920e...`), so the recipe is the one that made the earlier archive. Only `package/bin/cli.mjs` is executable, uid and gid are 0, every mtime is 499162500, nothing from `tests/` is in it. Its `combined.adapter.patch` hashes to `PIN_OMNIGENT_UI_SHA256` (`773df5e6...`), and `scripts/stage-frozen-packages.py candidate-packages DIR` stages the three archives, the plugin with `b93c654b...`. The places that named the old hash or commit now name this one: `lib/pins.sh`, `candidate-packages/manifest.json` (hash, source commit and status text), `PLUGIN_SHA` in `scripts/owned-ubuntu-acceptance-ci.py` and in `tests/owned_native_acceptance.py`, `tests/artifact-manifest.test.mjs`, `docs/OWNED-NATIVE-ACCEPTANCE.md`, `docs/RELEASE-PREPARATION.md`, and comments in `docs/OPERATIONS-GOTCHAS.md`, `README.md`, `tests/test_local_resume.py`, `tests/upgrade-rehearsal.sh` and `.github/workflows/deployment-ci.yml`.

**The kit's matrix** (every suite that the sections above list and that `deployment-ci.yml` runs), in the *real* environment that CI builds and requires: `bash tests/ci-real-environment.sh` (Omnigent 0.23.0 by hash from the lock, psutil 7.2.2, httpx 0.28.1, PyYAML 6.0.3, the pinned uv; 26 s) and `--pi-sdk` over a scratch copy of the live Pi Web tree (Pi 1.4.0 CLI), `PA_TEST_REQUIRE_REAL=1`, `PA_TEST_OFFLINE=1`. 33 runs, 11 minutes in all, every exit status 0, `git status` of the clone clean after each:

| suite | result |
|---|---|
| `python3 -B -m unittest discover -s tests -p test_local_resume.py` · `tests/test_unshare_omnigent.py` | 38 OK · 19 OK |
| `node --test tests/artifact-manifest.test.mjs` · `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages DIR` | 26 pass · 7 OK · three archives staged, the plugin `b93c654b...` |
| `node --test tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` | 56 pass · 99 passed |
| `tests/native-maintenance-consumers.test.py` (in a clone, which has the history) · `node tests/plugin-patch-coverage.mjs --root .` | 9 OK · 60 checks, none failed |
| `tests/antigravity-installer.sh` · `tests/node-sha256.sh` | "tests passed" (no count) · 52 PASS lines, none failed |
| `tests/model-options-hook.sh` · `tests/resume-no-proc.sh` · `tests/installer-rerun.sh` | 66 · 13 · 31 passed |
| `tests/intel-mac.sh` (`PA_TEST_OFFLINE=1`) | 27 passed, 2 SKIP lines (uv and PyPI are not looked for offline; section E needs an Intel Mac) |
| `tests/host-name.sh` | 194 passed |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` · `tests/omnigent-pin-consistency.sh` | 16 · 38 · 7 passed |
| `node --test tests/pi-agent-doctor.test.mjs` · `tests/disk-preflight.sh` · `tests/macos-ci-isolation.sh` · `tests/cli-wrappers.sh` | 32 pass · 90 passed · "PASS (portable fixture only)" · 37 passed |
| `tests/omnigent-agy-onboarding-patch.sh` · `python3 -B tests/test_omnigent_model_options_patch.py` · `tests/omnigent-agy-model-switch-patch.sh` | 85 passed · 50 OK, none skipped · 79 passed (140 s) |
| `tests/omnigent-agy-rpc-port-patch.sh` · `tests/omnigent-agy-instructions-patch.sh` | 129 passed · 254 passed |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | 107 passed · 35 passed |
| `tests/agy-wrapper-argv0.sh` · `node --test tests/agy-session-helper.test.mjs` · `tests/pi-wrapper-session-home.sh` | 10 passed · 13 pass (80 s) · 12 passed |

None of these counts differs from the section above or from review round 2's (the model-switch suite's 79 is the figure of round 2's *reference* column, now also the *real* one). With the real environment each suite requires its layers and none printed a SKIP, apart from the two Intel-Mac lines of `intel-mac.sh`.

**Counts by environment**, as in the section above: *without* (a Python 3.12.3 venv with only `httpx==0.28.1` and `PyYAML==6.0.3`, `PA_TEST_REQUIRE_REAL=0`), *reference* (the read-only reference install's Python and site-packages as `PA_TEST_OMNIGENT_PYTHON`, `PA_TEST_REAL_PYTHON`, `PA_TEST_PYTHON`, `OMNIGENT_023_PYTHON`, `PA_TEST_OMNIGENT_SP` and `OMNIGENT_023_SITE_PACKAGES`, no install home, the Pi 1.4.0 CLI of the scratch Pi Web copy as `W0219_PI_CLI_JS` with a scratch copy of Node as `W0219_PI_NODE`), *real* (above). `installer-rerun.sh` has the pinned uv in all three columns (without it 30 passed and 1 SKIP line):

| suite | without | reference | real |
|---|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 75 passed, 1 SKIP line | 79 passed | 79 passed |
| `omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 128 passed, 1 SKIP line (no install home) | 129 passed |
| `omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 253 passed, 1 SKIP line (no install home) | 254 passed |
| `omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 82 passed, 1 SKIP line (no install home) | 85 passed |
| `test_omnigent_model_options_patch.py` | 50 tests OK, 4 skipped (layers F and G) | 50 tests OK, none skipped | 50 tests OK, none skipped |
| `host-name.sh` | 188 passed, 1 SKIP line | 194 passed | 194 passed |
| `installer-rerun.sh` | 31 passed | 31 passed | 31 passed |
| `resume-no-proc.sh` | 13 passed | 13 passed | 13 passed |
| `intel-mac.sh` (`PA_TEST_OFFLINE=1`) | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines |
| `intel-mac.sh` with the network and the real uv | | | 33 passed, 1 SKIP line (section E needs an Intel Mac) |

**The plugin's own suites at `c8213d3`**, from a clean clone of that commit made under `umask 022` (the plugin's repository was only read), with what the plugin's CI builds: `uv venv` and `uv pip install omnigent==0.23.0` with the pinned uv, `src/native-maintenance/apply_maintenance_patch.py --strict` and `src/maintenance_preservation.py` on it, `PI_OMNIGENT_REQUIRE_SDK=1`, `PI_OMNIGENT_BIN`, `PI_OMNIGENT_PYTHON` and `PI_OMNIGENT_TEST_PYTHON` naming it, `PI_TEST_UV` the pinned uv, the plugin's own dev dependencies (Pi 1.1.0, typebox) as `node_modules`:

| suite | result |
|---|---|
| `node bin/check.mjs` | passed |
| `test_native_guard_behaviour.py` · `test_omnigent_contract.py` (against the real 0.23.0) | 6 OK · 6 OK |
| `node bin/test-python.mjs` | 172 tests OK |
| `node --test --test-concurrency=2` over the 21 files of `tests/*.test.mjs` except the UI installer's | 436 tests, 435 pass, 0 fail, 1 skipped (the SDK 1.4 consumer test, which needs a Pi Web fixture), 216 s |
| `tests/sdk14-consumer.test.mjs` with the scratch Pi Web copy (Pi 1.4.0) as `PI_OMNIGENT_TEST_WEB` | 1 pass |
| `tests/replace-uv.test.mjs` (the replacement against the real uv and a fake index) | 12 pass |
| `tests/ui-installer.test.mjs` | 63 tests, 53 pass, **10 fail** |
| `tests/server-contract/run.py --expect-sdk-version 0.23.0 --expect-server-version 0.23.0` (a real local Omnigent 0.23.0 server and the adapter, no model; the earlier sections listed it as not run) | 11 steps ok, 105 s |

All together the node suites are 499 tests: 489 pass, 10 fail, none skipped when the SDK 1.4 test has its fixture. The 10 are the retention-cleanup cases of `tests/ui-installer.test.mjs` ("positive retention tests require an observable PID namespace": this user cannot read `/proc/1/cwd`, so the plugin declines to clean up). The same 10 tests (by name) fail on the build before: `tests/ui-installer.test.mjs` run on a clean clone of `0aac105` the same way gives 62 tests, 52 pass, 10 fail; the one test that `c8213d3` adds there passes. A first run of the whole list failed two things for want of care with the environment and not of the code, and is not counted: with the SDK's `bin` folder first on `PATH`, `uv python find 3.12` answered with the SDK's own Python, the lab of the replacement test then had an `omnigent` on its `PATH`, and its test "with no Omnigent installed yet" found one installed and failed on the guard stand-in; and the server contract, started with `python3`, took `sys.executable` for another name than the console script's shebang and held with `MAINTENANCE_PRESERVATION_REQUIRED` (`unsupported-python-console-script`). With the folder off `PATH` and the contract started as `<sdk>/bin/python`, as CI does, both pass.

**The replacement, run with the real uv 0.12.10 and the real PyPI**, as in the section above (the old world is what a 0.2.18 host has: the files of `v0.2.18`, plugin `0.3.44-antigravity.0` from `1c49d2a`, Omnigent 0.16.0 installed by that plugin's own `pi-omnigent install-dependencies`, 966 MiB; the new world is this tree's `rootfs/bin`, the lock and the pinned plugin, `c8213d3`; the upgrade is `pi-omnigent install-dependencies --update`). `tests/upgrade-rehearsal.sh` is the repository's script (A and B). G1 to G4 and K are copies of its helper section with more scenarios, written again for this run and, like the earlier ones, **scratch only and not in the repository**; K needs a parent that kills the command and does not collect it, a small Python helper that starts the command in a session of its own, sends SIGKILL to its process group at a chosen moment and then does not `wait()` for 90 seconds, so that the killed process stays a zombie (state Z in `/proc`) for as long as a busy parent would leave it.

| run | result |
|---|---|
| `tests/upgrade-rehearsal.sh`, A and B in one invocation | A **26 passed**, 0 failed (old world 19 s, replacement 16 s); B **20 passed**, 0 failed (the wheel of omnigent 0.23.0 refused with a 404 after the 20 s stall; the old environment file for file as before, 7,993 entries, during and after; the command failed after 27 s with status 1 and said "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (... 404 Not Found ...)"; the retry against the healthy index ended with 0.23.0, the guard ok and nothing beside the environment); 122 s in all |
| **G1**, the network cut (HTTPS, HTTP and ALL proxy at a closed port, uv cache removed) | 21 passed. Exit 1 after 6 s: "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (Request failed after 3 retries in 3.9s: Connection refused (os error 111))", the stored attempt `pending`, reason `download-failed`; the old environment file for file (7,993 entries), the launcher unchanged, nothing beside it; the retry with the network: exit 0, 0.23.0, all 94 pins, guard verified |
| **G2**, SIGKILL to the whole process group while the download is held back | 21 passed. Killed 5 s after the start (status 137), no process of the group left, the old environment file for file, no journal and no attempt record (nothing had been moved). The next plain `install-dependencies`: exit 0, steps `update started` and `update completed`, 0.23.0 with the guard verified, nothing beside the environment; an explicit `--update` after it: 0.23.0 again, ok. (The earlier scratch run of this scenario, in the section above, saw the 10 minute back-off of a recorded failed attempt on the next plain run; this run left no record and was not held back, and I did not look into the difference.) |
| **G3**, SIGKILL when the old copy is aside and uv has written the receipt of the new one | 14 passed. Killed 8 s after the start, the aside copy present, journal phase `installing`, 0.23.0 in the tool directory; the next plain run: step `recovery` `committed`, 0.23.0, guard verified, no aside copy, no stray 0.16.0, the launcher links fine; a further run: exit 0, `changed` false |
| **G4**, the index stopped when the aside copy appears (21 s after the start, 283 requests logged by then), an `--update` that was running | 13 passed. Exit 0 after 31 s, `upgrade.state` applied from 0.16.0 to 0.23.0, guard ok, 0.23.0, no aside copy: the offline install after the download needs nothing from the network |
| **K**, SIGKILL 1.0 s after the old copy was set aside (5 s after the start, journal `installing`); the killed command stays a zombie for 90 s | **29 passed.** The killed lock owner (the command's own pid) was in state `Z` when the first plain run started and still when it ended. The first plain run: exit 0 after 2 s, **no `OPERATION_BUSY`**, steps `recovery` `restored` and `update` `blocked` (the stored attempt is `rolled-back`, "an earlier replacement was interrupted", the 6 hour back-off); the tool directory is the old one **file for file, mode and sha256 as before (7,993 entries)**, Omnigent 0.16.0 runs, the launcher is as it was, no aside copy. The zombie went when its parent ended; a second plain run: `update` `blocked`, nothing changed; then `install-dependencies --update` (which ignores the back-off): exit 0, 0.23.0, 94 pins, guard verified, no aside copy; 175 s in all |
| **K, the control**: the same with the archive of `0aac105` (`d372920e...`, rehearsed as `UPGRADE_NEW_PLUGIN_TGZ`), the zombie held for 60 s, the checks turned around | 24 passed in the polarity of the control: the first plain run answered **`OPERATION_BUSY`** (status 1 after 1 s, no step) with the old copy still beside the tool directory and the owner still a zombie; after the zombie was gone the next run: `recovery` `restored`, `update` `blocked`, the old environment file for file; `--update`: 0.23.0. So the new build changes exactly the answer that K tests |

Not changed by it, and as before: the replacement is one step with the restart of Pi Web on Linux (`docs/OPERATIONS-GOTCHAS.md`), and a host that outlives Pi Web is not covered.

**The owned-acceptance pin chain.** Refreshed twice with the tools of the integrator (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode; no `--add`, no installer input was added; a small wrapper reads the old lock identity before the plugin hash of the lock is changed, and takes the new hash from the archive that `lib/pins.sh` names after checking that the pin equals the archive). First, for the vendoring: `pluginSha256` `d372920e...` to `b93c654b...`; `members.py`: 45 installed plugin members, 6 changed (`CHANGELOG.md`, `bin/install-ui.mjs`, `docs/maintenance-preservation.md`, `src/common.mjs`, `src/omnigent.py` and `src/omnigent.py.orig`, the pristine copy that the kit's host-name patch keeps); `regen.py installer --write`: 51 installer rows, 3 changed (`candidate-packages/manifest.json`, the plugin archive, `lib/pins.sh`); the lock's identity is now `sha256=35f6c9a7e857f5b83a53a3010c3a2e98a514440dfe048928cd914489447e4c96`, 20,550 bytes, 51 rows, in `INSTALLER` and `SOURCE_LOCK_SHA`; `regen.py chain --write`: 36 component rows, 5 changed (the workflow, `docs/OWNED-NATIVE-ACCEPTANCE.md`, the controller, `tests/artifact-manifest.test.mjs`, `tests/owned_native_acceptance.py`), the freeze, the archive (36 members), the handoff and the CI lock rebuilt. Second, after the last change of this file: only the row of `docs/TESTING.md` changes (the lock is the same, as no installer input is a document). Check mode after each: the committed lock equals the rebuilt one, and the freeze, the archive, the handoff and the CI lock equal what is committed. No hash was written by hand. The owned suites below ran after the first refresh and again after the second.

**The six owned suites**, `/usr/bin/python3` 3.12.3 with `-B`, one at a time, `umask 022`, `env -i`, in a clean clone made under `umask 022` (this machine's own `umask 002` makes them fail with `SOURCE_INPUT_DRIFT`), load average 7.0 to 9.3 while they ran:

| suite | result |
|---|---|
| `tests/test_owned_native_acceptance.py` | 46 tests OK (17 s) |
| `tests/test_owned_ci_authority.py` | 76 tests (72 in the section above, plus the four of K3), 75 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (36 s) |
| `-m unittest discover -s tests -p test_owned_process_custody.py` | 45 tests OK (24 s) |
| `-m unittest discover -s tests -p 'test_owned_custody_*.py'` | 66 tests OK (24 s) |
| `-m unittest discover -s tests -p test_owned_proc_lifecycle.py` | 21 tests OK (3 s) |
| `tests/test_owned_suite_reaper.py` | 23 tests OK (51 s) |

Each ran once and none needed a repeat; at the load of this run the time budgets of the process tests held (the sections above record `TEARDOWN_UNCERTAIN`, `COMMAND_DEADLINE` and `CUSTODY_DEADLINE` failures of the same suites at a load average of 8 to 26, so a failure of that kind on a busier machine says nothing about the code). The one failing test is the review-page check of the section above, and it fails for the reason given there.

**The controller's `release COMMIT`** in a clean clone of the commit made under `umask 022`: the identity checks pass (the label, every bound byte, the pin chain, the checkout is that commit and clean) and then it holds, exit status 1, with exactly

```
HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19, the release that VERSION names: its title "Source authority of 0.2.18: who reviewed it, and what that does not cover" does not name 0.2.19; its "Accepted by the repository owner on 2026-12-15" sentence does not name 0.2.19. It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for 0.2.19, freeze again, and only then build the tag.
```

as the section above predicted: the review record is written at release time, not by the integration. With the version check taken out in a scratch process (the controller's `review_page_problems` replaced, nothing written), the next hold is `CHANGED_AFTER_REVIEW`: 116 files changed since the commit that the page names, a list of 4,330 bytes, which the controller of the earlier round could not read (it stopped with `GIT_IDENTITY` at 4,096 bytes); round 2's `GIT_OUTPUT_MAXIMUM` of 4 MiB is what lets it say so.

**The heads these runs were made at.** The matrix, the counts by environment and the replacement rehearsal (A, B, G1 to G4, K and its control) ran on a clean clone of `fb86618`, the first refresh of the pin chain; the plugin's suites on the plugin's `c8213d3`; the six owned suites and the release check on `d33dc4a` (which differs from `fb86618` in one comment of `tests/test_local_resume.py`, a file the chain does not bind and whose 38 tests ran in the matrix) and again on `0e65dcf`, which has this section in it. At `0e65dcf` the whole matrix ran once more as well, in the same *real* environment: 33 runs, 9.2 minutes, every exit status 0, `git status` clean after each, and every count equal to the table above (the load average was 7.6 to 14.1); the six owned suites there gave 46 OK, 76 with the one failure on purpose, 45 OK, 66 OK, 21 OK and 23 OK, at a load average of 7.0 to 9.0, and the controller's release hold had the same text byte for byte. What follows `0e65dcf` is this paragraph and the refresh of the chain after it, which change `docs/TESTING.md` and the four files that the refresh rebuilds (the freeze, its archive, the handoff and the CI lock) and no other file, and the owned suites and the release check were run a last time on the head that ends the series, with the same results.

**Not run.** A real agy (any version), a real tmux session, the 0.23.0 test bed, a real Omnigent server, the page, so K1 (the page's model pick within one deadline) is still shown with fakes and the real package only; macOS and its jobs (K2's `ps` path, the Mac side of the replacement, `UV_LINK_MODE=clone`), Windows and WSL2; whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote; the 10 retention cases of the plugin's UI installer (AppArmor refuses the private PID namespace they need, and the Docker job of the plugin's CI was not run); the plugin's `native-ui` job (Pi Web at its pinned commit with `npm ci`, `tsc` and `next build`) and its `npm audit`; the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need `npm ci` and the network) and the workflows themselves (no GitHub run exists); the genuine Ubuntu acceptance (it runs on the pull request, not for a tag); bash 3.2 (none here); `tests/macos-installer.mjs`; the second server of the plugin's contract job (0.26.0); K at other moments than 1.0 s after the set-aside, and with a parent other than a plain process that does not collect (a real Pi Web as the parent); the G and K scenarios in CI (they are scratch only).

**Open.** (1) K, G1 to G4 and their helper are not in the repository: the next integration has to write them again, or the repository's rehearsal gets them. (2) K2 is the plugin's own change and no person has read it; it was run here with a zombie made by a helper, with the real uv and the real PyPI, but not under a real Pi Web that fails to collect a child. (3) `tests/replace-uv.test.mjs` fails in an environment where uv finds Python 3.12 in a folder that also has an `omnigent` (the SDK's venv); that is the test's environment and not the plugin's code, but the plugin's own CI puts the SDK's `bin` on `PATH`, so it may meet it there (not checked). (4) The owned suites give short budgets to the processes they start; on a loaded machine one or two of their tests can fail for want of time, and a repeat decides (the runs here did not need one). (5) `test_the_review_page_is_about_the_release_that_version_names` and the release hold above stay until the AI reviews of 0.2.19 are recorded on `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` and the chain is frozen again with them. (6) Every line of this section, like the code it tests, was written and run by AI agents; no person has reviewed any of it.

## Release and documents, round 3 of 0.2.19: the workflow's order, the release gate, the install root, the Mac route, the way back, the wording about time — 2026-12-18 (Linux x86_64, bash 5.2.21 and a Linux-built GNU bash 3.2.0, Python 3.12.3, Node 22.23.4; load average about 8 and 415 GB free on the disk)

Written and run by an AI agent (a fixer of the workflow); no person has read the code, the documents or these results. Everything ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one suite at a time, in a copy of the work tree made under `umask 022`; `PA_TEST_NODE` was a copy of the Node 22.23.4 binary. The live Pi Agent installation, its host, Pi Web and every server were neither started, stopped, written to nor tested against, and no process of a suite was left behind.

| change | what it is | where it is checked |
|---|---|---|
| `.github/workflows/deployment-ci.yml` | the authority suite is the last step of the job `recovery-and-plugin` and still has no condition; the four steps after the native acceptance (custody, reaper, shared runtime, composite) run unless the run was cancelled (`if: ${{ !cancelled() }}`), so one failure does not hide the others; the header comment of the rehearsal job names no finding and no source commit | `tests/test_owned_ci_authority.py::WorkflowTests` and `tests/test_owned_native_acceptance.py::WorkflowTests` (1 test, OK); the file parsed with PyYAML, 16 steps in the order described |
| `scripts/owned-ubuntu-acceptance-ci.py`, `release COMMIT` | an owner's acceptance sentence that names another release as well as this one is `REVIEW_PAGE_NOT_FOR_THIS_VERSION`; Git's output is read up to 4 MiB plus one byte and then reading stops (`GIT_OUTPUT_TOO_LARGE`), and a Git command that takes longer than 10 seconds is ended | `tests/test_owned_ci_authority.py`: 2 new tests (the bytes read on the pipe are the bound plus one, and no Git process is left; a hanging Git is ended at the time it is given, 0.5 s and 1.5 s tried) and the extended review-page tests (7 more cases, the three pinned `GIT_OUTPUT_TOO_LARGE` sentences changed); 78 tests in all (76 before) |
| `install.sh`, `lib/common.sh` | an install root, or `PI_AGENT_DATA_DIR`, with a blank (space, tab, line break) is refused first of all, for every list of stages, with the variable named and nothing changed (`pa_check_install_root`); a path of more than 74 characters is not checked; on a Mac the end-of-install report adds the line that the host has to be stopped by hand first | `tests/disk-preflight.sh` section K (28 checks), `tests/omnigent-upgrade-report.sh` (6 more checks) |
| `tests/omnigent-pin-consistency.sh` | the five numbers that `lib/common.sh` copies from the plugin's source are compared with it: the plugin's 1 GiB floor, its estimate of a new environment, the order of the two environment sizes, the line of its disk rule, and the uv release of `lib/pins.sh` against the plugin's own | the suite: 12 checks (7 before); each of four changed numbers (`PA_PLUGIN_FLOOR_MIB` 1024 to 512, `PA_PLUGIN_NEW_ENV_MIB` 600 to 700, `PA_PLUGIN_ENV_MIB` 580 to 650, `PIN_UV_VERSION` to 0.12.11), made in a copy, failed exactly one new check; the check of the disk rule's line was not mutated, because the plugin archive is pinned by its hash |
| `README.md`, `docs/RELEASE-PREPARATION.md`, `docs/OPERATIONS-GOTCHAS.md` (sections 27 and 28), `docs/ANTIGRAVITY.md`, `docs/MACOS-CUTOVER.md`, `docs/TESTING.md`, `candidate-packages/manifest.json` | what depends on the day it was written is written as a procedure (when a release counts as accepted, how a failed owned suite is run again, what the review page has to say), no finding ids, no statement about a particular server, no statement that the plugin build is unpushed; the way back to 0.2.18 as two routes for Linux and the additions for a Mac; the Mac route of the upgrade (the host stopped by hand first); the plugin's row of the manifest names no state of its branch | read; `tests/artifact-manifest.test.mjs` (26 OK); `grep` for the removed phrases finds only the address that 0.2.18 already named in section 14 of `docs/OPERATIONS-GOTCHAS.md` (a command for a person to run) and in `docs/MACOS.md` |

When this section was written, every sentence of those documents and of `install.sh` that depends on what the plugin of the final build does (the copy that it keeps after a replacement, `pi-omnigent repair --rollback`, its stop and its search for processes on a Mac) carried the words "(plugin 0.3.45-antigravity.0)", so that it could be checked against that plugin's own source before the release. **That check was made in the integration of round 3 (the next sections) against the plugin's source commit `d23a1eb`, and the marks are gone** (`grep -n '(plugin 0.3.45-antigravity.0)' README.md docs/*.md install.sh` finds nothing); several of the sentences were wrong for that build and were rewritten (the next section says which), and `install.sh`'s sentence for a Mac no longer prints the plugin version.

Counts (all in a clean copy of the tree, under `umask 022`):

| suite | result |
|---|---|
| `tests/disk-preflight.sh` | 118 passed, 0 failed (90 before); the same under a Linux-built GNU bash 3.2.0 |
| `tests/omnigent-pin-consistency.sh` | 12 passed, 0 failed (7 before) |
| `tests/omnigent-upgrade-report.sh` | 44 passed, 0 failed (38 before); the same with `install.sh` sourced by bash 3.2.0 |
| `tests/omnigent-fresh-install.sh` · `tests/installer-rerun.sh` | 16 passed · 30 passed and 1 SKIP line (no uv 0.12.10 on the `PATH` of the run) |
| `node --test tests/artifact-manifest.test.mjs` · `node --test tests/pi-agent-doctor.test.mjs` | 26 pass · 32 pass |
| `install.sh` under bash 3.2.0, with a blank in `PI_AGENT_HOME`, with no stage and with a stage that does not exist | refused with the message, exit status 1, nothing created in that folder |

**The owned-acceptance pin chain was not refreshed by these commits.** They change bound files: `install.sh`, `lib/common.sh` and `candidate-packages/manifest.json` (rows of the installer lock), and `.github/workflows/deployment-ci.yml`, `docs/TESTING.md`, the controller and `tests/test_owned_ci_authority.py` (rows of the freeze). In the tree as it is, `tests/test_owned_ci_authority.py` ran 78 tests with 42 failures and 21 errors, almost all of them `IMMUTABLE_SOURCE_DRIFT` (the bound bytes are not the locked ones), and the other five owned suites are expected to fail the same way. The chain is refreshed once, after the last change to any bound file. To show that nothing but that is wrong, a scratch copy of the tree (a new Git repository in a scratch directory, never the work tree) was refreshed with the tools that recomputed the chain for 0.2.18 and for the assembled 0.2.19 (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode, which found the rebuilt documents equal to the written ones): the installer lock kept its 51 rows (3 changed), the freeze its 36 rows (5 changed), the plugin inventory its 45 members (none changed). Over that copy, one run of each, at a load average of 7.6 to 8.3: `tests/test_owned_native_acceptance.py` 46 tests OK (16 s); `tests/test_owned_ci_authority.py` 78 tests, 77 OK and **1 failing on purpose** (`test_the_review_page_is_about_the_release_that_version_names`, 43 s); `test_owned_process_custody.py` 45 OK (25 s); `test_owned_custody_*.py` 66 OK (25 s); `test_owned_proc_lifecycle.py` 21 OK (3 s); `tests/test_owned_suite_reaper.py` 23 OK (51 s). On the next commit (wording of marks in three documents that no owned suite reads), with the chain refreshed again in a scratch copy in the same way (the same rows changed): `tests/test_owned_ci_authority.py` 78 tests, 77 OK and the 1 on purpose (47 s); `tests/test_owned_native_acceptance.py` was run 5 times: 46 OK at a table of 0.18 MB and 46 OK at 0.93 MB (made with 4,500 loopback connections), and 4 of its tests failed with `CUSTODY_READ_BOUND` in the 3 runs at 1.17 to 1.19 MB (two of them with the table as other runs had left it, one with 6,000 connections made on purpose), as the re-run policy above says. These are all the runs of that suite on that commit: none is left out.

**Not run.** A real Mac (the bash 3.2 here is a Linux build; the Mac route of the upgrade and of the way back is reasoned from the plugin's source and from sections 5, 6 and 21 of `docs/OPERATIONS-GOTCHAS.md`, not run); GitHub (no run of any workflow exists, so the order of the steps and the time limits are shown by parsing the file and by the two workflow tests only); `tests/upgrade-rehearsal.sh` and the replacement itself (the plugin's source is being changed by its own fixer, and these commits do not touch what the rehearsal tests); the kept copy of the old Omnigent and `pi-omnigent repair --rollback` (they belong to the plugin's final build); the scenarios G1 to G4 and K of the integration, which are still not in the repository; the macOS jobs; the genuine Ubuntu acceptance.

**Open.** (1) The pin chain has to be refreshed after the last change to a bound file, and the review page written (`docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` still has to be about 0.2.19: it has to say that `install.sh` refuses a root with a blank, and which counts of bound files it names). (2) A path of more than 74 characters is still not checked by the installer. (3) The refusal of a blank blocks the whole installation, also its parts that do not need Omnigent. (4) The sentences marked "(plugin 0.3.45-antigravity.0)" had to be checked against the plugin's final build: done in the integration of round 3, below. (5) `tests/artifact-manifest.test.mjs` still names the source commit of the plugin build as a constant (lines 89 and 130), which has to move with the manifest's `sourceCommit` (it did, at that integration; it is still a constant that the next plugin build has to change by hand).

## Integration of review round 3 of 0.2.19: the model-switch and release fixes merged, the plugin build of source commit d23a1eb (it keeps the old Omnigent as the way back), the documents made true for it, a real agy run on record, and the retest — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3 and 3.12.12, Node 22.23.4, uv 0.12.10; load average 4.8 to 9.5 and about 411 GB free on the disk)

Written and run by an AI agent (the integrator of the workflow); no person has read the code, the documents or these results. Everything ran in scratch folders under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022` for clones and builds, one suite at a time (builds apart), in clean clones made under `umask 022`; the Node 22.23.4 (with npm 10.9.9) that ran was a copy of the live installation's binaries made for it, the uv 0.12.10 the pinned download that `install.sh` makes (`ensure_uv`, its sha256 from `lib/pins.sh`), and the Pi Web tree that the Pi 1.4.0 checks read a read-only copy of the `node_modules` of the live one, made into the scratch folder. The live Pi Agent installation, its host, Pi Web and every Omnigent server outside the scratch folders were neither started, stopped, written to nor tested against. The only servers that ran were local ones on the loopback interface (an Omnigent 0.23.0 for the plugin's contract suite and for scenario N below, and the stand-in package indexes of the rehearsal); the network was used for public downloads only (the pinned uv, PyPI and npm: the kit's real environment, the plugin's SDK and `npm ci`, and the rehearsal itself, which installs from the real PyPI). No process of a run was left behind. The machine was shared: its load average was 4.8 to 9.5 while the suites ran, most of it other sessions' work.

**Merged.** `wip/0219-fix3-switch` (head `45e108b`, one commit: the Antigravity model switch waits for a terminal that is starting, and the other findings of round 3; 5 files, 935 lines added, 242 removed) into the release line (`4177797`) with a merge commit, `508b365`; then `wip/0219-fix3-release` (head `03ea20e`, 11 commits: the authority suite last in its job and the steps after the native acceptance run after a failure, the release gate's one-release rule with a bound and a time limit on Git, the refusal of an install root with a blank, the Mac sentence of the end-of-install report, the comparison of the plugin's disk numbers with its source, and the documents written as procedures; 16 files, 577 lines added, 113 removed) with `e5a0494`. No conflict; nothing of either series was rewritten.

**The plugin build, vendored.** The plugin's third fix round (a local branch, head `d23a1eb29954ff3b9d9160717de0db0897718389`, three commits after `c8213d3`, 25 files, 2,482 lines added and 228 removed, tests included) makes the replacement keep the old Omnigent as the way back (`uv/tools/omnigent.previous`, `replace/previous.json`, `pi-omnigent repair --rollback`), adds an import check of the new copy (`src/smoke.mjs`) before it is accepted, makes the stop of the plugin's host and the search for what runs from the tool folder work without `/proc` (a Mac), and refuses a stop that would end its own command. `0.3.45-antigravity.0` was vendored again, so the version string still does not tell the builds apart; the hash does:

| | before (`c8213d3`) | now (`d23a1eb`) |
|---|---|---|
| bytes · sha256 | 358,282 · `b93c654bd9765068756635a75ba4999a367aa2276bd0574f599d7a82b8800154` | 377,427 · `601453ec81ad9efdf3f916d70f51cd52ac1d96bc5d380a9e5a1711a0400f1dad` |
| members | 42 | 43: `package/src/smoke.mjs` is added; 13 differ (`CHANGELOG.md`, `README.md`, `bin/cli.mjs`, `docs/maintenance-preservation.md`, `src/common.mjs`, `src/doctor.mjs`, `src/installer.mjs`, `src/issues.mjs`, `src/omnigent.py`, `src/replace.mjs`, `src/runtime.mjs`, `src/upgrade-text.mjs`, `src/upgrade.mjs`); none removed |

Rebuilt here before it was accepted: `git archive` of the commit made under `umask 022`, `npm pack --ignore-scripts --offline`, with copies of the Node 22.23.4 and npm 10.9.9 of the live installation, under `env -i`. `d23a1eb` built twice gives the same file twice, byte for byte the one the plugin's fixer made; the same recipe on `c8213d3` gives the file that was vendored before (`b93c654b...`, 358,282 bytes), so the recipe is the one that made the earlier archive. Only `package/bin/cli.mjs` is executable, nothing from `tests/` is in it. `scripts/stage-frozen-packages.py candidate-packages DIR` stages the three archives, the plugin with `601453ec...`. The places that named the old hash or commit now name this one: `lib/pins.sh`, `candidate-packages/manifest.json` (hash, source commit and status text), `PLUGIN_SHA` in `scripts/owned-ubuntu-acceptance-ci.py` and in `tests/owned_native_acceptance.py`, `tests/artifact-manifest.test.mjs` (the two constants at lines 89 and 130, which still have to be changed by hand with every plugin build), `docs/OWNED-NATIVE-ACCEPTANCE.md`, and comments in `tests/test_local_resume.py` and `tests/upgrade-rehearsal.sh`. `tests/artifact-manifest.test.mjs` 26 pass, `tests/test_release_packages.py` 7 OK, `tests/plugin-patch-coverage.mjs` 60 checks and none failed (every patch program still lists the pinned plugin and anchors on its files).

**What the build changed for the kit, found by the retest and fixed here.**

1. `tests/omnigent-pin-consistency.sh` failed against the new archive (11 passed, 1 failed): the plugin's disk rule is now the old copy, plus the larger of that and 600 MiB, plus the copy that an earlier replacement still keeps (`keptBytes`), plus 1 GiB, and the kit's disk plan did not count the kept copy, so it could pass a disk that the plugin would then refuse. `lib/common.sh` (`pa_plugin_kept_mib`: the size of `uv/tools/omnigent.previous` when there is one) now has it in the room row and in the replacement row of the plan. `tests/disk-preflight.sh` 124 passed (118 at `e9f6381`, the commit that vendored the build, before this fix), `tests/omnigent-pin-consistency.sh` 13 passed (11 passed and 1 failed at `e9f6381`).
2. `tests/test_owned_native_acceptance.py` states in code how many installed members the plugin has (45); with `src/smoke.mjs` it has 46 (the 43 files of the archive and the three `.orig` copies that the kit's patches keep). It was changed to 46 before it could fail, and the label `all45-bound` became `all46-bound`.
3. `tests/upgrade-rehearsal.sh`, scenarios A and B, were written for a plugin that deletes the old copy. Run unchanged against `d23a1eb` (a clean clone of the commit before the change), A gives 24 passed and 2 failed: "no omnigent 0.16.0 dist-info outside uv's cache" and "nothing beside the environment under uv/tools" (the kept copy is both). Both scenarios now expect exactly the kept copy beside the environment (file for file as the old environment was, with `replace/previous.json` and the `previousOmnigent` of `pi-omnigent status`) and that a second `install-dependencies` leaves it alone.
4. The sentences marked "(plugin 0.3.45-antigravity.0)" (19 in four documents: 3 in `README.md`, 2 in `docs/RELEASE-PREPARATION.md`, 13 in `docs/OPERATIONS-GOTCHAS.md`, 1 in `docs/MACOS-CUTOVER.md`; and one more in a comment of `install.sh`) were checked against the plugin's source at `d23a1eb`, read in full, and the marks removed (`grep -n '(plugin 0.3.45-antigravity.0)' README.md docs/*.md install.sh` finds nothing). Seven statements in them were wrong or incomplete for that build and were rewritten: (a) the replacement "deletes the old one only when the guard passes": it keeps it as the way back, and also checks that the new copy's interpreter imports 13 modules; (b) the two sentences that said the old copy "stays until the new one has passed its guard" or is "kept until the new one has passed": it stays after that as well, as the way back; (c) the Mac: the plugin does not stop the host "through `/proc/<pid>`" but proves it with `kill(pid, 0)` and `ps` and the start time in the receipt, and a host that the plugin of 0.2.18 started on a Mac has a receipt without one, so `pi-omnigent repair --update` answers `HOST_PROCESS_MISMATCH` and stops nothing: stop that host by hand once (the sentence that `install.sh` prints at the end on a Mac says so now, and `tests/omnigent-upgrade-report.sh` checks it, 44 passed); (d) Route 1 of the way back said "do not start Pi Web yet" because the next start replaces Omnigent again: after `--rollback` the newer release is held until `repair --update`, so Pi Web can stay stopped and the next step starts it; (e) the disk plan's text said that the plugin counts the old copy "as if it needed free space, which it does not": after a replacement it does, because the copy stays (and the plan had no row for a copy that an earlier replacement still keeps: the fix in item 1); (f) the refusals before the host is stopped (something besides the plugin's own host runs from the tool folder, or the command is typed inside a conversation of that host) were missing; (g) the sentence that the plugin's stop of a host on a Mac had been exercised only with test doubles: it was run against the `ps` of a Linux machine and test doubles that print the Mac spellings, and on no Mac (the sentence says so now). The sentences about the back-offs (10 minutes after a failed download, 6 hours after a failed check or a put-back replacement; `repair --update` always tries) were right.
5. `docs/OMNIGENT-PATCHES.md` (5 places) and the headers and docstrings of `rootfs/bin/omnigent-agy-instructions-patch.py` and `rootfs/bin/omnigent-agy-model-switch-patch.py` named one particular server and the add-on that it carries; the public text now says only what the model switch needs from a server (one that forwards the change to the host and offers an Antigravity model list). The installer lock rows of the two programs changed with it.

**The real agy run of 2026-12-18, on record** (from the integration's own notes of that run; the same facts are in `docs/OMNIGENT-PATCHES.md`, "A real run"). An AI agent ran the kit's host side of the Antigravity model switch against a real agy 1.5.25 (the pinned binary) in a real tmux server of its own, in a scratch tree: the kit at commit `bb99148` and the plugin build `c8213d3`; as the host, an Omnigent 0.23.0 environment built from the kit's hash-locked requirements (every file of its `RECORD` present and matching: 1,745 ok, 0 bad) with the kit's five patches applied the way `pi-web-start.sh` applies them; as the server, **a local copy of a 0.23.0 server's code** on `127.0.0.1` (the stock 0.23.0 package, `RECORD` 1,741 ok and 0 bad, with a layer laid over it that offers the model menu and its routes). The page's calls were replayed over HTTP from the page's code (create a session, read its snapshot, `PATCH` a `model_override`, send a message, read the stream). **No real browser, no Mac and no real server were used**, so "the page shows" below means the HTTP answer and the stream items that the page renders. 13 cases, 12 passed:

| case | result |
|---|---|
| 1 start and a short turn | session created (HTTP 201 after 2.07 s), agy ready after about 15 s, the turn answered within 4.2 s |
| 2a, 2b the model menu | cold after a host restart: `[]` at first and four rows 1.75 s later; warm: the four rows of agy's catalog in agy's order, 0.024 to 0.155 s |
| 3, 4 a pick on an idle agy | High to Low: HTTP 200 in 2.389 s of the 20 s that the server allows, the list was recognised and the switch confirmed, the next turn answered with the server's model following; Medium 0.613 s |
| 5 a pick while agy works | the runner refused with 409 `session_busy` (the `PATCH` returned after 0.077 s as 503 `runner_unavailable` with the generic sentence, and the live error `model_change_not_applied` carried the reason); nothing typed, the pane unchanged, the selection put back, the turn finished |
| 6 unsent text in the box | 409 `antigravity_native_input_not_empty` (0.156 s), the text there once, neither lost nor sent |
| 7a, 7b | the model already set: 200 in 0.663 s; a model that is not in the catalog: 400 `invalid_input`, nothing typed |
| 8 two picks 1 ms apart | both 200 (2.737 s and 3.347 s), the server serialised them, the pane shows both in order, the selection agrees with the footer |
| 9a, 10 | after a host restart the cold menu passed; the way back to High 0.613 s |
| **9b a pick on a conversation that was asleep** | **failed 3 times out of 3**: 503 after 7.94, 4.28 and 3.36 s; the runner refused with "Wait until Antigravity is idle ..." (409 `session_busy`) 0.1 to 0.25 s after its terminal started, before agy had drawn its footer; the same pick sent again after the wake: 200 in 0.729 s |

Seven picks went through agy's list and were taken (cases 3, 4, 7a, 8 twice, the retry of 9b and 10). **Not shown by that run:** the layout of agy's list for `/model <id>` verbatim (so the reading of every row under the box has not met a real list), a booting pane, how agy takes `/model` in the first seconds after its footer, a real browser, a Mac, another agy version, any real server. The fixes of round 3 (the wait for a terminal that is starting, the refusal while a message is delivered, the failed labels lookup as an answer of its own, the mirroring of a late switch, the reading of every row) were written after that run and were **run only against fakes and the real package's code, never against a real agy**; the wake case (9b) was not repeated on a real agy. Their new codes: 503 `antigravity_native_not_ready` (the runner waits up to 8.5 s of the 14 s it has, then answers it), 409 `antigravity_native_message_pending`, and 503 `antigravity_native_model_timeout` for a failed labels lookup. Round 3's own numbers: `tests/omnigent-agy-model-switch-patch.sh` 83 passed with the real layers (79 in round 2) and, by the fixer's count, 79 without them (75 in round 2; that column was not run here); the function of section H runs 169 scenarios (135 before) and a sweep of 3,240 combinations of deadline, terminal, footer delay and tmux speed (1,080), the text of 2026-12-17 as a control is caught by 101 of the 169 (70 of 135), the handler 183 answers in 64 scenarios (107 in 36) and four whole-chain runs (three); by hand, on `4177797`, 28 scenarios of the function and 57 checks of the handler fail.

**The kit's matrix** (every suite that the sections above list and that `deployment-ci.yml` runs), on a clean clone of `ab3c87f` made under `umask 022`, in the *real* environment that CI builds and requires: `bash tests/ci-real-environment.sh` (Omnigent 0.23.0 by hash from the lock, psutil, httpx, PyYAML, the pinned uv; Python 3.12.12) and `--pi-sdk` over a scratch copy of the live Pi Web tree (the Pi 1.4.0 CLI), `PA_TEST_REQUIRE_REAL=1`, `PA_TEST_OFFLINE=1`. 34 runs, one at a time, 567 s in all, every exit status 0, `git status` clean after each; load average (1 minute) 4.8 to 9.5 and `/proc/net/tcp` at most 254,550 bytes before a run.

| suite | result |
|---|---|
| `python3 -B -m unittest discover -s tests -p test_local_resume.py` · `tests/test_unshare_omnigent.py` | 38 OK · 19 OK |
| `node --test tests/artifact-manifest.test.mjs` · `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages DIR` | 26 pass · 7 OK · three archives staged, the plugin `601453ec...` |
| `node --test tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` | 56 pass · 99 passed |
| `tests/native-maintenance-consumers.test.py` (in a clone, which has the history) · `node tests/plugin-patch-coverage.mjs --root .` | 9 OK · 60 checks, none failed |
| `tests/antigravity-installer.sh` · `tests/node-sha256.sh` | "tests passed" (no count) · 52 PASS lines, none failed |
| `tests/model-options-hook.sh` · `tests/resume-no-proc.sh` · `tests/installer-rerun.sh` | 66 · 13 · 31 passed |
| `tests/intel-mac.sh` (`PA_TEST_OFFLINE=1`) · the same with the network and the real uv | 27 passed, 2 SKIP lines (uv and PyPI are not looked for offline; section E needs an Intel Mac) · 33 passed, 1 SKIP line (section E) |
| `tests/host-name.sh` | 194 passed (56 + 42 + 90) |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` · `tests/omnigent-pin-consistency.sh` | 16 · 44 · 13 passed |
| `node --test tests/pi-agent-doctor.test.mjs` · `tests/disk-preflight.sh` · `tests/macos-ci-isolation.sh` · `tests/cli-wrappers.sh` | 32 pass · 124 passed · "PASS (portable fixture only)" · 37 passed |
| `tests/omnigent-agy-onboarding-patch.sh` · `python3 -B tests/test_omnigent_model_options_patch.py` · `tests/omnigent-agy-model-switch-patch.sh` | 85 passed · 50 OK, none skipped · 83 passed (139 s) |
| `tests/omnigent-agy-rpc-port-patch.sh` · `tests/omnigent-agy-instructions-patch.sh` | 129 passed · 254 passed |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | 107 passed · 35 passed |
| `tests/agy-wrapper-argv0.sh` · `node --test tests/agy-session-helper.test.mjs` · `tests/pi-wrapper-session-home.sh` | 10 passed · 13 pass (80 s) · 12 passed |

Four suites differ from the table of the integration of round 2, each for a change that was merged or made here: `omnigent-upgrade-report.sh` 38 to 44 and `disk-preflight.sh` 90 to 124 (the series of `wip/0219-fix3-release`, and the kept copy in the plan, item 1 above), `omnigent-pin-consistency.sh` 7 to 13 (the same series, and the same item) and `omnigent-agy-model-switch-patch.sh` 79 to 83 (`wip/0219-fix3-switch`). With the real environment every suite requires its layers; none printed a SKIP line apart from the intel-mac ones above (the words "SKIP" in the logs of `model-options-hook.sh`, `omnigent-apply-patches.sh` and `pi-agent-doctor.test.mjs` are in the names of tests). **Only the real environment was run this round**: the *without* and *reference* columns of the counts by environment (the two that round 2 gave) were not, so the fixer's figure of 79 for the model-switch suite without section I is the fixer's.

**The plugin's own suites at `d23a1eb`**, from a clean clone of that commit made under `umask 022` (the plugin's repository was only read), with what the plugin's CI builds: `uv venv` and `uv pip install omnigent==0.23.0` with the pinned uv, `src/native-maintenance/apply_maintenance_patch.py --strict` and `src/maintenance_preservation.py` on it (the guard verified), `PI_OMNIGENT_REQUIRE_SDK=1`, `PI_OMNIGENT_BIN`, `PI_OMNIGENT_PYTHON` and `PI_OMNIGENT_TEST_PYTHON` naming it, `PI_TEST_UV` the pinned uv, `npm ci --ignore-scripts` (122 packages), the scratch Pi Web copy (Pi 1.4.0) as `PI_OMNIGENT_TEST_WEB` for the suites that use it, and, since round 2, the SDK's `bin` folder **not** on `PATH`. One suite at a time under `env -i`, load average 7.0 to 9.4, 383 s in all:

| suite | result |
|---|---|
| `node bin/check.mjs` | passed (syntax of the JavaScript, TypeScript and Python files) |
| `test_native_guard_behaviour.py` · `test_omnigent_contract.py` (against the real 0.23.0) | 6 OK · 6 OK |
| `node bin/test-python.mjs` | 196 tests OK |
| `node --test --test-concurrency=2` over the 23 files of `tests/*.test.mjs` except the UI installer's | 505 tests, 505 pass, 0 fail, 0 skipped (226 s); among them the replacement against the real uv (`replace-uv.test.mjs`, 15), the CLI of `--rollback` (`rollback-cli.test.mjs`, 3), the import check of a new copy (`smoke.test.mjs`, 6) and the SDK 1.4 consumer (1), which each also passed run alone |
| `tests/ui-installer.test.mjs` | 63 tests, 53 pass, **10 fail** |
| `tests/server-contract/run.py --expect-sdk-version 0.23.0 --expect-server-version 0.23.0` (a real local Omnigent 0.23.0 server and the adapter, no model) | 11 steps ok, 87 s |

All together the node suites are 568 tests: 558 pass, 10 fail, none skipped (round 2: 499, 489 and 10). The 10 are the retention-cleanup cases of the UI installer (their names are about which builds are retained or removed; two print "positive retention tests require an observable PID namespace": this user cannot read `/proc/1/cwd`, `readlink` answers "Permission denied", so the plugin declines to clean up). They are not caused by this build: `tests/ui-installer.test.mjs` run the same way on a clean clone of `c8213d3` gives 63 tests, 53 pass, 10 fail, and the two lists of ten names are equal (compared with `diff`).

**The replacement, rehearsed again with the real uv 0.12.10 and the real PyPI**, as in the sections above: the old world is what a 0.2.18 host has (the files of `v0.2.18`, commit `1c49d2a32c74827979b516e4402ec728f2c28217`, plugin `0.3.44-antigravity.0` from it, Omnigent 0.16.0 installed by that plugin's own `pi-omnigent install-dependencies`, 966 MiB, 7,993 entries in the environment's manifest of path, mode and sha256); the new world is this tree at `b6889bc` (its `rootfs/bin`, the lock and the pinned plugin `601453ec...`); the upgrade is `pi-omnigent install-dependencies --update`. Everything under `env -i` with a scratch `HOME` and `TMPDIR` and no `PI_AGENT_*`. `tests/upgrade-rehearsal.sh` is the repository's script (A and B). G1 to G4, K, L, M and N are scripts made from its helper section for this run and, like the earlier ones, **scratch only and not in the repository**; K needs a parent that kills the command and does not collect it (the small Python helper of round 2: it starts the command in a session of its own, sends SIGKILL to the process group at a chosen moment, and does not `wait()` for 90 seconds, so that the killed process stays a zombie, state Z, as long as a busy parent would leave it); N needs a server, which is the `omnigent` of the kit's real environment (not of the old world), on the loopback interface with accounts auth.

| run | result |
|---|---|
| `tests/upgrade-rehearsal.sh`, A and B in one invocation | A **34 passed**, 0 failed (old world 21 s, replacement 20 s, all 94 pins at the locked versions, the guard run on its own verified, the old environment **kept** beside the new one file for file, `replace/previous.json` from 0.16.0 to 0.23.0, `previousOmnigent` in `pi-omnigent status`, a second `install-dependencies` leaves the copy alone); B **21 passed**, 0 failed (the wheel of omnigent 0.23.0 refused with a 404 after the 20 s stall; the old environment file for file during and after; the command failed with status 1 after 26 s and said "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (... 404 Not Found ...)"; the retry against the healthy index ended with 0.23.0 and the kept copy) |
| the same script **unmodified** (the clean clone of `ab3c87f`, before the fix of item 3), A only | 24 passed, **2 failed**: "no omnigent 0.16.0 dist-info outside uv's cache" (it found `uv/tools/omnigent.previous/.../omnigent-0.16.0.dist-info`) and "nothing beside the environment under uv/tools" (it found `omnigent.previous`). The script was written for a plugin that deletes the old copy |
| **G1**, the network cut (HTTPS, HTTP and ALL proxy at a closed port, uv cache removed) | 22 passed. Exit 1 after 6 s: "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (Request failed after 3 retries in 3.4s: Connection refused (os error 111))", the stored attempt `pending` with reason `download-failed`; the old environment file for file (7,993 entries), nothing beside it; the retry with the network: exit 0, 0.23.0, 94 pins, guard verified, the old copy kept file for file |
| **G2**, SIGKILL to the whole process group while the packages are downloading (6 s after the start) | 20 passed. Status 137, no process of the group left, the old environment file for file, no journal and no attempt record; the next plain `install-dependencies`: steps `update started` and `update completed`, `upgrade` applied 0.16.0 to 0.23.0, the old copy kept file for file; then `install-dependencies --update` on the install that is already at 0.23.0: see the finding below |
| **G3**, SIGKILL 7 s after the start, when the old copy is aside and uv has written the receipt of the new one | 15 passed. Journal phase `installing`, 0.23.0 in the tool directory; the next plain run: step `recovery` `committed`, 0.23.0, guard verified, the old copy kept file for file, nothing else beside the environment; a further run: exit 0, `changed` false |
| **G4**, the index stopped when the old copy is set aside (38 s after the start, 283 requests logged by then) | 14 passed. Exit 0 after 58 s, `upgrade` applied from 0.16.0 to 0.23.0, guard verified, the old copy kept: the offline install after the download needs nothing from the network |
| **K**, SIGKILL 1.0 s after the old copy was set aside (5 s after the start, journal `installing`); the killed command stays a zombie for 90 s | 34 passed. The killed lock owner was in state `Z` when the first plain run started and when it ended; that run: exit 0 after 26 s, **no `OPERATION_BUSY`**, steps `recovery` `restored`, `update started`, `update completed`: the interrupted replacement was put back **and tried again in the same run** (the build of round 2 stopped there and held the next try back for 6 hours); result 0.23.0, 94 pins, guard verified, the kept copy the old environment file for file (7,993 entries); after the zombie was gone a plain run had no step; then `--update` as in G2 |
| **L**, the kept copy | 31 passed. After a replacement (18 s): the kept copy is the old environment file for file; `replace/previous.json` has `schema`, `keptAt`, `from` 0.16.0, `to` 0.23.0 and `links`; `pi-omnigent status` has `previousOmnigent` with `since` and `until` exactly 604,800 s (7 days) apart and the command `pi-omnigent repair --rollback`; the doctor's `omnigent` check stays `ok` and reports `previous.version` 0.16.0; a plain `install-dependencies` leaves it; with `keptAt` edited to 8 days ago the next plain run let it go (no `previousOmnigent` in `status`). Measured with `du -sm`: the kept copy 451 MiB, the new environment 463 MiB (the documents' 565 MiB for the old environment and the plugin's 600 MiB estimate for a new one are on the safe side of these) |
| **M**, `pi-omnigent repair --rollback` | 55 passed. With a stray process started from the new copy: status 1, `ok` false, notice `OMNIGENT_UPGRADE_PENDING`, the answer names what runs, the new copy untouched and nothing recorded. After that process was stopped: exit 0 in about 4 s, `ok` true, `rolledBack` 0.23.0 to 0.16.0, `version` 0.16.0, the old environment file for file, the launcher and the imports 0.16.0, the guard verified, nothing kept (no copy, no record), no aside copy, no journal; `attempt.json` has the upgrade `pending` with reason `rollback-requested` (from 0.16.0 to 0.23.0) and `status` shows it held for that reason; a second `--rollback`: `ROLLBACK_UNAVAILABLE`; a plain `install-dependencies`: step `omnigent update blocked`, still 0.16.0; `--update`: 0.23.0 again, with the old copy kept again |
| **N**, the host that connects from the new copy | 27 passed. N2: a connect to a port where nothing listens fails with `SERVER_UNREACHABLE`; the kept copy is intact; the error left in `state.json` and in `pi-omnigent status` says that `pi-omnigent repair --rollback` puts the old copy back. N1: a real Omnigent 0.23.0 server on the loopback interface (up after 12 s, "omnigent 0.23.0 (built 2026-11-19T02:42:34Z)"): the plugin's connect took 19 s, `ok` true, the host connected (phase `needs-verification`), the host's Python is the new copy's, **the kept copy and its record are gone**, `status` shows the host managed by the plugin and no `previousOmnigent`, `--rollback` answers `ROLLBACK_UNAVAILABLE`; the host stopped on SIGTERM and so did the server |

First runs of the scratch scenarios that failed are not counted, and their causes were the scripts and not the plugin, apart from the two findings: M read the attempt record at the top level instead of under `upgrade` (4 failed); N ran its driver without the install's environment file and got `DEPENDENCIES_MISSING` (11 failed, the plugin's state folder is derived from `PI_CODING_AGENT_DIR` or `PI_AGENT_DATA_DIR`); G2's first run found that the copy kept after an explicit `--update` on 0.23.0 is the 0.23.0 copy (finding 1 below, now an OBSERVED line); K was written for the build of round 2 and expected the old environment after the first plain run (9 failed; `d23a1eb` restores and retries at once, finding 2); a check "no process of the killed group is left" flaked once (four pids found 1 s after the kill, probably dying) and now waits up to 10 s and ignores zombies. The K control with the archive of `0aac105` (round 2) was **not** repeated.

**Three things the rehearsal found about the plugin of `d23a1eb`** (its behaviour, not changed here; the documents say them):

1. **An explicit `--update` on an install that is already at 0.23.0 reinstalls 0.23.0, keeps that copy (8,351 entries) as the new "previous" one, and lets the kept 0.16.0 copy go**: the answer has `changed` true and no `upgrade`, the steps are `update started` and `update completed`, and the way back to 0.16.0 is gone (G2 and K, `OBSERVED`). In `src/installer.mjs` an `update`, a drift or damage triggers the replacement and `swap.keep()` replaces an earlier kept copy. So `pi-omnigent repair --rollback` has to be run **before** any further `--update`; `README.md` and `docs/OPERATIONS-GOTCHAS.md` say so.
2. The first plain run after a killed replacement now tries again at once (K above): a killed `--update` ends on the new Omnigent, not on the old one with a back-off, and a zombie lock owner does not block it.
3. A plain `install-dependencies` with nothing to do prints no steps (`<no steps>` in the scenarios' text), and `step_status`, the helper of the scratch scenarios, looks at the first matching step only.

**The owned-acceptance pin chain.** Refreshed with the tools of the integrator and never by hand (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode; no `--add`, no installer input was added; a small wrapper reads the old lock identity before the plugin hash of the lock is changed and takes the new hash from the archive that `lib/pins.sh` names, after checking that the pin equals the archive). **One deviation from the tools:** `members.py` stops when the name list of the plugin's installed members changes, and this build has one new file, so a scratch copy of the same program was given exactly that one expected addition (`src/smoke.mjs`) and no other change; it stops again on any other difference. First, for the vendoring and the documents (`ab3c87f`): `pluginSha256` `b93c654b...` to `601453ec...`; 46 installed plugin members (the 43 files of the archive and the three `.orig` copies that the kit's patches keep), 1 added and 16 changed (the 13 changed files of the archive and `src/installer.mjs.orig`, `src/issues.mjs.orig` and `src/omnigent.py.orig`); `regen.py installer --write`: 51 installer rows, 7 changed (`candidate-packages/manifest.json`, the plugin archive, `install.sh`, `lib/common.sh`, `lib/pins.sh`, `rootfs/bin/omnigent-agy-instructions-patch.py`, `rootfs/bin/omnigent-agy-model-switch-patch.py`); the lock's identity went from `sha256=35f6c9a7e857f5b83a53a3010c3a2e98a514440dfe048928cd914489447e4c96` (20,550 bytes) to `sha256=12fb100ac96c0167f5e468a980c20217b421bde3321735fb59cb264f90506f69`, 20,703 bytes, 51 rows, in `INSTALLER` and `SOURCE_LOCK_SHA`; `regen.py chain --write`: 36 component rows, 7 changed (the workflow, `docs/OWNED-NATIVE-ACCEPTANCE.md`, `docs/TESTING.md`, the controller, `tests/artifact-manifest.test.mjs`, `tests/owned_native_acceptance.py`, `tests/test_owned_ci_authority.py`); the freeze, its archive (36 members), the handoff and the CI lock rebuilt; check mode found the rebuilt documents and the lock equal to the written ones. Second, after `tests/test_owned_native_acceptance.py` (45 to 46 members): the lock is the same and one row changes (that file). Third, after the last change of `docs/TESTING.md` (this section): only the row of that file changes, and check mode finds the five documents equal again. The second refresh was needed because the first one was made before the stale member count in `tests/test_owned_native_acceptance.py` had been found, and that file is a row of the freeze.

**The six owned suites**, `/usr/bin/python3` 3.12.3 with `-B`, one at a time, `umask 022`, `env -i` with the copied Node 22.23.4 first on `PATH` (the suites' fixture wants a Node 22; a first run of all six without one stopped at once with `FIXTURE_NODE_NOT_FOUND` in three of them, which says nothing about the code and is not counted), in a clean clone made under `umask 022` (this machine's own `umask 002` makes them fail with `SOURCE_INPUT_DRIFT`); load average (1 minute) 5.3 to 7.9 and `/proc/net/tcp` 161,250 to 183,750 bytes before a run (the native-acceptance suite fails with `CUSTODY_READ_BOUND` above about 1,000,000):

| suite | result |
|---|---|
| `tests/test_owned_native_acceptance.py` | 46 tests OK (16 s) |
| `tests/test_owned_ci_authority.py` | 78 tests (76 in round 2, plus two of the release gate's time and size bound), 77 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (44 s) |
| `-m unittest discover -s tests -p test_owned_process_custody.py` | 45 tests OK (24 s) |
| `-m unittest discover -s tests -p 'test_owned_custody_*.py'` | 66 tests OK (24 s) |
| `-m unittest discover -s tests -p test_owned_proc_lifecycle.py` | 21 tests OK (3 s) |
| `tests/test_owned_suite_reaper.py` | 23 tests OK (50 s) |

Each ran once with the result above and none needed a repeat. The one failing test is the review-page check of the sections above, and it fails for the reason given there: the review page is about another release.

**The controller's `release COMMIT`** in a clean clone of the commit made under `umask 022`: the identity checks pass (the label, every bound byte, the pin chain, the checkout is that commit and clean) and then it holds, exit status 1, with exactly

```
HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19, the release that VERSION names: its title "Source authority of 0.2.18: who reviewed it, and what that does not cover" does not name 0.2.19; its "Accepted by the repository owner on 2026-12-15" sentence does not name 0.2.19. It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for 0.2.19, freeze again, and only then build the tag.
```

the same text, byte for byte, as in round 2: the review record is written at release time, not by an integration. The controller stops at that hold: the checks that come after it were not reached, and nothing is shown about them (round 2 took the version check out in a scratch process to look at the next one; that was not repeated).

**The heads these runs were made at.** The matrix ran on `ab3c87f` (the first two refreshes of the pin chain); the replacement rehearsal (A, B, G1 to G4, K, L, M, N) on `b6889bc`, which differs from `ab3c87f` in `tests/upgrade-rehearsal.sh` only; the plugin's suites on the plugin's `d23a1eb`; the six owned suites and the release check on `5f78329`, which differs from `b6889bc` in `README.md`, `docs/OPERATIONS-GOTCHAS.md` and `docs/RELEASE-PREPARATION.md`, three documents that no hash binds. What follows `5f78329` is this section and the refresh of the chain after it, which change `docs/TESTING.md` and the four files that the refresh rebuilds (the freeze, its archive, the handoff and the CI lock) and no other file; the matrix, the six owned suites and the release check were run again on the head that ends the series, and gave the same counts and, for the release check, the same text byte for byte. The load average of that last run, and its exact head, are in the integration's report and not in this file, which a hash binds: every word added here after the run would change the head that it ran on.

**Not run.**
- **No Mac, no Windows or WSL2, no bash 3.2** (the bash 3.2 of an earlier round is a Linux build, and none ran this round): `tests/macos-installer.mjs`, the macOS workflow and `UV_LINK_MODE=clone`; the plugin's Mac path (the host proven with `kill(pid, 0)`, `ps` and the start time in the receipt, `HOST_PROCESS_MISMATCH` for a receipt without one) was run only by the plugin's own tests against the `ps` of a Linux machine and test doubles that print the Mac spellings.
- **A real agy for the fixes of round 3** (the wait for a terminal that is starting, `antigravity_native_not_ready`, `antigravity_native_message_pending`, `antigravity_native_model_timeout`, the reading of every row of the list): they ran against fakes and the real 0.23.0 package's code only, and the wake case that failed (9b) was not repeated on a real agy; no real browser, no real Omnigent server, no Pi Web.
- **The resume of a host from its receipts** (the second way, besides the connect, in which the plugin releases the kept copy; read in the source and its tests only), **a host that the plugin of 0.2.18 started and that the new plugin then replaced**, **a copy kept by hand**, and **the 0.2.18 installer run over 0.2.19** (route 2 of the way back); whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote.
- **The K control with the archive of `0aac105`** (done in round 2, not repeated); K at moments other than 1.0 s after the set-aside, and with a parent other than a plain process that does not collect.
- **The *without* and *reference* columns** of the counts by environment (only the real one ran).
- The 10 retention cases of the plugin's UI installer (they fail here for want of a readable `/proc/1/cwd`, as they did on the build before; the plugin's Docker job was not run), the plugin's `native-ui` and `combined-ui` jobs (Pi Web at its pinned commit with `npm ci`, `tsc` and `next build`) and its `npm audit`, the second server of its contract job (0.26.0); the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need `npm ci` and the network) and the workflows themselves (no GitHub run exists); the genuine Ubuntu acceptance (it runs on the pull request, not for a tag).

**Open.**
1. `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` is the review page of 0.2.18 and has to be rewritten for 0.2.19 at release time (title, the owner's acceptance sentence, the counts of bound files it names); line 230 says "(45 members)" for the installed plugin inventory, which has 46 members now. Until then `test_the_review_page_is_about_the_release_that_version_names` and the release hold above stay.
2. An explicit `--update` on an install that is already at 0.23.0 gives the way back to 0.16.0 up (finding 1 above). That is the plugin's behaviour, not a choice of the kit; the documents tell a person to run `--rollback` first. Whether the plugin should skip a reinstall of the same release, or keep the older copy, is for its author.
3. G1 to G4, K, L, M and N and their helpers are not in the repository: the next integration has to write them again, or the repository's rehearsal gets them (it has A and B, which now cover the kept copy but not `--rollback`, the connect or the kill cases).
4. The fixes of round 3 for the model switch are shown with fakes only; the wake case of the real run needs a repeat on a real agy and a real server before anybody says it is fixed.
5. The kept-copy and new-copy sizes in the documents (565 and 600 MiB) are estimates that are higher than what the rehearsal measured (451 and 463 MiB with `du -sm`); the plan errs on the safe side.
6. `0.3.45-antigravity.0` has now been vendored for three different builds (`0aac105`, `c8213d3`, `d23a1eb`); only the hash tells them apart, and `tests/artifact-manifest.test.mjs` still names the plugin's source commit as two constants (lines 89 and 130) that the next build has to change by hand.
7. The 10 UI-installer failures above, and the owned suites' short time budgets (on a loaded machine one or two of their tests can fail for want of time, and a repeat decides; these runs did not need one).
8. Every line of this section, like the code it tests, was written and run by AI agents; no person has reviewed any of it.

## Review round 4 of 0.2.19: a blank in the install location per stage, the public wording, the plugin's source commit as a pin, the review page's checklist, the extra rehearsal scenarios in the repository — 2026-12-18 (Linux x86_64, bash 5.2.21 and a Linux-built GNU bash 3.2.0, Python 3.12.3, Node 22.23.4, uv 0.12.10, systemd 255; load average 10 to 22 and 409 GB free on the disk)

Written and run by an AI agent (a fixer of the workflow); no person has read the code, the documents or these results. Everything ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one suite at a time (the rehearsals one world at a time); `PA_TEST_NODE` was a copy of the Node 22.23.4 binary, and the suites that need uv were given a copy of the pinned uv 0.12.10 (the rehearsal builds its own, with `ensure_uv` of `install.sh`). The live Pi Agent installation, its host, Pi Web and every server were neither started, stopped, written to nor tested against, and no process of a suite or a rehearsal was left behind.

| change | what it is | where it is checked |
|---|---|---|
| `lib/common.sh`, `install.sh`: an install location with a blank | the refusal of round 3 (every run, first of all) is now per stage. `pa_check_install_root OPTIONAL STAGE...` looks at the list that the run is about to execute, after the list is made and before the disk check and the Antigravity marker. A blank is a space or a tab in `PI_AGENT_HOME`, or in the `PI_AGENT_DATA_DIR` that the caller set. A list **without** `omnigent` warns once and goes on; a list **with** it is refused, with the stage, the path, "Nothing was changed", the cause, the same command without that stage (the stage that the run added by itself, the automatic Antigravity of a new installation, is left out of it and named in a sentence of its own) and the way to have Omnigent as well. A line break in either path is refused for every list | `tests/disk-preflight.sh` section K (141 checks in all; 124 before the round) |
| `lib/common.sh`, `install.sh`: the unit files | the service stage wrote `Environment=PI_AGENT_HOME=<root>` and `ExecStart=<root>/bin/...` unquoted, which systemd splits at a blank (measured with `systemd-analyze --user verify`, systemd 255: "Invalid environment assignment, ignoring" and "Command ... is not executable"). `pa_unit_exec` and `pa_unit_env` write a path with a blank in double quotes, with `\`, `"` and `%` (and, in `ExecStart=`, `$`) escaped as `systemd.syntax(7)` reads them; a root without a blank gives the bytes that it always did | `tests/omnigent-fresh-install.sh` section D (27 checks in all; 16 before): the real `fetch`, `wire` and `service` stages over a root with a blank, the unit files read back and run through `systemd-analyze` with a negative control (the unquoted forms must be complained about, or the check says SKIP), the plain root as a control |
| `install.sh`: the report for a Mac | the pointer is `docs/OPERATIONS-GOTCHAS.md` section 28, "The one restart", Mac | `tests/omnigent-upgrade-report.sh` (44, the pin of the new text) |
| `lib/pins.sh`, `tests/artifact-manifest.test.mjs` | `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT` is a pin next to the version and the sha256; the manifest test reads all three and no longer holds the commit or the version as literals | `node --test tests/artifact-manifest.test.mjs`: 26 pass; with a wrong pin, made in a copy: 24 pass and the two tests that bind the source commit fail |
| the documents | no signing folder, certificate serial, host ids, server address, machine names, process ids or session sizes of a real machine in `docs/OPERATIONS-GOTCHAS.md`, `docs/MACOS.md`, `docs/RELEASE-0.2.3.md`, `docs/RELEASE-PREPARATION.md`, `docs/plans/2026-11-26-native-rc4-preparation.md` and `docs/TESTING.md` (a placeholder or a role); the work-in-progress branch of the plugin is named nowhere (`README.md`, the plugin's row of `candidate-packages/manifest.json`, `docs/RELEASE-PREPARATION.md` name the source commit only); `docs/RELEASE-PREPARATION.md` has the release step "the plugin's commit is on its `main`" (a merge commit, never squash or rebase, and `git merge-base --is-ancestor <commit> origin/main` in the plugin's repository before the kit is tagged) and the checklist for the review page; `docs/OPERATIONS-GOTCHAS.md` section 27 says what was measured at a root with a blank | read; `git grep` over the whole tree for the names of the maintainer's machines, accounts, hosts and addresses |
| `tests/host_name_guard_test.py`, `tests/host-name.test.mjs` | the fixtures use an example host name and example host ids of the same shapes, lengths and prefix relations | `tests/host-name.sh`: 194 passed, 0 failed (as before; the file counts are the same) |
| `tests/upgrade-rehearsal.sh`, `tests/upgrade_rehearsal_zombie_parent.py` | the scenarios G1 to G4 and K of the integration are in the repository, selected with `UPGRADE_SCENARIOS` (default `A B`; CI still runs A and B only, one invocation each); L, M and N are described in the header of the script and are not scripts. An unknown scenario is refused before anything is built; the clean-up removes the world of every scenario and gives the parent of K a second to stop its command's group | the runs below |

**The rehearsal scenarios.** They are written for the plugin that `lib/pins.sh` pins (source commit `d23a1eb`), which keeps the old copy of Omnigent beside the new one, so a replacement that ended is checked with that copy kept, file for file, in addition to the checks of the scratch scripts of round 3 (those scripts expected nothing beside the environment). One explicit `--update` of a host that is on 0.23.0 already is not judged, because what the plugin then does with the kept copy is its own choice (finding 1 of the integration of round 3); the script prints an `OBSERVED` line for it. The counts are the script's own and differ from those of the scratch scripts of round 3, which are gone. Since this record, `lib/pins.sh` pins the build of source commit `bf82010`: with it the `OBSERVED` line says that the kept copy is still the old environment, and scenario R3 judges the case ("Integration of review round 4 of 0.2.19", below).

| run (the real uv 0.12.10 and the real PyPI, the pinned plugin, each scenario its own old world of 966 MiB, 7,993 entries) | result |
|---|---|
| **G1**, every proxy at a closed port, the uv cache removed | **22 passed**, 0 failed. Exit 1 after 7 s: "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (Request failed after 3 retries in 4.3s: Connection refused (os error 111))", the stored attempt `pending` with reason `download-failed`; the old environment file for file, nothing beside it; the retry with the network: exit 0, 0.23.0, 94 pins, guard verified, the old copy kept file for file |
| **G2**, SIGKILL to the process group while the wheel of omnigent 0.23.0 is held back (9 s after the start) | **23 passed**, 0 failed. Status 137, no process of the group left, no journal and no attempt, the old environment file for file; the next plain run: steps `update started` and `update completed`, 0.23.0 with the old copy kept file for file; then an explicit `--update` on the host that is on 0.23.0: exit 0, `ok`, the guard verified, and `OBSERVED`: the kept copy is now the 0.23.0 copy (8,351 entries; `replace/previous.json` from 0.23.0 to 0.23.0), as finding 1 of the integration says |
| **G3**, SIGKILL when the old copy is aside and uv has written the receipt of the new one (21 s after the start) | **15 passed**, 0 failed. Journal phase `installing`, 0.23.0 in the tool directory, the old copy aside; the next plain run: step `recovery` `committed`, 0.23.0, 94 pins, the guard verified, the old copy kept, nothing else beside the environment; a further run: exit 0, `changed` false |
| **G4**, the index stopped when the old copy was set aside (23 s after the start, 283 requests logged by then) | **14 passed**, 0 failed. Exit 0 after 50 s, `upgrade` applied from 0.16.0 to 0.23.0, the guard verified, the old copy kept: the offline install needs nothing from the network |
| **K**, SIGKILL 1.0 s after the old copy was set aside (the helper's own clock: 1.171 s; journal `installing`), the killed command a zombie for 90 s | **31 passed**, 0 failed. The lock owner was in state `Z` when the first plain run started and when it ended; that run: exit 0 after 22 s, no `OPERATION_BUSY`, steps `recovery` `restored`, `update started`, `update completed`: the interrupted replacement was put back and tried again in the same run; 0.23.0, 94 pins, guard verified, the old copy kept file for file; when the zombie was gone a plain run had no step; then `--update` as in G2 |
| **K against the older build** of source commit `0aac105` (extracted from the history of this repository, sha256 `d372920e...`; `UPGRADE_NEW_PLUGIN_TGZ`), `UPGRADE_K_EXPECT=free` | 16 passed, **7 failed**, as it must: "the first plain run answered OPERATION_BUSY although its owner was only a zombie" (exit 1 after 1 s), no `recovery` step, a broken environment after that run; the run after the zombie's end then said `recovery` `committed` and the check of the lock's pins found one package missing (`sqlalchemy`) while the guard on its own verified the environment; and two checks of the kept copy, which that build does not keep |
| the same archive, `UPGRADE_K_EXPECT=busy` (the control) | 24 passed, 2 failed: the first plain run answers `OPERATION_BUSY` while the old copy is still aside; the run after the zombie's end: `recovery` `restored`, the old environment file for file, `omnigent update blocked`; an explicit `--update` ends on 0.23.0. The two failures are the kept copy after that, which the older build does not keep |
| `tests/upgrade-rehearsal.sh`, A and B in one invocation (the default), after the changes to the script | **A 34 passed**, 0 failed and **B 21 passed**, 0 failed, exit status 0, as in the integration of round 3 (the scripts' own code for A and B did not change; the validation of the scenario names, the clean-up and the dispatch did) |

L, M and N were not run in this round: their scripts are gone and the script of the repository only describes them (the kept copy is shown by A, B and by every scenario above; `pi-omnigent repair --rollback` and the host's connect are in the results of the integration of round 3).

**Measured for the install location with a blank** (the pinned uv 0.12.10 and the plugin of this release, scratch roots, the check switched off for the measurement; none of this runs in a suite): uv splits the value of `--constraints`, `-c` and `UV_CONSTRAINT` at blanks, and says `error: File not found: <the part before the first blank>`, or `error: failed to read from file ...: Is a directory (os error 21)` when that part is a folder; the plugin runs `uv tool install --constraints <root>/omnigent/requirements.lock` by itself when Pi Web starts, and shows only "Omnigent dependency installation failed". With the constraints off, uv writes the Omnigent command as a `#!/bin/sh` launcher because a `#!` line cannot hold a path with a blank, and the plugin's guard refuses it (`MAINTENANCE_PRESERVATION_REQUIRED`, `unsupported-python-console-script`). The stages `preflight`, `node`, `fetch`, `wire`, `service` and `omnigent` each ended with status 0 at such a root with the check off. The plugin's own `pi-omnigent install-dependencies` was then run by hand four times over such roots (the real uv and PyPI, scratch only): with the lock handed over as constraints (two runs) it failed with "Omnigent dependency installation failed", nothing installed; with the constraints off it installed and the guard refused (`MAINTENANCE_PRESERVATION_REQUIRED`, reason `unsupported-python-console-script`); with the constraints off and a data directory without a blank, `ok` was true and the guard applied, but the service units do not carry `PI_AGENT_DATA_DIR`, so that is not a supported way.

Counts (all in the work tree or in a clean copy of it, under `umask 022`):

| suite | result |
|---|---|
| `tests/disk-preflight.sh` | 141 passed, 0 failed (124 before); the same under a Linux-built GNU bash 3.2.0 (the `/bin/bash`-only block of section K was run by hand with that bash: the refusal of `omnigent` over a root with a blank that names the rest, `pa_unit_exec` and `pa_unit_env`; and `install.sh` under it: the default list refused with its list and the sentence about Antigravity, nothing created, and `install.sh no-such-stage` over such a root warns and then says "unknown stage") |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` · `tests/omnigent-pin-consistency.sh` | 27 passed (16 before) · 44 passed · 13 passed |
| `tests/installer-rerun.sh` · `tests/fetch-verify.sh` · `tests/resume-no-proc.sh` · `tests/antigravity-installer.sh` · `tests/node-sha256.sh` | 31 passed · 15 passed · 13 passed · "antigravity installer tests passed" (no count) · 52 PASS lines and no FAIL |
| `node --test tests/artifact-manifest.test.mjs` · `node --test tests/pi-agent-doctor.test.mjs` | 26 pass · 32 pass (1 SKIP: macOS itself) |
| `tests/host-name.sh` (with the plugin's real Python) | 194 passed, 0 failed, 0 skipped |
| `tests/model-options-hook.sh` · `tests/omnigent-apply-patches.sh` · `tests/plugin-patch-coverage.mjs` · `tests/intel-mac.sh` · `tests/pi-web-start-rotation.sh` | 66 passed · 107 passed · 60 passed · 27 passed (2 SKIP lines: it needs an Intel Mac, and PyPI was not looked for) · 99 passed |
| `tests/test_local_resume.py` · `tests/test_unshare_omnigent.py` · `tests/native-maintenance-consumers.test.py` | 38 tests OK · 19 tests OK · 9 tests OK |
| `bash -n` of every shell file touched, `git diff --check`, the Python files parsed, the Node files checked with `node --check` | clean |

Mutations, each made in a copy: the unit files written unquoted again: `omnigent-fresh-install.sh` 25 passed and 2 failed ("the unit files quote the root" and the `systemd-analyze` check); the blanket refusal again (the warning branch never taken): `disk-preflight.sh` 134 passed and 7 failed, `omnigent-fresh-install.sh` 20 passed and 6 failed; the call of `pa_check_install_root` moved after `pa_check_disk`: `disk-preflight.sh` 139 passed and 2 failed (the two checks of the order); a wrong `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT`: the two manifest tests named above.

**The owned-acceptance pin chain was not refreshed by these commits**, as in round 3. They change bound files: `install.sh`, `lib/common.sh`, `lib/pins.sh` and `candidate-packages/manifest.json` (rows of the installer lock), `docs/TESTING.md` and `tests/artifact-manifest.test.mjs` (rows of the freeze). To see that nothing but that is wrong, a scratch copy of the tree (a new Git repository made with `git archive`, never the work tree) was refreshed with the tools of the integration (`members.py`, `regen.py installer --write`, the constants of the controller and of the driver, `regen.py chain --write`, then check mode): 46 plugin members unchanged, 51 installer rows of which four changed (`candidate-packages/manifest.json`, `install.sh`, `lib/common.sh`, `lib/pins.sh`), none added; check mode: the committed lock equals the rebuilt one, freeze, archive, handoff and CI lock all equal. In that copy, `/usr/bin/python3 -B`, one suite at a time, `/proc/net/tcp` 183,600 to 190,950 bytes before each:

| suite | result |
|---|---|
| `tests/test_owned_ci_authority.py` | 78 tests, 77 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (44 s), for the reason given in the sections above: the review page is the page of 0.2.18 |
| `tests/test_owned_native_acceptance.py` · `test_owned_process_custody.py` · `test_owned_custody_*.py` · `test_owned_proc_lifecycle.py` · `tests/test_owned_suite_reaper.py` | 46 OK (17 s) · 45 OK (26 s) · 66 OK (25 s) · 21 OK (4 s) · 23 OK (51 s) |

**Not run.**
- **No Mac, no Windows or WSL2, no bash 3.2 on a Mac** (the bash 3.2 here is a Linux build): the Mac installer and its workflow, the Mac package's launcher over a root with a blank (it runs the default list, so a blank in the home folder is refused there as well, and nothing in the package lets a person give another root but `PI_AGENT_HOME`), `UV_LINK_MODE=clone`.
- **The stages `piweb`, `clis`, `shared`, `paseo` and `antigravity` over a root with a blank**: they download, build or start programs, and only the stages named in the table above ran there. The text of `docs/OPERATIONS-GOTCHAS.md` section 27 says so.
- **A root with a blank in `PI_AGENT_DATA_DIR` only**, past the guard: refused or warned about like the root, but not run beyond it (the service units do not carry the variable).
- **L, M and N as scripts** (see above), **`UPGRADE_OLD_RESOLUTION=fresh`**, the rehearsal's workflow job on GitHub (no run exists), K at moments other than 1.0 s after the set-aside, SIGTERM instead of SIGKILL.
- The **genuine Ubuntu acceptance** and the **release check** `release COMMIT` (it holds at the review page, as in round 3).

**Open.**
1. The pin chain has to be refreshed once after the last change to a bound file, and `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` rewritten for 0.2.19 at release time (the checklist is in `docs/RELEASE-PREPARATION.md`; line 230 of the page still says "(45 members)" and the plugin's installed inventory has 46).
2. Before the tag, the plugin's commit has to be on the plugin's `main` (the release step in `docs/RELEASE-PREPARATION.md`); it was not checked here, because that repository is not this one.
3. Test fixtures and one pinned comment still carry names of the maintainer's own services: model ids of a LiteLLM gateway in `tests/litellm.sh` (lines 7, 86 to 87, 92, 110, 114, 116, 145, 152, 164 to 274), `tests/test_omnigent_model_options_patch.py` (706 and 1034) and `rootfs/bin/pi-agent-litellm` (11, 126, 208, 209), the same ids in this file as records (lines 66 to 68, 78, 86, 467, 468, 483, 485), and the first comment line of `vendor/omnigent-requirements.lock`. They are inputs of a real-environment test or bound by a hash, so they were not changed.
4. A path of more than 74 characters and a symbolic link in the install root are still not looked at by the installer.
5. Everything in this section, like the code it tests, was written and run by AI agents; no person has reviewed any of it.

**What this round closes of the earlier open items.** The blanket refusal of a root with a blank (item 3 of "Release and documents, round 3"), the missing scenarios G1 to G4 and K in the repository (item 3 of the integration of round 3: they are there now, L, M and N are described only), and the literals of the plugin's source commit in `tests/artifact-manifest.test.mjs` (item 6 of that integration, item 5 of round 3). The sentences of the sections above that say the scenarios are "scratch only, not in the repository" are records of those runs.

## Integration of review round 4 of 0.2.19: the model-switch and release fixes merged, the plugin build of source commit bf82010 (the way back is recorded before anything moves), the documents made true for it, three new rehearsal scenarios, a second real agy run on record, and the retest — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3 and 3.12.12, Node 22.23.4, uv 0.12.10; load average (1 minute) 3.7 to 16.0 before a run and about 405 GB free on the disk)

Written and run by an AI agent (the integrator of the workflow); no person has read the code, the documents or these results. Everything ran in scratch folders under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022` for clones and builds, one suite at a time (the rehearsals one world at a time), in clean clones made under `umask 022`; the Node 22.23.4 (with npm 10.9.9) and the uv 0.12.10 that ran were copies of the live installation's binaries made for it. The live Pi Agent installation, its host, Pi Web and every server were neither started, stopped, written to nor tested against, and no process of a suite or a rehearsal was left behind. The machine is shared with other work and its load was not under this run's control; the load average and the size of `/proc/net/tcp` before each run are in the tables.

**Merged.** `wip/0219-fix4-switch` (head `dcf0056`, two commits on the base `4d3f10d`: the Antigravity model switch of round 4, and the record of what ran against a real tmux; 6 files, 979 lines added, 213 removed) into the release line (`4d3f10d`) with a merge commit, `756db6b`, without a conflict; then `wip/0219-fix4-release` (head `1298f1a`, six commits: the install location with a blank refused per stage, the plugin's source commit as a pin of `lib/pins.sh`, the scenarios G1 to G4 and K in the repository, generic host names in the fixtures, the public wording, and its own record; 19 files, 1,025 lines added, 184 removed) with a merge commit, `e8c09b7`. One conflict, in `README.md`: the two sides had changed adjacent lines (the switch side the paragraph "What changed since the first candidate of 0.2.19", the release side the line "It bundles ..."); both changes were kept, so that the paragraph is the switch side's and the line is the release side's (the plugin's source commit has to be in the history of the plugin's `main` before the kit is tagged). The merged tree passed the retest below.

**The plugin build, vendored.** The plugin's fourth fix round (a local branch, head `bf82010e2c0832db9faad671822de5cc097ea2d5`, four commits after `d23a1eb`, 15 files, 1,140 lines added and 98 removed, tests included) records the request of `pi-omnigent repair --rollback` before the first copy moves, keeps the right record of the kept copy when the way back is cut short, reports an old copy that could not be kept (and makes `--rollback` and an explicit `--update` say that the earlier replacement is not finished), leaves the kept copy alone when an explicit `--update` reinstalls the release that is installed, turns the adapter's `HOST_PROCESS_MISMATCH` on a Mac into the notice `quit-by-hand`, and counts a framework Python that runs a script of the tool folder in the scan for what still runs from the old copy. The version string is the same as the three builds before (`0.3.45-antigravity.0`); only the hash and the source commit tell the builds apart.

| | before (`d23a1eb`) | now (`bf82010`) |
|---|---|---|
| bytes · sha256 | 377,427 · `601453ec81ad9efdf3f916d70f51cd52ac1d96bc5d380a9e5a1711a0400f1dad` | 389,029 · `9dedec54d9709ee0426a4cb30c66afdaecd0d3e29040cada19e2de4ca82334d2` |
| members | 43 | 43, the same names: 8 differ (`CHANGELOG.md`, `README.md`, `docs/maintenance-preservation.md`, `src/installer.mjs`, `src/replace.mjs`, `src/runtime.mjs`, `src/upgrade-text.mjs`, `src/upgrade.mjs`); none added or removed, so the plugin's installed inventory is still 46 members (the 43 files and the three `.orig` copies that the kit's patches keep) |

Rebuilt here before it was accepted (once): `git archive` of the commit made under `umask 022`, `npm pack --ignore-scripts --offline`, with the copies of the Node 22.23.4 and npm 10.9.9, under `env -i`. The file is, byte for byte, the one that the plugin's fixer made, and the one that is vendored. Only `package/bin/cli.mjs` is executable, nothing from `tests/` is in it. Vendored in the commit `9f8195a`: the archive, `lib/pins.sh` (the sha256 and the source commit), `candidate-packages/manifest.json` (the sha256, the source commit and the status text), the constants of the controller and of the driver of the owned acceptance, `docs/OWNED-NATIVE-ACCEPTANCE.md`, `docs/RELEASE-PREPARATION.md` (two places) and a comment of `tests/test_local_resume.py`; `tests/artifact-manifest.test.mjs` needed no change (it reads the pin from `lib/pins.sh` since the release side's commit `26ee70b`).

**What the merge and the build changed for the kit, found by the retest and fixed here.**

1. `install.sh` and `tests/omnigent-upgrade-report.sh`: on a Mac, the plugin of this build answers `OMNIGENT_UPGRADE_PENDING` with the reason `quit-by-hand` (it says to quit the `omnigent host` process by hand once and run the same command again) where the build before answered the container text of `HOST_PROCESS_MISMATCH`. The sentence that the report prints on a Mac, the comment above it and the pin of that sentence in the test (44 passed) now say so; read against the plugin's source, not run on a Mac.
2. `README.md`, `docs/RELEASE-PREPARATION.md` and `docs/OPERATIONS-GOTCHAS.md` (section 28) said what the build of `d23a1eb` does. Rewritten for `bf82010`, from its source and from the runs below: the reasons list of `upgrade.reason` (`copy-waiting` and `quit-by-hand` are new), the Mac paragraph (the notice, the scan that now sees a framework Python, uv not pinned to a managed Python), the request that is recorded first and the record that an interrupted way back keeps, the copy that could not be kept (a warning and a failed `keep` step; `--rollback` answers that a replacement is not finished instead of "nothing to go back to"; an explicit `--update` is refused with `copy-waiting` before anything is downloaded), and the finding of round 3 that an explicit `--update` on an install that is already on 0.23.0 gives the way back to 0.16.0 up, which is now history: the build of `bf82010` leaves the kept 0.16.0 copy, its record and its 7 days alone (scenario R3). The README's account of the model switch says that it was tried twice against a real agy, and what the second time showed.
3. `tests/upgrade-rehearsal.sh` and the new `tests/upgrade_rehearsal_crash_at.mjs`: the scenarios R1, R2 and R3 (below), and `report_text` prints the issue of a refusal. The first full run of R1 flagged its own point 34 (a kill after the last change of the rollback, which leaves a rollback that is done, not "no change"): the scenario's expectation was wrong, the plugin was right; the scenario now requires that a start which answers busy changes nothing and that a state that was already one of the two valid ones when the process died is not changed by the start after it, and counts a point once. Only the corrected scenario is counted below.
4. The pin chain needed no change to its tools: the plugin has the same 46 installed members (see "The owned-acceptance pin chain").


**The second real agy run of 2026-12-18, on record** (from the notes of that run, which the integration was given; the same facts are in `docs/OMNIGENT-PATCHES.md`, "A second real run"). An AI agent ran the kit's host side of the Antigravity model switch, at commit `4d3f10d` (the text that the first change after the first real run produced), against a real agy 1.5.25 (the pinned binary) in a real tmux server of its own, in a scratch tree: a local copy of a 0.23.0 server's code on the loopback interface, a host started the way the plugin starts it with the kit's five patches applied, and the page's calls replayed over HTTP (no real browser, no Mac, no real server). 26 model picks and 14 messages were sent; the starting model was put back at the end.

| case | result |
|---|---|
| 1 a conversation started as the page does, one short turn | session created (HTTP 201 in 0.24 s), the turn answered 6.2 s after the message |
| 2 picks of Low, Medium and XHigh on an idle agy | HTTP 200 in 1.2, 0.57 and 0.57 s; the stricter reading of the list accepted the real list every time; the next turn ran on the new model |
| 3a a pick while a turn runs | the runner refused with 409 `session_busy` (the page's `PATCH` got the server's 503 after 0.06 s and a notice carrying the reason); nothing typed, the turn finished, the server's model rolled back |
| 3b a pick with unsent text in the box | 409 `antigravity_native_input_not_empty` (503 for the page after 1.2 s); the text there once, neither lost nor sent, no `/model` typed |
| **4 a pick on a conversation that was asleep (two host restarts, three stopped conversations)** | **failed 5 times out of 5**: 503 after 8.7 to 9.9 s, the runner's code `antigravity_native_picker_not_shown`; agy's idle footer was drawn 0.55 s after the runner had the request, the command was typed 0.33 s later, and agy's list read "No matches" until a key arrived; every refusal was clean (the box emptied, nothing submitted, the model unchanged) |
| 4 (scratch experiments, not this code) | a list wait of 9 s instead of 5 failed 3 of 3; one extra pair of keystrokes (Backspace and the id's last character, sent by hand through a separate tmux socket) 1.0 s or 2.5 s after the empty list appeared made the same pick succeed 2 of 2, answered 0.4 s after the keys |
| 5 a pick and a message at almost the same time (7 rounds, offsets 0 to 300 ms) | every message arrived once and was answered, the box was empty and no list open afterwards, every 200 was a real switch, every refusal left the old model on both sides (7 rounds are not exhaustive); a pick that won the race was answered 3.0 to 5.4 s late in four rounds (finding F2 of that run, minor; **changed afterwards**: the text since then takes agy's answer as soon as it is on the screen, `docs/OMNIGENT-PATCHES.md` step 5, and the race itself has not been repeated on a real agy since) |
| 6 the way back to the starting model | 200 in 2.0 s, and again at the end in 0.59 s |
| the list's layout for `/model <id>` | captured (five layouts, in `docs/OMNIGENT-PATCHES.md`): the real list has no blank row between rows; a list that agy has not loaded reads "No matches" |

The first real run of the same day (12 of 13 cases passed, the wake case failed 3 of 3) is in the section of round 3. **The changes after the second run** (the pair of keystrokes that makes agy read its empty list again, agy's answer taken as soon as it is seen, the box found at the composer, the runner asked again before every step, and the runner's deadline of 13 s instead of 14) **have not met a real agy**: they were run against fakes, the real 0.23.0 package's code, and, for the keystrokes alone, a real tmux (`tests/omnigent-agy-model-switch-patch.sh`, 83 passed: section H runs the function on a fake clock through 222 scenarios, a sweep of 3,240 combinations of deadline, terminal, footer delay and tmux speed, and a sweep of 7,200). The numbers of the merged text, as the patch and the page state them: the runner answers within 13 s (14 s at the very worst), a conversation that takes up to 5 s to wake still gets its answer inside the 20 s that the server waits (5 + 14 = 19), the wait for a terminal that is still starting is up to 7.5 s of the 13, `agy models` is given 7 s, and a pair of keystrokes goes about every 0.8 s while the open list has no row of the requested id; the refusals are 409 `session_busy`, 409 `antigravity_native_input_not_empty`, 409 `antigravity_native_message_pending`, 503 `antigravity_native_not_ready` ("still starting"), 503 `antigravity_native_input_changed` (the box did not read the command after the pair of keystrokes), 503 `antigravity_native_picker_not_shown` and 503 `antigravity_native_model_timeout`.

**The kit's matrix** (every suite that the sections above list and that `deployment-ci.yml` runs), on a clean clone of `a3dd787` made under `umask 022`, in the *real* environment that CI builds and requires: `bash tests/ci-real-environment.sh` (Omnigent 0.23.0 by hash from the lock, psutil, httpx, PyYAML, the pinned uv, CPython 3.12.12) and `--pi-sdk` over a scratch copy of the live Pi Web tree (the Pi 1.4.0 CLI), `PA_TEST_REQUIRE_REAL=1`, `PA_TEST_OFFLINE=1`. 34 runs, one at a time, 626 s in all, every exit status 0, the load average (1 minute) before a run 5.5 to 13.2 and `/proc/net/tcp` 171,750 to 202,950 bytes; the clone was clean (`git status`) after every run:

| suite | result |
|---|---|
| `python3 -B -m unittest discover -s tests -p test_local_resume.py` · `tests/test_unshare_omnigent.py` | 38 OK · 19 OK |
| `node --test tests/artifact-manifest.test.mjs` · `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages DIR` | 26 pass, none skipped · 7 OK · three archives staged, the plugin `9dedec54...` (389,029 bytes) |
| `node --test tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` | 56 pass · 99 passed |
| `tests/native-maintenance-consumers.test.py` (in a clone, which has the history) · `node tests/plugin-patch-coverage.mjs --root .` | 9 OK · 60 checks, none failed |
| `tests/antigravity-installer.sh` · `tests/node-sha256.sh` | "tests passed" (no count) · 52 PASS lines, none failed |
| `tests/model-options-hook.sh` · `tests/resume-no-proc.sh` · `tests/installer-rerun.sh` | 66 · 13 · 31 passed |
| `tests/intel-mac.sh` (`PA_TEST_OFFLINE=1`) · the same with the network and the real uv | 27 passed, 2 SKIP lines (uv and PyPI are not looked for offline; section E needs an Intel Mac) · 33 passed, 1 SKIP line (section E) |
| `tests/host-name.sh` | 194 passed (56 + 42 + 90) |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` · `tests/omnigent-pin-consistency.sh` | 27 · 44 · 13 passed |
| `node --test tests/pi-agent-doctor.test.mjs` · `tests/disk-preflight.sh` · `tests/macos-ci-isolation.sh` · `tests/cli-wrappers.sh` | 32 pass · 141 passed · "PASS (portable fixture only)" · 37 passed |
| `tests/omnigent-agy-onboarding-patch.sh` · `python3 -B tests/test_omnigent_model_options_patch.py` · `tests/omnigent-agy-model-switch-patch.sh` | 85 passed · 50 OK, none skipped · 83 passed (158 s) |
| `tests/omnigent-agy-rpc-port-patch.sh` · `tests/omnigent-agy-instructions-patch.sh` | 129 passed · 254 passed |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | 107 passed · 35 passed |
| `tests/agy-wrapper-argv0.sh` · `node --test tests/agy-session-helper.test.mjs` · `tests/pi-wrapper-session-home.sh` | 10 passed · 13 pass (82 s) · 12 passed |

Against the table of the integration of round 3, two suites differ, each for a change that was merged: `omnigent-fresh-install.sh` 16 to 27 and `disk-preflight.sh` 124 to 141 (the release side's per-stage refusal of an install location with a blank, and the unit files over such a root). `omnigent-upgrade-report.sh` is 44 as before (its Mac sentence changed, item 1 above); `omnigent-agy-model-switch-patch.sh` is 83 as before (its content changed with the switch fixer's round). With the real environment every suite requires its layers; the only SKIP lines are the Intel Mac ones above, and the doctor's macOS-only case that names itself `# SKIP`.

**The plugin's own suites at `bf82010`**, from a clean clone of that commit made under `umask 022` (the plugin's repository was only read), with what the plugin's CI builds: `uv venv` and `uv pip install omnigent==0.23.0` with the pinned uv, `src/native-maintenance/apply_maintenance_patch.py --strict` and `src/maintenance_preservation.py` on it (the guard verified), `PI_OMNIGENT_REQUIRE_SDK=1`, `PI_OMNIGENT_BIN`, `PI_OMNIGENT_PYTHON` and `PI_OMNIGENT_TEST_PYTHON` naming it, `PI_TEST_UV` the pinned uv, `npm ci --ignore-scripts` (122 packages), the scratch Pi Web copy (Pi 1.4.0) as `PI_OMNIGENT_TEST_WEB`, and the SDK's `bin` folder **not** on `PATH` (with it first on `PATH`, the lab of a replacement test finds an `omnigent` that it must not find). One suite at a time under `env -i`, load average 10.4 to 16.0 before a run:

| suite | result |
|---|---|
| `node bin/check.mjs` | passed (syntax of the JavaScript, TypeScript and Python files) |
| `test_native_guard_behaviour.py` · `test_omnigent_contract.py` (against the real 0.23.0) | 6 OK · 6 OK |
| `node bin/test-python.mjs` | 196 tests OK (31 s) |
| `node --test --test-concurrency=2` over the 23 files of `tests/*.test.mjs` except the UI installer's | 534 tests, 534 pass, 0 fail, 0 skipped (118 s; 505 for `d23a1eb`); alone, each also passing: `replace-uv.test.mjs` (the replacement against the real uv) 16, `rollback-cli.test.mjs` 3, `smoke.test.mjs` 6, `sdk14-consumer.test.mjs` 1, `replace.test.mjs` 63, `runtime.test.mjs` 97, `upgrade.test.mjs` 45, `upgrade-text.test.mjs` 9 |
| `tests/ui-installer.test.mjs` | 63 tests, 53 pass, **10 fail** |
| `tests/server-contract/run.py --expect-sdk-version 0.23.0 --expect-server-version 0.23.0` (a real local Omnigent 0.23.0 server and the adapter, no model, started as `<sdk>/bin/python`) | 11 steps ok, 140 s |

All together the node suites are 597 tests: 587 pass, 10 fail, none skipped. The 10 are the retention-cleanup cases of the UI installer (their names are about which builds are retained or removed; they print "positive retention tests require an observable PID namespace": this user cannot read `/proc/1/cwd`, so the plugin declines to clean up). They are not caused by this build: `tests/ui-installer.test.mjs` run the same way on a clean clone of `d23a1eb` gives 63 tests, 53 pass, 10 fail, and the two lists of ten names are equal (compared with `diff`).


**The replacement rehearsal**, `tests/upgrade-rehearsal.sh`, against the real uv 0.12.10 and the real PyPI, in scratch worlds (each scenario builds its own old world: the 0.2.18 release `1c49d2a` with the plugin 0.3.44, which installs Omnigent 0.16.0 from the lock, 966 MiB and 7,993 entries; the new world is this checkout, with the plugin of `lib/pins.sh`), from a clean clone of `a3dd787`, one scenario at a time, under `env -i` with the copied Node first on `PATH`. The scenarios that the script has and those that it does not have:

| run | result |
|---|---|
| **A** and **B**, one invocation (the default, as CI runs them; 165 s; load 5.2 and `/proc/net/tcp` 183,450 bytes before it) | A **34 passed**, 0 failed: the old world built in 30 s, the replacement 17 s, all 94 pins at the locked versions, the guard run on its own verified, the old environment **kept** beside the new one file for file, `replace/previous.json` from 0.16.0 to 0.23.0, `previousOmnigent` in `pi-omnigent status`, a second `install-dependencies` leaves the copy alone. B **21 passed**, 0 failed: the wheel of omnigent 0.23.0 answered with a 404 after a stall of 20 s, the command failed with status 1 after 29 s and said that 0.16.0 is still installed and working, the old environment untouched during and after, the retry against the healthy index ended on 0.23.0 with the kept copy |
| **G1**, every proxy at a closed port, the uv cache removed | **22 passed**, 0 failed. Exit 1 after 7 s: "Downloading 0.23.0 failed before anything was changed" (connection refused), the stored attempt `pending` with reason `download-failed`, the old environment file for file, nothing beside it; the retry with the network ended on 0.23.0 with the old copy kept |
| **G2**, SIGKILL to the process group while the packages are downloading (6 s after the start) | **23 passed**, 0 failed. Status 137, no process of the group left, no journal and no attempt, the old environment file for file; the next plain run replaced it and kept the old copy; then an explicit `--update` on the host that is on 0.23.0: exit 0, `ok`, the guard verified, and the `OBSERVED` line, now **the kept copy is still the old environment (0.16.0), file for file**, where the build of `d23a1eb` had made it the 0.23.0 copy (R3 below judges this) |
| **G3**, SIGKILL when the old copy is aside and uv has written the receipt of the new one (7 s after the start) | **15 passed**, 0 failed. Journal phase `installing`; the next plain run: step `recovery` `committed`, 0.23.0, the guard verified, the old copy kept, nothing else beside the environment |
| **G4**, the index stopped when the old copy was set aside (22 s after the start, 283 requests logged by then) | **14 passed**, 0 failed. Exit 0 after 36 s, `upgrade` applied from 0.16.0 to 0.23.0, the old copy kept: the offline install after the download needs nothing from the network |
| **K**, SIGKILL 1.0 s after the old copy was set aside, the killed command a zombie for 90 s | **31 passed**, 0 failed. The first plain run (18 s) answered no `OPERATION_BUSY`; steps `recovery` `restored`, `update started`, `update completed`: the interrupted replacement was put back and tried again in the same run; 0.23.0, the guard verified, the old copy kept file for file; the same `OBSERVED` line as G2 |
| the five of G1 to G4 and K, one invocation (442 s; load 11.4 and `/proc/net/tcp` 226,800 bytes before it) | the five counts above |
| **R1** (new): `pi-omnigent repair --rollback` killed with SIGKILL just before **each** of the changes that it makes below the plugin's state folder, and a plain start after each kill | **69 passed**, 0 failed (below) |
| **R2** (new): the old copy cannot be kept after the new one was accepted | **54 passed**, 0 failed (below) |
| **R3** (new): an explicit `--update` on an install that is on 0.23.0 already, with the old 0.16.0 copy kept | **44 passed**, 0 failed (below) |
| R1, R2 and R3, one invocation (1,589 s; load 10.7 and `/proc/net/tcp` 183,150 bytes before it) | the three counts above |

**R1.** A world on 0.23.0 with the 0.16.0 copy kept (record `from` 0.16.0, `to` 0.23.0) is made once and a snapshot of it (1,904 MiB) is taken. `pi-omnigent repair --rollback` is run unstopped first, under a preload (`tests/upgrade_rehearsal_crash_at.mjs`, loaded with `NODE_OPTIONS=--import=...`, which wraps the calls that change something below the state folder and counts them): **34 changes**, made by two processes, the command and the helper that takes the kernel lock (the plugin's own sweep counts 43 on its test doubles, which are not this). The old environment is back file for file (7,993 entries), the guard verifies it, nothing is kept and no `previous.json` is left, the newer release is held back (`replace/attempt.json`, reason `rollback-requested`, from 0.16.0 to 0.23.0), a second `--rollback` answers `ROLLBACK_UNAVAILABLE`, a plain start says `omnigent update blocked` and leaves 0.16.0, and `--update` installs 0.23.0 and keeps the old copy again. Then, for each of the 34 numbers, the snapshot is put back, the command is killed with SIGKILL just before that change, the state at death is read, and a plain `install-dependencies` is run (the index sees no new request: nothing is downloaded). The result at each point has to be one of two states: **no change** (0.23.0 live, the 0.16.0 copy kept with the same record, byte for byte, `keptAt` included) or **rolled back** (0.16.0 live, nothing kept, the newer release held back by the request). It must never be the newer release installed again. Result: **22 points ended with no change, 12 with the rollback done, none otherwise, none with a problem**. The temporary file of an atomic write that was killed before its rename (`replace/attempt.json.<pid>.<id>.tmp` or `replace/journal.json.<pid>.<id>.tmp`) is junk, not a state: the scenario lists it after the next start and ignores it. The scenario lists them since `670546c`; in the run on `e27135a`, 6 of the 34 points left one (points 11, 12, 16, 17, 28 and 29), which the next start did not remove; no run showed it matter.

- Points 1 to 22, before the live copy is moved away: no change. A request that the command had already written (points 13 to 22) is cleared by the next start, which finds nothing to do ("stale and harmless"); an interrupted way back at points 19 to 22 (the journal `installing`, `way-back`; from point 20 the kept copy is already moved aside) is put back, with its record as it was, `keptAt` included.
- Points 23 to 34, after the live copy was moved away (at point 23 there is no live copy, the old one waits aside; later the old one is back and the leftovers are being removed): rolled back. The next start finishes what the killed command began and does not install 0.23.0 again, with the guard verified.
- At points 5, 6 and 7 (the kill lands while the operation lock `initialize.lock` is being made) and at point 34 (just before its directory is removed) the lock directory has no `owner.json`; the first start answered `OPERATION_BUSY`, changed nothing (checked), and the second, 61 s after the lock was made, followed as above. That is the plugin's rule for a lock without a usable owner (open item 3).

**R2.** The record of the kept copy cannot be written because `replace/previous.json` is a directory that is not empty. The replacement from 0.16.0 ends with exit 0 and `ok`, the new copy works (every pin, the guard), and the command **says what could not be done**: a step `omnigent keep failed` and a warning that the old copy (0.16.0) still waits beside the tool folder and that `pi-omnigent repair --rollback` is not available until then. The old copy waits as `omnigent.aside`, file for file, with its journal; `pi-omnigent status` says `upgrade.reason` `replacing`; `--rollback` answers `OMNIGENT_UPGRADE_PENDING` and changes nothing; an explicit `--update` answers `ok` false with the steps `recovery` `committed`, `keep` failed and `update` failed, says that 0.23.0 was not installed because an earlier replacement was not finished and names `pi-omnigent repair`, carries `upgrade.reason` `copy-waiting` and downloads nothing (the index sees no request); the next plain start with the cause still there finishes in favour of the new copy and says again that the old one could not be kept; with the cause gone the next start keeps the copy (`omnigent.previous`, `previous.json` from 0.16.0 to 0.23.0) and `--rollback` then goes back to 0.16.0.

**R3.** The explicit `--update` on the install that is already on 0.23.0 ends whole (exit 0, `ok`, every pin, the guard, steps `update started` and `update completed`) and leaves the **kept 0.16.0 copy, its `previous.json` (byte for byte) and its 7 days (`since` and `until`) as they were**; nothing is left beside the environment; a plain start leaves the copy; `--rollback` then goes back to 0.16.0. The build of `d23a1eb` made the 0.23.0 copy the kept one (finding 1 of the integration of round 3).

**Control: the new scenarios against the previous plugin build.** The archive of the previous build (source commit `d23a1eb`, sha256 `601453ec...`, taken from the history of this repository and given to the script with `UPGRADE_NEW_PLUGIN_TGZ`; the script says that it is not the one that `lib/pins.sh` pins), from a clean clone of the head that carried the scenarios as they are now (`1d244b2`): **R3 failed, 35 passed and 9 failed**: after the explicit `--update` the kept copy has 8,351 entries and not the 7,993 of the old environment, `previous.json` says 0.23.0 to 0.23.0 with a new `keptAt`, `previousOmnigent` says 0.23.0 and its 7 days begin again, and a plain start after it changes the copy. **R2 failed, 47 passed and 8 failed**: no step `keep` and no word that the old copy waits, `--rollback` answers `ROLLBACK_UNAVAILABLE`, an explicit `--update` is not refused (188 requests to the index, `upgrade.reason` `rolled-back` and not `copy-waiting`), and the next start does not say it again. **R1**: the rollback of that build makes 29 changes, not 34, and it writes the request last (changes 22 to 25), after the copies were swapped (14 to 20); a sweep of two points of its 29, 21 and 24 (killed after the swap and before the request is recorded), **failed both**: the old release live, nothing kept and no request, and the next start downloaded (188 requests to the index), installed 0.23.0 again and kept the old copy again under a new `keptAt`, which is the defect of the build that the way back being recorded first removes. The other 27 points were not run on the old build, and A, B, G1 to G4 and K were not repeated on it. The scenarios can fail, and they fail for the reasons that the build of `bf82010` removed. (The same run showed that the leftovers of a killed atomic write are listed: point 24 left `replace/attempt.json.<pid>.<id>.tmp` behind, and the sweep's result line counted it.)

First runs that failed are not counted when their cause was the scenario and not the plugin: the first full run of R1 failed its point 34 (a kill after the last change of the rollback, just before the lock directory is removed, leaves a rollback that is done and a lock directory without an owner; the scenario had demanded "no change" there and had counted the point twice in its summary). The plugin was right and the scenario was corrected (item 3 above, `tests/upgrade-rehearsal.sh`); a run of points 5 and 34 alone passed (37 checks), and the full run above is the one that is counted. Earlier, one trial of the first sweep failed at point 5 for want of a wait for the lock; the scenario now waits.

**What the rehearsal found about the plugin of `bf82010`** (its behaviour; none of it was changed here, and the documents say it):

1. `--rollback` cut short at any of its 34 changes never turns into a new installation of 0.23.0, and a kill before the live copy is moved away leaves both copies as they were; after it the next start finishes the way back (R1).
2. A copy that cannot be kept is reported, and until the next start or `pi-omnigent repair` has dealt with it, `--rollback` and an explicit `--update` refuse and say why (R2); the refusal of `--rollback` is `OMNIGENT_UPGRADE_PENDING` with the reason `replacing`, not `ROLLBACK_UNAVAILABLE`.
3. An explicit `--update` on an install that is on 0.23.0 keeps the older copy, its record and its window (R3; G2 and K print it as `OBSERVED`).
4. The plugin's operation lock after a kill, open item 3 below.

**The owned-acceptance pin chain.** Refreshed with the tools of the integrator and never by hand (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode; no `--add`, no installer input was added), twice: once for the merge, the vendoring and the documents (`a3dd787`) and once after the last change to this file. **No deviation from the tools** this time: the plugin's installed members are the same 46 (the 43 files of the archive and the three `.orig` copies that the kit's patches keep), so `members.py` ran as it is. The first refresh: `pluginSha256` `601453ec...` to `9dedec54...`; `regen.py installer --write`: 51 installer rows, 6 changed (`candidate-packages/manifest.json`, the plugin archive, `install.sh`, `lib/common.sh`, `lib/pins.sh`, `rootfs/bin/omnigent-agy-model-switch-patch.py`), none added; the lock's identity went from `sha256=12fb100ac96c0167f5e468a980c20217b421bde3321735fb59cb264f90506f69` to `sha256=c893368d627ba36c4cbecdf50d834cdf629972791706f5cc780959343a085b2b`, 20,703 bytes, 51 rows, in `INSTALLER` and `SOURCE_LOCK_SHA`; `regen.py chain --write`: 36 component rows, 5 changed (`docs/OWNED-NATIVE-ACCEPTANCE.md`, `docs/TESTING.md`, `scripts/owned-ubuntu-acceptance-ci.py`, `tests/artifact-manifest.test.mjs`, `tests/owned_native_acceptance.py`), none added; then the freeze, its archive, the handoff and the CI lock were rebuilt. Check mode, after each refresh: the committed installer lock equals the rebuilt one, and the freeze, the archive, the handoff and the CI lock all equal their rebuilds. The second refresh changed `docs/TESTING.md`'s row and the files rebuilt from it, and not the installer lock (its identity stays the one above). The identities of the freeze, the archive, the handoff and the CI lock after the last refresh are in the integration's report: a hash binds this file, so they cannot be written here.

**The six owned suites** at `a3dd787`, `/usr/bin/python3` 3.12.3 with `-B`, one at a time, `umask 022`, `env -i` with the copied Node 22.23.4 first on `PATH`, in a clean clone made under `umask 022` (this machine's own `umask 002` makes them fail with `SOURCE_INPUT_DRIFT`); load average (1 minute) and `/proc/net/tcp` before each run in the table (the native-acceptance suite fails with `CUSTODY_READ_BOUND` above about 1,000,000 bytes of `/proc/net/tcp`):

| suite | load · tcp bytes | result |
|---|---|---|
| `tests/test_owned_native_acceptance.py`, first run | 10.82 · 189,600 | 46 tests, **1 error**: `test_command_failure_output_and_time_bounds` (action `sleep`), `TEARDOWN_UNCERTAIN` (19 s) |
| the same, run again alone (twice) | 5.45 · 167,100 and 6.04 · 176,550 | 46 tests OK, OK |
| `tests/test_owned_ci_authority.py` | 10.83 · 196,950 | 78 tests, 77 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (44 s) |
| `-m unittest discover -s tests -p test_owned_process_custody.py` | 9.41 · 186,000 | 45 tests OK (24 s) |
| `-m unittest discover -s tests -p 'test_owned_custody_*.py'` | 8.08 | 66 tests OK (25 s) |
| `-m unittest discover -s tests -p test_owned_proc_lifecycle.py` | 7.28 | 21 tests OK (3 s) |
| `tests/test_owned_suite_reaper.py` | 7.42 · 173,400 | 23 tests OK (50 s) |

The error of the first run is a time budget that a loaded machine missed (the re-run policy above: read it, run it again alone); the two repeats passed, so it is recorded here and not counted as a pass of the first run. The one failing test is the review-page check of the sections above and fails for the reason given there.

**The controller's `release COMMIT`** at `a3dd787`, `/usr/bin/python3 -B scripts/owned-ubuntu-acceptance-ci.py release a3dd78753db9d287c5357e2d04381d967bda2915`, in a clean clone made under `umask 022` under `env -i` (load 5.3): the identity checks pass and then it holds, exit status 1 after under a second, with exactly

```
HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19, the release that VERSION names: its title "Source authority of 0.2.18: who reviewed it, and what that does not cover" does not name 0.2.19; its "Accepted by the repository owner on 2026-12-15" sentence does not name 0.2.19. It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for 0.2.19, freeze again, and only then build the tag.
```

the same text, byte for byte, as in rounds 2 and 3: the review record is written at release time, not by an integration. With that one check taken out in a scratch process (the repository is not changed), the next hold is `CHANGED_AFTER_REVIEW`: the page's last reviewed commit is that of 0.2.18, and the tree has changed since. The checks after it were not reached.

**The heads these runs were made at.** The matrix, the replacement rehearsal (A, B, G1 to G4, K) and R1 to R3, the six owned suites and the release check ran on `a3dd787`, the first refresh of the pin chain after the merge, the vendoring and the documents; the plugin's suites on the plugin's `bf82010`. The commits that follow it change `README.md`, `docs/OPERATIONS-GOTCHAS.md` and `docs/RELEASE-PREPARATION.md` (three documents that no hash binds), `tests/upgrade-rehearsal.sh` (R1 names the temporary files that a killed write leaves behind, R2 asserts the reason `copy-waiting`; the rest of the script is as it was), this section and, after the last change to this file, the four files that the refresh rebuilds (the freeze, its archive, the handoff and the CI lock); `git diff --stat a3dd787 HEAD` shows no other file. The matrix, the six owned suites and the release check were run again on the head that ends the series; the replacement rehearsal (A, B, G1 to G4, K, R1 to R3) was run again on `e27135a`, an earlier head of the series, which differs from the final head in this file and in the four files rebuilt from it, and in nothing else (`git diff --stat e27135a HEAD` shows those five files). Every count is the one given above, except two: R2 has one check more (55 passed: the assertion of the reason `copy-waiting`), and the first run of the native-acceptance suite needed no repeat. The release check gave the same text, byte for byte, in both forms of the command (`-B`, and the documented `-I -S -B`). The load average of those runs, and the exact heads, are in the integration's report and not in this file, which a hash binds: every word added here after the run would change the head that it ran on.

**Not run.**
- **No Mac, no Windows or WSL2, no bash 3.2 on a Mac** (the bash 3.2 of an earlier round is a Linux build, and none ran this round): `tests/macos-installer.mjs`, the macOS workflow and `UV_LINK_MODE=clone`. The plugin's Mac paths that this build changes (`quit-by-hand` for `HOST_PROCESS_MISMATCH`, the scan that counts a framework Python, uv not pinned to a managed Python) were read in the plugin's source and run only by the plugin's own tests against test doubles that print the Mac spellings; the sentence of `install.sh` for a Mac and its pin were read against that source.
- **A real agy for the changes after the second real run** (the pair of keystrokes that makes agy read its empty list again, agy's answer taken as soon as it is seen, the box found at the composer, the runner asked before every step, the deadline of 13 s): they ran against fakes, the real 0.23.0 package's code and, for the keystrokes alone, a real tmux; the wake case, which failed in both real runs (3 of 3 and 5 of 5), was not repeated on a real agy with this code. No real browser, no real Omnigent server, no Pi Web.
- **L, M and N**: their scripts do not exist anywhere (the scratch tools of the earlier rounds were searched; they are gone), so they were not moved into the repository and not run. **L** (the kept copy: its record, `previousOmnigent`, the doctor's line, the 7 days) is covered in part by A, B and R3 (the copy file for file, the record, the window unchanged) and not by the doctor's line or the 8-days edit. **M** (`--rollback` by hand: a stray process refuses it, then it goes back in about 4 s) is covered by the first, unstopped rollback of R1 (the old environment back file for file, the guard, nothing kept, the newer release held back, a second `--rollback` answers `ROLLBACK_UNAVAILABLE`, a plain start leaves 0.16.0, `--update` installs 0.23.0 and keeps the old copy again) but not by the refusal while a process runs from the new copy. **N** (the host that connects from the new copy releases the kept copy, and a failed connect leaves it) is covered by nothing and was not run.
- **The control against the previous plugin build** ran R3 and R2 completely and R1 for two of its 29 points only (see above); K at moments other than 1.0 s after the set-aside, SIGTERM instead of SIGKILL, a kill of the helper that takes the kernel lock on its own, and a kill of the plugin's own host or of uv itself during the way back: the fault injection of R1 stops the plugin's own Node process (and the helper that takes the kernel lock) just before one of its changes below the state folder; it does not stop uv, which a rollback does not run.
- **The resume of a host from its receipts** (the second way, besides the connect, in which the plugin releases the kept copy; read in the source and its tests only), **a host that the plugin of 0.2.18 started and that the new plugin then replaced**, **a copy kept by hand**, and **the 0.2.18 installer run over 0.2.19** (route 2 of the way back); whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote.
- **The *without* and *reference* columns** of the counts by environment (only the real one ran).
- The 10 retention cases of the plugin's UI installer (they fail here for want of a readable `/proc/1/cwd`, as on the build before; the plugin's Docker job was not run), the plugin's `native-ui` and `combined-ui` jobs (Pi Web at its pinned commit with `npm ci`, `tsc` and `next build`) and its `npm audit`, the second server of its contract job (0.26.0); the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need `npm ci` and the network) and the workflows themselves (no GitHub run exists); the genuine Ubuntu acceptance (it runs on the pull request, not for a tag).

**Open.**
1. `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` is the review page of 0.2.18 and has to be rewritten for 0.2.19 at release time (`docs/RELEASE-PREPARATION.md` has the checklist; line 230 of the page still says "(45 members)" and the plugin's installed inventory has 46). Until then `test_the_review_page_is_about_the_release_that_version_names` fails on purpose and the release check holds, with the text above.
2. The plugin's own `CHANGELOG.md` inside the vendored archive still says that the extra rehearsal scenarios (G1 to G4 and K) are scratch scripts that are not part of the committed `tests/upgrade-rehearsal.sh` (scenarios A and B), and that no committed rehearsal runs them. That is not true of this repository any more (they are in `tests/upgrade-rehearsal.sh`, with R1 to R3); the archive cannot be edited without a new build, so the sentence stays until the plugin's next build.
3. **The plugin's operation lock and a kill.** A command that is killed between the making of the lock directory (`initialize.lock`) and the writing of its `owner.json`, or after the removal of `owner.json` and before the removal of the directory, leaves a directory that the next start counts as held for 60 s (`OPERATION_BUSY`, "legacyLockAlive"); R1 meets it at its points 5 to 7 and at its last point; the answer is `OPERATION_BUSY` ("another Omnigent operation is running, try again later", in Traditional Chinese), nothing is changed by it, and the start after the 60 s works. It is the plugin's rule for a lock without a usable owner (it cannot tell whose it is), not something the way back adds. In the same way, the temporary file of a write that was killed before its rename stays in `replace/` (6 of the 34 points leave one) and the next start does not remove it.
4. The wake-and-pick case of the real agy run had not been repeated on a real agy and a real server since the pair of keystrokes was added (item 4 of the integration of round 3, now with a second failure on record); **it has been since**, on a real agy with a local copy of a server's code, in the third and fourth real runs (the section "Round 5 of the model switch" below says what they showed and what is left). Finding F2 of the second run (a pick that won the race with a message is answered 3 to 5 s late) was written here as "minor and not fixed", which was wrong about the code: the text after that run takes agy's answer as soon as it is on the screen (`docs/OMNIGENT-PATCHES.md`, step 5); what is true is that the race (a pick and a message sent at almost the same time) has not been repeated on a real agy with that change.
5. (Carried over from round 3.) The kept-copy and new-copy sizes in the documents (565 and 600 MiB) are estimates that are higher than what the rehearsal measured (451 and 463 MiB with `du -sm`); the plan errs on the safe side. The rehearsal's old world is 966 MiB and 7,993 entries; R1 takes about 23 minutes: a snapshot of the replaced world (1,904 MiB) is put back before each of its 34 points, and four of the points wait 61 s for the plugin's lock.
6. `0.3.45-antigravity.0` has now been vendored for four different builds (`0aac105`, `c8213d3`, `d23a1eb`, `bf82010`); only the hash and the source commit tell them apart. `tests/artifact-manifest.test.mjs` reads the commit from `lib/pins.sh` now, so the hand edit of two constants that the integration of round 3 listed is gone.
7. The 10 UI-installer failures above, and the owned suites' short time budgets: on this shared machine the first run of `tests/test_owned_native_acceptance.py` had one error, `TEARDOWN_UNCERTAIN` in `test_command_failure_output_and_time_bounds` (action `sleep`), at a load average of 10.8; it passed twice when run again alone at 5.5 and 6.0. Every failed run is recorded here, as the re-run policy of the owned suites asks.
8. Test fixtures and one pinned comment still carry names of the maintainer's own services (item 3 of the open items of the section "Review round 4 of 0.2.19" above); they were not changed here.
9. Every line of this section, like the code it tests and the documents it describes, was written and run by AI agents; no person has reviewed any of it.

**What this integration closes of the earlier open items.** The open items 2 and 3 of the integration of round 3: an explicit `--update` on an install that is on 0.23.0 no longer gives the way back to 0.16.0 up (the build of `bf82010`; scenario R3), and G1 to G4 and K are in the repository (since the release side's change), with R1 to R3 added here (L, M and N are still not scripts, see "Not run"). Item 4 of that integration stays open (the wake case on a real agy). The statements of the sections above that say an explicit `--update` on 0.23.0 lets the kept copy go, that the rollback is recorded after the swap, or that a copy that cannot be kept is not reported, describe the build of `d23a1eb`; `README.md` and the documents now describe `bf82010`.

## Round 5 of the model switch for 0.2.19: the terminal's status table is no longer read, a pick right after the first message waits for the harness, a fourth real agy run — 2026-12-19 (Linux x86_64, bash 5.2.21, Python 3.12.3 and 3.12.12, Node 22.23.4, uv 0.12.10, tmux 3.4; load average (1 minute) 6.9 to 12.2 before a run and about 404 GB free on the disk)

Written and run by an AI agent (a fixer of the workflow); no person has read the code, the documents or these results. The suites ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one at a time, in clean clones made under `umask 022`, in the real environment that CI builds (`bash tests/ci-real-environment.sh`, and `--pi-sdk` over a scratch copy of a Pi Web tree), with `PA_TEST_REQUIRE_REAL=1` and `PA_TEST_OFFLINE=1`. The Node 22.23.4, the Pi Web tree and the pinned agy binary that ran were copies of the live installation's files made for the run (the agy binary's sha256 was checked before and after); the live Pi Agent installation, its host and every server were neither started, stopped, written to nor tested against. The real agy runs used a scratch `HOME`, scratch tmux sockets, a scratch Omnigent environment and a loopback server of their own; agy wrote its own logs and conversation files into the account folder that the scratch `HOME` links to, which the arrangement needs. Everything that was started was stopped by its process id.

**What the third real agy run found, and what changed.**

| finding of the third real run | change | where it is checked |
|---|---|---|
| **F1, blocker**: the first pick on a conversation that was woken and had a history was refused as busy, 11 of 12 on a real agy | the runner's look no longer reads the table of the terminal's reported status (`_native_pane_status`): the reader of a woken conversation fills it with a replay of the history, and a turn that failed leaves it at `running`. The runner's own turn slot, its message queue and its ingest line still refuse, and so does agy's working marker on the screen (`rootfs/bin/omnigent-agy-model-switch-patch.py`; `native_controls.py` result `474d7c26...`) | `tests/omnigent-agy-model-switch-patch.sh`, sections G and H: a status table that says `running` or flips `running`, `idle`, `waiting` while the command is typed, with a message or a turn that arrives, and with the working marker and an empty table; the handler's names no longer hold the status table (84 passed, 83 before) |
| **F2, important**: a pick about 0.1 s after the first message of a new conversation was answered 200 with nothing typed (3 times) | when the dispatch finds no harness while a message or a turn of the session is in flight, a function waits for it (every 0.05 s, 3 s at most, inside the handler's 13 s: the dispatch hands over the moment it began), and answers 503 `session_not_ready` if it stays unknown; a new `app.py` hunk with its own version gate and diff (`app.py` result `4691e67f...`, `c1ae1039...` after the instructions patch; `rootfs/bin/omnigent-agy-instructions-patch.py` knows both) | sections G and H (the wait, the refusal, nothing in flight, the deadline from the dispatch, the dispatch's call and unpacking); `tests/omnigent-apply-patches.sh` (107) and `tests/omnigent-patch-composition.sh` (35) pin the new bytes |
| the diff readers of `tests/omnigent_agy_instructions_behaviour_test.py` took a blank context line written as an empty line for the end of a hunk, and the new `app.py` hunk starts with one: the composition section reached `91b6fdce...` instead of `4691e67f...` (found by the first run of the suite on this round's head: 241 passed, 2 failed) | both readers take an empty line inside a hunk as a blank context line, as the patch's own `apply_diff` does | `tests/omnigent-agy-instructions-patch.sh`: 254 passed, 0 failed |
| the documents | `README.md`, `docs/OMNIGENT-PATCHES.md` (the runner's look, the wait for the harness, the window of a message that is being delivered with the gap after a delivery measured, the third and fourth real runs, the new hashes), `tests/fixtures/omnigent-0.23.0/README.txt`; and two statements of the integration of round 4 corrected (R4K-2, below) | read against the code |

**What was written for F1 and F2** (all of it is in section H of `tests/omnigent-agy-model-switch-patch.sh`; the handler's run is 250 answers in 94 scenarios and four whole-chain runs, it was 194 in 67): for F1, the status table at `running` before the request and flipping `running`, `idle`, `waiting` while the command is typed (the whole chain on the real clock with a fake terminal: switched, Enter pressed, the model applied), the same replay with a message that is being delivered right after the command was typed (refused for the message, Enter not pressed, the command taken out) and with a turn that the runner starts to drive (refused as busy), and the working marker with an empty table (refused before anything is typed); for F2, a harness that is known at once, one that appears after one poll or after 0.3 s for each of the three signs of "in flight", another harness that appears (returned as it is), one that never appears or whose turn ends first (503 `session_not_ready`, logged, nothing asked of the terminal), a message that is served during the wait, nothing in flight (the release's own answer, no wait, also with a message in flight in another conversation), and the handler's deadline counted from the dispatch.

**Mutations.** 19 deliberate changes, each made in a scratch copy of the patched files and run against the checks cut out of the suite: reading the status table again; ignoring the turn slot, the queued messages or the ingest line (each alone); no wait for the harness, a wait of 30 s, a function that never reads the harness again, that waits when nothing is in flight, or that does not count the ingest line as "in flight"; an unknown harness answered with the release's `(None, None)`, with a 200, or with another error code; a handler that ignores `started` or trusts one from the future; `app.py` without the call, without its unpacking, without `started`, or with the refusal dropped; the function left out of the controls. **All 19 were caught**: 15 by the handler's run alone, one by it and two name checks of section G (`app.py` without `started`), one by it, the name check of `app.py` and the count of wiring points (`app.py` without the call), one by the name check of `app.py` and the count (`app.py` without the unpacking), and one by the count alone (the function left out of the controls); the unchanged files pass the same checks. The mutants are scratch scripts and are not in the repository.

**The fourth real agy run** (the arrangement and the numbers are in `docs/OMNIGENT-PATCHES.md`, "A fourth real run"; real agy 1.5.25 in real tmux, a host started the way the plugin starts it with the kit's five patches applied to an environment built from the hash lock, a loopback copy of a 0.23.0 server's code, the page's calls replayed over HTTP; no real browser, no Mac, no real server; **the provider refused every turn, so no turn ran on a model**):

| case | the text before 2026-12-19, put back as the control | this text |
|---|---|---|
| the first pick right after a turn that failed (agy idle, the runner's table at `running`) | refused: 503 after 0.14 s, nothing typed | switched: 200 in 1.03 s |
| the first pick on a woken conversation that has a history (`stop_session`, a restart of the host; resumed or started afresh) | 5 of 5 switched (the replay did not overlap the typing: not reproduced) | 5 of 5 switched (4 resumed, 1 afresh), 6 of 6 with the pick after the failed turn |
| a pick while agy ran a command of its own (agy's bash mode, typed by hand) | not run | 3 of 3 refused, nothing typed; switched once the command had ended |
| a pick 50 to 150 ms after the first message of a new conversation | **2 of 6 answered 200 in 0.15 s with nothing typed**, the server's selection changed and the footer did not | 9 of 9 refused honestly (503 within 0.16 s, nothing typed, the old model on both sides); in 5 of them the runner waited 0.05 to 0.06 s for the harness and went on |
| a pick on an idle agy, and the way back to the starting model | not run | 200 in 0.6 s and 200 in 0.59 s (footer and the server's selection agree) |
| the gap after a delivery (the composer empty, the idle footer and no working marker) | not run | not seen in 3 of 3 deliveries (the pane sampled every 20 to 25 ms: the marker was on the first screen with the empty composer) |

Disclosed there and not repeated here: the wake cases that resume were set up by hand (the reader of this test bed never adopted the conversation of a failed turn, so the id to resume was set with a `PATCH`, or an older real conversation was copied in), the overlap of the reader's replay with the typing was not reproduced, the 3 s limit of the wait was never reached, and no agy approval prompt was produced.

**The kit's matrix** (every suite that the sections above list and that `deployment-ci.yml` runs), on a clean clone of `f551499`, the first refresh of the pin chain after this round's changes, in the real environment above: 34 runs, one at a time, 586 s in all, every exit status 0, the load average (1 minute) before a run 6.9 to 12.2 and `/proc/net/tcp` 158,700 to 194,100 bytes; the clone was clean (`git status`) after every run. **The counts are those of the table of the integration of round 4 ("The kit's matrix") except one**: `tests/omnigent-agy-model-switch-patch.sh` 84 passed (it was 83; 159 s). The others: `test_local_resume.py` 38 and `tests/test_unshare_omnigent.py` 19 OK, `artifact-manifest.test.mjs` 26 pass, `tests/test_release_packages.py` 7 OK, three archives staged (the plugin `9dedec54...`, 389,029 bytes), `pi-web-rotate-preview` 56 pass, `pi-web-start-rotation.sh` 99, `native-maintenance-consumers.test.py` 9 OK, `plugin-patch-coverage.mjs` 60, `antigravity-installer.sh` "tests passed", `node-sha256.sh` 52 PASS lines, `model-options-hook.sh` 66, `resume-no-proc.sh` 13, `installer-rerun.sh` 31, `intel-mac.sh` 27 offline and 33 with the network and the real uv, `host-name.sh` 194, `omnigent-fresh-install.sh` 27, `omnigent-upgrade-report.sh` 44, `omnigent-pin-consistency.sh` 13, `pi-agent-doctor` 32 pass, `disk-preflight.sh` 141, `macos-ci-isolation.sh` "PASS (portable fixture only)", `cli-wrappers.sh` 37, `omnigent-agy-onboarding-patch.sh` 85, `test_omnigent_model_options_patch.py` 50 OK, `omnigent-agy-rpc-port-patch.sh` 129, `omnigent-agy-instructions-patch.sh` 254, `omnigent-apply-patches.sh` 107, `omnigent-patch-composition.sh` 35, `agy-wrapper-argv0.sh` 10, `agy-session-helper` 13 pass, `pi-wrapper-session-home.sh` 12.

**The six owned suites** at `f551499`, `/usr/bin/python3` 3.12.3 with `-B`, one at a time, `umask 022`, `env -i` with the copied Node 22.23.4 first on `PATH`, in a clean clone made under `umask 022`; load average (1 minute) and `/proc/net/tcp` before each run:

| suite | load · tcp bytes | result |
|---|---|---|
| `tests/test_owned_native_acceptance.py` | 6.88 · 171,450 | 46 tests OK (16 s) |
| `tests/test_owned_ci_authority.py` | 7.45 · 172,050 | 78 tests, 77 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (44 s) |
| `-m unittest discover -s tests -p test_owned_process_custody.py` | 10.26 · 184,050 | 45 tests OK (24 s) |
| `-m unittest discover -s tests -p 'test_owned_custody_*.py'` | 7.89 · 185,550 | 66 tests OK (23 s) |
| `-m unittest discover -s tests -p test_owned_proc_lifecycle.py` | 8.52 · 180,900 | 21 tests OK (4 s) |
| `tests/test_owned_suite_reaper.py` | 10.32 · 180,750 | 23 tests OK (51 s) |

No run needed a repeat. The one failing test is the review-page check of the sections above and fails for the reason given there.

**The owned-acceptance pin chain.** Refreshed with the tools of the integrator and never by hand (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode; no `--add`, no installer input was added), twice: once for the code, the fixtures and the documents of this round (`f551499`) and once after the last change to this file. The plugin's 46 installed members did not change (`members.py`: changed `[]`). `regen.py installer --write`: 51 installer rows, 2 changed (`rootfs/bin/omnigent-agy-model-switch-patch.py`, `rootfs/bin/omnigent-agy-instructions-patch.py`), none added; the lock's identity went from `sha256=c893368d627ba36c4cbecdf50d834cdf629972791706f5cc780959343a085b2b` to `sha256=2609aedfd7c4bd372d133f142c54d4e4bff2bfe710623589a8fcedf9cf92a11c`, 20,704 bytes, 51 rows, in `INSTALLER` and `SOURCE_LOCK_SHA`; `regen.py chain --write`: 36 component rows, 3 changed (`docs/TESTING.md`, `scripts/owned-ubuntu-acceptance-ci.py`, `tests/owned_native_acceptance.py`), none added; then the freeze, its archive, the handoff and the CI lock were rebuilt. Check mode, after each refresh: the committed installer lock equals the rebuilt one, and the freeze, the archive, the handoff and the CI lock all equal their rebuilds. The second refresh changed `docs/TESTING.md`'s row and the files rebuilt from it, and not the installer lock. The identities of the freeze, the archive, the handoff and the CI lock after the last refresh are in the report of this round: a hash binds this file, so they cannot be written here.

**The controller's `release COMMIT`** at the head that ends the series, `/usr/bin/python3 -B scripts/owned-ubuntu-acceptance-ci.py release <that commit>`, in a clean clone made under `umask 022` under `env -i`: the identity checks pass and then it holds, exit status 1 after under a second, with exactly

```
HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19, the release that VERSION names: its title "Source authority of 0.2.18: who reviewed it, and what that does not cover" does not name 0.2.19; its "Accepted by the repository owner on 2026-12-15" sentence does not name 0.2.19. It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for 0.2.19, freeze again, and only then build the tag.
```

the same text, byte for byte, as in the earlier rounds: the review record is written at release time, not by a fix.

**The heads these runs were made at.** The matrix and the six owned suites ran on `f551499`, the first refresh of the pin chain; the commits that follow it change `docs/OMNIGENT-PATCHES.md` (two table rows and one sentence of the fourth real run's text; no hash binds it), this file and, after the last change to this file, the four files that the second refresh rebuilds (the freeze, its archive, the handoff and the CI lock), and `git diff --stat f551499 HEAD` shows no other file. The matrix, the six owned suites and the release check were run again on the head that ends the series, with the counts above. The load average of those runs and the exact heads are in the report of this round and not in this file, which a hash binds.

**Not run.**
- **A real browser, a Mac**, and a real Omnigent server: the page's calls were replayed over HTTP against a loopback copy of a server's code.
- **A turn that really runs on a model** (the provider refused every turn), **the replay of a long history that overlaps the typing** (not reproduced in the 10 wake picks of the fourth run, 5 on the text before and 5 on this one), **a wake that resumes without the test bed's help**, **`session_not_ready` on a real agy** (shown with fakes), **an agy approval prompt**, **the race of a pick and a message at almost the same time since agy's answer is taken as soon as it is seen**, other agy versions, and a host that `install.sh` installed.
- **The upgrade rehearsal** (A, B, G1 to G4, K, R1 to R3) was **not run again**: it replaces Omnigent with the real uv and the plugin's archive, and neither the plugin nor its archive nor any pin of the installer changed in this round (the plugin's 46 members are the same). The one place where it touches this round's files is the `--check` of the kit's patches after scenario A's replacement; the same patches were applied with `--strict` to an environment built from the hash lock for the real agy run, and ran in the suites above against the real 0.23.0 package.
- The plugin's own suites (the plugin was not changed), the genuine Ubuntu acceptance, and the other items of "Not run" of the integration of round 4 stand as they are.

**Open.**
1. `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` is still the review page of 0.2.18 and has to be rewritten for 0.2.19 at release time (`docs/RELEASE-PREPARATION.md` has the checklist); until then the one test of the authority suite fails on purpose and the release check holds with the text above.
2. The replay of a long history overlapping the typing, `session_not_ready` and an agy approval prompt have not been seen on a real agy (above); the first two are covered by fakes, the third by the rules of step 2 and the fakes of the starting terminal. A turn that really runs on a model has not met this text.
3. The other minor findings of review round 4 that the integration of round 4 did not fix (its open items 2, 3 and 5 to 8: the plugin's `CHANGELOG.md` sentence, the plugin's operation lock after a kill, the sizes in the documents, the vendored builds, the 10 UI-installer failures and the owned suites' time budgets, the maintainer's own service names in fixtures) are deferred to 0.2.20 and stay known limits of 0.2.19; this round did not touch them.
4. Every line of this section, like the code it tests and the documents it describes, was written and run by AI agents; no person has reviewed any of it.

**What this round closes of the earlier open items.** Item 4 of the integration of round 4: the wake-and-pick case has been repeated on a real agy (the third and fourth real runs), and the statement that finding F2 of the second run was "minor and not fixed" is corrected in the table row and the open item (R4K-2; it describes the code wrongly: agy's answer is taken as soon as it is on the screen, and what has not been repeated is the race itself). The two faults that the third run found are fixed and shown on a real agy as far as the arrangement allowed (above).

## Round 6 of the model switch for 0.2.19: a row of agy's list is recognised by the model's id, agy's answer counts in either spelling, a fifth real agy run — 2026-12-19 (Linux x86_64, bash 5.2.21, Python 3.12.3 and 3.12.12, Node 22.23.4, uv 0.12.10, tmux 3.4; a machine shared with other work)

Written and run by an AI agent (a fixer of the workflow); no person has read the code, the documents or these results. The suites ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one at a time, in clean clones made under `umask 022`, in the real environment that CI builds (`bash tests/ci-real-environment.sh`, and `--pi-sdk` over a scratch copy of a Pi Web tree), with `PA_TEST_REQUIRE_REAL=1` and `PA_TEST_OFFLINE=1`. The Node 22.23.4, the Pi Web tree and the pinned agy binary that ran were copies of the live installation's files made for the run (the copy of the agy binary was checked by its sha256 before and after); the live Pi Agent installation, its host and every server were neither started, stopped, written to nor tested against. The real agy run used a scratch `HOME`, scratch tmux sockets, a scratch Omnigent environment and a loopback server of its own; agy wrote its own files (60 log files, its conversation-summaries database, an onboarding cache file and a refresh of its login token) into the account folder that the scratch `HOME` links to, which the arrangement needs. Everything that was started was stopped by its process id.

**What the fourth real test found, and what changed.**

| finding | change | where it is checked |
|---|---|---|
| **F4, important**: a pick that was right failed with "did not show the requested model choice" (503 after 5 s, nothing submitted) when agy's own list spelled the model's name otherwise than `agy models` did (`Gemini 4 Hydrogen (High)` against `Gemini Hydrogen (High)`): the row was on the screen and highlighted, but the function took a row for the requested one only when it carried the catalog's display name | **the model's id is the key**: a row is the requested one when its last field is exactly the id, with something in front of it; the name in front of it is not compared; whatever agy draws under the input box is its list; agy's answer "Model set to <name>" counts in the catalog's spelling and in the spelling of the row that was highlighted (or the only row) when Enter was pressed, never a stale row; a wait that ends with a row of exactly the id on the screen says what kept Enter from being pressed (`antigravity_native_input_changed` for a box that does not read the command, the new `antigravity_native_list_not_open` for a list without its key hint, `antigravity_native_model_not_selected` for another row highlighted) and says "did not show" only when no such row is there (`rootfs/bin/omnigent-agy-model-switch-patch.py`; `bridge.py` result `cff87c74...` alone, `a5b60825...` with the onboarding patch, `fcaa6885...` with the five patches; the other five files of the patch have the bytes of round 5) | `tests/omnigent-agy-model-switch-patch.sh`, sections H and I: 245 scenarios (222 before) and the two sweeps, 84 passed (as before); 19 of the 245 fail on the text of round 5 |
| **N5-1** (documents only): the paragraph on the first message said that the wait closes the window in which the runner cannot name the harness | it says what the wait closes (the window that a message makes, which is in flight for its whole length) and lists as a known limit of 0.2.19 the other one: the server asks the runner to reset a session's agent cache after an MCP server was added to, replaced in or deleted from the agent, `_session_harness_name` returns `None` until the spec is read again, and with nothing in flight the release's own 204 stays | read against the 0.23.0 package (`runner/app.py`, `server/routes/session_mcp_servers.py`); not run |
| **N5-3** (documents only): the text said that the thread looks at agy's working marker again at every step | the marker on the pane is read once, before the typing; the runner's tables are asked at every step; "agy's own turn that starts after its footer was read and before Enter" is added to what the change gives up | read against the function |
| the documents | `README.md`, `docs/OMNIGENT-PATCHES.md` (steps 4 and 5, the table of reasons with the new code, the runner's look, the first-message paragraph, the checks of this round, the fifth real run, the new hashes), the header comments of the test and of the patch program | read against the code |

**What was written for F4** (all of it is in section H of `tests/omnigent-agy-model-switch-patch.sh`; 23 new scenarios): the list's name against the catalog's in both directions and with a third spelling, for a pick that succeeds (the answer in the catalog's spelling, in the list's, and in a third one, which is another model), "already set" in both spellings, a longer answer and an answer wrapped at 38 columns, the name of a row that was not the selected one (not accepted), an unrelated name on a row with the right id (accepted: the id is the key), the layout of the real list with a differing catalog name, the empty list that is read again by the pair of keystrokes, an id that is the start of another id, an id that is the end of another id, a row with something after the id and another id with the right name (none of them the row, with the keys that were sent), another row highlighted, two rows and no marker, a transcript row that quotes the id with a list that reads "No matches" (not the row) and with the list drawn (the row), the box that does not read the command while the row is highlighted (`input_changed`, nothing pressed), and the key hint missing with differing names (`list_not_open`). The earlier test of the missing key hint expects the new precise reason instead of "did not show".

**Mutations.** 20 deliberate changes, each made in a scratch copy of the patched file and run against the checks cut out of the suite (the run of the patched function): the name required again; the id only at the end of the row, or only at the start of the last field; a line that holds only the id taken for a row; the list's name not taken for agy's answer; any answer taken for the model's, or one that only has to start with the name; the old guard for the rows under the box; the wait ending as "not shown" whatever is on the screen; no `input_changed` and no `list_not_open` for a row on the screen; Enter without the key hint, for a row that is not highlighted, or with a box that does not read the command; a stale answer counted; the box's own row taken for a row of the list; the whole row (the id too) taken for the name; the name of any listed row taken for agy's answer; the box check dropped from the end of the wait; `row_not_selected` lost. **All 20 were caught**, each by 1 to 21 lines of the run's output (the first attempts at two of them survived, an Enter-without-the-box-check mutant because the scenario was highlighting the wrong row, and a name slice that was garbage; the scenarios and the code were corrected and the 20 were run again against the final text of the function). The mutants are scratch scripts and are not in the repository.

**The fifth real agy run** (the arrangement and the numbers are in `docs/OMNIGENT-PATCHES.md`, "A fifth real run"; real agy 1.5.25 in real tmux, a host started the way the plugin starts it with the kit's five patches applied to an environment built from the hash lock, a loopback copy of a 0.23.0 server's code, the page's calls replayed over HTTP; no real browser, no Mac, no real server; **the provider still refused every turn, so no turn ran on a model**; one wrapper of the test bed that changed the output of `agy models` only, and only when told to):

| case | the text of round 5, put back as the control | this text |
|---|---|---|
| the first action on a woken conversation with a history (`stop_session`, or a restart of the host), agy's names as they are (the list, `agy models` and the answer all spelled `Gemini Hydrogen (X)`, no "4") | not run | 13 of 13 switched in 4.2 to 4.7 s (9 Hydrogen, 4 Helium) |
| the same, `agy models` made to say `Gemini 4 Hydrogen (X)` while agy's list said `Gemini Hydrogen (X)` | **0 of 3**: 503 after 8.6 to 12.6 s, five pairs of keystrokes, nothing submitted | 5 of 5 switched in 4.0 to 4.7 s |
| the same, `agy models` made to say `Model Hydrogen - tier X` | not run | 4 of 4 switched in 4.7 to 5.2 s |
| a pick on an idle agy, one tier at a time (Hydrogen high, xhigh, medium, low), and the model that is already set | not run | 4 of 4 switched (2.2 s with a cold catalog, then 0.6 s), "already set" answered 200 in 0.6 s |
| the way back to the starting model: one of the 22 first actions on a woken conversation above, shown on its own (the rows above add up to the 27) | not run | 200 in 4.3 s after a restart of the host and a `stop_session`; footer and the server's selection agree |

27 picks of this text, 27 answered 200, with the command typed once and Enter pressed once (7 needed the one pair of keystrokes of the empty list); after each pick the footer of agy's pane and the server's selection were on the requested model. 22 of the 27 were the first action on a woken conversation (16 Hydrogen, 6 Helium; the runner's log says `resume=True` for each wake, and the 19 list screens that were kept all show the conversation's earlier message above the box). agy's answer used the spelling of its own list in all 27, also in the 10 picks in which `agy models` had been made to spell the names otherwise, which is what the second name of step 5 is for. In the picks without the wrapper agy's list and `agy models` agreed on the spelling by themselves: the case of the other test (a list and a catalog that disagree) was **made on purpose**, not seen again.

Disclosed there and not repeated here: no turn ran on a model; the replay of a long history that overlaps the typing, a real browser, a Mac and a host that `install.sh` installed were not tried; the control was run only for the spelling `Gemini 4 Hydrogen (X)`; the refusals that give the new reasons (`list_not_open`, `input_changed` with a row on the screen) were shown with the fake terminal only (agy never drew what they need).

**The kit's matrix** (every suite that the sections above list and that `deployment-ci.yml` runs), on a clean clone of the head that ends the series, made under `umask 022`, in the real environment above: 34 runs, one at a time, every exit status 0, the clone clean (`git status`) after every run. **The counts are those of the matrix of round 5, which are those of the table of the integration of round 4 ("The kit's matrix") except one, and none of them changed in this round**: `tests/omnigent-agy-model-switch-patch.sh` 84 passed; `test_local_resume.py` 38 and `tests/test_unshare_omnigent.py` 19 OK, `artifact-manifest.test.mjs` 26 pass, `tests/test_release_packages.py` 7 OK, three archives staged, `pi-web-rotate-preview` 56 pass, `pi-web-start-rotation.sh` 99, `native-maintenance-consumers.test.py` 9 OK, `plugin-patch-coverage.mjs` 60, `antigravity-installer.sh` "tests passed", `node-sha256.sh` 52 PASS lines, `model-options-hook.sh` 66, `resume-no-proc.sh` 13, `installer-rerun.sh` 31, `intel-mac.sh` 27 offline and 33 with the network and the real uv, `host-name.sh` 194, `omnigent-fresh-install.sh` 27, `omnigent-upgrade-report.sh` 44, `omnigent-pin-consistency.sh` 13, `pi-agent-doctor` 32 pass, `disk-preflight.sh` 141, `macos-ci-isolation.sh` "PASS (portable fixture only)", `cli-wrappers.sh` 37, `omnigent-agy-onboarding-patch.sh` 85, `test_omnigent_model_options_patch.py` 50 OK, `omnigent-agy-rpc-port-patch.sh` 129, `omnigent-agy-instructions-patch.sh` 254, `omnigent-apply-patches.sh` 107, `omnigent-patch-composition.sh` 35, `agy-wrapper-argv0.sh` 10, `agy-session-helper` 13 pass, `pi-wrapper-session-home.sh` 12.

**The six owned suites**, `/usr/bin/python3` 3.12.3 with `-B`, one at a time, `umask 022`, `env -i` with the copied Node 22.23.4 first on `PATH`, in a clean clone made under `umask 022`, with `/proc/net/tcp` read before each run (above about 1,000,000 bytes the native-acceptance suite fails with `CUSTODY_READ_BOUND`): `tests/test_owned_native_acceptance.py` 46 tests OK; `tests/test_owned_ci_authority.py` 78 tests, 77 OK and **1 failing on purpose**, `test_the_review_page_is_about_the_release_that_version_names`; `-m unittest discover -s tests -p test_owned_process_custody.py` 45 OK; `-p 'test_owned_custody_*.py'` 66 OK; `-p test_owned_proc_lifecycle.py` 21 OK; `tests/test_owned_suite_reaper.py` 23 OK. No run needed a repeat.

**The owned-acceptance pin chain.** Refreshed with the tools of the integrator and never by hand (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode; no `--add`, no installer input was added), twice: once for the code and the documents of this round (`fd7b195`) and once after the last change to this file. The plugin's 46 installed members did not change (`members.py`: changed `[]`). `regen.py installer --write`: 51 installer rows, 1 changed (`rootfs/bin/omnigent-agy-model-switch-patch.py`), none added; the lock's identity went from `sha256=2609aedfd7c4bd372d133f142c54d4e4bff2bfe710623589a8fcedf9cf92a11c` to `sha256=da25d0f2c97bab509fb15e7c89f99405504e6568b15ea66769b2e804ff6dad8b`, 20,704 bytes, 51 rows, in `INSTALLER` and `SOURCE_LOCK_SHA`; `regen.py chain --write`: 36 component rows, 3 changed (`docs/TESTING.md`, `scripts/owned-ubuntu-acceptance-ci.py`, `tests/owned_native_acceptance.py`), none added; then the freeze, its archive, the handoff and the CI lock were rebuilt. Check mode, after each refresh: the committed installer lock equals the rebuilt one, and the freeze, the archive, the handoff and the CI lock all equal their rebuilds. The second refresh changes the row of `docs/TESTING.md` and the files rebuilt from it, and not the installer lock. The identities of the freeze, the archive, the handoff and the CI lock after the last refresh are in the report of this round and not in this file, which a hash binds.

**The controller's `release COMMIT`** at the head that ends the series, `/usr/bin/python3 -B scripts/owned-ubuntu-acceptance-ci.py release <that commit>`, in a clean clone made under `umask 022` under `env -i`: the identity checks pass and then it holds, exit status 1 after under a second, with exactly

```
HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19, the release that VERSION names: its title "Source authority of 0.2.18: who reviewed it, and what that does not cover" does not name 0.2.19; its "Accepted by the repository owner on 2026-12-15" sentence does not name 0.2.19. It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for 0.2.19, freeze again, and only then build the tag.
```

the same text, byte for byte, as in the earlier rounds: the review record is written at release time, not by a fix.

**The heads these runs were made at.** The matrix, the six owned suites and the release check ran on the head that ends the series; the real agy run and the mutations ran on the function text that the commit of this round's code carries (the function was not changed afterwards: the later commits change documents, the comments of the test and of the patch program, and the files that the pin chain rebuilds). The load average of the runs and the exact heads are in the report of this round and not in this file, which a hash binds.

**Not run.**
- **A real browser, a Mac**, and a real Omnigent server: the page's calls were replayed over HTTP against a loopback copy of a server's code.
- **A turn that really runs on a model** (the provider refused every turn), **the replay of a long history that overlaps the typing**, **`session_not_ready` on a real agy** (shown with fakes), **an agy approval prompt**, **the window after an agent reset** (N5-1: read in the code, not tried), **an agy turn of its own that starts between the read of its footer and Enter** (N5-3: a known limit, not tried), other agy versions, and a host that `install.sh` installed.
- **The upgrade rehearsal** (A, B, G1 to G4, K, R1 to R3) was **not run again**: neither the plugin nor its archive nor any pin of the installer changed in this round (the plugin's installed members are the same), and the one place where the rehearsal touches the kit's patches is the `--check` after scenario A's replacement, which the suites above run against the real 0.23.0 package.
- The plugin's own suites (the plugin was not changed), the genuine Ubuntu acceptance, and the other items of "Not run" of the earlier rounds stand as they are.

**Open.**
1. `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` is still the review page of 0.2.18 and has to be rewritten for 0.2.19 at release time (`docs/RELEASE-PREPARATION.md` has the checklist); until then the one test of the authority suite fails on purpose and the release check holds with the text above.
2. The window after an agent reset (N5-1) and an agy turn of its own between the read of the footer and Enter (N5-3) are known limits of 0.2.19, deferred to 0.2.20, as are the minor findings of the earlier review rounds that were not fixed (see the open items of the integration of round 4); this round did not touch them.
3. The list and the catalog of a real agy agreed in every pick that was made without the wrapper; a list that spells a name otherwise on its own was met by another test and not seen again here, so what is shown is the fix for it, not how often it happens.
4. Every line of this section, like the code it tests and the documents it describes, was written and run by AI agents; no person has reviewed any of it.

## 0.2.20 prepared: the model switch reads only what is under agy's input box, `pi-agent doctor` on conversations and on the kit's Omnigent patches, on Linux the patch step before the host, the public content cleaned, the three components built again — 2026-12-19 (Linux x86_64, bash 5.2.21, Python 3.12.3 and 3.12.12, Node 22.23.4, uv 0.12.10, tmux 3.4, systemd 255; a machine shared with other work)

Written and run by AI agents; no person has read the code, the documents or these results. The suites ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one at a time, in a clean clone made under `umask 022`, in the real environment that CI builds (`bash tests/ci-real-environment.sh`, and `--pi-sdk` over a scratch copy of a Pi Web tree), with `PA_TEST_REQUIRE_REAL=1` and `PA_TEST_OFFLINE=1`; the CI step of the shared runtime, `tests/intel-mac.sh` and the upgrade rehearsal ran with the network, as CI runs them. The Node 22.23.4 (and its npm 10.9.9) that ran is the live installation's own binary, run in place and not changed (a check of the installation's files after the runs found none changed); the Pi Web tree and the Omnigent environment were copies made for the run; the live Pi Agent installation, its host and every server were neither started, stopped, written to nor tested against. The check of the unit order (below) started four transient units in the user's own systemd manager, with names of their own; they ended by themselves and systemd removed them (`--collect`). No real agy and no real host ran in this round. Everything else that was started was stopped by its process id.

**What changed, and where it is checked** (`docs/RELEASE-PREPARATION.md`, "0.2.20", has each change in full).

| change | where it is checked |
|---|---|
| the model switch reads agy's list and its key hint only under the input box (R6-1 of the review of 0.2.19), and a host that 0.2.19 patched gets the new function in place | `tests/omnigent-agy-model-switch-patch.sh` (93 checks; 254 scenarios of the function, also on the real 0.23.0 module), `tests/omnigent-patch-composition.sh`, `tests/omnigent-apply-patches.sh` |
| the AI review of that change: R1 (the new scenarios did not pin every place it changed), R2 (the restart that brings a host-loaded patch is not always enough), R3 (the documents said more than the code about what agy's list is), R4 (the suite's own `wrap()` looped forever on a word longer than the width) | R1: the scenarios added after the review and the mutations below; R2: `pi-agent doctor`'s patch check (next row), the unit order (the row after it) and the documents (`README.md`, `docs/OMNIGENT-PATCHES.md`, `docs/OPERATIONS-GOTCHAS.md` section 28); R3: `docs/OMNIGENT-PATCHES.md`, "Only what is under the box", and a scenario of a box that vanishes; R4: `wrap()` ends |
| `pi-agent doctor`: only conversation folders are judged; a folder without `owner.pid`, or with one that names no pid, is what is left of a conversation; a conversation resumed since the host started is judged; whether the kit's Omnigent patches are in place and written before the host started, and a problem of the patch step with the patch's own last line | `tests/pi-agent-doctor.test.mjs` (42 tests), and the real Omnigent 0.23.0 package in a scratch install (below) |
| on Linux `pi-web.service` runs the patch step as its `ExecStartPre=` and the rest of the start as `ExecStart=` (`pi-web-start.sh --omnigent-patches`, `--no-omnigent-patches`), so that the connection service, ordered after it, cannot start the host before the step has ended; the stage `service` refuses a start script of an older kit | `tests/omnigent-fresh-install.sh` (30 checks: the lines of the unit over a root with a blank and over one without, their order, `TimeoutStartSec=180`, `systemd-analyze verify`, the refusal and its control), `tests/omnigent-apply-patches.sh` (115 checks: the three ways of starting the script, each against a whole start as its control), `tests/test_local_resume.py` (the connection service's own `TimeoutStartSec=`, read from its unit), and the real systemd user manager (below) |
| the public content: M4-1, M4-2, R4K-5, R4P-5 and R4K-6 of the review of 0.2.19, the findings of the AI review of this release's public content, and those of a second AI review (F2, F3: more wording about the maintainers' own accounts in comments and tests, and a real machine in a test) | `tests/host-name.sh` (a made-up host id; 195 checks), `tests/litellm.sh` (generic gateway identifiers, in the same order; 62 with the real Pi modules checks), the owned suites and the pin chain (the documents bound to it) |
| the second AI review's findings on the code and the tests: F4 (the doctor's header), F5 (every patch runs under `-I -B`), F6 (the patch's own last line), F7 (the doctor's branches that no test reached), F8 (a sentence of `docs/OMNIGENT-PATCHES.md` that no scenario pinned); F9 is left for the next shared runtime | F5: `tests/omnigent-apply-patches.sh` (the flags of every patch's interpreter); F6, F7: `tests/pi-agent-doctor.test.mjs` (the patch's last line and its cut at 240 characters, `--total-timeout 45`, a step stopped by a signal, an output beyond 1 MiB, written 4 s and 6 s after the host started); F8: a scenario with a rule as the first row under the box; the controls below |
| the three components built again (Omnigent plugin `0.3.46-antigravity.0`, Agent Connect `0.1.30-antigravity.0`, shared runtime `0.1.7-antigravity.1`) | below; `tests/artifact-manifest.test.mjs`, `tests/plugin-patch-coverage.mjs` (with the four older plugins read from the commit of 0.2.19), the CI step of the shared runtime |

**The unit order on a real systemd.** The user manager of this machine (systemd 255) ran two transient units twice, with names of their own and `--collect`. The first ran this kit's `pi-web-start.sh` from a root with a blank in its path, with a stand-in for the patch step that sleeps 4 s and writes the times, and no Pi Web (so the start ends with exit status 127, which the unit counted as success); the second, a one-shot unit ordered after the first (`After=`), queued 1 s after the first, wrote the time it started. With the lines that `install.sh` now writes (`ExecStartPre=-"<root>/bin/pi-web-start.sh" --omnigent-patches`, `ExecStart="<root>/bin/pi-web-start.sh" --no-omnigent-patches`, `TimeoutStartSec=180`), the second unit started 0.03 s after the step ended, the step ran once, and the journal of the first shows the step's line before systemd's "Started" and the start's own word that the step had run as `ExecStartPre=` after it. With the line of 0.2.19 (`ExecStart="<root>/bin/pi-web-start.sh"`), the control, the second unit started 3.02 s before the step ended. Not seen with the installed units on a host, nor with a real Omnigent.

**Mutations and controls.** The first AI review's six deliberate changes of the patched function (the answer and the clean-up of the box reading agy's key hint anywhere on the screen; the bottom of the box found by a forward scan; blank rows before the first row ending the list; with no box, rows taken from anywhere; with no box, the key hint anywhere taken for an open list), each made once in a scratch copy of the patched `bridge.py` and run against the checks of the function: all six fail the suite, each with the scenario that names it, and the unchanged copy passes. The last of them was caught only after one more scenario was added (a terminal that ignores Home and kill-to-end while no box is drawn). The second review ran the 17 changes of the first review's scripts again on the 253 scenarios ("M1" to "M11" and "M13" to "M18", the six above among them): 13 fail the suite and four pass it. "M11" (the rows under the box ending only at the key hint, not at the first frame row) now fails the scenario added for F8, with Enter pressed and `not_confirmed` (its only failing scenario), and the unchanged suite passes 254 scenarios. "M9" (agy's key hint looked for from the top rule of the box, its own row included) the reviewer judged most likely to change nothing on any screen. "M14" and "M15" (`box_bottom` without its fallback to the last rule, and without the paste placeholder) need screens that the suite's fake terminal cannot draw, and the first review had left them aside for that reason. Controls of the new checks, each in a scratch copy: the patch step without `-B` fails the check of the flags (114 passed, 1 failed); the doctor of `a3201b7` fails two subtests of the new suite, the warning's text and the patch's own last line (40 passed, 2 failed); six deliberate changes of the doctor, made one at a time (the total timeout 90 instead of 45, a signal reported as an exit status, an output limit of 4 MiB instead of 1 MiB, the 5 s of the patches-age check as 7 s and as 3 s, the cut at 300 characters instead of 240), each fail exactly one subtest, the one that names that branch, and the unchanged doctor passes 42; without the argument the start script runs the step and goes on with the start (the control in `tests/omnigent-apply-patches.sh`); the unit of 0.2.19 lets the second unit start first (above).

**A third AI review**, of `2cf1bdc` and `5aa627a` (and Agent Connect's `7952404`), found no blocker. Its one major finding is the failure of `tests/test_local_resume.py` above (fixed in `053f8c5`, which it checked). Two statements of `docs/RELEASE-PREPARATION.md` were wrong, two cross references and the reason given for `TimeoutStartSec=180` (systemd times each command of a start on its own), and are corrected. Of its nits, two are written into `docs/RELEASE-PREPARATION.md` now (the "-" of `ExecStartPre=` does not cover a step that systemd stops at `TimeoutStartSec=`; a start now waits for the step), one is from before this release and left for a later version ("Open" below), and three are left as they are (the start's word that the step ran as `ExecStartPre=` is written also when that step failed; `tests/omnigent-fresh-install.sh` pins the order of the two lines, which systemd does not need; the doctor prints a patch's last line without taking out control characters). It reproduced the order on the real systemd user manager (the second unit 0.02 s after the step ended; about 3.6 s before it ended with the lines of 0.2.19), checked with transient units that the "-" covers an exit status, a signal and a missing program but not a timeout, and that systemd times each command on its own (both seen again with transient units when this was written), made 15 deliberate changes (four in the start script and the patch step, four in `install.sh`, six in the doctor, one in the model switch), each of which failed the suite, and found the pin chain of `5aa627a`, `053f8c5` and `ec00bb8` equal to the one it rebuilt. Its run of the native acceptance suite on `5aa627a` had one `TEARDOWN_UNCERTAIN`, in `test_command_failure_output_and_time_bounds`, which passed twice alone.

**`pi-agent doctor` against the real package**, with the doctor, the patch step and the patches of `a3201b7`, in a scratch install with a copy of the real Omnigent 0.23.0 environment (Python 3.12.12): unpatched, `WARN 5 Omnigent patches of this kit are not in place yet` naming all five; after the step (exit status 0, ten `.orig` files), `PASS the Omnigent patches of this kit are in place (5)`, and `--json` has the five under `patches.inPlace` with `writtenAt`; patched by the scripts of 0.2.19 (`ac3c034`) and then given this kit, the WARN names the model switch alone, which the step then writes (one file), after which the doctor passes. No `__pycache__` was written. The changes after `a3201b7` to the doctor are its warning's sentence on the unit order and the patch's own last line beside a problem (checked by the suite above), and to the patch step the `-B` of every patch.

**The three components**, each built with `npm pack --ignore-scripts --offline` from `git archive` of its commit under `umask 022` and `env -i`, with the Node 22.23.4 and npm 10.9.9 above, twice, byte for byte the same. The same steps rebuild, byte for byte, the three packages that 0.2.19 carries (plugin `0.3.45-antigravity.0` from `bf82010`, Agent Connect `0.1.29-antigravity.0` from `cd88692`, shared runtime `0.1.7-antigravity.0` from `d82f9ec`) and the two that the first candidate of 0.2.20 carried (`75f30b1`, `f56248c`):

| package | source commit | sha256 | bytes |
|---|---|---|---|
| `woowtech-pi-omnigent-plugin-0.3.46-antigravity.0.tgz` | `78a703396da4aef65052934337ba6ece3cb738ac` | `a31b10f0cea355ee4dc8bf93d6529b01c5e448d11f1e162e59bb5367aad2671f` | 389234 |
| `woowtech-pi-paseo-0.1.30-antigravity.0.tgz` | `3f10ad1a5d347d77d01d4897bcfde4c196dbf7a4` | `52e3c9199c811cb3abfe9d70abfba7f9816872918f676c2d91ee9966ec2effe1` | 1588278 |
| `woowtech-pi-agent-shared-runtime-0.1.7-antigravity.1.tgz` | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` | 74211 |

The 42 files of the shared runtime's package are each the bytes of its source commit. On `78a7033` the plugin's patches verify against Agent Connect `3f10ad1` (`verify-combined`), its tests of the metadata, the combined patch and the runtime pass (34 of 34), and its Python tests pass under the real Omnigent 0.23.0 interpreter (196, OK). The whole suite of the plugin ran on `f464bf5`, the commit before it (whose successor changes only the metadata of the pairing, the default Agent Connect commit of the plugin's CI and two documents): 598 tests, 570 passed, 18 skipped, and the 10 of `tests/ui-installer.test.mjs` failed, which need a private PID namespace that this machine does not give and fail the same way on the plugin's earlier commit `61ee102`. Agent Connect: `npm test` 401 passed, 4 skipped, 0 failed, and its smart-parity, daemon-identity, install-host and bootstrap suites and its type check pass; its commit `7952404`, on top of `3f10ad1`, changes one line of a plan that is not in the package. The shared runtime: its tests pass with the Pi SDK of the pinned Pi Web and the combined patch (70 of 71, one skipped), and the CI step below.

**The kit's matrix** (every suite that `deployment-ci.yml` runs on Linux and the sections above list), on a clean clone of `053f8c5`, made under `umask 022`: 42 runs, one at a time, the clone clean (`git status`) after every run; 40 ended with exit status 0, and the two that hold by design are below (the authority suite and the release check). The 38 suites that print a count checked 2,108 things, among them `tests/omnigent-agy-instructions-patch.sh` 254, `tests/host-name.sh` 195, `tests/disk-preflight.sh` 141, `tests/omnigent-agy-rpc-port-patch.sh` 129, `tests/omnigent-apply-patches.sh` 115, `tests/pi-web-start-rotation.sh` 99, `tests/omnigent-agy-model-switch-patch.sh` 93, `tests/plugin-patch-coverage.mjs` 71 (with the four older plugins read from the commit of 0.2.19), `tests/model-options-hook.sh` 66, `tests/pi-agent-doctor.test.mjs` 42, `tests/test_local_resume.py` 38, `tests/omnigent-fresh-install.sh` 30 and `tests/artifact-manifest.test.mjs` 26. Then, with the network and the real dependencies, on the same clone: the CI step of the shared runtime as `deployment-ci.yml` has it (`bash -eo pipefail`: the sha256 of its archive, `npm ci` from the registry, its distribution test 5 of 5, `tests/antigravity-installer.sh`, the pinned Pi Web from GitHub with the combined patch of the plugin's archive checked against `PIN_OMNIGENT_UI_SHA256`, the shared runtime's tests with that SDK 21 of 21, the kit's tests of the shared distribution, session and sync 18 of 18, and its Antigravity test 9 of 10, the one that needs an installed Omnigent 0.16 skipped as in CI); `tests/antigravity-session.test.mjs` against that shared runtime, 2 of 2; `tests/litellm.sh` with the real Pi modules, 62 of 62 (offline in the matrix, 53 and the one that needs them skipped); `tests/intel-mac.sh` with the network, 33 of 33 (offline in the matrix, 27); and the upgrade rehearsal (`tests/upgrade-rehearsal.sh`, in a short path), scenario A 34 of 34 and scenario B 21 of 21. The CI step of the shared runtime and the session test ran twice: the first time the step found in its scratch directory the Pi Web tree that it had patched in the round before, and `git apply --check` refused the patch there; in a new directory both pass. A first run, on `5aa627a`, was stopped after 27 suites: `tests/test_local_resume.py` failed, because it took the first `TimeoutStartSec=` of `install.sh`, now pi-web.service's 180, for the connection service's 900 (fixed in `053f8c5`, which changes that test alone; in a scratch copy it passes on `install.sh` of `053f8c5` and of `a3201b7` and fails with the connection service's value lowered to 700), and the files that the update of the clone had written were group-writable, so the owned suites held with `SOURCE_INPUT_DRIFT`. The clone was set right and the whole matrix ran again.

**The owned suites**, `/usr/bin/python3` 3.12.3 with `-B`, one at a time: `tests/test_owned_native_acceptance.py` 46 tests OK; `tests/test_owned_process_custody.py` 45, `tests/test_owned_custody_*.py` 66, `tests/test_owned_proc_lifecycle.py` 21 and `tests/test_owned_suite_reaper.py` 23, all OK; `tests/test_owned_ci_authority.py` 78 tests, of which exactly one fails, by design (`test_the_review_page_is_about_the_release_that_version_names`: the review page is still that of 0.2.19). In the matrix above. On `ec00bb8`, the first of the two commits after the matrix's head (below): the authority suite as above, and the native acceptance suite four times, of which two were OK and in two `test_version_probe_has_time_and_output_bounds` failed with `TEARDOWN_UNCERTAIN` (load average 12 to 23, the table of TCP sockets 0.17 to 0.19 MB). The code under that test is that of 0.2.19; the section "0.2.19 integrated" above has the time budgets of these tests and the re-run policy, by which on GitHub a second failure of the same test on the same commit holds the release.

**The owned-acceptance pin chain.** Refreshed with the tools of the integrator and never by hand, three times: for the components built again (`a3201b7`: the row of the shared runtime's `0.1.7-antigravity.0` archive dropped and that of `0.1.7-antigravity.1` added with `regen.py installer --add`, `pluginSha256` and `sharedSha256`, `members.py` (46 members of the installed plugin, 6 of them changed: the changelog, a document, and the two Pi Web patches with their metadata), the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode); for the installer inputs that the unit order and the second review changed (`5aa627a`: six rows, no package; `members.py` found no member changed); and after the last change to this file.

**The controller's `release COMMIT`** at `053f8c5` and at `ec00bb8`, in a clean clone made under `umask 022` under `env -i`: the identity checks pass and then it holds, exit status 1, with exactly

```
HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.20, the release that VERSION names: its title "Source authority of 0.2.19: who reviewed it, and what that does not cover" does not name 0.2.20; its "Accepted by the repository owner on 2026-12-17" sentence does not name 0.2.20. It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for 0.2.20, freeze again, and only then build the tag.
```

**The heads these runs were made at.** The matrix ran on `053f8c5`; the two commits after it change only this file, `docs/RELEASE-PREPARATION.md` (not bound by the pin chain) and the files that the pin chain recomputes. The owned suites and the release check ran again on the first of them, `ec00bb8` (above); a commit cannot hold the runs made on it, so those on the head that ends the series are given with the pull request. The doctor's run against the real package was made with the files of `a3201b7` (the later changes to the doctor and the step are above); the mutations ran on the text of the suite and of the patched function that the commits of the code carry.

**Not run.**
- **A real agy, a real host and its restart, a real browser, a Mac, Windows**, and a real Omnigent server.
- **The new unit order with the installed units on a host**: checked with transient units of the real systemd user manager that stand in for the two services (above).
- **The macOS package build**, the genuine Ubuntu acceptance, and the plugin's `tests/ui-installer.test.mjs` (above); Agent Connect's `verify-smart-tasks`, which needs the registry.
- Whether systemd passes a restart of `pi-web.service` by `Restart=on-failure` on to the connection service (`PartOf=`): the order was checked at a start only.
- An interpreter that ships no `.pyc` of its standard library: the `-B` of every patch is checked by the flags its interpreter reports, not by a run on such an interpreter.
- The other items of "Not run" of the earlier rounds stand as they are.

**Open.**
1. `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` is still the review page of 0.2.19 and has to be written for 0.2.20 at release time (`docs/RELEASE-PREPARATION.md` has the checklist); until then the one test of the authority suite fails on purpose and the release check holds with the text above.
2. The minor findings of the earlier reviews that `docs/RELEASE-PREPARATION.md` lists under "What this release does not change" stay open, and F9 of the second review of this release (the manual live probe of the shared runtime) is left for its next version.
3. Item 3 of the open items of "Review round 4 of 0.2.19" and item 8 of those of "Integration of review round 4 of 0.2.19" say that test fixtures and one pinned comment still carry names of the maintainers' own services. This release changed them (`tests/litellm.sh`, `tests/test_omnigent_model_options_patch.py`, `rootfs/bin/pi-agent-litellm`, the records in this file and the first comment line of `vendor/omnigent-requirements.lock`); those sections are the records of their round and stay as they were written.
4. `pa_unit_exec` (`lib/common.sh`), from before this release: an install location with both a blank and a `$` gives units whose commands name no file, and a `%` in a location without a blank is read as a specifier (`docs/RELEASE-PREPARATION.md`, "What this release does not change").
5. Every line of this section, like the code it tests and the documents it describes, was written and run by AI agents; no person has reviewed any of it.
