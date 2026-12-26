# Source authority of 0.2.25: review of the move to Pi Web 0.25.0 with the rebuilt Omnigent plugin, Agent Connect and AI 帳號 patch

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `9e1ae8f560b2725f2272061394f25a4cca294494`

Accepted by the repository owner on 2026-12-26 for native 0.2.25 only,
on the basis of the non-author AI reviews of the source named above in
pull request 38, knowing that no person reviewed the source. The owner
gave this acceptance in writing on 2026-12-26 (Taipei): by deciding that
the native kit moves to the new Pi Web and that the maintaining agent's
line (f1008c33) does the work and publishes the release once every check
passes and a non-author review accepts the final head, and, after those
reviews had passed, by answering in the same session "I accept 0.2.25,
and authorize you to write the acceptance on my behalf and publish it".
The agent wrote this sentence on the owner's behalf; an AI agent wrote
it and no person reviewed it. The acceptance before the tag is the
genuine owned Ubuntu CI run on the pull request head in place of a
throwaway Ubuntu host; the hosts of the upgrade list and the signed Mac
pkg (on the signing Mac) follow the release (see Before tagging in
docs/RELEASE-PREPARATION.md). The owner authorized merge and publication
only if existing policy permits them and every necessary check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.

## Scope and release requirements

The starting point is v0.2.24. The following requirements are carried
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

The source lock covers the same 68 installer inputs as 0.2.24; the rows of
`VERSION`, `install.sh`, `lib/common.sh`, `lib/pins.sh`,
`candidate-packages/manifest.json`, `rootfs/pi-web/native-ai-accounts.patch`,
`rootfs/bin/pi-agent-env.sh`, `rootfs/bin/pi-web-start.sh`,
`rootfs/bin/pi-web-rotate-preview.mjs`, `rootfs/bin/fix-unicode-space-paths.mjs`
and the four `rootfs/bin/omnigent-plugin-*-patch.mjs` moved with their bytes,
and the rows of the two replaced archives name the new files. Its plugin
identity (`pluginSha256`) and the expected installed Linux plugin members
follow the new Omnigent plugin archive. The component freeze covers the same
files as for 0.2.24; the rows that moved are listed by the pin chain's
recomputation in `docs/TESTING.md`. Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

**Pi Web 0.10.0 -> 0.25.0** (`lib/pins.sh`: `PIN_PI_WEB_VERSION`,
`PIN_PI_WEB_REF` `167d493f94a52682f70fe63bbc918cd8792886b7`), Next.js 16.5.1,
Pi SDK 1.11.0. The kit builds it the same way: shallow fetch of the pinned
commit, `git apply` of the combined adapter (`PIN_OMNIGENT_UI_SHA256`
`56e35da1...`) and of `rootfs/pi-web/native-ai-accounts.patch`
(`PIN_AI_ACCOUNTS_PATCH_SHA256` `d798b730...`), `npm ci --include=dev`,
`next build`, prune. Node stays 22.23.4.

**Bundled Omnigent plugin and Agent Connect.** Omnigent plugin
`0.3.50-antigravity.0` (pi-omnigent-plugin #48, squash-merged into `main` as
`3f4dfb3`) and Agent Connect `0.1.33-antigravity.0` (pi-paseo-plugin #36,
squash-merged into `main` as `77f08b6`, the same tree as its reviewed head
`cad9dfe`) replace 0.3.49-antigravity.0 and 0.1.32-antigravity.0. Both archives
were packed from those commits on `main` with `git archive` and `npm pack
--ignore-scripts` under `umask 022` (npm 10.9.9); the same method gives the
0.3.49-antigravity.0 bytes from `470f8f3`. Only their Pi Web adapters, metadata,
tests and documents changed, and in the Omnigent plugin `bin/install-ui.mjs` and
`src/ui-retention.mjs` (the Pi Web version they name). Agent Connect's runtime
lock is unchanged. Agent Connect's archive is the same as from `cad9dfe`; the
Omnigent plugin's commit on `main` differs from its reviewed head `de9cee9` only
in the combined adapter's `draftProvenance` (Agent Connect's commit on `main`),
a CHANGELOG line and its CI workflow, so its archive is new (`1af76516...`, was
`d8320317...`) with the same combined adapter `56e35da1...`
(docs/RELEASE-PREPARATION.md, Before tagging 0.2.25).

**AI 帳號 patch** made again on the new combined adapter, with one change
beyond the reviewed draft: the `proxy.ts` hunk keeps Pi Web 0.25.0's framing
headers off the answers of the `/ai-accounts` routes, which keep the page
server's own policy (the first build showed the page's CSP replaced by
`frame-ancestors 'self'`); refusals and redirects still get them.

**Installer and start script.** The CJK patcher recognises SDK 1.11's own fix
and the `piweb` stage stops on any failure of it; `PI_WEB_SKIP_VERSION_CHECK=1`
in `pi-agent-env.sh`; the `pi-web` wrapper refuses `pi-web update`; the kit's
preview-mode rotation stays as a second guard next to Pi Web's own; the build
checks also require the Omnigent API route, `server/preview-props.json` and the
prerender manifest; the disk plan follows the measured sizes.

**Tests.** `tests/pi-sdk-cjk-paths.mjs` (new), `tests/cli-wrappers.sh` section F,
`tests/pi-web-preview-live.mjs` section D, a framing assertion in
`tests/ai-accounts-piweb-live.mjs`, and the fixtures that named 0.10.0 or the old
components. See `docs/TESTING.md` for the checks of this tree.

### Bundled components

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.33-antigravity.0 | `77f08b6ee04058b509edf1e74715d8db6b44c0a9` (PR #36, squash-merged) | `d7d8009d42aebdc4d994ee8644be0440c44261101a30daa9e7297e08f9dc12da` |
| Omnigent plugin | 0.3.50-antigravity.0 | `3f4dfb36460f77c32f3a1f2231968a526f874f29` (PR #48, squash-merged) | `1af7651640c725545c8a4e543176a3b7fe1470a13fe44cbbd8eba3e85a09b6e8` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

The shared runtime is unchanged from 0.2.24. The official Runtime
releases are not bundled; `lib/shared-releases.json` names them:

| Official Runtime | Source commit | Archive SHA-256 |
|---|---|---|
| 0.1.5 | `8009ba9c77148b8d329d3660cca31c4da91e435c` | `f59b204a681f147b843199ffec9845723176916dee979ee78c4cf82b7dd1f3ea` |
| 0.1.6 | `e51849dfa340a2f91bcc7041092749d1b4859c70` | `0914069fb0cf83f258cf81034bb16573f6e4242e8779cea47b4a5e841f98a937` |

## Known limits

Not run: a Mac (the signed 0.25.0 trees, the pkg, a real launchd install), WSL2,
a user's machine, a real upgrade from 0.2.24 on a host, the way back to 0.2.24,
an Omnigent conversation on the Pi engine with SDK 1.11
(`omnigent-model-options-patch.py` reading `pi --list-models` of SDK 1.11), and
the AI 帳號 tab in a browser on this host (the CI job does it with the runner's
Chrome). A launcher that frames Pi Web from another origin
(`PI_WEB_FRAME_ANCESTORS`) would see the AI 帳號 tab blank: its page server
allows only `'self'`. The Omnigent and Agent Connect builds are from the
squash-merged commits on their `main` (above).

The limitations recorded in the section “Known limits” of this page at tag
v0.2.24 continue to apply. That record can be read with
`git show v0.2.24:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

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
