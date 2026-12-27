# Source authority of 0.2.28: review of the macOS menu bar app (Pi Agent.app)

**No person has reviewed the source changes in this release.**

## Review record

Not complete at this commit: the recorded classification is still `DRAFT_SOURCE_ONLY`.

## Owner acceptance: placeholder

**OWNER ACCEPTANCE REQUIRED BEFORE TAG.** This section is a placeholder
written by the integrator. It is not an acceptance and no one has accepted
0.2.28. After the non-author reviews of the final pull request head, the
repository owner, or someone the owner names in writing, replaces the
review record above with the last reviewed commit and the owner's
acceptance sentence for native 0.2.28, sets the classification to
`AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and freezes again (below). Until
then the owned Ubuntu target and `release` refuse this source, and the
authority test of the review page fails on purpose.

0.2.28 has two parts, each in its own pull request so that they can be
reviewed apart: this macOS menu bar app, and the Windows tray. They ship
together as 0.2.28; the one merged second takes the other's changes to
this page, `VERSION` and the pin chain, and is frozen again.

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
moved with their bytes. The app's
sources (`macos/tray/`), its build script and its tests are not installer
inputs: `install.sh` does not install the app, the pkg does. Its plugin
identity (`pluginSha256`) and the expected installed Linux plugin members
are unchanged (no bundled archive changed). The component freeze covers the
same files as for 0.2.27; the rows that moved (among them
`.github/workflows/macos-installer.yml`, `scripts/build-macos-pkg.sh` and
`tests/build-macos-pkg.sh`) are listed by the pin chain's recomputation in
`docs/TESTING.md`. Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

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
autostart` names the app.

**Tests.** `tests/macos-tray.sh` (new): the strings tables, the absence of
upstream's updater and server code, and the app against a stand-in
`pi-agent` (the exact commands of each menu item, the password on stdin
only, the environment not handed on, one instance). `tests/macos-tray-live.sh`
(new) and the job "Menu bar app" of `macos-installer.yml`, arm64 and x64:
the app in `/Applications` against a real install of the checkout, every
menu item through its `--selftest` with the commands written down outside
the app, Pi Web over 127.0.0.1 and from the network side, menu
screenshots, Quit leaves Pi Web running, then two new chats in Pi Web
without the dependency warning (`.github/e2e-newchat`, copied from the
0.2.27 acceptance draft). `tests/build-macos-pkg.sh` checks the app in the
pkg. See `docs/TESTING.md` for the checks of this tree.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.34-antigravity.0 | `a82d0eab36793855b80dbcc444548f67f76f7082` (PR #38, squash-merged) | `bc8c5b5a5be8fbe34709f827afb26f3d6630e1fd37df018a6ee7ec05750f17c6` |
| Omnigent plugin | 0.3.51-antigravity.0 | `d0a69190d89388526d18142b1af119bdf73528de` (PR #49, squash-merged) | `91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

No bundled component changed from 0.2.27. The official Runtime releases
are not bundled; `lib/shared-releases.json` names them, unchanged.

## Known limits

Not run: a Mac of a person, with the menu clicked by mouse (CI chooses the
same items through the app's `--selftest`; the dialogs are scripted
there), a Developer ID signed and notarized app (the app is ad-hoc signed;
the signing Mac's secrets are not available to CI), Gatekeeper on another
Mac, and "Open This Menu at Login" as a requirement (SMAppService's answer
on the GitHub runner is recorded, not required). The app is installed only
by the pkg; an install made with `./install.sh` has no app.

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
