# Source authority of 0.2.23: review of the small items left by the acceptance of the release before, and of the new bundled Agent Connect and Omnigent plugin

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `a7952272154e38032be5dce954f9da40008ca243`

Accepted by the repository owner on 2026-12-23 for native 0.2.23 only,
on the basis of the non-author AI reviews of the source named above in
pull request 36, knowing that no person reviewed the source. The owner
gave this acceptance in writing on 2026-12-23: at about 10:25 and again
at 16:16 (Taipei) by authorizing the maintaining agent (line f1008c33)
to merge, tag and publish once every check passed and a non-author
review accepted the final head, and at about 22:30 by approving, in the
same session, that this agent writes this exact sentence. The agent
wrote it on the owner's behalf. The owner authorized merge and
publication only if existing policy permits them and every necessary
check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.

## Scope and release requirements

The starting point is v0.2.22. The following requirements are carried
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

The source lock covers the same 68 installer inputs as 0.2.22; the rows of
`VERSION`, `install.sh`, `lib/shared-runtime.mjs`, `lib/pins.sh`,
`candidate-packages/manifest.json`, `rootfs/bin/pi-agent-adopt-logins` and
the four `rootfs/bin/omnigent-plugin-*-patch.mjs` moved with their bytes,
and the rows of the two replaced archives name the new files. Its plugin
identity (`pluginSha256`) and the 46 expected installed Linux plugin
members follow the new Omnigent plugin archive (eight members changed: its
`package.json`, `CHANGELOG.md`, `README.md` and the five files of
`integrations/pi-web` that are not licenses). The component freeze still
covers 38 files; its rows for the controller, the driver (the lock's new
identity and plugin identity), the authority suite, the Antigravity
installer suite, the owned acceptance suite, the artifact manifest suite,
the workflow `deployment-ci.yml` and the documents moved with their
bytes. Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

**Shared Runtime maintenance.** `./install.sh shared-prune [--dry-run]`
(mode `prune` of `lib/shared-runtime.mjs`) removes the Runtime copies that
releases, rollbacks and recoveries keep: only directories directly in
`PI_AGENT_HOME` whose names match
`^\.shared-runtime-(retired|recovered|completed)-[A-Za-z0-9]{6}$`, owned
by the user, found with `lstat` and never through a link, and never the
live version or the rollback copy (compared by device and inode as well).
It is refused while an update is unfinished and holds the update marker
and its lock while it works. `shared-recover` with no unfinished update
returns status 0 with the message it printed before. A `shared-rollback`
that fails after its checks but before anything public changed (no
program moved, no helper replaced, no switch journal begun) removes what
its attempt made, by name and never recursively, and keeps the
`.shared-runtime-recovered-*` folder only when anything else is in it.

**Installer.** The shared stage of a default install runs `npm ci` with
`npm_config_cache` set to `PI_AGENT_NPM_CACHE` (refused unless absolute)
or else `$PI_AGENT_HOME/tmp/npm-cache`, with every inherited
`npm_config_cache` spelling removed. On a Mac, `wire` runs the
installed `pi-agent-adopt-logins --retire-stale-only`, which removes
`<PI_AGENT_HOME>/home/.claude/.credentials.json` only when it is a
symbolic link whose target is exactly the user's
`~/.claude/.credentials.json`, and adopts nothing; a normal run of the
script on a Mac does the same before its other steps. Without such a link
(a new or isolated install) neither looks up the account
(`tests/macos-ci-isolation.sh`). A failure there is a warning, not a stop.

**Controller.** `build()` checks the Pi Web artifact manifest through
`check_artifact_manifest`: `strict_json` (a duplicated key is refused) and
exactly `ARTIFACT_MANIFEST_KEYS`. The authority suite checks that `build()`
calls it and exercises it with one key more, one key less and a duplicated
key.

Each change has a test that fails on the code of v0.2.22 (the old
assertion of the agy test with a lingering stand-in agy, the old
`adopt-logins`, installer, controller and shared Runtime with the new
tests). See `docs/TESTING.md` for the checks of this tree.

**Bundled Agent Connect and Omnigent plugin.** Agent Connect
`0.1.32-antigravity.0` (pi-paseo-plugin `main`, `d622b8e`) and the Omnigent
plugin `0.3.49-antigravity.0` (pi-omnigent-plugin #47, squash-merged into
`main` as `470f8f3` with the tree of its reviewed head `446250b`; it is
0.3.48-antigravity.0 of `main` `0df8d2d` plus a fix of the Agent Connect
page) replace 0.1.31-antigravity.0 and
0.3.47-antigravity.0. Both archives were packed again from those commits with `git archive` and `npm pack
--ignore-scripts` under `umask 022` (npm 10.9.9) and match the sha256
below byte for byte. Agent Connect: a start after a stop is no longer held
by an old "off" mark, a group-readable owner file of an older release is
narrowed to 0600 under conditions the plugin checks (otherwise still
refused), a failed start leaves a safe error code in its status, and
dictation is off unless the owner set it. Its runtime revision moves to
`0.18.1-r1-650ff47586d4` (lock `650ff475...`), so a running daemon reports
`RESTART_REQUIRED` once until a stop and start. The plugin's own source is
that of 0.3.47-antigravity.0; its combined Pi Web adapter
(`aa14ae60...`) pairs the new Agent Connect (and still accepts
0.1.31-antigravity.0). Its Agent Connect page polls a start every second
until the status reports the service running with a healthy daemon (health
alone no longer counts), so the "ready" notice and the 服務狀態 row change
together, and a start that fails after the daemon first answered is not
announced as ready; a failed status shows a plain reason with the code, in
the notice of a watched start and in the 服務狀態 row. The four plugin
patch scripts list the new version (their anchors are unchanged), and
`tests/plugin-patch-coverage.mjs` reads 0.3.47-antigravity.0 from the kit
release v0.2.21 as an older plugin. The component pull requests were
reviewed by AI agents that did not write them; no person did.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.32-antigravity.0 | `d622b8e07092ba18c2bc1adc1a464d532c06bf79` | `c694b2db02e2d41bbbef1d985ce2427f8173a4c73961011b78e3e5d75f43cefa` |
| Omnigent plugin | 0.3.49-antigravity.0 | `470f8f30fbb8cf8267f2ed04c922038e564ad855` (PR #47, squash-merged) | `881b259a311502d021e2e786906f189f72fbdba8742c1d9f2e6e3d09441fb2fd` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

The shared runtime is unchanged from 0.2.22. The official Runtime
releases are not bundled; `lib/shared-releases.json` names them:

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
`.shared-runtime-retired-*` folder, which `shared-prune` removes. No
update removes the versions it keeps; `shared-prune` does, when someone
runs it. A rollback that fails after anything public changed, and a
release that fails after its checks, still keep that attempt under
`.shared-runtime-recovered-*` for inspection. The catalog records
dependency digests for linux-x64 only, and the online dependency install
was checked on linux-x64 only. The default install's npm cache moved into
the installation (or `PI_AGENT_NPM_CACHE`); `PI_OFFLINE` still applies
only to the official channel, and a prepared cache that a caller gave the
default install through `npm_config_cache` is no longer used.

AI 帳號 on macOS: the install's item lives in the user's login keychain;
Claude Code's per-user item `Claude Code-device-keys` (not a login) is
shared with the user's Claude Code, as the binary names it after no folder
(read, not exercised), and the two do not take the same write lock for it,
so writes made at the same moment by both could lose one side's entry; a
Mac install that used the user's login is signed out after the upgrade
until someone signs in once on the page; a session-home session keeps the
user's own login. The account block that an older `pi-agent-adopt-logins`
copied into the install's `.claude.json` is still left there (it holds no
tokens). The removal of the stale link was exercised on Linux with a
simulated `uname`, and the macOS jobs run the same suite with the system
bash; never on a user's Mac. On macOS the page server calls
`/usr/bin/security` synchronously inside the Pi Web process. The page
does not say that its switch does not reach Omnigent conversations when
session home is on. No real Claude Code or Codex account was signed in.

Agent Connect: the move to the new runtime revision needs one stop and
start of a running daemon (`RESTART_REQUIRED` until then). Going back to
v0.2.22 (Agent Connect 0.1.31-antigravity.0) needs Agent Connect stopped
first: installing v0.2.22 over a running daemon of the new revision keeps
every file, but 0.1.31 reports `DAEMON_RELEASE_UNAVAILABLE` and cannot stop
that daemon (tried once, `docs/TESTING.md`); installing 0.2.23 again, `pi-paseo
stop`, and then v0.2.22 recovers. The dictation default was checked on one
Linux install upgraded from v0.2.22 (the setting written, no new download),
not on a Mac. The page's start time was measured on one Linux host only
(median 14.15 s from the click to 服務已啟動). A failure that comes after
the page has announced the service ready is replaced by its reason in a
fixture test only; on the host the two failures tried came before.
The bundled Omnigent plugin commit must be merged into its `main` before the
tag (`docs/RELEASE-PREPARATION.md`).

There was no acceptance on a user's Mac, Windows or WSL2, no reboot
exercise and no production admission. The other limitations recorded in
the section “Known limits” of this page at tag v0.2.22 continue to apply,
except those this release removes (the stale Mac link, the agy test's
ordering, the default install's npm cache, the folder a refused rollback
kept, the copies only removable by hand, the Agent Connect start that
stayed at "starting", and a failed start shown without its reason). That record can be read with
`git show v0.2.22:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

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
