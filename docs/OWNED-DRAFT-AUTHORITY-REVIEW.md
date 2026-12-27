# Source authority of 0.2.28: review of the Windows tray for Pi Agent on WSL2 (with the macOS menu-bar app of the same release)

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

The source lock covers the same 70 installer inputs as 0.2.27; only the
row of `VERSION` moved with its bytes. Its plugin identity (`pluginSha256`)
and the expected installed Linux plugin members are unchanged (no bundled
archive changed). The component freeze covers the same files as for
0.2.27; the rows that moved are listed by the pin chain's recomputation in
`docs/TESTING.md`. The Windows tray (`windows/tray/`), its workflow
(`.github/workflows/windows-tray.yml`, `.github/windows-tray/`,
`.github/e2e-newchat/`) and `docs/WSL2.md` are not installer inputs and not
in the component freeze: the review covers them as source of this release.
Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

This page describes the Windows part. The macOS menu-bar app is a separate
pull request of the same release; when both are on one head, this page
describes both before the owner's acceptance.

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
`windows-latest` (target framework read back), then on `windows-2025` with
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

Unchanged from 0.2.27: Agent Connect 0.1.34-antigravity.0
(`bc8c5b5a5be8fbe34709f827afb26f3d6630e1fd37df018a6ee7ec05750f17c6`),
Omnigent plugin 0.3.51-antigravity.0
(`91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195`),
shared runtime 0.1.7-antigravity.1
(`103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61`).

## Known limits

Not run: a real Windows 10 or 11 PC, the tray menu clicked by a person
(the self-test calls the same code without the dialogs; the pictures show
it drawn on a runner's desktop), SmartScreen, Start at Login across a real
sign-in or restart, sleep and resume, ARM64, a real Claude Code or Codex
login through the localhost callback. The exe is not code-signed, and
`release.yml` does not build or attach it.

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
