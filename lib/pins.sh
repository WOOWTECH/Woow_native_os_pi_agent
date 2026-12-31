#!/usr/bin/env bash
# Single source of truth for pinned upstream versions.
# Mirrors Woow_k3s_pi_agent_package Dockerfile ARGs + cli-runtime/versions.json.
# Bump deliberately, together, and re-run the smoke test.

PIN_NODE_VERSION=22.23.4                      # scoped Node, not system (>=22.19 for fs.globSync ESM export)
# Official Node.js v22.23.4 SHASUMS256.txt, for the exact .tar.xz assets below.
PIN_NODE_BASE_URL="https://nodejs.org/dist/v${PIN_NODE_VERSION}"
PIN_NODE_SHA256_darwin_arm64=037650d0839f457747396f052073fb48333d31bf5abd3c98b74da20d89ebb1ad
PIN_NODE_SHA256_darwin_x64=f42abca7aaac61efc57d49fb42ea84fc53bbeba9a749cb03a291ce6e4e7a69c1
PIN_NODE_SHA256_linux_arm64=6287aa46b6c375d816e63ae66d024fbbfd70404825aabdfdf898a970871d2f4b
PIN_NODE_SHA256_linux_x64=1805bcd35e6815559bd2eb97db438d3fdb0eb3a5e6a977b7c1badca76337e9ce

# Pi Web 0.26.1 needs Node >= 22.19.0 (its package.json engines and bin/node-version.js); the Node above meets it.
# Native 0.2.30 moves Pi Web from 0.25.0 (167d493f) to 0.26.1. The ref is the commit of the annotated tag v0.26.1 (the
# tag object itself is 090f3018...; pins name commits).
PIN_PI_WEB_VERSION=0.26.1
PIN_PI_WEB_REF=5e5d582f24409adcbe4f81cdb22e485f3bc66696
PIN_PI_WEB_REPO=https://github.com/agegr/pi-web.git

PIN_OMNIGENT_PLUGIN_VERSION=0.3.53-antigravity.0
PIN_OMNIGENT_PLUGIN_SHA256=3b56a010ca0dd1a86b1266b3fe626a24f4b2efcb9b070e7ff9a9d16f3796b6af
# The commit of the plugin's repository that the package above was built from. candidate-packages/manifest.json names the
# same one, and tests/artifact-manifest.test.mjs fails when the two differ: a plugin build is vendored again by changing the
# version, the sha256 and this commit here and the file, sha256 and sourceCommit of its row in that manifest, together.
# DRAFT (0.2.30): a02ab62 is the head of draft WOOWTECH/pi-omnigent-plugin#52, not merged; the package was packed from it
# (git archive + npm pack --ignore-scripts, umask 022, the method that gives 91230ff0... for 0.3.51's d0a6919). After #52 is
# merged this names the main commit and the package packed from it, so the version, sha256 and commit change once more.
PIN_OMNIGENT_PLUGIN_SOURCE_COMMIT=a02ab62242c0c0c3d66eb56e36eafffe95128b40
# The combined adapter as the plugin above ships it, made on Pi Web 0.26.1 (5e5d582f). install.sh checks it in the fetch
# stage and the piweb stage applies it; the prebuilt artifact's receipt records it. Since 0.3.53 it carries what the kit
# carried for 0.2.30 in rootfs/pi-web/combined-0.26.1.adapter.patch (PIN_PIWEB_ADAPTER_PATCH, removed): upstream's #2328
# same-site refusal with the refusal of an empty or malformed Origin, ws 8.23.4, and the opt-in PI_WEB_LOOPBACK_HOSTS_ONLY
# rule of lib/request-security.ts (off unless that variable is 1); and no Omnigent hint under the home page's Get started.
PIN_OMNIGENT_UI_SHA256=ed65858e1219917142f5cb547899a05afa8c0e6de7e4719457fa2a46e74b7814
# Native's own Pi Web patch, applied after the plugin's combined adapter above (unchanged for 0.26.1): Settings › AI 帳號 (rootfs/pi-web/
# native-ai-accounts.patch; docs/AI-ACCOUNTS.md). install.sh refuses a patch with another sha256, and the prebuilt
# artifact's receipt records it (lib/artifact-manifest.mjs), so a tree built without it is not installed.
PIN_AI_ACCOUNTS_PATCH_SHA256=d798b730a088b07b2edb112afa86ea05425b915052a10459f1f977ccc1b95dcd
PIN_OMNIGENT_PLUGIN_TGZ="file://$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/candidate-packages/woowtech-pi-omnigent-plugin-${PIN_OMNIGENT_PLUGIN_VERSION}.tgz"

# Agent Connect 0.1.34-antigravity.0 (native 0.2.27) declares the Pi SDK as a peer, not a dependency: Pi SDK 1.11 warned
# about 0.1.33-antigravity.0 in every new conversation. tests/artifact-manifest.test.mjs checks every vendored package for it.
# 0.1.35-antigravity.0 (native 0.2.30): the host patch made on Pi Web 0.26.1, its own ws 8.23.4 / minimatch 11.0.31, and the
# Paseo runtime's ws 8.23.0 -> 8.23.4 (the daemon's WebSocket server), so the runtime revision is 0.18.1-r1-379bf00e0178.
# DRAFT: packed from 911ad26, the head of draft WOOWTECH/pi-paseo-plugin#39, not merged (same method as above).
PIN_PASEO_PLUGIN_VERSION=0.1.35-antigravity.0
PIN_PASEO_PLUGIN_SHA256=22efd0268165b18a76296572f930367e12bc4b587586166e76b8343b86ac1cce
PIN_PASEO_PLUGIN_TGZ="file://$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/candidate-packages/woowtech-pi-paseo-${PIN_PASEO_PLUGIN_VERSION}.tgz"
PIN_GETPASEO_CLI_VERSION=0.18.1

# Unpublished coordinated candidate, vendored with this source branch.
PIN_SHARED_RUNTIME_VERSION=0.1.7-antigravity.1
PIN_SHARED_RUNTIME_SHA256=103184cedd040cb7361300479ac623593fb1baa6789bbf45e43f3742ac4a6b61
PIN_SHARED_RUNTIME_TGZ="file://$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/candidate-packages/woowtech-pi-agent-shared-runtime-${PIN_SHARED_RUNTIME_VERSION}.tgz"

# Every one of these places must name this one release (the plugin installs its own copy of
# Omnigent, constrained by the lock on every platform, and its guard accepts only one core):
#   1. this line;
#   2. vendor/omnigent-requirements.lock: the omnigent==, omnigent-client== and omnigent-ui-sdk==
#      pins (the three are released together) and the "Omnigent X runtime" words of its first line;
#   3. DEPENDENCY_VERSIONS.omnigent in the plugin's src/installer.mjs;
#   4. the plugin's maintenance guard: MAINTENANCE_CORE_VERSION in src/maintenance.mjs and
#      capturedCoreVersion in src/native-maintenance/source-lock.json. The host does not start for
#      any other core (MAINTENANCE_PRESERVATION_REQUIRED).
# tests/omnigent-pin-consistency.sh fails, and says which pair differs, when any of them does.
# Not on that list, because they follow the release by other rules: tests/fixtures/omnigent-0.23.0 (the
# release's own files, compared with the wheel by the patch suites) and the EXPECTED_VERSIONS of the
# rootfs/bin/omnigent-agy-*-patch.py files (each patch refuses a release it was not validated against).
PIN_OMNIGENT_VERSION=0.23.0
PIN_UV_VERSION=0.12.10                        # must match the omnigent plugin's own pin (src/installer.mjs)
PIN_PYTHON_VERSION=3.12.12

# uv standalone binaries, one per Rust target triple. Each value is the sha256 of
# https://github.com/astral-sh/uv/releases/download/${PIN_UV_VERSION}/uv-<triple>.tar.gz
# taken from the release's own uv-<triple>.tar.gz.sha256 and cross-checked against
# the digest GitHub computes for the asset (they agree). A standalone binary rather
# than `pip install uv` because the pip route needs a working python3, and on a Mac
# without the Command Line Tools /usr/bin/python3 is only an installer stub.
PIN_UV_SHA256_aarch64_apple_darwin=51c6170e8e3a01cef9f33b94f582b7b81ac65046f55d40afb35f9cff5a68c179
PIN_UV_SHA256_x86_64_apple_darwin=5296d5aa2b9143360405eea866f8ef4d5dc8986b164eb0dc35e8f876a9304d30
PIN_UV_SHA256_x86_64_unknown_linux_gnu=173d95a0c32d18c896c46ba6fafbf3cf9c14ab74b033f81b76c883ef492a976b
PIN_UV_SHA256_aarch64_unknown_linux_gnu=9ff6b9d4665edcdd3a88dcc73cd1eb641754deb927f14e8c62ebfde6bf4f5f5e

# tmux bundled into the macOS pkg, built from source by scripts/build-macos-tmux.sh.
# Each sha256 matches the checksum Homebrew records for the same formula
# (`brew info --json=v2 tmux libevent utf8proc jemalloc`, checked 2026-11-02).
# libevent is 2.1.13-stable because that is the stable release Homebrew ships
# and records. jemalloc uses Homebrew's tarball but NOT Homebrew's build: see
# scripts/build-macos-tmux.sh for why the prefix and the zone allocator matter.
PIN_TMUX_VERSION=3.8
PIN_TMUX_URL="https://github.com/tmux/tmux/releases/download/${PIN_TMUX_VERSION}/tmux-${PIN_TMUX_VERSION}.tar.gz"
PIN_TMUX_SHA256=e79c699c7e949dccd0a4a125e17b8d1261e311b16979dbc8eb34542f3966d82e
PIN_LIBEVENT_VERSION=2.1.13-stable
PIN_LIBEVENT_URL="https://github.com/libevent/libevent/releases/download/release-${PIN_LIBEVENT_VERSION}/libevent-${PIN_LIBEVENT_VERSION}.tar.gz"
PIN_LIBEVENT_SHA256=f7e9383b8c0baa81b687e5b5eecc01beefaf1b19b64151d95ed61647fe7a315c
PIN_UTF8PROC_VERSION=2.12.0
PIN_UTF8PROC_URL="https://github.com/JuliaStrings/utf8proc/archive/refs/tags/v${PIN_UTF8PROC_VERSION}.tar.gz"
PIN_UTF8PROC_SHA256=f564011d38b2888d583d510b08e69ffa15aa117155db1b9b49ef1dfe1fa25111
PIN_JEMALLOC_VERSION=5.4.0
PIN_JEMALLOC_URL="https://github.com/jemalloc/jemalloc/releases/download/${PIN_JEMALLOC_VERSION}/jemalloc-${PIN_JEMALLOC_VERSION}.tar.bz2"
PIN_JEMALLOC_SHA256=200776fac271093e7c2f21edd6d62657ecd2be578d9328633f2a86bfa6ef4f1d
PIN_TMUX_MACOS_MIN=13.0

PIN_CLAUDE_VERSION=2.1.296
PIN_CODEX_VERSION=0.162.1

# Default listen port (container used 30141; keep it so docs/screenshots match).
# Overridable, like PI_AGENT_HOME: a machine that already serves something on
# 30141 -- including an earlier pi-agent of its own -- needs a second install to
# bind elsewhere. Since 0.2.26 the service stage does not take this value as it is:
# it saves the port in $PI_AGENT_HOME/pi-web-port (PI_WEB_PORT when set, else the
# saved one, else the existing unit's or plist's, else 30141), so a reinstall or an
# upgrade without PI_WEB_PORT keeps a port chosen earlier (install.sh service_port,
# rootfs/bin/pi-agent-settings.sh, `pi-agent port`).
PIN_PI_WEB_PORT=${PI_WEB_PORT:-30141}

# Google Antigravity CLI stable manifest observed 2026-12-05. The archive
# digest is Google's SHA-512, pinned here rather than trusting a moving manifest.
PIN_AGY_VERSION=1.5.25
PIN_AGY_BASE=https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.25-4542227695927296
PIN_AGY_MACOS_X64_SHA512=243220c0275aa4349300cbbe9e59da3ed0eb60c753d0acaada777aa5bfe5862a03cc883df19e2cd126ed3e537d10faf1d38681ec61cb0e4edf278fb6300ccac5
PIN_AGY_MACOS_ARM64_SHA512=e007426b67a3fbff14bd954c1061cb839b3229562731a5a4968448bddcf4a68c0d6d55e5ed6de0bbf049673e31a4fd3b50522848b6e0c142996ed79352c2e40a
PIN_AGY_LINUX_X64_SHA512=b14aeb6be86ba4111ed327e18c6b7b624bb17d34dbf9d72b9e3abb77af7caf1108a45fe6f480764f1e95adeb684bc4112642bc0ce4d5a7637a6eef74edf85e0a
PIN_AGY_LINUX_ARM64_SHA512=dc0b974affde9623b159eec34d72fd48f0d220538a7fa60c68ff78615e65b732a3e02069f0c46c3c7d25493a19f9a6da6fe60dd71d35dc3eb1dc5718b747d446
