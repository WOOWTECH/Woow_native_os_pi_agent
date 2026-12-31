# Source authority of 0.2.30: review of Pi Web 0.26.1 with the kit's combined adapter

**No person has reviewed the source changes in this release.**

## Review record

Not complete at this commit: the recorded classification is still `DRAFT_SOURCE_ONLY`.

## Owner acceptance: placeholder

**OWNER ACCEPTANCE REQUIRED BEFORE TAG.** This section is a placeholder
written by the integrator. It is not an acceptance and no one has accepted
0.2.30. The repository owner agreed on 2026-12-30 that the upgrade to Pi
Web 0.26.1 is prepared in branches and pull requests; merging, publishing
and production were left to be asked separately, so that agreement is not
an acceptance of this source. After 0.2.29 (pull request 49) is released
and the non-author reviews of the final pull request head have passed, the
repository owner, or someone the owner names in writing, replaces the
review record above with the last reviewed commit and the owner's
acceptance sentence for native 0.2.30, sets the classification to
`AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY` and freezes again (below). Until
then the owned Ubuntu target and `release` refuse this source, and the
authority test of the review page fails on purpose.

## Scope and release requirements

The starting point is v0.2.29 (pull request 49; this release is stacked on
it). The following requirements are carried forward verbatim from v0.2.27.
All three apply to this release.

1. AI reviewers that did not write the change review the whole difference from `main`. Every confirmed finding is fixed,
   or listed under "Known limits" below.
2. The local suites and every CI check pass on the exact commit, the owned Ubuntu run included. `macos-installer.yml`
   and `owned-ubuntu-acceptance.yml` start neither for a push to `main` nor for a tag, so that commit is the last one of
   the pull request, and the commit that gets the tag has to have the same tree: compare `git rev-parse 'COMMIT^{tree}'`,
   no program does it. The prebuilt trees pass `tests/pi-web-preview-live.mjs`. agy is exercised on real hosts.
3. The owner accepts the release knowing that no person has reviewed the source.

No acceptance for a previous release transfers. The tests described
below are limited to isolated processes and temporary installs.

The source lock covers 74 installer inputs: the 73 of 0.2.29 and
`rootfs/pi-web/combined-0.26.1.adapter.patch`; the rows that moved with
their bytes are listed by the pin chain's recomputation in
`docs/TESTING.md`. The plugin identity (`pluginSha256`) and the expected
installed Linux plugin members are unchanged (no bundled archive changed).
The component freeze covers the same 38 files as for 0.2.29. Any change
after the last review, outside this page and the four generated review
files allowed by the controller, requires another review. The controller
rejects draft authority before running the owned target or building a tag.

## Changes and evidence

**Pi Web 0.26.1** (`lib/pins.sh`): upstream `5e5d582f` (the commit of the
annotated tag `v0.26.1`), Next 16.5.1, Pi SDK 1.12.0, from 0.25.0
(`167d493f`).

**The combined adapter made again on 0.26.1**
(`rootfs/pi-web/combined-0.26.1.adapter.patch`, `PIN_PIWEB_ADAPTER_PATCH`,
`e541327e...`): the plugin's adapter (`56e35da1...`, made for 0.25.0) is
still checked in the fetch stage but no longer applied; `install.sh`
applies the kit's copy after checking its sha256, and the prebuilt
artifact's receipt records it (`scripts/build-piweb-artifact.sh`,
`lib/artifact-manifest.mjs`; `install.sh` verifies a prebuilt tree against
`PIN_PIWEB_ADAPTER_SHA256`). Only `lib/request-security.ts` (upstream's
#2328 same-site refusal kept; an empty or malformed `Origin` refused;
with `PI_WEB_LOOPBACK_HOSTS_ONLY=1`, which the start sets with access
off, only loopback Hosts),
`components/AppShell.tsx`, `app/settings.css`, `package.json` and
`package-lock.json` differ from the plugin's copy. The AI 帳號 patch
applies on top unchanged (`d798b730...`).

**Preview mode** (upstream #2381): Pi Web 0.26.1 drops
`x-prerender-revalidate` in `bin/next-server.js`; the kit's start script
keeps rotating the preview-mode files at every start as a second guard.

**Tests.** `tests/piweb-same-origin-live.mjs` (new) and
`tests/pi-web-preview-live.mjs` (section E, the expectation of the live id
through the launcher reversed) run on the real 0.26.1 build in the
`ai-accounts` job of `deployment-ci.yml`; `tests/macos-installer.mjs`
checks the kit's adapter while `PIN_PIWEB_ADAPTER_PATCH` is set;
`tests/omnigent-apply-patches.sh` greps without `-q` under `pipefail`
(SIGPIPE). See `docs/TESTING.md` and `docs/RELEASE-PREPARATION.md`.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.34-antigravity.0 | `a82d0eab36793855b80dbcc444548f67f76f7082` (PR #38, squash-merged) | `bc8c5b5a5be8fbe34709f827afb26f3d6630e1fd37df018a6ee7ec05750f17c6` |
| Omnigent plugin | 0.3.51-antigravity.0 | `d0a69190d89388526d18142b1af119bdf73528de` (PR #49, squash-merged) | `91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

No bundled component changed from 0.2.29. The official Runtime releases
are not bundled; `lib/shared-releases.json` names them, unchanged.

## Known limits

Not run: Pi Web 0.26.1 of this kit on a person's Mac, Ubuntu desktop or
Windows PC (CI builds and installs it on GitHub's macOS, Ubuntu and
Windows WSL2 runners). The kit carries the combined adapter until an
Omnigent plugin release (planned 0.3.52) carries it; until then
`tests/macos-installer.mjs` does not require the plugin's adapter base to
be the pinned Pi Web. Whether Pi SDK 1.12 rewrites `data/settings.json` or
`data/models-store.json` on the way up was not checked; the way back to
0.2.29 keeps the copies of both from before the upgrade.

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
