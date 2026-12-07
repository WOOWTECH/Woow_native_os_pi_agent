# Draft source authority review handoff

This is a review request, not an approval or an acceptance result. The native
pair is a draft, and its source authority remains `DRAFT_SOURCE_ONLY`. The
controller verifies that draft's byte closure but refuses it before Git/head
probing or target execution. Synthetic fixtures remain independently refused.

The preceding PR #27 run `47525772412` checked out commit
`123f1c6fc37a252eb60359433782aa2282f6f77c` and tree
`29c8fefc0fc345db67545f1962b20f780734eb78`. Its source documents were draft,
not synthetic; the old diagnostic used the same code for both. The prepare
step stopped before build or acceptance, and collection could not find state.
The new diagnostic makes that distinction without granting authority.

This draft refresh composes the fixes integrated at parent commit
`1ea3dc1595527210c05c75c7066d348d8ba97b5b`, tree
`1ec7034d74eb25e0f9f2d6bb6feb235b731fc7d0`: managed agy PATH precedence,
Node archive verification, atomic no-replace and interruption recovery,
exact installed plugin inventory, and the HTTP deadline fixture correction.
The 45 installer rows and 35 component rows include the Node helper, recovery
document, Node and packaging tests, macOS packager and associated workflows.
The 40-member plugin inventory still binds the same Omni archive. This parent
identity describes the input, not the containing commit or an independent
review. Check the final PR head and tree after integration.

## Changes since the preceding draft refresh

The preceding draft refresh is PR #27 head `48b4771d6858674fdd327a2f815fe44b29b467b3`
(43 installer rows, 35 component rows). This refresh is a merge commit that keeps that
candidate and adds three things, none of them independently reviewed:

- Integration of `origin/main` at `8ec0cb788ab77f30b4d4765c42f8b4261c5029bf` (PR #28): Pi
  Web's preview-mode secrets are replaced before every start by
  `rootfs/bin/pi-web-rotate-preview.mjs`, which `rootfs/bin/pi-web-start.sh` runs and
  refuses to start without. The installer lock gains the helper as a row; `install.sh`
  (wire list and its fail-fast check) and `pi-web-start.sh` change. PR #28 ships its own
  tests (`tests/pi-web-rotate-preview.test.mjs`, `tests/pi-web-start-rotation.sh`,
  `tests/pi-web-preview-live.mjs`); they are not component rows.
- Commit `d74661f`: Omnigent's own Antigravity engine seeds each conversation from agy's
  real onboarding marker only when that marker says onboarding is complete. New installer
  input `rootfs/bin/omnigent-agy-onboarding-patch.py` (changes one condition in Omnigent's
  `_seed_isolated_agy_onboarding_marker`; gated to Omnigent 0.16.0 and 0.24.0; keeps a
  `.orig`), a block in `rootfs/bin/pi-web-start.sh` between the `agy-onboarding-patch:
  begin` and `end` markers, its entry in the `install.sh` wire list, and
  `tests/omnigent-agy-onboarding-patch.sh` with two fixtures. The patch does not complete
  agy's first-run wizard and makes none of its Terms of Service or data-use choices.
- Commit `f89d334`: the managed `rootfs/bin/agy` wrapper still verifies the pinned binary's
  SHA-256 and runs it, but through `exec -a "$SELF/agy"`, so the process keeps the
  wrapper's path as argv[0]; Omnigent finds the agy it launched with `pgrep -f bin/agy`.
  `tests/agy-wrapper-argv0.sh` covers it. Operations notes are in
  `docs/OPERATIONS-GOTCHAS.md` sections 24 and 25 (section 23 is PR #28's).

Installer rows: `install.sh`, `rootfs/bin/agy` and `rootfs/bin/pi-web-start.sh` changed;
`rootfs/bin/omnigent-agy-onboarding-patch.py` and `rootfs/bin/pi-web-rotate-preview.mjs`
were added; 43 + 2 = 45. Component rows: the membership is unchanged (35). Rows whose
bytes changed: `.github/workflows/deployment-ci.yml`, `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`
(this file), `docs/OWNED-NATIVE-ACCEPTANCE.md`, `docs/OWNED-UBUNTU-GENUINE-CI.md`,
`docs/TESTING.md`, `scripts/owned-ubuntu-acceptance-ci.py`, `tests/cli-wrappers.sh`,
`tests/owned_native_acceptance.py` and `tests/test_owned_native_acceptance.py`. The
candidate packages, their manifest and the 40-member plugin inventory are unchanged.

## Component pull requests merged on the owner's instruction

The three component pull requests whose archives this candidate bundles were merged into
their repositories' main on the owner's instruction, without independent human review. The
candidate packages and `candidate-packages/manifest.json` do not change: their `sourceCommit`
values are the candidate heads in the second column, and each head's tree equals the tree of
the commit now on main, so an archive can be reproduced from either.

| Repository and PR | Candidate head (bound by the manifest) | Commit on main | Tree (equal to the candidate head's tree) |
| --- | --- | --- | --- |
| WOOWTECH/pi-agent-shared-runtime #4 | `d82f9eccd531d2ca532d7dbfb4d2381c8e06ef06` | merge commit `bc1f2a25418ceed3d308bd6c1e6e43e46fc38fed`, parents `80e30b65b64e33dfb7dbb3534a480342329be2fd` and the candidate head | `37a03ad1eb663033a2d6db36c8c05742f1a24371` |
| WOOWTECH/pi-paseo-plugin #31 | `cd886928263d9065f2d31de3f5a4c3789eb1b0fa` | squash commit `9ea69a76a40cbe45044217c75e5c87bc9a302743` (the repository requires linear history), parent `5f93b865a63a64bbacbdd9a0401c96575d726111` | `7ee1d441655c5e858f6466cab41c5c0045b24d89` |
| WOOWTECH/pi-omnigent-plugin #41 | `566c20bd10023398bd4824f6d7bf0f3d91a2f318` | squash commit `18cafac3f7e9d3c796470dc3c2d3e9fdb7080716`, parent `90a8fb6f21224bfef494fb4db9111016a9340c82` | `aa3fed4ee139f41138aa490c778b72064ff11da0` |

The shared-runtime head is part of main's history as the merge commit's second parent. The
other two heads are not in main's history; they are kept on the branches
`feat/agent-connect-antigravity-reviewed-20261205` (pi-paseo-plugin) and
`antigravity-paired-sdk14-draft-20261205` (pi-omnigent-plugin). The package versions stay
`*-antigravity.0`, and no tag or release was created for any of them.

What a reviewer should additionally check for these changes:

- In the patch, that exactly one condition changes (`real_onboarding.is_file()` becomes a
  check that the JSON object has `onboardingComplete` set to `true`), that a version it has
  not read is left alone, that it only edits an Omnigent inside this install, and that it
  exits 0 unless `--strict` is given.
- In `pi-web-start.sh`, the order and coupling of the two start-time steps: the onboarding
  patch block runs first and never fails the start; the preview-secret rotation runs later
  and refuses to start on any failure. The two share no variables.
- In the wrapper, that only the last line changed, that the SHA-256 guard and the session
  helper call still come first, and that `exec -a` is available in the bash the wrapper runs
  under (checked with bash 5.2 on Linux and macOS's bash 3.2).
- That the OPERATIONS-GOTCHAS section numbers are unique and that every reference to them
  points at the right section.

No independent review has taken place. Nobody independent of the author has reviewed this
refresh, the preceding one, or the three items above. PR #27 has no reviews; PR #4, #31 and
#41 were merged without one (table above). The author of these commits is an AI agent. Any
AI review of the same diff, including one made only to help a human reviewer, is a
pre-review, not independent review, and changes nothing here: the classification stays
`DRAFT_SOURCE_ONLY` and the owned Ubuntu run still refuses it
(`DRAFT_AUTHORITY_NOT_REVIEWED`).

## What the reviewer must independently bind

1. Record the actual proposed PR head and tree from GitHub and compare every
   frozen component and installer row to the Git tree: path, regular-file mode,
   byte length, Git blob and SHA-256. Review changed code, not just hashes.
2. Review the 45 installer inputs, 35 component rows and complete installed Linux Omnigent
   overlay inventory, source-package manifest, actual npm archives and exact
   source commits. Reproduce each candidate archive from its source without
   installation scripts, and independently check both adapter patches, AC
   runtime lock/revision and all resulting hashes. A replaced Omni archive
   requires new input and overlay bindings, even if its package version stays
   the same.
3. Check the Node release digests against the official distribution; review
   verification before extraction, atomic no-replace, orphaned helper and
   retained-prefix recovery, and PATH behavior through both launcher branches.
   Check plugin inventory refusal of additional files, directories, links and
   races. Review the component rows and roles, the source archive's exact ordered
   bytes, paths, modes and normalized metadata, plus the F/H/L raw digests and
   invocation/receipt contract. Check that scripts, custody and cleanup bound
   execution to owned children and private roots; ensure no test fixture grants
   production or provider acceptance.
4. Review the pinned Pi Web security changes and consumer audit in their actual
   dependency graphs. Pi Web SDK 1.4 results do not establish standalone Pi 1.0
   safety. Check that the native default blocks a missing-wrapper Pi 1.0 install,
   while preserving an existing launcher and explicit caller override; it does
   not repair or audit previously installed Pi copies. Real signed-in
   Antigravity operation and target-platform acceptance remain separate evidence.
5. An independent reviewer records their identity, exact source head/tree,
   archive/input/overlay/F/H/L digests, reviewed changes, outstanding limits
   and disposition. A self-consistent lock or a test result is not approval.

The owner should obtain that review from a person independent of the author,
then compare the approved commit and tree with GitHub's commit/tree API before
integrating. For a source-only local check, create a clean checkout with
`umask 022` in effect **before checkout**; changing umask afterwards does not
repair existing 664/775 modes. Set `TMPDIR` to a private directory and run:

```sh
git rev-parse HEAD 'HEAD^{tree}'
sha256sum candidate-packages/*.tgz tests/owned-native-acceptance.lock.json \
  tests/owned-acceptance-component-source.json tests/owned-acceptance-component-handoff.json \
  tests/owned-acceptance-component-source.tar.gz scripts/owned-ubuntu-acceptance-ci.lock.json
/usr/bin/python3 -B tests/test_owned_ci_authority.py
node --test tests/artifact-manifest.test.mjs
bash tests/cli-wrappers.sh
bash tests/node-sha256.sh
```

The hash command includes retained historical fixture archives; compare only
the three manifest rows as the active pair. Run the owned process/custody suites
only in an isolated environment with system Python's pidfd support. These
commands establish neither human approval nor an operational CI result.
The controller treats the source archive as provenance metadata and does not
open it during admission; independently compare its bytes and members to the
freeze. Driver teardown does not by itself prove that build-phase descendants
have terminated. The fixed owned scenario does not install or execute agy.

## Promotion after independent review

Freeze the final non-lock source leaves and generate their deterministic source
archive; change the freeze and handoff classifications to `REVIEWED_SOURCE_ONLY`
only with the independent review of those exact leaves. Bind the freeze hash,
archive identity, roles and invocation into the handoff, then regenerate the
consumer lock from those exact raw documents. Recompute the installer lock,
driver/controller constants, plugin member inventory and source closure whenever
their inputs change. Avoid circular pins: a final containing commit hash does
not belong inside its own freeze.

The reviewer then checks the final candidate commit and tree via GitHub against
the approved raw bytes and repeats the source-authority, archive-member,
overlay, tamper/refusal and custody tests. The operational CI must use that
exact head, build and record its own artifact, run the approved driver, bind
the receipt and prove teardown. A changed source leaf, package, lock, workflow
or contract requires renewed review and re-freezing; past CI evidence cannot be
relabelled. A successful owned-Ubuntu receipt still is not production, WSL2,
reboot, provider or real-account approval.
