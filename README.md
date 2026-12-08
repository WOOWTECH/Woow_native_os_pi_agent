# Woow Native OS Pi Agent

Install the full WOOWTECH **Pi Agent** stack **natively** on a developer/user
machine — macOS, Linux, or Windows — **not** inside a container. A 4th deployment
target alongside the PaaS (k8s), the Home Assistant add-on, and the k3s root image.

It assembles pinned upstream pieces (it does **not** fork pi-web): **pi-web**
(the settings UI + browser terminal), **Claude Code** + **Codex**, the
**Omnigent** and **Paseo** integrations, and the shared **skills / MCP** bridge —
then runs them under a per-OS service (systemd / launchd), as a normal user.

## Status

The historical host observations below predate the 0.2.8 candidate. Current CI
uses scoped runner installs; actual user Mac/provider, Windows WSL2 and HAOS
acceptance require separate host evidence.

| OS | State |
|---|---|
| **Linux** (Ubuntu/Debian; dnf-based best-effort) | ✅ installed + running + browser-verified · 24/24 smoke |
| **macOS** (arm64, 26.4 verified) | ✅ installed + running under launchd · 24/24 smoke · see [`docs/MACOS.md`](docs/MACOS.md) |
| **macOS** (Intel x86_64, 13.7 + 15.4 verified) | ✅ installs end to end with no compiler, Omnigent dependencies complete · since v0.2.5 · see [`docs/MACOS.md`](docs/MACOS.md#intel-macs-x86_64) |
| **Windows 11** (WSL2) | 🧪 preview **candidate** `v0.3.0-rc.9` (this tree): **not signed, not published, and not yet run on a real Windows PC.** On a GitHub Windows runner (PR #29) it was installed twice: the first run (commit `a6d853f`) passed 19 of its 24 self-checks and the installer ended with exit 70, because 5 checks in one section of `tests/smoke-wsl.sh` were out of date; with that section fixed (commit `910a911`) the install ended with exit 0 and 24 of 24 passed, and a re-install (run without its self-check) and both uninstalls ran too (see [`docs/TESTING.md`](docs/TESTING.md), which also lists what that run did not test). It is the rc.7 installer on the v0.2.17 stack (Omnigent plugin 0.3.43, Agent Connect 0.1.28, official Paseo 0.18.1) plus the Pi Web preview-secret rotation; its install self-check is `tests/smoke-wsl.sh`. The newest published and signed preview is [`v0.3.0-rc.7`](https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/tag/v0.3.0-rc.7) (older stack, not the latest release). Apart from those two runs, everything after this was observed on rc.7 and the previews before it, and is **not** a result for rc.9: connects to a real Omnigent, Claude Code and Codex chat and switch models there and in Paseo, agents drive PowerShell and apps. Also on one real Windows 10 22H2 PC (exit 0, 24/24 smoke): through Omnigent, Pi (on a LiteLLM gateway), Claude Code and Codex chat, switch models and drive PowerShell and Notepad (Codex's own sandbox blocks Windows and its automatic reviewer lets the commands out), and it comes back by itself after a reboot and sign-in. That PC blue-screened once during the test (`0x133`: the dump points at its USB Wi-Fi driver, `rtwlanu6.sys`, not at WSL, though an indirect link cannot be ruled out). **Windows 11 itself has only been tried in a virtual machine, not on a real PC**: the double-click warnings, the first WSL enablement with its reboot and automatic resume, signing out and in, restarting and the no-virtualization message worked there (and turned up three bugs, fixed after rc.2), but the whole install did not finish on that slow machine. WSL2 on ARM64 is untried, sleep has only been tried once (five minutes, on the real Windows 10 PC, fine), and Pi's ChatGPT login failed on the real PC (`invalid_grant`, cause unknown) · see [`docs/WSL2.md`](docs/WSL2.md) |

**0.2.17 moves Agent Connect to official Paseo 0.18.1.** It pairs Agent Connect `0.1.28` (source `5f93b865a63a64bbacbdd9a0401c96575d726111`, archive SHA-256 `da94791ed9dad247766b5e2821736726926e78a1e747c0b90df2dbfc207f59e0`) with Omnigent `0.3.43` (source `90a8fb6f21224bfef494fb4db9111016a9340c82`, archive SHA-256 `a6a30b4f1180ab9f4efae91bda63a2d94cda0ee60e2714e8422addef3478e420`); both are GitHub release assets, and Omnigent 0.3.43 accepts only Agent Connect 0.1.28, so the two move together. The managed daemon runtime is `0.18.1-r1-5c179b2ea977`. A running 0.17.5 daemon keeps serving with `RESTART_REQUIRED` until a normal stop and start, which keeps the same `PASEO_HOME` with its server identity, pairing, workspaces, Tasks and settings; the 0.17.5 runtime stays available for rollback. Upgrading from Agent Connect 0.1.4–0.1.23 no longer turns on a Paseo the host had switched off. Pi Web 0.10.0, the combined adapter (`8d55d6824307023eed5ead7fa89080650d3981fae1746378db9a400fab8a9632`) and shared runtime 0.1.6 are unchanged. Details: [docs/RELEASE-PREPARATION.md](docs/RELEASE-PREPARATION.md#0217).

**v0.2.15 fixes Agent Connect startup feedback.** The settings panel follows
background startup to readiness, explains unsaved or pending target changes,
and bounds waiting without automatically repeating lifecycle actions.

**0.2.16 stable.** Pairs Agent Connect `0.1.27` (source `053a39a7b72e83787a419b97206adc34f45e35bb`, archive SHA-256 `aecf3bdff1505d3745ddc694f1e50fead50a0fc19b3fa2c82205174917143b6f`, adapter SHA-256 `22d3a604d0c3ddc9305afe07f9f68524bec906fddb16636c08ac2783b4442a6c`) with Omnigent `0.3.42` (source `7b56ad586711e6a707c6c3f36ff5dc5fef2790a4`, archive SHA-256 `7ffa8983e3bb2d9790f3122fd53db3e7adca4e24aed33f37aa4cc86bbeea5bb5`, combined patch SHA-256 `8d55d6824307023eed5ead7fa89080650d3981fae1746378db9a400fab8a9632`); both are GitHub release assets. The code is the accepted 0.2.16-rc.6: the JSON helper returns uncompressed content so Next 16.4.6 does its own output compression and `fetch().json()` can parse `/api/sessions` (RC5 failed that real check and was rolled back). Paseo runtime r4 `0.17.5-r4-8664f2c3f8f5` and the exact a7 five-file Better Paseo payload are unchanged. rc.6 passed host installation, lifecycle, phone Tasks and task-title acceptance on the aicoder host on 2026-11-27; the stable installation is recorded separately.

**Previous 0.2.16-rc.3 candidate (superseded; rc.4 was held, rc.5 failed live HTTP verification and rc.6 was accepted and released as 0.2.16).** It pairs Agent Connect
0.1.27-rc.3 and Omnigent 0.3.42-rc.3 with the Paseo 0.17.5 runtime. Its
artifacts remain unpublished candidates; this source change does not claim
host acceptance.

**v0.2.14 added Tasks to Agent Connect.** The bundled Agent Connect 0.1.25
uses Better Paseo Tasks with the official Paseo 0.17.4 runtime. Tasks defaults
to enabled; chat enhancements and automatic update checks default to disabled.
After upgrade the old daemon keeps serving until a normal stop and start moves
it to the new runtime revision. Both revisions use the existing `PASEO_HOME`,
so Tasks data, server identity, pairing key, conversations and settings remain
in place. Keep that data directory during rollback; clearing it is unnecessary.

**Upgrading Linux or WSL2 from v0.2.8 or earlier:** since v0.2.9 the release ships
Omnigent plugin 0.3.35 or later, which refuses hard-linked Omnigent files. On Linux, a plugin-managed
Omnigent installed by plugin 0.3.34 or earlier shares those files with its uv
cache, and the host stays offline after the upgrade. `./install.sh` now gives
them their own copies before it unpacks the new plugin; if it cannot, it stops
with the old plugin and Pi Web still in place. See
[docs/OPERATIONS-GOTCHAS.md §22](docs/OPERATIONS-GOTCHAS.md#22-a-linux-host-stays-offline-after-the-upgrade-to-plugin-0335-the-managed-omnigent-is-hard-linked).
macOS installs are not affected: uv clones the files there instead of
hard-linking them.

## Install

### macOS — source installer with prebuilt pi-web (recommended)

Check out the source that matches the release:

```bash
git clone --branch v0.2.17 --depth 1 https://github.com/WOOWTECH/Woow_native_os_pi_agent
cd Woow_native_os_pi_agent
```

Then run the command for your Mac. **Apple silicon (arm64):**

```bash
PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.17/piweb-0.10.0-macos-arm64.tar.gz \
  ./install.sh
```

**Intel (x64):**

```bash
PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.17/piweb-0.10.0-macos-x64.tar.gz \
  ./install.sh
```

The source installer needs Git; Omnigent's native Pi sessions also need tmux
(see [Mac host requirements](docs/MACOS.md#host-requirements)). To build pi-web
from source instead, omit `PI_AGENT_PIWEB_ARTIFACT` and install the Xcode Command
Line Tools first. The prebuilt route verifies the published checksum and release
receipt before installing.

Signed, notarized `.pkg` downloads are a separate maintainer release and remain
pending. The tag workflow publishes the source/prebuilt install assets above;
unsigned CI `.pkg` candidates remain in Actions for review.

### Windows 11 — a dedicated WSL2 Linux (preview)

One PowerShell command creates a dedicated Ubuntu in WSL2, installs the Linux version in it,
and starts it when you log in. Pi Agent, Claude Code and Codex then run as they do on Linux,
and agents can reach Windows programs through `pi-agent-win`. Requirements, the command, what
it changes and how to remove it: [`docs/WSL2.md`](docs/WSL2.md). The PowerShell command and the signed `Install-Pi-Agent.exe` of the newest published preview are on its
[release page](https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/tag/v0.3.0-rc.7) (rc.7 today; the candidate `v0.3.0-rc.9` has no release page until it has been signed and published). So far rc.7 and the previews before it were installed on one real
Windows 10 PC; on Windows 11 only the parts around WSL, sign-in and the double-click file have been tried, in a virtual machine: expect rough edges and read the status section there first.

### Ubuntu / Windows WSL2 — prebuilt pi-web (recommended)

The slow part of an install is building pi-web from source: ~15 minutes and a
full toolchain. Releases ship that tree prebuilt per platform, so no compiler is
needed and the build disappears entirely.

```bash
git clone --branch v0.2.17 --depth 1 https://github.com/WOOWTECH/Woow_native_os_pi_agent
cd Woow_native_os_pi_agent
PI_AGENT_PIWEB_ARTIFACT=https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.17/piweb-0.10.0-linux-x64.tar.gz \
  ./install.sh
```

Run the same commands inside your existing Ubuntu WSL2 distribution on Windows.
This release uses that Linux route; the separate signed Windows EXE preview
channel is not a prerequisite.

The installer verifies the asset's published `.sha256` and refuses one built for
another platform (a Mac without the pkg uses `piweb-0.10.0-macos-arm64.tar.gz`,
or `piweb-0.10.0-macos-x64.tar.gz` on an Intel Mac).
A release receipt inside the tree must also match the native version, platform,
Pi Web source, combined adapter and all three frozen package hashes. An older
asset fails before replacing an existing installation. The three packages are
bundled with the source and pkg; npm publication is not required.

Unpacking takes **4s on Linux / 6s on macOS** (measured after deleting the built
tree); from a URL you also pay the download, 180 MB (Linux) / 136 MB (macOS). A
local file path works too.

- **Port 30141 already taken** — for example by an earlier pi-agent you want to
  keep running while you try this one: prefix `PI_WEB_PORT=30142`.
- **Replacing a pi-agent your Omnigent conversations already use** — they expect
  your own MCP servers, plugins, git identity and keys; see
  [`docs/SESSION-HOME.md`](docs/SESSION-HOME.md) and, for the host name that
  replacement has to take over, [a machine that already runs an Omnigent
  host](#a-machine-that-already-runs-an-omnigent-host) below.

### A machine that already runs an Omnigent host

Two hosts of one Omnigent account must not share a name: on every reconnect the
server deletes and re-creates their registrations in turn, and the conversations
bound to them change hands. Since v0.2.2 this install registers as
`<hostname> (pi-agent)`, and the plugin refuses to start a host under a name that
another host of the account holds.

| | |
|---|---|
| **A. Side by side** (the default) | A second install next to a host that keeps running — the owner's Omnigent app, an older pi-agent. Nothing to do: the name is already unique. `pi-agent-host-name check` shows it, `pi-agent-host-name set NAME` changes it. |
| **B. Replace a host** | The same name **on purpose**, so the old host's conversations follow: stop the old host, `pi-agent-host-name set "<its exact name>"`, connect with `PI_AGENT_TAKEOVER_HOST_ID=<first 8+ hex characters of its id>`, then [`pi-agent-session-home`](docs/SESSION-HOME.md). These are the manual steps on Linux with systemd. **On macOS use [`pi-agent-session-home cutover`](docs/MACOS-CUTOVER.md)** instead: it replaces the Mac's launchd-managed host by adopting its identity, keeps every conversation bound, rolls back on any failure, and checks the result on the server (`--dry-run` first). Run for real on two Macs (16 and 39 conversations); on both, every conversation was still bound afterwards, checked on the server. |

An install that already has a name is never renamed; if that name is the plain
hostname, `wire` warns (unless a cutover adopted it on purpose — then
`pi-agent-host-name check` says `adopted`). Two pi-agent installs on one machine need two names (the
second one is told so, and how, when it connects). The steps, the macOS cutover and
the reasoning:
[`docs/MACOS.md`](docs/MACOS.md#host-names-must-differ); what went wrong without
this, and how to recover: [`docs/OPERATIONS-GOTCHAS.md`](docs/OPERATIONS-GOTCHAS.md)
§13–§16.

### Security note: Pi Web's preview-mode secrets

Every published Pi Web tree carries the same Next.js preview-mode id, in plain text, and a request that
sends it in `x-prerender-revalidate` skips Pi Web's password gate and its Host / Origin checks. Pi Web 0.10.0
never replaces it, so the installer's own start script does, on every start: `pi-web-start.sh` runs
`pi-web-rotate-preview.mjs` before it starts anything and refuses to start (`[pi-web] refusing to start:`) when it
cannot. A server already running keeps the old id until its next start, so restart pi-web once after upgrading.
Details, the messages and what is not covered: [`docs/OPERATIONS-GOTCHAS.md`](docs/OPERATIONS-GOTCHAS.md) §23.

### From source

## Quickstart (engineer track)

```bash
git clone https://github.com/WOOWTECH/Woow_native_os_pi_agent
cd Woow_native_os_pi_agent
./install.sh                 # all stages; installs under ~/.local/share/pi-agent
```

Run one or more stages instead of the whole thing:

```bash
./install.sh preflight node fetch piweb clis paseo omnigent wire service
```

Prereqs are auto-installed per OS (Homebrew / apt / dnf). Override the install
root with `PI_AGENT_HOME=/custom ./install.sh`.

## Control

```bash
pi-agent start | stop | restart | status | logs | open | url
pi-agent-host-name check | set NAME     # the name this install's Omnigent host registers under
```

pi-web serves on `http://127.0.0.1:30141` (localhost only by default; it already
satisfies pi-web's Host/Origin trust guard, so there is no nginx shim).

## Layout

Everything lands under `~/.local/share/pi-agent/` (data, scoped Node, the built
pi-web tree, the Claude/Codex CLIs, the Paseo runtime, the Omnigent venv, and the
wrapper scripts). It runs as your user; nothing is installed system-wide except
the OS build prerequisites.

## How it works / design

See [`docs/DESIGN.md`](docs/DESIGN.md) for the full architecture, the pinned
versions, the per-OS plan, and the macOS portability analysis.

## License

MIT. Vendored helper files under `vendor/` and `rootfs/bin/pi-agent-share-state.mjs`
are derived from WOOWTECH's `Woow_ha_pi_agent_add_on` / `Woow_k3s_pi_agent_package`
(MIT).

## Packaging (maintainers)

```bash
scripts/build-piweb-artifact.sh dist          # prebuilt pi-web for THIS platform (CI does this)
scripts/build-macos-tmux.sh                   # bundled tmux for THIS Mac -> dist/tools-macos-<arm64|x64>/
scripts/build-macos-pkg.sh \
    --artifact-url    https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/<tag>/piweb-<ver>-macos-<arm64|x64>.tar.gz \
    --artifact-sha256 <that asset's .sha256> \
    [--sign-app "Developer ID Application: …"] [--sign "Developer ID Installer: …"] \
    [--notary-key AuthKey_….p8 --notary-key-id … --notary-issuer …]
```

`.github/workflows/release.yml` prepares version-bound Pi Web trees, unsigned
macOS packages and exact copies of the frozen archives as GitHub Actions
artifacts on manual dispatch. A version tag publishes the three prebuilt trees,
checksums, unchanged frozen archives and a receipt binding the actual tag commit
and source tree. Only that tag job has release-write permission. Review those
artifacts before authorizing the tag; this install route is independent of
maintainer signing/notarization for the separate macOS `.pkg`.
The existing Windows signer in `WOOWTECH/woowtech-smart` is a separate lane; it
does not sign macOS pkg files. See [release preparation](docs/RELEASE-PREPARATION.md).

The URL-mode `.pkg` carries the installer, frozen plugin archives and bundled
tools, and pins the prebuilt Pi Web tree by URL and sha256. Postinstall downloads
and verifies that tree. The manual CI candidate instead uses `--artifact-file`
to embed the tree and is larger. Its unsigned `.pkg` stays in Actions for review;
it is excluded from tag release assets. Native modules inside an embedded tree
require their own signing before a public `.pkg` is notarized.

**The `.pkg` install needs neither Homebrew nor the Xcode Command Line Tools.**
uv is a pinned standalone binary rather than a pip install. `flock` is a
`/usr/bin/perl` shim. On a Mac without the tools, `python3` is linked to the
uv-managed CPython, so the Omnigent tab's dependency check never runs the
`/usr/bin/python3` stub and its install dialog. Claude Code, which runs `git` whenever
it starts to work, gets a stand-in that answers like a missing git until the tools are
there, so an agent under it has no git before `xcode-select --install`
([`docs/MACOS.md`](docs/MACOS.md#host-requirements)). And **tmux is bundled**, built
from source rather than copied from Homebrew. Homebrew's tmux is built for
macOS 26 only and links four `/opt/homebrew` dylibs. Ours targets macOS 13+,
links only `/usr/lib`, and includes utf8proc, without which tmux gets
Traditional Chinese character widths wrong. It also includes jemalloc as the
default malloc zone, without which tmux aborts in copy mode now and then on
macOS (tmux issue 5385; reproduced here in a 5-minute stress run). Details in
[`docs/MACOS.md`](docs/MACOS.md#bundled-tmux).

Signing: without `--sign-app`/`--sign` the pkg is unsigned and Gatekeeper
refuses it on other Macs. A public `.pkg` needs both Developer ID certificates
(Application for `tools/`, Installer for the pkg) plus notarization.
