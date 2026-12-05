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
The 43 installer rows and 35 component rows include the Node helper, recovery
document, Node and packaging tests, macOS packager and associated workflows.
The 40-member plugin inventory still binds the same Omni archive. This parent
identity describes the input, not the containing commit or an independent
review. Check the final PR head and tree after integration.

## What the reviewer must independently bind

1. Record the actual proposed PR head and tree from GitHub and compare every
   frozen component and installer row to the Git tree: path, regular-file mode,
   byte length, Git blob and SHA-256. Review changed code, not just hashes.
2. Review the 43 installer inputs, 35 component rows and complete installed Linux Omnigent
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
