# Source authority of 0.2.20: who reviewed it, and what that does not cover

This file keeps its draft-era name because the source lock binds its path.

**No person has reviewed the source changes in this release.** AI agents wrote them. Other AI agents, which did not
write them, reviewed them in four rounds, and AI agents ran the tests. None of these was tried with these changes: a real
agy, a host that `install.sh` installed or restarted, a Mac, a Windows or WSL2 machine, a real Omnigent server, a real
browser. When this page was written, the CI of the three component repositories had run on their pull requests (below);
the kit's own CI runs on the pull request that carries this page, and a commit cannot record the runs made on it. The
repository owner accepted, on 2026-12-19, that this release is published, knowing that no person reviews the source (the
acceptance is recorded below). The lock records this as `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`, so that the release is
never recorded as plainly "reviewed".

## The rule

Until 2026-12-15 this file asked for a review by a person independent of the author before the candidate could leave
`DRAFT_SOURCE_ONLY`. The AI agents that prepared the candidate had written that condition here (commit `89979ae`,
2026-12-05). The page of 0.2.18 recorded that GitHub did not enforce it: `main` had no branch protection, and none of the
27 pull requests merged before that release had a recorded review. On 2026-12-15 the owner replaced it with these
conditions, all of them required (the wording is that of the page of 0.2.18,
`git show v0.2.18:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`):

1. AI reviewers that did not write the change review the whole difference from `main`. Every confirmed finding is fixed,
   or listed under "Known limits" below.
2. The local suites and every CI check pass on the exact commit, the owned Ubuntu run included. `macos-installer.yml`
   and `owned-ubuntu-acceptance.yml` start neither for a push to `main` nor for a tag, so that commit is the last one of
   the pull request, and the commit that gets the tag has to have the same tree: compare `git rev-parse 'COMMIT^{tree}'`,
   no program does it. The prebuilt trees pass `tests/pi-web-preview-live.mjs`. agy is exercised on real hosts.
3. The owner accepts the release knowing that no person has reviewed the source.

For 0.2.20 the owner's acceptance, below, is that the release is published. Condition 1 is met as far as the review
record below shows: round 1 read the whole difference from 0.2.19, in four parts, and each later round read the fixes of
the round before; every blocker and every major finding is fixed, except the major finding of round 4, which is about
text of the page of 0.2.19 that this page does not carry over. Condition 2 is only partly met: the local suites passed on
the head of the code and the owned suites on the last reviewed commit (apart from the one test of the authority suite
that fails on purpose while this page is about another release; on the commit before the last, two of four runs of the
native acceptance suite failed one test with a time budget, below); the kit's CI, the owned Ubuntu run and
`tests/pi-web-preview-live.mjs` (a step of `release.yml`) run on the pull request and the tag, after this page; and agy was
not exercised in this release at all, on real hosts or elsewhere ("What was run" below, and "Known limits"). Condition 3
is the acceptance itself.

`DRAFT_SOURCE_ONLY` still blocks: the controller refuses it before any target runs. `release.yml` asks the same
controller before it builds a tag (`release COMMIT`), and stops unless the recorded classification is one of the two
operational ones, every bound file still has its recorded content, the checkout is exactly that commit, this page is
about the release that `VERSION` names (its title and its "Accepted by the repository owner" paragraph name that release,
and that paragraph names no other), and the commit differs from the last reviewed one only in the files of the record.
Changing a frozen file after the review needs a review of that change and a new freeze.

The controller binds 90 files by their hashes, not the whole tree: the 50 installer inputs, the 36 component rows and four
more. For all the others `release COMMIT` compares the commit with the last reviewed one, which the review record below
names in a line of its own. The two may differ only in the five files that record the review: this page,
`tests/owned-acceptance-component-source.json`, `tests/owned-acceptance-component-source.tar.gz`,
`tests/owned-acceptance-component-handoff.json` and `scripts/owned-ubuntu-acceptance-ci.lock.json`. By hand:
`git diff --name-only --no-renames REVIEWED TAGGED`. A change made after the last reviewed commit to `README.md`, to
`docs/RELEASE-PREPARATION.md` or to any other file that the lock does not bind therefore makes the gate hold
(`CHANGED_AFTER_REVIEW`); a change to a file that the lock binds, such as `docs/TESTING.md`, holds it as
`SOURCE_PIN_DRIFT`. This is why the statements of those files that the fourth round found imprecise are listed under
"Known limits" and were not corrected.

The reviewed commit also has to be in the history of the tagged one, so the pull request needs a **merge commit**. After
a squash or a rebase the tag is refused (`REVIEWED_COMMIT_NOT_IN_HISTORY`); tag the last commit of the pull request then,
or a merge commit that has it as a parent.

Neither label is production, WSL2, reboot, provider or real-account approval.

## Review record

All reviewers were AI agents. No person took part in the reviews, and no approval by a person is recorded for this
change.

The authors were AI agents: each of the 25 commits of the kit from 0.2.19 to the last reviewed commit (none of them a
merge) names Claude Opus 5.5 (22) or Claude Sonnet 5.5 (3) in its `Co-Authored-By` line, and so do the 14 commits that
the three components added for this release to what their `main` held (Claude Opus 5.5 in 7, Claude Sonnet 5.5 in 7);
one of them, Agent Connect's `82d6a14`, came after the last round (below). The reviewers were other agents, started with
the model setting `sonnet` and maximum effort. They did not write the change, but they come from the same maker as the
authors, and some of the authors ran with the same setting, so they can share the authors' blind spots. Each reviewer
worked on copies of its own, ran suites and experiments of its own and reported in writing. No other agent tried to
refute the findings in this release: the agent that integrated the release checked each finding before it fixed it, and
that agent is one of the authors. No reviewer drove a real agy. A finding is a blocker (must not ship), major (to be
fixed before the release or disclosed), minor (wording or polish) or a nit, as its reviewer rated it. `docs/TESTING.md`,
"0.2.20 prepared", has the fixes, what was run on them and what was not.

| Round | Commit that was reviewed | What was looked at | Findings, and what became of them |
| --- | --- | --- | --- |
| 1 (2026-12-19): 4 reviewers, each on one part | kit `cc8de9f9d2b6dc34c9956bad21d05024b0978212` (the model switch as of `213c82e6932fc0a44ce906073c18087cf1a70e3d`), plugin `75f30b1e20d347f5b6b21a46a9d99e6fbc463a8e`, Agent Connect `f56248ce5637814e2fab9a7df3a916712fc65747`, and the shared runtime's package of 0.2.19 | the whole difference from 0.2.19 (`ac3c034`), in four parts: the model switch; `pi-agent doctor`, the component pins and the release notes; the public content of the four repositories and of the three packages; the changes of the plugin and of Agent Connect, and whether the vendored archives are built from them | The model switch: no blocker or major, and no regression in 40,000 generated layouts; four findings: R1 (the new scenarios did not pin every place it changed), R2 (the restart that brings a host-loaded patch is not always enough), R3 (the documents said more than the code about what agy's list is), R4 (the suite's own `wrap()` looped forever on a word longer than the width). The doctor, the pins and the notes: no blocker or major; one minor (internal identifiers in a comment of the Omnigent lock and in two Pi Web patch fixtures of the plugin), four nits and three points about the doctor, all fixed. The public content: four major (internal details in the kit's notes and records, in a document inside the plugin's package and in two of its patch fixtures, and in the documents inside the shared runtime's package), nine minor and four nits. The plugin and Agent Connect: no blocker or major; three minor, fixed, and nits. Fixed in the kit's `cc8de9f..a3201b7` (R2 also in `2cf1bdc`), the plugin's `75f30b1..78a7033`, Agent Connect's `f56248c..3f10ad1` and the shared runtime's `bc1f2a2..1a1c177`; what was left as it is, is under "Known limits" |
| 2 (2026-12-19): 1 reviewer | kit `a3201b75cf5a85ebc1bca53bab4f697e49fafa5b`, plugin `78a703396da4aef65052934337ba6ece3cb738ac`, Agent Connect `3f10ad1a5d347d77d01d4897bcfde4c196dbf7a4`, shared runtime `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | the fixes of round 1 in the four repositories; the three packages rebuilt from their commits, and those of 0.2.19 rebuilt the same way; the pin chain | No blocker or major; nine findings: F1 (two open items of earlier records in `docs/TESTING.md` that this release made untrue), F2 and F3 (more wording about the maintainers' own accounts in comments and tests, and a real machine in a test), F4 (the doctor's header), F5 (the patches wrote bytecode: every patch now runs under `-I -B`), F6 (a problem of the patch step without the patch's own last line), F7 (branches of the doctor that no test reached), F8 (a sentence of `docs/OMNIGENT-PATCHES.md` that no scenario pinned), F9 (the shared runtime's manual live probe and a bad argument). F2 to F8 fixed in the kit's `a3201b7..2cf1bdc` and Agent Connect's `3f10ad1..7952404`, F1 in `ec00bb8`; F9 is left for the shared runtime's next version |
| 3 (2026-12-19): 1 reviewer | kit `2cf1bdc41eecb70024e58b1f1b91de8504b486ce` and `5aa627af32886608f4dca565fef7b37ea164e124`, Agent Connect `7952404d13cd0e130c01fd571d4b67554efb535b` | the fixes of round 2 and the fix of R2 (on Linux the patch step as `ExecStartPre=`, and the refusal of an older start script), with transient units of a real systemd user manager; the pin chain | No blocker. One major: `tests/test_local_resume.py` read the first `TimeoutStartSec=` of `install.sh`, which is now another unit's, and would have failed CI; fixed in `053f8c5`, which it checked. Two minor (two cross references, and the reason given for `TimeoutStartSec=180`, in `docs/RELEASE-PREPARATION.md`; corrected in `1098963`) and five nits: two written into `docs/RELEASE-PREPARATION.md` in `1098963`, one from before this release (`pa_unit_exec`, left open), the rest left as they are. Each of its 15 deliberate changes of the code failed a suite |
| 4 (2026-12-19): 1 reviewer | kit `1098963c116ed873b1949224af74398de1f10e2a`, the last reviewed commit (the difference `5aa627a..1098963`) | the fix of `tests/test_local_resume.py`; the test record of this release in `docs/TESTING.md` and the release notes, against the evidence of the runs and against the code; the pin chain, rebuilt and compared | No blocker. One major: two sentences of the page of 0.2.19 that a page for 0.2.20 may not repeat; this page does not carry them over. Three minor and six nits, all in `docs/TESTING.md`, `docs/RELEASE-PREPARATION.md`, `docs/OMNIGENT-PATCHES.md` and `tests/test_local_resume.py`, which cannot change after the last reviewed commit: under "Known limits". Nothing was fixed after it |

The reviewers reported no blocker. Where each major finding went, and R2, which was not rated major but changed the most:

- *Round 1, major (four, the public content).* The kit's release notes and older test records named gateway identifiers
  and a test host: made generic (`0cf2dad`, `d7b9fed`, `1ce142f`, `afd43b1`). A document inside the plugin's package named
  a test machine, and two test fixtures inside its Pi Web patches named gateway models: the plugin was built again as
  `0.3.46-antigravity.0`, so the digests of both patches and `PIN_OMNIGENT_UI_SHA256` changed while the code of the patches
  did not. The documents inside the shared runtime's package named the maintainers' machines, services and skills: built
  again as `0.1.7-antigravity.1`, with the same code.
- *Round 1, R2.* The release notes said that the next restart of a host brings the patch. A native terminal's bridge that
  outlives the restart keeps it out, and on Linux the connection service could start the host before Pi Web came to the
  patches. `pi-agent doctor` says whether the patches are in place and were written before the host started (`188cf6a`),
  and on Linux the patch step runs as `ExecStartPre=` (`2cf1bdc`).
- *Round 3, major.* `tests/test_local_resume.py`: fixed in `053f8c5`.
- *Round 4, major.* Not carried over.

**After the last round.** The CI of Agent Connect's pull request stopped on `7952404` at `npm audit --omit=dev`, on an
advisory published on 2026-12-15 that its own development lock had through `@earendil-works/pi-coding-agent` ("Dependency
audit" under "Known limits"). Its commit `82d6a1477087dffec5daeb9bc9dda587cb5cb938` resolves that nested `semver` to
7.8.6, the version with the fix, as the lock already resolved that package's `cross-spawn`, `minimatch` and `undici` to
newer versions than the exact ones it asks for; it changes three lines of the root lock and nothing else, and the audit
steps are as they were. The root lock is not in the package: the package built from `82d6a14` is the bundled one, byte
for byte, so nothing in this repository changed for it. The CI of its pull request passed on it, and so did
the same steps on this machine ("What was run", below).

**What was run.** All of it by AI agents, in clean clones made under `umask 022`, one suite at a time, with `HOME` and
`TMPDIR` in a scratch folder and without the variables of a live installation (`docs/TESTING.md`, "0.2.20 prepared", has
the details and the counts):

- the kit's matrix on `053f8c5`, the head of the code (the two commits after it change only `docs/TESTING.md`,
  `docs/RELEASE-PREPARATION.md` and the files that the pin chain recomputes), in the environment that CI builds, with the
  real Omnigent 0.23.0 package: 42 runs, 40 with exit status 0 and the two that hold by design (the authority suite and the
  release check); 2,108 checks in the 38 suites that print a count. With the network: the CI step of the shared runtime,
  the session test, `tests/litellm.sh` with the real Pi modules, `tests/intel-mac.sh` and the upgrade rehearsal (scenario A
  34 of 34, B 21 of 21), all passed, with the skips that `docs/TESTING.md` gives;
- the owned suites in that matrix: native acceptance 46 tests OK; process custody 45, custody 66, process lifecycle 21 and
  suite reaper 23, all OK; authority 78 tests, of which exactly the one that fails on purpose while this page is about
  another release failed. On `ec00bb8` the native acceptance suite ran four times: two OK, and in two
  `test_version_probe_has_time_and_output_bounds` failed with `TEARDOWN_UNCERTAIN` (below). On the last reviewed commit it
  ran once for the integrator and once for the fourth reviewer, 46 tests OK both times, and the release check held with
  `REVIEW_PAGE_NOT_FOR_THIS_VERSION`, as it has to for a page about another release;
- the fourth reviewer also ran, on the last reviewed commit, `tests/pi-agent-doctor.test.mjs` (42 passed), the authority
  suite (only the test that fails on purpose failed) and `tests/test_local_resume.py` (38 OK); of seven deliberate changes
  of a copy of `install.sh`, the four that break the connection service's unit failed that test, the two that leave it as
  it is passed, and the one that deletes its `TimeoutStartSec=` line failed with an `AttributeError` and not an assertion
  (below). It rebuilt the pin chain (equal to the committed one), recounted the matrix's counts from its logs, and saw
  again, with five transient units of the real systemd user manager, that the "-" of `ExecStartPre=` covers an exit status,
  a signal and a missing program but not a timeout, and that systemd times each command of a start on its own;
- the unit order on a real systemd user manager (systemd 255), with transient units that stand in for the two services:
  with the lines that `install.sh` now writes the second unit started 0.03 s after the patch step ended, with those of
  0.2.19 it started 3.02 s before; the third reviewer saw the same (0.02 s after, about 3.6 s before);
- `pi-agent doctor` against the real Omnigent 0.23.0 package in a scratch install, with the files of `a3201b7`: unpatched
  (all five patches named), patched by the scripts of 0.2.19 (the model switch alone named), and patched by this kit
  (PASS); no `__pycache__` was written. The later changes of the doctor are covered by its suite;
- deliberate changes: the first review's six changes of the patched function, all caught; the seventeen changes of the
  first review's scripts, run again by the second review: thirteen caught, and of the four that were not, one is caught by
  the scenario added for F8, one the reviewer judged to change nothing on any screen, and two need screens that the suite's
  fake terminal cannot draw; six changes of the doctor, each failing exactly the one subtest that names its branch; the
  third review's fifteen, all caught;
- the three packages, each built twice from `git archive` of its source commit, byte for byte the same, and the packages of
  0.2.19 rebuilt the same way, byte for byte. On the plugin's source commit its patches verify against Agent Connect
  `3f10ad1`, its tests of the metadata, the combined patch and the runtime pass (34 of 34), and its Python tests pass under
  the real Omnigent 0.23.0 interpreter (196); its whole suite ran on the commit before (598 tests: 570 passed, 18 skipped,
  and the 10 of `tests/ui-installer.test.mjs`, which need a private process-id namespace that the machine did not give,
  failed, as on an earlier commit of the plugin). Agent Connect's `npm test` (401 passed, 4 skipped) and its other suites
  and type check passed; the shared runtime's tests passed with the SDK of the pinned Pi Web (70 of 71, one skipped);
- the CI of the component repositories, on GitHub, on the pull requests that carry the three source commits: the
  shared runtime (pull request #5, `deployment-verification`) passed; the plugin (pull request #43, `Test plugin`:
  `native-ui`, the two `test` jobs, `combined-ui (Agent Connect)` with Agent Connect `3f10ad1`, and the two
  `server-contract` jobs) passed; Agent Connect (pull request #32, `Plugin checks` with its jobs `check` and `host`,
  and `macOS Agent Connect locks and lifecycle`): on `7952404` the `check` job stopped at `npm audit --omit=dev` and
  skipped its later steps; on `82d6a14` (above) all of them passed, the audit steps included. The same steps of
  `check` passed on this machine too (Node 22.23.4).

The model switch, the one part of this release that types into agy's terminal, was not run against a real agy or a server
in this release. Its new text ran in the suite, also on the real 0.23.0 module, against the suite's fake terminal.

Last reviewed commit: `1098963c116ed873b1949224af74398de1f10e2a`

Accepted by the repository owner on 2026-12-19: to publish this change as 0.2.20, knowing that no person has read or
reviewed the source.

## What changed since 0.2.19

`docs/RELEASE-PREPARATION.md` ("0.2.20") lists it for users. From 0.2.19 (`ac3c034`, the tag `v0.2.19`) to the last
reviewed commit: 25 commits, 72 files, 2,274 lines added and 635 removed, of which tests have 1,357 and 276 and documents
529 and 183. For a reviewer, the parts that carry risk are:

- **The model switch** (`rootfs/bin/omnigent-agy-model-switch-patch.py`). agy's list and its key hint are read only under
  the input box (R6-1 of the review of 0.2.19): with nothing drawn there the list is not open, and nothing is pressed but
  the clean-up of the box. A host that 0.2.19 patched gets the new function in place, for that exact text, by its SHA-256
  (`EARLIER_BRIDGE_FUNCTIONS`); any other text is refused. The bytes that the patch gives for `bridge.py` move (the three
  digests are in the release notes).
- **On Linux the patch step runs before anything can start the host.** `pi-web.service` runs
  `pi-web-start.sh --omnigent-patches` as `ExecStartPre=-…` and `pi-web-start.sh --no-omnigent-patches` as `ExecStart=`,
  with `TimeoutStartSec=180`, so that the connection service, ordered after it, waits for the step. A start now waits for
  the step (about a second when every patch is in place, at most about 90 s); a step that systemd stops at the timeout
  fails the start, and the unit is started again. `./install.sh service` refuses the start script of an older kit before
  it writes anything.
- **`pi-agent doctor`.** Only conversation folders are judged; `owner.pid` decides what is a conversation, what is left of
  one, and when it was last active; and it asks the patch step (`--check --strict`, under the Omnigent tool's interpreter,
  `-I -B`) whether the kit's patches are in place and were written before the host started, and gives a problem of the step
  with the patch's own last line. It writes nothing.
- **The patch step runs every patch with `-I -B`** (0.2.19: `-I`).
- **The public content.** Internal details of the maintainers' own deployments, which the page of 0.2.19 left to this
  release (M4-1, M4-2, R4K-5, R4P-5), are out of the tree of the four repositories and out of the three packages; the
  published history and the earlier releases keep them. The older component packages are out of `candidate-packages/`;
  two tests read them from the commit of 0.2.19.
- **The three components built again**, with the same code (the next section).

## The bundled components

The three archives in `candidate-packages/manifest.json`. Each was built with `npm pack --ignore-scripts --offline` (npm
10.9.9) from `git archive` of its source commit under `umask 022`, twice, byte for byte the same.

| Repository | Source commit (bound by the manifest) | Version | Where it stands |
| --- | --- | --- | --- |
| WOOWTECH/pi-agent-shared-runtime | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `0.1.7-antigravity.1`, archive SHA-256 `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61`, 74,211 bytes, 42 files | merged with a merge commit, `c95b787efe78cc112663c2439fd8b3272e86637c` on its `main` (pull request #5), whose tree is that of the source commit |
| WOOWTECH/pi-paseo-plugin (Agent Connect) | `3f10ad1a5d347d77d01d4897bcfde4c196dbf7a4` | `0.1.30-antigravity.0`, archive SHA-256 `52e3c9199c811cb3abfe9d70abfba7f9816872918f676c2d91ee9966ec2effe1`, 1,588,278 bytes, 65 files | `main` fast-forwarded to `82d6a1477087dffec5daeb9bc9dda587cb5cb938` (pull request #32), which has the source commit in its history; its two commits after the source commit change a plan document and the root lock, neither of them in the package |
| WOOWTECH/pi-omnigent-plugin | `78a703396da4aef65052934337ba6ece3cb738ac` | `0.3.46-antigravity.0`, archive SHA-256 `a31b10f0cea355ee4dc8bf93d6529b01c5e448d11f1e162e59bb5367aad2671f`, 389,234 bytes, 43 files | `main` fast-forwarded to the source commit itself (pull request #43) |

Agent Connect and the plugin allow only a linear history on `main`, and their branch protection binds administrators
too. On 2026-12-19 the owner chose a fast-forward of `main` to the commits above, with that rule paused for the one push
and set again at once; after each push the branch protection was compared with a copy taken before it and was the same.
The plugin's `integrations/pi-web/combined.adapter-meta.json` names Agent Connect's source commit and archive digest
above, and the plugin's CI fetched that commit. The versions stay `*-antigravity.*`; none of the three has a tag or a
release of its own.

## Known limits (not fixed)

What the evidence does not cover:

- **The kit's CI is not recorded here.** It runs on the pull request that carries this page, and a commit cannot hold the
  runs made on it.
- **No host.** No host was installed by `install.sh` from this commit and none was restarted. The unit order was seen with
  transient units of a real systemd user manager that stand in for the two services, at a start only: whether systemd
  passes a restart of `pi-web.service` by `Restart=on-failure` on to the connection service (`PartOf=`) was not tried.
  `pi-agent doctor` ran against the real Omnigent 0.23.0 package in a scratch install and on stand-in processes and
  folders.
- **The replacement and the way back, in part.** The plugin's code for them did not change in this release. Its
  replacement was run as its own `pi-omnigent install-dependencies` command, with the real uv and the real network, in
  scratch folders and without a server (`tests/upgrade-rehearsal.sh`, on the bundled build). The step in which a host
  connects from the new copy to a real Omnigent 0.23.0 server on the loopback interface was done by hand once, on
  2026-12-18, against an earlier build of the plugin, and not repeated since. An upgrade from 0.2.19 to this release, and
  the way back from it, were not tried on a host.
- **No real agy.** The model switch's new text met the suite's fake terminal only; the layout that R6-1 needs has only ever
  been drawn by that fake terminal, and every capture of a real agy shows its footer under the box. What the real runs of
  0.2.19 did not see stays unseen: the replay of a long history that overlaps the typing, an agy approval prompt and
  `session_not_ready` on a real agy. Only agy 1.5.25 was ever run, and that it reads the rule file that the instructions
  patch writes was not verified.
- **No Mac, no Windows or WSL2.** `tests/macos-installer.mjs` did not run here; the plugin's Mac paths were run only
  against test doubles. Nothing here covers a signed or notarized macOS package. The macOS package installs agy with a new
  Pi Agent when the Mac has none and cannot leave it out.
- **No real server, no real browser.** The page's own timeouts and rendering were never tried, in this release or the one
  before.
- **The plugin's own tests** are not run by this repository's CI; the plugin repository's CI ran on the bundled source
  commit (above). Its first installation on a machine without an Omnigent checks no hash.
- **The owned suites depend on the load of the machine and on the size of `/proc/net/tcp`.** Their processes get short time
  budgets; on a loaded machine they fail with `TEARDOWN_UNCERTAIN`, `COMMAND_DEADLINE` or `CUSTODY_DEADLINE`, and above
  about 1,000,000 bytes of `/proc/net/tcp` with `CUSTODY_READ_BOUND` (`docs/TESTING.md`, "Re-run policy for the owned
  suites"). On `ec00bb8` two of four runs of the native acceptance suite failed
  `test_version_probe_has_time_and_output_bounds` with `TEARDOWN_UNCERTAIN`; the code under that test is that of 0.2.19.
  By that policy a second failure of the same test on the same commit holds the release on GitHub; on this machine the two
  were taken for the load, which the policy allows, and the suite passed on the last reviewed commit in both of its runs.
  The size of the table of TCP sockets does not tell the failed runs from the ones that passed, and the load that
  `docs/TESTING.md` gives for them (12 to 23) is not in the stored results. The third reviewer's run on `5aa627a` had one
  `TEARDOWN_UNCERTAIN`, in `test_command_failure_output_and_time_bounds`, which passed twice alone; the `sleep` case of that
  test gives its supervisor 0.1 s and can only turn a check red.
- **Dependency audit, 2026-12-19.** `npm audit` on Pi Web 0.10.0 with the combined patch (842 packages): in the production
  dependencies two moderate findings, both from one advisory published on 2026-12-15, GHSA-rfgr-cjwv-66j6 (`semver` below
  7.8.6: a regular-expression denial of service in the parsing of ranges, CVSS 3.1 score 6.2, local attack vector). Pi Web
  uses `semver` 7.8.5 itself and through `@earendil-works/pi-coding-agent`, which pins it exactly in every version up to
  1.10.0, the latest when this was written, so no update of the lock can fix it; every release that pins Pi Web 0.10.0 has
  it. Left for a later version (an override in the build of Pi Web). With the development dependencies 14 (5 low, 9
  moderate, none high), against 12 (5 low, 7 moderate) on 2026-12-15. Agent Connect's own development lock had the same
  advisory, through `@earendil-works/pi-coding-agent` 1.0.0; its commit `82d6a14` resolves it (above). The kit installs
  nothing from that lock: `install.sh` links Agent Connect's `node_modules` to Pi Web's, and installs its runtime from
  `runtime/package-lock.json`, which had no finding. Nothing was run for the 94 packages of the Omnigent
  lock (only its first comment line changed since 0.2.19) or for the dependencies of the bundled plugin.
- **What the tag check cannot know.** It compares files with their recorded hashes and the commit with the last reviewed
  one. Whether the commit that this page names was really reviewed, by whom and how well, no program here can tell: agents
  of the same kind, running the same model, write the source and this page.
- **Imprecise statements in files that cannot change after the last reviewed commit** (round 4). `docs/TESTING.md`,
  "0.2.20 prepared": the record of the owned suites on `ec00bb8` does not say that, on this machine, its two failures are
  the second failure of one test on one commit, and its load figure is not in the stored results (above); "a `PATH`
  without the live installation": the first entry of that `PATH` was the live installation's own Node folder, which holds
  `node`, `npm`, `npx` and `corepack` and no command of Pi Agent (the next sentence says that this Node ran in place); the
  record counts four transient units, and also says that the third reviewer's two statements about systemd were seen again
  with transient units, of which no script is kept (the fourth reviewer saw both again with five units of its own); "two
  statements … were wrong": three things were corrected, two cross references and a reason; `tests/intel-mac.sh` "33 of 33"
  includes one line that says SKIP, and the offline 27 two; "62 with the real Pi modules checks" is to be read "62 checks
  with the real Pi modules". `docs/RELEASE-PREPARATION.md` says in two places that the pin chain is recomputed "with the
  repository's own tools, in a commit of its own": the tools are the integrator's, kept outside the repository, and in
  `ec00bb8` and `1098963` the chain shares its commit with `docs/TESTING.md`, which it binds. It and
  `docs/OMNIGENT-PATCHES.md` say "253 scenarios" where the suite has 254 (the last was added for F8). If
  `woow-native-connection.service` lost its `TimeoutStartSec=` line, `tests/test_local_resume.py` would stop with an
  `AttributeError` and not an assertion. The open items at the end of `docs/TESTING.md` say that this page is still the
  page of 0.2.19, which was true at the last reviewed commit. This page is the current account; other statements of those
  files may have gone stale too.

What 0.23.0 and this release leave as they are (`docs/OPERATIONS-GOTCHAS.md`, sections 27 and 28):

- **The model menu.** The web page that ships with Omnigent 0.23.0 has no model menu for Antigravity; the kit's patch adds
  the host side only, for a server whose page has one.
- **Archiving a conversation removes its folder.** A 0.23.0 server asks the host to remove the folders and the upload caches
  of a Codex, Pi or Antigravity conversation when it is archived (after the 8 s in which Undo works), when an agent closes
  it, when a side chat is stopped and when it is deleted; whether an unarchived conversation can be continued was not
  tried. The folders of conversations that are abandoned without being archived are never removed, and the secret material
  in them (the bridge token, the tool relay file) stays too.
- **Two limits of 0.16.0 that 0.23.0 ends** (a message from a narrow screen reported as not delivered; no Omnigent tools in
  Codex, Pi and Antigravity conversations with session-home) were tried once each for 0.2.19 on a test bed with a real agy
  (the first only for one message of one kind, not from a phone; the second only for Antigravity), and on no real host.
- **Install roots.** Only the omnigent stage is refused over a root with a blank; a path of more than 74 characters and a
  symbolic link in it are still not looked at, and the plugin's guard refuses the Omnigent after the download; a root with
  a blank and a data directory without one is not supported.

Findings of the reviews of this release that are left as they are:

- **F9.** The manual live probe of the shared runtime (`tests/live-probe.mjs`, not run by `npm test`) reads
  `PI_SHARED_LIVE_PROBE_CALLS` only after it has started the bridge: a value that is not valid JSON still overwrites
  `live-probe.json` with what the probe has, and the JSON error is not worded. For the shared runtime's next version: it
  is in the package, and only a person runs it.
- **Round 3, the nits left as they are.** The start's line that the patch step ran as `ExecStartPre=` is written also when
  that step failed; `tests/omnigent-fresh-install.sh` pins the order of the two lines, which systemd does not need, and its
  check with `systemd-analyze verify` covers only `ExecStart=`, because that check does not look at a command with the
  "-"; the doctor prints a patch's last line without taking out control characters (the line comes from the kit's own
  scripts and the local file names and versions).
- **Round 1, kept on purpose and left.** The hardware that tests ran on (a board or Mac model and its year, the CPU, the
  memory) stays in the records of the tests, in `docs/n100-deployment.md` and in comments that quote a measurement: the
  measurements depend on it, and it names a kind of machine, not whose. The other nits that were left: the letters of test
  hosts, which differ between the repositories; script names in a configuration file of Agent Connect; the labels of the
  maintenance records; and model names in Agent Connect that are in Pi's public catalog.

Minor findings of the review of 0.2.19 that this release leaves open (as the page of 0.2.19 words them):

- **R4K-1.** The refusal of an install location with a blank says that every other stage works there; the stages `piweb`,
  `clis`, `shared`, `paseo` and `antigravity` were not run over such a location (a static read of `install.sh` found no
  unquoted use of the path).
- **R4K-3.** The model switch decides that the input box is mounted from the two lowest rules of the pane, while its search
  for the box looks higher; a status widget with a rule of its own under the box would make a pick with a draft in the box
  wait 7.5 s and answer "still starting" and not "clear the input box". Nothing is typed. No such widget was seen.
- **R4K-4.** An install root with both a blank and a `$` gets `$$` in the first word of `ExecStart=`, which systemd cannot
  run. The third round of this release found it again (`pa_unit_exec` in `lib/common.sh`), and the new `ExecStartPre=` line
  has it too, where the "-" hides it.
- **M4-3.** A `%` in an install root without a blank is read by systemd as a specifier; only a path with a blank is quoted.
  Found again by the third round of this release.
- **R4K-7.** The rehearsal's clean-up signals every process-group id it ever recorded, including ones that ended long ago.
- **R4P-1.** macOS: on a framework or Homebrew Python, the runners, the native MCP bridge and hooks that are started with
  `-m` are not counted by the plugin's scan of what still runs from the old copy; the old copy is kept, so nothing is lost.
- **R4P-2.** On a Mac every `HOST_PROCESS_MISMATCH` becomes "quit the host by hand", also where there is no host to quit
  (an old receipt whose process id another process has taken), and the refusal repeats until the receipt is removed by
  hand.
- **R4P-3.** A put-back of the launcher links that fails or is cut short is not tried again: the next start installs in
  place and keeps no old copy, so the way back is lost without a warning.
- **R4P-4.** The notice for a waiting copy (`copy-waiting`) lacks the sentence that the next command is to be run in an
  ordinary terminal.
- **Round 4 of 0.2.19, open items.** The plugin's own `CHANGELOG.md` inside the vendored archive still calls the extra
  rehearsal scenarios scratch scripts; a plugin command killed between making its lock directory and writing its owner file
  leaves a lock that the next start counts as held for 60 s (`OPERATION_BUSY`), and the temporary file of a killed write
  stays in `replace/`; the sizes in the documents (565 and 600 MiB) are above what the rehearsal measured (451 and 463
  MiB); ten retention cases of the plugin's UI installer fail where `/proc/1/cwd` is not readable.
- **N5-1.** After the server asks the runner to reset a session's agent cache (an MCP server added, replaced or deleted),
  the runner cannot name the conversation's harness for a moment; a pick then, with nothing in flight, is answered with the
  release's own 204, which the server counts as applied. Read in the code, not tried.
- **N5-2.** The wait for the harness polls only the harness: it waits the full 3 s even when the message has ended, and
  then answers 503 `session_not_ready`.
- **N5-3.** agy's working marker is read once, before the typing; an agy turn of its own that starts after its footer was
  read and before Enter is not seen.
- **RT6-M1 and F3.** A first pick on a conversation that has gone to sleep waits for agy to start: 4 to 8 s with a history,
  8 to 10 s without one, and 23 to 25 s for a conversation that has no agy conversation id yet, because of a 20 s wait for
  a cold start that the patch documents; the page's own timeout on such a pick was not tried.
- **Cosmetic.** The reason `row_not_selected` names the catalog's display name even when agy's list spells it otherwise.

R6-1 and R6-2 of that review are fixed in this release (`docs/RELEASE-PREPARATION.md`, "0.2.20"). Limits of 0.2.18 that
0.2.19 carried, and that neither release changed or examined again, stand as the page of 0.2.18 words them
(`git show v0.2.18:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`): agy's MCP file and the failures behind agy; login and first
screens per HOME, and a login in the Linux desktop keyring that Omnigent does not see; the copies of the login; full
access as Paseo's default for Antigravity; what the hash check is for; slow machines; the Mac without an Antigravity
login; earlier test builds; a Node that is kept on an upgrade from 0.2.17 or earlier; the scope and the details of the
first-run patch (F5, F6, F11), the missing timeout of the patch block (F12), the symlinked wrapper (F14), the macOS
packager's sanity loop (N4) and root; and hosts patched by hand before 0.2.18.

## For a person who reviews it later

A later review by a person is welcome and would be recorded here with its exact commit. What to bind:

1. The commit and tree on GitHub, and every frozen component and installer row against that tree: path, mode, byte
   length, Git blob and SHA-256. Read the changed code, not just the hashes. The difference from 0.2.19 is
   `git diff v0.2.19 1098963c116ed873b1949224af74398de1f10e2a`.
2. The 50 installer inputs, the 36 component rows, the installed Linux Omnigent overlay inventory (46 members: the 43 files
   of the plugin archive and 3 `.orig` files), the package manifest and the exact component commits. Reproduce each
   archive from its source without installation scripts: `npm pack --ignore-scripts --offline` (npm 10.9.9) of
   `git archive` of its repository at the manifest's source commit, under `umask 022`, gives the archive byte for byte.
   Check both adapter patches and the Agent Connect runtime lock and revision.
3. The plugin's replacement of Omnigent and its way back, in the archive's `src/upgrade.mjs`, `src/replace.mjs`,
   `src/runtime.mjs` and `src/upgrade-text.mjs`, and the kill sweeps of `tests/upgrade-rehearsal.sh` and
   `tests/upgrade_rehearsal_crash_at.mjs`: nothing is deleted before the new copy is accepted, a kill at any point is
   finished or undone at the next start, and the old copy is kept as `uv/tools/omnigent.previous` for the time stated.
4. The kit's five patches to Omnigent's files: each patch program against the files of the 0.23.0 package
   (`tests/fixtures/omnigent-0.23.0/SHA256SUMS`), its version gate and its anchors, and that the step
   `rootfs/bin/omnigent-apply-patches.py` leaves a patch that a running host could not load yet for the next start. For
   the model switch, what is typed into agy's terminal and when (`/model <id>`, Enter, and the keys that clear the box),
   that agy's list and its key hint are read only under the box, and that the text of 0.2.19 is replaced in place only by
   its exact SHA-256.
5. The unit order on Linux: the lines that `stage_service` of `install.sh` writes for `pi-web.service`, the three ways of
   starting `rootfs/bin/pi-web-start.sh`, the refusal of an older start script, and `pa_unit_exec` (`lib/common.sh`).
6. `pi-agent doctor` (`rootfs/bin/pi-agent-doctor.mjs`): what it runs (the patch step with `--check --strict` under the
   Omnigent tool's interpreter) and that it writes nothing.
7. The release route: the controller's `release` (the title and the acceptance paragraph name `VERSION`; no other release
   in that paragraph; the bounds on Git), the workflows (`.github/workflows/deployment-ci.yml`, `release.yml`,
   `macos-installer.yml`) and the pin chain.
8. The first-run wizard wording against the code: `docs/OPERATIONS-GOTCHAS.md` section 24, `docs/ANTIGRAVITY.md` and the
   two docstrings must say exactly what the patch does and nothing more reassuring.
9. Identity, commit and tree, digests, what was read, open limits and the disposition. A self-consistent lock or a green
   test is not a review.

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

`candidate-packages/` holds the three archives of the manifest and nothing else; the two tests that need the older
plugins read them from the commit of 0.2.19, so they need a clone with that history. The suites of the patches and of the
upgrade need the environment that `bash tests/ci-real-environment.sh` builds (the real Omnigent 0.23.0 package);
`docs/TESTING.md` lists every suite with its count. Run the owned process and custody suites only in an isolated
environment with system Python's pidfd support, after reading `wc -c < /proc/net/tcp`. The controller treats the source
archive as provenance metadata and does not open it during admission; compare its bytes and members with the freeze. The
fixed owned scenario does not install or execute agy.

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
   whole page; `tests/test_owned_ci_authority.py` checks both. The title and the paragraph of the second name the release
   that `VERSION` holds, and that paragraph names no other.
2. This page is frozen too. So after the last edit the freeze, the source archive, the handoff and the consumer lock are
   made again, in this order, with the classification that the record supports. No script in this repository does it; for
   0.2.20, as for 0.2.19, it was done with scripts kept outside the repository, which take the file modes from the Git
   index (so the result does not depend on the umask) and have a check mode that rebuilds the documents in memory and
   compares them with the committed ones.
3. Before the tag, in a complete clone made under `umask 022`, the controller has to answer with the classification and
   the commit: `/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release "$(git rev-parse HEAD)"`.
   A manual run of `release.yml` on the branch, with the content of `VERSION` as its `version`, prints the same answer on
   all three platforms and publishes nothing.
4. Before the tag, the source commit of each of the three components (`candidate-packages/manifest.json`, and
   `PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT` in `lib/pins.sh` for the plugin) has to be in the history of its repository's
   `main`, as under "The bundled components".
