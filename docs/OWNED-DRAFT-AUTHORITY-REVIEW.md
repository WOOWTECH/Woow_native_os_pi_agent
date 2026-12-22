# Source authority of 0.2.22: review of the official shared Runtime commands and the AI 帳號 tab

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `71f5b80b768f52facf2532779c4548441b4ef93b`

Accepted by the repository owner on 2026-12-22 for native 0.2.22 only,
on the basis of the non-author AI reviews of the source named above in
pull request 35, knowing that no person reviewed the source. The owner
gave this acceptance in writing on 2026-12-21 at 22:25 (Taipei), by
authorizing the maintaining agent to merge, tag and publish 0.2.22 and
to record this sentence once every check passed and a non-author review
accepted the final head. The owner authorized merge and publication only
if existing policy permits them and every necessary check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.

## Scope and release requirements

The starting point is v0.2.21. The following requirements are carried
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

The source lock covers 68 installer inputs. The 18 added since 0.2.21
are the official shared Runtime modules (`lib/shared-helpers.mjs`,
`lib/shared-inventory.mjs`, `lib/shared-probe.mjs`,
`lib/shared-runtime.mjs`, `lib/shared-source.mjs`, `lib/shared-space.mjs`,
`lib/shared-validation.mjs`), their release catalog
`lib/shared-releases.json`, the AI 帳號 Pi Web patch
`rootfs/pi-web/native-ai-accounts.patch`, the six page server modules in
`rootfs/lib/pi-ai-accounts/` and the three page files in
`rootfs/share/pi-ai-accounts/`. The component freeze still covers 38
files; its rows for the two pull-request workflows, the artifact suite,
the controller, the driver and the documents moved with their bytes.
Any change after the last review, outside this page and the four generated
review files allowed by the controller, requires another review. The
controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

**Official shared Runtime.** `./install.sh shared-release VERSION`,
`shared-rollback` and `shared-recover` install, roll back and repair the
official Runtime releases listed in `lib/shared-releases.json` (0.1.5 and
0.1.6, the same archives as PaaS and the HA add-on) in an installation of
its own. The catalog is the trust root: an archive whose sha256 differs is
refused before anything is staged. Without a cache the archive is
downloaded from the GitHub release; its dependencies go into
`$PI_AGENT_HOME/tmp/npm-cache`. A default install in an official home
verifies read-only. `wire` upgrades the helpers of v0.2.0 to v0.2.21 and
keeps the replaced copies. An update stopped at any point after the
switch is undone by `shared-recover` from a journal written before the
first move. A normal installation keeps its bundled Antigravity Runtime
`0.1.7-antigravity.1`, and an Antigravity home refuses `shared-release`.

**Settings › AI 帳號.** The page of the HA add-on, Podman and k3s
packages, vendored byte for byte from Woow_k3s_pi_agent_package
`4b7638c`, except `store.mjs`. Its new option `linkPolicy: 'contain'`
replaces a link that points out of the install with a regular file of
the install, so a login on the page never writes the user's own
`~/.codex/auth.json` or `~/.claude/.credentials.json`. The default
`'follow'` keeps the other packages' behaviour. The Pi Web patch adds the
tab, routes that forward to an owner-only socket, the `proxy.ts` matcher
and a start of the page server inside the Pi Web process. The prebuilt
artifact's receipt records the patch sha256, and the installer refuses a
tree without the compiled routes. On macOS, `keychain.mjs` reads and
writes the install's own Claude Code keychain item, the one that
`pi-agent-env.sh` makes every Claude Code of the install use
(`CLAUDE_SECURESTORAGE_CONFIG_DIR`, Claude Code 2.1.296), and refuses the
Mac user's own item `Claude Code-credentials`.

Each branch had a non-author AI verification before integration. The
Runtime branch passed its third round at `20303ef`, after two rounds
found that a stopped wire and a stopped switch could leave a home
blocked. The AI 帳號 branch passed at `0c5278e`. These checked the
branches, not this integration commit, and do not replace requirement 1.
See `docs/TESTING.md` for the checks of the merged tree.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.31-antigravity.0 | `860e7f51d2dbb6a958ef82a75017a63a1ec621a0` | `42669e9cf44e5ec32ddbcb2f7bef563458aac8a9d76050788ce7985d50740af0` |
| Omnigent plugin | 0.3.47-antigravity.0 | `93541880326fd62a89c0fd1eb9d9dec1d3bf1d44` | `b053d6393f782e7f6dce7b6077cae0577cd3b25118eeac88fe94461400910a11` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

All three are unchanged from 0.2.21. The official Runtime releases are
not bundled; `lib/shared-releases.json` names them:

| Official Runtime | Source commit | Archive SHA-256 |
|---|---|---|
| 0.1.5 | `8009ba9c77148b8d329d3660cca31c4da91e435c` | `f59b204a681f147b843199ffec9845723176916dee979ee78c4cf82b7dd1f3ea` |
| 0.1.6 | `e51849dfa340a2f91bcc7041092749d1b4859c70` | `0914069fb0cf83f258cf81034bb16573f6e4242e8779cea47b4a5e841f98a937` |

## Known limits

Official Runtime: eight stop points while stock v0.2.21 helpers are being
replaced, before any version moves, are still refused by `shared-recover`;
the README's manual way out recovers them. An update that fails and whose
own undo is then interrupted while the helpers are put back is refused.
A stopped switch that retires a version leaves an empty
`.shared-runtime-retired-*` folder. Nothing removes the versions kept
along the way: each release or rollback that retires a version keeps a
full copy (about 112 MB) under `.shared-runtime-retired-*`, each recovery
keeps the unfinished update under `.shared-runtime-recovered-*`, and each
release or rollback leaves a small `.shared-runtime-completed-*`; they can
be removed by hand once the installation works (README, section
"Official shared Runtime"). A `shared-rollback` with no previous
version, or with a previous or live version that fails verification (or
a candidate over an official version, or no Pi Web), is refused before
the update folder is taken and leaves nothing (until round 3 of the
acceptance, the verification refusals still left a
`.shared-runtime-recovered-*` folder). A rollback or release that fails
after its checks, for example in a probe of the version it starts, still
keeps that attempt under `.shared-runtime-recovered-*` for inspection.
The default Antigravity install still
uses the user's npm cache, as in 0.2.21. The catalog records dependency
digests for linux-x64 only, and the online dependency install was checked
on linux-x64 only. The test of `tests/agy-session-helper.test.mjs`
'where they are shared already, agy does not wait for the refresh'
assumes agy logs before the background refresh's first step; on a loaded
host the refresh can log first, so it failed once in the 0.2.22
acceptance harness and passed on rerun (the behaviour, agy not waiting,
is unaffected).

AI 帳號 on macOS: the first candidate changed or deleted the Mac user's
own Claude Code login (finding K1). The owner chose keychain support with
isolation (round 2 of the 0.2.22 acceptance, 2026-12-22): the install
now uses a keychain item of its own and the page refuses the user's item;
see `docs/AI-ACCOUNTS.md`, section "macOS". What remains: the install's
item lives in the user's login keychain; Claude Code's per-user item
`Claude Code-device-keys` (not a login) is shared with the user's Claude
Code, as the binary names it after no folder (read, not exercised), and
the two do not take the same write lock for it: the install's Claude
Code locks under `<PI_AGENT_HOME>/home/.claude`, the user's under
`~/.claude`, while each rewrites that one whole item, so writes made at
the same moment by both could lose one side's entry; a
Mac install that used the user's login is signed out after the upgrade
until someone signs in once on the page; a session-home session keeps
the user's own login. It was verified on the macOS runners with
synthetic logins only, never on a user's Mac. A Mac install on which an
older `pi-agent-adopt-logins` linked
`<PI_AGENT_HOME>/home/.claude/.credentials.json` to the user's
`~/.claude/.credentials.json` (made only when the user had that plaintext
file) keeps the link after the upgrade: neither the upgrade nor a normal
0.2.22 run of `pi-agent-adopt-logins` removes it or warns. Until the first
sign-in on the page (which removes it) or `pi-agent-adopt-logins --undo`,
that install's Claude Code and the page use the user's login and its
refresh token, so such an install is not signed out after the upgrade as
`docs/MACOS.md` says; run `pi-agent-adopt-logins --undo` to remove it. On macOS the page server calls
`/usr/bin/security` synchronously inside the Pi Web process. The page
does not say that its switch does not reach Omnigent conversations when
session home is on. No real Claude Code or Codex account was signed in.

There was no acceptance on a user's Mac, Windows or WSL2, no reboot
exercise and no production admission. The other limitations recorded in
the section “Known limits” of this page at tag v0.2.21 continue to apply.
That record can be read with
`git show v0.2.21:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

## For a person who reviews it later

Compare the previous tag with the last reviewed commit above. Check the
official Runtime archives against `lib/shared-releases.json` and the
vendored AI 帳號 files against Woow_k3s_pi_agent_package `4b7638c`. In a
clean full checkout made with `umask 022`, run the authority suite and
the release controller. Compare the actual PR head and tree with the
identity and receipt collected by owned Ubuntu. Check its completion,
teardown and private-root flags. Check the two Mac receipts and the trial
build and the tag separately. For each platform use its Pi Web tree and
check the AI 帳號 routes and the live preview. Match the public files
against the tag run's own `release-assets.json`.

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
