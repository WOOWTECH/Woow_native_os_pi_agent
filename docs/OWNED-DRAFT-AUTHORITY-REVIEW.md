# Source authority of 0.2.21: review of the paired semver update

**No person has reviewed the source changes in this release.**

## Review record

Not complete at this commit: the recorded classification is still `DRAFT_SOURCE_ONLY`.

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

The real agy check covered initialization only. It does not establish a
signed-in session, provider response, model switch or live user workflow.
There was no acceptance on a user's Mac, Windows or WSL2, no reboot
exercise and no production admission. The other limitations recorded in
the section “Known limits” of this page at tag v0.2.20 continue to apply
except for the semver installation issue addressed here. That record can
be read with `git show v0.2.20:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.
