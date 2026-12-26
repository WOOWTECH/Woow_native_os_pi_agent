# Source authority of 0.2.26: review of the desktop controls (port, access from other devices, update check) and the Linux applications-menu entry

**No person has reviewed the source changes in this release.**

## Review record

Last reviewed commit: `d4b2940220c925897f28f479561ae2a1902f980c`

Accepted by the repository owner on 2026-12-26 for native 0.2.26 only,
on the basis of the non-author AI reviews of the source named above in
pull request 39, knowing that no person reviewed the source. The owner
gave this acceptance in writing on 2026-12-26 (Taipei): by deciding that
the kit gains the controls of the upstream desktop app (port, access from
other devices off by default, update check, the Linux applications-menu
entry), and, after the non-author reviews of the commit above had passed,
by answering in the same session "I accept 0.2.26, and authorize you to
write the acceptance on my behalf and publish it". The agent wrote this
sentence on the owner's behalf; an AI agent wrote it and no person
reviewed it. The acceptance before the tag is the genuine owned Ubuntu CI
run on the pull request head in place of a throwaway Ubuntu host; a real
Mac, WSL2, an Ubuntu desktop session and a second device on a real LAN
were not tried. The owner authorized merge and publication only if
existing policy permits them and every necessary check passes.

The source classification is `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`.

## Scope and release requirements

The starting point is v0.2.25. The following requirements are carried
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

The source lock covers 70 installer inputs, two more than 0.2.25:
`rootfs/bin/pi-agent-settings.sh` (sourced by `install.sh`) and
`rootfs/share/pi-agent/pi-agent.svg` (installed by the wire stage) were
added; the rows of `VERSION`, `install.sh`, `lib/pins.sh`,
`rootfs/bin/pi-agent`, `rootfs/bin/pi-web-start.sh`,
`rootfs/bin/pi-agent-session-home` and `rootfs/bin/pi-agent-session-home-macos`
moved with their bytes. Its plugin identity (`pluginSha256`) and the
expected installed Linux plugin members are unchanged (no bundled archive
changed). The component freeze covers the same files as for 0.2.25; the
rows that moved are listed by the pin chain's recomputation in
`docs/TESTING.md`. Any change after the last review, outside this page and the four
generated review files allowed by the controller, requires another review.
The controller rejects draft authority before running the owned target or
building a tag.

## Changes and evidence

**Settings in one place** (`rootfs/bin/pi-agent-settings.sh`, new): the
port in `$PI_AGENT_HOME/pi-web-port`, the switch of access from other
devices in `$PI_AGENT_HOME/remote-access` and its password in
`$PI_AGENT_HOME/remote-access-password` (0600). Sourced by `pi-agent`,
`pi-web-start.sh`, `pi-agent-session-home(-macos)` and `install.sh`.

**`pi-agent port [N]`** (`rootfs/bin/pi-agent`): 1024-65535, not a bad port
of the Fetch standard; a port another program holds is refused with a free
one suggested; saved, and written into this install's unit or plist only
(compared by `PI_AGENT_HOME`). **The service stage** (`install.sh`,
`service_port`) takes `PI_WEB_PORT`, else the saved port, else the existing
unit's or plist's, else 30141, saves it and writes the unit from it, so an
upgrade keeps the port; the unit gets `RestartPreventExitStatus=75`; a bad
`PI_WEB_PORT` stops `./install.sh` before the first stage.
**`pi-web-start.sh`** checks the port before the preview-mode rotation and
exits 75 with a plain message when another program holds it.

**`pi-agent remote on|off|status|password`**: the password only from a
terminal or stdin, at least 8 characters, 0600. `pi-web-start.sh` exports
`PI_WEB_HOSTNAME=0.0.0.0` and `PI_WEB_PASSWORD` only while the switch is on
and every condition holds (not WSL2, Pi Web >= 0.25.0, `.next` and
`.next/server` writable, a usable password file); otherwise it binds
127.0.0.1 and replaces a non-loopback `PI_WEB_HOSTNAME` from the
environment. The session-home scripts send the password to curl on stdin.

**`pi-agent update-check [--json]`**, **`pi-agent open`** (WSL openers),
**`pi-agent desktop install|remove|status`** and **`pi-agent autostart
on|off|status`**; the service stage writes the applications-menu entry in a
Linux desktop session; the wire stage installs `VERSION` and the icon.

**Tests.** `tests/desktop-controls.sh` (new, 84 checks, hermetic) and
`tests/remote-access-live.mjs` (new, against a built Pi Web); the installer
input counts of `tests/test_owned_ci_authority.py` and
`tests/test_owned_native_acceptance.py` (68 to 70). See `docs/TESTING.md`
for the checks of this tree.

### Bundled components

Unchanged from 0.2.25:

| Component | Version | Source commit | Archive SHA-256 |
|---|---|---|---|
| Agent Connect | 0.1.33-antigravity.0 | `77f08b6ee04058b509edf1e74715d8db6b44c0a9` (PR #36, squash-merged) | `d7d8009d42aebdc4d994ee8644be0440c44261101a30daa9e7297e08f9dc12da` |
| Omnigent plugin | 0.3.50-antigravity.0 | `3f4dfb36460f77c32f3a1f2231968a526f874f29` (PR #48, squash-merged) | `1af7651640c725545c8a4e543176a3b7fe1470a13fe44cbbd8eba3e85a09b6e8` |
| Shared runtime | 0.1.7-antigravity.1 | `1a1c1772c0b607856d6fb2d1576da01a3d2208ab` | `103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61` |

The official Runtime releases are not bundled; `lib/shared-releases.json`
names them, unchanged.

## Known limits

Not run: a Mac (`pi-agent port` with PlistBuddy and launchd, the 60 s wait of a
refused start under launchd, `remote on` there), WSL2 (`wslview`,
`explorer.exe`, `cmd.exe` as real programs; the refusal of `remote on` was
run only through the settings function with the OS given), an Ubuntu desktop
session (the menu entry was validated by `desktop-file-validate` in CI and
written in temporary homes, never shown by a real desktop), a real
`systemctl --user` (stand-ins only), another device on a real LAN (the
network address of the test machine itself was used), and an Omnigent host
or Agent Connect daemon running while remote access is on (their localhost
binding was read in their source). The password is in the environment of
the Omnigent launcher and its boot worker, as it is in Pi Web's.

The limitations recorded in the section “Known limits” of this page at tag
v0.2.25 continue to apply. That record can be read with
`git show v0.2.25:docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`.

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
