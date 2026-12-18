# Source authority of 0.2.19: who reviewed it, and what that does not cover

This file keeps its draft-era name because the source lock binds its path.

**No person has reviewed the source changes in this release.** AI agents wrote them. Other AI agents, which did not
write them, reviewed them in six rounds. AI agents ran the tests, and drove a real agy in scratch environments (five runs
by testers who did not write the code, and two more by the fixers of rounds 5 and 6 on their own changes). When this page
was written, no CI check had run on this change (the agents that prepared it did not push it), and none of these had been
tried: a host that `install.sh` installed, a Mac, a Windows or WSL2 machine, a real Omnigent server, a real browser. The
repository owner accepted, on 2026-12-17, that the release is published once the tests and the AI review of it pass,
knowing that no person reviews the source (the acceptance is recorded below). The lock records this as
`AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`, so that the release is never recorded as plainly "reviewed".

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

For 0.2.19 the owner's acceptance, below, asks that the tests and the AI review pass. Condition 1 is met as far as the
review record below shows: rounds 1 and 2 read the whole difference from 0.2.18, and each later round read the fixes of the
round before; every blocker and every important finding is fixed, except the old internal details in public content that
the owner decided on 2026-12-19 to leave to 0.2.20. Condition 2 is only partly met: the local suites passed on the last
reviewed commit (apart from the one test of the authority suite that fails on purpose while this page is about another
release), but no CI check had run on it, and agy was exercised in scratch environments and not on real hosts ("What was
run" below, and "Known limits"). Condition 3 is the acceptance itself.

`DRAFT_SOURCE_ONLY` still blocks: the controller refuses it before any target runs. `release.yml` asks the same
controller before it builds a tag (`release COMMIT`), and stops unless the recorded classification is one of the two
operational ones, every bound file still has its recorded content, the checkout is exactly that commit, this page is
about the release that `VERSION` names (its title and its "Accepted by the repository owner" paragraph name that release,
and that paragraph names no other), and the commit differs from the last reviewed one only in the files of the record.
Changing a frozen file after the review needs a review of that change and a new freeze.

The controller binds 91 files by their hashes, not the whole tree: the 51 installer inputs, the 36 component rows and four
more. For all the others `release COMMIT` compares the commit with the last reviewed one, which the review record below
names in a line of its own. The two may differ only in the five files that record the review: this page,
`tests/owned-acceptance-component-source.json`, `tests/owned-acceptance-component-source.tar.gz`,
`tests/owned-acceptance-component-handoff.json` and `scripts/owned-ubuntu-acceptance-ci.lock.json`. By hand:
`git diff --name-only --no-renames REVIEWED TAGGED`. A change made after the last reviewed commit to `README.md`, to
`docs/RELEASE-PREPARATION.md` or to any other file that the lock does not bind therefore makes the gate hold
(`CHANGED_AFTER_REVIEW`); a change to a file that the lock binds, such as `docs/TESTING.md`, holds it as
`SOURCE_PIN_DRIFT` (both were tried on the commit that carries this page, in a copy that was never pushed). This is why
the statements in those three files that went stale after the last reviewed commit are listed under "Known limits" and
were not corrected.

The reviewed commit also has to be in the history of the tagged one, so the pull request needs a **merge commit**. After
a squash or a rebase the tag is refused (`REVIEWED_COMMIT_NOT_IN_HISTORY`); tag the last commit of the pull request then,
or a merge commit that has it as a parent.

Neither label is production, WSL2, reboot, provider or real-account approval.

## Review record

All reviewers were AI agents. No person took part in the reviews, and no approval by a person is recorded for this
change.

The authors were AI agents running Claude Sonnet 5.5: each of the 146 commits since 0.2.18 (13 of them merges) names it in
its `Co-Authored-By` line. The reviewers, the skeptics and the testers were other agents, started with the same model
setting (`sonnet`, maximum effort). They did not write the change, but they come from the same maker and, as far as that
setting shows, the same model, so they can share the authors' blind spots. In each round the reviewers worked
separately on a clean clone, ran the suites and their own experiments, and in rounds 1 to 4 other agents (skeptics) then
tried to refute every finding; rounds 5 and 6 had one reviewer each and no skeptic. From round 2 on, a separate tester drove
a real agy; the table numbers those runs 1 to 5, and "What was run" says what else was run on one. A finding is a blocker
(must not ship), important (to be fixed before the release or disclosed) or minor (wording or polish); the skeptics rated
them again. `docs/TESTING.md` has sections for the review rounds 2 to 6 and for the integrations between them: the fixes,
what was run on them and what was not.

| Round | Commit that was reviewed | What was looked at | Findings, and what became of them |
| --- | --- | --- | --- |
| 1 (2026-12-18, run `wf_b409c152-3f3`): 4 reviewers, 4 skeptics | kit `3cc8977558195d76418d671d187e823a17668ddd`, plugin `beda9dda0149884f7984bbd086885b899b577b76` | the whole difference from 0.2.18 (`1c49d2a`) and, for the plugin, from its commit of that release (`18cafac3f7e9d3c796470dc3c2d3e9fdb7080716`), in four parts: the upgrade path, the patches, safety, tests and documents and release | 20 reported (8 important, 12 minor). The skeptics confirmed 19 (3 important, 16 minor, after rating them again) and refuted 1, and added 24 notes of their own, two of them marked as possibly important. Fixed in two passes: the kit's `3cc8977..237aad2` and `237aad2..bb99148`, with the plugin builds of its source commits `0aac105` and `c8213d3` |
| 2 (2026-12-18, `wf_50d9b6a2-1ad`): 3 reviewers, 3 skeptics, real agy run 1 | kit `bb9914813f1ea493df15e7b677fb4b91b6e25234`, plugin `c8213d3133339312c34ddab1fffa31d2326e4241` | the whole difference again, with the fixes of round 1 in it, in three parts (the model switch, the upgrade path, release integrity); and the first run of the model switch against a real agy | 25 reported (8 important, 17 minor). The skeptics confirmed 24 (7 important, 17 minor) and left 1 undecided, and added 7 of their own (1 important). Real run 1: 13 cases, 12 passed, 1 failed (important). Fixed in the kit's `4177797..4d3f10d` and the plugin's `c8213d3..d23a1eb` (`4177797` follows `bb99148` and vendors the plugin build of `c8213d3`, in `72e87b8`) |
| 3 (2026-12-18, fixes `wf_41341ee1-c83`, review `wf_302d955f-ccc`): 2 reviewers (kit, plugin), 1 skeptic, real agy run 2 | kit `4d3f10d7853b421167ca824ba90eb6dca1cad495`, plugin `d23a1eb29954ff3b9d9160717de0db0897718389` | the fixes of round 2 (kit `4177797..4d3f10d`, plugin `c8213d3..d23a1eb`), and whether they fixed what they were for | 14 reported (1 important, 13 minor). The skeptic confirmed 12 (all minor: the important one was rated minor), refuted 1 and left 1 undecided, and added 2 of its own (1 important, 1 minor). Real run 2: 10 cases, 8 passed, 2 failed: the wake case of the candidate (0 of 5, a blocker) and one of two diagnostic experiments on scratch changes; one more minor finding. Fixed in the kit's `4d3f10d..2b0b901` and the plugin's `d23a1eb..bf82010` |
| 4 (2026-12-19, `wf_28b38583-dfa`): 2 reviewers, 1 skeptic, real agy run 3 | kit `2b0b9015920beeb8311414af23930c6f02fff824`, plugin `bf82010e2c0832db9faad671822de5cc097ea2d5` | the fixes of round 3 (kit `4d3f10d..2b0b901`, plugin `d23a1eb..bf82010`) | 12 reported (kit 7, plugin 5; all minor). The skeptic confirmed all 12 (10 minor; 2 raised to important, both old internal details in public content) and added 3 (1 important, 2 minor). Real run 3: 9 cases, 6 passed, 1 blocked, 2 failed (a blocker and an important finding), and one more minor finding. The blocker and the important finding were fixed in the kit's `2b0b901..90c6eb5`; the minor findings and the old internal details are under "Known limits" |
| 5 (2026-12-19, `wf_97f90028-7fc`): 1 reviewer, no skeptic, real agy run 4 | kit `90c6eb50ce5c2dd71d6f8cea6a6d5724304df81d`; the plugin had not changed | the fixes of real run 3 (`2b0b901..90c6eb5`) | 3 reported (all minor), and the confirmation that the blocker, the important finding and a wrong sentence in round 4's documents (R4K-2) were fixed. Real run 4: 7 cases, 6 passed, 1 failed (important). Fixed in the kit's `90c6eb5..8902832`; the three minor findings are under "Known limits" |
| 6 (2026-12-19, `wf_ef9d1983-f8e`): 1 reviewer, no skeptic, real agy run 5 | kit `890283262f9cb6f9b920db61e2c502e016937ae4`, the last reviewed commit; the plugin had not changed | the fix of real run 4 (`90c6eb5..8902832`) | 2 reported by the reviewer and 1 by the tester (all minor, under "Known limits"). The reviewer confirmed the fix and that the documents' text on the window after an agent reset and on agy's own turn (N5-1, N5-3) is accurate. Real run 5: 24 cases, all passed. Nothing was fixed after it |

The reviewers and the skeptics reported no blocker. The real agy runs found two (runs 2 and 3) and three important findings
(runs 1, 3 and 4). Every blocker and every important finding is fixed, except the old internal details in public content
(R4K-5, R4P-5, M4-1, and M4-2 of the same class), which the owner decided to leave to 0.2.20 (below). Where each was fixed:

- *Round 1, important.* The first candidate of the plugin replaced the working Omnigent with `uv tool install --force`,
  which removes the old environment before the new packages are fetched: a failed download, a kill or a timeout left a
  host without Omnigent. Fixed in the plugin build of source commit `0aac105`, vendored in `b723c24`: it fetches first,
  installs offline from that download and keeps the old copy.
- *Round 1, important.* `pi-omnigent repair --update` stopped the host and left it stopped when the replacement was refused
  or failed. Fixed in the same build: a refusal for low disk comes before the host is stopped, and when the replacement is
  refused or fails the plugin starts the old host again from its receipts and says so. Later builds also look, before they
  stop anything, for what the stop would not end.
- *Round 1, rated important by the skeptic.* An empty directory in the Omnigent tool environment that the reviewer used as
  a read-only reference would have made the plugin's guard refuse it. It was a condition of that environment and not a
  defect of the kit; nothing was changed.
- *Round 1, a skeptic's note, possibly important.* The plugin's check "does something still run from the old copy" can be
  tripped by a process that lives outside the host's own control group. It is not changed; the replacement then waits and
  the notice names the process (`docs/OPERATIONS-GOTCHAS.md`, section 28).
- *Round 1, a skeptic's note.* No way back from 0.23.0 to 0.2.18 existed or was written down. Written down in `9c31d5f`;
  built into the plugin from round 3: it keeps the old copy and `pi-omnigent repair --rollback` puts it back (`e9f6381`),
  and a rollback is recorded before anything moves (`9f8195a`). It was tried in part (below).
- *Round 2, important.* The model switch had never been run on a real agy. The first real run was made in this round; seven
  were made in all ("What was run").
- *Round 2, important.* On macOS the plugin's `pi-omnigent repair --update` could not stop the host (its stop path read
  `/proc`), and its process scan built a pattern that POSIX regular expressions reject. Fixed in the plugin builds `d23a1eb`
  and `bf82010` (vendored in `e9f6381` and `9f8195a`): the host is recognised from its receipt, and where it cannot be
  recognised the plugin asks for it to be quit by hand once (`quit-by-hand`). None of it was run on a Mac (R4P-1, R4P-2).
- *Round 2, important, release integrity (four findings).* The tree vendored one plugin build while the documents named
  another: the builds were vendored in turn (`72e87b8`, `e9f6381`, `9f8195a`), and since `26ee70b` the plugin's source commit
  is a pin of `lib/pins.sh` that `tests/artifact-manifest.test.mjs` compares with the manifest. The review page was still the
  page of 0.2.18, and the gate would have passed a page whose version string had only been refreshed: since `8f60027` and
  `8d9df04` the gate asks that the title and the acceptance paragraph name the release, and that paragraph no other; this page
  replaces the old one. Statements about the state of the release sat in files that cannot change after the reviewed commit:
  written as procedures in `d3e6de3` and `2f8ef3e`; what went stale anyway is under "Known limits". The step that fails on
  purpose while the page is about another release stopped the CI job before the others ran: the authority suite runs last
  now (`7eb1ff2`).
- *Real runs 1 to 4 (rounds 2 to 5), important and blocker.* A model pick as the first action on a conversation that had
  gone to sleep did not work. Run 1: a booting agy was called busy (fixed in `45e108b`). Run 2, a blocker: agy's model list
  stayed empty after a cold start until a keystroke, 0 of 5 picks (`8260448`). Run 3, a blocker: 11 of 12 first picks on a
  woken conversation with a history were refused as busy, because the runner's table of the terminal's status, which a
  replayed history fills, was read as work; and, important, a pick 0.1 s after the first message of a new conversation was
  answered with success although nothing had been typed (`f270cbb`). Run 4, important: a pick failed when agy's own list and
  its model catalog spelled one model's name differently, 3 of 8 picks of one model family (`03af796`). In run 5 all 15
  counted first-action picks on woken conversations switched on the first try.
- *Round 3, rated important by the reviewer and minor by the skeptic.* Refusing a blank in the install location for every
  stage list stopped updates of installs that never use Omnigent, a regression against 0.2.18. Fixed in `91e2783`: only the
  stage that cannot work there is refused.
- *Round 3, a skeptic's note, important.* Public documents named internal details of the maintainer's own deployments.
  Made generic in round 4 as far as the fixer could (`7f04f22`, `b90e8dc`; reported as partly fixed); what round 4 found of
  the same class is the owner's decision below.
- *Round 6.* No blocker and no important finding.

**What was run.** All of it by AI agents, in clean clones made under `umask 022`, one suite at a time, with `HOME` and
`TMPDIR` in a scratch folder and without the variables of a live installation. On the last reviewed commit:

- the kit's matrix of 34 runs, in an environment built from the hash lock with the real Omnigent 0.23.0 package and with the
  suites' offline switch set, every exit status 0 (the counts are in `docs/TESTING.md`, "Round 6 of the model switch");
- the six owned suites: native acceptance 46 tests OK; authority 78 tests, 77 OK and the one that fails on purpose while
  this page is about another release; process custody 45 OK; custody 66 OK; process lifecycle 21 OK; suite reaper 23 OK;
- the model-switch suite `tests/omnigent-agy-model-switch-patch.sh`: 84 passed, 0 failed, among them 245 scenarios on the
  real package, and 20 deliberate changes to the patch that the fixer made, all caught;
- the reviewer of round 6 ran the model-switch, apply-patches (107), composition (35) and pin-consistency (13) suites and
  the pin chain in check mode on that commit as well, with the same results; he did not run the owned suites, the
  model-options suites, the rest of the matrix, the upgrade rehearsal or the plugin's suites, and did not repeat the real run;
- the upgrade rehearsal (the real uv, no server) was last run in round 4; rounds 5 and 6 changed neither the plugin nor any
  installer pin that it touches;
- the model switch, the one part of this release that types into agy's terminal, was run against a real agy 1.5.25 in real
  tmux, in scratch environments: a host started the way the plugin starts it, the kit's five patches applied to an
  environment built from the hash lock, a loopback copy of a 0.23.0 server's code, and the page's calls replayed over HTTP.
  Five runs were made by testers who did not write the code (runs 1 to 5 of the table). The fixers of rounds 5 and 6 also
  ran their own changes on a real agy; `docs/OMNIGENT-PATCHES.md` calls those two its fourth and fifth real run, so its
  numbers are not those of this page. Run 5 was made at the last reviewed commit: 24 cases passed; 15 first-action picks on
  woken conversations all switched on the first try; 8 picks made under spellings that disagree on purpose switched; a pick
  with a draft in the box was refused and the draft kept; the model was switched back. The round-6 fixer's own run (27
  picks) agrees. The account's quota was used up from run 4 on, so no turn ran on a model in the last runs.

Last reviewed commit: `890283262f9cb6f9b920db61e2c502e016937ae4`

Accepted by the repository owner on 2026-12-17: to publish this change as 0.2.19 once the tests and the AI review of it
pass, knowing that no person has read or reviewed the source.

On 2026-12-19, after the fourth round, the owner decided to publish 0.2.19 first and to leave the old internal details in
public content to 0.2.20: they are recorded under "Known limits" and do not hold this release. The published history is
not rewritten.

## What changed since 0.2.18

`docs/RELEASE-PREPARATION.md` ("0.2.19") lists it for users. From 0.2.18 (`1c49d2a`, the tag `v0.2.18`) to the last
reviewed commit: 146 commits, 121 files, 27,477 lines added and 824 removed, most of them tests, fixtures and documents.
For a reviewer, the parts that carry risk are:

- **Omnigent 0.16.0 to 0.23.0.** `lib/pins.sh` and `vendor/omnigent-requirements.lock` (94 packages in 96 pins; four pins
  change: `omnigent`, `omnigent-client` and `omnigent-ui-sdk`, and `certifi`). `tests/omnigent-pin-consistency.sh` names the
  pair of places that disagree. A running host keeps the Omnigent it started with: each host needs one restart, which ends
  the conversations that run on it.
- **The bundled plugin `0.3.45-antigravity.0`** replaces the Omnigent that it manages when that is another release, when
  nothing runs from it and when the disk has the room. It downloads the new release first (checked against the kit's hash
  lock when the lock pins that release), sets the old copy aside, installs the new one offline, accepts it only when its
  guard, its launcher's version and an import check pass, and keeps the old copy as the way back
  (`pi-omnigent repair --rollback`) until a host that the plugin started has connected from the new one, for 7 days at most.
  Its first installation on a machine that has no Omnigent pins versions and checks no hash.
- **Dependencies pinned on every platform.** `rootfs/bin/pi-agent-env.sh` sets `PI_OMNIGENT_UV_CONSTRAINTS`, and the plugin's
  model-options hook patch makes the one-line edit that passes it to uv, the same that the darwin patch makes; the same patch
  changes the message of a failed plugin install when the disk is nearly full.
- **Five kit patches to Omnigent's files, applied by one step.** `rootfs/bin/omnigent-apply-patches.py` is run by
  `rootfs/bin/pi-web-start.sh` at every service start and by the plugin's hook right after its own installation: the Pi model
  options, the Antigravity first run (now gated to 0.16.0, 0.23.0 and 0.24.0), the Antigravity model switch, port detection and
  instructions (`docs/OMNIGENT-PATCHES.md`). Each is gated by the version, anchored on the SHA-256 of the file it was written
  against, idempotent and all-or-nothing; the files they were written against are copies from the 0.23.0 package, with its
  licence and notice (`tests/fixtures/omnigent-0.23.0/`).
- **The model switch.** `rootfs/bin/omnigent-agy-model-switch-patch.py` adds the host side: it types `/model <id>` into the
  conversation's agy terminal and presses Enter only when agy is idle, its input box holds no draft and the requested row of
  agy's list is the highlighted one; it checks agy's answer, clears what it typed when anything fails, and answers within one
  deadline of 13 s (14 s at the most), shorter than the 20 s that the server waits. The web page that ships with Omnigent
  0.23.0 has no model menu for Antigravity; a server that has one carries its own.
- **`pi-agent doctor`** (`rootfs/bin/pi-agent-doctor`, `rootfs/bin/pi-agent-doctor.mjs`), read only.
- **The installer.** It asks for the disk space before it changes anything (about 6 GB for a new installation, about
  3.9 GiB for an update over 0.2.18); a blank in `PI_AGENT_HOME` or `PI_AGENT_DATA_DIR` refuses only the stage that cannot
  work there; the end of the installation says when the plugin has not replaced Omnigent; the omnigent stage installs from
  the plugin's own wheel cache.
- **The resume service** gives `pi-omnigent boot` up to 780 s while the Omnigent that the plugin manages is not the release
  this install pins (`rootfs/bin/pi-agent-resume.py`).
- **The release gate and CI.** `release COMMIT` asks that this page be about the release `VERSION` names and that the
  acceptance paragraph name that release and no other, reads at most 4 MiB of Git's output and ends Git after 10 s.
  `.github/workflows/deployment-ci.yml` builds the real Omnigent 0.23.0 environment and fails instead of skipping the layers
  that need it, has time limits, runs the upgrade rehearsal as a job of its own and the authority suite last;
  `macos-installer.yml` runs the disk, doctor and pin-consistency suites on the macOS runners; `release.yml` has time limits on
  its jobs.
- **Bundled components.** The next section.

## The bundled components

The three archives in `candidate-packages/manifest.json`. Two are those of 0.2.18, byte for byte: their archives and their
rows of the manifest did not change. The plugin is new.

| Repository | Source commit (bound by the manifest) | Version | Where it stands |
| --- | --- | --- | --- |
| WOOWTECH/pi-agent-shared-runtime | `d82f9eccd531d2ca532d7dbfb4d2381c8e06ef06` | `0.1.7-antigravity.0` | as on the page of 0.2.18: merge commit `bc1f2a25418ceed3d308bd6c1e6e43e46fc38fed` on its `main` |
| WOOWTECH/pi-paseo-plugin (Agent Connect) | `cd886928263d9065f2d31de3f5a4c3789eb1b0fa` | `0.1.29-antigravity.0` | as on the page of 0.2.18: squash commit `9ea69a76a40cbe45044217c75e5c87bc9a302743` on its `main` |
| WOOWTECH/pi-omnigent-plugin | `bf82010e2c0832db9faad671822de5cc097ea2d5` (tree `11ee0618f9da8524b3940c6d8eb0ab39760f9532`, 17 commits above `18cafac3f7e9d3c796470dc3c2d3e9fdb7080716`, its commit of 0.2.18's release) | `0.3.45-antigravity.0`, archive SHA-256 `9dedec54d9709ee0426a4cb30c66afdaecd0d3e29040cada19e2de4ca82334d2`, 389,029 bytes, 43 files | **to be merged before the tag**: the agents that prepared this release had no evidence that the commit is in the history of that repository's `main` |

The plugin's source commit has to be in the history of its repository's `main` before the kit is tagged, merged with a
merge commit and not squashed or rebased (`docs/RELEASE-PREPARATION.md`, "Before the tag"): `git merge-base --is-ancestor
bf82010e2c0832db9faad671822de5cc097ea2d5 origin/main` has to exit 0 in a fresh clone of the plugin's repository. Until it
has, this page does not call the plugin merged. AI reviewers found the 43 files of the vendored archive byte for byte equal
to `git archive` of that commit. The versions stay `*-antigravity.0`; none of the three has a tag or a release of its own.

## Known limits (not fixed)

What the evidence does not cover:

- **No CI.** Nothing of this change had been pushed by the agents that prepared it, so none of the repository's workflows had
  run on it: not the deployment job, not the macOS installer job, and not the owned Ubuntu acceptance on a real target.
- **No host.** No host was installed by `install.sh` from this commit and none was restarted onto Omnigent 0.23.0; no Pi Web
  that starts the plugin, no host of 0.2.18 that is replaced while it runs, and no maintenance of a running host was seen.
  `pi-agent doctor` ran on stand-in processes and folders only.
- **The replacement and the way back, in part.** The plugin's replacement was run as its own `pi-omnigent install-dependencies`
  command, with the real uv and the real network, in scratch folders and without a server (`tests/upgrade-rehearsal.sh`; the
  last run was in round 4, on the bundled build). The step in which a host connects from the new copy to a real Omnigent 0.23.0
  server on the loopback interface was done by hand once, on 2026-12-18, against an earlier build of the plugin (`d23a1eb`); no
  script is kept for it and it was not repeated on the bundled build. The installer of 0.2.18 was not run over an install of
  0.2.19, and whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote was not tried.
- **No Mac, no Windows or WSL2.** `tests/macos-installer.mjs` and the macOS workflow did not run; the plugin's Mac paths were
  run only against test doubles. Nothing here covers a signed or notarized macOS package. The macOS package installs agy
  with a new Pi Agent when the Mac has none and cannot leave it out.
- **No real server, no real browser.** The model switch was run against a loopback copy of a 0.23.0 server's code, with the
  page's calls replayed over HTTP, so the page's own timeouts and rendering were not tried.
- **No turn on a model in the last runs.** The account's quota was used up from run 4 on, so every turn ended in the
  quota error and the histories hold failed turns; the conversation ids that agy's reader would record were set by hand for
  four conversations of run 5. The replay of a long history that overlaps the typing, an agy approval prompt and
  `session_not_ready` on a real agy were not seen. Only agy 1.5.25 was run, and that it reads the rule file that the
  instructions patch writes was not verified.
- **The plugin's own tests** are not run by this repository's CI, and no run of the plugin repository's CI for the bundled
  source commit is known to these agents. Its first installation on a machine without an Omnigent checks no hash.
- **The owned suites depend on the load of the machine and on the size of `/proc/net/tcp`.** Their processes get short time
  budgets; on a loaded machine they failed with `TEARDOWN_UNCERTAIN`, `COMMAND_DEADLINE` or `CUSTODY_DEADLINE`, and above about
  1,000,000 bytes of `/proc/net/tcp` with `CUSTODY_READ_BOUND` (`docs/TESTING.md`, "Re-run policy for the owned suites"). The
  `sleep` case of `ProcessTests.test_command_failure_output_and_time_bounds` in `tests/test_owned_native_acceptance.py` gives
  its supervisor 0.1 s and can only turn a check red; run it again.
- **Dependency audit.** Not run again for 0.2.19. The audit of 2026-12-15 (`npm audit` on Pi Web 0.10.0 with the combined
  patch: none in the production dependencies, 12 in the development ones, 5 low and 7 moderate, none high) is for the Pi Web
  that this release still pins. Nothing was run for the 94 packages of the Omnigent lock (four pins changed; their hashes were
  compared with the ones PyPI lists) or for the dependencies of the bundled plugin.
- **What the tag check cannot know.** It compares files with their recorded hashes and the commit with the last reviewed one.
  Whether the commit that this page names was really reviewed, by whom and how well, no program here can tell: agents of the
  same kind, running the same model, write the source and this page.
- **Stale statements in files that cannot change after the last reviewed commit.** `docs/RELEASE-PREPARATION.md` says in
  four places that the real agy was run twice and that the later changes have not met one (it was run seven times, and the
  later changes have met it), and gives the deadline of the model switch as 14 s (15 s at the worst; the code and
  `docs/OMNIGENT-PATCHES.md` have 13 s and 14 s); the open items at the end of `docs/TESTING.md` say that this page is
  still the page of 0.2.18, which was true at the last reviewed commit. This page is the current account; other statements
  of those files may have gone stale too.

What 0.23.0 and this release leave as they are (`docs/OPERATIONS-GOTCHAS.md`, sections 27 and 28):

- **The model menu.** The web page that ships with Omnigent 0.23.0 has no model menu for Antigravity; the kit's patch adds
  the host side only, for a server whose page has one.
- **Archiving a conversation removes its folder.** A 0.23.0 server asks the host to remove the folders and the upload caches
  of a Codex, Pi or Antigravity conversation when it is archived (after the 8 s in which Undo works), when an agent closes it,
  when a side chat is stopped and when it is deleted; whether an unarchived conversation can be continued was not tried. The
  folders of conversations that are abandoned without being archived are never removed, and the secret material in them (the
  bridge token, the tool relay file) stays too.
- **Two limits of 0.16.0 that 0.23.0 ends** (a message from a narrow screen reported as not delivered; no Omnigent tools in
  Codex, Pi and Antigravity conversations with session-home) were tried once each on a test bed with a real agy (the first
  only for one message of one kind, not from a phone; the second only for Antigravity), and on no real host.
- **Install roots.** Only the omnigent stage is refused over a root with a blank; a path of more than 74 characters and a
  symbolic link in it are still not looked at, and the plugin's guard refuses the Omnigent after the download; a root with a
  blank and a data directory without one is not supported.

The owner's decision of 2026-12-19, for 0.2.20:

- **Old internal details in public content** (M4-1, M4-2, R4K-5, R4P-5, and R4K-6 for the history). Public content of the
  repository, among it documents that ship inside the vendored plugin archives and some tests and their fixtures, holds
  internal details of the maintainer's own deployments and test machines. They were public in 0.2.18 or before, and the fixes
  of this release made some of those lines more generic. The review of round 4 found none among the 1,140 lines that this
  release adds to the plugin. For the kit, a search of the lines that this release adds, made when this page was written, for
  the host names, addresses, home folders and accounts that the findings list found none; it did find a few added lines that
  carry an identifier of the maintainer's gateway models (in a test and a fixture; 0.2.18 carried the same identifiers
  elsewhere) and some that say that a thing belongs to the owner of a machine. They are part of the deferral. The published
  history and two released tags keep what an earlier cleanup removed from the tree. Not repeated here.

Minor findings of the reviews, each deferred to 0.2.20 where it is a defect:

- **R4K-1.** The refusal of an install location with a blank says that every other stage works there; the stages `piweb`,
  `clis`, `shared`, `paseo` and `antigravity` were not run over such a location (a static read of `install.sh` found no
  unquoted use of the path).
- **R4K-3.** The model switch decides that the input box is mounted from the two lowest rules of the pane, while its search
  for the box looks higher; a status widget with a rule of its own under the box would make a pick with a draft in the box
  wait 7.5 s and answer "still starting" and not "clear the input box". Nothing is typed. No such widget was seen.
- **R4K-4.** An install root with both a blank and a `$` gets `$$` in the first word of `ExecStart=`, which systemd cannot run.
- **M4-3.** A `%` in an install root without a blank is read by systemd as a specifier; only a path with a blank is quoted.
- **R4K-7.** The rehearsal's clean-up signals every process-group id it ever recorded, including ones that ended long ago.
- **R4P-1.** macOS: on a framework or Homebrew Python, the runners, the native MCP bridge and hooks that are started with
  `-m` are not counted by the plugin's scan of what still runs from the old copy; the old copy is kept, so nothing is lost.
- **R4P-2.** On a Mac every `HOST_PROCESS_MISMATCH` becomes "quit the host by hand", also where there is no host to quit
  (an old receipt whose process id another process has taken), and the refusal repeats until the receipt is removed by hand.
- **R4P-3.** A put-back of the launcher links that fails or is cut short is not tried again: the next start installs in place
  and keeps no old copy, so the way back is lost without a warning.
- **R4P-4.** The notice for a waiting copy (`copy-waiting`) lacks the sentence that the next command is to be run in an
  ordinary terminal.
- **Round 4, open items.** The plugin's own `CHANGELOG.md` inside the vendored archive still calls the extra rehearsal
  scenarios scratch scripts; a plugin command killed between making its lock directory and writing its owner file leaves a
  lock that the next start counts as held for 60 s (`OPERATION_BUSY`), and the temporary file of a killed write stays in
  `replace/`; the sizes in the documents (565 and 600 MiB) are above what the rehearsal measured (451 and 463 MiB);
  `0.3.45-antigravity.0` has been vendored for four builds, which only the hash and the source commit tell apart; ten
  retention cases of the plugin's UI installer fail where `/proc/1/cwd` is not readable.
- **N5-1.** After the server asks the runner to reset a session's agent cache (an MCP server added, replaced or deleted), the
  runner cannot name the conversation's harness for a moment; a pick then, with nothing in flight, is answered with the
  release's own 204, which the server counts as applied. Read in the code, not tried.
- **N5-2.** The wait for the harness polls only the harness: it waits the full 3 s even when the message has ended, and then
  answers 503 `session_not_ready`.
- **N5-3.** agy's working marker is read once, before the typing; an agy turn of its own that starts after its footer was read
  and before Enter is not seen.
- **R6-1.** When nothing is drawn under agy's input box and a key hint is elsewhere on the screen, the fallback `near` of
  `list_rows` takes a transcript line that starts with `>` and ends with the model's id as the highlighted row; Enter is then
  pressed with no list open and the pick ends 503 `not_confirmed` (the box is cleaned) and not `list_not_open`. No other
  model can be picked that way; no real agy capture shows the layout that could let that line land Enter on another list.
- **R6-2.** In the tables of the documents' fifth real run (the round-6 fixer's own) in `docs/OMNIGENT-PATCHES.md` and
  `docs/TESTING.md` the pick back to the starting model has a row of its own although it is one of the 22 woken first
  actions: the rows add up to 28 and the stated total is 27; the totals are right.
- **RT6-M1 and F3.** A first pick on a conversation that has gone to sleep waits for agy to start: 4 to 8 s with a history
  (run 5), 8 to 10 s without one (run 3), and 23 to 25 s for a conversation that has no agy conversation id yet (run 5),
  because of a 20 s wait for a cold start that the patch documents; the page's own timeout on such a pick was not tried.
- **Cosmetic.** The reason `row_not_selected` names the catalog's display name even when agy's list spells it otherwise.

Limits of 0.2.18 that this release did not change and did not examine again beyond the six rounds. They stand as the page of
0.2.18 words them (`git show v0.2.18:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`): agy's MCP file and the failures behind agy;
login and first screens per HOME, and a login in the Linux desktop keyring that Omnigent does not see; the copies of the
login; full access as Paseo's default for Antigravity; what the hash check is for; slow machines; the Mac without an
Antigravity login; earlier test builds; a Node that is kept on an upgrade from 0.2.17 or earlier; the scope and the details
of the first-run patch (F5, F6, F11), the missing timeout of the patch block (F12), the symlinked wrapper (F14), the macOS
packager's sanity loop (N4) and root; and hosts patched by hand before 0.2.18. Not carried over, because the code or the
documents they describe changed: the four limits of the bundled Omnigent 0.16.0 (section 28, "What 0.2.19 changes"), the
limit on install roots (section 27, above), and two installations at once after an interruption and the process match of
Omnigent's agy lookup, whose behaviour with this release was not examined.

## For a person who reviews it later

A later review by a person is welcome and would be recorded here with its exact commit. What to bind:

1. The commit and tree on GitHub, and every frozen component and installer row against that tree: path, mode, byte
   length, Git blob and SHA-256. Read the changed code, not just the hashes. The difference from 0.2.18 is
   `git diff v0.2.18 890283262f9cb6f9b920db61e2c502e016937ae4`.
2. The 51 installer inputs, the 36 component rows, the installed Linux Omnigent overlay inventory (46 members: the 43 files
   of the plugin archive and 3 `.orig` files), the package manifest and the exact component commits. Reproduce each
   archive from its source without installation scripts; the plugin archive has to equal `git archive` of the plugin's
   repository at the manifest's source commit, file by file. Check both adapter patches and the Agent Connect runtime
   lock and revision.
3. The plugin's replacement of Omnigent and its way back, in the archive's `src/upgrade.mjs`, `src/replace.mjs`,
   `src/runtime.mjs` and `src/upgrade-text.mjs`, and the kill sweeps of `tests/upgrade-rehearsal.sh` and
   `tests/upgrade_rehearsal_crash_at.mjs`: nothing is deleted before the new copy is accepted, a kill at any point is
   finished or undone at the next start, and the old copy is kept as `uv/tools/omnigent.previous` for the time stated.
4. The kit's five patches to Omnigent's files: each patch program against the files of the 0.23.0 package
   (`tests/fixtures/omnigent-0.23.0/SHA256SUMS`), its version gate and its anchors, and that the step
   `rootfs/bin/omnigent-apply-patches.py` leaves a patch that a running host could not load yet for the next start. For the
   model switch, what is typed into agy's terminal and when: `/model <id>`, Enter, and the keys that clear the box.
5. The release route: the controller's `release` (the title and the acceptance paragraph name `VERSION`; no other release in
   that paragraph; the bounds on Git), the workflows (`.github/workflows/deployment-ci.yml`, `release.yml`,
   `macos-installer.yml`) and the pin chain.
6. The first-run wizard wording against the code: `docs/OPERATIONS-GOTCHAS.md` section 24, `docs/ANTIGRAVITY.md` and the
   two docstrings must say exactly what the patch does and nothing more reassuring.
7. Identity, commit and tree, digests, what was read, open limits and the disposition. A self-consistent lock or a green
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

The hash command includes retained historical fixture archives; compare only the three manifest rows as the active set.
The suites of the patches and of the upgrade need the environment that `bash tests/ci-real-environment.sh` builds (the
real Omnigent 0.23.0 package); `docs/TESTING.md` lists every suite with its count. Run the owned process and custody
suites only in an isolated environment with system Python's pidfd support, after reading `wc -c < /proc/net/tcp`. The
controller treats the source archive as provenance metadata and does not open it during admission; compare its bytes and
members with the freeze. The fixed owned scenario does not install or execute agy.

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
   0.2.19 it was done with scripts kept outside the repository, which take the file modes from the Git index (so the result
   does not depend on the umask) and have a check mode that rebuilds the documents in memory and compares them with the
   committed ones.
3. Before the tag, in a complete clone made under `umask 022`, the controller has to answer with the classification and
   the commit: `/usr/bin/python3 -I -S -B scripts/owned-ubuntu-acceptance-ci.py release "$(git rev-parse HEAD)"`.
   A manual run of `release.yml` on the branch, with the content of `VERSION` as its `version`, prints the same answer on
   all three platforms and publishes nothing.
4. Before the tag, the plugin's source commit (`PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT` in `lib/pins.sh`) has to be in the
   history of the plugin repository's `main`, as under "The bundled components".
