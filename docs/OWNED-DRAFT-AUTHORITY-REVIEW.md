# Source authority of 0.2.24: review of the opt-in removal of leftover speech models (`pi-agent prune-speech-models`) and its hint in `pi-agent doctor`

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `465cc32e4d0912ef248d5608964c5a0990dc3ba5`

Accepted by the repository owner on 2026-12-25 for native 0.2.24 only,
on the basis of the non-author AI reviews of the source named above in
pull request 37, knowing that no person reviewed the source. The owner
gave this acceptance in writing on 2026-12-25 (Taipei): by choosing that
leftover speech models get an opt-in cleanup and that a new release
follows once every check passes and a non-author review accepts the
final head, and by approving, in the same session, that the maintaining
agent (line f1008c33) writes the owner acceptance sentence for the new
native release. The agent wrote it on the owner's behalf. The owner
authorized merge and publication only if existing policy permits them
and every necessary check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.

## Scope and release requirements

The starting point is v0.2.23. The following requirements are carried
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

The source lock covers the same 68 installer inputs as 0.2.23; the rows of
`VERSION`, `rootfs/bin/pi-agent`, `rootfs/bin/pi-agent-doctor` and
`rootfs/bin/pi-agent-doctor.mjs` moved with their bytes. Its plugin
identity and the expected installed Linux plugin members are unchanged (no
bundled archive changed). The component freeze still covers 38 files; its
rows for the controller and the driver (the lock's new identity), this page,
`docs/OWNED-UBUNTU-GENUINE-CI.md` and `docs/TESTING.md` moved with their
bytes. Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

**`pi-agent prune-speech-models [--dry-run] [--yes]`** (mode
`prune-speech-models` of `rootfs/bin/pi-agent-doctor.mjs`, reached through
`rootfs/bin/pi-agent` and `rootfs/bin/pi-agent-doctor`). The only mode of
that file that writes. It removes
`<PI_AGENT_DATA_DIR or PI_AGENT_HOME/data>/pi-paseo/daemon/models/local-speech`
and nothing else, after it has shown the folder, its size and its number of
files and the owner typed `yes` on standard input (`--yes` skips the
question, `--dry-run` removes nothing). It refuses, removing nothing:

- unless voice dictation is off by what Paseo 0.18.1 reads
  (`speech-config-resolver.js`): `PASEO_DICTATION_ENABLED` of the command's
  own environment first, then `features.dictation.enabled` of
  `pi-paseo/daemon/config.json`; only Paseo's off words count as off, and no
  value, an unknown word or no `config.json` count as on (Paseo's default);
- when an explicit `PASEO_VOICE_MODE_ENABLED` or `features.voiceMode.enabled`
  turns voice mode on (it uses the same models), and when `config.json` is
  not a regular file or not JSON;
- when any of `pi-paseo`, `daemon`, `models`, `local-speech` is found by
  `lstat` to be a link, not a folder, or not owned by the user, and when
  anything inside is owned by someone else or is on another device.

It scans and reads the setting a second time right before it removes and
stops when either changed. The removal is `fs.rmSync(folder, {recursive:
true})`, which removes a link inside as a link. `models/` itself, Paseo's
settings, identity, pairing and log are never touched.

**`pi-agent doctor`.** When that folder is there (and passes the same path
checks) and dictation is off, a NOTE names the folder, its size and the
command, and `--json` gets `speechModels` (path, bytes, files,
dictationOff). Notes do not change the exit status; the checks still write
nothing.

**Tests.** `tests/pi-agent-doctor.test.mjs` adds seven cases on stand-in
installs: the hint and its JSON; no hint with dictation on, unset or no
config, or no folder; the size first and no removal on `--dry-run`, no
answer, `no`, `y` and `YES please`; removal after `yes` and with `--yes`
with every other file of the stand-in `PASEO_HOME` (settings, identity
files, log, `models/other-file`) byte for byte unchanged; ten refusals
(dictation on, `"on"`, an unknown word, not set, no `config.json`, broken
JSON, `PASEO_DICTATION_ENABLED` on or unknown, voice mode on in the file or
the environment) and the environment turning dictation off winning over the
file; a link as `local-speech` or as `models` refused with the target left
alone, and links inside removed as links with their targets left alone; a
file in the place of the folder, a wrong argument, no `PI_AGENT_HOME`, and
the entries `pi-agent prune-speech-models` and `pi-agent-doctor
prune-speech-models`. The usage line of `pi-agent` lists the command. See
`docs/TESTING.md` for the checks of this tree.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.32-antigravity.0 | `d622b8e07092ba18c2bc1adc1a464d532c06bf79` | `c694b2db02e2d41bbbef1d985ce2427f8173a4c73961011b78e3e5d75f43cefa` |
| Omnigent plugin | 0.3.49-antigravity.0 | `470f8f30fbb8cf8267f2ed04c922038e564ad855` (PR #47, squash-merged) | `881b259a311502d021e2e786906f189f72fbdba8742c1d9f2e6e3d09441fb2fd` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

All three are unchanged from 0.2.23. The official Runtime
releases are not bundled; `lib/shared-releases.json` names them:

| Official Runtime | Source commit | Archive SHA-256 |
|---|---|---|
| 0.1.5 | `8009ba9c77148b8d329d3660cca31c4da91e435c` | `f59b204a681f147b843199ffec9845723176916dee979ee78c4cf82b7dd1f3ea` |
| 0.1.6 | `e51849dfa340a2f91bcc7041092749d1b4859c70` | `0914069fb0cf83f258cf81034bb16573f6e4242e8779cea47b4a5e841f98a937` |

## Known limits

The command reads only its own environment: a `PASEO_DICTATION_ENABLED`
given to the daemon in another way (a native install's kit sets none) is not
seen unless the owner sets it in the shell as well. Voice mode left at
Paseo's default (no value) does not refuse; with dictation off no model was
downloaded at a start in the tests of 0.2.23. The command was exercised on
stand-in folders on Linux (the same suite runs on the macOS runners), and
on a staged layout of the three installed files of this tree with a sparse
631 MB stand-in (`docs/TESTING.md`); not in a full install, on a user's
machine, a Mac or WSL2. The two refusals that need another user or a mount
point (a file of another uid inside, another device) are covered by code
reading only. Space is given as the sum of file sizes, not of allocated
blocks.

The limitations recorded in the section “Known limits” of this page at tag
v0.2.23 continue to apply. That record can be read with
`git show v0.2.23:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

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
