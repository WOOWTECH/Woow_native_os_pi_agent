# Testing / QA

> Each dated section records one run and the versions of that day (for example Claude Code 2.1.296, `@getpaseo/cli` 0.11.2 or the
> Omnigent plugin 0.3.31 in the first sections). They are not the current pins; those are in `lib/pins.sh`.

## Linux — validated 2026-11-01 (on an internal Ubuntu 24.04 host)

A full QA pass on a clean machine. All green.

### Clean one-command install
`./install.sh` from a wiped `$PI_AGENT_HOME`, all 9 stages end to end:

```
preflight (skips apt when deps present) → node 22.23.4 → fetch (plugins +
settings-patch sha256 verified) → piweb (built from source, Omnigent/Paseo
routes compiled, CJK patch applied) → clis (claude 2.1.296 + codex 0.162.1) →
paseo (@getpaseo/cli 0.11.2) → omnigent (0.16.0 uv venv) → wire (settings.json
auto-registers both plugins) → service (systemd --user, enabled + started)
done: preflight node fetch piweb clis paseo omnigent wire service
```

### Smoke test (`tests/smoke-linux.sh`) — 24 passed, 0 failed
- **versions**: pi 1.4.0, claude 2.1.296, codex 0.162.1
- **service**: active + enabled (survives boot)
- **http**: `/`, `/api/home`, `/omnigent` all 200
- **plugin state**: `settings.json` registers both plugins; `/api/omnigent`
  reports `active:true`, 3 engines, version 0.3.31
- **skill sharing**: a skill under `data/skills/` is visible through
  `~/.claude/skills`, `~/.pi/agent/skills`, and `~/.agents/skills`
- **MCP sharing**: an http + a stdio server from `data/mcp.json` land in both
  `~/.claude.json` and `~/.codex/config.toml`; `claude mcp list` lists them;
  removing one prunes it from both (managed-marker tracking)
- **restart**: pi-web serves again after `systemctl --user restart`

The observations above are historical. The legacy `tests/smoke.sh` and its
`smoke-linux.sh` symlink now refuse unconditionally: they replaced shared MCP
state and restarted a fixed per-user service. They are not a tenant acceptance
command. See [owned native acceptance](OWNED-NATIVE-ACCEPTANCE.md) for the new
isolated seam, safety-fixture scope and still-pending Ubuntu/WSL2 execution.

### Browser verification (real Chromium, over an SSH tunnel to localhost:30141)
- Settings dialog renders all 8 tabs: 一般 · 模型 · 技能 · 子代理 · 外掛 · MCP ·
  **Omnigent** · **Paseo**. UI is Traditional Chinese.
- The **Omnigent** tab is fully populated: connection form + the three detected
  engines (Claude Code 2.1.296, Codex 0.162.1, Pi Agent 1.4.0) + the
  conversation-verification panel. (Before the `settings.json` fix it showed
  "插件已停用".)

### Known-remaining (need external input, not installer bugs)
- **Live Omnigent connect** needs an Omnigent **server URL + account/password**.
- **Model availability** ("0 個模型") needs model auth: `claude auth login` /
  `codex login` (the user's own accounts) or an Omnigent server connection.
- **macOS** is gated on the plugin portability item — see `DESIGN.md` §6.
- **Windows (WSL2)** reuses this exact Linux path; see the Windows 11 (WSL2) section below.

## Pi → LiteLLM gateway — validated 2026-11-01

Wired with `pi-agent-litellm set --base-url <gw>/v1 --key-stdin` against the
WOOWTECH PaaS LiteLLM release (a per-workspace `paas-ws-*` Helm release reached
over its public hostname). The key lands in `$PI_AGENT_HOME/litellm.env`
(mode 600) and `models.json` references it as `${LITELLM_API_KEY}`, so no
credential is stored in `models.json`.

Verified on the Linux host:
- `pi auth check --provider litellm --json` → `{"status":"ready","authType":"api_key"}`
- `pi --list-models` lists all **81** gateway models
- **Conversation + model switching**: four different models each returned their
  own distinct expected string —
  `apporo/gpt-6-astra`, `apporo/gpt-6-sol`, `chatgpt-pool/gpt-6-sol`,
  `qwen3-4b-cluster1` (a local GPU endpoint behind the gateway).
- Select with the provider prefix: `pi --model litellm/apporo/gpt-6-astra`.
  Ids keep their slashes because that is what goes on the wire.

### Findings worth knowing
1. **Most gateway models fail for upstream billing/quota reasons, not wiring.**
   Probing all 81: **24 answer**. The rest fail upstream —
   `woowtech/claude-*` and `anthropic/*`: Anthropic credit exhausted;
   `chatgpt/*`: `usage_limit_reached`; anything routed through OpenRouter
   (`deepseek/*`, `z-ai/*`, `openai/*` per `/model/info`): HTTP 402
   "upstream provider declined for a billing reason".
   Reliable groups observed: `apporo/gpt-*`, `chatgpt-pool/gpt-*`,
   `qwen3-4b-*` (local GPU), several `:free` models.
2. **A default in `settings.json` needs both keys** (pi 1.4.0;
   corrected 2026-11-10 — this note used to say `pi -p` ignores `defaultModel`).
   Pi starts with the saved default only when `defaultProvider` *and*
   `defaultModel` are set (`core/model-resolver.js`, `findInitialModel`), which
   is what pi-web's "set as default" writes. Without them it takes the first
   catalog entry — `anthropic/claude-fable-5.1` here, one of the no-credit ones.
   With both, a bare `pi -p` used `litellm/apporo/gpt-6-sol` (2026-11-09, on an
   H618 board). `pi-agent-litellm probe --apply` now writes them, and
   `pi-agent-litellm default MODEL` sets them; see the H618 section below.
3. **Using Pi *through Omnigent* needs two files that `models.json` does not
   touch.** Omnigent enumerates a self-hosted Pi's models in
   `omnigent/harnesses/pi_native/credentials.py::pi_own_login_model_options`
   as the **intersection** of
   - `<agent-dir>/auth.json` — provider ids Pi has logged in to, and
   - `<agent-dir>/models-store.json` — Pi's catalog cache, which is
     **undocumented** (Pi's own configuration.md does not list it).

   It never reads `models.json`, which is the documented way to add a
   compatible endpoint. So a gateway wired the documented way is invisible to
   Omnigent: `pi auth check` says `ready`, `pi --list-models` shows every model
   and conversations work, while Omnigent reports `MODELS_UNAVAILABLE` and the
   mobile UI shows "Models unavailable".

   Note this is **not** a bug in `pi-omnigent-plugin`: its own
   `nativePiLoginFingerprint()` gate (also `auth.json`-based) is consistent
   with what the host requires. The gap is in the `omnigent` package itself
   (0.16.0, Databricks, Inc.) — a third-party dependency, not ours.

   **Resolution**: `rootfs/bin/omnigent-model-options-patch.py`, applied by
   `pi-web-start.sh` on every start (before the Omnigent host manager boots —
   the manager holds the module in memory for its whole life). It replaces
   `pi_own_login_model_options()` so that an empty file-pair result falls
   through to `pi --list-models`, which already knows the gateway's models.
   Idempotent, version-gated to omnigent 0.16.0, keeps a `.orig`, and never
   fails the start. Shared with `Woow_k3s_pi_agent_package`
   (`charts/pi-agent/files/`), where the same script runs from the chart's
   postStart hook. It reads only the rows under the `provider  model` header
   of that listing (with nothing configured Pi prints a "No models available"
   notice and exit code 0, which is not a model) and gives the CLI 12 seconds,
   because the Omnigent server stops waiting for the host after 15.

   **Verified on this host**: with `auth.json` and `models-store.json` BOTH
   empty — i.e. no credential stored anywhere outside `litellm.env` — a service
   restart applies the patch automatically and all three engines come up
   `ready=true verified=true` (claude 4, codex 8, pi 24) with the connection
   phase at **`ready`**; `verify --engine pi` passes on a real conversation.

   An earlier workaround seeded `auth.json` via an interactive `pi /login` plus
   a hand-written `models-store.json`. The patch makes both unnecessary, and
   removing the `auth.json` entry takes the gateway key back out of cleartext.

4. **Prune dead models, or every unqualified Pi run fails.** Pi's automatic
   selection takes the **first** entry in the provider's model list, and the
   gateway's alphabetically first model (`anthropic/claude-fable-5.1`) is one
   of the no-credit ones — so `pi -p`, and Omnigent's own verification, both
   died with `PROVIDER_PAYMENT_REQUIRED` while 23 working models sat further
   down the list. `pi-agent-litellm probe --apply` tests every model and keeps
   only the ones that answer (81 → 24 here), which makes the automatic default
   a working model and the Omnigent picker honest.

   Two gaps in that, found on the H618 boards (section below): the probe asked
   for 96 output tokens, and OpenRouter decides from `max_tokens` whether the
   credit left covers a request, so models passed it that refused every real
   turn with 402; and a later `refresh` put the dead models back on top. Since
   2026-11-10 the probe asks each model for the output Pi will ask it for, and
   `--apply` also writes Pi's default, which a refresh leaves alone.

## macOS — validated 2026-11-01 (M2 MacBook Air, macOS 26.4.1, 8 GB RAM, arm64)

Clean host, no previous install, no Homebrew dependency. All nine stages ran,
then `tests/smoke.sh`: **24 passed, 0 failed** — the same suite and the same
score as Linux.

```
preflight (brew optional; found at /opt/homebrew, installed tmux)
node 22.23.4 darwin-arm64 (scoped; system Node untouched)
fetch (plugins + settings patch sha256 verified; darwin patch applied)
piweb   (built from source, 2 workers / 2560 MiB heap for an 8 GB host,
         both settings routes compiled, node-pty darwin-arm64 prebuild,
         CJK patch applied)
clis    claude 2.1.296 + codex 0.162.1, both darwin-arm64
paseo   @getpaseo/cli 0.11.2 with darwin-arm64 packages, 0 linux packages
omnigent 0.16.0 in a uv venv (uv's own CPython; system python3 is 3.9)
wire + service (launchd agent, RunAtLoad + KeepAlive)
```

`tests/darwin-premises.mjs` — 11 OS-level premises the plugin port rests on,
all passing, including that `O_EXLOCK` releases its lock when the holder is
SIGKILLed. It also **corrected a wrong premise**: `process.title` does take
effect on darwin, so an ownership check on `argv[0]` stays valid there. See
[`MACOS.md`](MACOS.md).

### Traps this run exposed

- **A leftover SSH tunnel nearly produced a false pass.** Port 30141 on the Mac
  was held by a `-L` forward left from an earlier session, so the first round of
  `/`, `/api/home` and `/omnigent` returned 200 **from the Linux box**, while the
  Mac's own pi-web was dying with `EADDRINUSE` under launchd. `/api/home` returns
  the agent's home path, which is what gave it away. Always confirm *which* host
  answered before calling a port test a pass.
- **`$HOME` is scoped on purpose.** `pi-agent-env.sh` repoints `HOME` into
  `$PI_AGENT_HOME/home`, so a test that looks for the launchd plist in
  `~/Library` finds nothing. The smoke test captures the real home before
  sourcing it.
- **A flaky assertion, not a product bug.** `claude mcp list` health-checks every
  account-level MCP server (a dozen claude.ai ones on the test hosts) and took
  >40s before reaching the fixture. `claude mcp get <name>` answers in ~1.5s and
  still proves claude read the shared config.

## Host-name suite — v0.2.2 (macOS and Linux)

```bash
bash tests/host-name.sh      # exits non-zero on any failure
```

Hermetic: temp directories and a stub Omnigent server on `127.0.0.1`. It never reads
or writes `~/.omnigent`, a running install or a real server, and starts nothing
(`tests/smoke.sh`, which restarts the service, is not involved). The one thing it
fetches is the pinned `pi-omnigent-plugin` tarball from its release URL — cached,
and refused unless its sha256 equals the one in `lib/pins.sh` (`PA_TEST_PLUGIN_TGZ`
supplies a local copy for offline runs, verified the same way). It needs `node`, and a
`python` that imports `httpx` and `yaml`; the driver uses the install's omnigent
python read-only, then `python3`, and otherwise builds a throwaway venv.

| suite | what it proves |
|---|---|
| **A** `pi-agent-host-name` | `seed` writes `<hostname> (pi-agent)` only when there is no name (idempotent, never overwrites, mode 600/700, every other line kept byte for byte, awkward shapes refused with a warning, never fails); a name equal to the plain hostname is warned about and **not** renamed; `set` takes any name — an old host's exact name included — and refuses malformed ones; the file is always the install's own (`OMNIGENT_CONFIG_HOME` and `HOME` are never followed); `check` reads the plugin's last refusal |
| **B** the plugin patch | applies once, second run is a byte-identical no-op, `.orig` stays pristine, a version it was not validated against or a moved anchor leaves the files alone with a `WARN:`, never fails, composes with the session-home patch in either order, valid Python for every interpreter present, and the new hints load |
| **C** `install.sh` | `wire` installs the three new files, patches and seeds (twice: no change), warns on a plain-hostname install, survives a skipped patch; the real `fetch` stage (from `file://` copies of the pinned tarballs) patches a fresh tree and again after the tree is replaced |
| **D** Node layer | `PI_AGENT_TAKEOVER_HOST_ID` reaches the Python adapter through the plugin's own `runtimeEnv`/`runJSON`; a refusal travels `initialize()` → `state.json` → `status()` (with the new hints) and `check`, while `connect` prints only the code |
| **E–H** the guard | the **real patched `omnigent.py`**, its own httpx client, against a stub serving `/v1/me` and `/v1/hosts`: no collision / empty list / own host_id (dashed, upper-case) start the host; a same-named host (online or offline, any case) is refused with the zh-TW message carrying the exact lines; another account's host is not a collision; every server failure (401/403/5xx, not JSON, no list, unreachable) is `HOST_NAME_UNVERIFIABLE` and starts nothing; `PI_AGENT_TAKEOVER_HOST_ID` works only as an 8–32 hex prefix covering **every** colliding host, never for `1`/`true`/a typo, never for an online host, and is spent once honoured; the guard only ever issues GETs, and sits at the spawn |
| **K** real omnigent | `load_or_create_host_identity` keeps the seeded name (ASCII, CJK, quotes, backslash) and generates only the `host_id`; skipped when no python has the `omnigent` package |

Recorded 2026-11-03 for v0.2.2:

| platform | result |
|---|---|
| macOS 26.4 arm64 · node 24.11 · Python 3.12 · omnigent 0.16.0 | **134 passed, 0 failed, 0 skipped** (v0.2.2); **138 passed, 0 failed, 0 skipped** with v0.2.3's four cutover-name cases (A19–A22) |
| Ubuntu 24.04 (Linux 7.0) · node 20.20 · Python 3.12.3, throwaway venv, isolated tree under `/tmp` | **128 passed, 0 failed, 1 skipped** (K: no `omnigent` package without using the machine's live install) |

Test strength was checked by hand with 26 deliberate regressions (guard fails open;
any non-empty takeover value accepted; offline duplicates ignored; takeover of an
online host allowed; own `host_id` treated as a collision; seed overwrites a name;
the tool follows `OMNIGENT_CONFIG_HOME`; the patch not idempotent; wire not seeding,
not patching, not installing the tools; config world-readable; the takeover variable
left in the started host's environment; no version gate; case-sensitive names;
other accounts' hosts counted; and so on). Every one makes the suite fail; the runner
is not part of the repository.

Not covered, and said so in `docs/RELEASE-0.2.2.md`: a live Omnigent server. The stub
is shaped from the plugin's own use of `/v1/me` and `/v1/hosts`.

## macOS session home + cutover — validated 2026-11-03 (M2 MacBook Air, macOS 26.4.1, 8 GB)

`tests/session-home-macos.sh`: **292 passed, 0 failed** (262 in v0.2.3; v0.2.4 adds 9 cases for the host's umask, 2 assertions that the started host has it, and 19 for a power cut after the repair) (about 7 minutes on a quiet machine, up to 14 under load). Real launchd jobs with
throw-away `io.woowtech.pa-shtest.<pid>.*` labels, fake hosts under a fake home, a stub of the
Omnigent server API on 127.0.0.1 (which reproduces the server's host rotation) and fakes of the
plugin's `pi-omnigent repair` and of pi-web's resume. It never touches `~/.omnigent`,
`ai.omnigent.*`, `io.woowtech.pi-agent` or a real server. See docs/MACOS-CUTOVER.md.

| section | passed | what it proves |
|---|---|---|
| 0 config merge | 15 | adopts host id + name; adds what is missing; never overwrites; added providers lose `default`; two servers refused; omnigent's own `load_providers` parses the result; `extend_path` |
| 1 baseline | 8 | fake old launchd host + fake install both connected, conversations bound as seeded |
| 2 refusals, dry run | 29 | `enable` refuses a live or loaded old host; a dry run changes nothing (whole-tree checksum) and never runs the plugin CLI; every blocker (busy conversation, foreign host, old host offline, login not confirmed, install too old, plugin unpatched) |
| 3 cutover | 61 | plists parked byte for byte and disabled; `~/.omnigent` parked + linked + hard-linked; identity adopted; the plugin's repair ran once, under `env -i` (a decoy variable did not leak), with the real home, **before** the service started; host runs with the real HOME and the old PATH appended; the **server** shows the same host online, same name, all 14 conversations bound, **no row rotated**; an unpinned host in this install's directory is not "ours" |
| 4 restart | 9 | a detached job survives its killed parent, replaces the host, removes its own plist |
| 5 uncutover | 20 | plists, parked directory, config, `connection.json` and `state.json` back byte for byte; journal archived; the old host online again with its conversations |
| 6 forced failures | 90 | six cycles (the server renames the host; the server drops the bindings; the host cannot start with session home; the repair fails; the repair "succeeds" without saving the receipt; the service does not come up), a worker killed half way and recovered at the next login, and a rollback that cannot confirm everything reporting INCOMPLETE until `uncutover` finishes it: each ends with everything as before, byte for byte |
| 7 / 7b / 7c enable, disable, restart | 23 | `enable`/`disable` leave the fake home byte for byte as it was; restart with session home alone moves the host to the real HOME and back; an unhealthy session home is reverted by the restart itself |
| 8 negative control | 2 | a new host id under the old name rotates the old row and repoints the conversations (what adoption avoids) |

Linux regression (Ubuntu 24.04, isolated `/tmp`): `bash -n` of `pi-agent-session-home`,
`pi-web-start.sh`, `pi-agent-env.sh`, `install.sh`; `pi-agent-session-home status` takes the unchanged
Linux path; the Darwin block of `pi-web-start.sh` is a no-op on Linux even with a state file present.

Not covered: the real `ai.omnigent.host` job's shutdown behaviour; the real plugin's `repair` (faked
from its source); the server's real reaction to a reused host id; Omnigent.app at run time; macOS
privacy prompts for the new host program; a real reboot mid-cutover; the woowtech MacBook.

## The `pi` wrapper under session home — validated 2026-11-03

`tests/pi-wrapper-session-home.sh`: **12 passed, 0 failed**, hermetic (a temp directory and a fake
node that only reports its environment). It pins which HOME and which Pi data directory the
wrapper hands to pi with session home off and on -- including that a user with **no** Pi
configuration of their own keeps the install's data dir -- and it **fails against the wrapper
published in v0.2.2** (4 of the 12, the cases where the user has a Pi of their own): run it
with `PI_TEST_WRAPPER=<older pi>` to see the bug it guards. The bug was found on the first Mac
cut over: Omnigent's own verification of the Pi engine answered `MODELS_UNAVAILABLE` (claude
verified fine), because the scoped pi kept the user's HOME but read this install's empty data
directory instead of the user's own `~/.pi/agent`. See docs/SESSION-HOME.md.

## Release 0.2.4 — the three suites added after the first real pkg install over a cut-over Mac

Run from a shell with a strict umask (077) on purpose: that is the condition that exposed all three.

| suite | what it pins | result | watched to fail before the fix |
|---|---|---|---|
| `tests/session-home-macos.sh` (nine new cases + two assertions) | the host a cutover starts gets the replaced job's umask (its plist's `Umask`, else 022), not the worker's strict one; a restart keeps it | 292 passed, 0 failed in all | yes: the host had 077 (1 failure) and the helper did not exist (9) |
| `tests/build-macos-pkg.sh` | an unsigned pkg built under umask 022 **and** 077 has a payload that other users can read and enter, with `install.sh` and the installed scripts executable for them | 8 passed, 0 failed | yes: under 077 the payload directory itself was 700 and every script lost its bits (3 failures); with the first two defences removed the build refuses on its own check (`PI_TEST_BUILDER=<mutant>`) |
| `tests/installer-rerun.sh` | the omnigent stage run twice over one install root, and over a half-made venv, exits 0; the stand-in uv refuses to create a venv over a non-empty directory, as uv 0.12 does; one check runs the real pinned uv | 7 passed, 0 failed | yes: the second run failed with uv's own message (3 failures) |

Measured on real Macs rather than in a sandbox (the commands are in OPERATIONS-GOTCHAS.md sections 17-20):

- a host's umask, through the host's own `mkdir` (the server's "create directory on a host" call):
  the cut-over host 700 (umask 077), the host restarted afterwards by pi-web 755 (022);
- macOS privacy consent for the install's `node`: one Mac *granted* for Desktop, Documents and
  Downloads (and `AllFiles` denied), the other *not decided* -- the preflight agrees with the
  unified log wherever the log has an answer;
- the v0.2.4 payload installed by `installer -pkg` over the cut-over MacBook: all nine stages, exit 0;
  config, receipt, state file, journal, the parked plists and the owner's `~/.pi/agent` byte-for-byte the
  same; the host process kept running (same pid); the server still showed the same host row and all
  16 conversations bound; Claude and Pi verified afterwards; memory never below 33% free, the two
  Apple review demos running throughout.

## Windows 11 (WSL2) — 2026-11-05: preview; run on a hosted Windows runner, against a real Omnigent, on one real Windows 10 PC and in a Windows 11 virtual machine; not yet on a real Windows 11 PC

See [`WSL2.md`](WSL2.md) for the feature and [`WSL2-PLAN.md`](WSL2-PLAN.md) for the design and the
experiments (E1-E14) a real machine still has to settle.

Everything in this section was run on `v0.3.0-rc.2` to `v0.3.0-rc.7` and the previews before them. The candidate `v0.3.0-rc.9` is
covered only by the last Windows section of this file, which lists local Linux checks and the two runs on a GitHub Windows runner so far.

**Linux side: 204 checks in a sandbox** (`bash tests/wsl.sh`; macOS 26.4, bash 3.2, as of `v0.3.0-rc.7`; the rc.9 candidate gives the
same 204 on Linux, see the last Windows section). Every check runs against
a throw-away directory and stubs -- Windows programs, `useradd`, `apt-get`, `loginctl`, `systemctl`, `/proc/version`,
`/run/WSL`, `/run/user`, `/etc` -- so it never touches a real WSL, a real install or the real `/etc`. The same suite
runs on Ubuntu and macOS in CI (`wsl2-linux.yml`).

| section | checks | what it proves |
|---|---|---|
| `win` | 59 | `pi-agent-win`: finds a live interop channel when a systemd service has none, keeps the session's own, exit 3 and a clear message when none is live, exit 127 for a missing program; `ps` never loads the profile, never waits for input, forces UTF-8, passes the exit status through; `open` uses wslview or `Start-Process`, doubles quotes (no PowerShell injection through a URL), converts Linux paths; `doctor` lists every problem, skips what depends on a failed check |
| `ctl` | 19 | `pi-agent`: `open` goes to the Windows browser on WSL and is unchanged elsewhere, `doctor` routes to `pi-agent-win`, `XDG_RUNTIME_DIR` is derived when a `wsl.exe -u USER --exec` session has none, and left alone when it has one or on macOS |
| `env` | 12 | `pi-agent-env.sh`: System32 and PowerShell are appended LAST (a Windows node/npm/git cannot shadow ours), once, only when the installer recorded them and they exist; an existing `BROWSER` is kept |
| `install` | 26 | `install.sh`: refuses a home on a Windows drive, warns without systemd, derives the user bus, survives a missing `$USER` under `set -u`, says where Windows finds pi-web, `wire` installs `pi-agent-win`; plain Linux is unchanged |
| `rootsetup` | 39 | `scripts/wsl-root-setup.sh`: creates the user once, writes `wsl.conf` (interop on/off), switches off the first-run prompt and cloud-init, hands over the installer, records the Windows directory, refuses bad input and a non-root caller; `packages`; `linger` waits for the bus and times out |
| `bundle` | 46 | `scripts/build-wsl-bundle.sh`: one-directory tarball, same commit gives the same bytes, published sha256 is the tarball's, stamped installer has a UTF-8 BOM and no placeholder left, refuses a VERSION mismatch, a bad version and an unknown placeholder |
| `smoke` | 3 | `tests/smoke-wsl.sh` (until rc.7 `tests/smoke.sh`) under a real pty: what it runs has no terminal on stdin. The harness proves it really gives a terminal, and every program the self-check touches is a stand-in |

Test strength was checked by hand with **32 deliberate regressions** (probe skipped, session channel ignored, profile
loaded, output not UTF-8, quotes not doubled, `$USER` unguarded under `set -u`, user bus not prepared, Windows-drive
install allowed, `wire` forgetting the tool, interop always on, user created every time, root accepted, bus not
awaited, no BOM, VERSION not checked, ...). Every one makes the suite fail. `shellcheck -S warning` is clean.

**Windows side: written without PowerShell or Windows, then run in CI** (`.github/workflows/wsl2-windows.yml`,
`windows-2025`: Windows Server 2025 build 26100, WSL 3.0.3.0, Windows PowerShell 5.1 and pwsh 7). The first run
answered the open question: **a hosted Windows runner does run a real WSL2 distro**. What it showed, in order:

1. GitHub refused the workflow file (`matrix` is not allowed in a step's `shell:`).
2. The installer got as far as the first call into the VM and died: the bundle's scripts had **CRLF** (`git archive`
   honours the Windows `core.autocrlf=true`), so bash stopped at `set -euo pipefail\r`. Fixed by turning the conversion
   off when archiving and by `.gitattributes`; `tests/wsl/bundle.sh` now reproduces it on any machine. The independent
   review had predicted this one.
3. With that fixed the **whole install ran green under Windows PowerShell 5.1**: exit 0, smoke 24/24, Windows reaches
   pi-web on `localhost:30141`, and the keep-alive keeps the distro up where the control without it stops.
4. Pester refused a `BeforeEach` in the root of the file (Pester 6 now exists; the tests are written for 5 and pinned
   to it) and then, once wrapped in a `Describe`, 102 of 103 passed under both shells -- the one failure was a wrong
   regular expression in the test itself.
5. The end-to-end job also runs the installer again over the finished install, the interop from an ordinary session
   and from a systemd user service, the logon task registration, `-Uninstall` (the service stays off when the distro is
   started by hand), and `-Uninstall -PurgeData` with a real `wsl --export` (about 7 GB here) and `--unregister`.

An independent review of the PowerShell (17 findings, each checked against the code) found, among others, two ways
the uninstaller could delete data it should not, and that `tests/smoke.sh` overwrote and then emptied the user's own
`mcp.json` (it now restores it, also when interrupted; that fix has no test of its own). Since rc.9 that script is
`tests/smoke-wsl.sh`; `tests/smoke.sh` is now the refusal stub described at the top of this file.

**The published release.** `release.yml` ends with a job that takes the command out of the guide and runs it with `-Yes -NoAutostart`
on a hosted Windows runner, against the release just published: the HTTPS download and its redirect under Windows PowerShell 5.1, the stamped
URLs and sha256, the pi-web tree from the release. It then downloads the release's `Install-Pi-Agent.cmd` and runs it over that install, with the
same options and stdin from NUL. `v0.3.0-rc.2` and `v0.3.0-rc.3` (the first with the Windows 11 fixes, its keep-alive started through `conhost.exe --headless`): both exit 0, smoke 24/24 on the last, and the distro marker names that version. It is still a
runner where WSL is already in place, not a real PC, and `cmd.exe` running the file is not a double-click: no mouse, no Windows warning. The same
release: marked pre-release, `releases/latest` unchanged (v0.2.4 for rc.2, v0.2.5 for rc.3: someone else's release from main in between), and the script, bundle and double-click file byte for byte what a local build of that
commit gives. That describes the job as it was at rc.2 and rc.3. Since rc.7 it is written to install with the signed `Install-Pi-Agent.exe` first (after checking its signature) and then to run the signed one-line command from the guide over that install; it no longer runs the `.cmd`.

**The published rc.3 on the real Windows 10 PC (2026-11-05).** Someone was using the PC (irregular bursts of input, measured with `GetLastInputInfo`) with 0.6-1.2 GB of RAM free, so nobody double-clicked: at the owner's word, `Install-Pi-Agent.cmd` from the release (sha256 matches) ran from a one-shot task in the signed-in session through `conhost.exe --headless`, stdin from NUL, after a `-DryRun` of the same file. From the dev build (marker `installer=0.2.4`) to `0.3.0-rc.3`: exit 0, smoke 24/24, about 6 minutes, 5 of them downloading pi-web again over that PC's Wi-Fi. Port 30142 kept; the Claude, Codex and LiteLLM credential files unchanged in size and time; conversation and note counts the same; the Omnigent host id unchanged and connected; `doctor` 7/7; no `qa_*` left by the smoke test.

A re-run does not replace a running keep-alive: the new process loses the mutex to the old one and exits, and `Wait-PaKeepalive` is satisfied by the old process, so on an upgrade the check does not exercise the new command line and the fallback cannot trigger (a bug, for the next version). So the old one was stopped by hand and the task started: up in 0.3 s, parent `conhost.exe`, no new window in 14 s of polling about every 15 ms. With the old `wsl.exe` gone, pi-web answered 32 of 32 probes over 100 s and the Linux did not restart (PID 1 up 104 251 s, kernel 104 253 s). `ps -o lstart` for that same PID moved by 8 seconds between two readings, so compare ages, not start times. Not covered by that run: the browser and Windows warnings on Windows 10, and a real sign-in with the new command.

**The warnings and a sleep on the same PC, from outside (2026-11-05, evening).** Nobody was at the PC (no input for 27 minutes, checked again before each action, and `GetLastInputInfo` read over minutes tells a person's irregular bursts from a program's regular ones), and the owner asked for it to be tried without anyone there. Everything ran from one-shot tasks in the signed-in session through `conhost.exe --headless`, with UI Automation for reading and pressing, and `PrintWindow` on the test's own windows only, so no other window appears in a capture. Browsers ran on throw-away profiles (`--user-data-dir`), never the user's; they need `--force-renderer-accessibility` and `--disable-features=CalculateNativeWinOcclusion` to expose a page while covered by other windows. A trap: a new Edge profile signs itself in with the Windows Microsoft account and starts syncing, so it was closed and deleted at once; a next time should use `--guest`.

- Chrome 157 downloaded the `.cmd` with no warning at all; Edge 156 asked to keep or delete, in the same words as on Windows 11. ZoneId=3 and a matching sha256 either way. Fresh profiles only.
- The default action on the file in Explorer (a UI Automation Invoke, not a physical mouse) gave `Open File - Security Warning` in zh-TW, as on Windows 11. Its buttons expose no Invoke pattern, so `BM_CLICK` pressed Run. The console then showed Chinese and colours correctly, the streamed output stayed in column 0 (no proof of the carriage-return fix: this PC has no Windows Terminal, where the staircase was seen), and the run ended 24/24 at `pause` in 2 min 23 s.
- UI Automation Invoke counts as input: `GetLastInputInfo` resets at that moment, so an idle check has to allow for the test's own actions.
- Sleep: `SetSuspendState(Suspend)` after a 60-second cancelable countdown, with a `WakeToRun` task listed by `powercfg /waketimers` first. Asleep 5 min 22 s, woken by the timer (`powercfg` and the Power-Troubleshooter event agree). Port 22 answered from outside 5 s after the wake. The Omnigent host logged `Resumed from suspend (~311s)` and reconnected within a second. Reported connected on all 15 samples, from 42 s after the wake. Same keep-alive and `wsl.exe` PIDs, PID 1 and services not restarted, no crash or driver-error events, a real turn answered on Haiku 5.5. The clock in Linux was off by up to 2.7 s, in both directions, for about 5 minutes; 13 samples about 10 minutes after the wake were within 20 ms.
- A PC woken by a timer goes back to sleep after two minutes unless someone touches it, so the task keeps `ES_SYSTEM_REQUIRED` set until `GetLastInputInfo` moves. Without that a PC that normally never sleeps would have been left asleep.
- The first conversation after the wake got no reply, for a reason unrelated to the sleep: the message reached the runner at 19:01:42.97, Claude's input was ready at 19:01:44.68, and the message is not in the server's history. Sending 25 s after creating the session worked. Seen once.
- Not covered: a longer sleep, a wake by keyboard or power button, a password on wake, a physical double-click.

**A Windows 11 virtual machine (2026-11-05), not a real PC.** Nothing else answers what a double-click, a first-time WSL enable with a
reboot, a sign-out, or a default Windows Terminal do, and no Windows 11 PC was within reach. A throw-away Actions job on a branch outside
the repository's history (never merged, deleted afterwards) boots Windows 11 Enterprise Evaluation (zh-TW, build 26300.9457 = 26H2) under QEMU/KVM
on an `ubuntu-latest` runner (4 vCPU, 15 GB, nested virtualization on) and is driven from outside. The runner cannot be reached, so
commands go in through one git branch, results and screenshots come out through another, and a small agent inside the guest fetches PowerShell
scripts and posts their output. Windows is installed unattended (LabConfig bypass for TPM and Secure Boot). Edge, Explorer and Windows Terminal were
used by mouse and keyboard, as a user would, and judged from screenshots.

The CPU flags Windows 11 with Hyper-V accepts on that host are `host,pmu=off,amd-psfd=off,+invtsc,hv_relaxed,hv_vapic,hv_time,hv_spinlocks=0x1fff`.
More `hv_*` flags reset-loop the first boot from disk; none at all gives blue screen 0x3B in `HalpAllocatePmcCounterSetEx` (an `rdpmc`; KVM has no PMU there);
`amd-psfd` left on makes Hyper-V's write to MSR 0x48 fault; without `invtsc` the root partition makes about 24 000 MSR exits a second and sign-in hangs.

Limits. Windows under KVM under Azure is two levels of virtualization, WSL2 inside it a third: everything is 10 to 30 times slower and the machine froze
four times (three at sign-in, one in the middle of the install) until it was reset by force. With Hyper-V running, three of four sign-ins hung.
Adding `-svm` to the CPU (no AMD-V visible, so Windows starts no hypervisor) fixed that: 4 sign-ins and 2 reboots in a row, sign-in in 25 seconds. The sign-out/in,
reboot, standard-user and no-virtualization checks ran in that state. So the Linux half did not finish on this machine (an import took close to 6 minutes, each
`wsl.exe` that starts the Linux 1-2): its results come from the other environments. S3 sleep is not offered to the guest (hibernate is), so sleep and wake cannot
be tested in a VM at all.

What it showed is listed in [`WSL2.md`](WSL2.md) under "已在 Windows 11 的雲端虛擬機上驗證": the real Edge and Explorer warnings; Smart App Control blocking a `.cmd`
and the two ways round it; first-time WSL enable, UAC, reboot prompt, reboot, automatic resume (twice); the 60 seconds the built-in `wsl.exe` waits for a key on a console
(rc.2 sat still for 2 minutes there); the message when virtualization is off (E14); a standard user registering the logon task (E4); and three bugs found and fixed:
a Windows Terminal window opened at every sign-in (`-WindowStyle Hidden` cannot hide it; `conhost.exe --headless` leaves no window), `ERROR_TIMEOUT` on the first import
after a reboot, and a Linux that WSL could not start being called "not created by this installer" with `wsl --unregister` as the advice. Each fix has Pester tests; the
keep-alive change was also run through the same logon task, a sign-out and in, and a reboot.

**Against a real Omnigent server** (`wsl2-live.yml`, run by hand on the same kind of runner; procedure and results in
[`WSL2-LIVE-TEST.md`](WSL2-LIVE-TEST.md)). The fourth attempt passed; each of the first three taught something:
GitHub hands a job its secrets when the job starts (a key added a minute and a half later was never seen); the user's
LiteLLM values were refused with HTTP 401 and, as a hard failure, took the whole test down (now a warning that carries
no values); and `pi-omnigent connect` right after the install answered `OPERATION_BUSY` because the plugin installs
Omnigent in the background for about 40 seconds while holding its `flock -n` lock (the helper now retries). Then:

- The runner registered as an Omnigent host; the web UI opened conversations, a bash terminal and the file browser on it.
- **Claude Code** (Haiku 5.5, switched to Sonnet 5.5) and **Codex** (GPT-6-Luna, switched to GPT-5.6-Terra) answered, and
  the second answer named the new model. Each engine needed one login on the host, approved by a person.
- **Paseo**: `pi-paseo acceptance` (two real turns per provider) passed for Claude and Codex once the daemon was restarted
  -- after a fresh install the Claude provider was written as `enabled: false` and stayed so until then. Pairing the
  Paseo web app through the official relay and a Sonnet 5.5 -> Opus 5.5 switch worked.
- Agents drove Windows: PowerShell 5.1, Notepad and Edge started and closed, installed software listed, files written
  both ways. The processes were **administrator** on this runner.

- **Pi** (fifth run): `/login` -> OpenAI with the user's ChatGPT account worked (an authorize link, then the whole
  `http://127.0.0.1:1455/auth/callback?...` redirect pasted back); Omnigent listed Pi's 38 OpenAI models and switched
  between them. `gpt-5.5` (Pi's own pick) came back `model_not_found` for this account; `gpt-6-luna` and `gpt-5.6-terra`
  were accepted and then refused with "The ChatGPT user has reached their Subscription Sharing usage limit" -- the
  account's quota, so no Pi reply was ever seen. A session opened before the login kept its "no usable models" list.

**First real PC, 2026-11-04** (Windows 10 Home 22H2 build 19045, Ryzen 5 4500, 7.9 GB, USB Wi-Fi; a PC in daily use with 0.4 GB
free when the test began; desktop session, not elevated; `-Port 30142` because a Windows-native pi-web holds 30141). Result: exit 0,
smoke 24/24, `pi-agent url`/`doctor`/`status` right from a new PowerShell, interop from a session and from a systemd service. What
only a real PC showed:

1. The Windows-version gate refused it. The 22621 came from a line in the `wsl.conf` docs, not from anything tried. Now 19041 is the
   floor (what WSL2 itself needs) and anything below 22621 gets a warning.
2. The in-box `wsl.exe` does not know `--install --no-distribution`, and `wsl --update` through the Store ended in "catastrophic
   failure" after two minutes. `wsl --update --web-download` installed WSL 3.0.3.0, so the installer now falls back to it. That
   fallback has not run inside the installer yet: WSL had been updated by hand by then.
3. Store WSL does not start in a key-authenticated SSH session ("the file cannot be accessed by the system"); the same command works on
   the desktop. So the test drove WSL through one-shot scheduled tasks in the desktop session, and the failure message now says so.
4. Smoke was 23/24 from a terminal. `timeout` runs its command in a background process group, so the kernel stopped `claude mcp get`
   for touching the terminal (state T, `do_signal_stop`, stdin a pts) and the check failed after its 25 s limit. A hosted runner has no
   terminal, so CI never saw what every user running the installer from a PowerShell window would have hit. The self-check now runs
   with stdin from /dev/null; `tests/wsl/smoke.sh` reproduces it under a real pty.
5. `pi-agent url`, `open` and `doctor` looked at 30141 on an install made with another port, because `wsl.exe --exec` starts with an
   empty environment. On this PC that is a different pi-web. `wire` now records the port in `$PI_AGENT_HOME/pi-web-port`.
6. A re-run without `-Port` would have moved the service to 30141, where the other pi-web is. It now keeps the recorded port; a
   `-DryRun` of the new installer on this PC says so and goes on to check 30142.
7. Codex's command sandbox refuses the socket WSL interop needs (`UtilBindVsockAnyPort:317: socket failed 1`). Told nothing, Codex
   reported that Windows could not be reached; misled by `pi-agent-win`'s "no working channel" and `doctor`'s "pi-web is not active",
   it then suggested `wsl --shutdown`. A shared `windows-from-wsl` skill (installed only with interop on) and the tool's message now say
   that a sandbox is in the way, that Windows is fine, and to ask to run the command outside it. Inside a sandbox `doctor` skips the
   service check, which the sandbox hides too.
8. With about 0.3 GB free, a Windows call sometimes timed out (`accept4 failed 110`). Pi and Claude Code each met one and recovered by
   checking and retrying. Finding a channel now looks up to three times; a command the agent asked for is never run twice by that.

**Through the real Omnigent server on that PC.** `pi-omnigent connect` with the password over stdin; `pi-omnigent verify` answered for all
three engines. Then one request in plain words, not mentioning `pi-agent-win`: read the Windows version and computer name, create a test
file, open it in Notepad, read the window title, close that Notepad by the PID it got, delete the file. Pi was also watched from outside
while it worked: the Notepad and the file appeared and went, and no other program with a window changed. For Codex there is a before-and-after
comparison: no Notepad and no file left. Three built-in apps had appeared meanwhile (Settings, Calculator, Media Player, all suspended, all
started three minutes after sign-in); they are not in Codex's commands, and what started them was not looked into. Claude Code's result is its own report.

| agent | did the request on | switched to, and answered |
|---|---|---|
| Pi, on a LiteLLM gateway (`probe --apply` kept 40 of 85 models) | Haiku 5.5, after Fable 5.1 came back `content_filter` | DeepSeek v4 flash |
| Claude Code | Haiku 5.5 | Sonnet 5.5 |
| Codex | GPT-6-Luna | GPT-5.6-Luna |

The first Pi conversation was opened in the web UI; the rest, and every model switch, went through the same API (`PATCH /v1/sessions/{id}`),
so the web menu itself was not clicked on this PC. Codex's first Windows command hit its sandbox; it then asked with
`sandbox_permissions=require_escalated`, and Omnigent's default `approvals_reviewer="auto_review"` let it through with no card and no person.
Someone later asked that conversation to turn off the wake password and set up automatic logon: the reviewer let `powercfg` through as well,
Windows refused it for lack of rights, and the registry shows neither setting changed. Pi's own ChatGPT login failed three times with
`invalid_grant` at the token exchange, on fresh links, with the clock right and a new device ID; the cause was not found.

**Start at logon.** The blue screen below left the PC at the sign-in screen with the distro down. On sign-in the logon task started at
13:56:29; Windows reached pi-web by 13:56:51; the Omnigent host was back online under the same id by 13:58:27, and `doctor` still passed 7/7
two and a half hours later. Signing out and in again is untried. As for windows: afterwards none of the keep-alive's processes has a visible one.
A task of the same shape, watched with `EnumWindows` every 20 ms or so, showed a console window for about 30-50 ms as PowerShell started and then
hid it. The person signing in did not notice it. This PC has no Windows Terminal, so that risk is still open.

Still open:

- This PC's Wi-Fi dropped at 11:01:56, eight minutes after the first install, and came back at 11:27:12. The log says "the driver
  disconnected the network", the same reason it gives for three drops on 10/07 and 10/25, before any of this. No reboot, no sleep, no crash,
  and the distro kept running. It cannot be pinned on the install or cleared of it from these logs. It was unstable again from about 12:52
  (40-100% packet loss, 500-900 ms) while the whole PC moved under 0.12 MB/s, so not a download filling the link.
- **It blue-screened at 13:40**: `0x133 DPC_WATCHDOG_VIOLATION`, arg1 0: one DPC over its limit, 0x501 of 0x500 ticks, 20 s. After 28 days of
  uptime, half an hour of poor network and with about 0.3 GB free. The minidump, read with a small standard-library parser and Microsoft's
  public symbols (values found scanning the stack, not an unwind; oldest last):

      nt!KeAcquireSpinLockRaiseToDpc+0x1a       the clock interrupt landed here: IRQL just raised to 2, the lock not touched yet
      Wdf01000!FxNonPagedObject::Lock
      Wdf01000!FxIoTarget::_RequestCompletionRoutine
      nt!IopfCompleteRequest
      UsbHub3!HUBPDO_EvtDeviceWdmIrpPreprocess  the hub completes the request at once
      ACPI!ACPIDispatchForwardIrp
      ACPI!AcpiSurpriseRemovedFilterIrpDispatch
      ACPI!ACPIDispatchIrp
      Wdf01000!FxIoTarget::Send
      Wdf01000!imp_WdfRequestSend
      rtwlanu6+0x9143, +0x13d912, +0x13db10, +0x13e256, +0x13de74
      ndis (its timer routine)
      nt!KiProcessExpiredTimerList, KiRetireDpcList, KiDpcInterrupt, KiIdleLoop

  So a timer of the TP-Link adapter's Wi-Fi driver, sending USB requests down a stack where ACPI treats the device as surprise-removed, at
  DISPATCH_LEVEL for 20 s. No `lxcore`, `vmswitch` or `vmbus` on the stack, and this driver logged "the driver disconnected the network" on
  10/07 and 10/25 as well. The blue screen before it, in May 2023, was `0x116` in `nvlddmkm.sys`, unrelated. What this does not show: that the
  20 s were all this one path (it is a single moment), or that the day's new load had no part in it.

**Not covered at all:** a real Windows 11 PC; the first-time enablement with a UAC prompt and a reboot; start at logon actually
happening (the task registers from a non-elevated desktop session, on an account in Administrators; nobody has signed out and back
in, and a standard user is untried); the keep-alive window; sleep and wake; ARM64; Omnigent end to end on a real PC; and **a Pi reply** (the ChatGPT account's usage limit; the
user's LiteLLM gateway answered 401).
Parallels on Apple silicon cannot host WSL2 (Parallels KB 129497), so this Mac is not a test machine for it.

## Cut-over Apple silicon Macs, real runs — 2026-11-03 to 2026-11-06 (MacBook Air M1, macOS 26.7.1, 8 GB; MacBook Air M2, macOS 26.4.1, 8 GB)

The two Macs the cutover was first run on (docs/RELEASE-0.2.3.md) stayed the test beds for the releases after it. The notes of
v0.2.5, v0.2.6 and v0.2.7 say Apple silicon is "covered by tests with stand-ins, not by a run"; this section records the runs
that were made there since. Each was checked against the server, not against what the Mac said: the host row and, for every
conversation bound to that host, its id, status, host and `created_at`, listed before and after and compared line by line
(`GET /v1/hosts`, `GET /v1/sessions`); a host's umask through the server's "create directory on a host" call, which makes the
host's own `mkdir` (OPERATIONS-GOTCHAS section 17); the engines through `pi-omnigent verify`, each opening one test conversation
that was deleted afterwards by the id in its own result (404 on a later GET). On the M1 the free memory, the swap and the two
review demo containers were read every 30 seconds.

| when (+0800) | Mac | what ran | result |
|---|---|---|---|
| 11-03 17:42-17:50 | M1, 16 conversations | `uncutover`; then a `cutover` cut off after its repair step (the worker, its sleep and the adopted host `kill -9`, their launchd jobs booted out) and both plists bootstrapped in one call, a login with a leftover worker; then `cutover` again | `ROLLED BACK - uncutover requested` in 31 s. The cut-off run: `ROLLED BACK - an earlier run was interrupted`, 22 s after the "login", the old host back online. The last `cutover`: `OK` in 44 s, the host it started with umask 022. The server list (host row and 16 conversations) was identical to the one taken before, after every step; Claude and Pi answered. Memory never below 33% free, the demos running throughout |
| 11-05 15:23-15:25 | M1 | the published v0.2.5 arm64 pkg, `sudo installer`, over the cut-over install | exit 0, "The upgrade was successful", about 2 min; nine stages OK, no error line in the install log; the host kept its pid; the server list identical before, after, and after the engine checks; umask 022; Claude and Pi answered. The plugin's `state.json` read phase `error` right after the install (the false HOST_PROCESS_MISSING that v0.2.6 removes) and `needs-verification` again once the engines had been checked |
| 11-05 15:34 | M2, 37 conversations | `pi-agent-session-home restart`, started by a job that waited until no conversation was answering | `RESULT: OK`; the host's umask 077 to 022 (the directory it makes: mode 700 to 755), the v0.2.4 fix now measured on this Mac too; the 37 conversations still bound; Claude and Pi answered |
| 11-06 07:13-07:16 | M1 | the published v0.2.7 arm64 pkg (sha256 `c07f5ace39f6...ab6ac8`), `sudo installer`, over the cut-over install | exit 0 in 2 min 14 s, "The upgrade was successful", nine stages OK, 0 error lines in 272 log lines. The host kept its pid (up 2 days 13 hours); host row and 16 conversations identical before, after, and after the engine checks; umask 022; Claude and Pi answered, and the host offers Pi's models (61). Config, receipt, session-home state, journal, the service's plist and the parked plists byte for byte the same; only `state.json` (the plugin rewrites it at each start), the scripts the release changed and the payload version differ |
| 11-06 07:27-07:30 | M2, 37 conversations, two of them in status `running` | the payload of that same pkg: `install.sh` run as the pkg's postinstall runs it (same environment variables, a login shell, the pinned pi-web URL and sha256) but as the user, without `sudo`: no pkg receipt, no `/usr/local/lib/woow-pi-agent` | exit 0 in 179 s, nine stages, 0 error lines. The 11 processes listed before (the host, tmux servers, claude) all still running, the host with the same pid; both `running` conversations still were afterwards, one of them the session that had scheduled the upgrade, which kept answering throughout; 37 conversations before and after, none missing (one idle conversation started a turn on its own, the only status change); umask 022; the installed scripts equal the payload's; the service's plist unchanged; Claude and Pi answered |

What v0.2.6 changed, as the plugin records it. `data/omnigent-plugin/boot.json`, `resumption`, read before and after the
upgrade of 11-06 on both Macs:

| | before (v0.2.5 and earlier) | after (v0.2.7) |
|---|---|---|
| M1 and M2 | `ok: false`, `error.code: HOST_PROCESS_MISSING` | `ok: true`, `resumed: true`, `host.connected: true` |

`state.json` stayed at `needs-verification` (`INCOMPLETE_CHAT_VERIFICATION`: not every installed engine has had a real reply
verified on that account), where v0.2.5 passed through `error`. The cost PR #3 names, a Mac no longer reporting a host that died
while the server still shows it online, was not exercised.

Not run: a real reboot (both Macs have FileVault on and no automatic login, so it needs someone at the keyboard); a wiped Mac;
Installer.app by hand; the pkg route on the M2 (its v0.2.7 went in through `install.sh`, as above); Codex in these engine checks
(Claude and Pi were verified); a host that dies while the server shows it online.

## Intel Macs — validated 2026-11-04 (13" MacBook Pro 2017, i5-7360U, macOS 13.7.8; MacBook Air 2020, i3-1000NG4, macOS 15.4.1; 8 GB each)

| suite | what it pins | result | watched to fail before the fix |
|---|---|---|---|
| `tests/intel-mac.sh` (new) | **A** the lock pins cryptography and argon2-cffi-bindings twice under complementary Intel / non-Intel markers, marks nothing else, hashes every pin · **B** the darwin patch adds `--constraints "$PI_OMNIGENT_UV_CONSTRAINTS"` to the plugin's own `uv tool install`, and on x64 only one run of the new omnigent with a 120 s limit before the 5 s probe (the real `installDependencies()`, a stand-in uv; idempotent) · **C** `pi-agent-env.sh` sets the variable on an Intel Mac that has the kept lock, and not before the omnigent stage, on Apple silicon or on Linux · **D** (pinned uv) a dry run on this machine picks the right pins, 94 packages; the Intel blocks equal uv's own answer to the command in the lock's header; a fresh Intel resolution still picks the wheel-less releases · **E** (Intel Mac) the venv, a constrained `uv tool install` and the patched plugin's own `installDependencies()` all succeed with source builds forbidden | 28 passed, 0 failed on each Intel Mac; on Linux x86_64 24 passed, 0 failed, E skipped | yes, each piece taken back to main in turn (on Linux): the lock 5 failures, the patch without the constraints edit 4, without the first-launch edit 3, `pi-agent-env.sh` 1 |
| `tests/installer-rerun.sh` (one new check) | the omnigent stage keeps the requirements it installed from, at `$PI_AGENT_HOME/omnigent/requirements.lock` | 8 passed, 0 failed (Linux and both Macs) | yes: `install.sh` as on main, 1 failure |

Measured on the two Macs:

- `scripts/build-macos-tmux.sh` on x86_64: tmux 3.8, 2.4 MB, `Mach-O 64-bit executable x86_64`, minos
  13.0, linking only `/usr/lib/libncurses.5.4.dylib`, `libSystem.B.dylib` and `libresolv.9.dylib`;
  台灣報告 round-trips with the cursor at column 8; jemalloc is the default zone (614,176 and 646,944
  bytes served during `tmux -V`). sha256 `477f49fc…` on the MacBook Pro, `ef81e38d…` on the MacBook Air:
  each Mac built with its own Command Line Tools, and the binaries differ.
- `tests/tmux-stress.sh` on those x86_64 builds, 300 s each: **0 aborts**, no crash reports -- 590 iterations
  on the MacBook Pro (533 copy-mode entries, 537 full captures), 449 on the MacBook Air (413, 407);
  footprint at the end 123 MB and 139 MB.
- an end-to-end install in the pkg's layout -- `tools/bin/tmux`, the macos-x64 pi-web tree as a local
  `PI_AGENT_PIWEB_ARTIFACT`, `UV_NO_BUILD=1`, its own `PI_AGENT_HOME`, every stage but `service`: exit 0
  on both. Then the plugin's own `pi-omnigent install-dependencies`, from an empty state directory, three
  times on each Mac: `ok: true`, `issues: []`, omnigent 0.16.0 every time (6.0 to 9.5 s).
- the same end-to-end before the first-launch edit ended in "uv finished, but the managed Omnigent
  executable is unavailable" on both Macs, although uv had installed everything. The first
  `omnigent --version` after a fresh install took 4.1 and 6.1 s on the i3, 4.0 and 4.3 s on the i5
  (0.5 to 0.65 s on every later run), and the plugin's probe allows 5 s. With `--compile-bytecode` it
  was 2.6 to 3.1 s: under the limit, but not by enough while pi-web is still starting.
- no native node module is compiled on an Intel Mac: the installed MacBook Pro has none under
  `build/Release`, and 16 prebuilt `.node` files in pi-web, 10 in the Paseo runtime.
- the release workflow, dispatched on the branch before the v0.2.5 tag (run 41826891068): all three
  legs green. On the `macos-15-intel` runner pi-web built and packed (146 MB artifact) and the tmux
  build passed every self-check (CJK at two columns a character, jemalloc the default zone, links
  only `/usr/lib`).
- not tried then: a Mac without the Command Line Tools (both had them by then). Tried later, with them moved away: see "The published v0.2.6 pkg on Intel Macs" below.

## Pi's models on a fresh install, and resume without /proc — validated 2026-11-05 (the 2017 MacBook Pro above, macOS 13.7.8, with another session running a JDK and Chrome on it; the 2020 MacBook Air above, macOS 15.4.1; Linux x86_64)

| suite | what it pins | result | watched to fail before the fix |
|---|---|---|---|
| `tests/model-options-hook.sh` (new) | **A** `omnigent-plugin-model-options-hook-patch.mjs` applies, is idempotent, version-gated, leaves a moved anchor alone · **B** it composes with the darwin patch in either order · **C** the real `installDependencies()` with stand-ins for uv and the tool's python: the patch runs after the install and before the plugin looks at the result, on install and on update, not otherwise, and no failure of it fails the install · **D** `wire` and the real `fetch` stage · **E** `pi-web-start.sh`, including a re-extracted plugin tree | 26 passed, 0 failed on the Mac and on Linux | yes, on Linux, each piece broken in turn: no run in the hook 6 failures, placed after the probe 3, errors escaping 2, `install.sh` without the calls 4, `wire` without the file 1, the start script without it 2 |
| `tests/resume-no-proc.sh` + `resume_no_proc_test.py` (new) | the darwin patch's edit: applies, composes with the guard and session-home patches in either order · the REAL `src/omnigent.py` through `resume()` against a stub server, with a stand-in `omnigent` that exits at once as the real one does when a host is running: unpatched `HOST_PROCESS_MISSING`, patched connected, also when the host comes back after a moment; a host that never comes back is still `HOST_CONNECT_TIMEOUT`; with a real `/proc` nothing changes | 11 passed, 0 failed on the Mac, where `/proc` really is absent (the real-`/proc` case skipped); 12 passed, 0 failed on Linux, `/proc` hidden from the module | yes, on Linux: the edit not applied 5 failures, the condition unchanged 4, the check removed everywhere 2 |

Unchanged suites over this tree: `host-name.sh` 138/0, `installer-rerun.sh` 8/0, `pi-wrapper-session-home.sh` 12/0 on both; `intel-mac.sh` 28/0 on the Mac, 24/0 on Linux; `build-macos-pkg.sh` 8/0 on the Mac.

Measured, `list-models` matches in the omnigent the plugin had just installed (0 unpatched, 4 patched):

| | v0.2.5 | with the hook |
|---|---|---|
| MacBook Pro: `pi-omnigent install-dependencies`, nothing else started | 0 | 4 |
| MacBook Pro: a real first service start, from an empty plugin directory | 0 | 4 |
| MacBook Air: a real first service start, after a full install | not run | 4 |
| Linux: `pi-omnigent install-dependencies`, nothing else started | not run | 4 |

- The plugin had its omnigent 39, 46 and 76 s after those first starts (10, 40 and 63 s in earlier runs). In none of them had
  the start script's own step run: there was nothing to patch yet.
- A real pi-web restart (`launchctl kickstart -k`) with a connected host, on the MacBook Air, control then fix. v0.2.5's
  plugin: phase `error`, `HOST_PROCESS_MISSING`, from the first look at 15 s to the last at 120 s, with `connected=true`
  and the same host pid. With the edit: phase `needs-verification`, no issue, at every look for those 2 minutes, the same
  pid, and the catalog unchanged (claude 4, codex 3, pi 85). Each restart left one more `A host daemon is already running
  for this server` in `data/omnigent-plugin/host.log`: the duplicate host omnigent refuses (OPERATIONS-GOTCHAS section 6).
  No session was bound to that host, so a session running through such a restart was not measured here. It was later, through a whole upgrade: see "The published v0.2.6 pkg on Intel Macs" below.
- One more first start, at a load average near 50: `prepare()` threw, `boot.json` said `"phase": "error"`, and omnigent
  was not installed 6 minutes later. At load 7 the same install worked. See OPERATIONS-GOTCHAS section 21; the exception
  is swallowed, so the cause is suspected, not proven.
- Not run: `tests/session-home-macos.sh` and `tests/smoke.sh`, which use real launchd jobs or restart the service, on a
  Mac that was in use; the suites in the table on the MacBook Air; Apple silicon.

## The published v0.2.6 pkg on Intel Macs, and a Mac without the Command Line Tools — validated 2026-11-05 (the 2020 MacBook Air, macOS 15.4.1; the 2017 MacBook Pro, macOS 13.7.8)

| suite | what it pins | result | watched to fail |
|---|---|---|---|
| `tests/installer-rerun.sh` (5 new checks) | on a simulated Mac with no tools the omnigent stage exits 0, uv's `install_name_tool` call never reaches the stub, and the stand-in is gone afterwards; with the tools it reaches the real tool as before | 13/0 on the MacBook Air, 12/0 on Linux, where the real-uv check is skipped | the stand-in never put on `PATH`; the stand-in used even with the tools |
| `tests/claude-no-tools.sh` (new) | which git Claude Code finds through the `claude` wrapper. No tools: the stand-in, which exits 127, says how to get the tools, is not added twice, and runs the real git with its arguments intact once the tools are there. With the tools, with another git first on `PATH`, and on Linux: nothing changes | 9/0 on the MacBook Air and on Linux | the old wrapper; the stand-in on every Mac; no Darwin check; no check of which git is first |
| `tests/build-macos-pkg.sh` (2 new checks) | `installer -pkginfo` shows the pkg's name, at each umask | 10/0 on the MacBook Air | the title edit removed: 2 fail. The published v0.2.6 pkg prints nothing |

The published x64 pkg, `sudo installer`, downloaded with quarantine set (Gatekeeper: accepted, Notarized Developer ID):

| run | on | result |
|---|---|---|
| over an install | MacBook Air | exit 0 in 223 s. Payload root-owned, receipt 0.2.6, installed files owned by the user |
| over an install, a session's tmux and claude running | MacBook Pro | exit 0 in 165 s. Those and the host kept their pids; no issue at any look for 60 s |
| over an install, Claude's Bash tool writing a heartbeat every second | MacBook Air | exit 0 in 283 s. Heartbeat 420 beats, longest gap 2 s, the reply arrived; host, tmux and claude kept their pids |
| from zero, no tools | MacBook Air | exit 0 in 227 s, 0 compile lines, dependencies ok, phase `needs-login`. The dialog came up once |

No tools, on the MacBook Air. `/Library/Developer/CommandLineTools` renamed and put back on any exit; `xcode-select -p` fails; each run ends with a control, `/usr/bin/git`, which answers "No developer tools were found, requesting install" and opens the dialog, so a run with no dialog means something. **This is not a wiped Mac**, and Installer.app's windows were not walked through.

Before the fixes:

| what ran | dialog | stubs reached |
|---|---|---|
| every stage in turn, logging stand-ins for the stubs first on `PATH` | yes, in `omnigent` | 1: uv's `install_name_tool -id` on libpython |
| a logged-in install: the service idle for 60 s, between the host's timers | no | |
| `pi-omnigent status`, `pi-omnigent catalog`, `codex exec`, `pi -p` | no | |
| real sessions: Pi, Codex | no | |
| `claude --version`, `claude auth status` | no | 0 |
| `claude -p` | **yes** | 3: `git`, starting with `git -c core.hooksPath=/dev/null ... ls-files --error-unmatch -- :(icase).claude/settings.local.json` |
| a real Claude session | **yes**, 2 s after it was created | not logged: the host's `PATH` has no stand-ins |
| the same `claude -p`, stand-ins that exit 127 first on its `PATH` | no | 3, all to the stand-in for `git` |

With the fixes:

| what ran | dialog | stubs reached |
|---|---|---|
| the published payload with the fixed `install.sh`, in one go, then its first boot to the end (`boot.json`) | **no** | 0. Exit 0 in 162 s. The Pi patch on the plugin's omnigent: 4 matches |
| the final `omnigent` stage alone, real uv and real downloads, a scratch home | no | not logged; exit 0 in 41 s, the stand-in gone |
| the published, signed v0.2.7 x64 pkg through `sudo installer`, from zero, then its first boot to the end | **no** | not logged (the postinstall sets its own `PATH`). Exit 0 in 158 s, `Package name is Woow Pi Agent`, 0 compile lines, the Pi patch: 4 matches |
| a logged-in install with the `git` stand-in, the host connected, for 241 s: the host starting `bin/claude` by itself (19:25:22, 19:27:22) and a real Claude session | **no** | `/usr/bin/git` in the exec trace: none |

- The agent's own `git` in that Claude session, tools away: `command -v git` names the stand-in, `git --version` says `git: this Mac has no Command Line Tools. To install them: xcode-select --install`, exit 127. Tools back, the same session, not restarted: `git version 2.39.5 (Apple Git-154)`, exit 0, through the stand-in. A new session with the tools: `/usr/bin/git`, and the stand-in not on `PATH`.
- Before the fixes, real sessions with all three engines each ran one command through their own tool and replied, in 14 to 28 s. The dialog did not hold anything up: the stub fails at once.
- An exec trace (`fs_usage -w -f exec -e fs_usage`) shows the host's python running `bin/claude` twice about every 3 minutes (18:48:22, 18:51:22, and 19:27:22 in a later run; once also at 19:25:22, right after a session had ended), with the dialog up within a second of each before the fix. What it runs them for was not identified. It takes a running host: the from-zero install has none, and no dialog in its first boot.
- `claude -p` on that Mac answers "Your organization has disabled Claude subscription access for Claude Code" with or without the tools, so it never did a turn. Its `git` calls come before that. The Claude sessions, which run the TUI, are not affected.
- As shipped, libpython's install name is `@rpath/libpython3.12.dylib`. uv renames it to the full path; the stand-in leaves it. The interpreter links `@rpath/libpython3.12.dylib` and finds it through its own rpath, so it runs either way (`import ssl` on one never renamed).

What misled these measurements, for the next person:

- The dialog ignores SIGTERM. `pkill` leaves it on the screen, and the next run sees it and blames its first stage. Use SIGKILL; launchd may still bring it back about 10 s later, once.
- A logged-in install that was made with the tools has no `python3` link, since `wire` only makes one on a Mac without them. Take the tools away afterwards and every discovery runs the `python3` stub, which a real tools-less install never does. Make the link for the test.
- `pgrep -f` on the dialog's name matches the shell running a command that contains that name. Keep the pattern out of the command line.
- `fs_usage` leaves out `sh` and others unless given `-e`, and for `posix_spawn` it can print a file action's path instead of the program: Claude's `git` shows up as its working directory.
- Taking the first boot's `list-models` count before `boot.json` exists reads 0: the hook runs after the first launch.
- A multi-line prompt reaches a Claude session as pasted text, and Claude may ask whether you meant it rather than run it. Send one line.

Over the tree released as v0.2.7, on the MacBook Air with no session on it: `session-home-macos.sh` 292/0 and `smoke.sh` 24/0, neither run for v0.2.6; `model-options-hook.sh` 26/0, `resume-no-proc.sh` 11/0, `intel-mac.sh` 28/0, `host-name.sh` 138/0, `pi-wrapper-session-home.sh` 12/0.

Not run: a wiped Mac; Installer.app by hand; `pi-omnigent connect` from the empty state, which would leave a permanent host row on the server; a `git` run by an agent under Codex or Pi, which has no stand-in.

## Allwinner H618 4 GB boards: Pi's gateway models, the CLI wrappers, Claude Code's updater, downloads — 2026-11-10

Found while testing v0.3.0-rc.3 (linux-arm64; pi 1.4.0, Claude Code 2.1.296, Codex 0.162.1) on 4 GB H618 boards,
2026-11-09/10. What was measured there, and what changed:

| on the boards | change |
|---|---|
| `anthropic/claude-fable-5.1` and `claude-sonnet-5.5`, through OpenRouter, passed `probe --apply`, then answered every real Pi turn with LiteLLM HTTP 402 "The upstream provider declined the request for a billing reason". Asked directly (11-10), `anthropic/claude-haiku-5.5` took `max_tokens` 16 and refused 8000 | the probe asks each model for as much output as Pi will ask it for (its `maxTokens`, else Pi's 16384, cut to the window as Pi cuts it), in `max_completion_tokens` as Pi sends it, still with a one-line prompt |
| `models.json` had only `{id}`, so Pi assumed a 128000-token window and asked for 16384 output tokens: `litellm/qwen3-4b-cluster1` (24,576 tokens) behind an MCP server's ~8.2k-token tool prompt failed every turn with `ContextWindowExceededError` | `set` and `refresh` take `contextWindow` and `maxTokens` from LiteLLM's `GET /v1/model/info` (`max_input_tokens`, `max_output_tokens`, the smallest across a model's deployments): `maxTokens` is the model's limit, at most half the window and at most 16384. No `/model/info`: entries as before, with a warning |
| with no default Pi took the first model listed, the 402 one, so `pi -p`, Paseo's Pi and Omnigent's pi-native failed out of the box. With `defaultProvider` + `defaultModel` in `settings.json` a bare `pi -p` used `litellm/apporo/gpt-6-sol` | `pi-agent-litellm default MODEL`; `probe --apply` keeps a default that still answers, else makes the first model that answered the default and says so, and applies nothing when no model answered |
| the Paseo daemon runs `claude --version` and `codex --version` every 17.3 s, each also running the shared MCP/skills sync: about 6% of the 4-core board, about 60% of its idle CPU | the wrappers skip the sync when every argument is `--version`, `-v`, `-V`, `--help` or `-h` |
| in long-lived Omnigent claude-native sessions Claude Code ran `npm install -g @anthropic-ai/claude-code` about every 30 minutes, ~330 MB written to eMMC each time; 2.1.319, then 2.1.321, landed in `node/lib/node_modules` next to the pinned 2.1.296, which the wrapper kept running | `DISABLE_AUTOUPDATER=1` in `pi-agent-env.sh`; a value the caller set wins |
| 11-09: the Omnigent plugin's GitHub release asset answered HTTP 504 to all five curl tries and the install stopped | `fetch_verify` uses a copy from `PI_AGENT_ASSET_CACHE` when there is one (sha256 still checked); retries 10 s apart, up to 10 within 300 s |

The suites, on Ubuntu 24.04 x86_64 in temp trees under `env -i` (the host's own install was not touched):

| suite | what it pins | result | against main |
|---|---|---|---|
| `tests/litellm.sh` (new) | **A** limits into `models.json` and `models-store.json`, the key stays a reference and lives in `litellm.env` only · **B** a gateway without `/model/info` · **C** the probe's `max_completion_tokens` per model, its one-line prompt, nothing written · **D** `--apply` prunes, keeps or picks the default, refuses when nothing answers; `settings.json` keeps its other keys, their order and its mode · **E** `default`: both spellings, refusals, a byte-order mark, Pi's lock (held: waits; stale: taken over) · **R** the real pi 1.4.0 (from npm) through `bin/pi` | 62 passed, 0 failed | 22 passed, 40 failed |
| `tests/cli-wrappers.sh` (new) | **A** which arguments skip the sync, the arguments intact · **B** `DISABLE_AUTOUPDATER=1` through the claude wrapper with only `HOME` and `PATH` (what Omnigent passes), and through `pi-web-start.sh` to pi-web; a caller's value wins | 19 passed, 0 failed | 7 passed, 12 failed |
| `tests/fetch-verify.sh` (new) | **A** the cache: the asset's own name, DEST's name, which comes first, a wrong copy refused, a copy and not a link · **B** curl's retry options, the hint on failure · **C** `install.sh fetch` while every download fails | 13 passed, 0 failed | 3 passed, 8 failed (C not run) |

What the real Pi did in R (the stub gateway counts a token as 4 characters, Pi estimates 3.5):

- `pi --list-models`: `qwen3-4b-cluster1` 24.6K / 12.3K; a model with no limits 128K / 16.4K.
- a bare `pi -p`: the model in `settings.json`, asked for 16384.
- `qwen3-4b-cluster1` with a one-line prompt: asked for 12288, what the probe asks for. With ~8.2k tokens of tool prompt:
  asked for 9338, 20,218 tokens in all, and answered. The same turn with the entry as main writes it (`{id}`): asked
  for 16384, 27,264 tokens in all, over the 24,576 — the boards' `ContextWindowExceededError`.

Also measured on that host: the real curl 8.5 through the new `fetch_verify`, against a server answering 504 twice,
retried twice 10 s apart and then passed the sha256 check, 20 s in all. And 50 × `claude --version` through the wrapper
(the real node and `pi-agent-share-state.mjs`, a stub CLI, load average about 14): main 5.9 s wall and 6.2 s CPU, this
branch 0.9 to 1.1 s wall and 0.9 to 1.0 s CPU, so about 105 ms of CPU less for each probe on x86_64.

Unchanged suites over this tree, same host: `pi-wrapper-session-home.sh` 12/0, `claude-no-tools.sh` 9/0,
`installer-rerun.sh` 13/0 (its real-uv check with the pinned uv), `model-options-hook.sh` 26/0, `resume-no-proc.sh`
12/0, `intel-mac.sh` 24/0 (E needs an Intel Mac), `host-name.sh` 132/0 with K skipped (no python with the omnigent
package).

Not run: anything on an H618 board with these changes; `smoke.sh` and `smoke-linux.sh`, which restart the service of an
install in use; the macOS suites; a real LiteLLM gateway (the stub is shaped from LiteLLM's `/model/info` and the errors
seen on the boards); a claude-native session left open long enough to show that no `npm install -g` follows.

## Pi Web's preview-mode secrets: the rotation helper and the start script — 2026-12-07 (Linux x86_64, Node 22.23.5; the real v0.2.17 `piweb-0.10.0-linux-x64` asset)

The v0.2.17 launcher started the server with the preview-mode id published in the tree, and a request that carried it in `x-prerender-revalidate` was served without the password and without the Host check
([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 23). `rootfs/bin/pi-web-rotate-preview.mjs` replaces the secrets in both files that carry them before every start, and `pi-web-start.sh` refuses to start without doing so.

| suite | what it pins | result | against main |
|---|---|---|---|
| `tests/pi-web-rotate-preview.test.mjs` (new, `node --test`, in CI) | the helper alone: new random values of the lengths Next generates, the same in both files · the rest of both files kept, style kept · owner-only (0600) whatever the umask or the old mode · a build without `server/preview-props.json` · symlinks followed, links kept · all or nothing: a malformed, missing, unreadable, wrongly shaped or unwritable file stops it before anything changes, no temp file left · a broken random source · no secret, path or message text in any output, the failure line a fixed phrase and an allow-listed code · the command line (symlink, relative path, import prints nothing) · a package root with spaces and non-ASCII characters · a byte order mark or other malformed input fails closed · a manifest of a few MiB · six launchers at the same instant (all succeed, both files whole and fresh, no temp file left) · other keys of `server/preview-props.json` kept in their places · the values come from the system CSPRNG (with `Math.random` forbidden and every clock frozen the helper still works and two runs differ) | 56 passed, 0 failed | cannot run: main has no helper |
| `tests/pi-web-start-rotation.sh` (new, in CI) | **A** the helper runs with the install's own node before the server, on the direct path and through the launcher shim; both files rotated, the same, 0600; nothing secret in the output; only the helper's own line reaches the log; an install root with spaces and non-ASCII characters in its path works on both paths · **B** a Next 16.3 build · **C** every start rotates again · **D** it refuses to start (exit 1, `[pi-web] refusing to start:` once, neither server nor shim run) when the props file cannot be replaced or is malformed, the manifest is missing, the helper or the install's node is missing, the helper fails after saying it worked, or exits 0 in silence, with no environment variable that turns it off (a set of guessable "skip" names is set and changes nothing); the refusal line carries the helper's exit code and its own line, never a path of the install or other output of the run · **E** a missing tree is exit 127, with or without the launcher shim, `set -euo pipefail`, nothing newer than bash 3.2 · **F** `install.sh wire` installs the helper (mode 0755, ahead of the start script) on a fresh install and over an older install, stops without it, and the installed script finds the installed helper | 99 passed, 0 failed | 16 passed, 83 failed |
| `tests/pi-web-preview-live.mjs` (new; by hand before a release, not in CI) | the real Next server, started through the real `pi-web-start.sh` on a private copy of an unpacked asset: with a password the published id answers 401 (no header 401, random id 401, the id the files hold now 200, the previous start's id 401); with no password and `Host: untrusted.invalid` 403, 200 with the id the files hold now; the tree itself is unchanged; no process is left. Prints status codes and booleans only | 25 passed, 0 failed | 15 passed, 10 failed (the published id answers 200 in both modes) |
| `tests/cli-wrappers.sh`, `tests/model-options-hook.sh` (their fake installs now carry the helper and a fake `.next`, because the real start script needs both) | as before | 19 passed, 0 failed · 26 passed, 0 failed | 19 · 26, all passed |

Mutation check on the first two suites: each of eight required mutants (skip the props file, skip the manifest, different values in the two files, drop 0600, exit 0 on failure, print a secret, the start script ignoring a failing helper, the start script not calling the helper) and nineteen more is killed by at least one test.

Not run: any macOS tree or macOS shell (`tests/session-home-macos.sh` was adapted to the new start script but needs a Mac); the linux-arm64 and macOS assets of the release; the Omnigent plugin's real launcher shim (the tests use a stand-in that runs the same `pi-web.js`); the genuine Ubuntu acceptance workflow.

## Windows 11 (WSL2) preview candidate v0.3.0-rc.9 — 2026-12-08: local Linux checks, and two runs on a GitHub Windows runner (PR #29); nothing on a real Windows PC

The candidate is the rc.7 Windows line merged with native main (the v0.2.17 stack and the Pi Web preview-secret rotation, PR #28), plus
the fixes found when that merge was reviewed: the installer's self-check script (`tests/smoke-wsl.sh`), the version, the `windows-sign`
gate in `release.yml`, the Pi Web tree the two Windows end-to-end workflows install, and these documents. What was run, on a Linux sandbox
(Debian 12, bash 5.2.15, Node 22.23.5) from a clean `git archive` of the commit:

| what | result |
|---|---|
| `bash tests/wsl.sh` | **204 passed, 0 failed**, section by section the same as the table in the Windows section above (`win` 59, `ctl` 19, `env` 12, `install` 26, `rootsetup` 39, `bundle` 46, `smoke` 3). The merged tree before the self-check got its own script gave 203 passed, 1 failed (in `smoke`): the installer's step 6 and that section both ran `tests/smoke.sh`, which main had turned into a refusal stub. |
| `tests/smoke-wsl.sh` | exercised through the `smoke` section's stand-ins, and as the installer's step 6 in both GitHub runs below. It has 24 checks, as rc.7's `tests/smoke.sh` did, with two differences: the Omnigent plugin version it expects (0.3.43 instead of 0.3.32), and section 6, which asserts the shared runtime's bridge entries and served-server list instead of one entry per server (see the paragraphs below). On the runner it passed 19 of 24 in the first run (section 6 as rc.7 left it) and 24 of 24 in the install step of the second (section 6 as fixed; the re-install later in that run skipped the self-check). |

**First run on a GitHub Windows runner: PR #29, commit `a6d853f`, `wsl2-windows.yml` job e2e (Windows Server 2025, build 26100, WSL 3.0.5.0).** The installer ran start to finish from the local bundle and the Pi Web tree built in the `piweb` job: the distro was imported, the packages and Pi Agent installed, pi-web answered on `http://localhost:30141/`, `pi-agent doctor` passed 7 of 7, and both pi-web starts in the journal logged the preview-secret rotation. After `wsl --shutdown` the keep-alive brought pi-web back in 13 s; the control without a keep-alive was down after 90 s. The self-check passed 19 of its 24 checks and the installer ended with exit 70. All 5 failures were in section 6 (MCP sharing): it still looked for one `qa_*` entry per server in `~/.claude.json` and `~/.codex/config.toml`, which is what the sharing of rc.7 wrote. The shared runtime of this stack (0.1.6) shares one `pi_shared_runtime` bridge per provider instead, and records the servers it serves in `shared-runtime/last-sync.json`; it also removes the per-server entries the older writer left. So the service was fine and the assertions were out of date. Section 6 now asserts the bridge entries and that list, as `tests/owned_native_acceptance.py` does, and sections 5 and 6 ask the sharing helper again, only when it answers "busy". Before that change went to GitHub it was run in a Linux sandbox (Pi SDK 1.4.0, Pi Web 0.10.0, Node 22.23.5) against the real `pi-agent-share-state.mjs` and the real shared runtime 0.1.6: the new sections 5 and 6 pass 10 of 10 (also with the runtime's sync lock held for 3 s), the previous section 6 fails the same 5 checks as on the runner, and injected faults (a helper that is always busy, says "disabled" or prints nothing, a helper that crashes, no shared runtime, a user-owned `pi_shared_runtime` entry, a prune that is never synced, a bridge entry pointing elsewhere) each fail a check meant to catch them. One kind of fault has no check: a bridge entry whose command or environment is wrong but which still points into this install's shared runtime (the runtime's own code is pinned, and `tests/owned_native_acceptance.py` compares those fields). The steps after the install (E1, E6/E7, E10a, E4/E11) were skipped in that first run because the install step failed.

For that commit the other 12 of its 13 checks passed: the Pester suite (`windows/tests/install-wsl.Tests.ps1`, two expectations changed to name `tests/smoke-wsl.sh`)
on Windows PowerShell and on pwsh, `shellcheck`, the `wsl2-linux.yml` suite on macOS 15 and Ubuntu 24.04, the `piweb` job, the full macOS installer
on arm64 and x64, the owned Ubuntu acceptance, the recovery-and-plugin job, the bundle job and the `windows-signing-test` verification.

**Second run on a GitHub Windows runner: PR #29, commit `910a911`, `wsl2-windows.yml` run 48003811942, job e2e (Windows Server 2025 Datacenter 10.0.26100.33828, WSL 3.0.5.0, kernel 6.18.58.1-1; 14.5 minutes).** The installer ran start to finish again, from the locally built bundle in dev mode (the bundle's hash is not verified and the script is not signed) and with `-NoAutostart`, and **ended with exit 0; its self-check, which ran once, in the install step, passed 24 of 24**, including the 3 skill-sharing checks of section 5 and the 7 MCP checks of section 6 (pi 1.4.0, Claude Code 2.1.296, Codex 0.162.1, and the Omnigent plugin 0.3.43 registered and active, reporting 3 engines: that is the plugin's own report, not a connection to an Omnigent server). The steps the first run never reached ran this time. Each of them is `continue-on-error`, so the green mark of the job does not say what they found (GitHub shows the two that the runner flagged, E10a and E3, as "failure" annotations on a green job; it printed "Process completed with exit code 1" for both, and the same "1" for the first run's install step, whose installer had returned 70, so that number is not necessarily the command's own exit code); this is what the log shows:

- `pi-agent doctor` passed 7 of 7, and pi-web answered 200 on `http://localhost:30141/api/home` from Windows.
- E1, an older form of the one-line command with `-DryRun` (the unsigned script is downloaded from a local test server, decoded and run as a ScriptBlock; [`WSL2.md`](WSL2.md) now documents a different, signed form, which checks the script's signature and would refuse this unsigned script): exit code 0 seen by the caller, the console stayed alive, the Chinese text came through, and the list of distros did not change. A double-click file stamped with a download URL that does not exist exited 1, as required. The legacy double-click `Install-Pi-Agent.cmd`, stamped with the URL of the local test server and run for the same dry run, also exited 1 and printed no dry-run lines; the log does not show its output. That file downloads the script and refuses one that is not signed by 'WOOW TECH CO., LTD.', and the script this workflow builds (version "dev") is not signed, so the refusal is the likely cause, not a defect. It also means that the successful path of the `.cmd` (download, signature check, run) cannot pass in this workflow and has no CI coverage at all: no other workflow runs the file, and `release.yml` runs the signed `Install-Pi-Agent.exe` and the signed one-line command from `docs/WSL2.md`, not the `.cmd` (the rc.2 and rc.3 runs described earlier in this file did run the `.cmd`; since rc.7 the job is written to run the EXE).
- E6/E7: `pi-agent-win ps` and `pi-agent-win run cmd.exe /c ver` worked from an ordinary session, and `pi-agent-win ps` worked from a systemd user service (which has no WSL interop channel of its own).
- E3: with the keep-alive, pi-web answered again 16 s after `wsl --shutdown` (13 s in the first run); the control, with its keep-alive and `wsl` processes stopped, was down after 90 s (`http=000`, "There are no running distributions"; the same in the first run). The runner flagged this step. The log does not print the exit code of each command; the last native command of the step is the control probe's `wsl -l --running`, which finds no running distribution, so that is the probable cause of the flag, not a failure of the experiment.
- E4/E11: running the installer again over the finished install, with the autostart on and with `-SkipSmoke`, ended with exit 0: its last step saw pi-web answering, and the logon task was registered (state Ready; the first install had run with `-NoAutostart`, and no sign-in followed, so the task was never seen to fire). **That re-run did not run the self-check**, so the 24 of 24 above was seen once, in the install step. `-Uninstall` kept the distro and its data, removed the logon task and the command folder, and a distro started by hand did not bring the service back. `-Uninstall -PurgeData -Yes` removed the distro after writing a backup tar of 6216 MiB, and the install folder was gone.
- E10a, the Omnigent plugin against a throwaway local Omnigent server and the Paseo check, **did not test what it was written for**. The step looked for the Omnigent tool (`data/omnigent-plugin/uv/tools/omnigent/bin/omnigent`, the path this stack uses) at one moment only: the three commands that use that path (`ls`, a direct run of it, and the `systemd-run` that was to start the throwaway server) failed within half a second of each other, about 34 s after pi-web first started and about 22 s after its restart (the self-check restarts it, in its section 7; times from the log), and the step never tried again. The plugin installs its own copy of Omnigent in the background after the service starts (10 to 76 s on the Macs where that was measured, [`OPERATIONS-GOTCHAS.md`](OPERATIONS-GOTCHAS.md) section 21), so the tool may simply not have been there yet; the same document also describes a busy first boot in which it never appears, and the log does not show which of the two happened, or whether the tool appeared later (the one direct sign is the list of the service's processes that the log printed about 7 s before the check: it shows no `uv` or `pip` process). Because of that the throwaway server never started, and `pi-omnigent connect`, `status`, `doctor` and `catalog` were skipped. The step has to wait for the tool before it can say anything. `/paseo-web` answered 404, which is expected: that route was removed with Agent Connect 0.1.23. The rest of the Paseo part did run: the daemon 0.18.1 was up on `127.0.0.1:6769`, `pi-paseo status` and `health` showed the providers claude, codex and pi as ready (`diagnose` listed claude and codex as "loading"), neither claude nor codex had a credential (`credentialPresent: false`) and no chat was verified, and `pi-paseo models` listed models for claude and codex. `pi-paseo models opencode` failed (opencode is not a provider here). The runner flagged this step too, and the log does not show which command that comes from: the last output is that failure, and the step's last statement stops the throwaway server's unit, which was never created, with its output discarded. So no connection to a real Omnigent server has been observed for this stack on Windows: the smoke test only checks that the plugin is registered and active, lists three engine entries in its own report and has version 0.3.43.
- Claude Code and Codex were not logged in (`credentialPresent: false`, `chatVerified: false`), so no model chat was tried.

The other 12 of the head commit's 13 checks (they belong to its 6 workflow runs) passed as well, so all 13 were green: the Pester suite on Windows PowerShell and on pwsh, `shellcheck`, `wsl2-linux.yml` on macOS 15 and Ubuntu 24.04, the `piweb` job, the full macOS installer on arm64 and x64, the owned Ubuntu acceptance, the recovery-and-plugin job, the bundle job and the `windows-signing-test` verification.

Not run, so nothing is claimed about it: the installer on a real Windows PC (10 or 11) and everything that needs one (the double-click warnings, a restart and sign-in, sleep); a connection to a real Omnigent server from this stack on Windows (step E10a looked for the Omnigent tool at one moment only, possibly too early, and has to be changed to wait for it, see above); a chat with Claude Code or Codex from this stack on Windows (nobody was logged in); a self-check after the re-install (that re-run used `-SkipSmoke`); the successful path of the legacy double-click `Install-Pi-Agent.cmd` (the file's signature check refuses the unsigned CI script, and no workflow runs it on a signed script); the signed one-line command that [`WSL2.md`](WSL2.md) now documents, against a real signed release (E1 runs the older unsigned form, which this one would refuse; the `windows-signing-test` verification, green on `910a911`, runs the documented command with test certificates and a mocked download and checks only that a tampered script is not executed, not why (it would also pass if the command failed before downloading anything); downloading a real signed release asset, verifying it and installing with it is left to the `wsl-verify` job of `release.yml`, after a release); the workflows `wsl2-live.yml` and `release.yml` on GitHub; the signed EXE and PS1 (not touched, not rebuilt); and every item that [`WSL2.md`](WSL2.md) lists as not yet verified ("還沒驗證"). The code the second run tested is the code of this tree: GitHub tests the merge of the PR into `main`, and the tree of that merge was identical to the tree of `910a911` (main was already merged into the branch); after it only documents (this section, the README, `docs/WSL2.md`, `docs/RELEASE-PREPARATION.md`) and the files that pin their checksums changed.
