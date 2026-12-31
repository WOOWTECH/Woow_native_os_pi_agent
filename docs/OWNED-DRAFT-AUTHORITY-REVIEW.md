# Source authority of 0.2.30: review of Pi Web 0.26.1 with Omnigent plugin 0.3.53 and Agent Connect 0.1.35 (draft packages)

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

The source lock covers 73 installer inputs, as for 0.2.29 (the kit's
own adapter row of the earlier 0.2.30 drafts is gone again, and the two
plugin archive rows name the new archives); the rows that moved with
their bytes are listed by the pin chain's recomputation in
`docs/TESTING.md`. The plugin identity (`pluginSha256`, now
`3b56a010...`) and the expected installed Linux plugin members follow the
Omnigent plugin 0.3.53 archive (46 members, 10 changed: the documents,
`package.json`, the Pi Web adapters and their metadata, `bin/install-ui.mjs`
and `src/ui-retention.mjs`). The component freeze covers the same 38 files
as for 0.2.29. Any change
after the last review, outside this page and the four generated review
files allowed by the controller, requires another review. The controller
rejects draft authority before running the owned target or building a tag.

## Changes and evidence

**Pi Web 0.26.1** (`lib/pins.sh`): upstream `5e5d582f` (the commit of the
annotated tag `v0.26.1`), Next 16.5.1, Pi SDK 1.12.0, from 0.25.0
(`167d493f`).

**The combined adapter is the plugin's, made on 0.26.1**
(`PIN_OMNIGENT_UI_SHA256 = ed65858e...`, Omnigent plugin
`0.3.53-antigravity.0`): the kit's own copy of the earlier drafts
(`rootfs/pi-web/combined-0.26.1.adapter.patch`, `PIN_PIWEB_ADAPTER_PATCH`)
is removed. The fetch stage checks the plugin's adapter, the `piweb` stage
applies it, and the prebuilt artifact's receipt records it
(`scripts/build-piweb-artifact.sh`, `lib/artifact-manifest.mjs`), as up to
0.2.29. It was made from the kit's copy, so `lib/request-security.ts`
keeps upstream's #2328 same-site refusal and refuses an empty or
malformed `Origin`, and the overrides name ws 8.23.4. Two differences from
the kit's copy: no Omnigent hint under the home page's "Get started"
(plugin 0.3.52), and the opt-in loopback rule of pull request 53
(`PI_WEB_LOOPBACK_HOSTS_ONLY=1`), off unless that variable is 1; on this
branch (pull request 53) the start sets it with access off, so only
loopback Hosts pass then. The AI 帳號 patch applies on
top unchanged (`d798b730...`).

**ws 8.23.4** (four high-severity advisories of 2026-12-30/31 for ws
8.0.0-8.23.3): Pi Web's (client; was 8.23.1), the Paseo runtime's in
Agent Connect 0.1.35 (the daemon's WebSocket server on `127.0.0.1:6769`
and the relay; was 8.23.0 in 0.1.34, so the runtime revision moves to
`0.18.1-r1-379bf00e0178`), and the plugins' own (were 8.23.1).

**Preview mode** (upstream #2381): Pi Web 0.26.1 drops
`x-prerender-revalidate` in `bin/next-server.js`; the kit's start script
keeps rotating the preview-mode files at every start as a second guard.

**Tests.** `tests/piweb-same-origin-live.mjs` (new) and
`tests/pi-web-preview-live.mjs` (section E, the expectation of the live id
through the launcher reversed) run on the real 0.26.1 build in the
`ai-accounts` job of `deployment-ci.yml`; `tests/macos-installer.mjs`
again requires the plugin's adapter base to be the pinned Pi Web;
`tests/artifact-manifest.test.mjs` checks the new Agent Connect runtime
revision and that no vendored lock or override names a ws below 8.23.4;
`tests/omnigent-apply-patches.sh` greps without `-q` under `pipefail`
(SIGPIPE). See `docs/TESTING.md` and `docs/RELEASE-PREPARATION.md`.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.35-antigravity.0 | `911ad26c6cc458c0541303ae2b048cda6807e2b6` (head of draft PR #39, **not merged**) | `22efd0268165b18a76296572f930367e12bc4b587586166e76b8343b86ac1cce` |
| Omnigent plugin | 0.3.53-antigravity.0 | `a02ab62242c0c0c3d66eb56e36eafffe95128b40` (head of draft PR #52, **not merged**) | `3b56a010ca0dd1a86b1266b3fe626a24f4b2efcb9b070e7ff9a9d16f3796b6af` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

Agent Connect and the Omnigent plugin changed from 0.2.29 (0.1.34 /
0.3.51). Both are DRAFT packages packed from unmerged pull request heads;
0.2.30 can only be released after #39 and #52 are merged and both are
packed again from `main`, which changes their archive hashes, source
commits and the pin chain once more. The official Runtime releases
are not bundled; `lib/shared-releases.json` names them, unchanged.

## Known limits

Not run: Pi Web 0.26.1 of this kit on a person's Mac, Ubuntu desktop or
Windows PC (CI builds and installs it on GitHub's macOS, Ubuntu and
Windows WSL2 runners). The two plugin packages are drafts (above). The
first start after the upgrade installs Agent Connect's new Paseo runtime
in the background; that was run on CI runners only. Whether Pi SDK 1.12 rewrites `data/settings.json` or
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
