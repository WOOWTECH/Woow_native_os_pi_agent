# Source authority of 0.2.18: who reviewed it, and what that does not cover

This file keeps its draft-era name because the source lock binds its path.

**No person has reviewed the source changes in this release.** AI agents wrote them. Other AI agents,
which did not write them, reviewed them. CI and real hosts exercised them. The repository owner accepted
the release on that basis. The lock records this as `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`, so that the
release is never recorded as plainly "reviewed".

## The rule

Until 2026-12-15 this file asked for a review by a person independent of the author before the candidate
could leave `DRAFT_SOURCE_ONLY`. The AI agents that prepared the candidate had written that condition here
(commit `89979ae`, 2026-12-05). GitHub does not enforce it: `main` has no branch protection, and none of the
27 pull requests merged before this one has a recorded review. On 2026-12-15 the owner replaced it with
these conditions, all of them required:

1. AI reviewers that did not write the change review the whole difference from `main`. Every confirmed
   finding is fixed, or listed under "Known limits" below.
2. The local suites and every CI check pass on the exact commit, the owned Ubuntu run included. `macos-installer.yml`
   and `owned-ubuntu-acceptance.yml` start neither for a push to `main` nor for a tag, so that commit is the last one of
   the pull request, and the commit that gets the tag has to have the same tree: compare `git rev-parse 'COMMIT^{tree}'`,
   no program does it. The prebuilt trees pass `tests/pi-web-preview-live.mjs`. agy is exercised on real hosts.
3. The owner accepts the release knowing that no person has reviewed the source.

`DRAFT_SOURCE_ONLY` still blocks: the controller refuses it before any target runs. `release.yml` asks the same
controller before it builds a tag (`release COMMIT`), and stops unless the recorded classification is one of the two
operational ones, every bound file still has its recorded content and the checkout is exactly that commit. Changing a
frozen file after the review needs a review of that change and a new freeze.

The controller binds 90 files by their hashes, not the whole tree. For all the others `release COMMIT` compares the
commit with the last reviewed one, which the review record below names in a line of its own. The two may differ only in
the five files that record the review: this page, `tests/owned-acceptance-component-source.json`,
`tests/owned-acceptance-component-source.tar.gz`, `tests/owned-acceptance-component-handoff.json` and
`scripts/owned-ubuntu-acceptance-ci.lock.json`. By hand: `git diff --name-only --no-renames REVIEWED TAGGED`.

The reviewed commit also has to be in the history of the tagged one, so the pull request needs a **merge commit**. After
a squash or a rebase the tag is refused (`REVIEWED_COMMIT_NOT_IN_HISTORY`); tag the last commit of the pull request then,
or a merge commit that has it as a parent.

Neither label is production, WSL2, reboot, provider or real-account approval.

## Review record

All reviewers were AI agents. No person took part in the reviews, and GitHub shows no approval for this change.

The authors were AI agents running Claude Opus 5.5 and, in five of the commits, Claude Sonnet 5.5; one commit names no
model. The reviewers were other agents, running Claude Sonnet 5.5. They did not write the change and did not see the
authors' conversations, but they come from the same maker and partly from the same model, so they can share blind spots.
In each round the reviewers worked separately on a clean clone, ran the suites and their own experiments, and other
agents then tried to refute every finding.

| Round | Commit that was reviewed | What was looked at | Findings |
| --- | --- | --- | --- |
| 1 (2026-12-15): 5 reviewers, 4 verifiers | `c1066add0019204b0168f6b898f2e8f8d0595bbc` | the whole difference from `main` | 24 reported; 23 confirmed (4 major, 19 minor), 1 undecided; 3 more from the verifiers |
| 2 (2026-12-15): 5 reviewers, 4 verifiers | `2d6155b1c7a74c09f7374b37bdb9ee62f41aef77` | the fixes for round 1, with the whole difference as context | 22 reported; 21 confirmed (4 major, 17 minor), 1 undecided; 3 more from the verifiers |
| 3 (2026-12-15): 4 reviewers, 3 verifiers | `07ed86ce1a7f6523ac0565c5ebe189821ee9fac2` | the fixes for round 2 | 15 reported; 13 confirmed (4 major, which are one defect reported by all four, and 9 minor), 2 refuted; 1 more from the verifiers (the same defect) |
| 4 (2026-12-16): 2 reviewers, 1 verifier | `057941de2f4dc3a6e9329215c0e84fc57bf06bfb` | the fixes for round 3 | 5 reported; 5 confirmed (all minor); 1 more from the verifier |
| 5 (2026-12-16): 1 reviewer, 1 verifier | `c258c063655e696cd95e59c0c17bfa8e85d4c50e` | the fixes for round 4 | 3 reported; 2 confirmed (both minor), 1 refuted |
| 6 (2026-12-16): 1 reviewer, 1 verifier | `96c9f3ffb3592991fe05a505f8ecc034d2e10b29` | the fixes for round 5, and the check of the installed plugin in the Ubuntu acceptance | 2 reported; none confirmed, both refuted |
| 7 (2026-12-16): 2 reviewers, 1 verifier | `35dfb8bd1d3fe20086ac7dcefd55ec777266187b` | Omnigent on a new installation, a defect that a rehearsal found and the six rounds before had missed | 3 reported; 3 confirmed (all minor, all in the documents) |
| 8 (2026-12-17): 2 reviewers, 1 verifier | `e29c3a08b0b997c0d02f73904b4018f93fa975ba` | the corrections for round 7, and the disclosure of four limits of the bundled Omnigent that a user reported on 2026-12-17 | 8 reported; 7 confirmed (all minor, all in the documents, one of them older than the change), 1 refuted |
| 9 (2026-12-17): 1 reviewer, 1 verifier | `f5e04985e91bdfca98c9050cb2b7cbf14a3929e5` | the fixes for round 8 | 3 reported; 3 confirmed (all minor, all in the documents); answered under "Known limits" on this page |

No finding was confirmed as a blocker. One reviewer in round 3 had called the major defect of that round one; the other
three and the verifier had not. Every confirmed finding is fixed, or it is listed under "Known limits". The answers to
round 9 were written into "Known limits" in the commit that records this review, as its reviewer suggested; they
were not reviewed again.

Last reviewed commit: `f5e04985e91bdfca98c9050cb2b7cbf14a3929e5`

Accepted by the repository owner on 2026-12-15, before the first of these reviews: to merge this change and publish it as
0.2.18 if every check above passes, knowing that no person has read or reviewed the source.

## What changed since 0.2.17

`docs/RELEASE-PREPARATION.md` ("0.2.18") lists it for users. For a reviewer, the parts that carry risk are:

- **agy.** `stage_antigravity` in `install.sh` downloads a pinned archive, checks its SHA-512, installs an
  immutable version directory, closes it (mode 0555) and switches one symlink. It reuses a release whose file still
  has its hash and whose receipt names the pinned archive. `rootfs/bin/agy` checks the
  file's SHA-256 unless the file system shows the very file it checked last (device, inode, size, change time), runs
  the sharing helper, turns agy's launch-time updater off and runs the pinned file under the wrapper's own path
  (`exec -a`).
- **Omnigent first-run patch.** `rootfs/bin/omnigent-agy-onboarding-patch.py` changes one condition in
  Omnigent's `_seed_isolated_agy_onboarding_marker` (`real_onboarding.is_file()` becomes a check that the JSON
  object has `onboardingComplete` set to `true`). It is gated to Omnigent 0.16.0 and 0.24.0, edits only an
  Omnigent inside this install, keeps `bridge.py.orig`, and exits 0 unless `--strict` is given. Its effect on
  the user is the skipped Terms of Service & Data Use screen (`docs/OPERATIONS-GOTCHAS.md` section 24).
- **Start script.** In `rootfs/bin/pi-web-start.sh` the first-run patch runs first and never fails the start;
  the preview-secret rotation (PR #28, already on `main`) runs later and refuses to start on any failure. The
  two share no variables.
- **Node.** `stage_node` verifies the official archive before unpacking it and replaces the scoped Node with an
  atomic no-replace rename (`lib/node-rename-noreplace.sh`, `docs/NODE-INSTALL-RECOVERY.md`). It never replaces a
  folder that holds anything else: it keeps a pinned-version Node that has no receipt, with a warning, and stops in
  every other case.
- **Sharing.** `rootfs/bin/pi-agent-agy-session.mjs` runs before a launch that starts a conversation and writes only
  the links to the shared skills and the single `pi_shared_runtime` MCP entry into the caller's Gemini configuration,
  plus `{}` into an MCP file that is missing or that agy left empty. Except for an Omnigent conversation, a second,
  detached process does this work while agy already runs; it ends after 120 seconds at the latest.
- **Omnigent on a new installation.** The omnigent stage of `install.sh` replaces the `omnigent` and `omni` commands of
  its own venv with a script that runs the plugin's copy and fails while there is none, so that the plugin installs its
  own (`docs/OPERATIONS-GOTCHAS.md` section 27). The overlay of the plugin's `src/installer.mjs` runs both Omnigent
  patches right after that installation, and has it done once more with `--force` where an interrupted one has
  spoiled it.
- **An optional stage that may fail.** `main()` in `install.sh` goes on when the Antigravity stage of a fresh default
  install fails, but not when it was asked for by name or interrupted.
- **Bundled components.** The three archives in `candidate-packages/manifest.json` (next section).

## The bundled components

The owner had the three component pull requests merged into their repositories' main, without a review by a
person. The archives here were built from the candidate heads in the second column. Each head's tree equals the
tree of the commit on main, so an archive can be reproduced from either.

| Repository and PR | Candidate head (bound by the manifest) | Commit on main | Tree (equal to the candidate head's tree) |
| --- | --- | --- | --- |
| WOOWTECH/pi-agent-shared-runtime #4 | `d82f9eccd531d2ca532d7dbfb4d2381c8e06ef06` | merge commit `bc1f2a25418ceed3d308bd6c1e6e43e46fc38fed`, parents `80e30b65b64e33dfb7dbb3534a480342329be2fd` and the candidate head | `37a03ad1eb663033a2d6db36c8c05742f1a24371` |
| WOOWTECH/pi-paseo-plugin #31 | `cd886928263d9065f2d31de3f5a4c3789eb1b0fa` | squash commit `9ea69a76a40cbe45044217c75e5c87bc9a302743` (the repository requires linear history), parent `5f93b865a63a64bbacbdd9a0401c96575d726111` | `7ee1d441655c5e858f6466cab41c5c0045b24d89` |
| WOOWTECH/pi-omnigent-plugin #41 | `566c20bd10023398bd4824f6d7bf0f3d91a2f318` | squash commit `18cafac3f7e9d3c796470dc3c2d3e9fdb7080716`, parent `90a8fb6f21224bfef494fb4db9111016a9340c82` | `aa3fed4ee139f41138aa490c778b72064ff11da0` |

The shared-runtime head is part of main's history as the merge commit's second parent. The other two heads are
not; they are kept on the branches `feat/agent-connect-antigravity-reviewed-20261205` (pi-paseo-plugin) and
`antigravity-paired-sdk14-draft-20261205` (pi-omnigent-plugin). The versions stay `*-antigravity.0`; none of the
three has a tag or a release of its own.

## Known limits (not fixed)

- **Dependency audit.** `npm audit` on 2026-12-15, on the lock this release ships (Pi Web 0.10.0 with the combined
  patch): none in the production dependencies; 12 in the development ones (5 low, 7 moderate, none high). `katex` and
  `mermaid` (low) are development dependencies of Pi Web that its build compiles into the pages it serves. The 13
  advisories and the `dompurify@3.4.17` blocker named inside the bundled Omnigent archive are older: the patch that
  ships has `dompurify` 3.5.1. When somebody installs Agent Connect on its own with `--ignore-scripts`, the Pi SDK
  can still bring older dependencies of its own.
- **agy's MCP file.** A `~/.gemini/config/mcp_config.json` that is not plain JSON (comments, trailing commas, a byte
  order mark), or whose `mcpServers` is not an object, is left alone; the launch says so in one line and agy starts
  without the shared skills and MCP. An Omnigent conversation waits up to 10 s at each of its three steps for other
  launches that are writing; if that is not enough it starts without the shared skills and MCP, and says so.
- **Failures behind agy.** What goes wrong in the second process of a plain launch is not shown; how to see it is in
  `docs/ANTIGRAVITY.md`, "What a launch writes".
- **The bundled Omnigent 0.16.0 in Antigravity, Codex and Pi conversations.** The model of an Antigravity
  conversation cannot be changed from the web page; a message whose first 24 characters are wider than a line of
  agy's input box (23 or more Chinese characters at 48 columns, fewer on a narrower screen), or so long that the box
  scrolls, can be reported as not delivered although agy has it; with session-home, Codex, Pi and Antigravity
  conversations do not get Omnigent's own tools (seen on Linux; on a Mac read in the scripts, not measured), and
  `pi-agent-session-home disable` followed by `pi-agent-session-home restart` removes the link, puts the parked
  `~/.omnigent` back and turns session-home off with it (on a Mac that a cutover set up: `pi-agent-session-home
  uncutover`); that this gives the tools back was not tried, and the restart ends the conversations of that host; an
  agent's instructions do not reach Antigravity or Pi. None of them is new in this release. Found on 2026-12-17,
  after the seventh AI review; the workarounds were not tried. `docs/OPERATIONS-GOTCHAS.md` section 28 has the
  evidence and what to do.
- **Login and first screens are per HOME**, and Omnigent does not see a login in the Linux desktop keyring (HTTP
  412). Both are explained, not solved (`docs/ANTIGRAVITY.md`, "Sign in"). A whole sign-in on a Linux host without a
  keyring (a server, WSL2) was not tried; only that agy reads its login file there was.
- **Copies of the login.** Omnigent copies agy's login files into a private folder for every conversation, and the
  bundled plugin keeps that folder from Omnigent's idle sweep, and the host's own teardown removes it when the conversation
  is deleted or, under a 0.23.0 server, archived or closed (`docs/OPERATIONS-GOTCHAS.md` section 28); removing
  Antigravity leaves the login where it is (`docs/ANTIGRAVITY.md`).
- **Full access is Paseo's default for Antigravity.** Every app paired with the install, and anything that starts a
  conversation without naming a mode, gets it (`docs/ANTIGRAVITY.md`, "Permissions in Agent Connect").
- **What the hash check is for.** It catches damage and agy's own updater. It does not protect against a program that
  runs as the same user: that could change the wrapper, the recorded hash or the note of the last check just as well.
- **Slow machines.** The first check after an install reads 304 MiB, and Agent Connect gives agy 5 s to print its
  version. A slow board can miss that until agy has been started once in a terminal (`docs/ANTIGRAVITY.md`, "Start-up
  time"). No ARM board and no Mac was measured.
- **Mac without an Antigravity login.** A connected Omnigent host starts `agy models` about five times a minute to look
  for one. The wrapper's part of that is small now; agy's own is as it is.
- **What the tag check cannot know.** It compares files with their recorded hashes and the commit with the last reviewed
  one. Whether the commit that this page names was really reviewed, by whom and how well, no program here can tell: the
  same people who write the source write this page.
- **Earlier test builds.** What a killed installation of an unreleased candidate left under the temporary names of that
  time (`tmp/agy.*`, `bin/.agy.*`, `.install.*` and `.agy.*` in `clis/antigravity`) is not swept up. No release used
  them; delete them by hand.
- **The macOS package** installs agy with a new Pi Agent when the Mac has none, and cannot leave it out; its first page
  says so. No signed package is published with 0.2.18.
- **A Node that is kept.** On an upgrade from 0.2.17 or earlier with extra tools in the scoped Node folder, that Node
  stays in use without having been checked against the published SHA-256; the installer says so
  (`docs/NODE-INSTALL-RECOVERY.md`).
- **Patch scope (F5).** The scope guard of `omnigent-agy-onboarding-patch.py` resolves `site-packages` only. A
  symlink planted inside `site-packages` would be followed, and `bridge.py.orig` would be created there. That
  needs write access to the package directory, which already means running code as the user.
- **Enterprise logins (F6).** What an enterprise or GCP login writes into the real marker was not verified. The only
  criterion is `onboardingComplete` being true.
- **Patch details (F11).** `glob` runs on an unescaped path (an install root containing `[` is not found); the
  Python directory is chosen by a lexicographic sort and the first dist-info wins; `splitlines()` splits on form
  feeds the parser does not; `bridge.py.orig` goes stale after an in-place Omnigent upgrade (only the refresh recipe
  reads it, and that recipe checks it against RECORD first); `import json as x` would pass the anchor check although
  the helper needs the name `json`; `bridge.py.orig` is created exclusively but not atomically, so a kill during its
  creation leaves a short file that later runs keep silently; a kill before the rename leaves a harmless
  `.bridge.py.<random>.patch-tmp`; any `OSError` while creating `bridge.py.orig` is reported as "read-only install".
- **No timeout (F12).** The patch block in `pi-web-start.sh` has none. A hung interpreter delays the start; it cannot
  skip or weaken the preview-secret rotation, which runs after it.
- **Process match (F13).** Omnigent finds the agy it launched with `pgrep -f bin/agy`, a substring match on the whole
  command line (upstream design), so unrelated processes whose command line contains that text match too.
- **Symlinked wrapper (F14).** `rootfs/bin/agy` takes its directory from its own path and does not resolve a symlinked
  wrapper file; a symlinked install directory works.
- **macOS packager (N4).** The sanity loop in `scripts/build-macos-pkg.sh` does not list
  `rootfs/bin/pi-web-rotate-preview.mjs`. The payload takes the whole of `rootfs`, and `install.sh` stops without the
  helper, so no failure path is known.
- **Root.** An install run as root is protected from agy's update at launch only; root ignores directory permissions.
- **Install roots that Omnigent does not accept.** With a space in the path of the install root, with more than 74
  characters, or with a symbolic link anywhere in its path, the plugin's guard refuses the Omnigent that it has
  installed (`docs/OPERATIONS-GOTCHAS.md` section 27). The link case was found in the seventh AI review. Before
  this change such a root failed as well, earlier and with `unsafe-source-file`.
- **Two installations at once after an interruption.** `pi-omnigent install-dependencies` does not check for an
  installation that Pi Web is doing. After an interrupted installation both take the forced path and can leave the
  environment half removed; Pi Web then shows `DEPENDENCIES_MISSING`. With the plugin's guard both calls reported a
  failure; with the guard replaced by a stub one of them reported success (stand-ins for Omnigent, seventh and
  eighth AI reviews). `pi-omnigent repair` stops with `OPERATION_BUSY` while Pi Web installs and has to be typed
  again; `pi-omnigent repair --update` builds the environment anew (`docs/OPERATIONS-GOTCHAS.md` section 27).
  `docs/TESTING.md` gives the eighth review's figures as 37 of 41 rounds and calls the plugin real for both reviews:
  the saved record of that review has 38 of 42 rounds half removed, none of them with a reported success, and 4
  intact; in the seventh review the plugin's guard was a stub.
- **A unit test with a 0.1 s bound.** The `sleep` case of `ProcessTests.test_command_failure_output_and_time_bounds`
  in `tests/test_owned_native_acceptance.py` gives its process supervisor 0.1 s. On a busy machine the supervisor
  can be stopped before it handles SIGTERM, and the test then fails with `TEARDOWN_UNCERTAIN` (the ninth AI review
  saw this in 4 to 8 percent of replays on a loaded laptop). It can only turn a check red; run it again.
  `docs/TESTING.md` takes the one failure seen for an uncertain teardown on a busy machine and says that the real
  acceptance can stop the same way; the real acceptance was not seen to stop this way, and its commands run far
  longer than 0.1 s before they are stopped.
- **Hosts patched by hand before this release** may carry the first version of the patch's helper in `bridge.py`,
  whose comment ends with a superseded sentence (`docs/OPERATIONS-GOTCHAS.md` section 24). It behaves the same.

## For a person who reviews it later

A later review by a person is welcome and would be recorded here with its exact commit. What to bind:

1. The commit and tree on GitHub, and every frozen component and installer row against that tree: path, mode, byte
   length, Git blob and SHA-256. Read the changed code, not just the hashes.
2. The 51 installer inputs, the 35 component rows, the installed Linux Omnigent overlay inventory (43 members), the
   package manifest and the exact component commits. Reproduce each archive from its source without installation
   scripts, and check both adapter patches and the Agent Connect runtime lock and revision.
3. The Node digests against the official distribution; verification before extraction, atomic no-replace, recovery and
   PATH behaviour through both launcher branches; the refusal of extra files, directories, links and races in the
   plugin inventory; that custody and cleanup stay inside owned children and private roots.
4. The first-run wizard wording against the code: `docs/OPERATIONS-GOTCHAS.md` section 24, `docs/ANTIGRAVITY.md` and
   the two docstrings must say exactly what the patch does and nothing more reassuring.
5. Identity, commit and tree, digests, what was read, open limits and the disposition. A self-consistent lock or a
   green test is not a review.

For a source-only local check, create a clean checkout with `umask 022` in effect **before checkout** (changing it
afterwards does not repair existing 664/775 modes), set `TMPDIR` to a private directory and run:

```sh
git rev-parse HEAD 'HEAD^{tree}'
sha256sum candidate-packages/*.tgz tests/owned-native-acceptance.lock.json \
  tests/owned-acceptance-component-source.json tests/owned-acceptance-component-handoff.json \
  tests/owned-acceptance-component-source.tar.gz scripts/owned-ubuntu-acceptance-ci.lock.json
/usr/bin/python3 -B tests/test_owned_ci_authority.py
node --test tests/artifact-manifest.test.mjs
bash tests/cli-wrappers.sh
bash tests/node-sha256.sh
bash tests/antigravity-installer.sh
node --test tests/agy-session-helper.test.mjs
```

The hash command includes retained historical fixture archives; compare only the three manifest rows as the active
set. Run the owned process and custody suites only in an isolated environment with system Python's pidfd support. The
controller treats the source archive as provenance metadata and does not open it during admission; compare its bytes
and members with the freeze. The fixed owned scenario does not install or execute agy.

## Freezing again

Freeze the final non-lock source leaves and generate their deterministic source archive. Set the classification in the
freeze and the handoff to what is true for those exact leaves. Bind the freeze hash, archive identity, roles and
invocation into the handoff, then regenerate the consumer lock from those raw documents. Recompute the installer lock,
the driver and controller constants, the plugin member inventory and the source closure whenever their inputs change. A
containing commit hash does not belong inside its own freeze. A successful owned-Ubuntu receipt still is not production,
WSL2, reboot, provider or real-account approval.

The last commit before a release changes the five files of the record and nothing else:

1. The review record gets one line that is only ``Last reviewed commit: `COMMIT` ``, with the full hash, and one line that
   starts with `Accepted by the repository owner on YYYY-MM-DD`. The controller reads the first and wants it once on the
   whole page; `tests/test_owned_ci_authority.py` checks both.
2. This page is frozen too. So after the last edit the freeze, the source archive, the handoff and the consumer lock are
   made again, in this order, with the classification that the record supports. No script in this repository does it.
3. Before the tag, in a complete clone made under `umask 022`, the controller has to answer with the classification and
   the commit: `/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release "$(git rev-parse HEAD)"`.
   A manual run of `release.yml` on the branch, with the content of `VERSION` as its `version`, prints the same answer on
   all three platforms and publishes nothing.
