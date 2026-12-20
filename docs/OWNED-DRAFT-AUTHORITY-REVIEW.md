# Source authority of 0.2.21: review of the paired semver update

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `4d4fd0eb5aa9d31223fb33568870d6951f3db798`

Accepted by the repository owner on 2026-12-20 for native 0.2.21 only,
on the basis of two non-author AI reviews of the source named above in
pull request 32, knowing that no person reviewed the source. The owner
authorized merge and publication only if existing policy permits them
and every necessary check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.
It records the review method. The release still depends on verification
of the final commit, including the owned Ubuntu receipt, both Mac installs
and the three packaged trees. A branch build never publishes a release.

| Native source | Reviewers | Scope | Findings and disposition |
|---|---|---|---|
| Initial integration through `c93526a` | Two non-author AI reviewers across the round | Native changes, paired archive identities, Pi Web resolution, installation instructions and frozen inputs | The version checker could resolve a different copy and five install examples selected the old release. Both were corrected by this commit. A check of the frozen inputs then found the missing preview script, a stale file count and an inaccurate description of SDK import timing. |
| `4d4fd0e` | Two non-author AI reviewers | Difference from the release base, including the updated tests, documents and regenerated source archive | The preview script and its required role are present. The 38-file count and the explanation of postinstall timing match the implementation. Both reviewers checked the fixes. |

On the reviewed commit the artifact suite passed all 36 tests from
the 50 installer inputs and 38 source files alone. The Mac installation
jobs, upgrade rehearsal and three-platform trial build passed. The
draft review page left one of 78 authority tests failing. Owned Ubuntu
stopped in preparation before any target ran. Those draft runs do not
count as the final checks. The results on the commit containing this
record and on the tag belong to their respective workflow runs.

## Scope and release requirements

The starting point is v0.2.20. The following requirements are carried
forward verbatim from that tag. All three apply to this release.

1. AI reviewers that did not write the change review the whole difference from `main`. Every confirmed finding is fixed,
   or listed under "Known limits" below.
2. The local suites and every CI check pass on the exact commit, the owned Ubuntu run included. `macos-installer.yml`
   and `owned-ubuntu-acceptance.yml` start neither for a push to `main` nor for a tag, so that commit is the last one of
   the pull request, and the commit that gets the tag has to have the same tree: compare `git rev-parse 'COMMIT^{tree}'`,
   no program does it. The prebuilt trees pass `tests/pi-web-preview-live.mjs`. agy is exercised on real hosts.
3. The owner accepts the release knowing that no person has reviewed the source.

No acceptance for a previous release transfers. An ACP initialization
alone is insufficient evidence of usage on live user hosts. The tests
described below are limited to isolated processes and temporary installs.

The source lock covers 50 installer inputs. The component freeze covers
38 files, including both Pi Web helpers used by the artifact suite.
A second non-author review reproduced a missing live preview helper
when running the regression from the frozen inputs alone. The freeze
now includes it and the authority test checks for both helpers. The
release notes also clarify when a new process sees the repaired SDK.
Any change after the last review, outside this page and the four generated
review files allowed by the controller, requires another review. The
controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

Agent Connect `0.1.31-antigravity.0` supplies semver 7.8.6 directly. Its
installation hook replaces the SDK's private 7.8.5. When the SDK inherits
7.8.5, the hook installs a separate private copy and leaves the parent
alone. A non-author review reproduced an installation failure in that
layout and a gap in the packaged JavaScript comparison. The regression
suite now checks both layouts and compares file contents for the pinned
release. Reinstalling the same archive can cause npm to prune an extra
SDK dependency without running its hook again. For an inherited 7.8.5,
the plugin now places its copy under the SDK’s `dist/node_modules`. The
package manager and version checker both resolve that copy after a
repeat install with either default or legacy peer handling. Skipping lifecycle scripts skips that standalone repair.

The Omnigent plugin `0.3.47-antigravity.0` carries the combined Pi Web
adapter. This installation path works with scripts disabled. The kit
checks the package manager and version checker, module paths and range behavior
before preview and in the installation tests. The archive identities are
in `candidate-packages/manifest.json`. The shared runtime stays at
`0.1.7-antigravity.1`. See `docs/TESTING.md` for the reproducible checks.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.31-antigravity.0 | `860e7f51d2dbb6a958ef82a75017a63a1ec621a0` | `42669e9cf44e5ec32ddbcb2f7bef563458aac8a9d76050788ce7985d50740af0` |
| Omnigent plugin | 0.3.47-antigravity.0 | `93541880326fd62a89c0fd1eb9d9dec1d3bf1d44` | `b053d6393f782e7f6dce7b6077cae0577cd3b25118eeac88fe94461400910a11` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

Agent Connect PR 33 (`6a1e164`) and Omnigent plugin PR 44 (`1d6f616`)
passed their existing checks before squash merges. The trees of both
merged commits match the respective PR heads. These source packages are
bundled with the native kit. The shared runtime archive is unchanged.

A non-author read of the native changes found that the version checker
could resolve a different copy and that the installation examples still
selected the previous release. The checks now cover both importers and
reject a missing entry point or a different private copy. All five
installation references in the README now select this version.

## Known limits

The earlier development lock alone did not fix semver. This update
changes the installed code but leaves upstream SDK manifests intact.
The dependency listing can still report a mismatch. Existing hosts
retain their installed files until upgraded. Neither path updates a
separate installation of upstream Pi Web. These checks cover the external
semver module loaded by the SDK. The upstream CLI and RPC bundles also
contain inlined code, which this update does not replace or certify.

The isolated Linux check exercised the real agy 1.5.25 wrapper and
cold and warm ACP initialization at protocol version 1. The Mac suites
exercise the installed binary and check that an explicit update cannot
replace the pinned files. These tests do not establish a signed-in
session, provider response, model switch or live user workflow.
There was no acceptance on a user's Mac, Windows or WSL2, no reboot
exercise and no production admission. The other limitations recorded in
the section “Known limits” of this page at tag v0.2.20 continue to apply
except for the semver installation issue addressed here. That record can
be read with `git show v0.2.20:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

## For a person who reviews it later

Compare the previous tag with the last reviewed commit above. Check the
two component pull requests against the source commits and archives in
the table. In a clean full checkout made with `umask 022`, run the
authority suite and the release controller. Compare the actual PR head
and tree with the identity and receipt collected by owned Ubuntu.
Check its completion, teardown and private-root flags. Check the two
Mac receipts for the installed agy version, update protection and a
clean stop. Check the trial build and the tag separately. For each
platform use its Pi Web tree and check the SDK imports and live preview.
Match the public files against the tag run's own `release-assets.json`.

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
