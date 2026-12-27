# Source authority of 0.2.27: review of the bundled Agent Connect and Omnigent plugin that end Pi Web's dependency warning

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `3ed18f4f850b9e421c91d1be05ae026d1fa8884a`

Accepted by the repository owner on 2026-12-27 for native 0.2.27 only,
on the basis of the non-author AI reviews of the source named above in
pull request 40, knowing that no person reviewed the source. The owner
gave this acceptance in writing on 2026-12-27 (Taipei): by deciding that
the Agent Connect warning shown in every new Pi Web chat is fixed at the
source, and, after the non-author reviews of the commit above had passed,
by answering in the same session "I accept 0.2.27, and authorize you to
write the acceptance on my behalf and publish it". The agent wrote this
sentence on the owner's behalf; an AI agent wrote it and no person
reviewed it. The acceptance before the tag is the genuine owned Ubuntu CI
run on the pull request head in place of a throwaway Ubuntu host; the
warning was checked with the Pi SDK 1.11 resource loader, not in a new
chat of a running Pi Web, and a real Mac, WSL2 and an Ubuntu desktop
session were not tried. The owner authorized merge and publication only
if existing policy permits them and every necessary check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.

## Scope and release requirements

The starting point is v0.2.26. The following requirements are carried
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

The source lock covers the same 70 installer inputs as 0.2.26; the rows of
`VERSION`, `lib/pins.sh`, `candidate-packages/manifest.json` and the four
`rootfs/bin/omnigent-plugin-*-patch.mjs` moved with their bytes, and the
rows of the two replaced archives name the new files. Its plugin identity
(`pluginSha256`) and the expected installed Linux plugin members follow the
new Omnigent plugin archive. The component freeze covers the same files as
for 0.2.26; the rows that moved are listed by the pin chain's
recomputation in `docs/TESTING.md`. Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

**Agent Connect 0.1.33-antigravity.0 -> 0.1.34-antigravity.0.** Pi SDK 1.11's
resource loader (Pi Web 0.25.0) warns, in every new conversation, about an
extension package that lists a package the host provides under
`dependencies` ("Host-provided extension packages must be declared in
peerDependencies with a "*" range, not dependencies:
@earendil-works/pi-coding-agent"). 0.1.34-antigravity.0 lists
`@earendil-works/pi-coding-agent` only under `peerDependencies` (`"*"`) and
`devDependencies`; a new `src/host-sdk.mjs` finds the host's SDK when a plain
import finds none. In the kit the plugins' `node_modules` is a link to Pi
Web's, so the plain import finds Pi Web's SDK, as before. Its host patch
(`32bc3ffd...`) and runtime lock (`650ff475...`) are unchanged.

**Omnigent plugin 0.3.50-antigravity.0 -> 0.3.51-antigravity.0**, the
pairing only: the combined adapter's metadata names Agent Connect
0.1.34-antigravity.0 and its archive; `combined.adapter.patch`
(`56e35da1...`) and `adapter.patch` are byte for byte those of 0.3.50, and
no plugin source file changed, so the four install-time plugin patches
apply as before (their version lists add 0.3.51-antigravity.0).

Both archives were packed from the squash merges on their `main` with `git
archive` and `npm pack --ignore-scripts` under `umask 022`, twice, with the
same bytes (docs/RELEASE-PREPARATION.md, 0.2.27).

**Tests.** `tests/artifact-manifest.test.mjs` gains a check that no vendored
package lists one of the SDK's host-provided packages under its
dependencies and that a Pi extension declares a Pi SDK peer; against the
archives of v0.2.26 it fails on Agent Connect 0.1.33-antigravity.0. The
paired-archive test, `tests/plugin-patch-coverage.mjs` (0.3.50 read from
v0.2.26) and the plugin identity of the owned driver follow. See
`docs/TESTING.md` for the checks of this tree.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.34-antigravity.0 | `a82d0eab36793855b80dbcc444548f67f76f7082` (PR #38, squash-merged) | `bc8c5b5a5be8fbe34709f827afb26f3d6630e1fd37df018a6ee7ec05750f17c6` |
| Omnigent plugin | 0.3.51-antigravity.0 | `d0a69190d89388526d18142b1af119bdf73528de` (PR #49, squash-merged) | `91230ff0f675ad1ca4769561c160edb6fb641dfe5b2e7edf330939523a95c195` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

The shared runtime is unchanged from 0.2.26. The official Runtime releases
are not bundled; `lib/shared-releases.json` names them, unchanged.

## Known limits

Not run: a Mac, WSL2, a user's machine, a real upgrade from 0.2.26 on a host
and the way back to it, and a new conversation in a running Pi Web of this
kit with the new plugins (Pi SDK 1.11's loader was run on both archives
laid out as the `wire` stage does, without a Pi Web server: no warning;
the archives of v0.2.26 the same way: the warning). The two archives are not released
separately; they are bound by the sha256 in `lib/pins.sh` and
`candidate-packages/manifest.json`.

The limitations recorded in the section “Known limits” of this page at tag
v0.2.26 continue to apply. That record can be read with
`git show v0.2.26:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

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
