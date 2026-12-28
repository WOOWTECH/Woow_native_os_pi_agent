# Source authority of 0.2.28: review of the macOS menu bar app (Pi Agent.app), the Windows tray for Pi Agent on WSL2 and the Ubuntu tray icon

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `2cd27024b4a56e8fb82622d0e982e344f1f4311e`

Accepted by the repository owner on 2026-12-28 for native 0.2.28 only,
on the basis of the non-author AI reviews of the source named above in
pull requests 42, 43, 47 and 48, combined on the 0.2.28 candidate of
pull request 44, knowing that no person reviewed the source. The owner
gave this acceptance in writing on 2026-12-28 (Taipei): after the
non-author reviews had passed and the test on the owner's Mac had been
run, by answering "同意" (agree) in the same session to the question
whether the agent should merge pull request 44, tag the release and
publish it, with the macOS pkg and the Windows tray exe unsigned. The
agent wrote this sentence on the owner's behalf; an AI agent wrote it and
no person reviewed it. On the owner's Mac the pkg upgrade, opening Pi
Web, restart, a port change, the update check, "Open This Menu at Login"
and quitting the menu while Pi Web keeps running passed; remote access
passed on another port, and failed on port 30141 because Tailscale Serve
held that port on the tailnet address; pull request 48 makes Pi Web fall
back to this Mac only in that case, tested in CI and not again on the
Mac. New chats there got no answer because that Mac's model key is
invalid; new chats were checked in CI with a mock model. The Ubuntu tray
icon was tested on a GNOME desktop in CI, not on a person's desktop. The
owner authorized merge and publication only if existing policy permits
them and every necessary check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.

0.2.28 has two parts that were built and reviewed apart, each in its own
pull request: the macOS menu bar app (pull request 42) and the Windows tray
(pull request 43). This page describes both, combined on one head (the
0.2.28 candidate); the two pull requests stay open as history until 0.2.28
ships. On that head the minor findings of the non-author review of the
macOS part were fixed (below); the candidate needs a non-author review of
its own before the owner's acceptance.

## Scope and release requirements

The starting point is v0.2.27. The following requirements are carried
forward verbatim from that tag. All three apply to this release.

1. AI reviewers that did not write the change review the whole difference from `main`. Every confirmed finding is fixed,
   or listed under "Known limits" below.
2. The local suites and every CI check pass on the exact commit, the owned Ubuntu run included. `macos-installer.yml`
   and `owned-ubuntu-acceptance.yml` start neither for a push to `main` nor for a tag, so that commit is the last one of
   the pull request, and the commit that gets the tag has to have the same tree: compare `git rev-parse 'COMMIT^{tree}'`,
   no program does it. The prebuilt trees pass `tests/pi-web-preview-live.mjs`. agy is exercised on real hosts.
3. The owner accepts the release knowing that no person has reviewed the source.

No acceptance for a previous release transfers. The tests described
below are limited to isolated processes and temporary installs.

The source lock covers the same 70 installer inputs as 0.2.27; the rows
of `VERSION` and `rootfs/bin/pi-agent` (the macOS restart waits for
launchd; the macOS answer of `pi-agent autostart` names the menu bar app)
moved with their bytes. The apps' sources (`macos/tray/`,
`windows/tray/`), their build scripts, workflows and tests are not
installer inputs: `install.sh` installs neither app (the macOS pkg installs
Pi Agent.app; the tray exe is put in place by the user). The plugin
identity (`pluginSha256`) and the expected installed Linux plugin members
are unchanged (no bundled archive changed). The component freeze covers the
same files as for 0.2.27; the rows that moved (among them
`.github/workflows/macos-installer.yml`, `scripts/build-macos-pkg.sh` and
`tests/build-macos-pkg.sh`) are listed by the pin chain's recomputation in
`docs/TESTING.md`. The Windows tray (`windows/tray/`), its workflow
(`.github/workflows/windows-tray.yml`, `.github/windows-tray/`),
`.github/e2e-newchat/`, `macos/tray/`, `docs/WSL2.md` and
`docs/MACOS-MENU-BAR-APP.md` are not in the component freeze: the review
covers them as source of this release. Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

### macOS: Pi Agent.app

**Pi Agent.app** (`macos/tray/*.swift`, new; docs/MACOS-MENU-BAR-APP.md):
the menu bar control of the install, forked from upstream pi-web's
`packaging/macos/launcher` at v0.25.0 (MIT, Copyright (c) 2026 agegr;
`macos/tray/THIRD_PARTY_NOTICES`, copied into the app). It starts nothing
of its own: every item that changes something runs the install's
`pi-agent` command (`open`, `restart` or `start`, `port N --restart`,
`remote password --stdin`, `remote on|off --restart`, `update-check
--json`), with a plain `PATH` and a short list of environment names (never
an inherited `PI_WEB_PASSWORD`, `PI_WEB_HOSTNAME`, `PI_WEB_PORT` or
`PI_CODING_AGENT_DIR`); the password reaches it on stdin only. Removed from
upstream: the payload copy, the server process and the self-updater
(including the `replaceItemAt` swap in `main.swift`). Start at login is
`SMAppService.mainApp`, for the app only. Bundle identifier
`io.woowtech.pi-agent.menu`, macOS 13 or later, English and Taiwan Chinese.
The status (`pi-agent url`, `pi-agent status`, the port probe, `lsof`) is
read on a queue of its own, never on the main thread: when the menu opens
(it opens at once with the last state and changes in place), every 30 s
and after each change, each command stopped after 5 s together with what it
started (its own process group: SIGTERM, then SIGKILL after 2 s), so a
`pi-agent` that hangs cannot freeze the menu or leave a hung program
behind; while a change runs, no status read is started. The CI hooks `--selftest`, `--snapshot`,
`--screenshot-menu` and `PI_AGENT_TRAY_CLI` stay in the shipped binary;
docs/MACOS-MENU-BAR-APP.md ("Test hooks in the shipped app") says why that
gives nobody more than running `pi-agent` as the same user.

**Build and package**: `scripts/build-macos-tray.sh` (new) builds the app
with `swiftc` and an ad-hoc signature. `scripts/build-macos-pkg.sh` builds
it into `/Applications` next to `Pi Agent.command`, marks it not
relocatable, signs it with `--sign-app` together with tmux, and allows
exactly tmux and the app's binary as Mach-O files.

**`rootfs/bin/pi-agent`**: on macOS `restart` stops (a job that is not
loaded is fine), waits up to 30 s until launchd no longer knows the label,
then starts. Before, a bootstrap right after `launchctl bootout` failed
with "Bootstrap failed: 5: Input/output error" and Pi Web stayed stopped
(found by the menu's Restart in CI); every `--restart` of `pi-agent port`
and `pi-agent remote` goes through it. The macOS answer of `pi-agent
autostart` names the app. `pi-agent status` on macOS prints only the
`launchctl list` line whose label is exactly the install's (a prefix match
also printed `io.woowtech.pi-agent.session-home` and the app's
`application.io.woowtech.pi-agent.menu.*` lines instead of "not loaded").

**Tests.** `tests/macos-tray.sh` (new): the strings tables, the absence of
upstream's updater and server code, and the app against a stand-in
`pi-agent` (the exact commands of each menu item, the password on stdin
only, the environment not handed on, one instance, a `pi-agent` whose
`url` and `status` hang). `tests/macos-launchd-restart.sh` (new): `pi-agent
restart` on the ephemeral launchd path (bootstrap / bootout, where
"Bootstrap failed: 5" was seen). `tests/macos-tray-live.sh` (new) and the
job "Menu bar app" of `macos-installer.yml`, arm64 and x64: the app in
`/Applications` against a real install of the checkout, every menu item
through its `--selftest` with the commands written down outside the app,
the menu opened without waiting on the main thread, Pi Web over 127.0.0.1
and from the network side, menu screenshots and one after Open Pi Web once
the browser shows the page drawn, Quit leaves Pi Web running, then two new chats
in Pi Web without the dependency warning (`.github/e2e-newchat`, copied
from the 0.2.27 acceptance draft). Section J of `tests/desktop-controls.sh`
checks `pi-agent status` and both restart paths against a stand-in
launchctl; `tests/build-macos-pkg.sh` checks the app in the pkg. See
`docs/TESTING.md` for the checks of this tree.

### Windows (WSL2): Pi Agent Tray.exe

**`Pi Agent Tray.exe`** (`windows/tray/`, new), C# 7.3 for .NET Framework
4.8, forked from upstream Pi Web's Windows launcher at v0.25.0 (`167d493`,
MIT; `windows/tray/THIRD_PARTY_NOTICES.md`). It runs no Pi Web of its own
and replaces nothing: upstream's bundled Node and Pi Web, its ownership of
the server process, its DPAPI remote-access password and network switch,
and the download of upstream's zip are gone. It holds one `wsl.exe -d
<distro> --exec /usr/bin/sleep infinity` in a kill-on-close Job Object that
only the tray holds (created suspended and put in the job before it runs;
started again with a back-off when it ends, and then the tray runs
`pi-agent start` if Pi Web does not come back by itself), and runs every
action through the kit's own `pi-agent` inside WSL (`url`, `start`,
`stop`, `restart`, `port <N> --restart` after a Windows-side port check,
`remote status`, `update-check --json`, the journal). The status and the
port are read again every 30 s, when the menu opens and before Open, so a
stop or a port change made in a WSL terminal shows. Access from other
devices is shown as not available on WSL2 and is never a switch (the kit
refuses it there). Start at Login is the tray's own value in the user's Run
key. `--selftest` and `--screenshots` exist for CI.

**CI** (`.github/workflows/windows-tray.yml`, new): the exe built on
`windows-latest` (target framework read back, built a second time from
another folder and compared byte for byte), then on `windows-2025` with
WSL 2 Ubuntu 24.04 and this commit's kit installed inside WSL: the
self-test of every action and of a stop, a start and a port change made
outside the tray, pictures of the menu and the dialogs, the running tray's
status read following such changes, the keepalive (the idle distribution
stops without the tray; it stays Running with it; it comes back after
`wsl --shutdown` with autostart off and the tray starts Pi Web; it is
released when the tray is killed), a second tray, and two new chats from a
Windows browser at
the tray's address with no dependency warning (scripts copied unchanged from
the draft acceptance pull request #41). **Docs**: `docs/WSL2.md` (new),
README, release notes, `docs/TESTING.md`.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.34-antigravity.0 | `a82d0eab36793855b80dbcc444548f67f76f7082` (PR #38, squash-merged) | `bc8c5b5a5be8fbe34709f827afb26f3d6630e1fd37df018a6ee7ec05750f17c6` |
| Omnigent plugin | 0.3.51-antigravity.0 | `d0a69190d89388526d18142b1af119bdf73528de` (PR #49, squash-merged) | `91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

No bundled component changed from 0.2.27. The official Runtime releases
are not bundled; `lib/shared-releases.json` names them, unchanged.

## Known limits

macOS. Not run: a Mac of a person, with the menu clicked by mouse (CI chooses the
same items through the app's `--selftest`; the dialogs are scripted
there), a Developer ID signed and notarized app (the app is ad-hoc signed;
the signing Mac's secrets are not available to CI), Gatekeeper on another
Mac, and "Open This Menu at Login" as a requirement (SMAppService's answer
on the GitHub runner is recorded, not required). The app is installed only
by the pkg; an install made with `./install.sh` has no app.

Windows. Not run: a real Windows 10 or 11 PC, the tray menu clicked by a person
(the self-test calls the same code without the dialogs; the pictures show
it drawn on a runner's desktop), SmartScreen, Start at Login across a real
sign-in or restart, sleep and resume, ARM64, a real Claude Code or Codex
login through the localhost OAuth callback; the repository owner decided on
2026-12-27 that 0.2.28 ships without these tests on a real PC. The exe is
not code-signed: the owner decided the same day that 0.2.28 ships it
unsigned, with SmartScreen's "More info" then "Run anyway" in the docs.
`release.yml` does not build or attach it; the exe of `windows-tray.yml`
is reproducible (built twice, the second time from another folder without
`.git`, the same SHA-256).

The limitations recorded in the section “Known limits” of this page at tag
v0.2.27 continue to apply. That record can be read with
`git show v0.2.27:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

## For a person who reviews it later

Compare the previous tag with the last reviewed commit above. In a clean
full checkout made with `umask 022`, run the authority suite and the
release controller. Compare the actual PR head and tree with the identity
and receipt collected by owned Ubuntu. Check its completion, teardown and
private-root flags. Check the two Mac receipts and the trial build and the
tag separately. For each platform use its Pi Web tree and check the AI 帳號
routes and the live preview. Match the public files against the tag run's
own `release-assets.json`.

## Freezing again

Only this page and the four review files may differ from the reviewed
commit. Regenerate the component rows and their canonical digest, the
deterministic source archive and the handoff, then refresh the controller
lock. Leave the installer lock intact. Rebuild and compare every file
and mode. A change outside the five files requires a fresh review.

Run `python3 -B tests/test_owned_ci_authority.py` and
`/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release HEAD_SHA`
with the full commit ID in place of `HEAD_SHA`. Keep the reviewed commit
in the history with a merge commit. Check that its tree equals the
tested PR tree and that the controller accepts the merge before tagging.
