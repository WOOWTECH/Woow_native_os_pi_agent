# Source authority of 0.2.29: review of access from other devices behind tailscale serve, the honest remote status and the GNOME tray icon box

**No person has reviewed the source changes in this release.**

## Review record

Not complete at this commit: the recorded classification is still `DRAFT_SOURCE_ONLY`.

## Owner acceptance: placeholder

**OWNER ACCEPTANCE REQUIRED BEFORE TAG.** This section is a placeholder
written by the integrator. It is not an acceptance and no one has accepted
0.2.29. The repository owner agreed on 2026-12-30 that the work is prepared
in branches and pull requests; merging, publishing and production were
left to be asked separately, so that agreement is not an acceptance of this
source. After the test on a real Mac and the non-author reviews of the
whole difference from `main` have passed, the repository owner, or someone
the owner names in writing, replaces the review record above with the last
reviewed commit and the owner's acceptance sentence for native 0.2.29,
sets the classification to `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and
freezes again (below). Until then the owned Ubuntu target and `release`
refuse this source, and the authority test of the review page fails on
purpose.

## Scope and release requirements

The starting point is v0.2.28. The following requirements are carried
forward verbatim from v0.2.27. All three apply to this release.

1. AI reviewers that did not write the change review the whole difference from `main`. Every confirmed finding is fixed,
   or listed under "Known limits" below.
2. The local suites and every CI check pass on the exact commit, the owned Ubuntu run included. `macos-installer.yml`
   and `owned-ubuntu-acceptance.yml` start neither for a push to `main` nor for a tag, so that commit is the last one of
   the pull request, and the commit that gets the tag has to have the same tree: compare `git rev-parse 'COMMIT^{tree}'`,
   no program does it. The prebuilt trees pass `tests/pi-web-preview-live.mjs`. agy is exercised on real hosts.
3. The owner accepts the release knowing that no person has reviewed the source.

No acceptance for a previous release transfers. The tests described
below are limited to isolated processes and temporary installs.

The source lock covers the same 73 installer inputs as 0.2.28; the rows
of `VERSION`, `rootfs/bin/pi-agent`, `rootfs/bin/pi-agent-settings.sh` and
`rootfs/bin/pi-web-start.sh` moved with their bytes and are listed by the
pin chain's recomputation in `docs/TESTING.md`. The plugin identity
(`pluginSha256`) and the expected installed Linux plugin members are
unchanged (no bundled archive changed). The component freeze covers the
same 38 files as for 0.2.28. The tests added for this release
(`tests/remote-access-live.mjs`, `tests/test_ubuntu_tray_gnome_icon.py`)
and `docs/DESKTOP-CONTROLS.md` are not in the component freeze: the review
covers them as source of this release. Any change after the last review,
outside this page and the four generated review files allowed by the
controller, requires another review. The controller rejects draft
authority before running the owned target or building a tag.

## Changes and evidence

**The remote fallback keeps the password** (`rootfs/bin/pi-web-start.sh`).
With access from other devices on, when another program holds Pi Web's
port on a network address only (`tailscale serve` of the same port on the
tailnet address, found on a real Mac on 2026-12-28), the start falls back
to `127.0.0.1` as in 0.2.28 and now keeps the password of `pi-agent
remote`. `tailscale serve` forwards the tailnet to `127.0.0.1:PORT`, so
0.2.28 handed Pi Web to the tailnet without a password while access was on
with one. The other fallbacks are unchanged. Evidence: section D of
`tests/desktop-controls.sh`; `tests/macos-tray-live.sh` 1b on the macOS
runners (401 without and 200 with the password behind a holder of the
port).

**`pi-agent remote status` says what runs** (`rootfs/bin/pi-agent`,
`rootfs/bin/pi-agent-settings.sh`): the listeners of Pi Web's port from
`/proc/net/tcp` and `tcp6` on Linux and WSL2, `netstat -an -p tcp` (else
`lsof`) on a Mac, never a network connection; `Pi Web now: ...` and
`other devices open: http://IP:PORT` only while Pi Web listens on every
interface; another program on another address of the port named with a
WARN, also by `pi-agent remote on` before anything is restarted. Evidence:
section K of `tests/desktop-controls.sh` (real listeners on `127.0.0.1`
and `127.0.0.2`, a stand-in macOS `netstat`).

**The tailnet name with access on** (pull request 50, merged into pull
request 49 on the repository owner's decision of 2026-12-30). Pi Web 0.25
(`proxy.ts`, `lib/request-security.ts`) refuses a Host name it was not
given with 403 "Untrusted request" before the password check, and
`tailscale serve` keeps the tailnet device's Host. With access on, the
start appends this machine's MagicDNS name (`Self.DNSName` of `tailscale
status --json`, validated as a plain DNS name, read only, 5 s at most,
never on WSL2) to `PI_WEB_ALLOWED_HOSTS`. With access off nothing is
added, a `PI_WEB_ALLOWED_HOSTS` from the service environment is dropped
with a log line, and the ts.net name keeps getting 403. Evidence: the
reproduction before the fix (deployment-ci run 52532298186: a ts.net Host
403 with access on and off) and after it (`tests/remote-access-live.mjs`
on the real Pi Web in the `ai-accounts` job: 307 / 401 / 200 with access
on, 403 with access off); `tests/macos-tray-live.sh` 1b with a stand-in at
the Tailscale app's CLI path; the tailnet-name cases of
`tests/desktop-controls.sh` with a stand-in `tailscale`.

**Access off and `tailscale serve` on the same port: a WARN.** Pi Web lets
every IP literal through its Host check and the kit does not patch Pi Web.
The start, `pi-agent remote status` and `pi-agent remote off` print a WARN
for each such address with the ways to end the serve (`tailscale serve
reset`, or the form it was made with plus `off`) or to turn access on.
Pi Agent never changes a tailscale setting.

**The GNOME live job of the Ubuntu tray** (`tests/ubuntu-tray-gnome-live.py`,
`.github/workflows/ubuntu-tray.yml`, `tests/ubuntu-tray.sh`): one bounding
box of every changed top-bar pixel spanned the notification dot to the
icon and the click missed (run 52212583827). Changed columns now form
areas, an area wider than three times its height is cut to its right end,
and a menu that does not open is looked for again at another area.
`tests/test_ubuntu_tray_gnome_icon.py` (new, 10 tests) holds it. Test
only; `linux/tray/` is unchanged.

**The commit that makes it 0.2.29** changes `VERSION`, the documents
(`README.md`, `docs/RELEASE-PREPARATION.md`, `docs/TESTING.md`, this page)
and the pin chain only.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.34-antigravity.0 | `a82d0eab36793855b80dbcc444548f67f76f7082` (PR #38, squash-merged) | `bc8c5b5a5be8fbe34709f827afb26f3d6630e1fd37df018a6ee7ec05750f17c6` |
| Omnigent plugin | 0.3.51-antigravity.0 | `d0a69190d89388526d18142b1af119bdf73528de` (PR #49, squash-merged) | `91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

No bundled component changed from 0.2.28. The official Runtime releases
are not bundled; `lib/shared-releases.json` names them, unchanged.

## Known limits

With access off, a `tailscale serve` of Pi Web's port on the tailnet
address hands Pi Web out without a password to a tailnet device that names
the tailnet IP address in the URL (Pi Web trusts every IP literal as a
Host). This is so since 0.2.28; 0.2.29 warns about it and does not block
it. A ts.net name gets 403 in that case. With access on and the tailnet
name not found (no `tailscale` on `PATH` or in the Mac app, not logged in,
a timeout), the ts.net name gets 403 and the WARN says so.

Not run: a real Windows 10 or 11 PC (the tray is unchanged from 0.2.28;
`remote status` on WSL2 is tested in CI only). The Ubuntu tray's GNOME
icon box is tested on GNOME Shell 46 under Xvfb in CI, not on a person's
desktop. The tailnet checks on a real Mac are those of the Mac runbook of
this release; their result is written in the owner's acceptance, not
here.

The limitations recorded in the section “Known limits” of this page at tag
v0.2.28 continue to apply. That record can be read with
`git show v0.2.28:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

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
